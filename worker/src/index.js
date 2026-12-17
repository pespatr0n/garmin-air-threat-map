// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Cloudflare Worker entry.
//   GET /v1/threats?lat=50.45&lon=30.52&r=100   → targets + alerts around the point
//   GET /v1/geo?lat=50.45&lon=30.52&r=100&px=454 → borders for the same view (static, cache it)
//   GET /health
//   POST /tg        Telegram webhook (bot.js);  GET /tg/setup  registers it (needs the API key)
// Auth: if API_KEY secret is set, require header `x-key` (or ?key=) to match.
// Monitoring: every 5 min a Cron Trigger probes the upstreams (health.js); request errors and
// upstream outages go to the owner's Telegram (notify.js). Needs TG_TOKEN, TG_CHAT and KV STATE.
// Statistics: every watch request becomes one Analytics Engine point (analytics.js); a daily
// report goes out at 09:00 Kyiv and the bot answers /today, /week… (bot.js).
// Watch headers: x-app "map/3" | "field/3", x-dev Garmin's per-app device id (stored hashed).

import * as neptun from './sources/neptun.js';
import * as kpszsu from './sources/kpszsu.js';
import { dedup } from './dedup.js';
import { encodeThreats, encodeGeo } from './encode.js';
import * as notify from './notify.js';
import * as health from './health.js';
import * as analytics from './analytics.js';
import * as bot from './bot.js';
import * as kyiv from './kyiv.js';

const DAILY_CRON = '0 6,7 * * *'; // 09:00 Kyiv is 07:00 UTC in winter, 06:00 in summer

// Per-isolate memory cache. The Cache API is a no-op on *.workers.dev, and this also
// keeps us within NEPTUN's "≤ 1 request / 5 s" rule per isolate.
const memo = new Map();
async function cached(key, ttlMs, load) {
  const hit = memo.get(key);
  const now = Date.now();
  if (hit && now - hit.at < ttlMs) return { value: hit.value, stale: false };
  try {
    const value = await load();
    memo.set(key, { at: now, value });
    return { value, stale: false };
  } catch (e) {
    if (hit) return { value: hit.value, stale: true }; // serve last good data on upstream failure
    throw e;
  }
}

const UA = { 'User-Agent': 'garmin-air-threat-map (+https://github.com/)' };
async function fetchJson(url) {
  const r = await fetch(url, { headers: { ...UA, Accept: 'application/json' } });
  if (!r.ok) throw new Error(`${url} → ${r.status}`);
  return r.json();
}
async function fetchText(url) {
  const r = await fetch(url, { headers: UA });
  if (!r.ok) throw new Error(`${url} → ${r.status}`);
  return r.text();
}

function json(body, status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*', ...extra },
  });
}

function params(url) {
  const lat = parseFloat(url.searchParams.get('lat'));
  const lon = parseFloat(url.searchParams.get('lon'));
  if (!(lat >= 43 && lat <= 53.5 && lon >= 21 && lon <= 41.5)) return null; // Ukraine + margin
  const r = Math.min(400, Math.max(10, parseFloat(url.searchParams.get('r')) || 100));
  const px = Math.min(600, Math.max(100, parseInt(url.searchParams.get('px')) || 454));
  return { lat, lon, r, px };
}

// Demo mode (local dev only): replay a recorded snapshot, with time running forward
// from server start so targets keep moving on the watch.
const START = Date.now();
function demoThreats(p, demo) {
  const t0 = demo.t * 1000;
  const threats = demo.threats.threats.map((t) => neptun.normalizeThreat(t, t0)).filter(Boolean);
  return encodeThreats({
    groups: dedup(threats),
    alerts: neptun.normalizeAlerts(demo.alerts),
    ...p,
    serverTime: t0 + (Date.now() - START),
    attribution: neptun.attribution + ' (демо)',
  });
}

async function threats(p, env) {
  if (env.DEMO) return demoThreats(p, env.DEMO);
  const [th, al, jets] = await Promise.all([
    cached('nep:threats', 5_000, () => neptun.fetchThreats(fetchJson)),
    cached('nep:alerts', 15_000, () => neptun.fetchAlerts(fetchJson)),
    cached('kps:jets', 60_000, () => kpszsu.fetchJetPlaces(fetchText)).catch(() => ({ value: new Set(), stale: true })),
  ]);
  const hinted = kpszsu.applyJetHints(th.value.threats, jets.value);
  return encodeThreats({
    groups: dedup(hinted),
    alerts: al.value,
    ...p,
    serverTime: Date.now(),
    attribution: neptun.attribution,
    stale: th.stale || al.stale,
  });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname === '/health') return json({ ok: true });
    if (url.pathname === '/tg' || url.pathname === '/tg/setup') return telegram(request, url, env, ctx);

    const res = await handle(request, url, env, ctx);
    if (url.pathname.startsWith('/v1/')) ctx?.waitUntil(analytics.record(env, request, url.pathname, res.status));
    return res;
  },

  async scheduled(event, env, ctx) {
    const fetchers = { json: fetchJson, text: fetchText };
    if (event.cron === DAILY_CRON) {
      if (kyiv.hour(event.scheduledTime) === 9) ctx.waitUntil(dailyReport(env, event.scheduledTime));
      return;
    }
    ctx.waitUntil(
      health
        .check(env, fetchers, (m) => notify.send(env, m))
        .catch((e) => notify.once(env, 'err:cron', `❗ Помилка перевірки сервера: ${notify.errText(e)}`)),
    );
  },
};

async function dailyReport(env, now) {
  const from = kyiv.startOfDay(now, 1);
  let text;
  try {
    text = analytics.report(`Вчора, ${kyiv.label(from)}`, await analytics.stats(env, from, kyiv.startOfDay(now)), 1);
  } catch (e) {
    text = `❗ Щоденний звіт не вдався: ${notify.errText(e)}`;
  }
  await notify.send(env, text + '\n\n' + (await bot.status(env, now)));
}

async function telegram(request, url, env, ctx) {
  if (!env.TG_TOKEN || !env.TG_CHAT) return json({ error: 'not configured' }, 404);
  if (url.pathname === '/tg/setup') {
    const key = request.headers.get('x-key') || url.searchParams.get('key');
    if (!env.API_KEY || key !== env.API_KEY) return json({ error: 'unauthorized' }, 401);
    return json(await bot.setup(env, url.origin));
  }
  if (request.method !== 'POST' || request.headers.get('x-telegram-bot-api-secret-token') !== (await bot.webhookSecret(env)))
    return json({ error: 'unauthorized' }, 401);
  const update = await request.json().catch(() => null);
  // answer Telegram at once; the reply (it may need a statistics query) goes out after
  ctx?.waitUntil(
    bot.answer(env, update).then((text) => text && notify.send(env, text)).catch((e) => console.error('bot', notify.errText(e))),
  );
  return json({ ok: true });
}

async function handle(request, url, env, ctx) {
  if (env.API_KEY) {
    const key = request.headers.get('x-key') || url.searchParams.get('key');
    if (key !== env.API_KEY) return json({ error: 'unauthorized' }, 401);
  }

  const p = params(url);
  if (!p) return json({ error: 'lat/lon required (Ukraine)' }, 400);

  try {
    if (url.pathname === '/v1/threats') return json(await threats(p, env), 200, { 'cache-control': 'no-store' });
    if (url.pathname === '/v1/geo')
      return json(encodeGeo({ ...p, raions: url.searchParams.get('raions') !== '0', layer: url.searchParams.get('layer') || 'all' }), 200, {
        'cache-control': 'public, max-age=86400',
      });
  } catch (e) {
    // one message per path per 30 min, sent after the watch got its answer
    ctx?.waitUntil(notify.once(env, 'err:' + url.pathname, `❗ Помилка ${url.pathname}: ${notify.errText(e)}`));
    return json({ error: 'upstream', detail: String(e.message || e) }, 502);
  }
  return json({ error: 'not found' }, 404);
}
