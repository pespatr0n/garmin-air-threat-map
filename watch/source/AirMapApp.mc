// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class AirMapApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        var model = new Model();
        var view = new MapView(model);
        return [view, new MapDelegate(model)];
    }

    (:glance)
    function getGlanceView() {
        return [new AirGlanceView()];
    }
}
