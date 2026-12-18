#!/usr/bin/env python3
"""(build 168) Jesse, photo of the Mesa Sunburst from behind: "it is welded to the axles and
rotates with the wheels". The Sunburst's wheel meshes carried the axle's links (one bar per
wheel, from the hub up and in towards the frame), so they spun with the tyre. This moves every
lone off-axis piece of a wheel mesh (a part that is not one of a ring of repeats, like tread
blocks or wheel nuts) into the axle beside it, which follows the suspension but never spins.

  python3 tools/split_wheel_links.py assets/cars/offroad/Off_Sunburst.gltf [--dry]
"""
import json, os, sys
import numpy as np

CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def main(path, dry):
    g = json.load(open(path))
    d = os.path.dirname(path)
    binp = os.path.join(d, g['buffers'][0]['uri'])
    buf = bytearray(open(binp, 'rb').read())

    def acc(i):
        a = g['accessors'][i]
        v = g['bufferViews'][a['bufferView']]
        n = NC[a['type']]
        o = v.get('byteOffset', 0) + a.get('byteOffset', 0)
        return np.frombuffer(bytes(buf), dtype=CT[a['componentType']], count=a['count'] * n, offset=o).reshape(-1, n)

    def add(arr, comp, typ, target, minmax=False):
        nonlocal buf
        while len(buf) % 4:
            buf.append(0)
        data = np.ascontiguousarray(arr).tobytes()
        g['bufferViews'].append({'buffer': 0, 'byteOffset': len(buf), 'byteLength': len(data), 'target': target})
        buf += data
        a = {'bufferView': len(g['bufferViews']) - 1, 'componentType': comp, 'count': int(arr.shape[0]) if arr.ndim > 1 else int(arr.size), 'type': typ}
        if minmax:
            a['min'] = [float(x) for x in arr.min(0)]
            a['max'] = [float(x) for x in arr.max(0)]
        g['accessors'].append(a)
        return len(g['accessors']) - 1

    nodes = {n.get('name'): n for n in g['nodes']}
    moved = 0
    for wn in ('Wheel_FL', 'Wheel_FR', 'Wheel_RL', 'Wheel_RR'):
        w = nodes.get(wn)
        ax = nodes.get('Axle_F' if wn[6] == 'F' else 'Axle_R')
        if w is None or ax is None or 'mesh' not in w:
            continue
        off = np.array(w.get('translation', [0, 0, 0])) - np.array(ax.get('translation', [0, 0, 0]))
        for p in g['meshes'][w['mesh']]['primitives']:
            P = acc(p['attributes']['POSITION']).astype(np.float64)
            I = acc(p['indices']).ravel().astype(np.int64)
            n = len(P)
            par = np.arange(n)

            def f(a):
                while par[a] != a:
                    par[a] = par[par[a]]
                    a = par[a]
                return a
            key = {}
            for i, q in enumerate(map(tuple, np.round(P, 4))):
                if q in key:
                    par[f(i)] = f(key[q])
                else:
                    key[q] = i
            for t in I.reshape(-1, 3):
                for a_, b_ in ((t[0], t[1]), (t[1], t[2])):
                    ra, rb = f(a_), f(b_)
                    if ra != rb:
                        par[ra] = rb
            root = np.array([f(i) for i in range(n)])
            info = {}
            for k in np.unique(root):
                Q = P[root == k]
                c = Q.mean(0)
                info[k] = (len(Q), float(np.hypot(c[1], c[2])), float(np.hypot(Q[:, 1], Q[:, 2]).max()))
            lone = []
            for k, (cnt, o, rmax) in info.items():
                if o < 0.15 or rmax < 0.3:
                    continue
                twins = sum(1 for k2, (c2, o2, r2) in info.items() if k2 != k and c2 == cnt and abs(o2 - o) < 0.02)
                if twins == 0:
                    lone.append(k)
            if not lone:
                continue
            sel = np.isin(root, lone)
            tri = I.reshape(-1, 3)
            tsel = sel[tri[:, 0]]
            print('%s: moving %d verts, %d tris to %s' % (wn, sel.sum(), tsel.sum(), ax['name']))
            moved += 1
            if dry:
                continue
            # the wheel keeps the rest
            keep = tri[~tsel].ravel()
            ic = p['indices']
            p['indices'] = add(keep.astype(np.uint32), 5125, 'SCALAR', 34963)
            # the axle gets the piece, in its own space
            vid = np.nonzero(sel)[0]
            remap = -np.ones(n, dtype=np.int64)
            remap[vid] = np.arange(len(vid))
            newp = {'attributes': {}, 'material': p['material']}
            for an_, ai in p['attributes'].items():
                A = acc(ai)[vid].astype(np.float32)
                if an_ == 'POSITION':
                    A = A + off.astype(np.float32)
                newp['attributes'][an_] = add(A, 5126, g['accessors'][ai]['type'], 34962, an_ == 'POSITION')
            newp['indices'] = add(remap[tri[tsel].ravel()].astype(np.uint32), 5125, 'SCALAR', 34963)
            g['meshes'][ax['mesh']]['primitives'].append(newp)
    if moved and not dry:
        g['buffers'][0]['byteLength'] = len(buf)
        open(binp, 'wb').write(bytes(buf))
        json.dump(g, open(path, 'w'), separators=(',', ':'))
    print('moved pieces on %d wheels' % moved)


if __name__ == '__main__':
    main(sys.argv[1], '--dry' in sys.argv)
