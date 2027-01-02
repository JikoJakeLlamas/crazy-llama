class_name BotBrain
extends RefCounted
## State-machine bot. Decisions are staggered; between decisions it only follows its plan.

enum Mode { WANDER, SEEK, CHASE, FLEE, ESCAPE }
const St := SimPlayer.St
const K := ItemDef.Kind
const E := ItemDef.Effect
const WAKES := [0.5, 0.3, 0.12]      # seconds until a bot in the water knows what to do: easy, normal, hard

var rng := RandomNumberGenerator.new()
var skill := 1
var mode := Mode.WANDER
var next_think := 0.0
var goal := Vector3.ZERO
var target := -1
var path := PackedVector3Array()
var path_i := 0
var escape := Vector2.ZERO
var last_pos := Vector3.ZERO
var stuck := 0.0
var carry_since := 0.0
var strafe := 1.0
var next_attack := 0.0
var grope := Vector2.ZERO

func _init(slot: int, difficulty: int, seed_: int) -> void:
	skill = clampi(difficulty, 0, 2)
	rng.seed = seed_
	next_think = slot * 0.033

func tick(sim: MatchSim, p: SimPlayer) -> Array:
	if p.state == St.HELD:
		return [Vector2.ZERO, Defs.B_JUMP if rng.randf() < 0.05 * (skill + 1) else 0]
	if p.poop_t > 0.0: return _blind(sim)
	if p.state == St.SWIM:
		if sim.bal.swim_time - p.state_t < WAKES[skill]: return [Vector2.ZERO, 0]
		var off := _from_lake(sim, p)
		return [off.normalized() if off.length() > 0.05 else Vector2(sin(p.yaw), cos(p.yaw)), 0]
	if sim.time >= next_think and sim.path_budget > 0:
		sim.path_budget -= 1
		next_think = sim.time + sim.bal.bot_think_time[skill] * rng.randf_range(0.85, 1.15)
		_think(sim, p)
	if not p.can_act(): return [_steer(sim, p), 0]
	var press := 0
	var mv := _keep_dry(sim, p, escape if mode == Mode.ESCAPE else _steer(sim, p))
	if mode == Mode.ESCAPE and rng.randf() < sim.bal.bot_dodge_chance[skill] * 0.1: press |= Defs.B_DODGE
	press |= _fight(sim, p)
	if press & (Defs.B_PUNCH | Defs.B_KICK | Defs.B_THROW | Defs.B_GRAB) and target >= 0 and mode != Mode.SEEK:
		var to := sim.players[target].pos - p.pos
		if Vector2(to.x, to.z).length() > 0.1:
			mv = Vector2(to.x, to.z).normalized().rotated(rng.randf_range(-1, 1) * sim.bal.bot_aim_error[skill])
			p.yaw = atan2(mv.x, mv.y)
	# Stuck: hop and replan.
	if mv.length() > 0.5:
		if p.pos.distance_to(last_pos) < 0.05: stuck += SimPlayer.DT
		else: stuck = maxf(0.0, stuck - SimPlayer.DT * 2.0)
		if stuck > 0.5:
			press |= Defs.B_JUMP
			stuck = 0.0
			next_think = 0.0
			strafe = -strafe
	last_pos = p.pos
	if _wants_run(sim, p): press |= Defs.B_RUN
	if path_i < path.size() and path[path_i].y - p.pos.y > 0.6 and Vector2(path[path_i].x - p.pos.x, path[path_i].z - p.pos.z).length() < 1.6:
		press |= Defs.B_JUMP
	return [mv, press]

func _from_lake(sim: MatchSim, p: SimPlayer) -> Vector2:
	return Vector2(p.pos.x - sim.arena.lake.x, p.pos.z - sim.arena.lake.y)

## Near the hole in the ice: brakes in time, and goes around it.
func _keep_dry(sim: MatchSim, p: SimPlayer, mv: Vector2) -> Vector2:
	if sim.arena.lake.z == 0.0 or p.pos.y > 1.0: return mv
	var off := _from_lake(sim, p)
	var gap := off.length() - sim.arena.lake.z
	if gap > 6.0 or gap < 0.0: return mv
	var out := off.normalized()
	var toward := maxf(0.0, -Vector2(p.vel.x, p.vel.z).dot(out))
	if toward * toward / (2.0 * sim.bal.ice_accel) + 0.5 > gap: return out
	var into := -mv.dot(out)
	if gap > 1.5 or into <= 0.0: return mv
	var along := mv + out * into
	return along.normalized() if along.length() > 0.2 else out.orthogonal() * strafe

## Runs away with all it has. Towards an enemy it keeps enough energy to lift and throw them.
func _wants_run(sim: MatchSim, p: SimPlayer) -> bool:
	if mode == Mode.FLEE or mode == Mode.ESCAPE: return true
	if skill == 0 or (mode != Mode.CHASE and mode != Mode.SEEK): return false
	var keep := sim.bal.throw_player_energy + 0.05
	return p.pos.distance_to(goal) > 5.0 and p.energy > (keep if p.running else 0.95)

## Poop on the face: no targets, no paths, no hazards. Wanders anywhere and swings at nothing.
func _blind(sim: MatchSim) -> Array:
	mode = Mode.WANDER
	target = -1
	path.clear()
	path_i = 0
	if sim.time >= next_think:
		next_think = sim.time + rng.randf_range(0.5, 1.1)
		grope = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.45, 0.8)
	var r := rng.randf()
	return [grope, Defs.B_PUNCH if r < 0.03 else Defs.B_THROW if r < 0.036 else Defs.B_JUMP if r < 0.042 else 0]

func _think(sim: MatchSim, p: SimPlayer) -> void:
	if _avoid_hazard(sim, p): return
	target = -1
	var best := INF
	for e in sim.players:
		if e.team == p.team or e.state in [St.DEAD, St.SINK, St.SWIM]: continue
		var d := e.pos.distance_to(p.pos) + absf(e.pos.y - p.pos.y) * 2.0 + e.hp * 0.03
		if e.protect > 0.0 or e.invincible_t > 0.0: d += 15.0
		if d < best:
			best = d
			target = e.slot
	var item := 0
	var item_d := INF
	var hurt := p.hp < 40
	if p.item == 0 and p.holding < 0:
		for id in sim.pickups:
			var k: MatchSim.Pickup = sim.pickups[id]
			if sim.arena.swallows(k.pos): continue
			var def := Defs.item(k.type)
			var d2 := k.pos.distance_to(p.pos) + absf(k.pos.y - p.pos.y) * 2.0
			d2 -= def.rarity * 3.0
			if def.effect == E.HEAL: d2 += -14.0 if hurt else 12.0
			if d2 < item_d:
				item_d = d2
				item = id
	if p.item > 0 and carry_since == 0.0: carry_since = sim.time
	elif p.item == 0: carry_since = 0.0
	if item > 0 and (item_d < best - 1.0 or hurt) and item_d < 22.0:
		mode = Mode.SEEK
		_go(sim, p, sim.pickups[item].pos)
	elif hurt and skill > 0 and target >= 0 and best < 5.0 and p.item == 0 and rng.randf() < 0.5:
		mode = Mode.FLEE
		var away: Vector3 = p.pos + (p.pos - sim.players[target].pos).normalized() * 9.0
		_go(sim, p, away.clamp(Vector3(2, 0, 2), Vector3(58, 4, 58)))
	elif target >= 0:
		mode = Mode.CHASE
		_go(sim, p, sim.players[target].pos)
	else:
		mode = Mode.WANDER
		if path_i >= path.size(): _go(sim, p, sim.arena.safe[rng.randi() % sim.arena.safe.size()])

func _avoid_hazard(sim: MatchSim, p: SimPlayer) -> bool:
	if mode == Mode.ESCAPE: mode = Mode.WANDER
	if not sim.arena.is_danger(p.pos): return false
	var s := sim.arena.surface_at(p.pos)
	if s == Arena.Surf.LAVA or s == Arena.Surf.QUICKSAND:
		var n := sim.arena.node_pos(sim.arena.nearest_node(p.pos))
		escape = Vector2(n.x - p.pos.x, n.z - p.pos.z).normalized()
		mode = Mode.ESCAPE
		return true
	for h in sim.arena.hazards:
		var r := h.footprint().grow(0.9)
		if not r.has_point(Vector2(p.pos.x, p.pos.z)): continue
		if h.warning(sim.time) <= 0.05 and skill > 0: continue
		if skill == 0 and rng.randf() < 0.5: continue
		var c := r.get_center()
		var off := Vector2(p.pos.x, p.pos.z) - c
		# Leave through the nearest edge.
		var ex := r.size.x * 0.5 - absf(off.x)
		var ez := r.size.y * 0.5 - absf(off.y)
		escape = Vector2(signf(off.x) if off.x != 0.0 else 1.0, 0) if ex < ez else Vector2(0, signf(off.y) if off.y != 0.0 else 1.0)
		mode = Mode.ESCAPE
		return true
	return false

func _go(sim: MatchSim, p: SimPlayer, to: Vector3) -> void:
	goal = to
	path_i = 0
	var a := sim.arena
	var flat := Vector2(to.x - p.pos.x, to.z - p.pos.z).length()
	if flat < 4.0 and absf(to.y - p.pos.y) < 0.4 and not a.is_danger(p.pos) and not a.is_danger(to) and a.clear_line(p.pos + Vector3.UP * 0.6, to + Vector3.UP * 0.6):
		path = PackedVector3Array([to])
		return
	path = a.nav.get_point_path(a.nearest_node(p.pos), a.nearest_node(to), true)
	if path.size() > 1: path_i = 1

func _steer(sim: MatchSim, p: SimPlayer) -> Vector2:
	while path_i < path.size() and Vector2(path[path_i].x - p.pos.x, path[path_i].z - p.pos.z).length() < 0.45: path_i += 1
	if path_i >= path.size(): return Vector2.ZERO
	var w := path[path_i]
	var d := Vector2(w.x - p.pos.x, w.z - p.pos.z).normalized()
	if mode == Mode.CHASE and target >= 0 and path_i == path.size() - 1:
		var gap := p.pos.distance_to(sim.players[target].pos)
		if gap < 1.1: return d.rotated(PI * 0.5 * strafe) * 0.6
	return d

func _fight(sim: MatchSim, p: SimPlayer) -> int:
	if sim.time < next_attack: return 0
	var def: ItemDef = Defs.item(p.item) if p.item > 0 else null
	if def and def.kind == K.CONSUME:
		if def.effect != E.HEAL or p.hp <= 75 or sim.time - carry_since > 8.0: return Defs.B_THROW
		return 0
	if def and def.kind == K.TEAM_HEAL:
		return Defs.B_THROW if p.hp <= 80 or sim.time - carry_since > 6.0 else 0
	if mode == Mode.SEEK and p.item == 0:
		if p.pos.distance_to(goal) < 1.2:
			next_attack = sim.time + 0.25
			return Defs.B_GRAB
	if target < 0: return 0
	var e := sim.players[target]
	if e.state in [St.DEAD, St.SINK, St.SWIM]: return 0
	var to := e.pos - p.pos
	var d := Vector2(to.x, to.z).length()
	if d > 8.0: return 0
	next_attack = sim.time + rng.randf_range(0.12, 0.3)
	# Dodge or hop away from someone winding up.
	if e.state == St.ATTACK and d < 2.0 and p.cd_dodge <= 0.0 and p.energy >= sim.bal.dodge_energy and rng.randf() < sim.bal.bot_dodge_chance[skill]: return Defs.B_DODGE
	if rng.randf() > sim.bal.bot_attack_chance[skill]: return 0
	var level := absf(to.y) < 1.0
	if p.holding >= 0:
		# Prefer to carry the victim to a ledge, but do not wait forever.
		return Defs.B_THROW if rng.randf() < 0.35 else 0
	if def:
		match def.kind:
			K.MELEE:
				if d < 1.7 and level: return Defs.B_PUNCH
			K.LAUNCHER:
				if d < 7.0 and d > 2.5 and level: return Defs.B_THROW
			K.TRAP:
				if d < 6.0 or sim.time - carry_since > 4.0: return Defs.B_THROW
			_:
				if d < (3.6 if def.heavy else 4.6) and to.y < 1.0: return Defs.B_THROW
		return 0
	if d < 1.5 and level:
		var r := rng.randf()
		if r < 0.18 and p.energy >= sim.bal.throw_player_energy and e.grab_immune <= 0.0 and e.protect <= 0.0: return Defs.B_GRAB
		return Defs.B_KICK if r < 0.45 and p.cd.kick <= 0.0 else Defs.B_PUNCH
	return 0
