class_name TouchPad
extends Control
## The joystick of Llama Town: it appears under the finger, anywhere on the left half of the screen,
## and follows a finger that goes far. The right half is for the buttons.
## Works with several fingers, and with the mouse and keyboard on a computer.
const REACH := 74.0     # how far the knob goes from the middle, on a screen 720 high
const KNOB := 31.0
const DEAD := 10.0      # so far the stick does nothing
const SLOWEST := 0.45   # a small push walks, a full push runs
const PRESS := 0.32     # seconds a button shows that it was pressed
## The buttons are layers of these pictures, tinted when drawn: dark glass, a coloured face, a rim, a soft glow.
const ART := {
	"pad_glass": "<defs><radialGradient id='g' cx='50' cy='38' r='56' gradientUnits='userSpaceOnUse'><stop offset='0' stop-color='#2c2550' stop-opacity='.62'/><stop offset='1' stop-color='#0c0820' stop-opacity='.78'/></radialGradient></defs><circle cx='50' cy='50' r='40' fill='url(#g)'/>",
	"pad_face": "<defs><linearGradient id='g' x1='50' y1='10' x2='50' y2='90' gradientUnits='userSpaceOnUse'><stop offset='0' stop-color='#fff'/><stop offset='.5' stop-color='#dcdcdc'/><stop offset='1' stop-color='#9a9a9a'/></linearGradient></defs><circle cx='50' cy='50' r='40' fill='url(#g)'/>",
	"pad_shine": "<defs><linearGradient id='g' x1='50' y1='12' x2='50' y2='50' gradientUnits='userSpaceOnUse'><stop offset='0' stop-color='#fff' stop-opacity='.42'/><stop offset='1' stop-color='#fff' stop-opacity='0'/></linearGradient></defs><ellipse cx='50' cy='32' rx='30' ry='19' fill='url(#g)'/>",
	"pad_rim": "<circle cx='50' cy='50' r='39' fill='none' stroke='#fff' stroke-width='2.6'/>",
	"pad_ring": "<circle cx='50' cy='50' r='46.500' fill='none' stroke='#fff' stroke-width='1.5'/>",
	"pad_glow": "<defs><radialGradient id='g' cx='50' cy='50' r='50' gradientUnits='userSpaceOnUse'><stop offset='.68' stop-color='#fff' stop-opacity='.6'/><stop offset='.82' stop-color='#fff' stop-opacity='.2'/><stop offset='1' stop-color='#fff' stop-opacity='0'/></radialGradient></defs><circle cx='50' cy='50' r='50' fill='url(#g)'/>",
}
const MOUSE := 1000     # takes the place of a finger number
var game: GameView
var _stick := -1
var _origin := Vector2.ZERO
var _finger := Vector2.ZERO
var _press := 0
var _glass := Ui.box(Color(0.075, 0.06, 0.155, 0.62), 14)
var _drawn := []        # what the last picture showed
var _flash := {}
var _buttons: Array = []     # [label, bit, centre, radius, colour, icon]
var touch := false
var _free := {}         # fingers that are not on a button: number -> place
var running := false    # the RUN button is on
var _still := 0.0       # how long you have been standing with it on
var _apart := 0.0       # how far apart two of them were while zooming, 0 = not zooming
var _zooms: Array = []  # [icon, factor, centre], next to the pause button

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	touch = DisplayServer.is_touchscreen_available()

func move_vector() -> Vector2:
	if _stick >= 0: return stick_vector()
	var k := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): k.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): k.x += 1
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): k.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): k.y += 1
	return k.normalized()

## Where the joystick points: nothing near the middle, then from a walk up to full speed.
func stick_vector() -> Vector2:
	var u := minf(size.y / 720.0, size.x / 1000.0)
	var way := (_finger - _origin) / u
	if way.length() < DEAD: return Vector2.ZERO
	return way.normalized() * remap(minf(way.length(), REACH), DEAD, REACH, SLOWEST, 1.0)

func _grab(id: int, at: Vector2) -> void:
	if _stick >= 0 or at.x >= size.x * 0.5 or at.y < size.y * 0.16: return
	_stick = id
	_origin = at
	_finger = at

func _drag(at: Vector2) -> void:
	_finger = at
	var far := REACH * 1.5 * minf(size.y / 720.0, size.x / 1000.0)
	var way := _finger - _origin
	if way.length() > far: _origin += way - way.limit_length(far)
	_origin.x = minf(_origin.x, size.x * 0.5)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: _stick = -1; _free.clear(); _apart = 0.0

## Two free fingers zoom, unless the first one is already steering.
func _pinch(id: int, at: Vector2) -> bool:
	_free[id] = at
	if _free.size() != 2 or (_stick >= 0 and stick_vector() != Vector2.ZERO): return false
	_apart = maxf(1.0, _free.values()[0].distance_to(_free.values()[1]))
	_stick = -1
	return true

func _tap_zoom(at: Vector2) -> bool:
	for z in _zooms:
		if at.distance_to(z[2]) < 30.0: game.zoom_by(z[1]); Sfx.personal("select"); return true
	return false

## The RUN button stays on until it is tapped again, you stand still, or the energy is gone. On a keyboard: hold Shift.
func wants_run() -> bool:
	return running or Input.is_physical_key_pressed(KEY_SHIFT)

func _keep_running(dt: float) -> void:
	_still = 0.0 if move_vector().length() > 0.5 else _still + dt
	var p := game.pred.me
	if _still > 0.4 or p.tired or not p.can_dodge or p.state == SimPlayer.St.DEAD or p.state == SimPlayer.St.HELD: running = false

func take_press() -> int:
	var p := _press
	_press = 0
	return p

func _safe() -> Rect2:
	# Keep clear of notches and rounded corners.
	var r := Rect2(Vector2.ZERO, size)
	if OS.has_feature("mobile"):
		var s := Rect2(DisplayServer.get_display_safe_area())
		var w := Vector2(DisplayServer.window_get_size())
		if s.size.x > 0 and w.x > 0:
			var k := size / w
			r = Rect2(s.position * k, s.size * k)
	return r

func _refresh() -> void:
	var s := game.latest()
	if not s: return
	var item := s.item[game.me]
	var holding := s.hold[game.me] >= 0
	const RED := Color(1.0, 0.29, 0.31)
	const ORANGE := Color(1.0, 0.62, 0.16)
	const BLUE := Color(0.27, 0.68, 1.0)
	const GREEN := Color(0.27, 0.88, 0.54)
	const PURPLE := Color(0.72, 0.5, 1.0)
	const GREY := Color(0.72, 0.74, 0.84)
	var set_: Array = [["PUNCH", 1, RED], ["KICK", 2, ORANGE], ["GRAB", 4, BLUE], ["DODGE", 64, PURPLE]]
	if holding: set_ = [["THROW", 8, RED], ["DROP", 16, GREY], null, null]
	elif item > 0:
		var d := Defs.item(item)
		match d.kind:
			ItemDef.Kind.MELEE: set_ = [["SMASH" if item != 18 else "PUNCH", 1, RED], ["KICK", 2, ORANGE] if item == 18 else null, ["THROW", 8, BLUE], ["DROP", 16, GREY]]
			ItemDef.Kind.CONSUME: set_ = [["USE", 8, GREEN], ["DROP", 16, GREY], null, ["DODGE", 64, PURPLE]]
			ItemDef.Kind.LAUNCHER: set_ = [["FIRE", 8, RED], ["DROP", 16, GREY], null, null]
			ItemDef.Kind.TEAM_HEAL: set_ = [["HEAL", 8, GREEN], ["DROP", 16, GREY], null, ["DODGE", 64, PURPLE]]
			_: set_ = [["THROW", 8, RED], ["DROP", 16, GREY], null, null if d.heavy else ["DODGE", 64, PURPLE]]
	var r := _safe()
	var u := minf(size.y / 720.0, size.x / 1000.0)
	_zooms = [["minus", 1.12, r.position + Vector2(130, 50)], ["plus", 1.0 / 1.12, r.position + Vector2(190, 50)]]
	# One big button under the thumb, the others on an arc around it.
	var c := r.end - Vector2(134, 130) * u
	var spots := [[c, 78], [c + Vector2(-160, 28) * u, 52], [c + Vector2(-128, -98) * u, 52], [c + Vector2(-12, -162) * u, 52]]
	_buttons = []
	for i in 4:
		if set_[i]: _buttons.append([set_[i][0], set_[i][1], spots[i][0], spots[i][1] * u, set_[i][2], set_[i][0].to_lower()])
	_buttons.append(["JUMP", 32, c + Vector2(-272, -40) * u, 52 * u, GREEN, "jump"])
	if not holding and (item <= 0 or not Defs.item(item).heavy): _buttons.append(["RUN", Defs.B_RUN, c + Vector2(-236, -152) * u, 52 * u, HealthBar.ENERGY, "run"])

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and not e.pressed:
		_free.erase(e.index)
		if _free.size() < 2: _apart = 0.0
	# Letting go always counts, also when a menu has just covered the game.
	if e is InputEventScreenTouch and not e.pressed and e.index == _stick: _stick = -1
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and _stick == MOUSE: _stick = -1
	if not game or not is_visible_in_tree(): return
	if e is InputEventScreenTouch:
		touch = true
		if e.pressed:
			if _tap_zoom(e.position) or e.position.y < size.y * 0.16: return
			for b in _buttons:
				if e.position.distance_to(b[2]) < b[3] * 1.2:
					_flash[b[1]] = PRESS
					if b[1] == Defs.B_RUN: running = not running and not game.pred.me.tired; _still = 0.0
					else: _press |= b[1]
					return
			if not _pinch(e.index, e.position): _grab(e.index, e.position)
	elif e is InputEventScreenDrag and _apart > 0.0 and _free.has(e.index):
		_free[e.index] = e.position
		var now := maxf(1.0, _free.values()[0].distance_to(_free.values()[1]))
		game.zoom_by(_apart / now)
		_apart = now
	elif e is InputEventScreenDrag and e.index == _stick: _drag(e.position)
	elif e is InputEventMouseMotion and _stick == MOUSE: _drag(e.position)

## The mouse leads the joystick too, unless a button or menu took the click. Touches also arrive
## here as made-up mouse events, which are left out.
func _unhandled_input(e: InputEvent) -> void:
	if not game or not is_visible_in_tree(): return
	if e is InputEventMagnifyGesture: game.zoom_by(1.0 / clampf(e.factor, 0.5, 2.0)); return
	if not e is InputEventMouseButton or not e.pressed or e.device == InputEvent.DEVICE_ID_EMULATION: return
	match e.button_index:
		MOUSE_BUTTON_LEFT: if not _tap_zoom(e.position): _grab(MOUSE, e.position)
		MOUSE_BUTTON_WHEEL_UP: game.zoom_by(pow(0.93, clampf(e.factor, 0.1, 1.5) if e.factor > 0.0 else 1.0))
		MOUSE_BUTTON_WHEEL_DOWN: game.zoom_by(pow(0.93, -clampf(e.factor, 0.1, 1.5) if e.factor > 0.0 else -1.0))

func _process(dt: float) -> void:
	for k in _flash.keys():
		_flash[k] -= dt
		if _flash[k] <= 0.0: _flash.erase(k)
	if game.pred: _keep_running(dt)
	_refresh()
	var p := game.pred.me if game.pred else null
	var now := [touch, _flash.duplicate(), _stick, _finger, _origin, size, _buttons, _zooms, Settings.data.zoom, running, p.tired if p else false, roundi(p.energy * 60.0) if p else 0]
	if now != _drawn: _drawn = now; queue_redraw()     # only when something looks different

func _draw() -> void:
	if size.y < 50.0: return
	var u := minf(size.y / 720.0, size.x / 1000.0)
	if _stick >= 0 or touch: _draw_stick(u)
	for z in _zooms: draw_style_box(_glass, Rect2(z[2] - Vector2(26, 26), Vector2(52, 52)))
	for z in _zooms:
		var full: bool = Settings.data.zoom >= GameView.ZOOM_MAX if z[1] > 1.0 else Settings.data.zoom <= GameView.ZOOM_MIN
		_put(z[0], Rect2(z[2] - Vector2(12, 12), Vector2(24, 24)), Color(1, 1, 1, 0.35 if full else 1.0))
	if not touch:
		draw_string_outline(Ui.font(), Vector2(20, size.y - 16) , "WASD or drag on the left to move   J punch   K kick   L grab   I throw/use   O drop   Space jump   hold Shift to run   Q dodge   Scroll zoom", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.6))
		draw_string(Ui.font(), Vector2(20, size.y - 16), "WASD or drag on the left to move   J punch   K kick   L grab   I throw/use   O drop   Space jump   hold Shift to run   Q dodge   Scroll zoom", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.85))
		return
	for i in _buttons.size(): _draw_button(_buttons[i], i == 0, u)
	for i in _buttons.size(): _label(_buttons[i], i == 0, u)

## All pictures of the pad on one sheet, so that the graphics card gets them in one go.
static var _sheet: ImageTexture
static var _place := {}        # name -> where it is on the sheet
static func sheet() -> ImageTexture:
	if _sheet: return _sheet
	var im := Image.create(1024, 1024, false, Image.FORMAT_RGBA8)
	var at := Vector2i(10, 10)
	var names: Array = ART.keys() + ["plus", "minus", "punch", "kick", "grab", "dodge", "run", "jump", "throw", "drop", "smash", "use", "fire", "heal"]
	for n: String in names:
		var p := Icons.image("<svg xmlns='http://www.w3.org/2000/svg' width='100' height='100' viewBox='0 0 100 100'>%s</svg>" % ART[n], 3.0) if ART.has(n) else Icons.image(Icons.line(n), 4.0)
		if at.x + p.get_width() > 1014 or (n == "plus"): at = Vector2i(10, at.y + (320 if ART.has(n) or n == "plus" else 112))
		im.blit_rect(p, Rect2i(Vector2i.ZERO, p.get_size()), at)
		_place[n] = Rect2(at, p.get_size())
		at.x += p.get_width() + 16
	im.generate_mipmaps()
	_sheet = ImageTexture.create_from_image(im)
	return _sheet

func _put(n: String, where: Rect2, c := Color.WHITE) -> void:
	draw_texture_rect_region(sheet(), where, _place[n], c)

## A picture of ART around `at`; its circle of 40 in 50 gets the radius `rad`.
func _art(n: String, at: Vector2, rad: float, c := Color.WHITE) -> void:
	var half := Vector2.ONE * rad * 1.25
	_put(n, Rect2(at - half, half * 2.0), c)

## The main button is filled with its colour, the others are dark glass with a coloured rim. Pressed, a button
## lights up, gives way and sends out a ring.
func _draw_button(b: Array, main: bool, u: float) -> void:
	var at: Vector2 = b[2]
	var tint: Color = b[4]
	var hit: float = _flash.get(b[1], 0.0) / PRESS     # 1 at the moment of the press, then down to 0
	var rad: float = b[3] * (1.0 - 0.1 * sin(PI * sqrt(hit)))
	_art("pad_glow", at + Vector2(0, 5) * u, rad, Color(0, 0, 0, 0.55))
	if main:
		_art("pad_glow", at, rad * 1.04, Color(tint, 0.6 + 0.4 * hit))
		_art("pad_face", at, rad, Color(tint.lightened(0.35 * hit), 0.93))
		_art("pad_shine", at, rad)
		_art("pad_rim", at, rad, Color(1, 1, 1, 0.75))
	else:
		_art("pad_glass", at, rad)
		if hit > 0.0: _art("pad_face", at, rad, Color(tint, 0.85 * hit))
		_art("pad_rim", at, rad, Color(tint.lerp(Color.WHITE, hit), 0.95))
	if b[1] == Defs.B_RUN: _draw_energy(at, rad, u)
	if hit > 0.0: _art("pad_ring", at, b[3] * (1.0 + 0.45 * (1.0 - hit)), Color(tint.lightened(0.4), hit))
	# The picture, with its name in small letters below.
	var wide: float = rad * 0.98
	var up := Vector2(0, -rad * 0.17)
	_put(b[5], Rect2(at + up - Vector2.ONE * wide / 2.0, Vector2.ONE * wide))

## The names come last, all at once.
func _label(b: Array, main: bool, u: float) -> void:
	var at: Vector2 = b[2]
	var rad: float = b[3] * (1.0 - 0.1 * sin(PI * sqrt(_flash.get(b[1], 0.0) / PRESS)))
	var fs := int((19 if main else 14) * u)
	var w := Ui.font().get_string_size(b[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(Ui.font(), at + Vector2(-w / 2.0, rad * (0.64 if main else 0.68)), b[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95))

## The rim of the RUN button is the energy that is left. While running the button glows.
func _draw_energy(at: Vector2, rad: float, u: float) -> void:
	var p := game.pred.me
	var c := HealthBar.TIRED if p.tired else HealthBar.ENERGY
	if running: _art("pad_glow", at, rad * 1.08, Color(c, 0.9)); _art("pad_face", at, rad * 0.94, Color(c, 0.55))
	draw_arc(at, rad * 0.975, 0.0, TAU, 40, Color(0.05, 0.03, 0.12, 0.85), 7.0 * u, true)
	if p.energy > 0.01: draw_arc(at, rad * 0.975, -PI / 2.0, -PI / 2.0 + TAU * p.energy, 40, c, 5.0 * u, true)

## The joystick. While no finger is on it, a faint one shows where a thumb would rest.
func _draw_stick(u: float) -> void:
	var held := _stick >= 0
	var r := _safe()
	var at := _origin if held else Vector2(r.position.x + 170.0 * u, r.end.y - 160.0 * u)
	var seen := 1.0 if held else 0.5
	var rad := (REACH + 14.0) * u
	var push := stick_vector() if held else Vector2.ZERO
	_art("pad_glass", at, rad, Color(1, 1, 1, 0.75 * seen))
	_art("pad_rim", at, rad, Color(1, 1, 1, 0.42 * seen))
	for i in 4:
		var way := Vector2.UP.rotated(i * PI / 2.0)
		var tip := at + way * (REACH - 1.0) * u
		var side := way.orthogonal() * 7.0 * u
		draw_polyline([tip - way * 7.0 * u + side, tip, tip - way * 7.0 * u - side], Color(1, 1, 1, (0.35 + 0.6 * maxf(0.0, push.dot(way))) * seen), 3.0 * u, true)
	# A bright arc on the rim shows where you are going; it grows with the speed.
	if push != Vector2.ZERO:
		var wide := 0.25 + 0.4 * push.length()
		draw_arc(at, rad * 0.975, push.angle() - wide, push.angle() + wide, 20, Ui.GOLD, 5.0 * u, true)
	var knob := at + ((_finger - _origin).limit_length(REACH * u) if held else Vector2.ZERO)
	_art("pad_glow", knob + Vector2(0, 4) * u, KNOB * u, Color(0, 0, 0, 0.55 * seen))
	if push != Vector2.ZERO: _art("pad_glow", knob, KNOB * 1.1 * u, Color(Ui.GOLD, 0.7))
	_art("pad_face", knob, KNOB * u, Color(1, 1, 1, 0.95 * seen))
	_art("pad_rim", knob, KNOB * u, Color(Ui.GOLD if held else Color.WHITE, seen))
