extends SceneTree
## Step 2 of 2: turns the raw files from world_from_blend.py into res://arenas/*.res.
## Large things around an arena become one mesh of each kind and a scene that says where they stand.
## The lava arena has more: lava surfaces and the motion of what flies.
## godot --headless --path game -s res://tools/make_world.gd -- RAW_FOLDER

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute("res://arenas")
	for k in 5:
		if FileAccess.file_exists(dir + "/a%d_scenery.json" % k): _around(dir, k)
	for name in DirAccess.get_files_at(dir):
		if not name.ends_with(".raw"): continue
		var id := name.get_basename()
		var f := FileAccess.open(dir + "/" + name, FileAccess.READ)
		var nv := f.get_32()
		var ni := f.get_32()
		var d := f.get_buffer(nv * 48).to_float32_array()
		var idx := f.get_buffer(ni * 4).to_int32_array()
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var c := PackedColorArray()
		var uv := PackedVector2Array()
		var box := AABB(Vector3(d[0], d[1], d[2]), Vector3.ZERO)
		for i in nv:
			var o := i * 12
			v.append(Vector3(d[o], d[o + 1], d[o + 2]))
			n.append(Vector3(d[o + 3], d[o + 4], d[o + 5]))
			c.append(Color(d[o + 6], d[o + 7], d[o + 8], d[o + 9] / 255.0))     # alpha tells the shader what it is: 4 x the surface + 0 plain, 1 ice, 2 lava, 3 glowing
			uv.append(Vector2(d[o + 10], d[o + 11]))
			box = box.expand(v[i])
		if "_part_" in id or "_prop_" in id: _save("res://arenas/%s.res" % id, v, n, c, uv, idx, "_prop_" in id)
		else:
			# Four quarters, so that what is far behind the camera is not drawn.
			for q in 4:
				var part := PackedInt32Array()
				for k in range(0, ni, 3):
					var m := (v[idx[k]] + v[idx[k + 1]] + v[idx[k + 2]]) / 3.0
					if int(m.x >= 30.0) + 2 * int(m.z >= 30.0) == q: part.append_array([idx[k], idx[k + 1], idx[k + 2]])
				var map := {}
				var v2 := PackedVector3Array()
				var n2 := PackedVector3Array()
				var c2 := PackedColorArray()
				var uv2 := PackedVector2Array()
				for k in part.size():
					var i := part[k]
					if not map.has(i):
						map[i] = v2.size()
						v2.append(v[i]); n2.append(n[i]); c2.append(c[i]); uv2.append(uv[i])
					part[k] = map[i]
				_save("res://arenas/%s_%d.res" % [id, q], v2, n2, c2, uv2, part)
	if FileAccess.file_exists(dir + "/surfaces.png"): Pictures.store(Image.load_from_file(dir + "/surfaces.png"), "res://arenas/surfaces.webp", 0.9)
	for k in 5: _shade(k)
	quit()

## How much light reaches the ground: less next to what stands up, and under decks. Four points a metre.
func _shade(k: int) -> void:
	const SIZE := 240
	var a := Arena.get_arena(k)
	var high := PackedFloat32Array()
	var roof := PackedFloat32Array()
	for i in SIZE * SIZE:
		var x := (i % SIZE + 0.5) / 4.0
		var z := (i / SIZE + 0.5) / 4.0
		var h := a.ground(x, z)
		if a.boxed(x, z, h + 0.2, 1.0): h += 3.0
		high.append(h)
		var top := Arena.NONE
		for o: Arena.Solid in a.decks.get(Arena.cell(x, z), []): top = maxf(top, o.height(x, z) - o.thick)
		roof.append(1.0 if top > h + 0.5 else 0.0)
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for i in SIZE * SIZE:
		var x := i % SIZE
		var z := i / SIZE
		var dark := 0.0
		var under := roof[i]
		for r in 4:
			for d in 12:
				var far: float = [1.2, 2.8, 5.0, 8.0][r]
				var j := clampi(z + roundi(sin(d * TAU / 12 + r) * far), 0, SIZE - 1) * SIZE + clampi(x + roundi(cos(d * TAU / 12 + r) * far), 0, SIZE - 1)
				dark += clampf((high[j] - high[i] - 0.05) / (far * 0.25), 0.0, 1.0)
				under += roof[j]
		img.set_pixel(x, z, Color.WHITE * clampf(1.0 - dark / 48.0 * 1.05 - under / 49.0 * 0.30, 0.25, 1.0))
	_picture(img, "a%d_shade.png" % k)

func _save(path: String, v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, uv: PackedVector2Array, idx: PackedInt32Array, lods := false) -> void:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = idx
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	if lods: im.generate_lods(60.0, 25.0, [])
	var m := im.get_mesh()
	print(path, " ", v.size(), " vertices ", idx.size() / 3, " triangles ", error_string(ResourceSaver.save(m, path, ResourceSaver.FLAG_COMPRESS)))

# ---------------------------------------------------------------- around the arenas

const IMPORT := "[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\n[params]\n\ncompress/mode=0\ncompress/high_quality=false\nmipmaps/generate=true\ndetect_3d/compress_to=0\n"

func _around(dir: String, k: int) -> void:
	for name in DirAccess.get_files_at(dir):
		if not name.begins_with("a%d_" % k): continue
		if name.ends_with(".png"): Pictures.store(Image.load_from_file(dir + "/" + name), "res://arenas/%s.webp" % name.get_basename())
		elif name.ends_with(".tex"): _textured(dir + "/" + name, "res://arenas/%s.res" % name.get_basename(), not "trench" in name and not "fall" in name)
	if k == 2: _picture(_cells(), "lava_cells.png")
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/a%d_scenery.json" % k))
	var root := Node3D.new()
	for q in info.places:
		var mi := MeshInstance3D.new()
		mi.name = "%s_%d" % [q[0], root.get_child_count()]
		mi.transform = Transform3D(Vector3(q[1], q[2], q[3]), Vector3(q[4], q[5], q[6]), Vector3(q[7], q[8], q[9]), Vector3(q[10], q[11], q[12]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("kind", q[0])       # the meshes are put in by arena_view.gd
		root.add_child(mi)
		mi.owner = root
	var kinds := PackedInt32Array()
	for q in info.get("kinds", []): kinds.append(int(q))
	root.set_meta("kinds", kinds)
	var scene := PackedScene.new()
	scene.pack(root)
	print("scenery ", root.get_child_count(), " ", error_string(ResourceSaver.save(scene, "res://arenas/a%d_scenery.scn" % k, ResourceSaver.FLAG_COMPRESS)))
	root.free()
	if kinds.is_empty(): return
	var motion := Image.create_from_data(int(info.steps), kinds.size(), false, Image.FORMAT_RGBAF, FileAccess.get_file_as_bytes(dir + "/a2_motion.bin"))
	print("motion ", motion.get_size(), " ", error_string(ResourceSaver.save(motion, "res://arenas/a2_motion.res", ResourceSaver.FLAG_COMPRESS)))

## Masks, not pictures: these stay exact.
func _picture(img: Image, name: String) -> void:
	img.save_png("res://arenas/" + name)
	if not FileAccess.file_exists("res://arenas/%s.import" % name): FileAccess.open("res://arenas/%s.import" % name, FileAccess.WRITE).store_string(IMPORT)

func _textured(from: String, path: String, lods: bool) -> void:
	var f := FileAccess.open(from, FileAccess.READ)
	var nv := f.get_32()
	var ni := f.get_32()
	var d := f.get_buffer(nv * 32).to_float32_array()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	for o in range(0, nv * 8, 8):
		v.append(Vector3(d[o], d[o + 1], d[o + 2]))
		n.append(Vector3(d[o + 3], d[o + 4], d[o + 5]).normalized())
		uv.append(Vector2(d[o + 6], d[o + 7]))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = f.get_buffer(ni * 4).to_int32_array()
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	if lods: im.generate_lods(60.0, 25.0, [])
	print(path, " ", nv, " vertices ", ni / 3, " triangles ", error_string(ResourceSaver.save(im.get_mesh(), path, ResourceSaver.FLAG_COMPRESS)))

## A picture that repeats without a seam. Red: how far the next crack between the plates is. Green: soft clouds.
func _cells() -> Image:
	const SIZE := 512
	const N := 8
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spot := PackedVector2Array()
	for i in N * N: spot.append(Vector2(rng.randf(), rng.randf()))
	var hill := PackedFloat32Array()
	for i in N * N: hill.append(rng.randf())
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x, y) * N / SIZE
			var c := Vector2i(p)
			var near := 9.0
			var to := Vector2.ZERO
			var all := PackedVector2Array()
			for j in range(-2, 3):
				for i in range(-2, 3):
					var r := Vector2(c.x + i, c.y + j) + spot[posmod(c.y + j, N) * N + posmod(c.x + i, N)] - p
					all.append(r)
					if r.length_squared() < near: near = r.length_squared(); to = r
			var edge := 9.0
			for r in all:
				if r.distance_squared_to(to) > 0.0001: edge = minf(edge, (r + to).dot((r - to).normalized()) * 0.5)
			var s := Vector2(smoothstep(0.0, 1.0, p.x - c.x), smoothstep(0.0, 1.0, p.y - c.y))
			var h := func(i: int, j: int) -> float: return hill[posmod(c.y + j, N) * N + posmod(c.x + i, N)]
			img.set_pixel(x, y, Color(clampf(edge / 0.7, 0.0, 1.0), lerpf(lerpf(h.call(0, 0), h.call(1, 0), s.x), lerpf(h.call(0, 1), h.call(1, 1), s.x), s.y), 0.0))
	return img
