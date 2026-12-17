extends SceneTree
## Bakes the off-road playground's plants and rocks to vertex-coloured meshes (one surface each)
## with a simplified _lo copy. Quaternius (CC0) colours come from the materials; the Stylized
## pack's from its palette texture, sampled per triangle. Only the baked meshes leave this folder.

const VARIANTS := {
	"Rock_Desert_1": ["Rock_1", "desert"], "Rock_Desert_2": ["Rock_2", "desert"], "Rock_Desert_6": ["Rock_6", "desert"],
	"Rock_Desert_7": ["Rock_7", "desert"], "Bush_Dry": ["Bush_2", "dry"],
}
const STYL_SCALE := {"Rock_Boulder_A": 1.5, "Rock_Flat_A": 1.6, "Rock_Medium_A": 1.5, "Lily_Pad_A": 1.6}

func _finds(n: Node, acc: Array) -> void:
	if n is MeshInstance3D:
		acc.append(n)
	for c in n.get_children():
		_finds(c, acc)

func _xf_of(n: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var p := n
	while p and p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

func _piece(path: String, styl: bool) -> Array:
	var inst: Node = load(path).instantiate()
	var acc := []
	_finds(inst, acc)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	for mi in acc:
		var mesh: Mesh = mi.mesh
		var xf := _xf_of(mi)
		for s in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(s)
			var mat := mesh.surface_get_material(s)
			var col := Color(0.5, 0.5, 0.5)
			var img: Image = null
			if mat is BaseMaterial3D:
				col = (mat as BaseMaterial3D).albedo_color
				if styl and (mat as BaseMaterial3D).albedo_texture:
					img = (mat as BaseMaterial3D).albedo_texture.get_image()
					if img.is_compressed():
						img.decompress()
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var nn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var uv = a[Mesh.ARRAY_TEX_UV]
			var idx = a[Mesh.ARRAY_INDEX]
			var order: PackedInt32Array = idx if idx else PackedInt32Array(range(v.size()))
			for t in order.size() / 3:
				var c := col
				if img and uv:
					var acc_c := Color(0, 0, 0, 0)
					for q in 3:
						var u: Vector2 = uv[order[t * 3 + q]]
						var px := Vector2i(posmod(int(u.x * img.get_width()), img.get_width()), posmod(int(u.y * img.get_height()), img.get_height()))
						acc_c += img.get_pixelv(px)
					c = Color(acc_c.r / 3.0, acc_c.g / 3.0, acc_c.b / 3.0) * col
				for q in 3:
					var k := order[t * 3 + q]
					vs.append(xf * v[k])
					ns.append((xf.basis * nn[k]).normalized())
					cs.append(c)
	inst.free()
	# base centre at the origin
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in vs:
		lo = lo.min(p)
		hi = hi.max(p)
	var base := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	for k in vs.size():
		vs[k] -= base
	return [vs, ns, cs]

func _save(name: String, vs: PackedVector3Array, ns: PackedVector3Array, cs: PackedColorArray, lod_err: float) -> void:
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
	ResourceSaver.save(hi, "res://out/%s.res" % name, ResourceSaver.FLAG_COMPRESS)
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
	im.generate_lods(lod_err, 60.0, [])
	var lo_ix := ix
	if im.get_surface_lod_count(0) > 0:
		lo_ix = im.get_surface_lod_indices(0, im.get_surface_lod_count(0) - 1)
	var arr2 := arr.duplicate()
	arr2[Mesh.ARRAY_INDEX] = lo_ix
	var lo := ArrayMesh.new()
	lo.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
	ResourceSaver.save(lo, "res://out/%s_lo.res" % name, ResourceSaver.FLAG_COMPRESS)
	var ab := hi.get_aabb()
	print("%-20s %5d tris, lo %5d, %.2f x %.2f x %.2f m" % [name, ix.size() / 3, lo_ix.size() / 3, ab.size.x, ab.size.y, ab.size.z])

func _q_scale(n: String) -> float:
	for pre in ["PineTree", "BirchTree", "CommonTree", "Willow", "PalmTree"]:
		if n.begins_with(pre):
			return 3.2
	if n.begins_with("CactusFlowers"):
		return 1.6
	if n.begins_with("Cactus"):
		return 2.2
	if n.begins_with("Bush"):
		return 1.3
	if n.begins_with("Plant"):
		return 1.2
	if n.begins_with("Grass"):
		return 0.9
	if n.begins_with("Rock"):
		return 1.8
	if n == "WoodLog_Moss":
		return 2.0
	if n == "Lilypad":
		return 0.8
	return 1.0

## trunk radius: the spread of the points in the lowest tenth of the piece
func _trunk(vs: PackedVector3Array) -> float:
	var top := 0.0
	for p in vs:
		top = maxf(top, p.y)
	var r := 0.0
	var cnt := 0
	for p in vs:
		if p.y < top * 0.1:
			r += Vector2(p.x, p.z).length()
			cnt += 1
	return r / maxf(cnt, 1)

var meta := {}

func _init() -> void:
	var names: Array = OS.get_environment("NAMES").split(",")
	for n in names:
		if n.begins_with("clump_"):
			continue
		var src: String = n
		var tint := ""
		if VARIANTS.has(n):
			src = VARIANTS[n][0]
			tint = VARIANTS[n][1]
		var styl := FileAccess.file_exists("res://s/%s.fbx" % src)
		var p := _piece(("res://s/%s.fbx" if styl else "res://q/%s.fbx") % src, styl)
		var sc: float = STYL_SCALE.get(n, 1.6) if styl else _q_scale(src)
		for k in p[0].size():
			p[0][k] *= sc
		for k in p[2].size():
			var c: Color = p[2][k]
			var l := c.get_luminance()
			if tint == "desert":
				p[2][k] = Color(0.80, 0.46, 0.30) * (0.55 + l * 0.9)
			elif tint == "dry":
				p[2][k] = Color(0.66, 0.58, 0.36) * (0.5 + l * 1.0)
		_save(n, p[0], p[1], p[2], 25.0)
		var top := 0.0
		for q in p[0]:
			top = maxf(top, q.y)
		meta[n] = {"h": snappedf(top, 0.01), "trunk": snappedf(_trunk(p[0]), 0.01)}
	var f := FileAccess.open("res://out/meta.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(meta, "\t"))
	quit()
