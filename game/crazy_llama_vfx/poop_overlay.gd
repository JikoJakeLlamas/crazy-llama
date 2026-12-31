extends Control
## Local-camera-only cartoon splat. Does not control damage or gameplay.
var clock: float = -1.0
var duration: float = 1.8
var splats: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()

func splatter(seconds: float = 1.8, seed_value: int = 0) -> void:
	duration = clampf(seconds, 0.35, 4.0)
	clock = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value != 0 else Time.get_ticks_msec()
	splats.clear()
	for i in 7:
		var center := Vector2(rng.randf_range(0.12, 0.88), rng.randf_range(0.12, 0.88))
		var radius := rng.randf_range(0.07, 0.15) if i < 4 else rng.randf_range(0.035, 0.065)
		var points := PackedVector2Array()
		for k in 32:
			var theta := TAU * float(k) / 32.0
			var r := radius * (0.72 + 0.27 * sin(theta * 5.0 + i) + rng.randf_range(0.0, 0.18))
			points.append(Vector2(cos(theta), sin(theta)) * r)
		splats.append({"center":center,"points":points,"shade":rng.randf_range(0.7, 1.1)})
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	if clock < 0:
		return
	clock += delta
	if clock >= duration:
		clock = -1.0
		hide()
		set_process(false)
	queue_redraw()

func _draw() -> void:
	if clock < 0:
		return
	var alpha := 0.92 * (1.0 - smoothstep(duration * 0.57, duration, clock))
	var short := minf(size.x, size.y)
	for data in splats:
		var center: Vector2 = data.center * size
		center.y += short * 0.07 * pow(clock / duration, 2)
		var points := PackedVector2Array()
		for p in data.points:
			points.append(center + p * short * (1.0 + 0.12 * minf(clock * 12.0, 1.0)))
		var shade: float = data.shade
		draw_colored_polygon(points, Color(0.29 * shade, 0.12 * shade, 0.045 * shade, alpha))
		draw_circle(center + Vector2(-0.015, -0.018) * short, short * 0.023, Color(0.72, 0.42, 0.11, alpha * 0.45))
