class_name ArenaView
extends Node3D
## Shows the arena models of res://arenas and moves the hazards by match time.
var a: Arena
var _haz: Array[Node3D] = []
var _warn: Array[MeshInstance3D] = []
var _mov: Array[Node3D] = []
var _bars: Array[Node3D] = []
var _mat: ShaderMaterial
var _fade: ShaderMaterial
var _moving: ShaderMaterial        # the same without what lies on the floor
var _moving_fade: ShaderMaterial
var _last_cycle := {}
var _lava: ShaderMaterial
var _embers: ShaderMaterial
var _rocks: Array[MeshInstance3D] = []
var _motion: Image
var _extra: Array[Node3D] = []      # what moves but hurts nobody: cogs, flames, the bounce pads
var _sand: ShaderMaterial
var _glowing: Array[ShaderMaterial] = []      # everything of lava that has to know the time
var _smoke := Plumes.new()
var _drops: MultiMeshInstance3D
var without_smoke := false      # for measuring, see tests/shots.gd
var _floes: Array[MeshInstance3D] = []     # loose ice in the hole
const WATER := -0.42       # how high it stands in the hole
var _steam := {}        # number of the hazard -> Plumes
const TONE := [0.95, 0.82, 0.72, 0.68, 0.82]
## What has gathered on the floor (colour, and how much), what it is made of, and the colour of worn places.
const COVER := [Color(0.20, 0.20, 0.22, 0.23), Color(0.93, 0.80, 0.58, 0.22), Color(0.27, 0.22, 0.25, 0.27), Color(0.95, 0.98, 1.0, 0.46), Color(0.33, 0.47, 0.17, 0.44)]
const COVER_SURFACE := [Surface.CONCRETE, Surface.SAND, Surface.SAND, Surface.SNOW, Surface.MOSS]
const WORN := [Color(0.40, 0.30, 0.24), Color(0.46, 0.38, 0.32), Color(0.38, 0.28, 0.27), Color(0.62, 0.74, 0.84), Color(0.42, 0.42, 0.26)]
enum Surface { SMOOTH, STEEL, TREAD, PAINTED, CONCRETE, CERAMIC, BOARDS, FABRIC, GRASS, SNOW, GLACIER, SANDSTONE, ROCK, MOSS, WOOD, SAND }
const BELTS := [Vector3(11, 0.42, 30), Vector3(49, 0.42, 30), Vector3(30, 0.42, 49), Vector3(30, 0.42, 10)]
const GAP := 0.6           # between the bars of a belt
const PADS := [Vector3(17, 0.45, 40), Vector3(42, 0.45, 42)]
const TORCHES := [Vector3(28, 2.72, 51), Vector3(41, 2.72, 53), Vector3(9.5, 2.72, 34), Vector3(56.2, 2.72, 24.6), Vector3(31, 2.72, 9)]
const LOOP := 4.0          # seconds after which everything that flies around the lava arena starts again
signal hazard_fired(h: Hazard, pos: Vector3)

func setup(arena: Arena) -> void:
	a = arena
	_mat = ShaderMaterial.new()
	_mat.shader = _shader("arena")
	_mat.set_shader_parameter("tone", TONE[a.index])
	if a.index == 2: _mat.set_shader_parameter("molten", true)
	_mat.set_shader_parameter("surfaces", surfaces())
	_mat.set_shader_parameter("clouds", load("res://arenas/lava_cells.png"))
	_mat.set_shader_parameter("shade", load("res://arenas/a%d_shade.png" % a.index))
	_mat.set_shader_parameter("worn", WORN[a.index])
	_mat.set_shader_parameter("wear", 0.3 if a.index == 1 else 0.5)
	_moving = _mat.duplicate()
	if a.lake.z > 0.0: _mat.set_shader_parameter("hole", a.lake)      # only the floor has it: the walls of the hole stand inside
	_mat.set_shader_parameter("cover", COVER[a.index])
	_mat.set_shader_parameter("cover_surface", COVER_SURFACE[a.index])
	_fade = _mat.duplicate()
	_fade.set_shader_parameter("can_fade", true)
	_moving_fade = _moving.duplicate()
	_moving_fade.set_shader_parameter("can_fade", true)
	for q in 4:
		_mesh("floor_%d" % q, _mat)
		# Whatever stands up could hide someone, so it becomes see-through in front of the player.
		_mesh("solid_%d" % q, _fade)
	if a.index == 2: _volcano()
	else:
		_surroundings()
		_slats()
	match a.index:
		0:
			for k in 4: _bars.append(_part("bars_%d" % k, BELTS[k]))
		1:
			for at in PADS: _extra.append(_part("pad", at))
		4:
			for at in TORCHES:
				_extra.append(_part("flame", at))
				_smoke.smoke(at + Vector3.UP * 0.75, 9, 0.75, 3.0, 2.6, Color(0.38, 0.36, 0.39, 0.85), 0.06, 0.35, 0.4)
			_quicksand()
			# The lookout of the file floats in the air.
			var stone := Color(0.55, 0.5, 0.4)
			var f := Forge.new()
			f.cyl(Vector3(51, 0.1, 15), Vector3(4.2, 5.8, 4.2), stone).cyl(Vector3(51, 2.7, 15), Vector3(5.6, 0.5, 5.6), stone.darkened(0.15)).cyl(Vector3(51, 0.1, 15), Vector3(5.0, 0.4, 5.0), stone.darkened(0.15))
			_add(f, Surface.SANDSTONE)
	for m in a.movers:
		if m.spin != 0.0: _mov.append(null); continue       # drawn with its bars
		var mi := _mesh("part_tile" if m.sinks else "part_raft", _moving)
		_mov.append(mi)
		if m.sinks:
			var glow := Builder.lava(Vector3(m.x + m.w / 2, 0.06, m.z + m.d / 2), Vector2(m.w, m.d))
			glow.material_override = _lava
			add_child(glow)
	if a.index == 3: _mist(); _lake()
	for h in a.hazards: _hazard(h)
	if _smoke._list.is_empty(): _smoke.free(); _smoke = null
	else: add_child(_smoke.build())

static func surfaces() -> Texture2DArray:
	return Pictures.layers("res://arenas/surfaces.webp", 4, Settings.data.quality == 0)

static func picture(arena_: int, kind: String) -> Texture2D:
	return Pictures.take("res://arenas/a%d_%s.webp" % [arena_, kind], Settings.data.quality == 0)

## Each comes in two kinds: with the light and shadow of Godot, and for Low graphics with a light of its own.
static func _shader(name_: String) -> Shader:
	return load("res://scripts/view/%s%s.gdshader" % [name_, "_low" if Settings.data.quality == 0 else ""])

class Builder:
	## The lava that shows when a floor tile has sunk.
	static func lava(at: Vector3, size: Vector2) -> MeshInstance3D:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		var x := size.x / 2
		var z := size.y / 2
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-x, 0, -z), Vector3(x, 0, -z), Vector3(x, 0, z), Vector3(-x, 0, z)])
		arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
		var c := Color(1.0, 0.36, 0.06, 2.0 / 8.0)
		arr[Mesh.ARRAY_COLOR] = PackedColorArray([c, c, c, c])
		arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.position = at
		return mi

func _mesh(name_: String, m: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = load("res://arenas/a%d_%s.res" % [a.index, name_])
	mi.material_override = m
	parent.add_child(mi)
	return mi

func _part(name_: String, at: Vector3) -> MeshInstance3D:
	var mi := _mesh("part_" + name_, _moving)
	mi.position = at
	return mi

## Something put together here, made of one of the surfaces.
func _add(f: Forge, surface: int, look: Material = _fade) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = f.build(false, surface)
	mi.material_override = look
	add_child(mi)

## Slats across the ramps, so that one sees from above that they go up. The rope bridge has planks of its own.
func _slats() -> void:
	var f := Forge.new()
	var done := {}
	for i in a.decks:
		for o: Arena.Solid in a.decks[i]:
			if o.grad == 0.0 or done.has(o) or (a.index == 4 and o.hw == 2.4): continue
			done[o] = true
			var n := floori(o.hl * 2.0 / 0.95)
			var along := Vector3(o.up.x, o.grad, o.up.y).normalized()
			var side := Vector3(-o.up.y, 0, o.up.x)
			for k in n:
				var s := (k + 0.5) / n * o.hl * 2.0 - o.hl
				f.origin = Transform3D(Basis(side, side.cross(along), along * -1.0), Vector3(o.c.x + o.up.x * s, o.h + s * o.grad + 0.02, o.c.y + o.up.y * s))
				f.box(Vector3.ZERO, Vector3(o.hw * 2.0 - 0.7, 0.05, 0.2), [Color(0.96, 0.72, 0.16), Color(1.0, 0.90, 0.72), Color.WHITE, Color(0.42, 0.72, 0.88), Color(0.44, 0.40, 0.31)][a.index])
	_add(f, [Surface.PAINTED, Surface.PAINTED, Surface.PAINTED, Surface.GLACIER, Surface.SANDSTONE][a.index])

## The pool of wet sand, drawn over the flat oval of the file, and what lies on its shore or went down in it.
func _quicksand() -> void:
	_sand = ShaderMaterial.new()
	_sand.shader = _shader("quicksand")
	_sand.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	_sand.set_shader_parameter("surfaces", surfaces())
	_sand.set_shader_parameter("pit", a.pit)
	var pool := MeshInstance3D.new()
	pool.mesh = PlaneMesh.new()
	pool.mesh.size = Vector2(a.pit.z, a.pit.w) * 3.9
	pool.position = Vector3(a.pit.x, 0.075, a.pit.y)
	pool.material_override = _sand
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pool)
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	var stones := Forge.new()
	var green := Forge.new()
	var wood := Forge.new()
	var mid := Vector3(a.pit.x, 0.07, a.pit.y)
	for k in 9:
		# Stones in small heaps, one large and some small, half buried.
		var way := k * TAU / 9 + dice.randf_range(-0.3, 0.3)
		var heap := mid + Vector3(cos(way) * a.pit.z, 0, sin(way) * a.pit.w) * dice.randf_range(1.16, 1.34)
		for m in 1 + dice.randi() % 4:
			var big := dice.randf_range(0.6, 0.95) if m == 0 else dice.randf_range(0.2, 0.4)
			var grey := Color(0.50, 0.46, 0.38).lerp(Color(0.36, 0.35, 0.31), dice.randf())
			var at := heap + Vector3(dice.randf_range(-0.8, 0.8), 0.0, dice.randf_range(-0.8, 0.8)) * minf(m, 1)
			# Three flat lumps grown together look like a worn stone, one alone like a ball.
			for lump in 3:
				var off := Vector3(dice.randf_range(-0.28, 0.28), 0, dice.randf_range(-0.28, 0.28)) * big
				stones.ball(at + off, Vector3(big * dice.randf_range(0.7, 1.0), big * dice.randf_range(0.36, 0.52), big * dice.randf_range(0.5, 0.75)), grey, Vector3(dice.randf_range(-10, 10), dice.randf() * 360.0, dice.randf_range(-14, 14)))
		if k % 2: continue
		for m in 9:
			# Reeds lean away from each other.
			var lean := dice.randf() * TAU
			var tall := dice.randf_range(0.35, 0.80)
			green.cone(heap + Vector3(cos(lean), 0, sin(lean)) * dice.randf_range(0.42, 0.7) + Vector3.UP * tall * 0.45, Vector3(0.06, tall, 0.06), Color(0.36, 0.50, 0.17).lerp(Color(0.62, 0.62, 0.28), dice.randf()), Vector3(sin(lean) * 20.0, 0, -cos(lean) * 20.0))
	# A plank and a branch that did not make it.
	wood.box(mid + Vector3(-2.5, 0.06, -1.5), Vector3(0.34, 0.07, 1.5), Color(0.42, 0.29, 0.17), Vector3(13, 35, 6))
	wood.cyl(mid + Vector3(2.1, 0.10, 1.9), Vector3(0.13, 1.3, 0.13), Color(0.36, 0.26, 0.17), Vector3(68, -40, 0))
	wood.cyl(mid + Vector3(1.85, 0.24, 1.72), Vector3(0.07, 0.55, 0.07), Color(0.36, 0.26, 0.17), Vector3(20, -40, 30))
	_add(stones, Surface.CONCRETE, _moving)
	_add(green, Surface.SMOOTH, _moving)
	_add(wood, Surface.WOOD, _moving)

## Everything outside: the land or water the arena stands in, and the large things of the file.
func _surroundings() -> void:
	var look := ShaderMaterial.new()
	look.shader = _shader("sea")
	look.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	look.set_shader_parameter("surfaces", surfaces())
	look.set_shader_parameter("kind", [0, 1, 0, 2, 3][a.index])
	look.set_shader_parameter("deep", [Color(0.17, 0.20, 0.24), Color(0.30, 0.50, 0.33), Color.BLACK, Color(0.07, 0.22, 0.40), Color(0.06, 0.50, 0.52)][a.index])
	look.set_shader_parameter("light", [Color(0.34, 0.38, 0.43), Color(0.44, 0.64, 0.38), Color.BLACK, Color(0.35, 0.62, 0.80), Color(0.62, 0.92, 0.86)][a.index])
	look.set_shader_parameter("horizon", a.sky if a.index != 1 else Color(0.42, 0.66, 0.52))
	var sea := Builder.lava(Vector3(30, [-2.75, -3.1, 0.0, -3.3, -2.42][a.index], 30), Vector2(190, 190))
	sea.material_override = look
	add_child(sea)
	var scenery: Node3D = load("res://arenas/a%d_scenery.scn" % a.index).instantiate()
	add_child(scenery)
	var looks := {}
	for mi: MeshInstance3D in scenery.get_children():
		var kind: String = mi.get_meta("kind")
		var plain := "res://arenas/a%d_prop_%s.res" % [a.index, kind]
		if ResourceLoader.exists(plain):
			mi.mesh = load(plain)
			mi.material_override = _fade
		else:
			mi.mesh = load("res://arenas/a%d_%s.res" % [a.index, kind])
			if not looks.has(kind):
				looks[kind] = ShaderMaterial.new()
				looks[kind].shader = _shader("prop")
				looks[kind].set_shader_parameter("picture", picture(a.index, kind))
			mi.material_override = looks[kind]
		if kind == "boiler":
			var box := mi.transform * mi.mesh.get_aabb()
			_smoke.smoke(Vector3(box.get_center().x, box.end.y - 0.2, box.get_center().z), 12, 1.5, 6.5, 4.5, Color(0.46, 0.47, 0.52, 0.8), 0.3, 1.2)
		if kind == "gear":
			mi.set_meta("rest", mi.transform)
			_extra.append(mi)

## The surroundings of Crazy_Llama_Lava_Island_Animated.blend: a sea of lava, falls, cliffs, geysers, and what they throw up.
func _volcano() -> void:
	_lava = ShaderMaterial.new()
	_glowing.append(_lava)
	_lava.shader = preload("res://scripts/view/lava.gdshader")
	_lava.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	var pool: ShaderMaterial = _lava.duplicate()
	pool.set_shader_parameter("bubbles", true)
	for k in 2: _mesh("trench_%d" % k, pool)
	var fall: ShaderMaterial = _lava.duplicate()
	fall.set_shader_parameter("falling", true)
	_glowing.append_array([pool, fall])
	for k in 4: _mesh("fall_%d" % k, fall)
	var sea := Builder.lava(Vector3(30, -2.35, 30), Vector2(170, 170))
	sea.material_override = _lava.duplicate()
	sea.material_override.set_shader_parameter("heat", 0.0)
	_glowing.append(sea.material_override)
	add_child(sea)
	var scenery: Node3D = load("res://arenas/a2_scenery.scn").instantiate()
	add_child(scenery)
	var looks := {}
	for mi: MeshInstance3D in scenery.get_children():
		var kind: String = mi.get_meta("kind")
		mi.mesh = load("res://arenas/a2_%s.res" % kind)
		if not looks.has(kind):
			looks[kind] = ShaderMaterial.new()
			looks[kind].shader = _shader("volcano")
			looks[kind].set_shader_parameter("picture", picture(2, kind))
		mi.material_override = looks[kind]
		if kind == "geyser": _smoke.smoke((mi.transform * mi.mesh.get_aabb()).get_center() + Vector3.UP * 2.0, 22, 4.2, 11.0, 6.0, Color(0.34, 0.29, 0.35, 1.0), 0.4, 2.0, 1.0)
	_heat()
	_motion = load("res://arenas/a2_motion.res")
	var kinds: PackedInt32Array = scenery.get_meta("kinds")
	var bits := MultiMesh.new()
	bits.transform_format = MultiMesh.TRANSFORM_3D
	bits.use_colors = true
	bits.use_custom_data = true
	var ball := SphereMesh.new()
	ball.radius = 0.5; ball.height = 1.0; ball.radial_segments = 7; ball.rings = 3
	bits.mesh = ball
	bits.instance_count = kinds.size() - kinds.count(0) - kinds.count(3)
	var n := 0
	for i in kinds.size():
		if kinds[i] == 0:
			_rocks.append(_mesh("molten_rock", looks["molten_rock"]))
			continue
		if kinds[i] == 3: continue       # the smoke of the file: grey balls. Ours is in _heat.
		bits.set_instance_transform(n, Transform3D.IDENTITY)
		# Alpha: 1 is lit by the sun, 0 shines by itself.
		bits.set_instance_color(n, [Color(1.0, 0.55, 0.16, 0.0), Color(1.0, 0.80, 0.28, 0.0)][kinds[i] - 1])
		bits.set_instance_custom_data(n, Color(i, 0, 0, 0))
		n += 1
	_embers = ShaderMaterial.new()
	_embers.shader = preload("res://scripts/view/embers.gdshader")
	_embers.set_shader_parameter("motion", ImageTexture.create_from_image(_motion))
	var node := MultiMeshInstance3D.new()
	node.multimesh = bits
	node.material_override = _embers
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-20, -4, -20), Vector3(100, 20, 100))       # the shader moves them, so they are never left out
	add_child(node)

## Smoke over the lava, and the drops that fly when one of its bubbles bursts.
func _heat() -> void:
	var haze := Color(0.60, 0.50, 0.52, 0.52)
	for z in [14.0, 21.5, 25.0, 35.0, 38.5, 42.0, 46.5]: _smoke.smoke(Vector3(30, -0.2, z), 6, 1.9, 4.0, 4.2, haze, 3.2, 0.8, 0.5)
	# Dark clouds outside, between the cliffs and where the falls come down.
	for at in [Vector3(-4, -2, 13), Vector3(64, -2, 13), Vector3(-5, -2, 31), Vector3(65, -2, 31), Vector3(12, -2, 65), Vector3(34, -2, 66), Vector3(52, -2, 65), Vector3(20, -2, -5), Vector3(42, -2, -5), Vector3(-5, -2, 48), Vector3(65, -2, 48)]:
		_smoke.smoke(at, 9, 3.4, 6.5, 6.0, Color(0.36, 0.30, 0.35, 0.85), 1.6, 1.4, 0.8)
	var drops := MultiMesh.new()
	drops.transform_format = MultiMesh.TRANSFORM_3D
	drops.use_custom_data = true
	var ball := SphereMesh.new()
	ball.radius = 0.5; ball.height = 1.0; ball.radial_segments = 8; ball.rings = 4
	drops.mesh = ball
	var each := 9 if Settings.data.quality == 0 else 15
	drops.instance_count = 16 * each
	var dice := RandomNumberGenerator.new()
	dice.seed = 4
	for i in drops.instance_count:
		drops.set_instance_transform(i, Transform3D.IDENTITY)
		drops.set_instance_custom_data(i, Color(i / each, (i % each + dice.randf() * 0.8) / each, dice.randf(), 0.10 + 0.20 * pow(dice.randf(), 2.0)))
	var look := ShaderMaterial.new()
	look.shader = preload("res://scripts/view/drops.gdshader")
	_glowing.append(look)
	var node := MultiMeshInstance3D.new()
	node.multimesh = drops
	node.material_override = look
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-20, -4, -20), Vector3(100, 20, 100))
	add_child(node)
	_drops = node

## Cold mist that creeps over the ice.
func _mist() -> void:
	for at in [Vector3(14, 0.2, 40), Vector3(22, 0.2, 35), Vector3(39, 0.2, 25), Vector3(46, 0.2, 20), Vector3(20, 0.2, 50), Vector3(44, 0.2, 38), Vector3(26, 0.2, 18)]:
		_smoke.smoke(at, 5, 4.2, 0.6, 9.0, Color(0.93, 0.98, 1.0, 0.50), 4.0, 2.5)

## Where the edge of the hole is broken, as in hole.gdshaderinc.
static func hole_radius(way: float, r: float) -> float:
	return r + 3.4 * (0.022 * sin(way * 5.0 + 1.0) + 0.018 * sin(way * 9.0 + 2.0) + 0.012 * sin(way * 17.0) + 0.008 * sin(way * 31.0 + 0.5))

## The hole in the ice. The floor of the file leaves it out (arena.gdshaderinc), here are its walls, the water, and loose pieces of ice.
func _lake() -> void:
	var mid := Vector3(a.lake.x, 0, a.lake.y)
	# The wall: how thick the ice is. White where it broke, then clear, then dark below the water.
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray(); var uv := PackedVector2Array(); var idx := PackedInt32Array()
	const AROUND := 120
	var rows := [[0.064, 1.008, Color(0.97, 1.0, 1.0)], [0.02, 0.998, Color(0.90, 0.98, 1.0)], [-0.10, 0.994, Color(0.50, 0.82, 0.93)], [-0.34, 1.0, Color(0.28, 0.66, 0.82)], [-0.60, 0.985, Color(0.12, 0.44, 0.60)], [-1.9, 1.02, Color(0.02, 0.12, 0.22)]]
	for k in AROUND + 1:
		var way := k * TAU / AROUND
		var out := Vector3(cos(way), 0, sin(way))
		for j in rows.size():
			v.append(mid + out * hole_radius(way, a.lake.z) * (rows[j][1] + 0.012 * sin(way * 13.0 + j * 2.1) * int(j > 1)) + Vector3.UP * rows[j][0])
			n.append((-out + Vector3.UP * (1.2 if j < 2 else 0.25)).normalized())
			c.append(Color(rows[j][2], Surface.GLACIER * 4 / 255.0))
			uv.append(Vector2(way * a.lake.z / 4.0, rows[j][0] / 2.0))
			if k == AROUND or j == rows.size() - 1: continue
			var i := k * rows.size() + j
			idx.append_array([i, i + rows.size(), i + 1, i + 1, i + rows.size(), i + rows.size() + 1])
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_COLOR] = c; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = idx
	var wall := MeshInstance3D.new()
	wall.mesh = ArrayMesh.new()
	wall.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	wall.material_override = _moving
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wall)
	# Nothing shines up from below.
	var f := Forge.new()
	f.cyl(mid + Vector3.UP * -1.95, Vector3(a.lake.z * 2.3, 0.1, a.lake.z * 2.3), Color(0.01, 0.06, 0.12))
	_add(f, Surface.SMOOTH, _moving)
	var look := ShaderMaterial.new()
	look.shader = preload("res://scripts/view/lake.gdshader")
	look.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	look.set_shader_parameter("hole", a.lake)
	_glowing.append(look)
	var water := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = a.lake.z * 1.04; disc.bottom_radius = disc.top_radius
	disc.height = 0.001; disc.radial_segments = 80; disc.rings = 1; disc.cap_bottom = false
	water.mesh = disc
	water.position = mid + Vector3.UP * WATER
	water.material_override = look
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	var dice := RandomNumberGenerator.new()
	dice.seed = 8
	# Broken ice and heaps of snow on the edge. Low enough to walk over.
	var ice := Forge.new()
	var snow := Forge.new()
	for k in 66:
		var way := (k + dice.randf()) * TAU / 66
		var at := mid + Vector3(cos(way), 0, sin(way)) * (hole_radius(way, a.lake.z) + dice.randf_range(0.10, 0.55))
		var big := dice.randf_range(0.18, 0.5)
		if k % 3: snow.ball(at + Vector3.UP * 0.06, Vector3(big * 1.7, big * 0.42, big * 1.2), Color(0.95, 0.985, 1.0), Vector3(0, -rad_to_deg(way) + 90.0, 0))
		else: ice.box(at + Vector3.UP * 0.10, Vector3(big * 1.3, 0.11, big * 0.9), Color(0.62, 0.89, 0.97), Vector3(dice.randf_range(-16, 16), dice.randf() * 360.0, dice.randf_range(-16, 16)))
	_add(ice, Surface.GLACIER, _moving)
	_add(snow, Surface.SNOW, _moving)
	for k in 20:
		# Flat pieces with five or six corners.
		var piece := Forge.new()
		var size := dice.randf_range(0.28, 0.85)
		piece.cyl(Vector3.ZERO, Vector3(size, 0.10, size * 0.8), Color(0.80, 0.95, 1.0))
		piece.cyl(Vector3(size * 0.22, 0.01, size * 0.12), Vector3(size * 0.7, 0.10, size * 0.62), Color(0.93, 0.99, 1.0), Vector3(0, 40, 0))
		var mi := MeshInstance3D.new()
		mi.mesh = piece.build(false, Surface.SNOW if k % 2 else Surface.GLACIER)
		mi.material_override = _moving
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("way", Vector3(k * TAU / 20 + dice.randf() * 0.25, a.lake.z - dice.randf_range(0.6, 2.2), dice.randf() * TAU))
		add_child(mi)
		_floes.append(mi)
	# The water is warmer than the air: it steams.
	_smoke.smoke(mid + Vector3.UP * (WATER + 0.1), 14, 1.5, 1.9, 4.5, Color(0.90, 0.97, 1.0, 0.24), 5.4, 0.5)

func _fly(t: float) -> void:
	var k := fposmod(t / LOOP, 1.0)
	_embers.set_shader_parameter("moment", k)
	var steps := _motion.get_width()
	var col := int(k * steps)
	for i in _rocks.size():
		var p := _motion.get_pixel(col, i)
		var q := _motion.get_pixel((col + 1) % steps, i)
		if absf(p.r - q.r) + absf(p.b - q.b) < 1.0: p = p.lerp(q, k * steps - col)
		_rocks[i].visible = p.a > 0.02
		_rocks[i].transform = Transform3D(Basis.from_euler(Vector3(t * 2.1 + i, t * 1.3, 0)).scaled(Vector3.ONE * maxf(p.a, 0.01)), Vector3(p.r, p.g, p.b))

func _hazard(h: Hazard) -> void:
	var node := Node3D.new()
	add_child(node)
	if h.part != "": _mesh("part_" + h.part, _moving_fade, node)
	elif h.kind == Hazard.Kind.STEAM:
		var vent := Plumes.new()
		vent.smoke(Vector3(h.x, 0.5, h.z), 22, 1.15, 3.1, 0.95, Color(0.95, 0.97, 1.0, 0.95), 1.25, 0.55)
		_steam[a.hazards.find(h)] = vent
		add_child(vent.build())
	_haz.append(node)
	# The red warning on the floor: a disc or a rectangle, as large as the danger.
	var w := MeshInstance3D.new()
	var shape: PrimitiveMesh
	if h.kind in [Hazard.Kind.FALLING, Hazard.Kind.STEAM, Hazard.Kind.HAMMER, Hazard.Kind.PENDULUM]:
		shape = PlaneMesh.new()
		shape.size = Vector2(2, 2)
	else:
		shape = CylinderMesh.new()
		shape.height = 0.02
		shape.top_radius = 1.0
		shape.bottom_radius = 1.0
		shape.rings = 1
		shape.radial_segments = 24
	var wm := StandardMaterial3D.new()
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.albedo_color = Color(1, 0.1, 0.05, 0.0)
	shape.material = wm
	w.mesh = shape
	add_child(w)
	_warn.append(w)

func animate(t: float) -> void:
	if _embers: _fly(t)
	for k in _floes.size():
		var w: Vector3 = _floes[k].get_meta("way")
		var way := w.x + t * 0.022
		_floes[k].position = Vector3(a.lake.x + cos(way) * w.y, WATER + 0.02 + 0.035 * sin(t * 1.5 + w.z), a.lake.y + sin(way) * w.y)
		_floes[k].rotation = Vector3(0.07 * sin(t * 1.3 + w.z), w.z + t * 0.11, 0.07 * cos(t * 1.1 + w.z))
	for m in _glowing: m.set_shader_parameter("moment", fposmod(t, 3600.0))
	if _smoke: _smoke.animate(t, 0.0 if without_smoke else 1.0)
	if _drops: _drops.visible = not without_smoke
	if _sand: _sand.set_shader_parameter("moment", fposmod(t, 3600.0))
	for k in _bars.size(): _bars[k].position = BELTS[k] + (Vector3.RIGHT if k < 2 else Vector3.FORWARD) * fposmod(t * Arena.BELT_SPEED, GAP)
	for k in _extra.size():
		var n := _extra[k]
		if a.index == 0:
			# Around their own middle, every other one the other way.
			var mid := (n as MeshInstance3D).mesh.get_aabb().get_center()
			n.transform = (n.get_meta("rest") as Transform3D) * Transform3D(Basis.IDENTITY, mid) * Transform3D(Basis(Vector3.BACK, t * 0.65 * (1 - 2 * (k % 2))), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -mid)
		elif a.index == 1: n.position.y = PADS[k].y + absf(sin(t * 2.6 + k)) * 0.1
		else:
			var s := 0.9 + 0.12 * sin(t * 9.0 + k * 2.0) + 0.08 * sin(t * 15.7 + k)
			n.scale = Vector3(1.0 + (1.0 - s) * 0.4, s * 1.25, 1.0 + (1.0 - s) * 0.4) * 1.2
			n.rotation.y = t * 2.0 + k
	for i in _mov.size():
		if not _mov[i]: continue
		var m := a.movers[i]
		var c := m.corner(t)
		var shake := sin(t * 60.0) * 0.05 if m.shaking(t) else 0.0
		# The rafts float lower than they were modelled, so that people can step onto them.
		_mov[i].position = Vector3(c.x + m.w / 2 + shake, m.top(t) - (0.2 if m.sinks else 0.79), c.y + m.d / 2)
	for i in _haz.size():
		var h := a.hazards[i]
		var p := h.at(t)
		var w := h.warning(t)
		var n := _haz[i]
		n.position = Vector3(h.x, 0, h.z)
		match h.kind:
			Hazard.Kind.HAMMER, Hazard.Kind.FALLING:
				# Both were modelled at the top. How low they come is measured in the file too.
				n.position.y = p.y + (1.45 if h.part == "crusher" else 1.5)
				if w > 0.0 and w < 1.0: n.position.x += sin(t * 70.0) * 0.05
				if h.part == "spike":
					# Icicles break on the floor and grow again under the arch.
					var ph := h.phase(t)
					var grow := clampf((ph - 0.3) / 1.5, 0.0, 1.0)
					if ph < h.period - 0.6: n.position.y = h.lift + 1.5
					n.scale = Vector3.ONE * maxf(grow, 0.01)
					n.visible = grow > 0.0
			Hazard.Kind.STEAM:
				# A thin wisp all the time, more and more as a warning, then it blows.
				_steam[i].animate(t, 1.0 if w >= 1.0 else 0.16 + 0.30 * w)
			Hazard.Kind.PENDULUM:
				n.position.y = h.lift
				n.rotation.z = h.angle(t)
			Hazard.Kind.SPIN:
				n.position.y = 0.48
				n.rotation.y = h.angle(t)
			Hazard.Kind.ROLLER:
				n.position = p
				n.visible = p.y > -1.6
				n.rotation.x = (p.z - h.z) / h.w
		var mark := _warn[i]
		var show := w
		if h.kind == Hazard.Kind.PENDULUM: show = 0.35
		mark.visible = show > 0.0 and h.kind != Hazard.Kind.SPIN and (h.kind != Hazard.Kind.ROLLER or w < 1.0)
		if mark.visible:
			mark.position = Vector3(h.x, 0.52 if h.kind == Hazard.Kind.STEAM else 0.3 if h.kind == Hazard.Kind.HAMMER else 0.1, h.z)
			if h.kind == Hazard.Kind.ROLLER: mark.position.z = h.foot + 1.2       # where it comes off the ramp
			mark.scale = Vector3(h.w + 0.3, 1, h.d + 0.3)
			if h.kind == Hazard.Kind.PENDULUM: mark.position.x = p.x; mark.scale = Vector3(h.w, 1, h.d)
			(mark.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color.a = 0.18 + 0.35 * show * (0.6 + 0.4 * sin(t * 18.0))
		if h.kind in [Hazard.Kind.HAMMER, Hazard.Kind.FALLING, Hazard.Kind.STEAM]:
			var cyc := h.cycle(t)
			if w >= 1.0 and _last_cycle.get(i, -1) != cyc:
				_last_cycle[i] = cyc
				hazard_fired.emit(h, Vector3(h.x, 0.1, h.z))
