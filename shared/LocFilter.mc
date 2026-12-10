// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// GPS with anti-spoofing and a home fallback, shared by the map app and the data field.
// GPS in Ukraine is often spoofed (fixes in Lima, Moscow, the sea…). A fix is trusted only if it is
// inside Ukraine and did not jump faster than an airliner from the previous trusted fix.
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

class LocFilter {
    static const AUTO = 0;    // GPS when it looks real, otherwise home
    static const GPS = 1;     // always GPS (still home if GPS is outside Ukraine — the server can't serve it)
    static const HOME = 2;    // always home
    const MAX_KMH = 1000;
    const FRESH_MS = 120000;

    var rawLat = 0.0, rawLon = 0.0, rawMs = -1;     // last fix of any kind
    var goodLat = 0.0, goodLon = 0.0, goodMs = -1;  // last fix that passed the checks
    var why = "немає GPS";                          // why the last fix was rejected ("" = accepted)

    // result of pick(): effective position
    var lat = 50.45, lon = 30.523;
    var fromGps = false;
    var note = "";            // why home is used although the mode allows GPS

    function initialize() {}

    static function inUkraine(la as Float, lo as Float) as Boolean {
        return la >= 44.3 && la <= 52.4 && lo >= 22.1 && lo <= 40.3;
    }

    static function distKm(la1 as Float, lo1 as Float, la2 as Float, lo2 as Float) as Float {
        var dx = (lo1 - lo2) * 111.32 * Math.cos(Math.toRadians((la1 + la2) / 2));
        var dy = (la1 - la2) * 110.57;
        return Math.sqrt(dx * dx + dy * dy).toFloat();
    }

    // feed a Position.Location with its quality and timestamp (when may be null)
    function onFix(p as Position.Location?, quality, when as Time.Moment?) as Void {
        if (p == null || quality == null || quality < Position.QUALITY_LAST_KNOWN) { return; }
        // a last-known fix from long ago must not look fresh just because it is polled again
        if (quality == Position.QUALITY_LAST_KNOWN && when != null
            && Time.now().subtract(when).value() > FRESH_MS / 1000) { return; }
        var d = p.toDegrees();
        var la = d[0].toFloat(), lo = d[1].toFloat();
        var now = System.getTimer();
        rawLat = la; rawLon = lo; rawMs = now;
        if (!inUkraine(la, lo)) {
            why = "GPS поза Україною";
        } else if (goodMs >= 0 && now - goodMs < 600000
                   && distKm(la, lo, goodLat, goodLon) > MAX_KMH * ((now - goodMs) / 3600000.0) + 2) {
            why = "стрибок GPS";
        } else {
            goodLat = la; goodLon = lo; goodMs = now;
            why = "";
        }
    }

    // home = [name, lat, lon]
    function pick(mode as Number, home as Array) as Void {
        var now = System.getTimer();
        var useGps = false;
        if (mode == AUTO) {
            useGps = goodMs >= 0 && now - goodMs < FRESH_MS && why.equals("");
        } else if (mode == GPS) {
            useGps = rawMs >= 0 && now - rawMs < FRESH_MS && inUkraine(rawLat, rawLon);
        }
        if (useGps) {
            lat = (mode == GPS) ? rawLat : goodLat;
            lon = (mode == GPS) ? rawLon : goodLon;
            fromGps = true;
            note = "";
        } else {
            lat = (home[1] as Numeric).toFloat();
            lon = (home[2] as Numeric).toFloat();
            fromGps = false;
            if (mode == HOME) {
                note = "";
            } else if (rawMs < 0 || now - rawMs >= FRESH_MS || why.equals("")) {
                note = "немає GPS";
            } else {
                note = why;
            }
        }
    }

    function trustedFresh() as Boolean {
        return goodMs >= 0 && System.getTimer() - goodMs < FRESH_MS;
    }
}
