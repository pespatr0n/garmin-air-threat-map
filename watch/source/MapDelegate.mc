// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import Toybox.Lang;
import Toybox.WatchUi;

// UP = zoom in, DOWN = zoom out, START = refresh now, MENU (hold UP) = legend
class MapDelegate extends WatchUi.BehaviorDelegate {
    private var m as Model;

    function initialize(model as Model) {
        BehaviorDelegate.initialize();
        m = model;
    }

    function onPreviousPage() as Boolean {
        m.zoom(-1);
        WatchUi.requestUpdate();
        return true;
    }

    function onNextPage() as Boolean {
        m.zoom(1);
        WatchUi.requestUpdate();
        return true;
    }

    function onMenu() as Boolean {
        var v = new LegendView();
        WatchUi.pushView(v, new LegendDelegate(v), WatchUi.SLIDE_UP);
        return true;
    }

    function onSelect() as Boolean {
        m.fetchThreats();
        return true;
    }
}
