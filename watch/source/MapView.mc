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
    }

    function onShow() as Void {
        m.tick();
        timer = new Timer.Timer();
        timer.start(method(:onTimer), 1000, true);
    }

    function onHide() as Void {
        if (timer != null) { timer.stop(); }
        m.stop();
    }

    function onTimer() as Void {
        m.tick();
        WatchUi.requestUpdate();
    }

    // px per 0.1 km
    private function scale() as Float { return R.toFloat() / (m.radius() * 10); }

    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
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
    }

    // ---------- geography ----------
    private function drawGeo(dc as Dc, s as Float) as Void {
        if (m.oblasts == null) { return; }
        var o = m.offsetFrom(m.gLat, m.gLon);
        var ox = o[0], oy = o[1];

        // alerted raions / oblasts: dark red fill
        dc.setColor(0x4A0000, Graphics.COLOR_TRANSPARENT);
        fillSet(dc, m.raions, m.alertRaions, ox, oy, s);
        fillSet(dc, m.oblasts, m.alertOblasts, ox, oy, s);

        // raion borders (thin, dim) then oblast borders
        dc.setPenWidth(1);
        dc.setColor(0x2A2A2A, Graphics.COLOR_TRANSPARENT);
        strokeAll(dc, m.raions, ox, oy, s);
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
                dc.drawText(x + 5, y - 12, Graphics.FONT_XTINY, c[0] as String, Graphics.TEXT_JUSTIFY_LEFT);
            }
        }
    }

    private function fillSet(dc as Dc, items as Array?, ids as Dictionary, ox as Float, oy as Float, s as Float) as Void {
        if (items == null || ids.size() == 0) { return; }
        for (var i = 0; i < items.size(); i++) {
            var it = items[i] as Array;
            if (!ids.hasKey(it[0])) { continue; }
            for (var j = 1; j < it.size(); j++) {
                var r = it[j] as Array<Number>;
                var n = r.size() / 2;
                // fillPolygon is limited to 64 points on many devices — decimate
                var step = 1 + (n - 1) / 64;
                var pts = [];
                for (var k = 0; k < n; k += step) {
                    pts.add([cx + ((r[2 * k] - ox) * s).toNumber(), cy - ((r[2 * k + 1] - oy) * s).toNumber()]);
                }
                if (pts.size() >= 3) { dc.fillPolygon(pts); }
            }
        }
    }

    private function strokeAll(dc as Dc, items as Array?, ox as Float, oy as Float, s as Float) as Void {
        if (items == null) { return; }
        for (var i = 0; i < items.size(); i++) {
            var it = items[i] as Array;
            for (var j = 1; j < it.size(); j++) {
                var r = it[j] as Array<Number>;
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
        dc.drawText(cx + 4, cy - R / 2 - 2, Graphics.FONT_XTINY, (r / 2).toString(), Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(cx + 4, cy - R - 2, Graphics.FONT_XTINY, r.toString() + " км", Graphics.TEXT_JUSTIFY_LEFT);
    }

    // ---------- targets ----------
    private function drawTarget(dc as Dc, t as Array, s as Float) as Void {
        var k = t[0] as Number;
        var f = t[5] as Number;
        var x = cx + ((t[1] as Float) * s).toNumber();
        var y = cy - ((t[2] as Float) * s).toNumber();
        if (!onScreen(x, y, -4)) { return; }
        var weak = (f & Kinds.FLAG_WEAK) != 0;
        var col = weak ? 0x777777 : Kinds.color(k);
        var sz = Kinds.size(k);
        var hd = t[3] as Number;
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);

        if ((f & Kinds.FLAG_AREA) != 0) {
            dc.drawCircle(x, y, sz + 4); // only the region is known
        } else if (hd < 0) {
            if (weak) { dc.drawCircle(x, y, sz - 2); } else { dc.fillCircle(x, y, sz - 2); }
        } else {
            var a = Math.toRadians(hd);
            var sn = Math.sin(a), cs = Math.cos(a);
            // arrow: tip, left wing, notch, right wing — rotated by heading (screen y is down)
            var p = [[0, -sz * 1.3], [-sz * 0.9, sz], [0, sz * 0.45], [sz * 0.9, sz]];
            var pts = [];
            for (var i = 0; i < 4; i++) {
                var px = p[i][0], py = p[i][1];
                pts.add([x + (px * cs - py * sn).toNumber(), y + (px * sn + py * cs).toNumber()]);
            }
            if (weak) {
                for (var i = 0; i < 4; i++) {
                    var b = pts[(i + 1) % 4];
                    dc.drawLine(pts[i][0], pts[i][1], b[0], b[1]);
                }
            } else {
                dc.fillPolygon(pts);
                // short course line ahead of the target
                dc.drawLine(x, y, x + (sn * sz * 3).toNumber(), y - (cs * sz * 3).toNumber());
            }
        }
        var n = t[4] as Number;
        if (n > 1) {
            dc.drawText(x + sz + 2, y - sz - 6, Graphics.FONT_XTINY, "×" + n, Graphics.TEXT_JUSTIFY_LEFT);
        }
        if ((t[7] as Boolean) && !weak) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(x, y, sz + 5);
        }
    }

    private function drawMe(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, 5);
        dc.setColor(m.hasFix ? 0x0099FF : 0x666666, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(cx, cy, 8);
        dc.setPenWidth(1);
    }

    // ---------- text ----------
    private function drawHeader(dc as Dc, ts as Array) as Void {
        var n = m.nearest(ts);
        var y = 36;
        if (m.meAlert) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y - 24, Graphics.FONT_XTINY, "ТРИВОГА", Graphics.TEXT_JUSTIFY_CENTER);
        }
        if (n == null) {
            if (m.threats != null) {
                dc.setColor(0x00CC66, Graphics.COLOR_TRANSPARENT);
                dc.drawText(cx, y, Graphics.FONT_XTINY, "Поруч цілей немає", Graphics.TEXT_JUSTIFY_CENTER);
            }
            return;
        }
        var t = n as Array;
        var k = t[0] as Number;
        var appr = t[7] as Boolean;
        dc.setColor(appr ? Graphics.COLOR_RED : Kinds.color(k), Graphics.COLOR_TRANSPARENT);
        var txt = Kinds.name(k) + " " + (t[6] as Float).toNumber() + " км " + compass(t[1] as Float, t[2] as Float);
        dc.drawText(cx, y, Graphics.FONT_TINY, txt, Graphics.TEXT_JUSTIFY_CENTER);
        if (appr) {
            dc.drawText(cx, y + 28, Graphics.FONT_XTINY, "летить до вас", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    private function compass(dx as Float, dy as Float) as String {
        var b = Math.toDegrees(Math.atan2(dx, dy));
        if (b < 0) { b += 360; }
        var names = ["Пн", "ПнСх", "Сх", "ПдСх", "Пд", "ПдЗх", "Зх", "ПнЗх"];
        return names[((b + 22.5) / 45).toNumber() % 8];
    }

    private function drawFooter(dc as Dc) as Void {
        var y = h - 52;
        if (!m.status.equals("")) {
            dc.setColor(0xFF6666, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_XTINY, m.status, Graphics.TEXT_JUSTIFY_CENTER);
            y += 22;
        }
        var age = m.dataAgeS();
        if (age >= 0) {
            var old = age > 60 || m.stale;
            dc.setColor(old ? 0xFF9900 : 0x808080, Graphics.COLOR_TRANSPARENT);
            var a = age < 60 ? age + " с" : (age / 60) + " хв";
            dc.drawText(cx, y, Graphics.FONT_XTINY, m.src + " · " + a, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
}
