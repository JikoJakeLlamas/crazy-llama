class_name Hazard
extends RefCounted
## A moving or timed hazard. Its state is a pure function of match time, so the server and
## every client agree without any network traffic.

## HAMMER slams a circle, FALLING drops on a rectangle, SPIN is the bars of the merry-go-round.
enum Kind { HAMMER, STEAM, PENDULUM, FALLING, ROLLER, SPIN }

var kind := Kind.HAMMER
var x := 0.0        # centre
var z := 0.0
var w := 1.0        # half extent on x, or radius
var d := 1.0        # half extent on z
var x2 := 0.0       # roller end point
var z2 := 0.0
var period := 4.0
var offset := 0.0
var dmg := 10
var knock := 6.0
var lift := 0.0     # how high it hangs at rest, or the height of a pendulum's axle
var rope := 0.0
var spin := 0.0
var part := ""      # the mesh that moves
const WARN := 1.2
const SWING := 0.75
const DROP := {Kind.HAMMER: 0.12, Kind.FALLING: 0.35}

func phase(t: float) -> float:
	return fposmod(t + offset, period)

func cycle(t: float) -> int:
	return int(floor((t + offset) / period))

## 0 = idle, 0..1 = warning, 1 = dangerous right now.
func warning(t: float) -> float:
	var p := phase(t)
	match kind:
		Kind.HAMMER, Kind.FALLING:
			var hit := period - 0.2
			if p >= hit: return 1.0
			return clampf((p - (hit - WARN)) / WARN, 0.0, 0.99)
		Kind.STEAM:
			var on := period - 1.5
			if p >= on: return 1.0
			return clampf((p - (on - WARN)) / WARN, 0.0, 0.99)
		Kind.ROLLER:
			if p < period * 0.6: return 1.0
			return clampf((p - (period - WARN)) / WARN, 0.0, 0.99)
	return 1.0

## Centre of the dangerous part. For what falls, y is how far it still is from the ground.
func at(t: float) -> Vector3:
	match kind:
		Kind.HAMMER, Kind.FALLING:
			var p := phase(t)
			var hit := period - 0.2
			var fall: float = DROP[kind]
			var y := lift
			if p >= hit: y = 0.0
			elif p > hit - fall: y = lift * (1.0 - pow(1.0 - (hit - p) / fall, 2.0))
			elif p < 1.0: y = lift * p
			return Vector3(x, y, z)
		Kind.PENDULUM:
			var a := angle(t)
			return Vector3(x, lift - cos(a) * rope, z + sin(a) * rope)
		Kind.ROLLER:
			var k := phase(t) / (period * 0.6)
			if k > 1.0: return Vector3(x, -20, z)
			return Vector3(lerpf(x, x2, k), w, lerpf(z, z2, k))
	return Vector3(x, 0, z)

func angle(t: float) -> float:
	return t * spin if kind == Kind.SPIN else sin((t + offset) * TAU / period) * SWING

## Is a character standing at p touched right now?
func touches(p: Vector3, t: float) -> bool:
	var dx := p.x - x
	var dz := p.z - z
	match kind:
		Kind.HAMMER: return warning(t) >= 1.0 and p.y < 1.5 and Vector2(dx, dz).length() < w + 0.3
		Kind.STEAM: return warning(t) >= 1.0 and p.y < 2.2 and absf(dx) < w and absf(dz) < d
		Kind.FALLING: return warning(t) >= 1.0 and p.y < 1.5 and absf(dx) < w + 0.3 and absf(dz) < d + 0.3
		Kind.PENDULUM:
			var c := at(t)
			return absf(dx) < w + 0.3 and Vector2(p.y + 0.8 - c.y, p.z - c.z).length() < d + 0.4
		Kind.ROLLER:
			var c := at(t)
			return c.y > 0.0 and p.y < w * 1.7 and Vector2(p.x - c.x, p.z - c.z).length() < w + 0.3
		Kind.SPIN:
			var r := Vector2(dx, dz)
			if p.y > 1.9 or r.length() > w + 0.3: return false
			# Four bars. Distance to the nearest one.
			var a := fposmod(atan2(-dz, dx) - angle(t) + PI / 4, PI / 2) - PI / 4
			return r.length() < 0.5 or absf(sin(a)) * r.length() < 0.35
	return false

## Everything the hazard can ever touch, as a rectangle on the ground.
func footprint() -> Rect2:
	match kind:
		Kind.PENDULUM:
			var reach := sin(SWING) * rope + d
			return Rect2(x - w, z - reach, w * 2.0, reach * 2.0)
		Kind.ROLLER:
			return Rect2(minf(x, x2) - w, minf(z, z2) - w, absf(x2 - x) + w * 2.0, absf(z2 - z) + w * 2.0)
	return Rect2(x - w, z - d, w * 2.0, d * 2.0)
