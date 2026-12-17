// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Telegram messages to the owner of the server.
// Secrets: TG_TOKEN (the bot's token from @BotFather) and TG_CHAT (your chat id).
// Without them nothing is sent (local dev, tests). Messages never carry coordinates or IPs.

const MAX_LEN = 600;

/** @returns {Promise<boolean>} true when Telegram accepted the message */
export async function send(env, text, fetchFn = fetch) {
  if (!env.TG_TOKEN || !env.TG_CHAT) return false;
  try {
    const r = await fetchFn(`https://api.telegram.org/bot${env.TG_TOKEN}/sendMessage`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        chat_id: env.TG_CHAT,
        text: text.length > MAX_LEN ? text.slice(0, MAX_LEN - 1) + '…' : text,
        disable_web_page_preview: true,
      }),
    });
    if (!r.ok) console.error('telegram', r.status);
    return r.ok;
  } catch (e) {
    console.error('telegram', String(e?.message || e));
    return false;
  }
}

// Cloudflare runs many isolates: memory stops one isolate from repeating itself cheaply, KV
// (STATE, when bound) stops the others. KV is read only when an error happens, not per request.
const lastSent = new Map();

/** Send `text` at most once per `everyS` seconds for the same `key`. */
export async function once(env, key, text, everyS = 1800, now = Date.now(), fetchFn = fetch) {
  const last = lastSent.get(key);
  if (last !== undefined && now - last < everyS * 1000) return false;
  lastSent.set(key, now);
  if (env.STATE) {
    const k = 'sent:' + key;
    if (await env.STATE.get(k)) return false;
    await env.STATE.put(k, '1', { expirationTtl: Math.max(60, everyS) });
  }
  return send(env, text, fetchFn);
}

/** "5 хв", "2 год 10 хв", "1 дн 3 год" */
export function duration(ms) {
  const min = Math.max(1, Math.round(ms / 60_000));
  if (min < 60) return `${min} хв`;
  const h = Math.floor(min / 60);
  if (h < 24) return min % 60 ? `${h} год ${min % 60} хв` : `${h} год`;
  return h % 24 ? `${Math.floor(h / 24)} дн ${h % 24} год` : `${Math.floor(h / 24)} дн`;
}

export const errText = (e) => String(e?.message || e).slice(0, 300);
