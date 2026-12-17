// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Glance, two lines: the alert where you are (or the app name), then the last summary saved
// by the map ("Реактивний 18 км ↘ до вас") and its age. Long lines shrink, then scroll.
// The glance cannot refresh itself: once the summary is older than STALE_MIN it shows only its
// age, so an old "no alert" is never mistaken for the current state.
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

(:glance)
class AirGlanceView extends WatchUi.GlanceView {
    const STALE_MIN = 15;

    private var timer as Timer.Timer?;
    private var fonts as Array = [Graphics.FONT_GLANCE];

    function initialize() {
        GlanceView.initialize();
    }

    function onLayout(dc as Dc) as Void {
        var px = dc.getFontHeight(Graphics.FONT_GLANCE);
        fonts = [Graphics.FONT_GLANCE, Txt.font(px * 85 / 100), Txt.font(px * 70 / 100)];
    }

    function onShow() as Void {
        // only some watches let a glance run a timer; without one the line scrolls less smoothly
        try {
            timer = new Timer.Timer();
            timer.start(method(:onTimer), 150, true);
        } catch (e) {
            timer = null;
        }
    }

    function onHide() as Void {
        if (timer != null) { timer.stop(); timer = null; }
    }

    function onTimer() as Void {
        if (Txt.scrolling) { WatchUi.requestUpdate(); }
    }

    function onUpdate(dc as Dc) as Void {
        Txt.scrolling = false;
        // the glance box runs to the screen's round edge: keep clear of it
        var w = dc.getWidth() - 24, h = dc.getHeight();
        var sum = Application.Storage.getValue("sum");
        var at = Application.Storage.getValue("sumT");
        var lv = Application.Storage.getValue("sumA");
        var min = at instanceof Number ? (Time.now().value() - at) / 60 : -1;
        var fresh = sum != null && min >= 0 && min < STALE_MIN;
        var level = (fresh && lv instanceof Number) ? lv : 0;

        var top = "КАРТА ЗАГРОЗ";
        var topCol = Graphics.COLOR_WHITE;
        if (level > 0) {
            top = Kinds.alertName(level);
            topCol = Kinds.alertColor(level);
        }
        dc.setColor(topCol, Graphics.COLOR_TRANSPARENT);
        Txt.draw(dc, 0, 2, fonts, top, Graphics.TEXT_JUSTIFY_LEFT, w);

        var line = "Відкрийте, щоб оновити";
        var col = 0xAAAAAA;
        if (fresh) {
            line = sum as String;
            col = line.find("до вас") != null ? 0xFF4444 : (line.find("немає") != null ? 0x00CC66 : 0xFFAA00);
            line = line + " · " + ago(min);
        } else if (min >= 0) {
            line = "Дані " + ago(min) + " · відкрийте для оновлення";
        }
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        Txt.draw(dc, 0, h / 2, fonts, line, Graphics.TEXT_JUSTIFY_LEFT, w);
    }

    // "щойно", "5 хв тому", "18 год тому", "2 дн тому"
    function ago(min as Number) as String {
        if (min < 1) { return "щойно"; }
        return (min < 60 ? min + " хв" : (min < 1440 ? (min / 60) + " год" : (min / 1440) + " дн")) + " тому";
    }
}
