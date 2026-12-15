"""Builds data/tracks/<route>.json for the point to point routes (update 83 onwards).

A route is laid out like a turtle drawing: straights and arcs of a given radius, start line at
distance 0. Before the line there is a 300 m run-up (the grid stands on it); after the finish a
300 m run-off. The game's lap code expects a closed loop, so a hidden leg joins the end of the
run-off back to the start of the run-up. The hidden leg is never built, drawn on the map or
reachable (barriers close the road at both ends), and the "p2p" block in the data says where
the built road, the checkpoints and the finish are.

Each route also has a reverse (<id>_r): the same road driven from the finish to the start.

  python3 tools/gen_routes.py [route ...]
"""
import json, math, os, sys
import numpy as np
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, gaussian_filter1d
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import min_curv

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = ROOT + '/data/tracks'
STEP = 2.0
PRE = 300.0     # run-up before the start line
RUN = 300.0     # run-off after the finish line

# ------------------------------------------------------------------ the routes
# segs: ('S', metres) straight, ('L'|'R', radius, degrees) arc. Distances in the notes below are
# from the start line. elev: (metres from start line, height). water: (from, to, side) with side
# +1 = sea on the right. tunnels: (from, to). marks: landmarks for the builder.
ROUTES = {
    'cape': dict(
        name='Cape Light Run', city='Cape Coast', inspired='a harbour to lighthouse coast road', theme='cape', width=11.5,
        segs=[
            ('S', 620),                                                                          # Harbour Front, 0-620
            ('L', 45, 72), ('S', 70), ('R', 38, 84), ('S', 80), ('R', 70, 28), ('R', 30, 58),   # Fisherman's Steps
            ('S', 120), ('L', 120, 30), ('S', 100),                                              # ... to 1350
            ('S', 90), ('L', 260, 34), ('S', 300),                                               # Cliff Gallery tunnel, to 1890
            ('S', 140), ('R', 520, 8), ('S', 80),                                                # Cove Bridge, checkpoint 1, to 2190
            ('R', 170, 48), ('S', 80), ('L', 150, 62), ('S', 70), ('R', 210, 44), ('S', 200),   # Corniche Sweepers
            ('L', 300, 30), ('S', 180),                                                          # ... to 3340
            ('L', 85, 66), ('S', 200),                                                           # Olive Grove, checkpoint 2, to 3640
            ('R', 120, 34), ('S', 220), ('L', 17, 168), ('S', 200), ('R', 75, 56), ('S', 200),  # Lighthouse Rise
            ('L', 220, 26), ('S', 120), ('R', 260, 22),                                          # ... to 4770
        ],                                                                                       # Cape Finish: straight to 5150
        finish=5150.0,
        cps=[1990.0, 3440.0],
        elev=[(-300, 2), (0, 2), (650, 3), (1350, 7), (1900, 12), (2200, 13), (2700, 19), (3300, 24), (3600, 27),
              (3950, 35), (4250, 41), (4650, 47), (5000, 46), (5450, 46)],
        water=[(-300, 640, -1), (1900, 3330, 1), (4700, 5450, 1)],
        tunnels=[(1440, 1880)],
        marks=[dict(type='lighthouse', s=5290, side=-1, off=34), dict(type='yachts', s0=-250, s1=600, side=-1),
               dict(type='bridge', s0=2040, s1=2160), dict(type='olives', s0=3440, s1=3900)],
    ),
    # update 85: the neon strip, downtown blocks, a flyover out of town and a desert climb to the lookout
    'summit': dict(
        name='Strip to Summit', city='Vegas Ridge', inspired='a casino strip out to a desert lookout', theme='summit', width=12.5,
        segs=[
            ('S', 1100), ('R', 35, 90), ('S', 345),                                              # The Strip, to 1500
            ('L', 30, 90), ('S', 180), ('R', 30, 90), ('S', 200), ('L', 32, 90), ('S', 160),
            ('R', 35, 90), ('S', 161),                                                           # Downtown Blocks, to 2400
            ('S', 100),                                                                          # Convention Plaza, checkpoint 1
            ('L', 420, 110), ('S', 294),                                                         # The Flyover, to 3600
            ('R', 600, 18), ('S', 500), ('L', 500, 20), ('S', 740),                              # Desert Highway, checkpoint 2, to 5203
            ('R', 22, 170), ('S', 120), ('L', 20, 175), ('S', 120), ('R', 22, 170), ('S', 130),
            ('L', 18, 160),                                                                      # Summit Switchback, to 5814
        ],                                                                                       # Overlook Finish: straight to 6100
        finish=6100.0,
        cps=[2420.0, 4600.0],
        elev=[(-300, 0), (0, 0), (2400, 1), (2560, 2), (3000, 14), (3350, 18), (3700, 12), (4300, 10), (5200, 13),
              (5900, 38), (6400, 38)],
        deck=[(2600, 3560, 0.0)],
        water=[],
        tunnels=[],
        marks=[dict(type='billboards', s0=-200, s1=2400), dict(type='bridge', s0=2600, s1=3560),
               dict(type='mesas', s0=3700, s1=5800), dict(type='lookout', s=6160, side=1)],
    ),
    # update 87: glass towers, a tunnel under the bay, the skyway bridge, the container port
    'bay': dict(
        name='Bay Tunnel Express', city='Marina Bay', inspired='a city to port run under the bay', theme='bay', width=12.0,
        segs=[
            ('S', 360), ('L', 40, 90), ('S', 110), ('R', 40, 90), ('S', 120), ('L', 50, 90), ('S', 100),   # Financial District, to 894
            ('S', 200), ('R', 500, 25), ('S', 150), ('L', 500, 25), ('S', 130),                          # Bay Tunnel, to 1810
            ('S', 150),                                                                                  # Tunnel Exit, checkpoint 1
            ('L', 120, 60), ('S', 300), ('R', 700, 40), ('S', 400), ('L', 150, 50),                      # Skyway Bridge, to 3406
            ('S', 200), ('R', 30, 90),                                                                   # Port Gate, checkpoint 2
            ('S', 150), ('L', 25, 90), ('S', 120), ('R', 60, 35), ('L', 60, 35), ('S', 160), ('R', 25, 90),
            ('S', 200), ('L', 40, 60), ('R', 40, 60), ('S', 140), ('R', 28, 90), ('S', 160),             # Container Yard, to 4863
            ('L', 300, 25),                                                                              # Quay Finish: straight to 5600
        ],
        finish=5600.0,
        cps=[1900.0, 3560.0],
        elev=[(-300, 6), (0, 6), (900, 4), (1000, 1.0), (1100, -8), (1200, -15), (1350, -18), (1500, -15), (1600, -8),
              (1720, 1.0), (1800, 3), (1960, 4), (2200, 10), (2500, 22), (3000, 22), (3300, 12), (3606, 3), (5900, 3)],
        deck=[(2150, 3350, -6.0)],
        water=[(1080, 1640, 0), (2150, 3350, 0), (4870, 5900, -1)],
        tunnels=[(1000, 1720)],
        marks=[dict(type='bridge', s0=2150, s1=3350), dict(type='pylons', s=2750),
               dict(type='containers', s0=3620, s1=4870), dict(type='cranes', s0=3620, s1=4870),
               dict(type='ships', s0=4870, s1=5800, side=-1)],
    ),
    # update 88: a lake village, the shore road, the mill bridge, the rollers and the pine switchbacks up to the ridge lodge
    'ridge': dict(
        name='Ridgeline Lakes', city='Lakeside', inspired='a lake village road up to a ridge lodge', theme='ridge', width=10.0,
        segs=[
            ('S', 380), ('R', 120, 45), ('S', 126),                                              # Village Green, to 600
            ('L', 200, 40), ('S', 120), ('R', 180, 45), ('S', 150), ('L', 220, 35), ('S', 140),
            ('R', 150, 50), ('S', 100), ('L', 250, 30), ('S', 13),                               # Lakeshore, to 1800
            ('S', 50), ('R', 300, 8), ('S', 58),                                                 # Mill Bridge, checkpoint 1, to 1950
            ('S', 300), ('L', 600, 10), ('S', 300), ('R', 600, 10), ('S', 240),                  # The Rollers, to 3000
            ('L', 30, 150), ('S', 140), ('R', 28, 160), ('S', 140), ('L', 18, 180), ('S', 140),
            ('R', 28, 160), ('S', 140), ('L', 30, 150), ('S', 120), ('R', 200, 30), ('S', 45),   # Pine Switchbacks, to 4200
            ('S', 250), ('R', 400, 20), ('S', 200), ('L', 300, 25),                              # Ridge Run
        ],                                                                                       # Lodge Finish: straight to 5000
        finish=5000.0,
        cps=[1880.0, 4200.0],
        elev=[(-300, 2), (0, 2), (600, 3), (1780, 4), (1840, 7), (1930, 7), (1990, 8),
              (2060, 9), (2160, 13), (2270, 10), (2380, 15), (2490, 12), (2600, 18), (2720, 15), (2840, 21), (2940, 19),
              (3000, 20), (4200, 52), (4700, 58), (5000, 60), (5300, 60)],
        deck=[(1830, 1945, -3.0)],
        water=[(600, 1790, -1), (1835, 1940, 0)],
        tunnels=[],
        marks=[dict(type='bridge', s0=1830, s1=1945), dict(type='yachts', s0=650, s1=1750, side=-1, size=0.4),
               dict(type='pines', s0=2950, s1=4300), dict(type='lodge', s=5130, side=1)],
    ),
    # update 89: the palm seafront, the marina chicane, the lagoon causeway, then the dunes to the beach fort
    'dunes': dict(
        name='Dune Coast Dash', city='Corniche Coast', inspired='a seafront and dune road to a beach fort', theme='dunes', width=12.5,
        segs=[
            ('S', 900), ('L', 400, 40), ('S', 221),                                              # Palm Boulevard, to 1400
            ('R', 40, 70), ('L', 40, 70), ('S', 150), ('R', 200, 30), ('S', 147),               # Marina Chicane, to 1900
            ('S', 100),                                                                          # Lagoon, checkpoint 1
            ('L', 800, 25), ('S', 300), ('R', 900, 20), ('S', 237),                              # The Causeway, to 3200
            ('S', 120), ('R', 25, 90), ('S', 41),                                                # Dune Gate, checkpoint 2, to 3400
            ('L', 80, 60), ('R', 80, 60), ('S', 150), ('L', 70, 70), ('R', 90, 50), ('S', 120),
            ('L', 60, 80), ('S', 200), ('R', 150, 40), ('R', 100, 40), ('R', 50, 50), ('R', 30, 50),
            ('S', 120), ('L', 120, 60), ('S', 200), ('R', 200, 30), ('S', 219),                  # Dune Road, to 5300
            ('L', 300, 25),                                                                      # Fort Finish: straight to 6000
        ],
        finish=6000.0,
        cps=[2000.0, 3400.0],
        elev=[(-300, 3), (0, 3), (1400, 3), (1900, 4), (2000, 3), (2100, 2.5), (3100, 2.5), (3250, 4), (3400, 6),
              (3700, 12), (3950, 16), (4100, 22), (4250, 17), (4600, 20), (5000, 23), (5300, 18), (5600, 8), (6000, 5), (6300, 5)],
        deck=[(2020, 3180, -3.0)],
        water=[(-300, 1400, -1), (2000, 3200, 0), (5350, 6300, 1)],
        tunnels=[],
        marks=[dict(type='yachts', s0=1450, s1=1850, side=-1, size=0.6), dict(type='bridge', s0=2020, s1=3180),
               dict(type='dunes', s0=3300, s1=5400), dict(type='fort', s=6120, side=-1)],
    ),
    # update 84: downhill from the hilltop citadel through the walled old town to the sea wall
    'citadel': dict(
        name='Citadel Descent', city='Castel Alto', inspired='a fortress town road down to the harbour', theme='citadel', width=11.0,
        segs=[
            ('S', 180), ('R', 40, 85), ('S', 120),                                               # Citadel Gate, to 360
            ('L', 90, 40), ('S', 150), ('R', 60, 45), ('L', 55, 50), ('S', 160), ('R', 140, 30),
            ('S', 250),                                                                          # Rampart Road, to 1150
            ('L', 18, 175), ('S', 140),                                                          # Clock Tower Square, to 1345
            ('R', 50, 80), ('S', 120), ('L', 35, 90), ('S', 80),                                 # Market Lane, checkpoint 1, to 1670
            ('R', 30, 90), ('S', 110), ('L', 30, 90), ('S', 90), ('R', 28, 90), ('S', 130),
            ('L', 160, 25), ('S', 140), ('L', 32, 90), ('S', 100), ('R', 35, 95), ('S', 150),
            ('L', 45, 70), ('S', 140),                                                           # The Steps, to 2900
            ('S', 100),                                                                          # Old Gate, checkpoint 2, to 3000
            ('R', 120, 40), ('S', 380), ('L', 140, 45), ('L', 70, 40), ('S', 200), ('R', 90, 55),  # Boulevard Drop, to 3910
            ('S', 300), ('L', 300, 15),                                                          # Sea Wall: straight to 4600
        ],
        finish=4600.0,
        cps=[1620.0, 2960.0],
        elev=[(-300, 66), (0, 64), (380, 60), (1150, 44), (1350, 42), (1650, 38), (2300, 30), (2900, 21), (3050, 19),
              (3600, 10), (3950, 3), (4600, 2), (4900, 2)],
        water=[(3920, 4900, 1)],
        tunnels=[],
        marks=[dict(type='ramparts', s0=-300, s1=60, side=0), dict(type='gate', s=70), dict(type='ramparts', s0=380, s1=1130, side=-1),
               dict(type='clocktower', s=1178, side=-1, off=18), dict(type='awnings', s0=1380, s1=1670),
               dict(type='housebridge', s=2172), dict(type='gate', s=2930), dict(type='boulevard', s0=3060, s1=3900)],
    ),
    # rally (update 112): a gravel forest stage with crests and jumps, hairpins down the hill, a creek bridge,
    # quick valley flicks, a big jump, square corners and a long left to the flying finish.
    # Build 135 (Jesse: "it doesnt feel like a rally game. Even the track doesnt sell to me as a rally
    # track"): rebuilt as a real stage. 6 m wide (was 8.5), 2.8 km (was 4.4), a bend every 105 m on
    # average (was 170) and most of them running straight into the next, so the co-driver calls
    # "into"; short straights, crests that hide the next bend, hairpins down a steep hillside.
    'pinewood': dict(
        name='Pinewood Pass', city='Kettle Forest', inspired='a gravel forest stage', theme='forest', width=6.0, surface='gravel',
        segs=[
            ('S', 110),                                                                          # Forest Gate, to 110
            ('L', 60, 45), ('S', 25), ('R', 45, 60), ('S', 20), ('L', 35, 70), ('S', 40),
            ('R', 80, 35), ('S', 30), ('L', 50, 50), ('S', 75),                                  # The Esses, Gate Jump, to 530
            ('R', 28, 85), ('S', 45), ('L', 70, 40), ('S', 35), ('R', 55, 50), ('S', 25),
            ('L', 40, 70), ('S', 85), ('R', 120, 25), ('S', 40),                                 # Crest Run, Birch Crest, to 999
            ('L', 16, 165), ('S', 60), ('R', 16, 165), ('S', 55), ('L', 18, 160), ('S', 45),
            ('R', 45, 70), ('S', 55),                                                            # Hairpin Hill, checkpoint 1, to 1412
            ('S', 30), ('R', 400, 8), ('S', 30),                                                 # Creek Bridge, to 1527
            ('R', 60, 45), ('L', 50, 55), ('S', 20), ('R', 40, 65), ('L', 65, 40), ('S', 30),
            ('R', 90, 30), ('S', 40), ('L', 35, 80), ('S', 120),                                 # Valley Flicks, Big Jump, to 2019
            ('R', 20, 90), ('S', 60), ('L', 20, 90), ('S', 70), ('R', 28, 95), ('S', 40),
            ('L', 55, 110), ('S', 50),                                                           # Sawmill Squares, checkpoint 2, to 2454
            ('R', 70, 50), ('S', 30), ('L', 45, 65), ('S', 50), ('R', 110, 30),                  # Long Left
        ],                                                                                       # Flying finish: straight to 2844
        finish=2844.0,
        cps=[1385.0, 2080.0],
        # (rework, Dec 13: Jesse found it flat) a real hill road: up a wooded hillside from the valley,
        # along a ridge, down the switchbacks into the creek gorge, and out up the far side
        elev=[(-300, 26), (0, 27), (110, 29), (300, 37), (530, 47), (700, 54), (850, 59), (999, 62), (1060, 57),
              (1130, 48), (1200, 39), (1280, 28), (1360, 18), (1430, 11), (1442, 10), (1497, 10), (1530, 11),
              (1650, 18), (1800, 27), (1930, 35), (2019, 40), (2200, 45), (2350, 47), (2454, 45), (2600, 40),
              (2750, 35), (2844, 33), (3144, 32)],
        # the hillside across the road (metres from the start, rise per metre to the right of travel, fall
        # per metre both ways from a ridge): a positive slope climbs away on the right and drops on the left
        side=[(-300, 0.0, -0.12), (80, 0.0, -0.1), (180, 0.42, 0.0), (600, 0.42, 0.0), (700, 0.0, 0.2), (940, 0.0, 0.2),
              (1000, 0.0, 0.0), (1300, 0.0, -0.1), (1380, 0.0, -0.35), (1520, 0.0, -0.35), (1600, -0.38, 0.0),
              (1980, -0.38, 0.0), (2060, 0.0, 0.1), (2400, 0.0, 0.1), (2480, 0.3, 0.0), (3144, 0.3, 0.0)],
        terrain=dict(seed=7, hills=46.0, rim=40.0, creek=(1470, -2.4)),
        # (metres from the start line, height, run-up, drop): a kicker on the smoothed road, the drop
        # shorter than the run-up so the car leaves the ground at speed
        jumps=[(495, 1.5, 28, 15), (600, 1.2, 26, 14), (865, 1.0, 30, 26), (1960, 2.3, 34, 17), (2170, 0.8, 26, 22),
               (2760, 0.9, 30, 24)],
        deck=[(1442, 1497, -2.0)],
        water=[],
        tunnels=[],
        marks=[dict(type='pines', s0=-250, s1=3094), dict(type='bridge', s0=1442, s1=1497), dict(type='lodge', s=2974, side=1)],
    ),
}


# ------------------------------------------------------------------ geometry
def turtle(segs, start=(0.0, 0.0), heading=0.0, ds=0.25):
    """Polyline (east, north) for a list of segments, sampled every ds metres."""
    x, y = start
    h = heading
    pts = [(x, y)]
    for sg in segs:
        if sg[0] == 'S':
            n = max(1, int(sg[1] / ds))
            for _ in range(n):
                x += math.cos(h) * sg[1] / n
                y += math.sin(h) * sg[1] / n
                pts.append((x, y))
        else:
            r, deg = sg[1], sg[2]
            turn = math.radians(deg) * (1 if sg[0] == 'L' else -1)
            arc = r * abs(turn)
            n = max(2, int(arc / ds))
            for _ in range(n):
                h += turn / n
                x += math.cos(h) * arc / n
                y += math.sin(h) * arc / n
                pts.append((x, y))
    return np.array(pts), h


def arclen(P):
    return np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])


def resample_open(P, step):
    s = arclen(P)
    N = int(round(s[-1] / step))
    ts = np.linspace(0, s[-1], N + 1)
    return np.stack([np.interp(ts, s, P[:, 0]), np.interp(ts, s, P[:, 1])], 1)


def mirror_segs(segs):
    out = []
    for sg in reversed(segs):
        if sg[0] == 'S':
            out.append(sg)
        else:
            out.append(('R' if sg[0] == 'L' else 'L', sg[1], sg[2]))
    return out


def waves(Q, seed, wavelength, count=24):
    """Smooth rolling noise in world space, about -1..1: a sum of plane waves in random directions."""
    rng = np.random.default_rng(seed)
    out = np.zeros(len(Q))
    for _ in range(count):
        a = rng.uniform(0, 2 * math.pi)
        k = 2 * math.pi / (wavelength * rng.uniform(0.7, 1.4))
        out += np.sin((Q[:, 0] * math.cos(a) + Q[:, 1] * math.sin(a)) * k + rng.uniform(0, 2 * math.pi))
    return out / math.sqrt(count / 2)


def terrain_ground(Q, P2, Yg, half, sr, tang, side, TR, dist_g, nidx):
    """Hill country round a stage (rework, Dec 13): the road is cut into the hillside, the ground
    climbs away on one side and drops on the other (or falls both ways off a ridge, or rises both
    ways in a gorge), rolling hills further out rising to a rim, a creek in the gorge under the
    bridge, and a flat shoulder and banks either side of the road, so it always sits clear."""
    seed = TR.get('seed', 1)
    gt = cKDTree(P2[:, [0, 2]])
    # where each point sits against its nearest road sample: how far along, and how far to the right
    rgt = np.stack([tang[nidx, 1], -tang[nidx, 0]], 1)                  # right of travel, (east, north)
    rel = np.stack([Q[:, 0] - P2[nidx, 0], -(Q[:, 1] - P2[nidx, 2])], 1)
    lat = (rel * rgt).sum(1)
    sk = np.array([a for a, b, c in side], float)
    sl = np.interp(sr[nidx], sk, [b for a, b, c in side])
    cr = np.interp(sr[nidx], sk, [c for a, b, c in side])
    # the road's own height near the point: a soft average over the road close by, so the slope
    # between two switchbacks is one hillside and not a step
    dk, ik = gt.query(Q, k=48, distance_upper_bound=320.0)
    ok = np.isfinite(dk)
    ik = np.where(ok, ik, 0)
    wgt = np.where(ok, 1.0 / (dk + 6.0) ** 3, 0.0)
    near_y = (wgt * Yg[ik]).sum(1) / np.maximum(wgt.sum(1), 1e-12)
    wide = np.where(ok, 1.0 / (dk + 60.0) ** 2, 0.0)
    region = (wide * Yg[ik]).sum(1) / np.maximum(wide.sum(1), 1e-12)
    region = np.where(ok.any(1), region, Yg[nidx])
    lc = 150.0 * np.tanh(lat / 150.0)
    d = dist_g
    # the hillside across the road counts near it only, fading out before two stretches of road
    # far apart can disagree about which way it faces
    near = near_y + (sl * lc - cr * np.abs(lc)) * np.exp(-(d / 110.0) ** 2)
    hills = TR.get('hills', 40.0) * (0.6 * waves(Q, seed, 620, 40) + 0.3 * waves(Q, seed + 1, 230, 40) + 0.12 * waves(Q, seed + 2, 90, 40))
    far = region + hills * np.clip((d - 40) / 380, 0, 1) ** 1.2
    far += TR.get('rim', 30.0) * np.clip((d - 260) / 300, 0, 1) ** 1.5
    wn = np.exp(-(d / 130.0) ** 2)
    T = near * wn + far * (1 - wn)
    T = np.maximum(T, -0.3)                      # no lakes but the creek
    GH, GW = TR['shape']
    T = gaussian_filter(T.reshape(GH, GW), 2.5).ravel()
    # lumps and hollows on the forest floor
    T += 1.4 * waves(Q, seed + 3, 34, 48) * np.clip((d - 14) / 30, 0, 1)
    T = np.maximum(T, -0.3)
    # the creek gorge: a winding stream through the bridge, the ground falling to it on both banks
    cs, cy = TR.get('creek', (None, 0))
    wat = np.zeros(len(Q), bool)
    if cs is not None:
        j = int(np.argmin(np.abs(sr - cs)))
        f = np.array([tang[j, 0], tang[j, 1]])
        n = np.array([f[1], -f[0]])
        t = np.linspace(-900, 900, 1200)
        cx = P2[j, 0] + n[0] * t + f[0] * 22 * np.sin(t / 95.0) * np.clip(np.abs(t) / 40, 0, 1)
        cz = -P2[j, 2] + n[1] * t + f[1] * 22 * np.sin(t / 95.0) * np.clip(np.abs(t) / 40, 0, 1)
        ct = cKDTree(np.stack([cx, -cz], 1))
        dc, _ = ct.query(Q)
        bank = cy + 0.4 + np.maximum(0.0, dc - 7.0) * 0.55
        T = np.minimum(T, bank)
        wat = dc < 6.5
    # the road corridor: a flat shoulder to the banks, then a cutting up into the hill or an
    # embankment down off it, never steeper than the road allows
    K = min(160, len(P2))
    dk, ik = gt.query(Q, k=K, distance_upper_bound=200.0)
    ok = np.isfinite(dk)
    ik = np.where(ok, ik, 0)
    flat = half[ik] + 9.5
    over = np.maximum(0.0, dk - flat)
    upper = np.where(ok, Yg[ik] - 0.35 + over * 0.95, np.inf).min(1)
    lower = np.where(ok, Yg[ik] - 0.35 - over * 0.8, -np.inf).max(1)
    H = np.minimum(upper, np.maximum(lower, T))
    if cs is not None:
        H = np.where(wat & (H < cy + 1.5), np.minimum(H, cy), H)
    return H


def build(rid, R, reverse=False):
    segs = R['segs']
    total = sum(sg[1] if sg[0] == 'S' else sg[1] * math.radians(sg[2]) for sg in segs)
    finish = R['finish']
    end = finish + RUN            # metres of road after the start line
    elev = R['elev']
    water = R['water']
    tunnels = R['tunnels']
    side = list(R.get('side', []))     # cross slope of the hillside (terrain routes)
    deck = list(R.get('deck', []))     # (from, to, ground height): a raised road, the ground stays low under it
    bed = list(R.get('bed', []))       # (from, to, ground height): ground set to this over a sunken road (a tunnel under the bay)
    cps = list(R['cps'])
    jumps = list(R.get('jumps', []))   # (s, height, run-up, drop)
    marks = [dict(m) for m in R['marks']]
    if reverse:
        # driven from the finish back to the start: the old run-off becomes the run-up
        def rs(s):
            return finish - s
        elev = [(rs(s), h) for s, h in reversed(elev)]
        water = [(rs(b), rs(a), -side) for a, b, side in water]
        tunnels = [(rs(b), rs(a)) for a, b in tunnels]
        deck = [(rs(b), rs(a), g) for a, b, g in deck]
        side = [(rs(s_), -sl, cr) for s_, sl, cr in reversed(side)]
        bed = [(rs(b), rs(a), g) for a, b, g in bed]
        cps = sorted(rs(c) for c in cps)
        # driven the other way a kicker's run-up and drop swap, so it still throws the car up
        jumps = [(rs(js), h, wd + 6, max(wu - 10, 12)) for js, h, wu, wd in jumps]
        for m in marks:
            if 's' in m:
                m['s'] = rs(m['s'])
            if 's0' in m:
                m['s0'], m['s1'] = rs(m['s1']), rs(m['s0'])
            if 'side' in m:
                m['side'] = -m['side']
    # the drawn road, always laid out forwards: run-up, the route, straight run-off to the end
    tail = end - total
    body = [('S', PRE)] + segs + ([('S', tail)] if tail > 1 else [])
    P, _ = turtle(body)
    P = P[arclen(P) <= PRE + end + 0.01]
    if reverse:
        P = P[::-1].copy()      # RUN == PRE, so the start line still sits PRE metres in
    line_at = PRE
    C = resample_open(P, STEP)
    s0 = int(round(line_at / STEP))
    # take the edges off the arcs so corners ease in and out (a spiral, roughly)
    Cs = C.copy()
    Cs[1:-1] = gaussian_filter1d(C, 4.0, axis=0, mode='nearest')[1:-1]
    C = resample_open(Cs, STEP)
    built = len(C)
    # hidden leg back to the start of the run-up: a Hermite curve
    a, b = C[-1], C[0]
    ta = C[-1] - C[-2]; ta /= np.linalg.norm(ta)
    tb = C[1] - C[0]; tb /= np.linalg.norm(tb)
    dist = np.linalg.norm(b - a)
    m = max(dist, 400.0) * 1.2
    t = np.linspace(0, 1, 2000)[:, None]
    H = (2 * t**3 - 3 * t**2 + 1) * a + (t**3 - 2 * t**2 + t) * m * ta + (-2 * t**3 + 3 * t**2) * b + (t**3 - t**2) * m * tb
    Hs = resample_open(H, STEP)[1:-1]
    hidden = len(Hs)
    F = np.vstack([C, Hs])
    N = len(F)
    # index 0 = the start line
    F = np.roll(F, -s0, 0)
    pre = s0                       # built samples before the line (at the end of the array)
    end_i = built - 1 - s0         # last built sample after the line
    tang = np.roll(F, -1, 0) - np.roll(F, 1, 0); tang /= np.linalg.norm(tang, axis=1)[:, None]
    ang = np.arctan2(tang[:, 1], tang[:, 0])
    dang = np.angle(np.exp(1j * (np.roll(ang, -1) - np.roll(ang, 1))))
    curv = -dang / (2 * STEP)
    live = np.zeros(N, bool)
    live[:end_i + 1] = True
    live[N - pre:] = True
    # s along the route for every sample (negative on the run-up); hidden samples get NaN
    sr = np.full(N, np.nan)
    sr[:end_i + 1] = np.arange(end_i + 1) * STEP
    sr[N - pre:] = (np.arange(pre) - pre) * STEP
    # height
    ek = np.array(elev, float)
    y = np.zeros(N)
    y[live] = np.interp(sr[live], ek[:, 0], ek[:, 1])
    # hidden leg: straight blend from the end height to the run-up height
    hid = np.where(~live)[0]
    if len(hid):
        y[hid] = np.linspace(y[end_i], y[N - pre], len(hid))
    yl = np.concatenate([y[N - pre:], y[:end_i + 1]])
    yl = gaussian_filter1d(yl, 12.0, mode='nearest')
    y[N - pre:] = yl[:pre]
    y[:end_i + 1] = yl[pre:]
    # crests and jumps (rally, update 112) go on after the smoothing so they keep their shape
    for js, jh, wu, wd in jumps:
        for i in np.where(live)[0]:
            x = sr[i] - js
            if -wu <= x <= 0:
                y[i] += jh * (1 - math.cos(math.pi * (x + wu) / wu)) / 2
            elif 0 < x <= wd:
                y[i] += jh * (1 + math.cos(math.pi * x / wd)) / 2
    half = np.full(N, R['width'] / 2)
    for i in range(N - int(140 / STEP), N):
        half[i] += 1.2               # a little wider where the grid stands
    for i in range(0, int(30 / STEP)):
        half[i] += 1.2
    half = gaussian_filter1d(half, 6.0, mode='wrap')
    off = min_curv.solve(np.stack([F[:, 0], -F[:, 1]], 1), half)
    # kerbs at tight bends, on built road only
    curbs = []
    thr = 1 / 110.0
    mask = (np.abs(curv) > thr) & live & (R.get('surface', 'tarmac') != 'gravel')   # no kerbs on a gravel stage
    seen = np.zeros(N, bool)
    for i in range(N):
        if mask[i] and not mask[i - 1] and not seen[i]:
            j = i
            while mask[j % N] and j - i < N:
                seen[j % N] = True
                j += 1
            if (j - i) * STEP < 8:
                continue
            side = 1 if curv[(i + j) // 2 % N] > 0 else -1
            a0, b0 = i - 4, j + 4
            curbs.append([a0 % N, b0 - a0, side])
            ex = int(28 / STEP)
            curbs.append([(j - ex // 2) % N, ex + int(12 / STEP), -side])
    def s2i(s):
        return int(round(s / STEP)) % N
    tun = [[s2i(a), int(round((b - a) / STEP))] for a, b in tunnels]
    pts = np.stack([F[:, 0], y, -F[:, 1]], 1)
    # overlap check on the built road
    L = np.where(live)[0]
    tree = cKDTree(pts[L][:, [0, 2]])
    pairs = tree.query_pairs(R['width'] + 2 * 8.0 + 6.0, output_type='ndarray')
    bad = 0
    for p, q in pairs:
        i, j = L[p], L[q]
        g = abs(int(sr[i] - sr[j])) / STEP
        if g > 60 and abs(y[i] - y[j]) < 9.0:
            bad += 1
    rmin = 1 / max(np.abs(curv[live]).max(), 1e-6)
    # ground: from built road only
    RES = 8.0
    M = 560.0 if R.get('terrain') else 340.0
    P2 = pts[L]
    gx0, gz0 = P2[:, 0].min() - M, P2[:, 2].min() - M
    GW = int((P2[:, 0].max() + M - gx0) / RES) + 1
    GH = int((P2[:, 2].max() + M - gz0) / RES) + 1
    XX, ZZ = np.meshgrid(gx0 + np.arange(GW) * RES, gz0 + np.arange(GH) * RES)
    Q = np.stack([XX.ravel(), ZZ.ravel()], 1)
    gt = cKDTree(P2[:, [0, 2]])
    dist_g, nidx = gt.query(Q)
    Yg = P2[:, 1].copy()             # the height the ground follows next to the road
    for a0, b0, gh in deck:
        dm = (sr[L] >= a0) & (sr[L] <= b0)
        Yg[dm] = np.minimum(Yg[dm], gh)
    for a0, b0, gh in bed:
        dm = (sr[L] >= a0) & (sr[L] <= b0)
        Yg[dm] = gh
    hnear = Yg[nidx]
    K = min(240, len(P2))
    dk, ik = gt.query(Q, k=K, distance_upper_bound=260.0)
    ok = np.isfinite(dk)
    ik = np.where(ok, ik, 0)
    wall = half[L][ik] + 9.0
    env = np.where(ok, Yg[ik] - 0.35 + np.maximum(0.0, dk - wall) * 0.45, np.inf).min(axis=1)
    Hm = gaussian_filter(hnear.reshape(GH, GW), 3.0).ravel()
    blend = np.clip((dist_g - 20) / 60, 0, 1)
    Hg = hnear * (1 - blend) + Hm * blend - 0.35
    Hg = np.minimum(Hg, env)
    wat = np.zeros(len(Q), bool)
    if water:
        sn = sr[L][nidx]
        rgt = np.stack([tang[L][nidx, 1], -tang[L][nidx, 0]], 1)          # right of travel, (east, north)
        rel = np.stack([Q[:, 0] - P2[nidx, 0], -(Q[:, 1] - P2[nidx, 2])], 1)
        lat = (rel * rgt).sum(1)
        for a0, b0, side in water:
            wat |= (sn >= a0) & (sn <= b0) & ((side == 0) | (lat * side > 0)) & (dist_g > 26)
        # keep water out of pockets on the land side of other road
        wat = gaussian_filter(wat.reshape(GH, GW).astype(float), 4.0).ravel() > 0.5
    depth = np.clip((dist_g - 26) / 18, 0, 1) * 4.2
    Hg = np.where(wat, np.minimum(Hg, -depth), Hg)
    if R.get('terrain'):
        TR = dict(R['terrain'])
        TR['shape'] = (GH, GW)
        if reverse:
            TR['creek'] = (finish - TR['creek'][0], TR['creek'][1])
        Hg = terrain_ground(Q, P2, Yg, half[L], sr[L], tang[L], side, TR, dist_g, nidx)
    ground = dict(x0=round(float(gx0), 2), z0=round(float(gz0), 2), res=RES, w=GW, h=GH, data=[round(float(v), 2) for v in Hg])
    p2p = dict(pre=pre, end=end_i, finish=s2i(finish), cps=[s2i(c) for c in cps], route=round(finish, 1))
    for mk in marks:
        for k in ('s', 's0', 's1'):
            if k in mk:
                mk[k + '_i'] = s2i(mk[k])
    nm = R['name'] + (' Reverse' if reverse else '')
    data = dict(id=rid, name=nm, city=R['city'], inspired=R['inspired'], theme=R['theme'], laps=1, step=STEP,
                length=round(N * STEP, 1), count=N,
                pts=[round(float(v), 2) for v in pts.flatten()], half=[round(float(v), 2) for v in half],
                line=[round(float(v), 2) for v in off], curv=[round(float(v), 5) for v in curv],
                curbs=curbs, tunnels=tun, water=('sea' if water or R.get('terrain', {}).get('creek') else None), ground=ground, reverse=reverse,
                bounds=[float(P2[:, 0].min()), float(P2[:, 2].min()), float(P2[:, 0].max()), float(P2[:, 2].max())],
                p2p=p2p, marks=marks)
    if R.get('surface'):
        data['surface'] = R['surface']
        data['jumps'] = [[s2i(js), round(jh, 2)] for js, jh, wu, wd in sorted(jumps)]
    json.dump(data, open(f'{OUT}/{rid}.json', 'w'), separators=(',', ':'))
    print(f'{rid}: route {finish:.0f} m (segments {total:.0f} m), built {len(L) * STEP:.0f} m, hidden {hidden * STEP:.0f} m, '
          f'min radius {rmin:.1f} m, overlaps {bad}, climb {ek[:, 1].max() - ek[:, 1].min():.0f} m, '
          f'ground {GW}x{GH}, size {np.ptp(P2[:, 0]):.0f} x {np.ptp(P2[:, 2]):.0f} m')


if __name__ == '__main__':
    want = sys.argv[1:] or list(ROUTES)
    for rid in want:
        build(rid, ROUTES[rid])
        build(rid + '_r', ROUTES[rid], reverse=True)
