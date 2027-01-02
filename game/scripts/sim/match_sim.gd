class_name MatchSim
extends RefCounted
## The authoritative match. Runs only on the dedicated server or the LAN host.
## Clients send button requests; everything that matters is decided here.

enum Phase { COUNTDOWN, PLAY, OVERTIME, ROUND_END, MATCH_END }
enum Ev { HIT, KO, RESPAWN, SPAWN, GONE, PICKUP, DROP, THROW, SWING, EXPLODE, HEAL, BOUNCE, STATUS, PHASE, SCORE, GRAB, RELEASE, USE, LAND, BREAK, IMMUNE, HAZARD, JUMP, TIRED, DISARM, SINK }
const DT := 1.0 / 30.0
const St := SimPlayer.St
const K := ItemDef.Kind
const E := ItemDef.Effect
const OUT_OF_REACH := [St.DEAD, St.HELD, St.SINK, St.SWIM]

class Pickup:
	var id := 0
	var type := 0
	var pos := Vector3.ZERO
	var spot := -1
	var expires := INF
	var uses := 1
	var free_at := 0.0     # still in the air until then

class Proj:
	var id := 0
	var type := 0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var owner := -1
	var team := -1
	var life := 6.0
	var left := 5.0       # horizontal metres remaining
	var travelled := 0.0
	var fuse := -1.0
	var armed := false    # resting trap
	var done := -1.0      # fading out after its last bounce
	var bounces := 0
	var dmg := 0
	var hit := {}

var cfg := {}
var arena: Arena
var bal: Balance
var rng := RandomNumberGenerator.new()
var players: Array[SimPlayer] = []
var pickups := {}
var projs: Array[Proj] = []
var pending: Array = []          # [time consumed, delay] for each pickup waiting to come back
var next_spawn := 0.0
var tick := 0
var time := 0.0
var phase := Phase.COUNTDOWN
var phase_t := 0.0
var round_no := 0
var ffa := false
var elimination := false
var best_of := 1
var scores := PackedInt32Array()
var wins := PackedInt32Array()
var winner := -1                 # team that won the last round or match, -1 = draw
var events: Array = []
var next_id := 1
var path_budget := 0
var finished := false

func _init(config: Dictionary, roster: Array) -> void:
	cfg = config
	bal = Defs.bal
	arena = Arena.get_arena(cfg.get("arena", 0))
	rng.seed = cfg.get("seed", randi())
	ffa = cfg.get("ffa", false)
	elimination = cfg.get("elimination", false)
	best_of = cfg.get("best_of", 1)
	for r in roster:
		var p := SimPlayer.new()
		p.slot = players.size()
		p.peer = r.get("peer", 0)
		p.name = r.name
		p.chr = r.chr
		p.team = p.slot if ffa else r.team
		p.bot = BotBrain.new(p.slot, r.get("difficulty", 1), rng.randi())
		players.append(p)
	scores.resize(20)
	wins.resize(20)
	_start_round()

func emit(a: Array) -> void:
	events.append(a)

func in_play() -> bool:
	return phase == Phase.PLAY or phase == Phase.OVERTIME

# ---------------------------------------------------------------- rounds

func _start_round() -> void:
	round_no += 1
	scores.fill(0)
	pickups.clear()
	projs.clear()
	pending.clear()
	for p in players:
		p.pos = Vector3(-50, 0, -50)
	for p in players:
		p.reset_life()
		p.out = false
		p.pos = _spawn_position(p)
		p.yaw = rng.randf() * TAU
	for i in pickup_cap():
		_spawn_pickup(false)
	_set_phase(Phase.COUNTDOWN, bal.countdown)

func _set_phase(ph: Phase, secs: float) -> void:
	phase = ph
	phase_t = secs
	emit([Ev.PHASE, ph, secs, round_no, winner, wins.duplicate(), scores.duplicate()])

func _teams() -> Array:
	var t := {}
	for p in players: t[p.team] = true
	return t.keys()

func _leader() -> int:
	var best := -1
	var top := -1
	var alive := {}
	for p in players:
		if not p.out: alive[p.team] = true
	for t in _teams():
		if elimination:
			# The clock ran out: only teams that still have someone standing can win.
			if alive.has(t): best = t if top == -1 else -1; top = 1
		elif scores[t] > top: top = scores[t]; best = t
		elif scores[t] == top: best = -1
	return best

func _finish_round(w: int) -> void:
	winner = w
	if w >= 0: wins[w] += 1
	for p in players:
		if p.holding >= 0: _release(p)
	var need := best_of / 2 + 1
	var over: bool = (w >= 0 and wins[w] >= need) or round_no >= best_of
	if not over:
		_set_phase(Phase.ROUND_END, bal.round_end_time)
		return
	var top := 0
	winner = -1
	for t in _teams():
		if wins[t] > top: top = wins[t]; winner = t
		elif wins[t] == top: winner = -1
	_set_phase(Phase.MATCH_END, 0.0)
	finished = true

func _check_elimination() -> void:
	if not elimination or not in_play(): return
	var alive := {}
	for p in players:
		if not p.out: alive[p.team] = true
	if alive.size() <= 1:
		_finish_round(alive.keys()[0] if alive.size() == 1 else -1)

# ---------------------------------------------------------------- main step

func step() -> void:
	if finished: return
	tick += 1
	time += DT
	phase_t -= DT
	path_budget = 3
	match phase:
		Phase.COUNTDOWN:
			if phase_t <= 0.0: _set_phase(Phase.PLAY, bal.round_time)
		Phase.PLAY:
			if phase_t <= 0.0:
				var w := _leader()
				if w >= 0: _finish_round(w)
				else: _set_phase(Phase.OVERTIME, bal.overtime)
		Phase.OVERTIME:
			if phase_t <= 0.0: _finish_round(_leader())
		Phase.ROUND_END:
			if phase_t <= 0.0: _start_round()
	for p in players: _step_player(p)
	for p in players: _place_held(p)
	_separate()
	_step_projectiles()
	if in_play(): _step_pickups()
	_check_elimination()

func _step_player(p: SimPlayer) -> void:
	var mv := Vector2.ZERO
	var press := 0
	if p.peer == 0 or not p.connected:
		if in_play() and p.state != St.DEAD:
			var r := p.bot.tick(self, p)
			mv = r[0]
			press = r[1]
		p.queue.clear()
	elif not p.queue.is_empty():
		var q: Array = p.queue.pop_front()
		p.ack = q[0]
		mv = q[1]
		press = q[2]
		p.last_mv = mv
		p.starved = 0
	else:
		p.starved += 1
		mv = p.last_mv if p.starved < 10 else Vector2.ZERO
	if not in_play():
		mv = Vector2.ZERO
		press = 0
	if p.state == St.DEAD:
		if not p.out and in_play() and tick >= p.respawn_tick: _respawn(p)
		return
	_timers(p)
	p.can_dodge = p.holding < 0 and not (p.item > 0 and Defs.item(p.item).heavy)
	p.speed_mul = _speed(p)
	var was := p.state
	p.step(mv, press, arena, time)
	if p.state == St.LAUNCH and p.on_floor:
		_land(p)
	elif press & Defs.B_JUMP and was == St.NORMAL and not p.on_floor and p.vel.y > 6.0:
		emit([Ev.JUMP, p.slot])
	if not in_play(): return
	if p.state == St.HELD:
		if press & ~Defs.B_RUN: p.hold_t -= bal.struggle_per_press
		return
	if p.can_act() and press: _act(p, press)
	_step_attack(p)
	_hazards(p)

func _timers(p: SimPlayer) -> void:
	for k in p.cd:
		if p.cd[k] > 0.0: p.cd[k] = maxf(0.0, p.cd[k] - DT)
	# Does not run out while you fly or lie on the ground, so a throw leaves you the full time on your feet.
	if p.state != St.LAUNCH and p.state != St.GETUP: p.grab_immune -= DT
	p.cc_immune -= DT; p.protect -= DT; p.hazard_cd -= DT
	p.speed_t -= DT; p.shield_t -= DT; p.invincible_t -= DT; p.slow_t -= DT; p.dizzy_t -= DT
	p.combo_t -= DT
	if p.combo_t <= 0.0: p.combo = 0
	if p.shield_t <= 0.0: p.shield_hp = 0
	if p.holding >= 0:
		var v := players[p.holding]
		v.hold_t -= DT
		v.held_for += DT
		if v.hold_t <= 0.0 and v.held_for >= bal.hold_player_min: _release(p)

func _speed(p: SimPlayer) -> float:
	var m := 1.0
	if p.holding >= 0: m = bal.hold_player_speed_mul
	elif p.item > 0: m = bal.heavy_speed_mul if Defs.item(p.item).heavy else bal.carry_speed_mul
	if p.speed_t > 0.0: m *= bal.boost_speed_mul
	if p.slow_t > 0.0: m *= bal.slow_speed_mul
	if p.dizzy_t > 0.0: m *= 0.7
	return m

func _separate() -> void:
	for i in players.size():
		var a := players[i]
		if a.state in OUT_OF_REACH: continue
		for j in range(i + 1, players.size()):
			var b := players[j]
			if b.state in OUT_OF_REACH: continue
			var dx := b.pos.x - a.pos.x
			if dx > 0.7 or dx < -0.7: continue
			var dz := b.pos.z - a.pos.z
			var d2 := dx * dx + dz * dz
			if d2 > 0.49 or absf(a.pos.y - b.pos.y) > 1.2: continue
			var d := sqrt(d2)
			var n := Vector2(dx, dz) / d if d > 0.01 else Vector2.from_angle(i)
			var push := n * (0.7 - d) * 0.25
			_nudge(a, -push)
			_nudge(b, push)

func _nudge(p: SimPlayer, by: Vector2) -> void:
	var nx := p.pos.x + by.x
	var nz := p.pos.z + by.y
	if not arena.blocked(nx + signf(by.x) * SimPlayer.R, nz + signf(by.y) * SimPlayer.R, p.pos.y, SimPlayer.H):
		p.pos.x = nx
		p.pos.z = nz

# ---------------------------------------------------------------- actions

func _act(p: SimPlayer, press: int) -> void:
	if press & (Defs.B_PUNCH | Defs.B_KICK | Defs.B_GRAB | Defs.B_THROW): p.protect = 0.0
	if p.holding >= 0:
		if press & Defs.B_THROW: _throw_player(p)
		elif press & Defs.B_DROP: _release(p)
		return
	var def: ItemDef = Defs.item(p.item) if p.item > 0 else null
	if def:
		if press & Defs.B_THROW: _use_item(p, def)
		elif press & Defs.B_DROP: _drop_item(p)
		elif press & Defs.B_PUNCH and def.kind == K.MELEE and p.cd.item <= 0.0: _begin_attack(p, 3, bal.melee_item_time)
		elif press & Defs.B_KICK and def.id == 18 and p.cd.kick <= 0.0: _begin_attack(p, 2, bal.kick_time)
		return
	if press & Defs.B_PUNCH and p.cd.punch <= 0.0: _begin_attack(p, 1, bal.punch_time)
	elif press & Defs.B_KICK and p.cd.kick <= 0.0: _begin_attack(p, 2, bal.kick_time)
	elif press & Defs.B_GRAB and p.cd.grab <= 0.0: _grab(p)

func _begin_attack(p: SimPlayer, kind: int, secs: float) -> void:
	_assist(p, 2.2, 0.35)
	p.state = St.ATTACK
	p.state_t = secs
	p.atk = kind
	p.atk_t = 0.0
	p.atk_done = false
	match kind:
		1: p.cd.punch = bal.punch_cooldown
		2: p.cd.kick = bal.kick_cooldown
		3: p.cd.item = bal.melee_item_cooldown
	emit([Ev.SWING, p.slot, kind, p.item, _next_move(p, kind)])

## A random look for this punch or kick, never the same one twice in a row. Chosen here so that everyone sees the same.
## It has its own dice: the looks never change how a match plays out.
func _next_move(p: SimPlayer, kind: int) -> int:
	if not Defs.MOVES.has(kind): return 0
	var n: int = Defs.MOVES[kind]
	var last: int = p.moves[kind]
	p.moves[kind] = randi() % n if last < 0 else (last + 1 + randi() % (n - 1)) % n
	return p.moves[kind]

## Small aim help so touch controls feel fair: turn toward an enemy already almost in front.
func _assist(p: SimPlayer, dist: float, min_dot: float) -> void:
	if p.poop_t > 0.0: return     # no aiming help for the blind
	var best := INF
	for e in players:
		if e.team == p.team or e.state in OUT_OF_REACH: continue
		var to := e.pos - p.pos
		if absf(to.y) > 3.5: continue
		to.y = 0.0
		var l := to.length()
		if l > dist or l < 0.05 or l > best: continue
		if p.forward().dot(to / l) < min_dot: continue
		best = l
		p.yaw = atan2(to.x, to.z)

func _step_attack(p: SimPlayer) -> void:
	if p.atk_done: return
	if p.state != St.ATTACK:
		p.atk_done = true
		return
	p.atk_t += DT
	var def: ItemDef = Defs.item(p.item) if p.item > 0 else null
	var windup: float = [0.0, bal.punch_windup, bal.kick_windup, bal.melee_item_windup][p.atk]
	if p.atk_t < windup: return
	p.atk_done = true
	var reach: float = [0.0, bal.punch_range, bal.kick_range, bal.melee_item_range][p.atk]
	var targets: Array[SimPlayer] = []
	for e in players:
		if e.team == p.team or e.state in OUT_OF_REACH: continue
		var to := e.pos - p.pos
		if absf(to.y) > 1.1: continue
		to.y = 0.0
		var l := to.length()
		if l > reach + 0.2: continue
		if l > 0.4 and p.forward().dot(to / l) < 0.45: continue
		if not arena.clear_line(p.pos + Vector3.UP * 0.9, e.pos + Vector3.UP * 0.9): continue
		targets.append(e)
	targets.sort_custom(func(a, b): return a.pos.distance_squared_to(p.pos) < b.pos.distance_squared_to(p.pos))
	if p.atk != 3 and targets.size() > 1: targets.resize(1)
	for e in targets:
		var dir := (e.pos - p.pos) * Vector3(1, 0, 1)
		dir = dir.normalized() if dir.length() > 0.05 else p.forward()
		match p.atk:
			1: _hurt(e, p.slot, bal.punch_damage, dir * bal.punch_knockback, E.NONE, bal.flinch_time, 1)
			2: _hurt(e, p.slot, bal.kick_damage, dir * bal.kick_knockback, E.NONE, bal.flinch_time * 2.0, 2)
			3: if def: _hurt(e, p.slot, def.damage, dir * def.knockback, def.effect, def.effect_time, 100 + def.id)
	if p.atk == 3 and def:
		p.item_uses -= 1
		if p.item_uses <= 0:
			emit([Ev.BREAK, p.item, p.pos + p.forward() + Vector3.UP, p.slot])
			p.item = 0

func _grab(p: SimPlayer) -> void:
	p.cd.grab = bal.grab_cooldown
	_assist(p, 1.8, 0.2)
	var best := bal.grab_range + 0.01
	var pick: Pickup = null
	for id in pickups:
		var k: Pickup = pickups[id]
		if k.free_at > time: continue
		var d := Vector2(k.pos.x - p.pos.x, k.pos.z - p.pos.z).length()
		if d < best and absf(k.pos.y - p.pos.y) < 1.0:
			best = d
			pick = k
	var foe: SimPlayer = null
	for e in players:
		if e.team == p.team or not _grabbable(e): continue
		var to := e.pos - p.pos
		if absf(to.y) > 0.9: continue
		to.y = 0.0
		var l := to.length()
		if l < best and (l < 0.4 or p.forward().dot(to / l) > 0.4) and arena.clear_line(p.pos + Vector3.UP, e.pos + Vector3.UP):
			best = l
			foe = e
	var weak := foe != null and p.energy < bal.throw_player_energy
	if weak: foe = null
	if foe:
		foe.state = St.HELD
		foe.state_t = 0.0
		foe.held_by = p.slot
		foe.hold_t = bal.hold_player_max
		foe.held_for = 0.0
		if foe.item > 0: _drop_item(foe)
		if foe.holding >= 0: _release(foe)
		p.holding = foe.slot
		emit([Ev.GRAB, p.slot, foe.slot])
	elif pick:
		p.item = pick.type
		p.item_uses = pick.uses
		_remove_pickup(pick)
		emit([Ev.PICKUP, p.slot, pick.type, pick.id])
	else:
		if weak: emit([Ev.TIRED, p.slot])
		emit([Ev.SWING, p.slot, 4, 0])

func _grabbable(e: SimPlayer) -> bool:
	return e.state in [St.NORMAL, St.ATTACK, St.STUN, St.SLIP] and e.grab_immune <= 0.0 and e.protect <= 0.0 and e.invincible_t <= 0.0

func _place_held(p: SimPlayer) -> void:
	if p.holding < 0: return
	var v := players[p.holding]
	# Held low when there is a slab above, so nobody is ever pushed through a ceiling.
	v.pos = p.pos + Vector3(0, minf(1.25, maxf(0.0, arena.ceiling(p.pos.x, p.pos.z, p.pos.y) - p.pos.y - SimPlayer.H)), 0)
	v.yaw = p.yaw
	v.vel = Vector3.ZERO

func _release(p: SimPlayer) -> void:
	if p.holding < 0: return
	var v := players[p.holding]
	p.holding = -1
	v.held_by = -1
	if v.state == St.HELD:
		v.state = St.NORMAL
		v.pos = p.pos
		v.on_floor = false
	v.grab_immune = bal.regrab_immunity
	p.cd.grab = 1.0
	emit([Ev.RELEASE, p.slot, v.slot])

func _throw_player(p: SimPlayer) -> void:
	var v := players[p.holding]
	_assist(p, 5.0, 0.8)
	_release(p)
	p.energy = maxf(0.0, p.energy - bal.throw_player_energy)
	var up := bal.throw_up_velocity
	if arena.ceiling(p.pos.x, p.pos.z, p.pos.y) < 90.0: up = 2.5
	_launch(v, p.forward() * 5.5, up, bal.player_throw_distance)
	v.thrown_by = p.slot
	v.last_hitter = p.slot
	v.last_hit_t = time
	emit([Ev.THROW, p.slot, 0, v.slot])

func _launch(v: SimPlayer, flat: Vector3, up: float, dist: float) -> void:
	if v.holding >= 0: _release(v)
	if v.held_by >= 0: _release(players[v.held_by])
	v.state = St.LAUNCH
	v.state_t = 0.0
	v.vel = Vector3(flat.x, up, flat.z)
	v.on_floor = false
	v.launch_left = dist
	v.fall_from = v.pos.y
	v.thrown_by = -1

func _land(p: SimPlayer) -> void:
	if arena.surface_at(p.pos) == Arena.Surf.WATER:
		# The water is soft. What it does next is bad enough.
		p.state = St.SWIM
		p.state_t = bal.swim_time
		p.thrown_by = -1
		return
	p.state = St.GETUP
	p.state_t = bal.getup_time
	p.cc_immune = bal.cc_immunity + bal.getup_time
	emit([Ev.LAND, p.slot, p.pos])
	if p.thrown_by >= 0:
		var by := p.thrown_by
		p.thrown_by = -1
		var drop := maxf(0.0, p.fall_from - p.pos.y - 1.0)
		var dmg := clampi(bal.throw_player_damage_min + int(drop * 2.0), bal.throw_player_damage_min, bal.throw_player_damage_max)
		_hurt(p, by, dmg, Vector3.ZERO, E.NONE, 0.0, 3)

func _use_item(p: SimPlayer, def: ItemDef) -> void:
	match def.kind:
		K.CONSUME:
			match def.effect:
				E.HEAL: _heal(p, def.amount)
				E.SPEED: p.speed_t = def.effect_time
				E.SHIELD: p.shield_t = def.effect_time; p.shield_hp = def.amount
				E.INVINCIBLE: p.invincible_t = def.effect_time
			emit([Ev.USE, p.slot, def.id])
			p.item = 0
			return
		K.LAUNCHER:
			_assist(p, bal.rocket_range, 0.85)
			_shoot(p, def, p.forward() * 14.0, bal.rocket_range)
			p.item_uses -= 1
			p.cd.item = 0.5
			p.state = St.ATTACK
			p.state_t = 0.45
			p.atk = 4
			p.atk_done = true
			if p.item_uses <= 0: p.item = 0
			return
	_assist(p, bal.max_throw_distance + 0.5, 0.85)
	var dist := bal.heavy_throw_distance if def.heavy else bal.max_throw_distance
	if def.kind == K.TRAP: dist = 2.5
	elif def.kind == K.TEAM_HEAL: dist = 2.0
	var air := 0.75   # seconds of flight from shoulder height to the floor
	var fast := 1.0 if def.kind != K.ROLLER else 1.3
	_shoot(p, def, p.forward() * (dist / air * fast) + Vector3.UP * bal.throw_up_velocity, dist)
	p.item = 0
	p.state = St.ATTACK
	p.state_t = 0.25
	p.atk = 5
	p.atk_done = true

func _shoot(p: SimPlayer, def: ItemDef, vel: Vector3, dist: float) -> void:
	if projs.size() >= bal.max_projectiles:
		# Hard limit: the oldest one makes room.
		emit([Ev.BREAK, projs[0].type, projs[0].pos, -1])
		projs.remove_at(0)
	var j := Proj.new()
	j.id = next_id
	next_id += 1
	j.type = def.id
	j.pos = p.pos + Vector3(0, 1.2, 0)
	j.vel = vel
	if arena.ceiling(p.pos.x, p.pos.z, p.pos.y) < 90.0: j.vel.y = minf(j.vel.y, 3.0)
	j.owner = p.slot
	j.team = p.team
	j.left = dist
	j.life = bal.projectile_life
	j.fuse = def.fuse if def.fuse > 0.0 else -1.0
	j.dmg = def.damage if def.kind != K.MELEE else mini(def.damage, 10)
	projs.append(j)
	emit([Ev.THROW, p.slot, def.id, -1, j.id])

func _drop_item(p: SimPlayer) -> void:
	if p.item <= 0: return
	var k := Pickup.new()
	k.type = p.item
	k.uses = p.item_uses
	k.pos = p.pos
	k.pos.y = arena.floor_at(p.pos.x, p.pos.z, p.pos.y, time)
	k.expires = time + bal.dropped_life
	p.item = 0
	_add_pickup(k)
	emit([Ev.DROP, p.slot, k.type])

## The blow of an enemy knocks the weapon out of the hands. It flies a little way and is free for everyone.
func _disarm(v: SimPlayer, by: int, knock: Vector3) -> void:
	var k := Pickup.new()
	k.type = v.item
	k.uses = v.item_uses
	k.pos = _loose_spot(v.pos, knock)
	k.expires = time + bal.dropped_life
	k.free_at = time + bal.disarm_wait
	v.item = 0
	_add_pickup(k)
	emit([Ev.DISARM, v.slot, by, k.type, k.id])

## A place on the same floor in about that direction, not in a wall and not in a hazard. If there is none: right here.
func _loose_spot(from: Vector3, dir: Vector3) -> Vector3:
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3.BACK.rotated(Vector3.UP, rng.randf() * TAU)
	for turn: float in [rng.randf_range(-0.6, 0.6), 1.2, -1.2, PI]:
		for far: float in [1.0, 0.6]:
			var p := from + dir.rotated(Vector3.UP, turn) * bal.disarm_distance * far
			if p.x < 1.0 or p.z < 1.0 or p.x > Arena.N - 1.0 or p.z > Arena.N - 1.0: continue
			p.y = arena.floor_at(p.x, p.z, from.y, time)
			if absf(p.y - from.y) < 0.6 and not arena.is_danger(p) and not arena.solid(p + Vector3.UP * 0.5) and arena.clear_line(from + Vector3.UP * 0.8, p + Vector3.UP * 0.8): return p
	return Vector3(from.x, arena.floor_at(from.x, from.z, from.y, time), from.z)

func _heal(p: SimPlayer, amount: int) -> void:
	var before := p.hp
	p.hp = mini(bal.max_hp, p.hp + amount)
	emit([Ev.HEAL, p.slot, p.hp - before])

# ---------------------------------------------------------------- damage

## The single place where damage, knockback and crowd control are decided.
func _hurt(v: SimPlayer, by: int, dmg: int, knock: Vector3, effect: int, secs: float, kind: int) -> bool:
	if v.state == St.DEAD or not in_play(): return false
	if by >= 0 and by != v.slot and players[by].team == v.team: return false
	if v.protect > 0.0 or v.invincible_t > 0.0:
		emit([Ev.IMMUNE, v.slot, by])
		return false
	if by >= 0 and by != v.slot:
		v.last_hitter = by
		v.last_hit_t = time
	var covered := v.shield_hp >= dmg and dmg > 0      # the shield took all of it
	if v.shield_hp > 0 and dmg > 0:
		var soak := mini(v.shield_hp, dmg)
		v.shield_hp -= soak
		dmg -= soak
		if v.shield_hp <= 0: v.shield_t = 0.0
	v.hp -= dmg
	emit([Ev.HIT, by, v.slot, dmg, kind, v.pos])
	if by >= 0 and by != v.slot and v.item > 0 and not covered and Defs.item(v.item).is_weapon() and rng.randf() < bal.disarm_chance: _disarm(v, by, knock)
	# Friends can knock somebody free, but not in the first seconds. Whatever takes the carrier off the feet always does.
	if v.holding >= 0 and (v.hp <= 0 or players[v.holding].held_for >= bal.hold_player_min): _release(v)
	if v.hp <= 0:
		_knock_out(v, by < 0)
		return true
	if effect == E.POOP:
		v.poop_t = secs
		emit([Ev.STATUS, v.slot, effect])
	if v.state in OUT_OF_REACH: return true
	match effect:
		E.SLOW: v.slow_t = secs
		E.DIZZY: v.dizzy_t = secs; emit([Ev.STATUS, v.slot, effect])
	if v.state == St.LAUNCH: return true
	if v.cc_immune > 0.0:
		v.vel += knock * 0.35
		return true
	match effect:
		E.STUN, E.FREEZE, E.SLIP:
			if v.holding >= 0: _release(v)
			v.state = {E.STUN: St.STUN, E.FREEZE: St.FREEZE, E.SLIP: St.SLIP}[effect]
			v.state_t = secs
			v.cc_immune = secs + bal.cc_immunity
			if effect == E.SLIP: v.vel = v.forward() * 5.0
			elif knock != Vector3.ZERO: v.vel = knock
			emit([Ev.STATUS, v.slot, effect])
			return true
		E.LAUNCH:
			_launch(v, knock.limit_length(11.0), 6.5, bal.max_launch_distance)
			return true
	if knock == Vector3.ZERO: return true
	v.combo = v.combo + 1
	v.combo_t = bal.combo_window
	if v.combo >= bal.combo_hits_to_launch:
		# The third quick hit always sends the victim away, which ends any stun lock.
		v.combo = 0
		_launch(v, knock.normalized() * 6.0, 5.5, 4.0)
	else:
		v.vel = Vector3(knock.x, v.vel.y, knock.z)
		if secs > 0.0:
			v.state = St.STUN
			v.state_t = secs if effect == E.NONE else bal.flinch_time      # poop lasts for seconds, but it does not hold the feet
	return true

## `trap`: something of the arena did it.
func _knock_out(v: SimPlayer, trap := false) -> void:
	v.hp = 0
	if v.held_by >= 0: _release(players[v.held_by])
	if v.state in [St.SINK, St.SWIM]: v.item = 0      # the sand and the water keep it
	if v.item > 0: _drop_item(v)
	v.state = St.DEAD
	v.vel = Vector3.ZERO
	v.deaths += 1
	v.respawn_tick = tick + roundi(bal.respawn_time / DT)
	v.thrown_by = -1
	var credit := -1
	# An enemy who recently touched the victim earns the point.
	if v.last_hitter >= 0 and time - v.last_hit_t <= bal.ko_credit_window and players[v.last_hitter].team != v.team:
		credit = v.last_hitter
		players[credit].kos += 1
		players[credit].score += 1
		scores[players[credit].team] += 1
	elif trap:
		# Otherwise the other team gets it, in a Royal Rumble everybody else.
		if ffa:
			for p in players: scores[p.team] += int(p != v)
		else: scores[1 - v.team] += 1
	if elimination: v.out = true
	emit([Ev.KO, v.slot, credit, v.pos, trap])
	emit([Ev.SCORE, scores.duplicate()])

func _respawn(p: SimPlayer) -> void:
	p.pos = _spawn_position(p)
	p.reset_life()
	p.protect = bal.spawn_protection
	p.yaw = rng.randf() * TAU
	emit([Ev.RESPAWN, p.slot, p.pos])

func _spawn_position(p: SimPlayer) -> Vector3:
	var best := arena.safe[0]
	var best_score := -INF
	for i in 24:
		var c: Vector3 = arena.safe[rng.randi() % arena.safe.size()]
		var near := 99.0
		var any := 99.0
		for o in players:
			if o == p or o.state == St.DEAD: continue
			var d := o.pos.distance_to(c)
			any = minf(any, d)
			if o.team != p.team: near = minf(near, d)
		if any < 1.5: continue
		var blocked := false
		for id in pickups:
			if pickups[id].pos.distance_to(c) < 1.2: blocked = true
		for j in projs:
			if j.pos.distance_to(c) < 4.0: blocked = true
		if blocked: continue
		if near >= bal.spawn_enemy_distance: return c
		if near > best_score:
			best_score = near
			best = c
	return best

func _hazards(p: SimPlayer) -> void:
	if p.state == St.DEAD: return
	if p.state == St.SINK:
		if p.state_t <= 0.0: _knock_out(p, true)
		return
	if p.state == St.SWIM:
		if p.state_t == bal.swim_time: _fall_in(p)
		elif p.state_t <= 0.0 and p.protect <= 0.0 and p.invincible_t <= 0.0: _knock_out(p, true)
		return
	var s := arena.surface_at(p.pos) if p.on_floor else 0
	if s == Arena.Surf.QUICKSAND:
		if arena.sand_depth(p.pos) >= bal.sand_middle and p.protect <= 0.0 and p.invincible_t <= 0.0: _swallow(p)
		return
	if p.hazard_cd > 0.0: return
	if s == Arena.Surf.LAVA:
		for m in arena.movers:
			if m.has(p.pos.x, p.pos.z, time) and m.top(time) > -0.3: return
		p.hazard_cd = bal.hazard_cooldown
		_hurt(p, -1, bal.hazard_medium, Vector3.ZERO, E.NONE, 0.0, 50)
		if p.state != St.DEAD: p.vel.y = 6.0; p.on_floor = false
		return
	var near := arena.danger[Arena.cell(p.pos.x, p.pos.z)]
	if near == 0 or near * 0.1 + 0.7 < p.pos.y: return
	for h in arena.hazards:
		if h.touches(p.pos, time):
			p.hazard_cd = bal.hazard_cooldown
			var c := h.at(time)
			var away := (p.pos - c) * Vector3(1, 0, 1)
			away = away.normalized() if away.length() > 0.05 else p.forward()
			var hard := h.kind != Hazard.Kind.STEAM
			_hurt(p, -1, h.dmg, away * h.knock, E.LAUNCH if hard else E.NONE, 0.2, 52 + h.kind)
			return

## Into the icy water, which hurts at once. Whoever was carried has to swim as well.
func _fall_in(p: SimPlayer) -> void:
	if p.holding >= 0: _release(p)
	p.atk_done = true
	if time - p.last_hit_t <= bal.ko_credit_window: p.last_hit_t = time
	_hurt(p, -1, bal.cold_water, Vector3.ZERO, E.NONE, 0.0, 51)

## In the middle of the quicksand there is no way back. Whoever was carried jumps off in time.
func _swallow(p: SimPlayer) -> void:
	if p.holding >= 0:
		var v := players[p.holding]
		var away := Vector2(p.pos.x - arena.pit.x, p.pos.z - arena.pit.y)
		away = away.normalized() if away.length() > 0.05 else Vector2(sin(p.yaw), cos(p.yaw))
		_launch(v, Vector3(away.x, 0, away.y) * 5.5, bal.throw_up_velocity, bal.player_throw_distance)
	p.state = St.SINK
	p.state_t = bal.sand_sink_time
	p.vel = Vector3.ZERO
	p.atk_done = true
	# The one who pushed or threw them in earns the point, even though it takes a while.
	if time - p.last_hit_t <= bal.ko_credit_window: p.last_hit_t = time
	emit([Ev.SINK, p.slot, p.pos])

# ---------------------------------------------------------------- projectiles

func _step_projectiles() -> void:
	var i := 0
	while i < projs.size():
		var j := projs[i]
		if _step_proj(j): projs.remove_at(i)
		else: i += 1

func _step_proj(j: Proj) -> bool:
	var def := Defs.item(j.type)
	j.life -= DT
	if j.armed: return _step_trap(j, def)
	if j.done >= 0.0:
		j.done -= DT
		if j.done < 0.0:
			emit([Ev.BREAK, j.type, j.pos, -1])
			return true
	if j.fuse > 0.0:
		j.fuse -= DT
		if j.fuse <= 0.0:
			_explode(j, def)
			return true
	if j.life <= 0.0:
		if def.kind == K.LAUNCHER or def.kind == K.BOMB: _explode(j, def)
		else: emit([Ev.BREAK, j.type, j.pos, -1])
		return true
	var rocket := def.kind == K.LAUNCHER
	if not rocket: j.vel.y -= bal.gravity * DT
	var flat := Vector2(j.vel.x, j.vel.z)
	var go := flat.length() * DT
	if j.left <= 0.0:
		if rocket:
			_explode(j, def)
			return true
		j.vel.x = 0.0
		j.vel.z = 0.0
	elif go > j.left:
		j.vel.x *= j.left / go
		j.vel.z *= j.left / go
		go = j.left
	j.left -= go
	j.travelled += go
	var n := maxi(1, ceili(j.vel.length() * DT / 0.3))
	for s in n:
		var np := j.pos + j.vel * DT / n
		var r := minf(def.radius, 0.45)
		var side := Vector3(np.x, maxf(j.pos.y, arena.ground(j.pos.x, j.pos.z) + 0.05) + 0.05, np.z)
		if arena.solid(side):
			if rocket or _contact_bomb(j, def):
				_explode(j, def)
				return true
			if def.kind == K.IMPACT and j.type != 6:
				emit([Ev.BREAK, j.type, j.pos, -1])
				return true
			j.vel.x *= -0.4
			j.vel.z *= -0.4
			_bounce(j)
			np = Vector3(j.pos.x, np.y, j.pos.z)
		if arena.solid(Vector3(np.x, np.y - 0.02, np.z)) and j.vel.y <= 0.0 and not rocket:
			np.y = arena.floor_at(np.x, np.z, j.pos.y, time)
			if _contact_bomb(j, def):
				j.pos = np
				_explode(j, def)
				return true
			if def.kind == K.TRAP:
				j.pos = np
				_arm(j, def)
				return false
			if j.type == 7 or j.type == 16:
				emit([Ev.BREAK, j.type, np, -1])
				return true
			if j.vel.y < -2.5:
				j.vel.y *= -clampf(def.bounce, 0.0, 0.75)
				_bounce(j)
			else: j.vel.y = 0.0
			if def.kind != K.ROLLER:
				j.vel.x *= 0.5
				j.vel.z *= 0.5
			if j.done < 0.0 and j.fuse < 0.0 and (Vector2(j.vel.x, j.vel.z).length() < 0.8 or j.left <= 0.0): j.done = 0.8
		elif arena.solid(np) and j.vel.y > 0.0:
			j.vel.y = 0.0
			np.y = j.pos.y
		j.pos = np
		if j.done < 0.0:
			for v in players:
				if v.slot == j.owner or v.state in OUT_OF_REACH or j.hit.has(v.slot): continue
				if v.team == j.team: continue
				var d := v.pos + Vector3.UP * 0.8 - j.pos
				if absf(d.y) > 0.8 + r or Vector2(d.x, d.z).length() > 0.45 + r: continue
				if rocket or _contact_bomb(j, def) or def.fuse > 0.0 and j.fuse < 0.0:
					_explode(j, def)
					return true
				if def.kind == K.TEAM_HEAL or j.fuse > 0.0 or def.kind == K.TRAP: continue
				j.hit[v.slot] = true
				var dir := Vector3(j.vel.x, 0, j.vel.z)
				dir = dir.normalized() if dir.length() > 0.1 else d.normalized() * Vector3(1, 0, 1)
				_hurt(v, j.owner, j.dmg, dir * def.knockback, def.effect if def.kind != K.MELEE else E.NONE, maxf(def.effect_time, 0.3), 100 + j.type)
				if def.kind == K.IMPACT or def.kind == K.MELEE:
					emit([Ev.BREAK, j.type, j.pos, -1])
					return true
	return false

func _contact_bomb(j: Proj, def: ItemDef) -> bool:
	return (def.kind == K.BOMB and j.fuse < 0.0) or def.kind == K.TEAM_HEAL

func _bounce(j: Proj) -> void:
	j.bounces += 1
	if j.bounces <= 4: emit([Ev.BOUNCE, j.type, j.pos])

func _arm(j: Proj, def: ItemDef) -> void:
	j.vel = Vector3.ZERO
	j.armed = true
	j.life = bal.trap_life
	emit([Ev.BOUNCE, def.id, j.pos])

func _step_trap(j: Proj, def: ItemDef) -> bool:
	if j.life <= 0.0:
		emit([Ev.BREAK, j.type, j.pos, -1])
		return true
	for v in players:
		if v.team == j.team or v.state in OUT_OF_REACH or not v.on_floor: continue
		if v.pos.distance_to(j.pos) > def.radius: continue
		match def.effect:
			E.SLOW:
				if v.protect <= 0.0 and v.invincible_t <= 0.0:
					if v.slow_t <= 0.0: emit([Ev.STATUS, v.slot, E.SLOW])
					v.slow_t = def.effect_time * 0.5
			E.SLIP:
				if v.cc_immune > 0.0 or v.state == St.LAUNCH: continue
				_hurt(v, j.owner, 0, Vector3.ZERO, E.SLIP, def.effect_time, 100 + j.type)
				return true
			_:
				_explode(j, def)
				return true
	return false

func _explode(j: Proj, def: ItemDef) -> void:
	emit([Ev.EXPLODE, def.id, j.pos])
	for v in players:
		if v.state in [St.DEAD, St.SINK, St.SWIM]: continue
		var to := v.pos + Vector3.UP * 0.6 - j.pos
		var d := to.length()
		if d > def.radius + 0.3: continue
		if def.kind == K.TEAM_HEAL:
			if v.team == j.team: _heal(v, def.amount)
			continue
		if not arena.clear_line(j.pos + Vector3.UP * 0.4, v.pos + Vector3.UP * 0.9): continue
		var mine := v.slot == j.owner
		if v.team == j.team and not mine: continue
		if mine and def.damage < 15: continue
		var k := clampf(d / def.radius, 0.0, 1.0)
		var dmg := roundi(def.damage * lerpf(1.0, 0.5, k) * (0.5 if mine else 1.0))
		var dir := to * Vector3(1, 0, 1)
		dir = dir.normalized() if dir.length() > 0.05 else Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		_hurt(v, j.owner, dmg, dir * def.knockback * lerpf(1.0, 0.45, k), def.effect, maxf(def.effect_time, 0.3), 100 + def.id)

# ---------------------------------------------------------------- pickups

func pickup_cap() -> int:
	return clampi(ceili(bal.pickups_at_20_players * players.size() / 20.0), bal.pickups_minimum, bal.pickups_at_20_players)

func _add_pickup(k: Pickup) -> void:
	k.id = next_id
	next_id += 1
	pickups[k.id] = k
	emit([Ev.SPAWN, k.id, k.type, k.pos])

func _remove_pickup(k: Pickup) -> void:
	pickups.erase(k.id)
	emit([Ev.GONE, k.id])
	if k.spot >= 0:
		pending.append([time, rng.randf_range(bal.respawn_delay_min, bal.respawn_delay_max)])

func _step_pickups() -> void:
	for id in pickups.keys():
		if pickups[id].expires < time: _remove_pickup(pickups[id])
	var rate := bal.overtime_rate if phase == Phase.OVERTIME else 1.0
	if pending.is_empty() or time < next_spawn: return
	# Overtime halves every waiting time. The cap below never changes.
	pending.sort_custom(func(a, b): return a[0] + a[1] < b[0] + b[1])
	if time < pending[0][0] + pending[0][1] / rate or pickups.size() >= pickup_cap(): return
	if _spawn_pickup(true):
		pending.pop_front()
		next_spawn = time + bal.spawn_rate_limit / rate

func _spawn_pickup(check: bool) -> bool:
	var free := []
	for s in arena.item_spots.size():
		var pos := arena.item_spots[s]
		var ok := true
		for id in pickups:
			if pickups[id].pos.distance_to(pos) < 1.5: ok = false; break
		if ok and check:
			for p in players:
				if p.state != St.DEAD and p.pos.distance_to(pos) < 1.5: ok = false; break
		if ok: free.append(s)
	if free.is_empty(): return false
	var k := Pickup.new()
	k.spot = free[rng.randi() % free.size()]
	k.pos = arena.item_spots[k.spot]
	k.type = roll_item()
	k.uses = Defs.item(k.type).uses
	_add_pickup(k)
	return true

func roll_item() -> int:
	var total := bal.weight_common + bal.weight_rare + bal.weight_legendary
	var r := rng.randf() * total
	var want := ItemDef.Rarity.COMMON
	if r >= bal.weight_common + bal.weight_rare: want = ItemDef.Rarity.LEGENDARY
	elif r >= bal.weight_common: want = ItemDef.Rarity.RARE
	var list := []
	for t in range(1, Defs.ITEM_COUNT + 1):
		if Defs.item(t).rarity == want: list.append(t)
	return list[rng.randi() % list.size()]

# ---------------------------------------------------------------- network view

func push_input(slot: int, seq: int, mv: Vector2, press: int) -> void:
	var p := players[slot]
	if seq <= p.ack or (not p.queue.is_empty() and seq <= p.queue[-1][0]): return
	if not (is_finite(mv.x) and is_finite(mv.y)): return
	p.queue.append([seq, mv.limit_length(1.0), press & 255])
	# One input is used per tick, so sending faster gains nothing. Old ones are merged away.
	while p.queue.size() > 5:
		var old: Array = p.queue.pop_front()
		p.queue[0][2] |= old[2]

func shared_snapshot() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8 + players.size() * 13 + 1 + projs.size() * 10)
	b.encode_u32(0, tick)
	b.encode_u8(4, phase)
	b.encode_u16(5, int(clampf(phase_t, 0.0, 600.0) * 100.0))
	b.encode_u8(7, players.size())
	var o := 8
	for p in players:
		var f := 0
		if p.on_floor: f |= 1
		if p.protect > 0.0: f |= 2
		if p.shield_hp > 0: f |= 4
		if p.invincible_t > 0.0: f |= 8
		if p.speed_t > 0.0: f |= 16
		if p.slow_t > 0.0: f |= 32
		if p.poop_t > 0.0: f |= 64
		if p.dizzy_t > 0.0: f |= 128
		if p.out: f |= 256
		if not p.connected: f |= 512
		if p.running and p.state == St.NORMAL: f |= 1024
		b.encode_u16(o, f)
		b.encode_u8(o + 2, p.state | (p.atk << 4))
		b.encode_u16(o + 3, int(p.pos.x * 100.0))
		b.encode_s16(o + 5, int(p.pos.y * 100.0))
		b.encode_u16(o + 7, int(p.pos.z * 100.0))
		b.encode_u8(o + 9, int(fposmod(p.yaw, TAU) / TAU * 256.0) & 255)
		b.encode_u8(o + 10, clampi(p.hp, 0, 255))
		b.encode_u8(o + 11, p.item)
		b.encode_s8(o + 12, p.holding)
		o += 13
	b.encode_u8(o, projs.size())
	o += 1
	for j in projs:
		b.encode_u16(o, j.id & 0xffff)
		b.encode_u8(o + 2, j.type)
		b.encode_u16(o + 3, int(clampf(j.pos.x, 0, 60) * 100.0))
		b.encode_s16(o + 5, int(j.pos.y * 100.0))
		b.encode_u16(o + 7, int(clampf(j.pos.z, 0, 60) * 100.0))
		b.encode_u8(o + 9, 1 if j.armed else 0)
		o += 10
	return b

## Extra bytes for the owner of a character so it can correct its prediction.
func own_snapshot(slot: int) -> PackedByteArray:
	var p := players[slot]
	var b := PackedByteArray()
	b.resize(53)
	b.encode_u32(0, p.ack)
	b.encode_float(4, p.pos.x)
	b.encode_float(8, p.pos.y)
	b.encode_float(12, p.pos.z)
	b.encode_float(16, p.vel.x)
	b.encode_float(20, p.vel.y)
	b.encode_float(24, p.vel.z)
	b.encode_float(28, p.state_t)
	b.encode_float(32, p.launch_left)
	b.encode_float(36, p.cd_dodge)
	b.encode_u16(40, int(p.speed_mul * 1000.0))
	b.encode_u8(42, (1 if p.can_dodge else 0) | (2 if p.on_floor else 0) | (4 if p.tired else 0))
	b.encode_u8(43, p.item_uses)
	b.encode_u8(44, p.state)
	b.encode_float(45, p.poop_t)
	b.encode_float(49, p.energy)
	return b

## Everything a joining or reconnecting client needs that is not in snapshots.
func full_state() -> Dictionary:
	var list := []
	for id in pickups: list.append([id, pickups[id].type, pickups[id].pos])
	var ps := []
	for p in players: ps.append({"name": p.name, "chr": p.chr, "team": p.team, "bot": p.peer == 0, "kos": p.kos, "deaths": p.deaths})
	return {"tick": tick, "time": time, "phase": phase, "phase_t": phase_t, "round": round_no, "best_of": best_of, "ffa": ffa, "elimination": elimination,
		"arena": arena.index, "scores": scores, "wins": wins, "winner": winner, "pickups": list, "players": ps}
