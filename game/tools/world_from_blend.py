"""Step 1 of 2: reads Crazy_Llama_Arenas_and_Objects.blend (never saves it) and writes raw meshes.
With Crazy_Llama_Lava_Island_Animated.blend it writes only the lava arena, with its surroundings and their motion.
blender --background --factory-startup --disable-autoexec FILE.blend --python world_from_blend.py -- OUTPUT_FOLDER
Step 2 is make_world.gd."""
import bpy, json, os, struct, sys
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
ARENAS = ["Factory Madness", "Crazy Playground", "Lava Island", "Frozen Kingdom", "Wild Jungle"]     # game order
PLAIN, ICE, LAVA, GLOW = 0, 1, 2, 3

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
    def add(self, o, mat, keep=None, down=False, lava=False, glow=False):
        me = o.data
        me.calc_loop_triangles()
        looks = []
        for m in me.materials:
            node = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            kind = PLAIN
            if m.name == "Lava" and lava: kind = LAVA
            elif glow or node.inputs["Emission Strength"].default_value > 0.5: kind = GLOW
            elif m.name == "Ice" and "slippery" in o.name: kind = ICE
            looks.append((*srgb(node.inputs["Base Color"].default_value), float(kind)))
        turn = mat.to_3x3().inverted().transposed()
        normals = me.corner_normals
        for t in me.loop_triangles:
            if keep and not keep(t.vertices[0]): continue
            if not down and (turn @ t.normal).normalized().z < -0.9: continue      # the camera always looks from above
            row = []
            for loop, vi in zip(t.loops, t.vertices):
                p, n = mat @ me.vertices[vi].co, (turn @ normals[loop].vector).normalized()
                # Two layers of the decks have their top at the same height and would flicker.
                if "UpperDecks" in o.name and me.materials[t.material_index].name.endswith("_accent"): p.z -= 0.02
                key = (o.name, vi, t.material_index, round(n.x, 2), round(n.y, 2), round(n.z, 2))
                if key not in self.seen:
                    self.seen[key] = len(self.v)
                    # Blender is Z up, the game is Y up. What faces -Y there faces +Z here.
                    self.v.append((p.x, p.z, -p.y, n.x, n.z, -n.y, *looks[t.material_index]))
                row.append(self.seen[key])
            self.t += [row[0], row[2], row[1]]
    def save(self, name):
        with open(os.path.join(OUT, name + ".raw"), "wb") as f:
            f.write(struct.pack("<II", len(self.v), len(self.t)))
            for v in self.v: f.write(struct.pack("<10f", *v))
            f.write(struct.pack("<%dI" % len(self.t), *self.t))
        print(name, len(self.v), "vertices", len(self.t) // 3, "triangles")

def ramps(o):
    """The top face of every slanted board, in game coordinates."""
    me, m = o.data, world(o)
    isl, best = islands(me), {}
    for p in me.polygons:
        n = (m.to_3x3() @ p.normal).normalized()
        k = isl[p.vertices[0]]
        if 0.7 < n.z < 0.99 and p.area > 15 and p.area > best.get(k, (0,))[0]: best[k] = (p.area, n, [m @ me.vertices[i].co for i in p.vertices])
    for area, n, pts in best.values():
        up = Vector((-n.x, -n.y)).normalized()
        side = Vector((-up.y, up.x))
        c = sum((p for p in pts), Vector()) / len(pts)
        along = [(p.xy - c.xy).dot(up) for p in pts]
        across = [(p.xy - c.xy).dot(side) for p in pts]
        print("RAMP", o.name, "centre", round(c.x + 30, 3), round(30 - c.y, 3), "up", round(up.x, 4), round(-up.y, 4), "half length", round(max(along), 3), "half width", round(max(across), 3), "height", round(min(p.z for p in pts), 3), round(max(p.z for p in pts), 3))

def arena(index, title):
    s = next(s for s in bpy.data.scenes if s.name.startswith("Arena") and s.name.endswith(title))
    to_corner = Matrix.Translation((30, -30, 0))
    floor, solid, parts = Group(), Group(), {}
    for o in s.objects:
        if o.type != "MESH" or o.name.startswith("PREVIEW"): continue
        name = o.name.split(".")[0]
        at = to_corner @ world(o)
        if name in ("STATIC_Stairs_and_Ramps", "STATIC_Theme_Architecture") and index < 2: ramps(o)
        if name.startswith(("STATIC_Ground", "STATIC_OneMeter", "STATIC_Team", "ZONE")): floor.add(o, at)
        elif name == "HAZARD_Lava_Channel": floor.add(o, at, lava=True)
        elif name.startswith("STATIC") or name.endswith(("__frame", "__gantry", "__guide_rails")): solid.add(o, at)
        elif name.endswith(("__bounce_pad", "__pit", "__grate", "__slippery_floor")): floor.add(o, at)
        elif name.endswith("__belt"):
            # The cross bars move with the belt. One bar is left out so that they never stick out at the end.
            isl = islands(o.data)
            box = {}
            for v in o.data.vertices: box.setdefault(isl[v.index], []).append(v.co)
            left = o.name.startswith("Conveyor_-")
            bars = {k for k, c in box.items() if max(p.y for p in c) - min(p.y for p in c) < 0.2}
            last = min(bars, key=lambda k: box[k][0].y * (1 if left else -1))
            floor.add(o, at, keep=lambda v: isl[v] not in bars)
            parts["bars_" + ("0" if left else "1")] = g = Group()
            g.add(o, Matrix.Identity(4), keep=lambda v: isl[v] in bars and isl[v] != last)
        else:
            # Moving parts keep the hazard's own centre as origin.
            key = {"spinner": "spin", "moving_padded_log": "swing", "falling_ice": "ice", "falling_logs": "logs", "rolling_boulder": "boulder", "crusher_heads": "crusher"}.get(name.split("__")[-1])
            if name.startswith("Moving"): key = "raft"
            if name.endswith("cracked_tile"): key = "tile"
            if key in parts: continue
            m = Matrix.Identity(4)
            keep = None
            if key == "boulder":      # around its own middle, so that it can roll
                c = [v.co for v in o.data.vertices]
                m = Matrix.Translation(-(Vector([max(p[i] for p in c) for i in range(3)]) + Vector([min(p[i] for p in c) for i in range(3)])) / 2)
            if key == "crusher":      # one head, used twice
                keep = lambda v, me=o.data: me.vertices[v].co.x < 0
                m = Matrix.Translation((2.6, 0, 0))
            parts[key] = g = Group()
            g.add(o, m, keep, down=key == "boulder")
    floor.save("a%d_floor" % index)
    solid.save("a%d_solid" % index)
    for k, g in parts.items(): g.save("a%d_part_%s" % (index, k))
    spots = [world(o).translation for o in s.objects if o.type == "EMPTY" and o.name.startswith("SPAWN_ITEM")]
    print("SPOTS", index, [(round(p.x + 30), round(30 - p.y)) for p in spots if p.z < 1])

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
            # Blender's axes to those of the game: x, z, -y.
            m = at
            places.append([kind] + [round(x, 4) for x in (m[0][0], m[2][0], -m[1][0], m[0][2], m[2][2], -m[1][2], -m[0][1], -m[2][1], m[1][1], m[0][3], m[2][3], -m[1][3])])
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
        for i, n in enumerate(ARENAS): arena(i, n)
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
bpy.ops.wm.quit_blender()
