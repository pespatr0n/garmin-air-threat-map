// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Telegram bot commands for the owner: statistics on demand and the state of the sources.
// Telegram calls POST /tg (webhook) with a secret header derived from TG_TOKEN; the bot answers
// only in TG_CHAT, everyone else is ignored. GET /tg/setup (with the API key) registers it.

import * as analytics from './analytics.js';
import * as kyiv from './kyiv.js';
import { CHECKS } from './health.js';
import { errText } from './notify.js';

const enc = new TextEncoder();

/** secret Telegram sends back in X-Telegram-Bot-Api-Secret-Token */
export async function webhookSecret(env) {
  const h = await crypto.subtle.digest('SHA-256', enc.encode('webhook:' + env.TG_TOKEN));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, '0')).join('').slice(0, 32);
}

export const COMMANDS = [
  ['today', 'Сьогодні'],
  ['yesterday', 'Вчора'],
  ['week', 'Останні 7 днів'],
  ['month', 'Останні 30 днів'],
  ['day', 'Конкретний день: /day 15.12'],
  ['status', 'Стан джерел даних'],
];

const HELP =
  'Команди:\n' + COMMANDS.map(([c, d]) => `/${c} — ${d}`).join('\n') +
  '\n\nСтатистика зберігається ~3 місяці.';

/** the text the bot should answer, or null to stay silent */
export async function answer(env, update, now = Date.now(), fetchFn = fetch) {
  const msg = update?.message;
  if (!msg || typeof msg.text !== 'string' || String(msg.chat?.id) !== String(env.TG_CHAT)) return null;
  const [first, arg] = msg.text.trim().split(/\s+/);
  const cmd = first.replace(/^\//, '').replace(/@.*$/, '').toLowerCase();

  const period = async (title, from, to, days) => {
    try {
      return analytics.report(title, await analytics.stats(env, from, to, fetchFn), days);
    } catch (e) {
      return `❗ Не вдалося отримати статистику: ${errText(e)}`;
    }
  };
  const today = kyiv.startOfDay(now);
  switch (cmd) {
    case 'today':
      return period(`Сьогодні, ${kyiv.label(now)} (до ${String(kyiv.hour(now)).padStart(2, '0')}:00+)`, today, now, 1);
    case 'yesterday': {
      const from = kyiv.startOfDay(now, 1);
      return period(`Вчора, ${kyiv.label(from)}`, from, today, 1);
    }
    case 'week':
      return period(`7 днів, ${kyiv.label(kyiv.startOfDay(now, 6))}–${kyiv.label(now)}`, kyiv.startOfDay(now, 6), now, 7);
    case 'month':
      return period(`30 днів, ${kyiv.label(kyiv.startOfDay(now, 29))}–${kyiv.label(now)}`, kyiv.startOfDay(now, 29), now, 30);
    case 'day': {
      const r = kyiv.parseDay(arg, now);
      if (!r) return 'Вкажіть день: /day 15.12 або /day 15.12.2026';
      if (r[0] > now) return 'Цей день ще не настав.';
      return period(`День ${kyiv.label(r[0])}`, r[0], Math.min(r[1], now), 1);
    }
    case 'status':
      return status(env, now);
    default:
      return HELP;
  }
}

export async function status(env, now = Date.now()) {
  const raw = env.STATE ? await env.STATE.get('health') : null;
  if (!raw) return 'Перевірок ще не було.';
  const h = JSON.parse(raw);
  return CHECKS.map(([key, name]) => {
    const s = h[key];
    if (!s) return `❔ ${name}: невідомо`;
    if (s.down) return `⚠️ ${name}: не відповідає з ${kyiv.label(s.since)} ${clock(s.since)}`;
    if (s.fails > 0) return `🟡 ${name}: один збій, перевіряю`;
    return `✅ ${name}: працює`;
  }).join('\n');
}

const clock = (ms) => `${String(kyiv.hour(ms)).padStart(2, '0')}:${String(new Date(ms + kyiv.offsetMin(ms) * 60_000).getUTCMinutes()).padStart(2, '0')}`;

async function tg(env, method, body, fetchFn) {
  const r = await fetchFn(`https://api.telegram.org/bot${env.TG_TOKEN}/${method}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
  return r.json();
}

/** register the webhook and the command menu; returns Telegram's answers */
export async function setup(env, origin, fetchFn = fetch) {
  return {
    webhook: await tg(env, 'setWebhook', {
      url: origin + '/tg',
      secret_token: await webhookSecret(env),
      allowed_updates: ['message'],
      drop_pending_updates: true,
    }, fetchFn),
    commands: await tg(env, 'setMyCommands', { commands: COMMANDS.map(([command, description]) => ({ command, description })) }, fetchFn),
  };
}
