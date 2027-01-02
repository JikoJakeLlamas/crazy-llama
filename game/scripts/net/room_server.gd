class_name RoomServer
extends Node
## Rooms, seats and matches. All client data is checked here before it is used.

const SEAT_SECONDS := 60.0
const LOAD_SECONDS := 20.0      # this long everybody waits for the slowest device, somebody alone three times as long
const WRONG_MAX := 5            # passcodes
const WRONG_SECONDS := 30.0
const PASS_LEAST := 4
const PASS_MOST := 8
const S := preload("res://scripts/net/net.gd").S2C
const C := preload("res://scripts/net/net.gd").C2S

class Member:
	var peer := 0
	var token := ""
	var name := ""
	var chr := 0
	var team := 0
	var ready := false
	var slot := -1
	var connected := true
	var lost_at := 0.0
	var loaded := false

class Room:
	var code := ""
	var cfg := {}
	var members: Array[Member] = []
	var sim: MatchSim
	var empty_since := 0.0
	var wait_until := 0.0      # the match stands still until everybody has loaded it, 0 = it runs

var rooms := {}          # code -> Room
var peers := {}          # peer -> {name, token, room, ops, inputs, window}
var max_rooms := 20
var lan := false
var verbose := false

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _log(s: String) -> void:
	if verbose: print("[%s] %s" % [Time.get_time_string_from_system(), s])

# ---------------------------------------------------------------- incoming

## Simple flood guard. Returns false when a client talks far more than the game ever does.
func _allow(peer: int, key: String, limit: int) -> bool:
	var p: Dictionary = peers.get(peer, {})
	if p.is_empty(): return true
	if now() - p.window > 1.0:
		p.window = now(); p.ops = 0; p.inputs = 0
	p[key] += 1
	if p[key] > limit * 5 and peer != 1:
		_log("kicked %d for flooding" % peer)
		Net.kick(peer)
	return p[key] <= limit

func receive(peer: int, op: int, data: Variant) -> void:
	if op == C.HELLO:
		if data is Dictionary: _hello(peer, data)
		return
	if not peers.has(peer) or not _allow(peer, "ops", 20): return
	var room: Room = rooms.get(peers[peer].room)
	match op:
		C.LIST: Net.tell(peer, S.LIST, _listed_rooms())
		C.CREATE:
			if data is Dictionary and not room: _create(peer, data)
		C.JOIN:
			# A code, or a code with the passcode of a private room.
			if data is String: data = {"code": data}
			if data is Dictionary and data.get("code") is String and not room: _join(peer, data.code.left(8).to_upper().strip_edges(), clean_pass(data.get("pass", "")))
		C.LEAVE:
			if room: _leave(room, peer)
		C.SET:
			if room and data is Dictionary: _update_member(room, _member(room, peer), data)
		C.CONFIG:
			if room and data is Dictionary and _is_host(room, peer) and not room.sim:
				room.cfg = clean_config(data)
				_fit_teams(room)
				_broadcast_room(room)
		C.START:
			if room and _is_host(room, peer): _start(room, peer)
		C.LOADED:
			if room and room.sim: _member(room, peer).loaded = true
		C.SYNC:
			if room and room.sim: Net.tell(peer, S.MATCH, _match_state(room, _member(room, peer)))

func receive_input(peer: int, b: PackedByteArray) -> void:
	if not peers.has(peer) or b.size() < 8 or b.size() > 36 or not _allow(peer, "inputs", 60): return
	var room: Room = rooms.get(peers[peer].room)
	if not room or not room.sim: return
	var m := _member(room, peer)
	if not m or m.slot < 0: return
	var n := mini(b.decode_u8(0), 5)
	if b.size() < 1 + n * 7: return
	for i in n:
		var o := 1 + i * 7
		room.sim.push_input(m.slot, b.decode_u32(o), Vector2(b.decode_s8(o + 4), b.decode_s8(o + 5)) / 127.0, b.decode_u8(o + 6))

static func clean_text(v: Variant, limit: int, fallback: String) -> String:
	var s := ""
	for c in str(v).strip_edges():
		if c.unicode_at(0) >= 32 and not c in "[]<>": s += c
	s = s.left(limit).strip_edges()
	return s if s != "" else fallback

static func _int(d: Dictionary, k: String, lo: int, hi: int, def: int) -> int:
	var v: Variant = d.get(k, def)
	return clampi(int(v), lo, hi) if v is int or v is float else def

## Capital letters and digits, so that it can be told to a friend across the room.
static func clean_pass(v: Variant) -> String:
	var s := ""
	if v is String:
		for c: String in v.left(40).to_upper():
			if (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"): s += c
	return s.left(PASS_MOST)

static func random_pass() -> String:
	return "%04d" % randi_range(0, 9999)

static func clean_config(d: Dictionary) -> Dictionary:
	var c := _clean_rules(d)
	# A private room always has a passcode, a public one never.
	c.pass = "" if c.public else clean_pass(d.get("pass", ""))
	if not c.public and c.pass.length() < PASS_LEAST: c.pass = random_pass()
	return c

static func _clean_rules(d: Dictionary) -> Dictionary:
	return {
		"name": clean_text(d.get("name", ""), 24, "Llama room"),
		"public": bool(d.get("public", true)) if d.get("public", true) is bool else true,
		"ffa": d.get("ffa", false) is bool and d.get("ffa", false),
		"elimination": d.get("elimination", false) is bool and d.get("elimination", false),
		"bots": not (d.get("bots", true) is bool) or d.get("bots", true),
		"best_of": [1, 3, 5][_int(d, "best_of", 0, 5, 1) / 2],
		"arena": _int(d, "arena", 0, Defs.ARENAS.size() - 1, 0),
		"size_a": _int(d, "size_a", 1, 10, 3),
		"size_b": _int(d, "size_b", 1, 10, 3),
		"ffa_size": _int(d, "ffa_size", 2, 20, 20),
		"difficulty": _int(d, "difficulty", 0, 2, 1),
	}

func _hello(peer: int, d: Dictionary) -> void:
	if d.get("v") is not int or d.v != Defs.VERSION:
		Net.tell(peer, S.ERROR, "This server runs a different game version")
		return
	var info := {"name": clean_text(d.get("name", ""), 14, "Player"), "token": "", "room": "", "ops": 0, "inputs": 0, "window": now()}
	var old: String = d.token if d.get("token") is String else ""
	# A returning player proves who they are with the secret token from their first visit.
	if old.length() == 32:
		for code in rooms:
			for m in rooms[code].members:
				if m.token == old:
					if peers.has(m.peer) and m.peer != peer: peers.erase(m.peer)
					info.token = old
					info.room = code
					m.peer = peer
					m.connected = true
					peers[peer] = info
					Net.tell(peer, S.WELCOME, {"token": old})
					_log("%s came back to %s" % [m.name, code])
					_broadcast_room(rooms[code])
					if rooms[code].sim and m.slot >= 0:
						var p: SimPlayer = rooms[code].sim.players[m.slot]
						p.connected = true
						p.queue.clear()
						p.ack = 0
						Net.tell(peer, S.MATCH, _match_state(rooms[code], m))
					return
	info.token = Crypto.new().generate_random_bytes(16).hex_encode()
	peers[peer] = info
	Net.tell(peer, S.WELCOME, {"token": info.token})

# ---------------------------------------------------------------- rooms

## Private rooms are in the list too, with a lock. Their passcode is known only to those inside.
func _listed_rooms() -> Array:
	var out := []
	for code in rooms:
		var r: Room = rooms[code]
		out.append({"code": code, "name": r.cfg.name, "ffa": r.cfg.ffa, "arena": r.cfg.arena, "players": r.members.size(), "max": capacity(r), "playing": r.sim != null, "locked": not r.cfg.public})
		if out.size() >= 50: break
	return out

static func capacity(r: Room) -> int:
	return r.cfg.ffa_size if r.cfg.ffa else r.cfg.size_a + r.cfg.size_b

func _create(peer: int, d: Dictionary) -> void:
	if rooms.size() >= max_rooms:
		Net.tell(peer, S.ERROR, "The server is full, try again soon")
		return
	var r := Room.new()
	while r.code == "" or rooms.has(r.code):
		r.code = ""
		for i in 5: r.code += "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[randi() % 32]
	r.cfg = clean_config(d)
	rooms[r.code] = r
	_log("room %s created" % r.code)
	_join(peer, r.code, r.cfg.pass)

func _join(peer: int, code: String, word := "") -> void:
	var r: Room = rooms.get(code)
	if not r:
		Net.tell(peer, S.ERROR, "No room with that code")
		return
	if not r.cfg.public and word != r.cfg.pass:
		if word != "":
			# Nobody gets to try all of them: after five wrong ones there is a pause.
			var p: Dictionary = peers[peer]
			if now() < p.get("locked_until", 0.0):
				Net.tell(peer, S.ERROR, "Too many wrong passcodes. Wait a moment")
				return
			p.wrong = p.get("wrong", 0) + 1
			if p.wrong % WRONG_MAX == 0: p.locked_until = now() + WRONG_SECONDS
		Net.tell(peer, S.LOCKED, {"code": code, "wrong": word != ""})
		return
	if r.members.size() >= capacity(r):
		Net.tell(peer, S.ERROR, "That room is full")
		return
	if r.sim:
		Net.tell(peer, S.ERROR, "That match has already started")
		return
	var m := Member.new()
	m.peer = peer
	m.token = peers[peer].token
	m.name = peers[peer].name
	m.chr = Avatar.random()
	m.team = 0 if _count(r, 0) * r.cfg.size_b <= _count(r, 1) * r.cfg.size_a and _count(r, 0) < r.cfg.size_a else 1
	r.members.append(m)
	peers[peer].room = code
	_fit_teams(r)
	_broadcast_room(r)

func _count(r: Room, team: int) -> int:
	return r.members.filter(func(m): return m.team == team).size()

func _fit_teams(r: Room) -> void:
	while r.members.size() > capacity(r):
		var m: Member = r.members.pop_back()
		if peers.has(m.peer): peers[m.peer].room = ""
		Net.tell(m.peer, S.LEFT, "The room got smaller")
	if r.cfg.ffa: return
	for m in r.members:
		if _count(r, 0) > r.cfg.size_a and m.team == 0: m.team = 1
		elif _count(r, 1) > r.cfg.size_b and m.team == 1: m.team = 0

func _member(r: Room, peer: int) -> Member:
	for m in r.members:
		if m.peer == peer: return m
	return null

func _is_host(r: Room, peer: int) -> bool:
	return _host(r) == peer

func _host(r: Room) -> int:
	for m in r.members:
		if m.connected: return m.peer
	return 0

func _update_member(r: Room, m: Member, d: Dictionary) -> void:
	if d.has("name") and not r.sim:      # a match keeps the names it began with
		m.name = clean_text(d.name, 14, m.name)
		if peers.has(m.peer): peers[m.peer].name = m.name
	if d.has("chr"): m.chr = Avatar.clean(_int(d, "chr", 0, Avatar.MAX, m.chr))
	if d.has("team") and not r.cfg.ffa:
		var t := _int(d, "team", 0, 1, m.team)
		if t != m.team and _count(r, t) < (r.cfg.size_a if t == 0 else r.cfg.size_b): m.team = t
	if d.get("ready") is bool: m.ready = d.ready
	_broadcast_room(r)

func _leave(r: Room, peer: int) -> void:
	var m := _member(r, peer)
	r.members.erase(m)
	if r.sim and m.slot >= 0:
		r.sim.players[m.slot].peer = 0     # a bot finishes the match for them
	if peers.has(peer): peers[peer].room = ""
	Net.tell(peer, S.LEFT, "")
	if r.members.is_empty(): _remove(r)
	else: _broadcast_room(r)

func _remove(r: Room) -> void:
	rooms.erase(r.code)
	_log("room %s closed" % r.code)

func peer_gone(peer: int) -> void:
	if not peers.has(peer): return
	var r: Room = rooms.get(peers[peer].room)
	peers.erase(peer)
	if not r: return
	var m := _member(r, peer)
	if not m: return
	if not r.sim:
		r.members.erase(m)
		if r.members.is_empty(): _remove(r)
		else: _broadcast_room(r)
		return
	m.connected = false
	m.lost_at = now()
	if m.slot >= 0: r.sim.players[m.slot].connected = false
	_broadcast_room(r)

func _broadcast_room(r: Room) -> void:
	var list := []
	for m in r.members:
		list.append({"peer": m.peer, "name": m.name, "chr": m.chr, "team": m.team, "ready": m.ready, "connected": m.connected})
	for m in r.members:
		if m.connected:
			Net.tell(m.peer, S.ROOM, {"code": r.code, "cfg": r.cfg, "members": list, "host": _host(r), "me": m.peer, "playing": r.sim != null, "max": capacity(r), "lan": lan})

func _start(r: Room, peer: int) -> void:
	if r.sim: return
	for m in r.members:
		if m.peer != peer and not m.ready:
			Net.tell(peer, S.ERROR, "Waiting for %s to be ready" % m.name)
			return
	var roster := []
	for m in r.members:
		m.slot = roster.size()
		roster.append({"name": m.name, "chr": m.chr, "team": m.team, "peer": m.peer, "difficulty": r.cfg.difficulty})
	if r.cfg.bots:
		var names := Defs.BOT_NAMES.duplicate()
		names.shuffle()
		var need := [r.cfg.size_a - _count(r, 0), r.cfg.size_b - _count(r, 1)]
		if r.cfg.ffa: need = [r.cfg.ffa_size - r.members.size(), 0]
		for t in 2:
			for i in need[t]:
				roster.append({"name": names[roster.size() % names.size()], "chr": Avatar.random(), "team": t, "peer": 0, "difficulty": r.cfg.difficulty})
	var teams := {}
	for e in roster: teams[e.team] = true
	if roster.size() < 2 or (not r.cfg.ffa and teams.size() < 2):
		Net.tell(peer, S.ERROR, "Both teams need a player. Turn bots on or invite a friend")
		return
	var c := r.cfg.duplicate()
	c.seed = randi()
	r.sim = MatchSim.new(c, roster)
	r.sim.events.clear()
	r.wait_until = now() + LOAD_SECONDS * (1.0 if r.members.size() > 1 else 3.0)
	for m in r.members: m.loaded = false
	for m in r.members:
		m.ready = false
		Net.tell(m.peer, S.MATCH, _match_state(r, m))
	_broadcast_room(r)
	_log("match in %s, %d players (%d human)" % [r.code, roster.size(), r.members.size()])

func _match_state(r: Room, m: Member) -> Dictionary:
	var d := r.sim.full_state()
	d.slot = m.slot
	return d

func _physics_process(_dt: float) -> void:
	for code in rooms.keys():
		var r: Room = rooms[code]
		if r.sim: _tick(r)
		if r.members.any(func(m): return m.connected): r.empty_since = 0.0
		elif r.empty_since == 0.0: r.empty_since = now()
		elif now() - r.empty_since > 30.0: _remove(r)

func _tick(r: Room) -> void:
	var sim := r.sim
	if r.wait_until > 0.0:
		if now() < r.wait_until and r.members.any(func(m): return m.connected and not m.loaded): return
		r.wait_until = 0.0
	sim.step()
	if not sim.events.is_empty():
		for m in r.members:
			if m.connected: Net.tell(m.peer, S.EVENTS, sim.events)
		sim.events = []
	if sim.tick % 3 != 2:     # 20 snapshots a second
		var shared := sim.shared_snapshot()
		for m in r.members:
			if m.connected and m.slot >= 0: Net.tell_snapshot(m.peer, shared, sim.own_snapshot(m.slot))
	for m in r.members.duplicate():
		if not m.connected and now() - m.lost_at > SEAT_SECONDS:
			r.members.erase(m)
			sim.players[m.slot].peer = 0
			_broadcast_room(r)
	if sim.finished:
		r.sim = null
		for m in r.members.duplicate():
			m.slot = -1
			if not m.connected: r.members.erase(m)
		if r.members.is_empty(): _remove(r)
		else: _broadcast_room(r)

func shutdown() -> void:
	for p in peers:
		if p != 1: Net.tell(p, S.CLOSING, "The host closed the game")
	# Give the goodbye a moment to arrive, closing at once would throw it away.
	var peer: Variant = multiplayer.multiplayer_peer
	if peer and peer.is_class("ENetMultiplayerPeer") and peer.host and not multiplayer.get_peers().is_empty():
		for i in 6:
			peer.host.flush()
			OS.delay_msec(12)
			peer.poll()
