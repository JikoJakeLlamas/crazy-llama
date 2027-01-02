"""Draws the 16 surfaces of the arenas (steel, planks, snow, moss ...) and writes them as one picture of 4 x 4 squares.
blender --background --factory-startup --python make_surfaces.py -- RAW_FOLDER/surfaces.png     (then make_world.gd)
Each square is 4 x 4 metres and repeats without a seam. Red and green: the slope, blue: how bright (128 = as the arena is coloured),
alpha: how worn. Nothing is photographed or downloaded; everything is worked out here."""
import bpy, math, sys
import numpy as np

OUT = sys.argv[sys.argv.index("--") + 1]
N, M = 512, 512 / 4.0                       # pixels of a square, pixels of a metre
rng = np.random.default_rng(7)
Y, X = np.mgrid[0:N, 0:N].astype(np.float64)
mix = lambda a, b, k: a + (b - a) * k
def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def noise(size, sx=1.0, sy=1.0, octaves=4):
    """Soft clouds of about `size` pixels, 0 to 1, without a seam. Long in x if sy is large, and the other way round."""
    fx, fy = np.meshgrid(np.fft.fftfreq(N), np.fft.fftfreq(N))
    total = np.zeros((N, N))
    for k in range(octaves):
        s = size / 2 ** k
        f = np.fft.fft2(rng.standard_normal((N, N))) * np.exp(-((fx * sy * s) ** 2 + (fy * sx * s) ** 2) * 6.0)
        a = np.real(np.fft.ifft2(f))
        total += a / a.std() * 0.55 ** k
    return np.clip(0.5 + total / total.std() * 0.19, 0, 1)

def cells(count, jitter=1.0, sx=1.0, sy=1.0):
    """Irregular plates: distance to the nearest crack in pixels, a number for each plate, and the way to its middle."""
    n = int(round(math.sqrt(count)))
    gx, gy = np.meshgrid(np.arange(n), np.arange(n))
    p = (np.stack([gx, gy], -1).reshape(-1, 2) + 0.5 + (rng.random((n * n, 2)) - 0.5) * jitter) * N / n
    best = np.full((3, N, N), 1e9); who = np.zeros((N, N), int); way = np.zeros((2, N, N)); second = np.zeros((2, N, N))
    for i, (px, py) in enumerate(p):
        dx = ((X - px + N / 2) % N - N / 2) * sx
        dy = ((Y - py + N / 2) % N - N / 2) * sy
        d = dx * dx + dy * dy
        a = d < best[0]
        b = ~a & (d < best[1])
        second = np.where(a, way, np.where(b, np.stack([dx, dy]), second))
        best[1] = np.where(a, best[0], np.where(b, d, best[1]))
        best[0] = np.where(a, d, best[0])
        who = np.where(a, i, who)
        way = np.where(a, np.stack([dx, dy]), way)
    away = (best[1] - best[0]) / (2 * np.maximum(np.hypot(*(second - way)), 1e-6))
    return away, rng.random(n * n)[who], way, who

def dabs(count, draw, r):
    """Calls draw for small squares anywhere on the picture, across its edges too."""
    for _ in range(count):
        cx, cy = rng.integers(0, N, 2)
        ys, xs = (np.arange(-r, r + 1) + cy) % N, (np.arange(-r, r + 1) + cx) % N
        dy, dx = np.mgrid[-r:r + 1, -r:r + 1]
        draw(np.ix_(ys, xs), dx, dy)

def scratches(a, count, length, width, k):
    def one(at, dx, dy):
        t = rng.random() * math.pi
        u, v = dx * math.cos(t) + dy * math.sin(t), -dx * math.sin(t) + dy * math.cos(t)
        v = v + u * u * rng.uniform(-0.004, 0.004)
        l = length * rng.uniform(0.4, 1.0)
        a[at] += k * np.clip(width + 0.5 - np.abs(v), 0, 1) * step(l, l * 0.6, np.abs(u))
    dabs(count, one, int(length))
    return a

def cracks(count, width, wobble=7.0, some=0.5):
    """Hair cracks: the lines between plates, but only here and there."""
    d, *_ = cells(count)
    wx, wy = (noise(40) - 0.5) * wobble * 4, (noise(40) - 0.5) * wobble * 4
    d = d[(Y + wy).astype(int) % N, (X + wx).astype(int) % N]
    return step(width, width * 0.3, d) * step(some, some + 0.12, noise(130, octaves=2))

def planks(wide, grain, stagger=True):
    """Boards along x, `wide` pixels each. Gives height, brightness and the distance to the next joint."""
    row = (Y // wide).astype(int)
    rows = N // wide
    v = np.minimum(Y % wide, wide - Y % wide)
    joint = (rng.permutation(rows) * N / rows)[row] if stagger else np.zeros((N, N))
    u = np.abs((X - joint + N / 2) % N - N / 2)
    edge = np.minimum(v, u)
    tint = rng.random(rows)[row]
    lines = np.empty((N, N))
    warp = noise(150, 0.35, 1.0, 2)
    for r in range(rows):
        a = np.sin((Y + warp * 46 + r * 37.7) * 2 * math.pi / rng.uniform(9, 15) + rng.random() * 6)
        lines = np.where(row == r, a, lines)
    fibre = noise(26, 0.05, 1.0, 3)
    nail = np.minimum(np.hypot(u - 11, v - wide * 0.27), 99)
    h = step(0, 5, edge) * 5.0 + (lines * 0.35 + (fibre - 0.5) * 2.2) * grain
    a = mix(0.72, 1.0, step(0.5, 4.5, edge)) * (0.93 + tint * 0.14) * (1 + (lines * 0.045 + (fibre - 0.5) * 0.30) * grain)
    h -= step(4.2, 2.6, nail) * 1.5
    a *= 1 - step(4.4, 2.8, nail) * 0.42
    return h, a, edge

def smooth():
    f, c = noise(9, octaves=2), noise(120)
    return f * 0.7, 0.94 + c * 0.12 + (f - 0.5) * 0.05, step(0.66, 0.8, c)

def steel():
    brush = noise(16, 0.05, 1.0, 3)
    c = noise(120)
    gx, gy = np.minimum(X % 256, 256 - X % 256), np.minimum(Y % 256, 256 - Y % 256)
    seam = np.minimum(gx, gy)
    h = (brush - 0.5) * 1.1 + step(1.0, 4.5, seam) * 4.0
    a = (0.90 + c * 0.16) * (1 + (brush - 0.5) * 0.26) * mix(0.58, 1.0, step(0.8, 3.6, seam))
    a *= 1 + step(7.5, 5.0, np.abs(seam - 0)) * step(3.6, 4.6, seam) * 0.14                     # the worn edge of each sheet
    rx, ry = np.abs((X % 64) - 32), np.abs((Y % 64) - 32)
    d = np.minimum(np.hypot(np.abs(gy - 15), rx), np.hypot(np.abs(gx - 15), ry))               # rivets along the seams
    h += step(7.0, 3.0, d) * 3.4
    a *= 1 + step(5.5, 3.5, d) * 0.20 - step(6.0, 7.5, d) * step(11.0, 8.0, d) * 0.26
    s = scratches(np.zeros((N, N)), 46, 46, 0.5, 1.0)
    a += np.clip(s, 0, 1) * 0.16; h -= np.clip(s, 0, 1) * 0.7
    wear = np.clip(step(0.52, 0.78, noise(80)) * 0.8 + step(22, 3, seam) * 0.45 * noise(50), 0, 1)
    return h, a, wear

def tread():
    p = 42.6667
    u, v = X / p, Y / p
    i, j = np.floor(u), np.floor(v)
    fx, fy = (u - i - 0.5) * p, (v - j - 0.5) * p
    way = np.where((i + j) % 2 == 0, 1.0, -1.0)
    a1, b1 = (fx + fy * way) * 0.7071, (fx * way - fy) * 0.7071
    d = (np.abs(a1) / 17.5) ** 1.5 + (np.abs(b1) / 5.6) ** 1.5
    bump = step(1.15, 0.55, d)
    c, f = noise(110), noise(10, octaves=2)
    h = bump * 4.6 + f * 0.6
    a = (0.86 + c * 0.14) * (1 + (f - 0.5) * 0.10) + bump * 0.17 - step(1.9, 1.1, d) * (1 - bump) * 0.16
    s = np.clip(scratches(np.zeros((N, N)), 34, 34, 0.5, 1.0), 0, 1)
    return h, a + s * 0.10, step(0.55, 0.8, c) * (1 - bump * 0.8)

def painted():
    c, f = noise(90), noise(14, octaves=3)
    chip = step(0.735, 0.752, mix(c, f, 0.45))
    rim = step(0.700, 0.735, mix(c, f, 0.45)) * (1 - chip)
    runs = noise(40, 1.0, 0.07, 2)
    h = (f - 0.5) * 0.9 - chip * 2.0
    a = (0.95 + (c - 0.5) * 0.10) * (1 - (runs - 0.5) * 0.14) * (1 - chip * 0.50) + rim * 0.10
    s = np.clip(scratches(np.zeros((N, N)), 30, 36, 0.5, 1.0), 0, 1)
    return h - s, a - s * 0.13, np.clip(chip + step(0.62, 0.86, runs) * 0.35, 0, 1)

def concrete():
    c, f, g = noise(120), noise(12, octaves=3), noise(3.5, octaves=1)
    pit = step(0.80, 0.90, noise(7, octaves=1))
    k = cracks(16, 2.0)
    return (f - 0.5) * 2.2 - pit * 2.2 - k * 3, (0.88 + c * 0.22) * (1 + (g - 0.5) * 0.14) * (1 - pit * 0.2) * (1 - k * 0.45), step(0.55, 0.8, noise(70))

def ceramic():
    c, f = noise(150), noise(60, octaves=3)
    vein = step(0.045, 0.0, np.abs(f - 0.5)) * step(0.35, 0.65, noise(90))
    speck = step(0.83, 0.89, noise(4.5, octaves=1))
    dark = step(0.86, 0.91, noise(5.5, octaves=1))
    k = cracks(9, 1.7, 5, 0.60)
    h = (f - 0.5) * 1.0 - k * 2.6 - dark * 0.6
    return h, (0.95 + (c - 0.5) * 0.14) * (1 - vein * 0.12) * (1 - k * 0.42) + speck * 0.09 - dark * 0.17, np.clip(step(0.58, 0.82, noise(60)) * 0.7 + k, 0, 1)

def boards():
    h, a, edge = planks(64, 0.75)
    f = noise(34, 0.3, 1.0, 3)
    bare = step(0.69, 0.73, f + step(7, 1, edge) * 0.10)                                        # where the paint has gone
    return h - bare * 0.8, mix(a, a * 0.74, bare) , np.clip(bare + step(6, 1, edge) * 0.4, 0, 1)

def fabric():
    p = 64.0
    u, v = (X + Y) / p, (X - Y) / p
    du, dv = np.abs(u - np.round(u)) * p * 0.7071, np.abs(v - np.round(v)) * p * 0.7071
    d = np.minimum(du, dv)
    along = np.where(du < dv, v, u)
    stitch = step(2.0, 1.0, d) * step(0.15, 0.3, np.abs((along * 6) % 1 - 0.5) * 2)
    weave = np.sin(X * math.pi / 2) * np.sin(Y * math.pi / 2)
    c = noise(100)
    pillow = np.sqrt(np.abs(np.sin(u * math.pi) * np.sin(v * math.pi)))
    return pillow * 7 + weave * 0.2, (0.80 + pillow * 0.20 + (c - 0.5) * 0.10) * (1 + weave * 0.03) + stitch * 0.16, step(0.6, 0.85, c)

def grass():
    h, a = noise(60) * 3, 0.72 + noise(110) * 0.22
    def blade(at, dx, dy):
        t = rng.normal(-1.57, 0.55)
        u, v = dx * math.cos(t) + dy * math.sin(t), -dx * math.sin(t) + dy * math.cos(t)
        l = rng.uniform(9, 19)
        v = v - (u / l) ** 2 * rng.uniform(-5, 5)
        k = np.clip(2.5 * (1 - np.clip(u / l, 0, 1)) + 0.4 - np.abs(v), 0, 1) * (u > -1) * (u < l)
        light = rng.uniform(0.72, 1.24)
        a[at] = mix(a[at], light * (0.80 + 0.28 * np.clip(u / l, 0, 1)), k)
        h[at] = mix(h[at], 4 + u / l * 3, k)
    dabs(8500, blade, 20)
    return h, a, step(0.5, 0.8, noise(80))

def snow():
    c, f = noise(110, octaves=3), noise(30, 1.0, 0.45, 3)
    crust = step(0.60, 0.645, f)
    g = noise(3.2, octaves=1)
    spark = step(0.88, 0.93, g)
    return c * 9 + crust * 1.6 + (g - 0.5) * 0.7, 0.90 + (c - 0.5) * 0.18 + crust * 0.06 + (g - 0.5) * 0.05 + spark * 0.10, step(0.45, 0.75, c)

def ice():
    d, tone, way, who = cells(25, 0.95)
    d2, tone2, way2, who2 = cells(121, 0.95)
    tilt = rng.normal(0, 1, (400, 2))
    face = (way[0] * tilt[who, 0] + way[1] * tilt[who, 1]) * 0.10 + (way2[0] * tilt[who2, 0] + way2[1] * tilt[who2, 1]) * 0.045
    deep = step(3.2, 0.8, d)
    thin = step(1.7, 0.4, d2) * step(0.42, 0.55, noise(90))
    cloud = noise(70)
    return face + step(0, 5, d) * 2.2, 0.84 + tone * 0.16 + tone2 * 0.07 + (cloud - 0.5) * 0.14 + deep * 0.34 + thin * 0.20 + step(12, 2, d) * 0.07, np.clip(step(0.55, 0.8, cloud) + deep, 0, 1)

def sandstone():
    layer = noise(46, 0.16, 1.0, 3)
    g, f, c = noise(3.4, octaves=1), noise(13, octaves=2), noise(120)
    pit = step(0.76, 0.86, noise(9, octaves=1)) * step(0.4, 0.6, noise(70))
    k = cracks(16, 2.3, 8, 0.55)
    chisel = np.zeros((N, N))
    def stroke(at, dx, dy):
        t = rng.normal(0.9, 0.2)
        u, v = dx * math.cos(t) + dy * math.sin(t), -dx * math.sin(t) + dy * math.cos(t)
        chisel[at] = np.maximum(chisel[at], np.clip(1.6 - np.abs(v), 0, 1) * step(11, 6, np.abs(u)))
    dabs(330, stroke, 13)
    h = layer * 4 + (f - 0.5) * 2.2 - pit * 2.6 - k * 4 - chisel * 1.3
    return h, (0.89 + (layer - 0.5) * 0.26 + (c - 0.5) * 0.14) * (1 + (g - 0.5) * 0.16) * (1 - pit * 0.26) * (1 - k * 0.50) * (1 - chisel * 0.13), np.clip(step(0.58, 0.8, noise(60)) + k * 0.8, 0, 1)

def rock():
    d, tone, way, who = cells(36, 1.0)
    d2, tone2, way2, who2 = cells(196, 1.0)
    tilt = rng.normal(0, 1, (400, 2))
    f = noise(12, octaves=3)
    h = (way[0] * tilt[who, 0] + way[1] * tilt[who, 1]) * 0.12 + (way2[0] * tilt[who2, 0] + way2[1] * tilt[who2, 1]) * 0.07 + step(0, 8, d) * 5 + (f - 0.5) * 2.6
    edge = step(4.0, 0.8, d)
    return h, (0.82 + tone * 0.20 + tone2 * 0.10 + (f - 0.5) * 0.24) * (1 - edge * 0.45) + step(11, 5, d) * step(3.5, 5.5, d) * 0.09, np.clip(edge + step(0.6, 0.8, noise(70)), 0, 1)

def moss():
    h, a = noise(50) * 4, 0.70 + noise(100) * 0.18
    def clump(at, dx, dy):
        r = rng.uniform(4, 12)
        q = np.hypot(dx, dy) / r
        k = step(1.0, 0.82, q)
        light = rng.uniform(0.80, 1.20)
        dome = np.sqrt(np.clip(1 - q * q, 0, 1))
        a[at] = mix(a[at], light * (0.72 + 0.34 * dome - 0.06 * dy / r), k)
        h[at] = mix(h[at], 3 + dome * r * 0.55, k)
    dabs(3600, clump, 13)
    return h + noise(4, octaves=1) * 1.2, a, step(0.5, 0.8, noise(80))

def wood():
    h, a, edge = planks(64, 1.5)
    f = noise(24, 0.10, 1.0, 2)
    split = step(0.75, 0.80, f)
    for _ in range(9):                                                                          # knots
        cx, cy = rng.integers(0, N), rng.integers(0, N // 64) * 64 + 32 + rng.integers(-9, 10)
        dx, dy = (X - cx + N / 2) % N - N / 2, ((Y - cy + N / 2) % N - N / 2) * 1.5
        r = np.hypot(dx * 0.75, dy)
        k = step(13, 8, r)
        a = mix(a, 0.66 + 0.16 * np.sin(r * 1.5), k)
    return h - split * 2, a * (1 - split * 0.32), np.clip(step(6, 1, edge) + step(0.6, 0.85, noise(60)) * 0.6, 0, 1)

def sand():
    w = noise(120, octaves=2)
    r = np.sin(Y * 2 * math.pi * 14 / N + (w - 0.5) * 17)
    g, c = noise(3.0, octaves=1), noise(110)
    return r * 2.4 + (g - 0.5) * 0.9, (0.92 + r * 0.075 + (c - 0.5) * 0.14) * (1 + (g - 0.5) * 0.14), step(0.55, 0.8, c)

ALL = [smooth, steel, tread, painted, concrete, ceramic, boards, fabric, grass, snow, ice, sandstone, rock, moss, wood, sand]
sheet = np.zeros((4 * N, 4 * N, 4), np.float32)
for i, f in enumerate(ALL):
    h, a, wear = f()
    sx, sy = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    n = np.sqrt(sx * sx + sy * sy + 1)
    a = a / a.mean() * 0.5
    y, x = i // 4 * N, i % 4 * N
    sheet[y:y + N, x:x + N] = np.stack([0.5 - sx / n * 0.5, 0.5 - sy / n * 0.5, np.clip(a, 0, 1), np.clip(wear, 0, 1)], -1)
    print(f.__name__, "bright", round(float(a.std()), 3), "slope", round(float(np.hypot(sx, sy).mean()), 2))
im = bpy.data.images.new("surfaces", 4 * N, 4 * N, alpha=True)
im.colorspace_settings.name = "Non-Color"
im.alpha_mode = "CHANNEL_PACKED"
im.pixels.foreach_set(sheet[::-1].ravel())          # Blender counts from the bottom
im.filepath_raw = OUT
im.file_format = "PNG"
im.save()
if "look" in sys.argv:                              # the same in grey and lit from the side, to look at
    l = sheet[:, :, :2] * 2 - 1
    z = np.sqrt(np.clip(1 - (l ** 2).sum(-1), 0, 1))
    lit = np.clip((z * 0.75 - l[:, :, 0] * 0.45 - l[:, :, 1] * 0.45) * 0.9 + 0.25, 0, 2) * sheet[:, :, 2] * 1.25
    im.alpha_mode = "STRAIGHT"
    im.pixels.foreach_set(np.dstack([lit, lit, lit, np.ones_like(lit)])[::-1].astype(np.float32).ravel())
    im.filepath_raw = OUT[:-4] + "_look.png"
    im.save()
open(OUT + ".done", "w").write("DONE")
