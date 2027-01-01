class_name Forge
extends RefCounted
## Builds one low-poly mesh out of coloured primitives. Every part may follow one bone,
## so a whole character is a single draw call.

static var _prims := {}
static var _mat: StandardMaterial3D
var v := PackedVector3Array()
var n := PackedVector3Array()
var c := PackedColorArray()
var idx := PackedInt32Array()
var bones := PackedInt32Array()
var weights := PackedFloat32Array()
var bone := 0
var origin := Transform3D.IDENTITY

static func material() -> StandardMaterial3D:
	if not _mat:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.75
		_mat.metallic_specular = 0.25
	return _mat

static func _prim(key: String) -> Array:
	if _prims.has(key): return _prims[key]
	var m: PrimitiveMesh
	match key:
		"box": m = BoxMesh.new(); m.size = Vector3.ONE
		"ball": m = SphereMesh.new(); m.radius = 0.5; m.height = 1.0; m.radial_segments = 12; m.rings = 6
		"cyl": m = CylinderMesh.new(); m.top_radius = 0.5; m.bottom_radius = 0.5; m.height = 1.0; m.radial_segments = 10; m.rings = 1
		"cone": m = CylinderMesh.new(); m.top_radius = 0.0; m.bottom_radius = 0.5; m.height = 1.0; m.radial_segments = 10; m.rings = 1
		"taper": m = CylinderMesh.new(); m.top_radius = 0.32; m.bottom_radius = 0.5; m.height = 1.0; m.radial_segments = 10; m.rings = 1
		"torus": m = TorusMesh.new(); m.inner_radius = 0.3; m.outer_radius = 0.5; m.rings = 14; m.ring_segments = 6
		"ring": m = TorusMesh.new(); m.inner_radius = 0.42; m.outer_radius = 0.5; m.rings = 14; m.ring_segments = 5
	_prims[key] = m.get_mesh_arrays()
	return _prims[key]

func add(kind: String, pos: Vector3, size: Vector3, col: Color, rot := Vector3.ZERO) -> Forge:
	var a := _prim(kind)
	var xf := origin * Transform3D(Basis.from_euler(rot * PI / 180.0).scaled_local(size), pos)
	var nb := xf.basis.inverse().transposed()
	var base := v.size()
	var pv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var pn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	for i in pv.size():
		v.append(xf * pv[i])
		n.append((nb * pn[i]).normalized())
		c.append(col)
		bones.append_array([bone, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	for i in a[Mesh.ARRAY_INDEX]: idx.append(base + i)
	return self

func box(p: Vector3, s: Vector3, col: Color, r := Vector3.ZERO) -> Forge: return add("box", p, s, col, r)
func ball(p: Vector3, s: Vector3, col: Color, r := Vector3.ZERO) -> Forge: return add("ball", p, s, col, r)
func cyl(p: Vector3, s: Vector3, col: Color, r := Vector3.ZERO) -> Forge: return add("cyl", p, s, col, r)
func cone(p: Vector3, s: Vector3, col: Color, r := Vector3.ZERO) -> Forge: return add("cone", p, s, col, r)
func torus(p: Vector3, s: Vector3, col: Color, r := Vector3.ZERO) -> Forge: return add("torus", p, s, col, r)

## With a surface it is meant for arena.gdshader: see there.
func build(skinned := false, surface := -1) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_INDEX] = idx
	if surface >= 0:
		var uv := PackedVector2Array()
		for i in v.size():
			c[i].a = surface * 4 / 255.0
			var s := n[i].abs()
			uv.append((Vector2(v[i].x, v[i].z) if s.y > maxf(s.x, s.z) else Vector2(v[i].z, -v[i].y) if s.x > s.z else Vector2(v[i].x, -v[i].y)) / 4.0)
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_TEX_UV] = uv
	if skinned:
		a[Mesh.ARRAY_BONES] = bones
		a[Mesh.ARRAY_WEIGHTS] = weights
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.surface_set_material(0, material())
	return m
