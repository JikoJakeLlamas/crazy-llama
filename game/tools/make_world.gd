extends SceneTree
## Step 2 of 2: turns the raw files from world_from_blend.py into res://arenas/*.res and res://items/*.res.
## godot --headless --path game -s res://tools/make_world.gd -- RAW_FOLDER
const MELEE := [1, 5, 18]

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	for d in ["res://arenas", "res://items"]: DirAccess.make_dir_recursive_absolute(d)
	for name in DirAccess.get_files_at(dir):
		if not name.ends_with(".raw"): continue
		var id := name.get_basename()
		var f := FileAccess.open(dir + "/" + name, FileAccess.READ)
		var nv := f.get_32()
		var ni := f.get_32()
		var d := f.get_buffer(nv * 40).to_float32_array()
		var idx := f.get_buffer(ni * 4).to_int32_array()
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var c := PackedColorArray()
		var box := AABB(Vector3(d[0], d[1], d[2]), Vector3.ZERO)
		for i in nv:
			var o := i * 10
			v.append(Vector3(d[o], d[o + 1], d[o + 2]))
			n.append(Vector3(d[o + 3], d[o + 4], d[o + 5]))
			c.append(Color(d[o + 6], d[o + 7], d[o + 8], d[o + 9] / 8.0))     # alpha tells the shader what it is
			box = box.expand(v[i])
		if id.begins_with("i"):
			var t := int(id.substr(1))
			var x := Transform3D(Basis.IDENTITY, -box.get_center())
			match t:
				1: x = Transform3D(Basis.IDENTITY, Vector3(0, -0.3, 0))                       # held by the lower part of the handle
				5: x = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -PI / 2), Vector3(0, 0.72, -0.1))       # pan up, handle in the hand
				18: x = Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0))
				10: x = Transform3D(Basis.from_scale(Vector3.ONE * 1.5), -box.get_center() * 1.5)
			for i in nv:
				v[i] = x * v[i]
				n[i] = (x.basis * n[i]).normalized()
				c[i].a = 1.0
			_save("res://items/%02d.res" % t, v, n, c, idx)
		elif "_part_" in id: _save("res://arenas/%s.res" % id, v, n, c, idx)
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
				for k in part.size():
					var i := part[k]
					if not map.has(i):
						map[i] = v2.size()
						v2.append(v[i]); n2.append(n[i]); c2.append(c[i])
					part[k] = map[i]
				_save("res://arenas/%s_%d.res" % [id, q], v2, n2, c2, part)
	quit()

func _save(path: String, v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, idx: PackedInt32Array) -> void:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	print(path, " ", v.size(), " vertices ", idx.size() / 3, " triangles ", error_string(ResourceSaver.save(m, path, ResourceSaver.FLAG_COMPRESS)))
