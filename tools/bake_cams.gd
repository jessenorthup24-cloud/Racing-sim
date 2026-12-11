extends SceneTree
## Hood and bumper camera spots for every car (build 19), measured from each model's own body so
## neither camera sits inside the bodywork. Writes data/cams.json: id -> [hood_y, hood_z,
## bumper_y, bumper_z] in the car's own space (forward is -z), and reports how many of the old
## fixed spots were inside the body.
## godot --headless --path . -s tools/bake_cams.gd   (CAMS_ONLY=id,id to check a few)
const NB := 48
var out := {}
var bad_hood := []
var bad_bump := []
var tight := []


func _initialize() -> void:
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var only := OS.get_environment("CAMS_ONLY")
	for car in cars:
		if only != "" and not (car.id in only.split(",")):
			continue
		var m: Node3D = (load("res://assets/cars/" + car.file) as PackedScene).instantiate()
		get_root().add_child(m)
		var r := measure(m, car.dims)
		m.free()
		out[car.id] = r.cam
		if r.clear < 0.08:
			tight.append("%s %.2f" % [car.id, r.clear])
		if r.old_hood_inside:
			bad_hood.append(car.id)
		if r.old_bump_inside:
			bad_bump.append(car.id)
	if only == "":
		var f := FileAccess.open("res://data/cams.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "", false))
		f.close()
	else:
		for k in out:
			print("CAM ", k, " ", out[k])
	print("CAMS %d cars  old hood cam inside the body on %d, old bumper cam inside on %d" % [out.size(), bad_hood.size(), bad_bump.size()])
	print("CAMS clearance under 8 cm on %d cars %s" % [tight.size(), str(tight.slice(0, 20))])
	print("  hood: ", ",".join(bad_hood.slice(0, 40)))
	print("  bumper: ", ",".join(bad_bump.slice(0, 40)))
	quit()


## Points over the body's surface (wheels left out), in the model's own space: every vertex, plus
## points spread over big triangles so a long flat panel still shows up between its corners.
static func _verts(m: Node3D) -> PackedVector3Array:
	var pts := PackedVector3Array()
	const STEP := 0.05
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel") or mi.mesh == null or not mi.visible:
			continue
		var t := Transform3D()
		var n: Node = mi
		while n != m and n is Node3D:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		for si in mi.mesh.get_surface_count():
			var arrs: Array = mi.mesh.surface_get_arrays(si)
			if arrs.is_empty():
				continue
			var vs: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			var wv := PackedVector3Array()
			wv.resize(vs.size())
			for i in vs.size():
				wv[i] = t * vs[i]
			pts.append_array(wv)
			var idx = arrs[Mesh.ARRAY_INDEX]
			var tri_n: int = idx.size() / 3 if idx != null and idx.size() > 0 else vs.size() / 3
			for k in tri_n:
				var a: Vector3
				var b: Vector3
				var c: Vector3
				if idx != null and idx.size() > 0:
					a = wv[idx[k * 3]]
					b = wv[idx[k * 3 + 1]]
					c = wv[idx[k * 3 + 2]]
				else:
					a = wv[k * 3]
					b = wv[k * 3 + 1]
					c = wv[k * 3 + 2]
				var e := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
				if e <= STEP * 1.5:
					continue
				var steps := mini(int(e / STEP), 40)
				for u in steps + 1:
					for v in steps + 1 - u:
						var fu := float(u) / steps
						var fv := float(v) / steps
						pts.append(a + (b - a) * fu + (c - a) * fv)
	return pts


static func measure(m: Node3D, dims: Dictionary) -> Dictionary:
	var pts := _verts(m)
	var box := AABB(pts[0], Vector3.ZERO)
	for p in pts:
		box = box.expand(p)
	var cx := box.get_center().x
	var W := box.size.x
	var z0 := box.position.z
	var L := maxf(box.size.z, 0.1)
	# top of the body along its length: a narrow middle strip and a wider one
	var top := PackedFloat32Array()
	var topw := PackedFloat32Array()
	top.resize(NB)
	topw.resize(NB)
	top.fill(-INF)
	topw.fill(-INF)
	for p in pts:
		var bi := clampi(int((p.z - z0) / L * NB), 0, NB - 1)
		var dx := absf(p.x - cx)
		if dx < W * 0.15:
			top[bi] = maxf(top[bi], p.y)
		if dx < W * 0.25:
			topw[bi] = maxf(topw[bi], p.y)
	for i in NB:
		if top[i] == -INF:
			top[i] = top[i - 1] if i > 0 else box.position.y
		if topw[i] == -INF:
			topw[i] = maxf(top[i], topw[i - 1] if i > 0 else box.position.y)
	var bz := func(i: float) -> float: return z0 + (i + 0.5) / NB * L
	var roof := -INF
	for i in range(int(NB * 0.12), int(NB * 0.78)):
		roof = maxf(roof, top[i])
	# hood: from behind the nose to where the windscreen starts to climb
	var h0 := int(NB * 0.06)
	var samp := []
	for i in range(h0, int(NB * 0.22)):
		samp.append(top[i])
	samp.sort()
	var hood_y: float = samp[samp.size() / 2]
	var h1 := int(NB * 0.5)
	for i in range(h0, int(NB * 0.7)):
		if top[i] > hood_y + (roof - hood_y) * 0.3:
			h1 = i
			break
	if OS.get_environment("CAMS_DEBUG") != "":
		print("box ", box, " roof ", roof, " hood_y ", hood_y, " h1 ", h1)
		var row := ""
		for i in NB:
			row += "%.2f/%.2f " % [top[i], topw[i]]
		print(row)
	var cb := maxi(h1 - 1, h0)
	if h1 - h0 < 3:
		cb = int(NB * 0.15)   # no real bonnet (a van or a cab-over truck): ride on the front of the top
	var hy := -INF
	for i in range(0, cb + 1):
		hy = maxf(hy, topw[i])
	var hz: float = bz.call(cb)
	hy += 0.13
	# bumper: just ahead of the nose, at bumper height
	var by := clampf(box.position.y + box.size.y * 0.36, 0.3, 0.62)
	var zf := INF
	for p in pts:
		if absf(p.x - cx) < W * 0.3 and p.y > by - 0.3 and p.y < by + 0.35:
			zf = minf(zf, p.z)
	if zf == INF:
		zf = box.position.z
	var bzc := zf - 0.12
	# the old fixed spots, for the audit
	var H: float = dims.height
	var oy := H * 0.84
	var oz: float = float(dims.front) * 0.05
	var obi := clampi(int((oz - z0) / L * NB), 0, NB - 1)
	var old_hood_inside := top[obi] > oy + 0.03
	var ob_z := -float(dims.front) + 0.1
	var ob_front := INF
	for p in pts:
		if absf(p.x - cx) < W * 0.25 and absf(p.y - 0.55) < 0.12:
			ob_front = minf(ob_front, p.z)
	var old_bump_inside := ob_front < ob_z - 0.03
	# clearance: nothing of the body within 8 cm of either camera, and nothing ahead of the bumper
	# camera at its height
	var hc := Vector3(cx, hy, hz)
	var bc := Vector3(cx, by, bzc)
	var near_h := INF
	var near_b := INF
	for p in pts:
		near_h = minf(near_h, p.distance_to(hc))
		near_b = minf(near_b, p.distance_to(bc))
	return {"clear": minf(near_h, near_b), "cam": [snappedf(hy, 0.001), snappedf(hz, 0.001), snappedf(by, 0.001), snappedf(bzc, 0.001)],
		"old_hood_inside": old_hood_inside, "old_bump_inside": old_bump_inside}
