extends Node
## Autoload "Net". One small message layer used for online and LAN play: over ENet, or over WebSocket for browsers.
## The dedicated server and the LAN host both own a RoomServer; clients only send requests.

signal connected
signal connection_lost(reason: String, retrying: bool)
signal rooms_listed(list: Array)
signal room_updated(room: Dictionary)
signal room_left(reason: String)
signal room_locked(code: String, wrong: bool)     # that room wants a passcode, or another one
signal failed(message: String)
signal match_started(state: Dictionary)
signal snapshot(shared: PackedByteArray, own: PackedByteArray)
signal match_events(list: Array)

enum C2S { HELLO, LIST, CREATE, JOIN, LEAVE, SET, START, CONFIG, SYNC, LOADED }
enum S2C { WELCOME, LIST, ROOM, LEFT, ERROR, MATCH, EVENTS, CLOSING, LOCKED }
const PORT := 7777
const LAN_PORT := 7778
## Where Play Online goes unless Settings says otherwise. WebSocket, because Render passes no UDP on.
const ONLINE := "wss://riot-rumble-server.onrender.com/play"
const WAKE_SECONDS := 100.0      # a free server sleeps when nobody plays, and needs about a minute to get up
const RANGE_CODER := 1   # ENetConnection.COMPRESS_RANGE_CODER
## Browsers have no UDP. They play online over WebSocket (WebLink, WebGate), and a match against bots runs inside the page.
static var web := OS.has_feature("web")

var server: RoomServer
var gate: WebGate       # the server's door for browsers
var link: WebLink       # this player's connection through it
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
var _wake_until := 0.0

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_lost.bind("Could not reach the server"))
	multiplayer.server_disconnected.connect(_on_lost.bind("Connection lost"))
	multiplayer.peer_disconnected.connect(func(id): if server: server.peer_gone(id))

func _process(_dt: float) -> void:
	if link: link.poll()
	if _want and _retry_at > 0.0 and Time.get_ticks_msec() / 1000.0 > _retry_at:
		_retry_at = 0.0
		_open()

# ---------------------------------------------------------------- connection

func host(port: int, max_peers: int, max_rooms: int, lan: bool, web_port := 0) -> Error:
	close()
	if not web:
		# Created by name, because the class does not exist in browser builds.
		var peer: Variant = ClassDB.instantiate("ENetMultiplayerPeer")
		var err: Error = peer.create_server(port, max_peers, 4)
		if err: return err
		peer.host.compress(RANGE_CODER)
		multiplayer.multiplayer_peer = peer
	if web_port:
		var gate_err := _open_gate(web_port, max_peers)
		if gate_err:
			close()
			return gate_err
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

func _open_gate(port: int, max_guests: int) -> Error:
	gate = WebGate.new()
	gate.message.connect(func(peer, op, data): if server: server.receive(peer, op, data))
	gate.input.connect(func(peer, bytes): if server: server.receive_input(peer, bytes))
	gate.gone.connect(func(peer): if server: server.peer_gone(peer))
	add_child(gate)
	return gate.open(port, max_guests)

## On our own server the website and the game share one address. On Render and itch.io the server is somewhere else, and so it is
## for a domain of our own that only points to the website on Render: every such domain has to be in this list.
static func web_address() -> String:
	if JavaScriptBridge.eval("/(^|\\.)(onrender\\.com|itch\\.(zone|io)|thefilipinovirtualassistant\\.com)$/.test(location.hostname)", true): return ONLINE
	return str(JavaScriptBridge.eval("(location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/play'", true))

func join(address: String, port := PORT, lan := false) -> void:
	if not (_want and token != "" and address == _address): token = ""
	close(true)
	_address = address
	_port = port
	is_lan = lan
	_want = true
	_retry = 0
	_wake_until = Time.get_ticks_msec() / 1000.0 + (WAKE_SECONDS if _is_web_socket() else 0.0)
	_open()

func _is_web_socket() -> bool:
	return _address.begins_with("ws://") or _address.begins_with("wss://")

func _open() -> void:
	if _is_web_socket():
		_open_link()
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

func _open_link() -> void:
	my_peer = 0
	link = WebLink.new()     # once closed it says nothing more
	link.opened.connect(func(id): my_peer = id; _greet())
	link.lost.connect(func(): _on_lost("Connection lost" if my_peer else "Could not reach the server"))
	link.message.connect(_handle)
	link.snapshot.connect(func(shared, own): snapshot.emit(shared, own))
	if link.open(_address) != OK: _on_lost("Bad address")

func _close_link() -> void:
	if link: link.close()
	link = null

func close(keep_token := false) -> void:
	_want = false
	_retry_at = 0.0
	if server:
		server.shutdown()
		server.queue_free()
		server = null
	if gate:
		gate.stop()
		gate.queue_free()
		gate = null
	_close_link()
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	room = {}
	if not keep_token: token = ""

func online() -> bool:
	return _want and my_peer != 0

func _on_connected() -> void:
	my_peer = multiplayer.get_unique_id()
	_greet()

func _greet() -> void:
	request(C2S.HELLO, {"v": Defs.VERSION, "name": player_name, "token": token})

func _on_lost(reason: String) -> void:
	if not _want: return
	my_peer = 0
	_close_link()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	# Someone already in a room gets several tries to come back; the server keeps the seat for a minute.
	if token != "" and not room.is_empty() and _retry < 12:
		_retry += 1
		_retry_at = Time.get_ticks_msec() / 1000.0 + 2.0
		connection_lost.emit(reason, true)
	elif token == "" and Time.get_ticks_msec() / 1000.0 < _wake_until:
		_retry_at = Time.get_ticks_msec() / 1000.0 + 3.0
		connection_lost.emit(reason, true)
	else:
		_want = false
		room = {}
		token = ""
		connection_lost.emit(reason, false)

# ---------------------------------------------------------------- messages

func request(op: int, data: Variant = null) -> void:
	if server: server.receive(1, op, data)
	elif link: link.send(op, data)
	elif my_peer: _c2s.rpc_id(1, op, data)

func send_input(bytes: PackedByteArray) -> void:
	if server: server.receive_input(1, bytes)
	elif link: link.send_input(bytes)
	elif my_peer: _input_msg.rpc_id(1, bytes)

## When several players leave at once, the ones not yet reported gone are still in the list but can no longer be reached.
func _there(peer: int) -> bool:
	if not peer in multiplayer.get_peers(): return false
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return enet == null or enet.get_peer(peer).get_state() == ENetPacketPeer.STATE_CONNECTED

func kick(peer: int) -> void:
	if peer < 0: gate.kick(peer)
	else: multiplayer.multiplayer_peer.disconnect_peer(peer)

func tell(peer: int, op: int, data: Variant = null) -> void:
	if peer == 1 and is_lan: _handle(op, data)
	elif peer < 0:
		if gate and gate.has(peer): gate.tell(peer, op, data)
	elif _there(peer): _s2c.rpc_id(peer, op, data)

func tell_snapshot(peer: int, shared: PackedByteArray, own: PackedByteArray) -> void:
	if peer == 1 and is_lan: snapshot.emit(shared, own)
	elif peer < 0:
		if gate and gate.has(peer): gate.tell_snapshot(peer, shared, own)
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
			# Another token: the server has given the seat away while the connection was gone. Otherwise the player would
			# sit in a lobby where no button does anything.
			var lost := room if token != "" and data.token != token else {}
			token = data.token
			_retry = 0
			if not lost.is_empty(): room = {}
			connected.emit()
			if not lost.is_empty():
				room_left.emit("The connection was lost")
				if not is_lan: request(C2S.JOIN, {"code": lost.code, "pass": lost.cfg.pass})      # in again, if the room is still there
		S2C.LIST: rooms_listed.emit(data)
		S2C.ROOM:
			room = data
			room_updated.emit(data)
		S2C.LEFT:
			room = {}
			room_left.emit(str(data))
		S2C.ERROR: failed.emit(str(data))
		S2C.LOCKED: room_locked.emit(data.code, data.wrong)
		S2C.MATCH: match_started.emit(data)
		S2C.EVENTS: match_events.emit(data)
		S2C.CLOSING:
			_want = false
			room = {}
			token = ""
			my_peer = 0
			connection_lost.emit(str(data), false)
			_close_link()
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
