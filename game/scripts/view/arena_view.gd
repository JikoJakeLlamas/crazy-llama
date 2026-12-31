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
var _last_cycle := {}
var _lava: ShaderMaterial
var _embers: ShaderMaterial
var _rocks: Array[MeshInstance3D] = []
var _motion: Image
const LOOP := 4.0          # seconds after which everything that flies around the lava arena starts again
signal hazard_fired(h: Hazard, pos: Vector3)

func setup(arena: Arena) -> void:
	a = arena
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://scripts/view/arena.gdshader")
	if a.index == 3: _mat.set_shader_parameter("tone", 0.68)     # snow is bright enough by itself
	if a.index == 2:
		_mat.set_shader_parameter("tone", 0.72)
		_mat.set_shader_parameter("molten", true)
	_fade = _mat.duplicate()
	_fade.set_shader_parameter("can_fade", true)
	for q in 4:
		_mesh("floor_%d" % q, _mat)
		# Whatever stands up could hide someone, so it becomes see-through in front of the player.
		_mesh("solid_%d" % q, _fade)
	if a.index == 2: _volcano()
	else: _scenery()
	if a.index == 0:
		for k in 2:
			var bars := _mesh("part_bars_%d" % k, _mat)
			bars.position = Vector3(11 + 38 * k, 0, 30)
			_bars.append(bars)
	for m in a.movers:
		if m.spin != 0.0: _mov.append(null); continue       # drawn with its bars
		var mi := _mesh("part_tile" if m.sinks else "part_raft", _mat)
		_mov.append(mi)
		if m.sinks:
			var glow := Builder.lava(Vector3(m.x + m.w / 2, 0.06, m.z + m.d / 2), Vector2(m.w, m.d))
			glow.material_override = _lava
			add_child(glow)
	for h in a.hazards: _hazard(h)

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

func _add(f: Forge, at := Vector3.ZERO, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = f.build()
	mi.position = at
	parent.add_child(mi)
	return mi

## Backdrop outside the playable area. Never interacts with gameplay.
func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = a.index + 7
	var f := Forge.new()
	f.box(Vector3(30, -1.1, 30), Vector3(150, 1, 150), a.sky.darkened(0.25))
	for i in 56:
		var side := i % 4
		var along := rng.randf_range(-8, 68)
		var out := rng.randf_range(3.5, 13)
		var p: Vector3 = [Vector3(along, 0, -out), Vector3(along, 0, 60 + out), Vector3(-out, 0, along), Vector3(60 + out, 0, along)][side]
		var s := rng.randf_range(0.8, 1.6)
		# Keep the camera side low so scenery never covers the action.
		if side == 1 or side == 3: s *= 0.55
		f.origin = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), p + Vector3(0, -0.6, 0))
		match a.index:
			0:
				if i % 3 == 0: f.cyl(Vector3(0, 2.5, 0), Vector3(1.6, 5, 1.6), Color(0.7, 0.35, 0.25)).cyl(Vector3(0, 4.6, 0), Vector3(1.75, 0.5, 1.75), Color.WHITE)
				elif i % 3 == 1: f.box(Vector3(0, 1.2, 0), Vector3(3, 2.4, 2), Color(0.3, 0.45, 0.6)).box(Vector3(0, 1.2, 0), Vector3(0.3, 2.5, 2.1), Color(0.2, 0.3, 0.4))
				else: f.cyl(Vector3(0, 0.9, 0), Vector3(2.4, 1.8, 2.4), Color(0.95, 0.65, 0.15)).ball(Vector3(0, 1.8, 0), Vector3(2.4, 1.2, 2.4), Color(0.95, 0.65, 0.15))
			1:
				var c := Color.from_hsv(rng.randf(), 0.6, 1.0)
				if i % 2: f.box(Vector3(0, 0.9, 0), Vector3(1.8, 1.8, 1.8), c).box(Vector3(0, 0.9, 0), Vector3(1.2, 1.2, 1.84), Color.WHITE)
				else: f.cyl(Vector3(0, 1.0, 0), Vector3(0.2, 2.0, 0.2), Color.WHITE).ball(Vector3(0, 2.6, 0), Vector3(1.6, 1.8, 1.6), c)
			3:
				if i % 2: f.cone(Vector3(0, 1.8, 0), Vector3(2.4, 4.0, 2.4), Color(0.75, 0.9, 1.0)).cone(Vector3(1, 1, 0.4), Vector3(1.4, 2.4, 1.4), Color(0.6, 0.82, 1.0))
				else: f.cyl(Vector3(0, 0.6, 0), Vector3(0.5, 1.2, 0.5), Color(0.45, 0.3, 0.2)).cone(Vector3(0, 2.0, 0), Vector3(2.4, 2.4, 2.4), Color(0.25, 0.55, 0.45)).cone(Vector3(0, 3.0, 0), Vector3(1.7, 1.6, 1.7), Color(0.95, 0.98, 1.0))
			4:
				f.cyl(Vector3(0, 1.4, 0), Vector3(0.6, 2.8, 0.6), Color(0.45, 0.3, 0.18))
				for k in 5: f.ball(Vector3(cos(k * 1.256) * 0.9, 3.0 + (k % 2) * 0.4, sin(k * 1.256) * 0.9), Vector3(1.9, 1.2, 1.9), Color(0.2, 0.55 + 0.06 * (k % 3), 0.22))
	f.origin = Transform3D.IDENTITY
	_add(f)

## The surroundings of Crazy_Llama_Lava_Island_Animated.blend: a sea of lava, falls, cliffs, geysers, and what they throw up.
func _volcano() -> void:
	_lava = ShaderMaterial.new()
	_lava.shader = preload("res://scripts/view/lava.gdshader")
	_lava.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	for k in 2: _mesh("trench_%d" % k, _lava)
	var fall: ShaderMaterial = _lava.duplicate()
	fall.set_shader_parameter("falling", true)
	for k in 4: _mesh("fall_%d" % k, fall)
	var sea := Builder.lava(Vector3(30, -2.35, 30), Vector2(170, 170))
	sea.material_override = _lava.duplicate()
	sea.material_override.set_shader_parameter("heat", 0.0)
	add_child(sea)
	var scenery: Node3D = load("res://arenas/a2_scenery.scn").instantiate()
	add_child(scenery)
	var looks := {}
	for mi: MeshInstance3D in scenery.get_children():
		var kind: String = mi.get_meta("kind")
		if not looks.has(kind):
			looks[kind] = ShaderMaterial.new()
			looks[kind].shader = preload("res://scripts/view/volcano.gdshader")
			looks[kind].set_shader_parameter("picture", load("res://arenas/a2_%s.png" % kind))
		mi.material_override = looks[kind]
	_motion = load("res://arenas/a2_motion.res")
	var kinds: PackedInt32Array = scenery.get_meta("kinds")
	var bits := MultiMesh.new()
	bits.transform_format = MultiMesh.TRANSFORM_3D
	bits.use_colors = true
	bits.use_custom_data = true
	var ball := SphereMesh.new()
	ball.radius = 0.5; ball.height = 1.0; ball.radial_segments = 7; ball.rings = 3
	bits.mesh = ball
	bits.instance_count = kinds.size() - kinds.count(0)
	var n := 0
	for i in kinds.size():
		if kinds[i] == 0:
			_rocks.append(_mesh("molten_rock", looks["molten_rock"]))
			continue
		bits.set_instance_transform(n, Transform3D.IDENTITY)
		# Alpha: 1 is lit by the sun, 0 shines by itself.
		bits.set_instance_color(n, [Color(1.0, 0.55, 0.16, 0.0), Color(1.0, 0.80, 0.28, 0.0), Color(0.30, 0.21, 0.29, 1.0)][kinds[i] - 1])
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
	if h.part != "": _mesh("part_" + h.part, _fade, node)
	elif h.kind == Hazard.Kind.STEAM:
		var puff := Forge.new()
		for k in 5:
			var c := Vector3(cos(k * TAU / 4), 0, sin(k * TAU / 4)) * (1.15 if k < 4 else 0.0)
			for j in 5: puff.ball(c + Vector3(sin(j * 2.4 + k) * 0.35, 0.4 + j * 0.42, cos(j * 2.4 + k) * 0.35), Vector3.ONE * (0.6 + j * 0.13), Color(0.95, 0.97, 1.0))
		_add(puff, Vector3.ZERO, node).name = "puff"
	_haz.append(node)
	# The red warning on the floor: a disc or a rectangle, as large as the danger.
	var w := MeshInstance3D.new()
	var shape: PrimitiveMesh
	if h.kind in [Hazard.Kind.FALLING, Hazard.Kind.STEAM]:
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
	for k in _bars.size(): _bars[k].position.z = 30.0 + fposmod(t * Arena.BELT_SPEED, 1.0) * (1 - 2 * k)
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
				n.position.y = p.y - h.lift
				if w > 0.0 and w < 1.0: n.position.x += sin(t * 70.0) * 0.05
				if h.part == "ice":
					# Icicles break on the floor and grow again under the beam.
					var ph := h.phase(t)
					var grow := clampf((ph - 0.3) / 1.5, 0.0, 1.0)
					if ph < h.period - 0.6: n.position.y = 5.32 * (1.0 - grow)
					n.scale = Vector3(1, maxf(grow, 0.01), 1)
					n.visible = grow > 0.0
			Hazard.Kind.STEAM:
				var puff := n.get_node("puff") as Node3D
				puff.visible = w > 0.35
				puff.scale = Vector3.ONE * (1.0 + sin(t * 30.0) * 0.06 if w >= 1.0 else w * 0.3)
				puff.rotation.y = t * 4.0
			Hazard.Kind.PENDULUM:
				# The model hangs straight down from the axle.
				var turn := Transform3D(Basis(Vector3.RIGHT, -h.angle(t)), Vector3.ZERO)
				n.transform = Transform3D(Basis.IDENTITY, Vector3(h.x, h.lift, h.z)) * turn * Transform3D(Basis.IDENTITY, Vector3(0, -h.lift, 0))
			Hazard.Kind.SPIN: n.rotation.y = h.angle(t)
			Hazard.Kind.ROLLER:
				n.position = p
				n.visible = p.y > 0.0
				n.rotation.x = (p.z - h.z) / h.w
		var mark := _warn[i]
		var show := w
		if h.kind == Hazard.Kind.PENDULUM: show = 0.35
		mark.visible = show > 0.0 and h.kind != Hazard.Kind.SPIN and (h.kind != Hazard.Kind.ROLLER or w < 1.0)
		if mark.visible:
			mark.position = Vector3(h.x, 0.34 if h.kind == Hazard.Kind.STEAM else 0.1, h.z)
			mark.scale = Vector3(h.w + 0.3, 1, h.d + 0.3)
			if h.kind == Hazard.Kind.PENDULUM: mark.position.z = p.z; mark.scale = Vector3(h.w, 1, 0.9)
			(mark.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color.a = 0.18 + 0.35 * show * (0.6 + 0.4 * sin(t * 18.0))
		if h.kind in [Hazard.Kind.HAMMER, Hazard.Kind.FALLING, Hazard.Kind.STEAM]:
			var cyc := h.cycle(t)
			if w >= 1.0 and _last_cycle.get(i, -1) != cyc:
				_last_cycle[i] = cyc
				hazard_fired.emit(h, Vector3(h.x, 0.1, h.z))
