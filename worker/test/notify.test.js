// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import { test } from 'node:test';
import assert from 'node:assert/strict';

import { send, once, duration } from '../src/notify.js';
import { step, check, CHECKS } from '../src/health.js';

const MIN = 60_000;
const TG = { TG_TOKEN: 'tok', TG_CHAT: '42' };

/** fake fetch that records Telegram calls */
function tgFetch() {
  const sent = [];
  const fn = async (url, init) => {
    sent.push({ url, body: JSON.parse(init.body) });
    return { ok: true, status: 200 };
  };
  return { fn, sent };
}

/** fake Workers KV */
function kv() {
  const m = new Map();
  return {
    m,
    async get(k) { return m.has(k) ? m.get(k) : null; },
    async put(k, v) { m.set(k, v); },
  };
}

const allOk = () => Object.fromEntries(CHECKS.map(([k]) => [k, true]));
const okBut = (key, err) => ({ ...allOk(), [key]: err });

test('no secrets: nothing is sent', async () => {
  const f = tgFetch();
  assert.equal(await send({}, 'hi', f.fn), false);
  assert.equal(f.sent.length, 0);
});

test('message goes to the chat, long text is cut', async () => {
  const f = tgFetch();
  assert.equal(await send(TG, 'x'.repeat(2000), f.fn), true);
  assert.equal(f.sent[0].body.chat_id, '42');
  assert.ok(f.sent[0].url.endsWith('/bottok/sendMessage'));
  assert.ok(f.sent[0].body.text.length <= 600);
});

test('Telegram down: send fails quietly', async () => {
  const bad = async () => { throw new Error('net'); };
  assert.equal(await send(TG, 'hi', bad), false);
});

test('once: the same error is sent once per window, also across isolates (KV)', async () => {
  const f = tgFetch();
  const env = { ...TG, STATE: kv() };
  const t = Date.now();
  assert.equal(await once(env, 'k1', 'a', 1800, t, f.fn), true);
  assert.equal(await once(env, 'k1', 'a', 1800, t + MIN, f.fn), false, 'same isolate');
  // another isolate: empty memory, but KV remembers
  env.STATE.m.set('sent:k2', '1');
  assert.equal(await once(env, 'k2', 'b', 1800, t, f.fn), false);
  assert.equal(f.sent.length, 1);
});

test('first run says monitoring is on', () => {
  const { messages } = step(null, allOk(), 0);
  assert.equal(messages.length, 1);
  assert.match(messages[0], /Моніторинг/);
});

test('one failed probe is a hiccup, two are an outage, then recovery with downtime', () => {
  let s = step(null, allOk(), 0).state;
  let r = step(s, okBut('nep:threats', 'timeout'), 5 * MIN);
  assert.deepEqual(r.messages, [], 'one failure: quiet');
  r = step(r.state, okBut('nep:threats', 'timeout'), 10 * MIN);
  assert.equal(r.messages.length, 1);
  assert.match(r.messages[0], /NEPTUN \(цілі\) не відповідає вже 5 хв\ntimeout/);
  r = step(r.state, okBut('nep:threats', 'timeout'), 15 * MIN);
  assert.deepEqual(r.messages, [], 'still down: no repeats');
  r = step(r.state, allOk(), 40 * MIN);
  assert.deepEqual(r.messages, ['✅ NEPTUN (цілі) знову працює (простій 35 хв)']);
});

test('a hiccup followed by success sends nothing', () => {
  let s = step(null, allOk(), 0).state;
  s = step(s, okBut('kps', 'x'), 5 * MIN).state;
  assert.deepEqual(step(s, allOk(), 10 * MIN).messages, []);
});

test('check: a quiet day writes nothing to KV', async () => {
  const env = { STATE: kv() };
  const fetchers = { json: async () => ({ threats: [], alerts: [] }), text: async () => '' };
  const out = [];
  await check(env, fetchers, (m) => out.push(m), 0);
  const writes = () => env.STATE.m.get('health');
  const first = writes();
  await check(env, fetchers, (m) => out.push(m), 5 * MIN);
  await check(env, fetchers, (m) => out.push(m), 10 * MIN);
  assert.equal(writes(), first);
  assert.equal(out.length, 1, 'only the "monitoring is on" message');
});

test('check: an outage of the real fetchers is reported', async () => {
  const env = { STATE: kv() };
  const down = { json: async () => { throw new Error('https://neptun.in.ua → 503'); }, text: async () => '' };
  const out = [];
  await check(env, down, (m) => out.push(m), 0);
  await check(env, down, (m) => out.push(m), 5 * MIN);
  assert.ok(out.some((m) => /NEPTUN \(цілі\) не відповідає/.test(m) && /503/.test(m)));
  assert.ok(out.some((m) => /NEPTUN \(тривоги\) не відповідає/.test(m)));
});

test('check without KV does nothing', async () => {
  assert.deepEqual(await check({}, {}, () => assert.fail('sent')), []);
});

test('duration reads naturally', () => {
  assert.equal(duration(30_000), '1 хв');
  assert.equal(duration(35 * MIN), '35 хв');
  assert.equal(duration(130 * MIN), '2 год 10 хв');
  assert.equal(duration(120 * MIN), '2 год');
  assert.equal(duration(27 * 60 * MIN), '1 дн 3 год');
});
