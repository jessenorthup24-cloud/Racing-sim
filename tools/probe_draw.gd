extends RefCounted
## What a race draws, by group: for each mesh or multimesh, triangles x instances, whether it casts
## a shadow and how far away it stops drawing. race.gd calls it two seconds into a race when
## APEX_DRAWPROBE is set, prints the list and quits:
## APEX_DRAWPROBE=1 APEX_SCENE=res://scenes/race.tscn APEX_TEST=1 APEX_TRACK=marina godot --headless --path .
## APEX_DRAWPROBE=2 also lists every plain mesh with no draw distance, 3 every prop group,
## 4 every part of the player's car.
var race: Node
var rows := {}

func _tris(m: Mesh) -> int:
	if m == null:
		return 0
	var n := 0
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		n += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return n

func _key(n: Node) -> String:
	var p := n.get_parent()
	var path := []
	while p and p != race:
		path.push_front(p.name)
		p = p.get_parent()
	var nm := str(n.name)
	var re := RegEx.create_from_string("[0-9@]+")
	nm = re.sub(nm, "", true)
	var top := "/".join(path.slice(0, 2))
	top = re.sub(top, "", true)
	var mp := ""
	if n is MeshInstance3D and n.mesh:
		mp = n.mesh.resource_path.get_file()
	elif n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
		mp = n.multimesh.mesh.resource_path.get_file()
	var up := n.get_parent()
	while up and up != race:
		if up is RigidBody3D:
			top = "CAR " + str(up.name)
			break
		up = up.get_parent()
	if n is MeshInstance3D and (n as GeometryInstance3D).visibility_range_end == 0.0:
		var pp := n.get_parent()
		top += " <" + re.sub(str(pp.name), "", true) + "<" + (re.sub(str(pp.get_parent().name), "", true) if pp.get_parent() else "") + " " + str(n.mesh.get_class()) + " " + str(n.mesh.resource_name)
	return top + " :" + nm.left(24) + " " + mp

func _walk(n: Node) -> void:
	if n is VisualInstance3D and not (n as Node3D).is_visible_in_tree():
		return
	var tris := 0
	var inst := 1
	var surf := 0
	if n is MeshInstance3D and n.mesh:
		tris = _tris(n.mesh); surf = n.mesh.get_surface_count()
	elif n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
		inst = n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count
		tris = _tris(n.multimesh.mesh); surf = n.multimesh.mesh.get_surface_count()
	if tris > 0 and n is MeshInstance3D and (n as GeometryInstance3D).visibility_range_end == 0.0 and n.mesh is ArrayMesh and OS.get_environment("APEX_DRAWPROBE") == "2":
		var mat = n.material_override if n.material_override else n.mesh.surface_get_material(0)
		print("ARR ", n.get_path(), " tris ", tris, " size ", n.get_aabb().size.snapped(Vector3.ONE * 0.1), " mat ", mat.get_class() if mat else "-", " ", (mat.resource_name if mat else ""))
	if tris > 0 and n is MultiMeshInstance3D and OS.get_environment("APEX_DRAWPROBE") == "3":
		print("MM %7d tris  %5d inst  %6d each  aabb %s  %s" % [tris * inst, inst, tris, str(n.get_aabb().size.snapped(Vector3.ONE)), n.get_meta("key", "")])
	if tris > 0:
		var k := _key(n)
		var gi := n as GeometryInstance3D
		if not rows.has(k):
			rows[k] = [0, 0, 0, gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, gi.visibility_range_end]
		rows[k][0] += tris * inst
		rows[k][1] += surf
		rows[k][2] += 1
	for c in n.get_children():
		_walk(c)

func dump(target: Node) -> void:
	race = target
	var pl: Node = race.get("player")
	if pl:
		var ms := pl.find_children("*", "GeometryInstance3D", true, false)
		var tot := 0
		for m in ms:
			var t := 0
			if m is MeshInstance3D and m.mesh:
				t = _tris(m.mesh)
			tot += t
			if OS.get_environment("APEX_DRAWPROBE") == "4":
				print("PCAR ", m.get_class(), " ", m.name, " vis ", m.is_visible_in_tree(), " tris ", t, " shadow ", m.cast_shadow)
		print("PLAYER CAR %d geometry nodes, %d tris" % [ms.size(), tot])
	_walk(race)
	var ks := rows.keys()
	ks.sort_custom(func(a, b): return rows[a][0] > rows[b][0])
	var tot := 0
	for k in ks:
		tot += rows[k][0]
	print("TOTAL tris %d in %d groups" % [tot, ks.size()])
	for k in ks.slice(0, 40):
		var r: Array = rows[k]
		print("%9d tris  %4d surf  %4d nodes  shadow %s  range %.0f   %s" % [r[0], r[1], r[2], r[3], r[4], k])
