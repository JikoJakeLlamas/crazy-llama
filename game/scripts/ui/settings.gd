class_name Settings
extends RefCounted
## Player preferences, saved on the device.
const PATH := "user://settings.cfg"
static var data := {"name": "", "server": "127.0.0.1", "port": 7777, "avatar": -1, "sfx": 0.9, "music": 0.5, "quality": 1, "shake": true, "zoom": 1.0, "fps": 60}

static func load_all() -> void:
	if OS.has_feature("web"): data.quality = 0     # browsers draw slower, the player can raise it
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		for k in data:
			var v: Variant = c.get_value("s", k, data[k])
			if typeof(v) == typeof(data[k]): data[k] = v
	data.avatar = Avatar.random() if data.avatar < 0 else Avatar.clean(data.avatar)
	if data.name == "": data.name = "Llama%d" % randi_range(10, 99)

static var frozen := false   # tests must not overwrite the real preferences

static func save_all() -> void:
	if frozen: return
	var c := ConfigFile.new()
	for k in data: c.set_value("s", k, data[k])
	c.save(PATH)

## How much the game spares this device, 0 to 3. Found out during a match, see Ease.
static var spare := 0

static func apply(vp: Viewport) -> void:
	Engine.max_fps = data.fps
	var q: int = data.quality
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	vp.scaling_3d_scale = [0.75, 0.9, 1.0][q] * [1.0, 1.0, 0.8, 0.65][spare]
	Sfx.set_volumes(data.sfx, data.music)

static func emitters() -> int:
	return [15, 28, 44][data.quality]
