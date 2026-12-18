// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Data field for any activity (run, ride, walk, hike…). Garmin lets a data field fetch from the web only from a
// background service, at most every 5 minutes; between fetches a dashed line shows where a target could have flown.
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class FieldApp extends Application.AppBase {
    const EVERY_S = 300; // Garmin's minimum for background events

    var view = null;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        if (System has :ServiceDelegate) {
            Background.registerForTemporalEvent(new Time.Duration(EVERY_S));
        }
        view = new FieldView();
        return [view];
    }

    // on-watch settings menu for the field
    function getSettingsView() {
        return FieldSettings.build();
    }

    // settings changed from Garmin Connect (store installs)
    function onSettingsChanged() as Void {
        if (view != null) { view.readSettings(); }
        WatchUi.requestUpdate();
    }

    function getServiceDelegate() {
        return [new FieldService()];
    }

    // runs in the foreground with what FieldService passed to Background.exit()
    function onBackgroundData(data) as Void {
        if (!(data instanceof Dictionary)) { return; }
        if (data["ok"] == 1) {
            Storage.setValue("bg", data);            // keep the last good snapshot across restarts
            Storage.setValue("bgT", Time.now().value());
            Storage.setValue("bgErr", 0);
        } else {
            Storage.setValue("bgErr", data["c"]);    // keep showing the old targets, flag the error
        }
        if (view != null) { view.load(); }
        WatchUi.requestUpdate();
    }
}
