class_name Stage
extends Node3D
## 3D backdrop for the title, character select and results screens.
var cam := Camera3D.new()
var fx := Fx.new()
var rigs: Array[Rig] = []
var tags := []          # names on the results screen: [label, rig, resting height]
var preview: Rig
var llama: Llama
var _t := 0.0
var _next := 0.5
var _cam_pos := Vector3(0, 2, 8)
var _cam_look := Vector3(0, 1, 0)
var _want_pos := Vector3.INF      # the camera glides there
var _want_look := Vector3.ZERO
var near := 1.0                   # below 1 = the player has zoomed in on the preview
var spin := 0.0                   # how far the player has turned the preview
var _spun := -9.0

func _base(sky: Color) -> void:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.9, 0.92, 1)
	e.ambient_light_energy = 0.38
	var w := WorldEnvironment.new()
	w.environment = e
	add_child(w)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	# Without shadows the sun is added before the colours are encoded, which comes out darker.
	sun.light_energy = 0.85 if Settings.data.quality > 0 else 1.35
	sun.shadow_enabled = Settings.data.quality > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	# Spread over 25 m the shadow map has only a few dots for a face, which looks like torn skin.
	sun.directional_shadow_max_distance = 9.0
	sun.shadow_normal_bias = 2.0
	sun.shadow_blur = 1.6
	sun.shadow_opacity = 0.6
	add_child(sun)
	add_child(fx)
	fx.setup(12)
	cam.fov = 38.0
	add_child(cam)
	cam.make_current()

func _mesh(f: Forge) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = f.build()
	add_child(m)
	return m

func _person(chr: int, pos: Vector3, pose: int, turn := 0.0, fine := true) -> Rig:
	var r := Rig.new()
	r.set_character(chr, fine)
	r.position = pos
	r.rotation.y = turn
	r.stage = pose
	add_child(r)
	rigs.append(r)
	return r

## The picture behind everything: three colours from top to bottom and a soft light at a point of the screen.
func _sky(top: Color, mid: Color, low: Color, light: Color, at: Vector2, glow := 0.6) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/view/backdrop.gdshader")
	for k in [["top", top], ["mid", mid], ["low", low], ["light", light], ["at", at], ["glow", glow]]: mat.set_shader_parameter(k[0], k[1])
	var q := QuadMesh.new()
	q.size = Vector2(400, 200)
	q.material = mat
	var m := MeshInstance3D.new()
	m.mesh = q
	m.position.z = -60
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cam.add_child(m)

## A round platform with a glowing edge.
func _disc(at: Vector3, radius: float, height: float, c: Color, ring: Color) -> void:
	var body := CylinderMesh.new()
	body.top_radius = radius
	body.bottom_radius = radius * 1.02
	body.height = height
	body.radial_segments = 72
	body.rings = 1
	var skin := StandardMaterial3D.new()
	skin.albedo_color = c
	skin.roughness = 0.9
	body.material = skin
	var edge := TorusMesh.new()
	edge.inner_radius = radius - 0.03
	edge.outer_radius = radius + 0.05
	edge.rings = 72
	edge.ring_segments = 8
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = ring
	edge.material = glow
	for k in [[body, -height / 2], [edge, -0.02]]:
		var m := MeshInstance3D.new()
		m.mesh = k[0]
		m.position = at + Vector3(0, k[1], 0)
		add_child(m)

func _look(choices: Array) -> int:
	var c := 0
	for s in choices.size(): c = Avatar.with(c, s, choices[s])
	return c

func title() -> void:
	_base(Color(0.5, 0.2, 0.5))
	_sky(Color(0.17, 0.09, 0.42), Color(0.72, 0.2, 0.52), Color(1.0, 0.52, 0.27), Color(1.0, 0.82, 0.45), Vector2(0.68, 0.42), 0.75)
	_disc(Vector3(1.8, 0, 0.6), 4.3, 0.5, Color(0.36, 0.2, 0.5), Color(1.0, 0.76, 0.16))
	_disc(Vector3(1.8, 0.4, -0.6), 1.75, 0.4, Color(0.5, 0.28, 0.6), Color(1.0, 0.55, 0.45))
	llama = Llama.new()
	llama.position = Vector3(1.8, 0.4, -0.5)
	llama.rotation.y = -0.25
	add_child(llama)
	# All of them in full have a quarter of a million triangles, too much for a menu on a slow device.
	var fine: bool = Settings.data.quality > 0
	_person(_look([0, 1, 5, 0, 0, 0, 0, 0]), Vector3(-0.1, 0, 1.7), -1, 0.2, fine)
	_person(Settings.data.avatar, Vector3(1.4, 0, 2.3), 6, -0.1)                # you, in front, always in full
	_person(_look([0, 3, 9, 3, 0, 0, 0, 0]), Vector3(2.9, 0, 1.9), -2, 1.2, fine)
	_person(_look([1, 2, 5, 0, 0, 0, 0, 0]), Vector3(0.1, 0, -0.9), 1, 0.4, fine)
	_person(_look([1, 0, 4, 1, 0, 0, 0, 0]), Vector3(3.9, 0, -0.4), 2, -0.9, fine)
	_cam_pos = Vector3(-0.7, 2.6, 10.4)
	_cam_look = Vector3(-0.7, 1.35, 0)

func character(chr: int) -> void:
	_base(Color(0.2, 0.4, 0.8))
	_sky(Color(0.09, 0.12, 0.42), Color(0.16, 0.36, 0.82), Color(0.3, 0.72, 0.95), Color(0.75, 0.95, 1.0), Vector2(0.72, 0.42), 0.55)
	_disc(Vector3.ZERO, 1.35, 0.3, Color(0.2, 0.26, 0.55), Color(1.0, 0.76, 0.16))
	_disc(Vector3(0, -0.3, 0), 1.9, 0.3, Color(0.14, 0.18, 0.42), Color(0.35, 0.8, 1.0))
	preview = _person(chr, Vector3.ZERO, 0)
	preview.dances = false        # the face must stay in view while it is chosen
	closeup(false)
	_cam_pos = _want_pos
	_cam_look = _want_look

## The camera of the customize screen: the whole body, or the face while its parts are chosen.
func closeup(on: bool) -> void:
	var head := preview.rest[Rig.B.EYES].y
	_want_pos = Vector3(-0.48, head + 0.12, 1.95) if on else Vector3(-1.32, 1.35, 5.3)
	_want_look = Vector3(-0.48, head - 0.02, 0) if on else Vector3(-1.32, 0.88, 0)

func lobby() -> void:
	_base(Color(0.25, 0.16, 0.5))
	_sky(Color(0.11, 0.08, 0.3), Color(0.27, 0.16, 0.56), Color(0.62, 0.24, 0.6), Color(0.62, 0.45, 1.0), Vector2(0.5, 0.2), 0.4)

## Name above the head, or on the floor in front of the feet. Always about 16 px high on a 720 px screen.
func _tag(r: Rig, text: String, c: Color, at: Vector3, room: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = Ui.font()
	l.font_size = 64
	l.outline_size = 22
	l.modulate = c
	l.outline_modulate = Ui.INK
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.no_depth_test = true
	l.render_priority = 11
	l.outline_render_priority = 10
	# Long names shrink a little rather than run into the neighbour's.
	var wide := l.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * 16.0 / 64.0
	l.pixel_size = 2.0 * tan(deg_to_rad(cam.fov / 2)) / 720.0 * 16.0 / 64.0 * clampf(room / wide, 0.7, 1.0)
	l.position = r.position + at
	add_child(l)
	tags.append([l, r, l.position.y])

## Winners dance on the podium, everyone else cries in front of it. Everybody has a name tag.
func results(r: Dictionary) -> void:
	var draw: bool = r.winner < 0
	_base(Color(0.2, 0.2, 0.5))
	_sky(Color(0.09, 0.07, 0.3), Color(0.24, 0.17, 0.58), Color(0.5, 0.3, 0.75), Color(1.0, 0.8, 0.4), Vector2(0.5, 0.36), 0.6)
	var win := []
	var lose := []
	for i in r.info.size():
		var t: int = r.info[i].team
		(win if not draw and t == r.winner else lose).append(i)
	var f := Forge.new()
	f.box(Vector3(0, -0.5, 0), Vector3(40, 1, 20), Color(0.27, 0.2, 0.46)).box(Vector3(0, 0.425, -2.6), Vector3(maxf(3, win.size() * 1.15 + 0.8), 0.85, 2.0), Color(0.86, 0.53, 0.12)).box(Vector3(0, 0.8, -1.62), Vector3(maxf(3, win.size() * 1.15 + 0.8), 0.12, 0.06), Color.WHITE)
	_mesh(f)
	var colour := func(i: int) -> Color: return Color(1, 0.95, 0.4) if i == r.me else Color.WHITE if r.ffa else Defs.TEAM_COLORS[r.info[i].team].lightened(0.68)
	var crew := randi_range(6, 14)           # every second winner dances the same dance, in step
	for k in win.size():
		var w := _person(r.info[win[k]].chr, Vector3((k - (win.size() - 1) / 2.0) * 1.15, 0.85, -2.6), crew if k % 2 == 0 else randi_range(1, 14), randf_range(-0.2, 0.2), r.info.size() <= 6 and Settings.data.quality > 0)
		_tag(w, r.info[win[k]].name, colour.call(win[k]), Vector3(0, 1.85 + (0.0 if w.stage in [4, 12] else (k % 2) * 0.3), 0), 150)     # stage 4 jumps
	var n := lose.size()
	var per := 10
	var rows := ceili(n / float(per))
	var gap := 1.3 if n < 20 else 1.12
	for k in n:
		var in_row := mini(per, n - (k / per) * per)
		var line := k / per
		var x := (k % per - (in_row - 1) / 2.0) * gap + (0.0 if n < 20 else (line - 0.5) * gap / 2)     # two full rows stand in each other's gaps
		var p := _person(r.info[lose[k]].chr, Vector3(x, 0, 0.2 if rows == 1 else -0.5 + line * 1.4), -[1, 2, 3, 4, 5, 6, 6, 7, 7, 8, 9].pick_random(), randf_range(-0.5, 0.5), r.info.size() <= 6 and Settings.data.quality > 0)
		p._stage_t = randf() * 2.5      # dancers keep step with each other, but everyone has their own tantrum
		# The front row has its names on the floor, a row behind it above the heads.
		if line == rows - 1: _tag(p, r.info[lose[k]].name, colour.call(lose[k]), Vector3(0, 0, 0.95), 118)
		else: _tag(p, r.info[lose[k]].name, colour.call(lose[k]), Vector3(0, 1.62 + (k % 2) * 0.27, 0), 200)
	# On a small screen the panels below take more of the height, so the scene steps back and up.
	var tight := clampf((720.0 / get_window().content_scale_size.y - 1.0) / 0.286, 0.0, 1.0) if get_window().content_scale_size.y > 0 else 0.0
	_cam_pos = Vector3(0, 3.6 + tight * 0.5, 11.5 + tight * 2.9)
	_cam_look = Vector3(0, 0.9 - tight * 0.25, -0.8)

func zoom_by(k: float) -> void:
	near = clampf(near * k, 0.5, 1.25)

func turn(by: float) -> void:
	spin += by
	_spun = _t

## In a window narrower than 16:9 the camera keeps its width, so that nothing is cut off at the sides.
static func frame(c: Camera3D, fov: float) -> void:
	var s := c.get_viewport().get_visible_rect().size
	var narrow := s.x * 9.0 < s.y * 16.0 - 1.0
	c.keep_aspect = Camera3D.KEEP_WIDTH if narrow else Camera3D.KEEP_HEIGHT
	c.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov / 2.0)) * 16.0 / 9.0)) if narrow else fov

func _process(dt: float) -> void:
	frame(cam, 38.0)
	_t += dt
	if _want_pos.is_finite():
		# Zooming in keeps the character beside the panel and climbs from the waist to the face.
		var look := Vector3(_want_look.x * near, lerpf(_want_look.y, maxf(_want_look.y, preview.rest[Rig.B.EYES].y - 0.15), clampf((1.0 - near) * 2.0, 0.0, 1.0)), 0)
		var pos := Vector3(_want_pos.x * near, look.y + (_want_pos.y - _want_look.y) * near, _want_pos.z * near)
		_cam_pos = _cam_pos.lerp(pos, 1.0 - exp(-7.0 * dt))
		_cam_look = _cam_look.lerp(look, 1.0 - exp(-7.0 * dt))
	cam.look_at_from_position(_cam_pos + Vector3(sin(_t * 0.4) * 0.15, sin(_t * 0.6) * 0.06, 0), _cam_look)
	for i in rigs.size():
		rigs[i].animate(dt)
	for g in tags:
		if g[2] > 1.0: g[0].position.y = g[2] + maxf(0.0, g[1]._lift)     # names over heads follow the hops
	if preview:
		# Sways by itself until someone turns it with a finger.
		var sway := sin(_t * 0.8) * 0.35 - 0.2 if _t - _spun > 4.0 else 0.0
		preview.rotation.y = lerp_angle(preview.rotation.y, spin + sway, 1.0 - exp(-8.0 * dt))
	_next -= dt
	if _next <= 0.0 and rigs.size() > 0 and not preview:
		_next = randf_range(0.25, 0.7)
		var r := rigs[randi() % rigs.size()]
		if r.stage < 0:
			fx.burst("tears", r.position + Vector3(0, 1.0, 0.3))
			if randf() < 0.16: Sfx.voice("cry", r.chr, false, -11.0)
		else:
			fx.play("victory", r.position + Vector3(0, 0.7, 0))
			if randf() < 0.16: Sfx.voice("laugh", r.chr, false, -11.0)
