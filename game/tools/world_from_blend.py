"""Step 1 of 2: reads Crazy_Llama_Arenas_V2.blend (never saves it) and writes raw meshes of four arenas.
With Crazy_Llama_Lava_Island_Animated.blend it writes the lava arena, with its surroundings and their motion.
blender --background --factory-startup --disable-autoexec FILE.blend --python world_from_blend.py -- OUTPUT_FOLDER
Step 2 is make_world.gd."""
import bmesh, bpy, json, math, os, random, struct, sys
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
ARENAS = {"04": 0, "01": 1, "03": 3, "05": 4}     # number of the scene: place in the game
PLAIN, ICE, LAVA, GLOW = 0, 1, 2, 3

# What every material is made of: a square of game/arenas/surfaces.png, drawn by make_surfaces.py.
TILE = 4.0              # metres
SMOOTH, STEEL, TREAD, PAINTED, CONCRETE, CERAMIC, BOARDS, FABRIC, GRASS, SNOW, GLACIER, SANDSTONE, ROCK, MOSS, WOOD, SAND = range(16)
SURFACE = {
    "Carnival_navy": PAINTED, "Carnival_terracotta": CONCRETE, "Carnival_cream": CERAMIC, "Carnival_tile_rose": CERAMIC, "Carnival_tile_sand": CERAMIC, "Carnival_teal": BOARDS, "Carnival_gold": PAINTED,
    "Carnival_coral": BOARDS, "Carnival_red": BOARDS, "Carnival_wood": WOOD, "Carnival_grass": GRASS, "Carnival_turq_light": BOARDS, "pin_base": WOOD, "balloon_base": BOARDS,
    "Glacier_side": GLACIER, "Frozen_snow": SNOW, "Frozen_white": SNOW, "Snow_shade": SNOW, "Ice_lane": GLACIER, "Frozen_blue": GLACIER, "snow_cap": SNOW, "crystal_a": GLACIER, "crystal_b": GLACIER, "crystal_c": GLACIER,
    "Factory_steel": STEEL, "Factory_plate": STEEL, "Factory_panel_light": TREAD, "Factory_orange": PAINTED, "Factory_safety_yellow": PAINTED, "Factory_gunmetal": PAINTED, "Factory_copper": PAINTED,
    "boiler_steel": STEEL, "boiler_copper": PAINTED, "boiler_dark": PAINTED, "gear_dark": PAINTED, "gear_orange": PAINTED, "gear_edge": PAINTED,
    "Jungle_darksoil": ROCK, "Jungle_sandstone": SANDSTONE, "Jungle_tile_a": SANDSTONE, "Jungle_tile_b": SANDSTONE, "Jungle_moss": MOSS, "Jungle_stone": ROCK, "Jungle_gold": PAINTED, "Jungle_ropewood": WOOD,
    "Jungle_quicksand": SAND, "palm_trunk": WOOD, "palm_leaf": BOARDS, "palm_light": BOARDS, "forest_green": MOSS, "jungle_rock": ROCK, "Temple_inlay": PAINTED,
    "lava_floor": ROCK, "lava_floor_variation": ROCK, "lava_frame": STEEL, "lava_accent": PAINTED, "lava_accent2": PAINTED, "lava_grout": ROCK, "lava_trim": PAINTED, "Yellow": PAINTED, "HazardBlack": PAINTED}
# Some things are made of something else than the rest in that colour.
SPECIAL = {"Bounce pad": FABRIC, "Bounce pad rim": FABRIC, "Padded log": FABRIC, "Padded seat": FABRIC, "Carnival exterior foundation": CERAMIC, "Carnival striped pillar": PAINTED, "Court inlaid ring": CERAMIC,
    "Conveyor tread": TREAD, "Catwalk west access": TREAD, "Catwalk east access": TREAD, "Southwest ramp": TREAD, "L-shaped overhead catwalk": TREAD, "Southwest service deck": TREAD, "Vent grate": STEEL,
    "Crusher platen": STEEL, "Machine concrete plinth": CONCRETE, "Conveyor chassis": STEEL, "Gantry header": STEEL, "Circular jungle lookout": SANDSTONE, "Boulder chute": SANDSTONE, "Secondary stone route": SANDSTONE,
    "West temple side ramp": SANDSTONE, "Carved stone pillar": SANDSTONE, "NW stairs": SNOW, "SE steps": SNOW, "Snow edged faceted glacier buttress": GLACIER, "Mossy stone edging": MOSS}
# The boards of a ramp lie across it.
CROSSWISE = ("East curved-access ramp", "West curved-access ramp", "Primary rope bridge", "Crescent balcony", "Carousel floor")

def surface(name, material): return SPECIAL.get(name, SURFACE.get(material, SMOOTH))

def across(me, f, mat, name):
    """Two directions in the plane of a face along which its surface runs. Long faces decide for themselves, such as beams and ramps."""
    n = (mat.to_3x3().inverted().transposed() @ f.normal)
    n = n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
    if len(f.vertices) == 4:
        ring = [mat @ me.vertices[v].co for v in f.vertices]
        u = max((b - a for a, b in zip(ring, ring[1:] + ring[:1])), key=lambda d: d.length)
        if u.length < 1e-6: u = Vector((1, 0, 0))
        # The same way round for neighbours, whichever corner comes first.
        u = u.normalized()
        if max(u, key=abs) < 0: u = -u
    else:
        # The axis the face looks along most is left out.
        k = max(range(3), key=lambda i: abs(n[i]))
        u = Vector((1, 0, 0)) if k != 0 else Vector((0, 1, 0))
        if k == 2: u = mat.to_3x3() @ Vector((1, 0, 0)); u = u.normalized()
    w = n.cross(u)
    w = w.normalized() if w.length > 1e-6 else Vector((0, 1, 0))
    u = w.cross(n)
    return (w, -u) if name in CROSSWISE else (u, w)

def srgb(c):
    return tuple(12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055 for v in (max(0.0, min(1.0, x)) for x in c[:3]))

def world(o):
    """Only the open scene has valid world matrices, so they are worked out here."""
    m = o.matrix_basis.copy()
    return world(o.parent) @ o.matrix_parent_inverse @ m if o.parent else m

def islands(me):
    up = list(range(len(me.vertices)))
    def root(i):
        while up[i] != i:
            up[i] = up[up[i]]
            i = up[i]
        return i
    for e in me.edges: up[root(e.vertices[0])] = root(e.vertices[1])
    return [root(i) for i in up]

class Group:
    def __init__(self): self.v, self.t, self.seen = [], [], {}
    def corner(self, key, p, n, look, uv):
        if key not in self.seen:
            self.seen[key] = len(self.v)
            # Blender is Z up, the game is Y up. What faces -Y there faces +Z here.
            self.v.append((p.x, p.z, -p.y, n.x, n.z, -n.y, *look, *uv))
        return self.seen[key]
    def paving(self, o, me, mat, looks, keep, move):
        """Every tile gets a slanted edge, a brightness and a piece of the surface of its own."""
        for f in me.polygons:
            if keep and not all(keep(v) for v in f.vertices): continue
            ring = [mat @ me.vertices[v].co for v in f.vertices]
            if move: ring = [move(p) for p in ring]
            up = (ring[1] - ring[0]).cross(ring[2] - ring[1]).normalized()
            if up.length < 0.5: continue
            if up.z < 0: ring.reverse(); up = -up
            mid = sum(ring, Vector()) / len(ring)
            luck = random.Random("%s %d" % (o.name, f.index))
            way = max((b - a for a, b in zip(ring, ring[1:] + ring[:1])), key=lambda d: d.length).normalized()
            way = Matrix.Rotation(luck.randrange(4) * math.pi / 2, 3, up) @ way
            side = up.cross(way)
            off = (luck.random(), luck.random())
            r, g, b, kind = looks[f.material_index]
            k = 0.93 + luck.random() * 0.13
            inner = (min(1, r * k), min(1, g * k), min(1, b * k), kind)
            outer = (r * k * 0.74, g * k * 0.74, b * k * 0.76, kind)
            uv = lambda p: ((p - mid).dot(way) / TILE + off[0], (p - mid).dot(side) / TILE + off[1])
            inside, outside = [], []
            for i, p in enumerate(ring):
                a, c = (ring[i - 1] - p), (ring[(i + 1) % len(ring)] - p)
                away = (p - mid) * min(0.3, 0.13 / max((p - mid).length, 0.01) * 1.3)
                if a.length > 0.01 and c.length > 0.01:
                    a.normalize(); c.normalize()
                    s = abs(a.cross(c).length)
                    cut = (a + c) * (0.075 / max(s, 0.35))
                    if s > 0.05 and cut.length < (p - mid).length * 0.45: away = -cut
                q = p - away
                n = (up + (p - q).normalized() * 0.55).normalized()
                outside.append(self.corner((o.name, f.index, i, 0), p, n, outer, uv(p)))
                inside.append(self.corner((o.name, f.index, i, 1), q, up, inner, uv(q)))
            for i in range(1, len(ring) - 1): self.t += [inside[0], inside[i + 1], inside[i]]
            for i in range(len(ring)):
                j = (i + 1) % len(ring)
                self.t += [outside[i], inside[j], outside[j], outside[i], inside[i], inside[j]]
    def add(self, o, mat, keep=None, down=False, lava=False, glow=False, me=None, move=None):
        me = me or o.data
        name = o.name.split(".")[0]
        me.calc_loop_triangles()
        looks = []
        for m in me.materials:
            node = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            kind = PLAIN
            if m.name == "Lava" and lava: kind = LAVA
            elif glow or node.inputs["Emission Strength"].default_value > 0.5: kind = GLOW
            elif m.name == "Ice_lane": kind = ICE
            looks.append((*srgb(node.inputs["Base Color"].default_value), float(surface(name, m.name.split(".")[0]) * 4 + kind)))
        if name == "Modular paving": return self.paving(o, me, mat, looks, keep, move)
        turn = mat.to_3x3().inverted().transposed()
        normals = me.corner_normals
        ways = {}
        luck = random.Random(o.name)
        off = (luck.random(), luck.random())
        for t in me.loop_triangles:
            if keep and not keep(t.vertices[0]): continue
            if t.polygon_index not in ways: ways[t.polygon_index] = across(me, me.polygons[t.polygon_index], mat, name)
            u, w = ways[t.polygon_index]
            if not down and (turn @ t.normal).normalized().z < -0.9: continue      # the camera always looks from above
            row = []
            for loop, vi in zip(t.loops, t.vertices):
                p, n = mat @ me.vertices[vi].co, (turn @ normals[loop].vector).normalized()
                if move: p = move(p)
                uv = (p.dot(u) / TILE + off[0], p.dot(w) / TILE + off[1])
                row.append(self.corner((o.name, vi, t.material_index, round(n.x, 2), round(n.y, 2), round(n.z, 2), round(uv[0], 2), round(uv[1], 2)), p, n, looks[t.material_index], uv))
            self.t += [row[0], row[2], row[1]]
    def save(self, name):
        with open(os.path.join(OUT, name + ".raw"), "wb") as f:
            f.write(struct.pack("<II", len(self.v), len(self.t)))
            for v in self.v: f.write(struct.pack("<12f", *v))
            f.write(struct.pack("<%dI" % len(self.t), *self.t))
        print(name, len(self.v), "vertices", len(self.t) // 3, "triangles")

def game(x, z, y=0.0):
    """A place as the game counts it, in Blender's axes with the corner of the map as origin."""
    return Vector((x, -z, y))

def shift(x, z, y=0.0): return Matrix.Translation(game(x, z, y))

def turn(a, b, c, d):
    """Moves a to c, and turns what ran from a to b into the direction from c to d."""
    a, b, c, d = game(*a), game(*b), game(*c), game(*d)
    angle = math.atan2((d - c).y, (d - c).x) - math.atan2((b - a).y, (b - a).x)
    return Matrix.Translation(c) @ Matrix.Rotation(angle, 4, "Z") @ Matrix.Translation(-a)

# Several ramps and stairs of the file end inside or below the deck they lead to, so that nobody could get up.
# They are moved to its edge here, exactly to where arena.gd has them: part of the name, near which x and z, the way.
FIXES = {
    0: [("Catwalk west access", None, shift(1.5, 0.7)), ("Catwalk east access", None, shift(-2.5, 0)), ("Southwest ramp", None, shift(3.0, 0))],
    1: [("Trampoline frame", None, shift(0, 0, -0.3)), ("Bounce pad rim", None, shift(0, 0, -0.3)), ("Spring", None, shift(0, 0, -0.3))],
    3: [("Hazard warning ring", None, shift(0, 0, 0.05)), ("NW broad ice ramp", None, turn((17, 29), (15, 20), (23.01, 27.68), (18.03, 21.04))), ("NW stairs", None, shift(1.84, 0.79)),
        ("SE slope", None, shift(-2.0, -0.5)), ("SE steps", None, shift(-0.14, -0.95))],
    4: [("Grand processional steps", None, turn((18.96, 29.58), (18.04, 20.42), (22.25, 32.5), (18.13, 24.27))), ("West temple side ramp", None, shift(1.0, 3.1)),
        ("Primary rope bridge", None, shift(-0.56, 0.42)), ("Bridge plank", None, shift(-0.56, 0.42)), ("Secondary stone route", None, shift(-3.24, 1.17)),
        ("Carved stone pillar", (6, 34), shift(3.5, 0)), ("Gold basin", (6, 34), shift(3.5, 0)),
        ("Carved stone pillar", (55, 25), shift(1.2, -0.4)), ("Gold basin", (55, 25), shift(1.2, -0.4))]}
# The sea, the river and the meadow go on to the horizon in the game and are drawn there.
LEFT_OUT = ("Arctic sea shelf", "Turquoise river", "Factory foundation")
CATWALK_END = 45.3      # shortened, so that the ramp in the east has room
PARTS = {"Motion_Carousel": "spin", "Motion_Swing": "swing", "Motion_Bounce_-13": "pad", "Motion_Icicle_0_0": "spike", "Motion_Conveyor_0": "bars_0", "Motion_Conveyor_1": "bars_1",
    "Motion_Conveyor_2": "bars_2", "Motion_Conveyor_3": "bars_3", "Motion_Crusher_0": "crusher", "Motion_QuicksandSwirl": "swirl", "Motion_Boulder": "boulder", "Motion_JungleLog": "log", "Motion_Torch_-2_-21": "flame"}
BIG_PICTURE = ("carnival_tower", "temple", "glacier")

def picture(o):
    for m in o.data.materials:
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE": return n.image

def outward(me, at):
    """Most decks of the file are inside out: their floor looks down. Blender shows both sides, the game only one."""
    b = bmesh.new()
    b.from_mesh(me)
    closed = all(e.is_manifold for e in b.edges)
    wrong = b.calc_volume(signed=True) < -1e-6 if closed else False
    up = at.to_3x3()
    if closed and wrong: bmesh.ops.reverse_faces(b, faces=b.faces)
    elif not closed:
        down = [f for f in b.faces if (up @ f.normal).normalized().z < -0.5]
        if down and len(down) == len(b.faces):
            bmesh.ops.reverse_faces(b, faces=down)
            wrong = True
    if wrong: b.to_mesh(me)
    b.free()
    return wrong

def placed(kind, at):
    """Blender's axes to those of the game: x, z, -y."""
    return [kind] + [round(x, 4) for x in (at[0][0], at[2][0], -at[1][0], at[0][2], at[2][2], -at[1][2], -at[0][1], -at[2][1], at[1][1], at[0][3], at[2][3], -at[1][3])]

def arena(index, s):
    bpy.context.window_manager.windows[0].scene = s
    s.frame_set(1)
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    to_corner = Matrix.Translation((30, -30, 0))
    floor, solid, parts, places, done = Group(), Group(), {}, [], set()
    for o in s.objects:
        name = o.name.split(".")[0]
        if o.type != "MESH" or name in LEFT_OUT: continue
        at = to_corner @ o.matrix_world
        for part, near, way in FIXES.get(index, []):
            if name == part and (not near or (at.translation.xy - game(*near).xy).length < 1.5): at = way @ at
        if name.startswith("Meshy_"):
            # Large things outside. One mesh of each kind, used several times.
            kind = name[6:]
            if kind not in done:
                done.add(kind)
                im = picture(o)
                if im:
                    textured("a%d_%s" % (index, kind), o, Matrix.Identity(4))
                    im = im.copy()
                    size = 1024 if kind in BIG_PICTURE else 512
                    if im.size[0] != size: im.scale(size, size)
                    im.filepath_raw = os.path.join(OUT, "a%d_%s.png" % (index, kind))
                    im.file_format = "PNG"
                    im.save()
                else:
                    parts["prop_" + kind] = g = Group()
                    g.add(o, Matrix.Identity(4), down=True)
            places.append(placed(kind, at))
            # What stands where people walk? arena.gd needs to know.
            low = [q for q in (at @ v.co for v in o.data.vertices) if 0.2 < q.z < 1.8 and 1 < q.x < 59 and 1 < -q.y < 59]
            if low: print("LOW", kind, [round(x, 2) for x in (min(q.x for q in low), max(q.x for q in low), min(-q.y for q in low), max(-q.y for q in low))], "at", round(at.translation.x, 1), round(-at.translation.y, 1))
            continue
        ev = o.evaluated_get(graph)
        me = ev.to_mesh()
        if outward(me, o.matrix_world): print("turned", o.name)
        if o.parent:
            key = PARTS.get(o.parent.name)
            if key:
                # Moving parts keep the point they move around as origin.
                m = Matrix.Translation(-o.parent.matrix_world.translation) @ o.matrix_world
                if key == "flame": m = Matrix.Scale(1 / o.parent.scale.x, 4) @ m
                if key not in parts: parts[key] = Group()
                if key.startswith("bars"):
                    # The bars travel by one gap. The last one is left out, so that it never sticks out at the end.
                    ahead = Vector((1, 0, 0)) if key in ("bars_0", "bars_1") else Vector((0, 1, 0))
                    row = [((c.matrix_world.translation - c.parent.matrix_world.translation).dot(ahead), c.name) for c in s.objects if c.parent == o.parent]
                    if max(row)[1] == o.name:
                        print("BARS", key, "gap", round(max(row)[0] - sorted(row)[-2][0], 3), "first", round(min(row)[0], 2))
                        ev.to_mesh_clear()
                        continue
                parts[key].add(o, m, me=me, down=key == "boulder")
            ev.to_mesh_clear()
            continue
        box = [at @ Vector(b) for b in ev.bound_box]
        keep = move = None
        if index == 0 and max(p.z for p in box) > 5.0 and max(p.x for p in box) > CATWALK_END and min(-p.y for p in box) < 24 and name != "Catwalk east access" and name not in ("Gantry header", "Gantry column", "Warning lamp"):
            if name in ("L-shaped overhead catwalk", "Rail upper"): move = lambda p: Vector((min(p.x, CATWALK_END), p.y, p.z))
            elif name == "Modular paving":
                faces = [[(at @ me.vertices[i].co).x for i in f.vertices] for f in me.polygons]
                wrong = {i for f, xs in zip(me.polygons, faces) if max(xs) > CATWALK_END for i in f.vertices}
                keep = lambda v: v not in wrong
            elif at.translation.x > CATWALK_END: ev.to_mesh_clear(); continue
        (floor if max(p.z for p in box) < 0.8 else solid).add(o, at, me=me, keep=keep, move=move)
        ev.to_mesh_clear()
    floor.save("a%d_floor" % index)
    solid.save("a%d_solid" % index)
    for k, g in parts.items(): g.save("a%d_%s" % (index, k) if k.startswith("prop_") else "a%d_part_%s" % (index, k))
    with open(os.path.join(OUT, "a%d_scenery.json" % index), "w") as f: json.dump({"places": places}, f)
    print("ARENA", index, s.name, "places", len(places))

def textured(name, o, mat, uv=True):
    """Position, normal and place in the picture of every corner, for what has a material of its own."""
    me = o.data
    me.calc_loop_triangles()
    turn = mat.to_3x3().inverted().transposed()
    layer = me.uv_layers.active.data if uv else None
    seen, v, t = {}, [], []
    for tri in me.loop_triangles:
        one = []
        for loop, vi in zip(tri.loops, tri.vertices):
            p, n = mat @ me.vertices[vi].co, (turn @ me.corner_normals[loop].vector).normalized()
            q = layer[loop].uv if uv else (0, 0)
            key = (vi, round(q[0], 5), round(q[1], 5), round(n.x, 1), round(n.y, 1), round(n.z, 1))
            if key not in seen:
                seen[key] = len(v)
                v.append((p.x, p.z, -p.y, n.x, n.z, -n.y, q[0], 1 - q[1]))
            one.append(seen[key])
        t += [one[0], one[2], one[1]]
    with open(os.path.join(OUT, name + ".tex"), "wb") as f:
        f.write(struct.pack("<II", len(v), len(t)))
        for q in v: f.write(struct.pack("<8f", *q))
        f.write(struct.pack("<%dI" % len(t), *t))
    print(name, len(v), "vertices", len(t) // 3, "triangles")

STEPS = 48              # samples of the four seconds after which every motion starts again

def lava_island(s):
    to_corner = Matrix.Translation((30, -30, 0))
    floor, solid, parts = Group(), Group(), {"tile": Group(), "raft": Group()}
    done, rocks, bits, places, falls = set(), [], [], [], 0
    for o in s.objects:
        if o.type != "MESH": continue
        name = o.name.split(".")[0]
        at = to_corner @ world(o)
        if name.startswith(("STATIC_Ground", "STATIC_OneMeter", "STATIC_Team", "ZONE", "Decorative")): floor.add(o, at)
        elif name.startswith(("Sinking hazard", "Tiny glowing")): floor.add(o, at, glow=True)
        elif name.startswith("STATIC"): solid.add(o, at)
        elif name.endswith("cracked_tile") or name.startswith("Moving"):
            key = "raft" if name.startswith("Moving") else "tile"
            if key not in done: parts[key].add(o, Matrix.Identity(4))
            done.add(key)
        elif name.startswith("Molten trench"): textured("a2_trench_%d" % (o.name != name), o, at, False)
        elif name.startswith("Animated lava waterfall"):
            textured("a2_fall_%d" % falls, o, at)
            falls += 1
        elif name.startswith("Meshy"):
            kind = o["asset_id"]
            if kind not in done:
                done.add(kind)
                textured("a2_" + kind, o, Matrix.Identity(4))
                im = next(n.image for n in o.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE").copy()
                size = 1024 if kind == "volcanic_cliff" else 512
                if im.size[0] != size: im.scale(size, size)
                im.filepath_raw = os.path.join(OUT, "a2_%s.png" % kind)
                im.file_format = "PNG"
                im.save()
            places.append(placed(kind, at))
        elif name.startswith("Flying"): rocks.append(o)
        elif name.startswith(("Floating ember", "Geyser lava", "Lava splash", "Volcanic smoke")): bits.append(o)
        else: print("left out:", o.name)
    floor.save("a2_floor")
    solid.save("a2_solid")
    for k, g in parts.items(): g.save("a2_part_%s" % k)
    # Every small thing that flies: where it is and how large, one row each. Rocks first.
    size = lambda o: 1.0 if o in rocks else max(max(b[i] for b in o.bound_box) - min(b[i] for b in o.bound_box) for i in range(3))
    rows = [[] for _ in rocks + bits]
    for k in range(STEPS):
        s.frame_set(1 + k * 96 // STEPS)
        for row, o in zip(rows, rocks + bits):
            m = o.matrix_world
            row.append((m[0][3] + 30, m[2][3], 30 - m[1][3], m.to_scale()[0] * size(o)))
    with open(os.path.join(OUT, "a2_motion.bin"), "wb") as f:
        for row in rows:
            for q in row: f.write(struct.pack("<4f", *q))
    kinds = [{"Fly": 0, "Flo": 1, "Gey": 2, "Lav": 2, "Vol": 3}[o.name[:3]] for o in rocks + bits]
    with open(os.path.join(OUT, "a2_scenery.json"), "w") as f: json.dump({"places": places, "steps": STEPS, "kinds": kinds, "falls": falls}, f)
    print("places", len(places), "flying", len(kinds))

log = open(os.path.join(OUT, "log.txt"), "w", buffering=1)
sys.stdout = log
try:
    island = next((s for s in bpy.data.scenes if "Lava Island - Animated" in s.name), None)
    if island: lava_island(island)
    else:
        for s in list(bpy.data.scenes):
            if s.name[:2] in ARENAS: arena(ARENAS[s.name[:2]], s)
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
bpy.ops.wm.quit_blender()
