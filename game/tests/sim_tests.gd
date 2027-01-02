extends SceneTree
## Headless rule tests. Usage: godot --headless --path game -s res://tests/sim_tests.gd -- <suite> [args]
## Suites: arena, combat, items, rules, soak <arena> <seconds>
const St := SimPlayer.St
const DT := 1.0 / 30.0
var fails := 0
var checks := 0

func ok(c: bool, what: String) -> void:
	checks += 1
	if not c:
		fails += 1
		print("  FAIL: ", what)

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var suite: String = a[0] if a.size() > 0 else "all"
	var t0 := Time.get_ticks_msec()
	if suite in ["arena", "all"]: test_arena(); _hazard_tests()
	if suite in ["combat", "all"]: test_combat(); _energy_tests(); _disarm_tests()
	if suite in ["items", "all"]: test_items()
	if suite in ["rules", "all"]: test_rules()
	if suite == "soak": soak(int(a[1]), float(a[2]))
	if suite == "all": soak(0, 60.0)
	print("%s: %d checks, %d failed, %d ms" % [suite, checks, fails, Time.get_ticks_msec() - t0])
	quit(1 if fails else 0)

func duel(extra := {}, n := 2) -> MatchSim:
	var c := {"arena": Arena.PLAIN, "seed": 5, "ffa": false}
	c.merge(extra, true)
	var r := []
	for i in n: r.append({"name": "P%d" % i, "chr": i, "team": i % 2, "peer": i + 10})
	var s := MatchSim.new(c, r)
	while s.phase == MatchSim.Phase.COUNTDOWN: s.step()
	s.pickups.clear()
	s.pending.clear()
	for i in n: put(s, i, Vector3(24.5 + i, 0, 46.5), 0.0)
	return s

func put(s: MatchSim, i: int, pos: Vector3, yaw := 0.0) -> void:
	var p := s.players[i]
	p.reset_life()
	p.pos = pos
	p.yaw = yaw

func press(s: MatchSim, i: int, b: int, mv := Vector2.ZERO) -> void:
	s.push_input(i, s.players[i].ack + 1, mv, b)
	s.step()

func run(s: MatchSim, secs: float) -> void:
	for i in roundi(secs / DT): s.step()

func has_event(s: MatchSim, e: int) -> bool:
	return s.events.any(func(x): return x[0] == e)

func test_arena() -> void:
	for i in 5:
		var t0 := Time.get_ticks_msec()
		var a := Arena.get_arena(i)
		var ms := Time.get_ticks_msec() - t0
		var ups := a.item_spots.filter(func(p): return p.y > 2.0).size()
		var up_safe := a.safe.filter(func(p): return p.y > 2.0).size()
		var up_cells := 0
		var up_nav := 0
		for c in 3600:
			if a._walkable(c + 3600):
				up_cells += 1
				if a.nav.has_point(c + 3600): up_nav += 1
		print("  %s: nav %d, safe %d (%d up), items %d (%d up), upper cells %d/%d reachable, hazards %d, build %d ms" % [a.title, a.nav.get_point_count(), a.safe.size(), up_safe, a.item_spots.size(), ups, up_nav, up_cells, a.hazards.size(), ms])
		ok(a.g.size() == 3600, "60x60 cells")
		var now := Arena.new(i, true).ways()
		var saved: ArenaNav = load("res://arenas/nav_%d.res" % i)
		ok(now.ids == saved.ids and now.ways == saved.ways and now.safe == saved.safe, a.title + ": saved ways are up to date, else run tools/make_nav.gd")
		ok(a.ways().ways == now.ways and Array(a.safe) == Array(now.safe), a.title + ": and read as they were written")
		ok(a.item_spots.size() >= 28, a.title + ": about 30 item spots")
		ok(ups >= 8, a.title + ": upstairs items")
		ok(up_nav == up_cells, a.title + ": whole second floor reachable")
		ok(a.safe.size() > 500, a.title + ": enough safe spawns")
		for p in a.item_spots:
			ok(not a.is_danger(p) and not a.solid(p + Vector3.UP * 0.5), a.title + ": item spot safe %s" % p)
		for h in a.hazards:
			ok(h.dmg == (5 if h.kind in [Hazard.Kind.STEAM, Hazard.Kind.SPIN] else 25), "big things hurt 25")
			_struck(i, h)
			if h.kind != Hazard.Kind.ROLLER:
				var warned := false
				for k in 400:
					if h.warning(k * DT) > 0.0 and h.warning(k * DT) < 1.0: warned = true
				ok(warned or h.kind in [Hazard.Kind.PENDULUM, Hazard.Kind.SPIN], "hazard is telegraphed")
		_rim(a)
	# Walk up every staircase and ramp with real movement. Foot, top, height.
	var ways := [[[23.5,25.7, 23.5,11.7, 5.6], [55.5,23, 44,20.7, 5.6], [17,38, 12.5,38, 2.8]], [[55.2,38.5, 54.8,24.5, 4.2], [4.8,38.5, 5.2,24.5, 4.2]],
		[[11,23, 11,13, 3.1], [49,23, 49,13, 3.1], [1.9,23.4, 5.2,14.5, 3.1], [58.1,23.4, 54.8,14.5, 3.1]],
		[[22.8,27.4, 17,19.8, 5.4], [31.1,16.9, 23,13.4, 5.4], [32,47.5, 41,49.7, 3.2], [50.8,30.7, 52,39, 3.2]],
		[[22.6,33.2, 17.5,23, 5.35], [5,39, 7.1,22.3, 5.35], [37.4,23.4, 47,16.3, 3.6], [53.8,28.2, 50.4,20.3, 3.6], [37,19.2, 37,6.6, 3.3]]]
	for i in 5:
		var a := Arena.get_arena(i)
		for w: Array in ways[i]:
			for side: float in [-1.2, 0.0, 1.2]:
				var foot := Vector2(w[0], w[1])
				var head := Vector2(w[2], w[3])
				var d := (head - foot).normalized()
				var p := _walker(a, foot + d.orthogonal() * side * (0.5 if i == 2 else 1.0) - d * 0.4)
				var n := roundi(foot.distance_to(head) / Defs.bal.walk_speed * 30.0) + 6
				for k in n: p.step(d, 0, a, k * DT)
				ok(absf(p.pos.y - w[4]) < 0.5, "%s: way up from %s, got to %s" % [a.title, foot, p.pos])
				for k in n: p.step(-d, 0, a, k * DT)
				ok(p.pos.y < 0.5, "%s: and down again, to %s" % [a.title, p.pos])
	# Into every railing, walking and thrown low. Somewhere behind it is the void.
	var rails := [[[30,5, 0,-1, 5.6], [38,8, 1,0, 5.6], [43,20, 0,-1, 5.6]], [[30,9, 0,-1, 4.2], [14,13, -1,-1, 4.2], [47,14, 1,-1, 4.2], [55,23, 1,0, 4.2]],
		[[12,6, 0,-1, 3.1], [4,9, -1,0, 3.1], [56,9, 1,0, 3.1], [28,6, 0,1, 3.1], [28,7, 0,-1, 3.1]],
		[[6,18, -1,0, 5.4], [11,10, -1,-1, 5.4], [45,51, 0,1, 3.2], [51,46, 1,0, 3.2]], [[20,9, 0,-1, 5.35], [50,11, 0,-1, 3.6], [54,12, 1,-1, 3.6]]]
	for i in 5:
		var a := Arena.get_arena(i)
		for w: Array in rails[i]:
			var d := Vector2(w[2], w[3]).normalized()
			var p := _walker(a, Vector2(w[0], w[1]), w[4])
			for k in 60: p.step(d, 0, a, k * DT)
			ok(p.pos.y > w[4] - 0.1, "%s: railing stops someone walking %s from %s" % [a.title, d, w])
			p = _walker(a, Vector2(w[0], w[1]), w[4])
			p.state = SimPlayer.St.LAUNCH; p.launch_left = 6.0; p.vel = Vector3(d.x, 0, d.y) * 14.0
			for k in 12: p.step(Vector2.ZERO, 0, a, k * DT)
			ok(p.pos.y > w[4] - 0.1, "%s: railing holds a low throw %s" % [a.title, d])
	# Under the decks: along the whole way without being stopped or lifted.
	for w: Array in [[0, 30.0,18.0, 30.0,4.0], [0, 24.0,10.0, 38.0,10.0], [1, 24.0,11.5, 36.0,11.5], [4, 47.0,17.5, 55.0,17.5]]:
		var a := Arena.get_arena(w[0])
		var p := _walker(a, Vector2(w[1], w[2]))
		var to := Vector2(w[3], w[4])
		for k in roundi(720.0 / Defs.bal.walk_speed): p.step((to - Vector2(p.pos.x, p.pos.z)).limit_length(1.0), 0, a, k * DT)
		ok(Vector2(p.pos.x, p.pos.z).distance_to(to) < 0.1 + Arena.BELT_SPEED / Defs.bal.walk_speed and p.pos.y < 0.6, "%s: one can walk under the deck, %s" % [a.title, p.pos])
	# Moving floors
	var f := Arena.get_arena(0)
	for w: Array in [[6,30, 1,0], [45,30, 1,0], [30,52, 0,-1], [30,14, 0,-1]]:
		var b := _walker(f, Vector2(w[0], w[1]))
		for k in 30: b.step(Vector2.ZERO, 0, f, k * DT)
		var gone: float = (b.pos.x - w[0]) * w[2] + (b.pos.z - w[1]) * w[3]
		ok(gone > 2.5 and absf(b.pos.y - 0.49) < 0.05, "belt at %s carries people along (%.1f m)" % [w, gone])
	var g := Arena.get_arena(1)
	var b := _walker(g, Vector2(33.5, 30), 1.0)
	for k in 30: b.step(Vector2.ZERO, 0, g, k * DT)
	ok(Vector2(b.pos.x - 30, b.pos.z - 30).length() < 4.0 and b.pos.z < 28.5, "the merry-go-round turns people (%s)" % b.pos)
	b = _walker(g, Vector2(17, 44.5))
	var high := 0.0
	for k in 60:
		b.step(Vector2(0, -1), 0, g, k * DT)
		high = maxf(high, b.pos.y)
	ok(high > 2.0, "trampolines bounce (%.2f)" % high)
	# The boulder rolls down its ramp, over the floor, and is gone.
	var ball: Hazard = Arena.get_arena(4).hazards[0]
	ok(ball.at(0.0).y > 5.0 and absf(ball.at(3.25).y - ball.w) < 0.1 and ball.at(3.59).y < 0.0, "the boulder comes down")
	ok(ball.touches(Vector3(37, 2.0, 11.6), 1.55) and not ball.touches(Vector3(37, 0.0, 6.5), 0.1), "it hits on the ramp, not under it")

## Whoever stands in the way of a hazard is hit by it, in a real match, and within one round of it.
func _hazard_tests() -> void:
	for i in [0, 1, 3, 4]:
		var n := Arena.get_arena(i).hazards.size()
		for k in n:
			var s := duel({"arena": i})
			var h: Hazard = s.arena.hazards[k]
			put(s, 1, Vector3(h.x, 0, h.z + (38.0 if h.z < 20.0 else -12.0)))
			var at := Vector3(h.x, 0, h.z)
			if h.kind == Hazard.Kind.SPIN: at.x += 3.0
			if h.kind == Hazard.Kind.ROLLER: at.z = 12.0
			if h.kind == Hazard.Kind.STEAM: at.x += 1.0
			at.y = s.arena.floor_at(at.x, at.z, 9.0 if h.kind == Hazard.Kind.ROLLER else 0.3, 0.0)
			put(s, 0, at)
			var hit := 0
			for t in roundi((h.period + 1.5) * 30.0):
				# Standing on the merry-go-round one turns with it, so somebody has to walk into the bars.
				press(s, 0, 0, Vector2(0, 1) if h.kind == Hazard.Kind.SPIN else Vector2.ZERO)
				for e in s.events:
					if e[0] == MatchSim.Ev.HIT and e[2] == 0 and e[4] == 52 + h.kind: hit += 1
				s.events.clear()
			ok(hit > 0, "%s: %s %d hits whoever is in the way" % [s.arena.title, Hazard.Kind.keys()[h.kind], k])
	_sand()
	_lake()

## Quicksand: its edge slows and drags, its middle swallows. The client expects the same as the server.
func _sand() -> void:
	var b := Defs.bal
	var s := duel({"arena": 4})
	var a := s.arena
	var mid := Vector3(a.pit.x, 0, a.pit.y)
	ok(a.sand_depth(mid) > 0.99 and a.sand_depth(mid + Vector3(a.pit.z + 0.1, 0, 0)) == 0.0, "the sand is deepest in its middle")
	ok(a.surface_at(mid + Vector3(a.pit.z - 0.3, 0, 0)) == Arena.Surf.QUICKSAND, "and where the picture of it is")
	# standing still: dragged in slowly, then swallowed
	for from in [Vector3(4.9, 0, 0), Vector3(0, 0, -4.1), Vector3(-3.4, 0, 2.7)]:
		s = duel({"arena": 4})
		var p := s.players[0]
		put(s, 0, mid + from)
		var t := 0.0
		while p.state == St.NORMAL and t < 15.0: s.step(); t += DT
		ok(p.state == St.SINK and t > 2.0 and t < 8.0, "whoever stands still at the edge is in the middle after %.1f s" % t)
		ok(p.hp == 100 and has_event(s, MatchSim.Ev.SINK), "without being hurt")
		press(s, 0, Defs.B_JUMP | Defs.B_DODGE, Vector2(1, 0))
		ok(p.state == St.SINK and p.on_floor and p.energy == 1.0, "and nothing helps any more")
		s.events.clear()
		run(s, b.sand_sink_time - 0.3)
		ok(p.state == St.SINK, "it takes a while")
		run(s, 0.4)
		ok(p.state == St.DEAD and p.deaths == 1 and s.players[1].kos == 0 and s.scores[1] == 1 and s.scores[0] == 0, "then the sand closes, a point for the other team")
		run(s, b.respawn_time + 0.2)
		ok(p.state == St.NORMAL and a.sand_depth(p.pos) == 0.0, "back in another place")
	# walking out: from everywhere outside the middle, also with slow hands
	for depth in [0.1, 0.35, 0.55]:
		for load_ in [0, 9]:
			for k in 8:
				s = duel({"arena": 4})
				var dir := Vector3(sin(k * TAU / 8), 0, cos(k * TAU / 8))
				var p := s.players[0]
				p.item = load_
				put(s, 0, mid + Vector3(dir.x * a.pit.z, 0, dir.z * a.pit.w) * (1.0 - depth))
				var t := 0.0
				while a.sand_depth(p.pos) > 0.0 and p.state == St.NORMAL and t < 12.0: press(s, 0, 0, Vector2(dir.x, dir.z)); t += DT
				ok(p.state == St.NORMAL and a.sand_depth(p.pos) == 0.0, "walks out of the sand from depth %.2f with item %d, direction %d, %.1f s" % [depth, load_, k, t])
				if depth == 0.1 and k == 0 and load_ == 0: ok(t > 0.1, "slowly")
	# thrown into the middle: the thrower gets the point
	s = duel({"arena": 4})
	put(s, 0, mid + Vector3(-5.7, 0, 0), PI / 2)
	put(s, 1, mid + Vector3(-4.7, 0, 0))
	press(s, 0, Defs.B_GRAB)
	ok(s.players[0].holding == 1, "grabbed at the sand")
	press(s, 0, Defs.B_THROW)
	put(s, 0, Vector3(28, 0, 30))
	run(s, 1.2)
	ok(s.players[1].state == St.SINK, "a throw reaches the middle")
	run(s, b.sand_sink_time + 0.1)
	ok(s.players[1].state == St.DEAD and s.players[0].kos == 1 and s.scores[0] == 1, "and that is one point, not two")
	# who carries somebody into it goes alone
	s = duel({"arena": 4})
	put(s, 0, mid + Vector3(-5.7, 0, 0), PI / 2)
	put(s, 1, mid + Vector3(-4.7, 0, 0))
	press(s, 0, Defs.B_GRAB)
	s.players[0].pos = mid + Vector3(-1.2, 0, 0)
	run(s, 0.1)
	ok(s.players[0].state == St.SINK and s.players[1].state == St.LAUNCH and s.players[0].holding == -1, "the one on the shoulders jumps off")
	run(s, 1.4)
	ok(s.players[1].state == St.NORMAL, "and is not swallowed")
	ok(not s._hurt(s.players[0], 1, 10, Vector3.RIGHT, 0, 0.3, 1) or s.players[0].state == St.SINK, "blows do not free anybody")
	# protected and invincible characters are dragged, but not swallowed
	s = duel({"arena": 4})
	put(s, 0, mid)
	s.players[0].invincible_t = 2.0
	run(s, 1.5)
	ok(s.players[0].state == St.NORMAL, "the invincible stay on top")
	run(s, 1.0)
	ok(s.players[0].state == St.SINK, "until that is over")
	# the client knows it all
	s = duel({"arena": 4})
	var me := s.players[0]
	put(s, 0, mid + Vector3(3.9, 0, 0.5))
	var pred := Predictor.new(a)
	pred.correct(s.tick, s.own_snapshot(0), me.yaw)
	for i in 90:
		var mv := Vector2(0.3, 0) if i < 30 else Vector2.ZERO
		pred.tick(mv, 0)
		press(s, 0, 0, mv)
	ok(pred.me.pos.distance_to(me.pos) < 0.01, "the client is dragged the same way, %.3f m off" % pred.me.pos.distance_to(me.pos))
	put(s, 0, mid); run(s, 0.1)
	pred = Predictor.new(a)
	pred.correct(s.tick, s.own_snapshot(0), me.yaw)
	for i in 120: pred.tick(Vector2(1, 0), Defs.B_JUMP)
	ok(pred.me.state == St.SINK and pred.me.pos.distance_to(me.pos) < 0.3, "and does not walk while it sinks")
	# bots keep out of it, and get out of it
	var r := []
	for i in 12: r.append({"name": "B%d" % i, "chr": i, "team": i % 2, "peer": 0, "difficulty": 1})
	s = MatchSim.new({"arena": 4, "seed": 5}, r)
	var sunk := 0
	var inside := 0
	var out := 0
	for i in 30 * 100:
		if i % 600 == 300: put(s, 3, mid + Vector3(3.8, 0, 0)); out += 1
		s.events.clear()
		s.step()
		for e in s.events: sunk += int(e[0] == MatchSim.Ev.SINK)
		for p in s.players: inside += int(a.sand_depth(p.pos) > 0.0 and p.on_floor)
	ok(sunk <= 4, "bots do not walk into the sand: %d swallowed in 100 s, %d of them put there" % [sunk, out])
	print("  quicksand: twelve bots, %d swallowed in 100 s, %.0f s in the sand" % [sunk, inside * DT])

## Stands where the hazard strikes, at most one round of it, and sees what that costs.
func _struck(arena: int, h: Hazard) -> void:
	var s := duel({"arena": arena})
	var p := s.players[0]
	for i in ceili(h.period * 30) + 30:
		var c := h.at(s.time)
		if h.touches(Vector3(c.x, s.arena.floor_at(c.x, c.z, 1.0, s.time), c.z), s.time) or h.kind in [Hazard.Kind.SPIN, Hazard.Kind.STEAM]:
			put(s, 0, Vector3(c.x + (2.5 if h.kind == Hazard.Kind.SPIN else 0.0), s.arena.floor_at(c.x + (2.5 if h.kind == Hazard.Kind.SPIN else 0.0), c.z, 1.0, s.time), c.z))
		s.step()
		if p.hp < 100: break
	ok(p.hp == 100 - h.dmg, "arena %d, hazard %d at %.0f, %.0f: %d health left" % [arena, h.kind, h.x, h.z, p.hp])

## The hole in the ice: out again within 1.5 seconds, or frozen. The client expects the same as the server.
func _lake() -> void:
	var b := Defs.bal
	var s := duel({"arena": 3})
	var a := s.arena
	var mid := Vector3(a.lake.x, 0.06, a.lake.y)
	var r := a.lake.z
	ok(a.surface_at(mid) == Arena.Surf.WATER and a.surface_at(mid + Vector3(r + 0.1, 0, 0)) == Arena.Surf.ICE, "water in the ice")
	ok(is_equal_approx(b.swim_time, 1.5), "1.5 seconds")
	for p in a.safe: if Vector2(p.x - mid.x, p.z - mid.z).length() < r + 0.5 and p.y < 1.0: ok(false, "a spawn place in the water")
	# doing nothing
	var p := s.players[0]
	put(s, 0, mid)
	s.step()
	ok(p.state == St.SWIM and p.hp == 90, "swims, and the cold took 10")
	run(s, 1.4)
	ok(p.state == St.SWIM and p.hp == 90, "still swims after 1.4 s, the cold hurts once")
	run(s, 0.2)
	ok(p.state == St.DEAD and p.deaths == 1 and s.scores[1] == 1 and s.scores[0] == 0, "frozen after 1.5 s, a point for the others")
	run(s, b.respawn_time + 0.2)
	ok(p.state == St.NORMAL, "back again")
	# a throw far in every direction, also with something heavy or sticky feet
	for load_ in [0, 9]:
		for k in 8:
			s = duel({"arena": 3})
			p = s.players[0]
			p.item = load_
			p.slow_t = 2.0 if k % 2 else 0.0
			var dir := Vector2.from_angle(k * TAU / 8)
			put(s, 0, mid + Vector3(dir.x, 0, dir.y) * (r - 3.6))
			var t := 0.0
			var wet := 0.0
			while t < 2.5:
				press(s, 0, Defs.B_JUMP | Defs.B_PUNCH if k == 3 else 0, dir); t += DT
				if p.state == St.SWIM: wet += DT
			ok(p.deaths == 0 and wet > 0.9 and wet < 1.4 and Vector2(p.pos.x - mid.x, p.pos.z - mid.z).length() > r, "swims out with item %d, direction %d, %.2f s" % [load_, k, wet])
	# thinking for half a second is too long far from the edge, not near it
	for from in [r - 3.6, r - 1.5]:
		s = duel({"arena": 3})
		put(s, 0, mid + Vector3(from, 0, 0))
		run(s, 0.5)
		for i in 45: press(s, 0, 0, Vector2(1, 0))
		ok((s.players[0].deaths == 1) == (from == r - 3.6), "late from %.1f m" % from)
	s = duel({"arena": 3})
	put(s, 0, mid)
	for i in 50: press(s, 0, 0, Vector2(0, 1))
	ok(s.players[0].deaths == 1, "no way back from the middle")
	# thrown in
	s = duel({"arena": 3})
	put(s, 0, mid + Vector3(-r - 1.9, 0, 0), PI / 2)
	put(s, 1, mid + Vector3(-r - 0.9, 0, 0))
	press(s, 0, Defs.B_GRAB)
	ok(s.players[0].holding == 1, "grabbed beside the hole")
	press(s, 0, Defs.B_THROW)
	s.players[0].pos = Vector3(40, 0, 44)
	var n := 0
	while s.players[1].state != St.SWIM and n < 60: s.step(); n += 1
	ok(s.players[1].state == St.SWIM and s.players[1].hp == 90, "a throw reaches the water, which is soft but cold")
	var at := s.players[1].pos
	ok(not s._hurt(s.players[1], 0, 0, Vector3(9, 0, 0), ItemDef.Effect.STUN, 1.0, 1) or s.players[1].state == St.SWIM, "nobody hits swimmers")
	s.players[0].pos = at + Vector3(0.9, 0, 0); s.players[0].yaw = -PI / 2; s.players[0].cd.grab = 0.0
	press(s, 0, Defs.B_GRAB)
	ok(s.players[0].holding == -1, "or lifts them")
	s.players[0].pos = Vector3(40, 0, 44)
	run(s, 1.6)
	ok(s.players[1].state == St.DEAD and s.players[0].kos == 1 and s.scores[0] == 1, "the thrower gets the point")
	# with 10 health left the cold alone is enough, the water keeps the weapon, and the one who threw them in gets the point
	for pushed in [false, true]:
		s = duel({"arena": 3})
		p = s.players[0]
		put(s, 0, mid)
		p.hp = 10; p.item = 6
		if pushed: p.last_hitter = 1; p.last_hit_t = s.time
		s.step()
		ok(p.state == St.DEAD and s.scores[1] == 1 and s.players[1].kos == int(pushed) and s.pickups.values().all(func(k): return k.pos.distance_to(mid) > 2.0), "the cold knocks out the weak, pushed %s" % pushed)
	# who carries somebody in: both swim
	s = duel({"arena": 3})
	put(s, 0, mid + Vector3(-r - 1.9, 0, 0), PI / 2)
	put(s, 1, mid + Vector3(-r - 0.9, 0, 0))
	press(s, 0, Defs.B_GRAB)
	s.players[0].pos = mid + Vector3(-2, 0, 0)
	run(s, 0.6)
	ok(s.players[0].state == St.SWIM and s.players[1].state == St.SWIM and s.players[0].holding == -1, "both have to swim")
	# invincible: does not freeze before that is over
	s = duel({"arena": 3})
	put(s, 0, mid)
	s.players[0].invincible_t = 2.5
	run(s, 2.2)
	ok(s.players[0].state == St.SWIM and s.players[0].hp == 100, "the invincible do not freeze")
	run(s, 0.5)
	ok(s.players[0].state == St.DEAD, "until that is over")
	# the client: runs in, turns, swims, climbs out
	s = duel({"arena": 3})
	var me := s.players[0]
	put(s, 0, mid + Vector3(-r - 2, 0, 0.4))
	var pred := Predictor.new(a)
	pred.correct(s.tick, s.own_snapshot(0), me.yaw)
	var swam := false
	for i in 110:
		var mv := Vector2(1, 0) if i < 31 else Vector2(-0.3, 1)
		pred.tick(mv, 0)
		press(s, 0, 0, mv)
		swam = swam or pred.me.state == St.SWIM
		if pred.me.pos.distance_to(me.pos) > 0.05 or pred.me.state != me.state: ok(false, "the client swims elsewhere at %d: %.2f m" % [i, pred.me.pos.distance_to(me.pos)]); break
	ok(swam and me.state == St.NORMAL and me.deaths == 0, "in and out, on both sides the same")
	# bots
	var list := []
	for i in 12: list.append({"name": "B%d" % i, "chr": i, "team": i % 2, "peer": 0, "difficulty": i % 3})
	s = MatchSim.new({"arena": 3, "seed": 5}, list)
	var fell := 0
	var froze := 0
	var wet_was := {}
	for i in 30 * 100:
		s.events.clear()
		s.step()
		for q in s.players:
			if q.state == St.SWIM and not wet_was.get(q.slot, false): fell += 1
			wet_was[q.slot] = q.state == St.SWIM
		for e in s.events: froze += int(e[0] == MatchSim.Ev.KO and a.lake.z > Vector2(e[3].x - mid.x, e[3].z - mid.z).length())
	ok(froze <= 8, "bots mostly keep dry: %d fell in, %d froze in 100 s" % [fell, froze])
	print("  hole in the ice: twelve bots, %d fell in, %d froze in 100 s" % [fell, froze])

## Somebody thrown or walking against the edge of the arena, at any angle and height, never gets past it or stuck in it.
func _rim(a: Arena) -> void:
	if a.rim.is_empty(): return
	var out := 0
	var held := 0
	for k in 48:
		for y: float in [0.0, 4.5]:
			var d := Vector2.from_angle(k * TAU / 48)
			var edge := 0.0
			while edge < 40.0 and not a.beyond(30 + d.x * edge, 30 + d.y * edge, 0.0): edge += 0.25
			var p := SimPlayer.new()
			p.pos = Vector3(30 + d.x * (edge - 2.0), y, 30 + d.y * (edge - 2.0))
			if a.blocked(p.pos.x, p.pos.z, y, 1.6): continue
			if k % 2: p.state = SimPlayer.St.LAUNCH; p.launch_left = 9.0; p.vel = Vector3(d.x, 0.2, d.y) * 15.0
			for n in 25:
				p.step(d.rotated(0.5), 0, a, n * DT)
				if a.beyond(p.pos.x, p.pos.z, p.pos.y): out += 1
			var at := p.pos
			p.state = SimPlayer.St.NORMAL
			var free := 0.0
			for way in 8:
				p.pos = at
				p.vel = Vector3.ZERO
				for n in 20: p.step(Vector2.from_angle(way * TAU / 8), 0, a, n * DT)
				free = maxf(free, at.distance_to(p.pos))
			if free < 1.0: held += 1
	ok(out == 0, a.title + ": nobody gets past the rim (%d)" % out)
	ok(held == 0, a.title + ": nobody sticks to the rim (%d)" % held)

func _walker(a: Arena, at: Vector2, y := 0.0) -> SimPlayer:
	var p := SimPlayer.new()
	p.pos = Vector3(at.x, a.floor_at(at.x, at.y, y, 0.0), at.y)
	p.on_floor = true
	return p

func test_combat() -> void:
	var b := Defs.bal
	var s := duel()
	press(s, 0, Defs.B_PUNCH)
	ok(s.players[1].hp == 100, "punch has a wind-up")
	s.players[0].yaw = PI / 2
	run(s, 0.3)
	ok(s.players[1].hp == 90, "punch 10, hp %d" % s.players[1].hp)
	s = duel()
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_KICK)
	run(s, 0.6)
	ok(s.players[1].hp == 85, "kick 15, hp %d" % s.players[1].hp)
	ok(b.kick_cooldown > b.punch_cooldown and b.kick_knockback > b.punch_knockback, "kick slower and stronger")
	# spam: no more punches than the cooldown allows
	s = duel()
	s.players[0].yaw = PI / 2
	var swings := 0
	for i in 60:
		s.events.clear()
		put(s, 1, Vector3(40, 0, 46.5))
		press(s, 0, Defs.B_PUNCH)
		if has_event(s, MatchSim.Ev.SWING): swings += 1
	ok(swings <= 6, "punch spam limited: %d in 2 s" % swings)
	# every look of the punch and the kick comes up, never twice in a row, and all hit the same
	for kind in [1, 2]:
		var seen := {}
		var last := -1
		var twice := 0
		var odd := 0
		s = duel()
		for i in 150:
			put(s, 0, Vector3(24.5, 0, 46.5), PI / 2); put(s, 1, Vector3(25.5, 0, 46.5))
			s.players[0].state = SimPlayer.St.NORMAL; s.players[1].state = SimPlayer.St.NORMAL
			s.players[1].hp = 100; s.players[1].combo = 0; s.players[1].protect = 0.0; s.players[1].vel = Vector3.ZERO
			s.players[0].cd[["punch", "kick"][kind - 1]] = 0.0
			s.events.clear()
			press(s, 0, kind)
			for e in s.events:
				if e[0] == MatchSim.Ev.SWING:
					if e[4] == last: twice += 1
					last = e[4]
					seen[last] = true
			run(s, 0.3)
			if s.players[1].hp != [90, 85][kind - 1]: odd += 1
		ok(seen.size() == Defs.MOVES[kind] and seen.keys().min() == 0 and seen.keys().max() == Defs.MOVES[kind] - 1, "all looks of attack %d appear: %s" % [kind, seen.keys()])
		ok(twice == 0, "attack %d repeated a look %d times" % [kind, twice])
		ok(odd == 0, "attack %d: %d of 150 hits did different damage" % [kind, odd])
	# grab, carry and throw
	s = duel()
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_GRAB)
	ok(s.players[0].holding == 1 and s.players[1].hp == 100, "grab deals no damage")
	press(s, 0, Defs.B_PUNCH); press(s, 0, Defs.B_KICK); press(s, 0, Defs.B_GRAB)
	run(s, 0.3)
	ok(s.players[1].hp == 100 and s.players[0].holding == 1, "no attacks while carrying")
	var from := s.players[1].pos
	press(s, 0, Defs.B_THROW)
	var far := 0.0
	for i in 60:
		s.step()
		far = maxf(far, Vector2(s.players[1].pos.x - from.x, s.players[1].pos.z - from.z).length())
	ok(far > 1.5 and far <= b.player_throw_distance + 0.3, "opponent throw distance %.2f" % far)
	ok(s.players[1].hp <= 85 and s.players[1].hp >= 80, "opponent throw 15-20, hp %d" % s.players[1].hp)
	put(s, 0, s.players[1].pos - Vector3(1, 0, 0), PI / 2)
	press(s, 0, Defs.B_GRAB)
	ok(s.players[0].holding == -1, "cannot regrab at once")
	s = duel()
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_GRAB)
	run(s, b.hold_player_max - 0.2)
	ok(s.players[0].holding == 1, "a carried player who does nothing stays %.1f s" % b.hold_player_max)
	run(s, 0.3)
	ok(s.players[0].holding == -1, "held players get free")
	# Wriggling like mad and blows from friends do not end it before 3 seconds.
	s = duel({}, 4)
	put(s, 3, Vector3(50, 0, 50)); put(s, 2, Vector3(52, 0, 50))
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_GRAB)
	var carried := 0.0
	while s.players[0].holding == 1 and carried < 9.0:
		press(s, 1, Defs.B_PUNCH)
		if int(carried / DT) == 30: s._hurt(s.players[0], 3, 5, Vector3.RIGHT, ItemDef.Effect.NONE, 0.16, 1)
		carried += DT
	ok(carried > 2.95 and carried < 3.15, "carried for %.2f s in spite of wriggling and a punch" % carried)
	s = duel({}, 4)
	put(s, 3, Vector3(50, 0, 50)); put(s, 2, Vector3(52, 0, 50))
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_GRAB)
	s._hurt(s.players[0], 3, 5, Vector3.RIGHT, ItemDef.Effect.STUN, 1.0, 1)
	ok(s.players[0].holding == -1 and s.players[1].state != St.HELD, "a stunned carrier lets go")
	# Whoever was grabbed is safe from every other grab for 3 seconds, counted from when they are back on their feet.
	for thrown in [true, false]:
		s = duel({}, 4)
		put(s, 3, Vector3(50, 0, 50)); put(s, 2, Vector3(52, 0, 50))
		s.players[0].yaw = PI / 2
		press(s, 0, Defs.B_GRAB)
		ok(s.players[0].holding == 1, "grabbed")
		if thrown: run(s, 0.3); press(s, 0, Defs.B_THROW)
		else: run(s, b.hold_player_max + 0.1)
		put(s, 0, Vector3(50, 0, 48))
		var wait := 0.0
		while not s.players[1].can_act() and wait < 6.0: s.step(); wait += DT
		var free := 0.0
		while free < 6.0:
			put(s, 2, s.players[1].pos - Vector3(1, 0, 0), PI / 2)
			s.players[2].cd.grab = 0.0
			press(s, 2, Defs.B_GRAB)
			if s.players[2].holding == 1: break
			free += DT
		ok(free > 2.85 and free < 3.15, "%s: safe from a second enemy for %.2f s" % ["thrown" if thrown else "let go", free])
	# throw from the second floor
	s = duel()
	put(s, 0, Vector3(33.0, 3, 35.5), 0.0)
	put(s, 1, Vector3(33.0, 3, 36.5), 0.0)
	press(s, 0, Defs.B_GRAB)
	from = s.players[1].pos
	press(s, 0, Defs.B_THROW)
	run(s, 2.0)
	ok(s.players[1].pos.y < 0.5, "thrown off the ledge")
	ok(Vector2(s.players[1].pos.x - from.x, s.players[1].pos.z - from.z).length() <= b.player_throw_distance + 0.3, "vertical throw not longer")
	ok(s.players[1].hp < 85 and s.players[1].hp >= 80, "drop adds damage up to 20, hp %d" % s.players[1].hp)
	# teammates are safe, stun lock breaks
	s = duel({}, 4)
	put(s, 2, Vector3(25.5, 0, 46.5)); put(s, 1, Vector3(50, 0, 50)); put(s, 3, Vector3(52, 0, 50))
	s.players[0].yaw = PI / 2
	press(s, 0, Defs.B_PUNCH)
	run(s, 0.4)
	ok(s.players[2].hp == 100, "no friendly fire")
	s = duel()
	var locked := 0.0
	var longest := 0.0
	for i in 300:
		s.players[1].hp = 100
		var v := s.players[1]
		put(s, 0, v.pos - Vector3(1.0, 0, 0), PI / 2) if v.pos.x > 2 else put(s, 1, Vector3(30, 0, 46.5))
		press(s, 0, Defs.B_PUNCH)
		locked = 0.0 if s.players[1].can_act() else locked + DT
		longest = maxf(longest, locked)
	ok(longest < 1.6, "no stun lock, longest %.2f s" % longest)
	# forged input
	s = duel()
	var x := s.players[0].pos
	for i in 30: press(s, 0, 0, Vector2(9999, 0))
	ok(s.players[0].pos.distance_to(x) < 6.6, "speed hack clamped")
	s.push_input(0, 99999, Vector2(NAN, INF), 0)
	s.step()
	ok(is_finite(s.players[0].pos.x), "bad numbers ignored")

func throw_test(s: MatchSim, type: int) -> void:
	s.players[0].item = type
	s.players[0].item_uses = Defs.item(type).uses

## An enemy's hit knocks weapons out of the hands, never potions, never through a shield, never by a hazard or a friend.
func _disarm_tests() -> void:
	const Ev := MatchSim.Ev
	for t in range(1, 26):
		var s := duel()
		var v := s.players[1]
		v.item = t; v.item_uses = 2
		s.events.clear()
		s._hurt(v, 0, 10, Vector3(3, 0, 0), ItemDef.Effect.NONE, 0.16, 1)
		var weapon := Defs.item(t).is_weapon()
		ok(weapon == not t in [21, 22, 23, 24, 25], "%s is a weapon or not" % Defs.item(t).title)
		ok((v.item == 0) == weapon and has_event(s, Ev.DISARM) == weapon and s.pickups.size() == int(weapon), "a hit takes the %s: %s" % [Defs.item(t).title, weapon])
		if not weapon: continue
		var k: MatchSim.Pickup = s.pickups.values()[0]
		ok(k.type == t and k.uses == 2 and k.pos.distance_to(v.pos) < 1.9 and not s.arena.solid(k.pos + Vector3.UP * 0.5), "it lies close by, at %s" % k.pos)
	var s := duel()
	var v := s.players[1]
	for how in ["hazard", "shield", "protected"]:
		v.item = 6
		v.hp = 100; v.shield_hp = 40 if how == "shield" else 0; v.protect = 1.0 if how == "protected" else 0.0
		s._hurt(v, -1 if how == "hazard" else 0, 10, Vector3(3, 0, 0), ItemDef.Effect.NONE, 0.0, 1)
		ok(v.item == 6, "%s: the rock stays" % how)
	# nobody can take it while it flies, then everybody can
	v.reset_life()
	v.item = 1; v.item_uses = 3
	s._hurt(v, 0, 10, Vector3(3, 0, 0), ItemDef.Effect.NONE, 0.0, 1)
	var p := s.players[0]
	put(s, 1, Vector3(5, 0, 5))
	put(s, 0, s.pickups.values()[0].pos)
	press(s, 0, Defs.B_GRAB)
	ok(p.item == 0, "still flying")
	run(s, 0.7)
	press(s, 0, Defs.B_GRAB)
	ok(p.item == 1 and p.item_uses == 3, "the attacker picks it up, with %d uses left" % p.item_uses)
	# anywhere in any arena it ends on a floor where it can be reached
	for i in 5:
		var m := duel({"arena": i})
		var bad := 0
		for q in m.arena.safe:
			for d in 6:
				var at := m._loose_spot(q, Vector3.BACK.rotated(Vector3.UP, d * TAU / 6))
				if at.distance_to(q) > 2.0 or m.arena.solid(at + Vector3.UP * 0.5) or (m.arena.is_danger(at) and not m.arena.is_danger(q)): bad += 1
		ok(bad == 0, "arena %d: %d lost weapons" % [i, bad])

## Running empties the energy in 1 second, 10 seconds fill it, a jump takes 20%, throwing a player 60%.
func _energy_tests() -> void:
	var b := Defs.bal
	var s := duel()
	put(s, 1, Vector3(5, 0, 5))
	var p := s.players[0]
	# Back and forth on a free piece of floor, on both sides of the network.
	var pred := Predictor.new(s.arena)
	pred.me.slot = 0
	pred.correct(s.tick, s.own_snapshot(0), p.yaw)
	var secs := 0.0
	var fastest := 0.0
	var worst := 0.0
	while not p.tired and secs < 9.0:
		var mv := Vector2(-1 if fmod(secs, 1.0) < 0.5 else 1, 0)
		pred.tick(mv, Defs.B_RUN)
		p.invincible_t = 1.0      # the hammers are not part of this
		press(s, 0, Defs.B_RUN, mv)
		secs += DT
		fastest = maxf(fastest, absf(p.vel.x))
		worst = maxf(worst, maxf(pred.me.pos.distance_to(p.pos), absf(pred.me.energy - p.energy)))
	ok(absf(secs - 1.0) < 0.07, "running empties the energy in %.2f s" % secs)
	ok(absf(fastest - b.walk_speed * b.run_speed_mul) < 0.05, "running is %.1f m/s" % fastest)
	ok(is_equal_approx(b.walk_speed, 4.8), "walking is a fifth slower than the 6 m/s of before")
	ok(worst < 0.02, "the client predicts running, off by %.3f" % worst)
	fastest = 0.0
	for i in 12:
		press(s, 0, Defs.B_RUN, Vector2(1, 0))
		if i > 6: fastest = maxf(fastest, absf(p.vel.x))
	ok(fastest < b.walk_speed + 0.05 and fastest > 0.0, "whoever is out of energy walks, %.1f m/s" % fastest)
	p.energy = 0.0
	secs = 0.0
	while p.energy < 1.0 and secs < 15.0: press(s, 0, 0, Vector2(sin(secs * 9.0), 0)); secs += DT
	ok(absf(secs - 10.0) < 0.1, "walking around, the energy is full again in %.2f s" % secs)
	# standing with the button held costs nothing, heavy things cannot be carried at a run
	for i in 30: press(s, 0, Defs.B_RUN)
	ok(p.energy == 1.0, "standing still costs nothing")
	p.item = 10; p.item_uses = 1
	for i in 10: press(s, 0, Defs.B_RUN, Vector2(0, 1))
	ok(p.energy == 1.0 and not p.running, "no running with something heavy")
	# RUN starts at once, without the hop of a dodge
	s = duel()
	p = s.players[0]
	p.invincible_t = 9.0
	press(s, 0, Defs.B_RUN, Vector2(0, 1))
	ok(p.state == St.NORMAL and p.running and p.on_floor and absf(p.vel.z) > b.walk_speed, "running starts at once, %.1f m/s" % absf(p.vel.z))
	# jumping
	for e in [1.0, 0.2, 0.15]:
		s = duel()
		p = s.players[0]
		pred = Predictor.new(s.arena)
		pred.me.slot = 0
		p.energy = e
		pred.correct(s.tick, s.own_snapshot(0), p.yaw)
		pred.tick(Vector2.ZERO, Defs.B_JUMP)
		press(s, 0, Defs.B_JUMP)
		ok(p.on_floor == (e < 0.2), "a jump with %d%% energy" % roundi(e * 100))
		ok(absf(p.energy - (e - 0.2 if e >= 0.2 else e)) < 0.01, "leaves %d%%" % roundi(p.energy * 100))
		ok(pred.me.on_floor == p.on_floor and absf(pred.me.energy - p.energy) < 0.01, "and the client knows")
	# dodging
	for e in [1.0, 0.3, 0.25]:
		s = duel()
		p = s.players[0]
		pred = Predictor.new(s.arena)
		pred.me.slot = 0
		p.energy = e
		pred.correct(s.tick, s.own_snapshot(0), p.yaw)
		pred.tick(Vector2.ZERO, Defs.B_DODGE)
		press(s, 0, Defs.B_DODGE)
		ok((p.state == St.DODGE) == (e > 0.29), "a dodge with %d%% energy" % roundi(e * 100))
		ok(absf(p.energy - (e - 0.3 if e > 0.29 else e)) < 0.01, "a dodge leaves %d%%" % roundi(p.energy * 100))
		ok(pred.me.state == p.state and absf(pred.me.energy - p.energy) < 0.01, "and the client knows of the dodge")
	# lifting and throwing
	s = duel()
	p = s.players[0]
	p.yaw = PI / 2
	press(s, 0, Defs.B_GRAB)
	ok(s.players[1].state == St.HELD and p.energy == 1.0, "lifting alone costs nothing")
	press(s, 1, Defs.B_RUN)
	var left := s.players[1].hold_t
	press(s, 1, Defs.B_RUN)
	ok(absf(left - s.players[1].hold_t - DT) < 0.001, "holding the run button is not wriggling")
	press(s, 0, Defs.B_THROW)
	ok(absf(p.energy - 0.4) < 0.01, "a throw takes 60%%, %.0f%% left" % (p.energy * 100))
	for e in [0.55, 0.62]:
		s = duel()
		p = s.players[0]
		p.yaw = PI / 2
		p.energy = e
		s.events.clear()
		press(s, 0, Defs.B_GRAB)
		ok((p.holding == 1) == (e > 0.6) and has_event(s, MatchSim.Ev.TIRED) == (e < 0.6), "lifting someone with %d%%" % int(e * 100))
	p.energy = 0.2
	p.reset_life()
	ok(p.energy == 1.0, "a new life starts with full energy")
	# bots use it too
	var r := []
	for i in 10: r.append({"name": "B%d" % i, "chr": i, "team": i % 2, "peer": 0, "difficulty": 2})
	s = MatchSim.new({"arena": 1, "seed": 3}, r)
	var ran := 0
	var threw := 0
	for i in 30 * 60:
		s.events.clear()
		s.step()
		for q in s.players: ran += int(q.running)
		threw += s.events.filter(func(x): return x[0] == MatchSim.Ev.THROW and x[2] == 0).size()
	ok(ran > 300 and threw > 0, "ten bots ran %.0f s and threw %d players in a minute" % [ran * DT, threw])
	print("  bots: %.0f s of running, %d players thrown" % [ran * DT, threw])

## Poop on the face: walks and runs exactly as before, but gets no aiming help, and the client predicts the same steps.
func _blind_tests() -> void:
	var secs := Defs.item(16).effect_time
	for held in [false, true]:
		var h := duel()
		if held: h.players[1].state = St.HELD
		h._hurt(h.players[1], 0, 0, Vector3.ZERO, ItemDef.Effect.POOP, secs, 116)
		ok(h.players[1].poop_t > 3.0, "poop sticks to the face, held %s" % held)
	var ends := []
	for blind in [false, true]:
		var s := duel()
		put(s, 0, Vector3(30, 0, 45), 0.0)
		put(s, 1, Vector3(5, 0, 5), 0.0)
		var p := s.players[0]
		if blind: p.poop_t = secs
		var pred := Predictor.new(s.arena)
		pred.me.slot = 0
		pred.correct(s.tick, s.own_snapshot(0), p.yaw)
		var off := 0.0
		var worst := 0.0
		for i in 32:     # short enough to stay clear of the hammers
			var mv := Vector2(-1, 0)
			pred.tick(mv, 0)
			press(s, 0, 0, mv)
			off = maxf(off, absf(p.pos.z - 45.0))
			worst = maxf(worst, pred.me.pos.distance_to(p.pos))
		ends.append([30.0 - p.pos.x, off])
		ok(worst < 0.02, "steps are predicted, blind %s, off by %.3f m" % [blind, worst])
	ok(ends[0] == ends[1] and ends[1][0] > 5.0, "the blind walk like everybody else: %s and %s" % ends)
	# really thrown at somebody: a short flinch, then the feet obey while the eyes are still covered
	var s2 := duel()
	put(s2, 0, Vector3(30, 0, 45), 0.0)
	put(s2, 1, Vector3(30, 0, 47.5), 0.0)
	s2.players[0].item = 16; s2.players[0].item_uses = 1
	press(s2, 0, Defs.B_THROW)
	for i in 40:
		if s2.players[1].poop_t > 0.0: break
		s2.step()
	ok(s2.players[1].poop_t > 3.0, "the thrown poop lands on the face")
	run(s2, 0.3)
	var from := s2.players[1].pos
	for i in 30: press(s2, 1, 0, Vector2(-1, 0))
	var s3 := duel()
	put(s3, 1, Vector3(30, 0, 45), 0.0)
	s3.players[1].peer = 0; s3.players[1].poop_t = 3.5
	var way := 0.0
	for i in 90:
		var at := s3.players[1].pos
		s3.step()
		way += at.distance_to(s3.players[1].pos)
	ok(way > 4.0, "a bot with poop on the face keeps walking about, %.1f m in 3 s" % way)
	ok(from.x - s2.players[1].pos.x > 4.5 and s2.players[1].poop_t > 1.5, "and still walks, %.1f m in a second" % (from.x - s2.players[1].pos.x))
	put(s2, 0, Vector3(30, 0, 45), 0.0)
	put(s2, 1, Vector3(30.7, 0, 45.7), 0.0)
	s2.players[0].poop_t = secs
	s2._assist(s2.players[0], 2.2, 0.35)
	ok(s2.players[0].yaw == 0.0, "no aiming help for the blind")
	s2.players[0].poop_t = 0.0
	s2._assist(s2.players[0], 2.2, 0.35)
	ok(s2.players[0].yaw != 0.0, "aiming help is back")
	s2.players[0].poop_t = secs
	run(s2, secs + 0.1)
	ok(s2.players[0].poop_t == 0.0, "it wears off")

func test_items() -> void:
	var b := Defs.bal
	ok(Defs.ITEM_COUNT == 25, "25 items")
	var expected := {1: 20, 2: 25, 3: 25, 4: 25, 5: 15, 6: 25, 7: 25, 8: 25, 9: 25, 10: 25, 11: 5, 12: 5, 13: 0, 14: 0, 15: 10, 16: 0, 17: 5, 18: 20, 19: 5, 20: 15}
	for t in expected: ok(Defs.item(t).damage == expected[t], "%s damage" % Defs.item(t).title)
	for t in range(1, 26):
		var def := Defs.item(t)
		if def.kind == ItemDef.Kind.CONSUME: continue
		for upstairs in 2:
			var s := duel()
			put(s, 1, Vector3(5, 0, 55))
			if upstairs: put(s, 0, Vector3(35.0, 3, 36.4), 0.0)
			else: put(s, 0, Vector3(5.0, 0, 41.0), 0.0)
			throw_test(s, t)
			var p0 := s.players[0].pos
			press(s, 0, Defs.B_THROW)
			ok(s.projs.size() == 1, "%s leaves the hand" % def.title)
			var far := 0.0
			for i in 240:
				for j in s.projs: far = maxf(far, Vector2(j.pos.x - p0.x, j.pos.z - p0.z).length())
				s.step()
			var limit := b.rocket_range if t == 2 else b.max_throw_distance
			ok(far <= limit + 0.05 and far > 0.8, "%s range %.2f (upstairs %d)" % [def.title, far, upstairs])
			ok(s.projs.is_empty() or s.projs[0].armed, "%s ends" % def.title)
	# each one against an enemy three metres ahead
	for t in expected:
		var def := Defs.item(t)
		var s := duel()
		put(s, 0, Vector3(5.0, 0, 41.0), 0.0)
		put(s, 1, Vector3(5.0, 0, 42.2 if def.kind == ItemDef.Kind.MELEE else 43.4 if def.kind == ItemDef.Kind.TRAP else 44.0), PI)
		throw_test(s, t)
		s.events.clear()
		press(s, 0, Defs.B_PUNCH if def.kind == ItemDef.Kind.MELEE else Defs.B_THROW)
		var affected := false
		var high := 0.0
		for i in 100:
			if t == 3 and s.projs.size() > 0: put(s, 1, s.projs[0].pos * Vector3(1, 0, 1) + Vector3(0, 0, 0.8))
			s.step()
			high = maxf(high, s.players[1].pos.y)
			var v := s.players[1]
			if v.state != St.NORMAL or v.slow_t > 0 or v.poop_t > 0 or v.dizzy_t > 0: affected = true
		var lost := 100 - s.players[1].hp
		ok(lost <= def.damage and (def.damage == 0 or lost >= def.damage / 2), "%s hurts %d of %d" % [def.title, lost, def.damage])
		if t in [4, 6, 7, 8, 9, 10]: ok(lost == 25, "%s: exactly 25, not %d" % [def.title, lost])
		ok(affected, "%s has an effect" % def.title)
		if t in [2, 3, 15]: ok(high > 0.8 and high < 3.0, "%s sends them flying %.1f m" % [def.title, high])
	_blind_tests()
	# consumables
	var s := duel()
	s.players[0].hp = 90
	throw_test(s, 21)
	press(s, 0, Defs.B_THROW)
	ok(s.players[0].hp == 100, "healing never exceeds the maximum")
	throw_test(s, 23)
	press(s, 0, Defs.B_THROW)
	s._hurt(s.players[0], 1, 25, Vector3.ZERO, 0, 0.0, 1)
	ok(s.players[0].hp == 100 and s.players[0].shield_hp == 15, "shield soaks")
	throw_test(s, 25)
	press(s, 0, Defs.B_THROW)
	s._hurt(s.players[0], 1, 50, Vector3.ZERO, 0, 0.0, 1)
	ok(s.players[0].hp == 100, "invincible")
	throw_test(s, 22)
	press(s, 0, Defs.B_THROW)
	run(s, 0.1)
	ok(s.players[0].speed_mul > 1.3, "speed boost")
	# team heal
	s = duel({}, 4)
	for p in s.players: p.hp = 50
	put(s, 0, Vector3(5, 0, 41)); put(s, 2, Vector3(6, 0, 42)); put(s, 1, Vector3(4, 0, 42)); put(s, 3, Vector3(30, 0, 55))
	for p in s.players: p.hp = 50
	throw_test(s, 24)
	press(s, 0, Defs.B_THROW)
	run(s, 1.5)
	ok(s.players[0].hp == 65 and s.players[2].hp == 65 and s.players[1].hp == 50, "team heal helps only the team: %d %d %d" % [s.players[0].hp, s.players[2].hp, s.players[1].hp])
	# glove allows kick, hammer does not
	s = duel()
	put(s, 0, Vector3(5, 0, 41)); put(s, 1, Vector3(5, 0, 42))
	throw_test(s, 1)
	press(s, 0, Defs.B_KICK)
	ok(s.players[0].state == St.NORMAL, "hammer blocks kick")
	throw_test(s, 18)
	press(s, 0, Defs.B_KICK)
	ok(s.players[0].state == St.ATTACK, "gloves allow kick")
	# rarity weights
	var n := [0, 0, 0]
	for i in 20000: n[Defs.item(s.roll_item()).rarity] += 1
	ok(absf(n[0] / 200.0 - 60) < 2 and absf(n[1] / 200.0 - 30) < 2 and absf(n[2] / 200.0 - 10) < 1.5, "60/30/10: %s" % [n])
	# projectile limit
	s = duel()
	for i in 60: s._shoot(s.players[0], Defs.item(6), Vector3(1, 5, 0), 3.0)
	ok(s.projs.size() <= b.max_projectiles, "projectile limit")

func test_rules() -> void:
	var b := Defs.bal
	var s := duel()
	ok(is_equal_approx(b.round_time, 180.0), "180 s rounds")
	# exact respawn
	s._hurt(s.players[1], 0, 200, Vector3.ZERO, 0, 0.0, 1)
	ok(s.players[1].state == St.DEAD and s.scores[0] == 1, "one point per knockout")
	var n := 0
	while s.players[1].state == St.DEAD and n < 500: s.step(); n += 1
	ok(n == 90, "respawn after exactly 3 s (%d ticks)" % n)
	ok(s.players[1].hp == 100 and s.players[1].protect > 1.9, "full health and protection")
	s._hurt(s.players[1], 0, 50, Vector3.ZERO, 0, 0.0, 1)
	ok(s.players[1].hp == 100, "protected")
	press(s, 1, Defs.B_PUNCH)
	ok(s.players[1].protect <= 0.0, "attacking ends protection")
	# environment
	s = duel()
	s._hurt(s.players[1], -1, 200, Vector3.ZERO, 0, 0.0, 50)
	ok(s.scores[0] == 1 and s.scores[1] == 0 and s.players[0].kos == 0, "whoever falls to a hazard gives the other team a point")
	s = duel()
	s._hurt(s.players[1], 0, 5, Vector3.ZERO, 0, 0.0, 1)
	s._hurt(s.players[1], -1, 200, Vector3.ZERO, 0, 0.0, 50)
	ok(s.scores[0] == 1 and s.players[0].kos == 1, "one point, not two, if an enemy helped")
	s = duel()
	s._hurt(s.players[1], 1, 200, Vector3.ZERO, 0, 0.0, 102)
	ok(s.scores[0] == 0 and s.scores[1] == 0, "one's own bomb is not a hazard")
	var royal: Array = range(4).map(func(k): return {"name": "R%d" % k, "chr": k, "team": 0, "peer": k + 1})
	s = MatchSim.new({"arena": 0, "ffa": true, "seed": 1}, royal)
	run(s, b.countdown + 0.1)
	for p in s.players: p.protect = 0.0
	s._hurt(s.players[2], -1, 200, Vector3.ZERO, 0, 0.0, 50)
	ok(Array(s.scores.slice(0, 5)) == [1, 1, 0, 1, 0], "in a Royal Rumble everybody else gets it: %s" % s.scores.slice(0, 5))
	# full matches with ties and overtime
	s = duel()
	run(s, 180.2)
	ok(s.phase == MatchSim.Phase.OVERTIME, "tie goes to overtime")
	ok(is_equal_approx(b.overtime, 60.0) and s.pickup_cap() <= b.pickups_at_20_players, "overtime keeps the cap")
	run(s, 60.2)
	ok(s.phase == MatchSim.Phase.MATCH_END and s.winner == -1, "still tied is a draw")
	s = duel({"best_of": 3})
	for r in 2:
		s._hurt(s.players[1], 0, 200, Vector3.ZERO, 0, 0.0, 1)
		run(s, 181.0)
		if r == 0:
			ok(s.phase == MatchSim.Phase.ROUND_END and s.wins[0] == 1, "best of three goes on")
			run(s, 9.5)
			ok(s.phase == MatchSim.Phase.PLAY and s.scores[0] == 0, "round state resets")
	ok(s.finished and s.winner == 0 and s.wins[0] == 2, "first to two")
	s = duel({"ffa": true, "elimination": true}, 5)
	for i in range(1, 5): s._hurt(s.players[i], 0, 200, Vector3.ZERO, 0, 0.0, 1); s.step()
	ok(s.finished and s.winner == 0, "last one standing wins")
	# team sizes
	for k in range(1, 11):
		var m := duel({}, k * 2)
		ok(m.players.size() == k * 2, "%dv%d" % [k, k])
	# spawns
	s = duel({"arena": 2}, 20)
	for i in 300:
		var p := s.players[i % 20]
		var c := s._spawn_position(p)
		ok(not s.arena.is_danger(c) and not s.arena.solid(c + Vector3.UP), "safe spawn")
	# reconnect data and size
	var full := var_to_bytes(s.full_state()).size()
	var size := s.shared_snapshot().size() + s.own_snapshot(0).size()
	print("  20 players: snapshot %d bytes, full state %d bytes" % [size, full])
	ok(size < 1200, "snapshot fits one packet")

func soak(arena: int, secs: float) -> void:
	var r := []
	for i in 20: r.append({"name": "B%d" % i, "chr": i, "team": i % 2, "difficulty": i % 3})
	var s := MatchSim.new({"arena": arena, "seed": 11, "best_of": 1, "ffa": arena % 2 == 1}, r)
	var a := s.arena
	var count := {}
	var used := {}
	var worst := 0
	var total := 0
	var ticks := roundi(secs / DT)
	var big := 0
	var top_pick := 0
	var up_time := 0
	var idle := PackedFloat32Array()
	idle.resize(20)
	var max_idle := 0.0
	var last := []
	for p in s.players: last.append(p.pos)
	var ev_bytes := 0
	for i in ticks:
		var t0 := Time.get_ticks_usec()
		s.step()
		var us := Time.get_ticks_usec() - t0
		worst = maxi(worst, us)
		total += us
		for e in s.events:
			count[e[0]] = count.get(e[0], 0) + 1
			if e[0] == MatchSim.Ev.HIT: used[e[4]] = used.get(e[4], 0) + 1
			if e[0] == MatchSim.Ev.HIT and e[4] >= 50 and e[4] < 100: ok(e[3] <= 15, "hazard cap")
		if not s.events.is_empty(): ev_bytes += var_to_bytes(s.events).size()
		s.events.clear()
		big = maxi(big, s.shared_snapshot().size() + 45)
		top_pick = maxi(top_pick, s.pickups.size())
		for p in s.players:
			if p.state == St.DEAD: last[p.slot] = p.pos; idle[p.slot] = 0.0; continue
			if p.pos.y > 2.5: up_time += 1
			if not (is_finite(p.pos.x) and p.pos.x >= 0 and p.pos.x <= 60 and p.pos.z >= 0 and p.pos.z <= 60 and p.pos.y > -1.0 and p.pos.y < 14.0): ok(false, "out of bounds %s" % p.pos)
			if p.state != St.HELD and a.ground(p.pos.x, p.pos.z) > p.pos.y + 0.6: ok(false, "inside a block at %s" % p.pos)
			ok(p.hp <= 100 and p.hp >= 0, "hp range")
			if s.in_play():
				if p.pos.distance_to(last[p.slot]) < 1.5: idle[p.slot] += DT
				else: last[p.slot] = p.pos; idle[p.slot] = 0.0
				if idle[p.slot] > max_idle: max_idle = idle[p.slot]
		if s.finished: break
	var names := {}
	for e in count: names[MatchSim.Ev.keys()[e]] = count[e]
	print("  %s: avg %.2f ms, worst %.2f ms, snapshot max %d B, events %.1f KB/s, pickups max %d, upstairs %.0f%%, longest camp %.1f s" % [a.title, total / 1000.0 / ticks, worst / 1000.0, big, ev_bytes / 1024.0 / secs, top_pick, 100.0 * up_time / ticks / 20, max_idle])
	print("  events ", names)
	print("  hits by source ", used)
	ok(count.get(MatchSim.Ev.KO, 0) > 3, "bots knock each other out")
	ok(up_time > 0, "bots use the second floor")
	ok(max_idle < 20.0, "nobody stuck")
	ok(big < 1200, "snapshot fits one packet")
