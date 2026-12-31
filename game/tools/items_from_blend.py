"""Step 1 of 2: reads Crazy_Llama_25_Meshy_Objects.blend (never saves it) and writes raw meshes and one picture with all textures.
blender --background --factory-startup --disable-autoexec FILE.blend --python items_from_blend.py -- OUTPUT_FOLDER
Step 2 is make_items.gd."""
import bpy, math, os, struct, sys, time
import numpy as np
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1]
SIZE, CELL, PAD, ROW = 2048, 384, 12, 5            # five by five textures, each with a border so that neighbours do not bleed in
STEP = CELL + 2 * PAD
turn = lambda axis, deg: Matrix.Rotation(math.radians(deg), 3, axis)

def deepen(p, k, body=9.0, rest=1.0):
    """The generator made some round things flat, seen from the front only. k: how much deeper, up to the height `body`."""
    w = np.clip((body - p[:, 2]) / 0.08, 0, 1)
    p[:, 1] *= rest + (k - rest) * w
    return p

def ball(p, radius=0.35, power=3.2):
    """The bowling ball is a thick coin. Its outline is followed from the front over the rim to the back and laid on a ball."""
    half = np.abs(p[:, 1]).max()
    x, z = p[:, 0], p[:, 2] - radius
    r = np.hypot(x, z)
    a, b = np.minimum(r / radius, 1.2), np.abs(p[:, 1]) / half
    size = (a ** power + b ** power) ** (1 / power)                          # below 1: inside, such as the finger holes
    along = np.linspace(0, math.pi / 2, 400)
    cr, cy = radius * np.sin(along) ** (2 / power), half * np.cos(along) ** (2 / power)
    length = np.concatenate([[0], np.cumsum(np.hypot(np.diff(cr), np.diff(cy)))])
    at = np.arctan2(a ** (power / 2), b ** (power / 2))
    polar = np.interp(at, along, length / length[-1]) * math.pi / 2
    polar = np.where(p[:, 1] > 0, math.pi - polar, polar)                   # the front looks along -Y
    out = np.where(size > 0.97, radius, radius - (0.97 - size) * half * 1.6)
    n = np.maximum(r, 1e-6)
    return np.stack([out * np.sin(polar) * x / n, -out * np.cos(polar), out * np.sin(polar) * z / n + radius], 1)

# What is held like a club stands upright, with the grip at the origin. The launcher, the glove and the question mark point to the front.
SHAPE = {4: ball, 11: lambda p: deepen(p, 1.95, 0.63, 1.15), 15: lambda p: deepen(p, 1.5, 0.66, 1.0), 19: lambda p: deepen(p, 1.95, 0.52, 1.1), 21: lambda p: deepen(p, 1.3)}
TURN = {2: turn("Z", -90), 5: Matrix(((0, 1, 0), (0, 0, -1), (-1, 0, 0))), 18: turn("Z", -90), 20: turn("Z", -90)}

def shrink(a, to):
    """Every new pixel is the mean of the old ones it covers."""
    for _ in range(2):
        n = len(a)
        total = np.concatenate([np.zeros((1,) + a.shape[1:]), np.cumsum(a, 0, dtype=np.float64)])
        edge = np.linspace(0, n, to + 1)
        i = np.minimum(edge.astype(int), n - 1)
        at = total[i] + (total[i + 1] - total[i]) * (edge - i)[:, None, None]
        a = (np.diff(at, axis=0) * to / n).transpose(1, 0, 2)
    return a

def corners(me):
    uv, n = np.empty(len(me.loops) * 2, np.float32), np.empty(len(me.loops) * 3, np.float32)
    me.uv_layers.active.data.foreach_get("uv", uv)
    me.corner_normals.foreach_get("vector", n)
    return uv.reshape(-1, 2), n.reshape(-1, 3)

def spread(a, w):
    """Fills what has no colour yet from coarser and coarser copies of the picture."""
    if w.all(): return a
    if len(w) % 2: return np.where(w[:, :, None] > 0, a, (a * w[:, :, None]).sum((0, 1)) / max(1, w.sum()))
    four = lambda q: q[0::2, 0::2] + q[1::2, 0::2] + q[0::2, 1::2] + q[1::2, 1::2]
    count = four(w)
    small = spread(four(a * w[:, :, None]) / np.maximum(count, 1)[:, :, None], (count > 0).astype(np.float32))
    big = np.pad(small.repeat(2, 0).repeat(2, 1), ((1, 1), (1, 1), (0, 0)), "edge")
    big = (big[:-2, 1:-1] + big[2:, 1:-1] + big[1:-1, :-2] + big[1:-1, 2:] + 2 * big[1:-1, 1:-1]) / 6
    return np.where(w[:, :, None] > 0, a, big)

def fill_sides(a, p, me):
    """Many pictures are one view of the object, laid through it from front to back. What the view did not show, the sides, got pale
    stripes from around the object. There the colours of its edge go on."""
    uv = corners(me)[0][[l for t in me.loop_triangles for l in t.loops]]
    at = p[[v for t in me.loop_triangles for v in t.vertices]]
    fit, *_ = np.linalg.lstsq(np.c_[at, np.ones(len(at))], uv, rcond=None)
    off = np.abs(np.c_[at, np.ones(len(at))] @ fit - uv).mean()
    if off > 0.02: return a, False                 # a picture with a piece for every side
    look = np.cross(fit[:3, 0], fit[:3, 1])
    look /= np.linalg.norm(look)
    seen = np.zeros((CELL, CELL), bool)
    for k in range(0, len(at), 3):
        n = np.cross(at[k + 1] - at[k], at[k + 2] - at[k])
        if abs(n @ look) < 0.45 * np.linalg.norm(n): continue
        q = uv[k:k + 3] * CELL - 0.5
        lo, hi = np.maximum(np.floor(q.min(0)).astype(int), 0), np.minimum(np.ceil(q.max(0)).astype(int) + 1, CELL)
        gx, gy = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
        d = (q[1, 1] - q[2, 1]) * (q[0, 0] - q[2, 0]) + (q[2, 0] - q[1, 0]) * (q[0, 1] - q[2, 1])
        if abs(d) < 1e-9: continue
        s = ((q[1, 1] - q[2, 1]) * (gx - q[2, 0]) + (q[2, 0] - q[1, 0]) * (gy - q[2, 1])) / d
        t = ((q[2, 1] - q[0, 1]) * (gx - q[2, 0]) + (q[0, 0] - q[2, 0]) * (gy - q[2, 1])) / d
        seen[lo[1]:hi[1], lo[0]:hi[0]] |= (s >= -0.02) & (t >= -0.02) & (s + t <= 1.02)
    for _ in range(4):                              # the very edge is pale already
        seen = np.logical_and.reduce([seen] + [np.roll(seen, k, x) for x in (0, 1) for k in (1, -1)])
    a = spread(a, seen.astype(np.float32))
    return a, True

def item(number, o, sheet):
    start = time.time()
    me = o.data
    me.calc_loop_triangles()
    p = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3)
    flat = p.copy()
    if number in SHAPE:
        p = SHAPE[number](p)
        me.vertices.foreach_set("co", p.ravel())
        me.update()
    spin = TURN.get(number, Matrix.Identity(3))
    if number == 1:         # it lies on its side: from the middle of the head to the end of the handle becomes straight down
        end, head = p[p[:, 1] < p[:, 1].min() + 0.06].mean(0), p[p[:, 1] > p[:, 1].max() - 0.45].mean(0)
        d = end - head
        spin = Matrix.Rotation(math.atan2(-1, 0) - math.atan2(d[2], d[1]), 3, "X")
    m = np.array(spin)
    p = p @ m.T
    lo, hi = p.min(0), p.max(0)
    p -= (lo + hi) / 2
    if number in (1, 5, 18):                         # the hand closes 0.28 above the lower end
        low = p[p[:, 2] < p[:, 2].min() + 0.3].mean(0)
        p -= np.array([low[0], low[1], p[:, 2].min() + {1: 0.24, 5: 0.28, 18: 0.06}[number]])
    if number == 10: p *= 1.5
    image = next(n.image for n in me.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
    w, h = image.size
    a = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(a)
    a = shrink(a.reshape(h, w, 4)[:, :, :3], CELL)
    a, one_view = fill_sides(a, flat, me)
    col, row = (number - 1) % ROW, (number - 1) // ROW
    x0, y0 = col * STEP, row * STEP
    sheet[y0:y0 + STEP, x0:x0 + STEP, :3] = np.pad(a, ((PAD, PAD), (PAD, PAD), (0, 0)), "edge")
    uvs, normals = corners(me)
    normals = normals @ m.T
    seen, v, t = {}, [], []
    out = 0
    for tri in me.loop_triangles:
        one = []
        for loop, vi in zip(tri.loops, tri.vertices):
            n, u = normals[loop].tolist(), uvs[loop].tolist()
            if not (-0.001 <= u[0] <= 1.001 and -0.001 <= u[1] <= 1.001): out += 1
            key = (vi, round(u[0], 5), round(u[1], 5), round(n[0], 1), round(n[1], 1), round(n[2], 1))
            if key not in seen:
                seen[key] = len(v)
                q = p[vi].tolist()
                # Blender is Z up, the game is Y up. What faces -Y there faces +Z here. Pictures start at the top.
                s, r = (x0 + PAD + min(1, max(0, u[0])) * CELL) / SIZE, 1 - (y0 + PAD + min(1, max(0, u[1])) * CELL) / SIZE
                v.append((q[0], q[2], -q[1], n[0], n[2], -n[1], s, r))
            one.append(seen[key])
        t += [one[0], one[2], one[1]]
    with open(os.path.join(OUT, "%02d.raw" % number), "wb") as f:
        f.write(struct.pack("<II", len(v), len(t)))
        f.write(np.array(v, "<f4").tobytes())
        f.write(np.array(t, "<i4").tobytes())
    print(number, o.name, len(v), "vertices", len(t) // 3, "triangles, size", (p.max(0) - p.min(0)).round(2), "low", p.min(0).round(2), "uv outside", out, "one view" if one_view else "", round(time.time() - start, 1), "s")

log = open(os.path.join(OUT, "log.txt"), "w", buffering=1)
sys.stdout = log
try:
    sheet = np.ones((SIZE, SIZE, 4), np.float32)
    for o in sorted((o for o in bpy.data.objects if o.name.endswith("_Mesh")), key=lambda o: o.name): item(int(o.name[:2]), o, sheet)
    im = bpy.data.images.new("items", SIZE, SIZE)
    im.pixels.foreach_set(sheet.ravel())
    im.filepath_raw = os.path.join(OUT, "items.png")
    im.file_format = "PNG"
    im.save()
    print("DONE")
except Exception:
    import traceback
    traceback.print_exc(file=log)
log.close()
