class_name Clip
extends RefCounted
## A motion bought from Meshy, made for our bones by tools/clips_from_meshy.js. It moves the body; the face stays with Rig.
const SEAM := 0.35        # a motion that ends elsewhere than it began flows back during this time, so it can repeat
const BONES := [Rig.B.HIPS, Rig.B.CHEST, Rig.B.HEAD, Rig.B.ARM_L, Rig.B.FORE_L, Rig.B.ARM_R, Rig.B.FORE_R, Rig.B.LEG_L, Rig.B.SHIN_L, Rig.B.LEG_R, Rig.B.SHIN_R]
static var _all := {}
var fps := 24.0
var frames := 0
var length := 0.0
var repeats := false
var _rot: PackedByteArray
var _hips := PackedVector3Array()

static func named(n: String) -> Clip:
	if _all.is_empty():
		var d: Dictionary = (load("res://clips/clips.json") as JSON).data
		for k: String in d:
			var c := Clip.new()
			c.fps = d[k].fps
			c.frames = int(d[k].frames)
			c.length = (c.frames - 1) / c.fps
			c._rot = Marshalls.base64_to_raw(d[k].rot)
			for i in c.frames: c._hips.append(Vector3(d[k].hips[i * 3], d[k].hips[i * 3 + 1], d[k].hips[i * 3 + 2]) / 1000.0)
			c.repeats = k in ["FunnyDancing_01", "Angry_To_Tantrum_Sit"]
			_all[k] = c
	return _all[n]

## The turn of bone number i of BONES at a time between 0 and `length`.
func turn(i: int, at: float) -> Quaternion:
	var f := clampf(at * fps, 0.0, frames - 1.0)
	var k := mini(int(f), frames - 2)
	return _key(k * BONES.size() + i).slerp(_key((k + 1) * BONES.size() + i), f - k).slerp(_key(i), _back(at))

func _key(k: int) -> Quaternion:
	return Quaternion(_rot.decode_s16(k * 8), _rot.decode_s16(k * 8 + 2), _rot.decode_s16(k * 8 + 4), _rot.decode_s16(k * 8 + 6)).normalized()

## How far the hips are from where they stand at rest. Sideways it counts from the first moment.
func hips(at: float) -> Vector3:
	var f := clampf(at * fps, 0.0, frames - 1.0)
	var k := mini(int(f), frames - 2)
	return _hips[k].lerp(_hips[k + 1], f - k).lerp(_hips[0], _back(at)) - Vector3(_hips[0].x, 0, _hips[0].z)

func _back(at: float) -> float:
	return smoothstep(length - SEAM, length, at) if repeats else 0.0
