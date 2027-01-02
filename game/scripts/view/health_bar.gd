class_name HealthBar
extends RefCounted
## The health bar of one character: a glossy capsule that shakes and flashes when hit, leaves a trail
## of the lost health, shines when healed and beats like a heart when it is nearly empty.
## All bars share one drawn picture, so twenty of them cost a single draw.

const FRAME := Rect2(0, 0, 200, 24)
const FILL := Rect2(0, 48, 200, 24)
const TUBE := Rect2(5, 53, 190, 14)       # the same without its soft edge
const GLASS := Rect2(0, 96, 200, 24)
const GLOW := Rect2(0, 144, 232, 56)
const HEART := Rect2(200, 0, 56, 56)
const SHIELD := Rect2(200, 56, 56, 56)
const BOLT := Rect2(200, 112, 28, 28)
const STAR := Rect2(228, 112, 28, 28)
const INSET := 4.5        # from the edge of the frame to the health inside, in picture pixels
const OK := Color(0.36, 0.93, 0.34)
const LOW := Color(1.0, 0.27, 0.22)
const ENERGY := Color(0.25, 0.82, 1.0)
const TIRED := Color(1.0, 0.5, 0.2)

static var _tex: ImageTexture
var hp := 1.0           # shown health, 0..1
var trail := 1.0        # the pale part that follows it down
var hit := 0.0          # 1 at the moment of a hit, then falling
var heal := 0.0
var _wait := 0.0
var _t := randf() * 5.0

## Call once a frame with the real health.
func update(now: float, dt: float) -> void:
	_t += dt
	if now < hp - 0.001:
		hit = 1.0
		_wait = 0.35
		hp = now           # losses show at once, the trail tells how much it was
	elif now > hp + 0.001:
		if heal < 0.3: heal = 1.0
		hp = move_toward(hp, now, dt * 0.9)
	hit = maxf(0.0, hit - dt * 3.2)
	heal = maxf(0.0, heal - dt * 1.5)
	_wait -= dt
	if trail < hp: trail = hp
	elif _wait <= 0.0: trail = move_toward(trail, hp, dt * 0.8)

## A new life starts full, without any show.
func reset(now: float) -> void:
	hp = now; trail = now; hit = 0.0; heal = 0.0; _wait = 0.0

func colour(mine: bool, team: Color) -> Color:
	if not mine: return team
	return Color(1.0, 0.8, 0.2).lerp(OK, clampf((hp - 0.5) * 3.0, 0, 1)) if hp > 0.3 else LOW

## `mid` is the middle of the bar on the screen, `w` its width. `flags` are those of the snapshot.
func draw(c: CanvasItem, mid: Vector2, w: float, mine: bool, team: Color, flags: int) -> void:
	var tex := texture()
	var k := w / FRAME.size.x * (1.0 + 0.22 * hit * hit)
	mid += Vector2(sin(_t * 70.0), cos(_t * 57.0)) * hit * hit * 3.5 * w / 90.0
	var tint := colour(mine, team)
	var low := hp <= 0.3 and hp > 0.0
	var beat := pow(maxf(0.0, sin(_t * 9.0)), 3.0) if low else 0.0
	var glow := Color(0, 0, 0, 0)
	if flags & 8: glow = Color.from_hsv(fmod(_t * 0.8, 1.0), 0.6, 1.0, 0.95)      # invincible
	elif flags & 4: glow = Color(0.35, 0.65, 1.0, 0.95)                             # shield
	elif heal > 0.0: glow = Color(0.5, 1.0, 0.45, heal)
	elif low: glow = Color(1.0, 0.2, 0.15, 0.25 + 0.65 * beat)
	if glow.a > 0.0: _put(c, tex, GLOW, mid, k, glow)
	_put(c, tex, FRAME, mid, k, Color.WHITE)
	_part(c, tex, mid, k, hp, trail, Color(1.0, 0.95, 0.75) if _wait > 0.0 else Color(1.0, 0.62, 0.25))
	_part(c, tex, mid, k, 0.0, hp, tint.lerp(Color.WHITE, maxf(hit * hit * 0.85, heal * 0.45)))
	_put(c, tex, GLASS, mid, k, Color.WHITE)
	if mine: _put(c, tex, HEART, mid - Vector2(FRAME.size.x / 2 - 2, 0) * k, k * (0.72 + 0.16 * beat + 0.18 * hit), Color.WHITE)
	var x := FRAME.size.x / 2 + (66.0 if mine else 16.0)      # your own has the number there
	for f in [[4, SHIELD, 0.55, Color.WHITE], [8, STAR, 1.1, Color(1, 0.88, 0.25)], [16, BOLT, 1.1, Color(1, 0.88, 0.25)]]:
		if flags & f[0]:
			_put(c, tex, f[1], mid + Vector2(x, 0) * k, k * f[2], f[3])
			x += 32.0

## The energy of the player below the health: `warn` (1 to 0) shakes it. The mark is what lifting someone takes.
static func draw_energy(c: CanvasItem, mid: Vector2, w: float, now: float, tired: bool, need: float, warn: float) -> void:
	var h := w * 0.06
	mid.x += sin(warn * 40.0) * warn * w * 0.05
	var tint := TIRED.lerp(Color.WHITE, 0.35 + 0.35 * sin(Time.get_ticks_msec() * 0.012)) if tired or warn > 0.0 else ENERGY
	var whole := Rect2(mid - Vector2(w, h) / 2, Vector2(w, h))
	var edge := w * 0.016
	# All of it from the one picture, so that it is drawn together with the health bars.
	c.draw_texture_rect_region(texture(), whole.grow(edge), TUBE, Color(0.12, 0.09, 0.2))
	if w * now > 1.0: c.draw_texture_rect_region(texture(), Rect2(whole.position, Vector2(w * now, h)), Rect2(TUBE.position, Vector2(TUBE.size.x * now, TUBE.size.y)), tint.lightened(0.15))
	c.draw_texture_rect_region(texture(), Rect2(whole.position + Vector2(w * need - edge / 2, 0), Vector2(maxf(1.0, edge), h)), Rect2(FILL.get_center() - Vector2(2, 6), Vector2(4, 4)), Color(0.05, 0.03, 0.1, 0.8))
	c.draw_texture_rect_region(texture(), Rect2(Vector2(whole.position.x - h * 1.9, mid.y - h * 1.5), Vector2.ONE * h * 3.0), BOLT, tint.lightened(0.3))

func _put(c: CanvasItem, tex: Texture2D, r: Rect2, mid: Vector2, k: float, col: Color) -> void:
	c.draw_texture_rect_region(tex, Rect2(mid - r.size * k / 2, r.size * k), r, col)

func _part(c: CanvasItem, tex: Texture2D, mid: Vector2, k: float, from: float, to: float, col: Color) -> void:
	if to - from < 0.002: return
	var room := FRAME.size.x - INSET * 2
	var x0 := INSET + room * from
	var wide := room * (to - from)
	c.draw_texture_rect_region(tex, Rect2(mid + Vector2(x0 - FRAME.size.x / 2, -FRAME.size.y / 2) * k, Vector2(wide, FRAME.size.y) * k), Rect2(FILL.position + Vector2(x0, 0), Vector2(wide, FRAME.size.y)), col)

# ---------------------------------------------------------------- the picture

static func texture() -> ImageTexture:
	if _tex: return _tex
	var im := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var ink := Color(0.09, 0.07, 0.16)
	for y in 24:
		for x in 200:
			var d := _capsule(Vector2(x + 0.5, y + 0.5), FRAME.size, 1.0)
			var v := y / 23.0
			# Frame: ink edge, a light rim, then the dark empty tube.
			var c := ink
			c = c.lerp(Color(0.98, 0.96, 1.0).lerp(Color(0.62, 0.62, 0.78), v), _in(d + 1.5) * (1.0 - _in(d + 3.0)))
			c = c.lerp(Color(0.12, 0.1, 0.2).lerp(Color(0.25, 0.22, 0.36), v), _in(d + 4.0))
			c.a = _in(d)
			im.set_pixel(x, y, c)
			# Health: light on top, darker below, tinted when drawn.
			var i := _capsule(Vector2(x + 0.5, y + 0.5), FRAME.size, 1.0 + INSET)
			var g := lerpf(1.0, 0.62, smoothstep(0.35, 0.95, v))
			im.set_pixel(x, 48 + y, Color(g, g, g, _in(i)))
			# Glass over it: a shine along the top and marks at every quarter.
			var s := _capsule(Vector2(x + 0.5, (y + 0.5 - 6.0) * 4.0), FRAME.size, 8.0) if y >= 6 and y < 12 else 9.0
			var gl := Color(1, 1, 1, 0.5 * _in(s / 2.5) * lerpf(1.0, 0.35, clampf((y - 6) / 5.0, 0, 1)))
			for q in [0.25, 0.5, 0.75]:
				if absf(x - INSET - (200 - INSET * 2) * q) < 1.4 and _in(i) > 0.5: gl = Color(0.05, 0.03, 0.1, 0.45)
			im.set_pixel(x, 96 + y, gl)
	for y in 56:
		for x in 232:
			var d := _capsule(Vector2(x + 0.5 - 16, y + 0.5 - 16), FRAME.size, 0.0)
			im.set_pixel(x, 144 + y, Color(1, 1, 1, pow(clampf(1.0 - d / 15.0, 0, 1), 1.8)))
	for y in 56:
		for x in 56:
			var p := Vector2(x + 0.5 - 28, y + 0.5 - 28)
			_icon(im, 200 + x, y, _heart(p / 25.0) * 25.0, Color(1.0, 0.25, 0.32), p, ink)
			_icon(im, 200 + x, 56 + y, _shield(p / 25.0) * 25.0, Color(0.3, 0.62, 1.0), p, ink)
	var bolt := PackedVector2Array([Vector2(3, -12), Vector2(-8, 2), Vector2(-1, 2), Vector2(-4, 12), Vector2(8, -3), Vector2(1, -3)])
	var star := PackedVector2Array()
	for i in 10: star.append(Vector2.UP.rotated(i * TAU / 10) * (12.0 if i % 2 == 0 else 5.5))
	for y in 28:
		for x in 28:
			for k in 2:
				var body := 0.0
				var edge := 0.0
				for n in 9:       # 3 x 3 samples a pixel for smooth edges
					var p := Vector2(x - 14 + (n % 3 + 0.5) / 3.0, y - 14 + (n / 3 + 0.5) / 3.0)
					if Geometry2D.is_point_in_polygon(p / 0.8, [bolt, star][k]): body += 1.0 / 9
					if Geometry2D.is_point_in_polygon(p / 1.12, [bolt, star][k]): edge += 1.0 / 9
				im.set_pixel(200 + k * 28 + x, 112 + y, Color(ink.lerp(Color.WHITE, body), maxf(edge, body)))
	im.generate_mipmaps()
	_tex = ImageTexture.create_from_image(im)
	return _tex

static func _icon(im: Image, x: int, y: int, d: float, c: Color, p: Vector2, ink: Color) -> void:
	var body := c.lightened(0.25).lerp(c.darkened(0.25), clampf(p.y / 40.0 + 0.5, 0, 1))
	body = body.lerp(Color.WHITE, 0.85 * _in((p - Vector2(-9, -9)).length() - 4.5))
	var o := ink.lerp(Color.WHITE, _in(d + 1.0)).lerp(body, _in(d + 4.0))
	o.a = _in(d - 2.0)
	im.set_pixel(x, y, o)

static func _in(d: float) -> float: return clampf(0.5 - d, 0.0, 1.0)

static func _capsule(p: Vector2, size: Vector2, inset: float) -> float:
	var r := size.y / 2
	var x := clampf(p.x, r, size.x - r)
	return p.distance_to(Vector2(x, r)) - r + inset

static func _heart(p: Vector2) -> float:
	p = Vector2(absf(p.x), 0.72 - p.y) * 0.82
	if p.y + p.x > 1.0: return (p - Vector2(0.25, 0.75)).length() - 0.3536
	var m := 0.5 * maxf(p.x + p.y, 0.0)
	return sqrt(minf((p - Vector2(0, 1)).length_squared(), (p - Vector2(m, m)).length_squared())) * signf(p.x - p.y)

static func _shield(p: Vector2) -> float:
	var x := absf(p.x)
	var half := 0.74 * sqrt(clampf(1.0 - pow(maxf(0.0, p.y + 0.1) / 1.02, 2.0), 0.0, 1.0))
	return maxf(maxf(x - half, p.y - 0.9), -0.8 - p.y + 0.12 * (1.0 - x)) * 0.8
