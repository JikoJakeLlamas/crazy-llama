class_name Ui
extends RefCounted
## The building blocks of the menus: dark glass panels, one gold accent, line icons, slanted headlines.
static var _font: FontVariation
static var _body: FontVariation
static var _head: FontVariation
static var _theme: Theme
const INK := Color(0.09, 0.07, 0.17)
const GOLD := Color(1.0, 0.76, 0.16)            # the one accent: whatever you should press next
const GLASS := Color(1, 1, 1, 0.11)             # every other button
const PANEL := Color(0.075, 0.06, 0.155, 0.8)
const MUTED := Color(0.76, 0.75, 0.88)
const GREEN := Color(0.36, 0.87, 0.55)
const RED := Color(0.96, 0.32, 0.33)
const LINE := Color(1, 1, 1, 0.13)

## Heavy letters, also used in the match.
static func font() -> Font:
	if not _font: _font = _cut(0.9)
	return _font

static func body() -> Font:
	if not _body: _body = _cut(0.35)
	return _body

## Slanted and extra heavy, for headlines.
static func head() -> Font:
	if not _head:
		_head = _cut(1.25)
		_head.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
	return _head

static func _cut(weight: float) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.variation_embolden = weight
	return f

static func box(c: Color, r := 16, line := Color.TRANSPARENT, pad := 0, side := -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.corner_detail = 6
	if line.a > 0.0:
		s.border_color = line
		s.set_border_width_all(1)
	s.set_content_margin_all(pad)
	if side >= 0: s.content_margin_left = side; s.content_margin_right = side
	return s

static func theme() -> Theme:
	if _theme: return _theme
	var t := Theme.new()
	t.default_font = body()
	t.default_font_size = 18
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 22, LINE, 20))
	var field := box(Color(1, 1, 1, 0.08), 12, Color(1, 1, 1, 0.2), 10, 16)
	var focus := box(Color(1, 1, 1, 0.12), 12, GOLD, 10, 16)
	focus.set_border_width_all(2)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", focus)
	t.set_color("font_color", "LineEdit", Color.WHITE)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.42))
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_font("font", "LineEdit", font())
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	for k in [["slider", Color(1, 1, 1, 0.16)], ["grabber_area", GOLD], ["grabber_area_highlight", GOLD]]:
		var s := box(k[1], 6)
		s.content_margin_top = 5
		s.content_margin_bottom = 5
		t.set_stylebox(k[0], "HSlider", s)
	var knob := ImageTexture.create_from_image(_knob())
	for k in ["grabber", "grabber_highlight", "grabber_disabled"]: t.set_icon(k, "HSlider", knob)
	for k in [["scroll", Color(1, 1, 1, 0.06)], ["grabber", Color(1, 1, 1, 0.28)], ["grabber_highlight", Color(1, 1, 1, 0.4)], ["grabber_pressed", GOLD]]:
		var s := box(k[1], 4)
		s.content_margin_left = 4
		s.content_margin_right = 4
		t.set_stylebox(k[0], "VScrollBar", s)
	_theme = t
	return t

static func _knob() -> Image:
	var im := Icons.tex("dot").get_image()
	im.clear_mipmaps()
	im.resize(34, 34, Image.INTERPOLATE_LANCZOS)
	return im

# ---------------------------------------------------------------- buttons

static func button(text: String, c: Color, cb: Callable, fs := 20, min_w := 0, icon := "", sound := "click") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, maxf(48.0, fs * 2.45))
	b.add_theme_font_override("font", font())
	b.add_theme_font_size_override("font_size", fs)
	if icon != "" and text != "": _pair(b, text, icon, fs, font())
	elif icon != "":
		b.icon = Icons.tex(icon)
		b.add_theme_constant_override("icon_max_width", int(fs * 1.25))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	paint(b, c)
	b.pressed.connect(func(): Sfx.personal(sound))
	b.pressed.connect(cb)
	_springy(b)
	return b

## The big gold button of a screen.
static func primary(text: String, cb: Callable, icon := "play", fs := 25, min_w := 0) -> Button:
	var b := button(text, GOLD, cb, fs, min_w, icon, "confirm")
	(b.get_node("pair/words") as Label).add_theme_font_override("font", head())
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, head().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 1.25 + 66)
	return b

## Icon and words side by side in the middle of a button (a Button by itself leaves its icon at the edge).
static func _pair(b: Button, text: String, icon: String, fs: int, f: Font) -> void:
	b.text = ""
	var l := label(text, fs)
	l.name = "words"
	l.add_theme_font_override("font", f)
	var line := row([picture(icon, int(fs * 1.25)), l], 10)
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.name = "pair"
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(line)
	for c: Control in [line, l, line.get_child(0)]: c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 1.25 + 52)

static func square(icon: String, cb: Callable, sound := "click", c := GLASS) -> Button:
	var b := button("", c, cb, 20, 52, icon, sound)
	b.custom_minimum_size = Vector2(52, 52)
	return b

## Gives way under the finger and springs back.
static func _springy(b: Button) -> void:
	var to := func(s: float, secs: float) -> void:
		b.pivot_offset = b.size / 2
		b.create_tween().tween_property(b, "scale", Vector2.ONE * s, secs).set_trans(Tween.TRANS_BACK if s == 1.0 else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	b.button_down.connect(func(): to.call(0.955, 0.06))
	b.button_up.connect(func(): if b.is_inside_tree(): to.call(1.0, 0.22))

static func paint(b: Button, c: Color, r := 14, side := 18) -> void:
	var glass := c.a < 0.5
	var ink := INK if not glass and c.get_luminance() > 0.55 else Color.WHITE
	for s in [["normal", 0.0], ["hover", 0.1], ["pressed", -0.08], ["disabled", 0.0]]:
		var k := box(Color(c, clampf(c.a + s[1] * 0.7, 0.0, 1.0)) if glass else c.lightened(s[1]) if s[1] >= 0.0 else c.darkened(-s[1]), r, LINE if glass and c.a > 0.0 else Color.TRANSPARENT, 4, side if b.text != "" else 4)
		if s[0] == "disabled": k.bg_color = Color(1, 1, 1, 0.05)
		elif not glass:
			k.shadow_color = Color(c.darkened(0.45), 0.3)
			k.shadow_size = 7
			k.shadow_offset = Vector2(0, 3)
		b.add_theme_stylebox_override(s[0], k)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color"]: b.add_theme_color_override(k, ink)
	if b.has_node("pair"): b.get_node("pair").modulate = ink
	for k in ["font_disabled_color", "icon_disabled_color"]: b.add_theme_color_override(k, Color(1, 1, 1, 0.4))

## A button with a picture, a title and a line of explanation.
static func card(icon: String, title: String, sub: String, c: Color, cb: Callable, big := false) -> Button:
	var b := button("", c, cb, 20, 0, "", "confirm" if big else "click")
	b.name = title.to_pascal_case()
	var glass := c.a < 0.5
	if glass: paint(b, Color(0.12, 0.09, 0.24, 0.0))
	var ink := Color.WHITE if glass else INK
	for s in ["normal", "hover", "pressed"]:
		var k: StyleBoxFlat = b.get_theme_stylebox(s)
		k.set_corner_radius_all(20)
		if glass:
			k.bg_color = {"normal": PANEL, "hover": Color(0.17, 0.14, 0.32, 0.86), "pressed": Color(0.05, 0.04, 0.1, 0.9)}[s]
			k.border_color = LINE
			k.set_border_width_all(1)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", box(Color(INK, 0.92) if not glass else Color(1, 1, 1, 0.12), 16, Color.TRANSPARENT, 11 if big else 9))
	badge.add_child(picture(icon, 38 if big else 24, GOLD))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_ := label(title, 33 if big else 19, ink)
	name_.add_theme_font_override("font", head() if big else font())
	var words := col([name_, label(sub, 16 if big else 14, Color(INK, 0.78) if not glass else MUTED)], -4 if big else -2)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	var line := row([badge, grow(words)], 16 if big else 12)
	if big: line.add_child(picture("next", 30, ink))
	var m := MarginContainer.new()
	for k in ["left", "right"]: m.add_theme_constant_override("margin_" + k, 20 if big else 14)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_child(line)
	b.add_child(m)
	for n: Control in m.find_children("*", "Control", true, false): n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.custom_minimum_size.y = 104 if big else 82
	return b

static func picture(icon: String, px: int, c := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Icons.tex(icon)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.custom_minimum_size = Vector2(px, px)
	t.modulate = c
	return t

# ---------------------------------------------------------------- choices

static func _track(child: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color(0, 0, 0, 0.3), 14, Color(1, 1, 1, 0.08), 4))
	p.add_child(child)
	return p

## All options side by side, the chosen one in gold. cb gets its number.
static func choice(options: Array, index: int, cb: Callable, fs := 17) -> Control:
	var line := row([], 4)
	var all: Array[Button] = []
	var show := func(at: int) -> void:
		for i in all.size(): paint(all[i], GOLD if i == at else Color(1, 1, 1, 0), 11, 8)
		for i in all.size(): for s in ["normal", "hover", "pressed"]: (all[i].get_theme_stylebox(s) as StyleBoxFlat).shadow_size = 0
	for i in options.size():
		var b := button(str(options[i]), GLASS, func(): show.call(i); cb.call(i), fs, 0, "", "select")
		b.custom_minimum_size.y = 46
		all.append(b)
		line.add_child(grow(b))
	show.call(index)
	return _track(line)

## A number with minus and plus.
static func stepper(value: int, low: int, high: int, cb: Callable, prefix := "", c := GLASS) -> Control:
	var st := [value]
	var l := label("", 20, Color.WHITE, true)
	l.add_theme_font_override("font", font())
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var show := func(): l.text = prefix + str(st[0])
	var move := func(by: int) -> void:
		var v := clampi(st[0] + by, low, high)
		if v == st[0]: return
		st[0] = v
		show.call()
		cb.call(v)
	var ends := []
	for by in [-1, 1]:
		var b := button("", c, func(): move.call(by), 17, 52, "minus" if by < 0 else "plus", "select")
		b.custom_minimum_size.y = 46
		ends.append(b)
	show.call()
	return _track(row([ends[0], grow(l), ends[1]], 4))

## A caption with its control underneath.
static func field(caption: String, control: Control) -> VBoxContainer:
	return col([label(caption, 15, MUTED), control], 4)

# ---------------------------------------------------------------- text and layout

static func label(text: String, fs := 18, c := Color.WHITE, center := false, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", c)
	if fs >= 19: l.add_theme_font_override("font", font())
	if center: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if wrap: l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## Slanted headline with a soft shadow, readable on any background.
static func title(text: String, fs := 34, c := Color.WHITE, center := false) -> Label:
	var l := label(text, fs, c, center)
	l.add_theme_font_override("font", head())
	l.add_theme_color_override("font_shadow_color", Color(0.05, 0.02, 0.15, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(2, fs / 16))
	l.add_theme_constant_override("shadow_outline_size", maxi(4, fs / 9))
	return l

## A small pill with a fact in it.
static func chip(text: String, icon := "", c := Color(0.075, 0.06, 0.155, 0.72), ink := Color.WHITE) -> PanelContainer:
	var line := row([], 7)
	if icon != "": line.add_child(picture(icon, 17, ink if ink != Color.WHITE else GOLD))
	line.add_child(label(text, 16, ink))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(c, 18, LINE, 5, 14))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(line)
	return p

static func row(items: Array, sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	for i in items: h.add_child(i)
	return h

static func col(items: Array, sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	for i in items: v.add_child(i)
	return v

static func grow(c: Control, ratio := 1.0) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_stretch_ratio = ratio
	return c

static func panel(child: Control, edge := Color.TRANSPARENT) -> PanelContainer:
	var p := PanelContainer.new()
	if edge.a > 0.0:
		var s := box(PANEL, 22, edge, 20)
		s.border_width_left = 0; s.border_width_right = 0; s.border_width_bottom = 0; s.border_width_top = 5
		p.add_theme_stylebox_override("panel", s)
	p.add_child(child)
	return p

static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(child)
	s.add_child(m)
	# A little air beside the bar, only while there is one.
	var bar := s.get_v_scroll_bar()
	bar.visibility_changed.connect(func(): m.add_theme_constant_override("margin_right", 10 if bar.visible else 0))
	return s
