extends Node
## Headless checks of the client: strict personal hit audio, sound files, models and settings.
const Ev_ := MatchSim.Ev
var fails := 0
func ok(c: bool, what: String) -> void:
	if not c: fails += 1; print("  FAIL: ", what)

func _ready() -> void:
	Settings.load_all()
	var roster := []
	for i in 20: roster.append({"name": "P%d" % i, "chr": i, "team": i % 2, "peer": 1 if i == 0 else 0})
	var sim := MatchSim.new({"arena": 0, "seed": 1}, roster)
	var d := sim.full_state()
	d.slot = 0
	var g := GameView.new()
	add_child(g)
	g.start(d)
	g._on_snapshot(sim.shared_snapshot(), sim.own_snapshot(0))
	await get_tree().process_frame
	var hear := func(e: Array) -> Dictionary:
		Sfx.played.clear()
		Sfx._last.clear()
		g._on_events([e])
		return Sfx.played.duplicate()
	const Ev := MatchSim.Ev
	for kind in [1, 2, 3, 101, 105, 118, 106, 104]:
		ok(hear.call([Ev.HIT, 4, 5, 10, kind, Vector3(30, 0, 30)]).is_empty(), "other players' hit %d must be silent" % kind)
		ok(not hear.call([Ev.HIT, 0, 5, 10, kind, Vector3(30, 0, 30)]).is_empty(), "my hit %d is audible" % kind)
		ok(hear.call([Ev.HIT, 5, 0, 10, kind, Vector3(30, 0, 30)]).has("ouch"), "being hit by %d is audible" % kind)
	for e in [[Ev.SWING, 5, 1, 0, 3], [Ev.SWING, 5, 2, 0, 6], [Ev.PICKUP, 5, 3, 999], [Ev.JUMP, 5], [Ev.KO, 5, 6, Vector3.ZERO], [Ev.GRAB, 5, 6], [Ev.LAND, 5, Vector3.ZERO], [Ev.HEAL, 5, 10], [Ev.THROW, 5, 6, -1, 9]]:
		ok(hear.call(e).is_empty(), "%s of others is silent" % Ev.keys()[e[0]])
	ok(hear.call([Ev.EXPLODE, 3, Vector3(30, 0, 30)]).has("boom"), "explosions are heard by everyone near")
	var seen := {}
	for t in range(1, 26):
		ok(Sfx._stream(GameView.ITEM_SOUND[t]) != null, "sound for item %d" % t)
		ok(not seen.has(GameView.ITEM_SOUND[t]), "unique sound for item %d" % t)
		seen[GameView.ITEM_SOUND[t]] = true
		var m := ItemModels.mesh(t)
		ok(m.get_surface_count() == 1 and m.surface_get_material(0) == ItemModels.material(), "model %d" % t)
		var box := m.get_aabb()
		ok(box.get_longest_axis_size() > 0.6 and box.get_longest_axis_size() < (1.8 if t == 10 else 1.45), "size of model %d: %s" % [t, box.size])
		if t in [3, 4, 9, 10, 11, 12, 13, 15, 16, 17, 19, 21, 22, 24]: ok(box.size.z > box.size.x * 0.7, "model %d is round, not flat: %s" % [t, box.size])
	ok(ItemModels.material().albedo_texture != null, "texture of the models")
	ok(ItemModels.flying(2) != ItemModels.mesh(2) and ItemModels.flying(3) == ItemModels.mesh(3), "the launcher fires a rocket")
	ok(ItemModels.puddle().get_aabb().size.y < 0.3, "slime on the floor is flat")
	_voices(hear)
	_health(g, sim)
	for s in ["punch", "kick", "hit", "ouch", "swing", "grab", "pickup", "throw", "drop", "heal", "ko", "respawn", "slam", "steam", "sizzle", "icefall", "jump", "land", "cry", "laugh", "llama", "click", "back", "select", "confirm", "logo", "count", "tick", "go", "win", "lose", "music_menu", "music_battle"]:
		ok(Sfx._stream(s) != null, "sound " + s)
	_stick(g.pad)
	_run_button(g)
	_own_places(g.pad)
	ok(hear.call([Ev.TIRED, 5]).is_empty() and not hear.call([Ev.TIRED, 0]).is_empty(), "only my own weakness is heard")
	_walk(sim.arena)
	_loading(sim, d)
	_on_the_floor(g)
	_surfaces()
	_disarm(g)
	_volcano()
	_avatars()
	_lips()
	_heads()
	ok(Settings.emitters() >= 15 and g.fx.pool.size() == Settings.emitters(), "particle pool")
	_results()
	_clips()
	_face()
	_moves(g)
	_countdown(g)
	await _effects(g, sim)
	_quicksand()
	_bath()
	_whole_colours()
	g.queue_free()
	await _menus()
	print("view: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)

## A weapon that is knocked away flies from the hands to its place. Sizes come from the list. The badge replaces the text.
## No object sinks into the floor: neither what waits to be picked up nor what was thrown, whichever way it lies.
func _on_the_floor(g: GameView) -> void:
	var was := g.arena
	var lowest := func(n: MeshInstance3D) -> float:
		var y := INF
		for v: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]: y = minf(y, (n.transform * v).y)
		return y
	for i in 5:
		g.arena = Arena.get_arena(i)
		for t in range(1, 26):
			var at := g.arena.item_spots[(t * 7 + i) % g.arena.item_spots.size()]
			g._add_pickup(9000 + t, t, at)
			var n: MeshInstance3D = g.pickups[9000 + t].node
			ok(lowest.call(n) >= at.y + 0.05 and lowest.call(n) < at.y + 0.75, "item %d lies on the floor of arena %d: %.2f" % [t, i, lowest.call(n) - at.y])
			n.queue_free()
			g.pickups.erase(9000 + t)
			for armed in [false, true]:
				if armed and Defs.item(t).kind != ItemDef.Kind.TRAP: continue
				var s := GameView.Snap.new()
				s.projs = {7: [t, at + Vector3(0.3, 0, 0.2), armed]}
				var from := GameView.Snap.new()
				from.projs = {7: [t, at, armed]}
				for k in [0.0, 0.3, 0.7, 1.0]: g._projectiles(from, s, k)
				g._projectiles(s, s, 1.0)
				var floor_y := g.arena.floor_at(at.x + 0.3, at.z + 0.2, at.y, g.clock)
				var low: float = lowest.call(g.projs[7])
				ok(low >= floor_y - 0.06, "thrown item %d does not sink into arena %d: %.2f" % [t, i, low - floor_y])
				g.projs[7].queue_free()
				g.projs.clear()
	g.arena = was

## Every arena has a surface on everything, and a map of the shade on its ground.
func _surfaces() -> void:
	var s: TextureLayered = ArenaView.surfaces()
	ok(s and s.get_layers() == 16 and s.get_width() in [256, 512], "the 16 surfaces")
	for i in 5:
		var kinds := {}
		for part in ["floor", "solid"]:
			for q in 4:
				var a: Array = load("res://arenas/a%d_%s_%d.res" % [i, part, q]).surface_get_arrays(0)
				ok(a[Mesh.ARRAY_TEX_UV] != null and a[Mesh.ARRAY_TEX_UV].size() == a[Mesh.ARRAY_VERTEX].size(), "arena %d %s %d can carry a surface" % [i, part, q])
				for c: Color in a[Mesh.ARRAY_COLOR]: kinds[roundi(c.a * 255.0) >> 2] = true
		ok(kinds.size() >= 3, "arena %d is made of several materials: %s" % [i, kinds.keys()])
		ok(load("res://arenas/a%d_shade.png" % i) != null, "shade of arena %d" % i)

func _disarm(g: GameView) -> void:
	ok(ObjectSizes.METRES.size() == 25, "a size for every object")
	for t in range(1, 26):
		var long := ItemModels.mesh(t).get_aabb().get_longest_axis_size()
		ok(absf(long * ObjectSizes.held(t) - ObjectSizes.METRES[t][0]) < 0.001 and absf(long * ObjectSizes.lying(t) - ObjectSizes.METRES[t][1]) < 0.001, "size of object %d" % t)
	g._on_events([[Ev_.SPAWN, 5001, 1, g.shown[5] + Vector3(1.5, 0, 0)], [Ev_.DISARM, 5, 0, 1, 5001]])
	var q: Dictionary = g.pickups[5001]
	ok(q.has("fly") and q.node.position.distance_to(g.shown[5]) < 2.5 and q.node.position.y > g.shown[5].y + 0.8, "it starts at the hands")
	ok(absf(q.node.mesh.get_aabb().get_longest_axis_size() * q.node.scale.x - ObjectSizes.METRES[1][1]) < 0.01, "size on the floor")
	for i in 40: g._process(0.03)
	ok(not q.has("fly") and Vector2(q.node.position.x - q.pos.x, q.node.position.z - q.pos.z).length() < 0.01, "and lands in its place")
	g._on_events([[Ev_.GONE, 5001]])
	for down in [false, true]:
		var im := KoBadge.texture(down).get_image()
		ok(im.get_size() == Vector2i(520, 380) and im.get_pixel(260, 190).a > 0.9 and im.get_pixel(2, 2).a < 0.1, "the badge is drawn")
	g.hud._kos.clear()
	g._on_events([[Ev_.KO, 5, 4, g.shown[5]], [Ev_.KO, 6, 0, g.shown[6]], [Ev_.KO, 0, 5, g.shown[0]]])
	ok(g.hud._kos.size() == 2 and not g.hud._kos[0][1] and g.hud._kos[1][1], "a badge for others, a large one for yours")

## The lava arena: everything around it is there, nothing of it stands where players walk, and what flies keeps moving.
func _volcano() -> void:
	var v := ArenaView.new()
	v.setup(Arena.new(2))
	add_child(v)
	var kinds := {}
	for n in v.find_children("*", "MeshInstance3D", true, false):
		if not n.has_meta("kind"): continue
		var kind: String = n.get_meta("kind")
		kinds[kind] = kinds.get(kind, 0) + 1
		ok(n.mesh != null and n.material_override.get_shader_parameter("picture") != null, "mesh and picture of " + kind)
		var p: Vector3 = n.global_position
		if kind == "volcanic_cliff": ok(p.x < 0.0 or p.x > 60.0 or p.z < 0.0 or p.z > 60.0, "a cliff stands inside the arena: %s" % p)
	ok(kinds.size() == 4 and kinds.values().reduce(func(a, b): return a + b) == 38, "surroundings of the lava arena: %s" % kinds)
	ok(v._motion.get_size() == Vector2i(48, 120) and v._rocks.size() == 4, "flying rocks, sparks and smoke")
	var before := v._rocks.map(func(r): return r.position)
	v.animate(0.5)
	var moved := 0
	for i in 4: if v._rocks[i].position.distance_to(before[i]) > 0.1: moved += 1
	ok(moved == 4, "%d of 4 rocks fly" % moved)
	v.free()

## Every choice of the customize screen changes the model, and no number can break it.
## Every nose and pair of eyebrows must be plain to see, and no hairdo may leave a hole in the head.
func _heads() -> void:
	for g in 2:
		var base := Avatar.with(Avatar.with(0, Avatar.GENDER, g), Avatar.HAIR, 3)
		for slot in [Avatar.NOSE, Avatar.BROWS]:
			var all: Array[PackedVector3Array] = []
			for v in Avatar.COUNT[slot]: all.append(Avatar.mesh(Avatar.with(base, slot, v)).surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
			for a in all.size():
				for b in a:
					var most := 0.0
					for i in all[a].size(): most = maxf(most, all[a][i].distance_to(all[b][i]))
					ok(most > 0.006, "%s %d and %d of %s differ by %.1f mm" % [Avatar.SLOTS[slot], b, a, ["men", "women"][g], most * 1000])
		for fine in [false, true]:
			var p := Avatar.part(["m_base", "f_base"][g], fine)
			for k: String in p.shape_index: ok(p.shape_turn[k].size() == p.shape_index[k].size() and p.shape_move[k].size() == p.shape_index[k].size(), "shape %s is complete" % k)
			for hair in Avatar.COUNT[Avatar.HAIR]:
				var code := Avatar.with(base, Avatar.HAIR, hair)
				var t := Avatar.mesh(code, fine).generate_triangle_mesh()
				var middle: Vector3 = Avatar.rest(code)[Rig.B.HEAD] + Vector3(0, 0.17, 0)
				var holes := 0
				for i in 400:
					var up := 1.0 - 1.75 * (i + 0.5) / 400                # evenly over the ball, except straight down the neck
					var d := Vector3(sin(i * 2.39996) * sqrt(1 - up * up), up, cos(i * 2.39996) * sqrt(1 - up * up))
					var hit := t.intersect_ray(middle, d)
					if hit.is_empty() or hit.position.distance_to(middle) > 0.5: holes += 1
				ok(holes == 0, "hairdo %d of %s: %d of 400 directions look out of the head" % [hair, ["men", "women"][g], holes])

## The lips rest closed, whatever mouth is chosen, and open for a shout.
func _lips() -> void:
	for g in 2:
		for m in Avatar.COUNT[Avatar.MOUTH]:
			var r := Rig.new()
			add_child(r)
			r.set_character(Avatar.with(Avatar.with(0, Avatar.GENDER, g), Avatar.MOUTH, m), false)
			r._idle_at = 999.0
			var gap := func() -> float: return r.rest[Rig.B.MOUTH].y - r.rest[Rig.B.HEAD].y - r.skel.get_bone_pose_position(Rig.B.MOUTH).y
			for i in 30: r.animate(1.0 / 30)
			ok(is_zero_approx(gap.call()), "mouth %d of %s rests closed" % [m, ["men", "women"][g]])
			r.state = SimPlayer.St.LAUNCH
			for i in 12: r.animate(1.0 / 30)
			ok(gap.call() > 0.03, "mouth %d of %s shouts in the air" % [m, ["men", "women"][g]])
			r.state = SimPlayer.St.NORMAL
			for i in 30: r.animate(1.0 / 30)
			ok(is_zero_approx(gap.call()), "mouth %d of %s closes again" % [m, ["men", "women"][g]])
			r.free()

func _avatars() -> void:
	for g in 2:
		var base := Avatar.with(Avatar.with(0, Avatar.GENDER, g), Avatar.HAIR, 3)
		for slot in range(1, Avatar.COUNT.size()):
			var seen := {}
			for v in Avatar.COUNT[slot]:
				var code := Avatar.with(base, slot, v)
				ok(Avatar.pick(code, slot) == v and Avatar.clean(code) == code, "%s %d is stored" % [Avatar.SLOTS[slot], v])
				ok(Avatar.NAMES[g][slot].size() == Avatar.COUNT[slot] and Avatar.label(code, slot) != "", "%s %d has a name" % [Avatar.SLOTS[slot], v])
				var m := Avatar.mesh(code)
				var sum := [m.surface_get_material(0).albedo_texture.get_instance_id()]
				var count := 0
				for k in m.get_surface_count():
					var a := m.surface_get_arrays(k)
					sum.append(a[Mesh.ARRAY_VERTEX])
					count += a[Mesh.ARRAY_VERTEX].size()
				seen[hash(sum)] = true
				ok(count < 6200, "light look %d has %d vertices" % [code, count])
			ok(seen.size() == Avatar.COUNT[slot], "%s of %s: %d different of %d" % [Avatar.SLOTS[slot], ["men", "women"][g], seen.size(), Avatar.COUNT[slot]])
	for n in [-1, 0, 7, 19, Avatar.MAX, 1 << 40, -99999]:
		var c := Avatar.clean(n)
		for slot in Avatar.COUNT.size(): ok(Avatar.pick(c, slot) < Avatar.COUNT[slot], "number %d becomes a valid look" % n)
	for i in 300:
		var c := Avatar.random()
		ok(Avatar.clean(c) == c and Avatar.title(c) != "", "random look %d" % c)
	# One rig can change from one body to the other.
	var r := Rig.new()
	add_child(r)
	for g in [0, 1, 0]:
		r.set_character(Avatar.with(Avatar.random(), Avatar.GENDER, g), g == 1)
		r.animate(0.03)
		ok(r.rest.size() == Rig.B.size() + 2 * Avatar.COUNT[Avatar.EYES] and r.skel.get_bone_global_rest(Rig.B.HEAD).origin.is_equal_approx(r.rest[Rig.B.HEAD]), "bones fit body %d" % g)
	r.free()

## The poop shows on the face while it lasts, in every state, and is gone afterwards.
## Voices and blows come in many variants, never the same twice in a row, and only yours are heard.
func _voices(hear: Callable) -> void:
	for n in {"atk_punch": 9, "atk_kick": 8, "ouch": 7, "yell": 3, "effort": 3, "jump": 4, "laugh": 4, "cry": 4, "punch": 10, "kick": 10, "hit": 10, "smash": 8, "bonk": 8, "stone": 8, "crack": 8, "clunk": 8, "land": 8, "click": 3, "llama": 3, "swing": 5, "boom": 3}.keys():
		var list := Sfx.variants(n)
		ok(list.size() >= 3, "%s has %d variants" % [n, list.size()])
		for w: AudioStreamWAV in list: ok(w.get_length() > 0.03 and w.get_length() < 3.0 and w.mix_rate == 32000, "%s has a proper length" % n)
		var last: AudioStream = null
		var used := {}
		for i in 80:
			var w := Sfx._stream(n)
			ok(w != last, "%s repeats itself" % n)
			last = w
			used[w] = true
		ok(used.size() == list.size(), "%s uses all its variants" % n)
	var said := {}
	for i in 40:
		for kind in [1, 2, 3]:
			for k in hear.call([Ev_.SWING, 0, kind, 0, 0]): said[k] = said.get(k, 0) + 1
			ok(hear.call([Ev_.SWING, 5, kind, 0, 0]).is_empty(), "the shouts of others are silent")
	ok(said.get("atk_punch", 0) > 3 and said.get("atk_kick", 0) > 6 and said.get("effort", 0) > 6, "shouts with the attacks: %s" % said)
	ok(said.atk_punch < 26 and said.atk_kick < 33, "most blows go without a shout: %s" % said)
	# Blows are quiet, and quieter still in the thick of a fight. No second "ouch" while the first is hardly over.
	for n in ["punch", "kick", "hit", "smash", "bonk", "stone", "crack", "clunk", "rubber", "swing"]:
		for w: AudioStreamWAV in Sfx.variants(n):
			var top := 0.0
			var play := w.instantiate_playback()
			play.start()
			for v in play.mix_audio(w.mix_rate / AudioServer.get_mix_rate(), int(w.get_length() * AudioServer.get_mix_rate())): top = maxf(top, absf(v.x))
			ok(top > 0.02 and top < 0.42, "%s peaks at %.2f" % [n, top])
	Sfx._blow_at = -9999
	var heat := []
	for i in 6: Sfx.blow("punch"); heat.append(Sfx._heat)
	ok(heat == [0, 1, 2, 3, 4, 4], "blows in a row climb and get softer: %s" % [heat])
	Sfx._last.clear(); Sfx.played.clear(); Sfx._said = ""
	for i in 5: Sfx.voice("ouch", 0)
	ok(Sfx.played.get("ouch", 0) == 1, "one ouch at a time")
	ok(hear.call([Ev_.KO, 0, 5, Vector3.ZERO]).has("yell") and hear.call([Ev_.KO, 5, 0, Vector3.ZERO]).has("laugh"), "a yell when knocked out, a laugh for a knock-out")
	Sfx._last.clear(); Sfx._said = ""
	Sfx.voice("atk_kick", Avatar.with(0, Avatar.GENDER, 0))
	ok(Sfx._mouth.stream in Sfx.variants("atk_kick"), "the voice of a boy")
	Sfx._last.clear()
	Sfx.voice("atk_kick", Avatar.with(0, Avatar.GENDER, 1))
	ok(Sfx._mouth.stream in Sfx.variants("atk_kick_g"), "girls have their own voice")
	for n in ["atk_punch", "atk_kick", "ouch", "yell", "effort", "jump", "laugh", "cry"]: ok(Sfx.variants(n).size() >= 3 and Sfx.variants(n + "_g").size() == Sfx.variants(n).size(), "%s for boys and girls" % n)
	var tones := {}
	for i in 30:
		var t := Sfx.tone_of(Avatar.random())
		ok(t >= 0.93 and t <= 1.07, "tone %.2f" % t)
		tones[snappedf(t, 0.02)] = true
	ok(tones.size() > 3, "not everybody sounds the same")

## 3, 2, 1 in rising pitch before a round; ticks, then the same three beats at its end. The music loops without a gap.
func _countdown(g: GameView) -> void:
	var was := [g.phase, g.phase_t]
	for k in [[MatchSim.Phase.COUNTDOWN, 3, "count"], [MatchSim.Phase.COUNTDOWN, 2, "count"], [MatchSim.Phase.COUNTDOWN, 1, "count"], [MatchSim.Phase.COUNTDOWN, 5, ""], [MatchSim.Phase.PLAY, 11, ""], [MatchSim.Phase.PLAY, 10, "tick"], [MatchSim.Phase.PLAY, 4, "tick"], [MatchSim.Phase.PLAY, 3, "count"], [MatchSim.Phase.PLAY, 0, ""], [MatchSim.Phase.ROUND_END, 2, ""]]:
		Sfx.played.clear(); Sfx._last.clear()
		g.phase = k[0]; g.phase_t = k[1]; g._beep = -1
		g._beeps(); g._beeps()
		ok(Sfx.played == ({k[2]: 1} if k[2] != "" else {}), "phase %d at %d s plays %s" % [k[0], k[1], Sfx.played])
	g.phase = was[0]; g.phase_t = was[1]
	for n in ["music_menu", "music_battle"]:
		var w: AudioStreamWAV = Sfx._stream(n)
		ok(w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.stereo and absf(w.loop_end / float(w.mix_rate) - w.get_length()) < 0.01, n + " loops as a whole")

## Every menu on three shapes of screen: nothing sticks out, every button is big enough for a thumb, and the choices do what they say.
func _menus() -> void:
	Settings.frozen = true
	var app := App.new()
	add_child(app)
	var press := func(what: String) -> void:
		for b: Button in app.root.find_children("*", "Button", true, false):
			if (b.text == what or b.name == what or (b.has_node("pair") and b.get_node("pair/words").text == what)) and not b.is_queued_for_deletion(): b.pressed.emit(); return
		ok(false, "no button " + what)
	# The name on the home screen leads to where it can be changed.
	Settings.data.name = "Before"
	app.home()
	press.call("Before")
	await get_tree().process_frame
	var n_: LineEdit = app.root.find_child("Name", true, false)
	ok(app.screen == "characters" and n_ and n_.text == "Before" and n_.has_focus(), "the name can be typed at once")
	n_.text = "  Juan  "; n_.text_changed.emit(n_.text)
	ok(Settings.data.name == "Juan", "the new name is taken")
	n_.text = "  "; n_.text_changed.emit(n_.text); n_.release_focus()
	ok(Settings.data.name == "Juan" and n_.text == "Juan", "an empty name is not")
	app.back()
	press.call("Juan")
	app.settings()
	ok((app.root.find_child("Name", true, false) as LineEdit).text == "Juan", "the settings know it too")
	var member := func(i: int) -> Dictionary: return {"peer": i, "name": "Long Name %02d" % i, "chr": Avatar.random(), "team": i % 2, "ready": i % 3 == 0}
	var room := {"code": "ABCDE", "host": 1, "me": 1, "members": range(1, 21).map(member), "cfg": {"name": "Twenty-four letters here", "public": false, "pass": "ABCD1234", "ffa": false, "elimination": true, "bots": true, "best_of": 3, "arena": 4, "size_a": 10, "size_b": 10, "ffa_size": 20, "difficulty": 2}}
	var screens := {"home": app.home, "how to": app.how_to, "settings": app.settings, "character": app.characters, "lan": app.lan_screen, "create": func(): app.lan = true; app.create_room(),
		"create online": func(): app.lan = false; app._config_screen("ROOM SETTINGS", "SAVE", func(): pass), "lobby": func(): Net.room = room; app.lobby(), "lobby guest": func(): Net.room = room.merged({"me": 2}, true); app.lobby(), "lobby ffa": func(): room.cfg.ffa = true; Net.room = room; app.lobby()}
	for h in [300, 520, 720, 1000, 1440, 2160]:
		for wide in [0.6, 1.0, 1.34, 1.78, 2.4]:
			var u := App.units(Vector2(h * wide, h))
			ok(u.x >= 959 and u.y >= 559 and absf(float(u.x) / u.y - wide) < 0.01, "a window %d x %d is %s units" % [h * wide, h, u])
	ok(App.units(Vector2(1280, 720)) == Vector2i(1280, 720) and App.units(Vector2(2560, 1440)) == Vector2i(1280, 720), "twice the window, twice the game")
	# computer, long phone, tablet, phones in a browser with and without its bars, small and large browser windows
	for shape in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1024, 768), Vector2i(844, 390), Vector2i(667, 331), Vector2i(740, 300), Vector2i(640, 480), Vector2i(2560, 1300), Vector2i(768, 730), Vector2i(960, 1000), Vector2i(500, 700), Vector2i(1920, 400)]:
		get_tree().root.size = shape
		await _editor(app, shape)
		for n in screens:
			Net.room = {}
			screens[n].call()
			for k in 3: await get_tree().process_frame
			var all := get_viewport().get_visible_rect()
			if n == "home": print("menus on ", all.size)
			ok(app.root.get_combined_minimum_size().x <= all.size.x and app.root.get_combined_minimum_size().y <= all.size.y, "%s needs %s of %s" % [n, app.root.get_combined_minimum_size(), all.size])
			for b: Button in app.root.find_children("*", "Button", true, false):
				if not b.is_visible_in_tree(): continue
				var r := b.get_global_rect()
				ok(r.size.x >= 44.0 and r.size.y >= 44.0, "%s: button %s is %s" % [n, b.name, r.size])
				var p: Node = b
				while p and not p is ScrollContainer: p = p.get_parent()
				if not p: ok(all.grow(1.0).encloses(r) or b.get_parent() == null, "%s: button %s at %s leaves the screen" % [n, b.name, r])
	Net.room = {}
	app.lan = false
	app._config_screen("X", "SAVE", func(): pass)
	for t in [["Royal Rumble", "ffa", true], ["Teams", "ffa", false], ["3v3", "size_a", 3], ["Best of 5", "best_of", 5], ["Out for good", "elimination", true], ["Hard", "difficulty", 2], ["Off", "bots", false], ["Easy", "bots", true], ["Arena3", "arena", 3], ["Private", "public", false], ["Public", "public", true]]:
		press.call(t[0])
		ok(app.cfg[t[1]] == t[2], "%s sets %s to %s" % [t[0], t[1], app.cfg[t[1]]])
	var saved := [0]
	app.cfg.pass = ""
	app._config_screen("X", "SAVE", func(): saved[0] += 1)
	press.call("Private")
	var word: LineEdit = app.root.find_child("Passcode", true, false)
	ok(word.is_visible_in_tree() and word.text.length() == 4 and app.cfg.pass == word.text, "a private room gets a passcode: " + word.text)
	word.text = "a-1"; word.text_changed.emit(word.text); press.call("SAVE")
	ok(saved[0] == 0, "one that is too short is refused")
	word.text = "abc 12"; word.text_changed.emit(word.text); press.call("SAVE")
	ok(saved[0] == 1 and app.cfg.pass == "ABC12", "a good one is taken: " + app.cfg.pass)
	press.call("Public")
	ok(not word.is_visible_in_tree(), "a public room has none")
	for c in [[{"public": false, "pass": "llama7"}, "LLAMA7"], [{"public": true, "pass": "llama7"}, ""]]: ok(RoomServer.clean_config(c[0]).pass == c[1], "the server keeps %s" % c[1])
	ok(RoomServer.clean_config({"public": false, "pass": [1]}).pass.length() == 4, "a private room is never without one")
	app.screen = "online"
	app._ask_pass("ABCDE", true)
	await get_tree().process_frame
	ok(get_viewport().get_visible_rect().encloses((app.root.get_node("ask").get_child(0).get_child(0) as Control).get_global_rect()), "the question fits")
	app.back()
	ok(not app.root.has_node("ask") and app.screen == "online", "back closes the question only")
	app.characters()
	press.call("Female")
	var hair := Avatar.pick(Settings.data.avatar, Avatar.HAIR)
	press.call("HairNext"); press.call("Skin2")
	ok(Avatar.pick(Settings.data.avatar, Avatar.GENDER) == 1 and Avatar.pick(Settings.data.avatar, Avatar.HAIR) == (hair + 1) % 11 and Avatar.pick(Settings.data.avatar, Avatar.SKIN) == 2, "the customize buttons")
	app.how_to()
	press.call("Items")
	ok(app.root.find_children("*", "Label", true, false).any(func(l): return l.text == "Frying Pan"), "all items are explained")
	for n in Icons.SHAPES: ok(Icons.tex(n).get_width() == 96, "icon " + n)
	app.queue_free()

## The bar hangs below the feet, shows losses at once with a trail behind, and heals smoothly.
func _health(g: GameView, sim: MatchSim) -> void:
	var b := HealthBar.new()
	b.update(1.0, 0.016)
	ok(b.hp == 1.0 and b.hit == 0.0, "a full bar is quiet")
	b.update(0.6, 0.016)
	ok(b.hp == 0.6 and b.trail == 1.0 and b.hit > 0.9, "a hit shows at once and leaves a trail")
	for i in 120: b.update(0.6, 0.016)
	ok(is_equal_approx(b.trail, 0.6) and b.hit == 0.0, "the trail catches up")
	b.update(0.9, 0.016)
	ok(b.hp < 0.7 and b.heal > 0.9, "healing fills up smoothly")
	for i in 120: b.update(0.9, 0.016)
	ok(is_equal_approx(b.hp, 0.9) and b.heal == 0.0, "healed")
	ok(b.colour(true, Color.BLUE) == HealthBar.OK and b.colour(false, Color.BLUE) == Color.BLUE, "green for you, team colour for the others")
	b.reset(0.2)
	ok(b.colour(true, Color.BLUE) == HealthBar.LOW and b.hit == 0.0, "red when nearly empty")
	ok(HealthBar.texture().get_size() == Vector2(256, 256), "the picture of the bar")
	ok(g.hud.bars.size() == g.info.size(), "a bar for everyone")
	var s := g.latest()
	for i in [g.me, 5]:
		var feet := g.cam.unproject_position(g.shown[i]).y
		ok(g.hud.bar_place(i, s).y > feet + 6.0, "the bar is below the feet, by %d pixels" % (g.hud.bar_place(i, s).y - feet))
	s.hold[5] = 6
	ok(g.hud.bar_place(6, s).y > g.hud.bar_place(5, s).y + 25.0 * g.hud.size.y / 720.0, "whoever is carried has it below the bar of the carrier")
	s.hold[5] = -1

## Every effect of the VFX pack belongs to something that happens in the game, and far ones are skipped.
func _effects(g: GameView, sim: MatchSim) -> void:
	const E := ItemDef.Effect
	g._on_events([[Ev_.PHASE, MatchSim.Phase.PLAY, 60.0, 1, -1, g.wins, g.scores]])
	for i in g.shown.size(): g.shown[i] = g._cam_at + Vector3(i * 0.2, 0, 0)
	var at := g._cam_at
	var cases := {"punch_hit": [Ev_.HIT, 4, 5, 10, 1, at], "kick_hit": [Ev_.HIT, 4, 5, 15, 2, at], "hammer_hit": [Ev_.HIT, 4, 5, 25, 101, at], "lava_splash": [Ev_.HIT, -1, 5, 15, 50, at],
		"tnt_explosion": [Ev_.EXPLODE, 3, at], "electric_shock": [Ev_.EXPLODE, 12, at], "ice": [Ev_.EXPLODE, 11, at], "healing": [Ev_.HEAL, 5, 10], "respawn": [Ev_.RESPAWN, 5, at],
		"pickup": [Ev_.PICKUP, 5, 6, 999], "grab_lift": [Ev_.GRAB, 5, 6], "throw_arc": [Ev_.THROW, 5, 6, -1, 9], "dust_knockback": [Ev_.LAND, 5, at],
		"poop_splash": [Ev_.STATUS, 5, E.POOP], "sticky_slime": [Ev_.STATUS, 5, E.SLOW],
		"stink_cloud": [Ev_.EXPLODE, 17, at], "tornado": [Ev_.EXPLODE, 15, at], "poof": [Ev_.BREAK, 12, at]}
	for id in cases:
		g.fx.pack.clear_all()
		g.fx.seen.clear()
		g._on_events([cases[id]])
		ok(g.fx.seen.has(id) and g.fx.pack.active.size() > 0, "%s is shown, got %s" % [id, g.fx.seen])
		for p in g.fx.pack.active: ok(p.origin.is_finite() and p.origin.distance_to(at) < 6.0, "%s is in place" % id)
	for i in 30: g._on_events([[Ev_.EXPLODE, 3, at]])
	ok(g.fx.pack.active.size() <= g.fx.pack.max_particles, "parts are limited")
	g.fx.pack.clear_all()
	g.fx.seen.clear()
	for e in [[Ev_.EXPLODE, 3, at + Vector3(30, 0, 0)], [Ev_.EXPLODE, 11, at + Vector3(0, 0, 30)], [Ev_.RESPAWN, 5, at + Vector3(30, 0, 0)]]: g._on_events([e])
	ok(g.fx.seen.is_empty() and g.fx.pack.active.is_empty(), "far effects are skipped")
	# stars circle a dazed head, the rocket smokes
	g.fx.pack.start_status(g.rigs[5], "stun", 0.25, 0.5)
	g.fx.pack.start_status(g.rigs[5], "stun", 0.25, 0.5)
	ok(g.fx.pack.statuses.size() == 1, "one ring of stars for each head")
	g.fx.pack.advance(0.1)
	ok(g.fx.pack.active.size() > 0, "stun stars")
	var a := GameView.Snap.new()
	var b := GameView.Snap.new()
	a.projs[7] = [2, at + Vector3.UP, false]
	b.projs[7] = [2, at + Vector3(1, 1, 0), false]
	g.clock = 50.0
	g._projectiles(a, b, 0.0)
	g.clock = 50.3
	g._projectiles(a, b, 1.0)
	ok(g.fx.seen.has("rocket_trail"), "rocket trail")
	b.projs = {8: [13, at, true]}
	g._projectiles(b, b, 1.0); g._projectiles(b, b, 1.0)
	ok(g.fx.seen.get("sticky_slime") == 1, "slime splashes once when it lands")
	g._on_events([[Ev_.PHASE, MatchSim.Phase.COUNTDOWN, 3.0, 2, -1, g.wins, g.scores]])
	ok(g.fx.pack.active.is_empty() and g.fx.pack.statuses.is_empty(), "a new round starts clean")
	var st := Stage.new()
	add_child(st)
	st.results({"winner": 0, "info": g.info, "me": 0, "ffa": false})
	for i in 40: st._next = 0.0; st._process(0.02)
	ok(st.fx.seen.has("victory"), "confetti for the winners")
	st.free()
	await get_tree().process_frame

## WebP smears streaks over the colours wherever alpha is 0, and in the surfaces alpha only says how worn something is.
func _whole_colours() -> void:
	var raw := Pictures.image("res://arenas/surfaces.webp")
	raw.convert(Image.FORMAT_RGBA8)
	var data := raw.get_data()
	var gone := 0
	for i in range(3, data.size(), 52): gone += int(data[i] == 0)
	ok(gone == 0, "the colours of the surfaces are complete, %d missing" % gone)

## Somebody wades into the quicksand, goes under and comes back: never floating, never seen below the sand.
func _quicksand() -> void:
	var sim := MatchSim.new({"arena": 4, "seed": 2}, [{"name": "A", "chr": 1, "team": 0, "peer": 1}, {"name": "B", "chr": 2, "team": 1, "peer": 2}])
	var d := sim.full_state()
	d.slot = 0
	var g := GameView.new()
	add_child(g)
	g.start(d)
	g.set_process(false)
	var mid := Vector3(sim.arena.pit.x, 0, sim.arena.pit.y)
	g._cam_at = mid
	g.shown[0] = mid; g.shown[1] = mid
	var draw := func(at: Vector3, st: int, secs: float) -> void:
		for i in roundi(secs * 30.0): g._animate(1, at, 0.0, st, 1, true, 1.0 / 30.0)
	g._on_snapshot(sim.shared_snapshot(), sim.own_snapshot(0))
	var S := SimPlayer.St
	draw.call(mid + Vector3(9, 0, 0), S.NORMAL, 0.5)
	ok(g._sunk[1] == 0.0 and g.fx.seen.is_empty(), "dry feet beside the sand")
	draw.call(mid + Vector3(4.6, 0, 0), S.NORMAL, 0.6)
	var shallow: float = g._sunk[1]
	draw.call(mid + Vector3(2.5, 0, 0), S.NORMAL, 0.6)
	ok(shallow > 0.1 and g._sunk[1] > shallow + 0.1 and g._sunk[1] < 0.6, "the legs go in deeper towards the middle: %.2f, %.2f" % [shallow, g._sunk[1]])
	ok(g.fx.seen.has("sand_wade") and g.rigs[1].visible, "ripples around the legs")
	g._on_events([[Ev_.SINK, 1, mid]])
	draw.call(mid, S.SINK, 1.2)
	var half: float = g._sunk[1]
	draw.call(mid, S.SINK, 1.2)
	ok(half > 0.8 and half < 1.8 and g._sunk[1] > 1.9 and absf(g.rigs[1].position.y + g._sunk[1]) < 0.01, "sinks %.2f m, then %.2f" % [half, g._sunk[1]])
	ok(g.fx.seen.has("sand_sink") and not g.marks[1].visible, "sand boils around the one who sinks")
	g._on_events([[Ev_.KO, 1, -1, mid]])
	ok(g.fx.seen.has("sand_gulp") and g.hud._feed[-1][3], "the sand closes")
	draw.call(mid, S.DEAD, 0.3)
	ok(not g.rigs[1].visible, "nobody lies on top of it")
	g._on_events([[Ev_.RESPAWN, 1, mid + Vector3(12, 0, 0)]])
	draw.call(mid + Vector3(12, 0, 0), S.NORMAL, 0.1)
	ok(g.rigs[1].visible and g._sunk[1] < 0.01, "back again, not stuck in the floor")
	draw.call(mid + Vector3(12, 0, 0), S.NORMAL, 1.0)
	ok(g.rigs[1].position.y > -0.01, "on solid ground")
	g.free()

## The hole in the ice: a splash, a swimmer, out again or a block of ice that bursts.
func _bath() -> void:
	var sim := MatchSim.new({"arena": 3, "seed": 2}, [{"name": "A", "chr": 1, "team": 0, "peer": 1}, {"name": "B", "chr": 2, "team": 1, "peer": 2}])
	var d := sim.full_state()
	d.slot = 0
	var g := GameView.new()
	add_child(g)
	g.start(d)
	g.set_process(false)
	var mid := Vector3(sim.arena.lake.x, 0.06, sim.arena.lake.y)
	g._cam_at = mid
	g.shown[0] = mid; g.shown[1] = mid
	g._on_snapshot(sim.shared_snapshot(), sim.own_snapshot(0))
	var S := SimPlayer.St
	var draw := func(at: Vector3, st: int, secs: float) -> void:
		for i in roundi(secs * 30.0): g._animate(1, at, 0.0, st, 1, true, 1.0 / 30.0)
	var beside := mid + Vector3(10, 0, 0)
	draw.call(beside, S.NORMAL, 0.3)
	ok(g._sunk[1] == 0.0 and g.fx.seen.is_empty(), "dry beside the hole")
	draw.call(mid, S.SWIM, 1.0)
	ok(g.fx.seen.get("water_splash", 0) == 1 and g.fx.seen.get("swim", 0) >= 3, "one splash, then strokes: %s" % g.fx.seen)
	ok(g._sunk[1] > 0.7 and g._sunk[1] < 1.2 and g.rigs[1].visible and not g.marks[1].visible, "head above the water")
	draw.call(beside, S.NORMAL, 0.5)
	ok(g.fx.seen.has("swim_out") and g._sunk[1] == 0.0 and g.marks[1].visible and not g.rigs[1].iced, "out again, on the ice")
	draw.call(mid, S.SWIM, 1.5)
	g._on_events([[Ev_.KO, 1, -1, mid, true]])
	draw.call(mid, S.DEAD, 0.6)
	ok(g.rigs[1].iced and g._blocks[1].visible and g.fx.seen.has("freeze_over"), "frozen in a block")
	var pose: Quaternion = g.rigs[1].skel.get_bone_pose_rotation(Rig.B.ARM_L)
	draw.call(mid, S.DEAD, 0.6)
	ok(pose.is_equal_approx(g.rigs[1].skel.get_bone_pose_rotation(Rig.B.ARM_L)) and g.rigs[1].visible, "does not move a finger")
	ok(g.hud._feed[-1][3] == "froze in the water" and g.hud._feed[-1][4], "the list says so, and that it is a point")
	draw.call(mid, S.DEAD, 1.5)
	ok(g.fx.seen.get("ice_burst", 0) == 1 and not g._blocks[1].visible and not g.rigs[1].visible, "the block bursts")
	g._on_events([[Ev_.RESPAWN, 1, beside]])
	draw.call(beside, S.NORMAL, 0.1)
	ok(g.rigs[1].visible and not g.rigs[1].iced and g._sunk[1] == 0.0 and g.rigs[1].rotation.x == 0.0, "thawed")
	draw.call(mid, S.DEAD, 0.3)
	ok(not g.rigs[1].iced, "nobody freezes who was not in the water")
	g.hud._freeze(0.1)
	ok(not g.hud._frost.visible, "no frost on a dry view")
	g.pred.ready = true; g.pred.me.state = S.SWIM; g.pred.me.state_t = 0.2
	g.hud._freeze(0.1)
	ok(g.hud._frost.visible and g.hud._cold > 0.8, "frost when time runs out")
	g.free()

## Every punch and kick reaches forward when it lands, looks different from the others and ends back at rest.
func _moves(g: GameView) -> void:
	g._on_events([[MatchSim.Ev.SWING, 5, 2, 0, 6]])
	ok(g.rigs[5].atk == 2 and g.rigs[5].move == 6, "the look comes from the match")
	for kind in [1, 2]:
		var poses := []
		for m in Defs.MOVES[kind]:
			var r := Rig.new()
			add_child(r)
			r.set_character(0)
			r._idle_at = 1e9
			r.state = SimPlayer.St.ATTACK
			for i in 30: r.animate(1.0 / 60)
			var before := r._cur.duplicate()
			r.attack(kind, m)
			var reach := 0.0
			var pose := []
			var land := 0.13 if kind == 1 else 0.24
			while r.atk_t < land:
				r.animate(1.0 / 60)
				if r.atk_t < land - 0.06: continue
				for b in ([Rig.B.FORE_L, Rig.B.FORE_R] if kind == 1 else [Rig.B.SHIN_L, Rig.B.SHIN_R]):
					# The hand, foot or (flying) knee, seen from between the feet.
					var end: Vector3 = r.skel.transform * r.skel.get_bone_global_pose(b) * Vector3(0, 0.0 if kind == 2 and m == 7 else -0.3, 0)
					reach = maxf(reach, end.z)
			pose = r._cur.duplicate()
			pose.append(r._tilt); pose.append(Vector3(0, r._lift, 0))
			ok(reach > 0.3, "attack %d look %d reaches %.2f m" % [kind, m, reach])
			for o in poses.size():
				var far := 0.0
				for b in pose.size(): far += pose[b].distance_to(poses[o][b])
				ok(far > 0.8, "attack %d looks %d and %d are alike" % [kind, o, m])
			poses.append(pose)
			for i in 60: r.animate(1.0 / 60)
			var off := 0.0
			for b in before.size(): off = maxf(off, before[b].distance_to(r._cur[b]))
			ok(off < 0.15 and r.skel.position.length() < 0.1 and r._tilt == Vector3.ZERO, "attack %d look %d ends at rest, off by %.2f" % [kind, m, off])
			r.free()

## The motions from Meshy: nothing sinks into the floor, loops do not jump, and a punch never waits for one of them.
func _clips() -> void:
	var low := func(r: Rig) -> float:
		var y := r.skel.transform * r.skel.get_bone_global_pose(Rig.B.HIPS).origin
		var least := y.y - 0.1
		for b in [Rig.B.SHIN_L, Rig.B.SHIN_R]: least = minf(least, (r.skel.transform * r.skel.get_bone_global_pose(b) * Vector3(0, -0.36, 0)).y)
		return minf(least, (r.skel.transform * r.skel.get_bone_global_pose(Rig.B.HEAD)).origin.y - 0.1)
	var cases := [["KO", 0, SimPlayer.St.DEAD, 0.0], ["KO", 1, SimPlayer.St.DEAD, 0.0], ["KO", 2, SimPlayer.St.DEAD, 0.0], ["slip", 0, SimPlayer.St.SLIP, 0.0], ["stun", 0, SimPlayer.St.STUN, 0.0], ["sprint", 0, 0, 8.4], ["sneak", 1, 0, 1.5], ["walk", 1, 0, 4.8], ["walk", 2, 0, 4.8], ["walk", 3, 0, 4.8]]
	for k in Rig.PARTY.size(): cases.append(["party", k, 0, 0.0])
	for k in Rig.SORROW.size(): cases.append(["sorrow", k, 0, 0.0])
	for k: int in Rig.IDLES: cases.append(["idle", k, 0, 0.0])
	for g in 2:
		for what: Array in cases:
			var r := Rig.new()
			add_child(r)
			r.set_character(Avatar.with(0, Avatar.GENDER, g))
			r.stage = what[1] + 6 if what[0] == "party" else -what[1] - 6 if what[0] == "sorrow" else 0
			r.speed = what[3]; r._idle_at = 1e9
			r.state = what[2]
			if what[0] == "idle": r._idle = what[1]
			var least := 9.0
			var used := false
			var jump := 0.0
			var last: Array[Quaternion] = []
			for i in 620:
				if what[0] in ["walk", "sneak"]: r._gait = what[1]
				if what[0] == "KO": r._style = what[1]
				if what[0] == "idle":
					if i / 60.0 > r._idle_time(): break
					r._idle_t = i / 60.0
				r.animate(1.0 / 60)
				used = used or r.clip != ""
				if i > 10: least = minf(least, low.call(r))
				for b in Clip.BONES.size():
					var q := r.skel.get_bone_pose_rotation(Clip.BONES[b])
					if i > 20: jump = maxf(jump, q.angle_to(last[b])); last[b] = q
					elif last.size() <= b: last.append(q)
					else: last[b] = q
			ok(used, "%s %d uses a clip" % [what[0], what[1]])
			ok(least > -0.14 and least < 0.3, "%s %d, body %d: lowest point at %.2f m" % [what[0], what[1], g, least])
			ok(jump < 0.75, "%s %d, body %d: turns %.2f at most from picture to picture" % [what[0], what[1], g, jump])
			if what[0] == "KO": ok((r.skel.transform * r.skel.get_bone_global_pose(Rig.B.HEAD)).origin.y < 0.6, "lies on the floor after a KO")
			if what[0] == "sprint":
				r.state = SimPlayer.St.ATTACK
				r.attack(1, 0)
				for i in 6: r.animate(1.0 / 60)
				ok(r.clip == "" and r._clip_k == 0.0, "a punch out of a sprint is not held back")
				r.state = SimPlayer.St.NORMAL; r.speed = 0.0
				for i in 60: r.animate(1.0 / 60)
				r.hurt()
				for i in 8: r.animate(1.0 / 60)
				ok(r.clip in ["Face_Punch_Reaction", "Slap_Reaction"], "staggers from a hit")
				for i in 60: r.animate(1.0 / 60)
				ok(r.clip == "" and r.skel.position.length() < 0.1, "and stands again")
			r.free()

func _face() -> void:
	var r := Rig.new()
	r.set_character(Avatar.random())
	add_child(r)
	r.animate(0.03)
	ok(r.muck == null, "clean face")
	r.poop = true
	for st in SimPlayer.St.values():
		r.state = st
		for i in 20: r.animate(0.03)
		ok(r.muck.visible and r.muck.position.is_finite(), "poop on the face in state %d" % st)
	r.poop = false
	for i in 20: r.animate(0.03)
	ok(not r.muck.visible, "poop falls off")
	r.free()

## Everyone on the results screen has a name, whoever won.
func _results() -> void:
	for n in [2, 6, 20]:
		for ffa in [false, true]:
			for winner in [-1, 0, 1]:
				var info := []
				for i in n: info.append({"name": "P%d" % i, "chr": i, "team": i if ffa else i % 2})
				var st := Stage.new()
				add_child(st)
				st.results({"winner": winner, "info": info, "ffa": ffa, "me": 0})
				st._process(0.03)
				var names := {}
				for g in st.tags: names[g[0].text] = true
				ok(names.size() == n and st.tags.size() == n, "%d names on the results screen, winner %d" % [n, winner])
				st.free()

func _run_button(g: GameView) -> void:
	var p := g.pad
	p.touch = true
	p._refresh()
	var b: Array = p._buttons.filter(func(x): return x[0] == "RUN")[0]
	for o in p._buttons: ok(o == b or o[2].distance_to(b[2]) > o[3] + b[3], "RUN does not touch " + o[0])
	ok(b[2].x - b[3] > p.size.x * 0.5, "RUN stays off the joystick half")
	var tap := func() -> void:
		for down in [true, false]:
			var e := InputEventScreenTouch.new()
			e.index = 3; e.position = b[2]; e.pressed = down
			p._input(e)
	tap.call()
	ok(p.running and p.wants_run() and p.take_press() == 0, "RUN switches running on")
	tap.call()
	ok(not p.running, "and off")
	tap.call()
	p._stick = 0; p._origin = Vector2(200, 400); p._finger = p._origin + Vector2(400, 0)
	for i in 20: p._keep_running(0.05)
	ok(p.running, "it stays on while you move")
	g.pred.me.tired = true
	p._keep_running(0.05)
	ok(not p.running, "it ends when the energy is gone")
	tap.call()
	ok(not p.running, "the tired cannot start")
	g.pred.me.tired = false
	tap.call()
	p._stick = -1
	for i in 20: p._keep_running(0.05)
	ok(not p.running, "it ends when you stand still")

## Moved, resized and faint controls: they answer where they are shown, on every screen, and survive a restart.
func _own_places(p: TouchPad) -> void:
	Settings.frozen = true
	Settings.data.pad = {}
	p._refresh()
	var w := p.size.x
	var h := p.size.y
	var tap := func(at: Vector2) -> int:
		for down in [true, false]:
			var e := InputEventScreenTouch.new()
			e.index = 0; e.position = at; e.pressed = down
			p._input(e)
		return p.take_press()
	var was: Vector2 = p.spot("kick")[0]
	p.put("kick", Vector2(w * 0.2, h * 0.5))
	p._refresh()
	ok((p.spot("kick")[0] as Vector2).is_equal_approx(Vector2(w * 0.2, h * 0.5)), "a button stays where it was put")
	ok(tap.call(Vector2(w * 0.2, h * 0.5)) == 2 and p._stick < 0, "KICK answers on the left half, without the joystick")
	ok(tap.call(was) != 2, "and no longer at its old place")
	Settings.data.pad.kick[2] = 1.6
	p._refresh()
	var s: Array = p.spot("kick")
	ok(is_equal_approx(s[1], TouchPad.PLACES.kick[2] * 1.6 * p.unit()) and tap.call(s[0] + Vector2(s[1] * 0.95, 0)) == 2, "a large button answers at its edge")
	for far in [Vector2(-500, -500), Vector2(w * 2, h * 2), Vector2(-90, h * 3)]:
		for k in TouchPad.PLACES:
			p.put(k, far)
			var q: Array = p.spot(k)
			ok(q[0].x >= q[1] - 0.1 and q[0].x + q[1] <= (w * 0.5 if k == "stick" else w) + 0.1 and q[0].y + q[1] <= h + 0.1 and q[0].y - q[1] >= h * TouchPad.TOP - 0.1, "%s cannot leave the screen" % k)
	# Two at nearly the same place: the nearer one.
	Settings.data.pad = {}
	var mid := Vector2(w * 0.7, h * 0.5)
	p.put("kick", mid); p.put("grab", mid + Vector2(40, 0) * p.unit())
	p._refresh()
	ok(tap.call(mid - Vector2(10, 0)) == 2 and tap.call(mid + Vector2(50, 0) * p.unit()) == 4, "of two buttons on each other the nearer one answers")
	# A joystick twice as large needs twice the way.
	Settings.data.pad = {"stick": [170.0, -160.0, 1.5, 0.5]}
	p._stick = 0; p._origin = Vector2(200, 300); p._finger = p._origin + Vector2(TouchPad.REACH * 1.5 * p.unit(), 0)
	ok(is_equal_approx(p.move_vector().x, 1.0), "the large joystick at its rim is full speed")
	p._finger = p._origin + Vector2(TouchPad.REACH * p.unit(), 0)
	ok(p.move_vector().x < 0.9, "and not before")
	p._stick = -1
	var good := {"kick": [-100.0, -200.0, 1.2, 0.4]}
	ok(Settings.clean_pad(good) == good, "saved places are read again")
	ok(Settings.clean_pad({"kick": [1, 2], "grab": "x", "nobody": [1, 2, 1, 1], "jump": [NAN, 0, 1, 1], 5: 6}).is_empty(), "nonsense is left out")
	ok(Settings.clean_pad({"run": [-100, -100, 99, -4]}).run == [-100.0, -100.0, TouchPad.LARGEST, TouchPad.FAINTEST], "sizes and opacity stay within limits")
	Settings.data.pad = {}
	p._refresh()

## The place where the player arranges them, on every shape of window.
func _editor(app: App, shape: Vector2i) -> void:
	Settings.data.pad = {}
	app.settings()
	app.controls()
	var e: PadEditor = app.root.get_node("controls")
	for k in 3: await get_tree().process_frame
	var all := get_viewport().get_visible_rect()
	ok(all.encloses(e._panel.get_global_rect()), "%s: the panel of the editor fits" % shape)
	ok(e.pad.size == all.size and e.clashes().is_empty(), "%s: nothing overlaps at first: %s" % [shape, e.clashes()])
	for k in TouchPad.PLACES:
		ok(e.at(e.pad.spot(k)[0]) == k, "%s can be picked" % k)
		ok(not e._panel.get_global_rect().has_point(e.pad.spot(k)[0]), "%s: %s is not under the panel" % [shape, k])
	var mouse := func(at: Vector2, down: bool) -> void:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT; m.pressed = down; m.position = at
		e._gui_input(m)
	var from: Vector2 = e.pad.spot("jump")[0]
	var to := Vector2(all.size.x * 0.55, all.size.y * 0.45)
	mouse.call(from + Vector2(5, 5), true)
	var mv := InputEventMouseMotion.new()
	mv.position = to + Vector2(5, 5)
	e._gui_input(mv)
	mouse.call(mv.position, false)
	ok(e.picked == "jump" and (e.pad.spot("jump")[0] as Vector2).distance_to(to) < 0.5, "%s: JUMP is dragged" % shape)
	e._sliders.size[0].value = 1.3
	e._sliders.opacity[0].value = 0.5
	ok(Settings.data.pad.keys() == ["jump"] and is_equal_approx(Settings.data.pad.jump[2], 1.3) and is_equal_approx(Settings.data.pad.jump[3], 0.5), "only JUMP changes: %s" % Settings.data.pad)
	e.reset()
	ok(Settings.data.pad.is_empty(), "reset")
	e.reset()
	ok(Settings.data.pad.has("jump"), "undo")
	e.reset()
	e.pick("")
	for v in [1.25, 0.6, 1.0]:
		e._sliders.size[0].value = v
		ok(TouchPad.PLACES.keys().all(func(k): return is_equal_approx(TouchPad.chosen(k)[2], v)), "all to %.2f" % v)
		if v <= 1.0: ok(e.clashes().is_empty(), "%s: no overlap at %.2f: %s" % [shape, v, e.clashes()])
	for k in TouchPad.PLACES: ok(absf(TouchPad.chosen(k)[0] - TouchPad.PLACES[k][0]) < 0.1, "and back again")
	app.back()
	await get_tree().process_frame
	ok(app.screen == "settings" and not app.root.has_node("controls") and app.root.get_child(0).visible, "back leads to the settings")
	Settings.data.pad = {}

func _stick(p: TouchPad) -> void:
	var w := p.size.x
	var h := p.size.y
	var u := minf(h / 720.0, w / 1000.0)
	var finger := func(at: Vector2, down: bool, id := 0) -> void:
		var e := InputEventScreenTouch.new()
		e.index = id; e.position = at; e.pressed = down
		p._input(e)
	var drag := func(at: Vector2, id := 0) -> void:
		var e := InputEventScreenDrag.new()
		e.index = id; e.position = at
		p._input(e)
	ok(w > 100.0, "the pad fills the screen")
	finger.call(Vector2(w * 0.51, h * 0.5), true)
	ok(p._stick < 0, "no joystick on the right half")
	for x in [0.02, 0.25, 0.49]:
		var at := Vector2(w * x, h * 0.6)
		finger.call(at, true)
		ok(p._stick == 0 and p._origin == at and p.move_vector() == Vector2.ZERO, "joystick under the finger at %.2f" % x)
		drag.call(at + Vector2(0, -8) * u)
		ok(p.move_vector() == Vector2.ZERO, "a tiny move does nothing")
		drag.call(at + Vector2(0, -20) * u)
		ok(p.move_vector().y < -0.45 and p.move_vector().y > -0.7, "a small push walks")
		drag.call(at + Vector2(0, -74) * u)
		ok(p.move_vector().is_equal_approx(Vector2(0, -1)), "a full push runs")
		drag.call(at + Vector2(w * 0.4, 0))
		ok(p.move_vector().is_equal_approx(Vector2(1, 0)) and p._origin.x <= w * 0.5, "it follows a far finger, but stays on the left half")
		finger.call(Vector2(w * 0.8, h * 0.3), true, 1)
		finger.call(Vector2(w * 0.8, h * 0.3), false, 1)
		ok(p._stick == 0, "another finger does not let go of it")
		finger.call(at, false)
		ok(p._stick < 0 and p.move_vector() == Vector2.ZERO, "letting go stops")
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT; m.pressed = true; m.position = Vector2(w * 0.2, h * 0.6); m.device = InputEvent.DEVICE_ID_EMULATION
	p._unhandled_input(m)
	ok(p._stick < 0, "made-up mouse events are ignored")
	m.device = 0
	p._unhandled_input(m)
	ok(p._stick == TouchPad.MOUSE, "the mouse leads the joystick")
	p.hide()
	m.pressed = false
	p._input(m)
	p.show()
	ok(p._stick < 0, "letting go counts while a menu covers the game")
	# Zooming: two fingers, the two buttons, the wheel. Never while steering, never out of bounds.
	Settings.frozen = true
	Settings.data.zoom = 1.0
	var a := Vector2(w * 0.55, h * 0.25)
	var b := Vector2(w * 0.75, h * 0.25)
	finger.call(a, true, 0); finger.call(b, true, 1)
	ok(p._stick < 0 and p._apart > 0.0, "two free fingers start zooming")
	drag.call(b + Vector2(w * 0.05, 0), 1)
	ok(is_equal_approx(Settings.data.zoom, 0.8), "fingers a quarter farther apart: zoom %.3f" % Settings.data.zoom)
	drag.call(a + Vector2(w * 0.1, 0), 0)
	ok(Settings.data.zoom > 1.0, "fingers together: farther away")
	finger.call(b, false, 1); finger.call(a, false, 0)
	ok(p._apart == 0.0 and p._free.is_empty(), "zooming ends")
	Settings.data.zoom = 1.0
	a = Vector2(w * 0.4, h * 0.5)
	finger.call(a, true, 0); drag.call(a + Vector2(-70, 0) * u, 0); finger.call(b, true, 1); drag.call(b + Vector2(90, 0), 1)
	ok(Settings.data.zoom == 1.0 and p._stick == 0, "a second finger does not zoom while running")
	finger.call(a, false, 0); finger.call(b, false, 1)
	p._refresh()
	# Every button answers in its middle and at its edge, has a picture, lies on the right half and keeps clear of the others.
	ok(p._buttons.size() >= 3, "%d buttons" % p._buttons.size())
	for i in p._buttons.size():
		var q: Array = p._buttons[i]
		for way in [Vector2.ZERO, Vector2(0.95, 0), Vector2(0, -0.95), Vector2(-0.95, 0)]:
			p.take_press()
			finger.call(q[2] + way * q[3], true, 0); finger.call(q[2] + way * q[3], false, 0)
			if q[0] == "RUN": ok(p.running, "button RUN answers"); p.running = false
			else: ok(p.take_press() == q[1], "button %s answers" % q[0])
		ok(Icons.SHAPES.has(q[5]) and q[2].x - q[3] > w * 0.5 and q[2].x + q[3] < w and q[2].y + q[3] < h, "button %s has its place" % q[0])
		for k in i: ok(q[2].distance_to(p._buttons[k][2]) > q[3] + p._buttons[k][3], "%s and %s do not touch" % [q[0], p._buttons[k][0]])
	for n in ["punch", "kick", "grab", "dodge", "jump", "run", "throw", "drop", "smash", "use", "fire", "heal"]: ok(not Icons.tex(n).get_image().is_invisible(), "picture " + n)
	for z in p._zooms:
		Settings.data.zoom = 1.0
		finger.call(z[2], true, 0); finger.call(z[2], false, 0)
		ok(Settings.data.zoom > 1.0 if z[0] == "minus" else Settings.data.zoom < 1.0, "button " + z[0])
	m.pressed = true
	for k in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		m.button_index = k
		for i in 40: p._unhandled_input(m)
		ok(Settings.data.zoom == (GameView.ZOOM_MIN if k == MOUSE_BUTTON_WHEEL_UP else GameView.ZOOM_MAX), "the wheel stops at the limit, %.2f" % Settings.data.zoom)
	Settings.data.zoom = 1.0

## Between START and the countdown: nothing gets lost, nobody starts before the others, the picture goes away again.
func _loading(sim: MatchSim, d: Dictionary) -> void:
	var g := GameView.new()
	add_child(g)
	g.begin(d)
	g._on_snapshot(sim.shared_snapshot(), sim.own_snapshot(0))
	g._on_events([[Ev_.SPAWN, 777, 3, Vector3(30, 0, 25)]])
	ok(g.snaps.is_empty() and not g.pickups.has(777), "nothing is shown before everything is loaded")
	var steps := g.load_steps(d)
	ok(steps.size() > 50, "loading comes in %d pieces" % steps.size())
	for s in steps: s.call()
	var draws := g.draw_steps()
	ok(draws.size() > 8, "%d pictures to warm up" % draws.size())
	for s in draws: s.call()
	ok(g.view.visible and not g.rigs[0].visible, "the arena is back after it")
	g.go()
	ok(g.snaps.size() == 1 and g.pickups.has(777), "what happened meanwhile is there")
	g.queue_free()
	var server := RoomServer.new()
	var room := RoomServer.Room.new()
	room.sim = MatchSim.new({"arena": 0, "seed": 1}, [{"name": "A", "chr": 1, "team": 0, "peer": 7}, {"name": "B", "chr": 2, "team": 1, "peer": 8}])
	for i in 2:
		var m := RoomServer.Member.new()
		m.peer = 7 + i; m.slot = i
		room.members.append(m)
	room.wait_until = server.now() + 20.0
	room.members[0].loaded = true
	var before := room.sim.tick
	server._tick(room)
	ok(room.sim.tick == before, "the match waits for the slower one")
	room.members[1].connected = false
	server._tick(room)
	ok(room.sim.tick == before + 1, "but not for somebody who is gone")
	room.members[1].connected = true
	room.wait_until = server.now() - 0.1
	server._tick(room)
	ok(room.sim.tick == before + 2, "and not for ever")
	server.free()
	var l := Loading.new()
	add_child(l)
	l.arena(2, "5 v 5")
	l.progress = 1.0
	for i in 80: l._process(0.05)
	ok(l.shown == 1.0 and l._title == "LAVA ISLAND", "the bar arrives at its end")
	l.leave()
	for i in 12: l._process(0.05)
	ok(l.is_queued_for_deletion(), "the picture goes away")

## Starts and stops at once, as in Llama Town.
func _walk(a: Arena) -> void:
	var q := SimPlayer.new()
	for x in range(2, 58):
		q.pos = Vector3(x + 0.5, 0, 30.5)
		q.pos.y = a.floor_at(q.pos.x, q.pos.z, 1.0, 0.0)
		if a.surface_at(q.pos) == 0 and not a.blocked(q.pos.x + 1.0, q.pos.z, q.pos.y, 1.5): break
	q.on_floor = true
	q.step(Vector2(0.5, 0), 0, a, 0.0)
	ok(is_equal_approx(q.vel.x, Defs.bal.walk_speed * 0.5), "half a push is half the speed, at once (%.2f)" % q.vel.x)
	q.step(Vector2.ZERO, 0, a, 0.0)
	ok(is_zero_approx(q.vel.x), "stops at once (%.2f)" % q.vel.x)
