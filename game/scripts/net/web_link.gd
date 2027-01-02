class_name WebLink
extends RefCounted
## One player's connection over WebSocket, for browsers, which have no UDP. WebGate is the other end.
## Every packet is one byte that says what it is, then the content.

enum { MESSAGE, FAST, ID }     # [op, data] as a variant; input or a snapshot; the server's number for this player
const SILENCE := 15.0          # the server says something every WebGate.PING seconds
const ASLEEP := 20.0           # a browser stops hidden pages, after this long it is better to join again
const BUFFER := 1 << 19

signal opened(id: int)
signal lost
signal message(op: int, data: Variant)
signal snapshot(shared: PackedByteArray, own: PackedByteArray)

var _socket := WebSocketPeer.new()
var _id := 0
var _quiet := 0.0
var _last := 0

func open(url: String) -> Error:
	_socket.inbound_buffer_size = BUFFER
	_socket.handshake_timeout = SILENCE
	_last = Time.get_ticks_msec()
	return _socket.connect_to_url(url)

func close() -> void:
	_socket.close()

func poll() -> void:
	var passed := (Time.get_ticks_msec() - _last) / 1000.0
	_last = Time.get_ticks_msec()
	_quiet += minf(passed, 1.0)     # a page that was busy loading has not read its mail yet
	_socket.poll()
	if _socket.get_ready_state() == WebSocketPeer.STATE_CLOSED or _quiet > SILENCE or (_id != 0 and passed > ASLEEP):
		lost.emit()
		return
	while _socket.get_ready_state() == WebSocketPeer.STATE_OPEN and _socket.get_available_packet_count() > 0:
		_quiet = 0.0
		_read(_socket.get_packet())

func send(op: int, data: Variant) -> void:
	_send(pack(MESSAGE, var_to_bytes([op, data])))

func send_input(bytes: PackedByteArray) -> void:
	_send(pack(FAST, bytes))

func _send(packet: PackedByteArray) -> void:
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN: _socket.send(packet)

func _read(packet: PackedByteArray) -> void:
	if packet.is_empty(): return
	var body := packet.slice(1)
	match packet[0]:
		MESSAGE:
			var m := unpack_message(body)
			if not m.is_empty(): message.emit(m[0], m[1])
		FAST:
			if body.size() < 2 or body.size() < 2 + body.decode_u16(0): return
			var end := 2 + body.decode_u16(0)
			snapshot.emit(body.slice(2, end), body.slice(end))
		ID:
			if body.size() != 4 or _id != 0: return
			_id = body.decode_s32(0)
			opened.emit(_id)

static func pack(kind: int, body: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([kind])
	out.append_array(body)
	return out

static func pack_snapshot(shared: PackedByteArray, own: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([FAST, 0, 0])
	out.encode_u16(1, shared.size())
	out.append_array(shared)
	out.append_array(own)
	return out

## [op, data], or nothing if the bytes are not a message. Objects are never read.
static func unpack_message(body: PackedByteArray) -> Array:
	if body.size() < 8 or not body.has_encoded_var(0): return []
	var v: Variant = bytes_to_var(body)
	return v if v is Array and v.size() == 2 and v[0] is int else []
