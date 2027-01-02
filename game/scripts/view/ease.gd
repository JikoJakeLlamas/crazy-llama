class_name Ease
extends RefCounted
## Keeps the game playable on slow devices. It counts the pictures per second and, when they stay low, first lets the others
## move their arms and legs in every second picture only, and then draws the arena coarser. If coarser does not help, because the
## processor is what is slow, it goes back to fine.
const SPAN := 2.5           # seconds of counting before each decision
var _t := -3.0              # the first seconds after loading do not count
var _n := 0
var _before := 0.0          # pictures per second before the last step
var _done := false

## Call once a picture. True: Settings.spare has changed.
func count(dt: float) -> bool:
	if _done: return false
	if dt > 0.6: _t = minf(_t, 0.0); _n = 0; return false      # the game was in the background
	_t += dt
	if _t < 0.0: return false
	_n += 1
	if _t < SPAN: return false
	var fps := _n / _t
	_t = 0.0
	_n = 0
	if Settings.spare >= 2 and _before > 0.0 and fps < _before * 1.08:
		Settings.spare -= 1
		_done = true
		return true
	if fps > minf(36.0, Settings.data.fps * 0.8) or Settings.spare >= 3: return false
	_before = fps
	Settings.spare += 1
	return true
