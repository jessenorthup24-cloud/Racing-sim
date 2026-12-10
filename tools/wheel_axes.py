#!/usr/bin/env python3
"""Fit each wheel mesh's true axle and hub centre (mesh-local) and store them in cars.json.

The pack poses front wheels pre-steered and some cambered; a few wheel meshes carry extra
parts. We search axle directions near the car's x axis for the one that makes the most
vertices sit on the outer tread cylinder, then fit the hub centre in the wheel plane.
"""
import json, os, sys, struct
import numpy as np

ROOT = sys.argv[1]
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}

def accessor(g, bins, i):
    a = g["accessors"][i]
    bv = g["bufferViews"][a["bufferView"]]
    buf = bins[bv["buffer"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    n = NC[a["type"]]
    dt = np.dtype(CT[a["componentType"]])
    stride = bv.get("byteStride", 0) or dt.itemsize * n
    raw = np.frombuffer(buf, dtype=np.uint8, count=stride * (a["count"] - 1) + dt.itemsize * n, offset=off)
    out = np.lib.stride_tricks.as_strided(raw, shape=(a["count"], dt.itemsize * n), strides=(stride, 1))
    return np.frombuffer(out.copy().tobytes(), dtype=dt).reshape(a["count"], n).astype(np.float64)

def rot(yaw, roll):
    # axle starts as +x; yaw about y (steer), roll about z (camber)
    cy, sy, cr, sr = np.cos(yaw), np.sin(yaw), np.cos(roll), np.sin(roll)
    x = np.array([1.0, 0.0, 0.0])
    x = np.array([cr * x[0] - sr * x[1], sr * x[0] + cr * x[1], x[2]])
    return np.array([cy * x[0] + sy * x[2], x[1], -sy * x[0] + cy * x[2]])

def score(v, c, u):
    d = v - c
    ax = d @ u
    rad = np.linalg.norm(d - np.outer(ax, u), axis=1)
    rmax = rad.max()
    on = rad > rmax * 0.985
    return on.sum() - rad[on].std() / max(rmax, 1e-6), rmax

def fit_center(v, c, u):
    # circle fit (Kasa) of the outer tread vertices in the plane normal to u
    e1 = np.cross(u, [0, 1, 0]) if abs(u[1]) < 0.9 else np.cross(u, [1, 0, 0])
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(u, e1)
    d = v - c
    p = np.stack([d @ e1, d @ e2], 1)
    rad = np.linalg.norm(p, axis=1)
    sel = p[rad > rad.max() * 0.9]
    if len(sel) < 6:
        return c
    A = np.column_stack([sel[:, 0], sel[:, 1], np.ones(len(sel))])
    b = (sel ** 2).sum(1)
    sol = np.linalg.lstsq(A, b, rcond=None)[0]
    cx, cy = sol[0] / 2, sol[1] / 2
    return c + e1 * cx + e2 * cy

def axle(v):
    c = (v.min(0) + v.max(0)) / 2
    best = None
    for it in range(2):
        grid = [(y, r) for y in np.radians(np.arange(-45, 45.1, 1.5)) for r in np.radians(np.arange(-12, 12.1, 1.5))]
        if best:
            y0, r0 = best[1], best[2]
            grid = [(y0 + dy, r0 + dr) for dy in np.radians(np.arange(-2, 2.01, 0.2)) for dr in np.radians(np.arange(-2, 2.01, 0.2))]
        for y, r in grid:
            s, _ = score(v, c, rot(y, r))
            if best is None or s > best[0]:
                best = (s, y, r)
        c = fit_center(v, c, rot(best[1], best[2]))
        best = (score(v, c, rot(best[1], best[2]))[0], best[1], best[2])
    return rot(best[1], best[2]), c, np.degrees(best[1]), np.degrees(best[2])

cars = json.load(open(os.path.join(ROOT, "data/cars.json")))
cache = {}
stats = []
for car in cars:
    path = os.path.join(ROOT, "assets/cars", car["file"])
    if path not in cache:
        g = json.load(open(path))
        bins = [open(os.path.join(os.path.dirname(path), b["uri"]), "rb").read() for b in g["buffers"]]
        res = {}
        for node in g["nodes"]:
            nm = node.get("name", "")
            if not nm.startswith("Wheel_") or "mesh" not in node:
                continue
            key = nm[:8]
            v = np.concatenate([accessor(g, bins, p["attributes"]["POSITION"]) for p in g["meshes"][node["mesh"]]["primitives"]])
            u, c, yaw, roll = axle(v)
            # pre-steer only on the fronts and within a real steering lock; otherwise trust the node
            if abs(yaw) > (38 if nm[6] == "F" else 12) or abs(roll) > 11.5:
                u, c, yaw, roll = np.array([1.0, 0.0, 0.0]), (v.min(0) + v.max(0)) / 2, 0.0, 0.0
            res[key] = [round(float(x), 5) for x in list(u) + list(c)]
            stats.append((car["id"], key, round(yaw, 1), round(roll, 1), round(float(np.linalg.norm(c - (v.min(0) + v.max(0)) / 2)), 3)))
        cache[path] = res
    car["axles"] = cache[path]
json.dump(cars, open(os.path.join(ROOT, "data/cars.json"), "w"), separators=(",", ":"), sort_keys=True)
yaws = [abs(s[2]) for s in stats]
print("wheels", len(stats), "yaw>3deg", sum(1 for y in yaws if y > 3), "max yaw", max(yaws), "roll>3", sum(1 for s in stats if abs(s[3]) > 3), "centre moved >1cm", sum(1 for s in stats if s[4] > 0.01))
for s in sorted(stats, key=lambda s: -abs(s[2]))[:6]:
    print(s)
for s in sorted(stats, key=lambda s: -s[4])[:4]:
    print("centre", s)
