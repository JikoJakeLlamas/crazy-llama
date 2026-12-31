extends Node
## Renders the PLACEHOLDER icon from the in-engine mascot. Replace icon.png with the approved art.
func _ready() -> void:
	for spec in [["res://icon.png", 512, 1.0, true], ["res://icon_fg.png", 432, 1.55, false]]:
		var v := SubViewport.new()
		v.size = Vector2i(spec[1], spec[1])
		v.own_world_3d = true
		v.transparent_bg = not spec[3]
		v.msaa_3d = Viewport.MSAA_4X
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(v)
		var e := Environment.new()
		e.background_mode = Environment.BG_COLOR if spec[3] else Environment.BG_CLEAR_COLOR
		e.background_color = Color(0.98, 0.66, 0.16)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color.WHITE
		e.ambient_light_energy = 0.4
		var w := WorldEnvironment.new()
		w.environment = e
		v.add_child(w)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-40, 30, 0)
		sun.light_energy = 0.85
		v.add_child(sun)
		var l := Llama.new()
		l.rotation.y = -0.2
		v.add_child(l)
		var c := Camera3D.new()
		c.fov = 30
		v.add_child(c)
		var dist: float = 4.0 * spec[2]
		c.look_at_from_position(Vector3(-0.2, 2.1, dist), Vector3(-0.2, 1.85, 0))
		for i in 4: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		v.get_texture().get_image().save_png(spec[0])
	get_tree().quit()
