// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Wire codes must match worker/src/model.js KIND_CODE.
import Toybox.Graphics;
import Toybox.Lang;

(:glance)
module Kinds {
    const UNKNOWN = 0;
    const SHAHED = 1;
    const JET = 2;
    const MISSILE = 3;
    const BALLISTIC = 4;
    const KAB = 5;
    const RECON = 6;
    const FPV = 7;
    const AIRCRAFT = 8;

    const FLAG_WEAK = 1;
    const FLAG_AREA = 2;
    const FLAG_ADVISORY = 4;

    function name(k as Number) as String {
        switch (k) {
            case SHAHED: return "Шахед";
            case JET: return "Реактивний";
            case MISSILE: return "Ракета";
            case BALLISTIC: return "Балістика";
            case KAB: return "КАБ";
            case RECON: return "Розвідник";
            case FPV: return "FPV";
            case AIRCRAFT: return "МіГ-31К";
        }
        return "Ціль";
    }

    function color(k as Number) as Number {
        switch (k) {
            case SHAHED: return 0xFF9900;
            case JET: return 0xFF3366;
            case MISSILE: return 0xFF0000;
            case BALLISTIC: return 0xFF0000;
            case KAB: return 0xFFFF00;
            case RECON: return 0x00CCFF;
            case FPV: return 0xAAAAAA;
            case AIRCRAFT: return 0xFFFFFF;
        }
        return 0xCCCCCC;
    }

    // icon half-size in px
    function size(k as Number) as Number {
        if (k == MISSILE || k == BALLISTIC) { return 11; }
        if (k == JET) { return 10; }
        if (k == FPV || k == RECON) { return 6; }
        return 8;
    }

    // alert level where the user is (server "me"): 1 yellow, 2 red
    function alertName(level as Number) as String {
        return level >= 2 ? "ЧЕРВОНА ТРИВОГА" : "ЖОВТА ТРИВОГА";
    }

    function alertColor(level as Number) as Number {
        return level >= 2 ? 0xFF3333 : 0xFFAA00;
    }

    // dark tint for filling the area / radar background
    function alertTint(level as Number) as Number {
        return level >= 2 ? 0x4A0000 : 0x5A4200;
    }
}
