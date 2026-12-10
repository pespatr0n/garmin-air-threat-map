// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Compact wire format for the watch. Everything is projected to a local flat grid
// centred on the request point: x = east, y = north, unit = 0.1 km (integers).
// The watch then only scales and draws — no geodesy on the device.

import { KIND_CODE, DEFAULT_SPEED, FLAG } from './model.js';
import { OBLASTS, RAIONS, CITIES } from './geo-data.js';
import { distKm } from './dedup.js';

export const WIRE_VERSION = 2;
const UNIT_KM = 0.1;

export function projector(lat0, lon0) {
  const kx = 111.32 * Math.cos((lat0 * Math.PI) / 180);
  const ky = 110.57;
  return (lat, lon) => [Math.round(((lon - lon0) * kx) / UNIT_KM), Math.round(((lat - lat0) * ky) / UNIT_KM)];
}

/** View bbox in deg*1e4, matching geo-data bbox units. */
function viewBox(lat, lon, rKm) {
  const dLat = rKm / 110.57;
  const dLon = rKm / (111.32 * Math.cos((lat * Math.PI) / 180));
  return [(lat - dLat) * 1e4, (lon - dLon) * 1e4, (lat + dLat) * 1e4, (lon + dLon) * 1e4];
}

const intersects = (a, b) => a[0] <= b[2] && a[2] >= b[0] && a[1] <= b[3] && a[3] >= b[1];

/**
 * Threats response.
 * g item: [kind, x, y, heading(-1), speedKmh, count, fixAgeS, updAgeS, flags]
 */
export function encodeThreats({ groups, alerts, lat, lon, r, serverTime, attribution, stale = false, max = 40 }) {
  const P = projector(lat, lon);
  const me = { lat, lon };
  const now = serverTime;
  const items = groups
    .map((t) => ({ t, d: distKm(me, t) }))
    .filter(({ d }) => d <= r * 1.25)
    .sort((a, b) => a.d - b.d)
    .slice(0, max)
    .map(({ t }) => {
      const [x, y] = P(t.lat, t.lon);
      let f = 0;
      if (t.weak) f |= FLAG.WEAK;
      if (t.areaOnly) f |= FLAG.AREA_ONLY;
      if (t.advisory) f |= FLAG.ADVISORY;
      return [
        KIND_CODE[t.kind] ?? 0,
        x,
        y,
        t.heading == null || t.areaOnly ? -1 : Math.round(t.heading),
        Math.round(t.speedKmh ?? DEFAULT_SPEED[t.kind] ?? 0),
        t.count,
        Math.max(0, Math.round((now - t.fixAt) / 1000)),
        Math.max(0, Math.round((now - t.updatedAt) / 1000)),
        f,
      ];
    });

  const vb = viewBox(lat, lon, r * 1.25);
  const here = locate(lat, lon);
  const obSet = new Set(alerts.oblasts);
  const raSet = new Set(alerts.raions);
  const obPerm = new Set(alerts.oblastsDanger || []);
  const raPerm = new Set(alerts.raionsDanger || []);
  const ids = (list, set) => list.filter((o) => set.has(o.key) && intersects(o.bbox, vb)).map((o) => o.id);
  return {
    v: WIRE_VERSION,
    t: Math.round(serverTime / 1000),
    r,
    src: attribution,
    stale: stale ? 1 : 0,
    // 1 if the request point itself is under alert (its raion or its whole oblast)
    // alert where the user is: 0 none, 1 yellow (regular), 2 red (KAB / missiles / ballistic)
    me: !here ? 0
      : raPerm.has(here.raion) || obPerm.has(here.oblast) ? 2
      : raSet.has(here.raion) || obSet.has(here.oblast) ? 1 : 0,
    ao: ids(OBLASTS, obSet),
    ar: ids(RAIONS, raSet),
    // red level: elevated threat (KAB / missiles / ballistic), drawn red
    aoP: ids(OBLASTS, obPerm),
    arP: ids(RAIONS, raPerm),
    g: items,
  };
}

function inRing(ring, la, lo) {
  let inside = false;
  for (let i = 0, j = ring.length - 2; i < ring.length; j = i, i += 2) {
    const yi = ring[i], xi = ring[i + 1], yj = ring[j], xj = ring[j + 1];
    if (yi > la !== yj > la && lo < ((xj - xi) * (la - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

// Holes are dropped from geo-data, so Kyiv oblast also "contains" Kyiv city: prefer the smallest match.
function findIn(list, la, lo) {
  const area = (o) => (o.bbox[2] - o.bbox[0]) * (o.bbox[3] - o.bbox[1]);
  return list
    .filter((o) => la >= o.bbox[0] && la <= o.bbox[2] && lo >= o.bbox[1] && lo <= o.bbox[3] && o.rings.some((r) => inRing(r, la, lo)))
    .sort((a, b) => area(a) - area(b))[0];
}

/** Which raion / oblast contains the point (keys), or null outside Ukraine. */
export function locate(lat, lon) {
  const la = lat * 1e4, lo = lon * 1e4;
  const ra = findIn(RAIONS, la, lo);
  const ob = findIn(OBLASTS, la, lo);
  if (!ra && !ob) return null;
  return { raion: ra?.key, oblast: ob?.key };
}

/** Douglas–Peucker on a flat [x,y,x,y...] int array. */
export function simplify(flat, tol) {
  const n = flat.length / 2;
  if (n < 4) return flat;
  const keep = new Uint8Array(n);
  keep[0] = keep[n - 1] = 1;
  const stack = [[0, n - 1]];
  while (stack.length) {
    const [a, b] = stack.pop();
    const ax = flat[2 * a], ay = flat[2 * a + 1], bx = flat[2 * b], by = flat[2 * b + 1];
    const dx = bx - ax, dy = by - ay;
    const L = Math.hypot(dx, dy) || 1e-9;
    let best = 0, idx = -1;
    for (let i = a + 1; i < b; i++) {
      const px = flat[2 * i], py = flat[2 * i + 1];
      const d = dx || dy ? Math.abs(dy * px - dx * py + bx * ay - by * ax) / L : Math.hypot(px - ax, py - ay);
      if (d > best) { best = d; idx = i; }
    }
    if (best > tol) { keep[idx] = 1; stack.push([a, idx], [idx, b]); }
  }
  const out = [];
  for (let i = 0; i < n; i++) if (keep[i]) out.push(flat[2 * i], flat[2 * i + 1]);
  return out;
}

/** Sutherland–Hodgman clip of a closed flat ring to the square [-h, h]². */
export function clipSquare(flat, h) {
  let pts = [];
  for (let i = 0; i < flat.length; i += 2) pts.push([flat[i], flat[i + 1]]);
  const edges = [
    (p) => p[0] >= -h, (p) => p[0] <= h, (p) => p[1] >= -h, (p) => p[1] <= h,
  ];
  const cut = [
    (a, b) => [-h, a[1] + ((b[1] - a[1]) * (-h - a[0])) / (b[0] - a[0])],
    (a, b) => [h, a[1] + ((b[1] - a[1]) * (h - a[0])) / (b[0] - a[0])],
    (a, b) => [a[0] + ((b[0] - a[0]) * (-h - a[1])) / (b[1] - a[1]), -h],
    (a, b) => [a[0] + ((b[0] - a[0]) * (h - a[1])) / (b[1] - a[1]), h],
  ];
  for (let e = 0; e < 4 && pts.length; e++) {
    const inside = edges[e];
    const out = [];
    for (let i = 0; i < pts.length; i++) {
      const cur = pts[i], prev = pts[(i + pts.length - 1) % pts.length];
      const ci = inside(cur), pi = inside(prev);
      if (ci) {
        if (!pi) out.push(cut[e](prev, cur));
        out.push(cur);
      } else if (pi) out.push(cut[e](prev, cur));
    }
    pts = out;
  }
  return pts.flatMap((p) => [Math.round(p[0]), Math.round(p[1])]);
}

/** Delta encoding: first point absolute, then differences — roughly halves the JSON. */
export function deltaEncode(flat) {
  const out = flat.slice(0, 2);
  for (let i = 2; i < flat.length; i++) out.push(flat[i] - flat[i - 2]);
  return out;
}

/** Simplify with growing tolerance until the ring has ≤ max points (fillPolygon limit on watches). */
export function limitPoints(flat, max, tol = 2) {
  let s = flat;
  while (s.length / 2 > max) {
    s = simplify(flat, tol);
    tol *= 1.5;
  }
  return s;
}

export const FILL_MAX_POINTS = 64;

/** → [strokeRings, fillRings]; fillRings is [] when the stroke rings are already fillable. */
function projectRings(item, P, tol, half, fillOnly = false, fillMax = FILL_MAX_POINTS) {
  const rings = [];
  const fills = [];
  let needFill = false;
  for (const ring of item.rings) {
    const flat = [];
    for (let i = 0; i < ring.length; i += 2) flat.push(...P(ring[i] / 1e4, ring[i + 1] / 1e4));
    const s = clipSquare(simplify(flat, tol), half);
    if (s.length < 6) continue;
    const f = limitPoints(s, fillMax);
    if (fillOnly) {
      rings.push(deltaEncode(f)); // thin dim raion lines: the fill outline is detailed enough
      continue;
    }
    if (f !== s) needFill = true;
    rings.push(deltaEncode(s));
    fills.push(deltaEncode(f));
  }
  return [rings, needFill ? fills : []];
}

/**
 * Static geometry for the view (cache on the watch; refetch only after moving far).
 * Rings are clipped to a square slightly larger than the view and delta-encoded.
 * ob / ra item: [id, [ring, ...], [fillRing, ...]]   ring = [x0,y0,dx1,dy1,dx2,dy2,...]
 * fillRings (≤ 64 points each) are present only when a stroke ring is longer than that.
 * c item: [name, x, y]
 * @param {number} px  screen diameter in pixels, used to pick simplification tolerance
 * @param {'all'|'ob'|'ra'} layer  the watch fetches 'ob' and 'ra' separately to stay under the response limit
 */
export function encodeGeo({ lat, lon, r, px = 454, raions = true, layer = 'all' }) {
  const P = projector(lat, lon);
  const vb = viewBox(lat, lon, r * 1.3);
  const half = Math.round((r * 1.3) / UNIT_KM);
  const kmPerPx = (2 * r) / px;
  const tol = Math.max(1, ((r > 100 ? 2.5 : 1.5) * kmPerPx) / UNIT_KM); // ~1.5 px, coarser for wide views
  // wide views: raions are only filled (never stroked), so they can be much coarser
  const raFillMax = r > 100 ? 18 : FILL_MAX_POINTS;
  const pick = (list, fillOnly, fillMax) =>
    list
      .filter((o) => intersects(o.bbox, vb))
      .map((o) => [o.id, ...projectRings(o, P, tol, half, fillOnly, fillMax)])
      .filter((x) => x[1].length > 0);
  return {
    v: WIRE_VERSION,
    r,
    lat: Math.round(lat * 1e4),
    lon: Math.round(lon * 1e4),
    ob: layer === 'ra' ? [] : pick(OBLASTS, false, FILL_MAX_POINTS),
    ra: raions && layer !== 'ob' ? pick(RAIONS, true, raFillMax) : [],
    c: CITIES.filter(([, a, o]) => a >= vb[0] && a <= vb[2] && o >= vb[1] && o <= vb[3]).map(([n, a, o]) => [n, ...P(a / 1e4, o / 1e4)]),
  };
}
