extends SceneTree
## Track audit: builds every layout and dumps all scenery triangles plus the road samples to
## /tmp/audit/<id>.bin, for tools/audit_tracks.py to check nothing stands on the drivable road.
## Run: godot --headless --path . -s tools/audit_tracks.gd   (TRACKS=riviera,marina to limit)

const Builder = preload("res://scripts/track_builder.gd")
const TrackData = preload("res://scripts/track_data.gd")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/audit")
	var ids: Array = []
	var env := OS.get_environment("TRACKS")
	if env != "":
		ids = env.split(",")
	else:
		for f in DirAccess.get_files_at("res://data/tracks"):
			if f.ends_with(".json"):
				ids.append(f.get_basename())
	for id in ids:
		_dump(id)
	quit()


func _label(b, mat: Material, mesh: Mesh, node: Node) -> String:
	if mat:
		for k in b.mats:
			if b.mats[k] == mat:
				return "mat:" + k
	if node.name == "Ground":
		return "ground"
	if mesh and mesh == b.box_mesh():
		return "box"
	if mesh and mesh.resource_name != "":
		return "mesh:" + mesh.resource_name
	return node.get_class()


func _dump(id: String) -> void:
	var t = TrackData.load_track(id)
	var b = Builder.new()
	b.keep_groups = true
	root.add_child(b)
	b.build(t, 2, OS.get_environment("AUDIT_TIME"))
	var tris := PackedFloat32Array()
	var labels: Array = []
	var lab_idx := PackedInt32Array()
	for c in b.get_children():
		if c is MeshInstance3D:
			var mesh: Mesh = c.mesh
			for s in mesh.get_surface_count():
				var mat: Material = c.material_override if c.material_override else mesh.surface_get_material(s)
				var lab := _label(b, mat, mesh, c) + "#" + str(c.get_index())
				_add(tris, lab_idx, labels, lab, mesh, s, c.transform)
	# instanced scenery (the headless renderer keeps no multimesh transforms, so use the builder's lists)
	for key in b.kept_groups:
		var g: Dictionary = b.kept_groups[key]
		var mesh: Mesh = g.mesh
		var lab: String = key.split("|")[0]
		for s in mesh.get_surface_count():
			for k in g.xf.size():
				_add(tris, lab_idx, labels, lab + "@" + str(g.xf[k].origin.snapped(Vector3.ONE)), mesh, s, g.xf[k])
	var f := FileAccess.open("/tmp/audit/%s.bin" % id, FileAccess.WRITE)
	f.store_32(t.n)
	for i in t.n:
		for v in [t.pts[i].x, t.pts[i].y, t.pts[i].z, t.right[i].x, t.right[i].y, t.right[i].z, t.half[i], t.wall_l[i], t.wall_r[i]]:
			f.store_float(v)
	f.store_32(lab_idx.size())
	f.store_buffer(tris.to_byte_array())
	f.store_buffer(lab_idx.to_byte_array())
	f.close()
	var lf := FileAccess.open("/tmp/audit/%s.labels" % id, FileAccess.WRITE)
	lf.store_string("\n".join(labels))
	lf.close()
	print(id, ": ", lab_idx.size(), " triangles, ", t.n, " samples, tunnels ", t.tunnels)
	b.free()


func _add(tris: PackedFloat32Array, lab_idx: PackedInt32Array, labels: Array, lab: String, mesh: Mesh, s: int, xf: Transform3D) -> void:
	var arr := mesh.surface_get_arrays(s)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ix = arr[Mesh.ARRAY_INDEX]
	var li := labels.size()
	labels.append(lab)
	var cnt: int = ix.size() if ix else v.size()
	for q in range(0, cnt - 2, 3):
		for j in 3:
			var p: Vector3 = xf * v[ix[q + j] if ix else q + j]
			tris.append(p.x)
			tris.append(p.y)
			tris.append(p.z)
		lab_idx.append(li)
