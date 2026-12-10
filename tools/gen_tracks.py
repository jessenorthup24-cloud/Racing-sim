"""Builds data/tracks/*.json from real circuit centrelines (bacinger/f1-circuits, MIT licence).
Each layout is projected to metres, scaled for mobile lap times, resampled every 2 m with a
centripetal Catmull-Rom spline, given an elevation profile and a precomputed racing line."""
import json, math, os
import numpy as np
SRC = '/home/claude/assets/circuits/f1-circuits.geojson'
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = ROOT + '/data/tracks'
os.makedirs(OUT, exist_ok=True)
STEP = 2.0
TRACKS = [
 dict(id='riviera', src='mc-1929', name='Riviera Harbour', city='Côte d\'Azur', inspired='Monaco street circuit', scale=0.92, width=11.0,
      theme='riviera', laps=3, reverse=False,
      elev=[(0, 3), (0.04, 5), (0.1, 28), (0.13, 38), (0.17, 34), (0.2, 24), (0.24, 14), (0.27, 8), (0.34, 5), (0.45, 2), (0.9, 2), (1, 3)],
      tunnels=[(0.262, 0.338)], water=[dict(dir=[0.55, -0.83], off=110.0)]),
 dict(id='marina', src='sg-2008', name='Marina Lights', city='Bayfront', inspired='Marina Bay street circuit', scale=0.72, width=12.0,
      theme='marina', laps=3, reverse=True, elev=[(0, 1), (0.5, 2), (1, 1)], tunnels=[], water=[dict(dir=[1.0, -0.2], off=280.0)]),
 dict(id='oldcity', src='az-2016', name='Old City Boulevard', city='Caspian Coast', inspired='Baku city circuit', scale=0.62, width=12.0,
      theme='oldcity', laps=3, reverse=False, elev=[(0, 0), (0.3, 4), (0.4, 14), (0.5, 22), (0.58, 18), (0.7, 6), (0.8, 2), (1, 0)], tunnels=[],
      water=[dict(dir=[0.507, -0.862], off=45.0), dict(dir=[1.0, 0.0], off=-150.0)]),
 dict(id='neon', src='us-2023', name='Neon Boulevard', city='Desert Strip', inspired='Las Vegas strip circuit', scale=0.56, width=13.0,
      theme='neon', laps=3, reverse=False, elev=[(0, 0), (0.5, 2), (1, 0)], tunnels=[], water=None),
 dict(id='corniche', src='sa-2021', name='Corniche Coast', city='Red Sea Shore', inspired='Jeddah corniche circuit', scale=0.58, width=12.5,
      theme='corniche', laps=3, reverse=False, elev=[(0, 0), (0.5, 1), (1, 0)], tunnels=[], water=[dict(dir=[-1.0, 0.0], off=60.0)]),
 dict(id='lakeside', src='au-1953', name='Lakeside Park', city='Parkland', inspired='Albert Park street circuit', scale=0.66, width=12.5,
      theme='lakeside', laps=3, reverse=False, elev=[(0, 0), (0.25, 3), (0.5, 1), (0.75, 4), (1, 0)], tunnels=[], water='lake'),
]

def catmull(P, step):
    """Centripetal Catmull-Rom through closed point list P (n,2), sampled every `step` metres."""
    n = len(P); out = []
    for i in range(n):
        p0, p1, p2, p3 = P[(i - 1) % n], P[i], P[(i + 1) % n], P[(i + 2) % n]
        def tj(ti, a, b): return ti + max(np.linalg.norm(b - a), 1e-3) ** 0.5
        t0 = 0.0; t1 = tj(t0, p0, p1); t2 = tj(t1, p1, p2); t3 = tj(t2, p2, p3)
        seg = np.linalg.norm(p2 - p1); m = max(2, int(seg / (step * 0.25)))
        for t in np.linspace(t1, t2, m, endpoint=False):
            a1 = (t1 - t) / (t1 - t0) * p0 + (t - t0) / (t1 - t0) * p1
            a2 = (t2 - t) / (t2 - t1) * p1 + (t - t1) / (t2 - t1) * p2
            a3 = (t3 - t) / (t3 - t2) * p2 + (t - t2) / (t3 - t2) * p3
            b1 = (t2 - t) / (t2 - t0) * a1 + (t - t0) / (t2 - t0) * a2
            b2 = (t3 - t) / (t3 - t1) * a2 + (t - t1) / (t3 - t1) * a3
            out.append((t2 - t) / (t2 - t1) * b1 + (t - t1) / (t2 - t1) * b2)
    D = np.array(out)
    # resample to exact arc-length step
    seg = np.linalg.norm(np.diff(np.vstack([D, D[:1]]), axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)]); L = s[-1]
    N = int(round(L / step)); ts = np.linspace(0, L, N, endpoint=False)
    Dc = np.vstack([D, D[:1]])
    return np.stack([np.interp(ts, s, Dc[:, 0]), np.interp(ts, s, Dc[:, 1])], 1), L

def smooth_closed(a, k, iters=1):
    for _ in range(iters):
        a = sum(np.roll(a, j, axis=0) for j in range(-k, k + 1)) / (2 * k + 1)
    return a

from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, gaussian_filter1d


def resample(C, step):
    """Closed polyline C resampled to an exact arc-length step."""
    Dc = np.vstack([C, C[:1]])
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Dc, axis=0), axis=1))])
    N = int(round(s[-1] / step)); ts = np.linspace(0, s[-1], N, endpoint=False)
    return np.stack([np.interp(ts, s, Dc[:, 0]), np.interp(ts, s, Dc[:, 1])], 1)


def separate(C, T):
    """Pushes apart stretches of road that come back close to each other (the scaled layouts squeeze
    parallel sections together until their roads, walls and verges overlap). Non-neighbouring
    samples closer than both roads, their runoff, the barriers and a gap are moved apart with a
    smooth falloff along the lap; the result is resampled back to the 2 m step. Layouts with no
    such stretch come back untouched."""
    need = T['width'] + 1.5 + 2 * (1.6 + 0.6) + 3.0
    moved = False
    for rnd in range(6):
        n = len(C)
        done = True
        for it in range(300):
            pairs = cKDTree(C).query_pairs(need, output_type='ndarray')
            if len(pairs):
                g = np.abs(pairs[:, 0] - pairs[:, 1]); g = np.minimum(g, n - g)
                pairs = pairs[g > 2.2 * need / STEP]
            if not len(pairs):
                break
            done = False
            disp = np.zeros_like(C)
            d = C[pairs[:, 0]] - C[pairs[:, 1]]
            dl = np.linalg.norm(d, axis=1)[:, None]
            push = d / np.maximum(dl, 1e-6) * (need + 0.5 - dl) * 0.5
            np.add.at(disp, pairs[:, 0], push)
            np.add.at(disp, pairs[:, 1], -push)
            cnt = np.zeros(n); np.add.at(cnt, pairs.ravel(), 1)
            disp /= np.maximum(cnt, 1)[:, None]
            disp = gaussian_filter1d(disp, 14.0, axis=0, mode="wrap") * 5.0
            C = C + disp * 0.5
        if done:
            break
        moved = True
        C = resample(C, STEP)
    if moved:
        print('  separated close sections, lap now', round(len(C) * STEP), 'm')
    return C
from matplotlib.path import Path as MPath
geo = {f['properties']['id']: f for f in json.load(open(SRC))['features']}
ALL = []
for T in TRACKS:
    ALL.append(T)
    R = dict(T); R['id'] = T['id'] + '_r'; R['name'] = T['name'] + ' Reverse'; R['reverse'] = not T['reverse']; R['is_reverse'] = True
    # elevation and tunnels were keyed to the forward lap; mirror their fractions
    R['elev'] = [(1 - f, h) for f, h in reversed(T['elev'])]
    R['tunnels'] = [(1 - b, 1 - a) for a, b in T['tunnels']]
    ALL.append(R)
for T in ALL:
    c = geo[T['src']]['geometry']['coordinates']
    lat0 = sum(p[1] for p in c) / len(c); lon0 = sum(p[0] for p in c) / len(c)
    P = np.array([((p[0] - lon0) * 111320 * math.cos(math.radians(lat0)), (p[1] - lat0) * 110540) for p in c]) * T['scale']
    if np.linalg.norm(P[0] - P[-1]) < 0.5: P = P[:-1]
    if T['reverse']:
        P = np.vstack([P[:1], P[1:][::-1]])
    C, L = catmull(P, STEP)
    C = smooth_closed(C, 2, 2)  # take the edge off digitising noise, keep hairpins
    C = separate(C, T)
    N = len(C)
    tang = np.roll(C, -1, 0) - np.roll(C, 1, 0); tang /= np.linalg.norm(tang, axis=1)[:, None]
    right = np.stack([tang[:, 1], -tang[:, 0]], 1)  # 2D (east, north): forward x right
    # signed curvature (+ = turning right)
    ang = np.arctan2(tang[:, 1], tang[:, 0])
    dang = np.angle(np.exp(1j * (np.roll(ang, -1) - np.roll(ang, 1))))
    curv = -dang / (2 * STEP)
    curv = smooth_closed(curv, 2, 2)
    frac = np.arange(N) / N
    ek = T['elev']; y = np.interp(frac, [e[0] for e in ek], [e[1] * T['scale'] for e in ek]); y = smooth_closed(y, 25, 3)
    tun = [(int(a * N), int((b - a) * N)) for a, b in T['tunnels']]
    # start line: the sample whose last 220 m and next 70 m are the straightest
    back, fwd = int(220 / STEP), int(70 / STEP)
    ac = np.abs(curv); score = np.array([max(ac[(i - back) % N], 0) for i in range(N)])
    win = np.array([ac.take(range(i - back, i + fwd), mode='wrap').max() for i in range(N)])
    s0 = int(np.argmin(win))
    C = np.roll(C, -s0, 0); tang = np.roll(tang, -s0, 0); right = np.roll(right, -s0, 0); curv = np.roll(curv, -s0); y = np.roll(y, -s0)
    tun = [((a - s0) % N, n) for a, n in tun]
    print('  start moved by', s0, 'max |curv| around grid', round(float(win[s0]), 4))
    # widths: base, wider on the grid straight
    half = np.full(N, T['width'] / 2)
    grid_len = int(260 / STEP)
    for i in range(-grid_len, int(40 / STEP)):
        half[i % N] = T['width'] / 2 + 1.5
    half = smooth_closed(half, 10, 2)
    # racing line: elastic band towards minimum curvature
    off = np.zeros(N); margin = 1.5; k = 7
    for it in range(600):
        Pt = C + right * off[:, None]
        tgt = 0.5 * (np.roll(Pt, k, 0) + np.roll(Pt, -k, 0))
        d = np.sum((tgt - Pt) * right, axis=1)
        off = np.clip(off + 0.5 * d, -(half - margin), half - margin)
    off = smooth_closed(off, 3, 2); off = np.clip(off, -(half - margin), half - margin)
    # curbs where the bend is tight enough: inside at the apex, outside on the exit
    curbs = []
    thr = 1 / 110.0; i = 0
    mask = np.abs(curv) > thr
    visited = np.zeros(N, bool)
    for i in range(N):
        if mask[i] and not mask[i - 1] and not visited[i]:
            j = i
            while mask[j % N] and j - i < N: visited[j % N] = True; j += 1
            if (j - i) * STEP < 8: continue
            side = 1 if curv[(i + j) // 2 % N] > 0 else -1  # +1: right side is inside
            a, b = i - 4, j + 4
            curbs.append([a % N, (b - a), side])            # inside curb
            ex = int(28 / STEP)
            curbs.append([(j - ex // 2) % N, ex + int(12 / STEP), -side])  # outside exit curb
    tunnels = [[int(a), int(n)] for a, n in tun]
    pts = np.stack([C[:, 0], y, -C[:, 1]], 1)  # godot: x east, y up, -z north
    # ground heightfield: follows the road, falls away into the water
    RES = 8.0; M = 320.0
    gx0, gz0 = pts[:, 0].min() - M, pts[:, 2].min() - M
    GW = int((pts[:, 0].max() + M - gx0) / RES) + 1; GH = int((pts[:, 2].max() + M - gz0) / RES) + 1
    XX, ZZ = np.meshgrid(gx0 + np.arange(GW) * RES, gz0 + np.arange(GH) * RES)
    Q = np.stack([XX.ravel(), ZZ.ravel()], 1)
    tree = cKDTree(pts[:, [0, 2]])
    dist, nidx = tree.query(Q)
    hnear = pts[nidx, 1]
    # lower envelope: ground may only rise gently away from every nearby stretch of road, so a
    # section of road never ends up buried under the ground that follows a higher section
    K = min(240, len(pts))
    dk, ik = tree.query(Q, k=K, distance_upper_bound=260.0)
    ok = np.isfinite(dk)
    ik = np.where(ok, ik, 0)
    wall = half[ik] + 9.0
    env = np.where(ok, pts[ik, 1] - 0.35 + np.maximum(0.0, dk - wall) * 0.45, np.inf).min(axis=1)
    Hm = gaussian_filter(hnear.reshape(GH, GW), 3.0).ravel()
    blend = np.clip((dist - 20) / 60, 0, 1)
    Hg = hnear * (1 - blend) + Hm * blend - 0.35
    Hg = np.minimum(Hg, env)
    wat = np.zeros(len(Q), bool)
    W = T['water']
    if W == 'lake':
        poly = MPath(pts[:, [0, 2]])
        wat = poly.contains_points(Q) & (dist > 38)
    elif W:
        wat = dist > 26
        for hp in W:
            dv = np.array([hp['dir'][0], -hp['dir'][1]]); dv /= np.linalg.norm(dv)
            wat &= (Q - pts[:, [0, 2]].mean(0)) @ dv > hp['off']
    depth = np.clip((dist - 26) / 18, 0, 1) * 4.2
    Hg = np.where(wat, np.minimum(Hg, -depth), Hg)
    ground = dict(x0=round(float(gx0), 2), z0=round(float(gz0), 2), res=RES, w=GW, h=GH, data=[round(float(v), 2) for v in Hg])
    data = dict(id=T['id'], name=T['name'], city=T['city'], inspired=T['inspired'], theme=T['theme'], laps=T['laps'], step=STEP,
                length=round(N * STEP, 1), count=N,
                pts=[round(float(v), 2) for v in pts.flatten()], half=[round(float(v), 2) for v in half],
                line=[round(float(v), 2) for v in off], curv=[round(float(v), 5) for v in curv],
                curbs=curbs, tunnels=tunnels, water=T['water'], ground=ground, reverse=bool(T.get('is_reverse', False)),
                bounds=[float(pts[:, 0].min()), float(pts[:, 2].min()), float(pts[:, 0].max()), float(pts[:, 2].max())])
    json.dump(data, open(f"{OUT}/{T['id']}.json", 'w'), separators=(',', ':'))
    print(T['id'], 'len', round(N * STEP), 'm  pts', N, 'curbs', len(curbs), 'minR', round(1 / max(np.abs(curv)), 1))
