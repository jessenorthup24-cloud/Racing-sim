## Build 152: police cars for the Freeway Loop, cut from the Lowpoly Vehicle Mega Pack's "Emergency & Service.blend".
## Needs Blender's Python module (pip install bpy).
## python3 tools/police_export.py -- "<pack>/Emergency & Service.blend" assets/police/police_cars.glb data/police.json
## Writes one GLB with a root per car (P<nnn>: Body + Wheel_FL/FR/RL/RR, front to -Z, ground at y 0, centred),
## data/police.json (sizes, wheels, lightbar box, role) and data/lights/P<nnn>.bin (head and tail lamp
## triangles, in the format freeway_traffic.gd's _lamps_from_data reads).
import bpy, bmesh, sys, os, math, json, struct, mathutils

# id: role (patrol cars drive in traffic; interceptors join from Heat 2; pursuit from Heat 3)
PICKS = {
    "025": "patrol",       # black-and-white sedan
    "018": "patrol",       # classic black-and-white sedan
    "028": "patrol",       # interceptor SUV
    "019": "patrol",       # county sheriff sedan
    "033": "patrol",       # sheriff SUV
    "011": "patrol",       # sheriff pickup
    "024": "interceptor",  # black-and-white muscle sedan
    "022": "interceptor",  # dark muscle sedan
    "023": "interceptor",  # unmarked slicktop
    "029": "pursuit",      # pursuit special (Heat 3)
}

a = sys.argv[sys.argv.index('--') + 1:]
src, out_glb, out_json = a[0], a[1], a[2]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
want = ["Emergency_" + k for k in PICKS]
with bpy.data.libraries.load(src) as (df, dt):
    dt.objects = [n for n in df.objects if any(n == w or n.startswith(w + "_Wheel") for w in want)]
for o in dt.objects:
    sc.collection.objects.link(o)


def g(v):
    """Blender (x, y, z) to Godot/glTF (x, z, -y)."""
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


def tex_color(mat, uv):
    for n in mat.node_tree.nodes:
        if n.type == 'TEX_IMAGE' and n.image:
            im = n.image
            w, h = im.size
            if w == 0:
                continue
            if not hasattr(im, "_px"):
                pass
            px = TEX.setdefault(im.name, list(im.pixels))
            x = int((uv.x % 1.0) * (w - 1))
            y = int((uv.y % 1.0) * (h - 1))
            i = (y * w + x) * 4
            return px[i], px[i + 1], px[i + 2]
    return 1.0, 1.0, 1.0


TEX = {}
data = {}
os.makedirs(os.path.join(os.path.dirname(out_json), "lights"), exist_ok=True)
for k, role in PICKS.items():
    body = bpy.data.objects["Emergency_" + k]
    wheels = [o for o in bpy.data.objects if o.name.startswith(body.name + "_Wheel")]
    # front (+X in the pack) to Blender +Y, which is glTF -Z
    body.location = (0, 0, 0)
    body.rotation_euler = (0, 0, math.radians(90))
    bpy.context.view_layer.update()
    # bake the turn into the meshes: wheels become siblings with no rotation, so rotate_x spins them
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
    # centre it lengthwise and across on its own bounds
    mw = body.matrix_world
    pts = [mw @ v.co for v in body.data.vertices]
    mn = mathutils.Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = mathutils.Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    c = (mn + mx) * 0.5
    # the pack stands on its tyres at z 0: keep the height, centre along and across
    body.location = (-c.x, -c.y, 0.0)
    for w in wheels:
        w.location = w.location - mathutils.Vector((c.x, c.y, 0.0))
    bpy.context.view_layer.update()
    mw = body.matrix_world
    pts = [mw @ v.co for v in body.data.vertices]
    mn = mathutils.Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = mathutils.Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    root = bpy.data.objects.new("P" + k, None)
    sc.collection.objects.link(root)
    # the body keeps its transform under the root
    body.parent = root
    body.name = "P%s_Body" % k
    for w in wheels:
        w.parent = root
    wd = {}
    for w in wheels:
        wp = [w.matrix_world @ mathutils.Vector(cn) for cn in w.bound_box]
        hub = sum(wp, mathutils.Vector()) / 8.0
        r = (max(p.z for p in wp) - min(p.z for p in wp)) * 0.5
        key = "Wheel_" + ("F" if hub.y > 0 else "R") + ("L" if hub.x < 0 else "R")
        if key in wd:
            # a third axle (a long truck): keep the outermost
            if abs(hub.y) < abs(wd[key][2]):
                w.name = "P%s_%s_extra" % (k, key)
                continue
        w.name = "P%s_%s" % (k, key)
        hg = g(hub)
        wd[key] = hg + [round(r, 4)]
    # lamps and the lightbar from the lights material, by the colour under each face
    me = body.data
    li = [i for i, m in enumerate(me.materials) if m and "Lights" in m.name]
    uvl = me.uv_layers.active.data
    heads, tails, bar = [], [], []
    top = mx.z
    for pl in me.polygons:
        if pl.material_index not in li:
            continue
        uv = sum((uvl[i].uv for i in pl.loop_indices), mathutils.Vector((0, 0))) / len(pl.loop_indices)
        r_, g_, b_ = tex_color(me.materials[pl.material_index], uv)
        wv = [mw @ me.vertices[v].co for v in pl.vertices]
        cen = sum(wv, mathutils.Vector()) / len(wv)
        tris = [[wv[0], wv[i], wv[i + 1]] for i in range(1, len(wv) - 1)]
        if cen.z > top - 0.32 and abs(cen.y) < (mx.y - mn.y) * 0.38:
            bar.extend(wv)
            continue
        bright = max(r_, g_, b_)
        if cen.y > 0 and bright > 0.55 and min(r_, g_, b_) > 0.35:
            heads.extend(tris)
        elif cen.y < 0 and r_ > 0.4 and g_ < 0.3 and b_ < 0.3:
            tails.extend(tris)
    with open(os.path.join(os.path.dirname(out_json), "lights", "P%s.bin" % k), "wb") as f:
        for grp in (heads, tails, []):
            vs = [v for t in grp for v in t]
            f.write(struct.pack("<I", len(vs)))
            for v in vs:
                f.write(struct.pack("<3f", *g(v)))
    if bar:
        bmn = mathutils.Vector((min(p.x for p in bar), min(p.y for p in bar), min(p.z for p in bar)))
        bmx = mathutils.Vector((max(p.x for p in bar), max(p.y for p in bar), max(p.z for p in bar)))
    else:
        bmn = mathutils.Vector((-0.6, -0.15, top - 0.12))
        bmx = mathutils.Vector((0.6, 0.15, top))
    bc = (bmn + bmx) * 0.5
    data["P" + k] = {
        "role": role,
        "length": round(mx.y - mn.y, 3), "width": round(mx.x - mn.x, 3), "height": round(mx.z, 3),
        "wheels": wd,
        # lightbar: centre (Godot) and size (x across, y up, z along)
        "bar": g(bc) + [round(bmx.x - bmn.x, 3), round(bmx.z - bmn.z, 3), round(bmx.y - bmn.y, 3)],
        "lamps": [len(heads), len(tails)],
    }
    print("POLICE", k, role, data["P" + k]["length"], data["P" + k]["width"], data["P" + k]["height"], "bar", data["P" + k]["bar"], "wheels", sorted(wd), "lamps", len(heads), len(tails))

# drop the extra wheels and anything not under a root
for o in list(bpy.data.objects):
    if o.name.endswith("_extra"):
        bpy.data.objects.remove(o)
bpy.ops.object.select_all(action='DESELECT')
for o in sc.objects:
    o.select_set(True)
os.makedirs(os.path.dirname(out_glb), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=out_glb, export_format='GLB', use_selection=True, export_yup=True,
                          export_image_format='AUTO', export_apply=False)
json.dump(data, open(out_json, "w"), indent=1)
print("WROTE", out_glb, os.path.getsize(out_glb))
