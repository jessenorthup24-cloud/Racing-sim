#!/usr/bin/env python3
"""Before and after table for the per-car presets (tools/tune_presets.py work dir).
  python3 tools/preset_report.py WORK_DIR [--csv out.csv] [--cars id,id]
For each car and preset: how far it turns (rotation, % of stock), how much it slides where it
shouldn't (% of stock), traction out of a slow bend (% of stock), how long it holds a drift
(% of the time in 15-50 degrees), top speed and any spin, for the old presets and the new."""
import csv
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tune_presets as tp  # noqa: E402


def row(m, s):
    r = tp.rot(m) / tp.rot(s)
    calm = sum(a / b for a, b in zip(tp.unruly(m), tp.unruly(s))) / 5.0
    tr = tp.g(m, "exit", "dv") / max(0.5, tp.g(s, "exit", "dv"))
    band = tp.drift_pts(m) / max(50.0, tp.drift_pts(s))
    return {"turn": r, "slide": calm, "trac": tr, "drift": band, "vmax": m.get("straight", {}).get("vmax", 0.0),
            "d1500": m.get("straight", {}).get("d1500", 0.0), "spin": tp.spun(m, tp.H + tp.DHOLD)}


def main():
    work = sys.argv[1]
    a = sys.argv[2:]
    csvp = a[a.index("--csv") + 1] if "--csv" in a else None
    before = json.load(open(os.path.join(work, "before.json")))
    after = json.load(open(os.path.join(work, "after.json")))
    cars = {c["id"]: c for c in json.load(open(os.path.join(tp.ROOT, "data", "cars.json")))}
    ids = sorted({k.split("|")[0] for k in after})
    if "--cars" in a:
        ids = a[a.index("--cars") + 1].split(",")
    rows = []
    for cid in ids:
        s = before[f"{cid}|0"]
        for i in range(1, 5):
            o, n = row(before[f"{cid}|{i}"], s), row(after[f"{cid}|{i}"], s)
            rows.append([cid, cars[cid]["name"], cars[cid]["drive"], cars[cid]["cls"], tp.NAMES[i],
                         round(o["turn"] * 100), round(n["turn"] * 100), round(o["slide"] * 100), round(n["slide"] * 100),
                         round(o["trac"] * 100), round(n["trac"] * 100), round(o["drift"] * 100), round(n["drift"] * 100),
                         round(row(s, s)["vmax"]), round(o["vmax"]), round(n["vmax"]),
                         round(o["d1500"] - row(s, s)["d1500"], 2), round(n["d1500"] - row(s, s)["d1500"], 2), o["spin"], n["spin"]])
    head = ["car", "name", "drive", "class", "preset", "turn% old", "turn% new", "slide% old", "slide% new",
            "traction% old", "traction% new", "drift pts% old", "drift pts% new", "top stock", "top old", "top new",
            "1500m vs stock old (s)", "1500m vs stock new (s)", "spin old", "spin new"]
    if csvp:
        with open(csvp, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(head)
            w.writerows(rows)
    for r in rows:
        print("%-12s %-22.22s %s %s %-9s turn %3d->%3d  slide %3d->%3d  trac %3d->%3d  drift %3d->%3d  top %3d: %3d->%3d  1500m %+.2f->%+.2f %s%s" % tuple(
            r[:5] + r[5:18] + [" SPIN-old" if r[18] else "", " SPIN-new" if r[19] else ""]))


if __name__ == "__main__":
    main()
