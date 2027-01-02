extends Node
## Drives the real app through its screens in a window and saves screenshots.
## Usage: godot --path game res://tests/shots.tscn -- <output folder> <menus|match arena seconds|results> [ffa]
var app: App
var out := ""
var brain: BotBrain
var frames := 0
var spent := 0.0
var slowest := 0.0

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	get_window().size = Vector2i(1280, 720)
	for s in a: if s.begins_with("size="): get_window().size = Vector2i(int(s.get_slice("=", 1).get_slice("x", 0)), int(s.get_slice("x", 1)))
	for s in a: if s.begins_with("zoom="): Settings.data.zoom = float(s.get_slice("=", 1))
	app = App.new()
	add_child(app)
	Settings.frozen = true
	Settings.data.name = "Tester"
	Settings.data.quality = 0 if "low" in a else 1
	Settings.apply(get_viewport())
	if "uncapped" in a:
		app.set_process(false)
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Net.failed.connect(func(m): print("net error: ", m))
	Net.connection_lost.connect(func(m, _r): print("lost: ", m))
	get_tree().create_timer(50.0).timeout.connect(func(): print("WATCHDOG"); get_tree().quit(1))
	await wait(0.3)
	if a[1] == "menus": await menus()
	elif a[1] == "poses": await poses()
	elif a[1] == "looks": await looks()
	elif a[1] == "moves": await moves()
	elif a[1] == "world": await world()
	else: await match_(int(a[2]), float(a[3]), "ffa" in a, "touch" in a, "results" in a)
	Net.close()
	get_tree().quit()

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [out, n], 0.82)

## Look number i of a varied but fixed series.
static func some_look(i: int) -> int:
	var c := 0
	for s in Avatar.COUNT.size(): c = Avatar.with(c, s, i if s < 2 else i / 2 + s * (i % 3))
	return c

func menus() -> void:
	await wait(1.0); await shot("home")
	Settings.data.avatar = some_look(7)
	app.characters(); await wait(0.9); await shot("characters")
	for b in app.root.find_children("*", "Button", true, false):
		if b.text == "Female": b.pressed.emit(); break
	(app.root.find_child("HairNext", true, false) as Button).pressed.emit()
	await wait(0.9); await shot("characters_face")
	app.how_to(); await wait(0.4); await shot("howto")
	for b in app.root.find_children("*", "Button", true, false):
		if b.text == "Items": b.pressed.emit(); break
	await wait(0.2); await shot("howto_items")
	app.settings(); await wait(0.4); await shot("settings")
	app.controls(); await wait(0.3); await shot("controls")
	var e: PadEditor = app.root.get_node("controls")
	e.pick("grab"); e._sliders.size[0].value = 1.5; e._sliders.opacity[0].value = 0.4
	await wait(0.2); await shot("controls_one")
	Settings.data.pad = {}
	app.online(); await wait(0.5); await shot("online")
	app.lan_screen(); await wait(0.5); await shot("lan")
	app.create_room(); await wait(0.4); await shot("create")
	app.lan = true
	app.cfg.public = false; app.cfg.pass = "4821"
	app.create_room(); await wait(0.4); await shot("create_private")
	app.lan_screen()
	app._on_lan_found([{"ip": "1", "port": 1, "code": "A", "name": "Open room", "players": 3, "max": 20, "playing": false, "locked": false}, {"ip": "1", "port": 1, "code": "B", "name": "Friends only", "players": 2, "max": 6, "playing": false, "locked": true}])
	await wait(0.02); await shot("lan_rooms")
	app._ask_pass("B", true); await wait(0.3); await shot("ask_pass")

func match_(arena: int, secs: float, ffa: bool, touch: bool, to_results: bool) -> void:
	app.lan = true
	if "private" in OS.get_cmdline_user_args(): app.cfg.merge({"public": false, "pass": "4821"}, true)
	app.cfg.merge({"arena": arena, "size_a": 10, "size_b": 10, "ffa": ffa, "bots": true, "difficulty": 1, "name": "Test room"}, true)
	Net.player_name = "Tester"
	print("host: ", error_string(Net.host(7790 + arena, 19, 1, true)))
	await wait(0.5)
	await shot("lobby%d" % arena)
	app._start_match()
	await wait(0.35)
	await shot("loading%d_a" % arena)
	while app.loading:
		await shot("loading%d_b" % arena)
		await wait(0.05)
	print("after start: screen ", app.screen, ", room playing ", Net.room.get("playing"))
	var g := app.game
	if not g: get_tree().quit(1); return
	if touch: g.pad.touch = true
	var sim: MatchSim = Net.server.rooms.values()[0].sim
	brain = BotBrain.new(0, 1, 7)
	g.bot_input = func():
		sim.path_budget = 3
		return brain.tick(sim, sim.players[g.me]) if sim.in_play() else [Vector2.ZERO, 0]
	await wait(0.4)
	await shot("arena%d_a" % arena)
	sim.phase_t = minf(sim.phase_t, 0.3)
	await wait(0.6)
	if "effects" in OS.get_cmdline_user_args(): await effects(g)
	if "bomb" in OS.get_cmdline_user_args(): await bomb(g)
	if "sand" in OS.get_cmdline_user_args(): await sand(g, sim)
	if "lava" in OS.get_cmdline_user_args(): await lava(g, sim)
	if "ice" in OS.get_cmdline_user_args(): await ice(g, sim)
	if "bars" in OS.get_cmdline_user_args(): await bars(g, sim)
	if "buttons" in OS.get_cmdline_user_args(): await buttons(g, sim)
	frames = 0; spent = 0.0; slowest = 0.0
	for i in 3:
		await wait(secs / 3.0)
		await shot("arena%d_%s" % [arena, "bcd"[i]])
	print("arena %d: %.1f fps average, slowest frame %.0f ms, draw calls %d, primitives %d, sounds %s" % [arena, frames / spent, slowest * 1000, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), Sfx.played])
	if to_results:
		sim.scores[0] += 100
		sim.phase_t = 0.1
		await wait(4.0)
		await shot("results%d" % arena)

## Health bars in every state, on characters lined up around the local player.
func bars(g: GameView, sim: MatchSim) -> void:
	HealthBar.texture().get_image().save_png(out + "/bar_atlas.png")
	var m := sim.players[g.me].pos
	for i in 6:
		var p := sim.players[i + 1 if i + 1 != g.me else 9]
		p.reset_life()
		p.pos = m + Vector3(0.41, 0, -0.41).normalized() * ((i % 3 - 1) * 3.2) + Vector3(1, 0, 1).normalized() * (3.0 if i < 3 else -3.0)
		p.protect = 0.0
		p.hp = [100, 72, 45, 20, 88, 60][i]
		if i == 1: p.shield_hp = 40; p.shield_t = 9.0
		if i == 4: p.invincible_t = 9.0; p.speed_t = 9.0
		if i == 5: p.item = 10; p.item_uses = 1
	sim.players[g.me].protect = 0.0
	sim.players[g.me].hp = 100
	await wait(0.12)
	sim.players[g.me].hp = 55
	await wait(0.16)
	await shot("bars_hit")
	await wait(0.4)
	sim.players[g.me].hp = 22
	await wait(0.5)
	await shot("bars_low")
	sim.players[g.me].hp = 90
	await wait(0.3)
	await shot("bars_heal")
	var im := get_viewport().get_texture().get_image()
	im = im.get_region(Rect2i(480, 180, 320, 220))
	im.resize(1280, 880, Image.INTERPOLATE_NEAREST)
	im.save_png(out + "/bars_zoom.png")

## Every effect of the VFX pack around the local player, through the game camera.
func effects(g: GameView) -> void:
	var right := Vector3(GameView.CAM_DIR.z, 0, -GameView.CAM_DIR.x).normalized()
	var down := Vector3(GameView.CAM_DIR.x, 0, GameView.CAM_DIR.z).normalized()
	for k in CrazyLlamaVFX.EFFECTS.size() / 6:
		g.fx.pack.clear_all()
		for i in 6:
			var id := CrazyLlamaVFX.EFFECTS[k * 6 + i]
			var at := g.shown[g.me] + right * ((i % 3 - 1) * 5.0) + down * ((i / 3) * 5.0 - 2.0)
			if id == "tnt_explosion": g.fx.blast(id, at, 3.4, CrazyLlamaVFX.ORANGE)
			else: g._show(id, at + Vector3.UP * (0.8 if id in ["rocket_trail", "throw_arc"] else 0.0), right, 1.2)
		await wait(0.13)
		await shot("effects%d" % k)
		await wait(0.5)

## One explosion, one stink bomb, one tornado and a rocket from the first moment to the last.
func bomb(g: GameView) -> void:
	var right := Vector3(GameView.CAM_DIR.z, 0, -GameView.CAM_DIR.x).normalized()
	var at := g.shown[g.me]
	var zoom: float = Settings.data.zoom
	Settings.data.zoom = 0.6
	await wait(0.4)
	g._explosion(3, at + right * -2.5)
	g._explosion(17, at + right * 1.5)
	g._explosion(15, at + right * 4.5)
	var t := 0.0
	for k in 6:
		var to: float = [0.05, 0.16, 0.34, 0.65, 1.1, 1.7][k]
		while t < to:
			await get_tree().process_frame
			t += get_process_delta_time()
			g._show("rocket_trail", at + Vector3(0, 1, 0) + right * (t * 7.0 - 5.0) + Vector3(-3, 0, -3), right)
		await shot("bomb%d" % k)
	Settings.data.zoom = zoom
	g.fx.pack.clear_all()
	await wait(0.3)
	var screen := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(screen, true)
	for busy in [false, true]:
		if busy: for k in 4: g._explosion(3, g.shown[g.me] + right * (k * 2.5 - 3.7))
		var gpu := 0.0
		var cpu := 0.0
		for i in 20:
			await get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(screen) / 20.0
			cpu += (RenderingServer.viewport_get_measured_render_time_cpu(screen) + RenderingServer.get_frame_setup_time_cpu()) / 20.0
		print("%s: graphics card %.1f ms, drawing calls %.1f ms, %d parts" % ["four explosions" if busy else "nothing going on", gpu, cpu, g.fx.pack.active.size()])

## What one picture takes, in the middle of 60.
func cost() -> float:
	var screen := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(screen, true)
	var all := []
	for i in 75:
		await get_tree().process_frame
		if i >= 15: all.append(RenderingServer.viewport_get_measured_render_time_gpu(screen))
	all.sort()
	return all[30]

## The hole in the ice: somebody falls in, swims, freezes and bursts; then the same for me; then the floor from near by.
func ice(g: GameView, sim: MatchSim) -> void:
	var mid := Vector3(sim.arena.lake.x, 0.06, sim.arena.lake.y)
	var me := sim.players[g.me]
	var still := func() -> void:
		for p in sim.players:
			if p.bot: p.bot.next_think = 9999.0; p.bot.path.clear(); p.bot.mode = BotBrain.Mode.WANDER
			if p != me: p.pos = Vector3(8 + p.slot * 2.2, 0.06, 51); p.vel = Vector3.ZERO
	still.call()
	var stay := func() -> void: me.reset_life(); me.pos = mid + Vector3(1.6, 0, 7.4); me.state = SimPlayer.St.STUN; me.state_t = 9.0
	stay.call()
	await wait(0.7)
	await shot("ice_0")
	print("ice: graphics card %.1f ms" % await cost())
	Settings.data.zoom = 0.6
	var v := sim.players[1 if g.me != 1 else 2]
	v.reset_life(); v.pos = mid + Vector3(0.2, 1.2, 3.6); v.on_floor = false
	if v.bot: v.bot.rng.seed = 1; v.peer = 99       # nobody moves it
	for k in 9:
		await wait([0.28, 0.25, 0.4, 0.4, 0.25, 0.3, 0.8, 0.55, 0.15][k])
		await shot("ice_%d" % (k + 1))
		stay.call()
	me.reset_life(); me.pos = mid + Vector3(3.0, 1.0, 1.0); me.on_floor = false; me.vel = Vector3.ZERO
	Settings.data.zoom = 0.8
	for k in 7:
		await wait([0.35, 0.3, 0.4, 0.4, 0.35, 0.6, 0.8][k])
		await shot("ice_me%d" % k)

## Beside the lava, and somebody in it. In the factory: beside a steam vent.
func lava(g: GameView, sim: MatchSim) -> void:
	var me := sim.players[g.me]
	var other := sim.players[1 if g.me != 1 else 2]
	var factory := sim.arena.index == 0
	for k in 12 if factory else 6:
		me.reset_life(); me.pos = Vector3(20.5, 0, 50) if factory else Vector3(25.2, 0, 24.5); me.state = SimPlayer.St.STUN; me.state_t = 1.0
		if k % 3 == 1 and not factory: other.reset_life(); other.protect = 0.0; other.pos = Vector3(29, 0.2, 23.5); other.state = SimPlayer.St.STUN; other.state_t = 0.5
		await wait(0.45)
		await shot("lava%d" % k)
	if factory: return
	var screen := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(screen, true)
	# In turns, so that whatever else the computer does hits both alike.
	var gpu := [0.0, 0.0]
	for turn in 6:
		g.view.without_smoke = turn % 2 == 1
		for i in 45:
			me.pos = Vector3(25.2, 0, 24.5); me.state = SimPlayer.St.STUN; me.state_t = 1.0
			await get_tree().process_frame
			if i >= 15: gpu[turn % 2] += RenderingServer.viewport_get_measured_render_time_gpu(screen) / 90.0
	print("lava: graphics card %.1f ms, without smoke and drops %.1f ms" % gpu)

## People at the edge of the quicksand, in it, and going down.
func sand(g: GameView, sim: MatchSim) -> void:
	var mid := Vector3(sim.arena.pit.x, 0, sim.arena.pit.y)
	var me := sim.players[g.me]
	var still := func() -> void:
		for p in sim.players:
			if p == me or p.slot > 7: p.pos = Vector3(40 + p.slot, 0, 30) if p != me else mid + Vector3(4.3, 0, 2.6)
	for p in sim.players:
		p.reset_life(); p.bot.next_think = 999.0 if p.bot else 0.0
	still.call()
	Settings.data.zoom = 0.6
	var zoom := 1.0
	for k in 5:
		var p := sim.players[k + 1 if k + 1 != g.me else 7]
		p.pos = mid + [Vector3(0.9, 0, 0.5), Vector3(-1.1, 0, -0.5), Vector3(-3.4, 0, 0.8), Vector3(1.8, 0, -3.2), Vector3(-1.5, 0, 3.6)][k]
		if k > 1: p.state = SimPlayer.St.STUN; p.state_t = 9.0
	for k in 7:
		me.reset_life()
		me.pos = mid + Vector3(3.0, 0, 2.2)
		me.state = SimPlayer.St.STUN; me.state_t = 1.0
		await wait(0.42)
		await shot("sand%d" % k)
	me.pos = mid + Vector3(0.5, 0, 0.3)
	await wait(0.9)
	await shot("sand_me")
	Settings.data.zoom = zoom

func _process(dt: float) -> void:
	frames += 1
	spent += dt
	slowest = maxf(slowest, dt)

## Every hairdo, body and face of both characters, up close.
func looks() -> void:
	app.ui.visible = false
	app.stage.queue_free()
	var st := Stage.new()
	add_child(st)
	st.lobby()
	st.set_process(false)
	var row := func(name_: String, codes: Array, face: bool, back: bool) -> void:
		for r in st.rigs: r.queue_free()
		st.rigs.clear()
		for i in codes.size():
			var r := st._person(codes[i], Vector3((i - (codes.size() - 1) / 2.0) * (0.56 if face else 1.2), 0, 0), 0, PI if back else -0.25)
			r._blink = 99.0; r._idle_at = 999.0
			for k in 6: r.animate(0.03)
		var y := 1.42 if face else 0.95
		st.cam.look_at_from_position(Vector3(0, y, 0.72 * codes.size() * 0.56 + 0.9 if face else 6.2), Vector3(0, y, 0))
		await wait(0.1)
		await shot(name_)
	for g in 2:
		var base := Avatar.with(Avatar.with(0, 0, g), Avatar.SKIN, 1)
		var hairs := range(11).map(func(i): return Avatar.with(base, Avatar.HAIR, i))
		for k in 3:
			await row.call("look%d_hair%d" % [g, k], hairs.slice(k * 4, k * 4 + 4), true, false)
			await row.call("look%d_back%d" % [g, k], hairs.slice(k * 4, k * 4 + 4), true, true)
		var h := Avatar.with(base, Avatar.HAIR, 2)
		for s in [Avatar.EYES, Avatar.NOSE, Avatar.BROWS, Avatar.MOUTH]:
			await row.call("look%d_%s" % [g, Avatar.SLOTS[s].to_lower()], range(6).map(func(i): return Avatar.with(h, s, i)), true, false)
		await row.call("look%d_body" % g, range(4).map(func(i): return Avatar.with(Avatar.with(h, Avatar.BODY, i), Avatar.SKIN, i)), false, false)

## Every punch and kick from the side, shortly before, at and after the moment they land.
func moves() -> void:
	app.ui.visible = false
	app.stage.queue_free()
	var st := Stage.new()
	add_child(st)
	st.lobby()
	st.set_process(false)
	for i in 16:
		var r := st._person(some_look(i), Vector3((i % 8 - 3.5) * 1.5, 4.0 if i < 8 else 0.0, 0), 0)
		r.rotation.y = PI / 2
		r._idle_at = 999.0; r._blink = 99.0
		r.state = SimPlayer.St.ATTACK
		for n in 20: r.animate(1.0 / 60)
		r.attack(1 if i < 8 else 2, i % 8)
	for f in 24:
		for r in st.rigs: r.animate(1.0 / 60)
		if not f + 1 in [4, 8, 13, 24]: continue
		for y in [4.0, 0.0]:
			st.cam.set_orthogonal(6.9, 0.1, 50.0)
			st.cam.look_at_from_position(Vector3(0, y + 1.0, 9.0), Vector3(0, y + 1.0, 0))
			await shot("%s%02d" % ["punch" if y > 0.0 else "kick", f + 1])

## 20 different looks, then the same bodies in the main animation states.
func poses() -> void:
	app.ui.visible = false
	app.stage.queue_free()
	var st := Stage.new()
	add_child(st)
	st.lobby()
	st._cam_pos = Vector3(0, 2.2, 13.5)
	st._cam_look = Vector3(0, 1.9, 0)
	for c in 20: st._person(some_look(c), Vector3((c / 2 - 4.5) * 1.35, 2.35 if c % 2 == 0 else 0.0, 0), 0)
	st.set_process(false)
	st.cam.look_at_from_position(st._cam_pos, st._cam_look)
	for r in st.rigs: r._idle_at = 999.0; r._blink = 99.0
	for i in 10:
		for r in st.rigs: r.animate(0.03)
	await shot("cast")
	var S_ := SimPlayer.St
	var list := [[S_.NORMAL, 0, 0, 6.0], [S_.ATTACK, 1, 0, 0.0], [S_.ATTACK, 2, 0, 0.0], [S_.ATTACK, 3, 1, 0.0], [S_.NORMAL, 0, 7, 0.0], [S_.NORMAL, 0, 3, 0.0], [S_.NORMAL, 0, 5, 0.0], [S_.NORMAL, 0, 2, 0.0], [S_.STUN, 0, 0, 0.0], [S_.HELD, 0, 0, 0.0],
		[S_.DEAD, 0, 0, 0.0], [S_.SLIP, 0, 0, 0.0], [S_.NORMAL, -1, 0, 0.0], [S_.NORMAL, -2, 0, 0.0], [S_.NORMAL, -3, 0, 0.0], [S_.NORMAL, -4, 0, 0.0], [S_.NORMAL, -5, 0, 0.0], [S_.NORMAL, 9, 0, 0.0], [S_.NORMAL, 5, 0, 0.0], [S_.DODGE, 0, 0, 0.0]]
	for i in 20:
		var r := st.rigs[i]
		var l: Array = list[i]
		r.position = Vector3((i % 10 - 4.5) * 1.35, 2.35 if i < 10 else 0.0, 0)
		r.rotation.y = 0.7
		r.state = l[0]
		r.held_item = l[2]
		r.speed = l[3]
		if l[1] < 0: r.stage = l[1]; r.rotation.y = 0.0
		elif l[1] == 5: r.stage = 5; r.rotation.y = 0.0
		elif l[1] == 9: r.dizzy = true
		for k in 11:
			if k == 4 and l[1] in [1, 2, 3]: r.attack(l[1])
			r.animate(0.03)
	await shot("poses")

## Every arena with its hazards, seen through the game camera, then the 25 items.
func world() -> void:
	app.ui.visible = false
	app.stage.queue_free()
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	var spots := [[Vector3(27, 0, 38), Vector3(12, 0, 25), Vector3(20, 0, 30), Vector3(38, 5.6, 14)], [Vector3(36, 0, 36), Vector3(44, 0, 30), Vector3(20, 0, 42), Vector3(18, 4.2, 12)],
		[Vector3(30, 0, 30), Vector3(18, 0, 22), Vector3(30, 0, 44), Vector3(50, 3.1, 9)], [Vector3(20, 0, 32), Vector3(26, 0, 22), Vector3(46, 3.2, 46), Vector3(12, 5.4, 16)],
		[Vector3(30, 0, 30), Vector3(20, 0, 37), Vector3(51, 3.6, 16), Vector3(17, 5.35, 15)]]
	for i in 5:
		var g := Node3D.new()
		add_child(g)
		var v := GameView.new()
		v.arena = Arena.get_arena(i)
		v.view = ArenaView.new()
		v.add_child(v.view)
		v.view.setup(v.arena)
		v._lights()
		g.add_child(v)
		v.set_process(false); v.set_physics_process(false)
		var who := Rig.new()
		who.set_character(some_look(i * 3))
		g.add_child(who)
		for r in 6: who.animate(0.03)
		cam.fov = 40.0; cam.near = 1.0; cam.far = 200.0
		RenderingServer.global_shader_parameter_set("focus_pos", Vector3(30, 50, 30))
		v.view.animate(2.0)
		cam.look_at_from_position(Vector3(30, 72, 74), Vector3(30, 0, 33))
		await wait(0.2)
		await shot("w%d_all" % i)
		# Cut to 400 x 240 this is the picture in the menu, ui/arena_N.webp.
		cam.look_at_from_position(Vector3(45, 55, 74), Vector3(30.5, 0, 33.5))
		await wait(0.1)
		await shot("w%d_menu" % i)
		for k in 4:
			var at: Vector3 = spots[i][k]
			at.y = v.arena.floor_at(at.x, at.z, at.y + 0.3, 0.0)
			who.position = at
			RenderingServer.global_shader_parameter_set("focus_pos", at + Vector3.UP * 0.8)
			v.view.animate([3.3, 3.95, 4.4, 1.0][k] if i != 4 else [2.0, 1.2, 3.6, 1.0][k])
			cam.position = at + Vector3(0, 0.6, 0) + GameView.CAM_DIR * 25.0
			cam.look_at_from_position(cam.position, cam.position - GameView.CAM_DIR)
			await wait(0.12)
			await shot("w%d_%d" % [i, k])
		g.queue_free()
		await wait(0.05)
	var st := Stage.new()
	add_child(st)
	st.lobby()
	st.set_process(false)
	cam.make_current()
	cam.fov = 30.0
	cam.look_at_from_position(Vector3(0, 3.4, 19), Vector3(0, 2.6, 0))
	for t in range(1, 26):
		var m := MeshInstance3D.new()
		m.mesh = ItemModels.mesh(t)
		m.rotation.y = -0.4
		m.position = Vector3(((t - 1) % 9 - 4) * 1.5, 4.8 - ((t - 1) / 9) * 1.7, 2)
		add_child(m)
	for k in 9:
		var r := Rig.new()
		r.set_character(some_look(k * 2))
		r.position = Vector3((k - 4) * 1.5, -0.5, 2)
		r.held_item = [1, 5, 18, 2, 10, 7, 3, 25, 21][k]
		add_child(r)
		for n in 12: r.animate(0.03)
	await wait(0.2)
	await shot("w_items")

## The controls of the screen: with empty hands, pressed, steering, and with every kind of item.
func buttons(g: GameView, sim: MatchSim) -> void:
	var me := sim.players[g.me]
	var u := minf(g.pad.size.y / 720.0, g.pad.size.x / 1000.0)
	g.bot_input = func(): return [Vector2.ZERO, 0]
	me.item = 0; me.holding = -1; me.protect = 9.0
	await wait(0.3)
	await shot("buttons_empty")
	app._ask_leave(); await wait(0.2); await shot("buttons_ask")
	app.controls(); await wait(0.2)
	var e: PadEditor = app.root.get_node("controls")
	e.pick("dodge"); e.pad.put("dodge", Vector2(g.pad.size.x * 0.1, g.pad.size.y * 0.45)); e._changed()
	e.pick(""); e._sliders.opacity[0].value = 0.45; e._sliders.size[0].value = 1.2
	await wait(0.2); await shot("buttons_arrange")
	e.close(); await wait(0.2); await shot("buttons_own")
	Settings.data.pad = {}
	g.pad._grab(0, Vector2(g.pad.size.x * 0.2, g.pad.size.y * 0.65)); g.pad._drag(g.pad._origin + Vector2(60, -35) * u)
	g.pad._flash = {1: TouchPad.PRESS * 0.6, 4: TouchPad.PRESS * 0.9}
	await wait(0.02)
	await shot("buttons_pressed")
	g.pad._stick = -1
	g.pad._flash.clear()
	g.bot_input = func(): return [Vector2(-0.7, -0.7), Defs.B_RUN]
	me.energy = 0.8
	g.pad.running = true
	g.pad._still = -9.0
	await wait(0.6)
	await shot("buttons_running")
	g.bot_input = func(): return [Vector2.ZERO, 0]
	g.pad.running = false
	me.energy = 0.3
	await wait(0.2)
	sim.emit([MatchSim.Ev.TIRED, g.me])
	await wait(0.15)
	await shot("buttons_tired")
	var kinds := {}
	for t in range(1, 26):
		var k := Defs.item(t).kind
		if kinds.has(k): continue
		kinds[k] = true
		me.item = t; me.item_uses = 1; me.protect = 9.0; me.hp = 100
		await wait(0.35)
		await shot("buttons_item%d" % t)
