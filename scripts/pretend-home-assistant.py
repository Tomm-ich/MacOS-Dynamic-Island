#!/usr/bin/env python3
"""A pretend Home Assistant, to test Eiland without a real house.

Follows the WebSocket protocol, the way to sign in (OAuth) and the rules for orders of Home Assistant, and refuses
every order that the real one would refuse.

Usage: python3 scripts/pretend-home-assistant.py [port] [--with-parent]
Without a port it takes a free one, and says which. With --with-parent it stops as soon as its standard input closes.
Sign in with the name "test" and the password "test". There is one fixed token too: "long-token".
Extra addresses for tests: /_test/log, /_test/drop, /_test/limit, /_test/set?id=..&state=.., /_test/state?id=..
"""
import asyncio, base64, hashlib, html, json, os, secrets, struct, sys, threading, time
from urllib.parse import parse_qs, urlparse

PORT = next((int(word) for word in sys.argv[1:] if word.isdigit()), 0)
calls, clients, codes, refresh, access = [], set(), {}, {}, {"long-token"}
limited = []  # Not empty: whoever signs in has fewer rights.

AREAS = [("living", "Living Room"), ("kitchen", "Kitchen"), ("bedroom", "Bedroom"), ("hall", "Hall")]
DEVICES = {"dev1": "living", "dev2": "kitchen", "dev3": None}
LIGHT = {"min_color_temp_kelvin": 2000, "max_color_temp_kelvin": 6535, "supported_features": 44}
# entity: (state, attributes, room, device, category, hidden)
ENT = {
    "light.pendant": ["on", {**LIGHT, "friendly_name": "Living Room Pendant", "supported_color_modes": ["color_temp", "hs"], "color_mode": "color_temp", "brightness": 128, "color_temp_kelvin": 2702, "hs_color": [28.3, 65.6]}, None, "dev1", None, False],
    "light.spots": ["off", {"friendly_name": "Kitchen Spots", "supported_color_modes": ["brightness"], "color_mode": None, "brightness": None, "supported_features": 0}, None, "dev2", None, False],
    "fan.ceiling": ["on", {"friendly_name": "Living Room Fan", "percentage": 33, "percentage_step": 33.333333333333336, "preset_modes": ["auto", "sleep"], "preset_mode": None, "oscillating": False, "direction": "forward", "supported_features": 63}, "living", None, None, False],
    "climate.thermostat": ["heat", {"friendly_name": "Thermostat", "hvac_modes": ["off", "heat", "cool", "heat_cool"], "min_temp": 7, "max_temp": 30, "target_temp_step": 0.5, "current_temperature": 19.4, "temperature": 20.5, "target_temp_low": None, "target_temp_high": None, "hvac_action": "heating", "current_humidity": 48, "supported_features": 387}, "living", None, None, False],
    "cover.curtain": ["open", {"friendly_name": "Bedroom Curtain", "current_position": 100, "device_class": "curtain", "supported_features": 15}, "bedroom", None, None, False],
    "cover.garage": ["closed", {"friendly_name": "Garage Door", "device_class": "garage", "supported_features": 3}, "hall", None, None, False],
    "lock.front_door": ["locked", {"friendly_name": "Front Door", "supported_features": 0, "code_format": None}, "hall", None, None, False],
    "lock.back_door": ["locked", {"friendly_name": "Back Door", "supported_features": 0, "code_format": "^\\d{4}$"}, "hall", None, None, False],
    "media_player.speaker": ["playing", {"friendly_name": "Living Room Speaker", "volume_level": 0.3, "is_volume_muted": False, "media_title": "Test Song", "media_artist": "Test Band", "supported_features": 16384 | 1 | 4 | 8 | 16 | 32 | 128 | 256}, "living", None, None, False],
    "switch.coffee": ["off", {"friendly_name": "Kitchen Coffee Maker", "device_class": "outlet"}, "kitchen", None, None, False],
    "switch.led_status": ["on", {"friendly_name": "Light on the Plug"}, "kitchen", None, "config", False],
    "switch.hidden": ["on", {"friendly_name": "Hidden Thing"}, "kitchen", None, None, True],
    "switch.broken": ["unavailable", {"friendly_name": "Broken Plug"}, "kitchen", None, None, False],
    "input_boolean.vacation": ["off", {"friendly_name": "Vacation Mode"}, None, None, None, False],
    "sensor.temperature": ["18.4", {"friendly_name": "Bedroom Temperature", "device_class": "temperature", "unit_of_measurement": "°C"}, "bedroom", None, None, False],
    "sensor.power": ["231.4", {"friendly_name": "Power Use", "device_class": "power", "unit_of_measurement": "W"}, "kitchen", None, None, False],
    "binary_sensor.motion": ["off", {"friendly_name": "Hall Motion", "device_class": "motion"}, "hall", None, None, False],
    "scene.movie": ["unknown", {"friendly_name": "Movie Night"}, None, None, None, False],
    "script.all_off": ["off", {"friendly_name": "Everything Off"}, None, None, None, False],
    "automation.sunset": ["on", {"friendly_name": "Lamps at Sunset", "last_triggered": "2026-12-27T16:30:12.123456+00:00"}, None, None, None, False],
    "sun.sun": ["below_horizon", {"friendly_name": "Sun"}, None, None, None, False],
}


class Refused(Exception):
    def __init__(self, code, message): self.code, self.message = code, message


def number(data, key, low, high, whole=False):
    value = data[key]
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high or (whole and value != int(value)):
        raise Refused("invalid_format", f"value must be at most {high} for dictionary value @ data['{key}']. Got {value!r}")
    return value


def service(domain, name, data, eid):
    """Does what is asked, by the rules of Home Assistant."""
    if eid not in ENT: raise Refused("not_found", f"Entity {eid} not found")
    if ENT[eid][0] == "unavailable": return
    own = eid.split(".")[0]
    if own != domain: raise Refused("service_validation_error", f"{eid} does not belong to {domain}")
    state, attr = ENT[eid][0], dict(ENT[eid][1])
    features = attr.get("supported_features", 0)

    def allow(*keys):
        extra = set(data) - set(keys)
        if extra: raise Refused("invalid_format", f"extra keys not allowed @ data['{sorted(extra)[0]}']")

    def need(bits):
        if not features & bits: raise Refused("service_validation_error", f"Entity {eid} does not support this service.")

    key = f"{domain}.{name}"
    if key == "light.turn_on":
        allow("brightness_pct", "color_temp_kelvin", "hs_color", "transition")
        if "color_temp_kelvin" in data and "hs_color" in data: raise Refused("invalid_format", "two or more values in the same group of exclusion 'Color descriptors'")
        state = "on"
        if "brightness_pct" in data: attr["brightness"] = round(number(data, "brightness_pct", 0, 100) * 2.55)
        elif attr.get("brightness") is None and attr["supported_color_modes"] != ["onoff"]: attr["brightness"] = 180
        attr["color_mode"] = attr.get("color_mode") or attr["supported_color_modes"][0]
        if "color_temp_kelvin" in data:
            attr.update(color_mode="color_temp", color_temp_kelvin=int(number(data, "color_temp_kelvin", 1000, 10000)), hs_color=[28.0, 60.0])
        if "hs_color" in data:
            hue, saturation = data["hs_color"]
            if not (0 <= hue <= 360 and 0 <= saturation <= 100): raise Refused("invalid_format", "hs_color")
            attr.update(color_mode="hs", hs_color=[hue, saturation], color_temp_kelvin=None)
    elif key == "light.turn_off":
        allow("transition"); state = "off"; attr.update(brightness=None, color_mode=None)
        if "hs_color" in attr: attr.update(hs_color=None, color_temp_kelvin=None)
    elif key in ("switch.turn_on", "switch.turn_off", "input_boolean.turn_on", "input_boolean.turn_off", "automation.turn_on", "automation.turn_off"):
        allow(); state = name[5:]
    elif key == "fan.set_percentage":
        allow("percentage"); need(1); value = number(data, "percentage", 0, 100, True)
        steps = -(-value * 3 // 100); attr.update(percentage=int(steps * 100 / 3), preset_mode=None); state = "on" if steps else "off"
    elif key == "fan.turn_on": allow("percentage", "preset_mode"); state = "on"; attr["percentage"] = attr["percentage"] or 33
    elif key == "fan.turn_off": allow(); state = "off"; attr.update(percentage=0, preset_mode=None)
    elif key == "fan.oscillate": allow("oscillating"); need(2); assert isinstance(data["oscillating"], bool); attr["oscillating"] = data["oscillating"]
    elif key == "fan.set_direction": allow("direction"); need(4); assert data["direction"] in ("forward", "reverse"); attr["direction"] = data["direction"]
    elif key == "fan.set_preset_mode":
        allow("preset_mode"); need(8)
        if data["preset_mode"] not in attr["preset_modes"]: raise Refused("service_validation_error", "Preset mode is not valid")
        attr["preset_mode"] = data["preset_mode"]; state = "on"
    elif key == "climate.set_hvac_mode":
        allow("hvac_mode")
        if data["hvac_mode"] not in attr["hvac_modes"]: raise Refused("service_validation_error", "HVAC mode is not valid")
        state = data["hvac_mode"]; both = state == "heat_cool"
        attr.update(temperature=None if both else 20.5, target_temp_low=19 if both else None, target_temp_high=23 if both else None, hvac_action="off" if state == "off" else "idle")
    elif key == "climate.set_temperature":
        allow("temperature", "target_temp_low", "target_temp_high", "hvac_mode")
        if ("target_temp_low" in data) != ("target_temp_high" in data): raise Refused("invalid_format", "some but not all values in the same group of inclusion 'temperature'")
        for item in data: attr[item] = number(data, item, attr["min_temp"], attr["max_temp"])
        if "temperature" in data: attr["hvac_action"] = "heating" if data["temperature"] > attr["current_temperature"] else "idle"
    elif key in ("cover.open_cover", "cover.close_cover", "cover.set_cover_position", "cover.stop_cover"):
        need({"open_cover": 1, "close_cover": 2, "set_cover_position": 4, "stop_cover": 8}[name])
        allow(*(["position"] if name == "set_cover_position" else []))
        target = number(data, "position", 0, 100, True) if name == "set_cover_position" else 100 if name == "open_cover" else 0
        moving.get(eid) and moving.pop(eid).cancel()
        if name == "stop_cover": return change(eid, "open" if attr.get("current_position", 100) else "closed", attr)
        moving[eid] = asyncio.ensure_future(move(eid, target)); return
    elif key in ("lock.lock", "lock.unlock"):
        allow("code")
        if attr["code_format"] and not data.get("code"): raise Refused("service_validation_error", "Code is required")
        change(eid, name + "ing", attr); state = name + "ed"
        asyncio.get_running_loop().call_later(0.4, change, eid, state, attr); return
    elif key == "media_player.volume_set": allow("volume_level"); need(4); attr["volume_level"] = number(data, "volume_level", 0, 1)
    elif key == "media_player.volume_mute": allow("is_volume_muted"); need(8); attr["is_volume_muted"] = data["is_volume_muted"]
    elif key == "media_player.media_pause": allow(); need(1); state = "paused"
    elif key == "media_player.media_play": allow(); need(16384); state = "playing"
    elif key == "media_player.media_next_track": allow(); need(32); attr["media_title"] = "Next Song"
    elif key == "media_player.media_previous_track": allow(); need(16); attr["media_title"] = "Previous Song"
    elif key == "media_player.turn_off": allow(); need(256); state = "off"
    elif key == "media_player.turn_on": allow(); need(128); state = "idle"
    elif key in ("scene.turn_on", "script.turn_on"):
        allow()
        if eid == "scene.movie": service("light", "turn_on", {"brightness_pct": 15}, "light.pendant")
        else:
            service("light", "turn_off", {}, "light.pendant"); service("light", "turn_off", {}, "light.spots")
    else: raise Refused("not_found", f"Service {key} not found.")
    change(eid, state, attr)


moving = {}
async def move(eid, target):
    while True:
        attr = dict(ENT[eid][1]); now = attr.get("current_position", 100 if ENT[eid][0] == "open" else 0)
        if "current_position" not in attr:
            change(eid, "opening" if target else "closing", attr); await asyncio.sleep(0.8); return change(eid, "open" if target else "closed", attr)
        if now == target: return change(eid, "open" if target else "closed", attr)
        step = max(-10, min(10, target - now)); attr["current_position"] = now + step
        change(eid, "opening" if step > 0 else "closing", attr); await asyncio.sleep(0.15)


def change(eid, state, attr):
    """Tells only what is different, as subscribe_entities does."""
    old_state, old = ENT[eid][0], ENT[eid][1]
    plus = {"lc": time.time(), "c": secrets.token_hex(8)}
    if state != old_state: plus["s"] = state
    added = {k: v for k, v in attr.items() if k not in old or old[k] != v}
    if added: plus["a"] = added
    diff = {"+": plus}
    removed = [k for k in old if k not in attr]
    if removed: diff["-"] = {"a": removed}
    ENT[eid][0], ENT[eid][1] = state, attr
    for client in list(clients): client.event("entities", {"c": {eid: diff}})


class Client:
    def __init__(self, writer): self.writer, self.subs = writer, {}

    def send(self, message):
        data = json.dumps(message).encode(); size = len(data)
        head = b"\x81" + (bytes([size]) if size < 126 else b"\x7e" + struct.pack(">H", size) if size < 65536 else b"\x7f" + struct.pack(">Q", size))
        self.writer.write(head + data)

    def event(self, kind, event):
        for sid, name in self.subs.items():
            if name == kind: self.send({"id": sid, "type": "event", "event": event})

    def handle(self, m):
        mid, kind = m.get("id"), m.get("type")
        if not isinstance(mid, int) or mid <= self.last: return self.send({"id": mid, "type": "result", "success": False, "error": {"code": "id_reuse", "message": "Identifier values have to increase."}})
        self.last = mid
        ok = lambda result=None: self.send({"id": mid, "type": "result", "success": True, "result": result})
        if kind == "ping": return self.send({"id": mid, "type": "pong"})
        if kind == "get_config": return ok({"location_name": "Test Home", "unit_system": {"temperature": "°C"}, "version": "2026.12.3"})
        if kind == "config/area_registry/list": return ok([{"area_id": a, "name": n, "floor_id": None, "icon": None} for a, n in AREAS])
        if kind == "config/device_registry/list": return ok([{"id": d, "area_id": a, "name": d} for d, a in DEVICES.items()])
        if kind == "config/entity_registry/list_for_display":
            out = []
            for eid, (_, _, area, device, category, hidden) in ENT.items():
                entry = {"ei": eid, "pl": "test"}
                if area: entry["ai"] = area
                if device: entry["di"] = device
                if category: entry["ec"] = 0
                if hidden: entry["hb"] = True
                out.append(entry)
            return ok({"entity_categories": {"0": "config", "1": "diagnostic"}, "entities": out})
        if kind == "subscribe_events":
            if limited: return self.send({"id": mid, "type": "result", "success": False, "error": {"code": "unauthorized", "message": "Unauthorized"}})
            self.subs[mid] = m["event_type"]; return ok()
        if kind == "subscribe_entities":
            self.subs[mid] = "entities"; ok()
            # More than 1 MB, because a real house is that large too.
            filler = {f"sensor.filler_{i}": {"s": "1", "a": {"friendly_name": "x" * 900}, "c": "x", "lc": 1.0} for i in range(1500)}
            return self.send({"id": mid, "type": "event", "event": {"a": {**{e: {"s": v[0], "a": v[1], "c": "x", "lc": 1.5} for e, v in ENT.items()}, **filler}}})
        if kind == "call_service":
            eid = m.get("target", {}).get("entity_id"); entry = {"service": f"{m['domain']}.{m['service']}", "entity": eid, "data": m.get("service_data", {})}
            calls.append(entry)
            try:
                service(m["domain"], m["service"], m.get("service_data", {}), eid)
            except (Refused, AssertionError, KeyError) as error:
                entry["refused"] = getattr(error, "message", repr(error))
                return self.send({"id": mid, "type": "result", "success": False, "error": {"code": getattr(error, "code", "unknown_error"), "message": entry["refused"]}})
            return ok({"context": {"id": "x"}, "response": None})
        self.send({"id": mid, "type": "result", "success": False, "error": {"code": "unknown_command", "message": "Unknown command."}})


async def websocket(reader, writer, headers):
    accept = base64.b64encode(hashlib.sha1((headers["sec-websocket-key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
    writer.write(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n".encode())
    client = Client(writer); client.last = 0; client.send({"type": "auth_required", "ha_version": "2026.12.3"})
    ready = False
    try:
        while True:
            head = await reader.readexactly(2); size = head[1] & 127
            if size == 126: size = struct.unpack(">H", await reader.readexactly(2))[0]
            elif size == 127: size = struct.unpack(">Q", await reader.readexactly(8))[0]
            mask = await reader.readexactly(4); data = bytes(b ^ mask[i % 4] for i, b in enumerate(await reader.readexactly(size)))
            if head[0] & 15 == 8: break
            if head[0] & 15 not in (0, 1): continue
            message = json.loads(data)
            if ready: client.handle(message)
            elif message.get("type") == "auth" and message.get("access_token") in access:
                client.send({"type": "auth_ok", "ha_version": "2026.12.3"}); ready = True; clients.add(client)
            else: client.send({"type": "auth_invalid", "message": "Invalid access token or password"}); break
            await writer.drain()
    except (asyncio.IncompleteReadError, ConnectionError): pass
    finally: clients.discard(client); writer.close()


def tokens(form):
    kind = form.get("grant_type")
    if kind == "authorization_code":
        if codes.pop(form.get("code"), None) != form.get("client_id"): return 400, {"error": "invalid_request", "error_description": "Invalid code"}
        value = secrets.token_hex(16); refresh[value] = form["client_id"]
    elif kind == "refresh_token":
        value = form.get("refresh_token")
        if refresh.get(value) != form.get("client_id"): return 400, {"error": "invalid_grant"}
    else: return 400, {"error": "unsupported_grant_type"}
    token = secrets.token_hex(16); access.add(token)
    out = {"access_token": token, "token_type": "Bearer", "expires_in": 1800}
    if kind == "authorization_code": out["refresh_token"] = value
    return 200, out


async def http(reader, writer):
    try:
        method, target, _ = (await reader.readline()).decode().split(" ", 2); headers = {}
        while (line := (await reader.readline()).decode().strip()): key, value = line.split(":", 1); headers[key.lower()] = value.strip()
        url = urlparse(target); query = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path == "/api/websocket": return await websocket(reader, writer, headers)
        body = (await reader.readexactly(int(headers.get("content-length", 0)))).decode(); form = {k: v[0] for k, v in parse_qs(body).items()}
        status, kind, extra, out = 200, "application/json", "", ""
        if url.path == "/manifest.json": out = json.dumps({"name": "Home Assistant", "short_name": "Assistant"})
        elif url.path == "/auth/authorize" and method == "GET":
            client, back = urlparse(query["client_id"]), urlparse(query["redirect_uri"])
            if (client.scheme, client.netloc) != (back.scheme, back.netloc): status, out = 400, "Invalid redirect URI"
            else:
                kind = "text/html; charset=utf-8"; fields = "".join(f'<input type=hidden name="{k}" value="{html.escape(v)}">' for k, v in query.items())
                out = f'<meta name=viewport content="width=device-width"><body style="font:18px system-ui;padding:24px"><h2>Test Home</h2><form method=post action="/auth/authorize">{fields}<p><input name=user aria-label="User name" style="font-size:18px" autocapitalize=off></p><p><input name=password type=password aria-label="Password" style="font-size:18px"></p><button style="font-size:18px">Sign In</button></form>'
        elif url.path == "/auth/authorize":
            if (form.get("user"), form.get("password")) != ("test", "test"): status, out = 403, "Wrong password"
            else:
                code = secrets.token_hex(16); codes[code] = form["client_id"]; status = 302
                extra = f"Location: {form['redirect_uri']}?code={code}&state={form['state']}\r\n"
        elif url.path == "/auth/token": status, out = tokens(form); out = json.dumps(out)
        elif url.path == "/auth/revoke": refresh.pop(form.get("token"), None); calls.append({"service": "auth.revoke", "entity": None, "data": {}})
        elif url.path == "/_test/log": out = json.dumps({"calls": calls, "connected": len(clients), "refresh": len(refresh)}); query.get("clear") and calls.clear()
        elif url.path == "/_test/drop": [c.writer.close() for c in list(clients)]
        elif url.path == "/_test/limit": limited.append(True)
        elif url.path == "/_test/set":
            item = ENT[query["id"]]; change(query["id"], query.get("state", item[0]), {**item[1], **json.loads(query.get("attributes", "{}"))})
        elif url.path == "/_test/state": out = json.dumps({"state": ENT[query["id"]][0], **ENT[query["id"]][1]})
        else: status, out = 404, "{}"
        data = out.encode(); writer.write(f"HTTP/1.1 {status} X\r\nContent-Type: {kind}\r\n{extra}Content-Length: {len(data)}\r\nConnection: close\r\n\r\n".encode() + data); await writer.drain(); writer.close()
    except (ValueError, KeyError, ConnectionError, asyncio.IncompleteReadError): writer.close()


async def main():
    server = await asyncio.start_server(http, "127.0.0.1", PORT)
    print(f"http://127.0.0.1:{server.sockets[0].getsockname()[1]}", flush=True)
    async with server: await server.serve_forever()

if "--with-parent" in sys.argv:
    threading.Thread(target=lambda: (sys.stdin.read(), os._exit(0)), daemon=True).start()
asyncio.run(main())
