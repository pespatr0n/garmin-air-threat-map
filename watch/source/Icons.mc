// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Target icons, shared by the map and the legend so they always look the same.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

module Icons {
    const WEAK_COLOR = 0x777777;

    // heading < 0 → course unknown (dot); flags: Kinds.FLAG_*; approaching → red ring
    function target(dc as Dc, x as Number, y as Number, kind as Number, heading as Number,
                    flags as Number, count as Number, approaching as Boolean, font) as Void {
        var weak = (flags & Kinds.FLAG_WEAK) != 0;
        var sz = Kinds.size(kind);
        dc.setColor(weak ? WEAK_COLOR : Kinds.color(kind), Graphics.COLOR_TRANSPARENT);

        if ((flags & Kinds.FLAG_AREA) != 0) {
            dc.drawCircle(x, y, sz + 4); // only the region is known
        } else if (heading < 0) {
            if (weak) { dc.drawCircle(x, y, sz - 2); } else { dc.fillCircle(x, y, sz - 2); }
        } else {
            var a = Math.toRadians(heading);
            var sn = Math.sin(a), cs = Math.cos(a);
            // arrow: tip, left wing, notch, right wing — rotated by heading (screen y points down)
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
                dc.drawLine(x, y, x + (sn * sz * 3).toNumber(), y - (cs * sz * 3).toNumber()); // course line
            }
        }
        if (count > 1) {
            dc.drawText(x + sz + 2, y - sz - 8, font, "×" + count, Graphics.TEXT_JUSTIFY_LEFT);
        }
        if (approaching && !weak) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(x, y, sz + 5);
        }
    }

    function user(dc as Dc, x as Number, y as Number, hasFix as Boolean) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, 5);
        dc.setColor(hasFix ? 0x0099FF : 0x666666, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawCircle(x, y, 8);
        dc.setPenWidth(1);
    }

    // scalable font with a safe fallback
    function font(px as Number) {
        if (Graphics has :getVectorFont) {
            var f = Graphics.getVectorFont({ :face => ["RobotoCondensedRegular", "RobotoRegular"], :size => px });
            if (f != null) { return f; }
        }
        return Graphics.FONT_XTINY;
    }
}
