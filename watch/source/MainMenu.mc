// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// MENU: location source, home city, legend.
import Toybox.Lang;
import Toybox.WatchUi;

module MainMenu {
    // oblast centres + Kyiv suburbs (same list as the Worker's CITIES), [name, lat, lon]
    const CITIES = [
        ["Київ", 50.45, 30.523], ["Бровари", 50.511, 30.79], ["Бориспіль", 50.353, 30.955],
        ["Біла Церква", 49.809, 30.112], ["Фастів", 50.077, 29.918], ["Славутич", 51.522, 30.757],
        ["Вінниця", 49.233, 28.468], ["Дніпро", 48.464, 35.046], ["Житомир", 50.254, 28.658],
        ["Запоріжжя", 47.838, 35.139], ["Ів.-Франківськ", 48.923, 24.711], ["Кропивницький", 48.508, 32.262],
        ["Луцьк", 50.747, 25.325], ["Львів", 49.839, 24.03], ["Миколаїв", 46.975, 31.995],
        ["Одеса", 46.482, 30.723], ["Полтава", 49.588, 34.551], ["Рівне", 50.619, 26.251],
        ["Суми", 50.907, 34.798], ["Тернопіль", 49.553, 25.594], ["Ужгород", 48.621, 22.288],
        ["Харків", 49.994, 36.23], ["Херсон", 46.635, 32.617], ["Хмельницький", 49.422, 26.987],
        ["Черкаси", 49.444, 32.06], ["Чернівці", 48.292, 25.936], ["Чернігів", 51.498, 31.289]
    ];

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
            for (var i = 0; i < MainMenu.CITIES.size(); i++) {
                pick.addItem(new WatchUi.MenuItem(MainMenu.CITIES[i][0] as String, null, i, null));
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
            var c = MainMenu.CITIES[id as Number];
            m.setHome(c[0] as String, (c[1] as Numeric).toFloat(), (c[2] as Numeric).toFloat());
        }
        homeItem.setSubLabel(m.home[0] as String);
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
