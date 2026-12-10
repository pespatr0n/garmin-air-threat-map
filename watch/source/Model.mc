// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Data + networking for the map. All geometry arrives pre-projected by the Worker
// (local grid, unit 0.1 km, x = east, y = north), so the watch only offsets and scales.
import Toybox.Application;
import Toybox.Application.Storage;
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
    // effective position used for everything (GPS or home, see useLocation)
    var lat = 50.45;
    var lon = 30.52;
    var hasFix = false;       // true when lat/lon come from GPS

    // location source
    const LOC_AUTO = 0;       // GPS when it looks real, otherwise home
    const LOC_GPS = 1;        // always GPS (still home if GPS is outside Ukraine — the server can't serve it)
    const LOC_HOME = 2;       // always home
    var locMode = LOC_AUTO;
    var home = ["Київ", 50.45, 30.523] as Array;   // [name, lat, lon]
    var locNote = "";         // why home is used instead of GPS ("" = by choice / GPS in use)
    var gLatRaw = 0.0, gLonRaw = 0.0, gpsMs = -1;   // last GPS fix of any kind
    var goodLat = 0.0, goodLon = 0.0, goodMs = -1;  // last fix that passed the spoofing checks
    var gpsWhy = "немає GPS";
    var pollMs = 0;                       // why the last fix was rejected

    // threats, projected relative to (tLat, tLon)
    var threats = null as Array?;
    var tLat = 0.0, tLon = 0.0;
    var threatsRecvMs = 0;
    var serverT = 0;
    var src = "";
    var stale = false;
    var alertRaions = {} as Dictionary;
    var alertOblasts = {} as Dictionary;
    var permRaions = {} as Dictionary;   // red: elevated threat (KAB / missiles / ballistic)
    var permOblasts = {} as Dictionary;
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
        var m = Storage.getValue("locMode");
        if (m instanceof Number) { locMode = m; }
        var hm = Storage.getValue("home");
        if (hm instanceof Array && hm.size() == 3) { home = hm; }
        useLocation();
        var info = Position.getInfo();
        if (info != null) { onPosition(info); }
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function stop() as Void {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    // ---- location: GPS with anti-spoofing, fallback to home ----
    // GPS in Ukraine is often spoofed (fixes in Lima, Moscow, the sea…). A fix is trusted only if it is
    // inside Ukraine and did not jump faster than an airliner from the previous trusted fix.
    const MAX_KMH = 1000;
    const FIX_FRESH_MS = 120000;

    static function inUkraine(la as Float, lo as Float) as Boolean {
        return la >= 44.3 && la <= 52.4 && lo >= 22.1 && lo <= 40.3;
    }

    function onPosition(info as Position.Info) as Void {
        // LAST_KNOWN is accepted too (the simulator's "Set Position" and a just-woken GPS report it);
        // it still has to pass the Ukraine / jump checks below
        if (info.position == null || info.accuracy == null || info.accuracy < Position.QUALITY_LAST_KNOWN) { return; }
        // a last-known fix from long ago must not keep looking fresh just because we keep polling it
        if (info.accuracy == Position.QUALITY_LAST_KNOWN && info.when != null
            && Time.now().subtract(info.when).value() > FIX_FRESH_MS / 1000) { return; }
        var d = info.position.toDegrees();
        var la = d[0].toFloat(), lo = d[1].toFloat();
        var now = System.getTimer();
        gLatRaw = la; gLonRaw = lo; gpsMs = now;
        if (!inUkraine(la, lo)) {
            gpsWhy = "GPS поза Україною";
        } else if (goodMs >= 0 && now - goodMs < 600000
                   && distKm(la, lo, goodLat, goodLon) > MAX_KMH * ((now - goodMs) / 3600000.0) + 2) {
            gpsWhy = "стрибок GPS";
        } else {
            goodLat = la; goodLon = lo; goodMs = now;
            gpsWhy = "";
        }
        useLocation();
    }

    // pick the effective position from mode + GPS state
    function useLocation() as Void {
        var now = System.getTimer();
        var useGps = false;
        if (locMode == LOC_AUTO) {
            useGps = goodMs >= 0 && now - goodMs < FIX_FRESH_MS && gpsWhy.equals("");
        } else if (locMode == LOC_GPS) {
            useGps = gpsMs >= 0 && inUkraine(gLatRaw, gLonRaw);
        }
        if (useGps) {
            lat = (locMode == LOC_GPS) ? gLatRaw : goodLat;
            lon = (locMode == LOC_GPS) ? gLonRaw : goodLon;
            hasFix = true;
            locNote = "";
        } else {
            lat = (home[1] as Numeric).toFloat();
            lon = (home[2] as Numeric).toFloat();
            hasFix = false;
            if (locMode == LOC_HOME) {
                locNote = "";
            } else if (gpsMs < 0 || now - gpsMs >= FIX_FRESH_MS) {
                locNote = "немає GPS";
            } else {
                locNote = gpsWhy.equals("") ? "немає GPS" : gpsWhy;
            }
        }
    }

    function setLocMode(mode as Number) as Void {
        locMode = mode;
        Storage.setValue("locMode", mode);
        useLocation();
    }

    function setHome(name as String, la as Float, lo as Float) as Void {
        home = [name, la, lo];
        Storage.setValue("home", home);
        useLocation();
    }

    // "home = here" only from a trusted fix, so a spoofed GPS can't become home
    function setHomeHere() as Boolean {
        if (goodMs < 0 || System.getTimer() - goodMs >= FIX_FRESH_MS) { return false; }
        setHome("Тут", goodLat, goodLon);
        return true;
    }

    function locModeName() as String {
        return locMode == LOC_GPS ? "GPS" : (locMode == LOC_HOME ? "Дім" : "Авто");
    }

    static function distKm(la1 as Float, lo1 as Float, la2 as Float, lo2 as Float) as Float {
        var dx = (lo1 - lo2) * 111.32 * Math.cos(Math.toRadians((la1 + la2) / 2));
        var dy = (la1 - la2) * 110.57;
        return Math.sqrt(dx * dx + dy * dy).toFloat();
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
        // location events can be sparse (and absent in the simulator): poll every 5 s too
        if (System.getTimer() - pollMs >= 5000) {
            pollMs = System.getTimer();
            var info = Position.getInfo();
            if (info != null) { onPosition(info); }
        }
        useLocation();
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
        permRaions = toSet(d["arP"] as Array?);
        permOblasts = toSet(d["aoP"] as Array?);
        meAlert = d.hasKey("me") && (d["me"] as Number) == 1;
        status = "";
        saveSummary();
    }

    // Borders come in two requests (oblasts, then raions) to stay under the response size limit.
    function fetchGeo() as Void {
        busyGeo = true;
        gLatPending = q(lat).toFloat();
        gLonPending = q(lon).toFloat();
        gRPending = radius();
        geoRequest("ob", method(:onGeoOb));
    }

    private function geoRequest(layer as String, cb as Method) as Void {
        Communications.makeWebRequest(baseUrl() + "/v1/geo",
            { "lat" => gLatPending.format("%.2f"), "lon" => gLonPending.format("%.2f"), "r" => gRPending,
              "px" => System.getDeviceSettings().screenWidth, "layer" => layer },
            { :method => Communications.HTTP_REQUEST_METHOD_GET, :headers => headers(),
              :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON },
            cb);
    }

    function onGeoOb(code as Number, data as Dictionary or String or Null) as Void {
        if (code != 200 || !(data instanceof Dictionary)) {
            busyGeo = false;
            status = errorText(code);
            return;
        }
        var d = data as Dictionary;
        oblasts = decode(d["ob"] as Array);
        cities = d["c"] as Array;
        raions = null;
        gLat = gLatPending;
        gLon = gLonPending;
        gR = gRPending;
        geoRequest("ra", method(:onGeoRa));
    }

    function onGeoRa(code as Number, data as Dictionary or String or Null) as Void {
        busyGeo = false;
        if (code != 200 || !(data instanceof Dictionary)) {
            status = errorText(code);
            return;
        }
        raions = decode((data as Dictionary)["ra"] as Array);
    }

    // [id, [deltaRing...], [deltaFillRing...]] → [id, [absRing...], [absFillRing...]]
    // Fill rings (≤ 64 points, the fillPolygon limit) are prepared by the server;
    // when absent the stroke rings are already small enough to fill.
    private function decode(items as Array) as Array {
        for (var i = 0; i < items.size(); i++) {
            var it = items[i] as Array;
            absolute(it[1] as Array);
            absolute(it[2] as Array);
            if ((it[2] as Array).size() == 0) { it[2] = it[1]; }
        }
        return items;
    }

    private function absolute(rings as Array) as Void {
        for (var j = 0; j < rings.size(); j++) {
            var r = rings[j] as Array<Number>;
            for (var k = 2; k < r.size(); k++) { r[k] = r[k] + r[k - 2]; }
        }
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
