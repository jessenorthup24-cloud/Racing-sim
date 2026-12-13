"""Builds data/tracks/stuntpark.json: the Stunt Park test drive lot (build 113).

The park itself (ramps, platforms, the mega ramp and the Only Up climb) is built at runtime by
scripts/stunt_park.gd. This is only the shell every race needs: a closed perimeter road round a
big paved lot, flat, no water. The track builder leaves out the barrier on the inside of this
road, so the whole infield is open to drive.

  python3 tools/gen_stuntpark.py
"""
import json, os
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STEP = 2.0
HX, HZ = 190.0, 320.0   # half size of the loop (centreline)
R = 60.0                # corner radius
WIDTH = 16.0

# centreline (x, z), clockwise seen from above (x east, z south), starting mid east side heading north
pts = []
def line(a, b):
    a, b = np.array(a), np.array(b)
    n = max(1, int(np.linalg.norm(b - a) / 0.25))
    for t in np.linspace(0, 1, n, endpoint=False):
        pts.append(a + (b - a) * t)
def arc(c, a0, a1):
    n = int(abs(a1 - a0) * R / 0.25)
    for a in np.linspace(a0, a1, n, endpoint=False):
        pts.append(np.array([c[0] + R * np.cos(a), c[1] + R * np.sin(a)]))
# east side north (z decreasing), NE corner, north side west, NW corner, west side south, SW, south side east, SE
line((HX, 0.0), (HX, -HZ + R))
arc((HX - R, -HZ + R), 0.0, -np.pi / 2)
line((HX - R, -HZ), (-HX + R, -HZ))
arc((-HX + R, -HZ + R), -np.pi / 2, -np.pi)
line((-HX, -HZ + R), (-HX, HZ - R))
arc((-HX + R, HZ - R), np.pi, np.pi / 2)
line((-HX + R, HZ), (HX - R, HZ))
arc((HX - R, HZ - R), np.pi / 2, 0.0)
line((HX, HZ - R), (HX, 0.0))
D = np.array(pts)
Dc = np.vstack([D, D[:1]])
s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Dc, axis=0), axis=1))])
N = int(round(s[-1] / STEP))
ts = np.linspace(0, s[-1], N, endpoint=False)
C = np.stack([np.interp(ts, s, Dc[:, 0]), np.interp(ts, s, Dc[:, 1])], 1)
tang = np.roll(C, -1, 0) - np.roll(C, 1, 0)
tang /= np.linalg.norm(tang, axis=1)[:, None]
# heading in the x/-z plane, curvature sign as the circuits have it (> 0 turning right)
ang = np.arctan2(-tang[:, 1], tang[:, 0])
dang = np.angle(np.exp(1j * (np.roll(ang, -1) - np.roll(ang, 1))))
curv = -dang / (2 * STEP)
half = np.full(N, WIDTH / 2)
P = np.stack([C[:, 0], np.zeros(N), C[:, 1]], 1)
RES = 8.0
M = 320.0
gx0, gz0 = P[:, 0].min() - M, P[:, 2].min() - M
GW = int((P[:, 0].max() + M - gx0) / RES) + 1
GH = int((P[:, 2].max() + M - gz0) / RES) + 1
ground = dict(x0=round(float(gx0), 2), z0=round(float(gz0), 2), res=RES, w=GW, h=GH, data=[-0.35] * (GW * GH))
data = dict(id='stuntpark', name='Stunt Park', city='Mesa Flats', inspired='a stunt proving ground', theme='stuntpark', laps=1,
            step=STEP, length=round(N * STEP, 1), count=N,
            pts=[round(float(v), 2) for v in P.flatten()], half=[round(float(v), 2) for v in half],
            line=[0.0] * N, curv=[round(float(v), 5) for v in curv],
            curbs=[], tunnels=[], water=None, ground=ground, reverse=False,
            bounds=[float(P[:, 0].min()), float(P[:, 2].min()), float(P[:, 0].max()), float(P[:, 2].max())])
json.dump(data, open(ROOT + '/data/tracks/stuntpark.json', 'w'), separators=(',', ':'))
print('stuntpark len', round(N * STEP), 'm  pts', N, 'curv sum', round(float(curv.sum() * STEP), 3))
