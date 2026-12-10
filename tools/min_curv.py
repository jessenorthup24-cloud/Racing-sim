"""Racing line by minimum curvature (build 12).

The line is the lateral offset from the centreline at every sample. It is the path inside the
track edges (less a margin) whose summed squared curvature is least, measured over a 14 m
stride so that every bend is taken as one sweep: wide on the way in, clipping the inside at
the apex and running back out to the edge on the exit. The old line was an elastic band over a
short window, which hugged the inside well before many corners.

  python3 tools/min_curv.py            rewrites "line" in data/tracks/*.json
"""
import json, glob, os
import numpy as np
from scipy.optimize import lsq_linear
from scipy import sparse

MARGIN = 1.6     # metres kept from the track edge (half a car plus a little)
STRIDE = 7       # samples per curvature stride (7 x 2 m)
FINE = 12.0      # weight of the sample-to-sample curvature, against wiggles


def solve(P, half, margin=MARGIN, s=STRIDE):
    """P: N x 2 closed centreline, half: N half-widths. Returns N lateral offsets (+ = right)."""
    N = len(P)
    t = np.roll(P, -1, 0) - np.roll(P, 1, 0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    n = np.stack([-t[:, 1], t[:, 0]], 1)  # right of travel in Godot's x/z: f x up = (-fz, fx)
    rows, cols, vals = [], [], []
    b = np.zeros(2 * N)
    for i in range(N):
        a, c = (i - s) % N, (i + s) % N
        for k, (j, w) in enumerate(((a, 1.0), (i, -2.0), (c, 1.0))):
            for d in range(2):
                rows.append(2 * i + d); cols.append(j); vals.append(w * n[j, d])
        b[2 * i:2 * i + 2] = -(P[a] - 2 * P[i] + P[c])
    A = sparse.csr_matrix((vals, (rows, cols)), shape=(2 * N, N))
    # the same curvature measured sample to sample, so the line can't wiggle between strides
    rows, cols, vals = [], [], []
    b1 = np.zeros(2 * N)
    for i in range(N):
        a, c = (i - 1) % N, (i + 1) % N
        for j, w in ((a, 1.0), (i, -2.0), (c, 1.0)):
            for d in range(2):
                rows.append(2 * i + d); cols.append(j); vals.append(w * n[j, d])
        b1[2 * i:2 * i + 2] = -(P[a] - 2 * P[i] + P[c])
    A1 = sparse.csr_matrix((vals, (rows, cols)), shape=(2 * N, N))
    A = sparse.vstack([A, FINE * A1]).tocsr()
    b = np.concatenate([b, FINE * b1])
    lim = np.maximum(half - margin, 0.2)
    res = lsq_linear(A, b, bounds=(-lim, lim), lsmr_tol='auto', max_iter=4000)
    return np.clip(res.x, -lim, lim)


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    for f in sorted(glob.glob(root + '/data/tracks/*.json')):
        d = json.load(open(f))
        p = np.array(d['pts']).reshape(-1, 3)[:, [0, 2]]
        off = solve(p, np.array(d['half']))
        d['line'] = [round(float(v), 2) for v in off]
        json.dump(d, open(f, 'w'), separators=(',', ':'))
        print(os.path.basename(f), len(off))


if __name__ == '__main__':
    main()
