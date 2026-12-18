// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Threat maths shared by the map app and the activity data field.
// Wire item g = [kind, x, y, heading(-1), speedKmh, count, fixAgeS, updAgeS, flags], x/y in 0.1 km
// east/north of the request point (tLat, tLon).
import Toybox.Lang;
import Toybox.Math;

module Threats {
    const COURSE_MAX_S = 600;        // the field's dashed course line stops at 10 min of flight
    const APPROACH_DEG = 35;         // heading within ±35° of the bearing to the user = "flying at you"

    function kx(lat0 as Float) as Float { return 1113.2 * Math.cos(Math.toRadians(lat0)); }

    // Targets stay where they were last reported: a drone near a city circles and turns, so
    // a position moved along an old course would be a guess shown as a fact.
    // [kind, dx, dy, heading, count, flags, distKm, approaching, ageS, speedKmh],
    // dx/dy in 0.1 km from the user, ageS = seconds since that position was reported
    function project(g as Array?, tLat as Float, tLon as Float, lat as Float, lon as Float, sinceS as Float) as Array {
        var out = [];
        if (g == null) { return out; }
        var ux = (lon - tLon) * kx(tLat), uy = (lat - tLat) * 1105.7;
        for (var i = 0; i < g.size(); i++) {
            var t = g[i] as Array<Number>;
            var h = t[3];
            var dx = t[1].toFloat() - ux, dy = t[2].toFloat() - uy;
            var dist = Math.sqrt(dx * dx + dy * dy) / 10.0;
            var appr = false;
            if (h >= 0) {
                var b = Math.toDegrees(Math.atan2(-dx, -dy)); // bearing from target to user
                var diff = (b - h).abs().toNumber() % 360;
                if (diff > 180) { diff = 360 - diff; }
                appr = diff < APPROACH_DEG;
            }
            out.add([t[0], dx, dy, h, t[5], t[8], dist, appr, t[6] + sinceS.toNumber(), t[4]]);
        }
        return out;
    }

    // how far (0.1 km) the target could have flown along its course since it was reported,
    // at most COURSE_MAX_S; 0 without a course. For drawing only.
    function courseLen(t as Array) as Float {
        var h = t[3] as Number, spd = t[9] as Number;
        if (h < 0 || spd <= 0) { return 0.0; }
        var e = t[8] as Number;
        if (e > COURSE_MAX_S) { e = COURSE_MAX_S; }
        return spd * e / 360.0;
    }

    // age of a report: "щойно", "3 хв", "2 год"
    function age(s as Number) as String {
        if (s < 60) { return "щойно"; }
        if (s < 3600) { return (s / 60) + " хв"; }
        return (s / 3600) + " год";
    }

    // nearest confirmed target (ignores weak, advisory and area-only)
    function nearest(ts as Array) as Array? {
        var best = null;
        for (var i = 0; i < ts.size(); i++) {
            var t = ts[i] as Array;
            if (((t[5] as Number) & (Kinds.FLAG_WEAK | Kinds.FLAG_ADVISORY | Kinds.FLAG_AREA)) != 0) { continue; }
            if (best == null || (t[6] as Float) < ((best as Array)[6] as Float)) { best = t; }
        }
        return best;
    }

    function compass(dx as Float, dy as Float) as String {
        var names = ["Пн", "ПнСх", "Сх", "ПдСх", "Пд", "ПдЗх", "Зх", "ПнЗх"];
        var a = Math.toDegrees(Math.atan2(dx, dy));
        if (a < 0) { a += 360; }
        return names[((a + 22.5) / 45).toNumber() % 8];
    }
}
