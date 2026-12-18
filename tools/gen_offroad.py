#!/usr/bin/env python3
"""Off-road playground (build 160): the terrain, its surfaces and colours, the water, the trails
and where every tree, rock and plant stands. Jesse: "an ultra offroad crawler map with different
biomes, lakes/waterfalls, desert rocks, hills, dunes, etc. ... just an ultra fun and ultra detailed
offroad playground".

A 2048 m square at 2 m samples (1025 x 1025), x east, z south, y up:
  - north: pine hills climbing to a snow-capped peak in the north-west; a shelf on its flank holds
    a lake that pours over a 30 m cliff into a pool; a river runs from the pool down to the big
    lake, with a ford where the trail crosses;
  - east: a red rock desert with mesas (one with a hill-climb ramp cut up its side), slickrock
    domes, a dry wash and a rock garden of boulders;
  - south: a sea of dunes with an oasis;
  - west: a swamp of shallow pools and mud, and a granite ridge to crawl;
  - the middle: meadows round the camp where you start;
  - all round: steep mountains that close it in.

Writes (paths relative to the repo):
  data/offroad/height.bin   float32 1025*1025, metres
  data/offroad/surf.bin     uint8 1025*1025, the car's surface (0 rock, 2 grass, 3 sand/mud/snow, 4 dirt)
  data/offroad/water.bin    float32 513*513 at 4 m: water level, -1000 where dry
  data/offroad/props.bin    float32 rows [type, x, y, z, yaw, scale]
  data/offroad/map.json     sizes, water bodies, waterfall, places, prop types, areas
  assets/offroad/colour.png 1025 x 1025 ground colour
  data/tracks/offroad.json  the track shell (a loop round the camp) the race scene needs

python3 tools/gen_offroad.py   (numpy and Pillow)
"""
import json, math, os, struct, sys
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
N = 1025
RES = 2.0
X0 = -1024.0
xs = X0 + np.arange(N) * RES
X, Z = np.meshgrid(xs, xs)          # [j, i]: row j is z, column i is x


def ss(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


class Perlin:
    def __init__(self, seed):
        r = np.random.default_rng(seed)
        p = r.permutation(512)
        self.p = np.concatenate([p, p])
        a = r.random(512) * 2.0 * np.pi
        self.g = np.stack([np.cos(a), np.sin(a)], 1)

    def __call__(self, x, z):
        xf = np.floor(x)
        zf = np.floor(z)
        fx = x - xf
        fz = z - zf
        xi = xf.astype(np.int64) & 511
        zi = zf.astype(np.int64) & 511
        p, g = self.p, self.g

        def gr(ix, iz, dx, dz):
            h = p[(p[ix] + iz) & 1023] & 511
            gg = g[h]
            return gg[..., 0] * dx + gg[..., 1] * dz
        n00 = gr(xi, zi, fx, fz)
        n10 = gr((xi + 1) & 511, zi, fx - 1, fz)
        n01 = gr(xi, (zi + 1) & 511, fx, fz - 1)
        n11 = gr((xi + 1) & 511, (zi + 1) & 511, fx - 1, fz - 1)
        u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
        v = fz * fz * fz * (fz * (fz * 6 - 15) + 10)
        a = n00 + (n10 - n00) * u
        b = n01 + (n11 - n01) * u
        return (a + (b - a) * v) * 1.41


NOISES = [Perlin(100 + k) for k in range(12)]


def fbm(x, z, scale, octaves=5, seed=0, gain=0.5):
    out = np.zeros_like(x, dtype=np.float64)
    amp = 1.0
    tot = 0.0
    f = 1.0 / scale
    for o in range(octaves):
        out += NOISES[(seed + o) % 12](x * f + 31.7 * o + seed * 7.1, z * f - 17.3 * o) * amp
        tot += amp
        amp *= gain
        f *= 2.0
    return out / tot


def ridged(x, z, scale, octaves=4, seed=0):
    out = np.zeros_like(x, dtype=np.float64)
    amp = 1.0
    tot = 0.0
    f = 1.0 / scale
    for o in range(octaves):
        n = 1.0 - np.abs(NOISES[(seed + o) % 12](x * f + 11.3 * o, z * f + 5.9 * o))
        out += n * n * amp
        tot += amp
        amp *= 0.5
        f *= 2.0
    return out / tot


def dist2(cx, cz):
    return np.sqrt((X - cx) ** 2 + (Z - cz) ** 2)


def bilinear(H, x, z):
    fx = (np.asarray(x) - X0) / RES
    fz = (np.asarray(z) - X0) / RES
    i = np.clip(np.floor(fx).astype(int), 0, N - 2)
    j = np.clip(np.floor(fz).astype(int), 0, N - 2)
    tx = np.clip(fx - i, 0, 1)
    tz = np.clip(fz - j, 0, 1)
    a = H[j, i] * (1 - tx) + H[j, i + 1] * tx
    b = H[j + 1, i] * (1 - tx) + H[j + 1, i + 1] * tx
    return a * (1 - tz) + b * tz


def resample(pts, step=2.0):
    """A polyline as points every `step` metres (Catmull-Rom through the given corners)."""
    P = np.array(pts, dtype=np.float64)
    if len(P) > 2:
        dense = []
        Q = np.vstack([P[0] * 2 - P[1], P, P[-1] * 2 - P[-2]])
        for k in range(1, len(Q) - 2):
            p0, p1, p2, p3 = Q[k - 1], Q[k], Q[k + 1], Q[k + 2]
            seg = max(2, int(np.linalg.norm(p2 - p1) / 1.0))
            for s in range(seg):
                t = s / seg
                t2, t3 = t * t, t * t * t
                dense.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
        dense.append(P[-1])
        P = np.array(dense)
    d = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    n = max(2, int(d[-1] / step) + 1)
    s = np.linspace(0, d[-1], n)
    return np.stack([np.interp(s, d, P[:, 0]), np.interp(s, d, P[:, 1])], 1), s


def line_field(P, reach):
    """For every sample within `reach` of the polyline P (dense points): distance and the index of
    the nearest point. Returns (mask of samples touched, d, k) on the full grid."""
    D = np.full((N, N), 1e9)
    K = np.zeros((N, N), dtype=np.int64)
    for k in range(len(P)):
        x, z = P[k]
        i0 = max(0, int((x - reach - X0) / RES))
        i1 = min(N, int((x + reach - X0) / RES) + 2)
        j0 = max(0, int((z - reach - X0) / RES))
        j1 = min(N, int((z + reach - X0) / RES) + 2)
        if i0 >= i1 or j0 >= j1:
            continue
        dd = np.sqrt((X[j0:j1, i0:i1] - x) ** 2 + (Z[j0:j1, i0:i1] - z) ** 2)
        sub = D[j0:j1, i0:i1]
        m = dd < sub
        sub[m] = dd[m]
        K[j0:j1, i0:i1][m] = k
    return D < reach, D, K


def along(P, vals, K):
    """`vals` (one per point of P) read smoothly along the line at every grid sample, by
    projecting the sample onto the segment beside its nearest point (no 2 m steps)."""
    n = len(P)
    def proj(a):
        dx, dz = P[a + 1, 0] - P[a, 0], P[a + 1, 1] - P[a, 1]
        L2 = np.maximum(dx * dx + dz * dz, 1e-6)
        return ((X - P[a, 0]) * dx + (Z - P[a, 1]) * dz) / L2
    ka = np.clip(K, 0, n - 2)
    kb = np.clip(K - 1, 0, n - 2)
    ta = proj(ka)
    tb = proj(kb)
    use_b = (ta < 0) & (K > 0)
    seg = np.where(use_b, kb, ka)
    t = np.clip(np.where(use_b, tb, ta), 0.0, 1.0)
    return vals[seg] * (1 - t) + vals[seg + 1] * t


def smooth1d(a, w):
    if w < 2:
        return a
    k = np.ones(w) / w
    pad = np.concatenate([np.full(w, a[0]), a, np.full(w, a[-1])])
    return np.convolve(pad, k, mode="same")[w:-w]


# ---------------------------------------------------------------------------------------- terrain
print("terrain")
H = 28.0 + fbm(X, Z, 420.0, 5, 0) * 13.0 + fbm(X, Z, 140.0, 3, 3) * 3.5
MAT = np.zeros((N, N), dtype=np.uint8)   # see MATS below
GRASS, FOREST, MEADOW, DIRT, SAND, DESERT, REDROCK, ROCK, SNOW, MUD, GRAVEL, DUNE = range(12)

# region masks use warped coordinates so no border runs straight
XW = X + fbm(X, Z, 260.0, 3, 7) * 170.0
ZW = Z + fbm(X, Z, 260.0, 3, 9) * 170.0

# north: pine hills, and the snow peak in the north-west
north = ss(-120.0, -460.0, ZW)
H += north * (ridged(X, Z, 300.0, 4, 1) * 52.0 + 6.0)
peak = np.exp(-((X + 690.0) ** 2 + (Z + 760.0) ** 2) / (2 * 230.0 ** 2))
H += peak * 175.0 * (0.75 + 0.5 * ridged(X, Z, 110.0, 4, 5))

# east: the desert floor, mesas, slickrock domes
east = ss(240.0, 430.0, XW) * (1.0 - ss(560.0, 700.0, ZW) * 0.6)
H = H * (1 - east) + east * (24.0 + fbm(X, Z, 300.0, 4, 6) * 7.0 + fbm(X, Z, 60.0, 3, 8) * 1.2)
MESAS = [(540.0, -280.0, 105.0, 46.0), (735.0, -45.0, 92.0, 60.0), (470.0, 175.0, 64.0, 30.0),
         (790.0, 330.0, 115.0, 40.0), (640.0, -560.0, 82.0, 52.0), (870.0, -330.0, 70.0, 36.0)]
mesa_any = np.zeros((N, N))
for k, (cx, cz, R, Hm) in enumerate(MESAS):
    r = dist2(cx, cz) + fbm(X, Z, 45.0, 3, 9 + k) * 22.0
    top = ss(R + 8.0, R - 6.0, r)
    # a stepped top: a second tier on the bigger ones
    tier = ss(R * 0.55 + 6.0, R * 0.55 - 4.0, r) * (0.22 if R > 80 else 0.0)
    talus = ss(R + 45.0, R + 4.0, r) * 0.18
    H += east * Hm * np.maximum(top + tier, talus)
    mesa_any = np.maximum(mesa_any, top * east)
DOMES = [(385.0, -90.0, 46.0, 17.0), (610.0, 115.0, 34.0, 13.0), (690.0, -330.0, 52.0, 21.0), (420.0, 330.0, 40.0, 12.0)]
dome_any = np.zeros((N, N))
for cx, cz, R, Hd in DOMES:
    g = np.exp(-dist2(cx, cz) ** 2 / (2 * (R * 0.55) ** 2))
    H += east * Hd * g
    dome_any = np.maximum(dome_any, g)

# south: dunes (a long gentle windward side and a steep slip face), two sets of ridges
south = ss(330.0, 520.0, ZW) * (1.0 - ss(-300.0, -480.0, XW))
warp = fbm(X, Z, 260.0, 3, 10) * 2.2
u1 = (X * math.cos(0.35) + Z * math.sin(0.35)) / 74.0 + warp
s1 = u1 - np.floor(u1)
d1 = np.where(s1 < 0.78, s1 / 0.78, (1.0 - s1) / 0.22)
d1 = d1 * d1 * (3 - 2 * d1)
u2 = (X * math.cos(1.25) + Z * math.sin(1.25)) / 41.0 + warp * 0.7
s2 = u2 - np.floor(u2)
d2 = np.where(s2 < 0.8, s2 / 0.8, (1.0 - s2) / 0.2)
amp = 7.0 + 6.0 * (fbm(X, Z, 200.0, 3, 11) * 0.5 + 0.5)
dunes = 22.0 + d1 * amp + d2 * 2.2 + fbm(X, Z, 300.0, 3, 2) * 5.0
H = H * (1 - south) + south * dunes

# west: the swamp, low and flat with pools, and the granite ridge to the south-west
west = ss(-300.0, -470.0, XW) * ss(-470.0, -300.0, ZW) * ss(470.0, 330.0, ZW)
H = H * (1 - west) + west * (7.0 + fbm(X, Z, 90.0, 4, 4) * 2.4 + fbm(X, Z, 22.0, 2, 7) * 0.5)
ridge = np.exp(-(((X + 560.0) * 0.8 + (Z - 600.0) * 0.6) ** 2) / (2 * 55.0 ** 2)) * np.exp(-(((X + 560.0) * -0.6 + (Z - 600.0) * 0.8) ** 2) / (2 * 190.0 ** 2))
H += ridge * (38.0 + ridged(X, Z, 45.0, 4, 3) * 30.0)

# the mountains round the edge
dsq = (np.abs(X) ** 6 + np.abs(Z) ** 6) ** (1.0 / 6.0)
ring = ss(840.0, 1015.0, dsq + fbm(X, Z, 120.0, 3, 1) * 40.0)
H += ring ** 1.4 * (150.0 + fbm(X, Z, 160.0, 4, 2) * 70.0 + ridged(X, Z, 60.0, 3, 4) * 40.0)

# ------------------------------------------------------------------------------- water features
WATER = np.full((N, N), -1000.0)
WID = np.zeros((N, N), dtype=np.uint8)   # which body (1-based) the water belongs to
bodies = []


def lake(cx, cz, R, level, depth=3.5, rim=60.0, wob=10.0, seed=0, ford=None):
    """Replace the ground near (cx, cz) with a lake bed and its shore rising gently away."""
    global H
    r = dist2(cx, cz) + fbm(X, Z, 40.0, 3, seed) * wob
    inside = np.clip(1.0 - r / R, 0.0, 1.0)
    bed = level - 0.35 - depth * np.sqrt(inside)
    shore = level + 0.5 + np.maximum(r - R, 0.0) * 0.28
    prof = np.where(r < R, bed, shore)
    if ford is not None:
        # a sand bar across the lake, 0.45 m under the water
        P, _ = resample(ford, 2.0)
        m, D, _ = line_field(P, 16.0)
        bar = level - 0.45 + np.maximum(D - 5.0, 0.0) * 0.25
        prof = np.where(m & (r < R + 4), np.minimum(np.maximum(prof, np.minimum(bar, level - 0.45)), np.maximum(prof, bar)), prof)
    blend = ss(R + rim, R + rim * 0.25, r)
    H = H * (1 - blend) + prof * blend
    wet = (r < R + 6.0) & (H < level)
    bodies.append({"kind": "lake", "level": level, "c": [cx, cz], "r": R})
    WATER[wet] = np.maximum(WATER[wet], level)
    WID[wet] = len(bodies)
    return r


print("lakes")
# the waterfall pool under the cliff
POOL = (-212.0, -520.0)
lake(POOL[0], POOL[1], 52.0, 58.0, depth=4.0, rim=70.0, seed=1)

# the shelf on the mountain's flank, and the lake on it
SHELF = (-370.0, -690.0)
SHELF_R = 158.0
SHELF_Y = 92.0
r = dist2(*SHELF) + fbm(X, Z, 50.0, 3, 2) * 14.0
pdir = np.array([POOL[0] - SHELF[0], POOL[1] - SHELF[1]])
pdir /= np.linalg.norm(pdir)
cosang = ((X - SHELF[0]) * pdir[0] + (Z - SHELF[1]) * pdir[1]) / np.maximum(dist2(*SHELF), 1.0)
grade = 0.32 + 2.9 * ss(math.cos(math.radians(38)), math.cos(math.radians(14)), cosang)
top = SHELF_Y + fbm(X, Z, 70.0, 3, 5) * 1.6
outside = SHELF_Y - np.maximum(r - SHELF_R, 0.0) * grade
pm = ss(SHELF_R + 4.0, SHELF_R - 8.0, r)
H = np.where(r < SHELF_R, H * (1 - pm) + pm * top, np.maximum(H, outside))
# the ground behind the shelf is allowed to rise above it, but not inside it

UPPER = (-372.0, -688.0)
lake(UPPER[0], UPPER[1], 56.0, SHELF_Y - 2.5, depth=3.0, rim=30.0, wob=6.0, seed=3)
# the stream from the upper lake to the lip of the cliff (straight at the pool)
lip_dir = np.array([POOL[0] - SHELF[0], POOL[1] - SHELF[1]])
lip_dir /= np.linalg.norm(lip_dir)
LIP = np.array(SHELF) + lip_dir * (SHELF_R - 4.0)
stream, _ = resample([np.array(UPPER) + lip_dir * 50.0, LIP], 2.0)
m, D, K = line_field(stream, 14.0)
lv = SHELF_Y - 2.5
prof = np.where(D < 4.5, lv - 0.9 + (D / 4.5) ** 2 * 0.9, lv + 0.3 + (D - 4.5) * 0.4)
b = ss(14.0, 6.0, D)
H = np.where(m, H * (1 - b) + np.minimum(H, prof) * b, H)
wet = m & (D < 5.0)
bodies.append({"kind": "stream", "level": lv})
WATER[wet] = lv
WID[wet] = len(bodies)

# ----------------------------------------------------------------------------------------- trails
print("trails")
TRAILS = {
    # name: corner points (x, z); "grade" pins a straight ramp's ends at given heights
    "north": [(0, 110), (-25, -20), (-70, -170), (-105, -300), (-122, -420), (-140, -480), (-120, -560), (-100, -640)],
    "shelf": [(-100, -640), (-128, -700), (-185, -735), (-240, -745)],
    "lake_loop": [(-25, -20), (110, -110), (260, -190), (330, -300), (250, -420), (100, -470), (-20, -400)],
    "east": [(0, 110), (150, 85), (300, 40), (420, 0), (505, 25), (590, 40), (650, 90), (700, 150)],
    "wash_rim": [(300, 40), (320, -120), (420, -200), (520, -170)],
    "mesa_climb": [(642, -206), (704, -106)],
    "south": [(0, 110), (40, 260), (130, 420), (230, 560), (310, 650)],
    "west": [(0, 110), (-170, 150), (-330, 125), (-470, 95), (-560, 30), (-610, -110), (-560, -260), (-420, -330), (-260, -420), (-170, -470)],
    "ridge": [(-170, 150), (-280, 300), (-400, 440), (-500, 540), (-580, 610)],
    "dune_cross": [(130, 420), (-50, 520), (-200, 600)],
}
TRAIL_W = {"mesa_climb": 4.5}
TRAIL_MAX = {"ridge": 30.0, "lake_loop": 24.0}
trail_mask = np.zeros((N, N), dtype=bool)
trail_dist = np.full((N, N), 1e9)
trail_pts = {}
for name, pts in TRAILS.items():
    P, s = resample(pts, 2.0)
    hw = TRAIL_W.get(name, 3.4)
    if name == "mesa_climb":
        # the hill climb: a straight ramp from the desert floor to the mesa's top
        y0 = float(bilinear(H, P[0, 0], P[0, 1]))
        y1 = float(bilinear(H, P[-1, 0], P[-1, 1]))
        yt = smooth1d(np.linspace(y0, y1, len(P)), 8)   # rounded at the foot and the lip
    elif name == "shelf":
        # the climb onto the shelf: steady from the north trail's end up to the shelf
        y0 = float(bilinear(H, P[0, 0], P[0, 1]))
        yt = np.linspace(y0, SHELF_Y, len(P))
    else:
        yt = smooth1d(bilinear(H, P[:, 0], P[:, 1]), 30)
        g = math.tan(math.radians(TRAIL_MAX.get(name, 20.0))) * (s[1] - s[0])
        for _ in range(3):
            for k in range(1, len(yt)):
                yt[k] = min(max(yt[k], yt[k - 1] - g), yt[k - 1] + g)
            for k in range(len(yt) - 2, -1, -1):
                yt[k] = min(max(yt[k], yt[k + 1] - g), yt[k + 1] + g)
        yt = smooth1d(yt, 4)
    trail_pts[name] = (P, yt)
    m, D, K = line_field(P, hw + 14.0)
    prof = along(P, yt, K) - 0.15
    b = ss(hw + 14.0, hw, D)
    H = np.where(m, H * (1 - b) + prof * b, H)
    trail_mask |= m & (D < hw + 0.6)
    trail_dist = np.minimum(trail_dist, D)
    g = np.degrees(np.arctan(np.abs(np.diff(yt)) / np.maximum(np.diff(s), 1e-3)))
    print("  trail %-10s %5.0f m, steepest %4.1f deg" % (name, s[-1], g.max()))

# the big lake (with a ford across its neck) and the river into it from the pool
BIG = (120.0, -300.0)
lake(BIG[0], BIG[1], 150.0, 20.0, depth=5.0, rim=90.0, wob=26.0, seed=4,
     ford=[(30, -190), (60, -260), (100, -330)])
RIVER = [(-180.0, -490.0), (-150.0, -455.0), (-122.0, -420.0), (-80.0, -400.0), (-30.0, -380.0), (10.0, -360.0), (40.0, -335.0)]
P, s = resample(RIVER, 2.0)
lv0, lv1 = 58.0, 20.0
lvl = lv0 + (lv1 - lv0) * (s / s[-1]) ** 0.85
# the ford where the north trail crosses: a broad shallow riffle
fk = int(np.argmin(np.linalg.norm(P - np.array([-122.0, -420.0]), axis=1)))
depth = np.full(len(P), 1.5)
depth = np.minimum(depth, 0.45 + np.abs(np.arange(len(P)) - fk) * 0.08)
m, D, K = line_field(P, 60.0)
hw = 7.0
LV = along(P, lvl, K)
DP = along(P, depth, K)
prof = np.where(D < hw, LV - DP * (1 - (D / hw) ** 2), LV + 0.4 + (D - hw) * 0.32)
b = ss(60.0, 18.0, D)
H = np.where(m, H * (1 - b) + prof * b, H)
wet = m & (D < hw + 1.5) & (H < LV)
bodies.append({"kind": "river", "level": float(lv1)})
WATER[wet] = LV[wet]
WID[wet] = len(bodies)
RIVER_P = P
RIVER_L = lvl

# the oasis in the dunes
OASIS = (330.0, 690.0)
oasis_lv = float(bilinear(H, *OASIS)) - 3.0
lake(OASIS[0], OASIS[1], 34.0, oasis_lv, depth=2.2, rim=50.0, wob=6.0, seed=6)

# the swamp's pools: shallow water wherever the swamp floor dips under 6.6 m
SW_LV = 6.6
sw = (west > 0.6) & (H < SW_LV) & (~trail_mask | (H < SW_LV - 0.5))
bodies.append({"kind": "swamp", "level": SW_LV})
WATER[sw] = SW_LV
WID[sw] = len(bodies)
# the mud bog: a pit of deep mud by the west trail
BOG = (-520.0, 210.0)
rb = dist2(*BOG) + fbm(X, Z, 20.0, 2, 3) * 6.0
bog = ss(40.0, 26.0, rb)
H -= bog * 1.1

# the rock garden: a field of humps and ledges (boulders go on top as props)
RG = (560.0, 40.0)
rg = ss(75.0, 50.0, dist2(*RG)) * (1 - trail_mask * 0.8)
H += rg * (np.abs(fbm(X, Z, 9.0, 3, 8)) * 3.2 + fbm(X, Z, 30.0, 2, 2) * 1.5)

# ------------------------------------------------------------------------------------- materials
print("materials")
gz, gx = np.gradient(H, RES)
slope = np.degrees(np.arctan(np.sqrt(gx * gx + gz * gz)))
n1 = fbm(X, Z, 60.0, 3, 9)
n2 = fbm(X, Z, 14.0, 2, 1)
MAT[:] = GRASS
MAT[(north > 0.5) & (n1 > -0.25)] = FOREST
MAT[(north < 0.4) & (n1 > 0.25) & (east < 0.3) & (south < 0.3)] = MEADOW
MAT[east > 0.5] = DESERT
MAT[(south > 0.5)] = DUNE
MAT[(south > 0.3) & (south <= 0.5)] = SAND
MAT[(east > 0.4) & ((mesa_any > 0.3) | (dome_any > 0.35))] = REDROCK
MAT[(east > 0.4) & (slope > 30)] = REDROCK
MAT[(west > 0.5) & (H < SW_LV + 0.45 + n2 * 0.3)] = MUD
MAT[bog > 0.3] = MUD
MAT[(ridge > 0.35) & (slope > 14 + n2 * 6)] = ROCK
MAT[(east < 0.4) & (slope > 34 + n1 * 5)] = ROCK
MAT[rg > 0.3] = REDROCK
snowline = 128.0 + n1 * 16.0
MAT[(H > snowline) & (east < 0.3)] = SNOW
MAT[(WATER > -999) & (H < WATER - 0.05)] = GRAVEL
MAT[(WID > 0) & (H < WATER - 0.05) & ((np.isin(WID, [len(bodies)])) )] = MUD   # swamp pool beds
near_shore = (np.abs(H - np.maximum(WATER, -1000)) < 0.6)
MAT[near_shore & (WATER > -999) & (MAT != SNOW)] = GRAVEL
MAT[trail_mask & (MAT != SNOW) & (MAT != MUD)] = DIRT
MAT[trail_mask & (south > 0.5)] = SAND
# (build 162) mud where water lies: soft stretches of the trails through the grass and the forest,
# and the damp hollows by the water, the kind of ground a crawler sinks into and churns up
wetn = fbm(X, Z, 38.0, 3, 9)
mud_trail = trail_mask & (MAT == DIRT) & ((north > 0.25) | (west > 0.25) | ((east < 0.3) & (south < 0.3))) & (wetn > 0.18)
MAT[mud_trail] = MUD
damp_lo = ss(3.0, 0.6, np.abs(H - np.maximum(WATER, -1000))) * (WATER > -999)
MAT[(damp_lo > 0.5) & np.isin(MAT, [GRASS, FOREST, MEADOW]) & (wetn > 0.05)] = MUD

# what the car's tyres feel (car.gd surfaces): 0 hard, 2 grass, 3 loose (sand, snow), 4 gravel/dirt, 5 mud
SURF_OF = {GRASS: 2, FOREST: 2, MEADOW: 2, DIRT: 4, SAND: 3, DESERT: 4, REDROCK: 0, ROCK: 0, SNOW: 3, MUD: 5, GRAVEL: 4, DUNE: 3}
SURF = np.zeros((N, N), dtype=np.uint8)
for k, v in SURF_OF.items():
    SURF[MAT == k] = v

# --------------------------------------------------------------------------------------- colours
print("colour")
BASE = {
    GRASS: (0.40, 0.55, 0.24), FOREST: (0.27, 0.38, 0.19), MEADOW: (0.52, 0.62, 0.28), DIRT: (0.50, 0.38, 0.25),
    SAND: (0.84, 0.72, 0.50), DESERT: (0.80, 0.56, 0.36), REDROCK: (0.70, 0.36, 0.22), ROCK: (0.50, 0.49, 0.47),
    SNOW: (0.93, 0.95, 0.98), MUD: (0.31, 0.24, 0.16), GRAVEL: (0.56, 0.53, 0.47), DUNE: (0.90, 0.74, 0.50),
}
C = np.zeros((N, N, 3))
for k, c in BASE.items():
    C[MAT == k] = c
# soften the borders between materials (a few metres)
for _ in range(2):
    C = (C + np.roll(C, 1, 0) + np.roll(C, -1, 0) + np.roll(C, 1, 1) + np.roll(C, -1, 1)) / 5.0
var = 0.86 + 0.14 * (n1 * 0.5 + 0.5) + n2 * 0.06
C *= var[..., None]
# strata in the red rock and banding on the grey
strata = 0.88 + 0.08 * np.sin(H * 0.55 + fbm(X, Z, 50.0, 2, 3) * 2.0) + 0.05 * np.sin(H * 0.23 + 1.3)
rr = (MAT == REDROCK)
C[rr] *= strata[rr][:, None]
C[rr] += np.array([0.05, 0.0, -0.02]) * ss(0.5, 0.8, np.sin(H[rr] * 0.31))[:, None]
gr = (MAT == ROCK)
C[gr] *= (0.92 + 0.07 * np.sin(H[gr] * 0.7))[:, None]
# drier, paler grass up high and on south-facing slopes; damp and dark down by the water
dry = np.clip((H - 40.0) / 90.0, 0.0, 1.0) * (MAT <= MEADOW)
C = C * (1 - dry[..., None] * 0.25) + np.array([0.62, 0.58, 0.38]) * dry[..., None] * 0.25
damp = ss(14.0, 1.0, np.abs(H - np.maximum(WATER, -1000))) * (WATER > -999)
C *= (1 - damp * 0.18)[..., None]
# dunes: wind ripples and the shaded slip faces
dn = (MAT == DUNE)
C[dn] *= (0.93 + 0.07 * np.sin((X[dn] * 0.9 + Z[dn] * 0.4) * 1.2))[:, None]
# wheel ruts down the trails
tr = (MAT == DIRT)
C[tr] *= (0.9 + 0.12 * ss(0.4, 1.6, np.abs(np.abs(trail_dist[tr]) - 1.4)))[:, None]
img = (np.clip(C, 0, 1) ** (1 / 1.0) * 255).astype(np.uint8)
os.makedirs(os.path.join(ROOT, "assets/offroad"), exist_ok=True)
Image.fromarray(img, "RGB").save(os.path.join(ROOT, "assets/offroad/colour.png"), optimize=True)

# ----------------------------------------------------------------------------------------- props
print("props")
rng = np.random.default_rng(7)
TYPES = []   # [name, collide kind, base scale]
rows = []


def type_id(name, col, sc):
    for k, t in enumerate(TYPES):
        if t[0] == name:
            return k
    TYPES.append([name, col, sc])
    return len(TYPES) - 1


def scatter(names, count, mask_fn, scale=(0.8, 1.3), col="", min_gap=0.0, sink=0.0, on_water=False, area=None):
    """Drop `count` tries over `area` (x0, z0, x1, z1); keep those where mask_fn(i, j) holds."""
    a = area or (-900.0, -900.0, 900.0, 900.0)
    xs_ = rng.uniform(a[0], a[2], count)
    zs_ = rng.uniform(a[1], a[3], count)
    i = np.clip(((xs_ - X0) / RES).round().astype(int), 0, N - 1)
    j = np.clip(((zs_ - X0) / RES).round().astype(int), 0, N - 1)
    keep = mask_fn(i, j)
    n = 0
    for x, z, ii, jj in zip(xs_[keep], zs_[keep], i[keep], j[keep]):
        nm = names[rng.integers(len(names))]
        t = type_id(nm, col, 1.0)
        y = WATER[jj, ii] + 0.02 if on_water else float(bilinear(H, x, z)) - sink
        rows.append([t, x, y, z, rng.uniform(0, 6.283), rng.uniform(*scale)])
        n += 1
    return n


dry_land = (WATER < -999) | (H > WATER + 0.3)
clear = dry_land & (trail_dist > 6.0)
flat = slope < 30
cnt = {}
# north forest
cnt["pines"] = scatter(["PineTree_2", "PineTree_3", "PineTree_5"], 26000,
    lambda i, j: clear[j, i] & (north[j, i] > 0.4) & (slope[j, i] < 38) & (MAT[j, i] != SNOW) & (H[j, i] < 125) & (fbm(X[j, i], Z[j, i], 70.0, 2, 4) > -0.15),
    (0.9, 1.5), "trunk")
cnt["snow_pines"] = scatter(["PineTree_Snow_1", "PineTree_Snow_3"], 60000,
    lambda i, j: clear[j, i] & (H[j, i] > 112) & (H[j, i] < 165) & (slope[j, i] < 36) & (east[j, i] < 0.3), (0.9, 1.4), "trunk")
cnt["birch"] = scatter(["BirchTree_1", "BirchTree_Autumn_1"], 5000,
    lambda i, j: clear[j, i] & (north[j, i] > 0.15) & (north[j, i] < 0.8) & (slope[j, i] < 30), (0.9, 1.3), "trunk")
cnt["dead"] = scatter(["CommonTree_Dead_3", "BirchTree_Dead_1"], 1200,
    lambda i, j: clear[j, i] & ((north[j, i] > 0.3) | (west[j, i] > 0.5)) & (slope[j, i] < 30), (0.9, 1.3), "trunk")
cnt["forest_floor"] = scatter(["clump_fern", "clump_stump", "WoodLog_Moss", "Mushroom_Red_A"], 9000,
    lambda i, j: clear[j, i] & (north[j, i] > 0.4) & (slope[j, i] < 32) & (MAT[j, i] != SNOW), (0.8, 1.3), "")
cnt["moss_rocks"] = scatter(["Rock_Moss_1", "Rock_Moss_6", "Rock_Boulder_A"], 2600,
    lambda i, j: clear[j, i] & (north[j, i] > 0.3) & (MAT[j, i] != SNOW), (0.8, 2.4), "rock", sink=0.3)
cnt["snow_rocks"] = scatter(["Rock_Snow_1", "Rock_Snow_4"], 9000,
    lambda i, j: clear[j, i] & (MAT[j, i] == SNOW), (1.0, 3.0), "rock", sink=0.4)
# meadows round the camp
mead = (north < 0.4) & (east < 0.3) & (south < 0.3) & (west < 0.3) & (ring < 0.2)
cnt["meadow_trees"] = scatter(["CommonTree_1", "CommonTree_2", "CommonTree_Autumn_1"], 3000,
    lambda i, j: clear[j, i] & mead[j, i] & (fbm(X[j, i], Z[j, i], 90.0, 2, 6) > 0.12) & (np.hypot(X[j, i], Z[j, i] - 110) > 60), (0.9, 1.4), "trunk")
cnt["meadow_bush"] = scatter(["Bush_1", "BushBerries_1", "Plant_Leafy_A"], 5000,
    lambda i, j: clear[j, i] & (mead[j, i] | ((north[j, i] > 0.1) & (north[j, i] < 0.6))) & (np.hypot(X[j, i], Z[j, i] - 110) > 40), (0.8, 1.3), "")
cnt["meadow_rocks"] = scatter(["Rock_1", "Rock_Medium_A", "Rock_Flat_A"], 900,
    lambda i, j: clear[j, i] & mead[j, i] & (np.hypot(X[j, i], Z[j, i] - 110) > 50), (0.8, 2.0), "rock", sink=0.25)
cnt["flowers"] = scatter(["Flowers", "Flower_Daisy_A", "Flower_Tulip_Red", "Clover_Patch_A"], 30000,
    lambda i, j: dry_land[j, i] & ~trail_mask[j, i] & (mead[j, i] | (MAT[j, i] == GRASS)) & (slope[j, i] < 30), (0.8, 1.3), "")
cnt["grass"] = scatter(["Grass", "Grass_Tuft_A", "Grass_Patch_A"], 50000,
    lambda i, j: dry_land[j, i] & ~trail_mask[j, i] & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST]) & (slope[j, i] < 34), (0.8, 1.4), "")
# desert
des = (east > 0.5) & (ring < 0.3)
cnt["cactus"] = scatter(["Cactus_1", "Cactus_2", "Cactus_3", "Cactus_5", "CactusFlowers_2"], 5000,
    lambda i, j: clear[j, i] & des[j, i] & (slope[j, i] < 20) & (MAT[j, i] == DESERT), (0.9, 1.5), "trunk")
cnt["desert_rocks"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_7"], 4000,
    lambda i, j: clear[j, i] & des[j, i] & (slope[j, i] < 40), (1.0, 3.2), "rock", sink=0.35)
cnt["desert_scrub"] = scatter(["Plant_2", "Grass_Short", "Bush_Dry"], 9000,
    lambda i, j: clear[j, i] & des[j, i] & (MAT[j, i] == DESERT), (0.7, 1.2), "")
cnt["desert_dead"] = scatter(["CommonTree_Dead_3"], 400,
    lambda i, j: clear[j, i] & des[j, i] & (MAT[j, i] == DESERT) & (slope[j, i] < 18), (0.8, 1.2), "trunk")
# the rock garden's boulders (big, close together: the crawl)
cnt["rock_garden"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Boulder_A"], 1400,
    lambda i, j: (rg[j, i] > 0.5) & (trail_dist[j, i] > 4.0), (1.4, 3.4), "rock", sink=0.5,
    area=(RG[0] - 80, RG[1] - 80, RG[0] + 80, RG[1] + 80))
# dunes and the oasis
dun = (south > 0.5) & (ring < 0.3)
cnt["dune_scrub"] = scatter(["Plant_2", "Grass_Short", "Bush_Dry"], 3000,
    lambda i, j: clear[j, i] & dun[j, i] & (slope[j, i] < 14), (0.6, 1.0), "")
cnt["dune_cactus"] = scatter(["Cactus_1", "Cactus_3"], 500,
    lambda i, j: clear[j, i] & dun[j, i] & (slope[j, i] < 12), (0.9, 1.3), "trunk")
ro = dist2(*OASIS)
cnt["palms"] = scatter(["PalmTree_1", "PalmTree_2"], 500,
    lambda i, j: dry_land[j, i] & (ro[j, i] > 34) & (ro[j, i] < 80), (0.9, 1.4), "trunk",
    area=(OASIS[0] - 80, OASIS[1] - 80, OASIS[0] + 80, OASIS[1] + 80))
cnt["oasis_green"] = scatter(["Bush_1", "Plant_Leafy_A", "Fern_A", "Grass"], 1200,
    lambda i, j: dry_land[j, i] & (ro[j, i] > 32) & (ro[j, i] < 75), (0.8, 1.3), "",
    area=(OASIS[0] - 80, OASIS[1] - 80, OASIS[0] + 80, OASIS[1] + 80))
# swamp
swa = (west > 0.5)
cnt["willows"] = scatter(["Willow_1", "Willow_2", "Willow_Dead_1"], 3000,
    lambda i, j: clear[j, i] & swa[j, i] & (slope[j, i] < 20) & (fbm(X[j, i], Z[j, i], 60.0, 2, 8) > -0.1), (0.9, 1.4), "trunk")
cnt["swamp_floor"] = scatter(["WoodLog_Moss", "clump_stump", "Mushroom_Red_A", "Fern_A", "Plant_1"], 4000,
    lambda i, j: clear[j, i] & swa[j, i], (0.8, 1.3), "")
cnt["reeds"] = scatter(["Grass_2", "Plant_1"], 30000,
    lambda i, j: swa[j, i] & (np.abs(H[j, i] - SW_LV) < 0.7) & ~trail_mask[j, i], (1.0, 1.6), "")
cnt["lilies"] = scatter(["Lilypad", "Lily_Pad_A"], 40000,
    lambda i, j: (WATER[j, i] > -999) & (H[j, i] < WATER[j, i] - 0.15) & swa[j, i] & ~trail_mask[j, i], (0.8, 1.6), "", on_water=True, area=(-900, -480, -300, 480))
# granite ridge boulders and the river's stones
cnt["ridge_rocks"] = scatter(["Rock_2", "Rock_3", "Rock_6", "Rock_Boulder_A"], 1500,
    lambda i, j: (ridge[j, i] > 0.3) & (trail_dist[j, i] > 4.0), (1.2, 3.6), "rock", sink=0.5,
    area=(-820, 330, -300, 870))
rv = np.zeros((N, N), dtype=bool)
rv[(WATER > -999) & (np.abs(H - WATER) < 1.5)] = True
cnt["shore_rocks"] = scatter(["Rock_Moss_4", "Rock_Flat_A"], 40000,
    lambda i, j: rv[j, i] & (trail_dist[j, i] > 6.0) & (west[j, i] < 0.5), (0.6, 1.8), "rock", sink=0.2)
# the rocks of the mountains round the edge (looks only, mostly out of reach)
cnt["edge_rocks"] = scatter(["Rock_4", "Rock_5", "Rock_Desert_7"], 20000,
    lambda i, j: (ring[j, i] > 0.25) & (ring[j, i] < 0.8) & (slope[j, i] < 45), (2.0, 5.0), "rock", sink=0.8)
# (build 162) stones on the bed of the shallows and the fords, seen through the water: the wheels
# climb over them; brush and reeds along the trails and the wet ground
bed = (WATER > -999) & (H < WATER - 0.05) & (H > WATER - 0.9)
cnt["bed_rocks"] = scatter(["Rock_1", "Rock_2", "Rock_3", "Rock_Moss_1"], 260000,
    lambda i, j: bed[j, i] & (trail_dist[j, i] > 2.2) & (west[j, i] < 0.5), (0.35, 0.9), "rock", sink=0.25)
cnt["trail_brush"] = scatter(["Bush_1", "clump_fern", "Grass_Tuft_A", "Grass_Patch_A", "Plant_Leafy_A"], 240000,
    lambda i, j: dry_land[j, i] & (trail_dist[j, i] > 2.8) & (trail_dist[j, i] < 9.0) & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST, MUD]) & (slope[j, i] < 30), (0.8, 1.4), "")
cnt["wet_reeds"] = scatter(["Grass_Tuft_A", "Grass", "Plant_Leafy_A"], 60000,
    lambda i, j: (damp_lo[j, i] > 0.3) & (trail_dist[j, i] > 3.0) & (MAT[j, i] != SNOW) & (east[j, i] < 0.4), (0.9, 1.5), "")
cnt["snow_brush"] = scatter(["Bush_Dry"], 60000,
    lambda i, j: clear[j, i] & (MAT[j, i] == SNOW) & (slope[j, i] < 28) & (H[j, i] < 190), (0.6, 1.1), "")
for k, v in cnt.items():
    print("  %-14s %6d" % (k, v))

# ---------------------------------------------------------------------------------- the waterfall
lip_y = SHELF_Y - 2.5
fall = {"top": [float(LIP[0]), lip_y, float(LIP[1])], "dir": [float(lip_dir[0]), float(lip_dir[1])],
        "bottom_y": 58.0, "width": 9.0}
# the cliff face under the lip: where the water lands
for k in range(40):
    p = LIP + lip_dir * (k * 0.5)
    if bilinear(H, p[0], p[1]) < 62.0:
        fall["land"] = [float(p[0]), 58.0, float(p[1])]
        break
print("waterfall lip %.0f,%.0f  %.1f m drop" % (LIP[0], LIP[1], lip_y - 58.0))

# ---------------------------------------------------------------------------------- places, areas
def ground(x, z):
    return float(bilinear(H, x, z))


def pose(x, z, toward, high=False, mats=None, reach=25, flat=9.0):
    # the nearest flat, dry spot within 50 m (the highest one, for a lookout); `mats` keeps it on
    # that kind of ground
    i0 = int((x - X0) / RES)
    j0 = int((z - X0) / RES)
    best = None
    for dj in range(-reach, reach + 1):
        for di in range(-reach, reach + 1):
            i, j = i0 + di, j0 + dj
            if not (2 <= i < N - 2 and 2 <= j < N - 2):
                continue
            sl = slope[j - 2:j + 3, i - 2:i + 3].max()
            if sl > flat or WATER[j, i] > H[j, i] - 0.5 or prop_near[j, i]:
                continue
            if mats is not None and MAT[j, i] not in mats:
                continue
            sc = -H[j, i] if high else di * di + dj * dj
            if best is None or sc < best[0]:
                best = (sc, X0 + i * RES, X0 + j * RES)
    if best is not None:
        x, z = best[1], best[2]
    f = np.array(toward, dtype=float) - np.array([x, z], dtype=float)
    f /= np.linalg.norm(f)
    return {"p": [x, ground(x, z), z], "f": [float(f[0]), float(f[1])]}


prop_near = np.zeros((N, N), dtype=bool)
for t, x, y, z, yaw, sc in rows:
    if TYPES[int(t)][1]:
        i = int((x - X0) / RES)
        j = int((z - X0) / RES)
        prop_near[max(0, j - 3):j + 4, max(0, i - 3):i + 4] = True
# the lookout: the highest flat, dry, open spot in the north-west that isn't the edge range
cand = (slope < 7.0) & (ring < 0.15) & (X < -250) & (Z < -500) & (WATER < -999) & ~prop_near
jj, ii = np.nonzero(cand)
kbest = int(np.argmax(H[jj, ii]))
LOOKOUT = (float(X0 + ii[kbest] * RES), float(X0 + jj[kbest] * RES))
PLACES = {
    "camp": pose(0.0, 120.0, (0.0, 0.0)),
    "falls": pose(-138.0, -470.0, (-212.0, -560.0)),
    "shelf": pose(-250.0, -742.0, (-372.0, -688.0)),
    "lake": pose(-5.0, -160.0, (60.0, -260.0)),
    "mesa": None,
    "rocks": pose(495.0, 22.0, (560.0, 40.0)),
    "dunes": pose(60.0, 540.0, (-120.0, 600.0), mats=(DUNE, SAND), reach=60, flat=12.0),
    "oasis": pose(255.0, 610.0, (330.0, 690.0)),
    "swamp": pose(-330.0, 125.0, (-470.0, 95.0)),
    "bog": pose(-470.0, 160.0, (-520.0, 210.0)),
    "ridge": pose(-280.0, 300.0, (-400.0, 440.0)),
    "peak": pose(*LOOKOUT, (-560.0, -80.0)),
}
# the mesa climb starts at the ramp's own foot, facing up it
_P, _yt = trail_pts["mesa_climb"]
_f = _P[6] - _P[0]
_f = _f / np.linalg.norm(_f)
PLACES["mesa"] = {"p": [float(_P[0, 0] - _f[0] * 10.0), float(ground(_P[0, 0] - _f[0] * 10.0, _P[0, 1] - _f[1] * 10.0)), float(_P[0, 1] - _f[1] * 10.0)], "f": [float(_f[0]), float(_f[1])]}
# nothing planted where a car is dropped
_pp = np.array([[v["p"][0], v["p"][2]] for v in PLACES.values()])
rows = [r for r in rows if np.min(np.hypot(_pp[:, 0] - r[1], _pp[:, 1] - r[3])) > 16.0]
for k, v in PLACES.items():
    i = int((v["p"][0] - X0) / RES)
    j = int((v["p"][2] - X0) / RES)
    wet = WATER[j, i] > H[j, i]
    print("  place %-6s y %6.1f slope %4.1f %s" % (k, v["p"][1], slope[j, i], "WET" if wet else ""))

# areas on a 64 m grid for the HUD's place name
AREA_NAMES = ["Camp Meadows", "Pinewood Hills", "Snowcap Peak", "Falls Shelf", "Big Lake", "Red Rock Desert",
              "The Mesas", "Rock Garden", "Dune Sea", "Palm Oasis", "Mire Swamp", "Granite Ridge", "Edge Range"]
AG = 32
ax = X0 + (np.arange(AG) + 0.5) * 64.0
AX, AZ = np.meshgrid(ax, ax)
def at(F, x, z):
    return bilinear(F, x, z)
area = np.zeros((AG, AG), dtype=int)
eA, sA, wA, nA, rA = at(east, AX, AZ), at(south, AX, AZ), at(west, AX, AZ), at(north, AX, AZ), at(ring, AX, AZ)
hA = at(H, AX, AZ)
area[:] = 0
area[nA > 0.4] = 1
area[(hA > 120) & (nA > 0.4)] = 2
area[np.hypot(AX - SHELF[0], AZ - SHELF[1]) < SHELF_R + 10] = 3
area[np.hypot(AX - BIG[0], AZ - BIG[1]) < 200] = 4
area[eA > 0.5] = 5
for cx, cz, R, Hm in MESAS:
    area[(np.hypot(AX - cx, AZ - cz) < R + 20) & (eA > 0.5)] = 6
area[np.hypot(AX - RG[0], AZ - RG[1]) < 90] = 7
area[sA > 0.5] = 8
area[np.hypot(AX - OASIS[0], AZ - OASIS[1]) < 110] = 9
area[wA > 0.4] = 10
area[at(ridge, AX, AZ) > 0.25] = 11
area[rA > 0.45] = 12
# each signposted place reads as its own area round it
for pk, ai in {"swamp": 10, "bog": 10, "ridge": 11, "dunes": 8, "oasis": 9, "mesa": 6, "rocks": 7,
               "shelf": 3, "lake": 4, "peak": 2, "camp": 0}.items():
    px, pz = PLACES[pk]["p"][0], PLACES[pk]["p"][2]
    area[np.hypot(AX - px, AZ - pz) < 72] = ai

# -------------------------------------------------------------------------------------- write out
print("write")
os.makedirs(os.path.join(ROOT, "data/offroad"), exist_ok=True)
H.astype("<f4").tofile(os.path.join(ROOT, "data/offroad/height.bin"))
SURF.tofile(os.path.join(ROOT, "data/offroad/surf.bin"))
W4 = WATER[::2, ::2].astype("<f4")
W4.tofile(os.path.join(ROOT, "data/offroad/water.bin"))
np.array(rows, dtype="<f4").tofile(os.path.join(ROOT, "data/offroad/props.bin"))
# water bodies' rough boxes for building their meshes
for k, bd in enumerate(bodies):
    jj, ii = np.nonzero(WID == k + 1)
    if len(ii):
        bd["box"] = [float(X0 + ii.min() * RES), float(X0 + jj.min() * RES), float(X0 + ii.max() * RES), float(X0 + jj.max() * RES)]
meta = {
    "n": N, "res": RES, "x0": X0, "water_res": 4.0, "water_n": int(W4.shape[0]),
    "hmin": float(H.min()), "hmax": float(H.max()),
    "bodies": bodies, "fall": fall, "places": PLACES, "types": TYPES,
    "areas": {"grid": AG, "cell": 64.0, "names": AREA_NAMES, "ids": area.flatten().tolist()},
    "river": {"pts": RIVER_P[::4].round(2).tolist(), "lv": RIVER_L[::4].round(3).tolist()},
    "trails": {k: v[0][::6].round(1).tolist() for k, v in trail_pts.items()},
}
json.dump(meta, open(os.path.join(ROOT, "data/offroad/map.json"), "w"), separators=(",", ":"))

# the track shell: a loop round the camp so the race scene has its centre line, minimap and start
loop = []
for k in range(120):
    a = k / 120.0 * 2 * math.pi
    x = math.sin(a) * 60.0
    z = 110.0 - math.cos(a) * 60.0 + 60.0
    loop.append((x, z))
P = np.array(loop)
pts = []
for x, z in P:
    pts += [round(float(x), 3), round(ground(x, z), 3), round(float(z), 3)]
step = float(np.mean(np.linalg.norm(np.diff(np.vstack([P, P[:1]]), axis=0), axis=1)))
shell = {
    "id": "offroad", "name": "Off-Road Playground", "city": "Wild country", "inspired": "a 4x4 adventure park",
    "theme": "offroad", "laps": 1, "step": round(step, 4), "length": round(step * len(P), 1), "count": len(P),
    "pts": pts, "half": [6.0] * len(P), "line": [0.0] * len(P), "curv": [0.0] * len(P), "curbs": [], "tunnels": [],
    "water": None, "ground": {"x0": X0, "z0": X0, "res": 64.0, "w": 33, "h": 33,
                              "data": [round(float(v), 2) for v in H[::32, ::32].flatten()]},
    "reverse": False, "bounds": [X0, X0, -X0, -X0], "offroad": True,
}
json.dump(shell, open(os.path.join(ROOT, "data/tracks/offroad.json"), "w"), separators=(",", ":"))
print("heights %.1f .. %.1f, %d props of %d kinds, %d water bodies" % (H.min(), H.max(), len(rows), len(TYPES), len(bodies)))

# ------------------------------------------------------------------- what the game reads directly
# The park builds itself from these without walking the samples in GDScript (slow on a phone):
#   colour.png   1024 x 1024 RGBA: ground colour, and in alpha the kind of ground for the
#                shader's close-up detail (0 grass, 64 dirt/mud, 128 sand, 192 rock, 255 snow)
#   normal.png   1024 x 1024 RGB: the ground's normal (x, z in red and blue), for light on the far
#                terrain, whose mesh is coarser than the samples
#   tiles        each 256 m terrain tile's lowest and highest point (culling)
#   water.bin    the water's triangles, per 256 m chunk: x, y, z, depth, flow
#   mm.bin       the plants and rocks as ready-made MultiMesh buffers, per band and cell
print("game data")
KIND = {GRASS: 0, FOREST: 0, MEADOW: 0, DIRT: 64, MUD: 64, GRAVEL: 64, SAND: 128, DUNE: 128, DESERT: 128,
        REDROCK: 192, ROCK: 192, SNOW: 255}
KA = np.zeros((N, N), dtype=np.float64)
for k, v in KIND.items():
    KA[MAT == k] = v
C4 = np.dstack([np.clip(C, 0, 1) * 255.0, KA[..., None]])
C4 = (C4[:-1:, :-1] + C4[1:, :-1] + C4[:-1, 1:] + C4[1:, 1:]) / 4.0
Image.fromarray(C4.round().astype(np.uint8), "RGBA").save(os.path.join(ROOT, "assets/offroad/colour.png"), optimize=True)
gz, gx = np.gradient(H, RES)
nx = -gx / np.sqrt(gx * gx + gz * gz + 1.0)
nz = -gz / np.sqrt(gx * gx + gz * gz + 1.0)
# (build 162) green holds how wet the ground is (mud 1, damp banks less) for the terrain shader
WET = np.clip(np.maximum((MAT == MUD) * 1.0, damp_lo * 0.55), 0.0, 1.0)
for _ in range(2):
    WET = (WET + np.roll(WET, 1, 0) + np.roll(WET, -1, 0) + np.roll(WET, 1, 1) + np.roll(WET, -1, 1)) / 5.0
NM = np.dstack([nx * 0.5 + 0.5, WET, nz * 0.5 + 0.5]) * 255.0
NM = (NM[:-1, :-1] + NM[1:, :-1] + NM[:-1, 1:] + NM[1:, 1:]) / 4.0
Image.fromarray(NM.round().astype(np.uint8), "RGB").save(os.path.join(ROOT, "assets/offroad/normal.png"), optimize=True)

TILE = 256.0
TN = 8
TS = int(TILE / RES)   # samples per tile edge (128)
tiles = []
for tj in range(TN):
    for ti in range(TN):
        blk = H[tj * TS:tj * TS + TS + 1, ti * TS:ti * TS + TS + 1]
        tiles.append([round(float(blk.min()), 2), round(float(blk.max()), 2)])
meta["tiles"] = {"size": TILE, "n": TN, "minmax": tiles}

# water: a cell of the 4 m grid is water if any corner is; a dry corner takes its wet neighbours'
# level so the surface runs on under the bank and the shore line is where the ground comes up
WN = W4.shape[0]
Wl = W4.astype(np.float64)
wetc = Wl > -999
fill = Wl.copy()
for _ in range(2):
    acc = np.zeros_like(fill)
    cntw = np.zeros_like(fill)
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            sh = np.roll(np.roll(fill, dj, 0), di, 1)
            ok = sh > -999
            acc += np.where(ok, sh, 0.0)
            cntw += ok
    fill = np.where(fill > -999, fill, np.where(cntw > 0, acc / np.maximum(cntw, 1), -1000.0))
Hs = H[::2, ::2]
flowmap = np.zeros_like(Wl)
for k, bd in enumerate(bodies):
    if bd["kind"] in ("river", "stream"):
        flowmap[(WID[::2, ::2] == k + 1)] = 1.0
cell_wet = wetc[:-1, :-1] | wetc[1:, :-1] | wetc[:-1, 1:] | wetc[1:, 1:]
wchunks = []
wdata = []
CW = int(TILE / 4.0)
for cj in range(TN):
    for ci in range(TN):
        tri = []
        for j in range(cj * CW, min(cj * CW + CW, WN - 1)):
            for i in range(ci * CW, min(ci * CW + CW, WN - 1)):
                if not cell_wet[j, i]:
                    continue
                q = []
                for (dj, di) in ((0, 0), (0, 1), (1, 1), (1, 0)):
                    jj_, ii_ = j + dj, i + di
                    lv_ = fill[jj_, ii_]
                    x = X0 + ii_ * 4.0
                    z = X0 + jj_ * 4.0
                    q.append((x, lv_, z, max(lv_ - Hs[jj_, ii_], -1.0), flowmap[jj_, ii_]))
                tri += [q[0], q[1], q[2], q[0], q[2], q[3]]
        if tri:
            a = np.array(tri, dtype="<f4")
            wchunks.append([ci, cj, len(wdata), len(a)])
            wdata.append(a)
            
allw = np.concatenate(wdata) if wdata else np.zeros((0, 5), dtype="<f4")
offs = 0
for c in wchunks:
    c[2] = offs
    offs += c[3]
allw.tofile(os.path.join(ROOT, "data/offroad/water.bin"))
meta["water_chunks"] = wchunks
# the level grid the car's splash and drag read (4 m)
fill.astype("<f4").tofile(os.path.join(ROOT, "data/offroad/level.bin"))
print("  water %d triangles in %d chunks" % (len(allw) // 3, len(wchunks)))

# prop bands: trees and cacti close up (full mesh), further (simplified) and far off (a shape of
# a few dozen triangles made in the game); rocks close and further; low plants close only
PM = json.load(open(os.path.join(ROOT, "assets/props/offroad/meta.json")))
# Close up the game gathers what is near the camera from a fine grid (32 m cells, every kind)
# as it drives, so nothing past its band is sent to the GPU; further out fixed cells are enough:
# rocks simplified to 480 m, trees and big rocks as far shapes
BANDS = {"lo": 256.0, "far": 512.0}
NEAR = 32.0
def bands_of(t):
    name, col, _ = TYPES[t]
    h = PM.get(name, {"h": 1.0})["h"]
    if col == "trunk":
        return ["far"]
    if col == "rock":
        return ["lo"] if h * 1.6 < 3.0 else ["lo", "far"]
    return []
R = np.array(rows, dtype=np.float64)
mm_index = []
mm_parts = []
near_rows = []
moff = 0
for t in range(len(TYPES)):
    sel = R[R[:, 0] == t]
    if not len(sel):
        continue
    c, s_ = np.cos(sel[:, 4]), np.sin(sel[:, 4])
    sc = sel[:, 5]
    buf = np.stack([c * sc, np.zeros_like(sc), s_ * sc, sel[:, 1],
                    np.zeros_like(sc), sc, np.zeros_like(sc), sel[:, 2],
                    -s_ * sc, np.zeros_like(sc), c * sc, sel[:, 3]], 1).astype("<f4")
    for b in bands_of(t) + ["near"]:
        cs = NEAR if b == "near" else BANDS[b]
        cx = np.floor((sel[:, 1] - X0) / cs).astype(int)
        cz = np.floor((sel[:, 3] - X0) / cs).astype(int)
        key = cz * 1000 + cx
        for kv in np.unique(key):
            m = key == kv
            part = buf[m]
            n = int(m.sum())
            if b == "near":
                near_rows.append([int(kv % 1000), int(kv // 1000), t, moff, n])
            else:
                ys = sel[m, 2]
                mm_index.append([b, t, int(kv % 1000), int(kv // 1000), moff, n, round(float(ys.min()), 1), round(float(ys.max()), 1)])
            mm_parts.append(part)
            moff += n
near_rows.sort(key=lambda r: (r[1], r[0], r[2]))
np.array(near_rows, dtype="<i4").tofile(os.path.join(ROOT, "data/offroad/near.bin"))
meta["near_cell"] = NEAR
np.concatenate(mm_parts).tofile(os.path.join(ROOT, "data/offroad/mm.bin"))
meta["mm"] = mm_index
meta["band_cell"] = BANDS
# colliders: trunks and rocks [type, x, y, z, yaw, scale]
col_rows = [r for r in rows if TYPES[int(r[0])][1]]
np.array(col_rows, dtype="<f4").tofile(os.path.join(ROOT, "data/offroad/props.bin"))
json.dump(meta, open(os.path.join(ROOT, "data/offroad/map.json"), "w"), separators=(",", ":"))
print("  %d far parts, %d near groups, %d instance rows, %d colliders" % (len(mm_index), len(near_rows), moff, len(col_rows)))

# pack the bins for shipping (build 160): deflate, heights to 1/128 m
import subprocess
subprocess.run([sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "pack_offroad_bins.py")], check=True)
