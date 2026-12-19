#!/usr/bin/env python3
"""Off-road playground (build 160): the terrain, its surfaces and colours, the water, the trails
and where every tree, rock and plant stands. Jesse: "an ultra offroad crawler map with different
biomes, lakes/waterfalls, desert rocks, hills, dunes, etc. ... just an ultra fun and ultra detailed
offroad playground".

A 2048 m square at 2 m samples (1025 x 1025), x east, z south, y up. Build 167 replaced the map
with a new one from Jesse's nine reference pictures: one river runs from snowmelt in the north
(Snow Bowl, Snow Ridge, the Ice River) into Granite Lake, over Granite Falls, down Creek Road
between granite cliffs, and out across the wide shallow Red Ford to Red Shallows among the mesas;
Mudwood's muddy logging track lies to the north-east, the Slot Canyon and Reed Pond to the
south-west, the Hoodoo Plateau to the south-east, the camp in the middle meadows. Hoodoos,
telephone poles and Boulder Alley's spot are written to map.json for the park to build.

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
import math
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


def ledges(v, step, edge=0.78):
    """(build 163) v quantised into flat benches `step` apart joined by short steep risers: rock
    ledges to pick a line across, at any scale (the riser is the last 22% of each step)."""
    q = v / step
    f = q - np.floor(q)
    return (np.floor(q) + ss(edge, 1.0, f)) * step



# ===================================================================================================
# (build 167) A whole new map, built from Jesse's nine reference pictures (13:09Z: "really examine
# these reference photos and build a whole new map. Forget the old one"). The pictures are a mood
# and layout guide only; nothing in them is copied. One river runs the length of the map, from
# snowmelt in the north to the red desert in the south, and the country changes along it:
#   - Snow Bowl and Snow Ridge (north): deep snow under dense snowy spruce, a creek across the
#     snowfield, a bouldered ridge with dry grass through the snow and a view of the mountains
#   - Ice River: the creek runs down between snowy banks over dark boulders into
#   - Granite Lake (north-west): a lake on a granite bench, grey slabs to climb above it, pines,
#     and the lake pours over a cliff (Granite Falls) into
#   - Creek Road: the river is the road, a shallow stony bed between granite cliffs, pines and
#     autumn brush on top, telephone poles along the way
#   - Mudwood (north-east): a deep churned-mud logging track through birch and pine
#   - Red Ford (south): the river spreads wide and shallow among red sandstone, stepped shelf banks
#     with grass clumps, Spire Butte, and Red Shallows where it ends among the mesas; on the west a
#     narrow layered Slot Canyon runs up to a reedy pond
#   - Hoodoo Plateau (south-east): a stepped plateau of hoodoos, saguaros and stacked mesas
# with the camp in the middle meadows and mountains (snowy to the north, red mesas to the south)
# round the edge.
# ===================================================================================================
GRASS, FOREST, MEADOW, DIRT, SAND, DESERT, REDROCK, ROCK, SNOW, MUD, GRAVEL, DUNE = range(12)
MAT = np.zeros((N, N), dtype=np.uint8)
CAMP = (130.0, 220.0)

print("terrain")
XW = X + fbm(X, Z, 260.0, 3, 7) * 110.0
ZW = Z + fbm(X, Z, 260.0, 3, 9) * 110.0

# the middle: rolling meadow and woodland round the camp
H = 50.0 + fbm(X, Z, 380.0, 4, 0) * 11.0 + fbm(X, Z, 120.0, 3, 3) * 3.5

north = ss(-300.0, -620.0, ZW)                                   # the climb to the snowline
west = ss(-210.0, -320.0, XW) * (1.0 - ss(-420.0, -600.0, ZW))
gran = west * ss(40.0, -70.0, ZW)                                # granite country round the lake
pinef = west * (1.0 - ss(40.0, -70.0, ZW))                        # pine flats to the south-west
east = ss(220.0, 320.0, XW) * ss(170.0, 70.0, ZW) * (1.0 - north)  # Mudwood
se = ss(300.0, 390.0, XW) * ss(110.0, 200.0, ZW) * ss(770.0, 700.0, ZW)   # the plateau
south = ss(370.0, 470.0, ZW) * (1.0 - se)                         # the red valley of the ford
bench = south * ss(70.0, -10.0, XW)                               # the red sandstone bench (west)

# the valley floor falls gently south to the shallows
FLOOR = 53.0 - np.maximum(ZW - 380.0, 0.0) * 0.04 + fbm(X, Z, 240.0, 3, 8) * 2.2
H = H * (1 - gran) + gran * (114.0 + ridged(X, Z, 170.0, 4, 1) * 30.0 + fbm(X, Z, 55.0, 3, 2) * 3.0)
H = H * (1 - pinef) + pinef * (68.0 + fbm(X, Z, 230.0, 4, 3) * 10.0 + ridged(X, Z, 90.0, 3, 4) * 6.0)
H = H * (1 - east) + east * (76.0 + fbm(X, Z, 210.0, 4, 6) * 19.0 + ridged(X, Z, 100.0, 3, 7) * 8.0)
NORTH_H = 150.0 + ridged(X, Z, 260.0, 4, 5) * 44.0 + fbm(X, Z, 80.0, 3, 6) * 5.0
H = H * (1 - north) + north * NORTH_H
H = H * (1 - south) + south * FLOOR

# the sandstone bench: layered, a bench a few metres a step
bh = FLOOR + ledges(np.clip(ss(0.0, 1.0, bench * 1.6) * 15.0 + fbm(X, Z, 70.0, 3, 10) * 2.5, 0.0, 17.0), 3.1, 0.8)
H = H * (1 - bench) + bench * bh

# (build 170) Slickrock Desert (Jesse: "large climate rock deserts and canyons", then "Yes, do it as
# 170" to a big rock-climbing desert and a canyon with ledges). The pine flats south of the lake and
# the west end of the red valley become a high plateau of bare sandstone: fins and domes in beds a
# metre or so thick, bigger benches every few metres, sandy washes winding between them, and the
# plateau's edge breaking down to the valley in ledges. Redwall Canyon is cut into it (below).
XR = X + fbm(X, Z, 150.0, 3, 60) * 34.0
ZR = Z + fbm(X, Z, 150.0, 3, 61) * 34.0
rockd = ss(-450.0, -530.0, XR) * ss(70.0, 150.0, ZR)
DES_BASE = 82.0 + ss(-520.0, -840.0, X) * 14.0 + fbm(X, Z, 190.0, 3, 62) * 6.0 - ss(600.0, 840.0, Z) * 6.0
fin = np.clip((ridged(X, Z, 130.0, 3, 63) - 0.45) / 0.55, 0.0, 1.0)
dome = np.clip(fbm(X, Z, 70.0, 3, 64) * 1.6, 0.0, None)
relief = fin ** 1.8 * 26.0 + dome ** 1.5 * 13.0
rel = relief * 0.35 + ledges(relief, 1.15, 0.8) * 0.4 + ledges(relief, 4.6, 0.84) * 0.25
wsh = np.clip(1.0 - np.abs(fbm(X, Z, 210.0, 3, 65)) * 7.0, 0.0, 1.0) * ss(0.2, 0.6, rockd)
DES_H = DES_BASE + rel * (1.0 - wsh) - wsh ** 1.5 * 3.2
H = H * (1 - rockd) + rockd * DES_H
_edge = np.clip(rockd * (1 - rockd) * 4.0, 0.0, 1.0)
H = H * (1 - _edge * 0.6) + _edge * 0.6 * ledges(H, 2.4, 0.78)
pinef = pinef * (1 - rockd)
south = south * (1 - rockd)
bench = bench * (1 - rockd)

# the plateau: three steps of about nine metres, then a broken top
pe = np.clip(np.minimum(XW - 300.0, ZW - 110.0) / 70.0, 0.0, 1.0) * ss(770.0, 690.0, ZW)
PL_TOP = FLOOR + ledges(pe * 27.5 + fbm(X, Z, 45.0, 3, 11) * 2.0, 9.2, 0.82)
H = H * (1 - se) + se * PL_TOP
# stacked mesas on the plateau (the far layered mesas of the picture), a tier or two each
PL_MESAS = [(650.0, 330.0, 46.0, 17.0), (790.0, 520.0, 62.0, 24.0), (575.0, 660.0, 38.0, 14.0), (835.0, 260.0, 44.0, 30.0),
            (700.0, 760.0, 55.0, 20.0)]
mesa_any = np.zeros((N, N))
for k, (cx, cz, R, Hm) in enumerate(PL_MESAS):
    r = dist2(cx, cz) + fbm(X, Z, 35.0, 3, 9 + k) * 14.0
    top = ss(R + 5.0, R - 4.0, r)
    tier = ss(R * 0.55 + 4.0, R * 0.55 - 3.0, r) * 0.35
    talus = ss(R + 28.0, R + 3.0, r) * 0.15
    mh = Hm * np.maximum(top + tier, talus)
    H += mh * 0.35 + ledges(mh, 3.0) * 0.65
    mesa_any = np.maximum(mesa_any, top)
# washes cut across the plateau top
wash = se * pe * np.clip(1.0 - np.abs(fbm(X, Z, 150.0, 3, 12)) * 9.0, 0.0, 1.0)
H -= wash * 2.2

# Spire Butte and its neighbours in the ford's valley: layered walls, flat tops
BUTTES = [(208.0, 538.0, 36.0, 30.0), (252.0, 790.0, 30.0, 24.0), (-40.0, 715.0, 48.0, 18.0)]
butte_any = np.zeros((N, N))
for k, (cx, cz, R, Hb) in enumerate(BUTTES):
    r = dist2(cx, cz) + fbm(X, Z, 25.0, 3, 20 + k) * 9.0
    top = ss(R + 3.0, R - 3.0, r)
    talus = ss(R + 22.0, R + 2.0, r) * 0.22
    mh = Hb * np.maximum(top, talus)
    H += mh * 0.3 + ledges(mh, 2.6) * 0.7
    butte_any = np.maximum(butte_any, top)

# Snow Bowl: a broad snowfield in a hollow among the ridges
SB = (-380.0, -760.0)
rbw = dist2(*SB) + fbm(X, Z, 60.0, 3, 13) * 30.0
bowl = ss(200.0, 115.0, rbw)
H = H * (1 - bowl) + bowl * (147.0 + fbm(X, Z, 70.0, 3, 14) * 2.5 + ridged(X, Z, 30.0, 2, 15) * 1.6)
# (build 172, polish round 2) wind drifts across the bowl's floor: long snow dunes 1 to 2.5 m high to
# plough through and over, not a flat white field
_drift = ss(0.05, 0.6, fbm(X * 0.9 + Z * 0.3, Z * 0.28 - X * 0.1, 26.0, 3, 103)) * (0.8 + 0.4 * fbm(X, Z, 60.0, 2, 104))
H = H + bowl * _drift * 2.2
# Snow Ridge: a long bouldered crest from the north road up to a lookout over the mountains
RIDGE = [(-110.0, -600.0), (-20.0, -650.0), (70.0, -700.0), (150.0, -750.0), (220.0, -800.0)]
RP, rs_ = resample(RIDGE, 2.0)
mr, DRR, KRR = line_field(RP, 140.0)
crest = along(RP, 10.0 + 22.0 * ss(0.0, 1.0, rs_ / rs_[-1]), KRR)
rprof = crest * np.exp(-(DRR / 62.0) ** 2) * mr
H += rprof
# granite outcrops along it, in steps, the snow lying on their flat tops
outc = mr * ss(90.0, 30.0, DRR) * ss(0.55, 0.7, ridged(X, Z, 40.0, 3, 16))
H += outc * ledges(fbm(X, Z, 20.0, 3, 17) * 3.0 + 3.0, 1.1) * 0.9

# granite slabs through the lake country, and Granite Heights over the lake (the climb)
slab_n = ridged(X, Z, 80.0, 3, 18)
slab = gran * ss(0.58, 0.72, slab_n)
H += slab * ledges(fbm(X, Z, 34.0, 3, 19) * 3.0 + slab_n * 3.0, 0.95)
GK = (-715.0, -515.0)
gk = np.exp(-dist2(*GK) ** 2 / (2 * 80.0 ** 2))
H += gk * (34.0 + ledges(fbm(X, Z, 24.0, 3, 21) * 4.0 + 4.0, 1.25) * 1.2)
H += gran * ss(0.2, 0.5, ridged(X, Z, 26.0, 2, 22)) * 1.4   # knobbly rock everywhere

# Mudwood: a little more relief, low wet hollows between the hills
H += east * ridged(X, Z, 60.0, 3, 23) * 3.0

# the mountains round the edge: snowy peaks to the north and west, stacked red mesas south and east
dsq = (np.abs(X) ** 6 + np.abs(Z) ** 6) ** (1.0 / 6.0)
ring = ss(840.0, 1010.0, dsq + fbm(X, Z, 120.0, 3, 1) * 40.0)
peaks = 150.0 + fbm(X, Z, 160.0, 4, 2) * 70.0 + ridged(X, Z, 60.0, 3, 4) * 45.0
redw = ss(200.0, 520.0, Z + X * 0.35)                         # the red side of the ring
mes = ledges(70.0 + fbm(X, Z, 210.0, 4, 24) * 55.0 + ridged(X, Z, 90.0, 2, 25) * 18.0, 11.0, 0.86)
ringh = peaks * (1 - redw) + mes * redw
H += ring ** 1.3 * ringh
print("  base %.1f .. %.1f" % (H.min(), H.max()))

# ------------------------------------------------------------------------------- water features
WATER = np.full((N, N), -1000.0)
WID = np.zeros((N, N), dtype=np.uint8)   # which body (1-based) the water belongs to
bodies = []


def lake(cx, cz, R, level, depth=3.5, rim=60.0, wob=10.0, seed=0, shore=0.28):
    """Replace the ground near (cx, cz) with a lake bed and its shore rising gently away."""
    global H
    r = dist2(cx, cz) + fbm(X, Z, 40.0, 3, seed) * wob
    inside = np.clip(1.0 - r / R, 0.0, 1.0)
    bed = level - 0.35 - depth * np.sqrt(inside)
    sh = level + 0.5 + np.maximum(r - R, 0.0) * shore
    prof = np.where(r < R, bed, sh)
    blend = ss(R + rim, R + rim * 0.25, r)
    H = H * (1 - blend) + prof * blend
    wet = (r < R + 6.0) & (H < level)
    bodies.append({"kind": "lake", "level": level, "c": [cx, cz], "r": R})
    WATER[wet] = np.maximum(WATER[wet], level)
    WID[wet] = len(bodies)
    return r


print("lakes")
LAKE = (-480.0, -300.0)
LAKE_R = 115.0
LAKE_Y = 110.0
FDIR = np.array([1.0, 0.5]) / math.hypot(1.0, 0.5)
LIP = np.array(LAKE) + FDIR * (LAKE_R + 4.0)
POOL = tuple(LIP + FDIR * 34.0)
POOL_Y = 92.0
lake(POOL[0], POOL[1], 22.0, POOL_Y, depth=2.6, rim=45.0, wob=5.0, seed=1)
lake(LAKE[0], LAKE[1], LAKE_R, LAKE_Y, depth=4.5, rim=30.0, wob=18.0, seed=2)
# the falls' face: from the lip a near sheer drop of granite to the pool
side = np.array([-FDIR[1], FDIR[0]])
tl = (X - LIP[0]) * FDIR[0] + (Z - LIP[1]) * FDIR[1]
wl = np.abs((X - LIP[0]) * side[0] + (Z - LIP[1]) * side[1])
face = (tl > 2.0) & (tl < 30.0) & (wl < 15.0 + (tl - 2.0) * 0.4)
# (build 169) a sheer face, not a slope: the old 2.6 m drop per metre ran 9 m out from the lip and the
# water landed on the slope's foot, short of the pool (Jesse: "the waterfall goes into nothing")
H = np.where(face, np.minimum(H, np.maximum(LAKE_Y + 1.6 - (tl - 2.0) * 7.0, POOL_Y - 3.2)), H)
# the outlet: a notch from the lake to the lip, the lake's own water running into it
notch = (tl > -14.0) & (tl < 2.0) & (wl < 5.0)
H = np.where(notch, np.minimum(H, LAKE_Y - 0.55 - ss(4.0, 5.0, wl) * 0.0), H)
wet = notch & (H < LAKE_Y)
WATER[wet] = LAKE_Y
WID[wet] = 2
# a flat granite bench on the pool's west bank, looking straight back at the falls
FALLS_VIEW = LIP + FDIR * 40.0 - side * 30.0
_bd = np.hypot(X - FALLS_VIEW[0], Z - FALLS_VIEW[1])
H = np.where(_bd < 14.0, H + (POOL_Y + 3.4 - H) * (1.0 - ss(6.0, 14.0, _bd)), H)
# the plunge pool reaches right in under the falls: a deep basin at the cliff's foot that runs on into
# the round pool, its water at the pool's level (it used to start 12 m out, past where the water landed)
_pb = (tl > 3.0) & (tl < 40.0) & (wl < 9.0 + (tl - 3.0) * 0.45)
_pin = np.clip(1.0 - np.abs(tl - 11.0) / 16.0, 0.0, 1.0) * np.clip(1.0 - wl / (9.0 + (tl - 3.0) * 0.45), 0.0, 1.0)
H = np.where(_pb, np.minimum(H, POOL_Y - 0.5 - 3.0 * np.sqrt(_pin)), H)
_pw = _pb & (H < POOL_Y - 0.05)
WATER[_pw] = POOL_Y
WID[_pw] = 1
fall = {"top": [float(LIP[0]), LAKE_Y, float(LIP[1])], "dir": [float(FDIR[0]), float(FDIR[1])], "bottom_y": POOL_Y, "width": 8.0}
# the end of the river: a broad shallow lake among the mesas
SHALLOWS = (372.0, 800.0)
SH_Y = 33.0
lake(SHALLOWS[0], SHALLOWS[1], 72.0, SH_Y, depth=1.3, rim=60.0, wob=16.0, seed=3, shore=0.12)
# the reedy pond at the head of the slot canyon
POND = (-330.0, 650.0)
POND_Y = 48.5
lake(POND[0], POND[1], 42.0, POND_Y, depth=1.4, rim=70.0, wob=9.0, seed=4, shore=0.24)

# ----------------------------------------------------------------------------------------- trails
print("trails")
TRAILS = {
    "north_road": [CAMP, (160, 120), (170, 0), (150, -120), (100, -240), (60, -360), (20, -470), (-20, -560), (-70, -615),
                   (-150, -650), (-230, -655), (-300, -690), (-360, -728)],
    "ridge": [(-70, -615), (-10, -660), (60, -705), (130, -750), (185, -782)],
    "falls_climb": [(-298, -150), (-283, -208), (-298, -262), (-328, -298), (-357, -306)],
    "lake_shore": [(-357, -306), (-372, -385), (-420, -428), (-470, -452), (-530, -425), (-580, -385), (-603, -330)],
    "granite": [(-603, -330), (-655, -362), (-698, -430), (-712, -505)],
    "west": [(-603, -330), (-622, -200), (-592, -60), (-560, 80), (-500, 220), (-430, 340), (-385, 450), (-352, 588)],
    "bench": [(-352, 588), (-262, 532), (-155, 474), (-62, 432), (20, 372), (80, 292), CAMP],
    "camp_creek": [CAMP, (60, 205), (2, 208), (-34, 214)],
    "logging": [(170, 0), (260, -40), (350, -80), (440, -140), (520, -232), (600, -332), (668, -440), (728, -560)],
    "mud_loop": [(350, -80), (420, 18), (540, 38), (640, -60), (662, -200), (600, -332)],
    "plateau_road": [CAMP, (200, 300), (262, 382), (298, 428)],   # (build 177) to the easy line's foot
    # (build 177) the way up the face is the easy stair line (built below, in "Mesa Steps and Hoodoo
    # Plateau"), and from its top a track over the plateau to the hoodoos and on to the plateau road
    "mesa_climb": [(292, 425), (306, 434), (324, 468), (340, 510), (358, 540), (392, 548)],
    "mesa_top": [(392, 548), (430, 532), (470, 500), (520, 452)],
    "plateau_top": [(424, 410), (520, 452), (610, 532), (690, 630), (752, 712)],
    "hoodoo_loop": [(520, 452), (582, 332), (700, 296), (788, 420), (764, 560), (690, 630)],
    # (build 169, Jesse: "mud bogs and skinny mud trails to cross") two narrow tracks through the bog
    # and the woods round it, deep in mud and rutted end to end
    "bog_skinny": [(540, 38), (548, 6), (562, -26), (580, -62), (598, -104), (622, -140)],
    "wood_skinny": [(640, -60), (628, -98), (596, -126), (552, -122), (512, -96), (478, -58), (446, -16), (420, 18)],
    # (build 169, "snowy mountains and trails with small trails and deep snow") a narrow track cut
    # into the deep snow from the ridge over to the bowl, and a short loop round the bowl's floor
    "snow_narrow": [(60, -705), (12, -742), (-56, -766), (-136, -776), (-216, -768), (-292, -756), (-346, -744)],
    "bowl_loop": [(-346, -744), (-392, -716), (-440, -722), (-452, -764), (-420, -800), (-372, -798), (-346, -770), (-346, -744)],
    # (build 170) across the Slickrock Desert from the west trail to the rim of Redwall Canyon, where
    # the easy climb comes out, and from the pond round to the canyon's mouth
    "slickrock": [(-500, 220), (-548, 236), (-592, 262), (-624, 302), (-646, 352), (-656, 404), (-668, 452), (-692, 494)],
    "redwall_mouth": [(-352, 588), (-392, 630), (-432, 676), (-476, 708)],
}
SKINNY = ("bog_skinny", "wood_skinny", "snow_narrow", "bowl_loop")
# stretches of these trails cross bare rock: ledges and steps in place of smooth dirt
ROCKY = {"ridge": 0.85, "granite": 0.95, "lake_shore": 0.55, "falls_climb": 0.6, "north_road": 0.35, "west": 0.4,
         "hoodoo_loop": 0.7, "plateau_top": 0.5, "bench": 0.5, "mesa_climb": 1.0, "slickrock": 0.9, "mesa_top": 0.5}
trail_rock = np.zeros((N, N))
TRAIL_W = {"mesa_climb": 4.5, "north_road": 3.8, "logging": 4.2, "bog_skinny": 1.6, "wood_skinny": 1.6, "snow_narrow": 1.8, "bowl_loop": 1.8}
TRAIL_MAX = {"granite": 30.0, "ridge": 26.0, "falls_climb": 22.0, "hoodoo_loop": 24.0, "slickrock": 24.0}
trail_mask = np.zeros((N, N), dtype=bool)
trail_dist = np.full((N, N), 1e9)
trail_pts = {}
for name, pts in TRAILS.items():
    P, s = resample(pts, 2.0)
    hw = TRAIL_W.get(name, 3.4)
    if name == "mesa_climb":
        # (build 177) the climb up the plateau's face is cut by its stair line later: nothing here
        yt = bilinear(H, P[:, 0], P[:, 1])
        trail_pts[name] = (P, yt)
        m, D, K = line_field(P, hw + 14.0)
        trail_mask |= m & (D < hw + 0.6)
        trail_dist = np.minimum(trail_dist, D)
        continue
    else:
        # a narrow track keeps to the lie of the land (a short smoothing), a road is levelled
        yt = smooth1d(bilinear(H, P[:, 0], P[:, 1]), 6 if name in SKINNY else 30)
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
    if name in ROCKY:
        rk = np.clip((NOISES[11](s / 70.0, np.full_like(s, 3.7 + len(name))) * 0.5 + 0.5 - (1.0 - ROCKY[name]) * 0.75) * 4.0, 0.0, 1.0)
        if ROCKY[name] >= 1.0:
            rk[:] = 1.0
        rk[:12] = 0.0
        rk[-12:] = 0.0
        RK = along(P, rk, K) * m
        bump = ledges(fbm(X, Z, 7.0, 2, 18) * 0.7 + fbm(X, Z, 23.0, 2, 19) * 0.5 + 1.2, 0.42) - 0.6
        prof = prof + RK * bump
        trail_rock = np.maximum(trail_rock, RK * (D < hw + 2.0))
    b = ss(hw + (5.0 if name in SKINNY else 14.0), hw, D)
    H = np.where(m, H * (1 - b) + prof * b, H)
    trail_mask |= m & (D < hw + 0.6)
    trail_dist = np.minimum(trail_dist, D)
    g = np.degrees(np.arctan(np.abs(np.diff(yt)) / np.maximum(np.diff(s), 1e-3)))
    print("  trail %-12s %5.0f m, steepest %4.1f deg" % (name, s[-1], g.max()))
ALL_TRAIL = np.concatenate([trail_pts[k][0] for k in trail_pts])


def ford_depth(P, depth, lim=0.36):
    """Where a trail crosses the river, the bed comes up to a broad shallow riffle."""
    d = np.full(len(P), 1e9)
    for k in range(0, len(P), 2):
        d[k] = np.min(np.hypot(ALL_TRAIL[:, 0] - P[k, 0], ALL_TRAIL[:, 1] - P[k, 1]))
    d = np.minimum.accumulate(np.minimum.accumulate(d)[::-1])[::-1] * 0 + d
    for k in range(1, len(P), 2):
        d[k] = min(d[k - 1], d[min(k + 1, len(P) - 1)])
    return np.minimum(depth, lim + np.maximum(d - 14.0, 0.0) * 0.03)


# ------------------------------------------------------------------------- the snow creek and Ice River
print("ice river")
ICE = [(-565.0, -905.0), (-505.0, -852.0), (-445.0, -800.0), (-385.0, -752.0), (-322.0, -702.0), (-290.0, -642.0),
       (-262.0, -582.0), (-284.0, -516.0), (-344.0, -470.0), (-414.0, -442.0), (-462.0, -418.0), (-476.0, -398.0)]
IP, is_ = resample(ICE, 2.0)
# first a soft valley along it, so the stream has somewhere to run
mi_, DI, KI = line_field(IP, 70.0)
gi = smooth1d(bilinear(H, IP[:, 0], IP[:, 1]), 25)
VAL = along(IP, gi, KI)
vb = ss(70.0, 12.0, DI) * mi_
H = H * (1 - vb * 0.7) + np.minimum(H, VAL + DI * 0.18) * vb * 0.7
gi = bilinear(H, IP[:, 0], IP[:, 1])
ilv = np.minimum.accumulate(smooth1d(gi, 14) - 0.3)
ilv = np.maximum(smooth1d(ilv, 10), LAKE_Y)
ilv = np.minimum.accumulate(ilv)
idep = 0.5 + 0.14 * NOISES[8](is_ / 30.0, np.full_like(is_, 4.1))
idep = ford_depth(IP, idep, 0.4)
ihw = 6.5 + 3.0 * ss(0.45, 0.9, is_ / is_[-1])       # wider as it nears the lake
mI, DI, KI = line_field(IP, 40.0)
ILV = along(IP, ilv, KI)
IDP = along(IP, idep, KI)
IHW = along(IP, ihw, KI)
# (build 175, Jesse 20:50Z: "a deeper carved riverbed" for Creek Road & Ice River) the Ice River's bed is
# carved like Creek Road's: a stony bed 0.2 m under the water with a deeper run wandering down it and rock
# bars across, a flat shelf of ice 1.2 to 2.2 m wide frozen out from each bank (just over the water,
# glassy: surface 10), and a raised, snowy rock shoulder 2 to 4 m wide either side before the slope
_itg = np.gradient(IP, axis=0)
_ik = np.clip(KI, 0, len(IP) - 1)
ISD = np.where(_itg[_ik, 0] * (Z - IP[_ik, 1]) - _itg[_ik, 1] * (X - IP[_ik, 0]) > 0.0, DI, -DI)
ISA = along(IP, is_, KI)
ISH = along(IP, 1.8 + 1.2 * (NOISES[10](is_ / 26.0, np.full_like(is_, 0.7)) * 0.5 + 0.5), KI)   # (175 QA) 1.8 to 3 m: at 1.2 m it was under one 2 m sample and never showed
IW = IHW - ISH
IOF = along(IP, 1.6 * NOISES[8](is_ / 48.0, np.full_like(is_, 5.3)), KI)
IRN = np.maximum(IDP - 0.22, 0.05)
ISW = along(IP, 2.0 + 2.0 * (NOISES[11](is_ / 34.0, np.full_like(is_, 2.2)) * 0.5 + 0.5), KI)
irub = (ledges(fbm(X, Z, 5.0, 2, 121) * 0.5 + 0.6, 0.22) - 0.45) * 0.5
ibar = 0.26 * np.clip(np.cos((ISA + ISD * 0.5) * (2.0 * np.pi / 27.0) + fbm(X, Z, 40.0, 2, 122) * 2.0), 0.0, 1.0) ** 10
ibed = ILV - 0.22 - IRN * ss(3.5, 0.8, np.abs(ISD - IOF)) + irub * 0.5 + ibar
ishelf = ILV + 0.04 + fbm(X, Z, 3.0, 1, 123) * 0.015
ishoulder = ILV + 0.34 + (DI - IHW) * 0.12 + irub * 0.7 + ledges(fbm(X, Z, 9.0, 2, 124) * 0.5 + 0.5, 0.25) * 0.3
ibank = ILV + 0.34 + ISW * 0.12 + (DI - IHW - ISW) * 0.42
iprof = np.where(DI < IW, ibed + (ishelf - ibed) * ss(IW - 0.9, IW, DI),
                 np.where(DI < IHW, ishelf, np.where(DI < IHW + ISW, ishoulder, ibank)))
ib = ss(40.0, 12.0, DI)
_iin = DI < IHW + ISW
H = np.where(mI, np.where(_iin, iprof, H * (1 - ib) + np.minimum(H, iprof) * ib), H)
ISL = along(IP, np.abs(np.gradient(ilv, is_)), KI)
iwet = mI & (DI < IHW + 1.0) & (H < ILV) & (ILV - H < 1.2) & (ISL < 0.25)
bodies.append({"kind": "river", "level": float(ilv[-1])})
WATER[iwet] = ILV[iwet]
WID[iwet] = len(bodies)
ICE_P = IP
ISL_ok = ISL < 0.25
ICE_SHELF = mI & (DI >= IW - 0.3) & (DI < IHW + 0.05) & ISL_ok
ICE_BED = mI & (DI < IW) & ISL_ok

# ------------------------------------------------------------------- Creek Road, Red Ford, the shallows
print("creek road and ford")
RIVER = [tuple(np.array(POOL) + np.array([0.6, 0.8]) * 20.0), (-305.0, -150.0), (-292.0, -70.0), (-275.0, 10.0), (-240.0, 80.0),
         (-185.0, 145.0), (-120.0, 195.0), (-60.0, 240.0), (-5.0, 320.0), (35.0, 410.0), (45.0, 505.0), (95.0, 585.0),
         (190.0, 640.0), (280.0, 700.0), (335.0, 760.0)]
P, s = resample(RIVER, 2.0)
_H_pool = H.copy()
k_mouth = int(np.argmin(np.hypot(P[:, 0] + 60.0, P[:, 1] - 240.0)))
s_mouth = s[k_mouth]
# the level: down the creek road from the pool to the mouth of the gorge, then gently to the shallows
lvl = np.where(s < s_mouth, POOL_Y - 0.25 - (POOL_Y - 0.25 - 53.0) * (np.minimum(s, s_mouth) / s_mouth) ** 0.95,
               53.0 - (53.0 - SH_Y - 0.05) * (np.maximum(s - s_mouth, 0.0) / (s[-1] - s_mouth)) ** 0.9)
road = 1.0 - ss(s_mouth - 40.0, s_mouth + 60.0, s)                # 1 on the creek road, 0 on the ford
gorge = ss(90.0, 150.0, s) * (1.0 - ss(s_mouth - 110.0, s_mouth - 20.0, s))
# the creek road: a channel of water about 11 m across with a dry stony shoulder, wider at a pull-out
k_po = int(np.argmin(np.hypot(P[:, 0] + 276.0, P[:, 1] - 12.0)))
pull = np.exp(-((s - s[k_po]) / 22.0) ** 2)
# (build 174, Jesse 20:50Z: "a deeper carved riverbed", narrower lines, raised shoulders) the creek
# road is a narrower channel (about 10 m) with a sunken deeper run wandering down it, shallows at its
# sides, rock bars across the bed to crawl over, and a raised, off-camber shoulder on each side that
# comes and goes: where it pinches out the bank drops straight into the water and the line is the stream
whw = road * 5.0 + (1 - road) * (10.0 + 18.0 * ss(s_mouth, s[-1] - 80.0, s) + 6.0 * NOISES[9](s / 60.0, np.full_like(s, 1.1)))
_swl = np.clip(2.6 + 2.6 * NOISES[11](s / 38.0, np.full_like(s, 0.4)), 0.0, 4.2) + pull * 9.0
_swr = np.clip(2.6 + 2.6 * NOISES[11](s / 38.0, np.full_like(s, 3.7)), 0.0, 4.2) + pull * 9.0
dhw_l = whw + road * _swl + (1 - road) * 1.5
dhw_r = whw + road * _swr + (1 - road) * 1.5
dhw = np.maximum(dhw_l, dhw_r)
dep = road * 0.2 + (1 - road) * (0.55 + 0.15 * NOISES[10](s / 45.0, np.full_like(s, 1.3)))
dep = ford_depth(P, dep, 0.36)
# the deep run: up to 0.9 m down the middle third, wandering side to side; at the crossings only a riffle
cdep = ford_depth(P, road * 0.58, 0.42) * road   # with the 0.2 m shallows: about 0.8 m down the run
coff = road * 1.9 * NOISES[8](s / 55.0, np.full_like(s, 2.6))
# (build 175) the Red Ford gets a channel too: a 0.3 m deeper run wandering across its broad dish, gone
# where a trail fords it (the crossings stay a shallow riffle)
fdep2 = ford_depth(P, (1 - road) * 0.3, 0.0)
foff = (1 - road) * 4.0 * NOISES[9](s / 70.0, np.full_like(s, 6.1))
m, D, K = line_field(P, 140.0)
LV = along(P, lvl, K)
WHW = along(P, whw, K)
DP = along(P, dep, K)
CDP = along(P, cdep, K)
COF = along(P, coff, K)
FRN = along(P, fdep2, K)
FOF = along(P, foff, K)
RD = along(P, road, K)
GG = along(P, gorge, K)
_tg = np.gradient(P, axis=0)
_kk = np.clip(K, 0, len(P) - 1)
SD = np.where(_tg[_kk, 0] * (Z - P[_kk, 1]) - _tg[_kk, 1] * (X - P[_kk, 0]) > 0.0, D, -D)   # signed: + left
DHW = np.where(SD > 0.0, along(P, dhw_l, K), along(P, dhw_r, K))
SA = along(P, s, K)
# the bed: the creek road's is rubble over a deep run with rock bars slanting across it; the ford's a
# broad dish with sand bars
rub = (ledges(fbm(X, Z, 5.0, 2, 26) * 0.5 + 0.6, 0.22) - 0.45) * 0.5
bar = np.maximum(fbm(X, Z, 38.0, 3, 27) - 0.25, 0.0) * 1.6 * (1 - RD)
run = CDP * ss(4.6, 1.0, np.abs(SD - COF))   # sloping sides: a wade to drive down into and out of
rbar = RD * 0.34 * np.clip(np.cos((SA + SD * 0.55) * (2.0 * np.pi / 31.0) + fbm(X, Z, 40.0, 2, 107) * 2.0), 0.0, 1.0) ** 10
bed = np.where(RD > 0.5, LV - DP - run + rub * 0.6 + rbar * (1.0 - 0.5 * ss(0.3, 0.8, run)),
               LV - DP * (1 - (D / np.maximum(WHW, 1.0)) ** 2) + bar * (1.0 - ss(1.5, 4.0, FRN * 20.0) * ss(6.0, 2.0, np.abs(SD - FOF)))
               - FRN * ss(5.0, 1.2, np.abs(SD - FOF)))
# the shoulder stands a lip of rock 0.3 m over the water and tilts up toward the bank (about 8 degrees)
shoulder = LV + 0.32 + np.maximum(D - WHW, 0.0) * 0.14 + rub * 0.7 + ledges(fbm(X, Z, 9.0, 2, 108) * 0.5 + 0.5, 0.25) * 0.3
# banks: the ford's are shelves of red sandstone, a metre a step; the creek road's rise to the walls
bank = LV + 0.35 + 0.2 * RD + np.where(RD > 0.5, np.maximum(D - DHW, 0.0) * 0.7,
                            ledges(np.maximum(D - DHW, 0.0) * 0.45 + fbm(X, Z, 18.0, 2, 28) * 0.7, 1.15))
prof = np.where(D < WHW, bed, np.where(D < DHW, shoulder, bank))
b = ss(140.0, 40.0, D) * (1.0 - RD * 0.0)
inner = D < DHW + 2.0
H = np.where(m, np.where(inner, prof, H * (1 - b) + np.clip(H, LV + 0.6, np.maximum(bank, LV + 0.6)) * b), H)
# the gorge: granite cliffs in ledges either side of the creek road, 18 to 26 m high, sloping off behind
wall_h = 18.0 + 8.0 * (fbm(X, Z, 90.0, 2, 29) * 0.5 + 0.5)
wall = LV + ledges(np.clip((D - DHW - 1.0) * 1.35 + fbm(X, Z, 14.0, 2, 30) * 1.6, 0.0, wall_h), 2.7, 0.75)
behind = LV + wall_h - np.maximum(D - DHW - wall_h / 1.35 - 4.0, 0.0) * 0.38
gw = np.where(D < DHW + 1.0, 0.0, np.minimum(wall, behind))
H = np.where(m & (GG > 0.0) & (D >= DHW + 1.0), np.maximum(H, H * (1 - GG) + gw * GG), H)
gorge_wall = m & (GG > 0.3) & (D > DHW + 1.0) & (D < DHW + 26.0)
# (build 169) the creek's banks were lifted to 60 cm over its water for 140 m round its start, and that
# filled the plunge pool back in under the falls: the pool and its basin keep the ground they had
_dpool = np.hypot(X - POOL[0], Z - POOL[1])
_keep = np.maximum(ss(42.0, 26.0, _dpool), _pb.astype(np.float64))
H = H * (1.0 - _keep) + _H_pool * _keep
_pw2 = (_keep > 0.5) & (H < POOL_Y - 0.05)
WATER[_pw2] = np.maximum(WATER[_pw2], POOL_Y)
WID[_pw2] = 1
rwet = m & (D < WHW + 2.0) & (H < LV)
bodies.append({"kind": "river", "level": float(SH_Y)})
WATER[rwet] = LV[rwet]
WID[rwet] = len(bodies)
RIVER_P = P
RIVER_L = lvl
creek_bed = m & (RD > 0.5) & (D < DHW)
RIVER_M, RIVER_WHW, RIVER_DHW = m, WHW, DHW   # (build 172) for the creek road's stones and brush
ford_bed = m & (RD <= 0.5) & (D < DHW + 1.0)
RIVER_D = D
river_road = RD
# the river's line counts as a trail where it is the road: rocks and trees keep off the way through
trail_dist = np.where(m & (RD > 0.5), np.minimum(trail_dist, np.maximum(D - DHW + 3.0, 0.0)), trail_dist)

# -------------------------------------------------------------------------------- the slot canyon
print("slot canyon")
SLOT = [(48.0, 505.0), (5.0, 518.0), (-40.0, 508.0), (-88.0, 522.0), (-130.0, 552.0), (-172.0, 575.0), (-212.0, 592.0),
        (-250.0, 610.0), (-282.0, 628.0), (-300.0, 640.0)]
CP, cs_ = resample(SLOT, 2.0)
cf = cs_ / cs_[-1]
mc, DC, KC = line_field(CP, 60.0)
j_lv = float(LV[int(round((505.0 - X0) / RES)), int(round((40.0 - X0) / RES))])
# the floor climbs gently from the river to the pond
floor = (j_lv - 0.15) + (POND_Y - 0.1 - (j_lv - 0.15)) * cf
FL = along(CP, floor, KC)
fw = along(CP, 3.6 + 1.4 * NOISES[9](cs_ / 30.0, np.full_like(cs_, 2.2)) + 5.0 * ss(0.85, 1.0, cf) + 4.0 * ss(0.08, 0.0, cf), KC)
# the walls stand in thin layers, near vertical, overhanging a little at the top in the picture;
# here steep steps up to the bench top (rock props sit on the ledges)
rough = ledges(fbm(X, Z, 9.0, 2, 31) * 0.6 + 0.6, 0.3) * 0.55
# (build 175) the slot's creek: a carved channel about 4 m across and up to half a metre deep, with low
# stone steps across it every 20 m or so to crawl down (was a 28 cm groove)
chan = ss(2.6, 0.9, DC)
CSA = along(CP, cs_, KC)
sstep = 0.22 * np.clip(np.cos(CSA * (2.0 * np.pi / 19.0) + fbm(X, Z, 30.0, 2, 126) * 1.5), 0.0, 1.0) ** 12 * chan
cprof = np.where(DC < fw, FL + rough * ss(1.2, 3.0, DC) - chan * 0.48 + sstep,
                 FL + 0.6 + ledges((DC - fw) * 2.1 + fbm(X, Z, 12.0, 2, 32) * 1.0, 1.8, 0.7))
carved = mc & (cprof < H - 0.3)
H = np.where(mc, np.minimum(H, cprof), H)
slot_floor = mc & (DC < fw + 0.8)
slot_wall = carved & (DC >= fw + 0.8)
clv = FL + 0.04
cwet = mc & (DC < 2.8) & (H < clv)
bodies.append({"kind": "river", "level": float(j_lv)})
WATER[cwet] = clv[cwet]
WID[cwet] = len(bodies)
CANYON_P = CP
trail_dist = np.where(mc, np.minimum(trail_dist, DC), trail_dist)

# ------------------------------------------------------------------- Redwall Canyon (build 170)
# A canyon about 700 m long cut into the Slickrock Desert, from a mouth on the valley floor west of
# the pond, round to the north and east, ending in a box under the plateau. Its walls stand in tiers
# of five or six metres with benches between them (shelf roads to drive along, some pinching out),
# its sandy floor climbs gently with dry pour-overs (sheer rock steps across the floor), and three
# climbs of rock steps lead from the floor to the rim (the stair lines, below).
print("redwall canyon")
RW = [(-470.0, 712.0), (-530.0, 700.0), (-590.0, 668.0), (-640.0, 612.0), (-700.0, 574.0), (-756.0, 522.0),
      (-790.0, 448.0), (-786.0, 364.0), (-750.0, 292.0), (-692.0, 238.0), (-630.0, 200.0)]
RWP, rws = resample(RW, 2.0)
rwf = rws / rws[-1]
mrw, DRW, KRW = line_field(RWP, 95.0)
_rw0 = float(bilinear(H, RWP[0, 0] + 30.0, RWP[0, 1] + 8.0))
RW_POUR = (0.3, 0.52, 0.74)          # where the floor steps up, as a share of the way in
RW_POUR_FACE = (0.45, 0.6, 0.7)     # each pour-over's step, easy to hard going up
_fl = _rw0 + 13.0 * rwf
for _pp, _ph in zip(RW_POUR, RW_POUR_FACE):
    _fl = _fl + _ph * ss(_pp - 0.0015, _pp + 0.0015, rwf)
RW_FLOOR = _fl
RWFL = along(RWP, RW_FLOOR, KRW)
rw_fw = 7.0 + 3.0 * NOISES[10](rws / 40.0, np.full_like(rws, 4.4)) + 4.0 * ss(0.12, 0.0, rwf) - 2.5 * ss(0.85, 1.0, rwf)
RWFW = along(RWP, rw_fw, KRW)
_wv = (DRW - RWFW) * 0.85 + fbm(X, Z, 18.0, 2, 66) * 1.8 + fbm(X, Z, 60.0, 2, 67) * 2.5
_wall = RWFL + 0.4 + ledges(np.maximum(_wv, 0.0), 5.5, 0.68)
_flr = RWFL + ledges(fbm(X, Z, 8.0, 2, 68) * 0.5 + 0.5, 0.25) * 0.35 - ss(3.0, 0.5, DRW) * 0.25
rwprof = np.where(DRW < RWFW, _flr, _wall)
rw_cut = mrw & (rwprof < H - 0.3)
H = np.where(mrw, np.minimum(H, rwprof), H)
rw_floor = mrw & (DRW < RWFW + 0.8)
rw_wall = rw_cut & (DRW >= RWFW + 0.8)
print("  canyon %.0f m, floor %.1f .. %.1f" % (rws[-1], RW_FLOOR[0], RW_FLOOR[-1]))

# ----------------------------------------------------------- rock ledges with sheer faces (build 170)
# The ground is a 2 m grid, so any step in it is really a ramp: fine for the big tiers, but rock
# crawling is about sheer edges a wheel has to climb. These slabs are solid blocks of sandstone with
# a flat top and straight sides (the park builds each as an irregular prism, solid to the car):
# stair lines up the canyon walls, ledges and stacked "wedding cake" rocks on the slickrock, and the
# pour-overs across the canyon floor. The Lo-Fi crawler walks up 0.7 m sheer steps in 4LO and stops at
# 0.85 m (tools/test_crawl.gd STEP=), so steps stay 0.3 to 0.8 m, most well under 0.7.
# A row: [x, top y, z, yaw, half-width across (local x), half-length along (local z), depth below the
# top, squareness 0..1 (0 an oval, 1 near a box)].
SLABS = []
slab_kind = []          # what each slab is for (stair, field, stack, pour) for the checks below
srng = np.random.default_rng(170)


def slab_ground(x, z, yaw, rx, rz):
    ca, sa = math.cos(yaw), math.sin(yaw)
    u = np.linspace(-0.95, 0.95, 6)
    U, V = np.meshgrid(u, u)
    keep = U * U + V * V < 1.0
    lx = U[keep] * rx
    lz = V[keep] * rz
    gx = x + lx * ca + lz * sa
    gz = z - lx * sa + lz * ca
    g = bilinear(H, gx, gz)
    return float(g.min()), float(g.max())


def add_slab(x, z, yaw, rx, rz, top, sq, kind, lo=None):
    gmin, gmax = slab_ground(x, z, yaw, rx, rz) if lo is None else (lo, lo)
    depth = max(top - gmin + 0.6, 0.8)
    SLABS.append([x, top, z, yaw, rx, rz, depth, sq])
    slab_kind.append(kind)


def stair_line(pts, width, step_lo, step_hi, tread_lo, tread_hi, kind="stair"):
    """A climb of sheer rock steps from pts[0] (low) to pts[-1] (high): the ground along the line is
    cut to an even ramp (a notch through the tiers), and the steps are slabs laid on it, each one's
    front edge standing `step` above the one below and its back flush with the ramp."""
    global H
    P, s = resample(pts, 1.0)
    L = float(s[-1])
    y0 = float(bilinear(H, P[0, 0], P[0, 1]))
    y1 = float(bilinear(H, P[-1, 0], P[-1, 1]))
    rise = y1 - y0
    # the steps: random heights and treads, scaled so they climb exactly the rise over the length
    st, tr = [], []
    while sum(tr) < L - 1.0:
        st.append(srng.uniform(step_lo, step_hi))
        tr.append(srng.uniform(tread_lo, tread_hi))
    st = np.array(st) * rise / sum(st)
    tr = np.array(tr) * L / sum(tr)
    edges = np.concatenate([[0.0], np.cumsum(tr)])
    tops = y0 + np.cumsum(st)
    yr = np.interp(s, edges, np.concatenate([[y0], tops]))          # the ramp: flush with each back edge
    m, D, K = line_field(P, width * 0.5 + 9.0)
    ramp = along(P, yr, K) - 0.2
    b = ss(width * 0.5 + 7.0, width * 0.5 + 0.8, D)
    H = np.where(m, H * (1 - b) + ramp * b, H)
    for k in range(len(tr)):
        sa_, sb_ = edges[k], edges[k + 1]
        sm = (sa_ + sb_) * 0.5 + 0.2
        cx, cz = np.interp(sm, s, P[:, 0]), np.interp(sm, s, P[:, 1])
        ka = int(np.clip(np.searchsorted(s, sm), 1, len(P) - 1))
        dx, dz = P[ka, 0] - P[ka - 1, 0], P[ka, 1] - P[ka - 1, 1]
        yaw = math.atan2(dx, dz) + srng.uniform(-0.08, 0.08)
        off = srng.uniform(-0.5, 0.5)
        cx += off * math.cos(yaw)
        cz -= off * math.sin(yaw)
        hw = width * 0.5 * srng.uniform(0.92, 1.1)
        hl = (sb_ - sa_) * 0.5 + 0.45
        add_slab(float(cx), float(cz), yaw, hw, hl, float(tops[k]), 0.75, kind, lo=float(tops[k] - st[k] - 0.4))
    print("  stair %-6s %4.0f m, %5.1f m up, %d steps of %.2f..%.2f m, treads %.1f..%.1f m" % (
        kind, L, rise, len(tr), st.min(), st.max(), tr.min(), tr.max()))
    return P, y0, y1


def rw_frame(f):
    """Redwall Canyon at a share f of the way in: centre, direction up-canyon, floor half-width."""
    sf = f * rws[-1]
    k = int(np.clip(np.searchsorted(rws, sf), 1, len(RWP) - 1))
    c = np.array([np.interp(sf, rws, RWP[:, 0]), np.interp(sf, rws, RWP[:, 1])])
    d = RWP[k] - RWP[k - 1]
    d = d / np.linalg.norm(d)
    return c, d, float(np.interp(sf, rws, rw_fw))


ISLAND = np.array([-690.0, 400.0])   # inside the canyon's bend


def rw_climb(f0, length, out, side, n=14):
    """Points for a climb out of the canyon: from the floor's edge at f0, up-canyon for `length`
    metres while working out to `out` metres past the floor's edge; side +1 toward the bend's inside."""
    pts = []
    for k in range(n + 1):
        u = k / n
        c, d, fw_ = rw_frame(f0 + u * length / rws[-1])
        nrm = np.array([-d[1], d[0]])
        if np.dot(ISLAND - c, nrm) * side < 0:
            nrm = -nrm
        pts.append(tuple(c + nrm * (fw_ - 1.5 + u * out)))
    return pts


print("rock ledges")
STAIRS = {}


def rw_stair(f0, out, side, width, st_lo, st_hi, tr_lo, tr_hi, kind):
    # as long as it has to be for its steps: the rise decides how many, the treads how far
    want = ((st_lo + st_hi) * 0.5) / ((tr_lo + tr_hi) * 0.5)     # rise per metre
    best = None
    for length in np.arange(60.0, 280.0, 4.0):
        pts = rw_climb(f0, length, out, side)
        rise = float(bilinear(H, *pts[-1])) - float(bilinear(H, *pts[0]))
        sp, ss_ = resample(pts, 1.0)
        err = abs(rise / ss_[-1] - want) + 0.0001 * length
        if rise > 15.0 and (best is None or err < best[0]):
            best = (err, length)
    length = best[1]
    return stair_line(rw_climb(f0, length, out, side), width, st_lo, st_hi, tr_lo, tr_hi, kind)


STAIRS["easy"] = rw_stair(0.12, 44.0, +1, 7.0, 0.32, 0.52, 2.6, 3.6, "easy")
STAIRS["medium"] = rw_stair(0.44, 46.0, -1, 7.0, 0.42, 0.62, 2.4, 3.3, "medium")
STAIRS["hard"] = rw_stair(0.75, 40.0, +1, 6.5, 0.55, 0.75, 2.6, 3.3, "hard")
# the pour-overs: a sheer step of sandstone right across the floor and into both walls
for _pp, _ph in zip(RW_POUR, RW_POUR_FACE):
    c, d, fw_ = rw_frame(_pp + 1.2 / rws[-1])
    yaw = math.atan2(d[0], d[1])
    top = float(np.interp((_pp + 0.004) * rws[-1], rws, RW_FLOOR)) + 0.03
    add_slab(float(c[0]), float(c[1]), yaw, fw_ + 4.0, 2.0, top, 0.9, "pour", lo=top - _ph - 0.3)
# the ground under a pour-over's upper half comes up to its top (the floor steps up there)
stair_mask = np.zeros((N, N), dtype=bool)
for _nm, (_sp, _y0, _y1) in STAIRS.items():
    _m, _d, _ = line_field(_sp, 8.0)
    stair_mask |= _m & (_d < 5.5)

# ledge fields on the open slickrock: lone shelves a wheel high, to pick a line across
gz_, gx_ = np.gradient(H, RES)
_sl = np.degrees(np.arctan(np.sqrt(gx_ * gx_ + gz_ * gz_)))
_open = (rockd > 0.85) & (ring < 0.2) & (DRW > RWFW + 30.0) & (trail_dist > 6.0) & (_sl < 16.0) & ~stair_mask
_zone = fbm(X, Z, 90.0, 2, 69)
field_taken = []
_tries = 0
_cand = np.argwhere(_open & (_zone > -0.1))
srng.shuffle(_cand)
for j, i in _cand[:60000]:
    x = X0 + i * RES + srng.uniform(-1, 1)
    z = X0 + j * RES + srng.uniform(-1, 1)
    if any((x - a) ** 2 + (z - b) ** 2 < 9.0 ** 2 for a, b in field_taken[-500:]):
        continue
    yaw = srng.uniform(0, math.tau)
    rx, rz = srng.uniform(2.5, 6.5), srng.uniform(2.0, 4.5)
    gmin, gmax = slab_ground(x, z, yaw, rx, rz)
    top = gmax + srng.uniform(0.3, 0.65)
    if top - gmin > 1.0:
        continue
    add_slab(x, z, yaw, rx, rz, top, srng.uniform(0.1, 0.5), "field")
    field_taken.append((x, z))
    if len(field_taken) >= 700:
        break
# stacked rocks: a wide shelf, a smaller one on it, and so on, a step at a time to a top to stand on
STACKS = []
_cand = np.argwhere((rockd > 0.9) & (ring < 0.15) & (np.abs(X) < 870) & (np.abs(Z) < 870) & (DRW > RWFW + 45.0) & (trail_dist > 14.0) & (_sl < 10.0) & ~stair_mask)
srng.shuffle(_cand)
for j, i in _cand:
    x = X0 + i * RES
    z = X0 + j * RES
    if any((x - a) ** 2 + (z - b) ** 2 < 70.0 ** 2 for a, b, _ in STACKS):
        continue
    if any((x - a) ** 2 + (z - b) ** 2 < 16.0 ** 2 for a, b in field_taken):
        continue
    tiers = int(srng.integers(3, 6))
    r = srng.uniform(8.0, 11.0)
    yaw = srng.uniform(0, math.tau)
    gmin, gmax = slab_ground(x, z, yaw, r, r * 0.8)
    if gmax - gmin > 2.0:
        continue
    top = gmax
    cx, cz = x, z
    lean = srng.uniform(0, math.tau)
    for t in range(tiers):
        top += srng.uniform(0.45, 0.68)
        add_slab(cx, cz, yaw + srng.uniform(-0.4, 0.4), r, r * srng.uniform(0.7, 0.9), top, srng.uniform(0.15, 0.45), "stack",
                 lo=gmin if t == 0 else top - 1.4)
        tcx, tcz = cx, cz
        cx += math.cos(lean) * r * 0.18
        cz += math.sin(lean) * r * 0.18
        r *= srng.uniform(0.66, 0.76)
        if r < 2.6:
            break
    STACKS.append((tcx, tcz, top))
    if len(STACKS) >= 14:
        break
# ------------------------------------------------- Mesa Steps and Hoodoo Plateau (build 177)
# (build 177, off-road overhaul slice 4; Jesse: "Swap the smooth rounded mounds for sharp, stepped,
# flat-topped low-poly rock slabs and layered ledges. Build actual stair-stepped crawling lines and
# narrow shelf climbs framed by jagged red rock boulders.")
#   - the ground over the plateau's west face (Mesa Steps) and over the Hoodoo Plateau's top is cut into
#     flat benches with short steep risers (layered ledges), the trails across it in half-height steps
#   - three stair lines up the face, each a notch of sheer-fronted slabs: easy (0.3 to 0.5 m steps, 8 m
#     wide, the trail up), medium (0.5 to 0.75 m) and hard (0.8 to 1.2 m ledges, each with a rock kicker
#     on alternating sides to climb it by, and an off-camber step)
#   - two narrow shelf climbs, 3.6 to 3.8 m wide, wall on one side and a drop on the other: along the face to a
#     lookout ledge, and round the side of the stacked mesa south of the hoodoos to its top
#   - fields of lone flat-topped ledges and stacked rocks over the plateau's top and the face's benches
# The steps are slabs (solid prisms with sheer sides, below) so their edges are true risers; the 2 m
# ground grid alone would turn every step into a ramp.
print("mesa steps (build 177)")
mrng = np.random.default_rng(177)
MS_PLACE = (298.0, 424.0)
HP_PLACE = (452.0, 522.0)
# layered ledges: the ground quantised into benches (risers in the last 14% of each step)
_er = np.sqrt(((X - 345.0) / 88.0) ** 2 + ((Z - 425.0) / 175.0) ** 2) + fbm(X, Z, 60.0, 2, 177) * 0.12
w_ms = ss(1.0, 0.8, _er) * ss(FLOOR + 0.6, FLOOR + 2.6, H) * (WATER < -999)
w_hp = ss(0.72, 0.92, se) * ss(0.85, 0.98, pe) * (1.0 - ss(0.15, 0.35, ring)) * (1.0 - w_ms)
w_hp *= ss(14.0, 24.0, dist2(*HP_PLACE))          # the place's start pad stays flat
_ph = fbm(X, Z, 90.0, 2, 178) * 1.6
_tw = ss(3.0, 8.0, trail_dist)                     # on the trails: half-height steps
_gz0, _gx0 = np.gradient(H, RES)
_ws = ss(16.0, 28.0, np.degrees(np.arctan(np.sqrt(_gx0 * _gx0 + _gz0 * _gz0))))   # steep: tiers 2.6 m tall
_q_ms = (ledges(H + _ph, 0.9, 0.86) - _ph) * (1.0 - _ws) + (ledges(H + _ph, 2.6, 0.7) - _ph) * _ws
_q_hp = (ledges(H + _ph, 1.0, 0.86) - _ph) * (1.0 - _ws) + (ledges(H + _ph, 2.2, 0.7) - _ph) * _ws
_q_tr = ledges(H + _ph, 0.4, 0.82) - _ph
_qa = _q_ms * w_ms + _q_hp * (1.0 - w_ms)
_qa = _qa * _tw + _q_tr * (1.0 - _tw)
w_terr = np.clip(w_ms + w_hp, 0.0, 1.0)
H = H * (1.0 - w_terr) + _qa * w_terr
MESA_ZONE = w_terr > 0.5

MESA_LINES = {}   # name -> (dense points, y at the bottom, y at the top, [(x, z) of each kicker])
mesa_mask = np.zeros((N, N), dtype=bool)
_mdist = np.full((N, N), 1e9)


def mesa_line(pts, width, st_lo, st_hi, tr_lo, tr_hi, kind, blend=2.6, kick=0.0, camber=None, rim=False):
    """(build 177) A stair line that follows the lie of the land: the ground along pts is made a
    monotone climb no steeper than the steps allow (cut where the land is steeper, filled where it
    dips), then broken into sheer steps of st_lo..st_hi wherever it rises, each step a slab whose front
    stands the step above the ground before it. Flat stretches stay flat ground. kick > 0: every step
    over `kick` gets a kicker rock in front of it at about half its height, on alternating sides.
    camber: the index of a step split down the middle, one half 0.42 m higher (off-camber).
    rim: a low lip of rock along the edges where the land falls away beside the line."""
    global H, mesa_mask, _mdist
    Hb = H.copy()
    P, s = resample(pts, 1.0)
    ds = float(s[1] - s[0])
    T0 = smooth1d(bilinear(H, P[:, 0], P[:, 1]), 3)
    g = (st_lo + st_hi) / (tr_lo + tr_hi)
    # it ends at the level of the land it comes out on (the highest ground just past its end), so the
    # top step is never a wall
    _de = (P[-1] - P[-4]) / max(np.linalg.norm(P[-1] - P[-4]), 1e-6)
    _ne = np.array([-_de[1], _de[0]])
    T0[-1] = max(T0[-1], max(float(bilinear(H, *(P[-1] + _de * a_ + _ne * b_))) for a_ in (0.0, 3.0, 6.0, 9.0) for b_ in (-3.0, 0.0, 3.0)))
    T = T0.copy()
    for k in range(1, len(T)):
        T[k] = min(max(T0[k], T[k - 1]), T[k - 1] + g * ds)
    T[-1] = max(T[-1], T0[-1])
    for k in range(len(T) - 2, -1, -1):
        T[k] = max(T[k], T[k + 1] - g * ds)
    if T[0] > T0[0] + 0.3:
        print("  !! %s: line too short, starts %.1f m up" % (kind, T[0] - T0[0]))
    # risers wherever the climb has gained about half the next step, never closer than tr_lo
    lev = [float(T[0])]
    edges = []
    nxt = mrng.uniform(st_lo, st_hi)
    last = -1e9
    for k in range(len(s)):
        gap = tr_lo if T[k] - lev[-1] < nxt * 1.3 else tr_lo * 0.7     # (closer when it has fallen behind)
        if T[k] >= lev[-1] + nxt * 0.5 and s[k] - last >= gap and s[k] < s[-1] - 1.0:
            edges.append(float(s[k]))
            lev.append(lev[-1] + nxt)
            last = float(s[k])
            nxt = mrng.uniform(st_lo, st_hi)
    edges = np.array(edges)
    lev = np.array(lev)
    st = np.diff(lev)
    nxe = np.concatenate([edges[1:], [s[-1]]])
    sl = np.minimum(nxe - edges, mrng.uniform(tr_lo, tr_hi, len(edges)))   # each slab's length
    # the ground: flat before each step, rising under its slab to its top, then flat
    ks, ky = [0.0], [lev[0]]
    for k in range(len(edges)):
        ks += [edges[k] - 0.01, edges[k] + sl[k]]
        ky += [lev[k], lev[k + 1]]
    ks.append(float(s[-1]))
    ky.append(lev[-1])
    yr = np.interp(s, ks, ky)
    m, D, K = line_field(P, width * 0.5 + blend + 6.0)
    ramp = along(P, yr, K) - 0.12
    b = ss(width * 0.5 + 0.8 + blend, width * 0.5 + 0.8, D)
    H = np.where(m, H * (1 - b) + ramp * b, H)
    # where the line stands above the land its sides are a steep bank (1.2 m a metre), not a sheer drop
    # into a ditch between it and the face
    H = np.where(m & (D > width * 0.5 + 0.8), np.maximum(H, ramp - 1.2 * (D - width * 0.5 - 0.8)), H)
    if rim:
        # and a lip of rock a third of a metre high along the edge wherever the land falls away
        lip = m & (D > width * 0.5 + 0.2) & (D < width * 0.5 + 1.6) & (Hb < ramp - 1.5)
        H = np.where(lip, np.maximum(H, ramp + 0.35), H)
    kicks = []
    for k in range(len(edges)):
        sm = edges[k] + sl[k] * 0.5 + 0.2
        cx, cz = np.interp(sm, s, P[:, 0]), np.interp(sm, s, P[:, 1])
        ka = int(np.clip(np.searchsorted(s, sm), 1, len(P) - 1))
        dx, dz = P[ka, 0] - P[ka - 1, 0], P[ka, 1] - P[ka - 1, 1]
        yaw = math.atan2(dx, dz) + mrng.uniform(-0.07, 0.07)
        hw = width * 0.5 * mrng.uniform(0.94, 1.08)
        hl = sl[k] * 0.5 + 0.45
        lo = float(lev[k] - 0.4)
        lx, lz = math.cos(yaw), -math.sin(yaw)        # local x (across the line) in the world
        if camber is not None and k == camber:
            for sd, up in ((-1.0, 0.42), (1.0, 0.0)):
                add_slab(float(cx + sd * lx * hw * 0.5), float(cz + sd * lz * hw * 0.5), yaw, hw * 0.52, hl, float(lev[k + 1] + up), 0.8, kind, lo=lo)
        else:
            add_slab(float(cx), float(cz), yaw, hw, hl, float(lev[k + 1]), 0.75, kind, lo=lo)
        if kick > 0.0 and st[k] > kick:
            # a kicker: a block about half the step high against the foot of the ledge, a truck wide,
            # on alternating sides, so the ledge is climbed in two halves where you put the wheels
            se_ = edges[k] - 0.75
            kx, kz = np.interp(se_, s, P[:, 0]), np.interp(se_, s, P[:, 1])
            side = 1.0 if len(kicks) % 2 == 0 else -1.0
            off = width * 0.5 - 1.55
            kx += side * lx * off
            kz += side * lz * off
            add_slab(float(kx), float(kz), yaw, 1.35, 0.95, float(lev[k] + st[k] * mrng.uniform(0.46, 0.54)), 0.85, kind, lo=float(lev[k] - 0.4))
            kicks.append((float(kx), float(kz)))
    on = m & (D < width * 0.5 + 0.6)
    mesa_mask |= on
    _mdist = np.minimum(_mdist, np.where(m, D - width * 0.5, 1e9))
    tr = np.diff(np.concatenate([edges, [s[-1]]]))
    print("  line %-7s %4.0f m, %5.1f m up, %d steps of %.2f..%.2f m, treads %.1f..%.1f m, %d kickers" % (
        kind, s[-1], lev[-1] - lev[0], len(st), st.min(), st.max(), tr[:-1].min() if len(tr) > 1 else 0, tr[:-1].max() if len(tr) > 1 else 0, len(kicks)))
    return P, float(lev[0]), float(lev[-1]), kicks


def mesa_shelf(pts, y0, y1, width, wall_side, kind, end_pad=0.0):
    """(build 177) A narrow shelf road along a cliff: pts follow the face; the shelf climbs evenly from
    y0 to y1 in small steps (a slab every 4 m), the ground on the `wall_side` (+1: the side to the right
    of the direction of travel, -1 the left) rises as a near sheer wall, and on the other side drops
    away 3 m a metre, to 6 m under the shelf. end_pad: a wider ledge at the top end (a lookout)."""
    global H, mesa_mask, _mdist
    P, s = resample(pts, 1.0)
    L = float(s[-1])
    yr = y0 + (y1 - y0) * (s / L)
    m, D, K = line_field(P, width * 0.5 + 16.0)
    # which side of the line each sample is on (+ left of travel)
    ka = np.clip(K, 0, len(P) - 2)
    tx = P[ka + 1, 0] - P[ka, 0]
    tz = P[ka + 1, 1] - P[ka, 1]
    tl = np.maximum(np.hypot(tx, tz), 1e-6)
    sgn = np.sign(((X - P[ka, 0]) * (-tz) + (Z - P[ka, 1]) * tx) / tl + 1e-6)
    ramp = along(P, yr, K)
    hw = width * 0.5
    padw = np.zeros_like(D)
    if end_pad > 0.0:
        padw = end_pad * ss(L - 14.0, L - 4.0, along(P, s, K))
    halfw = hw + padw
    inner = m & (D < halfw + 0.3)
    wall = m & (D >= halfw + 0.3) & (sgn * wall_side > 0)
    drop = m & (D >= halfw + 0.3) & (sgn * wall_side < 0)
    H = np.where(inner, ramp - 0.1, H)
    # the wall: the face itself, cut sheer at the shelf's edge (with a kerb of rock where it is low)
    H = np.where(wall & (H > ramp + 0.2), np.maximum(H, ramp + np.minimum((D - halfw) * 2.5, 0.8)), H)
    # the drop: the land falls away from the edge (where anything stands higher than the shelf beside
    # it, it is cut down 3 m a metre out, to 6 m below)
    H = np.where(drop & (H > ramp - 0.3), np.minimum(H, ramp - np.minimum((D - halfw) * 3.0, 6.0) - 0.3), H)
    # but no pit beside it lower than where it starts (holes in the land next to its foot are filled)
    H = np.where(drop & (D < halfw + 8.0), np.maximum(H, y0 - 0.4 - (D - halfw) * 0.8), H)
    # slabs along it: a sheer outer edge and small steps up
    n = max(2, int(L / 4.0))
    sedge = np.linspace(0.0, L, n + 1)
    for k in range(n):
        sa_, sb_ = sedge[k], sedge[k + 1]
        sm = (sa_ + sb_) * 0.5
        cx, cz = np.interp(sm, s, P[:, 0]), np.interp(sm, s, P[:, 1])
        kk = int(np.clip(np.searchsorted(s, sm), 1, len(P) - 1))
        dx, dz = P[kk, 0] - P[kk - 1, 0], P[kk, 1] - P[kk - 1, 1]
        yaw = math.atan2(dx, dz)
        top = float(np.interp(sb_, s, yr))
        w_ = hw + (end_pad * ss(L - 14.0, L - 4.0, sm) if end_pad > 0 else 0.0)
        add_slab(float(cx), float(cz), yaw, w_ * 0.98, (sb_ - sa_) * 0.5 + 0.35, top, 0.85, kind, lo=top - 7.0)
    mesa_mask |= inner
    _mdist = np.minimum(_mdist, np.where(m, D - hw, 1e9))
    print("  shelf %-7s %4.0f m, %.1f to %.1f m (%.0f%%), %.1f m wide, %d slabs" % (kind, L, y0, y1, (y1 - y0) / L * 100.0, width, n))
    return P, y0, y1


# the stair lines up the face, west to east (y there is the plateau's foot to its top)
MESA_LINES["easy"] = mesa_line(TRAILS["mesa_climb"], 8.0, 0.3, 0.5, 2.6, 3.6, "m_easy", rim=True)
MESA_LINES["medium"] = mesa_line([(284.0, 318.0), (304.0, 300.0), (324.0, 282.0), (344.0, 264.0), (366.0, 248.0), (410.0, 238.0)], 6.5, 0.5, 0.75, 2.4, 3.2,
                                 "m_medium", rim=True)
MESA_LINES["hard"] = mesa_line([(298.0, 426.0), (312.0, 424.0), (336.0, 419.0), (360.0, 413.0), (396.0, 405.0)], 6.0, 0.8, 1.2, 2.7, 3.3, "m_hard",
                               kick=0.78, camber=7)
# the shelf along the face from beside the place up to a lookout ledge over the valley
_shy0 = float(bilinear(H, 304.0, 402.0)) + 0.4
MESA_LINES["shelf"] = mesa_shelf([(304.0, 402.0), (306.0, 380.0), (310.0, 356.0), (315.0, 334.0)], _shy0, _shy0 + 9.5, 3.6, 1, "m_shelf", end_pad=2.4)
# the stacked mesa south of the hoodoos: a shelf round its east and south sides to the top
# (it follows the face: at each angle the shelf runs where the cliff stands 1.2 m over its level)
_mc = np.array(PL_MESAS[2][:2])
_ang = np.linspace(math.radians(-70.0), math.radians(150.0), 23)
_rh = lambda a, r: float(bilinear(H, _mc[0] + math.cos(a) * r, _mc[1] + math.sin(a) * r))
_spy0 = _rh(_ang[0], 52.0) + 0.3
_spy1 = float(np.median([_rh(a, 27.0) for a in np.linspace(0.0, math.tau, 24, endpoint=False)])) - 0.2
_rc = []
for k, a in enumerate(_ang):
    yk = _spy0 + (_spy1 - _spy0) * k / (len(_ang) - 1)
    rk = 18.0
    for r in np.arange(18.0, 60.0, 0.5):
        if _rh(a, r) >= yk + 1.2:
            rk = r
    _rc.append(float(np.clip(rk + 2.1, 20.0, 56.0)))
_rc = np.convolve(np.pad(_rc, 1, mode="edge"), np.ones(3) / 3.0, mode="valid")
_sp = [(float(_mc[0] + math.cos(a) * r), float(_mc[1] + math.sin(a) * r)) for a, r in zip(_ang, _rc)]
MESA_LINES["spiral"] = mesa_shelf(_sp, _spy0, _spy1, 3.8, 1, "m_shelf", end_pad=0.0)

# lone flat-topped ledges and stacked rocks over the benches of the face and the plateau's top
_gzm, _gxm = np.gradient(H, RES)
_slm = np.degrees(np.arctan(np.sqrt(_gxm * _gxm + _gzm * _gzm)))
_okf = MESA_ZONE & (_mdist > 5.0) & (trail_dist > 7.0) & (_slm < 18.0) & (dist2(*HP_PLACE) > 28.0) & (dist2(*MS_PLACE) > 24.0)
_cand = np.argwhere(_okf & (fbm(X, Z, 70.0, 2, 179) > -0.25))
mrng.shuffle(_cand)
_mf_taken = []
for j, i in _cand[:40000]:
    x = X0 + i * RES + mrng.uniform(-1, 1)
    z = X0 + j * RES + mrng.uniform(-1, 1)
    if any((x - a) ** 2 + (z - b) ** 2 < 10.0 ** 2 for a, b in _mf_taken[-500:]):
        continue
    yaw = mrng.uniform(0, math.tau)
    rx, rz = mrng.uniform(2.5, 7.0), mrng.uniform(2.0, 4.5)
    if _mdist[j, i] < max(rx, rz) + 3.0 or trail_dist[j, i] < max(rx, rz) + 3.5:   # clear of the lines and trails
        continue
    gmin, gmax = slab_ground(x, z, yaw, rx, rz)
    if gmax - gmin > 1.2:
        continue
    top = gmax + mrng.uniform(0.35, 0.8)
    add_slab(x, z, yaw, rx, rz, top, mrng.uniform(0.35, 0.8), "m_field")
    _mf_taken.append((x, z))
    # some get a second, smaller ledge on top (a step to climb onto)
    if mrng.random() < 0.3:
        add_slab(x + mrng.uniform(-1, 1), z + mrng.uniform(-1, 1), yaw + mrng.uniform(-0.5, 0.5), rx * 0.6, rz * 0.6,
                 top + mrng.uniform(0.35, 0.6), mrng.uniform(0.35, 0.8), "m_field", lo=top - 0.5)
    if len(_mf_taken) >= 520:
        break
print("  mesa ledges: %d" % len(_mf_taken))
# rock bands across the cliffs: a ledge every 3.2 m up the face, each a chain of slabs bedded in it
# along the contour, flat on top and sheer in front, so the face stands in layers (Mesa Steps' face and
# the stacked mesa the spiral shelf climbs), broken here and there
_gzm, _gxm = np.gradient(H, RES)
_slm = np.degrees(np.arctan(np.sqrt(_gxm * _gxm + _gzm * _gzm)))
_bzone = (w_ms > 0.5) | (dist2(*PL_MESAS[2][:2]) < 66.0)
_face = MESA_ZONE & _bzone & (_slm > 22.0) & (_mdist > 3.5) & (trail_dist > 6.0) & (dist2(*MS_PLACE) > 16.0)
_band_n = fbm(X, Z, 30.0, 2, 181)
_lvl = fbm(X, Z, 120.0, 2, 182) * 1.2
_bands = []
_bhash = {}
_bc = np.argwhere(_face & (_band_n > -0.25))
for j, i in _bc[mrng.permutation(len(_bc))]:
    x = X0 + i * RES
    z = X0 + j * RES
    y = H[j, i]
    li = int(round((y - 1.2 - _lvl[j, i]) / 3.2))
    lvl = li * 3.2 + 1.2 + _lvl[j, i]
    if abs(y - lvl) > 0.8:
        continue
    cx_, cz_ = int(x // 8.0), int(z // 8.0)
    if any((x - a) ** 2 + (z - b) ** 2 < 4.0 ** 2 for ox in (-1, 0, 1) for oz in (-1, 0, 1) for a, b in _bhash.get((li, cx_ + ox, cz_ + oz), ())):
        continue
    gx_, gz_ = _gxm[j, i], _gzm[j, i]
    gl = math.hypot(gx_, gz_)
    yaw = math.atan2(-gz_ / gl, gx_ / gl)          # local z along the contour, local x up the face
    rx, rz = mrng.uniform(1.8, 2.4), mrng.uniform(2.4, 3.0)
    if _mdist[j, i] < rz + 4.5 or trail_dist[j, i] < rz + 5.0:   # never bedded into a line's edge
        continue
    add_slab(x - gx_ / gl * 0.4, z - gz_ / gl * 0.4, yaw, rx, rz, float(lvl + mrng.uniform(0.15, 0.4)), mrng.uniform(0.5, 0.9), "m_band")
    _bands.append((x, z))
    _bhash.setdefault((li, cx_, cz_), []).append((x, z))
    if len(_bands) >= 1100:
        break
print("  mesa rock bands: %d" % len(_bands))
stair_mask |= mesa_mask
# the ground under the stair lines and shelves counts as a trail (rocks and hoodoos keep off)
trail_dist = np.minimum(trail_dist, np.where(mesa_mask, 0.0, np.maximum(_mdist, 0.0) + 0.6))

print("  slabs: %d (%s)" % (len(SLABS), ", ".join("%s %d" % (k, slab_kind.count(k)) for k in sorted(set(slab_kind)))))
print("  stacks:", [(round(a), round(b), round(c, 1)) for a, b, c in STACKS])
SLAB_A = np.array(SLABS, dtype=np.float64)


def slab_cover(pad=0.0):
    """Grid samples under the slabs (their footprints as ovals, a little generous) and the top of the
    highest slab over each."""
    top = np.full((N, N), -1e9)
    for x, yt, z, yaw, rx, rz, dep, sq in SLAB_A:
        R = max(rx, rz) + pad
        i0 = max(0, int((x - R - X0) / RES)); i1 = min(N, int((x + R - X0) / RES) + 2)
        j0 = max(0, int((z - R - X0) / RES)); j1 = min(N, int((z + R - X0) / RES) + 2)
        lx = (X[j0:j1, i0:i1] - x) * math.cos(yaw) - (Z[j0:j1, i0:i1] - z) * math.sin(yaw)
        lz = (X[j0:j1, i0:i1] - x) * math.sin(yaw) + (Z[j0:j1, i0:i1] - z) * math.cos(yaw)
        inside = (lx / (rx + pad)) ** 2 + (lz / (rz + pad)) ** 2 < 1.0
        sub = top[j0:j1, i0:i1]
        sub[inside] = np.maximum(sub[inside], yt)
    return top
# the ground never shows through a slab's top
_stop = slab_cover(-0.4)
H = np.where(_stop > -1e8, np.minimum(H, _stop - 0.12), H)
# the canyon's floor counts as a trail down the middle (rocks keep to the sides), like the slot's
trail_dist = np.where(mrw, np.minimum(trail_dist, np.where(DRW < RWFW, DRW, 1e9)), trail_dist)
if os.environ.get("GEN_STOP") == "canyon":
    np.save("/tmp/b170/slabs.npy", SLAB_A)
    np.save("/tmp/b170/H.npy", H)
    np.save("/tmp/b170/rockd.npy", rockd)
    sys.exit(0)

# --------------------------------------------------------------------------- Boulder Alley's strip
# (the park lays the boulders; here the ground under them is made an even, gentle strip)
ALLEY = {"start": [238.0, 42.0], "dir": [1.0, -0.12]}
_ad = np.array(ALLEY["dir"]) / np.linalg.norm(ALLEY["dir"])
ALLEY["dir"] = [float(_ad[0]), float(_ad[1])]
_a0 = np.array(ALLEY["start"]) - _ad * 14.0
AP, _ = resample([_a0, np.array(ALLEY["start"]) + _ad * 112.0], 2.0)
ma, DA, KA_ = line_field(AP, 40.0)
ay = smooth1d(bilinear(H, AP[:, 0], AP[:, 1]), 40)
ay = np.linspace(ay[0], ay[-1], len(ay)) * 0.6 + ay * 0.4
AY = along(AP, ay, KA_)
ab = ss(40.0, 14.0, DA)
H = np.where(ma, H * (1 - ab) + AY * ab, H)
alley_zone = ma & (DA < 16.0)

# ------------------------------------------------------------------- deep ruts and puddles (Mudwood)
print("materials")
gz, gx = np.gradient(H, RES)
slope = np.degrees(np.arctan(np.sqrt(gx * gx + gz * gz)))
n1 = fbm(X, Z, 60.0, 3, 9)
n2 = fbm(X, Z, 14.0, 2, 1)
MAT[:] = GRASS
mid = (1 - north) * (1 - west) * (1 - east) * (1 - se) * (1 - south)
MAT[(mid > 0.5) & (n1 > 0.18)] = MEADOW
MAT[(mid > 0.5) & (n1 < -0.2)] = FOREST
MAT[(pinef > 0.5) | (gran > 0.5) | (east > 0.5)] = FOREST
MAT[(east > 0.5) & (n1 > 0.25)] = GRASS
MAT[(gran > 0.5) & ((slab > 0.3) | (slope > 18 + n2 * 6))] = ROCK
MAT[(gk > 0.35) & (slope > 10)] = ROCK
MAT[(pinef > 0.5) & (slope > 26)] = ROCK
red = np.maximum(np.maximum(np.maximum(south, se), bench), rockd)
MAT[red > 0.5] = DESERT
MAT[(red > 0.4) & ((slope > 16 + n2 * 5) | (mesa_any > 0.3) | (butte_any > 0.3))] = REDROCK
MAT[(bench > 0.5) & (slope > 9)] = REDROCK
MAT[gorge_wall & (slope > 12)] = ROCK   # (build 172) ledge tops too, granite all the way up
snowline = 162.0 + n1 * 12.0 - north * 25.0
snowy = ((north > 0.55) | ((H > snowline) & (north > 0.2))) & (red < 0.3) & (redw < 0.5)
# (build 174, polish round 4) Granite Heights bare grey slab, as in the picture of the climb above the lake
snowy &= ~((gran > 0.5) & (H < 235.0))
MAT[snowy] = SNOW
MAT[snowy & (slope > 33 + n2 * 4)] = ROCK
MAT[(outc > 0.3) & (slope > 16)] = ROCK
MAT[(ring > 0.5) & (redw > 0.5) & (slope > 14)] = REDROCK
MAT[(ring > 0.5) & (redw < 0.5) & (slope > 30)] = ROCK
MAT[(ring > 0.5) & (redw < 0.5) & (H > 175 + n1 * 20)] = SNOW
# the river's beds and shoulders
MAT[creek_bed] = GRAVEL
MAT[ford_bed & (MAT != REDROCK)] = SAND
MAT[slot_wall | (slot_floor & (DC > 2.0))] = REDROCK
MAT[slot_floor & (DC <= 2.0)] = MUD
MAT[(WATER > -999) & (H < WATER - 0.05) & ~ford_bed] = GRAVEL
near_shore = (np.abs(H - np.maximum(WATER, -1000)) < 0.6)
MAT[near_shore & (WATER > -999) & (MAT != SNOW) & ~ford_bed] = GRAVEL
MAT[near_shore & (WATER > -999) & ford_bed] = SAND
MAT_PRE179 = MAT.copy()   # (build 179) the land's own ground under the trails, for the narrowed trails' shoulders
MAT[trail_mask & (MAT != SNOW) & (MAT != MUD)] = DIRT
MAT[trail_mask & (trail_rock > 0.45) & (MAT != SNOW)] = np.where(red[trail_mask & (trail_rock > 0.45) & (MAT != SNOW)] > 0.4, REDROCK, ROCK)
MAT[trail_mask & (red > 0.5) & (trail_rock <= 0.45)] = DESERT
# (build 169, Jesse: "more terrain variation like soft grass, sand, rocks, mud, snow") the green
# country broken up: sandy clearings, bare rock slabs to crawl over, gravel washes, soft meadow grass
_gv = np.isin(MAT, [GRASS, FOREST, MEADOW]) & ~trail_mask
_n5 = fbm(X, Z, 34.0, 3, 51)
_n6 = fbm(X, Z, 22.0, 3, 52)
_n7 = fbm(X, Z, 48.0, 2, 53)
MAT[_gv & (_n7 > 0.3)] = MEADOW
MAT[_gv & (_n5 > 0.42) & (slope < 16)] = SAND
MAT[_gv & (_n6 > 0.44) & (slope > 7) & (slope < 34)] = ROCK
MAT[_gv & (_n6 < -0.5) & (slope < 12)] = GRAVEL
# the red country: bare slickrock wherever the desert tilts, to crawl over, not dirt
MAT[(MAT == DESERT) & (slope > 10 + n2 * 4) & ~trail_mask] = REDROCK
MAT[(MAT == DESERT) & (fbm(X, Z, 40.0, 2, 54) > 0.38) & ~trail_mask] = REDROCK
# (build 170) the Slickrock Desert is bare rock, with sand lying in the washes and on the canyon's floor
_sd = (rockd > 0.5) & ~trail_mask
MAT[_sd] = REDROCK
MAT[_sd & (wsh > 0.4) & (slope < 14)] = SAND
MAT[_sd & (fbm(X, Z, 26.0, 2, 71) > 0.35) & (slope < 8)] = DESERT
MAT[rw_floor & (DRW < RWFW - 1.0)] = SAND
MAT[rw_wall | stair_mask] = REDROCK
# (build 177) Mesa Steps and the Hoodoo Plateau: bare red rock benches, sand lying in patches on them
_mz = MESA_ZONE & ~trail_mask & ~stair_mask
MAT[_mz] = REDROCK
MAT[_mz & (fbm(X, Z, 24.0, 2, 180) > 0.3) & (slope < 10)] = DESERT
# mud where water lies: the soft stretches of the tracks through the woods, the damp hollows
wetn = fbm(X, Z, 38.0, 3, 9)
mud_trail = trail_mask & (MAT == DIRT) & (red < 0.3) & (wetn > 0.12) & ((east > 0.3) | (pinef > 0.3) | (mid > 0.5))
MAT[mud_trail] = MUD
damp_lo = ss(3.0, 0.6, np.abs(H - np.maximum(WATER, -1000))) * (WATER > -999)
MAT[(damp_lo > 0.5) & np.isin(MAT, [GRASS, FOREST, MEADOW]) & (wetn > 0.05)] = MUD
# the logging track is mud from end to end, and so is the mud loop
for _nm in ("logging", "mud_loop", "bog_skinny", "wood_skinny"):
    _lp, _ = trail_pts[_nm]
    _lm, _ld, _ = line_field(_lp, 9.0)
    MAT[_lm & (_ld < (4.8 if _nm in ("logging", "mud_loop") else 3.0)) & (MAT != SNOW)] = MUD
# (build 169) the bog itself: a wide wallow of mud round the bog track with soft dishes of standing water
_bgd = dist2(565.0, -28.0) + fbm(X, Z, 20.0, 2, 55) * 14.0
MAT[(_bgd < 62.0) & (MAT != SNOW) & (WATER < -999)] = MUD
LOG_P = trail_pts["logging"][0]
_lm, LD, _ = line_field(LOG_P, 9.0)
# puddles: shallow dishes along the mud tracks; the terrain shader shows them as standing water
pud = np.zeros((N, N))
prng = np.random.default_rng(11)
_bgp = prng.uniform(-55.0, 55.0, (26, 2)) + np.array([565.0, -28.0])
for c in _bgp:
    r0 = prng.uniform(3.0, 7.5)
    pud = np.maximum(pud, ss(r0, r0 * 0.3, dist2(*c) + fbm(X, Z, 3.0, 2, 33) * 1.6) * (_bgd < 60.0))
for _nm in ("logging", "mud_loop", "bog_skinny", "wood_skinny"):
    _lp, _ = trail_pts[_nm]
    for k in range(20, len(_lp) - 20, 9):
        if prng.random() < 0.42:
            r0 = prng.uniform(2.0, 4.6)
            c = _lp[k] + prng.normal(0.0, 1.0, 2)
            pud = np.maximum(pud, ss(r0, r0 * 0.35, dist2(*c) + fbm(X, Z, 3.0, 2, 33) * 1.2))
H -= pud * 0.32
MAT[pud > 0.15] = MUD
# snow drifts deep in the bowl: the ruts the trucks leave there fill a pale blue (the terrain shader)
# (no extra data: the snow surface already sinks the wheels)

# what the car's tyres feel (car.gd surfaces): 0 hard, 2 grass, 3 loose sand, 4 gravel/dirt, 5 mud,
# 6 deep mud (the wheels sink: the ruts), 7 snow (the wheels sink a little)
# (build 169) 8 deep snow: off the trails the wheels sink well in and it drags; 7 is packed snow
SURF_OF = {GRASS: 2, FOREST: 2, MEADOW: 2, DIRT: 4, SAND: 3, DESERT: 4, REDROCK: 0, ROCK: 0, SNOW: 8, MUD: 5, GRAVEL: 4, DUNE: 3}
SURF = np.zeros((N, N), dtype=np.uint8)


def surf_fill(keep):
    for k, v in SURF_OF.items():
        SURF[(MAT == k) & keep] = v
    SURF[(MAT == SNOW) & keep & (trail_dist < 6.5)] = 7


surf_fill(np.ones((N, N), dtype=bool))

# ------------------------------------------------------------------- (build 176) snow drift banks
# (build 176, Jesse: "Snow Road / Snow Bowl: Add drifted snowbanks along trail edges to narrow the path.
# Separate deep-snow drag zones from packed icy trails, and spawn crisp dark tire-track decal strips
# behind the wheels") Wind-built banks 0.6 to 1.2 m high line the snow trails round the bowl and the
# ridge and squeeze the driven lane to about 3.5 to 4.5 m. Each bank has a toe (where it leaves the
# lane), an inner wall about a metre wide up to a rounded crest, and an outer fall-off, short and sharp
# on the side the wind blows from (the north-west), long on the lee. Gaps and low spots let a truck cut
# out of the lane; pinch points squeeze it to about 3.5 m. The terrain carries the banks from the rut
# mesh's edge outward (2 m samples); the rut mesh down the lane carries the inner wall itself at 0.5 m,
# so the wall reads crisp. A few short stretches have no rut mesh: the bare packed lane there is
# polished to ice in streaks (surface 10).
print("snow banks")
SNOW_SPAWNS = np.array([[-366.0, -735.0], [183.0, -781.0], [-276.0, -612.0]])
SNOW_WIND = np.array([0.7071, 0.7071])   # blowing toward +x, +z: from the north-west
_ice_zone = mI & (DI < IHW + 14.0)
_snow_wet = _ice_zone | (WATER > -999)
# trail: (x range it is banked in, rut mesh half width, trench, rut depth, ice stretches at these fractions)
SB_TRAILS = {
    "snow_narrow": ((-1e9, 1e9), 3.6, 0.45, 0.7, (0.3, 0.74)),
    "bowl_loop": ((-1e9, 1e9), 3.6, 0.45, 0.7, (0.56,)),
    "ridge": ((-40.0, 1e9), 3.8, 0.25, 0.55, (0.52,)),
    "north_road": ((-1e9, -110.0), 3.8, 0.25, 0.55, (0.45,)),
}


def _sbn(s, f, sd):
    return np.clip(NOISES[sd % 12](s / f, np.full_like(s, 0.37 * sd + 1.3)), -1.0, 1.0)


def snow_bank(B, k, u, x, z):
    """Bank height beside trail B at along-index k (1 m steps), signed offset u across it (+ is the
    side its rut mesh's columns run toward), world point x, z."""
    sd = (u < 0).astype(int)
    au = np.abs(u)
    A = B["A"][sd, k] * B["ok"][k] * (1.0 + 0.1 * fbm(x, z, 3.0, 2, 176))
    t0 = B["t0"][sd, k]
    wi = B["wi"][sd, k]
    wo = B["wo"][sd, k]
    r = np.clip((au - t0) / wi, 0.0, 1.0)
    f = np.clip((t0 + wi + wo - au) / wo, 0.0, 1.0)
    return A * r * r * (3.0 - 2.0 * r) * f * f * (3.0 - 2.0 * f)


SNOWB = {}
_sbrng = np.random.default_rng(176)
for _nm, (_xr, _rw, _tr, _rd, _ices) in SB_TRAILS.items():
    _P, _s = resample(trail_pts[_nm][0], 1.0)
    _sbL = len(_P)
    _t = np.gradient(_P, axis=0)
    _t /= np.linalg.norm(_t, axis=1)[:, None]
    _nr = np.stack([-_t[:, 1], _t[:, 0]], 1)
    _sbok = np.zeros(_sbL)
    for _sbk in range(_sbL):
        _sbx, _sbz = _P[_sbk]
        _sbi, _sbj = int(round((_sbx - X0) / RES)), int(round((_sbz - X0) / RES))
        if MAT[_sbj, _sbi] == SNOW and _sbz < -590.0 and _xr[0] <= _sbx <= _xr[1] and not _snow_wet[max(0, _sbj - 5):_sbj + 6, max(0, _sbi - 5):_sbi + 6].any():
            _sbok[_sbk] = 1.0
    _sp = np.min(np.hypot(_P[:, None, 0] - SNOW_SPAWNS[None, :, 0], _P[:, None, 1] - SNOW_SPAWNS[None, :, 1]), 1)
    _sbsnow = _sbok.copy()
    _sbok = smooth1d(_sbok, 9) * ss(10.0, 20.0, _sp)
    _sbA = np.zeros((2, _sbL)); _sbt0 = np.zeros((2, _sbL)); _sbwi = np.zeros((2, _sbL)); _sbwo = np.zeros((2, _sbL))
    for _sbsd, _sbsg in ((0, 1.0), (1, -1.0)):
        _sba = np.clip(0.9 + 0.5 * _sbn(_s, 29.0, 3 + _sbsd + len(_nm)), 0.6, 1.2) * (1.0 + 0.08 * _sbn(_s, 5.0, 7 + _sbsd))
        _sbgap = _sbn(_s, 47.0, 9 + _sbsd + len(_nm))
        _sba *= (1.0 - 0.45 * ss(0.18, 0.28, _sbgap)) * (1.0 - 0.75 * ss(0.4, 0.5, _sbgap))   # low spots, then gaps
        _sbA[_sbsd] = _sba
        _sbt0[_sbsd] = 2.15 + 0.2 * _sbn(_s, 23.0, 11 + _sbsd)
        _sbwi[_sbsd] = 1.1 + 0.25 * _sbn(_s, 17.0, 13 + _sbsd)
        _sbfw = (_sbsg * _nr) @ (-SNOW_WIND)          # 1: this side's outer face looks into the wind
        _sbwo[_sbsd] = 3.2 - 1.6 * _sbfw
    # pinch points: both banks close in to a lane about 3.5 m wide, full height
    _sbpinch = []
    _sbk = int(_sbrng.integers(40, 70))
    while _sbk < _sbL - 30:
        if _sbok[_sbk] > 0.95:
            _sbpinch.append(_sbk)
            _sbpw = np.exp(-((np.arange(_sbL) - _sbk) / 5.0) ** 2)
            _sbt0 -= 0.42 * _sbpw[None, :]
            _sbA = np.maximum(_sbA, 0.95 * _sbpw[None, :] * (_sbA > 0.0))
        _sbk += int(_sbrng.integers(110, 160))
    # icy stretches: the banks low, no rut mesh, the packed lane polished to ice in streaks
    _sbice = np.zeros(_sbL, dtype=bool)
    _sbo = np.concatenate([resample(TRAILS[o], 2.0)[0] for o in SB_TRAILS if o != _nm])   # ice away from the junctions
    _sbjn = np.min(np.hypot(_P[:, None, 0] - _sbo[None, :, 0], _P[:, None, 1] - _sbo[None, :, 1]), 1)
    # ...and only where the lane runs nearly level with no drop beside it (a slick downhill with a fall
    # off one side sent the test truck over the edge)
    _sby = smooth1d(bilinear(H, _P[:, 0], _P[:, 1]), 5)
    _sbgr = np.abs(np.gradient(_sby))
    _sbdrop = np.maximum(_sby - bilinear(H, _P[:, 0] + _nr[:, 0] * 7.0, _P[:, 1] + _nr[:, 1] * 7.0),
                         _sby - bilinear(H, _P[:, 0] - _nr[:, 0] * 7.0, _P[:, 1] - _nr[:, 1] * 7.0))
    for _sbfr in _ices:
        # the fully banked spot nearest the asked-for place, well clear of the pinch points and other ice
        _sbcand = [c for c in range(16, _sbL - 16) if _sbok[c - 16:c + 16].min() > 0.9 and not _sbice[max(0, c - 40):c + 40].any()
                   and min([abs(c - p) for p in _sbpinch] + [999]) > 28 and _sbjn[c] > 30.0
                   and _sbgr[c - 16:c + 16].max() < 0.07 and _sbdrop[c - 16:c + 16].max() < 1.2]
        if _sbcand:
            _sbc = min(_sbcand, key=lambda c: abs(c - _sbfr * _sbL))
            _sbice[_sbc - 12:_sbc + 12] = True
            print("  %-12s ice at %d (%.0f, %.0f)" % (_nm, _sbc, _P[_sbc, 0], _P[_sbc, 1]))
    _sbA *= 1.0 - 0.65 * smooth1d(_sbice.astype(float), 6)[None, :]
    # the rut mesh: everywhere on the narrow snow trails, on the banked stretches of the road and ridge
    _sbmesh = ~_sbice & ((_sbok > 0.3) | (_nm in ("snow_narrow", "bowl_loop")))
    SNOWB[_nm] = dict(P=_P, s=_s, nr=_nr, ok=_sbok, A=_sbA, t0=_sbt0, wi=_sbwi, wo=_sbwo, ice=_sbice, mesh=_sbmesh, pinch=_sbpinch,
                      rw=_rw, trench=_tr, rdep=_rd, runs=[])
    print("  %-12s %4.0f m, banked %4.0f m (snowy and dry %4.0f m), %d pinch points, %d m of ice" % (_nm, _s[-1], _sbok.sum(), _sbsnow.sum(), len(_sbpinch), _sbice.sum()))
# each trail's banks on the terrain, cleared where another of these trails passes
SNOW_BANK = np.zeros((N, N))
_sbf = {nm: line_field(B["P"], 13.0) for nm, B in SNOWB.items()}
for _nm, B in SNOWB.items():
    _sbm, _sbD, _sbK = _sbf[_nm]
    _sbDother = np.full((N, N), 1e9)
    for _o in SNOWB:
        if _o != _nm:
            _sbDother = np.minimum(_sbDother, _sbf[_o][1])
    B["clear"] = ss(2.6, 5.5, _sbDother)
    _sbK = np.clip(_sbK, 0, len(B["P"]) - 1)
    _sbu = np.where((X - B["P"][_sbK, 0]) * B["nr"][_sbK, 0] + (Z - B["P"][_sbK, 1]) * B["nr"][_sbK, 1] >= 0.0, _sbD, -_sbD)
    _sbcover = np.where(B["mesh"][_sbK], ss(B["rw"] - 1.2, B["rw"], _sbD), 1.0)
    _sbbt = np.where(_sbm, snow_bank(B, _sbK, _sbu, X, Z), 0.0) * B["clear"] * _sbcover
    B["field"] = (_sbm, _sbD, _sbK, _sbu)
    SNOW_BANK = np.maximum(SNOW_BANK, _sbbt)
H += SNOW_BANK
# the drifts and the lane are snow, also where they cross the ridge's granite outcrops and stony patches
for B in SNOWB.values():
    _sbm, _sbD, _sbK, _sbu = B["field"]
    MAT[_sbm & snowy & ~_snow_wet & (_sbD < B["t0"][(_sbu < 0).astype(int), _sbK] + 0.75)] = SNOW
MAT[(SNOW_BANK > 0.1) & snowy & ~_snow_wet] = SNOW
print("  banks: %.0f m2 raised, highest %.2f m" % ((SNOW_BANK > 0.3).sum() * RES * RES, SNOW_BANK.max()))
# ------------------------------------------------------- crawl obstacles at the junctions (build 178)
# (build 178, Jesse: "Break up the wide flat intersections into distinct crawling obstacles: a rock
# garden, a deep rutted mud pit, a wooden log bridge, and a steep articulated berm climb") four of the
# wide junctions each become one thing to slow down for, pick a line through and crawl, each with an
# easier way round so a stock truck is never trapped:
#   - Berm Climb, on the north road just short of the Mudwood turning: a steep earth bank (about 31
#     degrees, 3.4 to 4.4 m high) whose faces are staggered side to side, so a truck going over it
#     climbs on opposite corners and lifts a wheel; it ends 12 m either side of the road and tapers
#     out, so the way round is flat
#   - Log Bridge, on the camp creek track west of the camp: a gully 2.6 m deep and 9 m across with
#     sheer-ish earth walls, bridged by a deck of logs laid across two log stringers (2.8 m wide);
#     12 m upstream its walls are cut back to a 16 degree ramp, a muddy ford down and out
#   - Rock Garden, where the west trail, the bench track and the Redwall track meet: a 30 m field of
#     half-buried boulders on lumpy ground, an easier line of small rocks north to south, a harder
#     one across it, the rest a wheel-placing crawl; a track runs round its edge
#   - Mud Pit, where the mud loop and the skinny wood track meet: a sunken bowl 20 x 30 m and a metre
#     deep, deep mud (surface 6) with criss-crossing ruts holding water; it bogs a truck without low
#     range and diff lock; a firmer track runs round its rim
# Each sits on a pad: the ground round it eased toward a gentle plane, so the obstacle's shape is its
# own and the ways round are drivable. The obstacles' props go in after the scatters (OB178_ROWS);
# nothing else grows or stands inside OB178_KEEP.
print("junction obstacles (build 178)")
OB178 = {}
OB178_KEEP = np.zeros((N, N), dtype=bool)   # no scattered rock, tree, brush or pole, no place spawn
OB178_LANE = np.zeros((N, N), dtype=bool)   # the ways round: kept open, firm dirt
OB178_ROWS = []                             # the obstacles' own props: [name, x, y, z, yaw, scale]
OB178_DEEP = np.zeros((N, N), dtype=bool)   # deep mud (6), set again after the late surface refill
OB178_CUT = []                              # (x, z, r): the bog's other rut runs stop short of the pit
OB178_LOGS = []                             # the log bridge, built by the park: [x, middle y, z, yaw, radius, length]
_obr = np.random.default_rng(178)
_PM178 = json.load(open(os.path.join(ROOT, "assets/props/offroad/meta.json")))


def _ob_trail(name, x, z):
    """The nearest point of a trail to (x, z), its index and its direction there."""
    P = trail_pts[name][0]
    k = int(np.argmin(np.hypot(P[:, 0] - x, P[:, 1] - z)))
    t = P[min(k + 2, len(P) - 1)] - P[max(k - 2, 0)]
    return P, k, t / np.linalg.norm(t)


def _ob_frame(cx, cz, d):
    """Local coordinates round (cx, cz): V along d, U across it (to d's left, (-dz, dx))."""
    V = (X - cx) * d[0] + (Z - cz) * d[1]
    U = -(X - cx) * d[1] + (Z - cz) * d[0]
    return U, V


def _ob_pad(cx, cz, r_fit, r_full, r_out, max_deg=5.0):
    """Ease the ground round (cx, cz) toward a gentle plane fitted to it (the plane's tilt held under
    max_deg); returns the plane over the whole grid."""
    global H
    dd = dist2(cx, cz)
    m = dd < r_fit
    A = np.stack([X[m] - cx, Z[m] - cz, np.ones(int(m.sum()))], 1)
    c = np.linalg.lstsq(A, H[m], rcond=None)[0]
    g = math.hypot(c[0], c[1])
    gmax = math.tan(math.radians(max_deg))
    if g > gmax:
        c[0] *= gmax / g
        c[1] *= gmax / g
    PL = c[0] * (X - cx) + c[1] * (Z - cz) + c[2]
    w = ss(r_out, r_full, dd)
    H = H * (1.0 - w) + PL * w
    return PL


def _ob_rock(name, x, z, scale, proud, yaw=None):
    """A boulder standing `proud` metres out of the ground at (x, z) (scale a multiple of 0.2, the
    step the park snaps a rock's hull to)."""
    h = _PM178.get(name, {"h": 1.2})["h"] * scale
    proud = min(proud, h * 0.85)
    gy = float(bilinear(H, x, z))
    OB178_ROWS.append([name, float(x), gy - (h - proud), float(z), float(_obr.uniform(0, 6.283) if yaw is None else yaw), float(scale)])


# -- Berm Climb: on the north road 20 m short of the Mudwood turning (170, 0), across the road
_P, _k, _d = _ob_trail("north_road", 170.0, 0.0)
_kb = _k - 10
_bx, _bz = _P[_kb]
_d = _P[_kb + 2] - _P[_kb - 2]
_d /= np.linalg.norm(_d)
_PL = _ob_pad(_bx, _bz, 24.0, 27.0, 38.0)
_U, _V = _ob_frame(_bx, _bz, _d)
_bt = math.tan(math.radians(31.0))
_hc = 3.9 + 0.5 * np.sin(_U / 3.2 + 0.7)                          # the crest rises and falls along it
_sh = 0.6 * np.sin(_U * 2.0 * math.pi / 7.0 + np.where(_V < 0.0, 0.0, math.pi))   # faces staggered
_av = np.maximum(np.abs(_V) - _sh * np.sign(_V), 0.0)
_cw = 1.1                                                         # the flat of the crest, each side
_berm = _hc * np.clip(1.0 - (_av - _cw) * _bt / _hc, 0.0, 1.0)
_berm *= ss(19.0, 12.0, np.abs(_U))                               # full height 12 m each side of the road
_bm = (np.abs(_U) < 20.0) & (np.abs(_V) < 10.0)
H = np.where(_bm, H + _berm, H)
_bz_m = _bm & (_berm > 0.05)
MAT[_bz_m] = DIRT
OB178_KEEP |= dist2(_bx, _bz) < 30.0
OB178_LANE |= (np.abs(np.abs(_U) - 22.5) < 2.6) & (np.abs(_V) < 12.0)
# a few rocks along its foot where the faces run out, so the ends read as a bank, not a ramp
for _s in (-1.0, 1.0):
    for _u in (12.5, 14.0):   # inside the taper: the way round (|U| 18 and out) stays clear
        _v = _obr.uniform(-5.0, 5.0)
        _x = _bx + (-_d[1]) * _u * _s + _d[0] * _v
        _z = _bz + _d[0] * _u * _s + _d[1] * _v
        _ob_rock("Rock_Boulder_A", _x, _z, 1.0, 0.55)
# flat stones bedded in the faces: knobs a wheel rides over, each side differently
for _ in range(16):
    _u = _obr.uniform(-10.5, 10.5)
    _v = _obr.choice([-1.0, 1.0]) * _obr.uniform(_cw + 1.0, _cw + 5.5)
    _x = _bx + (-_d[1]) * _u + _d[0] * _v
    _z = _bz + _d[0] * _u + _d[1] * _v
    _ob_rock(["Rock_Medium_A", "Rock_Flat_A", "Rock_Medium_A"][int(_obr.integers(3))], _x, _z, float(_obr.choice([1.2, 1.4, 1.6])), _obr.uniform(0.2, 0.35))
OB178["berm"] = {"c": (float(_bx), float(_bz)), "d": (float(_d[0]), float(_d[1]))}

# -- Log Bridge: on the camp creek track 46 m west of the camp
_P, _k, _d = _ob_trail("camp_creek", 84.0, 210.0)
_gx_, _gz_ = _P[_k]
_PL = _ob_pad(_gx_, _gz_, 22.0, 26.0, 36.0)
_U, _V = _ob_frame(_gx_, _gz_, _d)
_gd = 2.8                                                         # the gully's depth
_wb = 1.9                                                         # half its floor
_wt = 5.0                                                         # half its width at the top (42 degree walls)
_ford_u = 12.0                                                    # the ford: walls cut back to 16 degrees
_wt_u = _wt + (_wb + _gd / math.tan(math.radians(16.0)) - _wt) * ss(7.0, 3.0, np.abs(_U - _ford_u))
_vr = _V - 1.4 * np.sin(_U / 9.0) * ss(3.0, 9.0, np.abs(_U))      # it wanders, straight under the bridge
_gdep = _gd * np.clip((_wt_u - np.abs(_vr)) / (_wt_u - _wb), 0.0, 1.0) * ss(31.0, 23.0, np.abs(_U))
_gdep += (0.18 * fbm(X, Z, 4.0, 2, 178) - 0.1) * (_gdep > 2.0)   # a rough floor
_gm = (np.abs(_U) < 32.0) & (np.abs(_V) < 14.0)
H = np.where(_gm, H - _gdep, H)
# the bank comes up to the deck's first log, a short ramp on each side
_ramp = (np.abs(_U) < 2.2) & (np.abs(_V) > _wt) & (np.abs(_V) < _wt + 3.5)
H = np.where(_ramp, np.maximum(H, _PL + 0.2 * np.clip(1.0 - (np.abs(_V) - _wt - 0.4) / 3.1, 0.0, 1.0)), H)
MAT[_gm & (_gdep > 0.3)] = ROCK                                  # walls of bare rock and earth
MAT[_gm & (_gdep > 0.3) & (fbm(X, Z, 5.0, 2, 185) > 0.1)] = DIRT
MAT[_gm & (_gdep > _gd - 0.25)] = MUD
MAT[_gm & (np.abs(_U - _ford_u) < 5.0) & (_gdep > 0.3)] = DIRT   # the ford's ramps: firm, the bottom mud
MAT[_gm & (np.abs(_U - _ford_u) < 5.0) & (_gdep > _gd - 0.25)] = MUD
OB178_KEEP |= _gm & ((_gdep > 0.05) | (np.abs(_U) < 4.0) & (np.abs(_V) < 12.0))
OB178_LANE |= (np.abs(_U - _ford_u) < 3.0) & (np.abs(_V) < 13.0)
# the deck: logs laid across, touching, from bank to bank (2.9 m long, about 0.28 m thick), on two
# stringers along it; the park builds them (meta bridge_logs: x, middle y, z, yaw, radius, length)
_nrm = np.array([-_d[1], _d[0]])
_yaw_x = math.atan2(_nrm[0], _nrm[1])     # a log's length along the gully (across the track)
_yaw_l = math.atan2(_d[0], _d[1])         # along the track
for _v in np.arange(-(_wt + 0.9), _wt + 0.9 + 0.01, 0.56):
    _r = float(_obr.uniform(0.26, 0.3))
    _x = _gx_ + _d[0] * _v + _nrm[0] * _obr.uniform(-0.08, 0.08)
    _z = _gz_ + _d[1] * _v + _nrm[1] * _obr.uniform(-0.08, 0.08)
    _y = float(bilinear(_PL, _x, _z)) + 0.02 - (0.3 - _r)          # tops level, about 0.3 m over the bank
    OB178_LOGS.append([float(_x), _y, float(_z), _yaw_x + float(_obr.uniform(-0.05, 0.05)), _r, float(_obr.uniform(2.8, 3.0))])
_bl = 2.0 * (_wt + 1.6)
for _u in (-0.9, 0.9):
    _x, _z = _gx_ + _nrm[0] * _u, _gz_ + _nrm[1] * _u
    OB178_LOGS.append([float(_x), float(bilinear(_PL, _x, _z)) - 0.3 - 0.38, float(_z), _yaw_l, 0.38, _bl])
# old moss logs fallen into the gully, away from the bridge and the ford
for _u in (-19.0, -9.0, 21.0):
    _x, _z = _gx_ + _nrm[0] * _u, _gz_ + _nrm[1] * _u
    OB178_ROWS.append(["WoodLog_Moss", float(_x), float(bilinear(H, _x, _z)) - 0.15, float(_z), _yaw_x + float(_obr.uniform(-0.5, 0.5)), 0.8])
# boulders on the gully floor and its rims (not in the ford, not under the bridge)
for _ in range(14):
    _u = _obr.uniform(-24.0, 24.0)
    if abs(_u) < 4.0 or abs(_u - _ford_u) < 6.5:
        continue
    _v = _obr.choice([-1.0, 1.0]) * _obr.uniform(0.0, 5.5)
    _x = _gx_ + _d[0] * _v + _nrm[0] * _u
    _z = _gz_ + _d[1] * _v + _nrm[1] * _u
    _ob_rock(["Rock_3", "Rock_2", "Rock_Moss_1"][int(_obr.integers(3))], _x, _z, 1.0, _obr.uniform(0.4, 0.8))
OB178["bridge"] = {"c": (float(_gx_), float(_gz_)), "d": (float(_d[0]), float(_d[1])), "ford": float(_ford_u)}

# -- Rock Garden: where the west trail, the bench track and the Redwall track meet
_rgx, _rgz = -342.0, 578.0
_PL = _ob_pad(_rgx, _rgz, 22.0, 25.0, 35.0)
_rd = dist2(_rgx, _rgz)
_rgr = 15.5 + fbm(X, Z, 9.0, 2, 179) * 2.0                       # its ragged edge
_lump = (0.28 * fbm(X, Z, 4.5, 2, 180) + 0.18 * fbm(X, Z, 11.0, 2, 181)) * ss(_rgr + 3.0, _rgr, _rd)
H = H + _lump
MAT[_rd < _rgr + 1.5] = DIRT
MAT[(_rd < _rgr + 1.5) & (fbm(X, Z, 7.0, 2, 182) > 0.15)] = GRAVEL
OB178_KEEP |= _rd < 24.0
OB178_LANE |= np.abs(_rd - 20.5) < 2.5
# two lines through it: an easier one north to south (rocks under one wheel then the other) and a harder one
# across it, south-west to north-east; the rest is a wheel-placing crawl over and between boulders
_l1 = np.array([0.0, 1.0])
_l2 = np.array([0.80, -0.60])
_taken = []
# the two lines: a rock every 3 m or so under one wheel or the other, so each wheel climbs in turn and
# the truck rocks across (easy: 0.35 to 0.5 m; medium: 0.55 to 0.8 m)
for _l, _q, _step in ((_l1, "easy", 3.1), (_l2, "medium", 2.9)):
    _ln = np.array([-_l[1], _l[0]])
    _sd = 1.0
    for _t in np.arange(-13.5, 13.6, _step):
        _o = _sd * 0.95 + _obr.uniform(-0.2, 0.2)
        _x, _z = _rgx + _l[0] * _t + _ln[0] * _o, _rgz + _l[1] * _t + _ln[1] * _o
        _sd = -_sd
        if math.hypot(_x - _rgx, _z - _rgz) > float(bilinear(_rgr, _x, _z)) - 0.8:
            continue
        if any((_x - a) ** 2 + (_z - b) ** 2 < 2.6 ** 2 for a, b, _qq in _taken):
            continue
        _taken.append((_x, _z, _q))
# the rest: big boulders close together, a wheel-placing crawl over and between them (the lines' lanes
# kept to their own rocks)
_cands = _obr.uniform(-16.0, 16.0, (3000, 2))
for _cx, _cz in _cands:
    _x, _z = _rgx + _cx, _rgz + _cz
    if math.hypot(_cx, _cz) > float(bilinear(_rgr, _x, _z)) - 0.8:
        continue
    if abs(_cx * _l1[1] - _cz * _l1[0]) < 2.5 or abs(_cx * _l2[1] - _cz * _l2[0]) < 2.5:
        continue
    if any((_x - a) ** 2 + (_z - b) ** 2 < 3.4 ** 2 for a, b, _qq in _taken):
        continue
    _taken.append((_x, _z, "hard"))
for _x, _z, _q in _taken:
    if _q == "easy":
        _ob_rock(["Rock_2", "Rock_3"][int(_obr.integers(2))], _x, _z, float(_obr.choice([1.0, 1.2])), _obr.uniform(0.35, 0.5))
    elif _q == "medium":
        _ob_rock(["Rock_3", "Rock_6", "Rock_Boulder_A"][int(_obr.integers(3))], _x, _z, 1.2, _obr.uniform(0.55, 0.8))
    else:
        _nm = ["Rock_Boulder_A", "Rock_6", "Rock_3", "Rock_Moss_1", "Rock_Boulder_A"][int(_obr.integers(5))]
        _sc = 1.0 if _nm == "Rock_Moss_1" else float(_obr.choice([1.2, 1.4, 1.6, 1.8]))
        _ob_rock(_nm, _x, _z, _sc, _obr.uniform(0.7, 1.1))
OB178["garden"] = {"c": (_rgx, _rgz), "rocks": len(_taken), "lines": sum(1 for t in _taken if t[2] != "hard")}

# -- Mud Pit: where the mud loop and the skinny wood track meet
_P, _k, _d = _ob_trail("mud_loop", 640.0, -60.0)
_mx, _mz = _P[_k]
_PL = _ob_pad(_mx, _mz, 22.0, 26.0, 37.0)
_U, _V = _ob_frame(_mx, _mz, _d)
_rho = np.sqrt((_U / 10.0) ** 2 + (_V / 15.0) ** 2) + fbm(X, Z, 8.0, 2, 183) * 0.08
_pdep = 1.2 * ss(1.0, 0.62, _rho) + (0.12 * fbm(X, Z, 3.5, 2, 184)) * ss(0.9, 0.6, _rho)
_spoil = 0.4 * np.clip(1.0 - ((_rho - 1.1) / 0.14) ** 2, 0.0, 1.0) * (0.7 + 0.3 * fbm(X, Z, 5.0, 2, 186))   # churned lip
H = H - _pdep * (_rho < 1.2) + _spoil * (_rho < 1.3)
# wallows: soft dishes in the bottom where the water lies
for _ in range(5):
    _c = np.array([_mx, _mz]) + _d * _obr.uniform(-9.0, 9.0) + np.array([-_d[1], _d[0]]) * _obr.uniform(-5.0, 5.0)
    _r0 = _obr.uniform(2.2, 3.6)
    H -= 0.28 * ss(_r0, _r0 * 0.3, dist2(*_c) + fbm(X, Z, 3.0, 2, 33) * 1.0) * (_rho < 0.8)
# standing water across the deepest of it, ankle to knee deep (a still body, like the lakes)
_plv = float(np.percentile(H[_rho < 0.5], 35)) + 0.2
_pw = (_rho < 0.8) & (H < _plv)
bodies.append({"kind": "lake", "level": _plv, "c": [float(_mx), float(_mz)], "r": 9.0})
WATER[_pw] = np.maximum(WATER[_pw], _plv)
WID[_pw] = len(bodies)
MAT[_rho < 1.15] = MUD
OB178_DEEP |= _rho < 0.92
OB178_KEEP |= _rho < 1.8
OB178_LANE |= np.abs(_rho - 1.42) < 0.17
OB178_CUT.append((float(_mx), float(_mz), 27.0))
OB178["pit"] = {"c": (float(_mx), float(_mz)), "d": (float(_d[0]), float(_d[1])), "water": int(_pw.sum())}

# the ways round: open, firm, a little worn
MAT[OB178_LANE & ~OB178_DEEP & (MAT != SNOW)] = DIRT
OB178_KEEP |= OB178_LANE
for _k_, _v_ in OB178.items():
    print("  %-7s at %7.1f %7.1f %s" % (_k_, _v_["c"][0], _v_["c"][1], {a: b for a, b in _v_.items() if a in ("rocks", "water")}))
print("  %d obstacle props" % len(OB178_ROWS))
surf_fill(OB178_KEEP)
SURF[OB178_DEEP] = 6

# ------------------------------------------------------------- narrowed trails (build 179)
# (build 179, off-road overhaul slice 6; Jesse 20:50Z: "Narrow the playable trails and carve real
# elevation contrast: raised shoulders, sunken channels, and off-camber side slopes so suspension
# actually tilts and flexes... Add physical obstacles directly in the lines: exposed roots, fallen
# logs, half-buried boulders, and tight pinch points") The ordinary trails the earlier slices left as
# 6.8 m levelled roads become narrow tracks: a clear lane 3.5 to 5 m across (lw, the lane's half width,
# breathing along the trail by noise) between raised shoulders (an inner wall about a metre wide up to
# a crest 0.2 to 0.5 m over the lane, then a 3.2 m fall back to the land). Along each trail, from noise:
# sunken stretches (the lane down to 0.3 to 0.8 m under its shoulders) and off-camber stretches (the
# cross-section twisted about the centre line, 6 to 12 degrees across the lane and its shoulders for
# 15 to 40 m), never both at once, with ordinary track between. All of it is eased out (ok, along the
# trail) within 26 m of another trail or line, 32 m of a start, 50 m of a junction obstacle, near any
# water, river bed, canyon, slab, stair line, the alley or snow, and at the trail's ends. The lane keeps
# its ground (dirt, gravel, mud, sand, the rocky ledges); the shoulders go back to the land's own
# ground (MAT_PRE179), so the track reads narrow, and leave trail_mask so grass grows up to it. The
# obstacles in the lanes, the lane-edge brush and the clearing of scattered props off the lanes come
# after the places (props section, "(build 179)"). Sections: north_road east of x -110 and south of
# z -600 (the snowy part is slice 3's), falls_climb, lake_shore, granite, west, bench, camp_creek,
# mud_loop, plateau_road, hoodoo_loop, slickrock.
print("narrowed trails (build 179)")
T179 = {"north_road": 2.35, "falls_climb": 1.95, "lake_shore": 2.05, "granite": 1.9, "west": 2.25, "bench": 2.2,
        "camp_creek": 2.05, "mud_loop": 2.4, "plateau_road": 2.25, "hoodoo_loop": 2.0, "slickrock": 2.0}
_t9bad = ((WATER > -999) | creek_bed | ford_bed | slot_floor | slot_wall | rw_floor | rw_wall | stair_mask | mesa_mask
          | OB178_KEEP | alley_zone | (MAT == SNOW) | _ice_zone | (SNOW_BANK > 0.02))
_t9slab = slab_cover(1.0) > -1e8   # the rock ledges and stair slabs: none within about 7 m of the lane
_t9places = np.array([CAMP, (-366.0, -735.0), (183.0, -781.0), (-276.0, -612.0), (-360.0, -318.0), (-712.0, -505.0),
                      (float(FALLS_VIEW[0]), float(FALLS_VIEW[1])), (-262.0, 14.0), (352.0, -82.0), (522.0, -236.0), (492.0, 6.0),
                      (43.0, 353.0), (130.0, 466.0), (26.0, 513.0), (-352.0, 588.0), MS_PLACE, HP_PLACE, (300.0, 760.0),
                      (-552.0, 240.0), (-486.0, 708.0)], dtype=float)
_t9ob = np.array([v["c"] for v in OB178.values()], dtype=float)
# the junction obstacles' own starts, 30-odd m out on a track in (as "places" works them out below)
_t9op = []
for _o, _tn, _back in (("berm", "north_road", 16), ("bridge", "camp_creek", 12), ("pit", "mud_loop", 16)):
    _tp = trail_pts[_tn][0]
    _kq = int(np.argmin(np.hypot(_tp[:, 0] - OB178[_o]["c"][0], _tp[:, 1] - OB178[_o]["c"][1])))
    _t9op.append(_tp[max(0, _kq - _back)])
_tp = trail_pts["west"][0]
_kq = int(np.argmin(np.abs(np.hypot(_tp[:, 0] - OB178["garden"]["c"][0], _tp[:, 1] - OB178["garden"]["c"][1]) - 33.0) + (_tp[:, 1] > OB178["garden"]["c"][1]) * 1e3))
_t9op.append(_tp[_kq])
_t9places = np.vstack([_t9places, np.array(_t9op, dtype=float)])
T179_OK = np.zeros((N, N))      # how much of the narrowing a sample has (0 to 1), where one of these trails is nearest
T179_U = np.zeros((N, N))       # signed offset across that trail (+ toward its nr)
T179_LW = np.full((N, N), 9.0)  # its lane half width there
T179_TH = np.zeros((N, N))      # its camber there (radians)
T179_DATA = {}
_t9H0 = H.copy()
_t9off = np.zeros((N, N))
_t9shoulder = np.zeros((N, N), dtype=bool)
for _t9i, (_nm, _lw0) in enumerate(T179.items()):
    _P, _s = resample(trail_pts[_nm][0], 1.0)
    _L = len(_P)
    _t = np.gradient(_P, axis=0)
    _t /= np.linalg.norm(_t, axis=1)[:, None]
    _nr = np.stack([-_t[:, 1], _t[:, 0]], 1)
    # where along it the narrowing runs
    _keep = np.ones(_L)
    if _nm == "north_road":
        _keep = ((_P[:, 0] > -110.0) & (_P[:, 1] > -600.0)).astype(float)
    _oth = np.concatenate([trail_pts[o][0] for o in trail_pts if o != _nm] + [v[0] for v in MESA_LINES.values()])
    _dj = np.array([np.min(np.hypot(_oth[:, 0] - x, _oth[:, 1] - z)) for x, z in _P])
    _dp = np.min(np.hypot(_P[:, None, 0] - _t9places[None, :, 0], _P[:, None, 1] - _t9places[None, :, 1]), 1)
    _do = np.min(np.hypot(_P[:, None, 0] - _t9ob[None, :, 0], _P[:, None, 1] - _t9ob[None, :, 1]), 1)
    _bad = np.zeros(_L)
    for _k in range(_L):
        _ci, _cj = int(round((_P[_k, 0] - X0) / RES)), int(round((_P[_k, 1] - X0) / RES))
        _bad[_k] = float(_t9bad[max(0, _cj - 5):_cj + 6, max(0, _ci - 5):_ci + 6].any() or _t9slab[max(0, _cj - 3):_cj + 4, max(0, _ci - 3):_ci + 4].any())
    _ok = _keep * (1.0 - _bad) * ss(14.0, 26.0, _dj) * ss(18.0, 32.0, _dp) * ss(34.0, 50.0, _do)
    _ok *= ss(0.0, 14.0, _s) * ss(_s[-1], _s[-1] - 14.0, _s)
    _ok = np.array([_ok[max(0, k - 6):k + 7].min() for k in range(_L)])   # eased in and out over ~12 m
    _ok = np.clip(smooth1d(_ok, 9), 0.0, 1.0)
    # the lane's width and the shoulders' height breathe along it by noise; the sunken and off-camber
    # stretches come in turn from the trail's own dice, ordinary track (15 to 45 m) between: off-camber
    # 15 to 40 m at full tilt (6 to 12 degrees, either way), sunken 20 to 60 m, each eased in and out over
    # about 9 m (a 9 m box over a stretch stored 8 m longer)
    _c = np.full_like(_s, 1.7 + 0.61 * _t9i)
    _lw = np.clip(_lw0 + 0.25 * NOISES[3](_s / 37.0, _c), 1.75, 2.5)
    _srng = np.random.default_rng(1791 + _t9i)
    _camd = np.zeros(_L)
    _sunk = np.zeros(_L)
    _sk = int(_srng.integers(10, 35))
    _last = []
    while _sk < _L:
        _kind = "cam" if _srng.random() < 0.55 else "sunk"
        if _last[-2:] == [_kind, _kind]:
            _kind = "sunk" if _kind == "cam" else "cam"
        _last.append(_kind)
        if _kind == "cam":
            _sn = int(_srng.uniform(15.0, 40.0))
            _camd[_sk:_sk + _sn + 8] = float(_srng.choice([-1.0, 1.0])) * _srng.uniform(6.0, 12.0)
        else:
            _sn = int(_srng.uniform(20.0, 60.0))
            _sunk[_sk:_sk + _sn + 8] = 1.0
        _sk += _sn + 8 + int(_srng.uniform(15.0, 45.0))
    _th = np.radians(smooth1d(_camd, 9))
    _sunk = smooth1d(_sunk, 9)
    _A = 0.22 + 0.12 * (NOISES[10](_s / 23.0, _c + 0.2) * 0.5 + 0.5) + 0.14 * _sunk
    _dsk = np.minimum(_sunk * (0.32 + 0.12 * (NOISES[2](_s / 19.0, _c) * 0.5 + 0.5)), 0.8 - _A)
    # on the grid
    _m, _D, _K = line_field(_P, 12.0)
    _K = np.clip(_K, 0, _L - 1)
    _own = _m & (_D <= trail_dist + 0.35)
    _u = np.where((X - _P[_K, 0]) * _nr[_K, 0] + (Z - _P[_K, 1]) * _nr[_K, 1] >= 0.0, _D, -_D)
    _okf = along(_P, _ok, _K) * _own
    _lwf = along(_P, _lw, _K)
    _thf = along(_P, _th, _K)
    _r = ss(_lwf, _lwf + 1.0, _D)                       # the shoulder's inner wall
    _f = ss(_lwf + 5.0, _lwf + 1.8, _D)                 # its crest, then the fall back to the land
    _prof = -along(_P, _dsk, _K) * (1.0 - _r) + along(_P, _A, _K) * _r * _f
    _ue = _lwf + 1.0
    _tilt = np.tan(_thf) * np.clip(_u, -_ue, _ue) * ss(_ue + 6.5, _ue + 0.5, _D)
    _t9off = np.where(_own, _t9off + (_prof + _tilt) * _okf, _t9off)
    _sel = _own & (_okf > T179_OK)
    T179_OK = np.where(_sel, _okf, T179_OK)
    T179_U = np.where(_sel, _u, T179_U)
    T179_LW = np.where(_sel, _lwf, T179_LW)
    T179_TH = np.where(_sel, _thf, T179_TH)
    _t9shoulder |= _own & (_okf > 0.5) & (_D > _lwf + 0.7)
    T179_DATA[_nm] = dict(P=_P, s=_s, nr=_nr, ok=_ok, lw=_lw, th=_th, A=_A, dsk=_dsk)
    # stretch lengths, for the log
    def _runs(b):
        out, k = [], 0
        while k < len(b):
            if b[k]:
                e = k
                while e < len(b) and b[e]:
                    e += 1
                out.append(e - k)
                k = e
            else:
                k += 1
        return out
    _full = _ok > 0.9
    _sr = _runs(_full & (_dsk + _A > 0.55))
    _cr = _runs(_full & (np.abs(np.degrees(_th)) >= 5.9))
    print("  %-12s %5.0f m, narrowed %4.0f m, lane %.1f-%.1f m, sunken %d stretches (%d m: %s), off-camber %d (%d m: %s)"
          % (_nm, _s[-1], (_ok > 0.5).sum(), 2 * _lw.min(), 2 * _lw.max(), len(_sr), sum(_sr), _sr, len(_cr), sum(_cr), _cr))
H = H + _t9off
# the shoulders: back to the land's own ground, so the track reads narrow (trail_mask is left as it was:
# the scatters must draw exactly what they did, see "props")
_t9band = _t9shoulder & trail_mask & (pud < 0.15)
_t9old = MAT[_t9band].copy()
MAT[_t9band] = MAT_PRE179[_t9band]
surf_fill(_t9band)
print("  %.0f m2 of shoulder back to the land, lane moved %.2f to %.2f m" % (_t9band.sum() * RES * RES, _t9off.min(), _t9off.max()))
# (179 merge, whole-map drive) a muddy lane up a steep climb stopped a 4LO truck dead on the north road's
# climb (about 20 degrees at (61, -359)): on the narrowed lanes, mud on slopes over 11 degrees is firm dirt
_t9gz, _t9gx = np.gradient(H, RES)
_t9sl = np.degrees(np.arctan(np.sqrt(_t9gx ** 2 + _t9gz ** 2)))
_t9steep = (T179_OK > 0.3) & (np.abs(T179_U) < T179_LW + 0.5) & (MAT == MUD) & (_t9sl > 11.0)
MAT[_t9steep] = DIRT
surf_fill(_t9steep)
print("  %d steep muddy lane samples made firm" % int(_t9steep.sum()))

print("ruts")
RW = 5.5
RUT_U = np.arange(-RW, RW + 0.01, 0.5)
ruts_meta = []
ruts_data = []
lower = np.zeros((N, N))


def rut_run(Pc, sc, rw=RW, kind=0, trench=0.0, rdep=1.3, hump_h=0.04, berm_k=1.0, asym=0.0, bank=None, cut=True):   # (build 171) deeper by default
    """A run of deep ruts along Pc: a fine mesh (0.5 m across) laid over the ground. rw is its half
    width; kind 0 is mud (wet, water in the rut bottoms), 1 snow (dry, packed); trench sinks the
    whole track below its banks (the narrow snow trails: walls of deep snow either side).
    (build 178) cut: the run stops short of the junction obstacles (OB178_CUT), in pieces either side."""
    if cut and OB178_CUT:
        ok = np.ones(len(Pc), dtype=bool)
        for cx_, cz_, r_ in OB178_CUT:
            ok &= np.hypot(Pc[:, 0] - cx_, Pc[:, 1] - cz_) > r_
        if not ok.all():
            k_ = 0
            while k_ < len(Pc):
                if ok[k_]:
                    e_ = k_
                    while e_ < len(Pc) and ok[e_]:
                        e_ += 1
                    if e_ - k_ >= 30:
                        rd_ = rdep[k_:e_] if np.ndim(rdep) else rdep
                        rut_run(Pc[k_:e_], sc[k_:e_], rw, kind, trench, rd_, hump_h, berm_k, asym, cut=False)
                    k_ = e_
                else:
                    k_ += 1
            return
    U = np.arange(-rw, rw + 0.01, 0.5)
    au = np.abs(U)[None, :]
    t = np.gradient(Pc, axis=0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    nr = np.stack([-t[:, 1], t[:, 0]], 1)
    Xr = Pc[:, None, 0] + nr[:, None, 0] * U[None, :]
    Zr = Pc[:, None, 1] + nr[:, None, 1] * U[None, :]
    base = bilinear(H, Xr, Zr)
    L = len(Pc)
    taper = np.minimum(1.0, np.minimum(np.arange(L), np.arange(L)[::-1]) / 12.0)
    dep = (0.21 + 0.1 * NOISES[6](sc / 17.0, np.full_like(sc, 0.7))) * taper * rdep
    # (build 174) asym: one rut deeper than the other, swapping sides along the run, so the truck
    # leans and flexes through it instead of sitting level
    side = 1.0 + asym * NOISES[5](sc / 21.0, np.full_like(sc, 5.1))[:, None] * np.sign(U)[None, :]
    rut = -dep[:, None] * side * np.clip(1.0 - ((au - 1.0) / 0.72) ** 2, 0.0, 1.0) ** 1.2
    hump = hump_h * np.clip(1.0 - (au / 0.4) ** 2, 0.0, 1.0) * taper[:, None]
    bc = min(2.25, rw - 0.55)
    berm = berm_k * (0.1 + 0.05 * fbm(Xr, Zr, 6.0, 2, 24)) * np.clip(1.0 - ((au - bc) / 0.5) ** 2, 0.0, 1.0) * taper[:, None]
    lump = fbm(Xr, Zr, 1.6, 2, 23) * 0.05
    edge = ss(min(3.6, rw - 0.35), rw, au)
    tr = -trench * ss(bc + 0.2, bc - 0.6, au) * taper[:, None]
    if bank is not None:
        # (build 176) the drift banks' inner walls, at the mesh's own 0.5 m (bank = (trail, first index));
        # where another trail's bank on the terrain stands higher, the mesh follows that instead
        _B, _k0 = bank
        _gb = bilinear(SNOW_BANK, Xr, Zr)
        _ba = snow_bank(_B, (_k0 + np.arange(L))[:, None], np.broadcast_to(U[None, :], Xr.shape), Xr, Zr) * bilinear(_B["clear"], Xr, Zr)
        lump = lump + np.maximum(_ba, _gb) - _gb
    off = (rut + hump + berm + lump + tr) * (1.0 - edge) - 0.14 * edge
    Y = base + off + 0.05 * taper[:, None] - 0.04 * (1.0 - taper[:, None])
    dy_u = np.gradient(Y, 0.5, axis=1)
    dy_s = np.gradient(Y, axis=0) / np.maximum(np.linalg.norm(np.gradient(Pc, axis=0), axis=1), 1e-3)[:, None]
    nx = -(dy_s * t[:, None, 0] + dy_u * nr[:, None, 0])
    nz = -(dy_s * t[:, None, 1] + dy_u * nr[:, None, 1])
    nl = np.sqrt(nx * nx + nz * nz + 1.0)
    wet = np.clip(-rut / 0.12, 0.0, 1.0) * (1.0 - edge) * (1.0 if kind == 0 else 0.0)
    v = np.stack([Xr, Y, Zr, nx / nl, 1.0 / nl, nz / nl, wet], -1).reshape(-1, 7)
    ruts_meta.append([L, len(U), int(sum(len(d) for d in ruts_data)), kind])
    ruts_data.append(v.astype("<f4"))
    m_, D_, K_ = line_field(Pc, rw + 1.0)
    lw = ss(rw - 0.5, rw - 2.1, D_) * taper[np.clip(K_, 0, L - 1)] * m_
    global lower, lower_snow
    if kind == 0:
        lower = np.maximum(lower, lw)
    else:
        lower_snow = np.maximum(lower_snow, lw * (1.0 + trench / 0.6))


lower_snow = np.zeros((N, N))


Pl, sl = resample(LOG_P, 1.0)
# (build 174, Jesse 20:50Z: "deep, uneven twin ruts instead of flat speckled brown") the logging track
# is rutted end to end: a sunken lane between raised berms, a high crown between two ruts of uneven depth
# with water standing in them, the depth breathing along it from churned to axle deep
_lg_dep = 1.3 + 0.45 * NOISES[7](sl / 40.0, np.full_like(sl, 2.9))
rut_run(Pl, sl, trench=0.3, rdep=_lg_dep, hump_h=0.13, berm_k=2.1, asym=0.4)
LOG_RUTH = H.copy()   # the ground the rut mesh lies on (before the terrain under it is lowered)
BOG = (565.0, -28.0)
Pb, sb = resample([(500.0, -6.0), (532.0, -20.0), (566.0, -28.0), (600.0, -42.0), (632.0, -66.0)], 1.0)
rut_run(Pb, sb)
# (build 169) the mud loop's soft stretches rutted too, and the two skinny mud tracks end to end
_ml_p, _ = trail_pts["mud_loop"]
_mlP, _mls = resample(_ml_p, 1.0)
_on = NOISES[7](_mls / 45.0, np.full_like(_mls, 4.3)) > 0.05
_on[:20] = False
_on[-20:] = False
k = 0
while k < len(_mlP):
    if _on[k]:
        e = k
        while e < len(_mlP) and _on[e]:
            e += 1
        if e - k >= 30:
            rut_run(_mlP[k:e], _mls[k:e])
        k = e
    else:
        k += 1
for _nm in ("bog_skinny", "wood_skinny"):
    _P, _s = resample(trail_pts[_nm][0], 1.0)
    rut_run(_P, _s, rw=2.6, rdep=1.25)
# the narrow snow trails: a trench in the deep snow, packed ruts down it
# (build 176) laid in runs between the icy stretches, wider (3.6 to 3.8 m half width) to carry the drift
# banks' inner walls; also down the banked stretches of the north road and the ridge
for _nm, B in SNOWB.items():
    _snk = 0
    _snL = len(B["P"])
    while _snk < _snL:
        if not B["mesh"][_snk]:
            _snk += 1
            continue
        _sne = _snk
        while _sne < _snL and B["mesh"][_sne]:
            _sne += 1
        if _sne - _snk >= 40:
            rut_run(B["P"][_snk:_sne], B["s"][_snk:_sne], rw=B["rw"], kind=1, trench=B["trench"], rdep=B["rdep"], bank=(B, _snk))
            B["runs"].append((_snk, _sne, ruts_data[-1].reshape(_sne - _snk, -1, 7)))
        _snk = _sne
# (build 178) the Mud Pit's ruts: three runs criss-crossing the bowl, along the mud loop, along the skinny
# wood track (on back through the pit) and one slanting across; deep, uneven, water in their bottoms
_pc = np.array(OB178["pit"]["c"])
_pd = np.array(OB178["pit"]["d"])
_wsP = trail_pts["wood_skinny"][0]
_wd = _wsP[min(8, len(_wsP) - 1)] - _wsP[0]
_wd /= np.linalg.norm(_wd)
_xd = _pd + _wd
_xd = np.array([-_xd[1], _xd[0]]) / np.linalg.norm(_xd)
for _dd, _len in ((_pd, 27.0), (_wd, 25.0), (_xd, 20.0)):
    _nn = np.array([-_dd[1], _dd[0]])
    _P, _s = resample([_pc - _dd * _len, _pc - _dd * _len * 0.33 + _nn * 1.1, _pc + _dd * _len * 0.33 - _nn * 1.1, _pc + _dd * _len], 1.0)
    rut_run(_P, _s, rw=3.2, rdep=1.6, hump_h=0.12, berm_k=1.1, asym=0.35, cut=False)   # (179) was rdep 2.1, berm 1.4: a 4LO truck wedged going south
H -= lower * 0.6 + lower_snow * 0.6
SURF[lower > 0.05] = 6
MAT[lower > 0.05] = MUD
SURF[lower_snow > 0.05] = 7
# (build 174) the creek road's bed under the water is wet, slick rock (9)
SURF[creek_bed & (WATER > H + 0.05)] = 9
# (build 175) the Ice River: wet rock under the water, glassy shelf ice along its edges (10)
SURF[ICE_BED & (WATER > H + 0.05)] = 9
SURF[ICE_SHELF & ~(WATER > H + 0.05)] = 10
print("  %d rut runs, %.0f m" % (len(ruts_meta), sum(r[0] for r in ruts_meta)))

# --------------------------------------------------------------------------------------- colours
print("colour")
gz, gx = np.gradient(H, RES)
slope = np.degrees(np.arctan(np.sqrt(gx * gx + gz * gz)))
BASE = {
    GRASS: (0.34, 0.41, 0.21), FOREST: (0.25, 0.30, 0.17), MEADOW: (0.45, 0.48, 0.27), DIRT: (0.40, 0.31, 0.22),   # (build 171) muted, less lime
    SAND: (0.74, 0.60, 0.45), DESERT: (0.70, 0.50, 0.35), REDROCK: (0.64, 0.38, 0.26),   # (build 173) earthier, less blown-out orange
    ROCK: (0.50, 0.49, 0.46),   # (build 172) darker granite
    SNOW: (0.92, 0.94, 0.98), MUD: (0.29, 0.22, 0.15), GRAVEL: (0.50, 0.47, 0.42), DUNE: (0.88, 0.72, 0.50),
}
C = np.zeros((N, N, 3))
for k, c in BASE.items():
    C[MAT == k] = c
wet_bed = (WATER > -999) & (H < WATER - 0.05)
C[wet_bed] = (0.36, 0.33, 0.27)
C[wet_bed & (red > 0.4)] = (0.62, 0.41, 0.27)
C[wet_bed & snowy] = (0.22, 0.22, 0.22)
# (build 175 QA) the Ice River's bed: cool slate stones (it was the snowy bed's flat dark grey, which under
# the water's tint read as an olive pond)
_ibw = wet_bed & ICE_BED
C[_ibw] = np.array([0.34, 0.37, 0.40]) * (0.78 + 0.4 * (fbm(X, Z, 2.5, 2, 128)[_ibw] * 0.5 + 0.5))[:, None]
# (build 174) the bed darkens with depth, so through the clearer water the shallows read light and the
# deep run dark (the water's own tint does the rest)
_wd = np.clip(WATER - H, 0.0, 2.0)
C[wet_bed] *= (1.0 - 0.5 * ss(0.12, 1.0, _wd[wet_bed]))[:, None]
# (build 172) the creek road's shoulder: damp dark gravel, not a pale sandy road
C[creek_bed & ~wet_bed] = (0.37, 0.34, 0.29)
for _ in range(2):
    C = (C + np.roll(C, 1, 0) + np.roll(C, -1, 0) + np.roll(C, 1, 1) + np.roll(C, -1, 1)) / 5.0
var = 0.86 + 0.14 * (n1 * 0.5 + 0.5) + n2 * 0.06
C *= var[..., None]
# (build 175) the Ice River's shelf ice: glassy blue-grey, a little streaked, laid after the blur so the band
# stays crisp (blurred into the snow either side it vanished). Snow's albedo in the map is ignored (the
# shader draws snow), so the ice sits at about the shader's snow brightness, bluer and a shade darker
_ish = ICE_SHELF & ~wet_bed
C[_ish] = np.array([0.27, 0.36, 0.45]) * (0.9 + 0.14 * fbm(X, Z, 4.0, 2, 125)[_ish])[:, None]
# and its raised shoulder: dark rock breaking through the snow in patches, so it reads as a rocky bank
ISHOULDER = mI & ISL_ok & (DI >= IHW) & (DI < IHW + ISW) & ~wet_bed
ISH_ROCK = ISHOULDER & (fbm(X, Z, 3.5, 2, 127) > 0.12)
C[ISH_ROCK] = np.array([0.36, 0.36, 0.38]) * (0.8 + 0.3 * (fbm(X, Z, 1.5, 2, 129)[ISH_ROCK] * 0.5 + 0.5))[:, None]
# sandstone in thin layers, cream and deep red bands
strata = 0.86 + 0.09 * np.sin(H * 0.9 + fbm(X, Z, 50.0, 2, 3) * 1.5) + 0.05 * np.sin(H * 0.27 + 1.3)
rr = (MAT == REDROCK)
C[rr] *= strata[rr][:, None]
C[rr] += np.array([0.08, 0.05, 0.02]) * ss(0.6, 0.9, np.sin(H[rr] * 0.43))[:, None]
# (build 177) the layered ledges of Mesa Steps and the plateau: each riser a dark band under a paler
# bench top, so the steps read from a distance
_mzr = MESA_ZONE & (MAT == REDROCK)
C[_mzr] *= (1.0 - 0.38 * ss(12.0, 26.0, slope[_mzr]))[:, None]
C[_mzr & (slope < 8.0)] *= 1.08
# (build 170) the slickrock: cream sandstone on the high fins and domes, red lower down
_sk = rr & (rockd > 0.3)
_cream = ss(3.0, 14.0, H - DES_BASE + fbm(X, Z, 30.0, 2, 72) * 3.0) * rockd
C[_sk] = C[_sk] * (1 - _cream[_sk][:, None] * 0.55) + np.array([0.86, 0.70, 0.52]) * _cream[_sk][:, None] * 0.55
# (build 171) green country in patches like real ground: dry straw, dark lush hollows, bare earth
_gm = (MAT <= MEADOW).astype(float)
_dry = ss(0.05, 0.45, fbm(X, Z, 70.0, 3, 91)) * _gm
_lush = ss(0.1, 0.5, fbm(X, Z, 45.0, 2, 92)) * _gm * (1 - _dry)
_bare = ss(0.35, 0.6, fbm(X, Z, 14.0, 2, 93)) * _gm * 0.6
C = C * (1 - _dry[..., None] * 0.5) + np.array([0.52, 0.46, 0.28]) * _dry[..., None] * 0.5
C = C * (1 - _lush[..., None] * 0.4) + np.array([0.20, 0.28, 0.13]) * _lush[..., None] * 0.4
C = C * (1 - _bare[..., None] * 0.45) + np.array([0.38, 0.30, 0.21]) * _bare[..., None] * 0.45
# (build 170) desert and canyon sand: warm orange, not the pale beach sand
_dsw = np.clip(np.maximum(rockd, mrw.astype(float)), 0, 1) * ((MAT == SAND) | (MAT == DESERT))
C = C * (1 - _dsw[..., None] * 0.85) + np.array([0.57, 0.40, 0.29]) * _dsw[..., None] * 0.85
# granite: pale grey with dark lichen and cracks
gr = (MAT == ROCK)
lich = ss(0.1, 0.5, fbm(X, Z, 6.0, 2, 34))
C[gr] *= (0.9 + 0.08 * np.sin(H[gr] * 0.7))[:, None]
C[gr] = C[gr] * (1 - lich[gr][:, None] * 0.35) + np.array([0.33, 0.35, 0.3]) * lich[gr][:, None] * 0.35
# (build 172) the creek road's gorge: darker, cooler granite like the picture, not a pale beige wall
_gwr = gorge_wall & (MAT == ROCK)
C[_gwr] = C[_gwr] * 0.55 + np.array([0.33, 0.33, 0.32]) * 0.45
# autumn: ochre grass along the creek road, the pine flats and the ford's banks
aut = (np.maximum(pinef, ss(60.0, 20.0, np.where(m, D, 1e9) - 0.0) * 1.0) * (MAT <= MEADOW)) * ss(-0.2, 0.3, fbm(X, Z, 90.0, 2, 35))
C = C * (1 - aut[..., None] * 0.5) + np.array([0.56, 0.46, 0.25]) * aut[..., None] * 0.5   # (build 171) deeper ochre, it read lemon
dryg = (red > 0.3) & (MAT <= MEADOW)
C[dryg] = C[dryg] * 0.45 + np.array([0.55, 0.45, 0.27]) * 0.55
# (build 171, polish round 1) green country a shade darker and earthier overall: it rendered as a bright
# lime lawn next to the moody, overcast look Jesse wants
_gc = (MAT <= MEADOW) & ~rr
C[_gc] = C[_gc] * 0.84 + np.array([0.30, 0.26, 0.17]) * 0.16 * 0.84
# snow: blue in the shade of slopes facing north
shade = np.clip(-gz * 2.5, 0.0, 1.0) * (MAT == SNOW)
C = C * (1 - shade[..., None] * 0.18) + np.array([0.66, 0.76, 0.92]) * shade[..., None] * 0.18
damp = ss(14.0, 1.0, np.abs(H - np.maximum(WATER, -1000))) * (WATER > -999)
C *= (1 - damp * 0.18)[..., None]
tr = (MAT == DIRT)
C[tr] *= (0.9 + 0.12 * ss(0.4, 1.6, np.abs(np.abs(trail_dist[tr]) - 1.4)))[:, None]
# (build 179) the narrowed lanes read as worn track at 2 m a sample: the lane darker and browner (in the red
# country a packed red-brown, as the lane and the land are both desert there), its two wheel lines darker
# still; the shoulders' first couple of metres a shade lighter, so the edge shows
_t9au = np.abs(T179_U)
_t9ln = (T179_OK > 0.3) & (_t9au < T179_LW + 0.4) & (MAT != SNOW) & (WATER < -999)
_t9wt = (T179_OK * ss(T179_LW + 0.4, T179_LW - 0.4, _t9au))[_t9ln]
_t9rd = (red[_t9ln] > 0.45) | (rockd[_t9ln] > 0.5)
_t9tc = np.where(_t9rd[:, None], np.array([0.40, 0.25, 0.16]), np.array([0.36, 0.29, 0.21]))   # (179 merge) red was 0.50,0.33,0.22: lost in the sand
# (179 merge) in the red country the lane takes more of the worn colour, and draws as packed dirt (kind 64)
# rather than sand, so it shows against the desert round it
_t9wt = np.where(_t9rd, np.minimum(_t9wt * 1.6, 1.0), _t9wt)
T179_RED_LANE = np.zeros((N, N), dtype=bool)
_t9ii = np.argwhere(_t9ln)
T179_RED_LANE[_t9ii[_t9rd & (_t9wt > 0.5), 0], _t9ii[_t9rd & (_t9wt > 0.5), 1]] = True
_t9wl = 1.0 - 0.1 * ss(0.5, 0.0, np.abs(_t9au[_t9ln] - 0.85))
C[_t9ln] = (C[_t9ln] * (1.0 - 0.45 * _t9wt[:, None]) + _t9tc * 0.45 * _t9wt[:, None]) * (1.0 - (1.0 - _t9wl) * _t9wt)[:, None]
_t9sh = (T179_OK > 0.3) & (_t9au > T179_LW + 0.8) & (_t9au < T179_LW + 2.6) & (WATER < -999)
C[_t9sh] *= (1.0 + np.where((red[_t9sh] > 0.45), 0.14, 0.07) * T179_OK[_t9sh])[:, None]
os.makedirs(os.path.join(ROOT, "assets/offroad"), exist_ok=True)

# ----------------------------------------------------------------------------------------- props
print("props")
# (build 179) the scatters see the ground as it was before the narrowed trails: the slope without their
# shoulders and camber, the shoulders' old MAT. The scatters share one sequence of dice, so any change in
# what passes a mask moves every later prop (and with them two starts); this way every scatter draws just
# what it did. The props still stand on the carved ground (y from H). Put back before the late surf_fill.
_t9sw_new = MAT[_t9band].copy()
_t9sw_old = np.where(_t9sw_new == MAT_PRE179[_t9band], _t9old, _t9sw_new)
MAT[_t9band] = _t9sw_old
_t9slope = slope
_gz9, _gx9 = np.gradient(H - _t9off, RES)
slope = np.degrees(np.arctan(np.sqrt(_gx9 * _gx9 + _gz9 * _gz9)))
rng = np.random.default_rng(7)
PMETA = json.load(open(os.path.join(ROOT, "assets/props/offroad/meta.json")))
TYPES = []   # [name, collide kind, base scale]
rows = []


TRUNKS = ("PineTree", "BirchTree", "CommonTree", "Willow", "PalmTree", "Cactus")


BRUSH = ("Bush_1", "Bush_Dry", "BushBerries", "clump_fern", "Plant_2", "Plant_Leafy_A", "Fern_A")


def kind_of(name):
    # what a prop is to the car decides by its name, never by which scatter put it down first
    if name.startswith(TRUNKS):
        return "trunk"
    if name.startswith("Rock"):
        return "rock"
    # (build 169) logs and stumps are solid; brush is soft (the park pushes back and flattens it)
    if name.startswith("WoodLog"):
        return "log"
    if name.startswith("clump_stump"):
        return "stump"
    if name.startswith(BRUSH):
        return "brush"
    return ""


SOLID = ("trunk", "rock", "log", "stump")


TREE_CELL = 10.0
tree_grid = {}   # every trunk placed so far, in 10 m cells: trees keep apart across all scatters


def tree_free(x, z, gap):
    cx, cz = int(x // TREE_CELL), int(z // TREE_CELL)
    for ox in (-1, 0, 1):
        for oz in (-1, 0, 1):
            for px, pz in tree_grid.get((cx + ox, cz + oz), ()):
                if (x - px) ** 2 + (z - pz) ** 2 < gap * gap:
                    return False
    return True


def type_id(name, col, sc):
    col = kind_of(name)
    for k, t in enumerate(TYPES):
        if t[0] == name:
            return k
    TYPES.append([name, col, sc])
    return len(TYPES) - 1


def scatter(names, count, mask_fn, scale=(0.8, 1.3), col="", min_gap=0.0, sink=0.0, on_water=False, area=None, tree_gap=10.0):
    """Drop `count` tries over `area` (x0, z0, x1, z1); keep those where mask_fn(i, j) holds."""
    a = area or (-900.0, -900.0, 900.0, 900.0)
    xs_ = rng.uniform(a[0], a[2], count)
    zs_ = rng.uniform(a[1], a[3], count)
    i = np.clip(((xs_ - X0) / RES).round().astype(int), 0, N - 1)
    j = np.clip(((zs_ - X0) / RES).round().astype(int), 0, N - 1)
    keep = mask_fn(i, j)
    n = 0
    taken = {}
    for x, z, ii, jj in zip(xs_[keep], zs_[keep], i[keep], j[keep]):
        if min_gap > 0.0:
            cx, cz = int(x // min_gap), int(z // min_gap)
            if any(math.hypot(x - px, z - pz) < min_gap for ox in (-1, 0, 1) for oz in (-1, 0, 1) for px, pz in taken.get((cx + ox, cz + oz), ())):
                continue
            taken.setdefault((cx, cz), []).append((x, z))
        nm = names[rng.integers(len(names))]
        if kind_of(nm) == "trunk":
            # (perf) full-detail trees are about 2000 triangles: no closer than tree_gap to any other
            if not tree_free(x, z, tree_gap):
                continue
            tree_grid.setdefault((int(x // TREE_CELL), int(z // TREE_CELL)), []).append((x, z))
        t = type_id(nm, col, 1.0)
        y = WATER[jj, ii] + 0.02 if on_water else float(bilinear(H, x, z)) - sink
        rows.append([t, x, y, z, rng.uniform(0, 6.283), rng.uniform(*scale)])
        n += 1
    return n


dry_land = (WATER < -999) | (H > WATER + 0.3)
clear = dry_land & (trail_dist > 6.0) & ~alley_zone
cnt = {}
nf = lambda i, j, sc, sd: fbm(X[j, i], Z[j, i], sc, 2, sd)
# -- snow: dense spruce under snow, deep snowfield in the bowl, snowy rocks, dry grass through it
snw = (MAT == SNOW) | ((north > 0.5) & (red < 0.3))
cnt["snow_pines"] = scatter(["PineTree_Snow_1", "PineTree_Snow_3", "PineTree_Snow_1"], 28000,
    lambda i, j: clear[j, i] & snw[j, i] & (slope[j, i] < 34) & (bowl[j, i] < 0.6) & (H[j, i] < 230) & (nf(i, j, 50.0, 25) > -0.25), (0.9, 1.6), "trunk")
cnt["bowl_outcrops"] = scatter(["Rock_Snow_1", "Rock_Snow_4", "Rock_Boulder_A", "Rock_3"], 4000,   # (build 172)
    lambda i, j: clear[j, i] & (bowl[j, i] > 0.5) & (slope[j, i] < 30), (1.4, 3.4), "rock", sink=0.7, min_gap=16.0,
    area=(SB[0] - 200, SB[1] - 200, SB[0] + 200, SB[1] + 200))
cnt["bowl_pines"] = scatter(["PineTree_Snow_1", "PineTree_Snow_3"], 3000,
    lambda i, j: clear[j, i] & (bowl[j, i] > 0.6) & (nf(i, j, 40.0, 36) > 0.25), (0.9, 1.4), "trunk",
    area=(SB[0] - 200, SB[1] - 200, SB[0] + 200, SB[1] + 200))
cnt["snow_rocks"] = scatter(["Rock_Snow_1", "Rock_Snow_4"], 9000,
    lambda i, j: clear[j, i] & snw[j, i] & ((outc[j, i] > 0.2) | (nf(i, j, 30.0, 37) > 0.42)), (1.0, 3.0), "rock", sink=0.45, min_gap=5.0)
cnt["ridge_boulders"] = scatter(["Rock_Snow_1", "Rock_Snow_4", "Rock_Boulder_A"], 9000,
    lambda i, j: mr[j, i] & (DRR[j, i] < 70.0) & (trail_dist[j, i] > 4.2) & dry_land[j, i], (0.8, 2.6), "rock", sink=0.35,
    area=(-200, -880, 300, -540))
cnt["snow_grass"] = scatter(["Grass_Short", "Bush_Dry", "Grass_Tuft_A"], 110000,
    lambda i, j: clear[j, i] & (MAT[j, i] == SNOW) & (slope[j, i] < 28) & ((outc[j, i] > 0.05) | (nf(i, j, 24.0, 38) > 0.2)), (0.7, 1.2), "")
# (build 176) obstacles in the snow trails' lanes: half-buried snow-capped rocks in a wheel line, a fallen
# log across the lane (solid: a lying cylinder), and a rock in the bank's toe at each pinch point. Each
# sits on the rut mesh's floor, not on the lowered ground under it; none within 26 m of a start
_snrng = np.random.default_rng(1760)
_snR = [type_id("Rock_Snow_1", "rock", 1.0), type_id("Rock_Snow_4", "rock", 1.0)]
_snRsink = [0.6, 0.45]   # at scale 0.6 the two stand about 0.46 and 0.41 m proud of the floor
_snLog = type_id("WoodLog_Moss", "", 1.0)


def _sn_floor(B, k, u):
    for k0, k1, V in B["runs"]:
        if k0 + 13 <= k < k1 - 13:
            c = int(np.clip(round((u + B["rw"]) / 0.5), 0, V.shape[1] - 1))
            return float(V[k - k0, c, 1])
    return None


cnt["snow_obstacles"] = 0
_SN_LOGS = {"snow_narrow": 1, "bowl_loop": 1}
for _nm, B in SNOWB.items():
    _snP, _snnr = B["P"], B["nr"]
    _snL = len(_snP)
    for _snk in B["pinch"]:
        _snsd = float(_snrng.choice([-1.0, 1.0]))
        _snu = _snsd * 2.0
        _snfl = _sn_floor(B, _snk, _snu)
        if _snfl is not None:
            _snx, _snz = _snP[_snk] + _snnr[_snk] * _snu
            _snr = int(_snrng.integers(2))
            rows.append([_snR[_snr], float(_snx), _snfl - _snRsink[_snr] * 0.75, float(_snz), _snrng.uniform(0, 6.283), 0.6])
            cnt["snow_obstacles"] += 1
            print("  snow obstacle: %s pinch rock at %d (%.0f, %.0f)" % (_nm, _snk, _snx, _snz))
    _snk = int(_snrng.integers(30, 50))
    _snnlog = 0
    while _snk < _snL - 20:
        _snnear_p = min([abs(_snk - p) for p in B["pinch"]] + [999])
        _snx, _snz = _snP[_snk]
        _sni, _snj = int(round((_snx - X0) / RES)), int(round((_snz - X0) / RES))
        if B["ok"][_snk] > 0.9 and not B["ice"][max(0, _snk - 6):_snk + 7].any() and _snnear_p > 14 and B["clear"][_snj, _sni] > 0.99:
            if _snnlog < _SN_LOGS.get(_nm, 0) and _snrng.random() < 0.5:
                _snfl = _sn_floor(B, _snk, 0.0)
                if _snfl is not None:
                    _snyaw = math.atan2(_snnr[_snk, 0], _snnr[_snk, 1]) + _snrng.uniform(-0.35, 0.35)
                    rows.append([_snLog, float(_snx), _snfl - 0.3, float(_snz), _snyaw, 0.7])
                    _snnlog += 1
                    cnt["snow_obstacles"] += 1
                    print("  snow obstacle: %s log at %d (%.0f, %.0f)" % (_nm, _snk, _snx, _snz))
            else:
                _snu = float(_snrng.choice([-1.0, 1.0])) * _snrng.uniform(0.7, 1.1)
                _snfl = _sn_floor(B, _snk, _snu)
                if _snfl is not None:
                    _snxr, _snzr = _snP[_snk] + _snnr[_snk] * _snu
                    _snr = int(_snrng.integers(2))
                    rows.append([_snR[_snr], float(_snxr), _snfl - _snRsink[_snr], float(_snzr), _snrng.uniform(0, 6.283), 0.6])
                    cnt["snow_obstacles"] += 1
                    print("  snow obstacle: %s rock at %d (%.0f, %.0f)" % (_nm, _snk, _snxr, _snzr))
            _snk += int(_snrng.integers(60, 100))
        else:
            _snk += 5
# -- the lake country: pines, granite boulders, grass and brush in the cracks
gc = (gran > 0.45) & (snw == 0)
cnt["gran_pines"] = scatter(["PineTree_2", "PineTree_3", "PineTree_5"], 11000,
    lambda i, j: clear[j, i] & gc[j, i] & (slope[j, i] < 32) & (MAT[j, i] != ROCK) & (nf(i, j, 70.0, 4) > -0.2), (0.9, 1.5), "trunk")
cnt["gran_rocks"] = scatter(["Rock_2", "Rock_3", "Rock_6", "Rock_Boulder_A", "Rock_4"], 14000,
    lambda i, j: clear[j, i] & gc[j, i] & ((MAT[j, i] == ROCK) | (nf(i, j, 25.0, 39) > 0.35)), (1.0, 3.4), "rock", sink=0.45)
# (build 174, polish round 4) Granite Heights: a boulder field over the bare slab to pick a line through
cnt["gran_boulders"] = scatter(["Rock_Boulder_A", "Rock_3", "Rock_2", "Rock_Moss_1", "Rock_6"], 26000,
    lambda i, j: clear[j, i] & (gran[j, i] > 0.5) & (MAT[j, i] == ROCK) & (slope[j, i] < 34) & (nf(i, j, 30.0, 106) > -0.2),
    (1.1, 3.2), "rock", sink=0.5, min_gap=5.0)
cnt["gran_grass"] = scatter(["Grass", "Grass_Tuft_A", "Bush_1", "Grass_Short"], 110000,
    lambda i, j: dry_land[j, i] & gc[j, i] & (trail_dist[j, i] > 2.8) & (slope[j, i] < 36), (1.1, 2.0), "")
# -- the pine flats and the gorge's rims
pf = (pinef > 0.45) & (red < 0.4)
cnt["pf_pines"] = scatter(["PineTree_2", "PineTree_3", "PineTree_5", "PineTree_2"], 12000,
    lambda i, j: clear[j, i] & pf[j, i] & (slope[j, i] < 34) & (nf(i, j, 60.0, 40) > -0.3), (0.9, 1.5), "trunk")
cnt["pf_floor"] = scatter(["clump_fern", "WoodLog_Moss", "clump_stump", "Rock_Moss_1", "Bush_Dry"], 9000,
    lambda i, j: clear[j, i] & pf[j, i], (0.8, 1.3), "")
gzn = m & (GG > 0.2) & (D > DHW + 6.0) & (D < 70.0)
# (build 174) the narrower creek brought the rim pines 6 m nearer the water and doubled the trees in
# view down the creek (1.7M triangles there): they stand back 13 m from the shoulder now, fewer of them
cnt["gorge_pines"] = scatter(["PineTree_2", "PineTree_5", "PineTree_3"], 5000,
    lambda i, j: gzn[j, i] & (D[j, i] > DHW[j, i] + 13.0) & dry_land[j, i] & (slope[j, i] < 30) & (trail_dist[j, i] > 6.0), (0.9, 1.5), "trunk",
    area=(-420, -260, 40, 320))
_g0 = len(rows)
cnt["gorge_rocks"] = scatter(["Rock_3", "Rock_6", "Rock_4", "Rock_2"], 10000,   # (build 174) was 16000
    lambda i, j: gzn[j, i] & (slope[j, i] > 18) & (D[j, i] < 40.0), (0.9, 2.6), "rock", sink=0.4, area=(-420, -260, 40, 320))
# (175 QA) one in five dropped, for the creek view's triangles; with its own dice, so every scatter after
# this one (the rivers' rocks the drive tests went through) stays where it was
_gk = np.random.default_rng(1754).random(len(rows) - _g0) >= 0.2
rows[_g0:] = [r_ for r_, k_ in zip(rows[_g0:], _gk) if k_]
cnt["gorge_rocks"] = int(_gk.sum())
cnt["autumn"] = scatter(["BirchTree_Autumn_1", "CommonTree_Autumn_1", "Bush_Dry", "Grass_Short", "Grass_Short"], 20000,
    lambda i, j: m[j, i] & (D[j, i] > DHW[j, i] + 1.0) & (D[j, i] < 46.0) & dry_land[j, i] & (slope[j, i] < 26) & (RD[j, i] > 0.3) & (trail_dist[j, i] > 3.0),
    (0.8, 1.3), "", area=(-420, -260, 40, 320))
# -- the middle meadows and woods
md = (mid > 0.5)
cnt["mid_trees"] = scatter(["CommonTree_1", "CommonTree_2", "BirchTree_1", "PineTree_2", "CommonTree_Autumn_1"], 7000,
    lambda i, j: clear[j, i] & md[j, i] & (nf(i, j, 90.0, 6) > 0.0) & (np.hypot(X[j, i] - CAMP[0], Z[j, i] - CAMP[1]) > 70), (0.9, 1.4), "trunk")
cnt["mid_pines"] = scatter(["PineTree_2", "PineTree_3", "PineTree_5"], 5000,
    lambda i, j: clear[j, i] & md[j, i] & (Z[j, i] < -150) & (nf(i, j, 80.0, 41) > -0.1), (0.9, 1.5), "trunk")
cnt["flowers"] = scatter(["Flowers", "Flower_Daisy_A", "Clover_Patch_A"], 30000,
    lambda i, j: dry_land[j, i] & ~trail_mask[j, i] & md[j, i] & (MAT[j, i] == MEADOW), (0.8, 1.3), "")
# (build 172) no Grass_Patch_A here: 980 triangles a clump made the thicker grass cost too much
cnt["grass"] = scatter(["Grass", "Grass_Tuft_A", "Grass_2", "Grass_Short"], 110000,
    lambda i, j: dry_land[j, i] & ~trail_mask[j, i] & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST]) & (slope[j, i] < 34) & (red[j, i] < 0.4), (1.1, 2.0), "")
cnt["mid_rocks"] = scatter(["Rock_1", "Rock_Medium_A", "Rock_Flat_A", "Rock_Moss_1"], 6000,
    lambda i, j: clear[j, i] & md[j, i], (0.8, 2.0), "rock", sink=0.25)
# (build 171, Jesse: "a whole lot of nothing just some hills") rock gardens in the green country:
# clusters of boulders a wheel high or more, and small stones, sticks and dead brush underfoot
_rg = lambda i, j: (nf(i, j, 55.0, 81) > 0.2) & (nf(i, j, 9.0, 82) > -0.2)
cnt["rock_gardens"] = scatter(["Rock_2", "Rock_3", "Rock_Medium_A", "Rock_Moss_1", "Rock_Boulder_A", "Rock_6"], 42000,
    lambda i, j: clear[j, i] & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST, DIRT, GRAVEL]) & (slope[j, i] < 30) & _rg(i, j) & (red[j, i] < 0.4),
    (0.7, 2.4), "rock", sink=0.3)
# a name starting "~" is the same mesh as loose litter: drawn close up only, nothing to hit
cnt["ground_litter"] = scatter(["~Rock_Flat_A", "~Rock_1", "Bush_Dry", "~Rock_Medium_A"], 60000,
    lambda i, j: dry_land[j, i] & (trail_dist[j, i] > 2.2) & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST, DIRT, GRAVEL, SAND, DESERT]) & (slope[j, i] < 32),
    (0.25, 0.6), "")
# -- Mudwood: birch and aspen with pines, logs and stumps, brush along the tracks
mw = (east > 0.45)
cnt["mw_birch"] = scatter(["BirchTree_1", "BirchTree_Dead_1", "BirchTree_1", "BirchTree_Dead_1", "BirchTree_Autumn_1"], 11000,   # (build 173) more bare birch, as in the logging picture
    lambda i, j: clear[j, i] & mw[j, i] & (slope[j, i] < 30) & (nf(i, j, 50.0, 42) > -0.25), (0.9, 1.4), "trunk")
cnt["mw_pines"] = scatter(["PineTree_3", "PineTree_2", "PineTree_5"], 6000,
    lambda i, j: clear[j, i] & mw[j, i] & (slope[j, i] < 30) & (nf(i, j, 70.0, 43) > 0.05), (1.0, 1.6), "trunk")
cnt["mw_floor"] = scatter(["WoodLog_Moss", "clump_stump", "clump_fern", "Mushroom_Red_A", "Bush_1"], 14000,
    lambda i, j: clear[j, i] & mw[j, i], (0.8, 1.3), "")
_ml, _dl, _ = line_field(LOG_P, 16.0)
cnt["logging_wood"] = scatter(["WoodLog_Moss", "clump_stump", "CommonTree_Dead_3"], 9000,
    lambda i, j: _ml[j, i] & (_dl[j, i] > 7.0) & (slope[j, i] < 25), (0.9, 1.4), "trunk", area=(150, -600, 760, 60))
# (build 174, Jesse 20:50Z) obstacles in the logging track's lines: half-buried logs lying across the
# ruts, shorter ones slanting into one rut, and roots (thin logs) fanned out from the trees at its edge;
# all solid (a log is a lying cylinder to the car). They sit on the rut mesh's floor, not the lowered ground
_lgrng = np.random.default_rng(174)
_lgT = np.gradient(Pl, axis=0)
_lgT /= np.linalg.norm(_lgT, axis=1)[:, None]
_lgN = np.stack([-_lgT[:, 1], _lgT[:, 0]], 1)
_lg_ok = lambda x, z: np.min(np.hypot(_pp0[:, 0] - x, _pp0[:, 1] - z)) > 22.0
_pp0 = np.array([[352.0, -82.0], [522.0, -236.0]])   # the Mudwood and Logging Track starts: a clear run off them
_logT = type_id("WoodLog_Moss", "", 1.0)
cnt["log_crossings"] = 0
_kq = 40
while _kq < len(Pl) - 30:
    x, z = Pl[_kq]
    nx_, nz_ = _lgN[_kq]
    floor = float(bilinear(LOG_RUTH, x, z)) - 0.3
    if _lg_ok(x, z):
        kind = _lgrng.integers(3)
        if kind == 0:   # across both ruts, its top about level with the crown
            sc_ = _lgrng.uniform(0.56, 0.68)
            yaw = math.atan2(nx_, nz_) + _lgrng.uniform(-0.25, 0.25)
            rows.append([_logT, x, floor - 0.42, z, yaw, sc_])
        elif kind == 1:   # slanting into one rut
            sc_ = _lgrng.uniform(0.46, 0.56)
            sd_ = _lgrng.choice([-1.0, 1.0])
            yaw = math.atan2(nx_, nz_) + sd_ * _lgrng.uniform(0.6, 0.9)
            rows.append([_logT, x + nx_ * sd_ * 0.9, floor - 0.34, z + nz_ * sd_ * 0.9, yaw, sc_])
        else:   # a tree at the edge with its roots out across the lane
            sd_ = _lgrng.choice([-1.0, 1.0])
            tx, tz = x + nx_ * sd_ * 3.6, z + nz_ * sd_ * 3.6
            rows.append([type_id("BirchTree_Dead_1" if _lgrng.random() < 0.5 else "PineTree_3", "trunk", 1.0), tx,
                         float(bilinear(LOG_RUTH, tx, tz)) - 0.2, tz, _lgrng.uniform(0, 6.283), _lgrng.uniform(0.9, 1.2)])
            for a_ in (-0.5, 0.0, 0.45):
                ang = math.atan2(-nx_ * sd_, -nz_ * sd_) + a_ + _lgrng.uniform(-0.15, 0.15)
                ln = _lgrng.uniform(1.2, 2.0)
                rx, rz = tx + math.sin(ang) * ln, tz + math.cos(ang) * ln
                rows.append([_logT, rx, floor - 0.16, rz, ang, _lgrng.uniform(0.28, 0.36)])
        cnt["log_crossings"] += 1
    _kq += int(_lgrng.integers(34, 62))
# dense grass and reeds banked up along the logging track's berms, as in the forestry pictures
_lgm, _lgd, _ = line_field(LOG_P, 10.0)
cnt["log_banks"] = scatter(["Grass_2", "Grass_Tuft_A", "Grass", "Grass_2", "Plant_1", "Grass_Short"], 160000,
    lambda i, j: _lgm[j, i] & (_lgd[j, i] > 3.1) & (_lgd[j, i] < 8.5) & (MAT[j, i] != SNOW) & (slope[j, i] < 34), (1.0, 1.7), "",
    area=(150, -600, 760, 60))
# -- red country: dry grass clumps and scrub, red rocks, a few trees by the water, saguaros
rc = (red > 0.45) & (ring < 0.4)
cnt["red_grass"] = scatter(["Grass", "Grass_2", "Grass_Short", "Bush_Dry", "Grass_2", "Grass_Short"], 150000,   # (build 173) thicker dry grass
    lambda i, j: dry_land[j, i] & rc[j, i] & (trail_dist[j, i] > 2.8) & (slope[j, i] < 26) & (MAT[j, i] != REDROCK) & (nf(i, j, 30.0, 44) > -0.15), (0.8, 1.4), "")
cnt["red_rocks"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_7"], 16000,
    lambda i, j: clear[j, i] & rc[j, i] & (slope[j, i] < 42), (0.9, 3.0), "rock", sink=0.4)
# (build 173, polish round 3) desert floor strewn with broken rock, small enough to drive over or round
cnt["desert_rubble"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_7"], 50000,
    lambda i, j: dry_land[j, i] & (red[j, i] > 0.45) & (trail_dist[j, i] > 2.5) & (slope[j, i] < 28) & (nf(i, j, 24.0, 105) > -0.1),
    (0.3, 0.9), "rock", sink=0.2)
cnt["cactus"] = scatter(["Cactus_2", "Cactus_3", "CactusFlowers_2", "Cactus_1", "Cactus_5"], 7000,
    lambda i, j: clear[j, i] & (se[j, i] > 0.5) & (slope[j, i] < 18) & (MAT[j, i] == DESERT), (0.9, 1.7), "trunk")
cnt["red_trees"] = scatter(["CommonTree_1", "CommonTree_2", "CommonTree_Dead_3"], 1600,
    lambda i, j: clear[j, i] & rc[j, i] & (slope[j, i] < 16) & ((damp[j, i] > 0.2) | (nf(i, j, 80.0, 45) > 0.45)), (0.8, 1.2), "trunk")
cnt["red_dead"] = scatter(["CommonTree_Dead_3", "Bush_Dry"], 900,
    lambda i, j: clear[j, i] & (se[j, i] > 0.5) & (slope[j, i] < 14), (0.8, 1.2), "trunk")
# -- the slot canyon: fallen rock on its floor in clumps with drivable gaps, scrub on its ledges
cnt["slot_rocks"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6"], 14000,
    lambda i, j: slot_floor[j, i] & (DC[j, i] > 2.4) & (nf(i, j, 10.0, 28) > 0.1), (0.5, 1.3), "rock", sink=0.35, min_gap=4.0,
    area=(-320, 480, 70, 660))
cnt["slot_scrub"] = scatter(["Grass_2", "Grass_Short", "Bush_Dry"], 16000,
    lambda i, j: mc[j, i] & dry_land[j, i] & (DC[j, i] > 2.6) & (DC[j, i] < fw[j, i] + 10.0) & (slope[j, i] < 30), (0.8, 1.4), "",   # (build 174) none standing in the water
    area=(-320, 480, 70, 660))
# -- (build 170) the Slickrock Desert: boulder fields to crawl through, fallen blocks on the canyon's
# benches and floor (the middle of the floor kept clear), dry scrub in the washes and cracks
_sdm = (rockd > 0.7) & (ring < 0.3)
DESA = (-880, 90, -430, 880)
cnt["slick_boulders"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_7", "Rock_Boulder_A"], 26000,
    lambda i, j: _sdm[j, i] & (trail_dist[j, i] > 4.0) & ~stair_mask[j, i] & (DRW[j, i] > RWFW[j, i] + 3.0) & (slope[j, i] < 34)
    & (nf(i, j, 70.0, 73) > 0.28), (0.9, 2.7), "rock", sink=0.35, min_gap=3.4, area=DESA)
cnt["rw_rubble"] = scatter(["Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Medium_A"], 9000,
    lambda i, j: rw_floor[j, i] & (DRW[j, i] > 3.2) & ~stair_mask[j, i] & (nf(i, j, 12.0, 74) > 0.12), (0.6, 1.7), "rock",
    sink=0.3, min_gap=4.5, area=DESA)
cnt["rw_blocks"] = scatter(["Rock_Desert_6", "Rock_Desert_7", "Rock_Boulder_A"], 9000,
    lambda i, j: rw_wall[j, i] & (slope[j, i] < 16) & ~stair_mask[j, i] & (nf(i, j, 20.0, 75) > 0.2), (1.0, 2.4), "rock",
    sink=0.35, min_gap=6.0, area=DESA)
cnt["slick_scrub"] = scatter(["Bush_Dry", "Grass_Short", "Grass_2", "Plant_2"], 30000,
    lambda i, j: _sdm[j, i] & (trail_dist[j, i] > 2.5) & ~stair_mask[j, i] & ((wsh[j, i] > 0.3) | (nf(i, j, 9.0, 76) > 0.42))
    & (slope[j, i] < 26), (0.7, 1.3), "", area=DESA)
cnt["slick_dead"] = scatter(["CommonTree_Dead_3", "Cactus_1", "Cactus_3"], 2500,
    lambda i, j: _sdm[j, i] & (trail_dist[j, i] > 6.0) & ~stair_mask[j, i] & (slope[j, i] < 12) & (MAT[j, i] != REDROCK),
    (0.8, 1.3), "trunk", area=DESA)
# -- the pond: reeds round it, lilies on it, a few leafy trees
rp = dist2(*POND)
cnt["pond_reeds"] = scatter(["Grass_2", "Plant_1", "Grass_2", "Grass"], 14000,
    lambda i, j: (rp[j, i] < 62.0) & (np.abs(H[j, i] - POND_Y) < 0.7) & (trail_dist[j, i] > 3.0), (1.0, 1.7), "",
    area=(POND[0] - 70, POND[1] - 70, POND[0] + 70, POND[1] + 70))
cnt["pond_lilies"] = scatter(["Lilypad", "Lily_Pad_A"], 4000,
    lambda i, j: (rp[j, i] < 40.0) & (WATER[j, i] > -999) & (H[j, i] < WATER[j, i] - 0.25), (0.8, 1.6), "", on_water=True,
    area=(POND[0] - 50, POND[1] - 50, POND[0] + 50, POND[1] + 50))
cnt["pond_trees"] = scatter(["CommonTree_1", "Willow_1", "CommonTree_2"], 600,
    lambda i, j: dry_land[j, i] & (rp[j, i] > 46.0) & (rp[j, i] < 85.0) & (slope[j, i] < 18) & (trail_dist[j, i] > 6.0), (0.9, 1.3), "trunk",
    area=(POND[0] - 90, POND[1] - 90, POND[0] + 90, POND[1] + 90))
# -- the rivers: stones on the beds to pick a line through, boulders in the shallows, reeds at the edges
bedm = (WATER > -999) & (H < WATER - 0.05) & (H > WATER - 1.0)
cnt["bed_stones"] = scatter(["Rock_Flat_A", "Rock_Medium_A", "Rock_1", "Rock_2"], 200000,
    lambda i, j: bedm[j, i] & (trail_dist[j, i] > 2.2), (0.35, 0.85), "rock", sink=0.22)
cnt["river_boulders"] = scatter(["Rock_Moss_1", "Rock_Boulder_A", "Rock_2", "Rock_3"], 70000,
    lambda i, j: bedm[j, i] & ~(mI[j, i] & (DI[j, i] < IHW[j, i])) & (trail_dist[j, i] > 5.5) & (nf(i, j, 14.0, 27) > 0.12), (0.9, 2.0), "rock", sink=0.45)   # (175 QA) not in the Ice River: its own mid-rocks are the lines
cnt["ice_rocks"] = scatter(["Rock_2", "Rock_3", "Rock_Snow_1", "Rock_Snow_4"], 30000,
    lambda i, j: mI[j, i] & (DI[j, i] > IHW[j, i] + 0.3) & (DI[j, i] < IHW[j, i] + 6.0) & (trail_dist[j, i] > 4.0), (0.8, 2.2), "rock", sink=0.4,   # (175 QA) on the shoulders only: in the 8 m bed with the river boulders they walled the wade off (a drive stuck at 30 m)
    area=(-600, -920, -230, -380), min_gap=4.0)   # (build 172) spaced out: it read as a solid wall of rubble
# (build 172, polish round 2) the Ice River's banks lined with dark snow-capped boulders, as in the
# picture of the wade up the frozen creek
cnt["ice_banks"] = scatter(["Rock_Snow_1", "Rock_Snow_4", "Rock_2", "Rock_3", "Rock_Moss_1"], 14000,
    lambda i, j: mI[j, i] & (DI[j, i] > IHW[j, i] + 0.3) & (DI[j, i] < IHW[j, i] + 9.0) & (trail_dist[j, i] > 3.0) & (slope[j, i] < 40),   # (build 175) off the shelf ice
    (0.9, 2.4), "rock", sink=0.45, min_gap=6.5, area=(-600, -920, -230, -380))
# (build 172, polish round 2) Creek Road as in the pictures: the stream IS the road, so its bed is
# cobbles and slabs to crawl over (the bed stones above keep off any trail, and the creek is one), with
# boulders along the shoulder and autumn brush up the banks under the granite
_cr = RIVER_M & (river_road > 0.5)
_crbed = _cr & (RIVER_D < RIVER_DHW - 0.5)
# (build 174) true cobbles: under 0.4 m, drawn as litter (close up, no shadow): 1,500 of them in view cost
# more in the shadow passes than they showed
cnt["creek_cobbles"] = scatter(["~Rock_Flat_A", "~Rock_Medium_A", "~Rock_Flat_A", "~Rock_Medium_A", "Rock_Flat_A"], 30000,
    lambda i, j: _crbed[j, i] & (nf(i, j, 9.0, 101) > -0.35), (0.3, 0.7), "rock", sink=0.18,
    area=(-345, -240, -30, 270))
cnt["creek_slabs"] = scatter(["Rock_Flat_A", "Rock_Boulder_A", "Rock_3"], 9000,
    lambda i, j: _crbed[j, i] & (nf(i, j, 22.0, 102) > 0.15), (0.9, 1.6), "rock", sink=0.55, min_gap=7.0,
    area=(-345, -240, -30, 270))
cnt["creek_boulders"] = scatter(["Rock_Boulder_A", "Rock_Moss_1", "Rock_3", "Rock_6"], 14000,
    lambda i, j: _cr[j, i] & (RIVER_D[j, i] > RIVER_DHW[j, i] + 0.4) & (RIVER_D[j, i] < RIVER_DHW[j, i] + 6.0), (1.1, 2.6), "rock",   # (build 174) at the bank's foot, off the narrower shoulder
    sink=0.4, min_gap=4.0, area=(-345, -240, -30, 270))
# (build 174, Jesse 20:50Z: "partially submerged boulders for alternate lines") boulders standing out of
# the water down the creek road, a third to two thirds of a metre proud, never closer than 8 m: lines to
# pick between them, or to crawl over one with a wheel
def mid_rocks(key, ok, names, seed, gap=8.0, tries=4000):
    rng_ = np.random.default_rng(seed)
    mj_, mi_ = np.nonzero(ok)
    taken_ = []
    cnt[key] = 0
    for q_ in rng_.permutation(len(mi_))[:tries]:
        x = X0 + mi_[q_] * RES + rng_.uniform(-0.9, 0.9)
        z = X0 + mj_[q_] * RES + rng_.uniform(-0.9, 0.9)
        if any((x - a_) ** 2 + (z - b_) ** 2 < gap * gap for a_, b_ in taken_):
            continue
        nm = names[rng_.integers(len(names))]
        sc_ = rng_.uniform(0.9, 1.5)
        top = float(WATER[mj_[q_], mi_[q_]]) + rng_.uniform(0.3, 0.7)
        yb = min(top - PMETA.get(nm, {"h": 1.2})["h"] * sc_, float(bilinear(H, x, z)) - 0.15)
        rows.append([type_id(nm, "", 1.0), x, yb, z, rng_.uniform(0, 6.283), sc_])
        taken_.append((x, z))
        cnt[key] += 1


mid_rocks("creek_midrocks", _cr & (RIVER_D < RIVER_WHW - 0.7) & (WATER > H + 0.1),
          ["Rock_Boulder_A", "Rock_3", "Rock_6", "Rock_Moss_1"], 1741)
# (build 175) the same in the Ice River (snow-capped) and down the Red Ford's deeper channel (red stone)
mid_rocks("ice_midrocks", ICE_BED & (DI < IW - 0.8) & (WATER > H + 0.1),
          ["Rock_Snow_1", "Rock_Snow_4", "Rock_3", "Rock_Boulder_A"], 1752, gap=12.0)
mid_rocks("ford_midrocks", ford_bed & (RIVER_D < RIVER_WHW - 2.0) & (WATER > H + 0.25),
          ["Rock_Desert_6", "Rock_Desert_2", "Rock_Desert_1"], 1753, gap=11.0)
cnt["creek_brush"] = scatter(["Bush_Dry", "Bush_1", "Plant_2", "Bush_Dry"], 9000,   # cheap bushes (a fern is 1500 triangles)
    lambda i, j: _cr[j, i] & (RIVER_D[j, i] > RIVER_DHW[j, i] + 1.0) & (RIVER_D[j, i] < RIVER_DHW[j, i] + 18.0) & (slope[j, i] < 42),
    (0.8, 1.6), "", area=(-345, -240, -30, 270))
cnt["wet_reeds"] = scatter(["Grass_2", "Grass_Tuft_A", "Grass", "Plant_1"], 60000,   # (build 174) Plant_Leafy_A is 1700 triangles
    lambda i, j: (damp_lo[j, i] > 0.3) & (trail_dist[j, i] > 3.0) & (MAT[j, i] != SNOW), (0.9, 1.6), "")
cnt["trail_brush"] = scatter(["Grass_Tuft_A", "Grass_2", "Grass", "Bush_1", "clump_fern", "Bush_Dry"], 130000,
    lambda i, j: dry_land[j, i] & (trail_dist[j, i] > 2.8) & (trail_dist[j, i] < 9.0) & np.isin(MAT[j, i], [GRASS, MEADOW, FOREST, MUD]) & (slope[j, i] < 30), (1.1, 2.0), "")
cnt["forest_brush"] = scatter(["Bush_1", "Bush_Dry", "clump_fern"], 27000,
    lambda i, j: clear[j, i] & (MAT[j, i] == FOREST) & (slope[j, i] < 34) & (nf(i, j, 26.0, 26) > -0.2), (0.9, 1.6), "")
# -- the mountains round the edge (looks only, mostly out of reach)
cnt["edge_rocks"] = scatter(["Rock_4", "Rock_5", "Rock_Desert_7"], 16000,
    lambda i, j: (ring[j, i] > 0.25) & (ring[j, i] < 0.8) & (slope[j, i] < 45), (2.0, 5.0), "rock", sink=0.8)
cnt["edge_pines"] = scatter(["PineTree_Snow_1", "PineTree_Snow_3"], 12000,
    lambda i, j: (ring[j, i] > 0.2) & (ring[j, i] < 0.7) & (redw[j, i] < 0.4) & (slope[j, i] < 36), (1.0, 1.6), "trunk")
for k, v in cnt.items():
    print("  %-14s %6d" % (k, v))

# the red country keeps to red things: grey and mossy rocks take their red twins, green plants go
_dz = (red > 0.5) & (dist2(*POND) > 95.0) & ~((WATER > -999) & (H < WATER))
_RED = {"Rock_Boulder_A": "Rock_Desert_6", "Rock_Moss_1": "Rock_Desert_1", "Rock_Moss_6": "Rock_Desert_6",
        "Rock_1": "Rock_Desert_1", "Rock_2": "Rock_Desert_2", "Rock_3": "Rock_Desert_2", "Rock_6": "Rock_Desert_6", "Rock_Moss_4": "Rock_Desert_7",
        "Rock_4": "Rock_Desert_7", "Rock_5": "Rock_Desert_7", "Rock_Snow_1": "Rock_Desert_1", "Rock_Snow_4": "Rock_Desert_7"}
_GREEN = ("PineTree_", "BirchTree_1", "BirchTree_Autumn", "clump_fern", "Mushroom", "WoodLog_Moss", "Bush_1", "Fern_A",
          "Plant_Leafy_A", "BushBerries", "Flower", "Clover")
_kept = []
_swap = _drop = 0
for r in rows:
    i = min(N - 1, max(0, int(round((r[1] - X0) / RES)))); j = min(N - 1, max(0, int(round((r[3] - X0) / RES))))
    if _dz[j, i]:
        nm = TYPES[int(r[0])][0]
        if nm.startswith(_GREEN):
            _drop += 1
            continue
        if nm in _RED:
            r = [type_id(_RED[nm], TYPES[int(r[0])][1], 1.0)] + list(r[1:])
            _swap += 1
    _kept.append(r)
rows = _kept
# and the snow keeps to snowy things
_sz = (MAT == SNOW)
_SNOWY = {"PineTree_2": "PineTree_Snow_1", "PineTree_5": "PineTree_Snow_1", "PineTree_3": "PineTree_Snow_3",
          "Rock_2": "Rock_Snow_1", "Rock_3": "Rock_Snow_4", "Rock_Boulder_A": "Rock_Snow_4", "Rock_Moss_1": "Rock_Snow_1"}
_kept = []
for r in rows:
    i = min(N - 1, max(0, int(round((r[1] - X0) / RES)))); j = min(N - 1, max(0, int(round((r[3] - X0) / RES))))
    nm = TYPES[int(r[0])][0]
    if _sz[j, i]:
        if nm.startswith(("Bush_1", "clump_fern", "Flower", "Clover", "Plant_Leafy", "Grass_Patch", "Mushroom", "BirchTree_1")):
            continue
        if nm in _SNOWY:
            r = [type_id(_SNOWY[nm], TYPES[int(r[0])][1], 1.0)] + list(r[1:])
    _kept.append(r)
rows = _kept
print("  red tidy: %d rocks made red, %d green plants out; %d rows" % (_swap, _drop, len(rows)))

# ------------------------------------------------------------------- hoodoos (built in the park)
# [x, y, z, height, radius, variant, yaw]: columns of soft rock in bands under a hard cap, on the
# plateau in clusters, along its steps, on Spire Butte and at the slot canyon's rim
print("hoodoos")
hoodoos = []


def _hoodoo_ok(x, z, gap):
    return all(math.hypot(x - h[0], z - h[2]) > gap for h in hoodoos)


hrng = np.random.default_rng(167)
field = ss(0.05, 0.3, fbm(X, Z, 110.0, 3, 46))
_hcov = slab_cover(2.5) > -1e8   # (build 177) not on a ledge
for _ in range(9000):
    x = hrng.uniform(320.0, 880.0)
    z = hrng.uniform(120.0, 800.0)
    i = int(round((x - X0) / RES)); j = int(round((z - X0) / RES))
    if not (se[j, i] > 0.7 and slope[j, i] < 16 and trail_dist[j, i] > 9.0 and dry_land[j, i] and ring[j, i] < 0.3) or _hcov[j, i]:
        continue
    want = field[j, i] * 0.9 + (0.25 if slope[j, i] > 8 else 0.0)
    if hrng.random() > want * 0.5:
        continue
    if not _hoodoo_ok(x, z, 6.5):
        continue
    hh = hrng.uniform(4.0, 9.0) * (1.6 if hrng.random() < 0.18 else 1.0)
    hoodoos.append([x, float(bilinear(H, x, z)) - 0.6, z, hh, hrng.uniform(1.2, 2.4), int(hrng.integers(4)), hrng.uniform(0, 6.283)])
    if len(hoodoos) >= 170:
        break
# the spire on Spire Butte (the picture's tall stack over the water) and two beside it
bx, bz = BUTTES[0][0], BUTTES[0][1]
for (dx, dz, hh, rr) in ((6.0, -4.0, 17.0, 3.2), (-9.0, 8.0, 9.0, 2.2), (12.0, 12.0, 6.5, 1.8)):
    x, z = bx + dx, bz + dz
    hoodoos.append([x, float(bilinear(H, x, z)) - 0.5, z, hh, rr, 0, hrng.uniform(0, 6.283)])
# a few at the slot canyon's rim
for k in range(8, len(CP) - 8, 22):
    t = CP[min(k + 1, len(CP) - 1)] - CP[k]
    t /= np.linalg.norm(t)
    nrm = np.array([-t[1], t[0]]) * (1 if (k // 22) % 2 == 0 else -1)
    x, z = CP[k] + nrm * hrng.uniform(17.0, 24.0)
    i = int(round((x - X0) / RES)); j = int(round((z - X0) / RES))
    if slope[j, i] < 18 and _hoodoo_ok(x, z, 6.0) and trail_dist[j, i] > 8.0:
        hoodoos.append([float(x), float(bilinear(H, x, z)) - 0.5, float(z), hrng.uniform(4.0, 8.0), hrng.uniform(1.3, 2.0), int(hrng.integers(4)), hrng.uniform(0, 6.283)])
# a low mound of rubble at each foot, and no plants or rocks inside one
hmask = np.zeros((N, N), dtype=bool)
for hdo in hoodoos:
    x, y, z, hh, rr = hdo[:5]
    g = np.exp(-(dist2(x, z) / (rr * 2.4)) ** 2)
    if se[int(round((z - X0) / RES)), int(round((x - X0) / RES))] > 0.5:
        # (build 177) on the plateau the rubble at a hoodoo's foot lies in flat steps, not a round mound
        H += ledges(g * 1.3, 0.42, 0.84)
    else:
        H += g * 0.9
    hdo[1] = float(bilinear(H, x, z)) - 0.5
    hmask |= dist2(x, z) < rr * 1.6 + 0.8
rows = [r for r in rows if not hmask[min(N - 1, max(0, int(round((r[3] - X0) / RES)))), min(N - 1, max(0, int(round((r[1] - X0) / RES))))]]
MAT[hmask] = REDROCK
print("  %d hoodoos" % len(hoodoos))

# ------------------------------------------------------------- telephone poles (built in the park)
# lines of poles beside the north road from the camp up to the snow, and along the creek road's rim
print("poles")
poles = []


def pole_line(P, off, gap, s0=0.0, s1=1e9, min_td=3.0, max_sl=34.0):
    out = []
    d = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    for sd in np.arange(max(s0, 20.0), min(s1, d[-1] - 10.0), gap):
        k = int(np.searchsorted(d, sd))
        k = min(max(k, 1), len(P) - 2)
        t = P[k + 1] - P[k - 1]
        t /= np.linalg.norm(t)
        p = P[k] + np.array([-t[1], t[0]]) * off
        i = int(round((p[0] - X0) / RES)); j = int(round((p[1] - X0) / RES))
        if WATER[j, i] > H[j, i] - 0.3 or slope[j, i] > max_sl or trail_dist[j, i] < min_td or hmask[j, i] or OB178_KEEP[j, i]:
            if out:
                poles.append(out)
            out = []
            continue
        out.append([float(p[0]), float(bilinear(H, p[0], p[1])), float(p[1])])
    if len(out) > 1:
        poles.append(out)


pole_line(trail_pts["north_road"][0], 6.8, 40.0)
pole_line(trail_pts["camp_creek"][0], -6.5, 40.0)
pole_line(trail_pts["logging"][0], 7.0, 42.0)
# along the creek road the poles stand on its dry shoulder, as in the picture
_rp = RIVER_P[: k_mouth + 1]
pole_line(_rp, -8.2, 40.0, 60.0, s_mouth - 10.0, min_td=0.0, max_sl=40.0)
poles = [ln for ln in poles if len(ln) > 1]
# keep plants off each pole
pmask = np.zeros((N, N), dtype=bool)
for ln in poles:
    for x, y, z in ln:
        pmask |= dist2(x, z) < 2.0
rows = [r for r in rows if not pmask[min(N - 1, max(0, int(round((r[3] - X0) / RES)))), min(N - 1, max(0, int(round((r[1] - X0) / RES))))]]
print("  %d lines, %d poles" % (len(poles), sum(len(l) for l in poles)))

# (build 179) the narrowed trails' shoulders back to the land's ground (where nothing since has changed them)
_t9cur = MAT[_t9band]
MAT[_t9band] = np.where(_t9cur == _t9sw_old, _t9sw_new, _t9cur)
# the slopes again, now that the hoodoos' feet are in
gz, gx = np.gradient(H, RES)
slope = np.degrees(np.arctan(np.sqrt(gx * gx + gz * gz)))
surf_fill((lower <= 0.05) & (lower_snow <= 0.05))
SURF[creek_bed & (WATER > H + 0.05)] = 9   # (build 174) wet creek rock, again after the refill
SURF[ICE_BED & (WATER > H + 0.05)] = 9
SURF[ICE_SHELF & ~(WATER > H + 0.05)] = 10
# (179 merge, whole-map drive) on the narrowed lanes and the trails, no mud (5) on grades over 10 degrees:
# a 4LO truck stalled twice on the north road's climbs on muddy patches; steep track drains to firm dirt
_t9stp = (((T179_OK > 0.3) & (np.abs(T179_U) < T179_LW + 0.8)) | (trail_dist < 3.0)) & (SURF == 5) & (slope > 10.0) & ~(WATER > H - 0.2)
SURF[_t9stp] = 4
print("  %d steep mud samples on the trails made firm" % int(_t9stp.sum()))
# (build 176) the snow trails' two kinds of snow: a packed lane (7) down the middle, firm and quicker;
# the drift banks and everything off the lane deep snow (8), which sinks and drags; on the icy stretches
# the lane glazed in streaks (10, ice)
SNOW_LANE = np.zeros((N, N), dtype=bool)
SNOW_ICE = np.zeros((N, N), dtype=bool)
SNOW_LANE_C = np.zeros((N, N), dtype=bool)
_snz = np.zeros((N, N), dtype=bool)
for _nm, B in SNOWB.items():
    m_, D_, K_, u_ = B["field"]
    _snz |= m_
    _inl = m_ & (D_ < B["t0"][(u_ < 0).astype(int), K_] + 0.15)
    SNOW_LANE |= _inl
    SNOW_LANE_C |= m_ & (D_ < B["t0"][(u_ < 0).astype(int), K_] + 0.75)
    _stk = NOISES[4](K_ / 7.0, u_ / 0.8 + 3.3) > -0.25
    SNOW_ICE |= _inl & B["ice"][K_] & (D_ < 1.9) & _stk
_snz &= (MAT == SNOW) & ~_ice_zone & ~(WATER > H - 0.3)
SNOW_LANE &= _snz
SNOW_LANE_C &= _snz
SNOW_ICE &= _snz
SURF[_snz & ~SNOW_LANE] = 8
SURF[SNOW_LANE] = 7
SURF[SNOW_ICE] = 10
print("  snow trails: %.0f m2 packed lane, %.0f m2 ice" % (SNOW_LANE.sum() * RES * RES, SNOW_ICE.sum() * RES * RES))
# (build 178) the mud pit's bowl is deep mud again after the refill; nothing scattered (rocks, trees,
# logs, brush) stands in the junction obstacles or on their ways round: low grass and loose litter stay
SURF[OB178_DEEP] = 6
_kept = []
for r in rows:
    i = min(N - 1, max(0, int(round((r[1] - X0) / RES)))); j = min(N - 1, max(0, int(round((r[3] - X0) / RES))))
    if OB178_KEEP[j, i] and TYPES[int(r[0])][1] in SOLID + ("brush",):
        continue
    _kept.append(r)
print("  build 178: %d scattered props out of the junction obstacles" % (len(rows) - len(_kept)))
rows = _kept

# ---------------------------------------------------------------------------------- places, areas
def ground(x, z):
    return float(bilinear(H, x, z))


def pose(x, z, toward, high=False, mats=None, reach=25, flat=9.0):
    # the nearest flat, dry spot within reach (the highest one, for a lookout); `mats` keeps it on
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
    else:
        print("  !! no flat spot near %.0f %.0f" % (x, z))
    f = np.array(toward, dtype=float) - np.array([x, z], dtype=float)
    f /= np.linalg.norm(f)
    return {"p": [x, ground(x, z), z], "f": [float(f[0]), float(f[1])]}


# (build 170) nothing grows or lies on the rock ledges or on the stair lines (the ledges are drawn by
# the park); the ground under the slabs is now final, so their depths are set from it
_cov = slab_cover(1.2) > -1e8
_drop_ = _cov | stair_mask
rows = [r for r in rows if not _drop_[int(round((r[3] - X0) / RES)), int(round((r[1] - X0) / RES))]]
# (build 177) jagged red boulders framing Mesa Steps' stair lines and shelves: standing just off each
# line's edge on alternating sides, some pinching in over the edge, a big pile where a line meets the
# top, and blocks across the face's foot between the lines' mouths so the way up is by a line
_brng = np.random.default_rng(1771)
_bnames = ("Rock_Desert_1", "Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_7")
_bcov = slab_cover(0.6) > -1e8
_nb = 0


def _boulder(x, z, sc, pinch=False):
    global _nb
    i = int(round((x - X0) / RES)); j = int(round((z - X0) / RES))
    if not (0 <= i < N and 0 <= j < N) or WATER[j, i] > H[j, i] - 0.3:
        return
    if not pinch and (_bcov[j, i] or mesa_mask[j, i]):
        return
    t = type_id(_bnames[_brng.integers(len(_bnames))], "", 1.0)
    rows.append([t, x, float(bilinear(H, x, z)) - 0.25 * sc, z, _brng.uniform(0, 6.283), sc])
    _nb += 1


for _nm, _w in (("easy", 8.0), ("medium", 6.5), ("hard", 6.0), ("shelf", 3.6), ("spiral", 3.8)):
    _P = MESA_LINES[_nm][0]
    _shelf = _nm in ("shelf", "spiral")
    _side = 1.0
    for _k in range(6, len(_P) - 3, int(_brng.integers(5, 9)) if not _shelf else 7):
        _t = _P[min(_k + 1, len(_P) - 1)] - _P[_k - 1]
        _t = _t / np.linalg.norm(_t)
        _nrm = np.array([-_t[1], _t[0]])
        _side = -_side if not _shelf else 1.0     # a shelf's rocks stand against its wall (the +x side of travel)
        _pin = (not _shelf) and _brng.random() < 0.22
        _off = _w * 0.5 + (-0.55 if _pin else _brng.uniform(0.9, 2.6))
        if _shelf:
            _off = _w * 0.5 + _brng.uniform(0.3, 1.0)
        _x, _z = _P[_k] + _nrm * _side * _off + _t * _brng.uniform(-1.5, 1.5)
        _boulder(float(_x), float(_z), _brng.uniform(1.0, 1.7) if not _pin else _brng.uniform(0.8, 1.1), pinch=_pin or _shelf)
        if not _shelf and _brng.random() < 0.45:   # a smaller one beside it: the frame reads as broken rock
            _x2, _z2 = _P[_k] + _nrm * _side * (_off + _brng.uniform(1.6, 2.8)) + _t * _brng.uniform(-2.0, 2.0)
            _boulder(float(_x2), float(_z2), _brng.uniform(0.6, 1.0))
    # a pile where the line meets the top, either side of its mouth (well clear of the way out)
    _e, _d = _P[-1], (_P[-1] - _P[-6]) / np.linalg.norm(_P[-1] - _P[-6])
    _nrm = np.array([-_d[1], _d[0]])
    for _sd in (-1.0, 1.0):
        for _q in range(3):
            _x, _z = _e + _nrm * _sd * (_w * 0.5 + 2.6 + _q * 1.8) - _d * _brng.uniform(0.0, 4.0)
            _boulder(float(_x), float(_z), _brng.uniform(1.1, 1.9))
# blocks along the face's foot between the lines' mouths (the way up is by a line)
for _z in np.arange(300.0, 560.0, 5.5):
    _x = 309.0 + 0.11 * (_z - 424.0) * (1 if _z > 424 else 0) + _brng.uniform(-2.0, 2.0)
    if np.min(np.hypot(ALL_TRAIL[:, 0] - _x, ALL_TRAIL[:, 1] - _z)) < 9.0:
        continue
    if any(np.min(np.hypot(v[0][:, 0] - _x, v[0][:, 1] - _z)) < 7.5 for v in MESA_LINES.values()):
        continue
    _boulder(float(_x), float(_z), _brng.uniform(1.3, 2.2))
print("  mesa boulders: %d" % _nb)
for k in range(len(SLAB_A)):
    x, yt, z, yaw, rx, rz, dep, sq = SLAB_A[k]
    if slab_kind[k] in ("stair", "easy", "medium", "hard", "pour"):
        continue
    gmin, _ = slab_ground(x, z, yaw, rx, rz)
    if slab_kind[k] in ("field", "m_field") or (slab_kind[k] == "stack" and dep > 1.5):
        SLAB_A[k, 6] = max(dep, yt - gmin + 0.6)
prop_near = hmask.copy() | _cov | OB178_KEEP   # (build 178) no place in an obstacle
for t, x, y, z, yaw, sc in rows:
    if TYPES[int(t)][1] in SOLID:
        i = int((x - X0) / RES)
        j = int((z - X0) / RES)
        prop_near[max(0, j - 3):j + 4, max(0, i - 3):i + 4] = True
# the lookout: the highest flat, dry, open spot near the end of Snow Ridge that a crawler can reach
from scipy.ndimage import label as _label, maximum_filter as _mxf
_mu = np.array([1.0, 1.0, 0.94, 0.82, 0.95, 0.80, 0.76, 0.74, 0.70, 0.85, 0.45])[np.clip(SURF, 0, 10)]
_seq = np.degrees(np.arctan(np.tan(np.radians(np.minimum(slope, 89.0))) / _mu))
_lab, _ = _label((_seq < 33.0) & (WATER < -999) & (ring < 0.3))
_home = _lab == _lab[int(round((CAMP[1] - X0) / RES)), int(round((CAMP[0] - X0) / RES))]
cand = (_mxf(slope, size=3) < 14.0) & _home & (ring < 0.15) & (dist2(185.0, -782.0) < 90.0) & (WATER < -999) & ~prop_near
jj, ii = np.nonzero(cand)
if len(ii):
    kbest = int(np.argmax(H[jj, ii]))
    LOOKOUT = (float(X0 + ii[kbest] * RES), float(X0 + jj[kbest] * RES))
else:
    LOOKOUT = (185.0, -782.0)
_mp, _ = trail_pts["mesa_climb"]
_mf = _mp[6] - _mp[0]
_mf = _mf / np.linalg.norm(_mf)
PLACES = {
    "camp": pose(CAMP[0], CAMP[1], (CAMP[0] - 60.0, CAMP[1] - 20.0)),
    "bowl": pose(-366.0, -735.0, SB, reach=20),
    "ridge": pose(183.0, -781.0, (300.0, -860.0), flat=14.0, reach=8),
    "ice": pose(-276.0, -612.0, (-290.0, -642.0), reach=0, flat=99.0),   # (build 172) in the shallow river itself, facing up the wade (Jesse's picture)
    "lake": pose(-360.0, -318.0, LAKE, reach=15),
    "granite": pose(-712.0, -505.0, (-600.0, -400.0), reach=14, flat=12.0),
    "falls": pose(float(FALLS_VIEW[0]), float(FALLS_VIEW[1]), LIP, reach=4, flat=12.0),
    "creek": pose(-262.0, 14.0, (-240.0, 80.0), reach=12, flat=12.0),
    "mudwood": pose(352.0, -82.0, (440.0, -140.0), reach=10),
    "logging": pose(522.0, -236.0, (600.0, -332.0), reach=10),
    "bog": pose(492.0, 6.0, BOG, reach=12),
    "ford": pose(43.0, 353.0, (45.0, 450.0), reach=10),   # (build 174) on the ford's bank, looking down the wade
    "butte": pose(130.0, 466.0, BUTTES[0][:2], reach=14, flat=11.0),
    "slot": pose(26.0, 513.0, (-21.0, 511.0), reach=4, flat=12.0),   # (build 174) inside the slot, looking down it
    "pond": pose(-352.0, 588.0, POND, reach=12),
    "mesa": pose(MS_PLACE[0], MS_PLACE[1], (340.0, 418.0), reach=4, flat=10.0),   # (build 177) at the face's foot, the hard line ahead
    "hoodoos": pose(452.0, 522.0, (404.0, 568.0), reach=12),
    "shallows": pose(300.0, 760.0, SHALLOWS, reach=20, flat=11.0),
    "slickrock": pose(-552.0, 240.0, (-640.0, 300.0), reach=10, flat=10.0),
    "redwall": pose(-486.0, 708.0, (-560.0, 690.0), reach=8, flat=10.0),
}
# (build 178) the junction obstacles, each from a spot 30-odd m short of it on a track in, facing it
_obp = trail_pts["north_road"][0]
_kq = int(np.argmin(np.hypot(_obp[:, 0] - OB178["berm"]["c"][0], _obp[:, 1] - OB178["berm"]["c"][1])))
PLACES["berm"] = pose(float(_obp[_kq - 16, 0]), float(_obp[_kq - 16, 1]), OB178["berm"]["c"], reach=5)
_obp = trail_pts["camp_creek"][0]
_kq = int(np.argmin(np.hypot(_obp[:, 0] - OB178["bridge"]["c"][0], _obp[:, 1] - OB178["bridge"]["c"][1])))
PLACES["bridge"] = pose(float(_obp[_kq - 12, 0]), float(_obp[_kq - 12, 1]), OB178["bridge"]["c"], reach=4)
_obp = trail_pts["west"][0]
_kq = int(np.argmin(np.abs(np.hypot(_obp[:, 0] - OB178["garden"]["c"][0], _obp[:, 1] - OB178["garden"]["c"][1]) - 33.0) + (_obp[:, 1] > OB178["garden"]["c"][1]) * 1e3))
PLACES["garden"] = pose(float(_obp[_kq, 0]), float(_obp[_kq, 1]), OB178["garden"]["c"], reach=5)
_obp = trail_pts["mud_loop"][0]
_kq = int(np.argmin(np.hypot(_obp[:, 0] - OB178["pit"]["c"][0], _obp[:, 1] - OB178["pit"]["c"][1])))
PLACES["pit"] = pose(float(_obp[_kq - 16, 0]), float(_obp[_kq - 16, 1]), OB178["pit"]["c"], reach=5)
for k in ("berm", "bridge", "garden", "pit"):
    v = PLACES[k]
    print("  place %-8s %7.1f %7.1f y %6.1f (build 178)" % (k, v["p"][0], v["p"][2], v["p"][1]))
_pp = np.array([[v["p"][0], v["p"][2]] for v in PLACES.values()])
rows = [r for r in rows if np.min(np.hypot(_pp[:, 0] - r[1], _pp[:, 1] - r[3])) > 16.0]
# (build 178) and the obstacles' own boulders and logs
for _nm, _x, _y, _z, _yaw, _sc in OB178_ROWS:
    rows.append([type_id(_nm, "", 1.0), _x, _y, _z, _yaw, _sc])
# (build 179) the narrowed trails' lanes: scattered stuff kept off them, brush and grass lining them, and
# crawl obstacles in them. After the places (so no start moves) and their 16 m clear-out.
#  - off the lane: a solid prop whose foot (meta "trunk" x scale; a log half its length) reaches inside
#    lw + 0.25, and any plant standing inside lw + 0.15 (loose "~" litter stays)
#  - lining it: grass, tufts and the odd bush on the shoulders, lw + 0.5 to lw + 3.1 out, by biome
#  - obstacles every 40 to 90 m where the narrowing is full (so 26 m or more from a junction or line,
#    32 m from a start; also 22 m from every final start, out of water, ruts and the junction obstacles):
#    boulder (one or two staggered, 0.3 to 0.6 m proud near a wheel line, u 0.55 to 1.05 m), roots (a
#    tree on the shoulder with three thin logs, 0.36 to 0.44, about 0.15 m proud, fanned across the lane),
#    log (WoodLog_Moss 0.82 to 0.94 across, slanted up to 0.45 rad, its top 0.28 to 0.4 m over the lowest
#    ground under it) and pinch (two big rocks, or a rock and a tree, leaving about 3 m between them);
#    logs and roots only where the camber is under 5 degrees, none of either in the red country
_t9rng = np.random.default_rng(1790)
_PM9 = PMETA
_t9n = {"lane_cleared": 0, "lane_plants": 0, "lining": 0, "lining_rocks": 0, "boulder": 0, "roots": 0, "log": 0, "pinch": 0}
_t9kept = []
for r in rows:
    _x, _z = r[1], r[3]
    _ri = min(N - 1, max(0, int(round((_x - X0) / RES))))
    _rj = min(N - 1, max(0, int(round((_z - X0) / RES))))
    if T179_OK[_rj, _ri] > 0.3:
        _nm_r, _kd = TYPES[int(r[0])][0], TYPES[int(r[0])][1]
        _au = abs(float(bilinear(T179_U, _x, _z)))
        _lwr = float(T179_LW[_rj, _ri])
        if _kd in SOLID:
            _foot = (2.3 if _kd == "log" else (0.35 if _kd == "trunk" else _PM9.get(_nm_r.lstrip("~"), {"trunk": 0.7})["trunk"])) * r[5]
            if _au - _foot < _lwr + 0.25:
                _t9n["lane_cleared"] += 1
                continue
        elif not _nm_r.startswith("~") and _au < _lwr + 0.15:
            _t9n["lane_plants"] += 1
            continue
    _t9kept.append(r)
rows = _t9kept


def _t9biome(x, z):
    if float(bilinear(red, x, z)) > 0.45 or float(bilinear(rockd, x, z)) > 0.5 or float(bilinear(MESA_ZONE.astype(float), x, z)) > 0.5:
        return "red"
    return "granite" if float(bilinear(gran, x, z)) > 0.45 else "green"


_T9LINE = {"green": ["Grass_2", "Grass_Tuft_A", "Grass", "Grass_2", "clump_fern", "Bush_1", "Grass_Short", "Fern_A"],
           "granite": ["Grass", "Grass_Tuft_A", "Grass_Short", "Bush_1", "Grass_2"],
           "red": ["Grass", "Grass_2", "Bush_Dry", "Grass_Short", "Grass"]}
for _nm, Td in T179_DATA.items():
    _P, _nr, _ok, _lw = Td["P"], Td["nr"], Td["ok"], Td["lw"]
    for _k in range(0, len(_P), 2):
        if _ok[_k] < 0.6:
            continue
        # (busy views: Reed Pond drew 1.48M triangles before this build, so the lining is thin within 150 m of it)
        _lp9 = 0.25 if math.hypot(_P[_k, 0] - POND[0], _P[_k, 1] - POND[1]) < 150.0 else 0.55
        for _sd in (-1.0, 1.0):
            if _t9rng.random() > _lp9:
                continue
            _u = _sd * (_lw[_k] + 0.5 + _t9rng.uniform(0.0, 2.6))
            _tg9 = np.array([_nr[_k, 1], -_nr[_k, 0]])
            _x, _z = _P[_k] + _nr[_k] * _u + _tg9 * _t9rng.uniform(-0.9, 0.9)   # jittered along the lane, never into it
            _ri, _rj = int(round((_x - X0) / RES)), int(round((_z - X0) / RES))
            if WATER[_rj, _ri] > H[_rj, _ri] - 0.3 or slope[_rj, _ri] > 34.0 or OB178_KEEP[_rj, _ri] or T179_OK[_rj, _ri] < 0.5:
                continue
            if np.min(np.hypot(_pp[:, 0] - _x, _pp[:, 1] - _z)) < 16.0:   # the places' own clear ring
                continue
            if abs(float(bilinear(T179_U, _x, _z))) < T179_LW[_rj, _ri] + 0.4:   # off the lane (inside a bend too)
                continue
            _bm = _t9biome(_x, _z)
            if _bm == "red" and MAT[_rj, _ri] == REDROCK and _t9rng.random() < 0.6:
                continue
            if abs(_u) > _lw[_k] + 1.2 and _t9rng.random() < 0.12:   # now and then a stone on the shoulder
                _pn = ("Rock_Desert_2", "Rock_Desert_6") if _bm == "red" else ("Rock_Medium_A", "Rock_Flat_A", "Rock_2")
                _pn = _pn[int(_t9rng.integers(len(_pn)))]
                _sc = float(_t9rng.choice([0.4, 0.6])) if _pn.startswith(("Rock_Desert", "Rock_2")) else float(_t9rng.choice([0.8, 1.0, 1.2]))
                rows.append([type_id(_pn, "", 1.0), float(_x), float(bilinear(H, _x, _z)) - 0.25 * _sc, float(_z), _t9rng.uniform(0, 6.283), _sc])
                _t9n["lining_rocks"] += 1
                continue
            _pn = _T9LINE[_bm][int(_t9rng.integers(len(_T9LINE[_bm])))]
            rows.append([type_id(_pn, "", 1.0), float(_x), float(bilinear(H, _x, _z)), float(_z), _t9rng.uniform(0, 6.283),
                         _t9rng.uniform(0.9, 1.5) if not _pn.startswith("Bush") else _t9rng.uniform(0.55, 0.85)])
            _t9n["lining"] += 1
_T9ROCK = {"green": ["Rock_2", "Rock_3", "Rock_Moss_1", "Rock_Boulder_A"], "granite": ["Rock_2", "Rock_3", "Rock_6", "Rock_Boulder_A"],
           "red": ["Rock_Desert_2", "Rock_Desert_6", "Rock_Desert_1"]}
_T9BIG = {"green": ["Rock_Boulder_A", "Rock_3", "Rock_Moss_1"], "granite": ["Rock_Boulder_A", "Rock_6", "Rock_3"],
          "red": ["Rock_Desert_6", "Rock_Desert_7", "Rock_Desert_1"]}
_T9TREE = {"green": ["BirchTree_1", "CommonTree_1", "PineTree_3"], "granite": ["PineTree_2", "PineTree_3"], "red": ["CommonTree_Dead_3"]}
_t9log = type_id("WoodLog_Moss", "", 1.0)
_t9spots = []   # (trail, kind, x, z) for the log


def _t9rock(nm, x, z, sc, proud):
    h = _PM9.get(nm, {"h": 1.2})["h"] * sc
    proud = min(proud, h * 0.85)
    rows.append([type_id(nm, "", 1.0), float(x), float(bilinear(H, x, z)) - (h - proud), float(z), _t9rng.uniform(0, 6.283), float(sc)])


def _t9clear(x, z, r):
    """Dry ground, no ruts, not in a junction obstacle, 22 m from every start."""
    i0, i1 = int((x - r - X0) / RES), int((x + r - X0) / RES) + 1
    j0, j1 = int((z - r - X0) / RES), int((z + r - X0) / RES) + 1
    if (WATER[j0:j1, i0:i1] > H[j0:j1, i0:i1] - 0.4).any() or (lower[j0:j1, i0:i1] > 0.05).any() or OB178_KEEP[j0:j1, i0:i1].any():
        return False
    return np.min(np.hypot(_pp[:, 0] - x, _pp[:, 1] - z)) > 22.0


_t9rng = np.random.default_rng(1792)   # the obstacles' own dice (the lining's don't move them)
for _nm, Td in T179_DATA.items():
    _P, _nr, _ok, _lw, _th = Td["P"], Td["nr"], Td["ok"], Td["lw"], Td["th"]
    _L = len(_P)
    _bag = []
    _k = int(_t9rng.integers(20, 45))
    while _k < _L - 15:
        _x0, _z0 = _P[_k]
        if _ok[max(0, _k - 4):_k + 5].min() < 0.97 or not _t9clear(_x0, _z0, 7.0):
            _k += 4
            continue
        _bm = _t9biome(_x0, _z0)
        if not _bag:
            _bag = ["boulder", "pinch", "boulder", "log", "pinch", "boulder"] if _bm == "red" else ["boulder", "roots", "log", "pinch", "boulder", "log", "pinch", "roots"]
            _t9rng.shuffle(_bag)
        # the next kind in the bag that suits the spot (logs and roots want the lane nearly level across)
        _okk = [q for q in range(len(_bag)) if not (_bag[q] in ("log", "roots") and (abs(math.degrees(_th[_k])) > 5.0 or _bm == "red" and _bag[q] == "roots"))]
        _kind = _bag.pop(_okk[-1]) if _okk else ("boulder" if _t9rng.random() < 0.5 else "pinch")
        _n, _tg = _nr[_k], _P[min(_k + 1, _L - 1)] - _P[max(_k - 1, 0)]
        _tg = _tg / np.linalg.norm(_tg)
        _sd = float(_t9rng.choice([-1.0, 1.0]))
        if _kind == "boulder":
            _u = _sd * _t9rng.uniform(0.55, 1.05)
            _rn = _T9ROCK[_bm][int(_t9rng.integers(len(_T9ROCK[_bm])))]
            _t9rock(_rn, *(_P[_k] + _n * _u), float(_t9rng.choice([1.0, 1.2])), _t9rng.uniform(0.3, 0.6))
            if _t9rng.random() < 0.5:   # a second on the other wheel line a few metres on: the truck rocks across
                _u2 = -_sd * _t9rng.uniform(0.55, 1.0)
                _rn = _T9ROCK[_bm][int(_t9rng.integers(len(_T9ROCK[_bm])))]
                _t9rock(_rn, *(_P[_k] + _n * _u2 + _tg * _t9rng.uniform(2.5, 3.5)), 1.0, _t9rng.uniform(0.3, 0.5))
        elif _kind == "roots":
            _ut = _sd * (_lw[_k] + 1.7 + _t9rng.uniform(0.0, 0.6))
            _tx, _tz = _P[_k] + _n * _ut
            rows.append([type_id(_T9TREE[_bm][int(_t9rng.integers(len(_T9TREE[_bm])))], "trunk", 1.0), float(_tx),
                         float(bilinear(H, _tx, _tz)) - 0.2, float(_tz), _t9rng.uniform(0, 6.283), _t9rng.uniform(0.9, 1.2)])
            for _a in (-0.45, 0.0, 0.4):
                _ang = math.atan2(-_n[0] * _sd, -_n[1] * _sd) + _a + _t9rng.uniform(-0.12, 0.12)
                _ln = _t9rng.uniform(2.2, 3.2) * (1.0 if _a == 0.0 else 0.8)
                _rx, _rz = _tx + math.sin(_ang) * _ln, _tz + math.cos(_ang) * _ln
                _sc = _t9rng.uniform(0.36, 0.44)
                rows.append([_t9log, float(_rx), float(bilinear(H, _rx, _rz)) - _sc + _t9rng.uniform(0.13, 0.2), float(_rz), _ang, _sc])
        elif _kind == "log":
            _yaw = math.atan2(_n[0], _n[1]) + _t9rng.uniform(-0.45, 0.45)
            _sc = _t9rng.uniform(0.82, 0.94)
            _ax = np.array([math.sin(_yaw), math.cos(_yaw)])
            _cx, _cz = _P[_k] + _n * _t9rng.uniform(-0.3, 0.3)
            _gl = min(float(bilinear(H, _cx + _ax[0] * q, _cz + _ax[1] * q)) for q in np.linspace(-2.0 * _sc, 2.0 * _sc, 7))
            rows.append([_t9log, float(_cx), _gl - _sc + _t9rng.uniform(0.28, 0.4), float(_cz), _yaw, _sc])
        else:   # pinch: about 3 m between two big rocks (or a rock and a tree)
            _gap = _t9rng.uniform(1.45, 1.6)
            for _s2 in (-1.0, 1.0):
                _along = _tg * (_t9rng.uniform(0.0, 1.5) if _s2 > 0 else 0.0)
                if _s2 == _sd and _bm != "red" and _t9rng.random() < 0.35:
                    _tx, _tz = _P[_k] + _n * _s2 * (_gap + 0.35) + _along
                    rows.append([type_id(_T9TREE[_bm][int(_t9rng.integers(len(_T9TREE[_bm])))], "trunk", 1.0), float(_tx),
                                 float(bilinear(H, _tx, _tz)) - 0.2, float(_tz), _t9rng.uniform(0, 6.283), _t9rng.uniform(1.0, 1.25)])
                else:
                    _rn = _T9BIG[_bm][int(_t9rng.integers(len(_T9BIG[_bm])))]
                    _sc = float(_t9rng.choice([1.4, 1.6]))
                    _rr = _PM9.get(_rn, {"trunk": 0.7})["trunk"] * _sc
                    _t9rock(_rn, *(_P[_k] + _n * _s2 * (_gap + _rr) + _along), _sc, _t9rng.uniform(0.75, 1.1))
        _t9n[_kind] += 1
        _t9spots.append((_nm, _kind, float(_x0), float(_z0)))
        _k += int(_t9rng.integers(40, 91))
print("  build 179: %s" % ", ".join("%s %d" % kv for kv in _t9n.items()))
for _nm in T179_DATA:
    print("  build 179 %-12s %s" % (_nm, " ".join("%s@%.0f,%.0f" % (k_, x_, z_) for n_, k_, x_, z_ in _t9spots if n_ == _nm)))
hoodoos = [h for h in hoodoos if np.min(np.hypot(_pp[:, 0] - h[0], _pp[:, 1] - h[2])) > 18.0]
for k, v in PLACES.items():
    i = int((v["p"][0] - X0) / RES)
    j = int((v["p"][2] - X0) / RES)
    wet = WATER[j, i] > H[j, i]
    print("  place %-8s %7.1f %7.1f y %6.1f slope %4.1f %s" % (k, v["p"][0], v["p"][2], v["p"][1], slope[j, i], "WET" if wet else ""))

# areas on a 64 m grid for the HUD's place name
AREA_NAMES = ["Camp Meadow", "Snow Bowl", "Snow Ridge", "Snowline", "Ice River", "Granite Lake", "Granite Heights",
              "Creek Road", "Mudwood", "Red Ford", "Spire Butte", "Slot Canyon", "Reed Pond", "Hoodoo Plateau",
              "Mesa Steps", "Pine Flats", "Edge Range", "Red Bench", "Granite Falls", "Red Shallows",
              "Slickrock Desert", "Redwall Canyon", "Berm Climb", "Log Bridge", "Rock Garden", "Mud Pit"]
AG = 32
ax = X0 + (np.arange(AG) + 0.5) * 64.0
AX, AZ = np.meshgrid(ax, ax)


def at(F, x, z):
    return bilinear(F, x, z)


def near_line(Pl, x, z, step=6):
    Q = Pl[::step]
    return np.min(np.hypot(x[..., None] - Q[None, None, :, 0], z[..., None] - Q[None, None, :, 1]), -1)


area = np.zeros((AG, AG), dtype=int)
area[at(north, AX, AZ) > 0.5] = 3
area[at(pinef, AX, AZ) > 0.5] = 15
area[at(gran, AX, AZ) > 0.5] = 6
area[at(east, AX, AZ) > 0.5] = 8
area[at(south, AX, AZ) > 0.5] = 9
area[at(bench, AX, AZ) > 0.5] = 17
area[at(se, AX, AZ) > 0.5] = 13
area[np.hypot(AX - SB[0], AZ - SB[1]) < 230] = 1
area[near_line(RP, AX, AZ, 4) < 110] = 2
area[near_line(ICE_P, AX, AZ) < 60] = 4
area[np.hypot(AX - LAKE[0], AZ - LAKE[1]) < LAKE_R + 60] = 5
area[near_line(RIVER_P[:k_mouth], AX, AZ) < 60] = 7
area[np.hypot(AX - POOL[0], AZ - POOL[1]) < 70] = 18
area[near_line(RIVER_P[k_mouth:], AX, AZ) < 80] = 9
area[np.hypot(AX - BUTTES[0][0], AZ - BUTTES[0][1]) < 80] = 10
area[near_line(CANYON_P, AX, AZ) < 40] = 11
area[np.hypot(AX - POND[0], AZ - POND[1]) < 95] = 12
area[near_line(_mp, AX, AZ, 2) < 60] = 14
area[np.hypot(AX - SHALLOWS[0], AZ - SHALLOWS[1]) < 130] = 19
area[at(rockd, AX, AZ) > 0.5] = 20
area[near_line(RWP, AX, AZ, 4) < 50] = 21
area[at(ring, AX, AZ) > 0.45] = 16
for pk, ai in {"camp": 0, "bowl": 1, "ridge": 2, "ice": 4, "lake": 5, "granite": 6, "falls": 18, "creek": 7, "mudwood": 8,
               "logging": 8, "bog": 8, "ford": 9, "butte": 10, "slot": 11, "pond": 12, "mesa": 14, "hoodoos": 13, "shallows": 19,
               "slickrock": 20, "redwall": 21}.items():
    px, pz = PLACES[pk]["p"][0], PLACES[pk]["p"][2]
    area[np.hypot(AX - px, AZ - pz) < 48] = ai
# (build 178) the junction obstacles name the cells within 16 m of them
for _ok, _ai in (("berm", 22), ("bridge", 23), ("garden", 24), ("pit", 25)):
    area[np.hypot(np.maximum(np.abs(AX - OB178[_ok]["c"][0]) - 32.0, 0.0), np.maximum(np.abs(AZ - OB178[_ok]["c"][1]) - 32.0, 0.0)) < 16.0] = _ai

# -------------------------------------------------------------------------------------- write out
print("write")
os.makedirs(os.path.join(ROOT, "data/offroad"), exist_ok=True)
H.astype("<f4").tofile(os.path.join(ROOT, "data/offroad/height.bin"))
SURF.tofile(os.path.join(ROOT, "data/offroad/surf.bin"))
W4 = WATER[::2, ::2].astype("<f4")
W4.tofile(os.path.join(ROOT, "data/offroad/water.bin"))
np.array(rows, dtype="<f4").tofile(os.path.join(ROOT, "data/offroad/props.bin"))
np.concatenate(ruts_data).tofile(os.path.join(ROOT, "data/offroad/ruts.bin"))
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
    "ruts": ruts_meta,
    "hoodoos": [[round(float(v), 2) for v in h] for h in hoodoos],
    "poles": [[[round(v, 2) for v in p] for p in ln] for ln in poles],
    "alley": ALLEY,
}
meta["trails"]["canyon"] = CANYON_P[::6].round(1).tolist()
meta["trails"]["redwall"] = RWP[::6].round(1).tolist()
for _nm, _v in MESA_LINES.items():   # (build 177)
    meta["trails"]["mesa_" + _nm] = _v[0][::6].round(1).tolist() + [_v[0][-1].round(1).tolist()]
# (build 170) the rock ledges (slabs.bin, rows of 8 floats; see "rock ledges with sheer faces") and
# the flags at the tops of the climbs: the canyon's three stair lines and the tallest stacked rocks
SLAB_A.astype("<f4").tofile(os.path.join(ROOT, "data/offroad/slabs.bin"))
meta["slabs"] = int(len(SLAB_A))
_fs = []
for _nm, _sl in (("easy", 29.0), ("medium", 33.0), ("hard", 37.0)):
    _sp, _y0, _y1 = STAIRS[_nm]
    _d = _sp[-1] - _sp[-6]
    _d = _d / np.linalg.norm(_d)
    _fx, _fz = _sp[-1] + _d * 6.0
    _fs.append([round(float(_fx), 2), round(ground(_fx, _fz), 2), round(float(_fz), 2), _sl, "Redwall Canyon"])
for _x, _z, _t in sorted(STACKS, key=lambda t: -t[2])[:3]:
    _fs.append([round(float(_x), 2), round(float(_t), 2), round(float(_z), 2), 31.0, "Slickrock Desert"])
# (build 177) the top of Mesa Steps' hard line, the shelf's lookout ledge and the stacked mesa's top
for _nm, _sl, _ar, _back in (("hard", 36.0, "Mesa Steps", -6.0), ("shelf", 30.0, "Mesa Steps", 3.0), ("spiral", 33.0, "Hoodoo Plateau", 4.0)):
    _sp = MESA_LINES[_nm][0]
    _d = _sp[-1] - _sp[-6]
    _d = _d / np.linalg.norm(_d)
    _fx, _fz = _sp[-1] - _d * _back
    _fs.append([round(float(_fx), 2), round(ground(_fx, _fz), 2), round(float(_fz), 2), _sl, _ar])
meta["flag_spots"] = _fs
meta["bridge_logs"] = [[round(float(v), 3) for v in lg] for lg in OB178_LOGS]   # (build 178) the Log Bridge
json.dump(meta, open(os.path.join(ROOT, "data/offroad/map.json"), "w"), separators=(",", ":"))

# the track shell: a loop round the camp so the race scene has its centre line, minimap and start
loop = []
for k in range(120):
    a = k / 120.0 * 2 * math.pi
    x = CAMP[0] + math.sin(a) * 60.0
    z = CAMP[1] - math.cos(a) * 60.0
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
#   water.bin    the water's triangles, per 256 m chunk: x, y, z, depth, flow, foam, run x, run z (build 174)
#   mm.bin       the plants and rocks as ready-made MultiMesh buffers, per band and cell
print("game data")
KIND = {GRASS: 0, FOREST: 0, MEADOW: 0, DIRT: 64, MUD: 64, GRAVEL: 64, SAND: 128, DUNE: 128, DESERT: 128,
        REDROCK: 192, ROCK: 192, SNOW: 255}
KA = np.zeros((N, N), dtype=np.float64)
for k, v in KIND.items():
    KA[MAT == k] = v
# (build 175) the Ice River: its bed under the water and the rock patches on its shoulders read as rock
# (as snow the shader painted them white, and the bed showed through the water as an olive pond); its
# shelf ice as a kind of its own between sand and rock (173: smooth, faint streaks, no snow or strata)
KA[ICE_BED & wet_bed] = 192
KA[ISH_ROCK] = 192
KA[ICE_SHELF & ~wet_bed] = 173
# (build 176) the snow trails read apart: the packed lane a smoother grey-blue (a kind under snow's, so the
# shader shows the map's own colour and leaves out its bright wind-crust snow), the icy streaks pale
# blue-white (lower again: a wet sheen from the normal map's green); the deep snow off the lane keeps the
# shader's bright snow. The tint runs a little up the banks' feet so the 2 m map still shows the lane
_pk = (SNOW_LANE_C | SNOW_LANE) & ~SNOW_ICE
C[_pk] = np.array([0.64, 0.70, 0.82])   # (176 merge) was 0.46,0.57,0.76: read as blue paint
C[_pk] = C[_pk] * (0.94 + 0.1 * fbm(X, Z, 6.0, 2, 177)[_pk])[:, None]
KA[_pk] = 243
C[SNOW_ICE] = np.array([0.70, 0.84, 0.98]) * (0.95 + 0.08 * fbm(X, Z, 3.0, 2, 178)[SNOW_ICE])[:, None]
KA[SNOW_ICE] = 228
KA[T179_RED_LANE & (MAT != SNOW)] = 64   # (179 merge) the red country's narrowed lanes draw as packed dirt
C4 = np.dstack([np.clip(C, 0, 1) * 255.0, KA[..., None]])
C4 = (C4[:-1:, :-1] + C4[1:, :-1] + C4[:-1, 1:] + C4[1:, 1:]) / 4.0
Image.fromarray(C4.round().astype(np.uint8), "RGBA").save(os.path.join(ROOT, "assets/offroad/colour.png"), optimize=True)
gz, gx = np.gradient(H, RES)
nx = -gx / np.sqrt(gx * gx + gz * gz + 1.0)
nz = -gz / np.sqrt(gx * gx + gz * gz + 1.0)
# (build 162) green holds how wet the ground is (mud 1, damp banks less) for the terrain shader
WET = np.clip(np.maximum((MAT == MUD) * 1.0, damp_lo * 0.55), 0.0, 1.0)
# (build 171, polish round 1) the dirt tracks through the green and the woods are damp and darker
# where the trucks run, short of mud (the shader turns wet past 0.55 into mud)
_dtr = (MAT == DIRT) & (red < 0.3) & ~snowy
WET[_dtr] = np.maximum(WET[_dtr], 0.34 * ss(3.2, 0.6, trail_dist[_dtr]))
# (QA pass, build 165) no wet sheen on beds under the water: seen through the shallows at a low angle
# it mirrored the sky and the creeks read as pale grey roads; the water itself carries the look
WET[wet_bed] = 0.0
WET[creek_bed & ~wet_bed] = np.maximum(WET[creek_bed & ~wet_bed], 0.42)   # (build 172) splashed shoulder
for _ in range(2):
    WET = (WET + np.roll(WET, 1, 0) + np.roll(WET, -1, 0) + np.roll(WET, 1, 1) + np.roll(WET, -1, 1)) / 5.0
WET[SNOW_ICE] = 0.5   # (build 176) the icy streaks' sheen (under the 0.55 where the shader turns wet ground to mud)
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
# a dry corner more than a metre under its wet neighbours' level is a slope falling away from the
# water (the frost creek's mountainside, the falls' lip), not a bank: there the borrowed level
# floated a sheet over the slope and the car read it as deep water, so it goes under the ground
fill = np.where(~wetc & (fill > Hs + 1.0), Hs - 0.05, fill)
flowmap = np.zeros_like(Wl)
for k, bd in enumerate(bodies):
    if bd["kind"] in ("river", "stream"):
        flowmap[(WID[::2, ::2] == k + 1)] = 1.0
cell_wet = wetc[:-1, :-1] | wetc[1:, :-1] | wetc[:-1, 1:] | wetc[1:, 1:]
# (build 174, Jesse 20:50Z) running water is laid on the 2 m grid, so the depth across a creek (light
# shallows, the dark deep run) and the white water round its rocks have room to show; still water stays
# on 4 m. Each corner also carries foam (worked out here) and which way the water runs (the ripples
# scroll that way)
W2 = WATER.astype(np.float64)
wet2 = W2 > -999
fill2 = W2.copy()
for _ in range(2):
    acc = np.zeros_like(fill2)
    cntw = np.zeros_like(fill2)
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            sh = np.roll(np.roll(fill2, dj, 0), di, 1)
            ok = sh > -999
            acc += np.where(ok, sh, 0.0)
            cntw += ok
    fill2 = np.where(fill2 > -999, fill2, np.where(cntw > 0, acc / np.maximum(cntw, 1), -1000.0))
fill2 = np.where(~wet2 & (fill2 > H + 1.0), H - 0.05, fill2)
flow2 = np.zeros_like(W2)
for k, bd in enumerate(bodies):
    if bd["kind"] in ("river", "stream"):
        flow2[WID == k + 1] = 1.0
# spread the flow mark one sample onto the borrowed bank corners
flow2 = np.maximum.reduce([flow2, np.roll(flow2, 1, 0), np.roll(flow2, -1, 0), np.roll(flow2, 1, 1), np.roll(flow2, -1, 1)])
# which way it runs: down the surface's own slope, smoothed
_lv = np.where(fill2 > -999, fill2, np.nan)
_lvs = np.where(np.isnan(_lv), 0.0, _lv)
_wt = (~np.isnan(_lv)).astype(np.float64)
for _ in range(4):
    _lvs = (_lvs + np.roll(_lvs, 1, 0) + np.roll(_lvs, -1, 0) + np.roll(_lvs, 1, 1) + np.roll(_lvs, -1, 1))
    _wt = (_wt + np.roll(_wt, 1, 0) + np.roll(_wt, -1, 0) + np.roll(_wt, 1, 1) + np.roll(_wt, -1, 1))
    _lvs = _lvs / np.maximum(_wt, 1e-6)
    _wt = (_wt > 0).astype(np.float64)
_gz, _gx = np.gradient(_lvs, RES)
_gl = np.sqrt(_gx * _gx + _gz * _gz)
FDX = np.where(_gl > 1e-4, -_gx / np.maximum(_gl, 1e-9), 0.0)
FDZ = np.where(_gl > 1e-4, -_gz / np.maximum(_gl, 1e-9), 0.0)
# foam: round every rock that stands out of running water, and where the running water is thin over
# the bed (the shore, the rock bars)
FOAM = np.zeros_like(W2)
for r in rows:
    nm, kd = TYPES[int(r[0])][0], TYPES[int(r[0])][1]
    if kd != "rock":
        continue
    i = int(round((r[1] - X0) / RES)); j = int(round((r[3] - X0) / RES))
    if not (0 <= i < N and 0 <= j < N) or not wet2[j, i] or flow2[j, i] < 0.5 or W2[j, i] - H[j, i] < 0.12:
        continue
    lvl_ = W2[j, i]
    top = r[2] + PMETA.get(nm, {"h": 1.2})["h"] * r[5]
    if top < lvl_ + 0.05 or r[2] > lvl_:
        continue
    rad = PMETA.get(nm, {"trunk": 0.6})["trunk"] * r[5]
    rr = int(math.ceil((rad + 1.8) / RES))
    j0, j1, i0, i1 = max(0, j - rr), min(N, j + rr + 1), max(0, i - rr), min(N, i + rr + 1)
    dd = np.hypot(X[j0:j1, i0:i1] - r[1], Z[j0:j1, i0:i1] - r[3])
    FOAM[j0:j1, i0:i1] = np.maximum(FOAM[j0:j1, i0:i1], 0.85 * ss(rad + 1.8, rad + 0.2, dd))
_dep2 = fill2 - H
FOAM = np.maximum(FOAM, flow2 * ss(0.22, 0.06, _dep2) * ss(-0.02, 0.05, _dep2) * 0.5)   # only where it runs thin, not the dry bank corners
cell2 = wet2[:-1, :-1] | wet2[1:, :-1] | wet2[:-1, 1:] | wet2[1:, 1:]
run4 = flow2[::2, ::2] > 0.5
run4c = run4[:-1, :-1] | run4[1:, :-1] | run4[:-1, 1:] | run4[1:, 1:]
wchunks = []
wdata = []
CW = int(TILE / 4.0)
for cj in range(TN):
    for ci in range(TN):
        tri = []
        for j in range(cj * CW, min(cj * CW + CW, WN - 1)):
            for i in range(ci * CW, min(ci * CW + CW, WN - 1)):
                if not cell_wet[j, i] and not run4c[j, i]:
                    continue
                if run4c[j, i]:
                    for sj in (0, 1):
                        for si in (0, 1):
                            j2, i2 = j * 2 + sj, i * 2 + si
                            if j2 >= N - 1 or i2 >= N - 1 or not cell2[j2, i2]:
                                continue
                            q = []
                            for (dj, di) in ((0, 0), (0, 1), (1, 1), (1, 0)):
                                jj_, ii_ = j2 + dj, i2 + di
                                lv_ = fill2[jj_, ii_]
                                q.append((X0 + ii_ * RES, lv_, X0 + jj_ * RES, max(lv_ - H[jj_, ii_], -1.0), flow2[jj_, ii_],
                                          FOAM[jj_, ii_], FDX[jj_, ii_], FDZ[jj_, ii_]))
                            tri += [q[0], q[1], q[2], q[0], q[2], q[3]]
                    continue
                q = []
                for (dj, di) in ((0, 0), (0, 1), (1, 1), (1, 0)):
                    jj_, ii_ = j + dj, i + di
                    lv_ = fill[jj_, ii_]
                    x = X0 + ii_ * 4.0
                    z = X0 + jj_ * 4.0
                    q.append((x, lv_, z, max(lv_ - Hs[jj_, ii_], -1.0), flowmap[jj_, ii_], 0.0, 0.0, 0.0))
                tri += [q[0], q[1], q[2], q[0], q[2], q[3]]
        if tri:
            a = np.array(tri, dtype="<f4")
            wchunks.append([ci, cj, len(wdata), len(a)])
            wdata.append(a)

allw = np.concatenate(wdata) if wdata else np.zeros((0, 8), dtype="<f4")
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
# (build 176) the view from Snow Ridge drew 1.58M triangles (over the 1.3M budget), most of it
# full-detail snowy spruce and snow-capped boulders on the slopes round the start: within 150 m of it,
# 45% of the spruce and 40% of the boulders go (none within 6 m of a trail: the lane's own rocks stay)
_rthr = np.random.default_rng(1761)
_rkept = []
_rthin = [0, 0]
for r in rows:
    _nm_r = TYPES[int(r[0])][0]
    if math.hypot(r[1] - 183.0, r[3] + 781.0) < 150.0:
        _ri = min(N - 1, max(0, int(round((r[1] - X0) / RES))))
        _rj = min(N - 1, max(0, int(round((r[3] - X0) / RES))))
        if _nm_r.startswith("PineTree_Snow") and _rthr.random() < 0.45:
            _rthin[0] += 1
            continue
        if _nm_r in ("Rock_Snow_1", "Rock_Snow_4", "Rock_Boulder_A") and trail_dist[_rj, _ri] > 6.0 and _rthr.random() < 0.4:
            _rthin[1] += 1
            continue
    _rkept.append(r)
rows = _rkept
print("  Snow Ridge view: %d spruce and %d boulders thinned" % tuple(_rthin))
# (build 175) the view down Creek Road drew 1.5M triangles, 300k of them full-detail pines on the gorge
# rims and the lake slopes above it: pines within 100 m of the creek road are thinned
_thr = np.random.default_rng(1751)
_cr_near = RIVER_M & (river_road > 0.5) & (RIVER_D < 100.0)
# (175 QA) the creek tour still drew 1.39M (budget 1.3M): two in three go within 70 m, one in three to 100 m
_cr_drop = np.where(RIVER_D < 70.0, 0.65, 0.35)
_kept = []
_thin_n = 0
for r in rows:
    if TYPES[int(r[0])][0].startswith("PineTree_") and not TYPES[int(r[0])][0].startswith("PineTree_Snow"):
        _ri = min(N - 1, max(0, int(round((r[1] - X0) / RES))))
        _rj = min(N - 1, max(0, int(round((r[3] - X0) / RES))))
        if _cr_near[_rj, _ri] and _thr.random() < _cr_drop[_rj, _ri]:
            _thin_n += 1
            continue
    _kept.append(r)
rows = _kept
print("  %d pines thinned round the creek road" % _thin_n)
R = np.array(rows, dtype=np.float64)
# (build 174, Jesse 20:50Z: "leaning trees") the trees along the logging track lean, some well over, as in
# a worked forest; everything else stands straight
_lnm, _lnd, _ = line_field(LOG_P, 26.0)
LEAN_A = np.zeros(len(R))
LEAN_D = np.zeros(len(R))
_ti = np.clip(((R[:, 1] - X0) / RES).round().astype(int), 0, N - 1)
_tj = np.clip(((R[:, 3] - X0) / RES).round().astype(int), 0, N - 1)
_istree = np.array([TYPES[int(t)][1] == "trunk" for t in R[:, 0]])
_lsel = _istree & _lnm[_tj, _ti] & (_lnd[_tj, _ti] < 26.0)
_lr = np.random.default_rng(1742)
LEAN_A[_lsel] = np.radians(_lr.uniform(3.0, 15.0, int(_lsel.sum())))
LEAN_D[_lsel] = _lr.uniform(0.0, 6.283, int(_lsel.sum()))
print("  %d trees lean by the logging track" % int(_lsel.sum()))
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
    la, ld = LEAN_A[R[:, 0] == t], LEAN_D[R[:, 0] == t]
    Ry = np.zeros((len(sel), 3, 3))
    Ry[:, 0, 0], Ry[:, 0, 2], Ry[:, 1, 1], Ry[:, 2, 0], Ry[:, 2, 2] = c, s_, 1.0, -s_, c
    kx, kz = np.cos(ld), np.sin(ld)
    ca, sa = np.cos(la), np.sin(la)
    Rl = np.zeros((len(sel), 3, 3))
    Rl[:, 0, 0] = ca + (1 - ca) * kx * kx
    Rl[:, 0, 1] = -sa * kz
    Rl[:, 0, 2] = (1 - ca) * kx * kz
    Rl[:, 1, 0] = sa * kz
    Rl[:, 1, 1] = ca
    Rl[:, 1, 2] = -sa * kx
    Rl[:, 2, 0] = (1 - ca) * kx * kz
    Rl[:, 2, 1] = sa * kx
    Rl[:, 2, 2] = ca + (1 - ca) * kz * kz
    M = np.einsum("nij,njk->nik", Rl, Ry) * sc[:, None, None]
    buf = np.stack([M[:, 0, 0], M[:, 0, 1], M[:, 0, 2], sel[:, 1],
                    M[:, 1, 0], M[:, 1, 1], M[:, 1, 2], sel[:, 2],
                    M[:, 2, 0], M[:, 2, 1], M[:, 2, 2], sel[:, 3]], 1).astype("<f4")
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
