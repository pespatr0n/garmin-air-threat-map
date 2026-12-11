// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Legend: what the map symbols mean. Page 0: icon shapes, page 1: colours.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

class LegendView extends WatchUi.View {
    var page as Number = 0;
    const PAGES = 2;
    private var fRow, fHead;
    private var fsRow as Array = [];
    private var timer as Timer.Timer?;

    function initialize() {
        View.initialize();
    }

    function onLayout(dc as Dc) as Void {
        var h = dc.getHeight();
        fRow = Icons.font(h * 42 / 1000);
        fHead = Icons.font(h * 5 / 100);
        fsRow = Txt.sizes(h * 42 / 1000);
    }

    // redraw only while a row is scrolling
    function onShow() as Void {
        timer = new Timer.Timer();
        timer.start(method(:onTimer), 150, true);
    }

    function onHide() as Void {
        if (timer != null) { timer.stop(); timer = null; }
    }

    function onTimer() as Void {
        if (Txt.scrolling) { WatchUi.requestUpdate(); }
    }

    function onUpdate(dc as Dc) as Void {
        Txt.scrolling = false;
        var w = dc.getWidth(), h = dc.getHeight();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 11 / 100, fHead, page == 0 ? "Значки" : "Кольори", Graphics.TEXT_JUSTIFY_CENTER);

        var ix = w / 2 - w * 25 / 100;   // icon column
        var tx = ix + w * 8 / 100;       // text column
        var y = h * 23 / 100;
        if (page == 0) {
            var step = h * 74 / 1000;
            var S = Kinds.SHAHED;
            Icons.target(dc, ix, y, S, 45, 0, 1, false, fRow);
            row(dc, tx, y, "Ціль, стрілка = курс");
            y += step;
            Icons.target(dc, ix, y, S, -1, 0, 1, false, fRow);
            row(dc, tx, y, "Курс невідомий");
            y += step;
            Icons.target(dc, ix, y, S, 45, Kinds.FLAG_WEAK, 1, false, fRow);
            row(dc, tx, y, "Непідтверджена");
            y += step;
            Icons.target(dc, ix, y, S, 225, 0, 1, true, fRow);
            row(dc, tx, y, "Летить до вас");
            y += step;
            Icons.target(dc, ix, y, S, -1, 0, 3, false, fRow);
            row(dc, tx, y, "Група, ×3 = три цілі");
            y += step;
            Icons.target(dc, ix, y, S, -1, Kinds.FLAG_AREA, 1, false, fRow);
            row(dc, tx, y, "Відомий лише район");
            y += step;
            Icons.user(dc, ix, y, true);
            row(dc, tx, y, "Ви (сірий — без GPS)");
        } else {
            var step = h * 6 / 100;
            var kinds = [Kinds.SHAHED, Kinds.JET, Kinds.MISSILE, Kinds.KAB, Kinds.RECON, Kinds.AIRCRAFT];
            for (var i = 0; i < kinds.size(); i++) {
                var k = kinds[i] as Number;
                Icons.target(dc, ix, y, k, 45, 0, 1, false, fRow);
                row(dc, tx, y, k == Kinds.MISSILE ? "Ракета / балістика" : Kinds.name(k));
                y += step;
            }
            y += step / 3;
            swatch(dc, ix, y, 0x5A4200);
            row(dc, tx, y, "Жовта тривога");
            y += step;
            swatch(dc, ix, y, 0x4A0000);
            row(dc, tx, y, "Червона тривога");
        }

        // page indicator: dots (the font has no arrow glyphs)
        var py = h * 87 / 100;
        for (var i = 0; i < PAGES; i++) {
            var px = w / 2 + (i * 2 - PAGES + 1) * 9;
            dc.setColor(i == page ? Graphics.COLOR_WHITE : 0x555555, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px, py, 4);
        }
    }

    private function row(dc as Dc, x as Number, y as Number, text as String) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        // right edge of the round screen at this row, minus a margin
        var fh = dc.getFontHeight(fRow);
        var maxW = dc.getWidth() / 2 + Txt.chord(dc, y - fh / 2, fh, 10) / 2 - x;
        Txt.draw(dc, x, y, fsRow, text, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER, maxW);
    }

    private function swatch(dc as Dc, x as Number, y as Number, col as Number) as Void {
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x - 12, y - 9, 24, 18);
        dc.setColor(0x6A6A6A, Graphics.COLOR_TRANSPARENT);
        dc.drawRectangle(x - 12, y - 9, 24, 18);
    }
}

// UP / DOWN = page, BACK = to the map
class LegendDelegate extends WatchUi.BehaviorDelegate {
    private var v as LegendView;

    function initialize(view as LegendView) {
        BehaviorDelegate.initialize();
        v = view;
    }

    function onNextPage() as Boolean { return flip(1); }
    function onPreviousPage() as Boolean { return flip(-1); }
    function onSelect() as Boolean { return flip(1); }

    private function flip(d as Number) as Boolean {
        v.page = (v.page + d + v.PAGES) % v.PAGES;
        WatchUi.requestUpdate();
        return true;
    }
}
