extends SceneTree
## Finds each car's headlights, tail lights and reversing lights and writes them as small meshes
## to data/lights/<car id>.bin, which scripts/car_lights.gd lights up in the race.
## Run from the editor environment (it reads the source PNGs):
##   godot --headless --path . -s tools/gen_lights.gd        (CARS=Car_001,... to limit)
##
## Cars with a lights material: every triangle of it is a lamp; its texel colour on the pack's light
## atlas says which (white or yellow at the front = headlight, red at the back = tail light, white
## at the back = reversing light; amber indicators and police colours are left alone).
## Cars painted from one shared atlas: small faces at the very front that face forward and are
## near-white become headlights, and red faces at the very back that face backward tail lights.

const MAX_LAMP := 0.08   # share of the car's end-on size: more, from the body atlas, is paintwork
const MIN_LAMP := 0.004  # less, from the body atlas, is a speck
const OFFSET := 0.004   # lift the lamp skin off the body so it never flickers through it

var _images := {}
var report := []


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://data/lights")
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var only := OS.get_environment("CARS")
	var none_head := []
	var none_tail := []
	for c in cars:
		if only != "" and not (str(c.file).get_file().get_basename() in only.split(",")):
			continue
		var r := _car(c)
		if r[0] == 0:
			none_head.append(c.id)
		if r[1] == 0:
			none_tail.append(c.id)
	print("cars without headlights found: ", none_head.size(), " ", none_head)
	print("cars without tail lights found: ", none_tail.size(), " ", none_tail)
	quit()


func _img(tex: Texture2D) -> Image:
	if tex == null:
		return null
	var p := tex.resource_path
	if _images.has(p):
		return _images[p]
	var im := Image.load_from_file(ProjectSettings.globalize_path(p))
	if im:
		im.convert(Image.FORMAT_RGBA8)
	_images[p] = im
	return im


func _texel(im: Image, uv: Vector2) -> Color:
	var x := int(fposmod(uv.x, 1.0) * im.get_width()) % im.get_width()
	var y := int(fposmod(uv.y, 1.0) * im.get_height()) % im.get_height()
	return im.get_pixel(x, y)


func _meshes(n: Node, xf: Transform3D, out: Array) -> void:
	var t: Transform3D = xf * (n as Node3D).transform if n is Node3D else xf
	if n is MeshInstance3D and not String(n.name).begins_with("Wheel"):
		out.append([n, t])
	for ch in n.get_children():
		_meshes(ch, t, out)


## Two small lamp patches laid on the body where it is furthest forward (or back), a third of
## the width in from each side, for models whose lamps are not painted on.
func _fit_lamps(ms: Array, front: bool) -> PackedVector3Array:
	var tris := PackedVector3Array()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for m in ms:
		var mesh: Mesh = m[0].mesh
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var n: int = ix.size() if ix else vv.size()
			for i in n:
				var p: Vector3 = m[1] * vv[ix[i] if ix else i]
				tris.append(p)
				lo = lo.min(p)
				hi = hi.max(p)
	var W := hi.x - lo.x
	var H := hi.y - lo.y
	var dir := 1.0 if front else -1.0   # ray direction along z
	var z0 := lo.z - 1.0 if front else hi.z + 1.0
	var out := PackedVector3Array()
	# one height for both lamps, where the body reaches furthest out
	var best := []
	var best_d := INF
	for f in [0.32, 0.36, 0.4, 0.44, 0.48, 0.52, 0.56]:
		var hits := []
		var dsum := 0.0
		for side in [-1.0, 1.0]:
			var o := Vector3(side * 0.32 * W + (lo.x + hi.x) * 0.5, lo.y + f * H, z0)
			var hit = _ray(tris, o, Vector3(0, 0, dir))
			if hit == null:
				break
			hits.append([o + Vector3(0, 0, dir) * hit[0], hit[1]])
			dsum += hit[0]
		if hits.size() == 2 and dsum < best_d - 0.04:
			best_d = dsum
			best = hits
	for h in best:
		var n: Vector3 = h[1]
		if n.z * dir > 0.0:
			n = -n
		# a rounded patch, 26 cm wide and 9 cm tall, on the face's plane
		var up := Vector3.UP
		var right := up.cross(n).normalized()
		up = n.cross(right).normalized()
		var c: Vector3 = h[0] + n * OFFSET * 2.0
		var seg := 12
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			out.append_array([c, c + right * cos(a0) * 0.13 + up * sin(a0) * 0.045, c + right * cos(a1) * 0.13 + up * sin(a1) * 0.045])
	return out


func _area(v: PackedVector3Array) -> float:
	var a := 0.0
	for t in v.size() / 3:
		a += (v[t * 3 + 1] - v[t * 3]).cross(v[t * 3 + 2] - v[t * 3]).length() * 0.5
	return a


func _ray(tris: PackedVector3Array, o: Vector3, d: Vector3):
	var best := INF
	var bn := Vector3.ZERO
	for t in tris.size() / 3:
		var a := tris[t * 3]
		var e1 := tris[t * 3 + 1] - a
		var e2 := tris[t * 3 + 2] - a
		var p := d.cross(e2)
		var det := e1.dot(p)
		if absf(det) < 1e-9:
			continue
		var inv := 1.0 / det
		var s := o - a
		var u := s.dot(p) * inv
		if u < 0.0 or u > 1.0:
			continue
		var q := s.cross(e1)
		var v := d.dot(q) * inv
		if v < 0.0 or u + v > 1.0:
			continue
		var tt := e2.dot(q) * inv
		if tt > 0.0 and tt < best:
			best = tt
			bn = e1.cross(e2).normalized()
	return [best, bn] if best < INF else null


func _car(c: Dictionary) -> Array:
	var scn: PackedScene = load("res://assets/cars/" + c.file)
	var root := scn.instantiate()
	var ms := []
	_meshes(root, Transform3D.IDENTITY, ms)
	# body extent along the car (front is -Z)
	var zmin := INF
	var zmax := -INF
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var center := Vector3.ZERO
	var cnt := 0
	var has_light_mat := false
	for m in ms:
		var mesh: Mesh = m[0].mesh
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s)
			if mat and String(mat.resource_name).to_lower().contains("light") or mat and String(mat.resource_name).to_lower().contains("emiss"):
				has_light_mat = true
			for v in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var p: Vector3 = m[1] * v
				zmin = minf(zmin, p.z)
				zmax = maxf(zmax, p.z)
				lo = lo.min(p)
				hi = hi.max(p)
				center += p
				cnt += 1
	center /= maxf(cnt, 1)
	var L := zmax - zmin
	# candidate lamp faces, best source first; each class takes the first list that found any
	var cand := {}
	for k in ["head", "tail", "rev", "head_any", "head_body", "tail_body", "head_pale", "tail_dark", "tail_deep"]:
		cand[k] = PackedVector3Array()
	for m in ms:
		var mesh: Mesh = m[0].mesh
		var xf: Transform3D = m[1]
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null:
				continue
			var mname := String(mat.resource_name).to_lower()
			var is_light := mname.contains("light") or mname.contains("emiss")
			var im := _img(mat.albedo_texture if mat.albedo_texture else mat.emission_texture)
			# a lights material with no texture (Dec 14, the Hoon-again's "head light" and "tail
			# light") is one plain colour: that colour says which lamp it is
			if im == null and not is_light:
				continue
			var arr := mesh.surface_get_arrays(s)
			var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv = arr[Mesh.ARRAY_TEX_UV]   # null on a plain-colour surface
			var ix = arr[Mesh.ARRAY_INDEX]
			var tri_n: int = (ix.size() if ix else vv.size()) / 3
			for t in tri_n:
				var i0: int = ix[t * 3] if ix else t * 3
				var i1: int = ix[t * 3 + 1] if ix else t * 3 + 1
				var i2: int = ix[t * 3 + 2] if ix else t * 3 + 2
				var a: Vector3 = xf * vv[i0]
				var b: Vector3 = xf * vv[i1]
				var d: Vector3 = xf * vv[i2]
				var cen := (a + b + d) / 3.0
				var nrm := (b - a).cross(d - a)
				var area := nrm.length() * 0.5
				if area < 1e-7:
					continue
				nrm = nrm.normalized()
				if nrm.dot(cen - center) < 0.0:
					nrm = -nrm
				var col: Color = _texel(im, (uv[i0] + uv[i1] + uv[i2]) / 3.0) if im and uv else mat.albedo_color
				var red := col.r > 0.5 and col.g < 0.4 and col.b < 0.4 and col.r > 1.8 * col.g
				var amber := col.r > 0.8 and col.g > 0.3 and col.g < 0.75 and col.b < 0.3
				var white := col.r > 0.75 and col.g > 0.75 and col.b > 0.6
				var yellow := col.r > 0.85 and col.g > 0.75 and col.b <= 0.6
				var o := nrm * OFFSET
				var tri := [a + o, b + o, d + o]
				var fz := (cen.z - zmin) / L   # 0 at the nose, 1 at the tail
				if is_light:
					if fz < 0.42 and (white or yellow):
						cand.head.append_array(tri)
					elif fz > 0.58 and red:
						cand.tail.append_array(tri)
					elif fz > 0.58 and white:
						cand.rev.append_array(tri)
					elif fz < 0.2 and nrm.z < -0.3 and not red and not amber:
						cand.head_any.append_array(tri)
				elif area <= 0.25:
					# painted from the shared atlas: small faces right at the ends, facing out
					if fz < 0.1 and nrm.z < -0.45 and (white or yellow) and col.get_luminance() > 0.8:
						cand.head_body.append_array(tri)
					elif fz > 0.9 and nrm.z > 0.45 and red and col.r > 0.6:
						cand.tail_body.append_array(tri)
					elif fz < 0.06 and nrm.z < -0.6 and col.get_luminance() > 0.65 and not red and not amber:
						cand.head_pale.append_array(tri)
					elif fz > 0.94 and nrm.z > 0.6 and red:
						cand.tail_dark.append_array(tri)
					if fz > 0.9 and nrm.z > 0.45 and col.r > 0.2 and col.r > 2.0 * col.g and col.r > 2.0 * col.b:
						cand.tail_deep.append_array(tri)   # unlit lamps painted a deep red
	var out := [PackedVector3Array(), PackedVector3Array(), cand.rev]
	# take the first source that gives a believable lamp. Against the car's end-on size, faces
	# picked off the body atlas that cover too much are paintwork (a red car's tail panel, a
	# white car's grille), and too little is a speck; the lights material itself is trusted.
	var face := (hi.x - lo.x) * (hi.y - lo.y)
	var src := ["", "", "rev"]
	var lists := [["head", "head_any", "head_body", "head_pale"], ["tail", "tail_body", "tail_dark", "tail_deep"]]
	for k in 2:
		for key in lists[k]:
			var pv: PackedVector3Array = cand[key]
			if pv.is_empty():
				continue
			var r := _area(pv) / face
			if not key in ["head", "tail"] and (r > MAX_LAMP or r < MIN_LAMP):
				continue
			out[k] = pv
			src[k] = key
			break
	# clear rear lenses (white on the atlas) with no red anywhere: they are the tail lights
	if out[1].is_empty() and not out[2].is_empty():
		out[1] = out[2]
		out[2] = PackedVector3Array()
	# nothing painted as a lamp at all: fit a pair of lamps onto the nose or the tail
	for k in 2:
		if out[k].is_empty():
			out[k] = _fit_lamps(ms, k == 0)
			src[k] = "fitted"
	root.free()
	var f := FileAccess.open("res://data/lights/%s.bin" % c.id, FileAccess.WRITE)
	for k in 3:
		var pv: PackedVector3Array = out[k]
		f.store_32(pv.size())
		var fl := PackedFloat32Array()
		fl.resize(pv.size() * 3)
		for i in pv.size():
			fl[i * 3] = pv[i].x
			fl[i * 3 + 1] = pv[i].y
			fl[i * 3 + 2] = pv[i].z
		f.store_buffer(fl.to_byte_array())
	f.close()
	if OS.get_environment("CARS") != "":
		print(c.id, " head:", src[0], " ", out[0].size() / 3, " tail:", src[1], " ", out[1].size() / 3, " rev ", out[2].size() / 3)
	return [out[0].size() / 3, out[1].size() / 3, out[2].size() / 3]
