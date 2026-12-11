// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Text that never runs off the screen: try smaller fonts first, and if even the smallest
// is too wide, scroll the line (marquee) inside its box.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

(:glance)
module Txt {
    const SPEED = 45;     // px per second
    const PAUSE = 1500;   // ms to rest at each end

    // set when some line had to scroll: the view should redraw often until it is false again
    var scrolling as Boolean = false;

    // fonts: largest first. just: Graphics.TEXT_JUSTIFY_* (VCENTER allowed).
    // Returns the drawn width (≤ maxW), for backdrops.
    function draw(dc as Dc, x as Number, y as Number, fonts as Array, text as String,
                  just as Number, maxW as Number) as Number {
        var f = fonts[0];
        var tw = 0;
        for (var i = 0; i < fonts.size(); i++) {
            f = fonts[i];
            tw = dc.getTextWidthInPixels(text, f);
            if (tw <= maxW) { break; }
        }
        if (tw <= maxW) {
            dc.drawText(x, y, f, text, just);
            return tw;
        }
        scrolling = true;
        var h = just & ~Graphics.TEXT_JUSTIFY_VCENTER;
        var x0 = h == Graphics.TEXT_JUSTIFY_CENTER ? x - maxW / 2 : (h == Graphics.TEXT_JUSTIFY_RIGHT ? x - maxW : x);
        var fh = dc.getFontHeight(f);
        var top = (just & Graphics.TEXT_JUSTIFY_VCENTER) != 0 ? y - fh / 2 : y;
        var over = tw - maxW;
        var travel = over * 1000 / SPEED;
        var t = System.getTimer() % (PAUSE * 2 + travel);
        var off = t < PAUSE ? 0 : (t < PAUSE + travel ? (t - PAUSE) * SPEED / 1000 : over);
        dc.setClip(x0, top, maxW, fh);
        dc.drawText(x0 - off, top, f, text, Graphics.TEXT_JUSTIFY_LEFT);
        dc.clearClip();
        return maxW;
    }

    // the width draw() will use, to size a backdrop before drawing
    function measure(dc as Dc, fonts as Array, text as String, maxW as Number) as Number {
        for (var i = 0; i < fonts.size(); i++) {
            var tw = dc.getTextWidthInPixels(text, fonts[i]);
            if (tw <= maxW) { return tw; }
        }
        return maxW;
    }

    // scalable font of px pixels (system fonts are too big on the 454 px AMOLED)
    function font(px as Number) {
        if (Graphics has :getVectorFont) {
            var f = Graphics.getVectorFont({ :face => ["RobotoCondensedRegular", "RobotoRegular"], :size => px });
            if (f != null) { return f; }
        }
        return Graphics.FONT_XTINY;
    }

    // fonts from px down to ~70 % of it, for draw()
    function sizes(px as Number) as Array {
        return [font(px), font(px * 85 / 100), font(px * 70 / 100)];
    }

    // width available for a line whose top is at y, height fh, on this (maybe round) dc
    function chord(dc as Dc, y as Number, fh as Number, margin as Number) as Number {
        var w = dc.getWidth(), h = dc.getHeight();
        var ds = System.getDeviceSettings();
        if (ds.screenShape != System.SCREEN_SHAPE_ROUND || w != h || w != ds.screenWidth) {
            return w - 2 * margin;
        }
        var r = w / 2;
        var d1 = (y - r).abs(), d2 = (y + fh - r).abs();
        var d = d1 > d2 ? d1 : d2;
        if (d >= r) { return 0; }
        return Math.sqrt(r * r - d * d).toNumber() * 2 - 2 * margin;
    }
}
