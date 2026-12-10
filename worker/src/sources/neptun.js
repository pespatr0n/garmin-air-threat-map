// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Adapter: NEPTUN public API (https://neptun.in.ua/developers).
// Terms: free, no key; poll ≤ 1 request / 5 s; attribution "Дані: NEPTUN" required.

const BASE = 'https://neptun.in.ua';

const KIND = {
  uav: 'shahed', recon: 'recon', missile: 'missile', ballistic: 'ballistic',
  kab: 'kab', fpv: 'fpv', mig31k: 'aircraft', unknown: 'unknown',
};

export const attribution = 'Дані: NEPTUN';

const ms = (s) => (s ? Date.parse(s) : NaN);

/** @returns {import('../model.js').Threat|null} */
export function normalizeThreat(t, now = Date.now()) {
  if (!t || t.status !== 'active') return null;
  if (typeof t.lat !== 'number' || typeof t.lon !== 'number') return null;
  const updatedAt = ms(t.updatedAt) || now;
  const heading = typeof t.heading === 'number' ? t.heading
    : typeof t.velocity?.bearingDeg === 'number' ? t.velocity.bearingDeg : null;
  const title = (t.title || '') + ' ' + (t.explanationShort || '');
  let kind = KIND[t.type] || 'unknown';
  if (kind === 'shahed' && /реактивн/i.test(title)) kind = 'jet';
  const groupMatch = /\((\d+)\+\)/.exec(t.title || '');
  return {
    id: 'nep:' + t.id,
    kind,
    lat: t.lat,
    lon: t.lon,
    heading,
    speedKmh: typeof t.velocity?.speedKmh === 'number' ? t.velocity.speedKmh : null,
    count: Math.max(1, t.count || 0, groupMatch ? +groupMatch[1] : 0),
    sources: t.sourceCount || 1,
    confidence: t.confidenceLevel || 'medium',
    updatedAt,
    fixAt: ms(t.confirmedAt) || updatedAt,
    uncertaintyKm: t.uncertaintyKm ?? 10,
    areaOnly: !!t.areaOnly,
    advisory: !!t.advisory,
    place: t.locality || '',
  };
}

/** @returns {import('../model.js').Alerts} */
// level "yellow" = a regular air-raid alert (amber on the official map);
// level "red" = permanent alert: occupied / front-line areas (Crimea, Luhansk, Bakhmut... since 2022).
// Verified on the 2026-12-10 overnight recording: every regular alert was yellow.
export function normalizeAlerts(a) {
  const pick = (list, red) => (list || []).filter((x) => (x.level === 'red') === red).map((x) => x.key);
  return {
    oblasts: pick(a?.oblasts, false),
    raions: pick(a?.raions, false),
    oblastsPermanent: pick(a?.oblasts, true),
    raionsPermanent: pick(a?.raions, true),
  };
}

export async function fetchThreats(fetchJson) {
  const body = await fetchJson(BASE + '/api/v1/threats');
  const now = Date.now();
  return {
    serverTime: ms(body.serverTime) || now,
    threats: (body.threats || []).map((t) => normalizeThreat(t, now)).filter(Boolean),
  };
}

export async function fetchAlerts(fetchJson) {
  return normalizeAlerts(await fetchJson(BASE + '/api/v1/alerts'));
}
