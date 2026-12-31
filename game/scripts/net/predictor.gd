class_name Predictor
extends RefCounted
## Runs the local character immediately and corrects it when the server answers.

var me := SimPlayer.new()
var arena: Arena
var seq := 0
var pending: Array = []      # [seq, mv, press]
var server_tick := 0
var prev := Vector3.ZERO
var error := Vector3.ZERO    # visual offset that fades out after a correction
var ready := false
var corrections := 0
var item_uses := 0

func _init(a: Arena) -> void:
	arena = a

func tick(mv: Vector2, press: int) -> PackedByteArray:
	seq += 1
	pending.append([seq, mv, press])
	if pending.size() > 45: pending.pop_front()
	prev = me.pos
	if ready: me.step(mv, press, arena, (server_tick + pending.size()) * SimPlayer.DT)
	error *= 0.8
	# The last three inputs are sent every time, so a lost packet rarely matters.
	var n := mini(3, pending.size())
	var b := PackedByteArray()
	b.resize(1 + n * 7)
	b.encode_u8(0, n)
	for i in n:
		var q: Array = pending[pending.size() - n + i]
		var o := 1 + i * 7
		b.encode_u32(o, q[0])
		b.encode_s8(o + 4, clampi(roundi(q[1].x * 127.0), -127, 127))
		b.encode_s8(o + 5, clampi(roundi(q[1].y * 127.0), -127, 127))
		b.encode_u8(o + 6, q[2])
	return b

func correct(tick_: int, own: PackedByteArray, yaw: float) -> void:
	if own.size() < 53: return
	server_tick = tick_
	var ack := own.decode_u32(0)
	while not pending.is_empty() and pending[0][0] <= ack: pending.pop_front()
	var before := me.pos
	me.pos = Vector3(own.decode_float(4), own.decode_float(8), own.decode_float(12))
	me.vel = Vector3(own.decode_float(16), own.decode_float(20), own.decode_float(24))
	me.state_t = own.decode_float(28)
	me.launch_left = own.decode_float(32)
	me.cd_dodge = own.decode_float(36)
	me.speed_mul = own.decode_u16(40) / 1000.0
	me.can_dodge = own.decode_u8(42) & 1 != 0
	me.on_floor = own.decode_u8(42) & 2 != 0
	me.tired = own.decode_u8(42) & 4 != 0
	item_uses = own.decode_u8(43)
	me.state = own.decode_u8(44) as SimPlayer.St
	me.poop_t = own.decode_float(45)
	me.energy = own.decode_float(49)
	me.yaw = yaw
	var p := me.pos
	for i in pending.size():
		prev = p
		me.step(pending[i][1], pending[i][2], arena, (tick_ + i + 1) * SimPlayer.DT)
		p = me.pos
	if not ready:
		ready = true
		prev = me.pos
		return
	var d := before - me.pos
	if d.length() > 0.05: corrections += 1
	error = Vector3.ZERO if d.length() > 3.0 else error + d
	prev += Vector3.ZERO

func view_pos(f: float) -> Vector3:
	return prev.lerp(me.pos, f) + error
