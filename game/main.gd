extends Node
## Starts either the dedicated server (arguments after "--": --server [--port N] [--rooms N] [--peers N] [--web-port N]) or the game.

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if OS.has_feature("dedicated_server") or "--server" in a:
		var port := _arg(a, "--port", Net.PORT)
		var err := Net.host(port, _arg(a, "--peers", 200), _arg(a, "--rooms", 10), false, _arg(a, "--web-port", 0))
		if err:
			printerr("Could not listen on port %d (or the web port): %s" % [port, error_string(err)])
			get_tree().quit(1)
			return
		Net.server.verbose = true
		Engine.max_fps = 60
		print("Riot Rumble server %s listening on UDP %d" % [ProjectSettings.get_setting("application/config/version"), port])
		return
	add_child(App.new())

func _arg(a: PackedStringArray, key: String, def: int) -> int:
	var i := a.find(key)
	return int(a[i + 1]) if i >= 0 and i + 1 < a.size() else def
