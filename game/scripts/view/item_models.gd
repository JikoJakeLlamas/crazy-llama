class_name ItemModels
extends RefCounted
## The 25 pickup models of Crazy_Llama_25_Meshy_Objects.blend, converted by tools/items_from_blend.py and make_items.gd.
## The origin is the middle of the object, or the grip of what is held like a club. All share one texture and one material.
static var _cache := {}
static var _mat: StandardMaterial3D
static var _rocket: ArrayMesh
static var _puddle: ArrayMesh

static func mesh(t: int) -> ArrayMesh:
	if not _cache.has(t):
		_cache[t] = load("res://items/%02d.res" % t)
		_cache[t].surface_set_material(0, material())
	return _cache[t]

static var _hull := {}

## How far the lowest point of a model is below its origin when it is turned and scaled like this.
static func below(m: Mesh, how: Basis) -> float:
	if not _hull.has(m): _hull[m] = m.get_meta("hull") if m.has_meta("hull") else hull(m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var low := 0.0
	for p: Vector3 in _hull[m]: low = minf(low, how.x.y * p.x + how.y.y * p.y + how.z.y * p.z)
	return -low

## The outermost corners in many directions stand for the whole model. Saved with the 25 items by make_items.gd.
static func hull(v: PackedVector3Array) -> PackedVector3Array:
	var found := {}
	for k in 90:
		var y := 1.0 - (k + 0.5) / 45.0
		var d := Vector3(cos(k * 2.39996) * sqrt(1.0 - y * y), y, sin(k * 2.39996) * sqrt(1.0 - y * y))
		var best := -INF
		var at := Vector3.ZERO
		for p in v:
			var s := p.dot(d)
			if s > best: best = s; at = p
		found[at] = true
	return PackedVector3Array(found.keys())

static func material() -> StandardMaterial3D:
	if not _mat:
		_mat = StandardMaterial3D.new()
		_mat.albedo_texture = Pictures.take("res://items/items.webp", Settings.data.quality < 2)
		_mat.albedo_color = Color(0.92, 0.92, 0.94)       # keeps pale parts from burning out in the sun
		_mat.roughness = 0.6
		_mat.metallic_specular = 0.35
	return _mat

## What flies: the launcher stays in the hands and fires a rocket.
static func flying(t: int) -> ArrayMesh:
	if t != 2: return mesh(t)
	if not _rocket:
		var f := Forge.new()
		var red := Color("e2362f")
		var orange := Color("f58a1f")
		f.cyl(Vector3.ZERO, Vector3(0.26, 0.5, 0.26), red, Vector3(90, 0, 0)).cone(Vector3(0, 0, 0.37), Vector3(0.27, 0.26, 0.27), orange, Vector3(90, 0, 0))
		f.cyl(Vector3(0, 0, -0.27), Vector3(0.18, 0.08, 0.18), Color("22305e"), Vector3(90, 0, 0)).cyl(Vector3(0, 0, 0.12), Vector3(0.28, 0.06, 0.28), Color("f4e3c1"), Vector3(90, 0, 0))
		for k in 4: f.box(Vector3(0.17, 0, 0).rotated(Vector3.BACK, k * PI / 2) + Vector3(0, 0, -0.19), Vector3(0.17, 0.03, 0.18), orange, Vector3(0, 0, k * 90))
		_rocket = f.build()
	return _rocket

## What lies on the floor after the jar of slime broke.
static func puddle() -> ArrayMesh:
	if not _puddle:
		var f := Forge.new()
		var edge := Color("4f9e1c")
		var slime := Color("7ccb2b")
		for q in [[0.0, 0.0, 0.72], [0.34, 0.12, 0.42], [-0.32, 0.2, 0.46], [-0.18, -0.34, 0.44], [0.24, -0.3, 0.38], [0.05, 0.4, 0.34], [-0.5, -0.12, 0.2], [0.52, -0.12, 0.18]]:
			f.ball(Vector3(q[0], 0, q[1]), Vector3(q[2] + 0.07, 0.10, q[2] + 0.07), edge).ball(Vector3(q[0], 0.03, q[1]), Vector3(q[2], 0.12, q[2]), slime)
		for q in [[0.1, 0.12, 0.13], [-0.22, 0.05, 0.09], [0.3, -0.2, 0.08], [-0.1, -0.28, 0.11]]: f.ball(Vector3(q[0], 0.08, q[1]), Vector3.ONE * q[2], Color("c8f56a"))
		_puddle = f.build()
	return _puddle
