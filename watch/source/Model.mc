// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Data + networking for the map. All geometry arrives pre-projected by the Worker
// (local grid, unit 0.1 km, x = east, y = north), so the watch only offsets and scales.
import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

class Model {
    const RADII = [25, 50, 100, 200] as Array<Number>;
    const THREATS_EVERY_MS = 10000;
    const MAX_EXTRAPOLATE_S = 600;

    var ri = 2;               // index into RADII
    var lat = 50.45;          // current position (Kyiv until GPS fix)
    var lon = 30.52;
    var hasFix = false;

    // threats, projected relative to (tLat, tLon)
    var threats = null as Array?;
    var tLat = 0.0, tLon = 0.0;
    var threatsRecvMs = 0;
    var serverT = 0;
    var src = "";
    var stale = false;
    var alertRaions = {} as Dictionary;
    var alertOblasts = {} as Dictionary;
    var meAlert = false;

    // borders, projected relative to (gLat, gLon), rings decoded to absolute coords
    var oblasts = null as Array?;
    var raions = null as Array?;
    var cities = null as Array?;
    var gLat = 0.0, gLon = 0.0, gR = 0;

    var status = "Завантаження…";
    var lastFetchMs = -100000;
    var busyThreats = false;
    var busyGeo = false;

    function initialize() {
        var info = Position.getInfo();
        if (info != null && info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            setPos(info.position);
        }
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function stop() as Void {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position != null) { setPos(info.position); }
    }

    private function setPos(p as Position.Location) as Void {
        var d = p.toDegrees();
        lat = d[0].toFloat();
        lon = d[1].toFloat();
        hasFix = true;
    }

    function radius() as Number { return RADII[ri]; }

    function zoom(delta as Number) as Void {
        var n = ri + delta;
        if (n >= 0 && n < RADII.size()) {
            ri = n;
            lastFetchMs = -100000; // refetch: radius filter changes on the server
        }
    }

    // ---- projection helpers (same equirectangular grid as the Worker) ----
    static function kx(lat0 as Float) as Float { return 1113.2 * Math.cos(Math.toRadians(lat0)); }

    // offset of the user from an origin, in 0.1 km
    function offsetFrom(oLat as Float, oLon as Float) as Array<Float> {
        return [(lon - oLon) * kx(oLat), (lat - oLat) * 1105.7] as Array<Float>;
    }

    // ---- networking ----
    function baseUrl() as String {
        var u = Application.Properties.getValue("workerUrl");
        return (u == null) ? "" : u as String;
    }

    function headers() as Dictionary {
        var k = Application.Properties.getValue("apiKey");
        return (k != null && !(k as String).equals("")) ? { "x-key" => k } : {};
    }

    // coarse position (≈1 km) — the server never needs more
    function q(v as Float) as String { return v.format("%.2f"); }

    function tick() as Void {
        var now = System.getTimer();
        if (!busyThreats && now - lastFetchMs >= THREATS_EVERY_MS) {
            fetchThreats();
        }
        if (!busyGeo && needGeo()) {
            fetchGeo();
        }
    }

    private function needGeo() as Boolean {
        if (oblasts == null || gR != radius()) { return true; }
        var o = offsetFrom(gLat, gLon);
        var movedKm = Math.sqrt(o[0] * o[0] + o[1] * o[1]) / 10.0;
        return movedKm > radius() * 0.25;
    }

    function fetchThreats() as Void {
        busyThreats = true;
        lastFetchMs = System.getTimer();
        tLatPending = q(lat).toFloat();
        tLonPending = q(lon).toFloat();
        Communications.makeWebRequest(baseUrl() + "/v1/threats",
            { "lat" => q(lat), "lon" => q(lon), "r" => radius() },
            { :method => Communications.HTTP_REQUEST_METHOD_GET, :headers => headers(),
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onThreats));
    }
    private var tLatPending = 0.0, tLonPending = 0.0;
    private var gLatPending = 0.0, gLonPending = 0.0, gRPending = 0;

    function onThreats(code as Number, data as Dictionary or String or Null) as Void {
        busyThreats = false;
        if (code != 200 || !(data instanceof Dictionary)) {
            status = errorText(code);
            return;
        }
        var d = data as Dictionary;
        threats = d["g"] as Array;
        tLat = tLatPending;
        tLon = tLonPending;
        threatsRecvMs = System.getTimer();
        serverT = d["t"] as Number;
        src = d["src"] as String;
        stale = (d["stale"] as Number) == 1;
        alertRaions = toSet(d["ar"] as Array);
        alertOblasts = toSet(d["ao"] as Array);
        meAlert = d.hasKey("me") && (d["me"] as Number) == 1;
        status = "";
        saveSummary();
    }

    function fetchGeo() as Void {
        busyGeo = true;
        gLatPending = q(lat).toFloat();
        gLonPending = q(lon).toFloat();
        gRPending = radius();
        var params = { "lat" => q(lat), "lon" => q(lon), "r" => gRPending, "px" => System.getDeviceSettings().screenWidth };
        if (gRPending > 100) { params["raions"] = "0"; }
        Communications.makeWebRequest(baseUrl() + "/v1/geo", params,
            { :method => Communications.HTTP_REQUEST_METHOD_GET, :headers => headers(),
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            method(:onGeo));
    }

    function onGeo(code as Number, data as Dictionary or String or Null) as Void {
        busyGeo = false;
        if (code != 200 || !(data instanceof Dictionary)) {
            status = errorText(code);
            return;
        }
        var d = data as Dictionary;
        oblasts = decode(d["ob"] as Array);
        raions = decode(d["ra"] as Array);
        cities = d["c"] as Array;
        gLat = gLatPending;
        gLon = gLonPending;
        gR = gRPending;
    }

    // [id, deltaRing, deltaRing...] → [id, [absRing...], [fillRing...]]
    // fill rings are simplified to ≤ 64 points once here (fillPolygon limit on many devices)
    private function decode(items as Array) as Array {
        var out = [];
        for (var i = 0; i < items.size(); i++) {
            var it = items[i] as Array;
            var rings = [];
            var fills = [];
            for (var j = 1; j < it.size(); j++) {
                var r = it[j] as Array<Number>;
                for (var k = 2; k < r.size(); k++) { r[k] = r[k] + r[k - 2]; }
                rings.add(r);
                fills.add(limitPoints(r, 64));
            }
            out.add([it[0], rings, fills]);
        }
        return out;
    }

    // Douglas–Peucker with growing tolerance until the ring has ≤ max points
    static function limitPoints(r as Array<Number>, max as Number) as Array<Number> {
        var n = r.size() / 2;
        if (n <= max) { return r; }
        var tol = 2.0;
        var keep = null;
        var cnt = n;
        while (cnt > max) {
            keep = new [n];
            keep[0] = true;
            keep[n - 1] = true;
            var stack = [[0, n - 1]];
            while (stack.size() > 0) {
                var seg = stack[stack.size() - 1];
                stack = stack.slice(0, stack.size() - 1);
                var a = seg[0], b = seg[1];
                var ax = r[2 * a], ay = r[2 * a + 1], bx = r[2 * b], by = r[2 * b + 1];
                var dx = (bx - ax).toFloat(), dy = (by - ay).toFloat();
                var L = Math.sqrt(dx * dx + dy * dy);
                if (L < 1) { L = 1.0; }
                var best = 0.0, idx = -1;
                for (var i = a + 1; i < b; i++) {
                    var d = (dy * r[2 * i] - dx * r[2 * i + 1] + bx * ay - by * ax).abs() / L;
                    if (d > best) { best = d; idx = i; }
                }
                if (best > tol) {
                    keep[idx] = true;
                    stack.add([a, idx]);
                    stack.add([idx, b]);
                }
            }
            cnt = 0;
            for (var i = 0; i < n; i++) { if (keep[i] == true) { cnt++; } }
            tol *= 2;
        }
        var out = [];
        for (var i = 0; i < n; i++) {
            if (keep[i] == true) { out.add(r[2 * i]); out.add(r[2 * i + 1]); }
        }
        return out;
    }

    private function toSet(a as Array?) as Dictionary {
        var s = {};
        if (a != null) { for (var i = 0; i < a.size(); i++) { s[a[i]] = true; } }
        return s;
    }

    function errorText(code as Number) as String {
        if (code == Communications.BLE_CONNECTION_UNAVAILABLE) { return "Немає зв'язку з телефоном"; }
        if (code == 401) { return "Невірний ключ сервера"; }
        if (code == Communications.NETWORK_REQUEST_TIMED_OUT) { return "Тайм-аут мережі"; }
        return "Помилка " + code;
    }

    // seconds since the threats snapshot was produced on the server
    function dataAgeS() as Number {
        if (threats == null) { return -1; }
        return (System.getTimer() - threatsRecvMs) / 1000;
    }

    /**
     * Current targets relative to the user, with dead reckoning.
     * item: [kind, dx, dy (0.1 km), heading, count, flags, distKm, approaching]
     */
    function targets() as Array {
        var out = [];
        if (threats == null) { return out; }
        var u = offsetFrom(tLat, tLon);
        var since = (System.getTimer() - threatsRecvMs) / 1000.0;
        for (var i = 0; i < threats.size(); i++) {
            var g = threats[i] as Array<Number>;
            var x = g[1].toFloat(), y = g[2].toFloat();
            var h = g[3], spd = g[4];
            if (h >= 0 && spd > 0) {
                var e = g[6] + since;
                if (e > MAX_EXTRAPOLATE_S) { e = MAX_EXTRAPOLATE_S; }
                var dd = spd * e / 360.0; // km/h * s → 0.1 km
                var a = Math.toRadians(h);
                x += dd * Math.sin(a);
                y += dd * Math.cos(a);
            }
            var dx = x - u[0], dy = y - u[1];
            var dist = Math.sqrt(dx * dx + dy * dy) / 10.0;
            var appr = false;
            if (h >= 0) {
                // bearing from target to user vs target heading
                var b = Math.toDegrees(Math.atan2(-dx, -dy));
                var diff = (b - h).abs().toNumber() % 360;
                if (diff > 180) { diff = 360 - diff; }
                appr = diff < 35;
            }
            out.add([g[0], dx, dy, h, g[5], g[8], dist, appr]);
        }
        return out;
    }

    // nearest target that is not weak/advisory/area-only, or null
    function nearest(ts as Array) as Array? {
        var best = null;
        for (var i = 0; i < ts.size(); i++) {
            var t = ts[i] as Array;
            if (((t[5] as Number) & (Kinds.FLAG_WEAK | Kinds.FLAG_ADVISORY | Kinds.FLAG_AREA)) != 0) { continue; }
            if (best == null || (t[6] as Float) < ((best as Array)[6] as Float)) { best = t; }
        }
        return best;
    }

    function summary() as String {
        var n = nearest(targets());
        var s = meAlert ? "ТРИВОГА · " : "";
        if (n == null) { return s + "Поруч цілей немає"; }
        var t = n as Array;
        return s + Kinds.name(t[0] as Number) + " " + (t[6] as Float).toNumber() + " км" + ((t[7] as Boolean) ? " ↘ до вас" : "");
    }

    private function saveSummary() as Void {
        Application.Storage.setValue("sum", summary());
        Application.Storage.setValue("sumT", Time.now().value());
    }
}
