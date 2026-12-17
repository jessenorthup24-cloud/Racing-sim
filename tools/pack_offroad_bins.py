"""Packs data/offroad/*.bin for shipping (build 160): heights rounded to 1/128 m (4 mm, exact in
float32, so the low bits are zero and compress) and every bin deflated (zlib). offroad_park.gd
reads them with decompress_dynamic(-1, COMPRESSION_DEFLATE). map.json "packed": 1 marks it done.
Run by gen_offroad.py at the end; safe to run again (does nothing once packed)."""
import json, os, sys, zlib
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
D = os.path.join(ROOT, "data/offroad")


def main() -> None:
    mp = os.path.join(D, "map.json")
    meta = json.load(open(mp))
    if meta.get("packed"):
        print("already packed")
        return
    before = after = 0
    for f in sorted(os.listdir(D)):
        if not f.endswith(".bin"):
            continue
        p = os.path.join(D, f)
        raw = open(p, "rb").read()
        if f == "height.bin":
            h = np.frombuffer(raw, dtype="<f4").astype(np.float64)
            raw = (np.round(h * 128.0) / 128.0).astype("<f4").tobytes()
        c = zlib.compress(raw, 9)
        open(p, "wb").write(c)
        before += len(raw)
        after += len(c)
        print("%-10s %9d -> %9d" % (f, len(raw), len(c)))
    meta["packed"] = 1
    json.dump(meta, open(mp, "w"), separators=(",", ":"))
    print("bins %.2f MB -> %.2f MB" % (before / 1e6, after / 1e6))


if __name__ == "__main__":
    main()
