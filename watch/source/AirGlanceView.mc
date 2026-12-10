// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Glance: last summary saved by the map ("Реактивний 18 км ↘ до вас") and its age.
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

(:glance)
class AirGlanceView extends WatchUi.GlanceView {
    function initialize() {
        GlanceView.initialize();
    }

    function onUpdate(dc as Dc) as Void {
        var sum = Application.Storage.getValue("sum");
        var at = Application.Storage.getValue("sumT");
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, 2, Graphics.FONT_GLANCE, "КАРТА ЗАГРОЗ", Graphics.TEXT_JUSTIFY_LEFT);
        var line = "Відкрийте, щоб оновити";
        var col = 0xAAAAAA;
        if (sum != null && at != null) {
            var min = (Time.now().value() - (at as Number)) / 60;
            line = sum as String;
            col = (line.find("ТРИВОГА") != null || line.find("до вас") != null) ? 0xFF4444 : 0xFFAA00;
            if (min > 0) { line = line + " · " + min + " хв тому"; }
        }
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, dc.getHeight() / 2, Graphics.FONT_GLANCE, line, Graphics.TEXT_JUSTIFY_LEFT);
    }
}
