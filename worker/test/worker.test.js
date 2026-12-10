// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { normalizeThreat, normalizeAlerts } from '../src/sources/neptun.js';
import { parseMessages, jetPlaces, applyJetHints, stem } from '../src/sources/kpszsu.js';
import { dedup, distKm } from '../src/dedup.js';
import { encodeThreats, encodeGeo, simplify, locate, limitPoints } from '../src/encode.js';

const T0 = Date.parse('2026-12-09T22:27:30Z');
const mk = (o) => ({
  id: o.id, kind: 'shahed', lat: o.lat, lon: o.lon, heading: o.heading ?? null, speedKmh: null,
  count: o.count ?? 1, sources: o.sources ?? 1, confidence: 'medium', updatedAt: o.at ?? T0, fixAt: o.at ?? T0,
  uncertaintyKm: o.unc ?? 10, areaOnly: !!o.areaOnly, advisory: false, place: o.place ?? '',
});

test('real case: Городня + "курсом на Лютіж" 2 km apart merge into one', () => {
  const out = dedup([
    mk({ id: 'a', lat: 51.89, lon: 31.597, heading: null, sources: 3, place: 'Городня', at: T0 - 200_000 }),
    mk({ id: 'b', lat: 51.903, lon: 31.572, heading: 271, sources: 1, unc: 25, place: 'Лютіж' }),
  ]);
  assert.equal(out.length, 1);
  assert.equal(out[0].heading, 271, 'keeps the fresh heading');
  assert.equal(out[0].sources, 3);
  assert.equal(out[0].weak, false);
});

test('real case: Ріпки + Замглай, same course 259°, merge', () => {
  const out = dedup([
    mk({ id: 'a', lat: 51.819, lon: 31.229, heading: 259, sources: 5 }),
    mk({ id: 'b', lat: 51.832, lon: 31.303, heading: 259, sources: 1 }),
  ]);
  assert.equal(out.length, 1);
});

test('opposite courses nearby stay separate', () => {
  const out = dedup([
    mk({ id: 'a', lat: 50.0, lon: 30.0, heading: 0 }),
    mk({ id: 'b', lat: 50.05, lon: 30.0, heading: 180 }),
  ]);
  assert.equal(out.length, 2);
});

test('far apart stay separate; group size keeps the max, not the sum', () => {
  const out = dedup([
    mk({ id: 'a', lat: 50.0, lon: 30.0, count: 3 }),
    mk({ id: 'b', lat: 50.02, lon: 30.0, count: 2 }),
    mk({ id: 'c', lat: 51.0, lon: 30.0 }),
  ]);
  assert.equal(out.length, 2);
  assert.equal(out.find((g) => g.merged === 2).count, 3);
});

test('different classes never merge (drone vs KAB)', () => {
  const out = dedup([mk({ id: 'a', lat: 50, lon: 30 }), { ...mk({ id: 'b', lat: 50, lon: 30 }), kind: 'kab' }]);
  assert.equal(out.length, 2);
});

test('single weak source is flagged', () => {
  const [g] = dedup([mk({ id: 'a', lat: 50, lon: 30, sources: 1, unc: 25 })]);
  assert.equal(g.weak, true);
});

test('NEPTUN normalisation', () => {
  const t = normalizeThreat({
    id: 'trk_1', type: 'uav', title: 'Група БпЛА (3+)', lat: 50, lon: 30, heading: 42, status: 'active',
    confidenceLevel: 'high', sourceCount: 3, updatedAt: '2026-12-09T22:00:00Z', uncertaintyKm: 4,
  });
  assert.equal(t.kind, 'shahed');
  assert.equal(t.count, 3);
  assert.equal(normalizeThreat({ id: 'x', status: 'resolved', lat: 1, lon: 1 }), null);
});

test('Air Force posts upgrade drones to jets by place name', () => {
  const html = `
    <div data-post="kpszsu/1"><div class="tgme_widget_message_text js-message_text" dir="auto">🏍 Чернігівщина: Реактивний БпЛА курсом на Ріпки.</div><time datetime="2026-12-09T22:24:40+00:00"></time></div>
    <div data-post="kpszsu/2"><div class="tgme_widget_message_text js-message_text" dir="auto">🏍 Полтавщина: Реактивні БпЛА курсом на Комишню/Миргород.</div><time datetime="2026-12-09T22:23:03+00:00"></time></div>
    <div data-post="kpszsu/3"><div class="tgme_widget_message_text js-message_text" dir="auto">БпЛА на Суми.</div><time datetime="2026-12-09T22:23:03+00:00"></time></div>`;
  const msgs = parseMessages(html);
  assert.equal(msgs.length, 3);
  const places = jetPlaces(msgs, T0);
  assert.ok(places.has(stem('Ріпки')));
  assert.ok(places.has(stem('Миргород')));
  assert.ok(!places.has(stem('Суми')), 'non-jet post ignored');
  const [a, b] = applyJetHints([mk({ id: 'a', lat: 51.8, lon: 31.2, place: 'Ріпки' }), mk({ id: 'b', lat: 50.9, lon: 34.8, place: 'Суми' })], places);
  assert.equal(a.kind, 'jet');
  assert.equal(b.kind, 'shahed');
});

test('real overnight snapshot: duplicates shrink, payload stays small', () => {
  const fx = JSON.parse(readFileSync(new URL('./fixtures/neptun-2026-12-10T0039.json', import.meta.url)));
  const now = fx.t * 1000;
  const threats = fx.body.threats.map((t) => normalizeThreat(t, now)).filter(Boolean);
  const groups = dedup(threats);
  assert.ok(groups.length < threats.length * 0.75, `${threats.length} → ${groups.length}`);
  const body = encodeThreats({ groups, alerts: { oblasts: ['чернігівська'], raions: [] }, lat: 51.5, lon: 31.3, r: 150, serverTime: now, attribution: 'Дані: NEPTUN' });
  const size = JSON.stringify(body).length;
  assert.ok(size < 4000, `threats payload ${size} B`);
  assert.ok(body.g.length > 0);
  assert.equal(body.ao.length, 1);
});

test('geo payload for a 100 km view fits the watch budget', () => {
  const g = encodeGeo({ lat: 50.45, lon: 30.52, r: 100 });
  const size = JSON.stringify(g).length;
  assert.ok(g.ob.length >= 2 && g.ra.length >= 5);
  // Connect IQ rejects larger responses with -402 (NETWORK_RESPONSE_TOO_LARGE); 19.6 KB failed, 13.5 KB passed
  assert.ok(size < 15000, `geo payload ${size} B`);
  assert.ok(g.c.some(([n]) => n === 'Київ'));
});

test('simplify keeps endpoints', () => {
  const s = simplify([0, 0, 1, 0, 2, 0, 3, 0, 10, 10], 0.5);
  assert.deepEqual(s.slice(0, 2), [0, 0]);
  assert.deepEqual(s.slice(-2), [10, 10]);
});

test('distKm sanity: Kyiv–Chernihiv ≈ 125 km', () => {
  const d = distKm({ lat: 50.45, lon: 30.52 }, { lat: 51.498, lon: 31.289 });
  assert.ok(d > 120 && d < 135, String(d));
});

test('locate: Kyiv centre is in Kyiv city, Bila Tserkva in Kyiv oblast', () => {
  assert.equal(locate(50.45, 30.52)?.oblast, 'м. київ');
  const bc = locate(49.81, 30.11);
  assert.equal(bc?.oblast, 'київська');
  assert.equal(bc?.raion, 'білоцерківський');
  assert.equal(locate(52.5, 20.0), null);
});

test('every fill ring sent to the watch has ≤ 64 points', () => {
  const g = encodeGeo({ lat: 50.45, lon: 30.52, r: 100 });
  for (const [, rings, fills] of [...g.ob, ...g.ra]) {
    const use = fills.length ? fills : rings;
    for (const r of use) assert.ok(r.length / 2 <= 64, `ring with ${r.length / 2} points`);
  }
  const big = Array.from({ length: 400 }, (_, i) => [Math.round(1000 * Math.cos(i / 63.66)), Math.round(1000 * Math.sin(i / 63.66))]).flat();
  assert.ok(limitPoints(big, 64).length / 2 <= 64);
});

test('each geo layer stays under the Connect IQ response limit everywhere', () => {
  for (let lat = 44.5; lat <= 52.5; lat += 1) {
    for (let lon = 22.5; lon <= 40.5; lon += 1.5) {
      for (const r of [25, 50, 100, 200]) {
        for (const layer of ['ob', 'ra']) {
          const size = JSON.stringify(encodeGeo({ lat, lon, r, layer })).length;
          assert.ok(size < 15000, `${layer} ${lat},${lon} r=${r}: ${size} B`);
        }
      }
    }
  }
});

test('alert levels: yellow is a regular alert, red is an elevated threat (KAB / missiles)', () => {
  const a = normalizeAlerts({ raions: [{ key: 'a', level: 'red' }, { key: 'b', level: 'yellow' }], oblasts: [] });
  assert.deepEqual(a.raions, ['b']);
  assert.deepEqual(a.raionsDanger, ['a']);
});

test('me: alert level where the user is (0 none, 1 yellow, 2 red)', () => {
  const kyiv = { lat: 50.45, lon: 30.52, r: 50 };
  const here = locate(50.45, 30.52);
  assert.ok(here);
  const enc = (alerts) => encodeThreats({ groups: [], alerts, ...kyiv, serverTime: Date.now(), attribution: 'x' }).me;
  assert.equal(enc({ oblasts: [], raions: [] }), 0);
  assert.equal(enc({ oblasts: [here.oblast], raions: [] }), 1);
  assert.equal(enc({ oblasts: [], raions: [], oblastsDanger: [here.oblast] }), 2);
});
