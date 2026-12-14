extends SceneTree
## Bakes the rally stage's forest pieces (Quaternius Ultimate Nature Pack, CC0) into light meshes
## for the phone (Dec 14). Each piece becomes one surface with its material colours in the vertex
## colours, so a batch of them is one draw, standing on its own base at the origin, plus a
## simplified copy (_lo) for beyond a few dozen metres. The undergrowth pieces are small clumps of
## several plants and stones made into one mesh, so a patch of forest floor is one instance.
## Run once after changing the list: godot --headless --path . -s tools/bake_stage_props.gd

const SRC := "res://assets/props/nature/%s.fbx"
const OUT := "res://assets/props/stage/%s.res"

const TREES := ["PineTree_2", "PineTree_3", "PineTree_5", "BirchTree_5", "CommonTree_Dead_3", "WoodLog_Moss"]

## clumps: [piece, x, z, scale, yaw]
const CLUMPS := {
	"tuft": [["Grass", 0.0, 0.0, 1.0, 0.0], ["Grass", 0.35, 0.2, 0.8, 1.3], ["Grass_Short", -0.3, 0.25, 1.1, 2.2], ["Grass_Short", 0.1, -0.35, 1.0, 0.6]],
	"fern": [["Plant_4", 0.0, 0.0, 1.0, 0.0], ["Grass", 0.9, 0.5, 1.0, 1.0], ["Plant_1", -0.8, 0.6, 0.9, 2.4], ["Grass_Short", -0.5, -0.8, 1.2, 0.3]],
	"bush": [["Bush_1", 0.0, 0.0, 1.0, 0.0], ["BushBerries_2", 1.1, 0.4, 0.8, 2.0], ["Grass", -0.8, 0.5, 1.0, 0.7], ["Plant_1", 0.4, -0.9, 0.8, 1.6]],
	"rocks": [["Rock_Moss_6", 0.0, 0.0, 1.0, 0.0], ["Rock_Moss_4", 0.9, 0.3, 0.6, 1.1], ["Rock_Moss_7", -0.6, -0.5, 0.45, 2.6], ["Grass", 0.3, 0.7, 0.9, 0.4], ["Plant_1", -0.7, 0.6, 0.8, 1.9]],
	"stump": [["TreeStump_Moss", 0.0, 0.0, 1.0, 0.0], ["Grass_Short", 0.8, 0.3, 1.1, 0.9], ["Rock_Moss_7", -0.6, 0.5, 0.35, 1.4], ["Plant_1", 0.2, -0.8, 0.7, 2.8]],
}


func _find(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var m := _find(c)
		if m:
			return m
	return null


## The piece as triangles in metres, base centre at the origin: [verts, normals, colours].
func _piece(name: String) -> Array:
	var inst: Node = load(SRC % name).instantiate()
	var mi := _find(inst)
	var mesh: Mesh = mi.mesh
	var xf: Transform3D = mi.transform
	var aabb: AABB = xf * mesh.get_aabb()
	var base := Vector3(aabb.position.x + aabb.size.x * 0.5, aabb.position.y, aabb.position.z + aabb.size.z * 0.5)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s)
		var col := Color(0.5, 0.5, 0.5)
		if mat is BaseMaterial3D:
			col = (mat as BaseMaterial3D).albedo_color
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var nn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var idx = a[Mesh.ARRAY_INDEX]
		var order: PackedInt32Array = idx if idx else PackedInt32Array(range(v.size()))
		for k in order:
			vs.append(xf * v[k] - base)
			ns.append((xf.basis * nn[k]).normalized())
			cs.append(col)
	inst.free()
	return [vs, ns, cs]


func _save(name: String, vs: PackedVector3Array, ns: PackedVector3Array, cs: PackedColorArray) -> void:
	# weld identical corners so the simplifier can work, keeping the hard edges (normal and colour)
	var key := {}
	var uv := PackedVector3Array()
	var un := PackedVector3Array()
	var uc := PackedColorArray()
	var ix := PackedInt32Array()
	for k in vs.size():
		var kk := "%.4f,%.4f,%.4f|%.2f,%.2f,%.2f|%s" % [vs[k].x, vs[k].y, vs[k].z, ns[k].x, ns[k].y, ns[k].z, cs[k].to_html()]
		if not key.has(kk):
			key[kk] = uv.size()
			uv.append(vs[k])
			un.append(ns[k])
			uc.append(cs[k])
		ix.append(key[kk])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = uv
	arr[Mesh.ARRAY_NORMAL] = un
	arr[Mesh.ARRAY_COLOR] = uc
	arr[Mesh.ARRAY_INDEX] = ix
	var hi := ArrayMesh.new()
	hi.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	ResourceSaver.save(hi, OUT % name)
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
	im.generate_lods(25.0, 60.0, [])
	var lo_ix := ix
	if im.get_surface_lod_count(0) > 0:
		lo_ix = im.get_surface_lod_indices(0, im.get_surface_lod_count(0) - 1)
	var arr2 := arr.duplicate()
	arr2[Mesh.ARRAY_INDEX] = lo_ix
	var lo := ArrayMesh.new()
	lo.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
	ResourceSaver.save(lo, OUT % (name + "_lo"))
	print("%-18s %5d tris, lo %5d, height %.2f m" % [name, ix.size() / 3, lo_ix.size() / 3, hi.get_aabb().size.y])


func _init() -> void:
	for t in TREES:
		var p := _piece(t)
		_save(t, p[0], p[1], p[2])
	for c in CLUMPS:
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var cs := PackedColorArray()
		for e in CLUMPS[c]:
			var p := _piece(e[0])
			var xf := Transform3D(Basis(Vector3.UP, e[4]).scaled(Vector3.ONE * e[3]), Vector3(e[1], 0.0, e[2]))
			for k in p[0].size():
				vs.append(xf * p[0][k])
				ns.append((xf.basis * p[1][k]).normalized())
				cs.append(p[2][k])
		_save("clump_" + c, vs, ns, cs)
	quit()
