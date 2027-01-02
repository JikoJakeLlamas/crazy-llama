class_name LanFinder
extends Node
## Finds LAN rooms. It asks by broadcast and also asks every address of the local /24 network
## directly, because many phones and hotspots drop broadcast packets.

signal found(rooms: Array)
const ASK := "CRAZYLLAMA?"
const ANSWER := "CRAZYLLAMA!"
var hosting := false
var _udp := PacketPeerUDP.new()
var _rooms := {}
var _targets := PackedStringArray()
var _next := 0
var _wait := 0.0
var error := ""

func start_host() -> bool:
	hosting = true
	if _udp.bind(Net.LAN_PORT) != OK:
		error = "Friends cannot find this room automatically, share the IP address instead"
		return false
	return true

func start_search() -> bool:
	hosting = false
	_udp.set_broadcast_enabled(true)
	if _udp.bind(0) != OK:
		error = "Searching is blocked on this device, type the IP address instead"
		return false
	return true

func _process(dt: float) -> void:
	while _udp.get_available_packet_count() > 0:
		var text := _udp.get_packet().get_string_from_utf8()
		var ip := _udp.get_packet_ip()
		if hosting and text == ASK and Net.server:
			for code in Net.server.rooms:
				var r: RoomServer.Room = Net.server.rooms[code]
				var info := {"name": r.cfg.name, "code": code, "players": r.members.size(), "max": RoomServer.capacity(r), "arena": r.cfg.arena, "playing": r.sim != null, "locked": not r.cfg.public, "v": Defs.VERSION, "port": Net.PORT}
				_udp.set_dest_address(ip, _udp.get_packet_port())
				_udp.put_packet((ANSWER + JSON.stringify(info)).to_utf8_buffer())
		elif not hosting and text.begins_with(ANSWER) and text.length() < 600:
			var d: Variant = JSON.parse_string(text.substr(ANSWER.length()))
			if d is Dictionary and d.get("v") == Defs.VERSION and d.get("code") is String:
				_rooms[ip] = {"ip": ip, "seen": Time.get_ticks_msec(), "name": RoomServer.clean_text(d.get("name"), 24, "Room"), "code": d.code.left(5),
					"players": int(d.get("players", 0)), "max": int(d.get("max", 0)), "arena": clampi(int(d.get("arena", 0)), 0, 4), "playing": d.get("playing") == true, "locked": d.get("locked") == true, "port": clampi(int(d.get("port", Net.PORT)), 1, 65535)}
				_publish()
	if hosting: return
	_wait -= dt
	if _wait <= 0.0:
		_wait = 4.0
		_targets = ["255.255.255.255", "127.0.0.1"]
		for a in Net.local_addresses():
			var base := a.substr(0, a.rfind(".") + 1)
			_targets.append(base + "255")
			for i in range(1, 255): _targets.append(base + str(i))
		_next = 0
		for ip in _rooms.keys():
			if Time.get_ticks_msec() - _rooms[ip].seen > 9000: _rooms.erase(ip)
		_publish()
	for i in 8:
		if _next >= _targets.size(): break
		_udp.set_dest_address(_targets[_next], Net.LAN_PORT)
		_udp.put_packet(ASK.to_utf8_buffer())
		_next += 1

func _publish() -> void:
	# The same host can answer on several addresses, show it once.
	var by_code := {}
	for ip in _rooms: by_code[_rooms[ip].code] = _rooms[ip]
	found.emit(by_code.values())

func _exit_tree() -> void:
	_udp.close()
