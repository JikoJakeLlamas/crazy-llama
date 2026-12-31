class_name Mover
extends RefCounted
## A platform that slides back and forth, sinks for a moment, or turns.
var x := 0.0        # low corner, or the middle of a turning platform
var z := 0.0
var w := 3.0
var d := 3.0
var h := 0.0        # height of its top
var amp := Vector2.ZERO
var period := 8.0
var offset := 0.0
var sinks := false
var spin := 0.0     # radians per second. The floor of a turning platform is a Solid.
var radius := 0.0

func corner(t: float) -> Vector2:
	var s := sin((t + offset) * TAU / period)
	return Vector2(x + amp.x * s, z + amp.y * s)

func top(t: float) -> float:
	if not sinks: return h
	var p := fposmod(t + offset, period) / period
	var k := 0.0
	if p >= 0.6: k = (p - 0.6) / 0.1 if p < 0.7 else 1.0 if p < 0.9 else (1.0 - p) / 0.1
	return h - 0.8 * k

## Sinking platforms shake before they go.
func shaking(t: float) -> bool:
	var p := fposmod(t + offset, period) / period
	return sinks and p > 0.45 and p < 0.6

func has(px: float, pz: float, t: float) -> bool:
	if spin != 0.0: return false
	var c := corner(t)
	return px >= c.x and pz >= c.y and px < c.x + w and pz < c.y + d

## How fast it moves someone who stands at p.
func carry(p: Vector3, t: float) -> Vector2:
	if spin != 0.0:
		var r := Vector2(p.x - x, p.z - z)
		return Vector2(r.y, -r.x) * spin if r.length() < radius and p.y < 1.0 else Vector2.ZERO
	if has(p.x, p.z, t) and absf(top(t) - p.y) < 0.2: return amp * cos((t + offset) * TAU / period) * TAU / period
	return Vector2.ZERO
