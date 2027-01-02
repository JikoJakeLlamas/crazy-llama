class_name GameView
extends Node3D
## Client side of a match: prediction, interpolation, characters, items, camera and effects.
## It never decides damage or scores; it only shows what the server sent.

signal finished(result: Dictionary)
const Ev := MatchSim.Ev
const St := SimPlayer.St
const ITEM_SOUND := ["", "smash", "rocket", "boom", "rumble", "bonk", "stone", "crack", "rubber", "clunk", "balloon", "freeze", "stun", "slime", "slip", "whoosh",
	"plop", "stink", "boing", "splash", "surprise", "drink", "zip", "shield", "ding", "star"]
const DELAY := 0.1

class Snap:
	var tick := 0
	var pos := PackedVector3Array()
	var yaw := PackedFloat32Array()
	var flags := PackedInt32Array()
	var state := PackedInt32Array()
	var hp := PackedInt32Array()
	var item := PackedInt32Array()
	var hold := PackedInt32Array()
	var projs := {}

var arena: Arena
var view: ArenaView
var fx: Fx
var cam := Camera3D.new()
var hud: Hud
var pad: TouchPad
var pred: Predictor
var me := -1
var info: Array = []              # name, chr, team, bot, kos, deaths
var ffa := false
var elimination := false
var best_of := 1
var round_no := 1
var phase := 0
var phase_t := 0.0
var scores := PackedInt32Array()
var wins := PackedInt32Array()
var winner := -1
var clock := -1.0
var snaps: Array[Snap] = []
var rigs: Array[Rig] = []
var marks: Array[MeshInstance3D] = []
var shown := PackedVector3Array()
var pickups := {}                 # id -> {node, type, pos}
var projs := {}                   # id -> node
var sun := DirectionalLight3D.new()
var _env := WorldEnvironment.new()
var _shake := 0.0
var _press := 0
var _cam_at := Vector3(30, 0, 30)
var _over := false
var _sweat := 0.0
var _dust := {}
var _smoke := 0.0
var _sunk := {}             # slot -> how far somebody stands in the quicksand, in metres
var _sink := {}             # slot -> seconds since the sand has them for good
var _wade := {}             # slot -> seconds until the next ripple
var _warned := -99.0
var _singed := {}           # slot -> until when somebody smokes after a bath in lava
var _sizzle := {}
var _swum := {}             # slot -> seconds in the water
var _iced := {}             # slot -> seconds in the ice
var _climb := {}            # slot -> how far below the floor they still are while they climb out
var _blocks := {}           # slot -> the ice around them
const BURSTS := 2.45        # seconds after which the block breaks
var _beep := -1
var bot_input: Callable           # tests can drive the local player
const CAM_DIR := Vector3(0.4055, 0.8192, 0.4055)   # 55 degrees down, looking north-west

static var _mark_shader: Shader

var loaded := false
var _ease := Ease.new()
var _turn := 0                    # counts pictures
var _missed := PackedFloat32Array()
var _early := []                  # events that arrived while the match was still being prepared
var _early_snap := []
var _held: Array[Resource] = []   # keeps what was loaded ahead until it is used

## Everything at once. App does the same in small pieces, see load_steps.
func start(d: Dictionary) -> void:
	begin(d)
	for s in load_steps(d): s.call()
	go()

## From here on nothing the server says is lost.
func begin(d: Dictionary) -> void:
	me = d.slot
	info = d.players
	ffa = d.ffa
	elimination = d.elimination
	best_of = d.best_of
	round_no = d.round
	phase = d.phase
	phase_t = d.phase_t
	scores = d.scores
	wins = d.wins
	Net.snapshot.connect(_on_snapshot)
	Net.match_events.connect(_on_events)

## The work before a match, cut into pieces that take a few hundredths of a second each.
func load_steps(d: Dictionary) -> Array[Callable]:
	var s: Array[Callable] = []
	s.append(func():
		arena = Arena.get_arena(d.arena)
		pred = Predictor.new(arena)
		pred.me.slot = me
		_lights()
		_camera_ready())
	s.append(func(): _held.append(ArenaView.surfaces()))
	s.append(_hold.bind("res://arenas/lava_cells.png"))
	for f in ResourceLoader.list_directory("res://arenas"):
		if f.begins_with("a%d_" % d.arena) and not f.ends_with(".webp"): s.append(_hold.bind("res://arenas/" + f))
	for f in DirAccess.get_files_at("res://arenas"):
		if f.begins_with("a%d_" % d.arena) and f.ends_with(".webp"): s.append(func(): _held.append(ArenaView.picture(d.arena, f.get_basename().substr(3))))
	s.append(func():
		view = ArenaView.new()
		add_child(view)
		view.setup(arena)
		view.hazard_fired.connect(_hazard_fired))
	s.append(func():
		fx = Fx.new()
		add_child(fx)
		fx.setup(Settings.emitters()))
	shown.resize(info.size())
	_missed.resize(info.size())
	for i in info.size(): s.append(_add_rig.bind(i))
	for t in range(1, 26): s.append(func(): ItemModels.mesh(t))
	s.append(func(): ItemModels.flying(2); ItemModels.puddle())
	for p in d.pickups: s.append(_add_pickup.bind(p[0], p[1], p[2]))
	s.append(func(): HealthBar.texture())
	for down in [false, true]: s.append(func(): KoBadge.texture(down))
	s.append(func(): TouchPad.sheet())
	s.append(_add_screen)
	return s

func _hold(path: String) -> void:
	_held.append(load(path))

func _camera_ready() -> void:
	cam.fov = 40.0
	cam.near = 1.0
	cam.far = 90.0
	add_child(cam)
	cam.make_current()
	cam.position = Vector3(30, 0, 30) + CAM_DIR * 25.0
	cam.look_at_from_position(cam.position, cam.position - CAM_DIR)

func _add_rig(i: int) -> void:
	var r := Rig.new()
	r.set_character(info[i].chr)
	r.visible = false
	add_child(r)
	rigs.append(r)
	marks.append(_mark(i))
	marks[i].visible = false

func _add_screen() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.game = self
	layer.add_child(hud)
	pad = TouchPad.new()
	pad.game = self
	layer.add_child(pad)

## The graphics card prepares a material when it is first drawn, which can take a while. Each of these shows one that was not
## seen before, tiny and in front of the camera, and wants a frame of its own.
func draw_steps() -> Array[Callable]:
	var s: Array[Callable] = []
	var spot := Node3D.new()
	add_child(spot)
	spot.global_position = cam.global_position - CAM_DIR * 9.0
	view.visible = false
	var seen := {}
	for n: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if n.skin or not n.mesh: continue
		var m: Material = n.material_override if n.material_override else n.mesh.surface_get_material(0)
		if not m or seen.has(_look(m)): continue
		seen[_look(m)] = true
		s.append(_try.bind(spot, n.mesh, m))
	s.append(func():
		rigs[0].position = spot.position
		rigs[0].visible = true)
	s.append(func(): _tint(rigs[0], Color(1, 1, 1, 0.5)))
	s.append(func(): _tint(rigs[0], Color(0, 0, 0, 0)); rigs[0].visible = false)
	for kinds: Array in fx.warm_up_steps(): s.append(fx.warm_up.bind(spot.position, kinds))
	# Then all of it, as it will be.
	s.append(func():
		spot.queue_free()
		view.visible = true)
	return s

func _try(spot: Node3D, mesh: Mesh, m: Material) -> void:
	for c in spot.get_children(): c.queue_free()
	var t := MeshInstance3D.new()
	t.mesh = mesh
	t.material_override = m
	t.scale = Vector3.ONE * 0.05 / maxf(0.1, mesh.get_aabb().get_longest_axis_size())
	t.position = -mesh.get_aabb().get_center() * t.scale
	spot.add_child(t)

## Materials with the same answer share their program on the graphics card.
func _look(m: Material) -> Variant:
	if m is ShaderMaterial: return m.shader
	if m is StandardMaterial3D: return [m.transparency, m.shading_mode, m.diffuse_mode, m.specular_mode, m.cull_mode, m.albedo_texture != null, m.vertex_color_use_as_albedo, m.disable_receive_shadows, m.emission_enabled, m.texture_repeat, m.texture_filter]
	return m

## Everything is ready: what has happened meanwhile, and then live.
func go() -> void:
	loaded = true
	_held.clear()
	Sfx.music("music_battle")
	if not _early_snap.is_empty(): _on_snapshot(_early_snap[0], _early_snap[1])
	_on_events(_early)
	_early = []
	_early_snap = []

func _lights() -> void:
	var q: int = Settings.data.quality
	sun.rotation_degrees = Vector3(-58, -25, 0)
	sun.light_energy = 0.78
	sun.light_color = Color(1, 0.96, 0.88)
	sun.shadow_enabled = q > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 48.0
	sun.shadow_opacity = 0.6
	add_child(sun)
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = arena.sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.9, 1.0)
	e.ambient_light_energy = 0.36
	if q == 0:
		# Without shadows the sun is added before the colours are encoded, which comes out darker.
		# This is for people and objects only. The arenas have a light of their own then: light.gdshaderinc.
		sun.light_energy *= 1.42
		e.ambient_light_energy *= 1.42
	_env.environment = e
	add_child(_env)

## Blob shadow plus team ring in one quad. Cheap enough for every quality level.
func _mark(i: int) -> MeshInstance3D:
	if not _mark_shader:
		_mark_shader = Shader.new()
		_mark_shader.code = "shader_type spatial; render_mode unshaded, depth_draw_never, shadows_disabled;
uniform vec4 ring : source_color; uniform float mine = 0.0;
void fragment() { float r = length(UV - 0.5) * 2.0;
	float band = smoothstep(0.56, 0.6, r) * (1.0 - smoothstep(0.72 + mine * 0.12, 0.76 + mine * 0.12, r));
	float dark = (1.0 - smoothstep(0.0, 0.62, r)) * 0.5;
	float arrow = mine * step(abs(UV.x - 0.5), (UV.y - 0.9) * -1.0 + 0.08) * step(0.86, UV.y);
	ALBEDO = mix(vec3(0.0), ring.rgb, max(band, arrow)); ALPHA = max(max(band * (0.75 + mine * 0.25), arrow), dark); }"
	var m := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * (1.7 if i != me else 2.1)
	var mat := ShaderMaterial.new()
	mat.shader = _mark_shader
	mat.set_shader_parameter("ring", Color(1, 1, 1) if i == me and ffa else Defs.team_color(info[i].team, ffa))
	mat.set_shader_parameter("mine", 1.0 if i == me else 0.0)
	mat.render_priority = 1
	quad.material = mat
	m.mesh = quad
	add_child(m)
	return m

# ---------------------------------------------------------------- network in

func _on_snapshot(b: PackedByteArray, own: PackedByteArray) -> void:
	if not loaded: _early_snap = [b, own]; return
	if b.size() < 9: return
	var s := Snap.new()
	s.tick = b.decode_u32(0)
	if not snaps.is_empty() and s.tick <= snaps[-1].tick: return
	phase = b.decode_u8(4)
	phase_t = b.decode_u16(5) / 100.0
	var n := b.decode_u8(7)
	if n != info.size(): return
	var o := 8
	for i in n:
		s.flags.append(b.decode_u16(o))
		s.state.append(b.decode_u8(o + 2))
		s.pos.append(Vector3(b.decode_u16(o + 3) / 100.0, b.decode_s16(o + 5) / 100.0, b.decode_u16(o + 7) / 100.0))
		s.yaw.append(b.decode_u8(o + 9) / 256.0 * TAU)
		s.hp.append(b.decode_u8(o + 10))
		s.item.append(b.decode_u8(o + 11))
		s.hold.append(b.decode_s8(o + 12))
		o += 13
	var np := b.decode_u8(o)
	o += 1
	for i in np:
		s.projs[b.decode_u16(o)] = [b.decode_u8(o + 2), Vector3(b.decode_u16(o + 3) / 100.0, b.decode_s16(o + 5) / 100.0, b.decode_u16(o + 7) / 100.0), b.decode_u8(o + 9)]
		o += 10
	snaps.append(s)
	while snaps.size() > 12: snaps.pop_front()
	var now := s.tick * SimPlayer.DT
	if clock < 0.0 or absf(now - clock) > 0.5: clock = now
	else: clock += (now - clock) * 0.1
	pred.correct(s.tick, own, s.yaw[me])

func _physics_process(_dt: float) -> void:
	if snaps.is_empty() or not Net.online(): return
	var mv := pad.move_vector()
	var press := _press | pad.take_press()
	_press = 0
	if bot_input.is_valid():
		var r: Array = bot_input.call()
		mv = r[0]
		press = r[1]
	elif mv != Vector2.ZERO:
		# Joystick directions are relative to the fixed camera.
		var right := Vector2(CAM_DIR.z, -CAM_DIR.x).normalized()
		var fwd := Vector2(-CAM_DIR.x, -CAM_DIR.z).normalized()
		mv = right * mv.x + fwd * -mv.y
	if not bot_input.is_valid() and mv != Vector2.ZERO and pad.wants_run(): press |= Defs.B_RUN
	if phase != MatchSim.Phase.PLAY and phase != MatchSim.Phase.OVERTIME:
		mv = Vector2.ZERO
		press = 0
	var p := pred.me
	if p.state == St.NORMAL and ((press & Defs.B_JUMP and p.on_floor and p.energy < Defs.bal.jump_energy) or (press & Defs.B_DODGE and p.can_dodge and p.cd_dodge <= 0.0 and p.energy < Defs.bal.dodge_energy)): hud.weak()
	Net.send_input(pred.tick(mv, press))

func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed: return
	match e.physical_keycode:
		KEY_EQUAL, KEY_KP_ADD: zoom_by(0.92); return
		KEY_MINUS, KEY_KP_SUBTRACT: zoom_by(1.0 / 0.92); return
	if e.echo: return
	match e.physical_keycode:
		KEY_J: _press |= Defs.B_PUNCH
		KEY_K: _press |= Defs.B_KICK
		KEY_L, KEY_E: _press |= Defs.B_THROW if hands_full() else Defs.B_GRAB     # one key picks up and throws
		KEY_I, KEY_F: _press |= Defs.B_THROW
		KEY_O, KEY_G: _press |= Defs.B_DROP
		KEY_SPACE: _press |= Defs.B_JUMP
		KEY_Q: _press |= Defs.B_DODGE

## Carrying an item or a player.
func hands_full() -> bool:
	var s := latest()
	return s != null and (s.item[me] > 0 or s.hold[me] >= 0)

func latest() -> Snap:
	return snaps[-1] if not snaps.is_empty() else null

# ---------------------------------------------------------------- every frame

func _process(dt: float) -> void:
	if snaps.is_empty(): return
	if loaded and _ease.count(dt): Settings.apply(get_viewport())
	_turn += 1
	clock += dt
	var at := clock - DELAY
	var a: Snap = snaps[0]
	var b: Snap = snaps[-1]
	for i in range(snaps.size() - 1, 0, -1):
		if snaps[i - 1].tick * SimPlayer.DT <= at:
			a = snaps[i - 1]
			b = snaps[i]
			break
	var k := clampf((at - a.tick * SimPlayer.DT) / maxf(0.001, (b.tick - a.tick) * SimPlayer.DT), 0.0, 1.0)
	var alpha := Engine.get_physics_interpolation_fraction()
	var last: Snap = snaps[-1]
	for i in rigs.size():
		var p := a.pos[i].lerp(b.pos[i], k) if a.pos[i].distance_to(b.pos[i]) < 3.0 else b.pos[i]
		var yaw := lerp_angle(a.yaw[i], b.yaw[i], k)
		var st := b.state[i] & 15
		var fl := b.flags[i]
		var ground := fl & 1 != 0
		if i == me:
			st = last.state[i] & 15
			fl = last.flags[i]
			if pred.ready and st != St.DEAD and st != St.HELD:
				p = pred.view_pos(alpha)
				yaw = lerp_angle(rigs[i].rotation.y, pred.me.yaw, minf(1.0, 14.0 * dt))
				st = pred.me.state
				ground = pred.me.on_floor
		_animate(i, p, yaw, st, fl, ground, dt)
	for i in rigs.size():
		# Victims follow the hands that hold them, whoever is predicted.
		var h := b.hold[i]
		if h >= 0 and h < rigs.size():
			rigs[h].position = rigs[i].position + Vector3(0, 1.25, 0)
			shown[h] = rigs[h].position
	_projectiles(a, b, k)
	for id in pickups:
		var q: Dictionary = pickups[id]
		if q.has("fly"):
			# Knocked out of somebody's hands: it tumbles through the air to where it will lie.
			q.fly += dt / 0.45
			var f := minf(q.fly, 1.0)
			q.node.position = q.from.lerp(q.pos + Vector3.UP * q.lift, f) + Vector3.UP * sin(f * PI) * 1.3
			q.node.rotation += Vector3(13.0, 9.0, 0.0) * dt
			if f < 1.0: continue
			q.erase("fly")
			q.node.rotation = Vector3.ZERO
			fx.dust(q.pos + Vector3.UP * 0.1)
		q.node.rotation.y += dt * 1.6
		q.node.position.y = q.pos.y + q.lift + sin(clock * 3.0 + id) * 0.08
	view.animate(clock if me < 0 else clock)
	_camera(dt)
	_beeps()

func _animate(i: int, p: Vector3, yaw: float, st: int, fl: int, ground: bool, dt: float) -> void:
	var r := rigs[i]
	var gone := (fl & 256 != 0 and st == St.DEAD and r._state_t > 1.6) or _swallowed(i, p, st, ground, dt)
	if arena.lake.z > 0.0: gone = _bathes(i, p, st, dt) or gone
	r.visible = not gone
	var v := (p - shown[i]) / maxf(dt, 0.001)
	shown[i] = p
	r.position = p - Vector3.UP * _sunk[i]
	r.rotation.y = yaw
	marks[i].visible = r.visible and st != St.HELD and st != St.SINK and st != St.SWIM and not r.iced
	var floor_y := arena.floor_at(p.x, p.z, p.y + 0.1, clock)
	marks[i].position = Vector3(p.x, floor_y + (0.09 if p.y < 0.1 and arena.on_sand(p) else 0.04), p.z)
	marks[i].rotation.y = yaw
	if not cam.is_position_in_frustum(p + Vector3.UP * 0.8): return     # off-screen characters are not animated
	if Settings.spare > 0 and i != me:
		_missed[i] += dt
		if (_turn + i) % 2: return
		dt = _missed[i]
		_missed[i] = 0.0
	r.speed = lerpf(r.speed, minf(Vector2(v.x, v.z).length(), 9.0), 1.0 - exp(-14.0 * dt))
	r.on_floor = ground
	if i == me and st == St.LAUNCH and r.state != St.LAUNCH: Sfx.voice("yell", info[me].chr)     # up, up and away
	r.state = st as SimPlayer.St
	var last: Snap = snaps[-1]
	r.held_item = last.item[i]
	r.holding = last.hold[i] >= 0
	var muck := fl & 64 != 0 and st != St.DEAD
	if r.poop and not muck: fx.burst("splash", p + Vector3.UP * 1.3, Color(0.45, 0.28, 0.12), 0.6)     # it falls off
	r.poop = muck
	r.dizzy = fl & 128 != 0
	if st == St.STUN or (r.dizzy and st != St.DEAD): fx.pack.start_status(r, "stun", 0.25, 0.5)      # stars around the head until it is over
	r.animate(dt)
	# Spawn protection blinks, invincibility glows, ice turns blue.
	var tint := Color(0, 0, 0, 0)
	if st == St.FREEZE or r.iced: tint = Color(0.4, 0.8, 1.0, 0.42 if r.iced else 0.6)
	elif st == St.SWIM: tint = Color(0.35, 0.72, 1.0, 0.38 * smoothstep(0.1, 1.0, _swum.get(i, 0.0) / Defs.bal.swim_time))
	elif fl & 8: tint = Color.from_hsv(fmod(clock * 1.5, 1.0), 0.6, 1.0, 0.45)
	elif fl & 4: tint = Color(0.3, 0.45, 1.0, 0.35)
	elif fl & 2 and int(clock * 10) % 2: tint = Color(1, 1, 1, 0.5)
	_tint(r, tint)
	if (pred.me.running if i == me else fl & 1024 != 0) and ground and _sunk[i] < 0.05:      # dust under running feet
		_dust[i] = _dust.get(i, 0.0) - dt
		if _dust[i] < 0.0: _dust[i] = 0.16; fx.dust(p + Vector3.UP * 0.12, 0.8)
	if _singed.get(i, 0.0) > clock and st != St.DEAD and clock > _sizzle.get(i, 0.0):
		_sizzle[i] = clock + 0.11
		_show("singed", p + Vector3.UP * 0.9)
	if r.holding or (r.held_item > 0 and Defs.item(r.held_item).heavy):
		_sweat -= dt
		if _sweat < 0.0:
			_sweat = 0.35
			fx.burst("sweat", p + Vector3(0, 1.6, 0))

## The quicksand: legs disappear in it, and who is caught in its middle goes down altogether. True when nothing is left to see.
func _swallowed(i: int, p: Vector3, st: int, ground: bool, dt: float) -> bool:
	var deep := arena.sand_depth(p) if (ground or st == St.SINK) and st != St.HELD and st != St.LAUNCH else 0.0
	var was: float = _sunk.get(i, 0.0)
	if st == St.DEAD:
		_sink.erase(i)
		return deep >= Defs.bal.sand_middle - 0.05
	var to := lerpf(0.12, 0.55, minf(1.0, deep / Defs.bal.sand_middle)) if deep > 0.0 else 0.0
	if st == St.SINK:
		_sink[i] = _sink.get(i, 0.0) + dt
		var k := minf(1.0, _sink[i] / Defs.bal.sand_sink_time)
		to = lerpf(0.55, 2.25, k * k * 0.35 + k * 0.65)
	else: _sink.erase(i)
	_sunk[i] = lerpf(was, to, 1.0 - exp(-9.0 * dt)) if to > 0.0 or ground else 0.0
	if deep <= 0.0: return false
	_wade[i] = _wade.get(i, 0.0) - dt
	if _wade[i] < 0.0 and _near(p):
		_wade[i] = 0.30 if st == St.SINK else 0.45
		fx.play("sand_sink" if st == St.SINK else "sand_wade", Vector3(p.x, 0.05, p.z))
	if i == me and st != St.SINK:
		if clock - _warned > 4.0 or clock < _warned:
			hud.tip("QUICKSAND!", "Keep moving to get out. Its middle swallows you!")
			Sfx.personal("slime", -4.0)
		_warned = clock
	return false

## The hole in the ice: splashes, swims, climbs out or freezes in a block that breaks at last. True when nothing is left to see.
func _bathes(i: int, p: Vector3, st: int, dt: float) -> bool:
	var r := rigs[i]
	var top := Vector3(p.x, ArenaView.WATER, p.z)
	if st == St.SWIM:
		if not _swum.has(i):
			_swum[i] = 0.0
			_wade[i] = 0.25
			_show("water_splash", top, Vector3.ZERO, 1.5)
			Sfx.world("plunge", top, 2.0)
			if i == me: hud.tip("SWIM OUT!", "You freeze in %s seconds" % String.num(Defs.bal.swim_time, 1)); Sfx.voice("yell", info[me].chr)
		_swum[i] += dt
		var s: float = _swum[i]
		# Goes under at first, comes up again, then bobs.
		_sunk[i] = minf(1.0, s / 0.10) * (0.96 + 0.70 * exp(-s * 5.0) * cos(s * 10.0) + 0.05 * sin(clock * 8.0 + i))
		_wade[i] -= dt
		if _wade[i] < 0.0:
			_wade[i] = 0.24
			_show("swim", top, Vector3.ZERO, 1.25)
			if i == me or _near(p): Sfx.world("paddle", top, -3.0)
		return false
	if st == St.DEAD and (_swum.has(i) or _iced.has(i)):
		if not _iced.has(i):
			_swum.erase(i)
			_iced[i] = 0.0
			r.iced = true
			if not _blocks.has(i): _blocks[i] = _ice_block()
			_show("freeze_over", top, Vector3.ZERO, 1.3)
			Sfx.world("freeze", top, 4.0)
		var was: float = _iced[i]
		_iced[i] += dt
		var k: float = _iced[i]
		if k >= BURSTS:
			_blocks[i].visible = false
			if was < BURSTS:
				_show("ice_burst", top, Vector3.ZERO, 1.4)
				Sfx.world("shatter", top, 3.0)
			return true
		# The block lifts them a little, then it sways in the water.
		var calm := smoothstep(0.0, 0.5, k)
		_sunk[i] = lerpf(0.96, 0.66, calm) + 0.05 * sin(k * 3.4) * calm
		var shake := smoothstep(BURSTS - 0.5, BURSTS, k) * 0.035 * sin(k * 75.0)
		r.rotation.x = 0.07 * sin(k * 2.3) * calm
		r.rotation.z = 0.09 * sin(k * 2.9 + 1.0) * calm + shake
		var block: MeshInstance3D = _blocks[i]
		block.visible = true
		block.transform = Transform3D(Basis.from_euler(Vector3(r.rotation.x, r.rotation.y, r.rotation.z)) * Basis.from_scale(Vector3.ONE * lerpf(0.86, 1.0, ease(minf(1.0, k / 0.3), 0.4))), p - Vector3.UP * _sunk[i])
		var ice := block.material_override as ShaderMaterial
		ice.set_shader_parameter("grown", clampf(k / 0.34, 0.0, 1.0))
		ice.set_shader_parameter("split", smoothstep(BURSTS - 0.7, BURSTS, k))
		return false
	if _swum.has(i) and st != St.DEAD:
		_climb[i] = _sunk[i]
		_show("swim_out", top)
		Sfx.world("paddle", top)
	_dry(i)
	if _climb.has(i):
		_climb[i] = maxf(0.0, _climb[i] - dt * 7.0)
		_sunk[i] = _climb[i]
		if _climb[i] == 0.0: _climb.erase(i)
	return false

func _dry(i: int) -> void:
	_swum.erase(i)
	if not _iced.has(i) and not rigs[i].iced: return
	_iced.erase(i)
	rigs[i].iced = false
	rigs[i].rotation = Vector3(0, rigs[i].rotation.y, 0)
	if _blocks.has(i): _blocks[i].visible = false

static var _ice_mesh: ArrayMesh
## A rough crystal, large enough for everybody with both arms up.
func _ice_block() -> MeshInstance3D:
	if not _ice_mesh:
		var dice := RandomNumberGenerator.new()
		dice.seed = 21
		const SIDES := 9
		var rings := []
		for row in [[-0.05, 0.50], [0.55, 0.76], [1.45, 0.80], [1.98, 0.62], [2.20, 0.30]]:
			var ring := []
			for k in SIDES:
				var way: float = (k + dice.randf_range(-0.22, 0.22)) * TAU / SIDES
				ring.append(Vector3(cos(way), 0, sin(way)) * row[1] * dice.randf_range(0.90, 1.10) + Vector3.UP * (row[0] + dice.randf_range(-0.09, 0.09)))
			rings.append(ring)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)      # every face flat, as ice breaks
		for j in rings.size() - 1:
			for k in SIDES:
				var q: Array = [rings[j][k], rings[j][(k + 1) % SIDES], rings[j + 1][(k + 1) % SIDES], rings[j + 1][k]]
				for v: int in [0, 1, 2, 0, 2, 3]: st.add_vertex(q[v])
		for k in SIDES:
			for v: Vector3 in [rings[-1][k], rings[-1][(k + 1) % SIDES], Vector3(0.05, 2.28, 0.0)]: st.add_vertex(v)
		st.generate_normals()
		_ice_mesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = _ice_mesh
	mi.material_override = ShaderMaterial.new()
	mi.material_override.shader = preload("res://scripts/view/ice_block.gdshader")
	mi.material_override.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

## Somebody who was in the water a moment ago.
func _froze(at: Vector3) -> bool:
	return arena.lake.z > 0.0 and at.y < 1.0 and Vector2(at.x - arena.lake.x, at.z - arena.lake.y).length() < arena.lake.z

func _tint(r: Rig, c: Color) -> void:
	if c.a == 0.0:
		if r.body.material_overlay: r.body.material_overlay = null
		return
	var m := r.body.material_overlay as StandardMaterial3D
	if not m:
		m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		r.body.material_overlay = m
	m.albedo_color = c

func _projectiles(a: Snap, b: Snap, k: float) -> void:
	var puff := clock > _smoke or clock < _smoke - 1.0
	if puff: _smoke = clock + 0.1
	for id in projs.keys():
		if not b.projs.has(id):
			projs[id].queue_free()
			projs.erase(id)
	for id in b.projs:
		var d: Array = b.projs[id]
		var n: MeshInstance3D = projs.get(id)
		if not n:
			n = MeshInstance3D.new()
			n.mesh = ItemModels.flying(d[0])
			n.scale = Vector3.ONE * ObjectSizes.held(d[0])
			add_child(n)
			projs[id] = n
			n.position = d[1]
		var from: Vector3 = a.projs[id][1] if a.projs.has(id) else d[1]
		var p := from.lerp(d[1], k)
		var mv := (p - n.position) * Vector3(1, 0, 1)      # the picture may be higher than the rule, on the floor
		var def := Defs.item(d[0])
		var big := ObjectSizes.held(d[0])
		n.position = Vector3(p.x, maxf(p.y, _under(p, big * 0.25) + ItemModels.below(n.mesh, n.basis)), p.z)
		if d[2]:
			if d[0] == 13 and not n.has_meta("down"):
				n.set_meta("down", true)
				n.mesh = ItemModels.puddle()
				_show("sticky_slime", n.position - Vector3(0, 0.1, 0))
			n.rotation = Vector3.ZERO
			n.scale = Vector3(1.9, 1.0, 1.9) if d[0] == 13 else Vector3.ONE * big
			n.position.y = _under(p, big * 0.25) + (0.03 if d[0] == 13 else ItemModels.below(n.mesh, n.basis))
			if d[0] == 20: n.position.y += 0.1 + sin(clock * 3.0) * 0.08; n.rotation.y = clock * 1.6
		elif d[0] == 2:
			if mv.length() > 0.01:
				n.look_at(n.position - Vector3(mv.x, 0.0001, mv.z))
				if puff: _show("rocket_trail", n.position - mv.normalized() * 0.5, mv.normalized())
		elif mv.length() > 0.001:
			var ax := Vector3(mv.z, 0, -mv.x)
			if d[0] == 8 and not n.has_meta("rolls"):
				n.set_meta("rolls", true)
				n.rotation.y = atan2(mv.x, mv.z) + PI / 2          # a tire rolls on its tread
			if ax.length() > 0.001: n.rotate(ax.normalized(), mv.length() * (2.2 if def.kind == ItemDef.Kind.ROLLER else 5.0))

## Closer (below 1) or farther. The player's choice is remembered.
const ZOOM_MIN := 0.6
const ZOOM_MAX := 1.35
var _zoom := 1.0

func zoom_by(k: float) -> void:
	Settings.data.zoom = clampf(Settings.data.zoom * k, ZOOM_MIN, ZOOM_MAX)

func _exit_tree() -> void:
	Settings.save_all()

func _camera(dt: float) -> void:
	Stage.frame(cam, 40.0)
	_zoom = lerpf(_zoom, clampf(Settings.data.zoom, ZOOM_MIN, ZOOM_MAX), 1.0 - exp(-12.0 * dt))
	var p: Vector3 = shown[me] if me >= 0 else Vector3(30, 0, 30)
	var last := latest()
	if last and me >= 0 and last.state[me] & 15 == St.DEAD: p = _cam_at
	_cam_at = _cam_at.lerp(p, 1.0 - exp(-7.0 * dt)) if _cam_at.distance_to(p) < 14.0 else p
	RenderingServer.global_shader_parameter_set("focus_pos", p + Vector3(0, 0.9, 0))
	_shake = maxf(0.0, _shake - dt * 2.2)
	var j := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * _shake * _shake * 1.2 if Settings.data.shake else Vector3.ZERO
	cam.position = _cam_at + Vector3(0, 0.6, 0) + CAM_DIR * 25.0 * _zoom + j
	cam.look_at_from_position(cam.position, cam.position - CAM_DIR)

func _beeps() -> void:
	var s := ceili(phase_t)
	if s == _beep: return
	_beep = s
	if s < 1 or s > 10: return
	# 3, 2, 1 climbs towards the GO. The end of a round ticks, louder and louder, and closes with the same three beats.
	if (phase == MatchSim.Phase.COUNTDOWN or phase in [1, 2]) and s <= 3: Sfx.personal("count", -2.0, 0.0, [1.0, 1.26, 1.122, 1.0][s])
	elif phase in [1, 2]: Sfx.personal("tick", -1.0 * (s - 4), 0.0)

# ---------------------------------------------------------------- events

func _add_pickup(id: int, type: int, pos: Vector3) -> void:
	if pickups.has(id): return
	var n := MeshInstance3D.new()
	n.mesh = ItemModels.mesh(type)
	n.scale = Vector3.ONE * ObjectSizes.lying(type)
	# It hovers just above the floor, whatever its shape, and keeps clear of walls. Only the picture moves, not the rule.
	var wide := n.mesh.get_aabb().size * n.scale * 0.5
	pos = _clear(pos, maxf(wide.x, wide.z))
	pos.y = _under(pos, maxf(wide.x, wide.z) * 0.8)
	var lift := 0.14 + ItemModels.below(n.mesh, n.basis)
	n.position = pos + Vector3.UP * lift
	add_child(n)
	pickups[id] = {"node": n, "type": type, "pos": pos, "lift": lift}

## The highest floor beneath something that reaches this far to all sides, so that it does not stick in a ramp or a step.
func _under(at: Vector3, reach: float) -> float:
	var h := arena.floor_at(at.x, at.z, at.y + 0.05, clock)
	for k in 6:
		var q := Vector2.from_angle(k * TAU / 6) * reach
		h = maxf(h, arena.floor_at(at.x + q.x, at.z + q.y, at.y + 0.05, clock))
	return h

## Moves it away from walls and posts it would reach into.
func _clear(at: Vector3, reach: float) -> Vector3:
	for again in 3:
		var push := Vector2.ZERO
		for k in 12:
			var q := Vector2.from_angle(k * TAU / 12)
			if arena.solid(Vector3(at.x + q.x * reach, at.y + 0.56, at.z + q.y * reach)): push -= q
		if push.length() < 0.5: break
		push = push.normalized() * 0.2
		at += Vector3(push.x, 0, push.y)
	return at

func _mine(a: int, b := -9) -> bool:
	return a == me or b == me

## An effect of the pack, unless it is too far away to be on the screen.
func _show(effect: String, at: Vector3, dir := Vector3.ZERO, strength := 1.0) -> void:
	if _near(at): fx.play(effect, at, dir, strength)

func _near(at: Vector3) -> bool:
	return Vector2(at.x - _cam_at.x, at.z - _cam_at.z).length() < 19.0

func _on_events(list: Array) -> void:
	if not loaded: _early.append_array(list); return
	for e in list: _event(e)

func _event(e: Array) -> void:
	match e[0]:
		Ev.PHASE:
			phase = e[1]
			phase_t = e[2]
			round_no = e[3]
			winner = e[4]
			wins = e[5]
			scores = e[6]
			_phase_changed()
		Ev.SPAWN: _add_pickup(e[1], e[2], e[3])
		Ev.GONE:
			if pickups.has(e[1]):
				pickups[e[1]].node.queue_free()
				pickups.erase(e[1])
		Ev.PICKUP:
			rigs[e[1]].picked()
			_show("grab_lift" if Defs.item(e[2]).heavy else "pickup", shown[e[1]])
			if _mine(e[1]):
				Sfx.personal("pickup")
				hud.tip(Defs.item(e[2]).title, Defs.item(e[2]).hint)
		Ev.DROP:
			if _mine(e[1]): Sfx.personal("drop")
		Ev.DISARM: _disarmed(e)
		Ev.SWING:
			rigs[e[1]].attack(e[2], e[4] if e.size() > 4 else 0)
			if _mine(e[1]):
				Sfx.personal("swing")
				# Not at every single blow, or it would get tiring.
				if e[2] == 1 and randf() < 0.3: Sfx.voice("atk_punch", info[me].chr)
				elif e[2] == 2 and randf() < 0.45: Sfx.voice("atk_kick", info[me].chr)
				elif e[2] == 3 and randf() < 0.45: Sfx.voice("effort", info[me].chr)
		Ev.THROW:
			rigs[e[1]].threw()
			_show("throw_arc", shown[e[1]] + Vector3.UP * 0.7, rigs[e[1]].basis.z, 1.5)
			if _mine(e[1], e[3]): Sfx.personal("throw")
			if e[1] == me: Sfx.voice("effort", info[me].chr)
			if e[2] == 2: Sfx.world("rocket", shown[e[1]])
		Ev.GRAB:
			rigs[e[1]].picked()
			_show("grab_lift", shown[e[1]])
			if _mine(e[1], e[2]): Sfx.personal("grab")
		Ev.TIRED:
			if e[1] == me:
				hud.tip("Too tired!", "You need %d%% energy to lift someone" % roundi(Defs.bal.throw_player_energy * 100))
				hud.weak()
				Sfx.personal("back")
		Ev.USE:
			rigs[e[1]].squash()
			fx.burst("star", shown[e[1]] + Vector3.UP, Defs.item(e[2]).color)
			if _mine(e[1]): Sfx.personal(ITEM_SOUND[e[2]])
		Ev.HEAL:
			_show("healing", shown[e[1]])
			if e[2] > 0: hud.pop("+%d" % e[2], shown[e[1]], Color(0.4, 1, 0.5))
			if _mine(e[1]): Sfx.personal("heal")
		Ev.HIT: _hit(e)
		Ev.SINK:
			hud.pop("HELP!", e[2] + Vector3.UP * 1.4, Color(1, 0.85, 0.45), 1.5)
			Sfx.world("sink", e[2], 2.0)
			if e[1] == me:
				hud.tip("Too deep!", "The quicksand has you...")
				Sfx.voice("yell", info[me].chr)
		Ev.KO:
			var sank := arena.sand_depth(e[3]) > 0.0 and _sink.has(e[1])
			if sank:
				_show("sand_gulp", Vector3(e[3].x, 0.05, e[3].z))
				hud.pop("GULP!", e[3] + Vector3.UP * 0.6, Color(1, 0.82, 0.4), 1.7)
				Sfx.world("gulp", e[3], 3.0)
			elif _froze(e[3]): hud.pop("FROZEN!", e[3] + Vector3.UP * 1.3, Color(0.65, 0.93, 1.0), 1.7)
			else: fx.burst("star", shown[e[1]] + Vector3.UP, Color(0, 0, 0, 0), 1.4)
			info[e[1]].deaths += 1
			if e[2] >= 0: info[e[2]].kos += 1
			hud.feed(e[2], e[1], "sank in the quicksand" if sank else "froze in the water" if _froze(e[3]) else "met a hazard", e.size() > 4 and e[4])
			if _mine(e[1], e[2]): hud.hush()
			if e[1] != me: hud.ko(shown[e[1]], e[2] == me)      # your own is shown in the middle of the screen
			if _mine(e[1], e[2]):
				Sfx.personal("ko")
				_shake = 0.6
			if e[1] == me: Sfx.voice("yell", info[me].chr)
			elif e[2] == me: Sfx.voice("laugh", info[me].chr, true, -3.0)
		Ev.RESPAWN:
			shown[e[1]] = e[2]
			_sunk[e[1]] = 0.0
			_climb.erase(e[1])
			_dry(e[1])
			_show("respawn", e[2])
			if _mine(e[1]): Sfx.personal("respawn")
		Ev.SCORE: scores = e[1]
		Ev.LAND:
			_show("dust_knockback", e[2], -rigs[e[1]].basis.z)
			rigs[e[1]].squash()
			if _mine(e[1]): Sfx.personal("land")
		Ev.JUMP:
			if _mine(e[1]): Sfx.voice("jump", info[me].chr, true, -4.0)
		Ev.BOUNCE:
			Sfx.world(ITEM_SOUND[e[1]], e[2], -3.0)
			if _near(e[2]): fx.dust(e[2])
		Ev.BREAK:
			if not e[1] in [7, 16]: _show("poof", e[2])
			else: fx.burst("chips" if e[1] == 7 else "splash", e[2], Defs.item(e[1]).color)
			if e[1] in [7, 16]: Sfx.world(ITEM_SOUND[e[1]], e[2])
		Ev.STATUS:
			var pos := shown[e[1]] + Vector3.UP * 1.4
			match e[2]:
				ItemDef.Effect.POOP: _show("poop_splash", shown[e[1]]); hud.pop("EWW!", pos, Color(0.75, 0.55, 0.3))
				ItemDef.Effect.DIZZY: _show("stink_cloud", shown[e[1]] + Vector3.UP, Vector3.ZERO, 0.5); hud.pop("PHEW!", pos, Color(0.75, 0.9, 0.3))
				ItemDef.Effect.FREEZE: _show("ice", shown[e[1]]); hud.pop("BRRR!", pos, Color(0.7, 0.95, 1))
				ItemDef.Effect.SLIP: hud.pop("WHOOPS!", pos, Color(1, 0.9, 0.3)); Sfx.world("slip", pos)
				ItemDef.Effect.SLOW: _show("sticky_slime", shown[e[1]]); hud.pop("YUCK!", pos, Color(0.5, 1, 0.4))
			if _mine(e[1]) and e[2] == ItemDef.Effect.SLOW: Sfx.personal("slime")
		Ev.IMMUNE:
			if _mine(e[1], e[2]): Sfx.personal("shield", -8.0)
		Ev.EXPLODE: _explosion(e[1], e[2])

## A weapon is knocked out of somebody's hands: a flash and a ring at the hands, sparks in the colour of the weapon.
func _disarmed(e: Array) -> void:
	var at := shown[e[1]]
	var hands := at + Vector3.UP * (1.9 if Defs.item(e[3]).heavy else 1.1)
	if pickups.has(e[4]):
		var q: Dictionary = pickups[e[4]]
		q.from = hands
		q.fly = 0.0
		q.node.position = hands
	if _near(at):
		fx.burst("star", hands, Color(0, 0, 0, 0), 1.2)
		fx.burst("chips", hands, Defs.item(e[3]).color, 0.9)
		fx.pack._flash(hands, Color(1, 0.95, 0.7, 0.9), 0.9, 0.16)
		fx.pack._ring(at, Color(1, 0.8, 0.25, 0.85), 0.35, 0.32, 3.6, 1.0)
	if not _mine(e[1], e[2]): return
	hud.hush()
	hud.pop("DROPPED IT!" if e[1] == me else "DISARMED!", at + Vector3.UP * 1.5, Color(1, 0.5, 0.25) if e[1] == me else Color(0.45, 0.95, 1), 1.25)
	Sfx.personal("clunk", -2.0)
	if e[1] == me:
		hud.tip("You lost the %s!" % Defs.item(e[3]).title, "A hit knocks weapons out of your hands. Grab it back!")
		_shake = maxf(_shake, 0.4)

func _hit(e: Array) -> void:
	var by: int = e[1]
	var vic: int = e[2]
	var dmg: int = e[3]
	var kind: int = e[4]
	rigs[vic].hurt()
	var at := shown[vic] + Vector3.UP
	var from := shown[vic] - shown[by] if by >= 0 else Vector3.ZERO
	from.y = 0.0
	match kind:
		1: _show("punch_hit", shown[vic], from, 1.6)
		2: _show("kick_hit", shown[vic], from, 1.35)
		50:      # lava
			_show("lava_splash", shown[vic])
			_singed[vic] = clock + 2.4
		51: pass      # icy water: _bathes draws the splash
		101: _show("hammer_hit", shown[vic], from, 1.6)
		_: fx.burst("star", at, Color(0, 0, 0, 0), 1.1)
	var involved := _mine(by, vic)
	if dmg > 0 and (involved or by < 0): hud.pop(str(dmg), at, Color(1, 0.35, 0.25) if vic == me else Color.WHITE, 1.1 if involved else 0.8)
	if involved and kind in [1, 2, 3, 101, 105, 118] and randf() < 0.45:
		hud.pop({1: ["POW!", "BIFF!", "BAP!"], 2: ["WHAM!", "BOOT!", "THWACK!"], 3: ["CRASH!", "SPLAT!", "THUD!"], 101: ["SMASH!", "BLAM!", "WHACK!"], 105: ["BONG!", "CLANG!", "GONG!"], 118: ["BOING!", "SPROING!", "KAPOW!"]}[kind].pick_random(), at + Vector3.UP * 1.9, Color(1, 0.9, 0.2), 1.4)
	# Personal hit sounds exist only for the two people involved.
	if not involved: return
	if kind == 1: Sfx.blow("punch", vic == me)
	elif kind == 2: Sfx.blow("kick", vic == me)
	elif kind == 3: Sfx.blow("hit", vic == me)
	elif kind == 50: Sfx.personal("sizzle")
	elif kind > 100 and Defs.item(kind - 100).kind in [ItemDef.Kind.MELEE, ItemDef.Kind.IMPACT, ItemDef.Kind.ROLLER]: Sfx.blow(ITEM_SOUND[kind - 100], vic == me)
	if vic == me:
		Sfx.voice("ouch", info[me].chr)
		_shake = maxf(_shake, 0.25 + dmg * 0.012)
	elif randf() < 0.25: Sfx.voice("ouch", info[vic].chr, false, -8.0)      # the one you hit

func _explosion(type: int, at: Vector3) -> void:
	var def := Defs.item(type)
	var near := _near(at)
	var pos := Vector3(at.x, arena.floor_at(at.x, at.z, at.y + 0.3, clock), at.z)
	if absf(pos.y - at.y) > 1.5: pos = at     # over a pit
	match type:
		2, 3, 20:
			if near: fx.blast("tnt_explosion", pos, maxf(def.radius, 1.8), CrazyLlamaVFX.ORANGE)
			hud.pop("BOOM!" if type != 20 else "SURPRISE!", pos, Color(1, 0.6, 0.15), 1.9)
			if type == 20: Sfx.world("surprise", pos)
			Sfx.world("boom", pos, 3.0)
		11: if near: fx.blast("ice", pos, def.radius, CrazyLlamaVFX.CYAN)
		12: if near: fx.blast("electric_shock", pos, def.radius, CrazyLlamaVFX.BLUE)
		15:
			if near: fx.blast("tornado", pos, def.radius, Color(0.8, 0.9, 1.0))
			hud.pop("WHOOOSH!", pos, Color(0.85, 0.92, 1), 1.6)
		17: if near: fx.play("stink_cloud", pos, Vector3.ZERO, clampf(def.radius / 2.0, 0.9, 1.7))
		19: fx.burst("splash", pos, Color(0, 0, 0, 0), 1.6); hud.pop("SPLOOSH!", pos, Color(0.5, 0.8, 1), 1.3)
		24: if near: fx.blast("healing", pos, def.radius, CrazyLlamaVFX.GREEN)
	if type in [11, 12, 15, 17, 19, 24]: Sfx.world(ITEM_SOUND[type], pos, 1.0)
	if me >= 0: _shake = maxf(_shake, clampf(0.8 - shown[me].distance_to(pos) * 0.07, 0.0, 0.7) * (1.0 if type in [2, 3, 15, 20] else 0.4))

func _hazard_fired(h: Hazard, pos: Vector3) -> void:
	match h.kind:
		Hazard.Kind.HAMMER: Sfx.world("slam", pos, 1.0); _show("hammer_hit", pos, Vector3.ZERO, 1.7)
		Hazard.Kind.STEAM: Sfx.world("steam", pos, -4.0)
		Hazard.Kind.FALLING:
			var logs := h.part == "logs"
			Sfx.world("slam" if logs else "icefall", pos)
			for k in [-2.0, 0.0, 2.0]: _show("dust_knockback" if logs else "ice", pos + Vector3(k, 0, 0), Vector3(k, 0, 0.1), 1.3)

func _phase_changed() -> void:
	match phase:
		MatchSim.Phase.COUNTDOWN:
			for id in pickups: pickups[id].node.queue_free()
			pickups.clear()
			fx.pack.clear_all()
			hud.banner("ROUND %d" % round_no if best_of > 1 else "GET READY!", 2.5)
		MatchSim.Phase.PLAY:
			hud.banner("GO!", 1.0)
			Sfx.personal("go", 0.0, 0.0)
		MatchSim.Phase.OVERTIME:
			hud.banner("OVERTIME! Items everywhere!", 2.5)
			Sfx.personal("go", 0.0, 0.0)
		MatchSim.Phase.ROUND_END: hud.banner("%s" % _winner_text("takes the round!"), 4.5)
		MatchSim.Phase.MATCH_END:
			if _over: return
			_over = true
			hud.banner(_winner_text("WINS!"), 2.0)
			get_tree().create_timer(1.6).timeout.connect(func(): finished.emit({"winner": winner, "scores": scores, "wins": wins, "info": info, "ffa": ffa, "me": me, "best_of": best_of}))

func team_name(t: int) -> String:
	return info[t].name if ffa else ["RED TEAM", "BLUE TEAM"][t]

func _winner_text(what: String) -> String:
	return "DRAW!" if winner < 0 else "%s %s" % [team_name(winner), what]
