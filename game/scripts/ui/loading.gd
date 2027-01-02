class_name Loading
extends CanvasLayer
## What is on the screen between START and the countdown: the arena as a picture, a llama that runs along the bar, and a hint.
## It only draws. App does the work in small pieces and tells it how far it is, so that the llama never stops for long.
## Browsers prepare the graphics in pieces that cannot be made smaller. There the page itself draws the same picture, because
## it goes on moving meanwhile: crazyLoad in web/shell.html.
const LAYER := 15          # over the match and the menus, under the messages
const LEAST := 1.0         # seconds; anything shorter is only a flicker
const LEAVE := 0.4
const TIPS := ["A jump costs 20% energy, a dodge 30%. Running empties it in a second!", "Grab somebody, then throw them off the upper floor.", "Poop in the face: nobody can see where you are.",
	"A hit knocks the weapon out of your hands.", "Red circles are a warning. Run!", "Carried? After 3 seconds you can wriggle free: mash the buttons.", "Fell through the ice? Swim to the edge within 1.5 seconds, or you freeze!", "Whoever falls to a trap gives the other team a point.", "Quicksand: keep moving, or it drags you to the middle and swallows you.", "Throwing somebody takes 60% of your energy.",
	"Your attack ends your spawn protection.", "Kicks are slow, but they push far.", "Items wait on the second floor too."]
var progress := 0.0        # 0 to 1, what is done
var shown := 0.0           # what the bar shows: it follows smoothly
var age := 0.0
var waiting := false       # done here, the others are not
var _gone := -1.0
var _step := 0.0           # of the llama
var _tip := randi() % TIPS.size()
var _title := "GET READY!"
var _sub := ""
var _picture: Texture2D
var _paper := Control.new()
var _dust: Array = []      # [x, age]
var _page := on_page()
var _told := ""

static func on_page() -> bool:
	return OS.has_feature("web") and JavaScriptBridge.eval("typeof crazyLoad") == "object"

## The page shows its picture from the first moment, until the menu has been drawn.
static func page_done() -> void:
	if on_page(): JavaScriptBridge.eval("crazyLoad.leave()")

func _init() -> void:
	layer = LAYER
	_paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_paper.mouse_filter = Control.MOUSE_FILTER_STOP       # nothing below can be pressed
	_paper.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_paper.draw.connect(_draw_all)
	_paper.visible = not _page
	add_child(_paper)

func arena(index: int, sub: String) -> void:
	_title = Defs.ARENAS[index].to_upper()
	_sub = sub
	_picture = Pictures.take("res://ui/arena_%d.webp" % index, false, false)
	if _page and _told == "":
		var picture := "data:image/webp;base64," + Marshalls.raw_to_base64(FileAccess.get_file_as_bytes("res://ui/arena_%d.webp" % index))
		JavaScriptBridge.eval("crazyLoad.show(%s, %s, %s, %s)" % [JSON.stringify(_title), JSON.stringify(_sub), JSON.stringify(picture), JSON.stringify(TIPS)])
		_told = "shown"

func _words() -> String:
	return "Waiting for the others" if waiting else "Loading  %d%%" % roundi(shown * 100.0)

## Fades away and removes itself.
func leave() -> void:
	if _gone < 0.0: _gone = 0.0
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _page: page_done()

func _process(dt: float) -> void:
	# After a hitch everything goes on where it was instead of jumping ahead.
	dt = minf(dt, 0.05)
	age += dt
	shown = move_toward(shown, progress, dt * maxf(0.25, (progress - shown) * 6.0))
	if _page:
		if _gone >= 0.0: queue_free(); return
		shown = progress      # the page slides there by itself
		if _words() != _told:
			_told = _words()
			JavaScriptBridge.eval("crazyLoad.progress(%f, %s)" % [shown, JSON.stringify(_told)])
		return
	_step += dt
	for d in _dust: d[1] += dt
	if not _dust.is_empty() and _dust[0][1] > 0.5: _dust.pop_front()
	if fmod(_step, 0.13) < dt: _dust.append([shown, 0.0])
	if _gone >= 0.0:
		_gone += dt
		_paper.modulate.a = 1.0 - clampf(_gone / LEAVE, 0.0, 1.0)
		if _gone > LEAVE: queue_free()
	_paper.queue_redraw()

func _draw_all() -> void:
	var s := _paper.size
	if s.y < 50.0: return
	var u := minf(s.y / 720.0, s.x / 1000.0)
	var mid := s.x / 2
	# Dusk, with slow slanted bands.
	_paper.draw_polygon([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)], [Color("#1c1046"), Color("#3a1668"), Color("#ff8a45"), Color("#a5307e")])
	var wide := 190.0 * u
	for k in ceili(s.x / wide / 2.0) + 4:
		var x := (k - 2) * wide * 2.0 + fmod(age * 34.0 * u, wide * 2.0)
		_paper.draw_colored_polygon([Vector2(x + s.y * 0.45, 0), Vector2(x + wide + s.y * 0.45, 0), Vector2(x + wide, s.y), Vector2(x, s.y)], Color(1, 1, 1, 0.045))
	# The arena as a photograph that sways a little.
	if _picture:
		var half := Vector2(200, 120) * 1.18 * u
		var pop := 1.0 - exp(-9.0 * age) * cos(age * 14.0)
		_paper.draw_set_transform(Vector2(mid, 232 * u + sin(age * 1.7) * 5.0 * u), deg_to_rad(-2.2 + sin(age * 1.2) * 1.2), Vector2.ONE * lerpf(0.85, 1.0, pop))
		_paper.draw_style_box(Ui.box(Color(0, 0, 0, 0.35), ceili(20 * u)), Rect2(-half - Vector2(2, -4) * u, half * 2.0 + Vector2(18, 16) * u))
		_paper.draw_style_box(Ui.box(Color.WHITE, ceili(16 * u)), Rect2(-half - Vector2.ONE * 9 * u, half * 2.0 + Vector2.ONE * 18 * u))
		_paper.draw_texture_rect(_picture, Rect2(-half, half * 2.0), false)
		_paper.draw_set_transform(Vector2.ZERO)
	_say(Ui.head(), Vector2(mid, 446 * u), _title, 52 * u, Ui.GOLD)
	if _sub != "": _say(Ui.font(), Vector2(mid, 478 * u), _sub, 20 * u, Color.WHITE)
	_bar(Rect2(mid - 310 * u, 580 * u, 620 * u, 18 * u), u)
	var dots := ".".repeat(1 + int(age * 2.5) % 3)
	_say(Ui.font(), Vector2(mid, 628 * u), _words() + (dots if waiting else ""), 18 * u, Color.WHITE)
	# A new hint every few seconds, sliding in.
	var turn := age / 4.0
	var tip: String = TIPS[(_tip + int(turn)) % TIPS.size()]
	var fresh := clampf(fmod(turn, 1.0) * 4.0 * 4.0, 0.0, 1.0)
	_say(Ui.body(), Vector2(mid + (1.0 - fresh) * 26.0 * u, 668 * u), tip, 18 * u, Color(1, 1, 1, 0.85 * fresh))

func _bar(r: Rect2, u: float) -> void:
	_paper.draw_style_box(Ui.box(Color(0.06, 0.03, 0.14, 0.72), ceili(r.size.y)), r.grow(5 * u))
	var full := Rect2(r.position, Vector2(maxf(r.size.y, r.size.x * shown), r.size.y))
	_paper.draw_style_box(Ui.box(Ui.GOLD, ceili(r.size.y)), full)
	# Light stripes wander through it.
	var x := full.position.x + fmod(age * 40.0, 28.0) * u
	while x < full.end.x - 22 * u:
		_paper.draw_colored_polygon([Vector2(x + 9 * u, r.position.y + 2 * u), Vector2(x + 19 * u, r.position.y + 2 * u), Vector2(x + 11 * u, r.end.y - 2 * u), Vector2(x + 1 * u, r.end.y - 2 * u)], Color(1, 1, 1, 0.4))
		x += 28 * u
	for d in _dust:
		var k: float = d[1] / 0.5
		_paper.draw_circle(Vector2(r.position.x + r.size.x * d[0] - (16 + 26 * k) * u, r.position.y - (6 + 12 * k) * u), (3 + 7 * k) * u, Color(1, 1, 1, 0.5 * (1.0 - k)))
	_llama(Vector2(r.position.x + r.size.x * shown, r.position.y - 5 * u), 1.05 * u)

## A running llama. `at` is the ground below it.
func _llama(at: Vector2, k: float) -> void:
	var run := _step * 15.0
	var hop := absf(sin(run)) * 9.0
	var ink := Color(0.13, 0.08, 0.2)
	var wool := Color(1.0, 0.98, 0.95)
	var skin := Color("#e9c9a4")
	_paper.draw_set_transform(at, 0.0, Vector2(k, k * 0.28))
	_paper.draw_circle(Vector2.ZERO, 30.0 - hop, Color(0, 0, 0, 0.28))
	_paper.draw_set_transform(at + Vector2(0, -hop * k), sin(run * 2.0) * 0.05, Vector2(k, k))
	var parts: Array = []       # [from, to, width, colour]: round strokes, first all outlines, then the fill
	for l in [[-15, 0.0], [-9, 2.2], [11, 3.3], [17, 1.1]]:
		var swing := sin(run + l[1])
		var knee := Vector2(l[0] + swing * 7.0, -13)
		var foot := Vector2(l[0] + swing * 14.0, -1.0 - maxf(0.0, cos(run + l[1])) * 9.0)
		parts.append([Vector2(l[0], -24), knee, 7.0, wool])
		parts.append([knee, foot, 6.0, skin])
	var nod := sin(run * 2.0 - 0.8) * 2.0
	parts.append([Vector2(-26, -37), Vector2(-33, -42 + nod), 9.0, wool])                   # tail
	parts.append([Vector2(-15, -32), Vector2(13, -32), 27.0, wool])                          # body
	parts.append([Vector2(17, -36), Vector2(25, -64 + nod), 14.0, wool])                     # neck
	parts.append([Vector2(21, -74 + nod), Vector2(18, -87 + nod), 5.5, wool])                # ears
	parts.append([Vector2(28, -74 + nod), Vector2(29, -88 + nod), 5.5, wool])
	parts.append([Vector2(25, -69 + nod), Vector2(29, -68 + nod), 18.0, wool])               # head
	parts.append([Vector2(34, -65 + nod), Vector2(40, -64 + nod), 11.0, skin])               # snout
	for p in parts: _stroke(p[0], p[1], p[2] + 5.0, ink)
	for p in parts: _stroke(p[0], p[1], p[2], p[3])
	for w in [[-18, -41, 8], [-5, -44, 9], [8, -42, 8]]: _paper.draw_circle(Vector2(w[0], w[1]), w[2], wool)
	_stroke(Vector2(14, -49 + nod * 0.5), Vector2(28, -47 + nod * 0.5), 6.0, Color("#e8323c"))    # scarf, its end in the wind
	_stroke(Vector2(14, -48 + nod * 0.5), Vector2(1, -52 + sin(run * 1.5) * 5.0), 5.0, Color("#e8323c"))
	_paper.draw_circle(Vector2(29, -71 + nod), 4.6, Color.WHITE)
	_paper.draw_circle(Vector2(30.6, -71 + nod), 2.6, ink)
	_stroke(Vector2(24, -78 + nod), Vector2(33, -75.5 + nod), 2.4, ink)                       # an angry brow
	_paper.draw_circle(Vector2(41.5, -66 + nod), 1.3, ink)
	_paper.draw_set_transform(Vector2.ZERO)

func _stroke(a: Vector2, b: Vector2, w: float, c: Color) -> void:
	_paper.draw_line(a, b, c, w, true)
	_paper.draw_circle(a, w / 2, c, true, -1.0, true)
	_paper.draw_circle(b, w / 2, c, true, -1.0, true)

func _say(f: Font, at: Vector2, text: String, fs: float, c: Color) -> void:
	var n := maxi(8, int(fs))
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	at.x -= w / 2
	_paper.draw_string_outline(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, maxi(3, n / 4), Color(0.1, 0.05, 0.2, 0.55 * c.a))
	_paper.draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, c)
