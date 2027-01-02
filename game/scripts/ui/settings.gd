class_name Settings
extends RefCounted
## Player preferences, saved on the device.
const PATH := "user://settings.cfg"
static var data := {"name": "", "server": "127.0.0.1", "port": 7777, "avatar": -1, "sfx": 0.9, "music": 0.5, "quality": 1, "shake": true, "zoom": 1.0, "fps": 60, "pad": {}}
const VERSION := 1

static func load_all() -> void:
	if OS.has_feature("web"): data.quality = 0     # browsers draw slower, the player can raise it
	var hot := OS.has_feature("web_android") or OS.has_feature("web_ios")
	if hot: data.fps = 30                          # a browser makes a phone hot; the player can raise this too
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		# Until version 1 the 60 was saved without anybody having chosen it.
		if hot and c.get_value("s", "version", 0) == 0 and c.has_section_key("s", "fps"): c.erase_section_key("s", "fps")
		for k in data:
			var v: Variant = c.get_value("s", k, data[k])
			if typeof(v) == typeof(data[k]): data[k] = v
	data.pad = clean_pad(data.pad)
	data.avatar = Avatar.random() if data.avatar < 0 else Avatar.clean(data.avatar)
	if data.name == "": data.name = "Llama%d" % randi_range(10, 99)

## The controls the player has changed: name -> [x, y, size, opacity]. What is not here is as TouchPad.PLACES says.
static func clean_pad(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		var v: Variant = d[k]
		if not TouchPad.PLACES.has(k) or not v is Array or v.size() != 4 or not v.all(func(n): return (n is float or n is int) and is_finite(n)): continue
		out[k] = [float(v[0]), float(v[1]), clampf(v[2], TouchPad.SMALLEST, TouchPad.LARGEST), clampf(v[3], TouchPad.FAINTEST, 1.0)]
	return out

static var frozen := false   # tests must not overwrite the real preferences

static func save_all() -> void:
	if frozen: return
	var c := ConfigFile.new()
	for k in data: c.set_value("s", k, data[k])
	c.set_value("s", "version", VERSION)
	c.save(PATH)

## Pictures per second. The menus of a phone do with 30, loading goes as fast as it can.
static func pace(loading: bool, playing: bool) -> int:
	if loading: return 60
	return data.fps if playing or not (OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")) else mini(30, data.fps)

## How much the game spares this device, 0 to 3. Found out during a match, see Ease.
static var spare := 0

static func apply(vp: Viewport) -> void:
	var q: int = data.quality
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	vp.scaling_3d_scale = [0.75, 0.9, 1.0][q] * [1.0, 1.0, 0.8, 0.65][spare]
	Sfx.set_volumes(data.sfx, data.music)

static func emitters() -> int:
	return [15, 28, 44][data.quality]
