#!/usr/bin/env python3
"""Rims (update 89): every distinct wheel in the car lineup becomes a rim you can buy for any car.

Two cars count as the same rim when their front left wheel has the same shape (scaled to its own
radius) and the same texture under it. Writes data/rims.json, cheapest donor car first:
  [{"car": "Car_067", "price": 600}, ...]   (a rim is known by its donor car's id)
The game reads the donor car's own spec (wheels, axles) at run time to fit the rim.
"""
import json, struct, hashlib, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def wheel_key(car):
    f = os.path.join(ROOT, 'assets/cars', car['file'])
    d = json.load(open(f))
    node = next((n for n in d['nodes'] if n.get('name', '').split('.')[0] == 'Wheel_FL'), None)
    if node is None:
        return None
    p = d['meshes'][node['mesh']]['primitives'][0]
    acc = d['accessors'][p['attributes']['POSITION']]
    bv = d['bufferViews'][acc['bufferView']]
    buf = open(os.path.join(os.path.dirname(f), d['buffers'][bv['buffer']]['uri']), 'rb').read()
    pos = buf[bv.get('byteOffset', 0) + acc.get('byteOffset', 0):][:acc['count'] * 12]
    r = car['wheels']['Wheel_FL'][3]
    geo = tuple(round(v / r, 2) for v in struct.unpack('<%df' % (acc['count'] * 3), pos))
    tex = b''
    mat = d['materials'][p['material']] if 'material' in p else {}
    bc = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
    if bc:
        uri = d['images'][d['textures'][bc['index']]['source']]['uri']
        tex = open(os.path.join(os.path.dirname(f), uri), 'rb').read()
        ua = d['accessors'][p['attributes']['TEXCOORD_0']]
        ub = d['bufferViews'][ua['bufferView']]
        tex += buf[ub.get('byteOffset', 0) + ua.get('byteOffset', 0):][:ua['count'] * 8]
    return (acc['count'], hashlib.md5(str(geo).encode()).hexdigest(), hashlib.md5(tex).hexdigest())


def main():
    cars = json.load(open(os.path.join(ROOT, 'data/cars.json')))
    cars.sort(key=lambda c: (c['price'], c['id']))
    seen = set()
    out = []
    for c in cars:
        k = wheel_key(c)
        if k is None or k in seen:
            continue
        seen.add(k)
        price = int(min(30000, max(600, round(c['price'] * 0.02 / 100.0) * 100)))
        out.append({'car': c['id'], 'price': price})
    json.dump(out, open(os.path.join(ROOT, 'data/rims.json'), 'w'), separators=(',', ':'))
    print('rims', len(out), 'from', len(cars), 'cars')


if __name__ == '__main__':
    main()
