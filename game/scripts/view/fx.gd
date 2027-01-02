class_name Fx
extends Node3D
## All effects of a match or stage: the big ones of the VFX pack in res://crazy_llama_vfx, and a fixed pool of small
## particle bursts for what the pack does not have. When either is full, new cosmetic parts are skipped.
var pack := CrazyLlamaVFX.new()
var seen := {}          # how often each pack effect was shown, for the tests
var pool: Array[CPUParticles3D] = []
var until := PackedFloat32Array()
var t := 0.0
const KINDS := {
	#            amount life speed  up  gravity size  colour                     shape
	"star": [8, 0.45, 4.0, 2.5, 6.0, 0.16, Color(1, 0.9, 0.2), "star"],
	"dust": [6, 0.5, 1.6, 1.0, 1.0, 0.24, Color(0.85, 0.8, 0.72), "ball"],
	"boom": [16, 0.6, 7.0, 4.0, 8.0, 0.42, Color(1, 0.55, 0.1), "ball"],
	"smoke": [12, 0.9, 2.5, 2.5, -1.5, 0.55, Color(0.35, 0.33, 0.33), "ball"],
	"splash": [14, 0.6, 4.0, 4.0, 14.0, 0.17, Color(0.3, 0.65, 1), "ball"],
	"heal": [10, 0.9, 0.9, 2.5, -1.0, 0.16, Color(0.4, 1, 0.5), "plus"],
	"ice": [14, 0.7, 4.0, 2.5, 8.0, 0.17, Color(0.7, 0.93, 1), "box"],
	"stink": [10, 1.4, 1.4, 1.2, -0.6, 0.45, Color(0.62, 0.78, 0.2), "ball"],
	"poof": [9, 0.4, 2.4, 1.5, 0.0, 0.3, Color(1, 1, 1), "ball"],
	"chips": [10, 0.7, 4.0, 4.0, 14.0, 0.17, Color(0.7, 0.48, 0.25), "box"],
	"sweat": [3, 0.45, 1.5, 2.0, 8.0, 0.08, Color(0.6, 0.85, 1), "ball"],
	"tears": [6, 0.7, 1.6, 2.4, 10.0, 0.08, Color(0.45, 0.75, 1), "ball"],
	"wind": [16, 0.8, 6.0, 5.0, 0.0, 0.26, Color(0.85, 0.9, 1), "box"],
}
static var _shapes := {}
static var _keep: Material      # holds on to the compiled shader of the pack between matches

func setup(count: int) -> void:
	add_child(pack)
	# Phones and browsers draw slower, so they stay one step below the chosen graphics.
	_keep = pack.get_child(0).material_override
	pack.set_quality_level(Settings.data.quality - (1 if OS.has_feature("mobile") or OS.has_feature("web") else 0))
	for i in count:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.explosiveness = 0.95
		p.direction = Vector3.UP
		p.spread = 180.0
		p.angular_velocity_min = -300.0
		p.angular_velocity_max = 300.0
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.2
		p.scale_amount_curve = Curve.new()
		p.scale_amount_curve.add_point(Vector2(0, 0.5))
		p.scale_amount_curve.add_point(Vector2(0.2, 1))
		p.scale_amount_curve.add_point(Vector2(1, 0))
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		pool.append(p)
		until.append(0.0)

func _process(dt: float) -> void:
	t += dt

## Draws one invisibly small part of some shapes, so the graphics driver prepares them now and not at the first punch.
func warm_up(at: Vector3, kinds: Array) -> void:
	for kind in kinds:
		if KINDS.has(kind): burst(kind, at, Color(0, 0, 0, 0), 0.01)
		else: pack._emit(kind, at, Vector3.ZERO, 0.3, Vector3.ONE * 0.002, Color.WHITE)

## All shapes in groups of four, one group for a frame.
func warm_up_steps() -> Array:
	var all: Array = Array(pack.meshes.keys()) + KINDS.keys()
	return range(0, all.size(), 4).map(func(i): return all.slice(i, i + 4))

## Plays an effect of the pack. `at` is on the floor, where the character stands.
func play(effect: String, at: Vector3, dir := Vector3.ZERO, strength := 1.0) -> void:
	if pack.play(effect, at, dir, strength): seen[effect] = seen.get(effect, 0) + 1

## A bomb: the effect at full size, and a ring that grows to the real blast radius.
func blast(effect: String, at: Vector3, radius: float, colour: Color) -> void:
	play(effect, at, Vector3.ZERO, clampf(radius / 2.0, 0.9, 1.7))
	pack._ring(at, Color(colour, 0.8), radius / 4.0, 0.42, 4.0, 0.07)

static func _shape(k: String) -> Mesh:
	if not _shapes.has(k):
		var f := Forge.new()
		match k:
			"ball": f.ball(Vector3.ZERO, Vector3.ONE, Color.WHITE)
			"box": f.box(Vector3.ZERO, Vector3(1, 1, 0.4), Color.WHITE)
			"plus": f.box(Vector3.ZERO, Vector3(1, 0.35, 0.35), Color.WHITE).box(Vector3.ZERO, Vector3(0.35, 1, 0.35), Color.WHITE)
			"star":
				for i in 5: f.cone(Vector3(sin(i * TAU / 5) * 0.4, cos(i * TAU / 5) * 0.4, 0), Vector3(0.5, 0.7, 0.25), Color.WHITE, Vector3(0, 0, -i * 72))
		_shapes[k] = f.build()
	return _shapes[k]

func burst(kind: String, pos: Vector3, tint := Color(0, 0, 0, 0), size := 1.0) -> void:
	for i in pool.size():
		if until[i] > t: continue
		var k: Array = KINDS[kind]
		var p := pool[i]
		p.amount = k[0]
		p.lifetime = k[1]
		p.initial_velocity_min = k[2] * 0.5 * size
		p.initial_velocity_max = k[2] * size
		p.gravity = Vector3(0, -k[4], 0)
		p.direction = Vector3(0, 1, 0)
		p.spread = clampf(180.0 - k[3] * 18.0, 40.0, 180.0)
		p.mesh = _shape(k[7])
		p.scale_amount_min = k[5] * 0.6 * size
		p.scale_amount_max = k[5] * 1.2 * size
		p.color = tint if tint.a > 0.0 else k[6]
		p.position = pos
		p.restart()
		until[i] = t + k[1] + 0.05
		return
