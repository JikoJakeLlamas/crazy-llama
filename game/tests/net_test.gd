extends Node
## Real network test, one process per role. See run-net-test.sh.
##   server <port> | create <port> <seconds> | join <port> <seconds> | drop <port> <seconds>
var role := ""
var port := 0
var secs := 0.0
var code_file := "user://net_test_code_%d.txt"
var pred: Predictor
var slot := -1
var snaps := 0
var bytes := 0
var evs := 0
var matches := 0
var dropped := false
var t := 0.0
var in_room := false
var started_at := 0.0
var worst := 0.0
var err := ""
var locked := 0           # times this player was asked for the passcode
var saw_name := false     # the player "join" has changed its name in the room, and this one saw it
var finder: LanFinder

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	role = a[0]
	port = int(a[1])
	secs = float(a[2])
	code_file = code_file % port
	Net.player_name = role
	if role == "lanhost" or role == "lanfind":
		_lan()
		return
	if role == "server":
		print("server: ", error_string(Net.host(port, 64, 5, false)))
		Net.server.verbose = true
		return
	Net.connected.connect(func():
		if not in_room:
			if role == "create": Net.request(Net.C2S.CREATE, {"name": "Test <b>room", "size_a": 10, "size_b": 10, "arena": 0, "public": false, "pass": " llama-7 ", "best_of": 3, "size_x": [1], "difficulty": "x"})
			else: _try_join())
	Net.failed.connect(func(m): err += m + "; "; print(role, " error: ", m))
	Net.room_locked.connect(func(code, wrong):
		locked += 1
		if wrong != (locked == 2): err += "asked wrongly; "
		Net.request(Net.C2S.JOIN, {"code": code, "pass": "LLAMA8" if locked == 1 else "llama7"}))
	Net.room_updated.connect(_room)
	Net.match_started.connect(func(d):
		matches += 1
		slot = d.slot
		pred = Predictor.new(Arena.get_arena(d.arena))
		pred.me.slot = slot
		started_at = t
		get_tree().create_timer(0.5).timeout.connect(func(): Net.request(Net.C2S.LOADED)))
	Net.match_events.connect(func(l): evs += l.size(); bytes += var_to_bytes(l).size())
	Net.snapshot.connect(_snap)
	Net.join("127.0.0.1", port)

func _lan() -> void:
	set_physics_process(false)
	finder = LanFinder.new()
	add_child(finder)
	if role == "lanhost":
		Net.connected.connect(func(): Net.request(Net.C2S.CREATE, {"name": "Living room", "size_a": 2, "size_b": 2}))
		print("lanhost: ", error_string(Net.host(port, 19, 1, true)), ", discovery ", finder.start_host())
		Net.room_updated.connect(func(r): if r.members.size() == 2: matches = 1)
		await get_tree().create_timer(secs).timeout
		print("lanhost: ", "PASS" if matches else "FAIL")
		Net.close()
		get_tree().quit()
		return
	finder.start_search()
	var list: Array = await finder.found
	while list.is_empty(): list = await finder.found
	print("lanfind: found ", list[0].name, " at ", list[0].ip)
	var ended := [""]
	Net.connection_lost.connect(func(why, again): ended[0] = "%s, retry %s" % [why, again])
	Net.connected.connect(func(): Net.request(Net.C2S.JOIN, list[0].code))
	Net.join(list[0].ip, port, true)
	await Net.room_updated
	print("lanfind: joined ", Net.room.cfg.name)
	while ended[0] == "": await get_tree().process_frame
	print("lanfind: host left -> ", ended[0], "  ", "PASS" if ended[0].begins_with("The host closed") else "FAIL")
	get_tree().quit()

func _try_join() -> void:
	if not FileAccess.file_exists(code_file):
		get_tree().create_timer(0.3).timeout.connect(_try_join)
		return
	Net.request(Net.C2S.JOIN, FileAccess.get_file_as_string(code_file))

func _room(r: Dictionary) -> void:
	if not in_room:
		in_room = true
		if role == "create":
			var f := FileAccess.open(code_file, FileAccess.WRITE)
			f.store_string(r.code)
			f.close()
		else: Net.request(Net.C2S.SET, {"ready": true, "team": 99, "chr": -5})
		if role == "join": Net.request(Net.C2S.SET, {"name": " <New> name that is too long"})
	if r.members.any(func(m): return m.name == "New name that"): saw_name = true
	if role == "create" and not r.playing and matches == 0 and r.members.size() == 3 and saw_name and r.members.filter(func(m): return m.ready).size() == 2:
		Net.request(Net.C2S.START)

func _snap(shared: PackedByteArray, own: PackedByteArray) -> void:
	snaps += 1
	bytes += shared.size() + own.size()
	if pred:
		var o := 8 + slot * 13
		pred.correct(shared.decode_u32(0), own, shared.decode_u8(o + 9) / 256.0 * TAU)
		worst = maxf(worst, pred.error.length())

func _physics_process(dt: float) -> void:
	t += dt
	if role == "server":
		if t > secs: Net.close(); get_tree().quit()
		return
	if pred and Net.online():
		var mv := Vector2.from_angle(t * 0.7 + slot)
		Net.send_input(pred.tick(mv, (Defs.B_JUMP if int(t * 30) % 50 == 0 else 0) | (Defs.B_DODGE if int(t * 30) % 70 == 0 else 0) | (Defs.B_PUNCH if int(t * 30) % 40 == 0 else 0)))
	if role == "drop" and matches == 1 and not dropped and t - started_at > 5.0:
		dropped = true
		print("drop: cutting the line")
		multiplayer.multiplayer_peer.close()
		Net._on_lost("test")
	if t > secs: _finish()

func _finish() -> void:
	set_physics_process(false)
	var live := t - started_at
	print("%s: room %s, slot %d, matches %d, %.1f snapshots/s, %.1f KB/s, events %d, corrections %d, worst error %.2f m, errors [%s]" % [role, in_room, slot, matches, snaps / live, bytes / 1024.0 / live, evs, pred.corrections if pred else -1, worst, err])
	var good := in_room and saw_name and err == "" and locked == (0 if role == "create" else 2) and matches == (2 if role == "drop" else 1) and snaps > 40 and evs > 10
	print("%s: %s" % [role, "PASS" if good else "FAIL"])
	Net.close()
	get_tree().quit(0 if good else 1)
