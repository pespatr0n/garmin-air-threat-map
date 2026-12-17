// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Every 5 minutes (Cron Trigger) probe the upstreams and tell the owner when one goes down or
// comes back. "Down" needs FAILS_TO_ALERT failed probes in a row, so a single hiccup pages
// nobody. State lives in KV (STATE) under "health"; it is written only when something changes.

import * as neptun from './sources/neptun.js';
import * as kpszsu from './sources/kpszsu.js';
import { duration, errText } from './notify.js';

export const FAILS_TO_ALERT = 2;

/** [key, name for people, probe] */
export const CHECKS = [
  ['nep:threats', 'NEPTUN (цілі)', (f) => neptun.fetchThreats(f.json)],
  ['nep:alerts', 'NEPTUN (тривоги)', (f) => neptun.fetchAlerts(f.json)],
  ['kps', 'Повітряні сили (типи цілей)', (f) => kpszsu.fetchJetPlaces(f.text)],
];

/**
 * Pure step: previous state + probe results → new state + messages.
 * @param {Record<string, {fails:number, down:boolean, since:number}>|null} prev  null = first run
 * @param {Record<string, true|string>} results  true = ok, string = error text
 */
export function step(prev, results, now) {
  const state = {};
  const messages = [];
  if (prev === null) messages.push('🟢 Моніторинг сервера увімкнено. Повідомлю, якщо джерело даних впаде.');
  for (const [key, name] of CHECKS) {
    const was = (prev && prev[key]) || { fails: 0, down: false, since: now };
    const r = results[key];
    if (r === true) {
      if (was.down) messages.push(`✅ ${name} знову працює (простій ${duration(now - was.since)})`);
      state[key] = { fails: 0, down: false, since: now };
    } else {
      const fails = was.fails + 1;
      const since = was.fails === 0 ? now : was.since;
      const down = was.down || fails >= FAILS_TO_ALERT;
      if (down && !was.down) messages.push(`⚠️ ${name} не відповідає вже ${duration(now - since)}\n${r}`);
      state[key] = { fails, down, since };
    }
  }
  return { state, messages };
}

/** Runs the probes; returns { key: true | error text }. */
export async function probe(fetchers) {
  const out = {};
  await Promise.all(
    CHECKS.map(async ([key, , run]) => {
      try {
        await run(fetchers);
        out[key] = true;
      } catch (e) {
        out[key] = errText(e);
      }
    }),
  );
  return out;
}

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

/** Cron entry: probe, compare with KV, send what changed. */
export async function check(env, fetchers, sendFn, now = Date.now()) {
  if (!env.STATE) return []; // without KV there is no memory between runs
  const raw = await env.STATE.get('health');
  const prev = raw ? JSON.parse(raw) : null;
  const { state, messages } = step(prev, await probe(fetchers), now);
  // keep `since` of healthy checks stable, so a quiet day writes nothing to KV
  for (const k of Object.keys(state)) {
    if (prev && prev[k] && !prev[k].down && prev[k].fails === 0 && state[k].fails === 0) state[k] = prev[k];
  }
  if (!same(prev, state)) await env.STATE.put('health', JSON.stringify(state));
  for (const m of messages) await sendFn(m);
  return messages;
}
