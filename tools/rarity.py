#!/usr/bin/env python3
"""Give every car a rarity (update 70, Jesse: common, uncommon, rare, epic, legendary).

Rarity is how special a car is among the cars of its own class, so it never repeats the class
letter: every class, D to R, has cars of all five rarities. Within a class the cars are ranked
by their dealer price (which already weighs make, power, build quality and how exotic the body
is), and the most valuable few are Legendary:

    Legendary  top 6%    Epic  next 12%    Rare  next 20%    Uncommon  next 27%    Common  the rest

Ties go by id so the result never shuffles. Stored as "rarity" 0 (Common) to 4 (Legendary) in
data/cars.json. Run again only if the car list or prices change on purpose.
"""
import json, math, collections

SPLIT = [0.06, 0.12, 0.20, 0.27]   # Legendary, Epic, Rare, Uncommon; Common takes the rest

cars = json.load(open('data/cars.json'))
by_cls = collections.defaultdict(list)
for c in cars:
    by_cls[c['cls']].append(c)
for cls, xs in by_cls.items():
    xs.sort(key=lambda c: (-int(c['price']), c['id']))
    n = len(xs)
    edges, acc = [], 0.0
    for f in SPLIT:
        acc += f
        edges.append(max(len(edges) + 1, round(n * acc)))   # at least one of each up the ladder
    for i, c in enumerate(xs):
        r = 0
        for k, e in enumerate(edges):
            if i < e:
                r = 4 - k
                break
        c['rarity'] = r
json.dump(cars, open('data/cars.json', 'w'), separators=(',', ':'))
cnt = collections.Counter((c['cls'], c['rarity']) for c in cars)
for cls in 'DCBASR':
    print(cls, [cnt[(cls, r)] for r in range(5)])
print('total', [sum(1 for c in cars if c['rarity'] == r) for r in range(5)])
