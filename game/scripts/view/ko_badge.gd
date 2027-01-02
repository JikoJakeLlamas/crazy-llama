class_name KoBadge
extends RefCounted
## The knockout badge: a comic burst with KO! on it. Gold for a knockout, red when it is you who is down.
const SIZE := Vector2(260, 190)
const K := "M0 0H21V27L40 0H66L39 37L68 80H42L26 53L21 60V80H0Z"
const O := "M37 -1C61 -1 74 16 74 40C74 64 61 81 37 81C13 81 0 64 0 40C0 16 13 -1 37 -1ZM37 21C27 21 23 29 23 40C23 51 27 59 37 59C47 59 51 51 51 40C51 29 47 21 37 21Z"
const MARK := "M0 0H25L20 50H5ZM12.5 57A11.500 11.500 0 1 1 12.400 57Z"

static func _burst(rx: float, ry: float, dent: float) -> String:
	var d := ""
	for i in 32:
		var far: float = [1.0, 0.9, 1.04, 0.94][(i / 2) % 4] if i % 2 == 0 else dent
		d += "%s%.1f %.1f" % ["M" if i == 0 else "L", 130 + cos(i * TAU / 32 + 0.1) * rx * far, 97 + sin(i * TAU / 32 + 0.1) * ry * far]
	return d + "Z"

static func _star(x: float, y: float, r: float, turn: float) -> String:
	var d := ""
	for i in 10:
		var q := i * TAU / 10 + turn
		d += "%s%.1f %.1f" % ["M" if i == 0 else "L", x + sin(q) * r * (1.0 if i % 2 == 0 else 0.45), y - cos(q) * r * (1.0 if i % 2 == 0 else 0.45)]
	return d + "Z"

static var _made := {}

static func texture(down: bool) -> Texture2D:
	if not _made.has(down): _made[down] = _make(down)
	return _made[down]

static func _make(down: bool) -> Texture2D:
	var c := ["#ff2e4d", "#a3123f", "#ffd23c", "#ff8a1f"] if down else ["#ff9a1a", "#f0461e", "#fff3a6", "#ffc81f"]
	var letters := "<g transform='translate(58 65) rotate(-7 72 33) scale(.81)'>%s</g>"
	var word := ""
	for l in [[K, 0], [O, 73], [MARK, 154]]: word += "<path transform='translate(%d 0)' fill-rule='evenodd' d='%s'/>" % [l[1], l[0]]
	var stars := ""
	for s in [[36.0, 38.0, 19.0, -0.3], [226.0, 42.0, 15.0, 0.35], [218.0, 158.0, 18.0, 0.2]]: stars += "<path d='%s'/>" % _star(s[0], s[1], s[2], s[3])
	return Icons.svg("ko_down" if down else "ko", "<svg xmlns='http://www.w3.org/2000/svg' width='260' height='190' viewBox='0 0 260 190'><defs>"
		+ "<radialGradient id='b' gradientUnits='userSpaceOnUse' cx='130' cy='90' r='118'><stop offset='.35' stop-color='%s'/><stop offset='1' stop-color='%s'/></radialGradient>" % [c[0], c[1]]
		+ "<radialGradient id='i' gradientUnits='userSpaceOnUse' cx='130' cy='88' r='90'><stop offset='.1' stop-color='%s'/><stop offset='1' stop-color='%s'/></radialGradient>" % [c[2], c[3]]
		+ "<linearGradient id='t' gradientUnits='userSpaceOnUse' x1='0' y1='0' x2='0' y2='80'><stop offset='.3' stop-color='#ffffff'/><stop offset='1' stop-color='%s'/></linearGradient></defs>" % ("#ffc9d2" if down else "#ffd9a0")
		+ "<path d='%s' fill='#1b1038' stroke='#1b1038' stroke-width='12' stroke-linejoin='round'/>" % _burst(116, 84, 0.74)
		+ "<path d='%s' fill='url(#b)'/><path d='%s' fill='url(#i)'/>" % [_burst(116, 84, 0.74), _burst(91, 63, 0.76)]
		+ "<g fill='#1b1038' stroke='#1b1038' stroke-width='17' stroke-linejoin='round'><g transform='translate(0 5)'>%s</g>%s</g>" % [letters % word, letters % word]
		+ "<g fill='url(#t)'>%s</g>" % letters % word
		+ "<g fill='#ffe45c' stroke='#1b1038' stroke-width='5' stroke-linejoin='round'>%s</g></svg>" % stars, 2.0)

## It slams down, shakes, then fades away. `age` and `life` in seconds, `w` its width.
static func draw(c: CanvasItem, mid: Vector2, w: float, age: float, life: float, down := false) -> void:
	var a := minf(1.0, age / 0.05) * clampf((life - age) / 0.22, 0.0, 1.0)
	if a <= 0.0: return
	var s := lerpf(2.1, 0.86, age / 0.11) if age < 0.11 else 1.0 - 0.14 * exp(-9.0 * (age - 0.11)) * cos((age - 0.11) * 26.0)
	var tilt := 0.16 * exp(-7.0 * age) * sin(age * 38.0)
	# Stars thrown out by the slam.
	var out := 1.0 - pow(1.0 - clampf((age - 0.08) / 0.5, 0.0, 1.0), 3.0)
	if age > 0.08 and out < 1.0:
		for i in 9:
			var q := i * TAU / 9 + 0.3
			var at := mid + Vector2(cos(q), sin(q) * 0.72) * w * (0.34 + 0.42 * out)
			var pts := PackedVector2Array()
			for k in 10: pts.append(at + Vector2.from_angle(k * TAU / 10 + q + out * 3.0) * w * 0.055 * (1.0 - out * 0.7) * (1.0 if k % 2 == 0 else 0.45))
			c.draw_colored_polygon(pts, Color(1, 0.88, 0.3, a * (1.0 - out)))
	c.draw_set_transform(mid, tilt, Vector2.ONE * s * w / SIZE.x)
	c.draw_texture_rect(texture(down), Rect2(-SIZE / 2, SIZE), false, Color(1, 1, 1, a))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
