class_name Pictures
extends RefCounted
## The pictures of avatars, objects, arenas and menus: WebP files that are packed as they are and opened by the game itself.
## They are an eighth of the download of Godot's own format for graphics cards, which would also have to come twice, once for
## computers and once for phones. To spare the memory of cheap phones most are opened at half their size, see `half`.
## Written by store(), from the scripts in res://tools.
static var _open := {}        # path and size -> WeakRef. A picture goes when nothing shows it any more.

static func take(path: String, half := false, mipmaps := true) -> Texture2D:
	var key := path + ("-" if half else "")
	var known: Texture2D = _open[key].get_ref() if _open.has(key) else null
	if known: return known
	var im := image(path, half)
	if mipmaps: im.generate_mipmaps()
	var t := ImageTexture.create_from_image(im)
	_open[key] = weakref(t)
	return t

## A picture of `side` x `side` squares, one layer each.
static func layers(path: String, side: int, half := false) -> Texture2DArray:
	var key := path + ("-" if half else "")
	var known: Texture2DArray = _open[key].get_ref() if _open.has(key) else null
	if known: return known
	var im := image(path, half)
	var n := im.get_width() / side
	var all: Array[Image] = []
	for i in side * side:
		all.append(im.get_region(Rect2i(i % side * n, i / side * n, n, n)))
		all[i].generate_mipmaps()
	var t := Texture2DArray.new()
	t.create_from_images(all)
	_open[key] = weakref(t)
	return t

static func image(path: String, half := false) -> Image:
	var im := Image.new()
	var err := im.load_webp_from_buffer(FileAccess.get_file_as_bytes(path))
	if err: push_error("cannot open " + path); return Image.create(4, 4, false, Image.FORMAT_RGB8)
	if half: im.shrink_x2()
	return im

## For res://tools: writes a picture and tells Godot to leave the file alone.
static func store(im: Image, path: String, quality := 0.88) -> void:
	if im.get_format() == Image.FORMAT_RGBA8:
		# WebP throws the colours away where alpha is 0 and smears streaks over them. In the surfaces alpha is not transparency
		# and the colours count everywhere, so nothing may be quite 0.
		var raw := im.get_data()
		for i in range(3, raw.size(), 4): raw[i] = maxi(raw[i], 1)
		im = Image.create_from_data(im.get_width(), im.get_height(), false, Image.FORMAT_RGBA8, raw)
	im.save_webp(path, true, quality)
	FileAccess.open(path + ".import", FileAccess.WRITE).store_string("[remap]\n\nimporter=\"keep\"\n")
