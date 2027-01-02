class_name Rig
extends Node3D
## The shared cartoon body: one skinned mesh, 17 bones and procedural poses.
## The same rig drives every look, the menu scene and the winners' stage. See Avatar for the meshes.

enum B { HIPS, CHEST, HEAD, BROW_L, BROW_R, EYES, MOUTH, ARM_L, FORE_L, ARM_R, FORE_R, LEG_L, SHIN_L, LEG_R, SHIN_R, SMILE, LID }
const PARENT := [-1, 0, 1, 2, 2, 2, 2, 1, 7, 1, 9, 0, 11, 0, 13, 2, 2]
const St := SimPlayer.St

static var _muck_mesh: ArrayMesh
static var _drip_mesh: ArrayMesh
var skel := Skeleton3D.new()
var body := MeshInstance3D.new()
var item := MeshInstance3D.new()
var chr := -1
var rest: PackedVector3Array      # where the bones of this body stand, then how the eyelids close (two entries per style of eye)
# animation inputs
var speed := 0.0
var on_floor := true
var state := St.NORMAL
var atk := 0
var atk_t := 9.0
var move := 0
var held_item := 0
var holding := false
var poop := false
var dizzy := false
var frozen := false
var stage := 0          # 0 = gameplay, 1.. = winner poses, -1.. = loser poses
var t := randf() * 10.0
var _cur: Array[Vector3] = []
var _tgt: Array[Vector3] = []
var _blink := 2.0
var _idle_at := 3.0
var _idle := 0
var _idle_t := 0.0
var _squash := 0.0
var _hurt := 0.0
var _mood := 0.0        # corners of the mouth: -1 down, 1 up
var _shut := 0.0        # the eyelids: 0 open, 1 closed, below 0 wide open
var _open := 0.0        # the mouth: 0 closed, 1 shouts
var _pick := 9.0
var _throw := 9.0
var _state_t := 0.0
var _last_state := St.NORMAL
var _tilt := Vector3.ZERO
var _lift := 0.0
var _lunge := 0.0       # the body thrown forward by a move
var _phase := 0.0       # of the steps, grows with the way walked
var muck: MeshInstance3D          # the poop on the face, made when first needed
var _muck_t := 9.0      # since it landed
var _muck_size := 0.0
var _had_poop := false
var clip := ""          # the motion that plays instead of the poses made here, see Clip
var clip_t := 0.0
var iced := false       # inside a block of ice, see GameView
const ICED := 99
var dances := true       # now and then, while standing around
var own_clip := false   # clip and clip_t are set from outside
var _stage_t := 0.0
## What people do who stand around: motion, first and last second. 3 is a pose made here. While the look is chosen only
## the quiet poses of _action for 1 to 4 are shown.
const IDLES := {1: ["Idle_03", 0.3, 4.1], 2: ["Confused_Scratch", 0.5, 4.8], 4: ["Idle", 0.0, 3.9], 5: ["FunnyDancing_01", 3.3, 6.9], 6: ["butt", 0.9, 4.9], 7: ["armpit", 0.1, 3.7],
	8: ["sleep", 0.1, 5.8], 9: ["chicken", 0.1, 4.6], 10: ["FunnyDancing_03", 0.3, 3.9], 11: ["Idle_02", 0.0, 1.8]}
const IDLE_BAG := [1, 2, 3, 4, 11, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10]
## Winners from stage 6 on, losers from -6 on.
const PARTY := ["FunnyDancing_01", "FunnyDancing_02", "FunnyDancing_03", "Bubble_Dance", "Pod_Baby_Groove", "Victory_Cheer", "Happy_jump_f", "chicken", "Proud_Strut"]
const SORROW := ["Angry_To_Tantrum_Sit", "sliding_stumble", "sleep", "Confused_Scratch"]
const TRIP_FROM := 4.4       # before that the one who trips slides down a hill
var _clip_k := 0.0      # how much of it is mixed in
var _clip_was := ""
var _clip_part := 0     # 0 = the whole body, 1 = from the waist up, 2 = hips and legs, 3 = all but the place
var _reel := 9.0        # since a hit, for the stagger
var _gait := 0          # 0 = plain, 1 = waddles like a penguin, 2 = funky, 3 = proud; drawn anew with every walk
var _style := 0         # drawn anew with every jump, hit and fall, so that they differ
var _air := 0.0         # seconds off the floor
var _ran := 0.0         # seconds of sprinting
var _tired := 0.0       # how long the legs stay heavy after running until nothing was left
var _came_from := St.NORMAL

func _init() -> void:
	for i in B.size():
		skel.add_bone(B.keys()[i])
		if PARENT[i] >= 0: skel.set_bone_parent(i, PARENT[i])
		_cur.append(Vector3.ZERO)
		_tgt.append(Vector3.ZERO)
	add_child(skel)
	skel.add_child(body)
	body.skeleton = NodePath("..")
	add_child(item)

## `fine` shows the full model, for close-ups with only a few characters.
func set_character(c: int, fine := false) -> void:
	if c == chr: return
	chr = c
	body.mesh = Avatar.mesh(c, fine)
	var r := Avatar.rest(c)
	if r == rest: return
	rest = r
	for i in B.size():
		var local := rest[i] - (rest[PARENT[i]] if PARENT[i] >= 0 else Vector3.ZERO)
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, local))
		skel.set_bone_pose_position(i, local)
	body.skin = skel.create_skin_from_rest_transforms()

# ---------------------------------------------------------------- one-shot reactions

func hurt() -> void: _hurt = 0.45; _squash = 1.0; _reel = 0.0; _style = randi()
func squash() -> void: _squash = 1.0
func picked() -> void: _pick = 0.0; _squash = 0.6
func threw() -> void: _throw = 0.0
## `move` picks one of the looks of a punch or kick, see _punch and _kick.
func attack(kind: int, move_ := 0) -> void: atk = kind; move = move_; atk_t = 0.0

# ---------------------------------------------------------------- posing

func _set_pose(b: int, x: float, y := 0.0, z := 0.0) -> void:
	_tgt[b] = Vector3(x, y, z)

func animate(dt: float) -> void:
	t += dt
	_stage_t += dt
	_phase += dt * 2.3 * clampf(speed, 1.2, 9.0)
	atk_t += dt; _pick += dt; _throw += dt
	_hurt = maxf(0.0, _hurt - dt)
	_reel += dt
	if on_floor or state != St.NORMAL: _air = 0.0
	else:
		if _air == 0.0: _style = randi()
		_air += dt
	if speed > 6.0 and state == St.NORMAL: _ran += dt; _tired = 0.0
	else:
		if _ran > 0.75: _tired = 2.6
		_ran = 0.0
		_tired = maxf(0.0, _tired - dt)
	if state != _last_state:
		_came_from = _last_state
		if state == St.DEAD or state == St.SLIP: _style = randi()
		_last_state = state
		_state_t = 0.0
	_state_t += dt
	for i in _tgt.size(): _tgt[i] = Vector3.ZERO
	_tilt = Vector3.ZERO
	_lift = 0.0
	_lunge = 0.0
	var brow := 0.0         # positive = angry, negative = worried
	var brow_y := 0.0
	var eyes := 1.0
	var mouth := Vector3.ONE
	var rate := 16.0
	if stage != 0:
		var r := _stage_pose()
		brow = r[0]; eyes = r[1]; mouth = r[2]
		rate = 9.0
	else:
		match ICED if iced else int(state):
			ICED:
				# Caught in the middle of a shout, both arms up.
				_set_pose(B.ARM_L, -2.35, 0, 0.62); _set_pose(B.ARM_R, -2.0, 0, -0.72)
				_set_pose(B.FORE_L, -0.75); _set_pose(B.FORE_R, -1.05)
				_set_pose(B.HEAD, -0.32, 0.22, 0.16); _set_pose(B.CHEST, -0.1)
				_set_pose(B.LEG_L, -0.5, 0, 0.12); _set_pose(B.LEG_R, 0.35, 0, -0.1); _set_pose(B.SHIN_L, 0.7); _set_pose(B.SHIN_R, 0.5)
				brow = -0.9; eyes = 1.4; mouth = Vector3(1.2, 3.0, 1)
				rate = 26.0 if _state_t < 0.22 else 0.0
			St.SWIM:
				# Dog paddle with crawling arms: nobody swims nicely in water this cold.
				var go := clampf(speed / 2.2, 0.0, 1.0)
				var a := t * lerpf(9.0, 15.0, go)
				_tilt.x = lerpf(0.05, 0.62, go)
				_tilt.z = sin(a) * lerpf(0.05, 0.16, go)
				var shiver := sin(t * 47.0) * 0.07
				_set_pose(B.ARM_L, lerpf(-1.25 + sin(a) * 0.5, -1.75 + sin(a) * 1.35, go), 0, lerpf(1.0 + cos(a) * 0.3, 0.22, go) + shiver)
				_set_pose(B.ARM_R, lerpf(-1.25 - sin(a) * 0.5, -1.75 - sin(a) * 1.35, go), 0, lerpf(-1.0 + cos(a) * 0.3, -0.22, go) + shiver)
				_set_pose(B.FORE_L, -0.45 - maxf(0.0, cos(a)) * 0.6); _set_pose(B.FORE_R, -0.45 - maxf(0.0, -cos(a)) * 0.6)
				_set_pose(B.LEG_L, sin(a * 1.4) * 0.6); _set_pose(B.LEG_R, -sin(a * 1.4) * 0.6)
				_set_pose(B.SHIN_L, 0.45); _set_pose(B.SHIN_R, 0.45)
				_set_pose(B.HEAD, lerpf(-0.28, -0.72, go), shiver * 1.5 + sin(t * 3.1) * 0.22 * (1.0 - go), shiver)
				_set_pose(B.CHEST, 0.0, sin(a) * 0.22 * go, 0.0)
				brow = -0.9; eyes = 1.35; mouth = Vector3(1.25, 1.7 + 0.9 * absf(sin(t * 19.0)), 1)      # the teeth chatter
				rate = 22.0
			St.FREEZE:
				rate = 0.0
				mouth = Vector3(1.3, 0.4, 1)
			St.STUN:
				if _state_t > 0.3:
					_set_pose(B.HEAD, sin(t * 7) * 0.25, 0, cos(t * 7) * 0.3)
					_set_pose(B.CHEST, 0.15, 0, sin(t * 7) * 0.12)
				else: _set_pose(B.CHEST, -0.45); _set_pose(B.HEAD, -0.4)
				_set_pose(B.ARM_L, -0.5, 0, 0.6); _set_pose(B.ARM_R, -0.5, 0, -0.6)
				_set_pose(B.LEG_L, -0.2, 0, 0.15); _set_pose(B.LEG_R, 0.2, 0, -0.15)
				brow = -0.6; eyes = 0.5; mouth = Vector3(0.8, 2.0, 1)
			St.SLIP:
				_tilt.x = -minf(_state_t * 7.0, 1.45)
				_lift = 0.12
				_flail(1.0)
				brow = -0.8; eyes = 1.35; mouth = Vector3(1.0, 2.6, 1)
			St.LAUNCH, St.HELD:
				_flail(1.0)
				if state == St.LAUNCH: _tilt.x = -_state_t * 9.0; _lift = 0.35
				else: _tilt.x = -1.45; _lift = 0.05
				brow = -0.8; eyes = 1.35; mouth = Vector3(1.2, 3.0, 1)
			St.GETUP:
				var k := clampf(_state_t / 0.5, 0, 1)
				_tilt.x = -1.45 * (1.0 - k)
				_lift = 0.15 * (1.0 - k)
				_set_pose(B.HEAD, 0.4 * sin(k * PI), sin(t * 14) * 0.5 * (1 - k))
				_set_pose(B.ARM_L, -0.9 * (1 - k)); _set_pose(B.ARM_R, -0.9 * (1 - k))
				brow = -0.3; eyes = 0.6
			St.SINK:
				# Up to the neck in sand: both arms wave above the head until they are gone too.
				var wild := 0.35 + minf(_state_t, 1.5) * 0.25
				_set_pose(B.ARM_L, -2.95 + sin(t * 13.0) * wild * 0.5, 0, 0.35 + cos(t * 11.0) * wild)
				_set_pose(B.ARM_R, -2.95 + cos(t * 12.0) * wild * 0.5, 0, -0.35 + sin(t * 11.7) * wild)
				_set_pose(B.FORE_L, -0.25 + sin(t * 15.0) * 0.3); _set_pose(B.FORE_R, -0.25 + cos(t * 14.0) * 0.3)
				_set_pose(B.HEAD, -0.55, sin(t * 7.0) * 0.45, cos(t * 6.0) * 0.12)
				_set_pose(B.CHEST, -0.12, sin(t * 6.0) * 0.25, cos(t * 7.5) * 0.14)
				brow = -0.9; eyes = 1.4; mouth = Vector3(1.1, 3.0, 1)
			St.DEAD:
				brow = -0.8; eyes = 0.12; mouth = Vector3(1.0, 1.8, 1)
			St.DODGE:
				_tilt.x = _state_t / 0.28 * TAU
				_lift = 0.4
				_set_pose(B.HEAD, 0.7); _set_pose(B.CHEST, 0.6)
				for b in [B.LEG_L, B.LEG_R]: _set_pose(b, -1.8)
				for b in [B.SHIN_L, B.SHIN_R]: _set_pose(b, 1.9)
				for b in [B.ARM_L, B.ARM_R]: _set_pose(b, -1.2)
				rate = 30.0
			_:
				_locomotion()
				var e := _action()
				brow = e[0]; eyes = e[1]; mouth = e[2]
				if atk_t < 0.45: rate = 34.0
	if _hurt > 0.0 and state != St.FREEZE:
		brow = -0.9; eyes = 0.25; mouth = Vector3(1.2, 1.8, 1)
	if poop and not _had_poop: _muck_t = 0.0; _squash = 1.0
	_had_poop = poop
	_muck_t += dt
	if poop:
		if state in [St.NORMAL, St.ATTACK]: _grope()
		brow = -0.8; eyes = 0.08; mouth = Vector3(1.3, 2.2, 1)
	if dizzy and state == St.NORMAL:
		# One hand on the nose.
		_set_pose(B.ARM_R, -1.6, -0.5, 0.0); _set_pose(B.FORE_R, -1.5)
		_set_pose(B.HEAD, sin(t * 5) * 0.12, 0, cos(t * 5) * 0.2)
		brow = -0.6; eyes = 0.45
	_blink -= dt
	if _blink < 0.0 and not iced:
		eyes = 0.08
		if _blink < -0.12: _blink = randf_range(1.5, 4.5)
	_choose_clip(dt)
	_tgt[B.BROW_L] = Vector3(0, 0, brow * 0.32)
	_tgt[B.BROW_R] = Vector3(0, 0, -brow * 0.32)
	if rate > 0.0:
		var k2 := 1.0 - exp(-rate * dt)
		for i in _cur.size():
			_cur[i] = _cur[i].lerp(_tgt[i], k2)
			skel.set_bone_pose_rotation(i, Quaternion.from_euler(_cur[i]))
	var moved := _play_clip() if _clip_k > 0.0 and rate > 0.0 else Vector3.ZERO
	if _clip_k > 0.0 and _clip_part != 1:
		_lift *= 1.0 - _clip_k
		_tilt *= 1.0 - _clip_k
	# The face is painted on one mesh. Soft bones squash, turn and bend its parts.
	# The lids slide over the balls, which curve away below them.
	_shut = move_toward(_shut, clampf((1.0 - eyes) / 0.9, -0.14, 1.0), dt * 14.0)
	var close := rest[B.size() + Avatar.pick(chr, Avatar.EYES)]
	skel.set_bone_pose_position(B.EYES, rest[B.EYES] - rest[B.HEAD] - Vector3(0, close.x * _shut, close.y * _shut + close.z * _shut * _shut - 0.01 * clampf(_shut * 2.0, 0.0, 1.0)))
	skel.set_bone_pose_position(B.LID, rest[B.LID] - rest[B.HEAD] + Vector3(0, 0, rest[B.size() + Avatar.COUNT[Avatar.EYES] + Avatar.pick(chr, Avatar.EYES)].x * lerpf(_shut, _shut * _shut, 0.3) + 0.004 * maxf(0.0, _shut)))
	# The lips rest closed. MOUTH is the lower lip and opens them, SMILE holds both corners.
	_open = move_toward(_open, clampf((mouth.y - 1.0) * 0.5, 0.0, 1.0), dt * 9.0)
	_mood = move_toward(_mood, -1.0 if brow < -0.5 else 1.0 if _open > 0.3 and brow < 0.5 and mouth.x > 1.1 else 0.35 if absf(brow) < 0.25 else 0.0, dt * 8.0)
	var wide := Vector3(lerpf(1.0, mouth.x, 0.4) * (1.0 - 0.18 * _open), 1, 1)
	var at := rest[B.MOUTH] - rest[B.HEAD]
	skel.set_bone_pose_scale(B.MOUTH, wide)
	skel.set_bone_pose_scale(B.SMILE, wide)
	# Her chin runs back, his does not: the lip must not sink into it.
	var back := -0.2 if Avatar.pick(chr, Avatar.GENDER) == 1 else 0.1
	skel.set_bone_pose_position(B.MOUTH, at + Vector3(0, -1, back) * 0.04 * _open)
	skel.set_bone_pose_position(B.SMILE, at + Vector3(0, _mood * (0.011 if _mood > 0.0 else 0.015), 0))
	brow_y = 0.02 if eyes > 1.2 else 0.0
	for b in [B.BROW_L, B.BROW_R]: skel.set_bone_pose_position(b, rest[b] - rest[B.HEAD] + Vector3(0, brow_y, 0))
	_squash = maxf(0.0, _squash - dt * 4.5)
	var q := sin(_squash * PI) * 0.28
	skel.scale = Vector3(1 + q, 1 - q, 1 + q)
	# Tumbling turns around the belly, not the feet.
	var pivot := Vector3(0, 0.75, 0)
	var basis_ := Basis.from_euler(_tilt)
	skel.basis = basis_ * Basis.from_scale(skel.scale)
	skel.position = (pivot - basis_ * pivot) * clampf(absf(_tilt.x), 0, 1) + Vector3(0, _lift - (0.6 if absf(_tilt.x) > 1.2 and state in [St.DEAD, St.SLIP, St.GETUP] else 0.0), _lunge) + moved
	_place_item()
	_place_muck(dt)

## Which motion from Meshy fits what is going on. Punches, kicks and throws stay in code, because they must land on time.
func _choose_clip(dt: float) -> void:
	if own_clip: _clip_k = 1.0; _clip_was = clip; _clip_part = 0; return
	var was := clip
	clip = ""
	var part := 0
	var busy := atk_t < 0.45 or _throw < 0.3 or _pick < 0.28
	var hands := held_item > 0 or holding or poop or dizzy        # the arms have something else to do
	if stage >= 6: clip = PARTY[stage - 6]; clip_t = fposmod(_stage_t, Clip.named(clip).length)
	elif stage <= -6:
		clip = SORROW[-stage - 6]
		var from := TRIP_FROM if stage == -7 else 0.0
		clip_t = from + fposmod(_stage_t, Clip.named(clip).length - from)
	elif stage != 0: pass
	elif iced: pass
	elif state == St.DEAD:
		# Flies back, lands on the neck and lies flat. Someone who was thrown is in the air already.
		var thrown := _came_from == St.LAUNCH
		match _style % 3:
			0: clip = "Knock_Down"; clip_t = _state_t * 1.6 + (0.5 if thrown else 0.0)
			1: clip = "BeHit_FlyUp"; clip_t = _state_t * 1.15 + (0.3 if thrown else 0.0)
			2: clip = "falling_down"; clip_t = _state_t * 1.7 + (0.7 if thrown else 0.35)
		clip_t = minf(clip_t, Clip.named(clip).length)
	elif state == St.SLIP: clip = "falling_down"; clip_t = minf(0.45 + _state_t * 1.9, Clip.named(clip).length)
	elif state == St.GETUP: clip = "Stand_Up1"; clip_t = lerpf(2.0, 5.3, clampf(_state_t / 0.5, 0.0, 1.0))
	elif state == St.NORMAL or state == St.STUN:
		if _reel < 0.5 and not busy and not hands:
			if _style % 2 == 0: clip = "Face_Punch_Reaction"; clip_t = 0.62 + _reel * 1.9
			else: clip = "Slap_Reaction"; clip_t = 0.8 + _reel * 2.6
			part = 1 if speed > 1.0 or not on_floor else 0
		elif state == St.STUN:
			if _state_t > 0.3: clip = "Stumble_Walk"; clip_t = fposmod(_state_t * 1.2, Clip.named(clip).length)
		elif state == St.NORMAL and not on_floor and not busy and not hands:
			# The rules move the body up and down, the motion only holds it.
			if _style % 2 == 0: clip = "Regular_Jump"; clip_t = minf(0.60 + _air * 0.9, 1.05)
			else: clip = "Happy_jump_f"; clip_t = minf(0.72 + _air * 0.8, 1.15)
			part = 3
		elif state == St.NORMAL and on_floor and not busy:
			if speed > 6.0:
				clip = "Running" if chr % 2 == 0 else "Run_02"; clip_t = fposmod(clip_t + dt * speed * 0.19, Clip.named(clip).length)
				part = 2 if hands else 0
			elif speed > 0.4 and dizzy and held_item == 0 and not holding and not poop:
				clip = "Stumble_Walk"; clip_t = fposmod(clip_t + dt * 1.5, Clip.named(clip).length)
			elif speed > 0.4 and held_item > 2 and _in_front():
				clip = "Carry_Heavy_Object_Walk"; clip_t = fposmod(clip_t + dt * 2.0, Clip.named(clip).length)
				part = 1
			elif speed > 0.4 and _tired > 0.0 and not hands:
				clip = "tired"; clip_t = fposmod(clip_t + dt * 1.5, Clip.named(clip).length)
			elif speed > 0.4 and speed < 2.6 and not hands and _gait != 0:
				clip = "Sneaky_Walk"; clip_t = fposmod(clip_t + dt * clampf(speed * 1.2, 0.8, 2.6), Clip.named(clip).length)
			elif speed > 0.4 and _gait > 0 and not hands:
				clip = ["penguin_walk", "Funky_Walk", "Proud_Strut"][_gait - 1]; clip_t = fposmod(clip_t + dt * 2.0, Clip.named(clip).length)
				part = 1
			elif dances and IDLES.has(_idle) and not hands: clip = IDLES[_idle][0]; clip_t = IDLES[_idle][1] + _idle_t
	if clip == "" and was != "" and busy:
		# Hand over at once, or the clip would hold back the punch.
		for b in Clip.BONES: _cur[b] = skel.get_bone_pose_rotation(b).get_euler()
		_clip_k = 0.0
	if clip != "" and was != "" and (clip != was or part != _clip_part):
		for b in Clip.BONES: _cur[b] = skel.get_bone_pose_rotation(b).get_euler()
		_clip_k = 0.0
	_clip_k = move_toward(_clip_k, 1.0 if clip != "" else 0.0, dt * 9.0)
	if clip != "": _clip_was = clip; _clip_part = part

## Carries a thing before the chest: not a weapon, and nothing held overhead.
func _in_front() -> bool:
	var d := Defs.item(held_item)
	return d.kind != ItemDef.Kind.MELEE and not d.heavy

## Mixes the running clip over the pose. The result is where it carries the whole body.
func _play_clip() -> Vector3:
	var c := Clip.named(_clip_was)
	var k := smoothstep(0.0, 1.0, _clip_k)
	for i in Clip.BONES.size():
		var b: int = Clip.BONES[i]
		var upper := b in [B.CHEST, B.HEAD, B.ARM_L, B.FORE_L, B.ARM_R, B.FORE_R]
		if (_clip_part == 1 and not upper) or (_clip_part == 2 and upper): continue
		skel.set_bone_pose_rotation(b, skel.get_bone_pose_rotation(b).slerp(c.turn(i, clip_t), k))
	return c.hips(clip_t) * k if _clip_part == 0 or _clip_part == 2 else Vector3.ZERO

func _flail(k: float) -> void:
	_set_pose(B.ARM_L, -2.2 + sin(t * 23) * 0.9 * k, 0, 0.7 + cos(t * 19) * 0.5)
	_set_pose(B.ARM_R, -2.2 + cos(t * 21) * 0.9 * k, 0, -0.7 - sin(t * 20) * 0.5)
	_set_pose(B.LEG_L, sin(t * 22) * 1.0 * k); _set_pose(B.LEG_R, -sin(t * 22) * 1.0 * k)
	_set_pose(B.SHIN_L, 0.6); _set_pose(B.SHIN_R, 0.6)
	_set_pose(B.HEAD, sin(t * 17) * 0.3)

## Cannot see: first the shock, then both hands feel the air and every now and then one wipes the face.
func _grope() -> void:
	if _muck_t < 0.4:
		_set_pose(B.CHEST, -0.4); _set_pose(B.HEAD, -0.5)
		_set_pose(B.ARM_L, -1.9, 0, 1.0); _set_pose(B.ARM_R, -1.9, 0, -1.0); _set_pose(B.FORE_L, -0.5); _set_pose(B.FORE_R, -0.5)
		return
	var sweep := sin(t * 3.1)
	_set_pose(B.HEAD, -0.12, sin(t * 2.3) * 0.6, sin(t * 1.7) * 0.16)
	var heavy := held_item > 0 and Defs.item(held_item).heavy
	if holding or heavy or atk_t < 0.45 or _throw < 0.3 or _pick < 0.28: return
	_set_pose(B.CHEST, 0.1, sweep * 0.25, sin(t * 2.6) * -0.1)
	_set_pose(B.ARM_L, -1.45 + sin(t * 5.3) * 0.18, sweep * 0.55, 0.1); _set_pose(B.FORE_L, -0.12)
	if held_item > 0: return
	if fmod(t, 2.4) > 1.7: _set_pose(B.ARM_R, -2.0, 0.55 + sin(t * 17) * 0.28); _set_pose(B.FORE_R, -1.3)
	else: _set_pose(B.ARM_R, -1.45 + cos(t * 4.7) * 0.18, cos(t * 2.7) * 0.55, -0.1); _set_pose(B.FORE_R, -0.12)

## The poop hits with a wobble, drips down and slides off when the effect ends.
func _place_muck(dt: float) -> void:
	_muck_size = move_toward(_muck_size, 1.0 if poop else 0.0, dt * (14.0 if poop else 4.0))
	if _muck_size <= 0.0:
		if muck: muck.visible = false
		return
	if not muck:
		if not _muck_mesh: _make_muck()
		muck = MeshInstance3D.new()
		muck.mesh = _muck_mesh
		var drip := MeshInstance3D.new()
		drip.mesh = _drip_mesh
		muck.add_child(drip)
		add_child(muck)
	muck.visible = true
	var wob := 0.4 * exp(-6.0 * _muck_t) * cos(_muck_t * 26.0)
	var at := rest[B.EYES] - rest[B.HEAD] + Vector3(0, 0.0 if poop else (_muck_size - 1.0) * 0.45, -0.01)
	muck.transform = skel.transform * skel.get_bone_global_pose(B.HEAD) * Transform3D(Basis.from_scale(Vector3(1 + wob, 1 - wob, 1) * _muck_size * 0.85), at)
	muck.get_child(0).scale.y = 0.25 + 0.95 * smoothstep(0.1, 2.4, _muck_t)

static func _make_muck() -> void:
	var c1 := Color(0.45, 0.28, 0.12)
	var c2 := Color(0.36, 0.21, 0.08)
	var c3 := Color(0.6, 0.41, 0.2)
	var f := Forge.new()
	# A splat over both eyes with a little coil in the middle.
	f.ball(Vector3(0, 0, 0.02), Vector3(0.46, 0.25, 0.17), c1).ball(Vector3(0.17, 0.06, 0), Vector3(0.2, 0.2, 0.15), c1).ball(Vector3(-0.18, 0.04, 0), Vector3(0.2, 0.22, 0.15), c1)
	f.ball(Vector3(-0.07, 0.12, 0), Vector3(0.2, 0.16, 0.15), c2).ball(Vector3(0.09, 0.13, -0.01), Vector3(0.14, 0.13, 0.13), c1).ball(Vector3(0.12, -0.08, 0.02), Vector3(0.16, 0.13, 0.13), c2)
	f.ball(Vector3(0.01, 0.01, 0.1), Vector3(0.23, 0.2, 0.12), c2).ball(Vector3(0.01, 0.015, 0.15), Vector3(0.16, 0.14, 0.1), c1).ball(Vector3(0.012, 0.025, 0.2), Vector3(0.09, 0.08, 0.09), c1)
	f.ball(Vector3(0.05, 0.07, 0.15), Vector3(0.05, 0.03, 0.03), c3).ball(Vector3(-0.14, 0.09, 0.07), Vector3(0.06, 0.035, 0.03), c3)
	_muck_mesh = f.build()
	var d := Forge.new()
	for p in [[-0.19, 0.17, 0.0], [-0.09, 0.1, 0.05], [0.13, 0.2, 0.03], [0.21, 0.12, -0.02]]:
		d.ball(Vector3(p[0], -0.04 - p[1] / 2, p[2]), Vector3(0.06, p[1], 0.06), c1).ball(Vector3(p[0], -0.04 - p[1], p[2]), Vector3(0.075, 0.075, 0.07), c2)
	_drip_mesh = d.build()

func _locomotion() -> void:
	if not on_floor:
		_set_pose(B.LEG_L, -0.9); _set_pose(B.SHIN_L, 1.2); _set_pose(B.LEG_R, 0.3); _set_pose(B.SHIN_R, 0.8)
		_set_pose(B.ARM_L, -0.6, 0, 1.1); _set_pose(B.ARM_R, -0.6, 0, -1.1)
		return
	# The walk of Llama Town. Swings are a little larger here, because poses are blended over time.
	var stride := smoothstep(0.2, 1.6, speed)
	if stride <= 0.0: _gait = -1
	elif _gait < 0: _gait = randi_range(1, 3) if randf() < 0.55 else 0
	if stride > 0.0:
		var brisk := clampf(speed / 4.5, 0.5, 1.25)
		var swing := sin(_phase) * stride
		for side: float in [1.0, -1.0]:
			var left := side > 0.0
			var ahead := swing * side * brisk     # this leg back, this arm forward
			_set_pose(B.LEG_L if left else B.LEG_R, ahead * 0.76 - 0.06 * stride)
			_set_pose(B.SHIN_L if left else B.SHIN_R, (0.12 + 1.15 * maxf(0.0, -cos(_phase) * side)) * stride * brisk)
			_set_pose(B.ARM_L if left else B.ARM_R, -ahead * 0.74, 0, side * 0.15)
			_set_pose(B.FORE_L if left else B.FORE_R, -(0.16 + 0.42 * stride))
		_set_pose(B.HIPS, 0, -swing * 0.12)
		_set_pose(B.CHEST, 0.05 * stride + 0.06 * maxf(0.0, brisk - 1.0), swing * 0.22)
		_set_pose(B.HEAD, -0.03 * stride, -swing * 0.1)
		if _gait == 1: _tilt.z = sin(_phase) * 0.16 * stride; _set_pose(B.HIPS, 0, -swing * 0.3)
		_lift = absf(cos(_phase)) * 0.045 * stride * brisk
		_idle = 0
		_idle_at = t + randf_range(3, 7)
		return
	var br := sin(t * 2.4)
	_set_pose(B.CHEST, br * 0.03); _set_pose(B.ARM_L, 0, 0, 0.03 + br * 0.04); _set_pose(B.ARM_R, 0, 0, -0.03 - br * 0.04)
	_set_pose(B.FORE_L, -0.25); _set_pose(B.FORE_R, -0.25)
	if t > _idle_at:
		_idle = IDLE_BAG.pick_random() if dances else randi_range(1, 4)
		_idle_t = 0.0
		_idle_at = t + _idle_time() + randf_range(2.5, 6)
	if _idle > 0:
		_idle_t += get_process_delta_time()
		if _idle_t > _idle_time(): _idle = 0

func _idle_time() -> float:
	return IDLES[_idle][2] - IDLES[_idle][1] if dances and IDLES.has(_idle) else 1.8

func _action() -> Array:
	var brow := -0.05
	var eyes := 1.0
	var mouth := Vector3.ONE
	match _idle:
		1: # yawn
			_set_pose(B.ARM_L, -2.8, 0, 0.5); _set_pose(B.ARM_R, -2.8, 0, -0.5); _set_pose(B.HEAD, -0.3)
			eyes = 0.15; mouth = Vector3(1.0, 3.2, 1); brow = -0.4
		2: # scratch head
			_set_pose(B.ARM_R, -2.5, 0, 0.35 + sin(t * 24) * 0.12); _set_pose(B.FORE_R, -1.0); _set_pose(B.HEAD, 0.05, 0, 0.2)
		3: # laugh
			_set_pose(B.CHEST, 0.2 + sin(t * 18) * 0.12); _set_pose(B.HEAD, -0.25); _set_pose(B.ARM_L, -0.7, -0.5); _set_pose(B.ARM_R, -0.7, 0.5); _set_pose(B.FORE_L, -1.2); _set_pose(B.FORE_R, -1.2)
			eyes = 0.2; mouth = Vector3(1.5, 2.4, 1); brow = -0.2
		4: _set_pose(B.HEAD, 0, sin(_idle_t * 3.5) * 0.9)
		# The rest of these is in _choose_clip, here are the faces.
		5, 9, 10: brow = -0.2; mouth = Vector3(1.4, 2.0 + sin(t * 9) * 0.6, 1)
		6: brow = -0.3; eyes = 0.35 if _idle_t > 1.0 and _idle_t < 2.6 else 1.0; mouth = Vector3(1.3, 1.9 if _idle_t > 1.0 and _idle_t < 2.6 else 1.0, 1)
		7: brow = -0.7 if _idle_t > 1.7 else 0.1; eyes = 0.3 if _idle_t > 1.7 else 0.8; mouth = Vector3(1.2, 2.4 if _idle_t > 1.7 else 1.0, 1)
		8: # dozes off, wakes with a start
			var awake := _idle_t > 3.6
			brow = -0.5 if awake else 0.0; eyes = 1.35 if awake and _idle_t < 5.0 else 1.0 if awake else clampf(1.0 - _idle_t, 0.05, 1.0)
			mouth = Vector3(1, 2.6 if awake and _idle_t < 4.6 else 1.5 + sin(t * 2.5) * 0.5, 1)
	var heavy := held_item > 0 and Defs.item(held_item).heavy
	if holding or (heavy and not Defs.item(held_item).kind == ItemDef.Kind.MELEE and held_item != 2):
		# Overhead: shaking arms, bent knees and a strained face.
		var s := sin(t * 38) * 0.05
		_set_pose(B.ARM_L, -2.9 + s, 0, 0.25); _set_pose(B.ARM_R, -2.9 - s, 0, -0.25); _set_pose(B.FORE_L, 0); _set_pose(B.FORE_R, 0)
		_tgt[B.LEG_L].x -= 0.35; _tgt[B.SHIN_L].x += 0.6; _tgt[B.LEG_R].x -= 0.35; _tgt[B.SHIN_R].x += 0.6
		_lift -= 0.04
		brow = -0.7; eyes = 0.45; mouth = Vector3(1.6, 0.6, 1)
	elif held_item == 2 or held_item == 1:
		_set_pose(B.ARM_R, -1.3, 0.3); _set_pose(B.FORE_R, -0.6); _set_pose(B.ARM_L, -1.2, -0.6); _set_pose(B.FORE_L, -0.8)
	elif held_item > 0 and Defs.item(held_item).kind == ItemDef.Kind.MELEE:
		_set_pose(B.ARM_R, -1.1, 0.0, -0.2); _set_pose(B.FORE_R, -0.8)
	elif held_item > 0:
		_set_pose(B.ARM_L, -1.25, -0.35); _set_pose(B.ARM_R, -1.25, 0.35); _set_pose(B.FORE_L, -0.35); _set_pose(B.FORE_R, -0.35)
	if _pick < 0.28:
		_set_pose(B.CHEST, 1.0); _set_pose(B.ARM_L, -1.0); _set_pose(B.ARM_R, -1.0)
	if _throw < 0.3:
		var k := _throw / 0.3
		_set_pose(B.CHEST, lerpf(-0.6, 0.6, k)); _set_pose(B.ARM_R, lerpf(-3.4, -0.6, k)); _set_pose(B.ARM_L, lerpf(-3.4, -0.6, k)); _set_pose(B.FORE_L, 0); _set_pose(B.FORE_R, 0)
		brow = 0.9; mouth = Vector3(1.2, 2.0, 1)
	elif atk_t < 0.45:
		brow = 1.0; mouth = Vector3(1.4, 1.2, 1)
		match atk:
			1: _punch(move, atk_t)
			2: _kick(move, atk_t)
			3:
				if atk_t < 0.18: _set_pose(B.CHEST, -0.4, -0.5); _set_pose(B.ARM_R, -2.9); _set_pose(B.ARM_L, -2.7); _set_pose(B.FORE_R, -0.5)
				else: _set_pose(B.CHEST, 0.6, 0.4); _set_pose(B.ARM_R, -0.7); _set_pose(B.ARM_L, -0.8); _set_pose(B.FORE_R, 0)
			4:
				if atk_t < 0.25: _set_pose(B.CHEST, 0.5); _set_pose(B.ARM_L, -1.5, -0.3); _set_pose(B.ARM_R, -1.5, 0.3)
	return [brow, eyes, mouth]

# ---------------------------------------------------------------- punches and kicks
# Every look keeps the timing of the rules: a punch lands after 0.10 s, a kick after 0.20 s.

## Poses one limb. Angles are written for the right side and mirrored for the left.
func _side(right: bool, r: int, l: int, x: float, y := 0.0, z := 0.0) -> void:
	if right: _set_pose(r, x, y, z)
	else: _set_pose(l, x, -y, -z)

func _punch(move: int, a: float) -> void:
	var right := move % 2 == 0      # the even ones hit with the right hand
	var k := 1.0 if right else -1.0
	var wind := a < 0.09
	if a > 0.27: return
	# A step into the punch and the other fist up as a guard.
	_side(right, B.LEG_L, B.LEG_R, 0.25 if wind else -0.6); _side(right, B.SHIN_L, B.SHIN_R, 0.3 if wind else 0.5)
	_side(right, B.LEG_R, B.LEG_L, 0.1 if wind else 0.5); _side(right, B.SHIN_R, B.SHIN_L, 0.3)
	_side(right, B.ARM_L, B.ARM_R, -0.75, -0.3); _side(right, B.FORE_L, B.FORE_R, -1.9)
	match move:
		2, 3: # hook, swung in from the side
			_set_pose(B.CHEST, 0.05, (-0.9 if wind else 0.8) * k); _set_pose(B.HEAD, 0, (0.8 if wind else -0.6) * k)
			_side(right, B.ARM_R, B.ARM_L, -1.4, -1.5 if wind else -0.35); _side(right, B.FORE_R, B.FORE_L, 0, 0, 0.9 if wind else 1.1)
		4: # uppercut, from the knees to the sky
			if wind:
				_set_pose(B.CHEST, 0.55, -0.5); _set_pose(B.ARM_R, 0.6); _set_pose(B.FORE_R, -1.5)
				for b in [B.LEG_L, B.LEG_R]: _set_pose(b, -0.8)
				for b in [B.SHIN_L, B.SHIN_R]: _set_pose(b, 1.3)
				_lift = -0.13
			else:
				_set_pose(B.CHEST, -0.3, 0.6); _set_pose(B.HEAD, -0.35); _set_pose(B.ARM_R, -2.45, -0.4); _set_pose(B.FORE_R, -0.5)
				_set_pose(B.LEG_R, 0.35); _set_pose(B.SHIN_R, 0.9); _set_pose(B.LEG_L, 0.1); _set_pose(B.SHIN_L, 0.1)
				_lift = 0.24 * sin((a - 0.09) / 0.18 * PI)
		5: # both fists down like a hammer
			_set_pose(B.CHEST, -0.5 if wind else 0.65); _set_pose(B.HEAD, 0.2 if wind else -0.4)
			for r: bool in [true, false]:
				_side(r, B.ARM_R, B.ARM_L, -3.0 if wind else -1.75, 0.25); _side(r, B.FORE_R, B.FORE_L, -0.7 if wind else 0.0)
			_lift = 0.14 if wind else 0.0
		6: # spinning backfist
			_tilt.y = -TAU * smoothstep(0.0, 0.17, a)
			_set_pose(B.CHEST, 0, 0.5 if wind else -0.4)
			_set_pose(B.ARM_R, -1.45, 0.4 if wind else -0.1); _set_pose(B.FORE_R, -0.4 if wind else 0.0)
			_set_pose(B.ARM_L, 0, 0, 1.2); _set_pose(B.FORE_L, -0.3)
		7: # windmill: both arms whirl like a cartoon
			_set_pose(B.CHEST, 0.3, sin(a * 45.0) * 0.4); _set_pose(B.HEAD, -0.3, sin(a * 45.0) * -0.3)
			for r: bool in [true, false]:
				var turn := wrapf(-1.5 - (a - 0.1) * 32.0 + (0.0 if r else PI), -PI, PI)
				_side(r, B.ARM_R, B.ARM_L, turn); _side(r, B.FORE_R, B.FORE_L, 0)
				_cur[B.ARM_R if r else B.ARM_L] = _tgt[B.ARM_R if r else B.ARM_L]      # too fast to be smoothed
		_: # straight punch
			_set_pose(B.CHEST, 0.0 if wind else 0.15, (-0.7 if wind else 0.8) * k); _set_pose(B.HEAD, 0, (0.6 if wind else -0.7) * k)
			_side(right, B.ARM_R, B.ARM_L, 0.8 if wind else -1.6, 0.0 if wind else -0.7); _side(right, B.FORE_R, B.FORE_L, -1.6 if wind else 0.0)

func _kick(move: int, a: float) -> void:
	var right := move != 2
	var k := 1.0 if right else -1.0
	var wind := a < 0.16
	if a > 0.42: return
	var lean := smoothstep(0.08, 0.2, a) * (1.0 - smoothstep(0.32, 0.44, a))
	_set_pose(B.ARM_L, -0.3, 0, 1.2); _set_pose(B.ARM_R, -0.3, 0, -1.2); _set_pose(B.FORE_L, -0.6); _set_pose(B.FORE_R, -0.6)
	_side(right, B.LEG_L, B.LEG_R, 0.0); _side(right, B.SHIN_L, B.SHIN_R, 0.15)
	match move:
		1, 2: # roundhouse
			_set_pose(B.HIPS, 0, (-0.5 if wind else 0.8) * k); _set_pose(B.CHEST, 0, (-0.3 if wind else -0.5) * k); _set_pose(B.HEAD, 0, (0.7 if wind else -0.3) * k)
			_side(right, B.LEG_R, B.LEG_L, -1.1 if wind else -1.6, -1.3 if wind else -0.6); _side(right, B.SHIN_R, B.SHIN_L, 1.6 if wind else 0.05)
			_tilt.z = -0.3 * lean * k
		3: # side kick
			_set_pose(B.HIPS, 0, 0.7 if wind else 1.35); _set_pose(B.CHEST, 0, 0, 0.0 if wind else -0.35); _set_pose(B.HEAD, 0, -0.6 if wind else -1.1)
			if wind: _set_pose(B.LEG_R, -1.7); _set_pose(B.SHIN_R, 1.9)
			else: _set_pose(B.LEG_R, 0, 0, -1.65)
			_tilt.x = -0.25 * lean
		4: # spinning kick, heel first
			_tilt.y = TAU * smoothstep(0.0, 0.22, a)
			_set_pose(B.HIPS, 0, 1.2); _set_pose(B.CHEST, 0, 0, -0.3); _set_pose(B.HEAD, 0, -0.9)
			if a < 0.07: _set_pose(B.LEG_R, -1.2); _set_pose(B.SHIN_R, 1.6)
			else: _set_pose(B.LEG_R, 0, 0, -1.55)
			_lift = 0.1 * sin(minf(a / 0.3, 1.0) * PI)
		5: # axe kick, the heel comes down from above
			_set_pose(B.CHEST, -0.2 if wind else 0.35); _set_pose(B.LEG_R, -2.6 if wind else -1.25); _set_pose(B.SHIN_R, 0.0)
			_lift = 0.12 * sin(minf(a / 0.25, 1.0) * PI)
		6: # drop kick, both feet
			_tilt.x = -1.25 * lean
			_lift = 0.5 * sin(minf(a / 0.44, 1.0) * PI)
			for b in [B.LEG_L, B.LEG_R]: _set_pose(b, -1.7 if wind else -0.35, 0, 0.08 if b == B.LEG_L else -0.08)
			for b in [B.SHIN_L, B.SHIN_R]: _set_pose(b, 1.9 if wind else 0.0)
			_set_pose(B.HEAD, 0.5 * lean)
			_set_pose(B.ARM_L, -0.6, 0, 1.6); _set_pose(B.ARM_R, -0.6, 0, -1.6)
		7: # flying knee
			_lift = 0.45 * sin(minf(a / 0.44, 1.0) * PI)
			_lunge = 0.35 * lean
			_set_pose(B.CHEST, 0.3 if wind else -0.25); _set_pose(B.LEG_R, 0.3 if wind else -2.0); _set_pose(B.SHIN_R, 0.9 if wind else 2.1)
			_set_pose(B.LEG_L, -0.4 if wind else 0.7); _set_pose(B.SHIN_L, 0.8)
			_set_pose(B.ARM_L, -1.0, -0.4); _set_pose(B.ARM_R, -1.0, 0.4); _set_pose(B.FORE_L, -1.6); _set_pose(B.FORE_R, -1.6)
		_: # front kick
			_set_pose(B.CHEST, 0.2 if wind else -0.45); _set_pose(B.HEAD, 0.0 if wind else 0.3)
			_set_pose(B.LEG_R, 0.9 if wind else -1.75); _set_pose(B.SHIN_R, 1.2 if wind else 0.0)

## Positive stages celebrate, negative ones sulk.
func _stage_pose() -> Array:
	match stage:
		1: # laughing and holding the belly
			_set_pose(B.CHEST, 0.15 + sin(t * 17) * 0.14); _set_pose(B.HEAD, -0.35 + sin(t * 17) * 0.1)
			_set_pose(B.ARM_L, -0.7, -0.6); _set_pose(B.ARM_R, -0.7, 0.6); _set_pose(B.FORE_L, -1.3); _set_pose(B.FORE_R, -1.3)
			return [-0.2, 0.15, Vector3(1.6, 3.0, 1)]
		2: # pointing
			_set_pose(B.ARM_R, -1.45 + sin(t * 9) * 0.1, 0.1); _set_pose(B.ARM_L, -0.6, -0.6); _set_pose(B.FORE_L, -1.4)
			_set_pose(B.HEAD, sin(t * 14) * 0.12, 0, 0.12); _set_pose(B.CHEST, sin(t * 14) * 0.08)
			return [0.3, 0.3, Vector3(1.6, 2.4, 1)]
		3: # dance
			var s := sin(t * 8)
			_set_pose(B.HIPS, 0, 0, s * 0.22); _set_pose(B.CHEST, 0, s * 0.4, -s * 0.2); _set_pose(B.ARM_L, -2.2 + s * 0.9, 0, 0.5); _set_pose(B.ARM_R, -2.2 - s * 0.9, 0, -0.5)
			_set_pose(B.LEG_L, -maxf(0, s) * 0.9); _set_pose(B.SHIN_L, maxf(0, s) * 1.2); _set_pose(B.LEG_R, -maxf(0, -s) * 0.9); _set_pose(B.SHIN_R, maxf(0, -s) * 1.2)
			_lift = absf(s) * 0.12
			return [-0.2, 0.9, Vector3(1.5, 1.8, 1)]
		4: # jumping cheer
			var j := absf(sin(t * 5))
			_lift = j * 0.55
			_set_pose(B.ARM_L, -2.9, 0, 0.4 + sin(t * 20) * 0.2); _set_pose(B.ARM_R, -2.9, 0, -0.4 - sin(t * 20) * 0.2)
			_set_pose(B.LEG_L, 0, 0, j * 0.5); _set_pose(B.LEG_R, 0, 0, -j * 0.5); _set_pose(B.HEAD, -0.2)
			return [-0.3, 1.2, Vector3(1.4, 2.6, 1)]
		5: # teasing, hands at the ears
			_set_pose(B.ARM_L, -2.3, 0, 1.0); _set_pose(B.ARM_R, -2.3, 0, -1.0); _set_pose(B.FORE_L, 0, 0, -1.6 + sin(t * 18) * 0.35); _set_pose(B.FORE_R, 0, 0, 1.6 - sin(t * 18) * 0.35)
			_set_pose(B.HEAD, 0, 0, sin(t * 6) * 0.3); _set_pose(B.HIPS, 0, 0, sin(t * 6) * 0.15)
			return [0.5, 0.8, Vector3(1.3, 2.0, 1)]
		6, 7, 8, 9, 10, 11, 12, 13, 14: return [-0.25, 0.9 if fmod(_stage_t, 3.0) < 2.2 else 0.1, Vector3(1.5, 2.1 + sin(t * 9) * 0.7, 1)]     # the funny dance
		-6: # a tantrum: shouts, drops to the floor and kicks
			var down := fposmod(_stage_t, 8.5)
			if down > 1.9 and down < 6.3: return [-1.0, 0.1, Vector3(1.6, 3.2 + sin(t * 13) * 0.6, 1)]
			return [1.0, 0.8, Vector3(1.4, 1.6 + sin(t * 7) * 0.5, 1)]
		-7: # trips over nothing, gets up, hangs the head
			return [-1.0, 0.15 if fposmod(_stage_t, 6.9) < 2.5 else 0.5, Vector3(1.3, 2.4 if fposmod(_stage_t, 6.9) < 2.5 else 1.0, 1)]
		-8: # so bored that the eyes fall shut
			return [-0.6, 0.06 if fposmod(_stage_t, 6.0) < 3.8 else 1.2, Vector3(1, 1.4, 1)]
		-9: return [-0.7, 0.8, Vector3(0.9, 1.0, 1)]     # how could that happen?
		-1: # sitting and crying
			_lift = -0.42
			_set_pose(B.LEG_L, -1.5, 0, 0.25); _set_pose(B.LEG_R, -1.5, 0, -0.25); _set_pose(B.CHEST, 0.25 + sin(t * 13) * 0.07); _set_pose(B.HEAD, -0.45)
			_set_pose(B.ARM_L, -0.3, 0, 0.3); _set_pose(B.ARM_R, -0.3, 0, -0.3)
			return [-1.0, 0.1, Vector3(1.5, 3.2 + sin(t * 13) * 0.5, 1)]
		-2: # face down, pounding the floor
			_tilt.x = 1.5; _lift = -0.55
			_set_pose(B.ARM_L, -2.8 + maxf(0, sin(t * 9)) * 0.7, 0, 0.3); _set_pose(B.ARM_R, -2.8 + maxf(0, -sin(t * 9)) * 0.7, 0, -0.3)
			_set_pose(B.SHIN_L, maxf(0, sin(t * 9)) * 1.2); _set_pose(B.SHIN_R, maxf(0, -sin(t * 9)) * 1.2)
			return [-1.0, 0.1, Vector3(1.4, 2.6, 1)]
		-3: # wiping tears
			_set_pose(B.HEAD, 0.35); _set_pose(B.CHEST, 0.2)
			_set_pose(B.ARM_R, -2.0, 0.55 + sin(t * 7) * 0.25); _set_pose(B.FORE_R, -1.3); _set_pose(B.ARM_L, 0.1)
			return [-0.9, 0.15, Vector3(1.0, 1.6, 1)]
		-4: # dramatic sobbing on the knees, arms to the sky
			_lift = -0.28
			_set_pose(B.SHIN_L, 1.6); _set_pose(B.SHIN_R, 1.6); _set_pose(B.HEAD, -0.7); _set_pose(B.CHEST, -0.25 + sin(t * 10) * 0.1)
			_set_pose(B.ARM_L, -2.4 + sin(t * 10) * 0.2, 0, 0.8); _set_pose(B.ARM_R, -2.4 - sin(t * 10) * 0.2, 0, -0.8)
			return [-1.0, 0.12, Vector3(1.6, 3.6, 1)]
		_: # slumped shoulders
			_set_pose(B.CHEST, 0.55 + sin(t * 2) * 0.04); _set_pose(B.HEAD, 0.55); _set_pose(B.ARM_L, -0.5 + sin(t * 1.5) * 0.1); _set_pose(B.ARM_R, -0.5 - sin(t * 1.5) * 0.1)
			return [-0.9, 0.4, Vector3(1.0, 0.7, 1)]

func _place_item() -> void:
	item.visible = held_item > 0
	if held_item == 0: return
	item.mesh = ItemModels.mesh(held_item)
	var def := Defs.item(held_item)
	var size := ObjectSizes.held(held_item)
	if def.kind == ItemDef.Kind.MELEE:
		var hand := skel.transform * skel.get_bone_global_pose(B.FORE_R)
		item.transform = hand * Transform3D(Basis.from_euler(Vector3(1.75, 0, 0)), Vector3(0.07 * -1.0, -0.27, 0.03))
	elif held_item == 2: item.transform = Transform3D(Basis.IDENTITY, Vector3(-0.28, 1.05, 0.25))
	elif def.heavy: item.transform = Transform3D(Basis.IDENTITY, Vector3(sin(t * 38) * 0.015, 1.5 + def.radius * size, 0))
	else:
		# Big things are held further away, so that they neither swallow the body nor drag on the floor.
		var box := item.mesh.get_aabb()
		item.transform = Transform3D(Basis.IDENTITY, Vector3(0, maxf(0.9, 0.12 - box.position.y * size), maxf(0.52, 0.2 - box.position.z * size)))
	item.transform = item.transform.scaled_local(Vector3.ONE * size)
