"""Step 1 of 2: reads Crazy_Llama_Arenas_and_Objects.blend (never saves it) and writes raw meshes.
blender --background --factory-startup --disable-autoexec FILE.blend --python world_from_blend.py -- OUTPUT_FOLDER
Step 2 is make_world.gd."""
import bpy, os, struct, sys
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
ARENAS = ["Factory Madness", "Crazy Playground", "Lava Island", "Frozen Kingdom", "Wild Jungle"]     # game order
ITEMS = ["hammer", "rocket_launcher", "tnt", "bowling_ball", "frying_pan", "rock", "wooden_crate", "tire", "barrel", "giant_ball", "freeze_bomb", "stun_bomb",
         "sticky_slime", "banana_peel", "tornado_bomb", "poop", "stink_bomb", "spring_boxing_glove", "water_balloon", "fake_item_box", "healing_potion", "speed_boost",
         "shield", "team_healing_bomb", "invincibility"]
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
    def add(self, o, mat, keep=None, down=False, lava=False):
        me = o.data
        me.calc_loop_triangles()
        looks = []
        for m in me.materials:
            node = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            kind = PLAIN
            if m.name == "Lava" and lava: kind = LAVA
            elif node.inputs["Emission Strength"].default_value > 0.5: kind = GLOW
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

log = open(os.path.join(OUT, "log.txt"), "w")
sys.stdout = log
try:
    for i, n in enumerate(ARENAS): arena(i, n)
    for i, n in enumerate(ITEMS):
        g = Group()
        for o in bpy.data.collections["ITEM_" + n].objects:
            if o.type == "MESH": g.add(o, world(o), down=True)
        g.save("i%02d" % (i + 1))
        print("  size", n, [(round(min(v[k] for v in g.v), 2), round(max(v[k] for v in g.v), 2)) for k in range(3)])
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
bpy.ops.wm.quit_blender()
