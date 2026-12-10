// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Merge duplicate tracks. Aggregators turn one drone into several tracks when channels
// name different villages ("над Городнею", "курсом на Лютіж"). Overnight data showed
// up to 2x duplicates at peak. We merge same-class tracks that are close and fly
// roughly the same way, and keep the largest reported group size — so a real group
// of three is shown as "×3", not hidden.

export const DEFAULTS = { maxKm: 15, maxHeadingDiff: 45, weakUncertaintyKm: 25 };

const R = 6371;
export function distKm(a, b) {
  const toR = Math.PI / 180;
  const dLat = (b.lat - a.lat) * toR;
  const dLon = (b.lon - a.lon) * toR;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * toR) * Math.cos(b.lat * toR) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

export function headingDiff(a, b) {
  if (a == null || b == null) return 0; // unknown heading never blocks a merge
  const d = Math.abs(a - b) % 360;
  return Math.min(d, 360 - d);
}

/** Drones of any flavour are one class: a jet hint on one track must not split a group. */
function cls(kind) {
  return kind === 'shahed' || kind === 'jet' || kind === 'recon' ? 'drone' : kind;
}

/**
 * @param {import('./model.js').Threat[]} threats
 * @returns {(import('./model.js').Threat & {merged:number, weak:boolean})[]}
 */
export function dedup(threats, opts = DEFAULTS) {
  const o = { ...DEFAULTS, ...opts };
  const pts = threats.filter((t) => !t.areaOnly);
  const area = threats.filter((t) => t.areaOnly);

  const parent = pts.map((_, i) => i);
  const find = (x) => {
    while (parent[x] !== x) x = parent[x] = parent[parent[x]];
    return x;
  };
  for (let i = 0; i < pts.length; i++) {
    for (let j = i + 1; j < pts.length; j++) {
      const a = pts[i], b = pts[j];
      if (cls(a.kind) !== cls(b.kind)) continue;
      if (distKm(a, b) > o.maxKm) continue;
      if (headingDiff(a.heading, b.heading) > o.maxHeadingDiff) continue;
      parent[find(i)] = find(j);
    }
  }

  const groups = new Map();
  pts.forEach((t, i) => {
    const r = find(i);
    if (!groups.has(r)) groups.set(r, []);
    groups.get(r).push(t);
  });

  const out = [];
  for (const g of groups.values()) {
    g.sort((a, b) => b.updatedAt - a.updatedAt);
    const head = g[0];
    // freshest track that still knows where it is heading
    const withHeading = g.find((t) => t.heading != null);
    const sources = Math.max(...g.map((t) => t.sources));
    const uncertaintyKm = Math.min(...g.map((t) => t.uncertaintyKm));
    out.push({
      ...head,
      kind: g.some((t) => t.kind === 'jet') ? 'jet' : head.kind,
      heading: head.heading ?? withHeading?.heading ?? null,
      speedKmh: head.speedKmh ?? withHeading?.speedKmh ?? null,
      count: Math.max(...g.map((t) => t.count)),
      sources,
      uncertaintyKm,
      merged: g.length,
      weak: sources <= 1 && uncertaintyKm >= o.weakUncertaintyKm,
    });
  }
  for (const t of area) out.push({ ...t, merged: 1, weak: true });
  return out;
}
