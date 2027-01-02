class_name PadEditor
extends Control
## Here the player arranges the controls of a match: drag them, and set their size and opacity, one by one or all together.
## Every change is saved at once, so a match that ends meanwhile loses nothing.
signal closed
const NAMES := {"": "ALL BUTTONS", "punch": "PUNCH", "kick": "KICK", "grab": "GRAB", "dodge": "DODGE", "jump": "JUMP", "run": "RUN", "stick": "JOYSTICK"}
var pad := TouchPad.new()       # without a game: only the picture
var picked := ""                # the chosen control, "" = all
var _marks := Control.new()
var _panel: PanelContainer
var _title: Label
var _sliders := {}              # "size" and "opacity" -> [slider, label]
var _reset: Button
var _held := Vector2.INF        # from the finger to the middle of what it drags
var _from := {}                 # everything as it was when all were chosen, so that resizing all keeps their differences
var _undo := {}                 # what Reset threw away

func _ready() -> void:
	top_level = true            # outside the margins of the screen
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(pad)
	pad.touch = true
	_marks.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_marks.mouse_filter = MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_title = Ui.label("", 20, Color.WHITE, true)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.custom_minimum_size.x = 150
	_reset = Ui.button("Reset", Ui.GLASS, reset, 18, 92, "", "back")
	var fields := []
	for k in ["size", "opacity"]:
		var h := HSlider.new()
		h.name = k.capitalize()
		h.min_value = TouchPad.SMALLEST if k == "size" else TouchPad.FAINTEST
		h.max_value = TouchPad.LARGEST if k == "size" else 1.0
		h.step = 0.05
		h.custom_minimum_size = Vector2(200, 40)
		h.value_changed.connect(change.bind(k))
		h.drag_ended.connect(func(_c): Settings.save_all(); _make_room())
		var l := Ui.label("", 15, Ui.MUTED)
		_sliders[k] = [h, l]
		fields.append(Ui.grow(Ui.col([l, h], 0)))
	var top := Ui.row([Ui.square("back", step.bind(-1), "select"), Ui.grow(_title), Ui.square("next", step.bind(1), "select"), _reset, Ui.primary("DONE", close, "check", 20)], 8)
	var hint := "Drag to move. Tap one to change only that one." + ("" if DisplayServer.is_touchscreen_available() else " They appear on touch screens.")
	_panel = Ui.panel(Ui.col([top, Ui.row(fields, 20), Ui.label(hint, 14, Ui.MUTED, true)], 4))
	var s: StyleBoxFlat = Ui.box(Color(Ui.PANEL, 0.9), 20, Ui.LINE, 12, 16)
	_panel.add_theme_stylebox_override("panel", s)
	add_child(_panel)
	resized.connect(_make_room)
	pick("")
	_make_room.call_deferred()

func close() -> void:
	if is_queued_for_deletion(): return
	Settings.save_all()
	closed.emit()
	queue_free()

func pick(n: String) -> void:
	picked = n
	_from = {}
	for k in TouchPad.PLACES: _from[k] = TouchPad.chosen(k).duplicate()
	_show()

func step(by: int) -> void:
	pick(NAMES.keys()[posmod(NAMES.keys().find(picked) + by, NAMES.size())])

## Size or opacity of the chosen control; for all of them the average.
func value(what: String, of: Dictionary) -> float:
	var at := 2 if what == "size" else 3
	if picked != "": return of[picked][at]
	var sum := 0.0
	for k in of: sum += of[k][at]
	return sum / of.size()

func change(v: float, what: String) -> void:
	var pads: Dictionary = Settings.data.pad
	for k in TouchPad.PLACES:
		if picked != "" and k != picked: continue
		var c: Array = TouchPad.chosen(k).duplicate()
		if what == "opacity": c[3] = v
		elif picked != "": c[2] = v
		else:
			# All together grow away from their corner, so that they do not run into each other.
			var by := v / value("size", _from)
			c[0] = _from[k][0] * by
			c[1] = _from[k][1] * by
			c[2] = clampf(_from[k][2] * by, TouchPad.SMALLEST, TouchPad.LARGEST)
		pads[k] = c
	_changed()

func reset() -> void:
	var was := _undo
	_undo = {} if was else Settings.data.pad
	Settings.data.pad = was
	Settings.save_all()
	pick("")
	_reset.text = "Undo" if _undo else "Reset"
	_make_room()

func _changed() -> void:
	_undo = {}
	_reset.text = "Reset"
	_show()

func _show() -> void:
	_title.text = NAMES[picked]
	var now := {}
	for k in TouchPad.PLACES: now[k] = TouchPad.chosen(k)
	for k in _sliders:
		var v := value(k, now)
		if not is_equal_approx(_sliders[k][0].value, v): _sliders[k][0].set_value_no_signal(v)
		_sliders[k][1].text = "%s  %d%%" % [k.capitalize(), roundi(v * 100.0)]
	_marks.queue_redraw()

## The control under the finger, the nearest if there are several.
func at(p: Vector2) -> String:
	var best := ""
	var near := 1.15
	for k in TouchPad.PLACES:
		var s := pad.spot(k)
		var far: float = p.distance_to(s[0]) / s[1]
		if far < near: near = far; best = k
	return best

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			pick(at(e.position))
			if picked != "": _held = pad.spot(picked)[0] - e.position; Sfx.personal("select")
		elif _held != Vector2.INF:
			_held = Vector2.INF
			pick(picked)
			Settings.save_all()
			_make_room()
		_panel.modulate.a = 1.0
	elif e is InputEventMouseMotion and _held != Vector2.INF:
		pad.put(picked, e.position + _held)
		_panel.modulate.a = 0.25
		_changed()

## Controls that lie on each other.
func clashes() -> Array:
	var out := []
	for k in TouchPad.PLACES: for o in TouchPad.PLACES:
		if k != o and pad.spot(k)[0].distance_to(pad.spot(o)[0]) < (pad.spot(k)[1] + pad.spot(o)[1]) * 0.97: out.append(k); break
	return out

## The panel stands at the top or at the bottom, wherever it covers less.
func _make_room() -> void:
	_panel.reset_size()
	var x := (size.x - _panel.size.x) / 2.0
	var best := INF
	for y: float in [14.0, size.y - _panel.size.y - 14.0]:
		var r := Rect2(Vector2(x, y), _panel.size)
		var hit := 0.0
		for k in TouchPad.PLACES:
			var s := pad.spot(k)
			hit += maxf(0.0, s[1] - (s[0] as Vector2).distance_to((s[0] as Vector2).clamp(r.position, r.end)))
		if hit < best: best = hit; _panel.position = r.position
	_marks.queue_redraw()

func _draw_marks() -> void:
	for k in clashes(): _ring(k, Ui.RED)
	for k in TouchPad.PLACES: if picked == k: _ring(k, Ui.GOLD)

func _ring(k: String, c: Color) -> void:
	var s := pad.spot(k)
	_marks.draw_arc(s[0], s[1] + (9.0 if c == Ui.GOLD else 3.0), 0.0, TAU, 48, c, 4.0, true)
