class_name Arena
extends RefCounted
## The arenas of Crazy_Llama_Arenas_and_Objects.blend as rules: 60 x 60 one-metre columns with a ground
## height and an optional second-floor slab, plus exact shapes for what does not fit the grid.
## Collision, bots, spawning and the small map all read this. The looks come from res://arenas.
## Blender (x, y, z) is (x + 30, z, 30 - y) here.

const N := 60
const UP := 3.1
const THICK := 0.64
const STEP := 0.5
const NONE := -99.0
const WALL := 9.0       # nobody and nothing passes the outer wall
enum Surf { NORMAL, ICE, CONVEYOR, LAVA, QUICKSAND, TRAMPOLINE }
enum Style { FLOOR, BLOCK, RAMP, PILLAR }

## Ground that is not a whole number of metres: ramps, round platforms, belts.
class Solid:
	var c := Vector2.ZERO
	var up := Vector2(0, -1)   # uphill
	var hl := 0.0              # half length along up, or the radius
	var hw := 0.0              # half width, 0 = round
	var h := 0.0               # height in the middle
	var grad := 0.0
	var top := UP
	var inner := 0.0           # a round platform may have a second height inside this radius
	var h2 := 0.0
	var surf := 0
	var flow := Vector2.ZERO
	func height(x: float, z: float) -> float:
		var r := Vector2(x, z) - c
		if hw == 0.0:
			var l := r.length()
			return NONE if l > hl else h2 if l < inner else h
		var s := r.dot(up)
		if absf(s) > hl or absf(r.x * up.y - r.y * up.x) > hw: return NONE
		return minf(top, h + s * grad)

## Railings and posts: they block at some heights only.
class Box:
	var r: Rect2
	var y0 := 0.0
	var y1 := 0.0

var index := 0
var title := ""
var g := PackedFloat32Array()      # ground height of the cell
var up := PackedFloat32Array()     # slab top or NONE
var surf := PackedByteArray()      # surface at the middle of the cell
var style := PackedByteArray()
var danger := PackedByteArray()    # ground cell is in or near a hazard
var solids := {}                   # cell -> Array[Solid]
var boxes := {}                    # cell -> Array[Box]
var _ground_surf := PackedByteArray()
var hazards: Array[Hazard] = []
var movers: Array[Mover] = []
var nav := AStar3D.new()
var safe: Array[Vector3] = []          # validated cells for spawning characters
var item_spots: Array[Vector3] = []    # about 30 validated pickup locations
var sky := Color.BLACK
const BELT_SPEED := 3.0
const SLIDE_SPEED := 5.0
const TURN := 0.8

## Ground markers SPAWN_ITEM of the Blender file. The eight on the decks are the same everywhere.
const SPOTS := [
	[22,55, 48,45, 53,45, 12,55, 12,40, 7,40, 38,50, 48,40, 33,50, 27,40, 33,45, 43,25, 48,55, 17,55, 38,25, 38,35, 17,40, 33,55, 22,50, 33,40, 22,35, 53,40],
	[17,45, 12,50, 7,25, 27,40, 38,35, 7,35, 53,30, 48,50, 38,25, 7,45, 27,50, 43,55, 53,35, 53,25, 48,45, 38,45, 22,55, 12,55, 43,45, 22,30, 12,25, 48,55],
	[17,40, 12,50, 53,40, 22,50, 53,45, 22,30, 22,35, 7,25, 17,45, 38,55, 53,30, 7,35, 12,45, 17,50, 38,50, 43,45, 27,55, 22,55, 33,30, 7,30, 7,40, 43,55],
	[27,35, 12,35, 12,40, 48,50, 12,50, 33,45, 38,55, 43,30, 53,35, 7,25, 53,25, 17,40, 22,55, 33,30, 12,30, 17,55, 7,40, 38,50, 12,25, 43,45, 48,30, 12,45],
	[43,45, 17,55, 27,55, 12,30, 22,25, 43,55, 17,25, 53,45, 48,50, 27,50, 22,55, 7,30, 12,35, 7,40, 48,55, 33,50, 38,50, 12,25, 38,55, 38,35, 38,40, 33,45]]
const DECK_SPOTS := [6,11, 6,6, 15,11, 15,6, 45,11, 45,6, 54,11, 54,6]

static var _cache := {}

static func get_arena(i: int) -> Arena:
	if not _cache.has(i):
		_cache[i] = Arena.new(i)
	return _cache[i]

func _init(i: int) -> void:
	index = i
	title = Defs.ARENAS[i]
	var n := N * N
	g.resize(n); up.resize(n); surf.resize(n); _ground_surf.resize(n); style.resize(n); danger.resize(n)
	up.fill(NONE)
	_common()
	[_factory, _playground, _lava, _frozen, _jungle][i].call()
	for i2 in n: surf[i2] = _surf_in(i2, i2 % N + 0.5, i2 / N + 0.5)
	_mark_danger()
	_build_nav()
	_pick_item_spots()

# ---------------------------------------------------------------- building helpers

func _each(x: int, z: int, w: int, d: int, f: Callable) -> void:
	for cz in range(maxi(z, 0), mini(z + d, N)):
		for cx in range(maxi(x, 0), mini(x + w, N)):
			f.call(cz * N + cx, cx, cz)

func _block(x: int, z: int, w: int, d: int, h: float, st := Style.BLOCK) -> void:
	_each(x, z, w, d, func(i, _x, _z): g[i] = h; style[i] = st)

func _slab(x: int, z: int, w: int, d: int) -> void:
	_each(x, z, w, d, func(i, _x, _z): up[i] = UP)

func _into(d: Dictionary, r: Rect2, what: RefCounted) -> void:
	var x0 := floori(r.position.x)
	var z0 := floori(r.position.y)
	_each(x0, z0, ceili(r.end.x) - x0, ceili(r.end.y) - z0, func(i, _x, _z):
		if not d.has(i): d[i] = []
		d[i].append(what))

func _solid(x: float, z: float, hl: float, hw: float, h: float, s := 0) -> Solid:
	var o := Solid.new()
	o.c = Vector2(x, z); o.hl = hl; o.hw = hw; o.h = h; o.surf = s
	return o

func _put(o: Solid) -> Solid:
	var e := Vector2.ONE * o.hl
	if o.hw > 0.0: e = o.up.abs() * o.hl + Vector2(absf(o.up.y), absf(o.up.x)) * o.hw
	_into(solids, Rect2(o.c - e, e * 2.0), o)
	return o

func _ramp(x: float, z: float, uphill: Vector2, hl: float, hw: float, mid: float, grad: float, slide := false) -> void:
	var o := _solid(x, z, hl, hw, mid, Surf.CONVEYOR if slide else 0)
	o.up = uphill
	o.grad = grad
	if slide: o.flow = -uphill * SLIDE_SPEED
	_put(o)
	_each(0, 0, N, N, func(i, cx, cz): if o.height(cx + 0.5, cz + 0.5) > NONE: style[i] = Style.RAMP)

func _box(x: float, z: float, hx: float, hz: float, y0: float, y1: float) -> void:
	var b := Box.new()
	b.r = Rect2(x - hx, z - hz, hx * 2.0, hz * 2.0); b.y0 = y0; b.y1 = y1
	_into(boxes, b.r.grow(0.3), b)

func _hazard(kind: int, x: float, z: float, w: float, d: float, period: float, offset: float, dmg: int, knock: float, part := "") -> Hazard:
	var h := Hazard.new()
	h.kind = kind; h.x = x; h.z = z; h.w = w; h.d = d; h.period = period; h.offset = offset
	h.dmg = mini(dmg, 15); h.knock = knock; h.part = part
	hazards.append(h)
	return h

func _mover(x: float, z: float, w: float, d: float, h: float, amp: Vector2, period: float, offset: float, sinks := false) -> void:
	var v := Mover.new()
	v.x = x - w / 2; v.z = z - d / 2; v.w = w; v.d = d; v.h = h; v.amp = amp; v.period = period; v.offset = offset; v.sinks = sinks
	movers.append(v)

# ---------------------------------------------------------------- what all five arenas share

func _common() -> void:
	for k in N:
		for i in [k, (N - 1) * N + k, k * N, k * N + N - 1]:
			g[i] = WALL
			style[i] = Style.BLOCK
	_slab(2, 3, 18, 12)
	_slab(40, 3, 18, 12)
	_slab(20, 4, 20, 5)
	for x in [3, 18, 41, 56]:
		for z in [4, 13]: _block(x, z, 1, 1, UP - THICK, Style.PILLAR)
	for x in [11.0, 49.0]: _ramp(x, 18.85, Vector2(0, -1), 3.85, 2.5, 1.55, 0.4185)     # stairs
	_ramp(3.483, 19.045, Vector2(0.3511, -0.9363), 4.3, 1.6, 1.79, 0.3394)
	_ramp(56.517, 19.045, Vector2(-0.3511, -0.9363), 4.3, 1.6, 1.79, 0.3394)
	# Railings. The front of the decks is open.
	const R1 := UP + 1.06
	_box(11, 3, 9, 0.2, UP, R1); _box(49, 3, 9, 0.2, UP, R1)
	_box(2, 9, 0.2, 6, UP, R1); _box(58, 9, 0.2, 6, UP, R1)
	_box(30, 4, 10, 0.2, UP, R1); _box(30, 9, 10, 0.2, UP, R1)
	for x in [3, 55]:
		for z in [26, 46]: _block(x, z, 2, 2, 1.3)      # rocks

# ---------------------------------------------------------------- the five arenas

func _factory() -> void:
	sky = Color(0.33, 0.24, 0.26)
	for x in [3.0, 57.0]:
		for z in [4.0, 56.0]: _box(x, z, 0.85, 0.85, 0, 7)
	for x in [9.0, 51.0]: _box(x, 3, 4, 0.5, UP, 5.6)
	for x in [25.0, 35.0]:
		for z in [25.5, 34.5]: _box(x, z, 0.35, 0.35, 0, 6)
	for k in 2:
		_hazard(Hazard.Kind.HAMMER, 27.4 + k * 5.2, 30, 1.9, 1.9, 4.0, k * 2.0, 15, 9.0, "crusher").lift = 1.92
		_put(_solid([11, 49][k], 30, 5.3, 3.4, 0.5, Surf.CONVEYOR)).flow = Vector2(0, BELT_SPEED * (1 - 2 * k))
		_put(_solid([21, 39][k], 45, 2, 2, 0.25))
		_hazard(Hazard.Kind.STEAM, [21, 39][k], 45, 2, 2, 5.5, k * 2.5, 5, 2.0)

func _playground() -> void:
	sky = Color(0.72, 0.58, 0.42)
	_ramp(16.521, 18.55, Vector2(-0.3939, -0.9191), 3.85, 1.45, 1.76, 0.3886, true)
	_ramp(43.479, 18.55, Vector2(0.3939, -0.9191), 3.85, 1.45, 1.76, 0.3886, true)
	for x in [5, 17, 43, 55]:
		for z in [4, 11]: _box(x, z, 0.2, 0.2, UP, 7.5)
	var wheel := _solid(30, 31, 3.5, 0, 0.5)
	wheel.inner = 3.0
	wheel.h2 = 0.72
	_put(wheel)
	var turn := Mover.new()
	turn.x = 30; turn.z = 31; turn.radius = 3.5; turn.spin = TURN
	movers.append(turn)
	_hazard(Hazard.Kind.SPIN, 30, 31, 2.3, 2.3, 1.0, 0.0, 5, 6.0, "spin").spin = TURN
	for x in [15, 45]: _put(_solid(x, 35, 3.0, 0, 0.5, Surf.TRAMPOLINE))
	for x in [26.2, 33.8]: _box(x, 19, 0.22, 0.22, 0, 6)
	var log_ := _hazard(Hazard.Kind.PENDULUM, 30, 19, 2.35, 0.83, 3.6, 0.0, 10, 9.0, "swing")
	log_.lift = 5.8
	log_.rope = 4.11

func _lava() -> void:
	sky = Color(0.40, 0.18, 0.28)
	for z in [12, 33]: _each(26, z, 8, 15, func(i, _x, _z): g[i] = -0.4; _ground_surf[i] = Surf.LAVA)
	for x in [3.0, 57.0]:
		for z in [5.0, 34.0, 56.0]: _box(x, z, 1.0, 1.0, 0, 5)
	_mover(30, 17, 5.2, 4.2, 0.44, Vector2(1.35, 0), 7.0, 0.0)
	_mover(30, 45, 5.2, 4.2, 0.44, Vector2(1.35, 0), 7.0, 3.5)
	for k in 2:
		var at := Vector2(18, 22) if k == 0 else Vector2(42, 39)
		_put(_solid(at.x, at.y, 2.6, 2.6, -0.4, Surf.LAVA))
		_mover(at.x, at.y, 5.2, 5.2, 0.2, Vector2.ZERO, 8.0, k * 4.0, true)

func _frozen() -> void:
	sky = Color(0.20, 0.38, 0.56)
	_block(25, 1, 10, 2, WALL)
	for x in [2.8, 56.8]:
		for z in [5.0, 46.0, 57.0]: _box(x, z, 0.55, 0.55, 0, 5)
	for x in [9.9, 49.9]: _box(x, 4, 0.45, 0.45, UP, 5.4)
	for p in [Vector2(18, 34), Vector2(43, 38), Vector2(30, 21)]: _put(_solid(p.x, p.y, 3.2, 3.2, 0.08, Surf.ICE))
	for k in 2:
		var x := 18.0 + 24.0 * k
		_hazard(Hazard.Kind.FALLING, x, 24, 3.07, 0.37, 4.5, k * 2.2, 10, 7.0, "ice").lift = 3.57
		for s in [-2.9, 2.9]: _box(x + s, 24, 0.24, 0.24, 0, 5.6)

func _jungle() -> void:
	sky = Color(0.33, 0.46, 0.31)
	_block(25, 1, 10, 2, WALL)
	for x in [4.0, 56.0]:
		for z in [4.0, 56.0]: _box(x, z, 0.32, 0.32, 0, 3.8)
	for x in [3.0, 57.0]: _box(x, 44, 0.22, 0.22, 0, 2.5)
	var pit := _solid(30, 34, 4.25, 0, 0.25)
	pit.inner = 3.9
	pit.h2 = 0.02
	pit.surf = Surf.QUICKSAND
	_put(pit)
	for x in [26.95, 33.05]: _box(x, 20, 0.25, 4.5, 0, 1.3)
	var ball := _hazard(Hazard.Kind.ROLLER, 30, 16.6, 1.5, 1.5, 6.0, 0.0, 15, 10.0, "boulder")
	ball.x2 = 30.0
	ball.z2 = 26.0
	for x in [44.5, 51.5]:
		for z in [31.5, 38.5]: _box(x, z, 0.24, 0.24, 0, 6)
	_hazard(Hazard.Kind.FALLING, 48, 35, 3.15, 3.25, 5.0, 1.0, 10, 7.0, "logs").lift = 3.95

# ---------------------------------------------------------------- queries

static func cell(x: float, z: float) -> int:
	return clampi(int(z), 0, N - 1) * N + clampi(int(x), 0, N - 1)

func ground(x: float, z: float) -> float:
	var i := cell(x, z)
	if not solids.has(i): return g[i]
	var best := NONE
	for o: Solid in solids[i]: best = maxf(best, o.height(x, z))
	return best if best > NONE else g[i]

func _surf_in(i: int, x: float, z: float) -> int:
	if solids.has(i):
		for o: Solid in solids[i]:
			if o.height(x, z) > NONE: return o.surf
	return _ground_surf[i]

## Is there a railing or post at this point, for a body from y to y + height?
func boxed(x: float, z: float, y: float, height: float, grow := 0.0) -> bool:
	var i := cell(x, z)
	if not boxes.has(i): return false
	for b: Box in boxes[i]:
		if b.y0 < y + height and b.y1 > y and b.r.grow(grow).has_point(Vector2(x, z)): return true
	return false

## Highest surface a character with feet at y can stand on.
func floor_at(x: float, z: float, y: float, t: float) -> float:
	var u := up[cell(x, z)]
	if u > NONE and u <= y + STEP: return u
	var h := ground(x, z)
	for m in movers:
		if m.has(x, z, t):
			h = maxf(h, m.top(t))
	return h

func blocked(x: float, z: float, y: float, height: float) -> bool:
	if x < 0.0 or z < 0.0 or x >= N or z >= N: return true
	if ground(x, z) > y + STEP or boxed(x, z, y + STEP, height - STEP): return true
	var u := up[cell(x, z)]
	return u > NONE and u > y + STEP and u - THICK < y + height

func ceiling(x: float, z: float, y: float) -> float:
	var u := up[cell(x, z)]
	return u - THICK if u > NONE and u > y + STEP else 99.0

func surface_at(p: Vector3) -> int:
	var i := cell(p.x, p.z)
	if not solids.has(i) and _ground_surf[i] == 0: return 0
	return _surf_in(i, p.x, p.z) if p.y < ground(p.x, p.z) + 0.15 else 0

## Where a belt or slide carries someone who stands on it.
func conveyor(p: Vector3) -> Vector2:
	for o: Solid in solids.get(cell(p.x, p.z), []):
		if o.surf == Surf.CONVEYOR and o.height(p.x, p.z) > NONE: return o.flow
	return Vector2.ZERO

## Straight line check used for hits and bot sight.
func clear_line(a: Vector3, b: Vector3) -> bool:
	var steps := ceili(a.distance_to(b) / 0.4)
	for s in range(1, steps):
		var p := a.lerp(b, float(s) / steps)
		if solid(p): return false
	return true

func solid(p: Vector3) -> bool:
	if p.x < 0.0 or p.z < 0.0 or p.x >= N or p.z >= N: return true
	if p.y < ground(p.x, p.z) or boxed(p.x, p.z, p.y, 0.01): return true
	var u := up[cell(p.x, p.z)]
	return u > NONE and p.y < u and p.y > u - THICK

func is_danger(p: Vector3) -> bool:
	return p.y < 1.5 and danger[cell(p.x, p.z)] != 0

# ---------------------------------------------------------------- safety, navigation, spawns

func _mark_danger() -> void:
	for h in hazards:
		var r := h.footprint().grow(1.5)
		_each(floori(r.position.x), floori(r.position.y), ceili(r.size.x) + 1, ceili(r.size.y) + 1, func(i, _x, _z): danger[i] = 1)
	for z in N:
		for x in N:
			var s := surf[z * N + x]
			if s == Surf.LAVA or s == Surf.QUICKSAND:
				_each(x - 1, z - 1, 3, 3, func(i, _x, _z): danger[i] = 1)

func node_pos(id: int) -> Vector3:
	var i := id % (N * N)
	var x := (i % N) + 0.5
	var z := (i / N) + 0.5
	return Vector3(x, up[i] if id >= N * N else ground(x, z), z)

func _walkable(id: int) -> bool:
	var i := id % (N * N)
	if id >= N * N: return up[i] > NONE and not boxed(i % N + 0.5, i / N + 0.5, UP + STEP, 1.1, 0.25)
	if g[i] >= WALL or surf[i] == Surf.LAVA or surf[i] == Surf.QUICKSAND: return false
	var y := ground(i % N + 0.5, i / N + 0.5)
	if boxed(i % N + 0.5, i / N + 0.5, y + STEP, 1.1, 0.25): return false
	if solids.has(i):
		# The slanted side of a ramp can stand in a cell whose middle is free.
		for o in [Vector2(0.4, 0), Vector2(-0.4, 0), Vector2(0, 0.4), Vector2(0, -0.4)]:
			if ground(i % N + 0.5 + o.x, i / N + 0.5 + o.y) > y + STEP: return false
	return up[i] == NONE or up[i] - THICK - y >= 1.6

func _build_nav() -> void:
	nav.reserve_space(N * N * 2)
	for id in N * N * 2:
		if _walkable(id):
			nav.add_point(id, node_pos(id), 6.0 if id < N * N and danger[id] else 1.0)
	for id in nav.get_point_ids():
		var x := id % N
		var z := (id % (N * N)) / N
		var y := node_pos(id).y
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if (dx == 0 and dz == 0) or x + dx < 0 or z + dz < 0 or x + dx >= N or z + dz >= N: continue
				for layer in 2:
					var o := (z + dz) * N + x + dx + layer * N * N
					if not nav.has_point(o): continue
					var dy := node_pos(o).y - y
					if dx != 0 and dz != 0:
						# Diagonals only on flat open ground, never around corners.
						if absf(dy) > 0.01 or not _open(x + dx, z, y) or not _open(x, z + dz, y): continue
					if dy > 1.1 or dy < -3.2: continue
					if _walled(node_pos(id), node_pos(o)): continue
					# A slide only goes down.
					if dy > 0.0 and id < N * N and surf[id] == Surf.CONVEYOR and style[id] == Style.RAMP: continue
					if dy > 0.6 and up[id % (N * N)] > NONE and id < N * N: continue
					# Dropping off a slab: the neighbour below must not be under another slab.
					if dy < -0.6 and layer == 0 and up[o] > NONE and id >= N * N: continue
					nav.connect_points(id, o, false)
	# Keep only what can be reached from, and can return to, the main floor.
	var start := -1
	for id in nav.get_point_ids():
		if id < N * N and not danger[id] and node_pos(id).y == 0.0 and up[id] == NONE:
			start = id
			break
	var fwd := _flood(start, false)
	var back := _flood(start, true)
	for id in nav.get_point_ids():
		if not (fwd.has(id) and back.has(id)):
			nav.remove_point(id)
	for id in nav.get_point_ids():
		var i := id % (N * N)
		if id < N * N and (danger[i] or surf[i] != 0 or g[i] != 0.0 or solids.has(i)): continue
		var ok := true
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var cx := i % N + dx
				var cz := i / N + dz
				if cx < 0 or cz < 0 or cx >= N or cz >= N: ok = false; break
				var o := cz * N + cx + (N * N if id >= N * N else 0)
				if not nav.has_point(o) or absf(node_pos(o).y - node_pos(id).y) > 0.05: ok = false; break
			if not ok: break
		if ok: safe.append(node_pos(id))

## Does a railing or post stand between two neighbouring nodes?
func _walled(a: Vector3, b: Vector3) -> bool:
	if not boxes.has(cell(a.x, a.z)) and not boxes.has(cell(b.x, b.z)): return false
	var y := maxf(a.y, b.y) + STEP
	for k in 5:
		var p := a.lerp(b, k / 4.0)
		if boxed(p.x, p.z, y, 0.3, 0.1): return true
	return false

func _open(x: int, z: int, y: float) -> bool:
	return not blocked(x + 0.5, z + 0.5, y, 1.6) and absf(floor_at(x + 0.5, z + 0.5, y, 0.0) - y) < 0.3

func _flood(start: int, reverse: bool) -> Dictionary:
	var into := {}
	if reverse:
		for id in nav.get_point_ids():
			for o in nav.get_point_connections(id):
				if not into.has(o): into[o] = []
				into[o].append(id)
	var seen := {start: true}
	var stack := [start]
	while not stack.is_empty():
		var id: int = stack.pop_back()
		var next: Array = into.get(id, []) if reverse else Array(nav.get_point_connections(id))
		for o in next:
			if not seen.has(o):
				seen[o] = true
				stack.append(o)
	return seen

func _pick_item_spots() -> void:
	# The marked places first, as long as they are really safe.
	for k in range(0, SPOTS[index].size(), 2): _add_spot(Vector3(SPOTS[index][k], 0, SPOTS[index][k + 1]))
	for k in range(0, DECK_SPOTS.size(), 2): _add_spot(Vector3(DECK_SPOTS[k], UP, DECK_SPOTS[k + 1]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + index
	for tries in 2000:
		if item_spots.size() >= Defs.bal.spawn_points: break
		_add_spot(safe[rng.randi() % safe.size()])

func _add_spot(p: Vector3) -> void:
	for o in item_spots:
		if o.distance_to(p) < 3.5: return
	for o in safe:
		if absf(o.y - p.y) < 0.1 and absf(o.x - p.x) < 0.6 and absf(o.z - p.z) < 0.6:
			item_spots.append(p)
			return

func nearest_node(p: Vector3) -> int:
	return nav.get_closest_point(p)
