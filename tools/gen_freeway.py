"""Builds data/tracks/freeway.json: Freeway Loop (build 151), a free drive on a big desert-metro
freeway with traffic (Jesse: "an extremely large Highway loop system/network that feels and
looks like a real freeway ... Real AI traffic driving these merging in and out").

The centreline is the middle of the median. Carriageway A drives the data's way round on the
right of it (+right, w > 0), carriageway B the other way on the left (w < 0), US style: keep
right, exits and entrances on the right, the median edge line yellow.

Cross section of one carriageway (metres from the centreline):
  0.0 .. 0.35   half the median barrier
  0.35 .. 3.0   inside shoulder (yellow edge line at 3.0)
  3.0 .. 17.8   four 3.7 m lanes
  17.8 .. 21.5  the auxiliary lane, at interchanges only
  .. +3.0       outside shoulder with a rumble strip, then the outside barrier

Interchanges sit on straights. Each has two U-turn flyovers: A exits onto a ramp that swings
out, climbs and turns back over both carriageways to come down and join B, and the same the
other way. Between a carriageway's entrance and its exit runs an auxiliary lane (traffic
coming on and going off weaves across it). Ramp, aux lane, flyover, aux lane, flyover make one
closed lane, which is how the traffic runs them.

  python3 tools/gen_freeway.py [--plot]
"""
import json, os, sys, math
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STEP = 2.0
FINE = 0.25

# ---------------------------------------------------------------- cross section
MED = 0.35
IN_SH = 3.0
LANE = 3.7
LANES = 4
EDGE = IN_SH + LANES * LANE          # 17.8: outside edge line of lane 4
OUT_SH = 3.0
AUX_C = EDGE + LANE * 0.5            # 19.65: aux lane centre
HALF = EDGE + OUT_SH                 # 20.8: carriageway edge (no aux)
LANE_C = [IN_SH + LANE * (k + 0.5) for k in range(LANES)]

# ---------------------------------------------------------------- interchange layout (local u, w)
G = 190.0      # gore: where the aux lane meets the ramp
U_C = 480.0    # centre of the flyover's turn
R_T = 70.0     # its radius (apex at U_C + R_T)
L_LEG = U_C - G
H_FLY = 8.6    # deck top over the freeway
RISE0 = 150.0  # leg distance where the ramp starts to climb
SWITCH_GAP = 6.0   # gore width where the ramp becomes its own road

EXITS = [
    {"name": "Sunridge Rd", "num": 4, "city": "Mesa Flats"},
    {"name": "Ocotillo Pkwy", "num": 9, "city": "Downtown"},
    {"name": "Coyote Pass Blvd", "num": 13, "city": "Red Rock"},
    {"name": "Palo Verde Ave", "num": 18, "city": "Sun Lakes"},
]

def smoother(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * t * (t * (t * 6 - 15) + 10)

def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)

def leg_w(x):
    """Ramp lane centre's distance out from the centreline, x metres past the gore."""
    return AUX_C + (R_T - AUX_C) * smoother(x / L_LEG)

def ramp_lane(x):
    return LANE + 0.8 * smooth(x / 80.0)

def ramp_shr(x):
    return 3.0 - 0.6 * smooth(x / 120.0)

# ---------------------------------------------------------------- centreline
# (kind, value, radius): straights in metres, turns in degrees (+ right); "IC" marks an interchange straight
SEGS = [
    ("S", 1700, "IC"), ("T", 70, 1000), ("S", 650, None), ("T", -25, 1200), ("T", 45, 900),
    ("S", 1600, "IC"), ("T", 95, 850), ("S", 900, None), ("T", 40, 1300),
    ("S", 1700, "IC"), ("T", 65, 900), ("T", -20, 1500), ("T", 90, 800),
    ("S", 1500, "IC"),
]
assert abs(sum(s[1] for s in SEGS if s[0] == "T") - 360) < 1e-6

def build_line(segs):
    th = 0.0
    p = np.zeros(2)
    out = [p.copy()]
    marks = []   # (start index, end index, tag) of straights
    for kind, val, extra in segs:
        if kind == "S":
            n = int(round(val / FINE))
            d = np.array([math.cos(th), math.sin(th)])
            i0 = len(out) - 1
            for k in range(n):
                p = p + d * FINE
                out.append(p.copy())
            marks.append((i0, len(out) - 1, extra))
        else:
            a = math.radians(val)
            r = extra
            n = int(round(abs(a) * r / FINE))
            sgn = 1.0 if a > 0 else -1.0
            # centre to the right (+) or left
            c = p + sgn * r * np.array([-math.sin(th), math.cos(th)])
            for k in range(n):
                th += a / n
                p = c - sgn * r * np.array([-math.sin(th), math.cos(th)])
                out.append(p.copy())
    return np.array(out), marks, th

# close the loop: stretch two straights (S at index 7 and 9) by solving for the gap
pts, marks, th = build_line(SEGS)
gap = pts[-1] - pts[0]
def seg_dir(idx):
    th = 0.0
    for k, (kind, val, extra) in enumerate(SEGS):
        if k == idx:
            return np.array([math.cos(th), math.sin(th)])
        if kind == "T":
            th += math.radians(val)
for a, b in [(7, 9)]:
    da, db = seg_dir(a), seg_dir(b)
    M = np.array([da, db]).T
    if abs(np.linalg.det(M)) > 0.2:
        dl = np.linalg.solve(M, -gap)
        SEGS[a] = ("S", SEGS[a][1] + dl[0], SEGS[a][2])
        SEGS[b] = ("S", SEGS[b][1] + dl[1], SEGS[b][2])
        break
for k in (7, 9):
    assert SEGS[k][1] > 300, SEGS
pts, marks, th = build_line(SEGS)
assert np.linalg.norm(pts[-1] - pts[0]) < 0.5, pts[-1] - pts[0]
pts = pts[:-1]

# resample at STEP
D = np.vstack([pts, pts[:1]])
s_f = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(D, axis=0), axis=1))])
TOTAL = s_f[-1]
N = int(round(TOTAL / STEP))
STEP_R = TOTAL / N
ts = np.arange(N) * STEP_R
C2 = np.stack([np.interp(ts, s_f, D[:, 0]), np.interp(ts, s_f, D[:, 1])], 1)
# straights in resampled indices
ic_list = []
for (i0, i1, tag) in marks:
    if tag == "IC":
        a = s_f[i0] / STEP_R
        b = s_f[i1] / STEP_R
        ic_list.append(int(round((a + b) / 2)))
        assert (b - a) * STEP_R > 1300
tang = np.roll(C2, -1, 0) - np.roll(C2, 1, 0)
tang /= np.linalg.norm(tang, axis=1)[:, None]
ang = np.arctan2(-tang[:, 1], tang[:, 0])
dang = np.angle(np.exp(1j * (np.roll(ang, -1) - np.roll(ang, 1))))
curv = -dang / (2 * STEP_R)
# smooth curvature a touch (the arcs meet the straights with a short easement in the data anyway)
right2 = np.stack([-tang[:, 1], tang[:, 0]], 1)   # (x, z): f x up

# ---------------------------------------------------------------- elevation and banking
def circ_dist(a, b):
    d = abs(a - b) % N
    return min(d, N - d)
flat_w = np.zeros(N)   # 1 where the road must stay level (interchanges)
for ic in ic_list:
    for i in range(N):
        d = circ_dist(i, ic) * STEP_R
        flat_w[i] = max(flat_w[i], 1.0 - smooth((d - 750.0) / 500.0))
# rolling: a few long swells (metres), zero in the interchanges
s_arr = np.arange(N) * STEP_R
y = (5.5 * np.sin(2 * np.pi * s_arr / TOTAL * 7 + 0.6) + 3.0 * np.sin(2 * np.pi * s_arr / TOTAL * 13 + 2.1)
     + 2.0 * np.sin(2 * np.pi * s_arr / TOTAL * 3 + 1.0))
y = y * (1.0 - flat_w)
# keep grades under 3%
for _ in range(3):
    y = np.convolve(np.concatenate([y[-40:], y, y[:40]]), np.ones(41) / 41, mode="same")[40:-40]
grade = np.abs(np.diff(np.append(y, y[0]))) / STEP_R
# banking: tilt down toward the bend's centre, up to 3%
bank = np.clip(curv * 800.0, -1.0, 1.0) * 0.03
k = 120
bank = np.convolve(np.concatenate([bank[-k:], bank, bank[:k]]), np.ones(2 * k + 1) / (2 * k + 1), mode="same")[k:-k]
bank *= (1.0 - flat_w)

P = np.stack([C2[:, 0], y, C2[:, 1]], 1)

def frame(i):
    return P[i], np.array([tang[i, 0], 0.0, tang[i, 1]]), np.array([right2[i, 0], 0.0, right2[i, 1]])

def at_uw(ic, u, w, h):
    """World point at u metres along the interchange's straight, w out to the right, h above the road."""
    c, f, r = frame(ic)
    return c + f * u + r * w + np.array([0, h, 0])

# ---------------------------------------------------------------- interchanges
def ramp_profile_y(x_from_gore, s_from_apex, on_turn=False):
    """Ramp deck height: level by the gore, climbing past RISE0, flat over the freeway."""
    climb_len = (L_LEG - RISE0) + math.pi * R_T / 2 - 30.0
    t = (x_from_gore - RISE0) / climb_len
    if on_turn:
        t = ((L_LEG - RISE0) + (math.pi * R_T / 2 - s_from_apex)) / climb_len
    return H_FLY * float(smooth(t))

def flyover(sign_u, ic):
    """One U-turn flyover from the carriageway on side `side_w0` to the other; sign_u +1 east (A->B), -1 west (B->A).
    Returns rows: [u, w, y, lane, sh_l, sh_r, bank, x_or_-1] in travel order."""
    rows = []
    side0 = 1.0 if sign_u > 0 else -1.0     # the side the ramp leaves from (A is +w)
    # leg out
    for x in np.arange(0.0, L_LEG, 2.0):
        rows.append([sign_u * (G + x), side0 * leg_w(x), ramp_profile_y(x, 0.0), ramp_lane(x),
                     1.2 * smooth((x - 60.0) / 80.0), ramp_shr(x), 0.0, x])
    # the turn: over the top
    n = int(math.pi * R_T / 2.0)
    for k in range(n):
        psi = math.pi * k / n
        u = sign_u * (U_C + R_T * math.sin(psi))
        w = side0 * R_T * math.cos(psi)
        sa = abs(psi - math.pi / 2) * R_T       # metres from the apex
        rows.append([u, w, ramp_profile_y(L_LEG, sa, True), LANE + 1.1, 1.2, 2.4, 0.05, -1.0])
    # leg back in to the other carriageway
    for x in np.arange(L_LEG, -0.01, -2.0):
        rows.append([sign_u * (G + x), -side0 * leg_w(x), ramp_profile_y(x, 0.0), ramp_lane(x),
                     1.2 * smooth((x - 60.0) / 80.0), ramp_shr(x), 0.0, x])
    return rows

def switch_x():
    for x in np.arange(0, L_LEG, 0.5):
        gl = leg_w(x) - ramp_lane(x) / 2
        if gl - EDGE >= SWITCH_GAP:
            return float(x)
    return L_LEG
X_SW = switch_x()

# per-sample side attributes for the main ribbons: aux (dotted lane-4 line), gL (gore ends / ramp
# lane left line), gR (ramp/aux lane right line); both sides, as distances from the centreline
sideA = np.zeros((N, 4))
sideA[:, 1] = EDGE
sideA[:, 2] = EDGE
sideA[:, 3] = HALF
sideB = sideA.copy()
ics = []
ramp_paths = []
for k, ic in enumerate(ic_list):
    c, f, r = frame(ic)
    for i in range(N):
        d = (i - ic + N // 2) % N - N // 2
        u = d * STEP_R
        if abs(u) > G + X_SW + 4:
            continue
        au = abs(u)
        if au <= G:
            row = (1.0, EDGE, EDGE + LANE, EDGE + LANE + OUT_SH)
        else:
            x = au - G
            if x > X_SW:
                continue
            wc = leg_w(x)
            ln = ramp_lane(x)
            row = (0.0, wc - ln / 2, wc + ln / 2, wc + ln / 2 + ramp_shr(x))
        sideA[i] = row
        sideB[i] = row
    # flyovers
    east = flyover(+1.0, ic)
    west = flyover(-1.0, ic)
    # the traffic lane: A aux -> east flyover -> B aux -> west flyover -> (A aux)
    lane = []
    def add_aux(side, u0, u1):
        for u in np.arange(u0, u1, 2.0 if u1 > u0 else -2.0):
            lane.append([u, side * AUX_C, 0.0, ic + int(round(u / STEP_R)), side])
    add_aux(1.0, -G, G)
    for rw in east:
        lane.append([rw[0], rw[1], rw[2], -1, 0])
    add_aux(-1.0, G, -G)
    for rw in west:
        lane.append([rw[0], rw[1], rw[2], -1, 0])
    def to_world(rows, cols):
        out = []
        for rw in rows:
            p = at_uw(ic, rw[0], rw[1], rw[2])
            out.append([round(float(v), 3) for v in p] + [round(float(rw[j]), 3) if isinstance(rw[j], float) else rw[j] for j in cols])
        return out
    lane_w = []
    for rw in lane:
        p = at_uw(ic, rw[0], rw[1], rw[2])
        lane_w.append([round(float(p[0]), 2), round(float(p[1]), 3), round(float(p[2]), 2), int(rw[3]) % N if rw[3] != -1 else -1, int(rw[4])])
    def road_rows(rows):
        out = []
        for rw in rows:
            p = at_uw(ic, rw[0], rw[1], rw[2])
            out.append([round(float(p[0]), 3), round(float(p[1]), 3), round(float(p[2]), 3),
                        round(float(rw[3]), 3), round(float(rw[4]), 3), round(float(rw[5]), 3), round(float(rw[6]), 3), round(float(rw[7]), 1)])
        return out
    ics.append({"i": ic, "name": EXITS[k]["name"], "num": EXITS[k]["num"], "city": EXITS[k]["city"],
                "east": road_rows(east), "west": road_rows(west), "lane": lane_w})

# ---------------------------------------------------------------- overpasses (surface streets over the freeway)
bridges = []
for ic in ic_list:
    bridges.append({"i": ic, "skew": 0.0, "len": 230.0, "h": 7.6, "w": 19.0, "name": "", "kind": "street"})
# extra crossings away from the interchanges
for frac, skew, kind in [(0.08, 12.0, "street"), (0.21, -8.0, "rail"), (0.33, 0.0, "street"), (0.47, 18.0, "street"),
                         (0.6, -5.0, "walk"), (0.71, 6.0, "street"), (0.86, -14.0, "street"), (0.95, 0.0, "street")]:
    i = int(frac * N)
    if min(circ_dist(i, ic) for ic in ic_list) * STEP_R < 900:
        i = (i + int(950 / STEP_R)) % N
    w = {"street": 17.0, "rail": 9.0, "walk": 4.5}[kind]
    bridges.append({"i": int(i), "skew": skew, "len": {"street": 210.0, "rail": 260.0, "walk": 70.0}[kind],
                    "h": float(P[i, 1]) + 7.6, "w": w, "name": "", "kind": kind})

# ---------------------------------------------------------------- ground
RES = 20.0
M = 1600.0
gx0, gz0 = P[:, 0].min() - M, P[:, 2].min() - M
GW = int((P[:, 0].max() + M - gx0) / RES) + 1
GH = int((P[:, 2].max() + M - gz0) / RES) + 1
from scipy.spatial import cKDTree
tree = cKDTree(P[:, [0, 2]])
gxs = gx0 + np.arange(GW) * RES
gzs = gz0 + np.arange(GH) * RES
GX, GZ = np.meshgrid(gxs, gzs)
q = np.stack([GX.ravel(), GZ.ravel()], 1)
dist, idx = tree.query(q)
# signed lateral offset from the centreline, for the bank
rel = q - P[idx][:, [0, 2]]
wq = rel[:, 0] * right2[idx, 0] + rel[:, 1] * right2[idx, 1]
road_y = P[idx, 1] - bank[idx] * np.clip(wq, -24, 24)
# desert: broad swells and a rise toward the far hills
rng = np.random.default_rng(7)
def fbm(x, z):
    out = np.zeros_like(x)
    amp, fr = 7.0, 1.0 / 1400.0
    for o in range(4):
        ph = rng.uniform(0, 6.28, 4)
        out += amp * (np.sin(x * fr * 6.28 + ph[0]) * np.cos(z * fr * 6.28 * 0.8 + ph[1]) + 0.5 * np.sin((x * 0.7 + z) * fr * 6.28 + ph[2]))
        amp *= 0.45
        fr *= 2.3
    return out
nat = fbm(q[:, 0], q[:, 1]) + 2.0
cx, cz = P[:, 0].mean(), P[:, 2].mean()
rr = np.hypot(q[:, 0] - cx, q[:, 1] - cz)
edge_d = np.minimum.reduce([q[:, 0] - gx0, gx0 + (GW - 1) * RES - q[:, 0], q[:, 1] - gz0, gz0 + (GH - 1) * RES - q[:, 1]])
nat += np.clip((rr - 3400.0) / 900.0, 0.0, 1.0) ** 2 * 28.0
nat = np.maximum(nat, -0.5)
nat = nat * smooth(edge_d / 700.0) + (-0.6) * (1.0 - smooth(edge_d / 700.0))
# interchange pads flat, the corridor following the road
pad = np.zeros(len(q))
for ic in ic_list:
    c, f, r = frame(ic)
    du = (q[:, 0] - c[0]) * f[0] + (q[:, 1] - c[2]) * f[2]
    dw = (q[:, 0] - c[0]) * r[0] + (q[:, 1] - c[2]) * r[2]
    inside = (1.0 - smooth((np.abs(du) - 640.0) / 200.0)) * (1.0 - smooth((np.abs(dw) - 300.0) / 200.0))
    pad = np.maximum(pad, inside)
near = 1.0 - smooth((dist - 34.0) / 150.0)
hgt = road_y - 0.45
hgt = hgt * near + nat * (1.0 - near)
hgt = hgt * (1.0 - pad) + (-0.45) * pad
# never above the road right by it
hgt = np.where(dist < 26.0, np.minimum(hgt, road_y - 0.45), hgt)
ground = dict(x0=round(float(gx0), 2), z0=round(float(gz0), 2), res=RES, w=GW, h=GH,
              data=[round(float(v), 2) for v in hgt])

# ---------------------------------------------------------------- districts (buildings, generated in game)
districts = [
    {"x": cx + 120, "z": cz - 80, "r": 520, "kind": "downtown"},
    {"x": cx - 900, "z": cz + 700, "r": 650, "kind": "suburb"},
    {"x": cx + 1100, "z": cz + 900, "r": 600, "kind": "suburb"},
    {"x": cx + 1500, "z": cz - 1100, "r": 500, "kind": "industry"},
    {"x": cx - 1500, "z": cz - 900, "r": 600, "kind": "suburb"},
]
# out past the loop too
for a in np.linspace(0, 2 * np.pi, 9, endpoint=False):
    rad = 3300.0
    districts.append({"x": float(cx + rad * math.cos(a)), "z": float(cz + rad * math.sin(a)), "r": 650, "kind": "suburb" if int(a * 10) % 3 else "industry"})

fw = {
    "lane_c": LANE_C, "lane": LANE, "edge": EDGE, "aux_c": AUX_C, "half": HALF, "in_sh": IN_SH, "out_sh": OUT_SH, "med": MED,
    "bank": [round(float(v), 4) for v in bank],
    "side_a": [[round(float(a), 3) for a in r] for r in sideA],
    "side_b": [[round(float(a), 3) for a in r] for r in sideB],
    "ics": ics, "bridges": bridges, "districts": districts, "x_switch": X_SW, "gore": G, "h_fly": H_FLY,
    "centre": [round(float(cx), 1), round(float(cz), 1)],
}
data = dict(id="freeway", name="Freeway Loop", city="Saguaro Valley", inspired="a desert metro loop freeway", theme="freeway", laps=1,
            step=round(STEP_R, 5), length=round(N * STEP_R, 1), count=N,
            pts=[round(float(v), 3) for v in P.flatten()], half=[HALF] * N,
            line=[LANE_C[1]] * N, curv=[round(float(v), 6) for v in curv],
            curbs=[], tunnels=[], water=None, ground=ground, reverse=False,
            bounds=[float(P[:, 0].min()), float(P[:, 2].min()), float(P[:, 0].max()), float(P[:, 2].max())], fw=fw)
json.dump(data, open(ROOT + "/data/tracks/freeway.json", "w"), separators=(",", ":"))
print("freeway length %.0f m, %d samples, step %.4f, %d interchanges at %s, max grade %.3f, bank max %.3f, ground %dx%d, switch x %.1f"
      % (N * STEP_R, N, STEP_R, len(ic_list), ic_list, grade.max(), np.abs(bank).max(), GW, GH, X_SW))
print("size %.1f MB" % (os.path.getsize(ROOT + "/data/tracks/freeway.json") / 1e6))

if "--plot" in sys.argv:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(1, 2, figsize=(18, 9))
    ax[0].imshow(hgt.reshape(GH, GW), extent=[gx0, gx0 + GW * RES, gz0 + GH * RES, gz0], cmap="terrain")
    ax[0].plot(P[:, 0], P[:, 2], "k-", lw=0.6)
    for icd in ics:
        for key in ("east", "west"):
            a = np.array(icd[key])
            ax[0].plot(a[:, 0], a[:, 2], "r-", lw=0.6)
    for b in bridges:
        ax[0].plot(P[b["i"], 0], P[b["i"], 2], "bo", ms=3)
    for d in districts:
        ax[0].add_patch(plt.Circle((d["x"], d["z"]), d["r"], fill=False, color="m"))
    ax[0].set_aspect("equal")
    icd = ics[0]
    for key, col in (("east", "r"), ("west", "g")):
        a = np.array(icd[key])
        ax[1].plot(a[:, 0], a[:, 2], col + "-")
    l = np.array([r[:3] for r in icd["lane"]])
    ax[1].plot(l[:, 0], l[:, 2], "k:", lw=0.5)
    i0 = icd["i"]
    seg = P[(np.arange(-400, 400) + i0) % N]
    for wv in [MED, -MED, HALF, -HALF, EDGE, -EDGE]:
        rr2 = right2[(np.arange(-400, 400) + i0) % N]
        ax[1].plot(seg[:, 0] + rr2[:, 0] * wv, seg[:, 2] + rr2[:, 1] * wv, "b-", lw=0.4)
    ax[1].set_aspect("equal")
    plt.savefig("/tmp/freeway_plan.png", dpi=90)
    fig2, a2 = plt.subplots(2, 1, figsize=(14, 6))
    a2[0].plot(s_arr, y); a2[0].set_title("elevation")
    e = np.array(ics[0]["east"])
    a2[1].plot(e[:, 1]); a2[1].set_title("east flyover y")
    plt.savefig("/tmp/freeway_prof.png", dpi=80)
