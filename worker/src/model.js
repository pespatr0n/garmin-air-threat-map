// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Source-independent data model. Every source adapter (NEPTUN, KONTUR, official API, ...)
// converts its own payload into these shapes; nothing downstream knows where data came from.

/**
 * @typedef {Object} Threat
 * @property {string}  id
 * @property {Kind}    kind
 * @property {number}  lat
 * @property {number}  lon
 * @property {?number} heading       degrees, 0 = north; null if unknown
 * @property {?number} speedKmh      reported speed; null → use DEFAULT_SPEED[kind]
 * @property {number}  count         group size (≥1)
 * @property {number}  sources       independent confirmations
 * @property {'low'|'medium'|'high'} confidence
 * @property {number}  updatedAt     ms epoch of last report
 * @property {number}  fixAt         ms epoch the position refers to (dead-reckoning anchor)
 * @property {number}  uncertaintyKm
 * @property {boolean} areaOnly      only a region is known: never draw as a point
 * @property {boolean} advisory      informational (e.g. MiG-31K take-off), not a shelter signal
 * @property {string}  place         locality name, for labels and cross-source matching
 */

/**
 * @typedef {Object} Alerts
 * @property {string[]} oblasts   oblast keys under alert (geo-data OBLASTS[].key)
 * @property {string[]} raions    raion keys under alert  (geo-data RAIONS[].key)
 * @property {string[]} [oblastsDanger]  elevated threat: KAB / missiles / ballistic
 * @property {string[]} [raionsDanger]   elevated threat: KAB / missiles / ballistic
 */

/** @typedef {'unknown'|'shahed'|'jet'|'missile'|'ballistic'|'kab'|'recon'|'fpv'|'aircraft'} Kind */

/** Wire codes for the watch — append only, never renumber. */
export const KIND_CODE = {
  unknown: 0, shahed: 1, jet: 2, missile: 3, ballistic: 4, kab: 5, recon: 6, fpv: 7, aircraft: 8,
};

/** km/h used for dead reckoning when the source gives no speed. */
export const DEFAULT_SPEED = {
  unknown: 0, shahed: 170, jet: 450, missile: 750, ballistic: 0, kab: 0, recon: 120, fpv: 0, aircraft: 0,
};

/** Wire flags. */
export const FLAG = { WEAK: 1, AREA_ONLY: 2, ADVISORY: 4 };
