"""Builds data/tracks/dragway.json: the drag strip for the drag campaign (build 33).

A long, dead-straight strip with a return road beside it, joined by two wide turns, so the
track is a closed loop like the circuits and every part of the game that walks a lap still
works. The start line sits 150 m into the strip; the longest drag (half a mile, 805 m) leaves
more than 500 m to stop in. Flat, no water, a wide two-lane strip.

  python3 tools/gen_dragway.py
"""
import json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import min_curv

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STEP = 2.0
STRIP = 1500.0     # metres of straight
R = 60.0           # radius of the turns at each end
START = 150.0      # start line, metres into the strip
WIDTH = 16.0       # the return road
STRIP_W = 28.0     # the strip: two lanes, room for the side camera inside the fences

# centreline in (east, north), driven north up the strip, back south on the return road
seg = []
for d in np.arange(0.0, STRIP, 0.25):
    seg.append((0.0, d))
for a in np.linspace(np.pi, 0.0, int(np.pi * R / 0.25), endpoint=False):
    seg.append((R + R * np.cos(a), STRIP + R * np.sin(a)))
for d in np.arange(STRIP, 0.0, -0.25):
    seg.append((2 * R, d))
for a in np.linspace(0.0, -np.pi, int(np.pi * R / 0.25), endpoint=False):
    seg.append((R + R * np.cos(a), R * np.sin(a)))
D = np.array(seg)
Dc = np.vstack([D, D[:1]])
s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Dc, axis=0), axis=1))])
N = int(round(s[-1] / STEP))
ts = np.linspace(0, s[-1], N, endpoint=False)
C = np.stack([np.interp(ts, s, Dc[:, 0]), np.interp(ts, s, Dc[:, 1])], 1)
s0 = int(round(START / STEP))
C = np.roll(C, -s0, 0)
tang = np.roll(C, -1, 0) - np.roll(C, 1, 0)
tang /= np.linalg.norm(tang, axis=1)[:, None]
ang = np.arctan2(tang[:, 1], tang[:, 0])
dang = np.angle(np.exp(1j * (np.roll(ang, -1) - np.roll(ang, 1))))
curv = -dang / (2 * STEP)
half = WIDTH / 2 + (STRIP_W - WIDTH) / 2 * np.clip((40.0 - C[:, 0]) / 40.0, 0.0, 1.0)
off = min_curv.solve(np.stack([C[:, 0], -C[:, 1]], 1), half)
# keep the line on the centre of the strip itself: the drag cars hold their own lanes
strip = np.abs(curv) < 1e-4
off = np.where(strip, 0.0, off)
curbs = []
mask = np.abs(curv) > 1 / 110.0
seen = np.zeros(N, bool)
for i in range(N):
    if mask[i] and not mask[i - 1] and not seen[i]:
        j = i
        while mask[j % N] and j - i < N:
            seen[j % N] = True
            j += 1
        side = 1 if curv[(i + j) // 2 % N] > 0 else -1
        curbs.append([(i - 4) % N, (j - i) + 8, side])
pts = np.stack([C[:, 0], np.zeros(N), -C[:, 1]], 1)
RES = 8.0
M = 320.0
gx0, gz0 = pts[:, 0].min() - M, pts[:, 2].min() - M
GW = int((pts[:, 0].max() + M - gx0) / RES) + 1
GH = int((pts[:, 2].max() + M - gz0) / RES) + 1
ground = dict(x0=round(float(gx0), 2), z0=round(float(gz0), 2), res=RES, w=GW, h=GH, data=[-0.35] * (GW * GH))
data = dict(id='dragway', name='Mesa Dragway', city='Desert Flats', inspired='a desert drag strip', theme='dragway', laps=1,
            step=STEP, length=round(N * STEP, 1), count=N,
            pts=[round(float(v), 2) for v in pts.flatten()], half=[round(float(v), 2) for v in half],
            line=[round(float(v), 2) for v in off], curv=[round(float(v), 5) for v in curv],
            curbs=curbs, tunnels=[], water=None, ground=ground, reverse=False,
            bounds=[float(pts[:, 0].min()), float(pts[:, 2].min()), float(pts[:, 0].max()), float(pts[:, 2].max())])
json.dump(data, open(ROOT + '/data/tracks/dragway.json', 'w'), separators=(',', ':'))
print('dragway len', round(N * STEP), 'm  pts', N, 'curbs', len(curbs))
