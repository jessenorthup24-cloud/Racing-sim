#!/usr/bin/env python3
"""Per-car tuning presets (Dec 14, Jesse: "It has to be specific and fine tuned to each individual
vehicle"). Searches each car's Agile, Stable, Drift and Top speed tunes with tools/preset_eval.gd
(many cars at once on a flat plane, headless) and writes data/presets.json, which Perf.preset_tune
reads. Each preset is scored against the car's own stock behaviour:

  Agile      turns further in slow, medium and fast bends, without snapping or sliding much more
             than stock when you lift, brake into a bend, flick or power out, and keeps traction
  Stable     slides less in every one of those, puts the power down at least as well, and still
             turns at least 85% as far as stock
  Drift      holds a 15-50 degree slide after a handbrake entry and after a lift-off flick, with no
             spin, keeps speed in the slide, while an uncorrected yank still overdoes it
  Top speed  the highest top speed the gearing and wing allow, without being slower over a long
             straight or less stable in a fast sweeper

  python3 tools/tune_presets.py [--cars id,id] [--jobs 4] [--godot PATH] [--work DIR]
Writes data/presets.json and, in --work, before.json, after.json and report.csv.
"""
import argparse
import json
import math
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
H = ["bend", "slow", "lift", "exit", "flick", "trail", "hsb"]
D = ["d_skill", "d_lift", "d_yank", "d_long", "d_switch"]
ALL = H + D + ["straight"]
DUR = {"bend": 3.6, "slow": 3.6, "lift": 3.6, "exit": 3.6, "flick": 3.2, "trail": 2.2, "hsb": 3.6,
       "d_skill": 4.6, "d_lift": 4.6, "d_yank": 4.6, "d_long": 8.6, "d_switch": 7.6, "straight": 50.0, "launch": 30.0}
LIM = {"arb_f": (0.0, 1.0), "arb_r": (0.0, 1.0), "bias": (0.5, 0.78), "steer": (18.0, 40.0),
       "diff": (0.0, 1.0), "final": (0.85, 1.15), "aero": (0.5, 1.5),
       "camber_f": (-4.0, 0.0), "camber_r": (-4.0, 0.0)}
NAMES = ["Stock", "Agile", "Stable", "Drift", "Top speed"]


def clamp(k, v):
    lo, hi = LIM[k]
    return round(min(hi, max(lo, v)), 3)


def stock_camber(c):
    """Perf.camber_stock: race cars sit near -2.5 degrees, road cars near -1."""
    return (-2.8, -2.0) if c.get("race") else (-1.2, -1.0)


def stock_tune(c):
    t = {"arb_f": c["arb_f"], "arb_r": c["arb_r"], "bias": c["brake_bias"], "steer": c["steer_lock"],
         "diff": c["lsd"] if c["diff"] == "lsd" else 0.0, "final": 1.0, "ride": 0.0}
    if c["cl_a"] > 0.05:
        t["aero"] = 1.0
    return {k: (round(v, 3) if isinstance(v, float) else v) for k, v in t.items()}


def old_preset(c, i):
    """The build-15 presets, as Perf.preset_tune gave them, for the before table."""
    s = stock_tune(c)
    lsd0 = s["diff"]
    t = dict(s)
    if i == 1:
        t.update(arb_f=clamp("arb_f", s["arb_f"] - 0.2), arb_r=clamp("arb_r", s["arb_r"] + 0.1),
                 bias=clamp("bias", s["bias"] - 0.05), steer=clamp("steer", s["steer"] + 4), diff=clamp("diff", lsd0 * 0.6))
    elif i == 2:
        t.update(arb_f=clamp("arb_f", s["arb_f"] + 0.2), arb_r=clamp("arb_r", s["arb_r"] - 0.25),
                 bias=clamp("bias", s["bias"] + 0.04), diff=clamp("diff", lsd0 + 0.2))
        if "aero" in t:
            t["aero"] = 1.25
    elif i == 3:
        t.update(arb_f=0.15, arb_r=0.85, diff=1.0, steer=40.0, bias=0.55, final=1.06)
    elif i == 4:
        t["final"] = 0.88
        if "aero" in t:
            t["aero"] = 0.7
    return t


# ---------------------------------------------------------------- running the evaluator
def run_batch(items, args, tag):
    """items: [{key, car, tune, scen}] -> {key: {scen: metrics}}"""
    if not items:
        return {}
    # spread the work over the processes by how long each item runs
    shards = [[] for _ in range(args.jobs)]
    load = [0.0] * args.jobs
    for it in sorted(items, key=lambda x: -sum(DUR[s] for s in x["scen"])):
        k = load.index(min(load))
        shards[k].append(it)
        load[k] += sum(DUR[s] for s in it["scen"])
    procs = []
    for k, sh in enumerate(shards):
        if not sh:
            continue
        fin = os.path.join(args.work, f"{tag}_{k}_in.json")
        fout = os.path.join(args.work, f"{tag}_{k}_out.json")
        json.dump(sh, open(fin, "w"))
        env = dict(os.environ, EVAL_IN=fin, EVAL_OUT=fout)
        log = open(os.path.join(args.work, f"{tag}_{k}.log"), "w")
        procs.append((subprocess.Popen([args.godot, "--headless", "--fixed-fps", "120", "--path", ROOT,
                                         "-s", "res://tools/preset_eval.gd"], env=env, stdout=log, stderr=subprocess.STDOUT), fout))
    out = {}
    for p, fout in procs:
        p.wait()
        if not os.path.exists(fout):
            sys.exit(f"evaluator failed ({fout}), see the log beside it")
        out.update(json.load(open(fout)))
    return out


# ---------------------------------------------------------------- scoring
def g(m, s, k, d=0.0):
    return float(m.get(s, {}).get(k, d))


def spun(m, scen):
    return any(m.get(s, {}).get("spun", False) for s in scen)


def rot(m):
    return 0.45 * g(m, "bend", "turn") + 0.35 * g(m, "slow", "turn") + 0.2 * g(m, "hsb", "turn") * 2.0


def unruly(m):
    """How far the car slides where it shouldn't: after a lift, a flick, power out of a slow bend,
    braking into a bend and in a fast sweeper. Each in degrees, +2 so tiny numbers don't dominate."""
    return [g(m, "lift", "lmax") + 2, g(m, "flick", "max") + 2, g(m, "exit", "max") + 2,
            g(m, "trail", "max") + 2, g(m, "hsb", "max") + 2]


def score_agile(m, s):
    if spun(m, H):
        return -99.0
    r = rot(m) / rot(s)
    u, u0 = unruly(m), unruly(s)
    # allowed: up to 1.6x stock's slide (or +4 degrees, whichever is more) in each, never past 14
    over = sum(max(0.0, a - max(b * 1.6, b + 4.0)) + max(0.0, a - 16.0) for a, b in zip(u, u0))
    tr = g(m, "exit", "dv") / max(0.5, g(s, "exit", "dv"))
    calm = sum(a / b for a, b in zip(u, u0)) / len(u)
    # the preset says to go gently on the throttle, so some traction may go, not much, and a
    # car that slides a lot more everywhere is unruly, not agile
    return r - 0.08 * over - 0.15 * max(0.0, calm - 1.0) - 3.0 * max(0.0, 0.75 - tr)


def score_stable(m, s):
    if spun(m, H):
        return -99.0
    u, u0 = unruly(m), unruly(s)
    calm = sum(a / b for a, b in zip(u, u0)) / len(u)
    tr = g(m, "exit", "dv") / max(0.5, g(s, "exit", "dv"))
    r = rot(m) / rot(s)
    slip = (g(m, "bend", "mslip") + 2) / (g(s, "bend", "mslip") + 2)
    return -calm - 0.3 * slip + 0.6 * min(tr - 1.0, 0.15) - 4.0 * max(0.0, 0.86 - r)


DHOLD = ["d_skill", "d_lift", "d_long", "d_switch"]


def drift_pts(m):
    """Drift-event points over the four held slides (a long one, a switch, two short entries)."""
    return sum(g(m, k, "pts") for k in DHOLD)


def drift_band(m):
    return sum(g(m, k, "band") for k in DHOLD) / len(DHOLD)


def score_drift(m, s):
    if spun(m, ["bend"]):
        return -99.0
    pen = 0.6 * sum(1 for k in DHOLD if m.get(k, {}).get("spun", False))
    pts = drift_pts(m) / max(50.0, drift_pts(s))
    band = drift_band(m)
    # an uncorrected yank should still overdo it (spin or wash out), not hand over a neat slide
    if not m["d_yank"].get("spun", False) and g(m, "d_yank", "band") > 0.6:
        pen += 0.3
    # the drift tune is loose on purpose, but a gentle bend must not spin it and lifting in a
    # bend may step out, not snap round
    if spun(m, ["lift", "exit"]):
        pen += 0.25
    return 0.5 * band + pts - pen


def d3000(m):
    st = m.get("straight", {})
    if "d3000" in st:
        return st["d3000"]
    if "d1500" in st and st.get("vmax", 0) > 1:
        return st["d1500"] + 1500.0 / (st["vmax"] / 3.6)
    return 999.0


def score_top(m, s):
    if spun(m, ["hsb", "bend", "trail"]) or "straight" not in m:
        return -99.0
    st, s0 = m["straight"], s["straight"]
    pen = 0.0
    # never slower over a long straight than stock (1500 m from 80 km/h)
    pen += max(0.0, st.get("d1500", 999) - s0.get("d1500", 999) * 1.003) * 4.0
    if "hsb" in m:
        pen += max(0.0, g(m, "hsb", "max") - (g(s, "hsb", "max") + 1.5)) * 2.0
    return st.get("vmax", 0.0) - 2.0 * max(0.0, d3000(m) - d3000(s)) - pen


SCORE = {1: score_agile, 2: score_stable, 3: score_drift, 4: score_top}
SCEN = {1: H, 2: H, 3: D + ["bend", "lift", "exit"], 4: ["straight", "hsb", "bend", "trail"]}


# ---------------------------------------------------------------- what each search step tries
def axes(i, c):
    s = stock_tune(c)
    aero = "aero" in s
    drive = c["drive"]
    lsd0 = s["diff"]

    def bal(t, shift):
        """Move the grip balance: shift < 0 softens the front and stiffens the rear (more
        rotation), > 0 the other way. Split 60/40 front/rear, spilling over at the slider ends."""
        t = dict(t)
        df, dr = 0.6 * shift, -0.4 * shift
        f = s["arb_f"] + df
        r = s["arb_r"] + dr
        if f < 0:
            r -= f
            f = 0.0
        if f > 1:
            r -= f - 1
            f = 1.0
        if r < 0:
            f += r
            r = 0.0
        if r > 1:
            f -= r - 1
            r = 1.0
        t["arb_f"], t["arb_r"] = clamp("arb_f", f), clamp("arb_r", r)
        return t

    def setk(k, vals):
        return lambda t: [dict(t, **{k: clamp(k, v)}) for v in vals]

    if i == 1:   # Agile
        return [
            lambda t: [bal(t, x) for x in (-0.12, -0.22, -0.32, -0.42, -0.55, -0.7)],
            setk("diff", [lsd0 * f for f in ((0.3, 0.55, 0.8, 1.0) if drive != "FWD" else (0.25, 0.5, 0.75, 1.0))] if lsd0 > 0.02 else [0.0, 0.15]),
            setk("steer", [s["steer"] + d for d in (0, 2, 4, 6)]),
            setk("bias", [s["bias"] + d for d in (0.0, -0.025, -0.05)]),
            lambda t: [bal(t, x) for x in (-0.1, -0.18, -0.26, -0.34, -0.42, -0.5, -0.6, -0.7)],
        ]
    if i == 2:   # Stable
        a = [
            lambda t: [bal(t, x) for x in (0.08, 0.16, 0.25, 0.35, 0.45, 0.6)],
            setk("diff", [lsd0 + d for d in ((0.1, 0.2, 0.3, 0.45) if drive != "FWD" else (0.0, 0.1, 0.2))]),
            setk("bias", [s["bias"] + d for d in (0.0, 0.02, 0.04)]),
            setk("steer", [s["steer"] + d for d in (0, -2)]),
        ]
        if aero:
            a.append(setk("aero", [1.0, 1.12, 1.25, 1.4]))
        a.append(lambda t: [bal(t, x) for x in (0.06, 0.12, 0.18, 0.25, 0.32, 0.4, 0.5, 0.6)])
        return a
    if i == 3:   # Drift
        return [
            lambda t: [dict(t, arb_f=f, arb_r=r) for f in (0.05, 0.25) for r in (0.75, 0.95)],
            setk("diff", [0.85, 1.0]),
            setk("final", [1.0, 1.04, 1.08]),
            setk("steer", [36.0, 38.0, 40.0]),
            setk("bias", [0.52, 0.55, 0.58]),
            lambda t: [dict(t, arb_f=clamp("arb_f", t["arb_f"] + df), arb_r=clamp("arb_r", t["arb_r"] + dr)) for df, dr in ((-0.08, 0), (0.08, 0), (0, -0.08), (0, 0.08))],
        ]
    if i == 4:   # Top speed
        a = [setk("final", [0.85, 0.9, 0.95, 1.0, 1.05, 1.1, 1.15])]
        if aero:
            a.append(setk("aero", [0.6, 0.7, 0.8, 0.9, 1.0]))
        a.append(lambda t: [dict(t, final=clamp("final", t["final"] + d)) for d in (-0.03, -0.015, 0.0, 0.015, 0.03)])
        return a


def start(i, c):
    """Where each search starts: the build-15 preset for that car (Drift and Top speed from stock
    values, since their fixed numbers are what made them miss on some cars)."""
    if i == 3:
        t = dict(stock_tune(c), arb_f=0.15, arb_r=0.85, diff=1.0, steer=40.0, bias=0.55, final=1.06)
        return t
    if i == 4:
        return stock_tune(c)
    return old_preset(c, i)


# ---------------------------------------------------------------- notes the garage shows
def note(c, i, t, m, s):
    st = stock_tune(c)
    bits = []

    def pc(v):
        return int(round(v * 100))
    if abs(t["arb_f"] - st["arb_f"]) > 0.01:
        bits.append(f"front bar {pc(st['arb_f'])} to {pc(t['arb_f'])}%")
    if abs(t["arb_r"] - st["arb_r"]) > 0.01:
        bits.append(f"rear bar {pc(st['arb_r'])} to {pc(t['arb_r'])}%")
    if abs(t["diff"] - st["diff"]) > 0.01:
        bits.append(f"diff lock {pc(st['diff'])} to {pc(t['diff'])}%")
    if abs(t["steer"] - st["steer"]) > 0.4:
        bits.append(f"steering lock {int(round(st['steer']))} to {int(round(t['steer']))}°")
    if abs(t["bias"] - st["bias"]) > 0.004:
        bits.append(f"brake bias {pc(st['bias'])} to {pc(t['bias'])}% front")
    if abs(t["final"] - 1.0) > 0.004:
        bits.append(f"final drive x{t['final']:.2f}")
    if "aero" in t and abs(t["aero"] - 1.0) > 0.01:
        bits.append(f"downforce {pc(t['aero'])}%")
    cf, cr = stock_camber(c)
    if abs(t.get("camber_f", cf) - cf) > 0.04:
        bits.append(f"front camber {cf:.1f} to {t['camber_f']:.1f}°")
    if abs(t.get("camber_r", cr) - cr) > 0.04:
        bits.append(f"rear camber {cr:.1f} to {t['camber_r']:.1f}°")
    what = ""
    tr = int(round((g(m, "exit", "dv") / max(0.5, g(s, "exit", "dv")) - 1) * 100))
    if i == 1:
        n = int(round((rot(m) / rot(s) - 1) * 100))
        # a few grippy race cars already turn in as far as their tyres allow; say so plainly
        what = (f"turns {n}% further in bends" if n >= 3
                else "already turns in close to its grip limit, so Agile changes little on this car")
    elif i == 2:
        calm = sum(a / b for a, b in zip(unruly(m), unruly(s))) / 5.0
        n = int(round((1 - calm) * 100))
        what = (f"slides {n}% less when you lift, brake or power out of a bend" if n >= 4
                else "already steady, so Stable changes little on this car")
        if tr >= 5:
            what += f", and pulls {tr}% harder out of slow corners"
    elif i == 3:
        what = f"scores {int(round((drift_pts(m) / max(50.0, drift_pts(s)) - 1) * 100))}% more drift points than stock"
    elif i == 4:
        dv = m["straight"]["vmax"] - s["straight"]["vmax"]
        what = (f"top speed {int(round(m['straight']['vmax']))} km/h ({dv:+.0f})" if abs(dv) >= 0.5
                else f"top speed {int(round(m['straight']['vmax']))} km/h, already geared for it")
    effect = what[0].upper() + what[1:] + "."
    return ("On this car: " + ", ".join(bits) + ". " if bits else "") + effect, effect


# ---------------------------------------------------------------- camber (build 140)
def camber_axes(i, c):
    """Camber steps tried on top of a car's current preset: Agile leans the front in (more front
    grip turns it in) and may free the rear; Stable leans the rear in; Drift leans the front in hard
    and stands the rear up so it lets go. Top speed keeps stock camber."""
    cf, cr = stock_camber(c)

    def setk(k, vals):
        return lambda t: [dict(t, **{k: clamp(k, v)}) for v in vals]
    if i == 1:
        return [setk("camber_f", [cf, -2.0, -2.5, -3.0, -3.5]), setk("camber_r", [cr, cr + 0.5, cr + 1.0, cr - 0.5])]
    if i == 2:
        return [setk("camber_r", [cr, -1.5, -2.0, -2.5, -3.0]), setk("camber_f", [cf, cf + 0.4, cf - 0.5, cf - 1.0])]
    if i == 3:
        return [lambda t: [dict(t, camber_f=f, camber_r=r) for f in (cf, -2.5, -3.5) for r in (cr, -0.5, 0.0)],
                setk("camber_f", [t_ for t_ in (-2.0, -3.0, -4.0)])]
    return []


def camber_main(args, cars, ids):
    """Keep each car's presets and search camber alone on Agile, Stable and Drift; a camber is kept
    only where it beats the preset as it was by a clear margin, so the rest stay at stock camber."""
    t0 = time.time()
    cur = json.load(open(args.out))
    scen0 = sorted(set(H + D))
    stock = run_batch([{"key": f"{cid}|0", "car": cid, "tune": stock_tune(cars[cid]), "scen": scen0} for cid in ids], args, "cstock")
    print(f"stock: {len(stock)} runs, {time.time() - t0:.0f} s", flush=True)
    best = {}
    for cid in ids:
        for i in (1, 2, 3):
            t = dict(stock_tune(cars[cid]))
            t.update(cur[cid][str(i)]["tune"])
            best[(cid, i)] = [t, None, None]
    res = run_batch([{"key": f"{cid}|{i}|s", "car": cid, "tune": b[0], "scen": SCEN[i]} for (cid, i), b in best.items()], args, "cs0")
    for (cid, i), b in best.items():
        b[1] = res[f"{cid}|{i}|s"]
        b[2] = SCORE[i](b[1], stock[f"{cid}|0"])
    base_score = {k: b[2] for k, b in best.items()}
    ax = {(cid, i): camber_axes(i, cars[cid]) for (cid, i) in best}
    step = 0
    while True:
        items, cand = [], {}
        for key, b in best.items():
            if step >= len(ax[key]):
                continue
            seen = {json.dumps(b[0], sort_keys=True)}
            for n, t in enumerate(ax[key][step](b[0])):
                sig = json.dumps(t, sort_keys=True)
                if sig in seen:
                    continue
                seen.add(sig)
                k = f"{key[0]}|{key[1]}|c{step}|{n}"
                cand[k] = (key, t)
                items.append({"key": k, "car": key[0], "tune": t, "scen": SCEN[key[1]]})
        if not items:
            break
        res = run_batch(items, args, f"cstep{step}")
        for k, (key, t) in cand.items():
            m = res[k]
            sc = SCORE[key[1]](m, stock[f"{key[0]}|0"])
            if sc > best[key][2] + args.margin:
                best[key] = [t, m, sc]
        print(f"camber step {step}: {len(items)} runs, {time.time() - t0:.0f} s", flush=True)
        step += 1
    changed = 0
    rows = []
    for (cid, i), b in best.items():
        cf, cr = stock_camber(cars[cid])
        t = {k: v for k, v in b[0].items() if k != "ride"}
        same = abs(t.get("camber_f", cf) - cf) < 0.04 and abs(t.get("camber_r", cr) - cr) < 0.04
        if same:
            t.pop("camber_f", None)
            t.pop("camber_r", None)
        if same or b[2] <= base_score[(cid, i)] + args.margin:
            continue
        for k in ("camber_f", "camber_r"):
            if k in t and abs(t[k] - (cf if k == "camber_f" else cr)) < 0.04:
                t.pop(k)
        nt, eff = note(cars[cid], i, t, b[1], stock[f"{cid}|0"])
        cur[cid][str(i)] = {"tune": t, "note": nt, "effect": eff}
        changed += 1
        rows.append(f"{cid},{NAMES[i]},{t.get('camber_f', cf)},{t.get('camber_r', cr)},{base_score[(cid, i)]:.4f},{b[2]:.4f}")
    open(os.path.join(args.work, "camber.csv"), "w").write("car,preset,camber_f,camber_r,score_before,score_after\n" + "\n".join(rows) + "\n")
    json.dump(dict({"_about": cur.get("_about", "")}, **{k: cur[k] for k in sorted(cur) if k != "_about"}), open(args.out, "w"), indent=0, separators=(",", ":"))
    print(f"camber: {changed} of {len(best)} presets now set camber, {time.time() - t0:.0f} s, wrote {args.out}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cars", default="")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    ap.add_argument("--work", default="/tmp/presets")
    ap.add_argument("--out", default=os.path.join(ROOT, "data", "presets.json"))
    ap.add_argument("--renote", action="store_true", help="only rewrite the notes in --out from --work's before/after runs")
    ap.add_argument("--camber", action="store_true", help="keep the presets in --out and search camber alone on Agile, Stable and Drift (build 140)")
    ap.add_argument("--margin", type=float, default=0.005, help="--camber: how much better a camber must score to be kept")
    args = ap.parse_args()
    os.makedirs(args.work, exist_ok=True)
    cars = {c["id"]: c for c in json.load(open(os.path.join(ROOT, "data", "cars.json")))}
    if args.renote:
        cur = json.load(open(args.out))
        before = json.load(open(os.path.join(args.work, "before.json")))
        after = json.load(open(os.path.join(args.work, "after.json")))
        for cid, ps in cur.items():
            if cid.startswith("_"):
                continue
            for i, p in ps.items():
                p["note"], p["effect"] = note(cars[cid], int(i), p["tune"], after[f"{cid}|{i}"], before[f"{cid}|0"])
        json.dump(cur, open(args.out, "w"), indent=0, separators=(",", ":"))
        return
    ids = args.cars.split(",") if args.cars else sorted(cars)
    if args.camber:
        cur_ids = set(json.load(open(args.out)))
        camber_main(args, cars, [cid for cid in ids if cid in cur_ids])
        return
    t0 = time.time()

    # before: stock and the old presets on every car, every scenario
    before = run_batch([{"key": f"{cid}|{i}", "car": cid, "tune": (stock_tune(cars[cid]) if i == 0 else old_preset(cars[cid], i)), "scen": ALL}
                        for cid in ids for i in range(5)], args, "before")
    json.dump(before, open(os.path.join(args.work, "before.json"), "w"))
    print(f"before: {len(before)} runs, {time.time() - t0:.0f} s", flush=True)
    stock = {cid: before[f"{cid}|0"] for cid in ids}

    best = {}   # (cid, i) -> [tune, metrics, score]
    for cid in ids:
        for i in range(1, 5):
            t = start(i, cars[cid])
            best[(cid, i)] = [t, None, None]
    # score the starting points
    res = run_batch([{"key": f"{cid}|{i}|s", "car": cid, "tune": best[(cid, i)][0], "scen": SCEN[i]} for (cid, i) in best], args, "s0")
    for (cid, i), b in best.items():
        b[1] = res[f"{cid}|{i}|s"]
        b[2] = SCORE[i](b[1], stock[cid])
    ax = {(cid, i): axes(i, cars[cid]) for (cid, i) in best}
    step = 0
    while True:
        items, cand = [], {}
        for key, b in best.items():
            if step >= len(ax[key]):
                continue
            seen = {json.dumps(b[0], sort_keys=True)}
            for n, t in enumerate(ax[key][step](b[0])):
                sig = json.dumps(t, sort_keys=True)
                if sig in seen:
                    continue
                seen.add(sig)
                k = f"{key[0]}|{key[1]}|{step}|{n}"
                cand[k] = (key, t)
                items.append({"key": k, "car": key[0], "tune": t, "scen": SCEN[key[1]]})
        if not items:
            break
        res = run_batch(items, args, f"step{step}")
        for k, (key, t) in cand.items():
            m = res[k]
            sc = SCORE[key[1]](m, stock[key[0]])
            if sc > best[key][2] + 1e-4:
                best[key] = [t, m, sc]
        print(f"step {step}: {len(items)} runs, {time.time() - t0:.0f} s", flush=True)
        step += 1

    # after: the chosen presets, every scenario, for the table and the notes
    after_items = [{"key": f"{cid}|{i}", "car": cid, "tune": best[(cid, i)][0], "scen": ALL} for (cid, i) in best]
    after = run_batch(after_items, args, "after")
    for cid in ids:
        after[f"{cid}|0"] = stock[cid]
    json.dump(after, open(os.path.join(args.work, "after.json"), "w"))
    out = json.load(open(args.out)) if os.path.exists(args.out) and args.cars else {}
    out.pop("_about", None)
    for cid in ids:
        out[cid] = {}
        for i in range(1, 5):
            t = {k: v for k, v in best[(cid, i)][0].items() if k != "ride"}
            nt, eff = note(cars[cid], i, t, after[f"{cid}|{i}"], stock[cid])
            out[cid][str(i)] = {"tune": t, "note": nt, "effect": eff}
    about = "Per-car tuning presets, from tools/tune_presets.py (do not edit by hand; rerun the tool when cars or physics change)."
    json.dump(dict({"_about": about}, **{k: out[k] for k in sorted(out)}), open(args.out, "w"), indent=0, separators=(",", ":"))
    print(f"done in {time.time() - t0:.0f} s, wrote {args.out}")


if __name__ == "__main__":
    main()
