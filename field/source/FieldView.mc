// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Activity screen: a small radar around you (no borders: 128 KB limit), nearest target, alert,
// data age. Vibrates when a target is flying at you within alertKm, or an alert starts here.
import Toybox.Activity;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

class FieldView extends WatchUi.DataField {
    var loc = new LocFilter();
    var home = ["Дім", 50.45, 30.523] as Array;
    var mode = LocFilter.AUTO;
    var alertKm = 30;

    // last snapshot from the background
    var g = null as Array?;
    var tLat = 0.0, tLon = 0.0;
    var recvT = 0;            // Time.now().value() when received
    var src = "";
    var hereLevel = 0;      // alert where you are: 0 none, 1 yellow, 2 red
    var err = 0;

    var ts = [] as Array;     // targets where last reported, refreshed in compute()
    var near = null as Array?;
    var danger = false;       // something is flying at you within alertKm
    var lastVibeMs = -1000000;
    var wasDanger = false, wasLevel = 0;
    var savedLat = 0.0, savedLon = 0.0;

    var fBig, fSmall;
    var fsBig = [] as Array, fsSmall = [] as Array;   // shrinking font lists for Txt.draw

    function initialize() {
        DataField.initialize();
        readSettings();
        load();
    }

    function readSettings() as Void {
        mode = FieldSettings.mode();
        var la = Properties.getValue("homeLat"), lo = Properties.getValue("homeLon");
        if (la != null && lo != null) { home = [FieldSettings.homeName(), la.toFloat(), lo.toFloat()]; }
        var a = Properties.getValue("alertKm");
        if (a instanceof Number) { alertKm = a; }
    }

    function load() as Void {
        var d = Storage.getValue("bg");
        if (d instanceof Dictionary) {
            g = d["g"] as Array?;
            tLat = (d["la"] as Numeric).toFloat();
            tLon = (d["lo"] as Numeric).toFloat();
            src = d["src"] == null ? "" : d["src"] as String;
            hereLevel = d["me"] instanceof Number ? d["me"] as Number : 0;
            var t = Storage.getValue("bgT");
            recvT = t instanceof Number ? t : 0;
        }
        var e = Storage.getValue("bgErr");
        err = e instanceof Number ? e : 0;
    }

    function onLayout(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var big = h >= 200;
        fBig = Icons.font(big ? h * 6 / 100 : h * 30 / 100);
        fSmall = Icons.font(big ? h * 45 / 1000 : h * 20 / 100);
        fsBig = Txt.sizes(big ? h * 6 / 100 : h * 30 / 100);
        fsSmall = Txt.sizes(big ? h * 45 / 1000 : h * 20 / 100);
    }

    // centred line that fits its width: shrinks, then scrolls (one step per second in a field)
    private function line(dc as Graphics.Dc, txt as String, fonts as Array, y as Number, col as Number) as Void {
        var fh = dc.getFontHeight(fonts[0]);
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        Txt.draw(dc, dc.getWidth() / 2, y, fonts, txt, Graphics.TEXT_JUSTIFY_CENTER, Txt.chord(dc, y, fh, 12));
    }

    // called about once a second during an activity
    function compute(info as Activity.Info) as Void {
        if (info has :currentLocation) {
            loc.onFix(info.currentLocation, info.currentLocationAccuracy, null);
        }
        loc.pick(mode, home);
        savePos();

        var since = recvT > 0 ? (Time.now().value() - recvT).toFloat() : 0.0;
        ts = Threats.project(g, tLat, tLon, loc.lat, loc.lon, since);
        near = Threats.nearest(ts);
        danger = false;
        for (var i = 0; i < ts.size(); i++) {
            var t = ts[i] as Array;
            if ((t[7] as Boolean) && (t[6] as Float) <= alertKm
                && ((t[5] as Number) & (Kinds.FLAG_WEAK | Kinds.FLAG_ADVISORY)) == 0) {
                danger = true;
            }
        }
        // buzz on the rising edge, and again every 3 min while it lasts
        var now = System.getTimer();
        if ((danger && (!wasDanger || now - lastVibeMs > 180000)) || hereLevel > wasLevel) {
            buzz(danger || hereLevel >= 2);   // strong for a target at you or a red alert
            lastVibeMs = now;
        }
        wasDanger = danger;
        wasLevel = hereLevel;
    }

    // the background reads this position; write only when it moved >1 km (flash wear)
    private function savePos() as Void {
        if (LocFilter.distKm(loc.lat, loc.lon, savedLat, savedLon) > 1.0) {
            savedLat = loc.lat;
            savedLon = loc.lon;
            Storage.setValue("pos", [Math.round(savedLat * 100) / 100.0, Math.round(savedLon * 100) / 100.0]);
        }
    }

    private function buzz(strong as Boolean) as Void {
        if (!(Attention has :vibrate)) { return; }
        var p = strong
            ? [new Attention.VibeProfile(100, 500), new Attention.VibeProfile(0, 200),
               new Attention.VibeProfile(100, 500), new Attention.VibeProfile(0, 200),
               new Attention.VibeProfile(100, 500)]
            : [new Attention.VibeProfile(70, 400), new Attention.VibeProfile(0, 200),
               new Attention.VibeProfile(70, 400)];
        Attention.vibrate(p);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (h >= 200) {
            drawRadar(dc, w, h);
        } else {
            drawCompact(dc, w, h);
        }
    }

    // ---- helpers for text ----
    private function nearText() as String {
        if (recvT == 0) { return "Чекаю дані…"; }
        if (near == null) { return "Поруч цілей немає"; }
        var t = near as Array;
        return Kinds.name(t[0] as Number) + " " + (t[6] as Float).toNumber() + " км "
            + Threats.compass(t[1] as Float, t[2] as Float) + " · " + Threats.age(t[8] as Number);
    }

    private function nearColor() as Number {
        if (near == null) { return recvT == 0 ? 0x808080 : 0x00CC66; }
        return ((near as Array)[7] as Boolean) ? Graphics.COLOR_RED : Kinds.color((near as Array)[0] as Number);
    }

    private function ageText() as String {
        if (err != 0) { return err == -104 || err == -2 ? "немає зв'язку" : "помилка " + err; }
        if (recvT == 0) { return "раз на 5 хв"; }
        var a = Time.now().value() - recvT;
        return a < 60 ? "щойно" : (a / 60) + " хв тому";
    }

    // where the radar centre is, and where that point came from: a spoofed or missing GPS
    // must not leave you guessing whose sky you are looking at
    private function srcText() as String {
        return loc.fromGps ? "GPS" : (loc.fromLast ? "ост. GPS" : "дім");
    }

    // not your live GPS: orange, so it stands out
    private function placeColor() as Number {
        return loc.fromGps ? 0xCCCCCC : 0xFF9900;
    }

    // ---- full-screen layout ----
    private function drawRadar(dc as Graphics.Dc, w as Number, h as Number) as Void {
        var cx = w / 2, cy = h / 2;
        var R = (w < h ? w : h) * 34 / 100;
        // pick the scale that fits the nearest target
        var rKm = 25;
        if (near != null) {
            var d = (near as Array)[6] as Float;
            rKm = d <= 22 ? 25 : (d <= 45 ? 50 : 100);
        }
        var s = R.toFloat() / (rKm * 10);

        if (hereLevel > 0) {
            dc.setColor(Kinds.alertTint(hereLevel), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, R);
        }
        dc.setColor(0x00553A, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, R / 2);
        dc.drawCircle(cx, cy, R);
        dc.setColor(0x00AA70, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + R * 7 / 10 - 4, cy + R * 7 / 10 - 4, fSmall, rKm + " км", Graphics.TEXT_JUSTIFY_RIGHT);

        for (var i = 0; i < ts.size(); i++) {
            var t = ts[i] as Array;
            var x = cx + ((t[1] as Float) * s).toNumber();
            var y = cy - ((t[2] as Float) * s).toNumber();
            if ((x - cx) * (x - cx) + (y - cy) * (y - cy) > (R + 6) * (R + 6)) { continue; }
            dashCourse(dc, t, x, y, s, cx, cy, R);
            Icons.target(dc, x, y, t[0] as Number, t[3] as Number, t[5] as Number, t[4] as Number,
                         t[7] as Boolean, fSmall);
        }
        Icons.user(dc, cx, cy, loc.fromGps);

        line(dc, nearText(), fsBig, h * 8 / 100, nearColor());
        if (hereLevel > 0) {
            line(dc, Kinds.alertName(hereLevel), fsSmall, h * 8 / 100 + h * 65 / 1000, Kinds.alertColor(hereLevel));
        }
        line(dc, Cities.near(loc.lat, loc.lon), fsSmall, h * 855 / 1000, placeColor());
        line(dc, ageText() + " · " + srcText(), fsSmall, h * 905 / 1000, err != 0 ? 0xFF9900 : 0x808080);
    }

    // Where the target could be by now if it flew straight on: a dashed line from the point
    // where it was seen, growing every second until the next report. Only a hint, never a
    // position: distance, direction and the buzz all use the reported point.
    private function dashCourse(dc as Graphics.Dc, t as Array, x as Number, y as Number, s as Float,
                                cx as Number, cy as Number, R as Number) as Void {
        var len = Threats.courseLen(t) * s;   // px
        if (len < 4) { return; }
        var a = Math.toRadians(t[3] as Number);
        var ux = Math.sin(a), uy = -Math.cos(a);
        var col = (t[7] as Boolean) ? Graphics.COLOR_RED : Kinds.color(t[0] as Number);
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        var r2 = (R + 6) * (R + 6);
        for (var d = 6.0; d < len; d += 8.0) {
            var e = d + 4.0 < len ? d + 4.0 : len;
            var x1 = x + ux * d, y1 = y + uy * d, x2 = x + ux * e, y2 = y + uy * e;
            if ((x2 - cx) * (x2 - cx) + (y2 - cy) * (y2 - cy) > r2) { break; }
            dc.drawLine(x1.toNumber(), y1.toNumber(), x2.toNumber(), y2.toNumber());
        }
        dc.setPenWidth(1);
    }

    // ---- small field: two lines of text ----
    private function drawCompact(dc as Graphics.Dc, w as Number, h as Number) as Void {
        line(dc, nearText(), fsBig, h * 15 / 100, nearColor());
        // no room for both: the place, unless the data itself is broken
        var alert = hereLevel > 0 ? (hereLevel >= 2 ? "ЧЕРВОНА · " : "ЖОВТА · ") : "";
        var info = err != 0 ? ageText() : Cities.near(loc.lat, loc.lon);
        line(dc, alert + info, fsSmall, h * 58 / 100,
             hereLevel > 0 ? Kinds.alertColor(hereLevel) : (err != 0 ? 0xFF9900 : placeColor()));
    }
}
