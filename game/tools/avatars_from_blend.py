"""Step 1 of 2: reads Crazy_Llama_Male_Avatar_Studio_Closed_Lips_V2.blend and
Crazy_Llama_Female_Avatar_Integrated_Lips_V3.blend (never saves them) and writes raw parts and textures.
blender --background --factory-startup --disable-autoexec FILE.blend --python avatars_from_blend.py -- OUTPUT_FOLDER
Run it once per file with the same folder. Step 2 is make_avatars.gd."""
import bpy, json, math, os, re, sys, time
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

OUT = sys.argv[sys.argv.index("--") + 1]
SCALE = 1.06            # the models are 1.6 m tall, the game expects about 1.7
# Bone order of Rig.B in scripts/view/rig.gd
HIPS, CHEST, HEAD, BROW_L, BROW_R, EYES, MOUTH, ARM_L, FORE_L, ARM_R, FORE_R, LEG_L, SHIN_L, LEG_R, SHIN_R, SMILE, LID = range(17)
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

# New eyebrows and noses, because the ones in the files hardly differ from each other. Eyebrows: from the nose outwards,
# distance from the middle, height, thickness. "up" moves all of them.
BROWS = {"m": {"up": 0.0, "bulge": 0.0085, "styles": [
            [(.029, 1.288, .012), (.059, 1.302, .018), (.095, 1.309, .018), (.128, 1.293, .005)],
            [(.027, 1.300, .017), (.060, 1.301, .018), (.095, 1.302, .017), (.128, 1.300, .010)],
            [(.030, 1.288, .011), (.058, 1.313, .014), (.092, 1.323, .013), (.130, 1.293, .004)],
            [(.017, 1.261, .022), (.055, 1.289, .029), (.098, 1.322, .027), (.137, 1.331, .005)],
            [(.036, 1.302, .008), (.062, 1.311, .010), (.092, 1.311, .009), (.121, 1.298, .004)],
            None]},
         "f": {"up": 0.0105, "bulge": 0.006, "styles": [
            [(.036, 1.400, .007), (.076, 1.418, .012), (.116, 1.424, .012), (.147, 1.406, .003)],
            [(.034, 1.412, .012), (.073, 1.415, .013), (.112, 1.416, .012), (.146, 1.412, .006)],
            [(.034, 1.398, .008), (.070, 1.434, .011), (.108, 1.448, .010), (.149, 1.411, .003)],
            [(.024, 1.372, .015), (.070, 1.402, .021), (.117, 1.441, .019), (.154, 1.449, .004)],
            [(.044, 1.417, .006), (.075, 1.427, .008), (.108, 1.427, .007), (.138, 1.413, .003)],
            None]}}
# Playful: one eyebrow up, the other one down.
BROWS["m"]["styles"][5] = [[(.027, 1.272, .015), (.060, 1.283, .018), (.095, 1.293, .017), (.128, 1.289, .006)], [(.030, 1.309, .012), (.060, 1.330, .017), (.094, 1.338, .016), (.131, 1.309, .005)]]
BROWS["f"]["styles"][5] = [[(.034, 1.384, .009), (.075, 1.400, .012), (.115, 1.411, .012), (.146, 1.406, .004)], [(.036, 1.408, .008), (.072, 1.436, .012), (.110, 1.449, .011), (.149, 1.416, .003)]]
# Noses: centre x, z, size of the patch, and per style how wide its colour spreads and the hills on it: x, z from the centre,
# width, height, how far out, how far up. Bold on purpose: they must be told apart from the front, on a phone.
NOSES = {"m": {"at": (-0.004, 1.197), "half": (0.041, 0.040), "styles": [
            (1.0, [(0, -.001, .0205, .0160, .0205, 0)]),
            (1.05, [(0, .002, .0185, .0175, .044, 0)]),
            (1.75, [(0, -.003, .021, .013, .028, 0), (-.024, -.005, .012, .011, .025, 0), (.024, -.005, .012, .011, .025, 0)]),
            (0.5, [(0, .001, .008, .007, .010, 0)]),
            (0.8, [(0, -.007, .013, .010, .042, -.004), (0, .006, .0085, .013, .034, 0), (0, .022, .008, .013, .024, 0)]),
            (0.95, [(0, .006, .0145, .011, .043, .015), (0, -.006, .016, .006, .016, .008)])]},
         "f": {"at": (0.0, 1.303), "half": (0.032, 0.032), "styles": [
            (1.0, [(0, 0, .013, .010, .016, 0)]),
            (1.05, [(0, .001, .0140, .0135, .034, 0)]),
            (1.7, [(0, -.003, .016, .010, .021, 0), (-.0185, -.004, .0092, .0085, .019, 0), (.0185, -.004, .0092, .0085, .019, 0)]),
            (0.5, [(0, .001, .0062, .0055, .007, 0)]),
            (0.8, [(0, -.005, .010, .008, .032, -.003), (0, .005, .0065, .010, .026, 0), (0, .017, .006, .010, .017, 0)]),
            (0.95, [(0, .005, .0115, .009, .033, .012), (0, -.005, .0125, .005, .012, .006)])]}}
# The closed lips of the files, measured along their painted line: middle x, z, half the width, how far the corners sit
# higher, thickness, and per style: width, slope to the character's left, corners, thickness, fullness of the lips.
# The mouth is made here because in the files it sits on a patch of skin in another colour, and because it must open.
MOUTHS = {"m": {"at": (0.0, 1.1458), "half": 0.0585, "line": 0.0042, "styles": [
            (1.0, 0, .0085, 1.0, 1.0), (0.86, 0, 0.0, 0.66, 0.75), (1.28, 0, .0050, 1.0, 1.0), (1.05, 0, .0175, 1.0, 1.0), (0.95, .0200, .0075, 1.0, 1.0), (0.84, 0, .0010, 1.45, 2.0)]},
          "f": {"at": (-0.0018, 1.2531), "half": 0.0460, "line": 0.0036, "styles": [
            (1.0, 0, .0060, 1.0, 1.1), (0.86, 0, 0.0, 0.66, 0.8), (1.26, 0, .0022, 1.0, 1.1), (1.03, 0, .0112, 1.0, 1.1), (0.96, .0140, .0040, 1.0, 1.1), (0.84, 0, .0010, 1.5, 2.2)]}}
# Rows of the mouth from top to bottom: height in the texture, and how far each goes down when it opens. Closed, rows 3 to 6
# lie on one line, so that teeth and tongue have no room.
MOUTH_ROWS = [(248, 0), (236, 0), (224, 0), (196, 0), (156, 0.30), (146, 0.62), (108, 1), (80, 1), (68, 0.92), (56, 0.55)]
# Where the eyebrows of the files run (x, z). They are cut out.
OLD_BROWS = {"m": [[(-0.1325, 1.293), (-0.105, 1.304), (-0.035, 1.262)], [(0.0225, 1.262), (0.092, 1.304), (0.1275, 1.289)]],
             "f": [[(-0.1475, 1.415), (-0.125, 1.4265), (-0.0825, 1.41), (-0.0375, 1.3775)], [(0.0175, 1.386), (0.043, 1.421), (0.065, 1.450), (0.10, 1.455), (0.129, 1.434)]]}
# How far the male's nape may reach from the middle of the neck: height -> metres at these angles from the front.
NAPE_TURNS = (70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 170, 180)
NAPE = {
    1.085: (0.000, 0.000, 0.010, 0.015, 0.025, 0.035, 0.045, 0.055, 0.062, 0.064, 0.067, 0.070),
    1.100: (0.080, 0.070, 0.062, 0.053, 0.048, 0.048, 0.057, 0.067, 0.076, 0.082, 0.086, 0.088),
    1.120: (0.118, 0.112, 0.106, 0.101, 0.101, 0.100, 0.102, 0.106, 0.110, 0.114, 0.117, 0.118),
    1.140: (0.132, 0.126, 0.122, 0.121, 0.123, 0.124, 0.127, 0.131, 0.136, 0.140, 0.142, 0.143),
    1.160: (0.142, 0.135, 0.132, 0.132, 0.134, 0.140, 0.147, 0.155, 0.160, 0.163, 0.165, 0.166),
    1.180: (0.300,) * 12,
}
# Where short hair ends on the head, all the way round: degrees from the front, height. Used for the layer below every hairdo.
HAIRLINE = {"m": [(0, 1.415), (40, 1.400), (56, 1.360), (66, 1.300), (72, 1.240), (78, 1.196), (84, 1.196), (90, 1.230), (97, 1.250), (106, 1.235), (115, 1.190), (130, 1.160), (155, 1.146), (180, 1.142)],
            "f": [(0, 1.545), (40, 1.520), (54, 1.470), (65, 1.420), (75, 1.398), (85, 1.400), (97, 1.398), (107, 1.370), (116, 1.318), (130, 1.282), (155, 1.266), (180, 1.260)]}
def hairline(g, deg):
    """Its height, rounded: a hairline has no corners."""
    line = HAIRLINE[g]
    at = (abs(deg) + np.arange(-9, 9.1, 1.5) + 180) % 360 - 180
    share = np.exp(-(np.arange(-9, 9.1, 1.5) / 4.5) ** 2)
    return float((np.interp(np.abs(at), [p[0] for p in line], [p[1] for p in line]) * share).sum() / share.sum())

BAND = 256              # rows below the original texture for skin, nose, eyebrows and mouth
STRIP = 512             # the same and a second band for eyes, eyelids and the plaster
# The eyes are made here: in the files they are torn at the edges and painted with the shadows of hair and eyebrows.
# lash: thickness, wing at the outer corner. iris: radius, how far towards the nose. Per style: half the width, height above and
# below the middle, how high the outer corner sits, slant of the upper lid, pointedness (0.5 round, more is pointed).
EYES_NEW = {"m": {"lash": (0.0078, 0.003), "iris": (0.0320, 0.004), "colour": [(52, 24, 14), (128, 62, 28), (196, 112, 52)], "hair": (40, 21, 16), "styles": [
                (.0490, .0385, .0430, .03, .07, .50), (.0500, .0490, .0470, .00, .00, .50), (.0530, .0350, .0350, .10, .04, .72),
                (.0510, .0310, .0420, .04, .30, .55), (.0500, .0290, .0410, -.04, -.10, .46), (.0510, .0390, .0370, .26, .08, .60)]},
            "f": {"lash": (0.0115, 0.013), "iris": (0.0345, 0.003), "colour": [(70, 36, 10), (168, 100, 24), (236, 172, 66)], "hair": (24, 15, 15), "styles": [
                (.0525, .0395, .0405, .12, .03, .54), (.0520, .0500, .0480, .05, .00, .50), (.0560, .0360, .0340, .18, .04, .72),
                (.0530, .0290, .0360, .12, .22, .58), (.0520, .0340, .0410, .02, -.08, .48), (.0540, .0410, .0360, .30, .08, .60)]}}
LID_ROWS = (0.0, 0.2, 0.4, 0.6, 0.8, 1.0)        # how far each row of the eyelid goes down with the lashes
# Spots that are not plain skin: the plaster of the man, the scratch of the woman. x, z, radius
SPOTS = {"m": [(-0.112, 1.172, 0.040)], "f": [(-0.105, 1.277, 0.022)]}
PLASTER = {"m": (-0.1050, 1.1800, 0.0205, 0.0088, 0.62)}      # x, z, half length, half width, tilt

def world(o):
    """Hidden objects have no valid world matrix, so it is worked out here."""
    m = o.matrix_basis.copy()
    return world(o.parent) @ o.matrix_parent_inverse @ m if o.parent else m

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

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
    high, wide = a.shape[:2]
    im = bpy.data.images.new("out", wide, high)
    full = np.ones((high, wide, 4), dtype=np.float32)
    full[:, :, :3] = a / 255.0
    im.pixels.foreach_set(full.ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)

HAIR_BAND = 64          # rows below the texture of every hairdo, for the short hair under the locks

def hair_band(o, tex):
    """Strands in the colour that the locks show on the outside. The textures also hold dark gaps that are never seen."""
    me = o.data
    me.calc_loop_triangles()
    uvs = me.uv_layers.active.data
    M = world(o)
    p = np.array([M @ v.co for v in me.vertices])
    mid = (p.min(0) + p.max(0)) / 2
    seen = []
    for t in me.loop_triangles:
        q, n = p[list(t.vertices)].mean(0), M.to_3x3() @ t.normal
        if n.dot(Vector(q - mid)) < 0.5 * n.length * np.linalg.norm(q - mid): continue
        u, v = np.mean([tuple(uvs[l].uv) for l in t.loops], 0) % 1.0
        seen.append((t.area, *tex[int(v * 511), int(u * 511)]))
    seen = np.array(seen, float)
    light = seen[:, 1:].sum(1)
    keep = light >= np.percentile(light, 35)
    colour = np.average(seen[keep, 1:], axis=0, weights=seen[keep, 0])
    print("   hair colour", colour.astype(int).tolist())
    rng = np.random.default_rng(5)
    streak = np.convolve(rng.random(512 + 8), np.ones(9) / 9, "valid") * 0.8 + np.convolve(rng.random(512 + 32), np.ones(33) / 33, "valid") * 1.2
    streak = (streak - streak.mean()) * 0.38
    fade = np.linspace(0.84, 0.98, HAIR_BAND)[:, None]
    band = np.clip(colour * (fade * (1 + streak[None]))[..., None], 0, 255).astype(np.uint8)
    return np.concatenate([band, tex])

def atlas(uv):
    """From the original texture to the one with the strip below it."""
    return (uv[0], (uv[1] % 1.0 * 1024 + STRIP) / (1024 + STRIP))

def relax(value, weight, stiff, tight):
    """The smoothest sheet through the known values, by conjugate gradients. Edges are free."""
    def lap(x):
        y = np.zeros_like(x)
        d = x[1:] - x[:-1]
        y[:-1] += d; y[1:] -= d
        d = x[:, 1:] - x[:, :-1]
        y[:, :-1] += d; y[:, 1:] -= d
        return y
    A = lambda x: stiff * lap(lap(x)) - tight * lap(x) + weight * x + 1e-7 * x
    x = np.broadcast_to((value * weight).sum((0, 1)) / max(1e-9, weight.sum()), value.shape).copy()
    r = weight * value - A(x)
    p, rr = r.copy(), (r * r).sum((0, 1))
    first = rr.max()
    for k in range(6000):
        q = A(p)
        step = rr / np.maximum(1e-30, (p * q).sum((0, 1)))
        x += p * step
        r -= q * step
        new = (r * r).sum((0, 1))
        if new.max() < first * 1e-14: break
        p = r + p * (new / np.maximum(1e-30, rr))
        rr = new
    return x

class Face:
    """A smooth skin under the painted face. Hair, eyebrows and nose are cut out of the original, the shell fills the gaps
    with the shape and colour of the skin around them, and new eyebrows and noses go on top."""
    # Below FLOOR (row 5) the chin turns into the neck: the shell is known there, but only shown under the lips.
    NU, NV, TH, LOW, FLOOR, HIGH = 61, 66, math.radians(84), math.radians(-63.1667), math.radians(-52), math.radians(82)

    def __init__(self, o, g, skins, guides=()):
        self.g, self.f, self.skins = g, FACE[g], skins
        me = o.data
        me.calc_loop_triangles()
        M = np.array(world(o))
        co = np.empty(len(me.vertices) * 3)
        me.shape_keys.key_blocks[0].data.foreach_get("co", co)
        self.p = co.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
        self.tris = [tuple(t.vertices) for t in me.loop_triangles]
        uvs = me.uv_layers.active.data
        self.tuv = np.array([[tuple(uvs[l].uv) for l in t.loops] for t in me.loop_triangles])
        self.lip = [" lip " in me.materials[t.material_index].name for t in me.loop_triangles]     # painted in a texture of its own
        self.uv_ok = [not me.materials[t.material_index].name.startswith("Scalp") for t in me.loop_triangles]
        zmid = np.mean([e[1] for e in self.f["eyes"]]) + 0.04
        tip = min(q[1] for q in self.p if self.in_nose(q[0], q[2]))
        self.c = Vector((0.0, tip + 0.165, zmid))
        self.lines = OLD_BROWS[g]
        self.tree = BVHTree.FromPolygons([Vector(q) for q in self.p], self.tris)
        for step in (lambda: self.solve(guides), self.cut, self.crumbs, self.refit, self.tint, self.repaint, self.clear):
            start = time.time()
            step()
            print("   ", round(time.time() - start, 1), "s")
        # The eyes of the files sit askew (hers by 12 mm). The new ones are level and equally far from the middle.
        (ax, az), (bx, bz) = self.f["eyes"]
        self.f = dict(self.f, eyes=[((ax - bx) / 2, (az + bz) / 2), ((bx - ax) / 2, (az + bz) / 2)])

    def near(self, x, z):
        best = 9.0
        for l in self.lines:
            for (ax, az), (bx, bz) in zip(l, l[1:]):
                t = max(0.0, min(1.0, ((x - ax) * (bx - ax) + (z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2)))
                best = min(best, math.hypot(x - ax - t * (bx - ax), z - az - t * (bz - az)))
        return best

    def in_eye(self, x, z, k=1.0):
        e = self.f["eye"]
        # The white reaches a little lower than the ellipse.
        return any(((x - cx) / (e[0] * k)) ** 2 + ((z - cz) / (e[1] * k * (1.13 if z < cz else 1.0))) ** 2 < 1 for cx, cz in self.f["eyes"])

    def in_mouth(self, x, z, k=1.45):
        l, m = self.f["lips"], self.f["mouth"]
        return ((x - m[0]) / (l[0] * k)) ** 2 + ((z - m[1]) / (l[1] * k)) ** 2 < 1

    def in_nose(self, x, z, k=1.0):
        n = NOSES[self.g]
        return ((x - n["at"][0]) / (n["half"][0] * k)) ** 2 + ((z - n["at"][1]) / (n["half"][1] * k)) ** 2 < 1

    def texel(self, uv, i=0):
        s = self.skins[i]
        return s[min(1023, int(uv[1] % 1 * 1024)), min(1023, int(uv[0] % 1 * 1024))].astype(int)

    def is_skin(self, c):
        return c.sum() > 455 and c[0] - c[2] > 28 and c[0] > 185

    def direction(self, th, ph):
        return Vector((math.sin(th) * math.cos(ph), -math.cos(th) * math.cos(ph), math.sin(ph)))

    def hits(self, tree, d, far=0.45):
        out, at = [], 0.02
        for _ in range(24):
            q, n, i, l = tree.ray_cast(self.c + d * at, d, far - at)
            if q is None: break
            at += l
            out.append((at, i, q))
            at += 1e-4
        return out

    def colour_at(self, i, q):
        a, b, c = (Vector(self.p[k]) for k in self.tris[i])
        n = (b - a).cross(c - a)
        w = [(b - q).cross(c - q).dot(n), (c - q).cross(a - q).dot(n), (a - q).cross(b - q).dot(n)]
        t = sum(w) or 1.0
        return sum(np.array(self.tuv[i][k]) * (w[k] / t) for k in range(3))

    def solve(self, guides):
        """Radius and colour of the skin in every direction, fitted to what is certainly skin."""
        nu, nv = self.NU, self.NV
        n = nu * nv
        wr, r, wc, col = np.zeros(n), np.zeros(n), np.zeros(n), np.zeros((n, 3 * len(self.skins)))
        trees = []
        for o in guides:
            M = world(o)
            trees.append(BVHTree.FromPolygons([M @ v.co for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons]))
        for j in range(nv):
            for i in range(nu):
                d = self.direction(*self.angles(i, j))
                k = j * nu + i
                for at, t, q in reversed(self.hits(self.tree, d)):
                    if not self.uv_ok[t]: continue
                    x, z = q.x, q.z
                    if self.lip[t] and not self.in_nose(x, z, 1.15):
                        wr[k], r[k] = 0.3, at
                        break
                    if self.lip[t]: break
                    if self.in_eye(x, z, 1.22) or self.in_mouth(x, z, 1.5):      # flush with the skin, but not its colour
                        wr[k], r[k] = 0.1, at
                        break
                    uv = self.colour_at(t, q)
                    c = self.texel(uv)
                    if not self.is_skin(c): continue
                    if self.near(x, z) < 0.019: continue
                    if self.g == "m" and z > 1.287: continue        # hidden under the hair: uneven, and painted dark
                    if not self.in_nose(x, z, 1.15): wr[k], r[k] = 1.0, at
                    if self.spot(q): break
                    # Skin next to hair is painted orange. Above the eyes only the clear colour counts.
                    if z > self.f["eyes"][0][1] and (c.sum() < 545 or c[1] < 165): break
                    wc[k] = 1.0
                    col[k] = np.concatenate([self.texel(uv, m) for m in range(len(self.skins))])
                    break
                middle = self.c + d * 0.17
                if wr[k] == 0 and not self.in_nose(middle.x, middle.z, 1.1):
                    for t in trees:
                        h = self.hits(t, d)
                        if h: wr[k], r[k] = 0.25, h[-1][0]
        # Skin that lies far off its neighbours belongs to something else, such as an ear or the inside of the mouth.
        R = np.where(wr >= 1, r, np.nan).reshape(nv, nu)
        for j in range(nv):
            for i in range(nu):
                box = R[max(0, j - 3):j + 4, max(0, i - 3):i + 4]
                if not np.isnan(R[j, i]) and abs(R[j, i] - np.nanmedian(box)) > 0.012: wr[j * nu + i] = wc[j * nu + i] = 0
        self.r = relax(r.reshape(nv, nu, 1), wr.reshape(nv, nu, 1) * 4, 3.0, 0.0)[:, :, 0]
        usual = np.median(col[wc > 0], axis=0)
        self.col = relax(np.where(wc[:, None] > 0, col, usual).reshape(nv, nu, -1), np.where(wc > 0, 1.0, 0.004).reshape(nv, nu, 1), 3.0 if self.g == "m" else 0.15, 0.05)
        seen = wr >= 1
        print("shell", self.g, "centre", [round(v, 3) for v in self.c], "certain", int(seen.sum()), "of", n, "misfit", round(float(np.abs(self.r.ravel() - r)[seen].mean()), 5), "largest", round(float(np.abs(self.r.ravel() - r)[seen].max()), 5))

    def spot(self, q):
        return any(math.hypot(q.x - x, q.z - z) < r for x, z, r in SPOTS[self.g])

    def angles(self, i, j):
        return (i / (self.NU - 1) * 2 - 1) * self.TH, self.LOW + j / (self.NV - 1) * (self.HIGH - self.LOW)

    def cell(self, d):
        th, ph = math.atan2(d.x, -d.y), math.asin(max(-1, min(1, d.z)))
        return (th / self.TH + 1) / 2 * (self.NU - 1), (ph - self.LOW) / (self.HIGH - self.LOW) * (self.NV - 1)

    def sample(self, field, d):
        u, v = self.cell(d)
        h, w = field.shape[:2]
        u, v = min(max(u / (self.NU - 1), 0), 1) * (w - 1.001), min(max(v / (self.NV - 1), 0), 1) * (h - 1.001)
        i, j = int(u), int(v)
        a, b = u - i, v - j
        return (field[j, i] * (1 - a) + field[j, i + 1] * a) * (1 - b) + (field[j + 1, i] * (1 - a) + field[j + 1, i + 1] * a) * b

    def surface(self, x, z):
        """The point of the smooth skin at this place seen from the front."""
        tx, tz = x, z
        for _ in range(12):
            y = -math.sqrt(max(1e-4, 0.17 ** 2 - (tx - self.c.x) ** 2 - (tz - self.c.z) ** 2))
            d = Vector((tx - self.c.x, y, tz - self.c.z)).normalized()
            q = self.c + d * float(self.sample(self.r, d))
            tx += (x - q.x) * 0.8
            tz += (z - q.z) * 0.8
        return q

    def out(self, x, z):
        e = 0.006
        n = (self.surface(x + e, z) - self.surface(x - e, z)).cross(self.surface(x, z + e) - self.surface(x, z - e))
        return n.normalized() if n.y < 0 else -n.normalized()

    def cut(self):
        self.dropped, self.dirty, self.hair = set(), set(), set()
        self.plain = {i for i, lip in enumerate(self.lip) if lip}        # these take the colour of the skin around them
        for i, t in enumerate(self.tris):
            c = self.p[list(t)].mean(0)
            if c[2] < self.f["mouth"][1] - 0.09: continue
            d = Vector(c) - self.c
            u, v = self.cell(d.normalized())
            outside = not (0.5 < u < self.NU - 1.5 and 5 < v)
            if outside and self.g == "f": continue
            depth = d.length - float(self.sample(self.r, d.normalized())) if v < self.NV - 1 else 0.0
            x, z = c[0], c[2]
            uv = self.tuv[i]
            m = uv.mean(0)
            dark = sum(not self.is_skin(self.texel(q)) for q in [m] + [(q + m) / 2 for q in uv] + list(uv))
            eye, mouth = self.in_eye(x, z, 1.12), self.in_mouth(x, z)
            if self.lip[i]: dark = 0
            brow = self.near(x, z)
            gone = False
            if not outside and (self.lip[i] or mouth and depth > -0.03):       # the colour of the skin around it, and below the lips only the shell
                self.plain.add(i)
                gone = (self.in_mouth(x, z, 1.25) or self.in_nose(x, z, 1.22)) and all(self.cell((Vector(self.p[k]) - self.c).normalized())[1] > 1.5 for k in t)
                if gone: self.dropped.add(i)
                continue
            if outside: gone = z > 1.06 and (dark if z > 1.12 else sum(self.texel(q).sum() < 420 for q in [m] + [(q + m) / 2 for q in uv] + list(uv))) >= 4
            elif self.g == "m" and dark >= 4 and not eye and not mouth: gone = True
            elif depth < -0.03: pass                                                  # inside the head
            elif self.in_nose(x, z, 1.22) and not eye: gone = True
            elif brow < 0.021 and (dark >= 4 or depth > 0.0035) and (not self.in_eye(x, z, 0.98) or depth > 0.004): gone = True
            elif self.g == "m" and eye and (z > (1.244 if abs(x) < 0.055 else 1.26) or not dark) and not self.in_eye(x, z, 1.0): gone = True
            elif self.g == "m" and not eye and not mouth:
                # The whole forehead, and the skin between and around the eyes.
                if c[1] < -0.12 and (z > 1.285 or (z > 1.2 and abs(x) < 0.05) or (z > 1.268 and not self.in_eye(x, z, 1.25))): gone = True
                elif dark >= 4 or (depth > 0.006 and z > 1.2 and abs(x) < 0.12): gone = True
            if gone:
                self.dropped.add(i)
                # What the cap version keeps: everything dark that is not an eyebrow or a lash.
                old_brow = brow < (0.021 if abs(x) < 0.04 else 0.032) and depth < 0.05 and 0.011 < abs(x) < 0.128
                if dark >= 4 and not outside and not eye and not old_brow or outside and dark >= 4: self.hair.add(i)
            elif dark and not mouth and z > 1.1 and (brow < 0.026 if self.g == "f" else True): self.dirty.add(i)

    def tuck(self, p):
        """Corners of kept triangles that reach under the new nose are pushed in behind it."""
        p = p.copy()
        for k, q in enumerate(p):
            if q[1] > self.c.y - 0.05 or not (self.in_nose(q[0], q[2], 0.95) or self.in_mouth(q[0], q[2], 1.2)): continue
            d = Vector(q) - self.c
            r = float(self.sample(self.r, d.normalized())) - 0.006
            if d.length > r: p[k] = self.c + d.normalized() * r
        return p

    def clear(self):
        """The painted front of the face goes, from ear to ear. Only the shell with the new eyes, nose, mouth and eyebrows is left."""
        before = len(self.dropped)
        for i, t in enumerate(self.tris):
            if i in self.dropped: continue
            d = Vector(self.p[list(t)].mean(0)) - self.c
            l = d.length
            d.normalize()
            th, ph = math.atan2(d.x, -d.y), math.asin(d.z)
            if abs(th) > math.radians(63) or not self.LOW + (0.06 if self.g == "m" else 0.13) < ph < math.radians(66): continue
            if l < float(self.sample(self.r, d)) + 0.02: self.dropped.add(i)
        # The skin that stays beside it takes the same colours, as far as the ears.
        for i, t in enumerate(self.tris):
            if i in self.dropped or i in self.plain or not self.uv_ok[i]: continue
            d = Vector(self.p[list(t)].mean(0)) - self.c
            l = d.length
            d.normalize()
            if abs(math.atan2(d.x, -d.y)) > math.radians(79) or not self.LOW < math.asin(d.z) < math.radians(45): continue
            uv = self.tuv[i]
            if abs(l - float(self.sample(self.r, d))) < 0.012 and all(self.texel(q).sum() > 400 for q in [uv.mean(0)] + list(uv)): self.plain.add(i)
        print("front cleared of", len(self.dropped) - before, "triangles")

    def iron(self, p):
        """The skin around the lips is creased in the files. Cheeks, jaw and chin are laid on the smooth shell: new places,
        normals of the shell and how much of them counts (0..1)."""
        out, normals, share = p.copy(), np.zeros_like(p), np.zeros(len(p))
        top = self.f["eyes"][0][1] + 0.12
        for k, q in enumerate(p):
            if q[1] > self.c.y + 0.03 or q[2] > top or q[2] < self.f["mouth"][1] - 0.10: continue
            d = Vector(q) - self.c
            l = d.length
            d.normalize()
            th, ph = math.atan2(d.x, -d.y), math.asin(d.z)
            if ph < self.LOW: continue
            far = abs(l - float(self.sample(self.r, d)))
            w = (1 - smooth(0.010, 0.022, np.array(far))) * (1 - smooth(1.16, 1.36, np.array(abs(th)))) * smooth(self.LOW, self.LOW + 0.10, np.array(ph))
            w = float(w)
            if w <= 0: continue
            e = 0.03
            at = lambda a, b: (lambda v: v * float(self.sample(self.r, v)))(self.direction(a, b))
            n = (at(th + e, ph) - at(th - e, ph)).cross(at(th, ph + e) - at(th, ph - e)).normalized()
            normals[k] = n if n.dot(d) > 0 else -n
            out[k] = np.array(self.c + d * (l + (float(self.sample(self.r, d)) - l) * w))
            share[k] = w
        return out, normals, share

    def crumbs(self):
        """Scraps of hair that hung on to an eyebrow are cut out with it."""
        lead = {}
        def find(a):
            while lead.setdefault(a, a) != a: a = lead[a]
            return a
        spot = lambda k: tuple(np.round(self.p[k], 4))
        for i in self.hair:
            a, b, c = (find(spot(k)) for k in self.tris[i])
            lead[b] = a
            lead[find(c)] = a
        size = {}
        for i in self.hair: size.setdefault(find(spot(self.tris[i][0])), []).append(i)
        small = [i for g in size.values() if len(g) < 40 for i in g]
        self.hair -= set(small)
        print("pieces of hair", sorted(map(len, size.values()))[-12:], "crumbs", len(small))

    def refit(self):
        """Forehead and temples of the man continue the skin that stays without a step."""
        if self.g != "m": return
        kept = [i for i in range(len(self.tris)) if i not in self.dropped]
        tree = BVHTree.FromPolygons([Vector(q) for q in self.p], [self.tris[i] for i in kept])
        r, w = self.r.copy(), np.full(self.r.shape, 0.01)
        for j in range(self.NV):
            for i in range(self.NU):
                d = self.direction(*self.angles(i, j))
                for at, t, q in self.hits(tree, d):
                    if abs(at - self.r[j, i]) > 0.012 or self.in_eye(q.x, q.z, 1.1) or self.in_mouth(q.x, q.z, 1.3): continue
                    if self.is_skin(self.texel(self.colour_at(kept[t], q))): r[j, i], w[j, i] = at, 2.0
        new = relax(r[..., None], w[..., None], 1.0, 0.0)[:, :, 0]
        print("refit", int((w > 1).sum()), "largest change", float(np.abs(new - self.r).max().round(4)))
        high = np.array([[(self.c + self.direction(*self.angles(i, j)) * float(self.r[j, i])).z for i in range(self.NU)] for j in range(self.NV)])
        share = smooth(1.245, 1.272, high)          # the surroundings of the eyes stay as they are
        self.r = self.r * (1 - share) + new * share

    def tint(self):
        """The colour of the shell once more, twice as fine and only from the skin that stays: no edge may show between them."""
        n = 121
        kept = [i for i in range(len(self.tris)) if i not in self.dropped]
        tree = BVHTree.FromPolygons([Vector(q) for q in self.p], [self.tris[i] for i in kept])
        col, w = np.zeros((n, n, 3 * len(self.skins))), np.full((n, n, 1), 0.004)
        above = []
        for j in range(n):
            for i in range(n):
                d = self.direction(*self.angles(i / (n - 1) * (self.NU - 1), j / (n - 1) * (self.NV - 1)))
                col[j, i] = self.sample(self.col, d)
                if self.g == "m" and (self.c + d * 0.17).z > 1.245:      # painted with the shadows of the old hair
                    above.append((j, i))
                    continue
                r = float(self.sample(self.r, d))
                for at, t, q in reversed(self.hits(tree, d)):
                    if at > r + 0.02: continue
                    if at < r - 0.012 or self.in_eye(q.x, q.z, 1.02) or kept[t] in self.plain or self.spot(q): break
                    uv = self.colour_at(kept[t], q)
                    c = self.texel(uv)
                    high = q.z > self.f["eyes"][0][1]
                    if c[0] - c[2] < 25 or c.sum() < (400 if self.g == "f" else 545 if high else 520) or (self.g == "m" and high and c[1] < 165): break
                    col[j, i] = np.concatenate([self.texel(uv, m) for m in range(len(self.skins))])
                    w[j, i] = 1
                    break
        if above:                   # the same skin as the cheeks
            plain = np.median(col[w[:, :, 0] == 1], axis=0)
            print("forehead", plain.astype(int).tolist())
            plain = plain * np.tile([0.98, 0.925, 0.90], len(self.skins))      # it faces the light, which would bleach it
            for k in above: col[k], w[k] = plain, 0.03
        # Both halves of the face get the same colours, and a little rouge.
        flip = w[:, ::-1]
        col, w = (col * w + col[:, ::-1] * flip) / (w + flip), np.maximum(w, flip)
        self.col = relax(col, w, 1.0 if self.g == "f" else 2.0, 0.05)
        (ax, az), (bx, bz) = self.f["eyes"]
        for j in range(n):
            for i in range(n):
                d = self.direction(*self.angles(i / (n - 1) * (self.NU - 1), j / (n - 1) * (self.NV - 1)))
                q = self.c + d * float(self.sample(self.r, d))
                e = ((abs(q.x) - 0.098) / 0.030) ** 2 + ((q.z - (az + bz) / 2 + 0.070) / 0.020) ** 2
                self.col[j, i] *= 1 - math.exp(-e) * np.tile([0.0, 0.085, 0.075], len(self.skins))
        print("tint", int((w == 1).sum()), "of", n * n)

    def repaint(self):
        """Dark specks left on the kept triangles take the colour of the shell."""
        self.paint = [s.copy() for s in self.skins]
        count = 0
        for i in self.dirty:
            uv = self.tuv[i] % 1.0 * 1024
            x0, y0 = np.maximum(np.floor(uv.min(0)).astype(int) - 1, 0)
            x1, y1 = np.minimum(np.ceil(uv.max(0)).astype(int) + 2, 1024)
            if x1 - x0 > 300 or y1 - y0 > 300: continue
            X, Y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            a, b, c = uv
            den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(den) < 1e-9: continue
            wa = ((b[1] - c[1]) * (X - c[0]) + (c[0] - b[0]) * (Y - c[1])) / den
            wb = ((c[1] - a[1]) * (X - c[0]) + (a[0] - c[0]) * (Y - c[1])) / den
            soft = 1.5 / max(4.0, min(x1 - x0, y1 - y0))
            pa, pb, pc = (self.p[k] for k in self.tris[i])
            for yy, xx in zip(*np.nonzero((wa > -soft) & (wb > -soft) & (1 - wa - wb > -soft))):
                q = pa * wa[yy, xx] + pb * wb[yy, xx] + pc * (1 - wa[yy, xx] - wb[yy, xx])
                py, px = y0 + yy, x0 + xx
                under = self.g == "m" and q[2] < self.f["eyes"][0][1] - 0.036 and self.skins[0][py, px].astype(int).sum() < 450
                if self.in_eye(q[0], q[2], 1.13) and not under: continue
                if self.g == "f" and self.near(q[0], q[2]) > 0.024: continue
                if self.is_skin(self.skins[0][py, px].astype(int)) and self.skins[0][py, px].astype(int).sum() > 500: continue
                col = self.sample(self.col, (Vector(q) - self.c).normalized())
                for m in range(len(self.skins)): self.paint[m][py, px] = np.clip(col[m * 3:m * 3 + 3], 0, 255)
                count += 1
        print("cut", len(self.dropped), "triangles, cleaned", len(self.dirty), "with", count, "texels")

    def brush(self, i, change):
        """Runs over the dots of one triangle. change gets their places and colours (three numbers per skin) and returns new colours."""
        uv = self.tuv[i] % 1.0 * 1024
        x0, y0 = np.maximum(np.floor(uv.min(0)).astype(int) - 1, 0)
        x1, y1 = np.minimum(np.ceil(uv.max(0)).astype(int) + 2, 1024)
        if x1 - x0 > 300 or y1 - y0 > 300: return
        X, Y = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        a, b, c = uv
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-9: return
        wa = ((b[1] - c[1]) * (X - c[0]) + (c[0] - b[0]) * (Y - c[1])) / den
        wb = ((c[1] - a[1]) * (X - c[0]) + (a[0] - c[0]) * (Y - c[1])) / den
        soft = 1.5 / max(4.0, min(x1 - x0, y1 - y0))
        on = (wa > -soft) & (wb > -soft) & (1 - wa - wb > -soft)
        if not on.any(): return
        w = np.stack([wa[on], wb[on], 1 - wa[on] - wb[on]], 1)
        old = np.concatenate([s[y0:y1, x0:x1][on] for s in self.paint], 1).astype(float)
        new = np.clip(change(w @ self.p[list(self.tris[i])], old, w), 0, 255)
        for m, s in enumerate(self.paint): s[y0:y1, x0:x1][on] = new[:, m * 3:m * 3 + 3]

    def polish(self, bones):
        """Stains on the jaw, the edge between cheek and ear, and for her the rings on the elbows and the torn white of the heels."""
        count = [0, 0, 0]
        edge = math.radians(74)
        mids = self.p[np.array(self.tris)].mean(1)
        for i, t in enumerate(self.tris):
            if i in self.dropped or i in self.plain or not self.uv_ok[i] or mids[i][2] < self.f["mouth"][1] - 0.115: continue
            d = Vector(mids[i]) - self.c
            l = d.length
            d.normalize()
            th, ph = math.atan2(d.x, -d.y), math.asin(d.z)
            if abs(th) > math.radians(87) or ph < self.LOW - 0.12 or ph > math.radians(40): continue
            if abs(l - float(self.sample(self.r, d))) > 0.016: continue
            uv = self.tuv[i]
            dark = sum(not self.is_skin(self.texel(q)) for q in [uv.mean(0)] + [(q + uv.mean(0)) / 2 for q in uv] + list(uv))
            if dark > (3 if self.g == "f" else 1): continue
            corner = []
            for k in t:
                e = (Vector(self.p[k]) - self.c).normalized()
                a, b = math.atan2(e.x, -e.y), math.asin(max(-1, min(1, e.z)))
                corner.append(self.sample(self.col, self.direction(max(-edge, min(edge, a)), b)))
            corner = np.array(corner)
            def skin(q, old, w):
                turn = np.abs(np.arctan2(q[:, 0] - self.c.x, self.c.y - q[:, 1]))
                tilt = np.arcsin(np.clip((q[:, 2] - self.c.z) / np.linalg.norm(q - np.array(self.c), axis=1), -1, 1))
                share = ((1 - smooth(edge, math.radians(86), turn)) * smooth(self.LOW - 0.03, self.LOW + 0.16, tilt))[:, None]
                new = w @ corner
                speck = ((old[:, :3].sum(1) < new[:, :3].sum(1) * 0.86) | (old[:, 0] - old[:, 2] < (new[:, 0] - new[:, 2]) * 0.6))[:, None] & (turn < math.radians(82))[:, None]
                return old + (new - old) * np.maximum(share, speck)
            self.brush(i, skin)
            count[0] += 1
        if self.g == "f":
            for side in ("Left", "Right"):
                e = np.array(bones[side + "ForeArm"])
                near = np.nonzero(np.linalg.norm(mids - e, axis=1) < 0.085)[0]
                near = [i for i in near if self.is_skin(self.texel(self.tuv[i].mean(0)))]
                if near:
                    back = max(near, key=lambda i: self.p[list(self.tris[i])].mean(0)[1] - 3 * abs(mids[i][0] - e[0]))
                    ring = mids[back]
                    usual = [np.median([self.texel(self.tuv[i].mean(0), m) for i in near if np.linalg.norm(mids[i] - ring) > 0.03 and mids[i][1] > e[1]], 0) for m in range(len(self.skins))]
                    usual = np.concatenate(usual)
                    for i in near:
                        if np.linalg.norm(mids[i] - ring) > 0.055 or mids[i][1] < e[1]: continue
                        self.brush(i, lambda q, old, w: old + (usual - old) * (1 - smooth(0.026, 0.042, np.linalg.norm(q - ring, axis=1)))[:, None])
                        count[1] += 1
                    print("   elbow", e.round(3).tolist(), "ring", ring.round(3).tolist())
                foot = np.array(bones[side + "Foot"])
                heel = [i for i in range(len(self.tris)) if 0.03 < mids[i][2] < 0.14 and mids[i][1] > foot[1] - 0.02 and mids[i][0] * foot[0] > 0]
                red = [self.texel(self.tuv[i].mean(0)) for i in heel]
                red = np.median([c for c in red if c[0] > 130 and c[1] < 70], 0)
                for i in heel:
                    def dye(q, old, w):
                        white = (old[:, :3].max(1) - old[:, :3].min(1) < 110) & (q[:, 2] > 0.047) & (q[:, 2] < 0.130)
                        return np.where(white[:, None], np.tile(red, len(self.skins)), old)
                    self.brush(i, dye)
                    count[2] += 1
                print("   heel", len(heel), "red", red)
        print("polished", count)

    def textures(self):
        """The cleaned texture, with a strip below: the colours of the shell on the left, eyebrow hair on the right."""
        rng = np.random.default_rng(3)
        res = []
        U, V = np.meshgrid(np.linspace(0, self.col.shape[1] - 1.001, 512), np.linspace(0, self.col.shape[0] - 1.001, BAND))
        i, j = U.astype(int), V.astype(int)
        a, b = (U - i)[..., None], (V - j)[..., None]
        shell = (self.col[j, i] * (1 - a) + self.col[j, i + 1] * a) * (1 - b) + (self.col[j + 1, i] * (1 - a) + self.col[j + 1, i + 1] * a) * b
        hair = np.repeat(rng.random((BAND, 1)), 512, 1)
        for k in range(1, 512): hair[:, k] = np.roll(hair[:, k - 1], 1 if k % 5 == 0 else 0) * 0.93 + rng.random(BAND) * 0.07
        base = np.array([62, 32, 21]) if self.g == "m" else np.array([92, 55, 38])
        for m in range(len(self.skins)):
            strip = np.zeros((STRIP, 1024, 3))
            strip[:BAND, :512] = shell[..., m * 3:m * 3 + 3]
            strip[BAND:] = shell[..., m * 3:m * 3 + 3].mean((0, 1))
            strip[:BAND, 512:] = base * (0.72 + 0.55 * hair[..., None])
            strip[:14, 512:] = (30, 16, 14)              # lashes
            strip[14:BAND, 512:772] = self.nose_colours(m)
            strip[54:250, 774:1024] = self.mouth_colours(m)
            self.eye_colours(strip, m)
            res.append(np.concatenate([np.clip(strip, 0, 255).astype(np.uint8), self.paint[m]]))
        return res

    def nose_colours(self, m):
        """The skin of the face, rosy at the tip and a little darker below it. 260 x 242 dots."""
        n = NOSES[self.g]
        k = 27
        few = np.zeros((k, k, 3))
        for j in range(k):
            for i in range(k):
                x, z = (i / (k - 1) * 260 - 128) / 120, (j / (k - 1) * 242 - 122) / 114
                q = self.surface(n["at"][0] + x * n["half"][0], n["at"][1] + z * n["half"][1])
                few[j, i] = self.sample(self.col, (q - self.c).normalized())[m * 3:m * 3 + 3]
        X, Z = np.meshgrid(np.linspace(0, k - 1.001, 260), np.linspace(0, k - 1.001, 242))
        i, j = X.astype(int), Z.astype(int)
        a, b = (X - i)[..., None], (Z - j)[..., None]
        c = (few[j, i] * (1 - a) + few[j, i + 1] * a) * (1 - b) + (few[j + 1, i] * (1 - a) + few[j + 1, i + 1] * a) * b
        x, z = (X / (k - 1) * 260 - 128) / 120, (Z / (k - 1) * 242 - 122) / 114
        rosy = np.exp(-((x / 0.36) ** 2 + ((z - 0.03) / 0.30) ** 2))[..., None]
        below = np.exp(-((x / 0.34) ** 2 + ((z + 0.36) / (0.10 if self.g == "m" else 0.17)) ** 2))[..., None] * (1.0 if self.g == "m" else 0.6)
        return c * (1 - rosy * np.array([0.02, 0.13, 0.15])) * (1 - below * np.array([0.16, 0.27, 0.29]))

    def mouth_point(self, style, u, row):
        """Place of the lip line and its surroundings, x and z."""
        b = MOUTHS[self.g]
        wide, slope, corner, thick, full = style
        t = math.sqrt(max(0.0, 1 - u * u))
        thick *= b["line"] * 0.5 * t
        lip, edge = (0.0034 * full * t + 0.0012, 0.0052 * full * t + 0.0042)
        off = [thick + edge, thick + lip, thick, 0, 0, 0, 0, -thick, -thick - lip * 1.15, -thick - edge * 1.15][row]
        return b["at"][0] + u * b["half"] * wide, b["at"][1] + slope * u + corner * u * u + off

    def mouth_colours(self, m):
        """Lips, teeth and tongue, 250 x 196 dots: along the mouth and through the rows of MOUTH_ROWS."""
        k, high = 21, [q[0] for q in MOUTH_ROWS][::-1]
        few = np.array([[self.sample(self.col, (self.surface(*self.mouth_point(MOUTHS[self.g]["styles"][0], (i / (k - 1) * 2 - 1) * 1.18, row)) - self.c).normalized())[m * 3:m * 3 + 3]
                         for i in range(k)] for row in range(len(MOUTH_ROWS) - 1, -1, -1)])
        u = (np.arange(250) + 0.5 - 125) / 122 * 1.18
        out = np.zeros((196, 250, 3))
        skin = np.zeros_like(out)
        y = np.arange(196) + 54.5
        for c in range(3):
            rows = np.array([np.interp(u, np.linspace(-1.18, 1.18, k), few[j, :, c]) for j in range(len(high))])
            for i in range(250): skin[:, i, c] = np.interp(y, high, rows[:, i])
        U, Y = np.meshgrid(u, y)
        inside = 1 - smooth(0.93, 1.02, np.abs(U))
        lips = (1 - smooth(0.80, 1.06, np.abs(U))) * np.interp(Y, [56, 68, 80, 224, 236, 248], [0, 1, 1, 1, 0.9, 0])
        rose = np.array([0.95, 0.76, 0.75]) if self.g == "f" else np.array([0.94, 0.82, 0.79])
        out = skin * (1 - lips[..., None] * (1 - rose))
        line = smooth(80, 86, Y) * (1 - smooth(218, 224, Y)) * inside
        dark = np.array([88, 36, 30]) * (0.72 if m == 3 else 1.0)
        out = out * (1 - line[..., None]) + dark * line[..., None]
        def lay(colour, share):
            return out * (1 - share[..., None]) + np.array(colour) * share[..., None]
        out = lay((92, 20, 26), smooth(112, 118, Y) * (1 - smooth(178, 186, Y)) * inside)
        out = lay((216, 98, 100), smooth(118, 122, Y) * (1 - smooth(140, 146, Y)) * (1 - smooth(0.50, 0.62, np.abs(U))))
        out = lay((246, 241, 233), smooth(157, 160, Y) * (1 - smooth(177, 180, Y)) * (1 - smooth(0.78, 0.84, np.abs(U))))
        return out

    def mouth(self):
        """Closed lips that can open: weights for the lower lip (MOUTH) and the corners (SMILE) come with it."""
        along = 16
        at = [(i / along * 2 - 1) * 1.18 for i in range(along + 1)]
        w = along + 1
        shapes = []
        for style in MOUTHS[self.g]["styles"]:
            v = []
            for row in range(len(MOUTH_ROWS)):
                for u in at:
                    x, z = self.mouth_point(style, u, row)
                    rim = row in (0, len(MOUTH_ROWS) - 1) or abs(u) > 1.1
                    v.append(list(self.surface(x, z) + self.out(x, z) * (-0.0006 if rim else 0.0011)))
            shapes.append(np.array(v))
        uv, weights = [], np.zeros((w * len(MOUTH_ROWS), 17))
        for row, (y, down) in enumerate(MOUTH_ROWS):
            for i, u in enumerate(at):
                uv.append(((899 + u / 1.18 * 122) / 1024, y / (1024 + STRIP)))
                k = row * w + i
                weights[k, SMILE] = min(1.0, abs(u) ** 3) * (0.6 if row in (0, len(MOUTH_ROWS) - 1) else 1.0)
                weights[k, MOUTH] = max(0.0, 1 - abs(u) ** 3) * down
                weights[k, HEAD] = 1 - weights[k, SMILE] - weights[k, MOUTH]
        tri = []
        for row in range(len(MOUTH_ROWS) - 1):
            for i in range(along):
                a = row * w + i
                tri += [(a, a + w, a + w + 1), (a, a + w + 1, a + 1)]
        normals = [np.array([list(self.out(q[0], q[2])) for q in s]) for s in shapes]
        b = MOUTHS[self.g]["at"]
        print("   mouth, 4 cm down goes back", round((self.surface(b[0], b[1] - 0.04) - self.surface(*b)).y, 4))
        return shapes, normals, uv, weights, tri

    def shell_uv(self, d, least=3):
        u, v = self.cell(d)
        return ((min(max(u / (self.NU - 1), 0), 1) * 508 + 2) / 1024, max(least, min(max(v / (self.NV - 1), 0), 1) * (BAND - 6) + 3) / (1024 + STRIP))

    def shell(self):
        kept = [t for i, t in enumerate(self.tris) if i not in self.dropped]
        tree = BVHTree.FromPolygons([Vector(q) for q in self.p], kept)
        nu, nv = self.NU, self.NV
        def covered(u, v):
            d = self.direction((u / (nu - 1) * 2 - 1) * self.TH, self.LOW + v / (nv - 1) * (self.HIGH - self.LOW))
            r = float(self.sample(self.r, d))
            q = self.c + d * r
            deep = 0.006
            return any(at > r - deep for at, _, _ in self.hits(tree, d))
        on = np.array([[covered(i, j) for i in range(nu)] for j in range(nv)])
        parts = [(a, b) for a in (0.12, 0.37, 0.63, 0.88) for b in (0.12, 0.37, 0.63, 0.88)]
        mid = np.array([[all(covered(i + a, j + b) for a, b in parts) for i in range(nu - 1)] for j in range(nv - 1)])
        if self.g == "f":               # overlap by one more row: pinholes showed along her jaw
            wide = mid.copy()
            for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)): wide &= np.roll(mid, (a, b), (0, 1))
            mid = wide
        def inset(i, j):
            q = self.c + self.direction(*self.angles(i, j)) * float(self.r[j, i])
            if q.y < self.c.y and any(((q.x - x) / 0.046) ** 2 + ((q.z - z + 0.002) / 0.036) ** 2 < 1 for x, z in self.f["eyes"]): return 0.005     # room for the eyes
            return 0.0014 if on[j, i] else 0.0
        v, n, uv = [], [], []
        P = np.array([[list(self.c + self.direction(*self.angles(i, j)) * (self.r[j, i] - inset(i, j))) for i in range(nu)] for j in range(nv)])
        for j in range(nv):
            for i in range(nu):
                a = P[j, min(nu - 1, i + 1)] - P[j, max(0, i - 1)]
                b = P[min(nv - 1, j + 1), i] - P[max(0, j - 1), i]
                q = np.cross(a, b)
                v.append(P[j, i]); n.append(q / np.linalg.norm(q)); uv.append(self.shell_uv(self.direction(*self.angles(i, j))))
        tri = []
        for j in range(nv - 1):
            for i in range(nu - 1):
                k = j * nu + i
                q = self.c + self.direction(*self.angles(i + 0.5, j + 0.5)) * float(self.r[j, i])
                lips = q.y < self.c.y and self.in_mouth(q.x, q.z, 1.35)
                th, ph = self.angles(i + 0.5, j + 0.5)
                front = abs(th) < math.radians(69) and ph < math.radians(73)          # a little more than clear() takes away
                busy = front or lips or (self.f["mouth"][1] < q.z < 1.31 and q.y < -0.16 if self.g == "m" else q.y < self.c.y and (self.near(q.x, q.z) < 0.036 or self.in_nose(q.x, q.z, 1.5)))
                if j < (5 if self.g == "m" else 0) and not front: continue
                if not busy and on[j, i] and on[j, i + 1] and on[j + 1, i] and on[j + 1, i + 1] and mid[j, i]: continue
                if np.all(P[[j, j, j + 1, j + 1], [i, i + 1, i, i + 1], 1] > self.c.y - 0.01): continue
                tri += [(k, k + 1, k + nu + 1), (k, k + nu + 1, k + nu)]
        return np.array(v), np.array(n), uv, tri

    def skull(self, guides):
        """The back of the head, from the temples to the neck, for heads without the cap and hair they were modelled with."""
        nu, nv, first, low, high = 33, 35, math.radians(68), math.radians(-74), math.radians(80)
        kept = [t for i, t in enumerate(self.tris) if i not in self.dropped]
        body = BVHTree.FromPolygons([Vector(q) for q in self.p], kept)
        trees = [BVHTree.FromPolygons([world(o) @ v.co for v in o.data.vertices], [tuple(p.vertices) for p in o.data.polygons]) for o in guides]
        r, w = np.zeros((nv, nu, 1)), np.zeros((nv, nu, 1))
        ways = [[(first + i / (nu - 1) * (2 * math.pi - 2 * first), low + j / (nv - 1) * (high - low)) for i in range(nu)] for j in range(nv)]
        for j in range(nv):
            for i in range(nu):
                th, ph = ways[j][i]
                d = self.direction(th, ph)
                side = min(th, 2 * math.pi - th)
                if side < self.TH and ph > self.FLOOR:
                    r[j, i], w[j, i] = float(self.sample(self.r, d)) - 0.004, 3
                    continue
                scalp = [h[-1][0] for h in (self.hits(t, d) for t in trees) if h]
                skin = [at for at, _, q in self.hits(body, d) if q.z < 1.10 and at < 0.26]        # below the ears
                if scalp and (self.c + d * scalp[0]).z > 1.15: r[j, i], w[j, i] = max(scalp) - 0.004, 1
                elif skin: r[j, i], w[j, i] = skin[-1] + 0.002, 2
        r = relax(r, w, 0.3, 0.05)[:, :, 0]
        # Under the ears the nape goes on from the jaw, curves in under the head and ends inside the neck.
        for j in range(nv):
            for i in range(nu):
                th, ph = ways[j][i]
                if ph > -0.2: continue
                turn = math.degrees(min(th, 2 * math.pi - th))
                wide = [float(np.interp(turn, NAPE_TURNS, row)) for row in NAPE.values()]
                a, b = 0.0, float(r[j, i])
                inside = lambda at: at * math.cos(ph) < np.interp(self.c.z + at * math.sin(ph), list(NAPE), wide)
                if inside(b): continue
                for _ in range(20):
                    m = (a + b) / 2
                    if inside(m): a = m
                    else: b = m
                r[j, i] = a
        v = np.array([list(self.c + self.direction(*ways[j][i]) * float(r[j, i])) for j in range(nv) for i in range(nu)])
        # The colours of the face, mirrored to the back.
        back = lambda th: math.pi - th
        uv = [self.shell_uv(self.direction(max(-self.TH, min(self.TH, back(th))), max(self.FLOOR, ph))) for row in ways for th, ph in row]
        tri = []
        for j in range(nv - 1):
            for i in range(nu - 1):
                k = j * nu + i
                tri += [(k, k + 1, k + nu + 1), (k, k + nu + 1, k + nu)]
        self.nape = BVHTree.FromPolygons([Vector(q) for q in v], tri)
        print("   skull", len(v), "vertices, radius", r.min().round(3), r.max().round(3), "known", int((w > 0).sum()))
        return v, turned(v, tri), uv, tri

    def round_head(self, guide):
        """How far out hair lies on the head in every direction, ears left out. guide: the short hair of the file."""
        nu, nv, wide, low, high = 65, 33, math.pi + 0.5, math.radians(-46), math.radians(89)
        g = BVHTree.FromPolygons([world(guide) @ v.co for v in guide.data.vertices], [tuple(p.vertices) for p in guide.data.polygons])
        body = getattr(self, "nape", None) or self.tree
        v, _, _, tri = self.shell()
        kept = [t for i, t in enumerate(self.tris) if i not in self.dropped]
        self.solid = [BVHTree.FromPolygons([Vector(q) for q in v], tri), BVHTree.FromPolygons([Vector(q) for q in self.p], kept)]
        if body is not self.tree: self.solid.append(body)
        r, w = np.zeros((nv, nu, 1)), np.zeros((nv, nu, 1))
        for j in range(nv):
            for i in range(nu):
                th, ph = (i / (nu - 1) * 2 - 1) * wide, low + j / (nv - 1) * (high - low)
                d = self.direction(th, ph)
                turn = abs((th + math.pi) % (2 * math.pi) - math.pi)
                h = self.hits(g, d)
                if turn < math.radians(72) and ph < self.HIGH and ph > self.FLOOR: r[j, i], w[j, i] = float(self.sample(self.r, d)) + 0.0025, 2
                elif h: r[j, i], w[j, i] = h[-1][0], 1
                elif turn > math.radians(128):
                    h = self.hits(body, d)
                    if h: r[j, i], w[j, i] = h[-1][0] + 0.003, 1
        field = relax(r, w, 0.3, 0.05)[:, :, 0]
        def at(d):
            th, ph = math.atan2(d.x, -d.y), math.asin(max(-1, min(1, d.z)))
            u, v = (th / wide + 1) / 2 * (nu - 1), min(max((ph - low) / (high - low), 0), 1) * (nv - 1.001)
            i, j = int(u), int(v)
            a, b = u - i, v - j
            return float((field[j, i] * (1 - a) + field[j, i + 1] * a) * (1 - b) + (field[j + 1, i] * (1 - a) + field[j + 1, i + 1] * a) * b)
        self.head = at

    def under_hair(self):
        if not hasattr(self, "short"): self.short = self.short_hair()
        v, n, uv, tri = self.short
        return v.copy(), n, [(0.02 + 0.96 * x, (3 + (HAIR_BAND - 6) * y) / (512 + HAIR_BAND)) for x, y in uv], tri

    def short_hair(self):
        """Short hair on the whole skull, in one piece, so that no skin shines through the locks. Its edge is a smooth hairline,
        slightly wavy at the neck."""
        turns = [-180 + 8 * k for k in range(7)] + [-127 + 5 * k for k in range(16)] + [-48 + 16 * k for k in range(7)] + [52 + 5 * k for k in range(16)] + [132 + 8 * k for k in range(7)]
        rows = 5
        v, uv, tri = [], [], []
        for i, deg in enumerate(turns):
            z = hairline(self.g, deg) - 0.0035 * math.cos(math.radians(deg * 12)) * float(smooth(112, 130, np.array(abs(deg))))
            th = math.radians(deg)
            a, b = math.radians(-46), math.radians(88)
            for _ in range(24):
                m = (a + b) / 2
                d = self.direction(th, m)
                if self.c.z + d.z * self.head(d) < z: a = m
                else: b = m
            for j in range(rows + 1):
                # The first row tucks the edge into the skin.
                ph = a if j < 2 else a + (math.radians(90) - a) * ((j - 1) / (rows - 1)) ** 0.9
                d = self.direction(th, ph)
                v.append(list(self.c + d * (self.head(d) - (0.007 if j == 0 else 0.0))))
                across = abs((deg / 45) % 2 - 1)
                uv.append((across, min(1, max(0, j - 1) / (rows - 1))))
        for i in range(len(turns) - 1):
            for j in range(rows):
                k = i * (rows + 1) + j
                tri += [(k, k + rows + 1, k + rows + 2), (k, k + rows + 2, k + 1)]
        v = np.array(v)
        # Flat triangles cut the corners of a round head: lift them until no skin comes through.
        for _ in range(8):
            lift = np.zeros(len(v))
            for t in tri:
                if t[0] % (rows + 1) == 0: continue            # the tucked edge
                for w in ((1, 0, 0), (0.5, 0.5, 0), (0, 0.5, 0.5), (0.5, 0, 0.5), (0.34, 0.33, 0.33), (0.6, 0.2, 0.2), (0.2, 0.6, 0.2), (0.2, 0.2, 0.6), (0.75, 0.25, 0), (0.25, 0.75, 0), (0.75, 0, 0.25), (0.25, 0, 0.75), (0, 0.75, 0.25), (0, 0.25, 0.75)):
                    q = Vector(w[0] * v[t[0]] + w[1] * v[t[1]] + w[2] * v[t[2]]) - self.c
                    d = q.normalized()
                    skin = [at for tree in self.solid for at, _, _ in self.hits(tree, d) if at < self.head(d) + 0.012]
                    if skin and max(skin) + 0.0028 > q.length:
                        for k, share in zip(t, w):
                            if share > 0: lift[k] = max(lift[k], max(skin) + 0.0032 - q.length)
            if lift.max() < 1e-4: break
            for k in np.nonzero(lift)[0]:
                d = Vector(v[k]) - self.c
                v[k] = list(self.c + d * (1 + lift[k] / d.length))
        # The first and the last column meet at the back: same places, same shading.
        n, end = turned(v, tri), rows + 1
        v[:end] = v[-end:] = (v[:end] + v[-end:]) / 2
        both = n[:end] + n[-end:]
        n[:end] = n[-end:] = both / np.maximum(1e-9, np.linalg.norm(both, axis=1, keepdims=True))
        return v, n, uv, tri

    def lay(self, v):
        """Locks that cut a little into the face or head are laid on top of it. Around the ears, below the hairline, they
        go under the skin instead: only scraps would show there."""
        out = v.copy()
        for k, q in enumerate(v):
            d = Vector(q) - self.c
            l = d.length
            d.normalize()
            if d.z < -0.7 or (q[1] < self.c.y and self.in_eye(q[0], q[2], 1.05)): continue
            over = l - self.head(d)
            deg = abs(math.degrees(math.atan2(q[0] - self.c.x, self.c.y - q[1])))
            if 50 < deg < 125 and q[2] < hairline(self.g, deg):
                if -0.02 < over < 0.006: out[k] = self.c + d * (l - over - 0.014)
            elif -0.02 < over < 0.005: out[k] = self.c + d * (l - over + 0.003 + 0.002 * (over + 0.02) / 0.025)
        return out

    def nose(self):
        n = NOSES[self.g]
        (cx, cz), (hx, hz) = n["at"], n["half"]
        rings, seg = 9, 20
        at = [(0.0, 0.0)] + [(math.cos(a) * k / rings, math.sin(a) * k / rings) for k in range(1, rings + 1) for a in (2 * math.pi * s / seg for s in range(seg))]
        ground = [self.surface(cx + x * hx, cz + z * hz) for x, z in at]
        tri = [(0, 1 + s, 1 + (s + 1) % seg) for s in range(seg)]
        for k in range(rings - 1):
            for s in range(seg):
                a, b = 1 + k * seg + s, 1 + k * seg + (s + 1) % seg
                tri += [(a, a + seg, b + seg), (a, b + seg, b)]
        shapes = []
        for spread, style in n["styles"]:
            v = []
            for (x, z), q in zip(at, ground):
                rim = math.hypot(x, z)
                hold = 1 - smooth(0.72, 1.0, np.array(rim))
                y = up = 0.0
                for hxx, hzz, sx, sz, out, lift in style:
                    # Between a bell and a ball: full in the middle, soft at the foot.
                    e = ((x * hx - hxx) / sx) ** 2 + ((z * hz - hzz) / sz) ** 2
                    h = math.exp(-0.5 * e ** 1.25)
                    y = (y ** 4 + (h * out) ** 4) ** 0.25
                    up += h * lift
                v.append([q.x + x * hx * (spread - 1) * float(hold) * math.exp(-2.5 * rim * rim), q.y - y * hold - 0.0006 * hold + 0.0012 * (1 - hold), q.z + up * hold])
            shapes.append(np.array(v))
        return shapes, [((640 + x * 120) / 1024, (136 + z * 114) / (1024 + STRIP)) for x, z in at], tri

    def lid(self, style, u):
        """Upper and lower edge of the eye at u (-1 at the nose, 1 outside), from its middle."""
        a, up, down, corner, slant, point = style
        k = max(0.0, 1 - u * u) ** point
        base = corner * a * u
        return base + k * (up + slant * a * u), base - k * down

    def eye_colours(self, strip, m):
        """White of the eye, iris, both eyelids with lashes, the plaster. See eye() for where they lie."""
        e = EYES_NEW[self.g]
        v, u = np.meshgrid((np.arange(192) + 0.5) / 192 * 1.25, ((np.arange(192) + 0.5) / 96 - 1), indexing="ij")
        white = np.ones((192, 192, 1)) * np.array([252, 250, 248.0])
        shade = smooth(0.62, 1.02, v) * 0.30 + smooth(0.72, 1.0, np.abs(u)) * 0.14 + (1 - smooth(0.0, 0.16, v)) * 0.10
        strip[260:452, 0:192] = white * (1 - shade[..., None] * np.array([1.0, 0.98, 0.82]))
        y, x = np.meshgrid((np.arange(192) + 0.5) / 92 - 96 / 92, (np.arange(192) + 0.5) / 92 - 96 / 92, indexing="ij")
        d, turn = np.hypot(x, y), np.arctan2(y, x)
        dark, mid, light = (np.array(c, float) for c in e["colour"])
        glow = np.clip(0.55 - y * 0.62, 0, 1)[..., None]
        iris = mid * (1 - glow) + light * glow
        rays = 1 + 0.07 * np.sin(turn * 23) * np.sin(turn * 9 + 1) * smooth(0.4, 0.7, d)
        iris = iris * rays[..., None]
        rim = smooth(0.76, 0.96, d)[..., None]
        iris = iris * (1 - rim) + dark * rim
        pupil = (1 - smooth(0.47, 0.54, d))[..., None]
        iris = iris * (1 - pupil) + np.array([14, 9, 9.0]) * pupil
        iris *= (1 - 0.42 * smooth(0.15, 0.95, y))[..., None]               # the shadow of the upper lid
        for cx, cy, size in ((-0.34, 0.36, 0.215), (0.36, -0.38, 0.10)):
            s = (1 - smooth(size * 0.80, size * 1.12, np.hypot(x - cx, y - cy)))[..., None]
            iris = iris * (1 - s) + 255.0 * s
        strip[260:452, 200:392] = iris
        hair = np.array(e["hair"], float)
        for k, side in enumerate((-1, 1)):
            cx, cz = self.f["eyes"][k]
            a = np.linspace(-1, 1, 17)
            f = np.linspace(0, 1, 6)
            few = np.zeros((6, 17, 3))
            for j in range(6):
                for i in range(17):
                    X, Z = self.lid_point(e["styles"][0], a[i], f[j])
                    few[j, i] = self.sample(self.col, (self.surface(cx + side * X, cz + Z) - self.c).normalized())[m * 3:m * 3 + 3]
            U, F = np.meshgrid((np.arange(256) + 0.5) / 128 - 1, np.arange(120) / 76.0, indexing="xy")
            I, J = (U + 1) * 8 * 0.9999, np.clip(F, 0, 1) * 5 * 0.9999
            i, j = I.astype(int), J.astype(int)
            x, y = (I - i)[..., None], (J - j)[..., None]
            skin = (few[j, i] * (1 - x) + few[j, i + 1] * x) * (1 - y) + (few[j + 1, i] * (1 - x) + few[j + 1, i + 1] * x) * y
            fold = np.exp(-((F - 0.30) / 0.10) ** 2) * (1 - smooth(0.6, 0.95, np.abs(U))) * (0.20 if self.g == "f" else 0.10)
            tone = (smooth(0.25, 1.0, F) * (0.20 if self.g == "f" else 0.10) * (1 - smooth(0.7, 1.0, np.abs(U))) + fold)[..., None]
            lid = skin * (1 - tone * np.array([0.62, 1.0, 0.92]))
            lash = smooth(1.0, 1.08, F)[..., None]
            strip[260 + k * 124:380 + k * 124, 400:656] = lid * (1 - lash) + hair * lash
        strip[260:324, 800:832] = few[5, 8] * 0.45 + hair * 0.55              # the line below the eye
        if self.g in PLASTER:
            y, x = np.meshgrid((np.arange(64) + 0.5) / 32 - 1, (np.arange(128) + 0.5) / 64 - 1, indexing="ij")
            tape = np.ones((64, 128, 1)) * np.array([238, 186, 140.0])
            pad = (1 - smooth(0.30, 0.34, np.abs(x)))[..., None]
            tape = tape * (1 - pad) + np.array([250, 222, 190.0]) * pad
            for cx in (-0.78, -0.60, 0.60, 0.78):
                for cy in (-0.45, 0.0, 0.45):
                    hole = (1 - smooth(0.05, 0.09, np.hypot(x - cx, (y - cy) * 0.5)))[..., None]
                    tape = tape * (1 - hole * 0.25)
            edge = np.maximum(np.abs(y), np.abs(x))
            strip[260:324, 664:792] = tape * (1 - smooth(0.86, 1.0, edge)[..., None] * 0.18)

    def lid_point(self, style, u, f, lash=0.0):
        """A point of the upper lid: f runs from the fold (0) to the top of the lashes (1), lash on to their lower edge (1)."""
        e = EYES_NEW[self.g]
        thick, wing = e["lash"]
        top, _ = self.lid(style, u)
        t = thick * (0.30 + 0.70 * smooth(-1.0, 0.35, np.array(u))) * (1 - 0.35 * smooth(0.80, 1.0, np.array(u)))
        fold = 0.0035 + 0.0085 * max(0.0, 1 - u * u) ** 0.5
        out = wing * float(smooth(0.72, 1.0, np.array(u))) * (1 - 0.75 * lash)
        rise = out * 0.62
        return style[0] * u + out, top + rise + (t * (1 - lash) - 0.0012 * lash) + fold * (1 - f)

    def eye(self, side):
        """White, iris, line below, upper lid with lashes. The lid and its lashes hang on EYES, LID holds the lid out over the
        ball while it closes. Returns shapes, texture, weights, triangles, and how the bones must move: way down, and back in a
        straight and in a growing measure."""
        cx, cz = self.f["eyes"][0 if side < 0 else 1]
        e = EYES_NEW[self.g]
        across, ups, rings, seg = 14, (0.0, 0.15, 0.35, 0.55, 0.75, 1.0, 1.13), 4, 20        # the white ends under the lid
        us = [-math.cos(math.pi * i / across) for i in range(across + 1)]
        radius, inward = e["iris"]
        shapes, closing = [], []
        high = H = e["styles"][0][1] + e["styles"][0][2]
        for style in e["styles"]:
            v = []
            def put(x, z, h): v.append(list(self.surface(cx + side * x, cz + z) + self.out(cx + side * x, cz + z) * h))
            ball = lambda u, k: 0.0016 + 0.0016 * max(0.0, (1 - u * u) * (1 - (2 * k - 1) ** 2))
            for u in us:
                top, low = self.lid(style, u)
                for k in ups: put(style[0] * u, low + (top - low) * k, ball(u, min(1, k)))
            # The iris ends at the edge of the white.
            def within(x, z):
                u = max(-0.98, min(0.98, x / style[0]))
                top, low = self.lid(style, u)
                z = max(low + 0.0008, min(top + (top - low) * 0.15, z))
                put(x, z, ball(u, min(1, max(0, (z - low) / max(1e-6, top - low)))) + 0.0009)
            centre = (-inward, (style[1] - style[2]) * 0.30)
            within(*centre)
            for k in range(1, rings + 1):
                for i in range(seg):
                    a = 2 * math.pi * i / seg
                    within(centre[0] + math.cos(a) * radius * k / rings * side, centre[1] + math.sin(a) * radius * k / rings)
            for u in us:                                  # the line below
                low = self.lid(style, u)[1]
                t = (0.0016 if self.g == "m" else 0.0013) * (1 - abs(u) ** 6)
                put(style[0] * u, low + 0.0006, 0.0014)
                put(style[0] * u, low - t, 0.0004)
            for u in us:
                for f in LID_ROWS: put(*self.lid_point(style, u, f), -0.0006 if f == 0 else 0.0038 + 0.0010 * f)
                put(*self.lid_point(style, u, 1, 0.5), 0.0062)
                put(*self.lid_point(style, u, 1, 1.0), 0.0040)
            shapes.append(np.array(v))
            top, low = self.lid(style, 0)
            y = [self.surface(cx, cz + top + (low - top) * k).y for k in (0, 0.5, 1)]
            m, b = y[1] - y[0], y[2] - y[0]
            straight, grow = 4 * m - b, 2 * b - 4 * m
            # The face is no ball: how far LID must hold each bit of the lid out, so that it clears the eye everywhere.
            hold = grow
            for u in us[1:-1]:
                upper, lower = self.lid(style, u)
                w = max(0.0, (upper - lower) / H)
                X = cx + side * style[0] * u
                for f in LID_ROWS[1:] :
                    a = f * w
                    if not 0.08 < a < 0.97: continue
                    for t in (1.0,):
                        z = upper + 0.010 * (1 - f)
                        need = self.surface(X, cz + z).y + a * (straight * t + grow * t * t) - self.surface(X, cz + z - a * t * (top - low)).y
                        if t == 1.0: hold = max(hold, (need + 0.005) / (a * (1 - a)))      # 5 mm: the iris stands out of the white
            closing.append((top - low, straight, grow, min(hold, 0.11)))
        T = 1024 + STRIP
        uv, weights, tri = [], [], []
        def fixed(n):
            for _ in range(n):
                weights.append(np.eye(17)[HEAD])
        for u in us:
            for k in ups: uv.append(((96 + u * side * 94) / 1024, (260 + 1.5 + k / 1.25 * 189) / T))
        fixed(len(uv))
        for i in range(across):
            for k in range(len(ups) - 1):
                a, b = i * len(ups) + k, (i + 1) * len(ups) + k
                tri += [(a, b, b + 1), (a, b + 1, a + 1)]
        start = len(uv)
        uv.append((296 / 1024, 356 / T))
        for k in range(1, rings + 1):
            for i in range(seg):
                a = 2 * math.pi * i / seg
                uv.append(((296 + math.cos(a) * 91 * k / rings) / 1024, (356 + math.sin(a) * 91 * k / rings) / T))
        fixed(len(uv) - start)
        # Counted in the direction of the texture, which is not mirrored: the glint sits on the same side of both eyes.
        for i in range(seg):
            j = (i + 1) % seg
            tri.append((start, start + 1 + i, start + 1 + j) if side > 0 else (start, start + 1 + i, start + 1 + j))
            for k in range(rings - 1):
                a, b = start + 1 + k * seg + i, start + 1 + k * seg + j
                tri += [(a, a + seg, b + seg), (a, b + seg, b)]
        iris = (len(tri) - seg * (2 * rings - 1), len(tri))
        start = len(uv)
        for u in us: uv += [(816 / 1024, 290 / T), (816 / 1024, 300 / T)]
        fixed(len(uv) - start)
        for i in range(across):
            a = start + i * 2
            tri += [(a, a + 1, a + 3), (a, a + 3, a + 2)]
        start = len(uv)
        row = len(LID_ROWS) + 2
        for u in us:
            top, low = self.lid(e["styles"][0], u)
            w = max(0.0, (top - low) / H)
            x = 528 + u * 125
            base = 260 + (0 if side < 0 else 124)
            for f in LID_ROWS + (1.0, 1.0):
                k = len(uv) - start
                j = k % row
                y = f * 73 + 1.5 if j < len(LID_ROWS) else (98 if j == len(LID_ROWS) else 117)
                uv.append((x / 1024, (base + y) / T))
                a = f * w
                q = np.zeros(17)
                q[EYES], q[LID] = a, a * (1 - a)
                q[HEAD] = 1 - q[EYES] - q[LID]
                weights.append(q)
        for i in range(across):
            for k in range(row - 1):
                a, b = start + i * row + k, start + (i + 1) * row + k
                tri += [(a, a + 1, b + 1), (a, b + 1, b)]
        if side < 0: tri = [(a, c, b) if not iris[0] <= k < iris[1] else (a, b, c) for k, (a, b, c) in enumerate(tri)]
        return shapes, uv, np.array(weights), tri, closing

    def plaster(self):
        x0, z0, long, wide, tilt = PLASTER[self.g]
        v, uv, tri = [], [], []
        for i in range(9):
            for j in range(4):
                a, b = i / 4 - 1, j / 1.5 - 1
                round_ = 1 - 0.28 * max(0.0, abs(a) - 0.75) * 4 * abs(b)
                x, z = a * long * (1 - 0.10 * (abs(b) == 1)), b * wide * round_
                X, Z = x0 + x * math.cos(tilt) - z * math.sin(tilt), z0 + x * math.sin(tilt) + z * math.cos(tilt)
                v.append(list(self.surface(X, Z) + self.out(X, Z) * (0.0004 if abs(a) == 1 or abs(b) == 1 else 0.0016)))
                uv.append(((728 + a * 62) / 1024, (292 + b * 30) / (1024 + STRIP)))
        for i in range(8):
            for j in range(3):
                k = i * 4 + j
                tri += [(k, k + 4, k + 5), (k, k + 5, k + 1)]
        return np.array(v), uv, tri

    def brows(self, side, b=None, at=None):
        b = b or BROWS[self.g]
        wind, side = side, at or side
        along, across = 14, 6
        shapes, uv = [], []
        for style in b["styles"]:
            pts = np.array(style[0 if side < 0 else 1] if isinstance(style[0], list) else style)
            key = np.linspace(0, 1, len(pts))
            def curve(t, c):                                 # Catmull-Rom
                k = min(int(t * (len(pts) - 1)), len(pts) - 2)
                f = t * (len(pts) - 1) - k
                g = [pts[max(0, min(len(pts) - 1, k + o)), c] for o in (-1, 0, 1, 2)]
                return 0.5 * (2 * g[1] + (g[2] - g[0]) * f + (2 * g[0] - 5 * g[1] + 4 * g[2] - g[3]) * f * f + (3 * g[1] - g[0] - 3 * g[2] + g[3]) * f ** 3)
            v = []
            for i in range(along + 1):
                t = i / along
                x, z = curve(t, 0), curve(t, 1)
                e = 0.02
                tx, tz = curve(min(1, t + e), 0) - curve(max(0, t - e), 0), curve(min(1, t + e), 1) - curve(max(0, t - e), 1)
                l = math.hypot(tx, tz)
                nx, nz = -tz / l, tx / l
                thick = max(0.001, curve(t, 2)) * (0.62 if i == 0 else 0.9 if i == 1 else 1.0)
                for k in range(across + 1):
                    a = k / across * 2 - 1
                    px, pz = x + nx * a * thick / 2, z + nz * a * thick / 2 + b["up"]
                    q = self.surface(side * px, pz)
                    # A rounded roll whose edges are sunk into the skin.
                    h = b["bulge"] * min(1.0, thick / 0.012) * math.sqrt(max(0, 1 - a * a)) * (0.75 if i == 0 else 1.0)
                    v.append(list(q + self.out(side * px, pz) * (h - b.get("sink", 0.0022) if abs(a) == 1 else h + 0.0008)))
            shapes.append(np.array(v))
        for i in range(along + 1):
            for k in range(across + 1): uv.append((0.77 + 0.21 * i / along, (18 + 30 * k / across) / (1024 + STRIP)))
        tri = []
        w = across + 1
        for i in range(along):
            for k in range(across):
                a = i * w + k
                q = [(a, a + w, a + w + 1), (a, a + w + 1, a + 1)]
                tri += q if wind > 0 else [(x, z, y) for x, y, z in q]
        # The blunt inner end.
        m = across // 2
        for k in range(across):
            if k != m and k + 1 != m: tri.append((m, k, k + 1) if wind < 0 else (m, k + 1, k))
        return shapes, uv, tri

def drape(v, body, top):
    """Braids that hang into the shoulders come to the front and lie on the shirt, in one piece per side."""
    tree = BVHTree.FromPolygons([tuple(p) for p in body[0]], body[1])
    for side in (-1, 1):
        mine = (v[:, 0] * side > 0.05) & (v[:, 2] < top + 0.12)
        rows = np.arange(v[mine, 2].min(), top + 0.02, 0.02)
        push = np.zeros(len(rows))
        for i, z in enumerate(rows):
            near = mine & (np.abs(v[:, 2] - z) < 0.015)
            if near.sum() < 3: continue
            for x in np.percentile(v[near, 0], (25, 50, 75)):
                at = tree.ray_cast(Vector((x, -2, z)), Vector((0, 1, 0)))[0]
                if at: push[i] = max(push[i], np.percentile(v[near, 1], 60) - at.y)
        if push.max() <= 0: continue
        print("   braid", side, "comes forward", push.max().round(3))
        v[mine, 1] -= push.max() * np.array([1 - smooth(top, top + 0.12, z) for z in v[mine, 2]])
    return v

def nearest(v, p, count):
    """The nearest points of p for every v, as numbers and distances. In small steps, for computers with little memory."""
    idx, dist = [], []
    for a in range(0, len(v), 200):
        d = np.linalg.norm(v[a:a + 200, None] - p[None], axis=2)
        i = np.argsort(d, axis=1)[:, :count]
        idx.append(i)
        dist.append(np.take_along_axis(d, i, 1))
    return np.concatenate(idx), np.concatenate(dist)

def turned(v, tri):
    """Smooth normals."""
    n = np.zeros_like(v)
    t = np.array(tri)
    f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    for k in range(3): np.add.at(n, t[:, k], f)
    return n / np.maximum(1e-12, np.linalg.norm(n, axis=1, keepdims=True))

class Part:
    face = None             # set for bodies: their texture has the strip, their nose and eyebrows are made here
    tail = 0                # triangles that every level of detail keeps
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
        ironed = None
        if self.face:
            p, *ironed = self.face.iron(p)
            p = self.face.tuck(p)
        # weights: 28 bones become 15
        w = np.zeros((nv, 17))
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
        order = np.argsort(-w, axis=1)[:, :4]
        top = np.take_along_axis(w, order, 1)
        top /= top.sum(1, keepdims=True)
        q = np.einsum("nij,nj->ni", A[:, :3, :3], p) + A[:, :3, 3]
        deltas = {}
        N3 = np.linalg.inv(M[:3, :3]).T
        if me.shape_keys:
            still = np.array(me.shape_keys.key_blocks[0].normals_vertex_get()).reshape(-1, 3)
            for k in me.shape_keys.key_blocks[1:]:
                c = np.empty(nv * 3)
                k.data.foreach_get("co", c)
                d = (c - co).reshape(-1, 3) @ M[:3, :3].T
                name = "_".join(k.name.split("_")[:2])
                if name[:4] != "Body": continue
                kn = (np.array(k.normals_vertex_get()).reshape(-1, 3) - still) @ N3.T
                deltas[name] = (np.einsum("nij,nj->ni", A[:, :3, :3], d), np.einsum("nij,nj->ni", A[:, :3, :3], kn))
        self.near_shapes = (p, w, deltas)
        uvs = me.uv_layers.active.data if me.uv_layers and uv_point is None else None
        lookup, source = {}, []
        self.eyes = []         # simpler eyes sink behind the red inside of the head, so every level keeps them whole
        dropped = 0
        for number, t in enumerate(me.loop_triangles):
            tuv = [tuple(uvs[l].uv) for l in t.loops] if uvs else [uv_point] * 3
            if drop is not None:
                if drop(p[list(t.vertices)], number):
                    dropped += 1
                    continue
            if self.face and number in self.face.plain: tuv = [self.face.shell_uv((Vector(p[k]) - self.face.c).normalized(), 12) for k in t.vertices]
            elif self.face: tuv = [atlas(q) for q in tuv]
            row = []
            for l, vi, uv in zip(t.loops, t.vertices, tuv):
                n = me.corner_normals[l].vector
                key = (vi, round(uv[0], 5), round(uv[1], 5), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                if key not in lookup:
                    lookup[key] = self.count + len(source)
                    nn = N3 @ np.array(n)
                    if ironed: nn = nn / max(1e-9, np.linalg.norm(nn)) * (1 - ironed[1][vi]) + ironed[0][vi] * ironed[1][vi]
                    nn = A[vi, :3, :3] @ nn
                    source.append(vi)
                    self.n.append(nn / max(1e-9, np.linalg.norm(nn)))
                    self.uv.append((uv[0], 1 - uv[1]))
                row.append(lookup[key])
            mid = p[list(t.vertices)].mean(0)
            eye = self.face and mid[1] < self.face.c.y and self.face.in_eye(mid[0], mid[2], 1.15)
            (self.eyes if eye else self.tri).extend([row[0], row[2], row[1]])          # Godot winds the other way
        src = np.array(source)
        self.v.append(q[src]); self.b.append(order[src]); self.w.append(top[src])
        for k, d in deltas.items():
            e, en = d[0][src], d[1][src]
            hit = np.nonzero((np.abs(e).max(1) > 2e-5) | (np.abs(en).max(1) > 0.02))[0]
            i, dd, dn = self.shapes.setdefault(k, ([], [], []))
            i.append(hit + self.count); dd.append(e[hit]); dn.append(en[hit])
        self.count += len(source)
        print("  ", o.name, nv, "->", len(source), "vertices, dropped", dropped, "triangles")

    def add_new(self, v, n, uv, w, tri, shapes={}):
        """Vertices made here: already in place, with one weight per bone."""
        order = np.argsort(-w, axis=1)[:, :4]
        top = np.take_along_axis(w, order, 1)
        self.v.append(v); self.b.append(order); self.w.append(top / top.sum(1, keepdims=True))
        self.n += list(n); self.uv += [(q[0], 1 - q[1]) for q in uv]
        for t in tri: self.tri += [t[0] + self.count, t[2] + self.count, t[1] + self.count]
        for k, (d, dn) in shapes.items():
            i, dd, nn = self.shapes.setdefault(k, ([], [], []))
            hit = np.nonzero((np.abs(d).max(1) > 2e-5) | (np.abs(dn).max(1) > 0.02))[0]
            i.append(hit + self.count); dd.append(d[hit]); nn.append(dn[hit])
        self.count += len(v)

    def add_face(self, back=()):
        """The shell behind the painted face follows it: same weights and same shapes as the nearest original skin."""
        p, w, deltas = self.near_shapes
        v, n, uv, tri = self.face.shell()
        used = sorted({i for t in tri for i in t})
        new = {i: k for k, i in enumerate(used)}
        v, n, uv, tri = v[used], n[used], [uv[i] for i in used], [tuple(new[i] for i in t) for t in tri]
        idx, dist = nearest(v, p, 5)
        k = 1 / (dist + 0.002) ** 2
        k /= k.sum(1, keepdims=True)
        blend = lambda a: np.einsum("nk,nkj->nj", k, a[idx])
        self.add_new(v, n, uv, blend(w), tri, {name: (blend(d), blend(dn)) for name, (d, dn) in deltas.items() if name[:4] == "Eyes"})
        print("   shell", len(v), "vertices", len(tri), "triangles")
        if back:
            v, n, uv, tri = self.face.skull(back)
            idx, _ = nearest(v, p, 5)
            k = np.full(idx.shape, 0.2)
            self.add_new(v, n, uv, blend(w), tri, {name: (blend(d), blend(dn)) for name, (d, dn) in deltas.items() if name[:4] == "Body"})
        start = len(self.tri)
        self.tri += self.eyes
        print("   eyes", len(self.eyes) // 3, "triangles")
        def styles(shapes, uv, tri, bone, name):
            weights = np.zeros((len(uv), 17))
            weights[:, bone] = 1
            normals = [turned(s, tri) for s in shapes]
            if name == "Nose":              # small and round: soft shading, or its underside looks like a hole
                ground = np.array([list(self.face.out(q[0], q[2])) for q in shapes[0]])
                normals = [(k + ground * 0.3) / np.linalg.norm(k + ground * 0.3, axis=1, keepdims=True) for k in normals]
            self.add_new(shapes[0], normals[0], uv, weights, tri, {"%s_%02d" % (name, i): (shapes[i] - shapes[0], normals[i] - normals[0]) for i in range(1, len(shapes))})
        styles(*self.face.nose(), HEAD, "Nose")
        for side in (-1, 1):
            shapes, uv, weights, tri, self.closing = self.face.eye(side)
            normals = [np.array([list(self.face.out(q[0], q[2])) for q in s]) for s in shapes]
            self.add_new(shapes[0], normals[0], uv, weights, tri, {"Eyes_%02d" % i: (shapes[i] - shapes[0], normals[i] - normals[0]) for i in range(1, len(shapes))})
        if self.face.g in PLASTER:
            v, uv, tri = self.face.plaster()
            self.add_new(v, turned(v, tri), uv, np.tile(np.eye(17)[HEAD], (len(v), 1)), tri)
        styles(*self.face.brows(-1), BROW_R, "Brows")
        styles(*self.face.brows(1), BROW_L, "Brows")
        shapes, normals, uv, weights, tri = self.face.mouth()
        self.add_new(shapes[0], normals[0], uv, weights, tri, {"Mouth_%02d" % i: (shapes[i] - shapes[0], normals[i] - normals[0]) for i in range(1, len(shapes))})
        self.tail = len(self.tri) - start

    def save(self, name, origin):
        turn = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1).astype("<f4")      # Blender is Z up and faces -Y, the game is Y up and faces +Z
        v = turn((np.concatenate(self.v) - np.array(origin)) * SCALE)
        head = {"vertices": self.count, "indices": len(self.tri), "tail": self.tail, "shapes": {}}
        blob = [v.tobytes(), turn(np.array(self.n)).tobytes(), np.array(self.uv, "<f4").tobytes(), np.concatenate(self.b).astype("<i4").tobytes(),
                np.concatenate(self.w).astype("<f4").tobytes(), np.array(self.tri, "<i4").tobytes()]
        for k, (i, d, dn) in self.shapes.items():
            i, d, dn = np.concatenate(i).astype("<i4"), turn(np.concatenate(d) * SCALE), turn(np.concatenate(dn))
            head["shapes"][k] = len(i)
            blob += [i.tobytes(), d.tobytes(), dn.tobytes()]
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
            bones["LeftArm"], elbows[FORE_L], bones["RightArm"], elbows[FORE_R], bones["LeftUpLeg"], bones["LeftLeg"], bones["RightUpLeg"], bones["RightLeg"], (f["mouth"][0], y, f["mouth"][1]), (0, y, mid(1, "eyes"))]
    rest = [[round((q[0] - origin.x) * SCALE, 4), round(q[2] * SCALE, 4), round(-(q[1] - origin.y) * SCALE, 4)] for q in map(Vector, rest)]
    skins = [pixels("%s texture | %s" % (word, s), 1024) for s in SKINS]
    obj = bpy.data.objects
    if g == "m":
        # The same model twice: with its own cap and hair, and cut free of them. The separate Skin_Body of the file is not
        # used, because its mouth and eyelids have holes and splinters of the hairdo.
        scalp = next(o for o in obj if o.name.startswith("Scalp fill"))
        brow = next(o for o in obj if o.name.startswith("Forehead fill"))
        model = obj["Male_Approved_Base_Rigged"]
        face = Face(model, g, skins, (brow, scalp))
        for name, drop in (("m_cap", lambda p, i: i in face.dropped and i not in face.hair), ("m_base", lambda p, i: i in face.dropped)):
            part = Part()
            part.face = face
            part.add(model, g, bend, drop=drop)
            part.add_face((brow, scalp) if name == "m_base" else ())
            part.save(name, origin)
            closing = part.closing
        face.polish(bones)
        for i, t in enumerate(face.textures()): save_png(t, os.path.join(OUT, "m_skin%d.png" % i))
        face.round_head(scalp)
    else:
        base = Part()
        base.face = Face(obj["Female_Standard_Base"], g, skins)
        base.add(obj["Female_Standard_Base"], g, bend, drop=lambda p, i: i in base.face.dropped)
        base.add_face()
        base.save("f_base", origin)
        closing = base.closing
        body = np.concatenate(base.v), [base.tri[k:k + 3] for k in range(0, len(base.tri), 3)]
        face = base.face
        face.polish(bones)
        for i, t in enumerate(face.textures()): save_png(t, os.path.join(OUT, "f_skin%d.png" % i))
        face.round_head(next(o for o in obj if o.name.startswith("Hair_Underlayer")))
    # After the bones: how the eyelids close, per style of eye. Way down, way back, and how much that grows.
    rest += [[round(x * SCALE, 5) for x in c[:3]] for c in closing] + [[round(c[3] * SCALE, 5), 0, 0] for c in closing]
    print("closing", [[round(x, 3) for x in c] for c in closing])
    with open(os.path.join(OUT, g + "_rest.json"), "w") as h: json.dump(rest, h)
    if os.environ.get("BODY_ONLY"): return
    for o in sorted((o for o in obj if re.match(r"Hair_\d\d_", o.name)), key=lambda o: o.name):
        i = int(o.name[5:7])
        image = next(n.image for n in o.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
        tex = pixels(image.name, 512)
        save_png(hair_band(o, tex), os.path.join(OUT, "%s_hair%02d.png" % (g, i)))
        h = Part()
        h.add(o, g, bend)
        h.uv = [(u, 1 - ((1 - v) % 1.0 * 512 + HAIR_BAND) / (512 + HAIR_BAND)) for u, v in h.uv]
        h.v[-1] = face.lay(h.v[-1])
        if "Braids" in o.name: h.v[-1] = drape(h.v[-1], body, bones["LeftArm"].z + 0.03)
        v, n, uv, tri = face.under_hair()
        w = np.zeros((len(v), 17))
        w[:, HEAD] = 1
        h.add_new(v, n, uv, w, tri)
        h.tail = len(tri) * 3             # whole in every level: simplified, the skin comes through
        h.save("%s_hair%02d" % (g, i), origin)
        bpy.data.images.remove(image)

G = "f" if "emale" in os.path.basename(bpy.data.filepath) else "m"
log = open(os.path.join(OUT, G + "_log.txt"), "w", buffering=1)
sys.stdout = log
try:
    main(G)
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
