// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// MENU: location source, home city, legend.
import Toybox.Lang;
import Toybox.WatchUi;

module MainMenu {

    function open(m as Model) as Void {
        var menu = new WatchUi.Menu2({ :title => "Карта загроз" });
        menu.addItem(new WatchUi.MenuItem("Локація", modeHint(m), :mode, null));
        menu.addItem(new WatchUi.MenuItem("Дім", m.home[0] as String, :home, null));
        menu.addItem(new WatchUi.MenuItem("Легенда", null, :legend, null));
        WatchUi.pushView(menu, new MainMenuDelegate(m, menu), WatchUi.SLIDE_UP);
    }

    function modeHint(m as Model) as String {
        if (m.locMode == LocFilter.GPS) { return "GPS завжди"; }
        if (m.locMode == LocFilter.HOME) { return "Дім завжди"; }
        return "Авто: GPS, якщо справжній";
    }
}

class MainMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var m as Model;
    private var menu as WatchUi.Menu2;

    function initialize(model as Model, mn as WatchUi.Menu2) {
        Menu2InputDelegate.initialize();
        m = model;
        menu = mn;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :mode) {
            m.setLocMode((m.locMode + 1) % 3);   // Авто → GPS → Дім → Авто
            item.setSubLabel(MainMenu.modeHint(m));
            WatchUi.requestUpdate();
        } else if (id == :home) {
            var pick = new WatchUi.Menu2({ :title => "Дім" });
            pick.addItem(new WatchUi.MenuItem("Тут (за GPS)", "лише справжній GPS", :here, null));
            for (var i = 0; i < Cities.LIST.size(); i++) {
                pick.addItem(new WatchUi.MenuItem(Cities.LIST[i][0] as String, null, i, null));
            }
            WatchUi.pushView(pick, new HomePickDelegate(m, item), WatchUi.SLIDE_LEFT);
        } else if (id == :legend) {
            var v = new LegendView();
            WatchUi.pushView(v, new LegendDelegate(v), WatchUi.SLIDE_UP);
        }
    }
}

class HomePickDelegate extends WatchUi.Menu2InputDelegate {
    private var m as Model;
    private var homeItem as WatchUi.MenuItem;

    function initialize(model as Model, item as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        m = model;
        homeItem = item;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :here) {
            if (!m.setHomeHere()) {
                item.setSubLabel("немає надійного GPS");
                WatchUi.requestUpdate();
                return;
            }
        } else {
            var c = Cities.LIST[id as Number];
            m.setHome(c[0] as String, (c[1] as Numeric).toFloat(), (c[2] as Numeric).toFloat());
        }
        homeItem.setSubLabel(m.home[0] as String);
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
