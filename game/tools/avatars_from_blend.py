"""Step 1 of 2: reads Crazy_Llama_Male/Female_Avatar_Studio.blend (never saves them) and writes raw parts and textures.
blender --background --factory-startup --disable-autoexec FILE.blend --python avatars_from_blend.py -- OUTPUT_FOLDER
Run it once per file with the same folder. Step 2 is make_avatars.gd."""
import bpy, json, math, os, re, sys
import numpy as np
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
SCALE = 1.06            # the models are 1.6 m tall, the game expects about 1.7
# Bone order of Rig.B in scripts/view/rig.gd
HIPS, CHEST, HEAD, BROW_L, BROW_R, EYES, MOUTH, ARM_L, FORE_L, ARM_R, FORE_R, LEG_L, SHIN_L, LEG_R, SHIN_R, SMILE = range(16)
BONE = {"Hips": HIPS, "Spine": CHEST, "Spine1": CHEST, "Spine2": CHEST, "Neck": CHEST, "LeftShoulder": CHEST, "RightShoulder": CHEST,
        "Head": HEAD, "HeadTop_End": HEAD, "headfront": HEAD, "LeftArm": ARM_L, "LeftForeArm": FORE_L, "LeftHand": FORE_L, "LeftHandMiddle4": FORE_L,
        "RightArm": ARM_R, "RightForeArm": FORE_R, "RightHand": FORE_R, "RightHandMiddle4": FORE_R,
        "LeftUpLeg": LEG_L, "LeftLeg": SHIN_L, "LeftFoot": SHIN_L, "LeftToeBase": SHIN_L, "LeftToe_End": SHIN_L,
        "RightUpLeg": LEG_R, "RightLeg": SHIN_R, "RightFoot": SHIN_R, "RightToeBase": SHIN_R, "RightToe_End": SHIN_R}
UPPER, LOWER = math.radians(25), math.radians(15)   # how far the relaxed arms hang from vertical
SKINS = ["Fair", "Warm", "Tan", "Deep"]
# Face in Blender units: centre x, z and half sizes. [character's right, character's left]
FACE = {"m": {"eyes": [(-0.084, 1.2375), (0.079, 1.2375)], "eye": (0.050, 0.046), "brows": [(-0.082, 1.285), (0.075, 1.285)], "brow": (0.056, 0.026),
              "mouth": (0.0, 1.145), "lips": (0.074, 0.036), "front": (-0.12, -0.17)},
        "f": {"eyes": [(-0.0875, 1.345), (0.0775, 1.3575)], "eye": (0.062, 0.052), "brows": [(-0.095, 1.405), (0.0725, 1.4225)], "brow": (0.060, 0.026),
              "mouth": (0.0, 1.25), "lips": (0.070, 0.034), "front": (0.0, -0.04)}}

def world(o):
    """Hidden objects have no valid world matrix, so it is worked out here."""
    m = o.matrix_basis.copy()
    return world(o.parent) @ o.matrix_parent_inverse @ m if o.parent else m

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def zone(p, centre, half, soft):
    """1 inside the ellipse, falling to 0 over a further `soft` of its size."""
    d = np.sqrt(((p[:, 0] - centre[0]) / half[0]) ** 2 + ((p[:, 2] - centre[1]) / half[1]) ** 2)
    return 1 - smooth(1.0, 1.0 + soft, d)

def about(point, angle):
    return Matrix.Translation(point) @ Matrix.Rotation(angle, 4, "Y") @ Matrix.Translation(-point)

def pixels(name, size):
    """The image at the size the game uses, as bytes. Only the copy in memory shrinks."""
    im = bpy.data.images[name]
    if im.size[0] != size: im.scale(size, size)
    a = np.empty(size * size * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    return (a.reshape(size, size, 4)[:, :, :3] * 255 + 0.5).astype(np.uint8)

def save_png(a, path):
    size = a.shape[0]
    im = bpy.data.images.new("out", size, size)
    full = np.ones((size, size, 4), dtype=np.float32)
    full[:, :, :3] = a / 255.0
    im.pixels.foreach_set(full.ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)

def flat_texel(maps, wanted):
    """UV of an even patch whose colour is closest to the wanted one in every map."""
    b = 16
    n = maps[0].shape[0] // b
    err = np.zeros((n, n))
    for m, w in zip(maps, wanted):
        q = m.reshape(n, b, n, b, 3).astype(np.float32) / 255
        err += ((q.mean((1, 3)) - np.array(w)) ** 2).sum(-1) + 4 * q.std((1, 3)).sum(-1) ** 2
    y, x = np.unravel_index(err.argmin(), err.shape)
    print("texel", x, y, "error", round(float(err.min()), 4), "colour", [m[y * b + 8, x * b + 8].tolist() for m in maps], "wanted", [[round(v * 255) for v in w] for w in wanted])
    return ((x + 0.5) / n, (y + 0.5) / n)

def srgb(c):
    return [12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055 for v in (max(0.0, min(1.0, x)) for x in c[:3])]

class Part:
    def __init__(self):
        self.v, self.n, self.uv, self.b, self.w, self.tri, self.shapes, self.count = [], [], [], [], [], [], {}, 0

    def add(self, o, g, bend, uv_point=None, drop=None):
        me = o.data
        me.calc_loop_triangles()
        nv = len(me.vertices)
        M = np.array(world(o))
        co = np.empty(nv * 3)
        (me.shape_keys.key_blocks[0].data if me.shape_keys else me.vertices).foreach_get("co", co)
        p = co.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
        # weights: 28 bones become 15
        w = np.zeros((nv, 16))
        full = {}                                          # original weight of what bends down with the arms
        names = {q.index: q.name.split(":")[-1] for q in o.vertex_groups}
        for v in me.vertices:
            for q in v.groups: w[v.index, BONE[names[q.group]]] += q.weight
        s = w.sum(1, keepdims=True)
        w[s[:, 0] == 0, HEAD] = 1
        w /= np.where(s == 0, 1, s)
        # The relaxed arms.
        A = np.tile(np.eye(4), (nv, 1, 1))
        for bone, m in bend.items(): A += w[:, bone, None, None] * (np.array(m) - np.eye(4))
        # Features of the face become soft bones, so the painted face can blink, frown and shout.
        if uv_point is None and not o.name.startswith("Hair"):
            f = FACE[g]
            front = 1 - smooth(f["front"][1], f["front"][0], p[:, 1])
            left = {BROW_R: zone(p, f["brows"][0], f["brow"], 0.45) * front, BROW_L: zone(p, f["brows"][1], f["brow"], 0.45) * front,
                    EYES: np.maximum(zone(p, f["eyes"][0], f["eye"], 0.6), zone(p, f["eyes"][1], f["eye"], 0.6)) * front,
                    MOUTH: zone(p, f["mouth"], f["lips"], 0.7) * front}
            corner = smooth(0.25, 0.95, np.abs(p[:, 0] - f["mouth"][0]) / f["lips"][0]) * left[MOUTH]
            left[SMILE] = corner
            left[MOUTH] = left[MOUTH] - corner
            brows = np.maximum(left[BROW_L], left[BROW_R])
            left[EYES] = left[EYES] * (1 - brows)
            for k, x in left.items():
                x = x * w[:, HEAD]
                w[:, k] += x
            extra = sum(left.values())
            w[:, HEAD] *= np.clip(1 - extra, 0, 1)
            w /= w.sum(1, keepdims=True)
        order = np.argsort(-w, axis=1)[:, :4]
        top = np.take_along_axis(w, order, 1)
        top /= top.sum(1, keepdims=True)
        q = np.einsum("nij,nj->ni", A[:, :3, :3], p) + A[:, :3, 3]
        deltas = {}
        if me.shape_keys:
            for k in me.shape_keys.key_blocks[1:]:
                c = np.empty(nv * 3)
                k.data.foreach_get("co", c)
                d = (c - co).reshape(-1, 3) @ M[:3, :3].T
                deltas["_".join(k.name.split("_")[:2])] = np.einsum("nij,nj->ni", A[:, :3, :3], d)
        uvs = me.uv_layers.active.data if me.uv_layers and uv_point is None else None
        N3 = np.linalg.inv(M[:3, :3]).T
        lookup, source = {}, []
        dropped = 0
        for t in me.loop_triangles:
            tuv = [tuple(uvs[l].uv) for l in t.loops] if uvs else [uv_point] * 3
            if drop is not None:
                what = drop(p[list(t.vertices)], tuv)
                if what == 1:
                    dropped += 1
                    continue
                if what == 2: tuv = [self.bare] * 3
            row = []
            for l, vi, uv in zip(t.loops, t.vertices, tuv):
                n = me.corner_normals[l].vector
                key = (vi, round(uv[0], 5), round(uv[1], 5), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                if key not in lookup:
                    lookup[key] = self.count + len(source)
                    nn = A[vi, :3, :3] @ (N3 @ np.array(n))
                    source.append(vi)
                    self.n.append(nn / max(1e-9, np.linalg.norm(nn)))
                    self.uv.append((uv[0], 1 - uv[1]))
                row.append(lookup[key])
            self.tri += [row[0], row[2], row[1]]          # Godot winds the other way
        src = np.array(source)
        self.v.append(q[src]); self.b.append(order[src]); self.w.append(top[src])
        for k, d in deltas.items():
            e = d[src]
            hit = np.nonzero(np.abs(e).max(1) > 2e-5)[0]
            i, dd = self.shapes.setdefault(k, ([], []))
            i.append(hit + self.count); dd.append(e[hit])
        self.count += len(source)
        print("  ", o.name, nv, "->", len(source), "vertices, dropped", dropped, "triangles")

    def save(self, name, origin):
        turn = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1).astype("<f4")      # Blender is Z up and faces -Y, the game is Y up and faces +Z
        v = turn((np.concatenate(self.v) - np.array(origin)) * SCALE)
        head = {"vertices": self.count, "indices": len(self.tri), "shapes": {}}
        blob = [v.tobytes(), turn(np.array(self.n)).tobytes(), np.array(self.uv, "<f4").tobytes(), np.concatenate(self.b).astype("<i4").tobytes(),
                np.concatenate(self.w).astype("<f4").tobytes(), np.array(self.tri, "<i4").tobytes()]
        for k, (i, d) in self.shapes.items():
            i, d = np.concatenate(i).astype("<i4"), turn(np.concatenate(d) * SCALE)
            head["shapes"][k] = len(i)
            blob += [i.tobytes(), d.tobytes()]
        with open(os.path.join(OUT, name + ".json"), "w") as f: json.dump(head, f)
        with open(os.path.join(OUT, name + ".bin"), "wb") as f: f.write(b"".join(blob))
        print(name, self.count, "vertices", len(self.tri) // 3, "triangles", len(self.shapes), "shapes, height", v[:, 1].min().round(2), v[:, 1].max().round(2))

def main(g):
    word = {"m": "Male", "f": "Female"}[g]
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    bones = {b.name.split(":")[-1]: rig.matrix_world @ b.head_local for b in rig.data.bones}
    tips = {b.name.split(":")[-1]: rig.matrix_world @ b.tail_local for b in rig.data.bones}
    hips = bones["Hips"].copy()
    origin = Vector((hips.x, hips.y, 0))
    bend, elbows = {}, {}
    for side, sign, a, f in (("Left", 1, ARM_L, FORE_L), ("Right", -1, ARM_R, FORE_R)):
        shoulder, elbow, hand = bones[side + "Arm"], bones[side + "ForeArm"], tips[side + "Hand"]
        hang = lambda u, v: math.atan2(abs(v.x - u.x), u.z - v.z)
        upper = about(shoulder, sign * (hang(shoulder, elbow) - UPPER))
        lower = about(upper @ elbow, sign * (hang(elbow, hand) - LOWER)) @ Matrix.Translation(upper @ elbow - elbow)
        bend[a], bend[f], elbows[f] = upper, lower, upper @ elbow
    f = FACE[g]
    mid = lambda i, k: (f[k][0][i] + f[k][1][i]) / 2
    y = f["front"][1] - 0.09
    rest = [hips, bones["Spine"], bones["Head"], (f["brows"][1][0], y, f["brows"][1][1]), (f["brows"][0][0], y, f["brows"][0][1]), (0, y, mid(1, "eyes")), (f["mouth"][0], y, f["mouth"][1]),
            bones["LeftArm"], elbows[FORE_L], bones["RightArm"], elbows[FORE_R], bones["LeftUpLeg"], bones["LeftLeg"], bones["RightUpLeg"], bones["RightLeg"], (f["mouth"][0], y, f["mouth"][1])]
    rest = [[round((q[0] - origin.x) * SCALE, 4), round(q[2] * SCALE, 4), round(-(q[1] - origin.y) * SCALE, 4)] for q in map(Vector, rest)]
    with open(os.path.join(OUT, g + "_rest.json"), "w") as h: json.dump(rest, h)
    skins = [pixels("%s texture | %s" % (word, s), 1024) for s in SKINS]
    for i, s in enumerate(skins): save_png(s, os.path.join(OUT, "%s_skin%d.png" % (g, i)))
    obj = bpy.data.objects
    if g == "m":
        whole = Part()
        whole.add(obj["Male_Approved_Base_Rigged"], g, bend)
        whole.save("m_cap", origin)
        linear = [(1.0, 0.4919, 0.2633), (0.9551, 0.4064, 0.1873), (0.4919, 0.1549, 0.0432), (0.196, 0.0451, 0.0134)]     # the file's own scalp colours
        bare = flat_texel(skins, [srgb(c) for c in linear])
        # Splinters of the original hairdo are still on the face mesh. Pieces that are all hair are left out, the skin
        # behind them shows. Pieces that are partly hair are painted over. The eyebrows run along these lines (x, z).
        lines = [[(-0.1325, 1.293), (-0.105, 1.304), (-0.035, 1.262)], [(0.0225, 1.262), (0.092, 1.304), (0.1275, 1.289)]]
        def near(x, z):
            best = 9.0
            for l in lines:
                for (ax, az), (bx, bz) in zip(l, l[1:]):
                    t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2)))
                    best = min(best, math.hypot(x - ax - t * (bx - ax), z - az - t * (bz - az)))
            return best
        def splinter(p, uv):
            c = p.mean(0, keepdims=True)
            if c[0, 2] < 1.0: return 0
            if c[0, 1] < f["front"][0] + 0.02:
                if near(c[0, 0], c[0, 2]) < 0.0185: return 0
                if c[0, 2] < 1.278 and any(zone(c, e, [v * 1.12 for v in f["eye"]], 0.01)[0] > 0 for e in f["eyes"]): return 0
                if zone(c, f["mouth"], [v * 1.4 for v in f["lips"]], 0.01)[0] > 0: return 0
            mu = (sum(q[0] for q in uv) / 3, sum(q[1] for q in uv) / 3)
            dark = 0
            for q in list(uv) + [mu] + [((q[0] + mu[0]) / 2, (q[1] + mu[1]) / 2) for q in uv]:
                t = skins[0][min(1023, int(q[1] % 1 * 1024)), min(1023, int(q[0] % 1 * 1024))]
                dark += int(t[0]) + int(t[1]) + int(t[2]) < 400
            return 1 if dark >= 5 else 2 if dark else 0
        base = Part()
        base.bare = bare
        # The back of the scalp belongs to the hair, as a short cut that reaches the neck.
        scalp = next(o for o in obj if o.name.startswith("Scalp fill"))
        cropped = lambda p, uv: p[:, 1].mean() > -0.105 and p[:, 2].mean() > 1.165
        base.add(next(o for o in obj if o.name.startswith("Forehead fill")), g, bend, uv_point=bare)
        base.add(scalp, g, bend, uv_point=bare, drop=lambda p, uv: int(cropped(p, uv)))
        base.add(obj["Skin_Body"], g, bend, drop=splinter)
        for n in ("Tank", "Shorts", "Shoes", "Wristbands"): base.add(obj[n], g, bend)
        base.save("m_base", origin)
    else:
        base = Part()
        base.add(obj["Female_Standard_Base"], g, bend)
        base.save("f_base", origin)
    for o in sorted((o for o in obj if re.match(r"Hair_\d\d_", o.name)), key=lambda o: o.name):
        i = int(o.name[5:7])
        image = next(n.image for n in o.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
        tex = pixels(image.name, 512)
        save_png(tex, os.path.join(OUT, "%s_hair%02d.png" % (g, i)))
        h = Part()
        h.add(o, g, bend)
        lit = tex.reshape(-1, 3)[tex.reshape(-1, 3).sum(1) > 60]
        for u in obj:
            if u.name.startswith("Hair_Underlayer"): h.add(u, g, bend, uv_point=flat_texel([tex], [np.median(lit, 0) / 255 * 0.7]))
        if g == "m": h.add(scalp, g, bend, uv_point=flat_texel([tex], [np.median(lit, 0) / 255 * 0.85]), drop=lambda p, uv: int(not cropped(p, uv)))
        h.save("%s_hair%02d" % (g, i), origin)
        bpy.data.images.remove(image)

G = "f" if "emale" in os.path.basename(bpy.data.filepath) else "m"
log = open(os.path.join(OUT, G + "_log.txt"), "w")
sys.stdout = log
try:
    main(G)
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
