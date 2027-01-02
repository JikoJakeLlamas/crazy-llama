class_name Hud
extends Control
## All in-match 2D: health bars, names, scores, timer, minimap, popups and the kill feed.
var game: GameView
const FRONT := Vector3(0.36, 0.0, 0.36)      # towards the camera
var bars: Array[HealthBar] = []
var _dead: Array[bool] = []
var _pops: Array = []      # [text, world pos, colour, scale, age]
var _feed: Array = []
var _tip := ""
var _hint := ""
var _tip_t := 0.0
var _banner := ""
var _banner_t := 0.0
var _map: ImageTexture
var _head := Control.new()       # clock and scores. Drawn again only when they change, which cheap phones are thankful for
var _chart := Control.new()      # the small map, drawn ten times a second
var _sheet: CanvasItem = self    # where _text writes
var _lines := {}        # [text, size] -> TextLine: names and numbers are set once and drawn many times
var _later = null       # texts that wait until all bars are drawn: one picture at a time is much less work
var _shown := []
var _chart_t := 0.0
static var _dot: ImageTexture
var note := ""             # connection message
var _poop := 0.0
var _poop_t := 0.0     # since it hit
var _blind := false
var _frost: ColorRect      # only where there is cold water
var _cold := 0.0
var _kos: Array = []      # [world pos, yours, age]
var _down_t := 0.0     # since you were knocked out
const KO_LIFE := 1.25
var _weak := 0.0       # shakes the energy bar
# x, y as parts of the screen, radius in pixels of a 720 px high screen
const SPLATS := [[0.5, 0.42, 150], [0.3, 0.3, 120], [0.7, 0.33, 125], [0.16, 0.5, 110], [0.85, 0.52, 115], [0.4, 0.68, 105], [0.62, 0.7, 110], [0.1, 0.18, 85], [0.9, 0.16, 90], [0.52, 0.12, 80], [0.22, 0.8, 80], [0.8, 0.84, 80]]

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for i in game.info.size():
		bars.append(HealthBar.new())
		_dead.append(true)
	var a := game.arena
	var img := Image.create(60, 60, false, Image.FORMAT_RGBA8)
	for z in 60:
		for x in 60:
			var i := z * 60 + x
			var c := Color(0.25, 0.28, 0.34)
			if a.surf[i] == Arena.Surf.LAVA: c = Color(0.95, 0.4, 0.1)
			elif a.surf[i] == Arena.Surf.QUICKSAND: c = Color(0.75, 0.6, 0.3)
			elif a.surf[i] == Arena.Surf.WATER: c = Color(0.05, 0.2, 0.45)
			elif a.surf[i] == Arena.Surf.ICE: c = Color(0.5, 0.75, 0.9)
			elif a.danger[i]: c = Color(0.42, 0.27, 0.27)
			if a.up[i] > Arena.NONE: c = Color(0.52, 0.6, 0.72)
			elif a.style[i] == Arena.Style.RAMP: c = Color(0.85, 0.75, 0.35)
			elif a.style[i] == Arena.Style.BLOCK: c = Color(0.15, 0.16, 0.2)
			if a.beyond(x + 0.5, z + 0.5, a.up[i]): c = Color.TRANSPARENT
			img.set_pixel(x, z, c)
	_map = ImageTexture.create_from_image(img)
	if a.lake.z > 0.0:
		_frost = ColorRect.new()
		_frost.material = ShaderMaterial.new()
		_frost.material.shader = preload("res://scripts/view/frost.gdshader")
		_frost.material.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
		_frost.mouse_filter = MOUSE_FILTER_IGNORE
		_frost.show_behind_parent = true
		_frost.visible = false
		add_child(_frost)
		_frost.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if not _dot:
		var d := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for i in 1024: d.set_pixel(i % 32, i / 32, Color(1, 1, 1, clampf(15.5 - Vector2(i % 32 - 15.5, i / 32 - 15.5).length(), 0.0, 1.0)))
		d.generate_mipmaps()
		_dot = ImageTexture.create_from_image(d)
	for c: Control in [_head, _chart]:
		c.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		c.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(c)
	_head.draw.connect(func():
		_sheet = _head
		if game.latest() and size.y >= 50.0:
			_later = []
			_top(_unit())
			_write()
		_sheet = self)
	_chart.draw.connect(func(): if game.latest() and size.y >= 50.0: _minimap(game.latest(), _unit()))

func _unit() -> float:
	return minf(size.y / 720.0, size.x / 1000.0)

func pop(text: String, pos: Vector3, col: Color, size_ := 1.0) -> void:
	if _pops.size() > 14: _pops.pop_front()
	var aside := randf_range(-0.3, 0.3)
	if text.trim_prefix("+").is_valid_int(): aside = [-1, 1].pick_random() * randf_range(0.8, 1.1)     # numbers fly up beside the character, not over the bar
	_pops.append([text, pos + Vector3(aside * 0.7, 0.8, -aside * 0.7), col, size_, 0.0])

## Something more important is about to be said: the comic words make room, numbers stay.
func hush() -> void:
	_pops = _pops.filter(func(p): return p[0].trim_prefix("+").is_valid_int())

## The badge above somebody who was knocked out, larger if it was you who did it.
func ko(pos: Vector3, yours: bool) -> void:
	if _kos.size() > 5: _kos.pop_front()
	_kos.append([pos + Vector3.UP * 2.7, yours, 0.0])

## `how`: what happened to somebody whom nobody knocked out. `trap`: the others got a point for it.
func feed(by: int, vic: int, how := "met a hazard", trap := false) -> void:
	_feed.append([by, vic, 4.0, how, trap])
	if _feed.size() > 4: _feed.pop_front()

func tip(title: String, hint: String) -> void:
	_tip = title
	_hint = hint
	_tip_t = 2.4

## Not enough energy for what the player wanted.
func weak() -> void:
	_weak = 1.0

func banner(text: String, secs: float) -> void:
	_banner = text
	_banner_t = secs

func _process(dt: float) -> void:
	_tip_t -= dt
	_weak = maxf(0.0, _weak - dt * 1.6)
	_banner_t -= dt
	for p in _pops: p[4] += dt
	_pops = _pops.filter(func(p): return p[4] < 0.9)
	for k in _kos: k[2] += dt
	_kos = _kos.filter(func(k): return k[2] < KO_LIFE)
	for f in _feed: f[2] -= dt
	_feed = _feed.filter(func(f): return f[2] > 0.0)
	var s := game.latest()
	if s: _update_bars(s, dt)
	_down_t = _down_t + dt if s and s.state[game.me] & 15 == SimPlayer.St.DEAD else 0.0
	if _frost: _freeze(dt)
	var blind := s != null and s.flags[game.me] & 64 != 0 and s.state[game.me] & 15 != SimPlayer.St.DEAD
	if blind and not _blind: _poop_t = 0.0
	_blind = blind
	_poop_t += dt
	_poop = move_toward(_poop, 1.0 if blind else 0.0, dt * (9.0 if blind else 3.0))
	queue_redraw()
	var now := [s == null, maxi(0, ceili(game.phase_t)), game.phase, game.round_no, game.scores.duplicate(), game.wins.duplicate(), size]
	if now != _shown: _shown = now; _head.queue_redraw()
	_chart.visible = not _blind
	_chart_t -= dt
	if _chart_t <= 0.0: _chart_t = 0.1; _chart.queue_redraw()

func _update_bars(s: GameView.Snap, dt: float) -> void:
	for i in bars.size():
		var hp := s.hp[i] / float(Defs.bal.max_hp)
		var dead := s.state[i] & 15 == SimPlayer.St.DEAD
		if _dead[i] or dead: bars[i].reset(hp)
		else: bars[i].update(hp, dt)
		_dead[i] = dead

func _text(at: Vector2, s: String, fs: int, col: Color, center := true, outline := 6) -> void:
	var key := [s, fs]
	var line: TextLine = _lines.get(key)
	if not line:
		if _lines.size() > 150: _lines.clear()
		line = TextLine.new()
		line.add_string(s, Ui.font(), fs)
		_lines[key] = line
	if center: at.x -= line.get_line_width() / 2
	at.y -= line.get_line_ascent()
	if _later is Array: _later.append([line, at, outline, col]); return
	var to := _sheet.get_canvas_item()
	line.draw_outline(to, at, outline, Color(0.05, 0.05, 0.1, col.a))
	line.draw(to, at, col)

## Writes what has waited: first all dark edges, then all letters.
func _write() -> void:
	var to := _sheet.get_canvas_item()
	for l: Array in _later: l[0].draw_outline(to, l[1], l[2], Color(0.05, 0.05, 0.1, l[3].a))
	for l: Array in _later: l[0].draw(to, l[1], l[3])
	_later = null

func _draw() -> void:
	var s := game.latest()
	if not s or size.y < 50.0: return
	var st_me: int = game.pred.me.state if game.pred.ready else s.state[game.me] & 15
	var u := _unit()
	_later = []
	_bars(s, u)
	_write()
	for p in _pops:
		if _down_t > 0.0 and p[1].distance_to(game.shown[game.me]) < 4.0: continue      # keeps the middle clear
		if game.cam.is_position_behind(p[1]): continue
		var k: float = p[4] / 0.9
		var at: Vector2 = game.cam.unproject_position(p[1] + Vector3(0, k * 0.9, 0))
		var grow := minf(1.0, p[4] * 9.0) * (1.0 + 0.25 * sin(minf(1.0, p[4] * 6.0) * PI))
		# The letters keep their size and the sheet grows: every new size of letters has to be painted first.
		draw_set_transform(at, 0.0, Vector2.ONE * grow)
		_text(Vector2.ZERO, p[0], int(24 * p[3] * u) + 1, Color(p[2], 1.0 - maxf(0.0, k - 0.6) * 2.5))
	draw_set_transform(Vector2.ZERO)
	for k in _kos:
		if game.cam.is_position_behind(k[0]): continue
		KoBadge.draw(self, game.cam.unproject_position(k[0]) - Vector2(0, k[2] * 14.0 * u), (150 if k[1] else 104) * u, k[2], KO_LIFE)
	if _poop > 0.0: _splat(u)
	if st_me == SimPlayer.St.SWIM: _hurry(u)
	var y := 150 * u
	for f in _feed:
		var a: float = minf(1.0, f[2])
		if f[0] >= 0:
			_feed_line(f, y + 62 * u, a, u)
			y += 25 * u
			continue
		var txt: String = "%s  %s" % [game.info[f[1]].name, f[3]]
		if f[4]: txt += "   +1 %s" % ("FOR EVERYBODY ELSE" if game.ffa else ["RED", "BLUE"][1 - game.info[f[1]].team])
		var w := Ui.font().get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(15 * u)).x
		_text(Vector2(size.x - w - 24 * u, y + 62 * u), txt, int(15 * u), Color(1, 1, 1, a) if f[1] != game.me else Color(1, 0.9, 0.3, a), false, 4)
		y += 22 * u
	if _tip_t > 0.0:
		_text(Vector2(size.x / 2, size.y * 0.80), _tip, int(24 * u), Color(1, 0.9, 0.3, minf(1, _tip_t * 2)))
		_text(Vector2(size.x / 2, size.y * 0.80 + 24 * u), _hint, int(16 * u), Color(1, 1, 1, minf(1, _tip_t * 2)))
	var st := s.state[game.me] & 15
	if game.phase == MatchSim.Phase.COUNTDOWN and game.phase_t < 3.2:
		_text(Vector2(size.x / 2, size.y * 0.5), str(maxi(1, ceili(game.phase_t))), int(120 * u), Color(1, 0.85, 0.15), true, 18)
	elif st == SimPlayer.St.DEAD and game.phase in [1, 2]:
		KoBadge.draw(self, Vector2(size.x / 2, size.y * 0.31), 270 * u, _down_t, 99.0, true)
		_text(Vector2(size.x / 2, size.y * 0.31 + 128 * u), "KNOCKED OUT!" if not s.flags[game.me] & 256 else "YOU ARE OUT", int(30 * u), Color.WHITE, true, 10)
		_text(Vector2(size.x / 2, size.y * 0.31 + 156 * u), "Back in a moment..." if not s.flags[game.me] & 256 else "Enjoy the show", int(20 * u), Color.WHITE)
	elif st == SimPlayer.St.HELD: _text(Vector2(size.x / 2, size.y * 0.70), "MASH ANY BUTTON TO WRIGGLE FREE!", int(24 * u), Color(1, 0.9, 0.3))
	if _banner_t > 0.0: _text(Vector2(size.x / 2, size.y * 0.30), _banner, int(54 * u), Color(1, 1, 1, minf(1, _banner_t * 2)), true, 14)
	if note != "": _text(Vector2(size.x / 2, size.y * 0.6), note, int(24 * u), Color(1, 0.7, 0.3))

## Who knocked out whom, with the badge between the names.
func _feed_line(f: Array, y: float, a: float, u: float) -> void:
	var fs := int(15 * u)
	var c := Color(1, 1, 1, a) if f[0] != game.me and f[1] != game.me else Color(1, 0.9, 0.3, a)
	var x := size.x - 24 * u - Ui.font().get_string_size(game.info[f[1]].name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(Vector2(x, y), game.info[f[1]].name, fs, c, false, 4)
	var h := 27 * u
	var w := h * KoBadge.SIZE.x / KoBadge.SIZE.y
	x -= w + 5 * u
	draw_texture_rect(KoBadge.texture(f[1] == game.me), Rect2(x, y - 5 * u - h / 2, w, h), false, Color(1, 1, 1, a))
	x -= 5 * u + Ui.font().get_string_size(game.info[f[0]].name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(Vector2(x, y), game.info[f[0]].name, fs, c, false, 4)

## Where the bar of somebody hangs: on the ground just in front of the feet, so that it never hides a body.
## Whoever is being carried has it below the bars of the one who carries.
func bar_place(i: int, s: GameView.Snap) -> Vector2:
	var u := size.y / 720.0
	var by := s.hold.find(i)
	var at := game.cam.unproject_position(game.shown[i if by < 0 else by] + FRONT)
	return at + Vector2(0, (6.0 if by < 0 else 42.0) * u)

func _bars(s: GameView.Snap, u: float) -> void:
	for n in game.rigs.size():
		var i := (game.me + 1 + n) % game.rigs.size()     # your own comes last, on top of the others
		var st := s.state[i] & 15
		if st == SimPlayer.St.DEAD or not game.rigs[i].visible: continue
		var bar := bars[i]
		if not game.cam.is_position_in_frustum(game.shown[i] + Vector3.UP): continue
		var mine := i == game.me
		var w := (84.0 if mine else 58.0) * u
		var at := bar_place(i, s)
		var team := Defs.team_color(game.info[i].team, game.ffa) if not game.ffa else Color(0.98, 0.36, 0.3)
		bar.draw(self, at, w, mine, team, s.flags[i])
		if mine:
			HealthBar.draw_energy(self, at + Vector2(0, 9) * u, 78.0 * u, game.pred.me.energy, game.pred.me.tired, Defs.bal.throw_player_energy, _weak)
			_text(at + Vector2(58 * u, 5 * u), str(s.hp[i]), int(14 * u), Color.WHITE, true, 5)
		_text(at + Vector2(0, (27 if mine else 16) * u), "YOU" if mine else game.info[i].name, int((15 if mine else 12) * u), Color(1, 0.95, 0.4) if mine else Color(1, 1, 1, 0.95), true, 5)

func _top(u: float) -> void:
	var secs := maxi(0, ceili(game.phase_t))
	var c := size.x / 2
	var ot := game.phase == MatchSim.Phase.OVERTIME
	_head.draw_style_box(Ui.box(Color(0.08, 0.09, 0.14, 0.8), 14), Rect2(c - 58 * u, 8 * u, 116 * u, 50 * u))
	_text(Vector2(c, 44 * u), "%d:%02d" % [secs / 60, secs % 60] if game.phase in [1, 2] else "--", int(32 * u), Color(1, 0.35, 0.3) if ot or (secs <= 10 and game.phase == 1) else Color.WHITE, true, 4)
	if ot: _text(Vector2(c, 78 * u), "OVERTIME", int(16 * u), Color(1, 0.6, 0.2))
	elif game.best_of > 1: _text(Vector2(c, 78 * u), "Round %d of %d" % [game.round_no, game.best_of], int(15 * u), Color.WHITE)
	if not game.ffa:
		for t in 2:
			var x := c + (-150 if t == 0 else 62) * u
			_head.draw_style_box(Ui.box(Defs.TEAM_COLORS[t], 14), Rect2(x, 8 * u, 88 * u, 50 * u))
			_text(Vector2(x + 44 * u, 46 * u), str(game.scores[t]), int(34 * u), Color.WHITE, true, 6)
			for k in game.wins[t]: _head.draw_circle(Vector2(x + (14 + k * 16) * u, 66 * u), 5 * u, Color(1, 0.85, 0.2))
	else:
		# Free-for-all: the leader and you.
		var best := 0
		for i in game.info.size():
			if game.scores[i] > game.scores[best]: best = i
		_text(Vector2(c - 160 * u, 40 * u), "%s  %d" % [game.info[best].name, game.scores[best]], int(19 * u), Color(1, 0.85, 0.2))
		_text(Vector2(c + 150 * u, 40 * u), "YOU  %d" % game.scores[game.me], int(22 * u), Color.WHITE)

func _minimap(s: GameView.Snap, u: float) -> void:
	var w := 132 * u
	# Turned 45 degrees so that up on the map is up on the screen.
	var mid := Vector2(size.x - w * 0.72 - 8 * u, w * 0.72 + 6 * u)
	_chart.draw_set_transform(mid, PI / 4, Vector2.ONE)
	_chart.draw_rect(Rect2(-w / 2 - 3, -w / 2 - 3, w + 6, w + 6), Color(0.05, 0.05, 0.1, 0.7))
	_chart.draw_texture_rect(_map, Rect2(-w / 2, -w / 2, w, w), false, Color(1, 1, 1, 0.8))
	for id in game.pickups:
		var p: Vector3 = game.pickups[id].pos
		_spot(Vector2(p.x, p.z) / 60.0 * w - Vector2(w, w) / 2, 1.8 * u, Color(1, 0.95, 0.5))
	for i in game.info.size():
		if s.state[i] & 15 == SimPlayer.St.DEAD: continue
		var q := game.shown[i]
		var at := Vector2(q.x, q.z) / 60.0 * w - Vector2(w, w) / 2
		if i == game.me:
			_spot(at, 5.5 * u, Color.BLACK)
			_spot(at, 4.2 * u, Color.WHITE)
		else: _spot(at, 3.2 * u, Defs.team_color(game.info[i].team, game.ffa) if not game.ffa else Color(1, 0.35, 0.3))
	_chart.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func _spot(at: Vector2, r: float, c: Color) -> void:
	_chart.draw_texture_rect(_dot, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, c)

## Frost creeps over your view while you swim, and goes away when you are out or a moment after you froze.
func _freeze(dt: float) -> void:
	var me: SimPlayer = game.pred.me
	if game.rigs[game.me].iced and _down_t < 1.6: _cold = move_toward(_cold, 1.0, dt * 3.0)
	elif game.pred.ready and me.state == SimPlayer.St.SWIM: _cold = maxf(_cold, 1.0 - 0.85 * me.state_t / Defs.bal.swim_time)
	else: _cold = move_toward(_cold, 0.0, dt * 1.3)
	_frost.visible = _cold > 0.01
	if not _frost.visible: return
	_frost.material.set_shader_parameter("amount", _cold)
	_frost.material.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))

## A ring around yourself that runs out with the time left in the water.
func _hurry(u: float) -> void:
	var at3: Vector3 = game.shown[game.me] + Vector3.UP * 0.1
	if game.cam.is_position_behind(at3): return
	var at: Vector2 = game.cam.unproject_position(at3)
	var left := clampf(game.pred.me.state_t / Defs.bal.swim_time, 0.0, 1.0)
	var c := Color(1.0, 0.28, 0.22).lerp(Color(0.45, 0.93, 1.0), smoothstep(0.25, 0.75, left))
	var r := (62.0 + 5.0 * sin(_down_t + game.clock * 22.0) * (1.0 - left)) * u
	draw_arc(at, r, 0.0, TAU, 48, Color(0.03, 0.10, 0.2, 0.55), 11.0 * u, true)
	draw_arc(at, r, -PI / 2, -PI / 2 + TAU * left, 48, c, 7.0 * u, true)

## Poop in your own eyes: the whole view is smeared over. It slides down and thins out as time runs out.
## Score, clock and buttons stay readable, the map does not.
func _splat(u: float) -> void:
	var left: float = game.pred.me.poop_t if game.pred.ready else 1.0
	var thin := clampf(left / 1.1, 0.0, 1.0) if _blind else _poop
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.3, 0.18, 0.07, 0.9 * _poop * lerpf(0.45, 1.0, thin)))
	var slide := (1.0 - thin) * 260.0 + _poop_t * 9.0
	for k in SPLATS.size():
		var p: Array = SPLATS[k]
		var c := Color(0.42, 0.26, 0.1) if k % 3 else Color(0.34, 0.2, 0.08)
		c.a = 0.97 * _poop
		var pop_ := minf(1.0, _poop_t * 7.0 - k * 0.07)
		if pop_ <= 0.0: continue
		var r: float = p[2] * u * pop_ * (1.0 + 0.12 * exp(-5.0 * _poop_t) * sin(_poop_t * 30.0))
		if r < 1.0: continue
		var at := Vector2(p[0] * size.x, p[1] * size.y + slide * u * (0.6 + 0.13 * (k % 5)))
		# Drips of different length, then a ragged blob, then a few drops thrown off it.
		var run := minf(_poop_t, 3.2) * 0.42
		for d in 3:
			var x: float = r * [-0.5, 0.12, 0.58][d]
			var w: float = r * [0.15, 0.24, 0.12][d]
			var y: float = r * (0.75 + run * [0.8, 1.5, 0.5][(d + k) % 3])
			draw_line(at + Vector2(x, r * 0.3), at + Vector2(x, y), c, w * 2.0)
			draw_circle(at + Vector2(x, y), w * 1.12, c)
		var edge := PackedVector2Array()
		for i in 26:
			var q := i * TAU / 26
			var spike := 0.78 + 0.13 * sin(q * 3.0 + k * 1.9) + 0.1 * sin(q * 7.0 + k * 4.1) + 0.07 * sin(q * 11.0 + k)
			edge.append(at + Vector2.from_angle(q) * r * spike * Vector2(1.12, 0.92))
		draw_colored_polygon(edge, c)
		for i in 3: draw_circle(at + Vector2.from_angle(k * 1.3 + i * 2.2) * r * (1.12 + 0.13 * i), r * (0.11 - 0.022 * i), c)
		draw_arc(at, r * 0.52, PI * 1.08, PI * 1.42, 8, Color(0.62, 0.43, 0.22, 0.6 * _poop), r * 0.09)
