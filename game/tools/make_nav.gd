extends SceneTree
## Run this after every change to an arena in scripts/sim/arena.gd: godot --headless --path game -s res://tools/make_nav.gd
## The arena tests fail while the files are out of date.
func _init() -> void:
	for i in Arena.PLAIN:
		var a := Arena.new(i, true)
		print(a.title, " ", error_string(ResourceSaver.save(a.ways(), "res://arenas/nav_%d.res" % i, ResourceSaver.FLAG_COMPRESS)))
	quit()
