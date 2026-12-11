// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
import Toybox.Lang;
import Toybox.WatchUi;

// answer to "GPS shows another place. Are you there?"
class JumpDelegate extends WatchUi.ConfirmationDelegate {
    private var m as Model;

    function initialize(model as Model) {
        ConfirmationDelegate.initialize();
        m = model;
    }

    function onResponse(r as WatchUi.Confirm) as Boolean {
        m.answerJump(r == WatchUi.CONFIRM_YES);
        return true;
    }
}
