extends Node
## Starts either the dedicated server (arguments after "--": --server [--port N] [--rooms N] [--peers N]) or the game.

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if OS.has_feature("dedicated_server") or "--server" in a:
		var port := _arg(a, "--port", Net.PORT)
		var err := Net.host(port, _arg(a, "--peers", 200), _arg(a, "--rooms", 10), false)
		if err:
			printerr("Could not listen on UDP port %d: %s" % [port, error_string(err)])
			get_tree().quit(1)
			return
		Net.server.verbose = true
		Engine.max_fps = 60
		print("Crazy Llama server %s listening on UDP %d" % [ProjectSettings.get_setting("application/config/version"), port])
		return
	add_child(App.new())

func _arg(a: PackedStringArray, key: String, def: int) -> int:
	var i := a.find(key)
	return int(a[i + 1]) if i >= 0 and i + 1 < a.size() else def
