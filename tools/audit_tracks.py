#!/usr/bin/env python3
"""Checks every layout dumped by tools/audit_tracks.gd for scenery standing on the drivable road.

Casts short vertical probes (0.15 m to 4.5 m above the road, every metre across and every sample
along) and along-track probes at 0.5 m, 1.5 m and 3 m, and reports every scenery triangle they
hit, grouped by what it belongs to. Road, runoff and curb surfaces themselves are ignored.

  python3 tools/audit_tracks.py [ids...]      (default: every /tmp/audit/*.bin)
"""
import glob
import os
import sys
from collections import defaultdict

import numpy as np

IGNORE = ("mat:road", "mat:runoff", "mat:curb", "mat:check", "mat:white")
CELL = 4.0


def load(path):
    with open(path, "rb") as f:
        n = int(np.frombuffer(f.read(4), np.uint32)[0])
        s = np.frombuffer(f.read(n * 9 * 4), np.float32).reshape(n, 9)
        m = int(np.frombuffer(f.read(4), np.uint32)[0])
        tris = np.frombuffer(f.read(m * 9 * 4), np.float32).reshape(m, 3, 3).astype(np.float64)
        lab = np.frombuffer(f.read(m * 4), np.int32)
    labels = open(path[:-4] + ".labels").read().split("\n")
    return s, tris, lab, labels


def probes(s):
    n = len(s)
    a, b, info = [], [], []
    for i in range(n):
        p, r, h = s[i, 0:3], s[i, 3:6], s[i, 6]
        j = (i + 1) % n
        q, rq, hq = s[j, 0:3], s[j, 3:6], s[j, 6]
        for lat in np.arange(-h + 0.3, h - 0.29, 1.0):
            base = p + r * lat
            a.append(base + [0, 0.15, 0])
            b.append(base + [0, 4.5, 0])
            info.append((i, lat))
            if abs(lat) < hq - 0.3:
                for y in (0.5, 1.5, 3.0):
                    a.append(base + [0, y, 0])
                    b.append(q + rq * lat + [0, y, 0])
                    info.append((i, lat))
    return np.array(a), np.array(b), info


def hits(a, b, tris):
    """Indices (probe, triangle) of every segment-triangle intersection, binned on an xz grid."""
    tmin = tris.min(axis=1)
    tmax = tris.max(axis=1)
    grid = defaultdict(list)
    lo = np.floor(tmin[:, [0, 2]] / CELL).astype(int)
    hi = np.floor(tmax[:, [0, 2]] / CELL).astype(int)
    big = ((hi - lo) > 60).any(axis=1)
    for t in np.nonzero(~big)[0]:
        for cx in range(lo[t, 0], hi[t, 0] + 1):
            for cz in range(lo[t, 1], hi[t, 1] + 1):
                grid[(cx, cz)].append(t)
    big_ids = np.nonzero(big)[0]
    seg_cells = defaultdict(list)
    mid = (a + b) * 0.5
    for k, c in enumerate(np.floor(mid[:, [0, 2]] / CELL).astype(int)):
        seg_cells[(c[0], c[1])].append(k)
    out = []
    for cell, segs in seg_cells.items():
        cand = set()
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                cand.update(grid.get((cell[0] + dx, cell[1] + dz), ()))
        cand = np.array(sorted(cand) + list(big_ids), dtype=int)
        if len(cand) == 0:
            continue
        segs = np.array(segs)
        T = tris[cand]
        e1 = T[:, 1] - T[:, 0]
        e2 = T[:, 2] - T[:, 0]
        for sk in segs:
            o = a[sk]
            d = b[sk] - o
            pv = np.cross(d, e2)
            det = (e1 * pv).sum(1)
            ok = np.abs(det) > 1e-12
            inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
            tv = o - T[:, 0]
            u = (tv * pv).sum(1) * inv
            qv = np.cross(tv, e1)
            v = (qv * d).sum(1) * inv
            t = (qv * e2).sum(1) * inv
            m = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t >= 0) & (t <= 1)
            for ti, tt in zip(cand[m], t[m]):
                out.append((sk, ti, tt))
    return out


def audit(path):
    tid = os.path.basename(path)[:-4]
    s, tris, lab, labels = load(path)
    keep = np.array([not labels[l].startswith(IGNORE) for l in lab])
    idx = np.nonzero(keep)[0]
    a, b, info = probes(s)
    hs = hits(a, b, tris[idx])
    groups = defaultdict(list)
    for sk, ti, tt in hs:
        i, lat = info[sk]
        y = a[sk][1] + tt * (b[sk][1] - a[sk][1]) - s[i, 1]
        groups[labels[lab[idx[ti]]]].append((i, lat, y))
    print(f"== {tid}: {len(s)} samples, {len(a)} probes, {len(groups)} objects on the road")
    for g, hl in sorted(groups.items(), key=lambda kv: min(h[0] for h in kv[1])):
        ss = sorted(set(h[0] for h in hl))
        lats = [h[1] for h in hl]
        lowest = min(h[2] for h in hl)
        edge = min(s[ss[0], 6] - abs(l) for l in lats)
        print(f"   {g:40s} samples {ss[0]}..{ss[-1]} ({len(ss)}), lowest {lowest:.1f} m, "
              f"{edge:.1f} m in from the road edge")
    return len(groups)


VEG = ("PalmTree", "CommonTree", "BirchTree", "Willow", "PineTree", "Bush", "Flowers", "Plant")


def fence(path):
    """Trees, bushes and plants must stay wholly behind the barrier and catch fence (build 21):
    no vertex of theirs, at any height, may be inside the walls of the stretch it is nearest to."""
    from scipy.spatial import cKDTree
    tid = os.path.basename(path)[:-4]
    s, tris, lab, labels = load(path)
    veg = np.array([labels[l].startswith(VEG) for l in lab])
    if not veg.any():
        print(f"== {tid}: no plants")
        return 0
    v = tris[veg].reshape(-1, 3)
    vl = np.repeat(lab[veg], 3)
    kd = cKDTree(s[:, [0, 2]])
    d, i = kd.query(v[:, [0, 2]])
    rel = v - s[i, 0:3]
    lat = (rel * s[i, 3:6]).sum(1)
    wall = np.where(lat > 0, s[i, 8], s[i, 7])
    inside = np.abs(lat) < wall - 0.05
    lstr = np.array(labels, dtype=object)[vl]
    bad = sorted(set(lstr[inside]))
    print(f"== {tid}: {veg.sum() // 1} plant triangles, {len(bad)} plants reach inside the fence")
    for g in bad[:12]:
        m = inside & (lstr == g)
        print(f"   {g:40s} {(wall[m] - np.abs(lat[m])).max():.1f} m past the fence")
    return len(bad)


if __name__ == "__main__":
    args = sys.argv[1:]
    mode = audit
    if args and args[0] == "--fence":
        mode, args = fence, args[1:]
    ids = args
    paths = [f"/tmp/audit/{i}.bin" for i in ids] if ids else sorted(glob.glob("/tmp/audit/*.bin"))
    bad = sum(mode(p) for p in paths)
    sys.exit(1 if bad else 0)
