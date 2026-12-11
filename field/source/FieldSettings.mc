// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// On-watch settings of the data field (activity → settings → data screens → this field → settings).
// Separate apps can't read each other's storage on Garmin, so the field keeps its own copy.
import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.WatchUi;

module FieldSettings {
    function modeHint(mode as Number) as String {
        if (mode == LocFilter.GPS) { return "GPS завжди"; }
        if (mode == LocFilter.HOME) { return "Дім завжди"; }
        return "Авто: GPS, якщо справжній";
    }

    function homeName() as String {
        var n = Storage.getValue("homeName");
        return n instanceof String ? n : "Київ";
    }

    function mode() as Number {
        var m = Properties.getValue("locMode");
        return m instanceof Number ? m : LocFilter.AUTO;
    }

    function build() as Array {
        var menu = new WatchUi.Menu2({ :title => "Загрози поруч" });
        menu.addItem(new WatchUi.MenuItem("Локація", modeHint(mode()), :mode, null));
        menu.addItem(new WatchUi.MenuItem("Дім", homeName(), :home, null));
        return [menu, new FieldSettingsDelegate()];
    }

    function changed() as Void {
        var app = Application.getApp() as FieldApp;
        if (app.view != null) { app.view.readSettings(); }
    }
}

class FieldSettingsDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (item.getId() == :mode) {
            var m = (FieldSettings.mode() + 1) % 3;   // Авто → GPS → Дім
            Properties.setValue("locMode", m);
            item.setSubLabel(FieldSettings.modeHint(m));
            FieldSettings.changed();
            WatchUi.requestUpdate();
        } else {
            var pick = new WatchUi.Menu2({ :title => "Дім" });
            for (var i = 0; i < Cities.LIST.size(); i++) {
                pick.addItem(new WatchUi.MenuItem(Cities.LIST[i][0] as String, null, i, null));
            }
            WatchUi.pushView(pick, new FieldHomeDelegate(item), WatchUi.SLIDE_LEFT);
        }
    }
}

class FieldHomeDelegate extends WatchUi.Menu2InputDelegate {
    private var homeItem as WatchUi.MenuItem;

    function initialize(item as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        homeItem = item;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var c = Cities.LIST[item.getId() as Number];
        Properties.setValue("homeLat", (c[1] as Numeric).toFloat());
        Properties.setValue("homeLon", (c[2] as Numeric).toFloat());
        Storage.setValue("homeName", c[0]);
        homeItem.setSubLabel(c[0] as String);
        FieldSettings.changed();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
