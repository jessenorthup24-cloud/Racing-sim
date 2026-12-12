"""Turns car models that were authored facing backwards (+Z nose) around to the game's -Z nose.
Bakes a 180 degree turn about Y into the vertex data, moves the wheel nodes, swaps the wheel
names (FL<->RR, FR<->RL) and updates the per-car data that was measured from the old pose.
Run once per car: python3 tools/flip_cars.py Car_155 RaceCar_048 ..."""
import json, os, struct, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SWAP = {'FL': 'RR', 'FR': 'RL', 'RL': 'FR', 'RR': 'FL'}

def flip_gltf(path):
    g = json.load(open(path))
    binp = os.path.join(os.path.dirname(path), g['buffers'][0]['uri'])
    data = bytearray(open(binp, 'rb').read())
    done = set()
    for m in g['meshes']:
        for p in m['primitives']:
            for att in ('POSITION', 'NORMAL'):
                ai = p['attributes'].get(att)
                if ai is None or ai in done:
                    continue
                done.add(ai)
                a = g['accessors'][ai]
                assert a['componentType'] == 5126 and a['type'] == 'VEC3'
                bv = g['bufferViews'][a['bufferView']]
                assert not bv.get('byteStride') or bv['byteStride'] == 12
                off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
                for i in range(a['count']):
                    o = off + i * 12
                    x, y, z = struct.unpack_from('<fff', data, o)
                    struct.pack_into('<fff', data, o, -x, y, -z)
                if 'min' in a and 'max' in a:
                    mn, mx = a['min'], a['max']
                    a['min'] = [-mx[0], mn[1], -mx[2]]
                    a['max'] = [-mn[0], mx[1], -mn[2]]
    for n in g['nodes']:
        assert 'rotation' not in n and 'matrix' not in n, n.get('name')
        if 'translation' in n:
            t = n['translation']
            n['translation'] = [-t[0], t[1], -t[2]]
        nm = n.get('name', '')
        if nm.startswith('Wheel_'):
            n['name'] = 'Wheel_' + SWAP[nm[6:8]] + nm[8:]
    open(binp, 'wb').write(data)
    open(path, 'w').write(json.dumps(g))

def flip_spec(e):
    ws = e['wheels']
    e['wheels'] = {'Wheel_' + SWAP[k[6:]]: [-v[0], v[1], -v[2]] + v[3:] for k, v in ws.items()}
    if 'axles' in e:
        e['axles'] = {'Wheel_' + SWAP[k[6:]]: [-v[0], v[1], -v[2], -v[3], v[4], -v[5]] for k, v in e['axles'].items()}
    d = e['dims']
    d['front'], d['rear'] = -d['rear'], -d['front']

ids = sys.argv[1:]
for f in ('data/cars.json', 'data/cars_base.json'):
    p = os.path.join(ROOT, f)
    j = json.load(open(p))
    L = j if isinstance(j, list) else j['cars']
    n = 0
    for e in L:
        if e['id'] in ids:
            flip_spec(e); n += 1
    open(p, 'w').write(json.dumps(j, indent=0) if f.endswith('base.json') else json.dumps(j, separators=(',', ':')))
    print(f, 'flipped', n)
for cid in ids:
    sub = 'race' if cid.startswith('RaceCar') else 'road'
    flip_gltf(os.path.join(ROOT, 'assets/cars', sub, cid + '.gltf'))
    print('model', cid)
