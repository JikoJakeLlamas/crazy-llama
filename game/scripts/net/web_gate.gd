class_name WebGate
extends Node
## Lets browsers into the online server. Their numbers are negative, those of ENet players are positive, so that
## both can sit in the same room. Caddy stands in front of it and does the encryption, see deploy/Caddyfile.

signal message(peer: int, op: int, data: Variant)
signal input(peer: int, bytes: PackedByteArray)
signal gone(peer: int)

const PING := 5.0
const HANDSHAKE_SECONDS := 5.0
const MAX_PACKETS := 600       # from one player between two pings; the game sends about 30 a second, so 150
const LAGGING := 16384         # bytes still waiting to go out: skip snapshots, the next one replaces them anyway
const BUFFER := 1 << 17

class Guest:
	var socket := WebSocketPeer.new()
	var since := 0.0
	var is_open := false
	var packets := 0

var _tcp := TCPServer.new()
var _guests := {}              # peer -> Guest
var _max := 0
var _last_id := -1
var _ping := 0.0

## Listens on this machine only, never on the internet.
func open(port: int, max_guests: int) -> Error:
	_max = max_guests
	return _tcp.listen(port, "127.0.0.1")

func stop() -> void:
	_tcp.stop()
	for peer in _guests: _guests[peer].socket.close(1001)
	# Give the goodbye a moment to leave.
	for i in 6:
		for peer in _guests: _guests[peer].socket.poll()
		if not _guests.is_empty(): OS.delay_msec(12)
	_guests.clear()

func has(peer: int) -> bool:
	return _guests.has(peer) and _guests[peer].socket.get_ready_state() == WebSocketPeer.STATE_OPEN

func kick(peer: int) -> void:
	if _guests.has(peer): _guests[peer].socket.close(1008)

func tell(peer: int, op: int, data: Variant) -> void:
	_send(peer, WebLink.pack(WebLink.MESSAGE, var_to_bytes([op, data])))

func tell_snapshot(peer: int, shared: PackedByteArray, own: PackedByteArray) -> void:
	if _guests[peer].socket.get_current_outbound_buffered_amount() > LAGGING: return
	_send(peer, WebLink.pack_snapshot(shared, own))

## A message that does not fit would be missing for good, so that player has to connect again.
func _send(peer: int, packet: PackedByteArray) -> void:
	if _guests[peer].socket.send(packet) != OK: _guests[peer].socket.close(1013)

func _process(dt: float) -> void:
	while _tcp.is_connection_available(): _welcome(_tcp.take_connection())
	_ping += dt
	var is_ping_due := _ping > PING
	if is_ping_due: _ping = 0.0
	for peer in _guests.keys():
		_serve(peer, _guests[peer], dt)
		if is_ping_due and has(peer):
			_guests[peer].packets = 0
			_send_id(peer)

func _welcome(tcp: StreamPeerTCP) -> void:
	if _guests.size() >= _max:
		tcp.disconnect_from_host()
		return
	tcp.set_no_delay(true)
	var g := Guest.new()
	g.socket.outbound_buffer_size = BUFFER
	g.socket.heartbeat_interval = PING
	if g.socket.accept_stream(tcp) != OK: return
	_last_id -= 1
	_guests[_last_id] = g

func _serve(peer: int, g: Guest, dt: float) -> void:
	g.socket.poll()
	match g.socket.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			g.since += dt
			if g.since > HANDSHAKE_SECONDS: _guests.erase(peer)
		WebSocketPeer.STATE_OPEN:
			if not g.is_open:
				g.is_open = true
				_send_id(peer)
			while has(peer) and g.socket.get_available_packet_count() > 0:
				g.packets += 1
				if g.packets > MAX_PACKETS: kick(peer)
				else: _read(peer, g.socket.get_packet())
		WebSocketPeer.STATE_CLOSED:
			_guests.erase(peer)
			if g.is_open: gone.emit(peer)

func _send_id(peer: int) -> void:
	var id := PackedByteArray([0, 0, 0, 0])
	id.encode_s32(0, peer)
	_send(peer, WebLink.pack(WebLink.ID, id))

func _read(peer: int, packet: PackedByteArray) -> void:
	if packet.is_empty(): return
	match packet[0]:
		WebLink.MESSAGE:
			var m := WebLink.unpack_message(packet.slice(1))
			if m.is_empty(): kick(peer)
			else: message.emit(peer, m[0], m[1])
		WebLink.FAST: input.emit(peer, packet.slice(1))
