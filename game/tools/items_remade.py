"""Between items_from_blend.py and make_items.gd: builds clean models of the items whose sides or back came out wrong in the file,
in the same design and colours. Writes NN.raw over the old ones and bakes their colours into their squares of items.png.
blender --background --factory-startup --python items_remade.py -- FOLDER_OF_ITEMS_FROM_BLEND [numbers]"""
import bmesh, bpy, math, os, struct, sys, time, traceback
import numpy as np
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
OUT = args[0]
ONLY = [int(x) for x in args[1:]]
SIZE, CELL, PAD, ROW = 2048, 384, 12, 5            # as in items_from_blend.py
STEP = CELL + 2 * PAD
C = math.cos; Sn = math.sin; TAU = math.tau

def hexed(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]

_mats = {}
def mat(colour, kind="plain"):
    """Emits its colour with soft shade in the corners and light on the edges, which is then baked."""
    key = (colour, kind)
    if key in _mats: return _mats[key]
    m = bpy.data.materials.new("m")
    m.use_nodes = True
    t = m.node_tree; t.nodes.clear()
    new, link = t.nodes.new, t.links.new
    def value(op, a, b):
        n = new("ShaderNodeMath"); n.operation = op
        for s, v in zip(n.inputs, (a, b)):
            if isinstance(v, (int, float)): s.default_value = v
            else: link(v, s)
        return n.outputs[0]
    def ramp(x, a, b, lo, hi):
        n = new("ShaderNodeMapRange"); n.clamp = True
        link(x, n.inputs["Value"])
        for k, v in (("From Min", a), ("From Max", b), ("To Min", lo), ("To Max", hi)): n.inputs[k].default_value = v
        return n.outputs["Result"]
    at = new("ShaderNodeTexCoord").outputs["Object"]
    def noise(scale, stretch=(1, 1, 1), detail=3.0):
        p = new("ShaderNodeMapping"); p.inputs["Scale"].default_value = stretch; link(at, p.inputs["Vector"])
        n = new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail
        link(p.outputs[0], n.inputs["Vector"])
        return next(o for o in n.outputs if o.type == "VALUE")
    geo = new("ShaderNodeNewGeometry")
    ao = new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 0.16; ao.samples = 8
    light = ramp(ao.outputs["AO"], 0.25, 1.0, 0.45, 1.0)
    light = value("MULTIPLY", light, ramp(geo.outputs["Pointiness"], 0.50, 0.58, 1.0, 1.28))
    split = new("ShaderNodeSeparateXYZ"); link(geo.outputs["Normal"], split.inputs[0])
    light = value("MULTIPLY", light, ramp(split.outputs["Z"], -1.0, 1.0, 0.80, 1.10))
    if kind == "wood":
        light = value("MULTIPLY", light, ramp(noise(9, (1, 1, 0.10)), 0.3, 0.7, 0.68, 1.16))
    elif kind == "metal":
        light = value("MULTIPLY", light, ramp(noise(14, (1, 1, 5)), 0.3, 0.7, 0.86, 1.10))
    elif kind == "marble":
        swirl = value("SINE", value("ADD", value("MULTIPLY", noise(2.0), 26.0), 0.0), 0.0)
        light = value("MULTIPLY", light, ramp(swirl, 0.2, 1.0, 0.80, 1.45))
    elif kind == "frost":
        light = value("MULTIPLY", light, ramp(noise(7), 0.35, 0.65, 0.80, 1.35))
    else: light = value("MULTIPLY", light, ramp(noise(5), 0.3, 0.7, 0.93, 1.05))
    rgb = new("ShaderNodeRGB"); rgb.outputs[0].default_value = (*hexed(colour), 1)
    mul = new("ShaderNodeVectorMath"); mul.operation = "SCALE"
    link(rgb.outputs[0], mul.inputs[0]); link(light, mul.inputs["Scale"])
    e = new("ShaderNodeEmission"); link(mul.outputs[0], e.inputs["Color"])
    o = new("ShaderNodeOutputMaterial"); link(e.outputs[0], o.inputs["Surface"])
    im = new("ShaderNodeTexImage"); im.name = "TARGET"; t.nodes.active = im
    _mats[key] = m
    return m

PARTS = []
def keep(bm, m, smooth=True, move=None):
    """A finished part. Its faces are turned outwards."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if move: bmesh.ops.transform(bm, matrix=move, verts=bm.verts)
    me = bpy.data.meshes.new("p"); bm.to_mesh(me); bm.free()
    me.materials.append(m)
    o = bpy.data.objects.new("p", me); bpy.context.scene.collection.objects.link(o)
    for f in me.polygons: f.use_smooth = smooth
    PARTS.append(o)
    return o

T = lambda x=0, y=0, z=0: Matrix.Translation((x, y, z))
def R(axis, deg): return Matrix.Rotation(math.radians(deg), 4, axis)
def Sc(x, y=None, z=None): return Matrix.Diagonal((x, x if y is None else y, x if z is None else z, 1))

def lathe(points, m, n=28, move=None, wave=None):
    """Turns an outline (radius, height) around Z."""
    bm = bmesh.new()
    rows = []
    for r, z in points:
        if r < 1e-5: rows.append([bm.verts.new((0, 0, z))] * n); continue
        rows.append([bm.verts.new((r * (wave(k, z) if wave else 1) * C(TAU * k / n), r * (wave(k, z) if wave else 1) * Sn(TAU * k / n), z)) for k in range(n)])
    for a, b in zip(rows, rows[1:]):
        for k in range(n):
            q = []
            for v in (a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]):
                if v not in q: q.append(v)
            if len(q) > 2: bm.faces.new(q)
    return keep(bm, m, True, move)

def arc(r, a, b, n, cz=0.0, flat=1.0):
    """Part of a ball's outline from angle a to b above its equator, in degrees."""
    return [(max(0.0, r * C(math.radians(a + (b - a) * k / n))), cz + r * flat * Sn(math.radians(a + (b - a) * k / n))) for k in range(n + 1)]

def ball(r, m, move=None, n=28, flat=1.0): return lathe([(0, -r * flat)] + arc(r, -90, 90, n // 2, 0, flat)[1:-1] + [(0, r * flat)], m, n, move)

def torus(r, q, m, move=None, n=28, k=10, a=0, b=360):
    bm = bmesh.new()
    full = b - a == 360
    rows = []
    for i in range(n if full else n + 1):
        t = math.radians(a + (b - a) * i / n)
        rows.append([bm.verts.new(((r + q * C(TAU * j / k)) * C(t), (r + q * C(TAU * j / k)) * Sn(t), q * Sn(TAU * j / k))) for j in range(k)])
    for i in range(n):
        x, y = rows[i], rows[(i + 1) % len(rows)]
        for j in range(k): bm.faces.new((x[j], y[j], y[(j + 1) % k], x[(j + 1) % k]))
    if not full: bm.faces.new(rows[0]); bm.faces.new(rows[-1])
    return keep(bm, m, True, move)

def tube(path, q, m, k=8, move=None):
    path = [Vector(p) for p in path]
    bm = bmesh.new()
    rows, side = [], None
    for i, p in enumerate(path):
        d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        if side is None: side = d.orthogonal().normalized()
        side = (side - d * side.dot(d)).normalized()
        other = d.cross(side)
        w = q(i / (len(path) - 1)) if callable(q) else q
        rows.append([bm.verts.new(p + (side * C(TAU * j / k) + other * Sn(TAU * j / k)) * w) for j in range(k)])
    for x, y in zip(rows, rows[1:]):
        for j in range(k): bm.faces.new((x[j], y[j], y[(j + 1) % k], x[(j + 1) % k]))
    bm.faces.new(rows[0]); bm.faces.new(rows[-1])
    return keep(bm, m, True, move)

def box(x, y, z, m, move=None, soft=0.04, seg=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Sc(x, y, z))
    if soft: bmesh.ops.bevel(bm, geom=bm.edges[:] + bm.verts[:], offset=soft, segments=seg, profile=0.6, affect="EDGES")
    return keep(bm, m, True, move)

def emblem(outline, m, thick=0.03, move=None, onto=None, fine=2, soft=0.012, holes=()):
    """A flat sign in the XZ plane that looks to -Y. onto(x, z) gives the depth of the surface it is laid on."""
    bm = bmesh.new()
    def ring(pts):
        v = [bm.verts.new((x, 0, z)) for x, z in pts]
        return [bm.edges.new((v[i], v[(i + 1) % len(v)])) for i in range(len(v))]
    edges = ring(outline)
    for h in holes: edges += ring(h)
    bmesh.ops.triangle_fill(bm, edges=edges, use_beauty=True)
    for _ in range(fine if onto else 0): bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True)
    face = bm.faces[:]
    up = bmesh.ops.extrude_face_region(bm, geom=face)
    front = [v for v in up["geom"] if isinstance(v, bmesh.types.BMVert)]
    front_set = set(front)
    rim = {v for e in bm.edges for v in e.verts if v in front_set and any(w not in front_set for w in (x.other_vert(v) for x in v.link_edges))} if False else set()
    for v in bm.verts:
        d = onto(v.co.x, v.co.z) if onto else 0.0
        v.co.y = d - (thick if v in front_set else -0.02)
    return keep(bm, m, False, move)

def on_ball(r, cz=0.0, flat=1.0): return lambda x, z: -math.sqrt(max(0.0004, r * r - x * x - ((z - cz) / flat) ** 2))

def poly(pts, k=1.0, x=0.0, z=0.0): return [(p[0] * k + x, p[1] * k + z) for p in pts]
BOLT = [(0.10, 0.50), (-0.28, -0.06), (-0.04, -0.06), (-0.14, -0.50), (0.28, 0.10), (0.04, 0.10), (0.24, 0.50)]
PLUS = [(-.17, .5), (.17, .5), (.17, .17), (.5, .17), (.5, -.17), (.17, -.17), (.17, -.5), (-.17, -.5), (-.17, -.17), (-.5, -.17), (-.5, .17), (-.17, .17)]
def star(n, r, q, turn=90): return [((r if k % 2 == 0 else q) * C(math.radians(turn + 180 / n * k)), (r if k % 2 == 0 else q) * Sn(math.radians(turn + 180 / n * k))) for k in range(2 * n)]
def round_(r, n=24): return [(r * C(TAU * k / n), r * Sn(TAU * k / n)) for k in range(n)]
SHIELD = [(0, 0.5), (-0.20, 0.42), (-0.42, 0.38), (-0.42, 0.0), (-0.30, -0.28), (0, -0.52), (0.30, -0.28), (0.42, 0.0), (0.42, 0.38), (0.20, 0.42)]
def ribbon(path, w):
    """An outline around a line of varying width."""
    left, right = [], []
    for i, (x, z) in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        dx, dz = b[0] - a[0], b[1] - a[1]; l = math.hypot(dx, dz)
        q = w(i / (len(path) - 1)) if callable(w) else w
        left.append((x - dz / l * q, z + dx / l * q)); right.append((x + dz / l * q, z - dx / l * q))
    return left + right[::-1]

def both(f):
    """The same on the front and on the back."""
    f(Matrix.Identity(4)); f(R("Z", 180))

# ---------------------------------------------------------------- the items. Up is Z, the front looks to -Y.

def bowling():
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=26, radius=0.5)
    # Three holes, pressed into the ball.
    spots = [Vector((-0.10, -0.40, 0.28)), Vector((0.11, -0.40, 0.28)), Vector((0.02, -0.47, 0.08))]
    keep(bm, mat("7a22d8", "marble"))
    for s in spots:
        d = s.normalized()
        turn = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        lathe([(0, 0.0), (0.050, 0.0), (0.060, 0.010), (0.072, 0.004), (0.076, -0.03)], mat("3a0c78"), 18, T(*(d * 0.497)) @ turn)
        lathe([(0, 0.004), (0.049, 0.004)], mat("16042f"), 18, T(*(d * 0.497)) @ turn)
    both(lambda q: emblem(star(5, 0.16, 0.07), mat("ffc21f"), 0.012, q @ R("X", 0) @ T(0, 0, 0), lambda x, z: on_ball(0.5)(x, z - 0.0), 2) if q != Matrix.Identity(4) else None)
    torus(0.494, 0.014, mat("ffb020"), R("X", 90) @ T(0, 0, -0.0) @ R("X", 90), 48, 8)

def pan():
    iron, inside = mat("2b2f3a", "metal"), mat("454c5c", "metal")
    disc = T(0, 0, 0.66) @ R("X", 90)
    lathe([(0, -0.055), (0.24, -0.055), (0.275, -0.035), (0.315, 0.075), (0.330, 0.082), (0.335, 0.070), (0.30, -0.05), (0.265, -0.080), (0, -0.085)], iron, 36, disc)
    lathe([(0, -0.050), (0.235, -0.050)], inside, 36, disc)
    torus(0.325, 0.016, mat("8b95a8", "metal"), disc @ T(0, 0, 0.078), 36, 8)
    torus(0.17, 0.006, mat("5b6478"), disc @ T(0, 0, -0.049), 30, 6)
    emblem(ribbon([(0.10, 0.13), (0.155, 0.07), (0.17, 0.0)], lambda k: 0.014 * (1 - abs(k * 2 - 1)) + 0.002), mat("aeb8ca"), 0.004, T(0, 0.050, 0.70), None, 0)
    box(0.085, 0.05, 0.12, iron, T(0, 0.0, 0.315), 0.018)
    lathe([(0, -0.02), (0.045, -0.02), (0.056, 0.0), (0.050, 0.10), (0.060, 0.18), (0.052, 0.27), (0, 0.27)], mat("e23a2e"), 18, Sc(1, 0.78, 1))
    for z in (0.06, 0.13, 0.20): torus(0.054, 0.008, mat("a81f1b"), T(0, 0, z) @ Sc(1, 0.78, 1), 18, 6)
    torus(0.032, 0.012, mat("c9d2e0", "metal"), T(0, 0, -0.045) @ R("X", 90), 16, 8)

def tire():
    rubber, dark, rim = mat("3b3d45"), mat("26272e"), mat("19d3c5", "metal")
    lay = R("X", 90)
    lathe([(0.27, -0.15), (0.33, -0.175), (0.42, -0.165), (0.455, -0.13), (0.465, 0), (0.455, 0.13), (0.42, 0.165), (0.33, 0.175), (0.27, 0.15)], rubber, 40, lay)
    for k in range(18):
        for s in (-1, 1):
            a = 360 / 18 * (k + (0.5 if s > 0 else 0))
            box(0.065, 0.17, 0.060, rubber, lay @ R("Z", a) @ T(0.462, 0, 0.078 * s) @ R("X", 62 * s) @ R("Z", 0), 0.014, 1)
    for s in (-1, 1):
        q = lay if s > 0 else lay @ R("X", 180)
        torus(0.345, 0.012, dark, q @ T(0, 0, 0.172), 36, 6)
        lathe([(0.285, 0.13), (0.285, 0.165), (0.262, 0.170), (0.240, 0.150), (0.235, 0.05), (0, 0.05)], rim, 36, q)
        lathe([(0, 0.155), (0.055, 0.150), (0.075, 0.125), (0.080, 0.05)], mat("ffc53a", "metal"), 20, q)
        for k in range(5):
            box(0.185, 0.070, 0.05, rim, q @ R("Z", 72 * k + 18) @ T(0.145, 0, 0.098), 0.016, 2)
            ball(0.016, mat("f4f7fb"), q @ R("Z", 72 * k + 54) @ T(0.10, 0, 0.062), 10)
            box(0.10, 0.10, 0.006, mat("0c5f63"), q @ R("Z", 72 * k + 54) @ T(0.165, 0, 0.052), 0.002, 1)

def barrel():
    n = 14
    r = lambda z: 0.345 + 0.085 * (1 - (z / 0.5) ** 2)
    a, b = mat("f08a1d", "wood"), mat("d96f12", "wood")
    for k in range(n):
        bm = bmesh.new()
        rows = []
        w = TAU / n * 0.5
        zs = [-0.49 + 0.98 * i / 8 for i in range(9)]
        for z in zs: rows.append([bm.verts.new(((r(z) + e) * C(TAU * k / n + t), (r(z) + e) * Sn(TAU * k / n + t), z)) for t, e in ((-w * 0.97, -0.05), (-w * 0.97, -0.010), (-w * 0.80, 0.004), (0, 0.011), (w * 0.80, 0.004), (w * 0.97, -0.010), (w * 0.97, -0.05))])
        for x, y in zip(rows, rows[1:]):
            for j in range(6): bm.faces.new((x[j], x[j + 1], y[j + 1], y[j]))
        bm.faces.new(rows[0]); bm.faces.new(rows[-1])
        keep(bm, a if k % 2 else b)
    for z, h in ((-0.31, 0.075), (0.31, 0.075), (-0.46, 0.06), (0.46, 0.06)):
        q = [(r(z - h / 2) - 0.02, z - h / 2), (r(z - h / 2) + 0.022, z - h / 2), (r(z + h / 2) + 0.022, z + h / 2), (r(z + h / 2) - 0.02, z + h / 2)]
        lathe(q, mat("7f8fa8", "metal"), 32)
        if abs(z) < 0.4:
            for k in range(8): ball(0.019, mat("c3cede", "metal"), R("Z", 45 * k + 20) @ T(r(z) + 0.024, 0, z), 10)
    for s in (1, -1):
        q = Matrix.Identity(4) if s > 0 else R("X", 180)
        for k in range(5):
            x = -0.27 + 0.135 * k
            l = 2 * math.sqrt(max(0.01, 0.335 ** 2 - (abs(x) + 0.05) ** 2))
            box(0.128, l, 0.04, mat("e5382d" if k % 2 else "cf2a24", "wood"), q @ T(x, 0, 0.455), 0.012, 1)
        lathe([(0, 0.44), (0.345, 0.44)], mat("7c1512"), 28, q)
    both(lambda q: emblem(BANG, mat("fff3d6"), 0.014, q, lambda x, z: -math.sqrt((r(z) + 0.008) ** 2 - x * x), 2))
    both(lambda q: emblem(round_(0.035, 14), mat("fff3d6"), 0.014, q @ T(0, 0, -0.14), lambda x, z: -math.sqrt((r(z - 0.14) + 0.008) ** 2 - x * x), 1))
BANG = [(-0.055, 0.20), (0.055, 0.20), (0.030, -0.07), (-0.030, -0.07)]

def beach():
    cols = ["f2352f", "12c9bd", "ffd02a", "f2352f", "12c9bd", "ffd02a"]
    for k in range(6):
        bm = bmesh.new()
        m, n = 6, 16
        g = [[bm.verts.new((0.5 * C(p) * C(t), 0.5 * C(p) * Sn(t), 0.5 * Sn(p))) for t in [TAU / 6 * (k + j / m) for j in range(m + 1)]] for p in [math.radians(-80 + 160 * i / n) for i in range(n + 1)]]
        for x, y in zip(g, g[1:]):
            for j in range(m): bm.faces.new((x[j], x[j + 1], y[j + 1], y[j]))
        keep(bm, mat(cols[k]))
        t = TAU / 6 * k
        tube([(0.5 * C(p) * C(t), 0.5 * C(p) * Sn(t), 0.5 * Sn(p)) for p in [math.radians(-78 + 156 * i / 18) for i in range(19)]], 0.007, mat("fff6e0"), 5)
    for s in (1, -1): lathe([(0, 0.512), (0.06, 0.508), (0.095, 0.494), (0.10, 0.47)], mat("fff6e0"), 24, Matrix.Identity(4) if s > 0 else R("X", 180))
    lathe([(0, 0.535), (0.020, 0.532), (0.026, 0.50)], mat("ffd02a"), 14)

def neck(z, r, h, m): lathe([(r * 0.8, z - 0.03), (r, z), (r, z + h * 0.8), (r * 0.86, z + h), (0, z + h)], m, 24)

def lever(z, m, ring):
    """The cap, the handle and the ring of a grenade."""
    box(0.17, 0.13, 0.10, m, T(0, 0, z + 0.05), 0.025)
    tube([(0.06, 0, z + 0.09), (0.16, 0, z + 0.10), (0.25, 0, z + 0.02), (0.33, 0, z - 0.14), (0.355, 0, z - 0.27)], 0.026, m, 8)
    torus(0.068, 0.014, ring, T(-0.155, 0, z + 0.045) @ R("X", 90), 20, 8)

def freeze():
    ball(0.42, mat("35a8ff", "frost"), T(0, 0, -0.05), 32)
    hull = mat("1747d1")
    for s in (-1, 1): lathe([(x, z - 0.05) for x, z in [(0.418 * C(math.radians(t)) + e, 0.418 * Sn(math.radians(t))) for t, e in ((s * 30, 0), (s * 31, 0.030), (s * 42, 0.034), (s * 44, 0))]], hull, 32)
    for k in range(4):
        t = 90 * k + 45
        tube([(0.428 * C(math.radians(p)) * C(math.radians(t)), 0.428 * C(math.radians(p)) * Sn(math.radians(t)), 0.428 * Sn(math.radians(p)) - 0.05) for p in range(-72, 73, 12)], 0.034, hull, 8)
    lathe([(0, -0.48), (0.17, -0.47), (0.20, -0.44), (0.16, -0.40)], hull, 24)
    neck(0.33, 0.15, 0.10, hull)
    lever(0.42, mat("d5e2f4", "metal"), mat("ffc53a", "metal"))
    def sign(q):
        emblem(round_(0.215, 28), mat("1b56e6"), 0.012, q, on_ball(0.42, -0.05), 2)
        for k in range(6):
            a = math.radians(60 * k + 30)
            turn = lambda p: (p[0] * C(a) - p[1] * Sn(a), p[0] * Sn(a) + p[1] * C(a) - 0.05)
            emblem([turn(p) for p in [(0, -0.017), (0.18, -0.015), (0.18, 0.015), (0, 0.017)]], mat("ffffff"), 0.024, q, on_ball(0.42, -0.05), 1)
            for s in (-1, 1): emblem([turn(p) for p in [(0.085, 0), (0.135, s * 0.065), (0.155, s * 0.048), (0.112, 0)]], mat("ffffff"), 0.024, q, on_ball(0.42, -0.05), 1)
    global SIGN_Z; both(lambda q: sign(q))

def stun():
    ball(0.42, mat("23263a"), T(0, 0, -0.05), 32)
    y = mat("ffcb14")
    lathe([(0.418 * C(math.radians(t)) + e, 0.418 * Sn(math.radians(t)) - 0.05) for t, e in ((38, 0), (39, 0.030), (58, 0.034), (60, 0))], y, 32)
    lathe([(0.418 * C(math.radians(t)) + e, 0.418 * Sn(math.radians(t)) - 0.05) for t, e in ((-38, 0), (-39, 0.030), (-62, 0.030), (-64, 0))], y, 32)
    for k in range(4):
        t = 90 * k + 45
        tube([(0.424 * C(math.radians(p)) * C(math.radians(t)), 0.424 * C(math.radians(p)) * Sn(math.radians(t)), 0.424 * Sn(math.radians(p)) - 0.05) for p in range(-44, 45, 11)], 0.045, y, 8)
        ball(0.026, mat("23263a"), R("Z", 90 * k) @ T(0.325, 0, 0.26), 10)
    neck(0.32, 0.17, 0.08, y)
    lathe([(0.10, 0.38), (0.19, 0.40), (0.20, 0.47), (0.17, 0.51), (0.10, 0.49), (0, 0.49)], mat("2fe6cf", "frost"), 8)
    both(lambda q: emblem(poly(BOLT, 0.50, 0, -0.05), mat("ffd81f"), 0.026, q, on_ball(0.42, -0.05), 2))

def swirl(turns, r, w, n=40, tail=0.0):
    return ribbon([((r * (1 - 0.86 * k / n)) * C(-TAU * turns * k / n + 2.4), (r * (1 - 0.86 * k / n)) * Sn(-TAU * turns * k / n + 2.4)) for k in range(n + 1)], lambda k: w * (0.35 + 0.65 * Sn(math.pi * min(1, k * 1.15 + 0.05)) if k < 0.85 else w and 0.45))

def tornado():
    sea, deep, white = mat("17c6cf"), mat("0c8fa6"), mat("f2fbff")
    ball(0.40, sea, T(0, 0, -0.03), 32)
    # Bands of wind, each tilted another way.
    for z, tilt, turn in ((-0.20, 9, 0), (0.0, -8, 70), (0.19, 10, 140)):
        rr = math.sqrt(0.40 ** 2 - z * z)
        torus(rr + 0.002, 0.036, deep, T(0, 0, z - 0.03) @ R("Z", turn) @ R("X", tilt), 36, 8)
    torus(0.33, 0.05, mat("c9a6ff", "frost"), T(0, 0, -0.37), 32, 10)
    torus(0.22, 0.045, mat("e6d4ff", "frost"), T(0, 0, -0.43), 28, 10)
    neck(0.33, 0.14, 0.09, deep)
    lever(0.41, mat("e3ecf7", "metal"), mat("ffc53a", "metal"))
    def sign(q):
        emblem(round_(0.225, 28), deep, 0.050, q @ T(0, 0, -0.03), on_ball(0.40), 2)
        emblem(swirl(1.9, 0.19, 0.030), white, 0.066, q @ T(0, 0, -0.03), on_ball(0.40), 1)
    both(sign)

def stink():
    ball(0.42, mat("8fd014"), T(0, 0, -0.05), 32)
    dark = mat("7a1fa8")
    lathe([(0, -0.485)] + [(0.432 * C(math.radians(t)), 0.432 * Sn(math.radians(t)) - 0.05) for t in range(-84, -33, 7)] + [(0.40, -0.285)], dark, 32, None, lambda k, z: 1.0)
    for k in range(8):                                                       # the slime runs up in drops
        t = math.radians(45 * k + 12)
        p = math.radians(-34 + (k % 3) * 5)
        ball(0.072, dark, T(0.395 * C(p) * C(t), 0.395 * C(p) * Sn(t), 0.395 * Sn(p) - 0.05), 14)
    for k in range(5):
        t, p = math.radians(72 * k + 50), math.radians(28 + 12 * (k % 2))
        ball(0.042, mat("b7f03a"), T(0.40 * C(p) * C(t), 0.40 * C(p) * Sn(t), 0.40 * Sn(p) - 0.05), 12)
    neck(0.33, 0.17, 0.08, dark)
    torus(0.165, 0.030, mat("9b35cf"), T(0, 0, 0.35), 26, 8)
    lathe([(0.10, 0.40), (0.115, 0.44), (0.105, 0.50), (0, 0.52)], mat("a8ea2c"), 20)
    def sign(q):
        emblem(round_(0.215, 28), mat("3b1256"), 0.012, q @ T(0, 0, -0.03), on_ball(0.42, -0.02), 2)
        for x in (-0.095, 0.0, 0.095):                                       # three wisps of smell
            emblem(ribbon([(x + 0.030 * Sn(k * 0.72), -0.125 + 0.25 * k / 12) for k in range(13)], lambda k: 0.020 * (1 - 0.6 * k)), mat("fff3d6"), 0.028, q @ T(0, 0, -0.03), on_ball(0.42, -0.02), 1)
    both(sign)

def glove():
    gold, red, dark = mat("ffc01f", "metal"), mat("ee2030"), mat("b40f22")
    lathe([(0, 0), (0.19, 0), (0.215, 0.02), (0.215, 0.07), (0.18, 0.105), (0, 0.11)], gold, 28)
    for k in range(8): ball(0.022, mat("fff0b8"), R("Z", 45 * k) @ T(0.212, 0, 0.045), 10)
    tube([(0.115 * C(TAU * k / 16), 0.115 * Sn(TAU * k / 16), 0.10 + 0.27 * k / 64) for k in range(65)], 0.021, mat("b9c6da", "metal"), 8)
    up = T(0, 0, 0.37)
    lathe([(0, 0), (0.13, 0), (0.155, 0.02), (0.155, 0.10), (0.14, 0.12), (0, 0.12)], mat("fff6e6"), 28, up)
    torus(0.152, 0.014, red, up @ T(0, 0, 0.06), 28, 8)
    def fist(bulge, m, move):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=30, v_segments=20, radius=1.0)
        for v in bm.verts:
            c = v.co
            c.x *= 0.215 * (1 + 0.10 * c.z); c.y *= 0.26 if c.y < 0 else 0.20; c.z *= 0.235
        keep(bm, m, True, move)
    fist(0, red, T(0, -0.035, 0.66))
    for x in (-0.075, 0.0, 0.075): tube([(x, -0.035 - 0.262 * C(t) * (1 - abs(x) * 1.0), 0.66 + 0.232 * Sn(t)) for t in [math.radians(a) for a in range(-16, 62, 8)]], lambda k: 0.008 * Sn(math.pi * k) + 0.002, dark, 6)
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=1.0)
    for s in (1,): keep(bm, red, True, T(-0.185, -0.11, 0.60) @ R("X", -24) @ R("Y", 12) @ Sc(0.082, 0.095, 0.155))
    emblem(star(5, 0.085, 0.040), mat("ffd23a"), 0.014, T(0, 0, 0.69) @ R("Z", 180), lambda x, z: -math.sqrt(max(0.0001, 1 - (x / 0.215) ** 2 - ((z + 0.03) / 0.235) ** 2)) * 0.20 + 0.035, 1)

def mystery():
    red, gold, orange = mat("e0361c", "wood"), mat("ffb61c", "metal"), mat("ff7a1a")
    box(0.84, 0.84, 0.52, red, T(0, 0, -0.17), 0.04)
    for z in (-0.40, 0.06): 
        for s in range(4): box(0.86, 0.06, 0.075, orange, R("Z", 90 * s) @ T(0, -0.415, z), 0.02)
    for x in (-1, 1):
        for y in (-1, 1):
            box(0.15, 0.15, 0.58, gold, T(x * 0.375, y * 0.375, -0.17), 0.035)
            for z in (-0.40, 0.06): ball(0.026, mat("fff0b8"), T(x * 0.375, y * 0.455, z), 10)
    lid = T(0, 0.0, 0.16)
    box(0.90, 0.90, 0.10, orange, lid, 0.035)
    bm = bmesh.new()
    n = 12
    a = [[bm.verts.new((x, -0.41 * C(math.pi * k / n), 0.045 + 0.20 * Sn(math.pi * k / n))) for k in range(n + 1)] for x in (-0.42, 0.42)]
    for k in range(n): bm.faces.new((a[0][k], a[0][k + 1], a[1][k + 1], a[1][k]))
    bm.faces.new(a[0]); bm.faces.new(a[1])
    keep(bm, red, True, lid)
    for x in (-0.37, 0.0, 0.37): tube([(x, -0.42 * C(math.pi * k / n), 0.045 + 0.215 * Sn(math.pi * k / n)) for k in range(n + 1)], 0.045, gold, 8, lid)
    box(0.20, 0.08, 0.20, gold, T(0, -0.45, 0.13), 0.03)
    ball(0.035, mat("5a1408"), T(0, -0.492, 0.14), 12); box(0.026, 0.02, 0.075, mat("5a1408"), T(0, -0.487, 0.105), 0.005, 1)
    hook = [(0.115 * C(math.radians(t)), 0.085 + 0.105 * Sn(math.radians(t))) for t in range(170, -61, -15)] + [(0.008, -0.055), (0.0, -0.115)]
    for s in range(4):
        q = R("Z", 90 * s) @ T(0, -0.424, -0.165)
        emblem(ribbon(poly(hook, 0.95), 0.032), mat("ffe04a"), 0.022, q, None, 0)
        ball(0.038, mat("ffe04a"), q @ T(0, -0.008, -0.168) @ Sc(1, 0.5, 1), 14)

def potion():
    red, cream = mat("e02a2a"), mat("fff1dc")
    ball(0.40, red, T(0, 0, -0.09), 32)
    lathe([(0, -0.49), (0.22, -0.485), (0.25, -0.455), (0.20, -0.42)], cream, 28)
    lathe([(0.19, 0.24), (0.165, 0.28), (0.155, 0.36), (0, 0.36)], red, 26)
    torus(0.185, 0.040, cream, T(0, 0, 0.255), 28, 10)
    torus(0.165, 0.040, cream, T(0, 0, 0.385), 28, 10)
    lathe([(0.10, 0.37), (0.13, 0.40), (0.135, 0.48), (0.11, 0.51), (0, 0.51)], mat("c98243", "wood"), 20)
    both(lambda q: emblem(poly(PLUS, 0.42, 0, -0.10), mat("ffffff"), 0.026, q, on_ball(0.40, -0.09), 2))
    for s in (-1, 1): emblem(HEART, mat("ffc0b8"), 0.018, R("Z", 90 * s) @ T(0, 0, -0.09), on_ball(0.40), 2)
    for x, z, r in ((-0.20, 0.13, 0.05), (-0.265, 0.035, 0.026)):
        d = Vector((x, -math.sqrt(0.16 - x * x - z * z), z)); ball(r, mat("ffb9ae"), T(d.x, d.y, d.z - 0.09) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Sc(1, 1, 0.25), 14)
HEART = [(0, -0.13), (-0.13, 0.01), (-0.135, 0.07), (-0.095, 0.11), (-0.045, 0.105), (0, 0.06), (0.045, 0.105), (0.095, 0.11), (0.135, 0.07), (0.13, 0.01)]

def speed():
    lathe([(0, -0.485), (0.25, -0.485), (0.28, -0.46), (0.28, 0.20), (0.25, 0.25), (0, 0.25)], mat("ff6a14"), 32)
    for z in (-0.455, 0.215): torus(0.272, 0.026, mat("dfe7f2", "metal"), T(0, 0, z), 32, 8)
    for z in (-0.36, 0.13): lathe([(0.279, z - 0.025), (0.287, z - 0.02), (0.287, z + 0.02), (0.279, z + 0.025)], mat("ffd02a"), 32)
    lathe([(0.15, 0.24), (0.225, 0.26), (0.232, 0.30), (0.232, 0.41), (0.20, 0.445), (0, 0.45)], mat("10b3a6"), 32, None, lambda k, z: 1.0 if k % 2 or z < 0.28 else 0.93)
    lathe([(0, 0.475), (0.10, 0.47), (0.12, 0.44)], mat("2fe6cf"), 20)
    def sign(q): emblem(poly(BOLT, 0.47, 0, -0.115), mat("ffe62e"), 0.024, q, lambda x, z: -math.sqrt(0.281 ** 2 - min(x * x, 0.07)), 2)
    for k in range(3): sign(R("Z", 120 * k))

def shield():
    gold, blue = mat("ffbe1e", "metal"), mat("1c50d6")
    lay = R("X", 90)
    lathe([(0, 0.085), (0.20, 0.075), (0.36, 0.030), (0.38, 0.0), (0.36, -0.030), (0.20, -0.075), (0, -0.085)], blue, 40, lay)
    torus(0.405, 0.068, gold, lay, 44, 12)
    for k in range(4): box(0.14, 0.15, 0.17, gold, lay @ R("Z", 90 * k) @ T(0, 0.425, 0), 0.035)
    for k in range(8): ball(0.022, mat("fff0b8"), R("Y", 45 * k + 22.5) @ T(0, -0.066, 0.405), 10)
    for k in range(8): ball(0.022, mat("fff0b8"), R("Y", 45 * k + 22.5) @ T(0, 0.066, 0.405), 10)
    dome = lambda x, z: -(0.088 - 0.36 * (x * x + z * z) * 1.2)
    def sign(q):
        emblem(poly(SHIELD, 0.50), mat("8fc1ff"), 0.010, q, dome, 2)
        emblem(poly(SHIELD, 0.40), mat("ffffff"), 0.024, q, dome, 2)
        emblem(star(5, 0.095, 0.042), mat("ffbe1e"), 0.036, q, dome, 1)
    both(sign)

def teamheal():
    green, cream = mat("17a672"), mat("fff1dc")
    ball(0.42, green, T(0, 0, -0.06), 32)
    lathe([(0.418 * C(math.radians(t)) + e, 0.418 * Sn(math.radians(t)) - 0.06) for t, e in ((42, 0), (43, 0.026), (58, 0.030), (60, 0))], cream, 32)
    lathe([(0, -0.50), (0.18, -0.488), (0.235, -0.445), (0.23, -0.40)], cream, 28)
    neck(0.31, 0.165, 0.10, cream)
    tube([(0, 0, 0.40), (0.0, 0, 0.45), (0.04, 0, 0.50), (0.11, 0, 0.515), (0.165, 0, 0.475)], 0.026, mat("d8b981", "wood"), 8)
    ball(0.045, mat("7dffc4"), T(0.185, 0, 0.452), 12)
    for k in range(3): emblem(poly(PLUS, 0.38, 0, -0.07), mat("ffffff"), 0.026, R("Z", 120 * k), on_ball(0.42, -0.06), 2)
    for k in range(3): emblem(poly(PLUS, 0.13, 0, 0.0), mat("a6ffd6"), 0.020, R("Z", 120 * k + 60), on_ball(0.42, -0.06), 1)

def superstar():
    bm = bmesh.new()
    n = 5
    def at(t, k): return None
    outline = []
    for k in range(10):                                                     # soft points
        r0, t0 = (0.52, 90 + 36 * k) if k % 2 == 0 else (0.265, 90 + 36 * k)
        spread = 7 if k % 2 == 0 else 9
        for d in (-1, 0, 1):
            r = r0 - (0.030 if k % 2 == 0 else -0.022) * abs(d)
            outline.append((r * C(math.radians(t0 + d * spread)), r * Sn(math.radians(t0 + d * spread))))
    rings = [(1.0, 0.0), (0.97, 0.055), (0.88, 0.095), (0.62, 0.135), (0.32, 0.160)]
    for s in (1, -1):
        rows = [[bm.verts.new((x * f, -s * d, z * f)) for x, z in outline] for f, d in rings]
        mid = bm.verts.new((0, -s * 0.168, 0))
        m = len(outline)
        for a, b in zip(rows, rows[1:]):
            for k in range(m): bm.faces.new((a[k], a[(k + 1) % m], b[(k + 1) % m], b[k]))
        for k in range(m): bm.faces.new((rows[-1][k], rows[-1][(k + 1) % m], mid))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    keep(bm, mat("ffc814"))
    for s in (0, 180):
        for x in (-0.085, 0.085):                                           # a friendly face on both sides
            ball(1, mat("2b1a10"), R("Z", s) @ T(x, -0.158, 0.03) @ Sc(0.030, 0.016, 0.062), 14)
            ball(0.011, mat("ffffff"), R("Z", s) @ T(x + 0.008, -0.172, 0.055), 8)
        tube([(0.075 * C(math.radians(t)), -0.160 - 0.004, -0.055 + 0.055 * Sn(math.radians(t))) for t in range(200, 341, 14)], 0.011, mat("2b1a10"), 6, R("Z", s))
        for x in (-0.155, 0.155): ball(1, mat("ff8a3c"), R("Z", s) @ T(x, -0.145, -0.035) @ Sc(0.036, 0.014, 0.024), 12)

def tnt():
    red, cream = mat("e3262b"), mat("fff0d2")
    for k in range(3):
        q = R("Z", 120 * k + 30) @ T(0.185, 0, 0)
        lathe([(0, -0.46), (0.145, -0.46), (0.165, -0.435), (0.165, 0.245), (0.145, 0.27), (0, 0.27)], red, 24, q)
        for s, z in ((1, 0.27), (-1, -0.46)): torus(0.118, 0.014, mat("a8151c"), q @ T(0, 0, z), 20, 6)
        lathe([(0, 0.283), (0.050, 0.280), (0.060, 0.262)], cream, 14, q)
    # The band follows the three sticks.
    for z, h, m, e in ((-0.095, 0.20, cream, 0.0), (-0.17, 0.022, mat("e0a93a"), 0.006), (-0.02, 0.022, mat("e0a93a"), 0.006)):
        bm = bmesh.new(); pts = []
        for k in range(3):
            c = math.radians(120 * k + 30)
            for d in range(-60, 61, 15): pts.append((0.185 * C(c) + (0.178 + e) * C(c + math.radians(d)), 0.185 * Sn(c) + (0.178 + e) * Sn(c + math.radians(d))))
        rows = [[bm.verts.new((x, y, zz)) for x, y in pts] for zz in (z - h / 2, z + h / 2)]
        for k in range(len(pts)): bm.faces.new((rows[0][k], rows[0][(k + 1) % len(pts)], rows[1][(k + 1) % len(pts)], rows[1][k]))
        keep(bm, m, True)
    def sign(q):
        flat = lambda x, z: -(0.185 * 0.5 + 0.178)
        for x, p in ((-0.125, TEE), (0.0, EN), (0.125, TEE)): emblem(poly(p, 0.115, x, -0.095), mat("2a1712"), 0.012, q, flat, 0)
    for k in range(3): sign(R("Z", 120 * k))
    tube([(0, 0, 0.10), (0.0, 0, 0.30), (0.03, 0.0, 0.37), (0.10, 0, 0.41), (0.13, 0, 0.47), (0.10, 0, 0.53)], 0.026, mat("e9cf95", "wood"), 8)
    ball(0.050, mat("ffb21e"), T(0.095, 0, 0.545), 12); ball(0.030, mat("fff3a8"), T(0.085, -0.035, 0.56), 10)
TEE = [(-.42, .5), (.42, .5), (.42, .24), (.14, .24), (.14, -.5), (-.14, -.5), (-.14, .24), (-.42, .24)]
EN = [(-.42, .5), (-.18, .5), (.18, -.08), (.18, .5), (.42, .5), (.42, -.5), (.18, -.5), (-.18, .08), (-.18, -.5), (-.42, -.5)]

ITEMS = {3: tnt, 4: bowling, 5: pan, 8: tire, 9: barrel, 10: beach, 11: freeze, 12: stun, 15: tornado, 17: stink, 18: glove, 20: mystery, 21: potion, 22: speed, 23: shield, 24: teamheal, 25: superstar}

def old_box(number):
    with open(os.path.join(OUT, "%02d.raw" % number), "rb") as f:
        n, _ = struct.unpack("<II", f.read(8))
        p = np.frombuffer(f.read(n * 32), "<f4").reshape(-1, 8)[:, :3]
    return p.min(0), p.max(0)

def build(number, sheet):
    start = time.time()
    PARTS.clear()
    ITEMS[number]()
    for o in bpy.context.selected_objects: o.select_set(False)
    for o in PARTS: o.select_set(True)
    bpy.context.view_layer.objects.active = PARTS[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    me = o.data
    me.set_sharp_from_angle(angle=math.radians(50))
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.quads_convert_to_tris()
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.006, area_weight=0.3)
    bpy.ops.object.mode_set(mode="OBJECT")
    im = bpy.data.images.new("bake%d" % number, CELL, CELL)
    for m in me.materials: m.node_tree.nodes["TARGET"].image = im; m.node_tree.nodes.active = m.node_tree.nodes["TARGET"]
    bpy.ops.object.bake(type="EMIT", margin=6, use_clear=True)
    a = np.empty(CELL * CELL * 4, np.float32); im.pixels.foreach_get(a)
    col, row = (number - 1) % ROW, (number - 1) // ROW
    x0, y0 = col * STEP, row * STEP
    sheet[y0:y0 + STEP, x0:x0 + STEP, :3] = np.pad(a.reshape(CELL, CELL, 4)[:, :, :3], ((PAD, PAD), (PAD, PAD), (0, 0)), "edge")
    p = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", p); p = p.reshape(-1, 3)
    # As long as the old one, and held at the same place.
    lo, hi = old_box(number)
    k = (hi - lo).max() / (p.max(0) - p.min(0)).max()
    p *= k
    if number in (5, 18): p[:, 2] += lo[1] - p[:, 2].min()
    else: p -= (p.min(0) + p.max(0)) / 2
    me.calc_loop_triangles()
    n = np.empty(len(me.loops) * 3, np.float32); me.corner_normals.foreach_get("vector", n); n = n.reshape(-1, 3)
    uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
    seen, v, t = {}, [], []
    for tri in me.loop_triangles:
        one = []
        for loop, vi in zip(tri.loops, tri.vertices):
            m, u = n[loop].tolist(), uv[loop].tolist()
            key = (vi, round(u[0], 4), round(u[1], 4), round(m[0], 1), round(m[1], 1), round(m[2], 1))
            if key not in seen:
                seen[key] = len(v)
                q = p[vi].tolist()
                v.append((q[0], q[2], -q[1], m[0], m[2], -m[1], (x0 + PAD + u[0] * CELL) / SIZE, 1 - (y0 + PAD + u[1] * CELL) / SIZE))
            one.append(seen[key])
        t += [one[0], one[2], one[1]]
    with open(os.path.join(OUT, "%02d.raw" % number), "wb") as f:
        f.write(struct.pack("<II", len(v), len(t))); f.write(np.array(v, "<f4").tobytes()); f.write(np.array(t, "<i4").tobytes())
    print(number, ITEMS[number].__name__, len(v), "vertices", len(t) // 3, "triangles", round(time.time() - start, 1), "s")
    bpy.data.objects.remove(o)

log = open(os.path.join(OUT, "remade.txt"), "w", buffering=1)
sys.stdout = log
try:
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    s = bpy.context.scene
    s.render.engine = "CYCLES"; s.cycles.samples = 12; s.cycles.use_denoising = False
    im = bpy.data.images.load(os.path.join(OUT, "items.png"))
    sheet = np.empty(SIZE * SIZE * 4, np.float32); im.pixels.foreach_get(sheet); sheet = sheet.reshape(SIZE, SIZE, 4)
    for number in ONLY or ITEMS:
        try: build(number, sheet)
        except Exception: traceback.print_exc(file=log)
    new = bpy.data.images.new("items", SIZE, SIZE)
    new.pixels.foreach_set(sheet.ravel())
    new.filepath_raw = os.path.join(OUT, "items.png"); new.file_format = "PNG"; new.save()
    print("DONE")
except Exception: traceback.print_exc(file=log); print("DONE")
log.close()
