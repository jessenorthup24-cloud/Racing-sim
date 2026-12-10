"""Builds data/cars_base.json: one entry per car model with physical specs.
Archetype per model was assigned by eye from the studio thumbnails; numbers per archetype are
realistic ranges, varied per car from a seed so every model drives differently."""
import json, random, os, math
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
road_meta = json.load(open('/home/claude/build/cars/road_meta.json'))
race_meta = json.load(open('/home/claude/build/cars/race_meta.json'))

T = {}
def put(kind, ids, prefix):
    for i in ids.split():
        T[f'{prefix}_{int(i):03d}'] = kind
# ---- road cars (Car_###) ----
put('truck', '9 10 25 32 35 98 219 225 232', 'Car'); put('truck_classic', '11 21 39 40', 'Car')
put('suv', '15 23 29 30 34 36 38 131 257 109', 'Car'); put('ev_truck', '27', 'Car')
put('hatch', '28 43 145 146 170 221 222 239 240 244 248 256 258 261 264', 'Car')
put('hatch_tiny', '58 234 255 259 266', 'Car')
put('sedan', '33 41 96 107 134 149 154 228', 'Car')
put('sedan_classic', '67 73 105 115 118 166 215 224 263 267', 'Car')
put('hyper', '44 45 62 74 76 86 90 97 101 119 125 130 156 172 196 206 220', 'Car')
put('super_classic', '46 47 48 49 53 75 77 124 135 137 152 167 230 236 241 243 246 251', 'Car')
put('super', '64 78 79 81 82 83 87 92 94 104 108 110 111 120 123 129 139 142 143 153 157 163 169 171 173 184 191 192 204 205 207 217 235 245 250', 'Car')
put('gt_classic', '50 209 213 231 262 265', 'Car'); put('gt', '121 122 180', 'Car')
put('sports', '51 63 84 85 91 126 132 136 138 151 159 177 181 183 187 193 201 210 211 247 260', 'Car')
put('sports_classic', '61 80 89 160 168 199 208 218', 'Car')
put('jdm', '52 54 106 112 128 144 147 155 158 174 175 176 185 186 190 194 195 202 203 212 216 226 227 229 253', 'Car')
put('jdm_classic', '179 188 189 197 200 249', 'Car')
put('muscle_classic', '55 59 65 66 69 70 95 99 103 113 114 116 117 150 162 178 214 233 252', 'Car')
put('muscle', '60 68 71 72 100 102 127 133 141 148 161 164 165 182 198 223 237', 'Car')
put('hotrod', '238 242 254', 'Car'); put('ev', '140', 'Car'); put('track_toy', '88', 'Car')
# ---- race cars (RaceCar_###) ----
# open-wheel (formula) cars were dropped from the game in build 6: RaceCar 4 11 15 16 19 20 67 92 106
put('proto', '5 12 23 27 30 33 34 42 50 51 52 55', 'RaceCar')
put('gt1', '3 21 36 41 46 77', 'RaceCar')
put('gt3', '1 2 10 13 17 24 25 26 28 29 31 32 35 38 39 40 43 44 45 47 48 49 53 54 56 57 58 59 60 61 62 63 64 66 69 71 72 73 74 75 76 78 80 81 82 83 84 85 87 89 90 93 94 95 98 99', 'RaceCar')
put('touring', '14 22 37 65 68 70 79 88 91 96 97 100 101 102 103 104 107 108 109 86 105', 'RaceCar')
put('stock', '18', 'RaceCar'); put('trophy_truck', '6 7 8 9', 'RaceCar')

# archetype: (mass range, kW range, drive weights, weight_front, mu, ClA, CdA, redline range, gears, engine sound, era)
A = {
 'hatch_tiny':   dict(m=(720, 900), p=(40, 75), drive={'FWD': 1}, wf=.62, mu=.92, cl=0, cd=(.62, .72), rl=(6000, 6800), g=4, snd='car', tier=0),
 'hatch':        dict(m=(1020, 1280), p=(80, 175), drive={'FWD': .8, 'AWD': .2}, wf=.61, mu=.98, cl=0, cd=(.62, .70), rl=(6300, 7200), g=5, snd='car', tier=1),
 'sedan':        dict(m=(1300, 1650), p=(95, 210), drive={'FWD': .5, 'RWD': .5}, wf=.57, mu=.94, cl=0, cd=(.62, .72), rl=(5800, 6800), g=5, snd='car', tier=1),
 'sedan_classic':dict(m=(1350, 1850), p=(60, 170), drive={'RWD': 1}, wf=.56, mu=.82, cl=0, cd=(.78, .95), rl=(4800, 5800), g=4, snd='muscle_car', tier=0),
 'suv':          dict(m=(1850, 2600), p=(130, 310), drive={'AWD': .8, 'RWD': .2}, wf=.55, mu=.90, cl=0, cd=(.95, 1.15), rl=(5000, 6200), g=6, snd='truck', tier=1, cog=.72),
 'truck':        dict(m=(1950, 2650), p=(170, 330), drive={'RWD': .6, 'AWD': .4}, wf=.57, mu=.88, cl=0, cd=(1.0, 1.2), rl=(5000, 6000), g=6, snd='truck', tier=1, cog=.75),
 'truck_classic':dict(m=(1700, 2100), p=(80, 160), drive={'RWD': 1}, wf=.58, mu=.80, cl=0, cd=(1.0, 1.2), rl=(4200, 5200), g=4, snd='truck', tier=0, cog=.72),
 'ev_truck':     dict(m=(2800, 3100), p=(380, 480), drive={'AWD': 1}, wf=.50, mu=.92, cl=0, cd=(.95, 1.05), rl=(16000, 17000), g=1, snd='ev', tier=2, cog=.66, ev=True),
 'ev':           dict(m=(1700, 2200), p=(240, 500), drive={'AWD': 1}, wf=.49, mu=1.0, cl=0, cd=(.52, .60), rl=(16000, 18000), g=1, snd='ev', tier=2, ev=True),
 'jdm_classic':  dict(m=(930, 1250), p=(85, 150), drive={'RWD': 1}, wf=.53, mu=.94, cl=0, cd=(.60, .70), rl=(7000, 7800), g=5, snd='rally_car', tier=1),
 'jdm':          dict(m=(1050, 1700), p=(130, 420), drive={'RWD': .65, 'AWD': .35}, wf=.55, mu=1.02, cl=.08, cd=(.58, .68), rl=(7000, 8800), g=6, snd='sports_car', tier=2),
 'sports_classic':dict(m=(1050, 1450), p=(120, 240), drive={'RWD': 1}, wf=.48, mu=.95, cl=0, cd=(.58, .68), rl=(6500, 7600), g=5, snd='sports_car', tier=2),
 'sports':       dict(m=(1300, 1650), p=(220, 420), drive={'RWD': .8, 'AWD': .2}, wf=.45, mu=1.06, cl=.15, cd=(.58, .66), rl=(7200, 9000), g=7, snd='sports_car', tier=3),
 'muscle_classic':dict(m=(1500, 1850), p=(200, 330), drive={'RWD': 1}, wf=.56, mu=.86, cl=0, cd=(.70, .82), rl=(5600, 6400), g=4, snd='muscle_car', tier=2),
 'muscle':       dict(m=(1650, 2050), p=(320, 600), drive={'RWD': 1}, wf=.55, mu=1.0, cl=.06, cd=(.68, .76), rl=(6200, 7000), g=6, snd='muscle_car', tier=3),
 'gt_classic':   dict(m=(1000, 1500), p=(180, 300), drive={'RWD': 1}, wf=.52, mu=.92, cl=0, cd=(.58, .70), rl=(6500, 7500), g=5, snd='sports_car', tier=2),
 'gt':           dict(m=(1550, 1800), p=(330, 480), drive={'RWD': 1}, wf=.51, mu=1.04, cl=.10, cd=(.62, .70), rl=(7000, 8000), g=7, snd='sports_car', tier=3),
 'super_classic':dict(m=(1200, 1600), p=(260, 420), drive={'RWD': .85, 'AWD': .15}, wf=.42, mu=1.0, cl=.10, cd=(.62, .72), rl=(7000, 8200), g=5, snd='supercar', tier=3),
 'super':        dict(m=(1380, 1700), p=(420, 640), drive={'RWD': .6, 'AWD': .4}, wf=.42, mu=1.12, cl=.30, cd=(.62, .70), rl=(8000, 9000), g=7, snd='supercar', tier=4),
 'hyper':        dict(m=(1250, 1950), p=(600, 1100), drive={'RWD': .45, 'AWD': .55}, wf=.42, mu=1.18, cl=.60, cd=(.62, .74), rl=(8000, 9000), g=7, snd='supercar', tier=5),
 'hotrod':       dict(m=(1000, 1300), p=(220, 380), drive={'RWD': 1}, wf=.54, mu=.84, cl=0, cd=(.85, 1.0), rl=(5800, 6600), g=4, snd='muscle_car', tier=2),
 'track_toy':    dict(m=(560, 640), p=(220, 260), drive={'RWD': 1}, wf=.42, mu=1.15, cl=.25, cd=(.70, .80), rl=(8200, 8600), g=6, snd='rally_car', tier=3),
 # ---- race cars ----
 'touring':      dict(m=(980, 1250), p=(170, 300), drive={'FWD': .4, 'RWD': .4, 'AWD': .2}, wf=.56, mu=1.25, cl=.35, cd=(.66, .76), rl=(7500, 8800), g=6, snd='rally_car', tier=3, race=True),
 'stock':        dict(m=(1500, 1560), p=(520, 560), drive={'RWD': 1}, wf=.52, mu=1.28, cl=.9, cd=(.68, .74), rl=(8800, 9200), g=4, snd='muscle_car', tier=4, race=True),
 'trophy_truck': dict(m=(2500, 2800), p=(520, 640), drive={'RWD': 1}, wf=.52, mu=1.0, cl=0, cd=(1.1, 1.3), rl=(6500, 7200), g=4, snd='truck', tier=3, race=True, cog=.85),
 'gt3':          dict(m=(1230, 1350), p=(370, 450), drive={'RWD': .92, 'AWD': .08}, wf=.46, mu=1.40, cl=1.5, cd=(.72, .82), rl=(8000, 9200), g=6, snd='sports_car', tier=5, race=True),
 'gt1':          dict(m=(1050, 1200), p=(450, 560), drive={'RWD': 1}, wf=.43, mu=1.45, cl=2.1, cd=(.74, .84), rl=(8200, 9200), g=6, snd='supercar', tier=5, race=True),
 'proto':        dict(m=(880, 1050), p=(430, 560), drive={'RWD': .8, 'AWD': .2}, wf=.44, mu=1.55, cl=3.0, cd=(.78, .90), rl=(8800, 10500), g=6, snd='race_car', tier=6, race=True),
 'open_wheel':   dict(m=(720, 800), p=(560, 750), drive={'RWD': 1}, wf=.45, mu=1.68, cl=4.4, cd=(1.0, 1.15), rl=(11500, 13000), g=8, snd='race_car', tier=6, race=True),
 'vintage_open': dict(m=(560, 640), p=(190, 240), drive={'RWD': 1}, wf=.45, mu=1.05, cl=0, cd=(.55, .65), rl=(8000, 9000), g=5, snd='race_car', tier=3, race=True),
}
MAKES = {
 'hatch_tiny': ['Moreau', 'Pico', 'Brio'], 'hatch': ['Moreau', 'Volken', 'Strada', 'Kaizen'], 'sedan': ['Halden', 'Strada', 'Kaizen', 'Norrland'],
 'sedan_classic': ['Brigham', 'Crestline', 'Halden'], 'suv': ['Ridgeline', 'Norrland', 'Halden'], 'truck': ['Ridgeline', 'Brigham'],
 'truck_classic': ['Ridgeline', 'Brigham'], 'ev_truck': ['Volt Motor'], 'ev': ['Volt Motor'], 'jdm_classic': ['Kaizen', 'Hoshi'],
 'jdm': ['Kaizen', 'Hoshi', 'Raiden'], 'sports_classic': ['Valkor', 'Ashby', 'Lindqvist'], 'sports': ['Valkor', 'Ashby', 'Lindqvist', 'Raiden'],
 'muscle_classic': ['Stallion', 'Brigham', 'Crestline'], 'muscle': ['Stallion', 'Brigham'], 'gt_classic': ['Ashby', 'Aurelia'], 'gt': ['Ashby', 'Aurelia'],
 'super_classic': ['Aurelia', 'Toro Nero'], 'super': ['Aurelia', 'Toro Nero', 'Valkor', 'Ashby'], 'hyper': ['Aurelia', 'Toro Nero', 'Vespera', 'Lindqvist'],
 'hotrod': ['Rodworks'], 'track_toy': ['Ashby'], 'touring': ['Strada', 'Kaizen', 'Volken', 'Moreau'], 'stock': ['Stallion'],
 'trophy_truck': ['Ridgeline'], 'gt3': ['Valkor', 'Aurelia', 'Ashby', 'Raiden', 'Toro Nero', 'Stallion'], 'gt1': ['Vespera', 'Ashby', 'Aurelia'],
 'proto': ['Vespera', 'Lindqvist', 'Valkor'], 'open_wheel': ['Apex Formula'], 'vintage_open': ['Apex Formula'],
}
NAMES = ['Arc', 'Vento', 'Kestrel', 'Nova', 'Rapide', 'Corsa', 'Strata', 'Zephyr', 'Halo', 'Torque', 'Sabre', 'Mirage', 'Furia', 'Lancer', 'Orbit',
         'Comet', 'Tempest', 'Riviera', 'Monarch', 'Vortex', 'Talon', 'Aero', 'Phantom', 'Volta', 'Cobalt', 'Sirocco', 'Meridian', 'Ronin', 'Akira',
         'Hayate', 'Shinobi', 'Kaze', 'Raijin', 'Mustang', 'Bronco', 'Charger', 'Spectre', 'Wraith', 'Corvus', 'Falco', 'Strale', 'Ventus', 'Astra',
         'Pulsar', 'Quasar', 'Nebula', 'Solstice', 'Equinox', 'Helix', 'Vector', 'Apex', 'Summit', 'Ridge', 'Canyon', 'Mesa', 'Sierra', 'Dune',
         'Pioneer', 'Ranger', 'Maverick', 'Outlaw', 'Bandit', 'Rogue', 'Ember', 'Blaze', 'Inferno', 'Flare', 'Ignis', 'Pyro', 'Diablo', 'Toro']
NAMES = [n for n in NAMES if n not in ('Mustang', 'Bronco', 'Charger', 'Diablo', 'Toro')]
SUFFIX = {'hatch': ['GTi', 'S', 'Sport', 'RS', ''], 'hatch_tiny': ['', 'S', 'Cooper', 'City'], 'jdm': ['GT-R', 'Type R', 'RS', 'Turbo', 'Spec-V'],
          'super': ['V10', 'V12', 'S', 'Superleggera', 'GT'], 'hyper': ['Hyper', 'RS', 'Ultimate', 'Evo', 'Zero'], 'muscle': ['SS', 'Hellbound', '6.4', 'GT500', 'R/T'],
          'gt3': ['GT3', 'GT3 R', 'GT3 Evo'], 'gt1': ['GT1', 'LM'], 'proto': ['LMP1', 'LMH', 'Group C', 'LMP2'], 'open_wheel': ['F1', 'F2', 'FX'],
          'touring': ['TCR', 'Group A', 'Rally', 'DTM', 'S1600'], 'stock': ['Stock Car'], 'trophy_truck': ['Trophy Truck'], 'vintage_open': ['Monoposto']}
NAMES = [n for n in NAMES]
used = set()
cars = []
for prefix, meta in [('RaceCar', race_meta), ('Car', road_meta)]:
    for cid in sorted(meta):
        if cid not in T:
            continue
        kind = T[cid]; a = A[kind]; md = meta[cid]
        rnd = random.Random(cid)
        u = lambda lo, hi: lo + (hi - lo) * rnd.random()
        q = rnd.random()  # quality within archetype, correlates power, grip, price
        mass = round(a['m'][0] + (a['m'][1] - a['m'][0]) * (0.35 * rnd.random() + 0.65 * (1 - q) * 0.6 + 0.2), 0)
        kw = round(a['p'][0] + (a['p'][1] - a['p'][0]) * (0.25 * rnd.random() + 0.75 * q), 0)
        drive = rnd.choices(list(a['drive']), weights=list(a['drive'].values()))[0]
        if kind in ('hatch_tiny',) and cid == 'Car_234': drive = 'RWD'
        if prefix == 'Car' and kind == 'hatch' and cid in ('Car_221',): drive = 'AWD'
        if cid in ('Car_106', 'Car_112', 'Car_147', 'Car_229'): drive = 'AWD'
        if cid in ('Car_144', 'Car_155', 'Car_203', 'Car_186', 'Car_202', 'Car_253', 'Car_194', 'Car_185', 'Car_052'): drive = 'RWD'
        rl = round(u(*a['rl']) / 100) * 100
        ev = a.get('ev', False)
        gears_n = a['g'] if not ev else 1
        # gear ratios: geometric progression, first gear tall for torquey engines
        first = u(2.9, 3.6) if gears_n > 1 else 1.0
        last = u(0.62, 0.86) if gears_n >= 6 else u(0.80, 1.0)
        ratios = [round(first * (last / first) ** (i / max(1, gears_n - 1)), 3) for i in range(gears_n)]
        wheel_r = sum(w[3] for w in md['wheels'].values()) / 4
        # final drive so that top gear tops out near aero-limited top speed
        cd_a = round(u(*a['cd']) * (md['bbox']['width'] * md['bbox']['height'] * 0.8 / 2.0) ** 0.5, 3)
        v_top = (2 * kw * 1000 * 0.86 / (1.2 * cd_a)) ** (1 / 3)
        if ev:
            final = rl * 2 * math.pi / 60 * wheel_r / (v_top * 1.02)
        else:
            final = rl * 2 * math.pi / 60 * wheel_r / (v_top * 1.03 * ratios[-1])
        cl_a = round(a['cl'] * u(0.85, 1.15), 3)
        wf = round(a['wf'] + u(-0.03, 0.03), 3)
        if drive == 'FWD': wf = max(wf, 0.58)
        cog = round(a.get('cog', md['bbox']['height'] * 0.36 + 0.02), 3)
        if a.get('race'): cog = round(min(cog, md['bbox']['height'] * 0.30), 3)
        mu = round(a['mu'] * u(0.97, 1.03) * (0.98 + 0.04 * q), 3)
        peak_frac = u(0.72, 0.9)
        torque_flat = round(u(0.2, 0.9) if kind in ('muscle', 'muscle_classic', 'truck', 'suv', 'hotrod', 'stock', 'trophy_truck') else u(0.0, 0.6), 2)
        turbo = kind in ('jdm', 'hyper', 'super', 'gt3', 'touring', 'sports') and rnd.random() < 0.5
        make = rnd.choice(MAKES[kind])
        for _ in range(50):
            model = rnd.choice(NAMES); suf = rnd.choice(SUFFIX.get(kind, ['', 'GT', 'S', 'LX', 'Sport']))
            nm = f'{make} {model} {suf}'.strip()
            if nm not in used: break
        used.add(nm)
        cars.append(dict(
            id=cid, file=('race/' if prefix == 'RaceCar' else 'road/') + cid + '.gltf', name=nm, make=make, type=kind,
            race=bool(a.get('race')), tier=a['tier'], quality=round(q, 3),
            mass=mass, power_kw=kw, redline=rl, idle=900 if not ev else 0, peak_frac=round(peak_frac, 3), torque_flat=torque_flat, turbo=turbo,
            gears=ratios, final_drive=round(final, 3), shift_time=round(u(0.06, 0.12) if a.get('race') else u(0.15, 0.32), 3), electric=ev,
            drive=drive, awd_front=round(u(0.3, 0.45), 2), diff='lsd' if (a.get('race') or q > 0.5 or kind in ('muscle', 'super', 'hyper', 'jdm')) else 'open',
            lsd=round(u(0.25, 0.6), 2), weight_front=wf, cog_height=cog, tire_mu=mu, tire_stiff=round(u(0.9, 1.15) * (1.15 if a.get('race') else 1.0), 3),
            brake=round((1.0 + 0.6 * (a['tier'] / 6)) * u(0.92, 1.08), 3), brake_bias=round(0.62 + (0.04 if a.get('race') else 0.0) + u(-0.02, 0.02), 3),
            steer_lock=round(u(30, 36) if not a.get('race') else u(22, 28), 1),
            spring_f=round(u(1.3, 1.8) if not a.get('race') else u(2.4, 3.6), 2), spring_r=0.0, damping=round(u(0.28, 0.40) if not a.get('race') else u(0.45, 0.6), 2),
            arb_f=round(u(0.3, 0.6), 2), arb_r=round(u(0.2, 0.5), 2), travel=round(0.22 if kind == 'trophy_truck' else (u(0.11, 0.16) if not a.get('race') else u(0.06, 0.09)), 3),
            cd_a=cd_a, cl_a=cl_a, aero_bal=round(u(0.40, 0.48), 3), sound=a['snd'],
            dims=md['bbox'], wheelbase=md['wheelbase'], wheels=md['wheels'], tris=md['tris']))
        c = cars[-1]; c['spring_r'] = round(c['spring_f'] * u(1.03, 1.15), 2)
os.makedirs(ROOT + '/data', exist_ok=True)
json.dump(cars, open(ROOT + '/data/cars_base.json', 'w'), indent=0)
from collections import Counter
print(len(cars), Counter(c['type'] for c in cars).most_common())
