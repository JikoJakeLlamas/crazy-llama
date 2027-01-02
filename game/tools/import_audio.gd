extends SceneTree
## Step 2 of the audio: build/sounds/*.wav (tools/make-sounds.js) and build/music/*.wav (tools/make-music.js) -> res://audio/*.res.
## Old files in res://audio that no longer have a source are removed.
## Usage: godot --headless --path game -s res://tools/import_audio.gd
func _init() -> void:
	var build := ProjectSettings.globalize_path("res://") + "../build/"
	var made := {}
	var names := {}
	for dir in ["sounds", "music"]:
		for f in DirAccess.get_files_at(build + dir):
			if f.get_extension() != "wav": continue
			# Everything is stored in QOA, a fifth of the size. Music loops as a whole (loop mode 2 = forward).
			var how := {"compress/mode": 2}
			if dir == "music": how.merge({"edit/loop_mode": 2, "edit/loop_begin": 0, "edit/loop_end": -1})
			var w := AudioStreamWAV.load_from_file(build + dir + "/" + f, how)
			var stem := f.get_basename()
			if not w or w.get_length() < 0.02: push_error("cannot read " + f); quit(1); return
			ResourceSaver.save(w, "res://audio/%s.res" % stem, ResourceSaver.FLAG_COMPRESS)
			made[stem + ".res"] = true
			names[stem if dir == "music" else stem.substr(0, stem.rfind("_"))] = true
			if dir == "music": print("%s: %.2f s, loop mode %d, %d to %d, stereo %s, format %d" % [stem, w.get_length(), w.loop_mode, w.loop_begin, w.loop_end, w.stereo, w.format])
	if made.size() < 50 or not names.has("music_menu"): push_error("run make-sounds.js and make-music.js first"); quit(1); return
	for f in DirAccess.get_files_at("res://audio"):
		if f.get_extension() == "res" and not made.has(f): DirAccess.remove_absolute("res://audio/" + f); print("removed ", f)
	print("%d files, %d sounds" % [made.size(), names.size()])
	quit()
