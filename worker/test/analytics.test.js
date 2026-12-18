// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import { test } from 'node:test';
import assert from 'node:assert/strict';

import worker from '../src/index.js';
import { deviceHash, appOf, statsSql, stats, report, plural } from '../src/analytics.js';
import * as kyiv from '../src/kyiv.js';
import { answer, webhookSecret } from '../src/bot.js';

const ID = 'ac915d426451c88e8ea691fa412f9af9c21b4d12';
const H = 3_600_000;

test('device id is stored only as a salted hash', async () => {
  const a = await deviceHash({ ID_SALT: 's1' }, ID);
  assert.match(a, /^[0-9a-f]{16}$/);
  assert.ok(!ID.includes(a));
  assert.equal(await deviceHash({ ID_SALT: 's1' }, ID), a, 'stable');
  assert.notEqual(await deviceHash({ ID_SALT: 's2' }, ID), a, 'salt matters');
  assert.equal(await deviceHash({}, 'bad id!'), '');
  assert.equal(await deviceHash({}, null), '');
});

test('app header', () => {
  assert.deepEqual(appOf('map/3'), ['map', '3']);
  assert.deepEqual(appOf('field/1.2'), ['field', '1.2']);
  assert.deepEqual(appOf('evil/1; DROP'), ['?', '']);
  assert.deepEqual(appOf(null), ['?', '']);
});

test('every /v1 request becomes one data point; the raw id never does', async () => {
  const points = [];
  const env = { ID_SALT: 's', AE: { writeDataPoint: (p) => points.push(p) } };
  const waits = [];
  const ctx = { waitUntil: (p) => waits.push(p) };
  const req = new Request('https://w.test/v1/geo?lat=50.45&lon=30.52&r=100&layer=ob', { headers: { 'x-app': 'map/3', 'x-dev': ID } });
  assert.equal((await worker.fetch(req, env, ctx)).status, 200);
  await Promise.all(waits);
  assert.equal(points.length, 1);
  assert.deepEqual(points[0].blobs, ['/v1/geo', 'map', '3', '2xx']);
  assert.deepEqual(points[0].doubles, [200]);
  assert.ok(!JSON.stringify(points).includes(ID));
  await worker.fetch(new Request('https://w.test/health'), env, ctx);
  await Promise.all(waits);
  assert.equal(points.length, 1, '/health is not counted');
});

test('SQL covers exactly the period', () => {
  const q = statsSql(Date.UTC(2026, 11, 16, 22), Date.UTC(2026, 11, 17, 22));
  assert.match(q.requests, /timestamp >= toDateTime\('2026-12-16 22:00:00'\) AND timestamp < toDateTime\('2026-12-17 22:00:00'\)/);
  assert.match(q.devices, /COUNT\(DISTINCT index1\)/);
});

/** fake SQL API answering both queries */
function sqlApi(reqRows, devRows, seen = []) {
  return async (url, init) => {
    seen.push({ url, auth: init.headers.Authorization, body: init.body });
    const data = init.body.includes('DISTINCT') ? devRows : reqRows;
    return { ok: true, status: 200, json: async () => ({ data }), text: async () => '' };
  };
}

test('stats add up apps, classes and devices', async () => {
  const seen = [];
  const f = sqlApi(
    [{ app: 'map', cls: '2xx', n: 900 }, { app: 'map', cls: '5xx', n: 3 }, { app: 'field', cls: '2xx', n: 280 }, { app: '?', cls: '4xx', n: 50 }],
    [{ app: 'map', n: 4 }, { app: 'field', n: 2 }],
    seen,
  );
  const s = await stats({ CF_ACCOUNT_ID: 'acc', CF_API_TOKEN: 'tok' }, 0, H, f);
  assert.equal(s.total, 1233);
  assert.equal(s.err5, 3);
  assert.equal(s.err4, 50);
  assert.deepEqual(s.apps.map, { req: 903, dev: 4 });
  assert.equal(seen[0].auth, 'Bearer tok');
  assert.ok(seen[0].url.includes('/accounts/acc/analytics_engine/sql'));
  const text = report('Вчора, 16.12', s, 1);
  assert.match(text, /мапа: 4 годинники · 903 запити/);
  assert.match(text, /Разом 1 233 запити/);
  assert.match(text, /1,2% безкоштовного ліміту|1.2% безкоштовного ліміту/);
  assert.match(text, /Помилки сервера: 3/);
});

test('Ukrainian plurals', () => {
  const w = ['запит', 'запити', 'запитів'];
  assert.deepEqual([1, 2, 5, 11, 12, 21, 22, 25, 111, 1234].map((n) => plural(n, w)),
    ['1 запит', '2 запити', '5 запитів', '11 запитів', '12 запитів', '21 запит', '22 запити', '25 запитів', '111 запитів', '1 234 запити']);
});

test('today shows the time it was asked', async () => {
  const env = { TG_CHAT: '42', CF_ACCOUNT_ID: 'a', CF_API_TOKEN: 't' };
  const f = sqlApi([{ app: 'map', cls: '2xx', n: 1 }], []);
  const t = await answer(env, { message: { chat: { id: 42 }, text: '/today' } }, Date.UTC(2026, 11, 18, 0, 14), f);
  assert.match(t, /Сьогодні, 18\.12, станом на 02:14\nмапа: 1 запит\n/);
});

test('no token: a clear error instead of a crash', async () => {
  await assert.rejects(stats({}, 0, H), /CF_API_TOKEN/);
});

test('Kyiv days: winter and summer midnight, short spring day', () => {
  assert.equal(kyiv.dayStart(2026, 12, 17), Date.UTC(2026, 11, 16, 22));
  assert.equal(kyiv.dayStart(2026, 7, 1), Date.UTC(2026, 5, 30, 21));
  const [from, to] = kyiv.parseDay('29.03.2026');
  assert.equal(to - from, 23 * H, 'clocks go forward that night');
  assert.equal(kyiv.hour(Date.UTC(2026, 11, 17, 7)), 9);
  assert.equal(kyiv.hour(Date.UTC(2026, 6, 17, 6)), 9);
  assert.equal(kyiv.label(Date.UTC(2026, 11, 16, 23)), '17.12');
  assert.equal(kyiv.parseDay('32.12'), null);
  assert.equal(kyiv.parseDay('yesterday'), null);
});

test('bot answers only the owner, and gives help for unknown commands', async () => {
  const env = { TG_CHAT: '42' };
  const msg = (chat, text) => ({ message: { chat: { id: chat }, text } });
  assert.equal(await answer(env, msg(7, '/status')), null, 'stranger');
  assert.equal(await answer(env, { edited_message: {} }), null);
  assert.match(await answer(env, msg(42, '/start')), /\/week/);
  assert.match(await answer(env, msg(42, '/status')), /Перевірок ще не було/);
  assert.match(await answer(env, msg(42, '/day')), /Вкажіть день/);
});

test('bot period commands query the right Kyiv range', async () => {
  const seen = [];
  const env = { TG_CHAT: '42', CF_ACCOUNT_ID: 'a', CF_API_TOKEN: 't' };
  const now = Date.UTC(2026, 11, 17, 10); // 12:00 Kyiv
  const f = sqlApi([{ app: 'map', cls: '2xx', n: 10 }], [{ app: 'map', n: 1 }], seen);
  const t = await answer(env, { message: { chat: { id: 42 }, text: '/yesterday@garminAlert_bot' } }, now, f);
  assert.match(t, /Вчора, 16\.12/);
  assert.match(seen[0].body, /'2026-12-15 22:00:00'.*'2026-12-16 22:00:00'/);
  const w = await answer(env, { message: { chat: { id: 42 }, text: '/week' } }, now, f);
  assert.match(w, /7 днів, 11\.12–17\.12/);
});

test('webhook refuses requests without the secret header', async () => {
  const env = { TG_TOKEN: 'tok', TG_CHAT: '42' };
  const ctx = { waitUntil() {} };
  const bad = new Request('https://w.test/tg', { method: 'POST', body: '{}' });
  assert.equal((await worker.fetch(bad, env, ctx)).status, 401);
  const good = new Request('https://w.test/tg', {
    method: 'POST', body: '{}', headers: { 'x-telegram-bot-api-secret-token': await webhookSecret(env) },
  });
  assert.equal((await worker.fetch(good, env, ctx)).status, 200);
  const setup = new Request('https://w.test/tg/setup');
  assert.equal((await worker.fetch(setup, { ...env, API_KEY: 'k' }, ctx)).status, 401);
});
