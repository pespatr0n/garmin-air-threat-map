// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Usage statistics in Workers Analytics Engine (binding AE, dataset airmap_requests).
// One data point per watch request, written after the answer:
//   index1  device: hash of Garmin's per-app id with the ID_SALT secret ("" when not sent)
//   blob1   path      blob2  app ("map" | "field" | "?")   blob3  app version
//   blob4   status class ("2xx", "4xx", "5xx")              double1 HTTP status
// The raw device id is never stored: it is stable across reinstalls, so it counts as personal
// data; the salted hash still counts unique watches. Cloudflare keeps these points ~3 months.
// Reading goes through the SQL API with CF_ACCOUNT_ID and CF_API_TOKEN (Account Analytics: Read).

export const DATASET = 'airmap_requests';
export const FREE_REQUESTS_PER_DAY = 100_000;

const enc = new TextEncoder();
const hex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');

/** 16 hex chars: enough to count watches, useless to identify one. */
export async function deviceHash(env, id) {
  if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{8,64}$/.test(id)) return '';
  const salt = env.ID_SALT || 'airmap';
  return hex(await crypto.subtle.digest('SHA-256', enc.encode(salt + ':' + id))).slice(0, 16);
}

/** "map/3" → ["map", "3"]; anything else → ["?", ""] */
export function appOf(header) {
  const m = /^(map|field)\/([0-9A-Za-z.\-]{1,12})$/.exec(header || '');
  return m ? [m[1], m[2]] : ['?', ''];
}

export async function record(env, request, path, status) {
  if (!env.AE) return;
  const [app, ver] = appOf(request.headers.get('x-app'));
  env.AE.writeDataPoint({
    indexes: [await deviceHash(env, request.headers.get('x-dev'))],
    blobs: [path, app, ver, `${Math.floor(status / 100)}xx`],
    doubles: [status],
  });
}

// ---- reading ----

const sqlTime = (ms) => new Date(ms).toISOString().slice(0, 19).replace('T', ' ');

export function statsSql(fromMs, toMs) {
  const where = `timestamp >= toDateTime('${sqlTime(fromMs)}') AND timestamp < toDateTime('${sqlTime(toMs)}')`;
  return {
    requests: `SELECT blob2 AS app, blob4 AS cls, SUM(_sample_interval) AS n FROM ${DATASET} WHERE ${where} GROUP BY app, cls FORMAT JSON`,
    devices: `SELECT blob2 AS app, COUNT(DISTINCT index1) AS n FROM ${DATASET} WHERE ${where} AND index1 != '' GROUP BY app FORMAT JSON`,
  };
}

export async function runSql(env, sql, fetchFn = fetch) {
  if (!env.CF_ACCOUNT_ID || !env.CF_API_TOKEN) throw new Error('немає CF_ACCOUNT_ID або CF_API_TOKEN');
  const r = await fetchFn(`https://api.cloudflare.com/client/v4/accounts/${env.CF_ACCOUNT_ID}/analytics_engine/sql`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${env.CF_API_TOKEN}` },
    body: sql,
  });
  if (!r.ok) throw new Error(`аналітика Cloudflare → ${r.status} ${(await r.text()).slice(0, 200)}`);
  return (await r.json()).data || [];
}

/** @returns {{apps: Record<string,{req:number,dev:number}>, total:number, err5:number, err4:number}} */
export async function stats(env, fromMs, toMs, fetchFn = fetch) {
  const q = statsSql(fromMs, toMs);
  const [reqRows, devRows] = await Promise.all([runSql(env, q.requests, fetchFn), runSql(env, q.devices, fetchFn)]);
  const apps = {};
  const app = (a) => (apps[a] ??= { req: 0, dev: 0 });
  let total = 0, err5 = 0, err4 = 0;
  for (const r of reqRows) {
    const n = Number(r.n) || 0;
    app(r.app).req += n;
    total += n;
    if (r.cls === '5xx') err5 += n;
    if (r.cls === '4xx') err4 += n;
  }
  for (const r of devRows) app(r.app).dev = Number(r.n) || 0;
  return { apps, total, err5, err4 };
}

const fmt = (n) => Math.round(n).toLocaleString('uk-UA').replace(/\s/g, ' ');

/** Ukrainian plural: plural(3, ['запит', 'запити', 'запитів']) → "3 запити" */
export function plural(n, [one, few, many]) {
  const k = Math.abs(Math.round(n));
  const word = k % 10 === 1 && k % 100 !== 11 ? one : k % 10 >= 2 && k % 10 <= 4 && (k % 100 < 12 || k % 100 > 14) ? few : many;
  return `${fmt(n)} ${word}`;
}
const REQ = ['запит', 'запити', 'запитів'];
const WATCH = ['годинник', 'годинники', 'годинників'];
const APP_NAMES = { map: 'мапа', field: 'поле', '?': 'старі версії' };

/** Telegram text for one period. `days` = length, for the share of the free daily limit. */
export function report(title, s, days = 1) {
  const lines = [`📊 ${title}`];
  const order = ['map', 'field', '?'].filter((a) => s.apps[a]);
  if (s.total === 0) lines.push('Запитів не було.');
  for (const a of order) {
    const { req, dev } = s.apps[a];
    lines.push(`${APP_NAMES[a]}: ${dev ? plural(dev, WATCH) + ' · ' : ''}${plural(req, REQ)}`);
  }
  if (s.total > 0) {
    const perDay = s.total / days;
    lines.push(`Разом ${plural(s.total, REQ)}` + (days > 1 ? ` (${fmt(perDay)}/добу)` : '') +
      ` · ${Math.round((perDay / FREE_REQUESTS_PER_DAY) * 1000) / 10}% безкоштовного ліміту`);
    lines.push(`Помилки сервера: ${fmt(s.err5)} · відмови (4xx): ${fmt(s.err4)}`);
  }
  return lines.join('\n');
}
