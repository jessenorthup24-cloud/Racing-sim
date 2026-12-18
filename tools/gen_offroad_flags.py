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

# edges: right and down neighbours, weight = slope angle in degrees (deep water impassable)
def ang(dh, run):
    return np.degrees(np.arctan(np.abs(dh) / run))
wr = ang(H[:, 1:] - H[:, :-1], RES)
wd = ang(H[1:, :] - H[:-1, :], RES)
wr[deep[:, 1:] | deep[:, :-1]] = 90.0
wd[deep[1:, :] | deep[:-1, :]] = 90.0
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

cand = np.argwhere(peak & (own < 20.0) & (prom > 5.0) & (reach > 21.0) & (reach < 37.5) & ~deep)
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
cand2 = np.argwhere(peak & (own < 22.0) & (prom > 3.0) & (reach > 12.0) & (reach < 38.0) & ~deep)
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
json.dump(flags, open(os.path.join(D, "flags.json"), "w"), indent=1)
for f in flags:
    print(f)
print(len(flags), "flags")
