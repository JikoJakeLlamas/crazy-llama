extends Node
## Autoload "Net". One small message layer over ENet used for online and LAN play.
## The dedicated server and the LAN host both own a RoomServer; clients only send requests.

signal connected
signal connection_lost(reason: String, retrying: bool)
signal rooms_listed(list: Array)
signal room_updated(room: Dictionary)
signal room_left(reason: String)
signal failed(message: String)
signal match_started(state: Dictionary)
signal snapshot(shared: PackedByteArray, own: PackedByteArray)
signal match_events(list: Array)

enum C2S { HELLO, LIST, CREATE, JOIN, LEAVE, SET, START, CONFIG, SYNC, LOADED }
enum S2C { WELCOME, LIST, ROOM, LEFT, ERROR, MATCH, EVENTS, CLOSING }
const PORT := 7777
const LAN_PORT := 7778
const RANGE_CODER := 1   # ENetConnection.COMPRESS_RANGE_CODER
## Browsers have no UDP. The web preview runs the match inside the page, against bots only.
static var web := OS.has_feature("web")

var server: RoomServer
var token := ""
var my_peer := 0
var room := {}
var player_name := "Player"
var is_lan := false
var _address := ""
var _port := PORT
var _retry := 0
var _retry_at := 0.0
var _want := false

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_lost.bind("Could not reach the server"))
	multiplayer.server_disconnected.connect(_on_lost.bind("Connection lost"))
	multiplayer.peer_disconnected.connect(func(id): if server: server.peer_gone(id))

func _process(_dt: float) -> void:
	if _want and _retry_at > 0.0 and Time.get_ticks_msec() / 1000.0 > _retry_at:
		_retry_at = 0.0
		_open()

# ---------------------------------------------------------------- connection

func host(port: int, max_peers: int, max_rooms: int, lan: bool) -> Error:
	close()
	if not web:
		# Created by name, because the class does not exist in browser builds.
		var peer: Variant = ClassDB.instantiate("ENetMultiplayerPeer")
		var err: Error = peer.create_server(port, max_peers, 4)
		if err: return err
		peer.host.compress(RANGE_CODER)
		multiplayer.multiplayer_peer = peer
	server = RoomServer.new()
	server.name = "RoomServer"
	server.max_rooms = max_rooms
	server.lan = lan
	add_child(server)
	is_lan = lan
	if lan:
		_want = true
		_on_connected()
	return OK

func join(address: String, port := PORT, lan := false) -> void:
	if not (_want and token != "" and address == _address): token = ""
	close(true)
	_address = address
	_port = port
	is_lan = lan
	_want = true
	_retry = 0
	_open()

func _open() -> void:
	if web:
		_on_lost("Browsers cannot join network matches")
		return
	var peer: Variant = ClassDB.instantiate("ENetMultiplayerPeer")
	var err: Error = peer.create_client(_address, _port, 4)
	if err:
		_on_lost("Bad address")
		return
	peer.host.compress(RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	get_tree().create_timer(5.0).timeout.connect(func():
		if multiplayer.multiplayer_peer == peer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
			_on_lost("Could not reach the server"))

func close(keep_token := false) -> void:
	_want = false
	_retry_at = 0.0
	if server:
		server.shutdown()
		server.queue_free()
		server = null
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	room = {}
	if not keep_token: token = ""

func online() -> bool:
	return _want and my_peer != 0

func _on_connected() -> void:
	my_peer = multiplayer.get_unique_id()
	request(C2S.HELLO, {"v": Defs.VERSION, "name": player_name, "token": token})

func _on_lost(reason: String) -> void:
	if not _want: return
	my_peer = 0
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	# Someone already in a room gets several tries to come back; the server keeps the seat for a minute.
	if token != "" and not room.is_empty() and _retry < 12:
		_retry += 1
		_retry_at = Time.get_ticks_msec() / 1000.0 + 2.0
		connection_lost.emit(reason, true)
	else:
		_want = false
		room = {}
		token = ""
		connection_lost.emit(reason, false)

# ---------------------------------------------------------------- messages

func request(op: int, data: Variant = null) -> void:
	if server: server.receive(1, op, data)
	elif my_peer: _c2s.rpc_id(1, op, data)

func send_input(bytes: PackedByteArray) -> void:
	if server: server.receive_input(1, bytes)
	elif my_peer: _input_msg.rpc_id(1, bytes)

## When several players leave at once, the ones not yet reported gone are still in the list but can no longer be reached.
func _there(peer: int) -> bool:
	if not peer in multiplayer.get_peers(): return false
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return enet == null or enet.get_peer(peer).get_state() == ENetPacketPeer.STATE_CONNECTED

func tell(peer: int, op: int, data: Variant = null) -> void:
	if peer == 1 and is_lan: _handle(op, data)
	elif _there(peer): _s2c.rpc_id(peer, op, data)

func tell_snapshot(peer: int, shared: PackedByteArray, own: PackedByteArray) -> void:
	if peer == 1 and is_lan: snapshot.emit(shared, own)
	elif _there(peer): _snap.rpc_id(peer, shared, own)

@rpc("any_peer", "call_remote", "reliable", 1)
func _c2s(op: int, data: Variant) -> void:
	if server: server.receive(multiplayer.get_remote_sender_id(), op, data)

@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _input_msg(bytes: PackedByteArray) -> void:
	if server: server.receive_input(multiplayer.get_remote_sender_id(), bytes)

@rpc("authority", "call_remote", "reliable", 1)
func _s2c(op: int, data: Variant) -> void:
	_handle(op, data)

@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _snap(shared: PackedByteArray, own: PackedByteArray) -> void:
	snapshot.emit(shared, own)

func _handle(op: int, data: Variant) -> void:
	match op:
		S2C.WELCOME:
			token = data.token
			_retry = 0
			connected.emit()
		S2C.LIST: rooms_listed.emit(data)
		S2C.ROOM:
			room = data
			room_updated.emit(data)
		S2C.LEFT:
			room = {}
			room_left.emit(str(data))
		S2C.ERROR: failed.emit(str(data))
		S2C.MATCH: match_started.emit(data)
		S2C.EVENTS: match_events.emit(data)
		S2C.CLOSING:
			_want = false
			room = {}
			token = ""
			my_peer = 0
			connection_lost.emit(str(data), false)
			(func(): multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()).call_deferred()

## Private IPv4 addresses of this device, for the LAN guide and discovery.
static func local_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10."): out.append(a)
		elif a.begins_with("172."):
			var n := int(a.get_slice(".", 1))
			if n >= 16 and n < 32: out.append(a)
	return out
