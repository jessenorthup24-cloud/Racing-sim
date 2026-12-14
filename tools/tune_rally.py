#!/usr/bin/env python3
"""Works out each car's Rally tuning preset (build 131) and writes it into data/presets.json as "5".

Same idea as tools/tune_presets.py (which it borrows from): every car is driven headless by
tools/preset_eval.gd, here on gravel with the race's gravel-stage suspension (race.gd _rally_setup):
a gravel bend, a slow gravel bend with full throttle out, a pendulum flick, hard braking, flat out
over rough ground (swells, potholes, two crests) and a bend held over the same rough ground. A
coordinate search over ride height, anti-roll bars, diff, brake bias, steering lock and gearing keeps
whatever makes the car quicker and steadier there than stock, and throws out anything that spins,
rolls it or leaves the line over the bumps.

  python3 tools/tune_rally.py --godot /path/to/godot [--cars Car_001,Car_002] [--jobs 4]
"""
import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tune_presets as tp  # noqa: E402

LINES = ["r_rl0", "r_rl1", "r_rl2", "r_rl3"]   # four lines over the rough ground for the search
HOLD = ["r_rl4", "r_rl5"]                       # two more, kept out of it, to check the result
R = ["r_bend", "r_exit", "r_flick", "r_brake"] + LINES + ["r_rbend"]
tp.DUR.update({"r_bend": 3.5, "r_exit": 3.5, "r_flick": 3.2, "r_brake": 2.5, "r_rbend": 5.0})
tp.DUR.update({x: 9.0 for x in LINES + HOLD})
RIDE = (0.0, 0.05)


def g(m, s, k, d=0.0):
    """As tune_presets.g, with "rough" the mean of the search lines over the rough ground and
    "hold" the mean of the two held-out ones."""
    if s in ("rough", "hold"):
        ls = LINES if s == "rough" else HOLD
        return sum(tp.g(m, x, k, d) for x in ls) / len(ls)
    return tp.g(m, s, k, d)


def clamp(k, v):
    if k == "ride":
        return round(min(RIDE[1], max(RIDE[0], v)), 3)
    return tp.clamp(k, v)


def ratio(a, b, floor=0.5):
    return a / max(floor, b)


def lost(m, s):
    """Spun, rolled, or left the line over the rough ground."""
    if tp.spun(m, R):
        return True
    return any(g(m, r, "lat_max") > max(12.0, g(s, r, "lat_max") + 6.0) for r in LINES)


def kicked(m, w="rough"):
    """How much the bumps throw the car about at 100 km/h on a straight line: how far it slides
    sideways and yaws on average, and how far the driver lets it wander off the line."""
    return 1.0 + g(m, w, "slip_mean") + 0.05 * g(m, w, "yr_rms") + 0.3 * g(m, w, "lat_rms")


def score(m, s):
    if lost(m, s):
        return -99.0
    sc = (0.25 * min(2.0, ratio(g(m, "r_exit", "dv") + 1.0, g(s, "r_exit", "dv") + 1.0))
          + 0.15 * ratio(g(m, "r_bend", "turn"), g(s, "r_bend", "turn"))
          + 0.15 * ratio(g(m, "r_rbend", "turn"), g(s, "r_rbend", "turn"))
          + 0.25 * min(1.6, kicked(s) / kicked(m))
          + 0.10 * ratio(g(m, "rough", "contact"), g(s, "rough", "contact"))
          + 0.10 * ratio(1.0 - g(m, "rough", "bottom"), 1.0 - g(s, "rough", "bottom")))
    # rally is sliding round corners: keep the rotation in gravel bends (no more than 3% less than
    # stock) so the extra traction out of bends doesn't come from a car that won't turn
    rot = (ratio(g(m, "r_bend", "turn"), g(s, "r_bend", "turn")) + ratio(g(m, "r_rbend", "turn"), g(s, "r_rbend", "turn"))) / 2
    sc -= 2.0 * max(0.0, 0.97 - rot)
    # composure: a flick that won't settle, longer braking, wallowing over the bumps
    sc -= 0.01 * max(0.0, g(m, "r_flick", "late") - (g(s, "r_flick", "late") + 4.0))
    sc -= 0.05 * max(0.0, g(m, "r_brake", "v1") - (g(s, "r_brake", "v1") + 0.6))
    sc -= 0.005 * max(0.0, g(m, "rough", "roll") - (g(s, "rough", "roll") * 1.5 + 4.0))
    return sc


def axes(c):
    s = tp.stock_tune(c)
    lsd0 = s["diff"]
    fwd = c["drive"] == "FWD"

    def setk(k, vals):
        return lambda t: [dict(t, **{k: clamp(k, v)}) for v in vals]

    def bars(t, k, sh):
        return dict(t, arb_f=clamp("arb_f", s["arb_f"] * k + sh), arb_r=clamp("arb_r", s["arb_r"] * k - sh))
    return [
        setk("ride", [0.0, 0.02, 0.035, 0.05]),
        lambda t: [bars(t, k, sh) for k in (1.0, 0.75, 0.5, 0.3) for sh in (-0.08, 0.0, 0.08)],
        setk("diff", [lsd0] + ([0.2, 0.35, 0.5] if fwd else [0.35, 0.5, 0.65, 0.8])),
        setk("bias", [s["bias"] + d for d in (0.0, -0.03, -0.06)]),
        setk("steer", [s["steer"] + d for d in (0, 3, 6)]),
        setk("final", [1.0, 1.04, 1.08]),
        lambda t: [dict(t, arb_f=clamp("arb_f", t["arb_f"] + df), arb_r=clamp("arb_r", t["arb_r"] + dr))
                   for df, dr in ((-0.08, 0), (0.08, 0), (0, -0.08), (0, 0.08))],
        setk("ride", [t0 for t0 in (0.02, 0.035, 0.05)]),
    ]


def start(c, from_stock=False):
    s = tp.stock_tune(c)
    if from_stock:
        return dict(s, ride=0.0)
    fwd = c["drive"] == "FWD"
    return dict(s, ride=0.03, arb_f=clamp("arb_f", s["arb_f"] * 0.7), arb_r=clamp("arb_r", s["arb_r"] * 0.7),
                diff=clamp("diff", max(s["diff"], 0.3 if fwd else 0.5)), final=1.04)


def note(c, t, m, s, hm, hs):
    """hm, hs: the Rally and stock runs on the two held-out rough lines."""
    st = tp.stock_tune(c)
    bits = []

    def pc(v):
        return int(round(v * 100))
    if t.get("ride", 0.0) > 0.004:
        bits.append(f"ride height +{int(round(t['ride'] * 1000))} mm")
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
    gains = []
    bt = (ratio(g(m, "r_bend", "turn"), g(s, "r_bend", "turn")) + ratio(g(m, "r_rbend", "turn"), g(s, "r_rbend", "turn"))) / 2 - 1
    ex = ratio(g(m, "r_exit", "dv") + 1.0, g(s, "r_exit", "dv") + 1.0) - 1
    bo0, bo1 = g(s, "rough", "bottom"), g(m, "rough", "bottom")
    if bo0 > 0.02 and bo1 < bo0 * 0.97:
        gains.append((1 - bo1 / bo0, f"hits its bump stops {int(round((1 - bo1 / bo0) * 100))}% less over rough gravel"))
    # steadiness over the bumps from all six lines (the four searched and the two held out), and only
    # claimed when clear, since the search lines flatter the setups picked on them
    kk = 1 - (4 * kicked(m) + 2 * kicked(hm, "hold")) / (4 * kicked(s) + 2 * kicked(hs, "hold"))
    if kk >= 0.08:
        gains.append((kk, f"gets thrown about {int(round(kk * 100))}% less over the bumps"))
    lose = []
    if bt <= -0.04:
        lose.append(f"it turns {int(round(-bt * 100))}% less in gravel bends")
    if bt >= 0.03:
        gains.append((bt, f"turns {int(round(bt * 100))}% further in gravel bends"))
    if ex >= 0.05:
        gains.append((ex, f"pulls {int(round(ex * 100))}% harder out of slow gravel bends"))
    gains.sort(key=lambda x: -x[0])
    if gains:
        what = ", ".join(x[1] for x in gains[:2])
    elif bits:
        what = "rides and grips on gravel much as stock does on this car, a touch better overall"
    else:
        what = "the stock setup already suits gravel best on this car, so Rally keeps it"
    if lose:
        what += ", though " + lose[0]
    effect = what[0].upper() + what[1:] + "."
    return ("On this car: " + ", ".join(bits) + ". " if bits else "") + effect, effect


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cars", default="")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    ap.add_argument("--work", default="/tmp/rally")
    ap.add_argument("--out", default=os.path.join(tp.ROOT, "data", "presets.json"))
    ap.add_argument("--dry", action="store_true", help="don't write --out, print the results")
    ap.add_argument("--renote", action="store_true", help="only rewrite the Rally notes in --out from --work's last run")
    args = ap.parse_args()
    os.makedirs(args.work, exist_ok=True)
    cars = {c["id"]: c for c in json.load(open(os.path.join(tp.ROOT, "data", "cars.json")))}
    if args.renote:
        run = json.load(open(os.path.join(args.work, "rally.json")))
        hold = json.load(open(os.path.join(args.work, "hold.json")))["hold"]
        out = json.load(open(args.out))
        for cid, (t, m, sc) in run["best"].items():
            nt, eff = note(cars[cid], t, m, run["stock"][cid], hold[f"{cid}|5"], hold[f"{cid}|0"])
            out[cid]["5"] = {"tune": t, "note": nt, "effect": eff}
        json.dump(out, open(args.out, "w"), indent=0, separators=(",", ":"))
        return
    ids = args.cars.split(",") if args.cars else sorted(cars)
    t0 = time.time()
    stock = tp.run_batch([{"key": cid, "car": cid, "tune": tp.stock_tune(cars[cid]), "scen": R} for cid in ids], args, "stock")
    # start from the softer, higher rally start or from stock, whichever scores better on that car
    # (and from the car's current Rally preset in --out, if it has one, so a rerun can refine it)
    cur = json.load(open(args.out)) if os.path.exists(args.out) else {}
    starts = {cid: [start(cars[cid]), start(cars[cid], True)] for cid in ids}
    for cid in ids:
        if "5" in cur.get(cid, {}):
            starts[cid].append(dict(cur[cid]["5"]["tune"]))
    res = tp.run_batch([{"key": f"{cid}|{n}", "car": cid, "tune": t, "scen": R} for cid in ids for n, t in enumerate(starts[cid])], args, "s0")
    best = {}
    for cid in ids:
        cands = [[starts[cid][n], res[f"{cid}|{n}"], score(res[f"{cid}|{n}"], stock[cid])] for n in range(len(starts[cid]))]
        best[cid] = max(cands, key=lambda b: b[2])
    ax = {cid: axes(cars[cid]) for cid in ids}
    step = 0
    while step < len(ax[ids[0]]):
        items, cand = [], {}
        for cid in ids:
            b = best[cid]
            seen = {json.dumps(b[0], sort_keys=True)}
            for n, t in enumerate(ax[cid][step](b[0])):
                sig = json.dumps(t, sort_keys=True)
                if sig in seen:
                    continue
                seen.add(sig)
                k = f"{cid}|{step}|{n}"
                cand[k] = (cid, t)
                items.append({"key": k, "car": cid, "tune": t, "scen": R})
        res = tp.run_batch(items, args, f"step{step}")
        for k, (cid, t) in cand.items():
            sc = score(res[k], stock[cid])
            if sc > best[cid][2] + 1e-4:
                best[cid] = [t, res[k], sc]
        print(f"step {step}: {len(items)} runs, {time.time() - t0:.0f} s", flush=True)
        step += 1
    # the two held-out lines, stock and Rally, to check the search didn't just fit its own four
    hold = tp.run_batch([{"key": f"{cid}|{n}", "car": cid, "tune": t, "scen": HOLD}
                         for cid in ids for n, t in ((0, tp.stock_tune(cars[cid])), (5, best[cid][0]))], args, "hold")
    better = sum(1 for cid in ids if kicked(hold[f"{cid}|5"], "hold") < kicked(hold[f"{cid}|0"], "hold"))
    print(f"held-out lines: Rally steadier than stock on {better} of {len(ids)} cars", flush=True)
    json.dump({"hold": hold}, open(os.path.join(args.work, "hold.json"), "w"))
    json.dump({"stock": stock, "best": {cid: best[cid] for cid in ids}}, open(os.path.join(args.work, "rally.json"), "w"))
    out = json.load(open(args.out))
    for cid in ids:
        t, m, sc = best[cid]
        nt, eff = note(cars[cid], t, m, stock[cid], hold[f"{cid}|5"], hold[f"{cid}|0"])
        if args.dry:
            print(cid, round(sc, 3), json.dumps(t), "|", nt)
            continue
        out.setdefault(cid, {})["5"] = {"tune": t, "note": nt, "effect": eff}
    if not args.dry:
        about = out.pop("_about")
        json.dump(dict({"_about": about}, **{k: out[k] for k in sorted(out)}), open(args.out, "w"), indent=0, separators=(",", ":"))
    print(f"done in {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
