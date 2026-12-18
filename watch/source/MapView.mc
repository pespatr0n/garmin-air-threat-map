// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// North-up map centred on the user: alerted raions, borders, cities, range rings,
// targets with course arrows and group size, nearest-threat banner, data freshness.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Timer;
import Toybox.WatchUi;

class MapView extends WatchUi.View {
    private var m as Model;
    private var timer as Timer.Timer?;
    private var w = 454, h = 454, cx = 227, cy = 227, R = 200;
    private var fLabel = Graphics.FONT_XTINY, fHead = Graphics.FONT_TINY, fSmall = Graphics.FONT_XTINY;
    private var fsHead as Array = [], fsSmall as Array = [];   // shrinking font lists for Txt.draw
    private var fast = false;   // redrawing quickly because a line is scrolling
    private var ticks = 0;

    function initialize(model as Model) {
        View.initialize();
        m = model;
    }

    function onLayout(dc as Dc) as Void {
        w = dc.getWidth();
        h = dc.getHeight();
        cx = w / 2;
        cy = h / 2;
        R = cx - 26;
        // scalable fonts: system XTINY is ~30 px on the 454 px AMOLED, too big for map labels
        fLabel = Icons.font(h * 4 / 100);
        fSmall = Icons.font(h * 4 / 100);
        fHead = Icons.font(h * 55 / 1000);
        fsHead = Txt.sizes(h * 55 / 1000);
        fsSmall = Txt.sizes(h * 4 / 100);
    }

    function onShow() as Void {
        m.tick();
        fast = false;
        timer = new Timer.Timer();
        timer.start(method(:onTimer), 1000, true);
    }

    // 1 s normally; 150 ms while some text is scrolling (model still ticks about once a second)
    private function setFast(on as Boolean) as Void {
        if (on == fast || timer == null) { return; }
        fast = on;
        timer.stop();
        timer.start(method(:onTimer), on ? 150 : 1000, true);
    }

    function onHide() as Void {
        if (timer != null) { timer.stop(); }
        m.stop();
    }

    function onTimer() as Void {
        ticks++;
        if (!fast || ticks % 7 == 0) {
            m.tick();
            if (m.shouldAsk()) {
                WatchUi.pushView(new WatchUi.Confirmation(m.jumpText()), new JumpDelegate(m), WatchUi.SLIDE_UP);
                return;
            }
        }
        WatchUi.requestUpdate();
    }

    // px per 0.1 km
    private function scale() as Float { return R.toFloat() / (m.radius() * 10); }

    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        Txt.scrolling = false;
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        var s = scale();

        drawGeo(dc, s);
        drawRings(dc);

        var ts = m.targets();
        // weak ones first so confirmed targets are drawn on top
        for (var pass = 0; pass < 2; pass++) {
            for (var i = 0; i < ts.size(); i++) {
                var t = ts[i] as Array;
                var weak = ((t[5] as Number) & Kinds.FLAG_WEAK) != 0;
                if ((pass == 0) == weak) { drawTarget(dc, t, s); }
            }
        }
        drawMe(dc);
        drawHeader(dc, ts);
        drawFooter(dc);
        setFast(Txt.scrolling);
    }

    // ---------- geography ----------
    private function drawGeo(dc as Dc, s as Float) as Void {
        if (m.oblasts == null) { return; }
        var o = m.offsetFrom(m.gLat, m.gLon);
        var ox = o[0], oy = o[1];

        // red level (KAB / missiles / ballistic): dark red; regular alerts: amber, like the official map
        dc.setColor(0x4A0000, Graphics.COLOR_TRANSPARENT);
        fillSet(dc, m.raions, m.permRaions, ox, oy, s);
        fillSet(dc, m.oblasts, m.permOblasts, ox, oy, s);
        dc.setColor(0x5A4200, Graphics.COLOR_TRANSPARENT);
        fillSet(dc, m.raions, m.alertRaions, ox, oy, s);
        fillSet(dc, m.oblasts, m.alertOblasts, ox, oy, s);

        // raion borders (thin, dim) then oblast borders
        dc.setPenWidth(1);
        if (m.gR <= 100) {  // wide views: raions only filled, lines would be clutter
            dc.setColor(0x2A2A2A, Graphics.COLOR_TRANSPARENT);
            strokeAll(dc, m.raions, ox, oy, s);
        }
        dc.setPenWidth(2);
        dc.setColor(0x6A6A6A, Graphics.COLOR_TRANSPARENT);
        strokeAll(dc, m.oblasts, ox, oy, s);
        dc.setPenWidth(1);

        if (m.cities != null) {
            var cs = m.cities as Array;
            for (var i = 0; i < cs.size(); i++) {
                var c = cs[i] as Array;
                var x = cx + (((c[1] as Number) - ox) * s).toNumber();
                var y = cy - (((c[2] as Number) - oy) * s).toNumber();
                if (!onScreen(x, y, 0)) { continue; }
                dc.setColor(0x909090, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, 2);
                dc.drawText(x + 5, y - 10, fLabel, c[0] as String, Graphics.TEXT_JUSTIFY_LEFT);
            }
        }
    }

    private function fillSet(dc as Dc, items as Array?, ids as Dictionary, ox as Float, oy as Float, s as Float) as Void {
        if (items == null || ids.size() == 0) { return; }
        for (var i = 0; i < items.size(); i++) {
            var it = items[i] as Array;
            if (!ids.hasKey(it[0])) { continue; }
            var fills = it[2] as Array;
            for (var j = 0; j < fills.size(); j++) {
                var r = fills[j] as Array<Number>;
                var pts = [];
                for (var k = 0; k < r.size(); k += 2) {
                    pts.add([cx + ((r[k] - ox) * s).toNumber(), cy - ((r[k + 1] - oy) * s).toNumber()]);
                }
                if (pts.size() >= 3) { dc.fillPolygon(pts); }
            }
        }
    }

    private function strokeAll(dc as Dc, items as Array?, ox as Float, oy as Float, s as Float) as Void {
        if (items == null) { return; }
        for (var i = 0; i < items.size(); i++) {
            var rings = (items[i] as Array)[1] as Array;
            for (var j = 0; j < rings.size(); j++) {
                var r = rings[j] as Array<Number>;
                var n = r.size() / 2;
                var px = cx + ((r[0] - ox) * s).toNumber();
                var py = cy - ((r[1] - oy) * s).toNumber();
                for (var k = 1; k <= n; k++) {
                    var kk = k % n;
                    var x = cx + ((r[2 * kk] - ox) * s).toNumber();
                    var y = cy - ((r[2 * kk + 1] - oy) * s).toNumber();
                    if (onScreen(x, y, 60) || onScreen(px, py, 60)) { dc.drawLine(px, py, x, y); }
                    px = x;
                    py = y;
                }
            }
        }
    }

    private function onScreen(x as Number, y as Number, margin as Number) as Boolean {
        return x >= -margin && y >= -margin && x <= w + margin && y <= h + margin;
    }

    private function drawRings(dc as Dc) as Void {
        dc.setColor(0x00553A, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, R / 2);
        dc.drawCircle(cx, cy, R);
        dc.setColor(0x00AA70, Graphics.COLOR_TRANSPARENT);
        var r = m.radius();
        // labels on the lower-right diagonal, away from the header and footer
        var d1 = (R * 0.354).toNumber(), d2 = (R * 0.707).toNumber();
        dc.drawText(cx + d1 + 3, cy + d1 - 4, fSmall, (r / 2).toString(), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(cx + d2 - 6, cy + d2 - 6, fSmall, r.toString() + " км", Graphics.TEXT_JUSTIFY_RIGHT);
    }

    // ---------- targets ----------
    private function drawTarget(dc as Dc, t as Array, s as Float) as Void {
        var x = cx + ((t[1] as Float) * s).toNumber();
        var y = cy - ((t[2] as Float) * s).toNumber();
        if (!onScreen(x, y, -4)) { return; }
        Icons.target(dc, x, y, t[0] as Number, t[3] as Number, t[5] as Number, t[4] as Number, t[7] as Boolean, fSmall);
    }

    private function drawMe(dc as Dc) as Void {
        Icons.user(dc, cx, cy, m.hasFix);
    }

    // ---------- text ----------
    private function drawHeader(dc as Dc, ts as Array) as Void {
        var n = m.nearest(ts);
        var y = h * 9 / 100;
        if (m.meLevel > 0) {
            text(dc, Kinds.alertName(m.meLevel), fsSmall, y - h * 5 / 100, Kinds.alertColor(m.meLevel), false);
        }
        if (n == null) {
            if (m.threats != null) {
                text(dc, m.noneText(), fsHead, y, 0x00CC66, true);
            }
            return;
        }
        var t = n as Array;
        var k = t[0] as Number;
        var appr = t[7] as Boolean;
        var col = appr ? Graphics.COLOR_RED : Kinds.color(k);
        var txt = Kinds.name(k) + " " + (t[6] as Float).toNumber() + " км " + compass(t[1] as Float, t[2] as Float);
        text(dc, txt, fsHead, y, col, true);
        // the position is where it was seen, not where it is now: say how old it is
        var a = t[8] as Number;
        var seen = a < 60 ? "бачили щойно" : "бачили " + Threats.age(a) + " тому";
        text(dc, appr ? "летить до вас · " + seen : seen, fsSmall, y + h * 6 / 100, appr ? col : 0xAAAAAA, false);
    }

    // one centred line that fits the round screen at its height: shrinks, then scrolls.
    // pill: dark backdrop so map content does not clash with it
    private function text(dc as Dc, txt as String, fonts as Array, y as Number, col as Number, pill as Boolean) as Void {
        var fh = dc.getFontHeight(fonts[0]);
        var maxW = Txt.chord(dc, y, fh, 18);
        if (pill) {
            var tw = Txt.measure(dc, fonts, txt, maxW);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(cx - tw / 2 - 8, y - 2, tw + 16, fh + 4, 8);
        }
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        Txt.draw(dc, cx, y, fonts, txt, Graphics.TEXT_JUSTIFY_CENTER, maxW);
    }

    private function compass(dx as Float, dy as Float) as String {
        var b = Math.toDegrees(Math.atan2(dx, dy));
        if (b < 0) { b += 360; }
        var names = ["Пн", "ПнСх", "Сх", "ПдСх", "Пд", "ПдЗх", "Зх", "ПнЗх"];
        return names[((b + 22.5) / 45).toNumber() % 8];
    }

    private function drawFooter(dc as Dc) as Void {
        var y = h * 875 / 1000;
        if (!m.status.equals("")) {
            text(dc, m.status, fsSmall, y - h * 45 / 1000, 0xFF6666, true);
        } else if (!m.hasFix) {
            // map is centred on home, not on GPS: say so, and why
            var note = (m.fromLast ? "Остання точка GPS" : "Дім: " + (m.home[0] as String))
                + (m.locNote.equals("") ? "" : " (" + m.locNote + ")");
            text(dc, note, fsSmall, y - h * 45 / 1000, m.locNote.equals("") ? 0x808080 : 0xFF9900, true);
        }
        var age = m.dataAgeS();
        if (age >= 0) {
            var old = age > 60 || m.stale;
            var a = age < 60 ? age + " с" : (age / 60) + " хв";
            text(dc, m.src + " · " + a, fsSmall, y, old ? 0xFF9900 : 0x808080, true);
        }
    }
}
