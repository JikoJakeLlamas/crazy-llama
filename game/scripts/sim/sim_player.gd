class_name SimPlayer
extends RefCounted
## State of one participant plus the movement step. The client runs the same step() to
## predict its own character.

enum St { NORMAL, ATTACK, DODGE, STUN, FREEZE, SLIP, LAUNCH, GETUP, HELD, DEAD, SINK, SWIM }
const R := 0.38
const H := 1.6
const DT := 1.0 / 30.0
const SIDES: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]
const NO_SIDES: Array[Vector2] = []

var slot := 0
var peer := 0          # 0 = bot
var name := ""
var chr := 0
var team := 0
var bot: BotBrain
var connected := true
# movement state, mirrored on the owning client
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var on_floor := true
var state := St.NORMAL
var state_t := 0.0
var speed_mul := 1.0
var cd_dodge := 0.0
var can_dodge := true
var launch_left := 0.0
var landed := false
var energy := 1.0
var tired := false     # ran until the bar was empty
var running := false
var poop_t := 0.0      # poop on the face: walks as usual but sees nothing while this runs
# server only
var hp := 100
var ack := 0
var queue: Array = []
var last_mv := Vector2.ZERO
var starved := 0
var atk := 0
var atk_t := 0.0
var atk_done := true
var moves := {1: -1, 2: -1}      # the last punch and kick shown, so none comes twice in a row
var cd := {"punch": 0.0, "kick": 0.0, "grab": 0.0, "item": 0.0}
var item := 0
var item_uses := 0
var holding := -1
var held_by := -1
var hold_t := 0.0
var held_for := 0.0
var grab_immune := 0.0
var cc_immune := 0.0
var protect := 0.0
var speed_t := 0.0
var shield_t := 0.0
var shield_hp := 0
var invincible_t := 0.0
var slow_t := 0.0
var dizzy_t := 0.0
var combo := 0
var combo_t := 0.0
var last_hitter := -1
var last_hit_t := -99.0
var thrown_by := -1
var fall_from := 0.0
var hazard_cd := 0.0
var respawn_tick := 0
var out := false
var kos := 0
var deaths := 0
var score := 0

func reset_life() -> void:
	vel = Vector3.ZERO
	state = St.NORMAL
	state_t = 0.0
	hp = Defs.bal.max_hp
	energy = 1.0; tired = false; running = false
	speed_mul = 1.0; launch_left = 0.0; on_floor = true; can_dodge = true
	atk = 0; atk_t = 0.0; atk_done = true
	item = 0; item_uses = 0; holding = -1; held_by = -1
	grab_immune = 0.0; cc_immune = 0.0; protect = 0.0
	speed_t = 0.0; shield_t = 0.0; shield_hp = 0; invincible_t = 0.0; slow_t = 0.0; poop_t = 0.0; dizzy_t = 0.0
	combo = 0; last_hitter = -1; last_hit_t = -99.0; thrown_by = -1; hazard_cd = 0.0

func forward() -> Vector3:
	return Vector3(sin(yaw), 0, cos(yaw))

func can_act() -> bool:
	return state == St.NORMAL

func step(mv: Vector2, press: int, a: Arena, t: float) -> void:
	var b := Defs.bal
	landed = false
	cd_dodge = maxf(0.0, cd_dodge - DT)
	poop_t = maxf(0.0, poop_t - DT)
	if state_t > 0.0:
		state_t -= DT
		if state_t <= 0.0:
			state_t = 0.0
			if state != St.LAUNCH and state != St.HELD and state != St.DEAD and state != St.SINK and state != St.SWIM:
				state = St.NORMAL
	_tire(mv, press, b)
	if state == St.HELD or state == St.DEAD: return
	mv = mv.limit_length(1.0)
	var flat := Vector2(vel.x, vel.z)
	var s := a.surface_at(pos) if on_floor else 0
	if s == Arena.Surf.WATER and state != St.SWIM:
		state = St.SWIM         # whatever one was doing
		state_t = b.swim_time
	var control := state == St.NORMAL or state == St.ATTACK
	if control:
		if state == St.NORMAL and mv.length() > 0.1:
			yaw = atan2(mv.x, mv.y)
		if press & Defs.B_DODGE and state == St.NORMAL and cd_dodge <= 0.0 and can_dodge and energy >= b.dodge_energy:
			energy -= b.dodge_energy
			state = St.DODGE
			state_t = b.dodge_time
			cd_dodge = b.dodge_cooldown
			var dd := mv.normalized() if mv.length() > 0.1 else Vector2(sin(yaw), cos(yaw))
			flat = dd * b.dodge_speed
		else:
			var accel := b.air_accel
			var sp := b.walk_speed * speed_mul * (b.run_speed_mul if running else 1.0) * (0.45 if state == St.ATTACK else 1.0)
			if s == Arena.Surf.QUICKSAND: sp *= b.slow_speed_mul
			if on_floor:
				if s == Arena.Surf.ICE: accel = b.ice_accel
				else: accel = b.walk_accel if flat.length() <= sp + 0.01 else b.ground_accel
			flat = flat.move_toward(mv * sp, accel * DT)
		if press & Defs.B_JUMP and on_floor and energy >= b.jump_energy:
			energy -= b.jump_energy
			vel.y = b.jump_velocity * (b.sand_jump_mul if s == Arena.Surf.QUICKSAND else 1.0)
			on_floor = false
	elif state == St.LAUNCH:
		launch_left -= flat.length() * DT
		if launch_left <= 0.0: flat = Vector2.ZERO
	elif state == St.SINK: flat = Vector2.ZERO
	elif state == St.SWIM:
		if mv.length() > 0.1: yaw = atan2(mv.x, mv.y)
		flat = flat.move_toward(mv * b.swim_speed, b.swim_accel * DT)
	elif state != St.DODGE and on_floor:
		flat = flat.move_toward(Vector2.ZERO, (5.0 if state == St.SLIP or s == Arena.Surf.ICE else 22.0) * DT)
	var push := flat
	if on_floor:
		if s == Arena.Surf.CONVEYOR: push += a.conveyor(pos)
		elif s == Arena.Surf.QUICKSAND:
			# Everybody is dragged to the middle, those who walk away from it are faster.
			var to := Vector2(a.pit.x - pos.x, a.pit.y - pos.z)
			push += to.limit_length(lerpf(b.sand_pull_edge, b.sand_pull_middle, minf(1.0, a.sand_depth(pos) / b.sand_middle)))
		for m in a.movers: push += m.carry(pos, t)
	# horizontal, in short steps so fast launches cannot tunnel
	var n := maxi(1, ceili(push.length() * DT / 0.3))
	for i in n:
		var dx := push.x * DT / n
		var dz := push.y * DT / n
		if a.roomy[Arena.cell(pos.x, pos.z)] <= pos.y + Arena.STEP:     # nothing near to bump into
			pos.x += dx
			pos.z += dz
			continue
		if dx != 0.0:
			if _side_blocked(a, pos.x + dx + signf(dx) * R, pos.z, true): flat.x *= -0.4 if state == St.LAUNCH else 0.0; push.x = 0.0
			else: pos.x += dx
		if dz != 0.0:
			if _side_blocked(a, pos.x, pos.z + dz + signf(dz) * R, false): flat.y *= -0.4 if state == St.LAUNCH else 0.0; push.y = 0.0
			else: pos.z += dz
		var back := a.push_in(pos)
		if back != Vector2.ZERO:
			pos.x += back.x
			pos.z += back.y
			back = back.normalized()
			flat -= back * minf(0.0, flat.dot(back)) * (1.4 if state == St.LAUNCH else 1.0)
			push -= back * minf(0.0, push.dot(back)) * (1.4 if state == St.LAUNCH else 1.0)
	# ease out of walls after falling along a ledge
	for o: Vector2 in SIDES if a.roomy[Arena.cell(pos.x, pos.z)] > pos.y + Arena.STEP else NO_SIDES:
		if a.blocked(pos.x + o.x * R * 0.95, pos.z + o.y * R * 0.95, pos.y, H) and not a.blocked(pos.x - o.x * (R + 0.1), pos.z - o.y * (R + 0.1), pos.y, H):
			pos.x -= o.x * 0.1
			pos.z -= o.y * 0.1
	pos.x = clampf(pos.x, R, Arena.N - R)
	pos.z = clampf(pos.z, R, Arena.N - R)
	vel.x = flat.x
	vel.z = flat.y
	# vertical
	vel.y -= b.gravity * DT
	var f := a.floor_at(pos.x, pos.z, pos.y, t)
	if on_floor and vel.y <= 0.0 and pos.y - f < 0.35:
		pos.y = f
		vel.y = 0.0
		if a.surface_at(pos) == Arena.Surf.TRAMPOLINE and (state == St.NORMAL or state == St.ATTACK):
			vel.y = b.trampoline_velocity
			on_floor = false
	else:
		var ny := pos.y + vel.y * DT
		if vel.y > 0.0 and ny + H > a.ceiling(pos.x, pos.z, pos.y):
			ny = pos.y
			vel.y = 0.0
		if vel.y <= 0.0 and ny <= f:
			pos.y = f
			landed = not on_floor
			on_floor = true
			vel.y = 0.0
			if a.surface_at(pos) == Arena.Surf.TRAMPOLINE and state != St.LAUNCH:
				vel.y = b.trampoline_velocity
				on_floor = false
		else:
			pos.y = ny
			on_floor = false
	if state == St.SWIM and a.surface_at(pos) != Arena.Surf.WATER:
		state = St.NORMAL
		state_t = 0.0
		vel.y = b.swim_hop
		on_floor = false

## Running empties the bar, everything else fills it. Hands must be free of anything heavy, as for a dodge.
func _tire(mv: Vector2, press: int, b: Balance) -> void:
	running = press & Defs.B_RUN and state == St.NORMAL and can_dodge and not tired and mv.length() > 0.5
	if running:
		energy = maxf(0.0, energy - DT / b.run_time)
		tired = energy < 0.0001
	else:
		energy = minf(1.0, energy + DT / b.energy_regen_time)
		if energy >= b.run_again_energy: tired = false

func _side_blocked(a: Arena, x: float, z: float, along_x: bool) -> bool:
	for o in [-0.26, 0.0, 0.26]:
		if a.blocked(x + (0.0 if along_x else o), z + (o if along_x else 0.0), pos.y, H, false): return true
	return false
