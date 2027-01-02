class_name Plumes
extends MultiMeshInstance3D
## Smoke, steam and mist of an arena, all of it in one draw call. Nothing is calculated here while the match runs:
## plume.gdshader moves every puff by itself.
var _list: Array = []        # [Transform3D, Color, custom]
var _look := ShaderMaterial.new()
static var _ball: SphereMesh

## `hot` 1 glows at its root. `base`: how wide it starts, `spread`: how far it drifts apart. The alpha of `colour` is how thick it is.
func smoke(at: Vector3, count: int, size: float, rise: float, life: float, colour: Color, base := 0.2, spread := 0.5, hot := 0.0) -> Plumes:
	var n := maxi(2, roundi(count * (0.6 if Settings.data.quality == 0 else 1.0)))
	for i in n:
		var k := (i + 0.5) / n
		# Anything the shader has to know that is the same for a whole plume travels in the unused corner of the matrix.
		_list.append([Transform3D(Basis(Vector3(base, 0, 0), Vector3(0, spread, 0), Vector3(0, 0, hot)), at), colour,
			Color(k + _list.size() * 0.618, life * (0.85 + 0.3 * fposmod(k * 7.3, 1.0)), rise, size)])
	return self

func build() -> Plumes:
	if not _ball:
		_ball = SphereMesh.new()
		_ball.radius = 0.5; _ball.height = 1.0; _ball.radial_segments = 14; _ball.rings = 7
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = _ball
	multimesh.instance_count = _list.size()
	var box := AABB(_list[0][0].origin, Vector3.ZERO)
	for i in _list.size():
		multimesh.set_instance_transform(i, _list[i][0])
		multimesh.set_instance_color(i, _list[i][1])
		multimesh.set_instance_custom_data(i, _list[i][2])
		box = box.expand(_list[i][0].origin).expand(_list[i][0].origin + Vector3.UP * _list[i][2].b)
	custom_aabb = box.grow(5.0)
	_look.shader = preload("res://scripts/view/plume.gdshader")
	_look.set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	material_override = _look
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return self

func animate(t: float, strength := 1.0) -> void:
	visible = strength > 0.01
	_look.set_shader_parameter("moment", fposmod(t, 3600.0))
	_look.set_shader_parameter("strength", strength)
