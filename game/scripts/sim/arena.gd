class_name Arena
extends RefCounted
## The arenas of Crazy_Llama_Arenas_V2.blend and Crazy_Llama_Lava_Island_Animated.blend as rules.
## The map is 60 x 60 one-metre cells. What stands on it has its exact shape: solids reach down to the
## ground, decks hang above it and can be walked under. The edge of the arena is a polygon.
## Collision, bots, spawning and the small map all read this. The looks come from res://arenas.
## Blender (x, y, z) is (x + 30, z, 30 - y) here.

const N := 60
const UP := 3.1
const THICK := 0.64
const STEP := 0.5
const NONE := -99.0
const WALL := 9.0       # nobody and nothing passes the outer wall
enum Surf { NORMAL, ICE, CONVEYOR, LAVA, QUICKSAND, TRAMPOLINE, WATER }
enum Style { FLOOR, BLOCK, RAMP, PILLAR }

## Anything one can stand on that is not simply a cell: ramps, stairs, platforms, belts, decks.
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
	var poly := PackedVector2Array()       # any other outline
	var thick := 0.0           # of a deck
	func height(x: float, z: float) -> float:
		if not poly.is_empty(): return h if Geometry2D.is_point_in_polygon(Vector2(x, z), poly) else NONE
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
	var a := Vector2.ZERO      # a railing that runs at an angle goes from a to b
	var b := Vector2.ZERO
	func covers(p: Vector2, grow: float) -> bool:
		if a == b: return r.grow(grow).has_point(p)
		return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < 0.15 + grow
	var y0 := 0.0
	var y1 := 0.0

var index := 0
var title := ""
var g := PackedFloat32Array()      # ground height of the cell
var up := PackedFloat32Array()     # height of the deck above the middle of the cell, or NONE
var surf := PackedByteArray()      # surface at the middle of the cell
var style := PackedByteArray()
var danger := PackedByteArray()    # cell is in or near a hazard: up to this many tenths of a metre, 0 = safe
var solids := {}                   # cell -> Array[Solid]
var decks := {}                    # cell -> Array[Solid]
var boxes := {}                    # cell -> Array[Box]
var _ground_surf := PackedByteArray()
var _plain := PackedByteArray()        # 1: nothing in this cell but its ground
var roomy := PackedFloat32Array()      # highest ground in this cell and the eight around it if all are plain, else a wall
var hazards: Array[Hazard] = []
var movers: Array[Mover] = []
var nav := AStar3D.new()
var safe: Array[Vector3] = []          # validated cells for spawning characters
var item_spots: Array[Vector3] = []    # about 30 validated pickup locations
var sky := Color.BLACK
var pit := Vector4.ZERO               # the quicksand: middle x and z, half the width and half the depth
var lake := Vector3.ZERO              # the hole in the ice: middle x and z, radius
var rim := PackedVector2Array()        # nobody and nothing passes this line. Empty: the outer cells are walls.
var rim_high := PackedVector2Array()   # the same for whoever is up on a deck that reaches further out
var _core := PackedVector2Array()      # as far as the middle of a character gets
var _core_high := PackedVector2Array()
var _outside := PackedByteArray()      # 0 inside, 1 outside, 2 the rim runs through this cell
const HIGH := 2.0
const PLAIN := 5           # a square without hazards, for the tests only
const BELT_SPEED := 3.0
const TURN := 0.6
const REACH := 0.47                    # how close to the rim the middle of a character gets

## Ground markers SPAWN_ITEM of the lava arena and its eight places on the decks. The others have none.
const SPOTS := [17,40, 12,50, 53,40, 22,50, 53,45, 22,30, 22,35, 7,25, 17,45, 38,55, 53,30, 7,35, 12,45, 17,50, 38,50, 43,45, 27,55, 22,55, 33,30, 7,30, 7,40, 43,55]
const DECK_SPOTS := [6,11, 6,6, 15,11, 15,6, 45,11, 45,6, 54,11, 54,6]

static var _cache := {}

static func get_arena(i: int) -> Arena:
	if not _cache.has(i):
		_cache[i] = Arena.new(i)
	return _cache[i]

## `anew` works out the ways through the arena instead of reading them, for tools/make_nav.gd and the tests.
func _init(i: int, anew := false) -> void:
	index = i
	title = Defs.ARENAS[i] if i < PLAIN else "Plain"
	var n := N * N
	g.resize(n); up.resize(n); surf.resize(n); _ground_surf.resize(n); style.resize(n); danger.resize(n); _outside.resize(n)
	_plain.resize(n); roomy.resize(n)
	up.fill(NONE)
	[_factory, _playground, _lava, _frozen, _jungle, _square][i].call()
	for i2 in n: surf[i2] = _surf_in(i2, i2 % N + 0.5, i2 / N + 0.5)
	for i2: int in decks:
		for o: Solid in decks[i2]: up[i2] = maxf(up[i2], o.height(i2 % N + 0.5, i2 / N + 0.5))
	_mark_plain()
	_mark_danger()
	if anew or i >= PLAIN: _build_nav()
	else: _read_nav(load("res://arenas/nav_%d.res" % i))
	_pick_item_spots()

# ---------------------------------------------------------------- building helpers

func _each(x: int, z: int, w: int, d: int, f: Callable) -> void:
	for cz in range(maxi(z, 0), mini(z + d, N)):
		for cx in range(maxi(x, 0), mini(x + w, N)):
			f.call(cz * N + cx, cx, cz)

func _block(x: int, z: int, w: int, d: int, h: float, st := Style.BLOCK) -> void:
	_each(x, z, w, d, func(i, _x, _z): g[i] = h; style[i] = st)

func _slab(x: int, z: int, w: int, d: int) -> void:
	_deck(_solid(x + w / 2.0, z + d / 2.0, d / 2.0, w / 2.0, UP), THICK)

static func _points(a: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for k in range(0, a.size(), 2): p.append(Vector2(a[k], a[k + 1]))
	return p

static func _oval(x: float, z: float, rx: float, rz: float, n := 32) -> PackedVector2Array:
	var p := PackedVector2Array()
	for k in n: p.append(Vector2(x + cos(k * TAU / n) * rx, z + sin(k * TAU / n) * rz))
	return p

## The outline of the whole arena, and how far from it the rim stands.
func _edge(outline: PackedVector2Array, inset: float, higher: Array[PackedVector2Array] = []) -> void:
	rim = Geometry2D.offset_polygon(outline, -inset)[0]
	_core = Geometry2D.offset_polygon(rim, -REACH)[0]
	rim_high = rim
	for p in higher: rim_high = Geometry2D.merge_polygons(rim_high, p)[0]
	_core_high = Geometry2D.offset_polygon(rim_high, -REACH)[0]
	for i in N * N:
		var inside := 0
		for k in 25: inside += int(Geometry2D.is_point_in_polygon(Vector2(i % N + (k % 5) * 0.25, i / N + (k / 5) * 0.25), rim))
		_outside[i] = 0 if inside == 25 else 1 if inside == 0 else 2
		if not Geometry2D.is_point_in_polygon(Vector2(i % N + 0.5, i / N + 0.5), rim): style[i] = Style.BLOCK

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

func _area(o: Solid) -> Rect2:
	if not o.poly.is_empty():
		var r := Rect2(o.poly[0], Vector2.ZERO)
		for p in o.poly: r = r.expand(p)
		return r
	var e := Vector2.ONE * o.hl
	if o.hw > 0.0: e = o.up.abs() * o.hl + Vector2(absf(o.up.y), absf(o.up.x)) * o.hw
	return Rect2(o.c - e, e * 2.0)

func _put(o: Solid) -> Solid:
	_into(solids, _area(o), o)
	return o

func _deck(o: Solid, thick: float) -> void:
	o.thick = thick
	_into(decks, _area(o), o)

func _shape(points: PackedVector2Array, h: float, s := 0) -> Solid:
	var o := _solid(0, 0, 0, 0, h, s)
	o.poly = points
	return o

## From the foot to the top of a ramp. With a thickness it is a board one can walk under, without it is solid, like stairs.
func _climb(foot: Vector2, head: Vector2, hw: float, h: float, thick := 0.0, grad := 0.0) -> void:
	var l := foot.distance_to(head)
	var o := _solid((foot.x + head.x) / 2, (foot.y + head.y) / 2, l / 2, hw, h / 2)
	o.up = (head - foot) / l
	o.grad = grad if grad > 0.0 else h / l
	o.h = o.grad * l / 2
	o.top = h
	if thick > 0.0: _deck(o, thick)
	else: _put(o)
	_each(0, 0, N, N, func(i, cx, cz): if o.height(cx + 0.5, cz + 0.5) > NONE: style[i] = Style.RAMP)

func _ramp(x: float, z: float, uphill: Vector2, hl: float, hw: float, mid: float, grad: float) -> void:
	var o := _solid(x, z, hl, hw, mid)
	o.up = uphill
	o.grad = grad
	_put(o)
	_each(0, 0, N, N, func(i, cx, cz): if o.height(cx + 0.5, cz + 0.5) > NONE: style[i] = Style.RAMP)

func _box(x: float, z: float, hx: float, hz: float, y0: float, y1: float) -> void:
	var b := Box.new()
	b.r = Rect2(x - hx, z - hz, hx * 2.0, hz * 2.0); b.y0 = y0; b.y1 = y1
	_into(boxes, b.r.grow(0.3), b)

## Railings from point to point.
func _rail(points: PackedVector2Array, y0: float) -> void:
	for k in points.size() - 1:
		var b := Box.new()
		b.a = points[k]; b.b = points[k + 1]; b.y0 = y0; b.y1 = y0 + 1.08
		_into(boxes, Rect2(b.a, Vector2.ZERO).expand(b.b).grow(0.5), b)

func _hazard(kind: int, x: float, z: float, w: float, d: float, period: float, offset: float, dmg: int, knock: float, part := "") -> Hazard:
	var h := Hazard.new()
	h.kind = kind; h.x = x; h.z = z; h.w = w; h.d = d; h.period = period; h.offset = offset
	h.dmg = dmg; h.knock = knock; h.part = part
	hazards.append(h)
	return h

func _mover(x: float, z: float, w: float, d: float, h: float, amp: Vector2, period: float, offset: float, sinks := false) -> void:
	var v := Mover.new()
	v.x = x - w / 2; v.z = z - d / 2; v.w = w; v.d = d; v.h = h; v.amp = amp; v.period = period; v.offset = offset; v.sinks = sinks
	movers.append(v)

# ---------------------------------------------------------------- the lava arena: square, with two floors

func _square() -> void:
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
	sky = Color(0.16, 0.20, 0.25)
	_edge(_points([1,40, 19,40, 19,58, 41,58, 41,40, 59,40, 59,18, 41,18, 41,2, 19,2, 19,18, 1,18]), 0.25)
	for b: Array in [[11, 30, Vector2(1, 0), 9.0], [49, 30, Vector2(1, 0), 9.0], [30, 49, Vector2(0, -1), 8.0], [30, 10, Vector2(0, -1), 7.5]]:
		var belt := _solid(b[0], b[1], b[3], 2.6, 0.49, Surf.CONVEYOR)
		belt.up = b[2]
		belt.flow = b[2] * BELT_SPEED
		_put(belt)
	for k in 2:
		var x := 25.0 + k * 10.0
		_put(_solid(x, 30, 3.5, 3.25, 0.25))
		var press := _hazard(Hazard.Kind.HAMMER, x, 30, 2.5, 2.8, 5.0, k * 2.5, Defs.bal.hazard_big, 9.0, "crusher")
		press.lift = 4.15
		for z in [26.5, 33.5]: _box(x, z, 0.5, 0.5, 0, 7)
	var vents := [8,23, 53,37, 37,10, 23,50]
	for k in 4:
		_put(_solid(vents[k * 2], vents[k * 2 + 1], 1.85, 1.85, 0.45))
		_hazard(Hazard.Kind.STEAM, vents[k * 2], vents[k * 2 + 1], 1.85, 1.85, 5.5, k * 1.4, 5, 2.0)
	_deck(_shape(_points([35,13, 35,23, 45.3,23, 45.3,18, 40,18, 40,3, 21,3, 21,13]), 5.6), 0.65)
	_rail(_points([21,3, 40,3, 40,18, 45.3,18]), 5.6)
	_climb(Vector2(23.5, 25.7), Vector2(23.5, 12.7), 2.5, 5.6, 0.35)
	_climb(Vector2(55.5, 23), Vector2(45.5, 21), 2.5, 5.6, 0.35)
	_deck(_shape(_points([3,40, 13,40, 13,35, 3,35]), 2.8), 0.65)
	_climb(Vector2(17, 38), Vector2(12.9, 38), 2.1, 2.8, 0.35)

## The balcony of the carnival: the outer side first, which has the railing, then the inner one.
const BALCONY := [56.46,25.43, 55.68,22.89, 54.56,20.45, 53.12,18.13, 51.38,15.96, 49.37,13.98, 47.1,12.2, 44.61,10.66, 41.93,9.36, 39.09,8.34, 36.13,7.6, 33.1,7.15, 30.02,7.0, 26.95,7.15, 23.91,7.59, 20.95,8.33, 18.11,9.35, 15.43,10.64, 12.93,12.18, 10.66,13.95, 8.64,15.93, 6.9,18.09, 5.46,20.41, 4.33,22.86, 3.55,25.39,
	10.41,26.8, 10.99,25.03, 11.82,23.33, 12.89,21.72, 14.18,20.21, 15.68,18.83, 17.36,17.6, 19.21,16.53, 21.2,15.63, 23.3,14.93, 25.49,14.41, 27.74,14.1, 30.02,14.0, 32.29,14.11, 34.54,14.42, 36.73,14.93, 38.83,15.65, 40.82,16.54, 42.67,17.62, 44.35,18.85, 45.84,20.23, 47.13,21.74, 48.19,23.35, 49.02,25.06, 49.6,26.82]

func _playground() -> void:
	sky = Color(0.45, 0.68, 0.80)
	_edge(_oval(30, 30, 29, 25, 64), 0.45)
	var outline := _points(BALCONY)
	_deck(_shape(outline, 4.2), 0.65)
	_rail(outline.slice(0, 25), 4.2)
	for p in _points([52.83,23.67, 49.01,17.49, 42.98,12.76, 35.45,10.04, 27.28,9.63, 19.43,11.59, 12.81,15.69, 8.18,21.46]): _box(p.x, p.y, 0.55, 0.55, 0, 3.8)
	_climb(Vector2(56, 40), Vector2(55, 25), 2.5, 4.2, 0.35)
	_climb(Vector2(4, 40), Vector2(5, 25), 2.5, 4.2, 0.35)
	var wheel := _solid(30, 30, 5.4, 0, 0.5)
	wheel.inner = 4.9
	wheel.h2 = 0.78
	_put(wheel)
	_put(_solid(30, 30, 1.1, 0, 1.78))
	var turn := Mover.new()
	turn.x = 30; turn.z = 30; turn.radius = 4.9; turn.spin = TURN
	movers.append(turn)
	_hazard(Hazard.Kind.SPIN, 30, 30, 4.3, 4.3, 1.0, 0.0, 5, 6.0, "spin").spin = TURN
	for p in [Vector2(17, 40), Vector2(42, 42)]: _put(_solid(p.x, p.y, 3.05, 0, 0.5, Surf.TRAMPOLINE))
	for z in [23, 31]: _box(45, z, 0.3, 0.3, 0, 6)
	_swing(45, 27, 0.6, 6.0, 4.0, 0.65, 3.2, "swing")

## A log on two ropes. Its bar runs along z, so it swings along x.
func _swing(x: float, z: float, thick: float, high: float, rope: float, angle: float, period: float, part: String) -> void:
	var h := _hazard(Hazard.Kind.PENDULUM, x, z, thick, 3.0, period, 0.0, Defs.bal.hazard_big, 9.0, part)
	h.lift = high
	h.rope = rope
	h.swing = angle

func _lava() -> void:
	_square()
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
	_edge(_points([1,44, 10,55, 30,58, 50,53, 59,39, 57,13, 43,4, 21,1, 3,12, 1,30]), 0.6)
	lake = Vector3(30.5, 31.5, 6.8)
	_put(_solid(lake.x, lake.y, lake.z, 0, 0.06, Surf.WATER))        # before the ice, so that it counts first
	_put(_shape(_points([6,48, 15,53, 30,42, 42,34, 56,22, 56,15, 47,11, 35,21, 20,29, 6,40]), 0.06, Surf.ICE))
	_put(_shape(_points([14,24, 22,18, 27,7, 17,4, 4,12, 4,25]), 5.4))
	_put(_shape(_points([39,55, 50,52, 57,39, 50,37, 41,43]), 3.2))
	_rail(_points([4,25, 4,12, 17,4]), 5.4)
	_rail(_points([39,55, 50,52, 57,39]), 3.2)
	_climb(Vector2(23.01, 27.68), Vector2(18.03, 21.04), 3.0, 5.4, 0.35)
	_climb(Vector2(31.13, 16.91), Vector2(23.76, 13.75), 2.5, 5.4, 0.0, 0.709)
	_climb(Vector2(32, 47.5), Vector2(40, 49.5), 2.5, 3.2, 0.35)
	_climb(Vector2(50.8, 30.62), Vector2(51.8, 37.61), 2.5, 3.2)
	for k in 2:
		var x := 18.0 + 25.0 * k
		var z := 39.0 - 21.0 * k
		for s in [-3.5, 3.5]: _box(x + s, z, 0.62, 0.62, 0, 5.4)
		_box(x, z, 3.5, 0.53, 4.72, 5.9)
		for j in 4: _hazard(Hazard.Kind.FALLING, x - 2.4 + j * 1.6, z, 0.5, 0.45, 5.0, k * 2.5 + j * 0.25, Defs.bal.hazard_big, 7.0, "spike").lift = 3.3
	for p in _points([5,37, 56,26, 38,4, 15,4, 51,54]): _put(_solid(p.x, p.y, 1.4, 0, 3.0))
	_put(_solid(1, 22, 4.0, 0, 7.2))       # a glacier that reaches in

func _jungle() -> void:
	pit = Vector4(17, 42, 5.45, 4.65)
	sky = Color(0.10, 0.52, 0.52)
	var lookout := _oval(51, 15, 6.8, 6.4, 24)
	_edge(_points([2,43, 10,54, 26,57, 38,53, 46,56, 56,46, 53,34, 59,24, 54,12, 40,6, 26,8, 16,2, 6,11, 2,25]), 0.5,
		[_oval(51, 15, 6.5, 6.1, 24), _points([34.3,12, 39.7,12, 39.7,5, 34.3,5])])
	_put(_shape(_points([14,26, 22,22, 25,10, 16,5, 7,12, 5,23]), 5.35))
	_rail(_points([7,12, 16,5, 25,10]), 5.35)
	_climb(Vector2(22.62, 33.24), Vector2(17.95, 23.9), 3.6, 5.35, 0.0, 0.532)
	_climb(Vector2(5, 39.1), Vector2(7, 23.1), 2.25, 5.35, 0.35)
	_box(13, 7, 4.0, 2.7, 5.35, 14)
	_deck(_shape(lookout, 3.6), 0.65)
	_put(_solid(51, 15, 2.2, 0, 2.95))
	_rail(_points([48,10, 52,9, 56,12]), 3.6)
	_climb(Vector2(37.44, 23.42), Vector2(45.44, 17.42), 2.4, 3.6, 0.35)
	_climb(Vector2(53.76, 28.17), Vector2(50.76, 21.17), 2.2, 3.6, 0.35)
	_put(_shape(_oval(pit.x, pit.y, pit.z, pit.w), 0.02, Surf.QUICKSAND))
	_climb(Vector2(37, 19), Vector2(37, 5), 2.75, 3.8, 0.35)
	var ball := _hazard(Hazard.Kind.ROLLER, 37, 5, 1.55, 1.55, 6.0, 0.0, Defs.bal.hazard_big, 10.0, "boulder")
	ball.x2 = 37.0
	ball.z2 = 20.5
	ball.lift = 3.8
	ball.foot = 19.0
	for z in [35.4, 42.6]: _box(46, z, 0.4, 0.4, 0, 6)
	_swing(46, 39, 0.67, 5.8, 4.3, 0.78, 3.9, "log")
	for p in _points([28,51, 41,53, 9.5,34, 56.2,24.6, 31,9]): _box(p.x, p.y, 0.62, 0.62, 0, 2.6)
	for p in _points([11.3,50.33, 48.7,50.33, 36.68,4.65, 2.97,18.72]): _put(_solid(p.x, p.y, 1.2, 0, 2.5))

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

## Is this point beyond the rim, for somebody at height y?
func beyond(x: float, z: float, y: float) -> bool:
	if rim.is_empty(): return false
	if y > HIGH: return not Geometry2D.is_point_in_polygon(Vector2(x, z), rim_high)
	var o := _outside[cell(x, z)]
	return o == 1 or (o == 2 and not Geometry2D.is_point_in_polygon(Vector2(x, z), rim))

## How far a body has to be moved to be inside the rim. It slides along, whatever the angle.
func push_in(p: Vector3) -> Vector2:
	if rim.is_empty(): return Vector2.ZERO
	var line := rim_high if p.y > HIGH else rim
	var at := Vector2(p.x, p.z)
	if Geometry2D.is_point_in_polygon(at, _core_high if p.y > HIGH else _core): return Vector2.ZERO
	var from := at
	for again in 3:
		var best := INF
		var near := Vector2.ZERO
		var side := Vector2.ZERO
		for k in line.size():
			var a := line[k]
			var b := line[(k + 1) % line.size()]
			var q := Geometry2D.get_closest_point_to_segment(at, a, b)
			if q.distance_squared_to(at) < best:
				best = q.distance_squared_to(at)
				near = q
				side = (b - a).normalized().orthogonal()
		if not Geometry2D.is_point_in_polygon(near + side * 0.01, line): side = -side
		if Geometry2D.is_point_in_polygon(at, line):
			if best >= REACH * REACH - 0.0001: break
			if best > 0.0001: side = (at - near).normalized()
		at = near + side * REACH
	return at - from

## Is there a railing or post at this point, for a body from y to y + height?
func boxed(x: float, z: float, y: float, height: float, grow := 0.0) -> bool:
	var i := cell(x, z)
	if not boxes.has(i): return false
	for b: Box in boxes[i]:
		if b.y0 < y + height and b.y1 > y and b.covers(Vector2(x, z), grow): return true
	return false

const NOTHING: Array = []

## Highest surface a character with feet at y can stand on.
func floor_at(x: float, z: float, y: float, t: float) -> float:
	var i := cell(x, z)
	var h := g[i] if _plain[i] else ground(x, z)
	for m in movers:
		if m.has(x, z, t): h = maxf(h, m.top(t))
	if _plain[i]: return h
	for o: Solid in decks.get(i, NOTHING):
		var u := o.height(x, z)
		if u <= y + STEP: h = maxf(h, u)
	return h

func blocked(x: float, z: float, y: float, height: float, rim_too := true) -> bool:
	if x < 0.0 or z < 0.0 or x >= N or z >= N: return true
	var i := int(z) * N + int(x)
	if _plain[i]: return g[i] > y + STEP
	if ground(x, z) > y + STEP or boxed(x, z, y + STEP, height - STEP): return true
	for o: Solid in decks.get(i, NOTHING):
		var u := o.height(x, z)
		if u > y + STEP and u - o.thick < y + height: return true
	return rim_too and beyond(x, z, y)

func ceiling(x: float, z: float, y: float) -> float:
	var low := 99.0
	for o: Solid in decks.get(cell(x, z), NOTHING):
		var u := o.height(x, z)
		if u > y + STEP: low = minf(low, u - o.thick)
	return low

func surface_at(p: Vector3) -> int:
	var i := cell(p.x, p.z)
	if not solids.has(i) and _ground_surf[i] == 0: return 0
	return _surf_in(i, p.x, p.z) if p.y < ground(p.x, p.z) + 0.15 else 0

## How far somebody on the floor is in the quicksand: 0 outside and at its edge, 1 in the very middle.
func sand_depth(p: Vector3) -> float:
	if pit.z == 0.0 or p.y > 0.3: return 0.0
	return maxf(0.0, 1.0 - Vector2((p.x - pit.x) / pit.z, (p.z - pit.y) / pit.w).length())

## Where nobody should go after an item: in the quicksand and in the water.
func swallows(p: Vector3) -> bool:
	return surface_at(p) in [Surf.QUICKSAND, Surf.WATER]

## Also true on the dry sand around it, which is only a picture.
func on_sand(p: Vector3) -> bool:
	return pit.z > 0.0 and Vector2((p.x - pit.x) / pit.z, (p.z - pit.y) / pit.w).length() < 1.9

## Where a belt carries someone who stands on it.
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
	var i := int(p.z) * N + int(p.x)
	if _plain[i]: return p.y < g[i]
	if p.y < ground(p.x, p.z) or boxed(p.x, p.z, p.y, 0.01) or beyond(p.x, p.z, p.y): return true
	for o: Solid in decks.get(i, NOTHING):
		var u := o.height(p.x, p.z)
		if p.y < u and p.y > u - o.thick: return true
	return false

func is_danger(p: Vector3) -> bool:
	return p.y * 10.0 < danger[cell(p.x, p.z)]

# ---------------------------------------------------------------- safety, navigation, spawns

## Most of a floor is open. Knowing where saves cheap phones most of the work of every step.
func _mark_plain() -> void:
	for i in N * N: _plain[i] = int(not solids.has(i) and not decks.has(i) and not boxes.has(i) and _outside[i] == 0)
	roomy.fill(WALL)
	for z in range(1, N - 1):
		for x in range(1, N - 1):
			var top := NONE
			for k in 9:
				var i := (z + k / 3 - 1) * N + x + k % 3 - 1
				top = maxf(top, g[i] if _plain[i] else WALL)
			roomy[z * N + x] = top

func _mark_danger() -> void:
	for h in hazards:
		var r := h.footprint().grow(1.5)
		var high := roundi((1.5 + (h.lift + h.w if h.kind == Hazard.Kind.ROLLER else 0.0)) * 10.0)
		_each(floori(r.position.x), floori(r.position.y), ceili(r.size.x) + 1, ceili(r.size.y) + 1, func(i, _x, _z): danger[i] = maxi(danger[i], high))
	for z in N:
		for x in N:
			var s := surf[z * N + x]
			if s in [Surf.LAVA, Surf.QUICKSAND, Surf.WATER]:
				_each(x - 1, z - 1, 3, 3, func(i, _x, _z): danger[i] = maxi(danger[i], 15))

func node_pos(id: int) -> Vector3:
	var i := id % (N * N)
	var x := (i % N) + 0.5
	var z := (i / N) + 0.5
	return Vector3(x, up[i] if id >= N * N else ground(x, z), z)

func _walkable(id: int) -> bool:
	var i := id % (N * N)
	var x := i % N + 0.5
	var z := i / N + 0.5
	var above := id >= N * N
	if above and up[i] == NONE: return false
	if not above and (g[i] >= WALL or surf[i] in [Surf.LAVA, Surf.QUICKSAND, Surf.WATER]): return false
	var y := up[i] if above else ground(x, z)
	if not rim.is_empty() and not Geometry2D.is_point_in_polygon(Vector2(x, z), _core_high if y > HIGH else _core): return false
	if boxed(x, z, y + STEP, 1.1, 0.25): return false
	for o: Solid in decks.get(i, NOTHING):
		var u := o.height(x, z)
		if u > y + 0.01 and u - o.thick - y < 1.6: return false
	if solids.has(i) or decks.has(i):
		# The slanted side of a ramp can stand in a cell whose middle is free.
		for o in [Vector2(0.4, 0), Vector2(-0.4, 0), Vector2(0, 0.4), Vector2(0, -0.4)]:
			if blocked(x + o.x, z + o.y, y, 1.6, false): return false
	return true

## Number k (0 to 17) of the cells around one, itself included: each on the ground, then on the deck.
static func neighbour(id: int, k: int) -> int:
	return id % (N * N) + (k / 6 - 1) * N + k / 2 % 3 - 1 + (k % 2) * N * N

func _read_nav(from: ArenaNav) -> void:
	nav.reserve_space(N * N * 2)
	for id in from.ids:
		var p := node_pos(id)
		nav.add_point(id, p, 6.0 if is_danger(p) else 1.0)
	for i in from.ids.size():
		for k in 18:
			if from.ways[i] >> k & 1: nav.connect_points(from.ids[i], neighbour(from.ids[i], k), false)
	safe.assign(Array(from.safe))

func ways() -> ArenaNav:
	var to := ArenaNav.new()
	to.ids = PackedInt32Array(Array(nav.get_point_ids()))
	to.ids.sort()
	for id in to.ids:
		var bits := 0
		for k in 18:
			if neighbour(id, k) != id and nav.has_point(neighbour(id, k)) and nav.get_point_connections(id).has(neighbour(id, k)): bits |= 1 << k
		to.ways.append(bits)
	to.safe = PackedVector3Array(safe)
	return to

func _build_nav() -> void:
	nav.reserve_space(N * N * 2)
	for id in N * N * 2:
		if _walkable(id):
			nav.add_point(id, node_pos(id), 6.0 if is_danger(node_pos(id)) else 1.0)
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
					if dy > 1.1 or dy < -6.0: continue
					if _walled(node_pos(id), node_pos(o)): continue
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
		if is_danger(node_pos(id)) or style[i] == Style.RAMP or (id < N * N and surf[i] != 0): continue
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
	if index == 2:
		# The marked places first, as long as they are really safe.
		for k in range(0, SPOTS.size(), 2): _add_spot(Vector3(SPOTS[k], 0, SPOTS[k + 1]))
		for k in range(0, DECK_SPOTS.size(), 2): _add_spot(Vector3(DECK_SPOTS[k], UP, DECK_SPOTS[k + 1]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + index
	var high := safe.filter(func(p): return p.y > 2.0)
	for tries in 400:
		if item_spots.size() >= 9: break
		_add_spot(high[rng.randi() % high.size()])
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
