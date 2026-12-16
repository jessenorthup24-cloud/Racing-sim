## Cuts props out of the low-poly asset pack blends into one GLB (build 145). Needs Blender's Python module (pip install bpy).
## python3 tools/blend_pick.py -- <pack dir with "Zone_ (N).blend"> assets/hub/hub_props.glb $(cat tools/hub_props.txt)
## spec zone:index[:name[:size]]: index is the mesh's place among the zone's meshes sorted by name, from 1; size the largest side in metres.
## Usage: pick.py -- SRC_DIR OUT spec... ; spec = zone:idx[:name[:size]] ; OUT .png renders a sheet, .glb exports
import bpy, sys, os, math, mathutils
a = sys.argv[sys.argv.index('--')+1:]
src, out, specs = a[0], a[1], a[2:]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
picked = []
cache = {}
for sp in specs:
    parts = sp.split(':'); z, idx = int(parts[0]), int(parts[1])
    name = parts[2] if len(parts) > 2 else f"z{z}_{idx}"
    size = float(parts[3]) if len(parts) > 3 else 0.0
    path = os.path.join(src, f"Zone_ ({z}).blend")
    if z not in cache:
        with bpy.data.libraries.load(path) as (df, dt):
            names = sorted(df.objects)
        cache[z] = names
    # object names sorted == the sheet's order only over meshes; load all names, then filter meshes after load
    with bpy.data.libraries.load(path) as (df, dt):
        dt.objects = list(cache[z])
    meshes = sorted([o for o in dt.objects if o and o.type == 'MESH'], key=lambda o: o.name)
    # drop the others we just loaded
    tgt = meshes[idx-1]
    for o in dt.objects:
        if o is not None and o is not tgt and o.users == 0:
            bpy.data.objects.remove(o)
    tgt = tgt.copy(); tgt.data = tgt.data.copy()
    sc.collection.objects.link(tgt)
    tgt.parent = None
    # bake transform, origin at bottom centre, optional size
    mw = tgt.matrix_world.copy()
    tgt.data.transform(mw); tgt.matrix_world = mathutils.Matrix()
    vs = [v.co for v in tgt.data.vertices]
    mn = mathutils.Vector([min(v[i] for v in vs) for i in range(3)]); mx = mathutils.Vector([max(v[i] for v in vs) for i in range(3)])
    c = (mn + mx) / 2
    tgt.data.transform(mathutils.Matrix.Translation((-c.x, -c.y, -mn.z)))
    dim = mx - mn
    if size > 0:
        s = size / max(dim)
        tgt.data.transform(mathutils.Matrix.Scale(s, 4)); dim *= s
    tgt.name = name; tgt.data.name = name
    picked.append((tgt, dim))
    print("PICK", name, "dims %.2f x %.2f x %.2f" % (dim.x, dim.y, dim.z))
for m in bpy.data.materials:
    if m.use_nodes:
        for l in m.node_tree.links:
            if l.to_socket.name == 'Base Color' and l.from_node.type == 'TEX_IMAGE': m.node_tree.nodes.active = l.from_node
if out.endswith('.glb'):
    base = {}
    for o, d in picked:
        for sl in o.material_slots:
            m = sl.material
            if m is None: continue
            key = 'T' if 'TRANSPARENT' in m.name else 'C'
            if key not in base:
                base[key] = m; m.name = 'hub_atlas' if key == 'C' else 'hub_glass'
            else:
                sl.material = base[key]
    for m in list(bpy.data.materials):
        if m.users == 0: bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0: bpy.data.images.remove(im)
    for im in bpy.data.images:
        if im.size[0] > 256: im.scale(256, 256)
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_apply=True, export_yup=True)
    sys.exit(0)
cols = 6
for k, (o, d) in enumerate(picked):
    s = 1.6 / max(d)
    o.scale = (s, s, s)
    o.location = ((k % cols) * 2.4, -(k // cols) * 4.4, 0)
    tc = bpy.data.curves.new('t', 'FONT'); tc.body = "%s %.2fm" % (o.name, max(d)); tc.size = 0.2
    to = bpy.data.objects.new('t', tc); sc.collection.objects.link(to)
    to.location = ((k % cols) * 2.4 - 1.0, -(k // cols) * 4.4 - 1.0, -0.05); to.rotation_euler = (math.radians(58), 0, 0)
sc.render.engine = 'BLENDER_WORKBENCH'
sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'TEXTURE'; sh.show_cavity = True
sc.view_settings.view_transform = 'Standard'
sc.world = bpy.data.worlds.new('w'); sc.world.color = (0.55, 0.58, 0.62); sh.background_type = 'WORLD'
rows = math.ceil(len(picked) / cols)
sc.render.resolution_x = 1600; sc.render.resolution_y = int(1600 * rows * 2.35 / (cols * 2.4)) + 60
cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'; cam.ortho_scale = cols * 2.4 * 1.02; cam.clip_end = 300
co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
an = math.radians(58); tgt = mathutils.Vector(((cols-1)*2.4/2, -(rows-1)*4.4/2, 0.6)); fwd = mathutils.Vector((0, math.sin(an), -math.cos(an)))
co.location = tgt - fwd * 40; co.rotation_euler = (an, 0, 0)
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
