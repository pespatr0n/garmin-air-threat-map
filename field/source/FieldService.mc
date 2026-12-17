// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Background fetch (64 KB, no UI). Reads the last position the field saved, asks the Worker,
// hands a trimmed response back to the foreground (Background.exit is limited to ~8 KB).
import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;

(:background)
class FieldService extends System.ServiceDelegate {
    const RADIUS_KM = 100;
    var la = 50.45, lo = 30.523;

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        var p = Storage.getValue("pos");
        if (p instanceof Array && p.size() == 2) { la = p[0]; lo = p[1]; }
        var url = Properties.getValue("workerUrl");
        var key = Properties.getValue("apiKey");
        // x-app / x-dev feed the server statistics; the server keeps only a salted hash of the id
        var hdr = { "x-app" => "field/1" };
        if (key != null && !key.equals("")) { hdr["x-key"] = key; }
        var id = System.getDeviceSettings().uniqueIdentifier;
        if (id != null) { hdr["x-dev"] = id; }
        Communications.makeWebRequest((url == null ? "" : url) + "/v1/threats",
            { "lat" => la.format("%.2f"), "lon" => lo.format("%.2f"), "r" => RADIUS_KM },
            { :method => Communications.HTTP_REQUEST_METHOD_GET, :headers => hdr,
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onResp));
    }

    function onResp(code as Number, data as Dictionary or String or Null) as Void {
        var out;
        if (code == 200 && data instanceof Dictionary) {
            // keep only what the field draws; drop the alert-area id lists
            out = { "ok" => 1, "la" => la, "lo" => lo, "t" => data["t"], "src" => data["src"],
                    "stale" => data["stale"], "me" => data["me"], "g" => data["g"] };
        } else {
            out = { "ok" => 0, "c" => code };
        }
        try {
            Background.exit(out);
        } catch (e) {
            Background.exit({ "ok" => 0, "c" => -2 }); // too large for the 8 KB limit
        }
    }
}
