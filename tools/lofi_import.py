#!/usr/bin/env python3
"""Build 167: Jesse's own Lo-Fi Crawler (his upload Lo-Fi_Crawler.glb, a procedural model made for
the game) brought into the off-road trucks' layout:
  - flat nodes like tools/offroad_export.py writes: Body, Wheel_FL/FR/RL/RR at the wheel centres,
    Axle_F/Axle_R (car.gd moves them with the wheels), Spring_XX (car.gd stretches them), ground y 0
  - its flat colours become texels of a small atlas (assets/cars/offroad/tex/lofi_atlas.png), so
    the trucks' shading works on it unchanged: the dark tyres, steel and chassis get the build 166
    underside light (car_paint.gd lifts textured near-black parts only), and the three sage body
    shades become one paint material the respray can recolour
  - the demo animation is dropped
Writes assets/cars/offroad/Off_LoFi.gltf/.bin and its entry in tools/offroad_meta.json.
  python3 tools/lofi_import.py <Lo-Fi_Crawler.glb>"""
import json, os, struct, sys
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets/cars/offroad")
CID = "Off_LoFi"
src = open(sys.argv[1], "rb").read()
jl = struct.unpack("<I", src[12:16])[0]
J = json.loads(src[20:20 + jl])
o = 20 + jl
bl = struct.unpack("<I", src[o:o + 4])[0]
BIN = bytearray(src[o + 8:o + 8 + bl])
nodes = J["nodes"]
byname = {n.get("name"): n for n in nodes}

# ---- materials: one paint for the sage shades, light names the game knows, every colour a texel
RENAME = {"Amber": "Amber light", "Red lens": "Tail light"}
PAINT = {"Sage body", "Sage highlight", "Sage shade"}
old = J["materials"]
mats = [{"name": "LoFi_Paint", "doubleSided": True,
         "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0.15, "roughnessFactor": 0.42}}]
new_of = {}
for i, m in enumerate(old):
    nm = m["name"]
    if nm in PAINT:
        new_of[i] = 0
        continue
    pbr = dict(m.get("pbrMetallicRoughness", {}))
    nmat = {"name": RENAME.get(nm, nm), "doubleSided": True}
    if m.get("alphaMode") == "BLEND":
        nmat["alphaMode"] = "BLEND"   # the glass keeps its own colour and see-through
    else:
        a = pbr.get("baseColorFactor", [1, 1, 1, 1])[3]
        pbr["baseColorTexture"] = {"index": 0}
        pbr["baseColorFactor"] = [1, 1, 1, a]
    nmat["pbrMetallicRoughness"] = pbr
    new_of[i] = len(mats)
    mats.append(nmat)

# atlas: 8 x 8 blocks of 8 px, one per old material (linear factors to sRGB texels)
def srgb(c):
    c = max(0.0, min(1.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055
atlas = np.zeros((64, 64, 3), dtype=np.uint8)
uv_of = {}
for i, m in enumerate(old):
    bx, by = i % 8, i // 8
    col = m.get("pbrMetallicRoughness", {}).get("baseColorFactor", [1, 1, 1, 1])
    atlas[by * 8:by * 8 + 8, bx * 8:bx * 8 + 8] = [round(srgb(c) * 255) for c in col[:3]]
    uv_of[i] = ((bx * 8 + 4) / 64.0, (by * 8 + 4) / 64.0)
os.makedirs(os.path.join(OUT, "tex"), exist_ok=True)
Image.fromarray(atlas, "RGB").save(os.path.join(OUT, "tex/lofi_atlas.png"))

# ---- a UV per primitive vertex, pointing at its old material's texel
views = J["bufferViews"]
accs = J["accessors"]
for mesh in J["meshes"]:
    for p in mesh["primitives"]:
        om = p.get("material", 0)
        n = accs[p["attributes"]["POSITION"]]["count"]
        u, v = uv_of[om]
        data = np.tile(np.array([u, v], dtype="<f4"), n).tobytes()
        while len(BIN) % 4:
            BIN.append(0)
        views.append({"buffer": 0, "byteOffset": len(BIN), "byteLength": len(data)})
        BIN += data
        accs.append({"bufferView": len(views) - 1, "componentType": 5126, "count": n, "type": "VEC2"})
        p["attributes"]["TEXCOORD_0"] = len(accs) - 1
        p["material"] = new_of[om]

# ---- nodes: flat, named as the trucks', the whole truck raised so the tyres stand on y 0
spin = J["meshes"][byname["Spin_FL"]["mesh"]]
pa = accs[spin["primitives"][0]["attributes"]["POSITION"]]
mins = [min(accs[p["attributes"]["POSITION"]]["min"][k] for p in spin["primitives"]) for k in range(3)]
maxs = [max(accs[p["attributes"]["POSITION"]]["max"][k] for p in spin["primitives"]) for k in range(3)]
R = round(max(maxs[1], maxs[2]), 4)
WIDTH = round(maxs[0] - mins[0], 4)
LIFT = R - byname["Travel_FL"]["translation"][1]


def up(t):
    t = list(t or [0, 0, 0])
    return [round(t[0], 4), round(t[1] + LIFT, 4), round(t[2], 4)]


out_nodes = [{"name": "Body", "mesh": byname["Body"]["mesh"], "translation": up(None)},
             {"name": "Axle_F", "mesh": byname["Axle_Front"]["mesh"], "translation": up(byname["Axle_Front"]["translation"])},
             {"name": "Axle_R", "mesh": byname["Axle_Rear"]["mesh"], "translation": up(byname["Axle_Rear"]["translation"])}]
wheels = {}
for k in ("FL", "FR", "RL", "RR"):
    t = up(byname["Travel_" + k]["translation"])
    out_nodes.append({"name": "Wheel_" + k, "mesh": byname["Spin_" + k]["mesh"], "translation": t})
    out_nodes.append({"name": "Spring_" + k, "mesh": byname["Spring_" + k]["mesh"], "translation": up(byname["Spring_" + k]["translation"])})
    wheels["Wheel_" + k] = [t[0], t[1], t[2], R, WIDTH]

G = {"asset": {"generator": "Lo-Fi procedural crawler (Jesse), laid out by tools/lofi_import.py", "version": "2.0"},
     "scene": 0, "scenes": [{"name": "Scene", "nodes": list(range(len(out_nodes)))}], "nodes": out_nodes,
     "meshes": J["meshes"], "materials": mats, "accessors": accs, "bufferViews": views,
     "buffers": [{"uri": CID + ".bin", "byteLength": len(BIN)}],
     "images": [{"uri": "tex/lofi_atlas.png"}], "samplers": [{"magFilter": 9729, "minFilter": 9987}],
     "textures": [{"source": 0, "sampler": 0}]}
for v in G["bufferViews"]:
    v["buffer"] = 0
open(os.path.join(OUT, CID + ".bin"), "wb").write(bytes(BIN))
json.dump(G, open(os.path.join(OUT, CID + ".gltf"), "w"), indent=1)

# ---- dims and wheels for tools/offroad_cars.py
bm = J["meshes"][byname["Body"]["mesh"]]
bmin = [min(accs[p["attributes"]["POSITION"]]["min"][k] for p in bm["primitives"]) for k in range(3)]
bmax = [max(accs[p["attributes"]["POSITION"]]["max"][k] for p in bm["primitives"]) for k in range(3)]
zmin = min(bmin[2], -2.6)
tris = 0
for mesh in J["meshes"]:
    for p in mesh["primitives"]:
        tris += (accs[p["indices"]]["count"] if "indices" in p else accs[p["attributes"]["POSITION"]]["count"]) // 3
mj = os.path.join(ROOT, "tools/offroad_meta.json")
meta = json.load(open(mj))
meta[CID] = {"src": "Lo-Fi_Crawler.glb (Jesse)", "tyre_scale": 1.0, "lift": round(LIFT, 4),
             "dims": {"front": round(-bmin[2], 3), "rear": round(-bmax[2], 3), "length": round(bmax[2] - bmin[2], 3),
                      "width": round(bmax[0] - bmin[0], 3), "height": round(bmax[1] + LIFT, 3)},
             "wheels": wheels, "tris": tris}
json.dump(meta, open(mj, "w"), indent=1)
print(CID, meta[CID])
