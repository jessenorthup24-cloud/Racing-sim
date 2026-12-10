extends SceneTree
func _aabb(n: Node, xf: Transform3D, acc: Array) -> void:
	var t: Transform3D = xf * (n as Node3D).transform if n is Node3D else xf
	if n is MeshInstance3D:
		var a: AABB = t * n.get_aabb()
		acc[0] = a if acc[0] == null else acc[0].merge(a)
		acc[1] += 1
		acc[2] += (n as MeshInstance3D).mesh.get_surface_count()
	for c in n.get_children():
		_aabb(c, t, acc)
func _init() -> void:
	for dir in ["res://assets/props/kenney", "res://assets/props/nature"]:
		for f in DirAccess.get_files_at(dir):
			if not (f.ends_with(".glb") or f.ends_with(".fbx")):
				continue
			var s: PackedScene = load(dir + "/" + f)
			var n := s.instantiate()
			var acc := [null, 0, 0]
			_aabb(n, Transform3D.IDENTITY, acc)
			var a: AABB = acc[0]
			print(f, " size=", a.size.snapped(Vector3.ONE * 0.01), " pos=", a.position.snapped(Vector3.ONE * 0.01), " meshes=", acc[1], " surf=", acc[2])
	quit()
