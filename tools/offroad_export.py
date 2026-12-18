## Build 159: off-road crawlers cut from Jesse's "Trucks & Buses.blend" (Lowpoly vehicle pack).
## Needs Blender's Python module (pip install bpy; the file is Blender 5.3, bpy 5.3.1 reads it).
## python3 tools/offroad_export.py -- "<pack>/Trucks  Buses.blend" assets/cars/offroad tools/offroad_meta.json
## One .gltf + .bin per truck (Body + Wheel_FL/FR/RL/RR, plus Wheel_ML/MR on six-wheelers), front to -Z,
## ground at y 0, centred along and across, textures in offroad/tex. Crawler kit: the tyres are scaled
## up about their hubs and pushed out a little, and the body lifted to clear them.
import bpy, sys, os, math, json, mathutils

# pack id: (car id, tyre scale, extra lift m, track widen m)
PICKS = {
    "022": ("Off_Bastion", 1.18, 0.10, 0.06),   # armoured 4x4 on big tyres
    "031": ("Off_Trailhound", 1.32, 0.12, 0.10),  # roof-rack SUV
    "026": ("Off_Hauler", 1.12, 0.10, 0.05),   # big-tyre flatbed, dual rears
    "021": ("Off_Ranchhand", 1.28, 0.12, 0.08), # cab-over flatbed
    "028": ("Off_Timberline", 1.36, 0.12, 0.10), # 6x6 log hauler
    "029": ("Off_Sixer", 1.36, 0.12, 0.10),    # 6x6 flatbed
}

# Build 161: Jesse's Cars.blend (same pack) has real lifted 4x4s on big tyres. They need no crawler
# kit, only the same turn and naming: run with a 4th argument "cars" for these picks.
CAR_PICKS = {
    "001": ("Off_Warden", 1.0, 0.0, 0.0),     # white expedition rig, roof lights
    "002": ("Off_Bullhorn", 1.0, 0.0, 0.0),   # black lifted pickup, horns on the roof
    "004": ("Off_Bruiser", 1.0, 0.0, 0.0),      # blue lifted pickup
    "005": ("Off_Prospector", 1.0, 0.0, 0.0),   # yellow lifted wagon, red stripe
    "006": ("Off_Yellowjacket", 1.0, 0.0, 0.0),     # yellow and black rally-raid 4x4
    "008": ("Off_Sunburst", 1.0, 0.0, 0.0),   # yellow lifted pickup, light bar
    "014": ("Off_Outrider", 1.0, 0.0, 0.0),     # white 4x4, red stripe, bull bar
}

a = sys.argv[sys.argv.index('--') + 1:]
src, out_dir, out_json = a[0], a[1], a[2]
PREFIX = "Truck_"
if len(a) > 3 and a[3] == "cars":
    PICKS, PREFIX = CAR_PICKS, "Car_"
os.makedirs(out_dir, exist_ok=True)
meta = json.load(open(out_json)) if os.path.exists(out_json) else {}


def g(v):
    """Blender (x, y, z) to Godot/glTF (x, z, -y)."""
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


def bounds(objs):
    pts = []
    for o in objs:
        mw = o.matrix_world
        pts += [mw @ v.co for v in o.data.vertices]
    mn = mathutils.Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = mathutils.Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


for k, (cid, S, lift, widen) in PICKS.items():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    name = PREFIX + k
    with bpy.data.libraries.load(src) as (df, dt):
        dt.objects = [n for n in df.objects if n == name or n.startswith(name + "_Wheel")]
    for o in dt.objects:
        sc.collection.objects.link(o)
    body = bpy.data.objects[name]
    wheels = [o for o in bpy.data.objects if o.name.startswith(name + "_Wheel")]
    body.location = (0, 0, 0)
    # front (+X in the pack) to Blender +Y, which is glTF -Z
    body.rotation_euler = (0, 0, math.radians(90))
    bpy.context.view_layer.update()
    for w in wheels:
        m = w.matrix_world.copy()
        w.parent = None
        w.matrix_world = m
    for o in [body] + wheels:
        o.data = o.data.copy()
        bpy.ops.object.select_all(action='DESELECT')
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.context.view_layer.update()
    # each wheel's origin at its own hub (the bounds centre), so it spins about it
    hubs = {}
    for w in wheels:
        mn, mx = bounds([w])
        c = (mn + mx) * 0.5
        r = (mx.z - mn.z) * 0.5
        # move mesh so the origin is the hub
        mw = w.matrix_world.copy()
        off = mw.inverted() @ c
        for v in w.data.vertices:
            v.co = (v.co - off) * S
        w.location = c
        bpy.context.view_layer.update()
        hubs[w.name] = (c, r)
    # lift: tyres grow about their hubs; put every tyre back on the ground, the body rises with them
    rmax = max(r for c, r in hubs.values())
    rise = rmax * (S - 1.0) + lift
    body.location.z += rise
    for w in wheels:
        c, r = hubs[w.name]
        side = 1.0 if c.x > 0 else -1.0
        w.location = mathutils.Vector((c.x + side * widen, c.y, r * S))
    bpy.context.view_layer.update()
    # centre along and across on the body's bounds
    mn, mx = bounds([body])
    cx, cy = (mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5
    for o in [body] + wheels:
        o.location.x -= cx
        o.location.y -= cy
    bpy.context.view_layer.update()
    mn, mx = bounds([body] + wheels)
    bmn, bmx = bounds([body])
    # name the wheels: axle 1 front; the rearmost axle is the rear pair, any axle between is the middle
    axles = sorted({w.name.split("_Wheel_")[1][:-1] for w in wheels})
    rear_ax = axles[-1]
    wd = {}
    for w in wheels:
        tag = w.name.split("_Wheel_")[1]
        ax, side = tag[:-1], tag[-1]
        pos = "F" if ax == "1" else ("R" if ax == rear_ax else "M")
        # the pack's left is +Y before the turn, which is -X after it
        key = "Wheel_" + pos + ("L" if w.location.x < 0 else "R")
        wmn, wmx = bounds([w])
        hub = w.location.copy()
        r = (wmx.z - wmn.z) * 0.5
        width = wmx.x - wmn.x
        wd[key] = g(hub) + [round(r, 4), round(width, 4)]
        w.name = key
        w.data.name = key
    body.name = "Body"
    body.data.name = "Body"
    # (build 162) the solid axles: the body's triangles low between each pair of wheels (axle tube,
    # diff, the lower ends of the links) become their own Axle_F / Axle_R object with its origin at
    # the axle's middle, so the game can move and twist them with the wheels as the axles articulate
    # only the two trucks whose axle tubes hang in the open; the others hide theirs behind panels
    AXLE_UP = {"Off_Sunburst": 0.62, "Off_Yellowjacket": 0.45}
    if PREFIX == "Car_" and cid in AXLE_UP:
        for pos in ("F", "R"):
            wl, wr = bpy.data.objects["Wheel_" + pos + "L"], bpy.data.objects["Wheel_" + pos + "R"]
            hy = (wl.location.y + wr.location.y) * 0.5
            hz = (wl.location.z + wr.location.z) * 0.5
            r = wd["Wheel_" + pos + "L"][3]
            inner = min(abs(wl.location.x), abs(wr.location.x)) + 0.05
            mw = body.matrix_world
            bpy.ops.object.select_all(action='DESELECT')
            bpy.context.view_layer.objects.active = body
            body.select_set(True)
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.select_all(action='DESELECT')
            bpy.ops.object.mode_set(mode='OBJECT')
            n = 0
            for poly in body.data.polygons:
                ps = [mw @ body.data.vertices[i].co for i in poly.vertices]
                if all(abs(q.y - hy) < r * 0.75 and q.z < hz + r * AXLE_UP[cid] and abs(q.x) < inner for q in ps):
                    poly.select = True
                    n += 1
            if n == 0:
                continue
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.separate(type='SELECTED')
            bpy.ops.object.mode_set(mode='OBJECT')
            ax = [o for o in bpy.context.selected_objects if o != body][0]
            ax.name = ax.data.name = "Axle_" + pos
            c = mathutils.Vector((0.0, hy, hz))
            off = ax.matrix_world.inverted() @ c
            for v in ax.data.vertices:
                v.co -= off
            ax.location = c
            bpy.context.view_layer.update()
            print("AXLE", cid, pos, n, "tris")
    meta[cid] = {
        "src": name, "tyre_scale": S, "lift": round(rise, 3),
        "dims": {"front": round(bmx.y, 3), "rear": round(bmn.y, 3), "length": round(bmx.y - bmn.y, 3),
                 "width": round(bmx.x - bmn.x, 3), "height": round(bmx.z, 3)},
        "wheels": wd, "tris": sum(len(p.vertices) - 2 for o in [body] + wheels for p in o.data.polygons),
    }
    # (build 162) the Cars.blend paints are set fully metallic, which on the phone reads as black
    # wherever no sky reflects (the underside, the tyres): export them as plain painted surfaces
    for mat in bpy.data.materials:
        if mat.use_nodes:
            for nd in mat.node_tree.nodes:
                if nd.type == 'BSDF_PRINCIPLED' and not nd.inputs['Metallic'].is_linked and nd.inputs['Metallic'].default_value > 0.5:
                    nd.inputs['Metallic'].default_value = 0.0
                    if not nd.inputs['Roughness'].is_linked:
                        nd.inputs['Roughness'].default_value = min(nd.inputs['Roughness'].default_value, 0.75)
    bpy.ops.object.select_all(action='SELECT')
    out = os.path.join(out_dir, cid + ".gltf")
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLTF_SEPARATE', use_selection=True, export_yup=True,
                              export_texture_dir="tex_" + cid, export_image_format='AUTO', export_apply=False,
                              export_animations=False, export_cameras=False, export_lights=False)
    print("CAR", cid, meta[cid]["dims"], sorted(wd), "tris", meta[cid]["tris"])
# one texture folder for all of them, each file named by its content so trucks share what is the same
import hashlib, shutil
os.makedirs(os.path.join(out_dir, "tex"), exist_ok=True)
for cid in [v[0] for v in PICKS.values()]:
    p = os.path.join(out_dir, cid + ".gltf")
    gl = json.load(open(p))
    # (build 162) a paint whose metal and roughness come from a texture exports as fully metallic
    # (no factor means 1): keep it a plain painted surface, as the build 162 game files have it
    for mt in gl.get("materials", []):
        pbr = mt.setdefault("pbrMetallicRoughness", {})
        if "metallicRoughnessTexture" in pbr:
            pbr["metallicFactor"] = 0.0
            pbr["roughnessFactor"] = 0.75
    for im in gl.get("images", []):
        f = os.path.join(out_dir, im["uri"])
        h = hashlib.sha1(open(f, "rb").read()).hexdigest()[:12] + ".png"
        shutil.copyfile(f, os.path.join(out_dir, "tex", h))
        im["uri"] = "tex/" + h
    json.dump(gl, open(p, "w"), indent=1)
    shutil.rmtree(os.path.join(out_dir, "tex_" + cid))
json.dump(meta, open(out_json, "w"), indent=1)
