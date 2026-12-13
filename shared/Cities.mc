// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Home-location choices for the map app and the data field.
import Toybox.Lang;
import Toybox.Math;

module Cities {
    // oblast centres + Kyiv suburbs (same list as the Worker's CITIES), [name, lat, lon]
    const LIST = [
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

    // [name, distKm] of the list city closest to a point
    function nearest(lat as Float, lon as Float) as Array {
        var best = LIST[0] as Array;
        var bd = -1.0;
        for (var i = 0; i < LIST.size(); i++) {
            var c = LIST[i] as Array;
            var d = LocFilter.distKm(lat, lon, (c[1] as Float), (c[2] as Float));
            if (bd < 0 || d < bd) { best = c; bd = d; }
        }
        return [best[0], bd];
    }

    // "Київ" when within 5 km, otherwise "Бровари, 8 км"
    function near(lat as Float, lon as Float) as String {
        var n = nearest(lat, lon);
        var d = (n[1] as Float).toNumber();
        return d < 5 ? n[0] as String : (n[0] as String) + ", " + d + " км";
    }
}
