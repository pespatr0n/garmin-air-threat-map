// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Kyiv calendar days as UTC milliseconds, summer time included (Intl does the rules).

const DAY = 86_400_000;
let fmt;
function parts(ms) {
  fmt ??= new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Kyiv', hourCycle: 'h23',
    year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit',
  });
  const p = Object.fromEntries(fmt.formatToParts(new Date(ms)).map((x) => [x.type, +x.value]));
  return { y: p.year, m: p.month, d: p.day, h: p.hour, min: p.minute };
}

/** minutes Kyiv is ahead of UTC at this moment (120 in winter, 180 in summer) */
export function offsetMin(ms) {
  const p = parts(ms);
  return Math.round((Date.UTC(p.y, p.m - 1, p.d, p.h, p.min) - Math.floor(ms / 60_000) * 60_000) / 60_000);
}

export const hour = (ms) => parts(ms).h;

/** UTC ms of 00:00 Kyiv time on that calendar day */
export function dayStart(y, m, d) {
  const t = Date.UTC(y, m - 1, d);
  return t - offsetMin(t - offsetMin(t) * 60_000) * 60_000;
}

/** start of the Kyiv day `back` days before the one containing `ms` */
export function startOfDay(ms, back = 0) {
  const p = parts(ms);
  return dayStart(p.y, p.m, p.d - back); // Date.UTC rolls over month ends
}

/** "17.12" */
export function label(ms) {
  const p = parts(ms);
  return `${String(p.d).padStart(2, '0')}.${String(p.m).padStart(2, '0')}`;
}

/** "15.12", "15.12.2026" or "2026-12-15" → [from, to) in UTC ms, or null */
export function parseDay(s, now = Date.now()) {
  let y, m, d;
  let r = /^(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?$/.exec(s || '');
  if (r) [d, m, y] = [+r[1], +r[2], r[3] ? +r[3] : parts(now).y];
  else if ((r = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s || ''))) [y, m, d] = [+r[1], +r[2], +r[3]];
  else return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  let from = dayStart(y, m, d);
  if (!r[3] && r[0].includes('.') && from > now) from = dayStart(y - 1, m, d); // "31.12" in January
  return [from, from + DAY + (offsetMin(from) - offsetMin(from + DAY)) * 60_000];
}

export { DAY };
