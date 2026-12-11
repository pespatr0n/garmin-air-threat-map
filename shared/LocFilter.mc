// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// GPS with anti-spoofing and a home fallback, shared by the map app and the data field.
// GPS in Ukraine is often spoofed (fixes in Lima, Moscow, a neighbouring city…). Rules:
//  - a fix outside Ukraine is never used;
//  - a fix must be reachable from the last trusted one at ground speed (no civil flights in Ukraine);
//  - a jump inside an unbroken stream of fixes is spoofing for as long as it lasts: the stream
//    never paused, so you did not travel there. Only a pause in GPS (watch off, no signal) gives
//    time to have travelled, and only at ground speed;
//  - the map app may ask "are you there?" and trust() the fix; the data field cannot ask.
// The last trusted fix is kept in Storage, so the check also works right after start.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;

class LocFilter {
    static const AUTO = 0;    // GPS when it looks real, otherwise last trusted fix or home
    static const GPS = 1;     // always GPS (still home if GPS is outside Ukraine — the server can't serve it)
    static const HOME = 2;    // always home
    const MAX_KMH = 200;      // fastest ground travel (car / train)
    const SLACK_KM = 2;       // GPS noise
    const RECOVER_KM = 20;    // while a jump lasts, only fixes this close to the trusted one end it
    const GAP_S = 300;        // no fix for this long = a real pause in GPS
    const FRESH_S = 120;      // older fixes are not "current"
    const LAST_S = 1800;      // AUTO uses the last trusted fix instead of home for this long
    const ASK_AFTER_S = 60;   // a jump must last this long before the map asks about it

    // every times below are Time.now().value() seconds (survive restarts, unlike System.getTimer)
    var rawLat = 0.0, rawLon = 0.0, rawT = -1;      // last fix of any kind
    var goodLat = 0.0, goodLon = 0.0, goodT = -1;   // last fix that passed the checks
    var why = "немає GPS";      // why the last fix was rejected ("" = accepted)
    var jumpT = -1;             // since when fixes inside Ukraine are being rejected as a jump
    var savedT = -1;            // when good* was last written to Storage

    // result of pick(): effective position
    var lat = 50.45, lon = 30.523;
    var fromGps = false;        // current GPS fix
    var fromLast = false;       // last trusted GPS fix (GPS currently rejected)
    var note = "";              // why GPS is not used although the mode allows it

    function initialize() {
        var g = Application.Storage.getValue("locGood");
        if (g instanceof Array && g.size() == 3) {
            goodLat = (g[0] as Numeric).toFloat();
            goodLon = (g[1] as Numeric).toFloat();
            goodT = g[2] as Number;
        }
    }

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
        var now = Time.now().value();
        // a last-known fix from long ago must not look fresh just because it is polled again
        if (quality == Position.QUALITY_LAST_KNOWN && when != null && now - when.value() > FRESH_S) { return; }
        var d = p.toDegrees();
        feed(d[0].toFloat(), d[1].toFloat(), now);
    }

    // the checks themselves, with the clock passed in (unit tests drive this)
    function feed(la as Float, lo as Float, now as Number) as Void {
        var gap = rawT < 0 ? GAP_S : now - rawT;   // time since the previous fix of any kind
        rawLat = la; rawLon = lo; rawT = now;

        if (!inUkraine(la, lo)) {
            why = "GPS поза Україною";
            jumpT = -1;
            return;
        }
        if (goodT >= 0) {
            var dist = distKm(la, lo, goodLat, goodLon);
            var limit = MAX_KMH * (now - goodT) / 3600.0 + SLACK_KM;
            // inside an unbroken stream of rejected jumps, time does not buy distance
            if (jumpT >= 0 && gap < GAP_S && limit > RECOVER_KM) { limit = RECOVER_KM; }
            if (dist > limit) {
                why = "стрибок GPS";
                if (jumpT < 0) { jumpT = now; }
                return;
            }
        }
        accept(la, lo, now);
    }

    private function accept(la as Float, lo as Float, now as Number) as Void {
        goodLat = la; goodLon = lo; goodT = now;
        why = "";
        jumpT = -1;
        // flash wear: write at most once a minute
        if (now - savedT >= 60) {
            savedT = now;
            Application.Storage.setValue("locGood", [la, lo, now]);
        }
    }

    // the user confirmed the current fix is real (map app only)
    function trust() as Void {
        trustAt(Time.now().value());
    }

    function trustAt(now as Number) as Void {
        if (rawT >= 0 && inUkraine(rawLat, rawLon)) {
            savedT = -1;
            accept(rawLat, rawLon, now);
        }
    }

    // a jump has lasted ASK_AFTER_S and the fix is current: worth asking the user about
    function jumpToAsk() as Boolean {
        return jumpToAskAt(Time.now().value());
    }

    function jumpToAskAt(now as Number) as Boolean {
        return jumpT >= 0 && now - jumpT >= ASK_AFTER_S && now - rawT < FRESH_S;
    }

    // home = [name, lat, lon]
    function pick(mode as Number, home as Array) as Void {
        pickAt(mode, home, Time.now().value());
    }

    function pickAt(mode as Number, home as Array, now as Number) as Void {
        var gpsFresh = rawT >= 0 && now - rawT < FRESH_S;
        fromGps = false;
        fromLast = false;
        note = "";
        if (mode == AUTO && gpsFresh && why.equals("")) {
            lat = goodLat; lon = goodLon; fromGps = true;
            return;
        }
        if (mode == GPS && gpsFresh && inUkraine(rawLat, rawLon)) {
            lat = rawLat; lon = rawLon; fromGps = true;
            return;
        }
        if (mode != HOME) {
            note = (!gpsFresh || why.equals("")) ? "немає GPS" : why;
            // GPS rejected or lost: where we last really were beats home, for a while
            if (goodT >= 0 && now - goodT < LAST_S) {
                lat = goodLat; lon = goodLon; fromLast = true;
                return;
            }
        }
        lat = (home[1] as Numeric).toFloat();
        lon = (home[2] as Numeric).toFloat();
    }

    function trustedFresh() as Boolean {
        return goodT >= 0 && Time.now().value() - goodT < FRESH_S;
    }
}
