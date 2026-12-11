// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Unit tests for the anti-spoofing rules (run: monkeyc -t …, then monkeydo … -t).
import Toybox.Lang;
import Toybox.Test;

(:test)
module LocFilterTest {
    const KYIV_LA = 50.45, KYIV_LO = 30.523;
    const T0 = 1000000;

    function fresh() as LocFilter {
        var f = new LocFilter();
        f.goodT = -1; f.rawT = -1; f.jumpT = -1; f.savedT = 99999999;   // ignore Storage
        f.feed(KYIV_LA, KYIV_LO, T0);
        return f;
    }

    (:test)
    function longSpoofToKharkivNeverAccepted(logger as Logger) as Boolean {
        var f = fresh();
        for (var t = 1; t <= 3 * 3600; t += 5) {      // 3 h of fixes every 5 s
            f.feed(49.994, 36.23, T0 + t);
            if (f.why.equals("")) { logger.debug("accepted at " + t); return false; }
        }
        return true;
    }

    (:test)
    function longSpoofToNearbyTownNeverAccepted(logger as Logger) as Boolean {
        var f = fresh();
        for (var t = 1; t <= 3600; t += 5) {          // Бровари-ish, 30 km, for 1 h
            f.feed(50.511, 30.95, T0 + t);
            if (f.why.equals("")) { logger.debug("accepted at " + t); return false; }
        }
        return true;
    }

    (:test)
    function runningIsAccepted(logger as Logger) as Boolean {
        var f = fresh();
        for (var t = 1; t <= 600; t++) {               // 12 km/h north for 10 min
            f.feed(KYIV_LA + t * 0.00003, KYIV_LO, T0 + t);
            if (!f.why.equals("")) { logger.debug("rejected at " + t); return false; }
        }
        return true;
    }

    (:test)
    function travelAfterPauseIsAccepted(logger as Logger) as Boolean {
        var f = fresh();
        f.feed(49.839, 24.03, T0 + 3 * 3600);          // Lviv, 470 km, after 3 h without GPS
        return f.why.equals("");
    }

    (:test)
    function tooFastAfterPauseIsRejected(logger as Logger) as Boolean {
        var f = fresh();
        f.feed(49.839, 24.03, T0 + 3600);              // Lviv after only 1 h
        return f.why.equals("стрибок GPS");
    }

    (:test)
    function spoofEndsWhenBackNearby(logger as Logger) as Boolean {
        var f = fresh();
        for (var t = 1; t <= 1200; t += 5) { f.feed(49.994, 36.23, T0 + t); }
        f.feed(KYIV_LA + 0.03, KYIV_LO, T0 + 1205);    // real fix 3 km away
        return f.why.equals("");
    }

    (:test)
    function limaUsesLastFixThenHome(logger as Logger) as Boolean {
        var f = fresh();
        var home = ["Житомир", 50.254, 28.658];
        f.feed(-12.05, -77.04, T0 + 10);
        f.pickAt(LocFilter.AUTO, home, T0 + 10);
        if (!f.fromLast || f.lat != KYIV_LA.toFloat() || !f.note.equals("GPS поза Україною")) { return false; }
        f.feed(-12.05, -77.04, T0 + 2000);
        f.pickAt(LocFilter.AUTO, home, T0 + 2000);   // last trusted fix is now 33 min old
        return !f.fromLast && !f.fromGps && f.lat == 50.254.toFloat();
    }

    (:test)
    function askAfterAMinuteAndTrust(logger as Logger) as Boolean {
        var f = fresh();
        f.feed(49.994, 36.23, T0 + 5);
        if (f.jumpToAskAt(T0 + 30)) { return false; }
        f.feed(49.994, 36.23, T0 + 70);
        if (!f.jumpToAskAt(T0 + 70)) { return false; }
        f.trustAt(T0 + 70);
        f.pickAt(LocFilter.AUTO, ["Дім", 50.0, 30.0], T0 + 71);
        return f.fromGps && f.lat == 49.994.toFloat() && !f.jumpToAskAt(T0 + 71);
    }
}
