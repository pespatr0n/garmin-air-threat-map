// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Type hints from the public web preview of the Air Force channel (t.me/s/kpszsu).
// NEPTUN reports every drone as plain "БпЛА"; the Air Force posts say "Реактивний БпЛА".
// Jet drones fly ~3x faster, so the kind matters for dead reckoning on the watch.
// Only place names are extracted; message texts are not stored or forwarded.

const URL = 'https://t.me/s/kpszsu';
const WINDOW_MS = 20 * 60 * 1000;

const PLACE_RE = /(?:на|над|повз|біля|в бік|у бік)\s+([А-ЯІЇЄҐ][\p{L}'’\-]+)/gu;

/** Stem used to compare place names across inflections: "Білу Церкву" ≈ "Біла Церква". */
export function stem(word) {
  return word.toLowerCase().replace(/['’]/g, '').slice(0, 5);
}

/** Parse t.me/s HTML → [{at: ms, text}] */
export function parseMessages(html) {
  const out = [];
  const parts = html.split('data-post="');
  for (let i = 1; i < parts.length; i++) {
    const p = parts[i];
    const tm = /<time[^>]*datetime="([^"]+)"/.exec(p);
    const tx = /<div class="tgme_widget_message_text[^"]*"[^>]*>([\s\S]*?)<\/div>/.exec(p);
    if (!tm || !tx) continue;
    const text = tx[1].replace(/<br\s*\/?>/g, '\n').replace(/<[^>]+>/g, '').replace(/&#39;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, '&');
    out.push({ at: Date.parse(tm[1]), text });
  }
  return out;
}

/** Set of place stems mentioned together with jet drones in the recent window. */
export function jetPlaces(messages, now = Date.now()) {
  const set = new Set();
  for (const m of messages) {
    if (now - m.at > WINDOW_MS || !/реактивн/i.test(m.text)) continue;
    for (const match of m.text.matchAll(PLACE_RE)) set.add(stem(match[1]));
    // "курсом на Комишню/Миргород"
    for (const alt of m.text.matchAll(/\/([А-ЯІЇЄҐ][\p{L}'’\-]+)/gu)) set.add(stem(alt[1]));
  }
  return set;
}

export async function fetchJetPlaces(fetchText) {
  return jetPlaces(parseMessages(await fetchText(URL)));
}

/** Upgrade shahed → jet where the Air Force recently reported jets near that place. */
export function applyJetHints(threats, places) {
  if (!places || places.size === 0) return threats;
  return threats.map((t) =>
    t.kind === 'shahed' && t.place && places.has(stem(t.place.split(/[\s-]/)[0])) ? { ...t, kind: 'jet' } : t,
  );
}
