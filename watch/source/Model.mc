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
    // the banner and the glance always speak about this radius, whatever the zoom (same as the field)
    const NEAR_KM = 100;
    const THREATS_EVERY_MS = 10000;

    var ri = 2;               // index into RADII
    // effective position used for everything (GPS or home, see useLocation)
    var lat = 50.45;
    var lon = 30.52;
    var hasFix = false;       // true when lat/lon come from GPS
    var fromLast = false;     // GPS rejected or lost: using the last trusted fix
    var declineT = -1;        // the user said "no, I'm not there" at this time…
    var declineLat = 0.0, declineLon = 0.0;   // …about a fix here

    // location source (LocFilter.AUTO / GPS / HOME), see shared/LocFilter.mc
    var locMode = LocFilter.AUTO;
    var home = ["Київ", 50.45, 30.523] as Array;   // [name, lat, lon]
    var locNote = "";         // why home is used instead of GPS ("" = by choice / GPS in use)
    var loc = new LocFilter();
    var pollMs = 0;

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
    var meLevel = 0;          // alert where you are: 0 none, 1 yellow, 2 red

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

    function onPosition(info as Position.Info) as Void {
        loc.onFix(info.position, info.accuracy, info.when);
        useLocation();
    }

    // pick the effective position from mode + GPS state
    function useLocation() as Void {
        loc.pick(locMode, home);
        lat = loc.lat;
        lon = loc.lon;
        hasFix = loc.fromGps;
        fromLast = loc.fromLast;
        locNote = loc.note;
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
        if (!loc.trustedFresh()) { return false; }
        setHome("Тут", loc.goodLat, loc.goodLon);
        return true;
    }

    // a GPS jump has lasted a while: ask "are you there?", unless the user already said no
    // to a fix near this one in the last 30 min
    function shouldAsk() as Boolean {
        if (locMode == LocFilter.HOME || !loc.jumpToAsk()) { return false; }
        return declineT < 0 || Time.now().value() - declineT > 1800
            || LocFilter.distKm(loc.rawLat, loc.rawLon, declineLat, declineLon) > loc.RECOVER_KM;
    }

    // "GPS: Харків (12 км), 410 км від останньої точки"
    function jumpText() as String {
        var n = Cities.nearest(loc.rawLat, loc.rawLon);
        var bd = n[1] as Float;
        var where = bd > 60 ? loc.rawLat.format("%.2f") + ", " + loc.rawLon.format("%.2f")
            : (n[0] as String) + (bd < 5 ? "" : " (" + bd.toNumber() + " км)");
        var far = LocFilter.distKm(loc.rawLat, loc.rawLon, loc.goodLat, loc.goodLon).toNumber();
        return "GPS: " + where + "\n" + far + " км від останньої точки.\nВи там?";
    }

    function answerJump(yes as Boolean) as Void {
        if (yes) {
            loc.trust();
            declineT = -1;
        } else {
            declineT = Time.now().value();
            declineLat = loc.rawLat;
            declineLon = loc.rawLon;
        }
        useLocation();
    }

    function radius() as Number { return RADII[ri]; }

    // radius asked from the server: never less than NEAR_KM
    function fetchR() as Number { return radius() > NEAR_KM ? radius() : NEAR_KM; }

    function zoom(delta as Number) as Void {
        var n = ri + delta;
        if (n >= 0 && n < RADII.size()) {
            var was = fetchR();
            ri = n;
            if (fetchR() != was) { lastFetchMs = -100000; } // refetch: the server filters by radius
        }
    }

    // ---- projection helpers (same equirectangular grid as the Worker) ----
    static function kx(lat0 as Float) as Float { return Threats.kx(lat0); }

    // offset of the user from an origin, in 0.1 km
    function offsetFrom(oLat as Float, oLon as Float) as Array<Float> {
        return [(lon - oLon) * kx(oLat), (lat - oLat) * 1105.7] as Array<Float>;
    }

    // ---- networking ----
    function baseUrl() as String {
        var u = Application.Properties.getValue("workerUrl");
        return (u == null) ? "" : u as String;
    }

    // x-app / x-dev feed the server statistics; the server keeps only a salted hash of the id
    // (Garmin gives every app its own id, so the map and the field count separately)
    const APP = "map/1";

    function headers() as Dictionary {
        var h = { "x-app" => APP } as Dictionary;
        var k = Application.Properties.getValue("apiKey");
        if (k != null && !(k as String).equals("")) { h["x-key"] = k; }
        var id = System.getDeviceSettings().uniqueIdentifier;
        if (id != null) { h["x-dev"] = id; }
        return h;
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
            { "lat" => q(lat), "lon" => q(lon), "r" => fetchR() },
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
        meLevel = d.hasKey("me") ? d["me"] as Number : 0;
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
     * Current targets relative to the user, where they were last reported (not moved).
     * item: [kind, dx, dy (0.1 km), heading, count, flags, distKm, approaching, ageS, speedKmh]
     */
    function targets() as Array {
        return Threats.project(threats, tLat, tLon, lat, lon, (System.getTimer() - threatsRecvMs) / 1000.0);
    }

    // nearest target within NEAR_KM that is not weak/advisory/area-only, or null.
    // Farther targets (zoomed out to 200 km) are drawn but never named, so the text does not
    // change with the zoom.
    function nearest(ts as Array) as Array? {
        var n = Threats.nearest(ts);
        return (n != null && ((n as Array)[6] as Float) <= NEAR_KM) ? n : null;
    }

    function noneText() as String { return "До " + NEAR_KM + " км цілей немає"; }

    // nearest target in a few words; the alert level is stored apart ("sumA") so the glance
    // can show it on its own line
    function summary() as String {
        var n = nearest(targets());
        if (n == null) { return noneText(); }
        var t = n as Array;
        return Kinds.name(t[0] as Number) + " " + (t[6] as Float).toNumber() + " км" + ((t[7] as Boolean) ? " ↘ до вас" : "");
    }

    private function saveSummary() as Void {
        Application.Storage.setValue("sum", summary());
        Application.Storage.setValue("sumA", meLevel);
        Application.Storage.setValue("sumT", Time.now().value());
    }
}
