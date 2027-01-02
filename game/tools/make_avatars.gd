extends SceneTree
## Step 2 of 2: turns the raw files of avatars_from_blend.py into res://avatars.
## Every part is written twice: whole for close-ups, and "_light" for matches with 20 players.
## godot --headless --path game -s res://tools/make_avatars.gd -- RAW_FOLDER      then once: godot --headless --path game --import

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute("res://avatars")
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".png"):
			Pictures.store(Image.load_from_file(dir + "/" + f), "res://avatars/%s.webp" % f.get_basename())
		elif f.ends_with(".json") and not f.ends_with("_rest.json"): _part(dir, f.get_basename())
	quit()

func _part(dir: String, id: String) -> void:
	var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("%s/%s.json" % [dir, id]))
	var f := FileAccess.open("%s/%s.bin" % [dir, id], FileAccess.READ)
	var nv := int(head.vertices)
	var p := AvatarPart.new()
	p.vertices = f.get_buffer(nv * 12).to_vector3_array()
	p.normals = f.get_buffer(nv * 12).to_vector3_array()
	p.uvs = f.get_buffer(nv * 8).to_vector2_array()
	p.bones = f.get_buffer(nv * 16).to_int32_array()
	p.weights = f.get_buffer(nv * 16).to_float32_array()
	p.indices = f.get_buffer(int(head.indices) * 4).to_int32_array()
	for k in head.shapes:
		var n := int(head.shapes[k])
		p.shape_index[k] = f.get_buffer(n * 4).to_int32_array()
		p.shape_move[k] = f.get_buffer(n * 12).to_vector3_array()
		p.shape_turn[k] = f.get_buffer(n * 12).to_vector3_array()
	if not "hair" in id:
		for q in JSON.parse_string(FileAccess.get_file_as_string("%s/%s_rest.json" % [dir, id[0]])): p.rest.append(Vector3(q[0], q[1], q[2]))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = p.vertices
	a[Mesh.ARRAY_NORMAL] = p.normals
	a[Mesh.ARRAY_TEX_UV] = p.uvs
	a[Mesh.ARRAY_BONES] = p.bones
	a[Mesh.ARRAY_WEIGHTS] = p.weights
	# Eyes, nose and eyebrows are small and seen first, so every level keeps them whole.
	var tail := p.indices.slice(p.indices.size() - int(head.tail))
	a[Mesh.ARRAY_INDEX] = p.indices.slice(0, p.indices.size() - int(head.tail))
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	im.generate_lods(60.0, 25.0, [])
	var levels := []
	for l in im.get_surface_lod_count(0): levels.append([im.get_surface_lod_size(0, l) * (1.0 if "hair" in id else 3.0), im.get_surface_lod_indices(0, l) + tail])
	for l in levels: p.lods[l[0]] = l[1]
	round_off(p)
	var err := ResourceSaver.save(p, "res://avatars/%s.res" % id, ResourceSaver.FLAG_COMPRESS)
	# The light copy starts at a coarser level and keeps only the vertices that level uses.
	# Bodies keep more, and lose detail later, because their texture has many seams that smear when triangles get large.
	var limit := 1000 + int(head.tail) / 3 if "hair" in id else 6300
	var from := 0
	while from < levels.size() - 1 and levels[from][1].size() / 3 > limit: from += 1
	var light := _only(p, levels, from)
	err += ResourceSaver.save(light, "res://avatars/%s_light.res" % id, ResourceSaver.FLAG_COMPRESS)
	print("%s: %d vertices, %d triangles, levels %s; light %d vertices, %d triangles; %s" % [id, nv, p.indices.size() / 3, levels.map(func(x): return x[1].size() / 3), light.vertices.size(), light.indices.size() / 3, error_string(err)])

## Numbers with fewer digits pack into half the space. An eighth of a millimetre is not missed.
static func round_off(p: AvatarPart) -> void:
	p.vertices = _round(p.vertices, 8192.0)
	p.normals = _round(p.normals, 256.0)
	var uvs := p.uvs
	for i in uvs.size(): uvs[i] = (uvs[i] * 8192.0).round() / 8192.0
	p.uvs = uvs
	var weights := p.weights
	for i in range(0, weights.size(), 4):
		var most := i
		var sum := 0.0
		for k in range(i, i + 4):
			weights[k] = roundf(weights[k] * 256.0) / 256.0
			sum += weights[k]
			if weights[k] > weights[most]: most = k
		weights[most] += 1.0 - sum
	p.weights = weights
	for k in p.shape_move:
		p.shape_move[k] = _round(p.shape_move[k], 8192.0)
		p.shape_turn[k] = _round(p.shape_turn[k], 256.0)

static func _round(a: PackedVector3Array, q: float) -> PackedVector3Array:
	for i in a.size(): a[i] = (a[i] * q).round() / q
	return a

func _only(p: AvatarPart, levels: Array, from: int) -> AvatarPart:
	var o := AvatarPart.new()
	var to := {}
	var renumber := func(idx: PackedInt32Array) -> PackedInt32Array:
		var r := PackedInt32Array()
		for i in idx:
			if not to.has(i):
				to[i] = o.vertices.size()
				o.vertices.append(p.vertices[i]); o.normals.append(p.normals[i]); o.uvs.append(p.uvs[i])
				for k in 4:
					o.bones.append(p.bones[i * 4 + k]); o.weights.append(p.weights[i * 4 + k])
			r.append(to[i])
		return r
	o.indices = renumber.call(levels[from][1])
	for l in range(from + 1, levels.size()): o.lods[levels[l][0]] = renumber.call(levels[l][1])
	for k in p.shape_index:
		var at := PackedInt32Array()
		var by := PackedVector3Array()
		var turn := PackedVector3Array()
		for i in p.shape_index[k].size():
			if to.has(p.shape_index[k][i]):
				at.append(to[p.shape_index[k][i]]); by.append(p.shape_move[k][i]); turn.append(p.shape_turn[k][i])
		o.shape_index[k] = at
		o.shape_move[k] = by
		o.shape_turn[k] = turn
	o.rest = p.rest
	return o
