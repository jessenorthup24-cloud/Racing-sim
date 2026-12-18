#!/usr/bin/env python3
"""Build 161: flags to collect in the Off-Road Playground, in places that are hard to reach.
Reads data/offroad (height.bin, level.bin, props.bin, map.json, all deflated) and writes
data/offroad/flags.json: [{"p": [x, y, z], "area": name, "hard": 0..1}].

How hard a spot is: the steepest slope on the easiest way there from the camp (a minimax path over
the 2 m grid: for each slope limit, the ground joined to the camp by edges below it). A flag goes where that
slope is between about 21 and 37 degrees (the crawlers climb 35 to 40), on a local high point
(a summit, a ledge, a ridge top) whose own ground is flat enough to stop on, out of water, with
flags at least 90 m apart and no more than two per area. Extra fixed spots (the Boulder Alley
summit) come from offroad_park.gd itself."""
import json, math, os, zlib
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
D = os.path.join(ROOT, "data/offroad")
m = json.load(open(os.path.join(D, "map.json")))
N = int(m["n"]); RES = float(m["res"]); X0 = float(m["x0"])


def load(name, dt="<f4"):
    raw = open(os.path.join(D, name), "rb").read()
    if m.get("packed"):
        raw = zlib.decompress(raw)
    return np.frombuffer(raw, dtype=dt)


H = load("height.bin").reshape(N, N).astype(np.float64)
WN = int(m["water_n"])
L = load("level.bin").reshape(WN, WN)
# water on the 2 m grid
jj, ii = np.mgrid[0:N, 0:N]
wi = np.clip(np.round(ii * RES / m["water_res"]).astype(int), 0, WN - 1)
wj = np.clip(np.round(jj * RES / m["water_res"]).astype(int), 0, WN - 1)
lv = L[wj, wi]
deep = (lv > -999) & (lv - H > 0.9)
wet = (lv > -999) & (lv > H - 0.3)   # no flag in or at the edge of the water

# (QA pass) how well a crawler's mud tyres hold on each surface (car.gd grips x tire_mu 0.97 x
# ARCADE_GRIP 1.08): the same slope is far harder on snow than on bare rock, and a first set of
# flags sat at the top of 34 to 36 degree snow faces, at or past what the tyres can hold at all
S = load("surf.bin", np.uint8).reshape(N, N)
GRIP = np.array([1.0, 1.0, 0.94, 0.82, 0.95, 0.80, 0.76, 0.74]) * 0.97 * 1.08
mu = GRIP[np.clip(S, 0, 7)]
# trunks and rocks the truck can't climb block the cells round them (the first pass ignored them
# and could count a way up through a wall of boulders or between pines too close to pass)
PM = json.load(open(os.path.join(ROOT, "assets/props/offroad/meta.json")))
props = load("props.bin").reshape(-1, 6)
blocked = np.zeros((N, N), dtype=bool)
crowd = np.zeros((N, N), dtype=bool)   # no flag pole in a tree or a boulder
for t, x, y, z, yaw, sc in props:
    name, kind, _ = m["types"][int(t)]
    pm = PM.get(name, {"h": 1.0, "trunk": 0.5})
    if kind == "trunk":
        r = 0.4 * sc
        rc = r + 2.6
    else:
        gi = min(N - 1, max(0, int(round((x - X0) / RES)))); gj = min(N - 1, max(0, int(round((z - X0) / RES))))
        top = y + pm["h"] * sc - float(H[gj, gi])
        r = pm["trunk"] * sc
    if kind != "trunk":
        rc = pm["trunk"] * sc + 2.2
    ci0 = int((x - rc - X0) / RES); cj0 = int((z - rc - X0) / RES)
    for j in range(max(0, cj0), min(N, cj0 + int(2 * rc / RES) + 3)):
        for i in range(max(0, ci0), min(N, ci0 + int(2 * rc / RES) + 3)):
            if math.hypot(X0 + i * RES - x, X0 + j * RES - z) < rc:
                crowd[j, i] = True
    if kind != "trunk" and top < 0.6:
        continue   # low enough to drive over
    r += 0.9   # about half the truck's width
    i0 = int((x - r - X0) / RES); i1 = int((x + r - X0) / RES) + 1
    j0 = int((z - r - X0) / RES); j1 = int((z + r - X0) / RES) + 1
    for j in range(max(0, j0), min(N, j1 + 1)):
        for i in range(max(0, i0), min(N, i1 + 1)):
            if math.hypot(X0 + i * RES - x, X0 + j * RES - z) < r:
                blocked[j, i] = True

# (build 167) the hoodoos and the telephone poles stand in the way too
def _disc(mask, x, z, r):
    i0 = int((x - r - X0) / RES); i1 = int((x + r - X0) / RES) + 1
    j0 = int((z - r - X0) / RES); j1 = int((z + r - X0) / RES) + 1
    for j in range(max(0, j0), min(N, j1 + 1)):
        for i in range(max(0, i0), min(N, i1 + 1)):
            if math.hypot(X0 + i * RES - x, X0 + j * RES - z) < r:
                mask[j, i] = True
for hx, hy, hz, hh, hr, hv, hyaw in m.get("hoodoos", []):
    _disc(blocked, hx, hz, hr * 0.85 + 0.9)
    _disc(crowd, hx, hz, hr + 2.5)
for ln in m.get("poles", []):
    for px, py, pz in ln:
        _disc(blocked, px, pz, 1.1)
        _disc(crowd, px, pz, 2.5)


# edges: right and down neighbours, weight = the slope as the angle it would be on tyres that hold
# like grippy rock (tan(slope) / mu), so 37 means 37 degrees of bare rock or about 30 of snow;
# deep water and props impassable
def ang(dh, run, g):
    return np.degrees(np.arctan(np.abs(dh) / run / g))
wr = ang(H[:, 1:] - H[:, :-1], RES, np.minimum(mu[:, 1:], mu[:, :-1]) / GRIP[0])
wd = ang(H[1:, :] - H[:-1, :], RES, np.minimum(mu[1:, :], mu[:-1, :]) / GRIP[0])
bad = deep | blocked
wr[bad[:, 1:] | bad[:, :-1]] = 90.0
wd[bad[1:, :] | bad[:-1, :]] = 90.0
idx = np.arange(N * N).reshape(N, N)
ea = np.concatenate([idx[:, :-1].ravel(), idx[:-1, :].ravel()])
eb = np.concatenate([idx[:, 1:].ravel(), idx[1:, :].ravel()])
ew = np.concatenate([wr.ravel(), wd.ravel()])
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
camp = m["places"]["camp"]["p"]
ci = int(round((camp[0] - X0) / RES)); cj = int(round((camp[2] - X0) / RES))
cnode = cj * N + ci
# minimax slope from the camp: for each threshold, what joins the camp through edges below it
reach = np.full(N * N, 90.0)
for t in np.arange(10.0, 45.5, 0.5):
    keep = ew < t
    g = coo_matrix((np.ones(keep.sum()), (ea[keep], eb[keep])), shape=(N * N, N * N))
    _, lab = connected_components(g, directed=False)
    hit = (lab == lab[cnode]) & (reach > 89.0)
    reach[hit] = t
reach = reach.reshape(N, N)

# own slope (stop-able) and local high points
gx = np.gradient(H, RES, axis=1); gz = np.gradient(H, RES, axis=0)
own = np.degrees(np.arctan(np.hypot(gx, gz)))
from scipy.ndimage import maximum_filter, minimum_filter
peak = H >= maximum_filter(H, size=9) - 0.05
prom = H - minimum_filter(H, size=41)
area_names = m["areas"]["names"]
cell = float(m["areas"]["cell"]); gn = int(m["areas"]["grid"]); ids = m["areas"]["ids"]

def area_at(x, z):
    i = int((x - X0) / cell); j = int((z - X0) / cell)
    i = max(0, min(gn - 1, i)); j = max(0, min(gn - 1, j))
    return area_names[int(ids[j * gn + i])]

cand = np.argwhere(peak & (own < 20.0) & (prom > 5.0) & (reach > 21.0) & (reach < 37.5) & ~wet & ~crowd)
pts = []
for j, i in cand:
    x = X0 + i * RES; z = X0 + j * RES
    if abs(x) > 940 or abs(z) > 940:
        continue
    hard = (reach[j, i] - 21.0) / 16.0
    pts.append((hard * 0.7 + min(prom[j, i], 40.0) / 40.0 * 0.3, x, H[j, i], z, float(reach[j, i])))
pts.sort(reverse=True)
flags = []
per = {}
for score, x, y, z, r in pts:
    if any(math.hypot(x - f["p"][0], z - f["p"][2]) < 90.0 for f in flags):
        continue
    a = area_at(x, z)
    if a == "Edge Range" or per.get(a, 0) >= 2:
        continue
    per[a] = per.get(a, 0) + 1
    flags.append({"p": [round(float(x), 2), round(float(y), 2), round(float(z), 2)], "area": a, "slope": round(r, 1)})
    if len(flags) >= 18:
        break
# a second pass for the areas still without one: their hardest high point, even if gentler
cand2 = np.argwhere(peak & (own < 22.0) & (prom > 3.0) & (reach > 12.0) & (reach < 35.0) & ~wet & ~crowd)
best = {}
for j, i in cand2:
    x = X0 + i * RES; z = X0 + j * RES
    if abs(x) > 940 or abs(z) > 940:
        continue
    a = area_at(x, z)
    if a == "Edge Range" or a in per:
        continue
    if any(math.hypot(x - f["p"][0], z - f["p"][2]) < 90.0 for f in flags):
        continue
    sc = float(reach[j, i]) + min(float(prom[j, i]), 20.0) * 0.3
    if a not in best or sc > best[a][0]:
        best[a] = (sc, x, float(H[j, i]), z, float(reach[j, i]))
for a, (sc, x, y, z, r) in best.items():
    flags.append({"p": [round(x, 2), round(y, 2), round(z, 2)], "area": a, "slope": round(r, 1)})
# (build 170) fixed spots from the map: the tops of Redwall Canyon's stair climbs and of the tallest
# stacked rocks in the Slickrock Desert (their ledges are solid blocks the slope check can't see)
for fx, fy, fz, fsl, fa in m.get("flag_spots", []):
    flags = [f for f in flags if math.hypot(f["p"][0] - fx, f["p"][2] - fz) > 60.0]
    flags.append({"p": [fx, fy, fz], "area": fa, "slope": fsl})
json.dump(flags, open(os.path.join(D, "flags.json"), "w"), indent=1)
for f in flags:
    print(f)
print(len(flags), "flags")
