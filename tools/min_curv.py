"""Racing line: quickest sweep through each bend, out-in-out wherever it pays (update 102).

The line is the lateral offset from the centreline at every sample (+ = right of travel).

Build 12 solved plain minimum curvature, and the solver stopped short of its optimum: the line
stayed near the middle on the way into and out of most bends (Jesse: dial it in to true "out in
out"). Simply pinning every bend to the outside edge, the inside kerb and the outside edge again
made the AI 2 to 10% slower, because it bent the line hard on the straights between bends.

So now the line is built in two steps, both judged by lap time:
1. Weighted minimum curvature (OSQP, solved to the end). Curvature counts most where the car is
   slow, so slow bends get the widest arc the road allows and fast sections stay gentle. The
   weights come from the AI's own speed profile (ai_driver.build_profile, copied below), for a
   slow road car and a fast aero race car, over a few rounds.
2. Out-in-out marks. Each bend gets marks at the outside edge where the car turns in, the inside
   edge at the apex (a touch late in slow bends, for the drive out) and the outside edge again
   once it has unwound. A bend keeps the marks that cost (almost) no lap time for either car, the
   full set where it can. Where two bends of opposite hand come too close (chicanes, S bends)
   the marks between them are never tried.

  python3 tools/min_curv.py               rewrites "line" in data/tracks/*.json (not the dragway)
  python3 tools/min_curv.py riviera       just the tracks named

Needs numpy, scipy and osqp (pip install osqp).
"""
import json, glob, os, sys
import numpy as np
from scipy import sparse
import osqp

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MARGIN = 1.6     # metres kept from the track edge (half a car plus a little)
STRIDE = 7       # samples per curvature stride (7 x 2 m)
FINE = 12.0      # weight of the sample-to-sample curvature, against wiggles
REACH = 0.97     # share of the usable half width a mark asks for
BEND = 1 / 250.0 # centreline curvature that counts as a bend
MIN_TURN = 12.0  # degrees a bend must turn to get marks
JOIN = 24.0      # same-hand bends closer than this (m) are one bend
ROUNDS = 4       # lap time weighting rounds
TOL = 0.1        # seconds (both reference cars together) a bend's marks may cost
REF_CARS = ('Car_067', 'RaceCar_034')   # a class D road car and a class R aero car


# ---------------------------------------------------------------- geometry

def frame(P):
    t = np.roll(P, -1, 0) - np.roll(P, 1, 0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    n = np.stack([-t[:, 1], t[:, 0]], 1)  # right of travel in Godot's x/z: f x up = (-fz, fx)
    return t, n


def centre_curv(P, step):
    """Signed curvature of the centreline, + = turning right (the tracks' curv sense)."""
    t, _ = frame(P)
    ang = np.arctan2(t[:, 1], t[:, 0])
    da = np.angle(np.exp(1j * (np.roll(ang, -1) - ang)))
    return (da + np.roll(da, 1)) / (2 * step)


# ---------------------------------------------------------------- lap time (as the AI drives it)

def load_cars():
    try:
        by = {c['id']: c for c in json.load(open(os.path.join(ROOT, 'data', 'cars.json')))}
        return [by[k] for k in REF_CARS if k in by]
    except (OSError, ValueError):
        return []


def lap_time(Q, sp, live, skill=1.0):
    """ai_driver.build_profile on the line points Q (N x 2), then the time over the live samples."""
    G, AIR = 9.81, 1.225
    N = len(Q)
    m = sp['mass']
    mu = sp['tire_mu'] * 1.08 * (0.86 + 0.13 * skill)
    cl = 0.5 * AIR * sp['cl_a'] / m
    cd = 0.5 * AIR * sp['cd_a'] / m
    p = sp['power_kw'] * 1000.0 * 0.85
    df = 1.0
    if sp['drive'] == 'FWD':
        df = sp['weight_front'] * 0.9
    elif sp['drive'] == 'RWD':
        df = (1.0 - sp['weight_front']) * 1.1
    rw = list(sp['wheels'].values())[-1][3]
    vg = sp['redline'] * 2 * np.pi / 60.0 * rw / (sp['final_drive'] * sp['gears'][-1])
    a, c = np.roll(Q, 3, 0), np.roll(Q, -3, 0)
    ab, ac, bc = Q - a, c - a, c - Q
    area = np.abs(ab[:, 0] * ac[:, 1] - ab[:, 1] * ac[:, 0]) * 0.5
    den = np.linalg.norm(ab, axis=1) * np.linalg.norm(bc, axis=1) * np.linalg.norm(ac, axis=1)
    kap = np.where(den > 1e-4, 4 * area / np.maximum(den, 1e-9), 0.0)
    ks = np.max(np.stack([np.roll(kap, j) for j in range(-2, 3)]), 0)
    d2 = ks - mu * cl
    prof = np.where(d2 > 1e-5, np.minimum(vg, np.sqrt(mu * G / np.maximum(d2, 1e-9))), vg)
    prof[~live] = vg
    ds = np.linalg.norm(np.roll(Q, -1, 0) - Q, axis=1)
    prof = prof.tolist()
    for _ in range(2):
        cur = prof[-1]
        for i in range(N):
            cur = min(cur, prof[i]); prof[i] = cur
            f = min(p / max(cur, 2.0) / m, mu * (G + cl * cur * cur) * df) - cd * cur * cur - 0.12
            cur = (max(0.0, cur * cur + 2 * f * ds[i])) ** 0.5
    be = 0.86 + 0.1 * skill
    for _ in range(2):
        cur = prof[0]
        for j in range(N):
            i = N - 1 - j
            cur = min(cur, prof[i]); prof[i] = cur
            dec = mu * (G + cl * cur * cur) * be + cd * cur * cur
            cur = (cur * cur + 2 * dec * ds[i]) ** 0.5
    prof = np.maximum(np.array(prof), 1.0)
    return float(np.sum((ds / prof)[live])), prof


# ---------------------------------------------------------------- bends and marks

def bends(k, step, live):
    """Bends along the lap in order: j0/j1 (scan index range), s (+1 right), pkj (centroid), deg."""
    N = len(k)
    ks = np.convolve(np.concatenate([k[-3:], k, k[:3]]), np.ones(7) / 7, 'valid')
    on = np.abs(ks) > BEND
    st = int(np.argmin(np.abs(ks)))       # scan from a straight so no bend wraps
    order = (st + np.arange(N)) % N
    regs = []
    j = 0
    while j < N:
        if on[order[j]]:
            s = np.sign(ks[order[j]])
            j2 = j
            while j2 + 1 < N and on[order[j2 + 1]] and np.sign(ks[order[j2 + 1]]) == s:
                j2 += 1
            regs.append([j, j2, int(s)])
            j = j2 + 1
        else:
            j += 1
    merged = []
    for r in regs:
        if merged and merged[-1][2] == r[2] and (r[0] - merged[-1][1]) * step < JOIN:
            merged[-1][1] = r[1]
        else:
            merged.append(r)
    res = []
    for j0, j1, s in merged:
        a = np.abs(ks[order[j0:j1 + 1]])
        deg = float(np.degrees(np.sum(a) * step))
        if deg < MIN_TURN:
            continue
        pkj = j0 + int(round(float(np.sum(a * np.arange(len(a))) / np.sum(a))))
        if not live[order[pkj]]:
            continue
        res.append(dict(j0=j0, j1=j1, s=s, pkj=pkj, deg=deg, kmax=float(a.max()),
                        L=(j1 - j0 + 1) * step))
    return res, order


def bend_marks(k, lim, step, live):
    """For each bend: dict of entry/apex/exit marks as (sample, side), side +1 = right edge,
    and the scan positions (in the order bends() scans) of its first and last mark."""
    N = len(k)
    bs, order = bends(k, step, live)
    at = lambda j: int(order[int(np.clip(j, 0, N - 1))])
    out = []
    for ci, c in enumerate(bs):
        th = np.radians(min(c['deg'], 170.0))
        cs = np.cos(th / 2)
        w = 2 * lim[at(c['pkj'])]
        Rc = max(c['L'] / max(th, 1e-3), 1.0 / max(c['kmax'], 1e-4), w)
        # radius of the widest arc that fits the bend, and how far before the apex it starts
        Rl = (Rc + w / 2 - (Rc - w / 2) * cs) / max(1 - cs, 1e-3)
        reach = float(np.clip(Rl * np.sin(th / 2), 12.0, 130.0))
        late = float(np.clip((45.0 - Rc) / 45.0, 0.0, 1.0)) * 0.15 * (c['j1'] - c['j0'])
        apj = int(round(c['pkj'] + late))
        prev = bs[ci - 1] if ci > 0 else None
        nxt = bs[ci + 1] if ci + 1 < len(bs) else None
        inj, ok_in = apj - int(reach / step), True
        if prev is not None:
            if prev['s'] != c['s'] and (c['j0'] - prev['j1']) * step < 0.6 * reach:
                ok_in = False          # S bend or chicane: no room to get back out to the edge
            inj = max(inj, prev['j1'] + int(0.5 * max(c['j0'] - prev['j1'], 0)))
        exj, ok_out = apj + int(1.2 * reach / step), True
        if nxt is not None:
            if nxt['s'] != c['s'] and (nxt['j0'] - c['j1']) * step < 0.6 * reach:
                ok_out = False
            exj = min(exj, c['j1'] + int(0.5 * max(nxt['j0'] - c['j1'], 0)))
        exj, inj = min(exj, N - 1), max(inj, 0)
        m = {'apex': (at(apj), c['s'])}
        span = [apj, apj]
        if ok_in and inj < apj - 3:
            m['entry'] = (at(inj), -c['s']); span[0] = inj
        if ok_out and exj > apj + 3:
            m['exit'] = (at(exj), -c['s']); span[1] = exj
        out.append((m, span, order))
    return out


# ---------------------------------------------------------------- solver

def _curv_rows(P, n, s):
    N = len(P)
    rows, cols, vals = [], [], []
    b = np.zeros(2 * N)
    for i in range(N):
        a, c = (i - s) % N, (i + s) % N
        for j, w in ((a, 1.0), (i, -2.0), (c, 1.0)):
            for d in range(2):
                rows.append(2 * i + d); cols.append(j); vals.append(w * n[j, d])
        b[2 * i:2 * i + 2] = -(P[a] - 2 * P[i] + P[c])
    return sparse.csr_matrix((vals, (rows, cols)), shape=(2 * N, N)), b


class Line:
    def __init__(self, P, half, live, step, curv=None, margin=MARGIN):
        self.P, self.N, self.live, self.step = P, len(P), live, step
        _, self.n = frame(P)
        A7, b7 = _curv_rows(P, self.n, STRIDE)
        A1, b1 = _curv_rows(P, self.n, 1)
        self.A = sparse.vstack([A7, FINE * A1]).tocsr()
        self.b = np.concatenate([b7, FINE * b1])
        k = np.asarray(curv, float) if curv is not None else centre_curv(P, step)
        self.k = k
        # keep a little more off the inside kerb in the tightest hairpins, like the AI does
        ks = np.convolve(np.concatenate([k[-3:], k, k[:3]]), np.ones(7) / 7, 'valid')
        extra = np.clip((np.abs(ks) - 0.04) / 0.05, 0.0, 1.0)
        self.hi = np.maximum(half - margin - np.where(ks > 0, extra, 0.0), 0.2)
        self.lo = -np.maximum(half - margin - np.where(ks < 0, extra, 0.0), 0.2)
        self.cars = load_cars()
        self.w = np.ones(self.N)

    def edge(self, i, side):
        return (self.hi[i] if side > 0 else self.lo[i]) * REACH

    def time(self, x):
        Q = self.P + self.n * x[:, None]
        return sum(lap_time(Q, sp, self.live)[0] for sp in self.cars)

    def solve(self, marks=(), cols=None, x=None, mw=60.0):
        """Full solve, or only the samples in cols with the rest held at x."""
        sw = np.concatenate([np.repeat(np.sqrt(self.w), 2)] * 2)
        A = sparse.diags(sw) @ self.A
        b = sw * self.b
        if cols is None:
            cols = np.arange(self.N)
            Ac, bc = A, b
        else:
            mask = np.zeros(self.N, bool); mask[cols] = True
            Ain, Aout = A[:, mask].tocsr(), A[:, ~mask].tocsr()
            rows = np.unique(Ain.nonzero()[0])
            Ac = Ain[rows]
            bc = b[rows] - Aout[rows] @ x[~mask]
            cols = np.nonzero(mask)[0]
        pos = {int(c): i for i, c in enumerate(cols)}
        H = (Ac.T @ Ac).tocsc()
        q = -(Ac.T @ bc)
        mk = [m for m in marks if m[0] in pos]
        if mk:
            idx = np.array([pos[m[0]] for m in mk])
            tgt = np.array([self.edge(m[0], m[1]) for m in mk])
            M = sparse.csr_matrix((np.full(len(mk), mw), (np.arange(len(mk)), idx)),
                                  shape=(len(mk), len(cols)))
            H = (H + M.T @ M).tocsc()
            q = q - M.T @ (mw * tgt)
        lo, hi = self.lo[cols], self.hi[cols]
        pr = osqp.OSQP()
        pr.setup(sparse.triu(H, format='csc'), q, sparse.eye(len(cols), format='csc'), lo, hi,
                 verbose=False, eps_abs=1e-6, eps_rel=1e-6, max_iter=400000, polish=True)
        if x is not None:
            pr.warm_start(x=x[cols])
        y = np.clip(pr.solve().x, lo, hi)
        if len(cols) == self.N:
            return y
        out = x.copy(); out[cols] = y
        return out

    def weigh(self):
        """Minimum curvature weighted by how slow each sample is, judged by lap time."""
        x = self.solve()
        if not self.cars:
            return x
        best = (self.time(x), x)
        for _ in range(ROUNDS):
            Q = self.P + self.n * x[:, None]
            w = np.zeros(self.N)
            for sp in self.cars:
                prof = lap_time(Q, sp, self.live)[1]
                w += np.clip((prof.max() / np.maximum(prof, 5.0)) ** 2, 1.0, 50.0)
            w /= len(self.cars)
            self.w = np.convolve(np.concatenate([w[-10:], w, w[:10]]), np.ones(21) / 21, 'valid')
            x = self.solve(x=x)
            t = self.time(x)
            if t < best[0]:
                best = (t, x)
        return best[1]

    def out_in_out(self, x, info=None):
        """Add each bend's out-in-out marks where they cost (almost) nothing."""
        bm = bend_marks(self.k, self.hi, self.step, self.live)
        if info is not None:
            info['bends'] = len(bm)
        if not self.cars:
            return x, []
        t = self.time(x)
        kept = []
        full = 0
        for m, span, order in bm:
            # the window: the bend's marks and 150 samples either side, around the lap
            cols = order[np.arange(span[0] - 150, span[1] + 151) % self.N]
            cols = None if len(np.unique(cols)) > self.N - 20 else np.unique(cols)
            best = None
            for names in (('entry', 'apex', 'exit'), ('apex', 'exit'), ('entry', 'apex'), ('apex',)):
                if not all(nm in m for nm in names):
                    continue
                for mw in (60.0, 25.0):
                    trial = kept + [m[nm] for nm in names]
                    y = self.solve(trial, cols=cols, x=x, mw=mw)
                    ty = self.time(y)
                    if ty <= t + TOL and (best is None or ty < best[0]):
                        best = (ty, y, [m[nm] for nm in names])
                if best is not None:
                    break                 # the most marks that pay wins
            if best is not None:
                t, x = best[0], best[1]
                kept += best[2]
                full += len(best[2]) == len(m)
        if info is not None:
            info['full'] = full
        return x, kept


def solve(P, half, margin=MARGIN, live=None, step=2.0, curv=None, info=None):
    """P: N x 2 closed centreline, half: N half-widths. Returns N lateral offsets (+ = right)."""
    N = len(P)
    if live is None:
        live = np.ones(N, bool)
    L = Line(P, np.asarray(half, float), live, step, curv, margin)
    x = L.weigh()
    x, kept = L.out_in_out(x, info)
    if info is not None:
        info['marks'] = len(kept)
        info['time'] = L.time(x) if L.cars else 0.0
    return x


def track_live(d):
    """Samples a car can reach: the whole lap, or a route's live range (its loop is closed off)."""
    N = int(d['count'])
    live = np.ones(N, bool)
    if 'p2p' in d:
        live[:] = False
        for k in range(-int(d['p2p']['pre']), int(d['p2p']['end']) + 1):
            live[k % N] = True
    return live


def main():
    want = set(sys.argv[1:])
    for f in sorted(glob.glob(ROOT + '/data/tracks/*.json')):
        tid = os.path.basename(f)[:-5]
        if tid == 'dragway' or (want and tid not in want):
            continue
        d = json.load(open(f))
        p = np.array(d['pts']).reshape(-1, 3)[:, [0, 2]]
        info = {}
        off = solve(p, np.array(d['half']), live=track_live(d), step=float(d['step']),
                    curv=d.get('curv'), info=info)
        d['line'] = [round(float(v), 2) for v in off]
        json.dump(d, open(f, 'w'), separators=(',', ':'))
        print('%-11s %5d samples, %2d of %2d bends fully out-in-out, %3d marks, model lap %.2f s'
              % (tid, len(off), info.get('full', 0), info['bends'], info['marks'], info['time']),
              flush=True)


if __name__ == '__main__':
    main()
