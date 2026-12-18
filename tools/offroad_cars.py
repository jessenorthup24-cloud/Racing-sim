#!/usr/bin/env python3
"""Build 159: the off-road crawlers' specs, from tools/offroad_meta.json (tools/offroad_export.py).
Writes them into data/cars.json (replacing any earlier copies), unrated: run
  godot --headless -s res://tools/rate_new.gd   (IDS=Off_ ...)  for PI, class and price, then this
script again with --rarity to place them among their class's rarities without moving any other car.
Crawler kit: AWD with near-locked diffs, a very low first gear, soft long-travel springs, soft bars,
high-set body box (car.gd) and mud-terrain tyres ("tyres": "mt") that keep their bite off the road."""
import json, sys

META = json.load(open('tools/offroad_meta.json'))
# id: name, make, mass kg, kW, redline, front weight, cog, ride Hz f/r, travel, steer lock, quality, extra
CARS = {
    'Off_Trailhound': ('Ridgeback Trailhound', 'Ridgeback', 2150, 215, 5200, 0.53, 0.86, 1.25, 1.35, 0.30, 36.0, 0.42),
    'Off_Bastion':    ('Ironwood Bastion 4x4', 'Ironwood', 3350, 290, 4600, 0.55, 0.98, 1.20, 1.30, 0.32, 34.0, 0.55),
    'Off_Ranchhand':  ('Mesa Ranchhand Crawler', 'Mesa', 3100, 250, 4400, 0.56, 0.95, 1.15, 1.25, 0.32, 36.0, 0.30),
    'Off_Hauler':     ('Ironwood Hauler 4x4', 'Ironwood', 3900, 300, 4200, 0.55, 1.00, 1.10, 1.20, 0.33, 33.0, 0.36),
    'Off_Sixer':      ('Krag Sixer 6x6', 'Krag', 3700, 310, 4300, 0.46, 0.96, 1.15, 1.25, 0.34, 34.0, 0.48),
    'Off_Timberline': ('Krag Timberline 6x6', 'Krag', 4300, 330, 4100, 0.45, 1.04, 1.10, 1.20, 0.34, 33.0, 0.62),
    # build 161: real lifted 4x4s from Jesse's Cars.blend (the same pack), already on big tyres
    'Off_Warden':       ('Ridgeback Warden XL', 'Ridgeback', 3000, 300, 4800, 0.52, 1.10, 1.15, 1.25, 0.36, 34.0, 0.58),
    'Off_Bullhorn':     ('Mesa Bullhorn', 'Mesa', 2600, 280, 5200, 0.56, 0.98, 1.20, 1.30, 0.32, 35.0, 0.60),
    'Off_Bruiser':      ('Ironwood Bruiser', 'Ironwood', 2500, 260, 5400, 0.55, 0.96, 1.20, 1.30, 0.32, 36.0, 0.50),
    'Off_Prospector':   ('Ridgeback Prospector', 'Ridgeback', 2300, 230, 5400, 0.54, 0.94, 1.25, 1.35, 0.30, 36.0, 0.46),
    'Off_Yellowjacket': ('Krag Yellowjacket', 'Krag', 2200, 320, 6200, 0.50, 0.90, 1.40, 1.50, 0.34, 34.0, 0.70),
    'Off_Sunburst':     ('Mesa Sunburst', 'Mesa', 2550, 270, 5200, 0.56, 1.00, 1.20, 1.30, 0.32, 35.0, 0.52),
    'Off_Outrider':     ('Ironwood Outrider', 'Ironwood', 2250, 220, 5600, 0.53, 0.90, 1.25, 1.35, 0.30, 37.0, 0.48),
    # build 167: Jesse's own Lo-Fi Crawler (tools/lofi_import.py), coil springs on two solid axles
    'Off_LoFi':         ('Lo-Fi Crawler', 'Lo-Fi', 2450, 250, 5200, 0.52, 0.92, 1.20, 1.30, 0.34, 38.0, 0.62),
}

cars = [c for c in json.load(open('data/cars.json')) if not c['id'].startswith('Off_')]
old = {c['id']: c for c in json.load(open('data/cars.json')) if c['id'].startswith('Off_')}
for cid, (name, make, mass, kw, red, wf, cog, sf, sr, trav, lock, q) in CARS.items():
    m = META[cid]
    wh = m['wheels']
    zf = wh['Wheel_FL'][2]
    zr = wh['Wheel_RL'][2]
    if 'Wheel_ML' in wh:
        zr = (zr + wh['Wheel_ML'][2]) * 0.5
    c = {
        'id': cid, 'name': name, 'make': make, 'file': 'offroad/%s.gltf' % cid, 'type': 'crawler', 'tyres': 'mt',
        'race': False, 'electric': False, 'turbo': True, 'drive': 'AWD', 'awd_front': 0.48, 'diff': 'lsd', 'lsd': 0.92,
        'mass': float(mass), 'power_kw': float(kw), 'redline': float(red), 'idle': 750.0, 'peak_frac': 0.45, 'torque_flat': 1.0,
        # a crawl first gear: idle in first walks it over rocks at about 1.5 m/s
        # (build 162) 40% more wheel travel and firmer damping: the axles drop into holes and
        # wrap over rocks, and a hard landing no longer bounces the truck back up
        'gears': [5.6, 3.4, 2.15, 1.45, 1.05, 0.82], 'final_drive': 5.9, 'shift_time': 0.32,
        # (build 167, Jesse: "Independent suspensions and weighty but powerful") soft springs (about
        # 1 Hz) on long travel, near-free anti-roll bars, so each wheel drops into holes and climbs
        # rocks on its own while the body stays level; a flat, low torque curve pulls from idle
        'tire_mu': 0.97, 'tire_stiff': 0.86, 'spring_f': round(sf * 0.8, 3), 'spring_r': round(sr * 0.8, 3), 'damping': 0.4,
        'travel': round(trav * 1.85, 3), 'arb_f': 0.06, 'arb_r': 0.05, 'cog_height': cog, 'weight_front': wf, 'brake': 1.05, 'brake_bias': 0.56,
        'steer_lock': lock, 'cd_a': round(0.62 * m['dims']['width'] * m['dims']['height'], 3), 'cl_a': 0.0, 'aero_bal': 0.5,
        'wheelbase': round(abs(zr - zf), 3), 'sound': 'truck', 'quality': q, 'tier': 1.0, 'tris': float(m['tris']),
        'dims': m['dims'], 'wheels': wh, 'axles': {k: [1.0, 0.0, 0.0, 0.0, 0.0, 0.0] for k in wh},
        'pi': 0, 'pi_raw': 0, 'cls': 'D', 'price': 30000.0, 'rarity': 0.0,
    }
    if cid in old:
        for k in ('pi', 'pi_raw', 'cls', 'price', 'rarity'):
            c[k] = old[cid][k]
    cars.append(c)

if '--rarity' in sys.argv:
    SPLIT = [0.06, 0.12, 0.20, 0.27]
    for c in cars:
        if not c['id'].startswith('Off_'):
            continue
        xs = sorted([x for x in cars if x['cls'] == c['cls'] and not x.get('event') and not x['id'].startswith('Off_')] + [c],
                    key=lambda x: (-int(x['price']), x['id']))
        i, n, acc, r = xs.index(c), len(xs), 0.0, 0
        for k, f in enumerate(SPLIT):
            acc += f
            if i < round(n * acc):
                r = 4 - k
                break
        c['rarity'] = float(r)
        print(c['id'], c['cls'], c['pi'], c['price'], 'rarity', r)
cars.sort(key=lambda c: c['pi'])
json.dump(cars, open('data/cars.json', 'w'), separators=(',', ':'))
print('cars', len(cars))
