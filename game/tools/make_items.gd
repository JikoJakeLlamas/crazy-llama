extends SceneTree
## Step 2 of 2: turns the raw files of items_from_blend.py into res://items/01.res to 25.res and items.png.
## godot --headless --path game -s res://tools/make_items.gd -- RAW_FOLDER      then once: godot --headless --path game --import
const IMPORT := "[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=false\nmipmaps/generate=true\ndetect_3d/compress_to=0\n"

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	Image.load_from_file(dir + "/items.png").save_png("res://items/items.png")
	if not FileAccess.file_exists("res://items/items.png.import"): FileAccess.open("res://items/items.png.import", FileAccess.WRITE).store_string(IMPORT)
	for t in range(1, 26):
		var f := FileAccess.open("%s/%02d.raw" % [dir, t], FileAccess.READ)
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
		# Coarser versions for what is small on the screen.
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
		im.generate_lods(60.0, 25.0, [])
		var path := "res://items/%02d.res" % t
		var mesh := im.get_mesh()
		mesh.set_meta("hull", ItemModels.hull(v))
		var levels := range(im.get_surface_lod_count(0)).map(func(l): return im.get_surface_lod_indices(0, l).size() / 3)
		print(path, " ", nv, " vertices ", ni / 3, " triangles, coarser ", levels, " ", error_string(ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)))
	quit()
