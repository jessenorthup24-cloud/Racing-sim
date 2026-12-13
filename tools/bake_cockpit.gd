extends SceneTree
## Cockpit fit for every car (update 106), measured from each model's own body so the shared
## interiors sit inside it: data/cockpit.json, id -> {
##   eye: [x, y, z] the driver's eye, cowl: [y, z] the foot of the windscreen on the centre line,
##   roof: [y, z_front, z_back] the roof over the driver, belt: y of the window sills,
##   hw: [half width at the sills, half width at the roof] inside the skin, floor: y,
##   glass: [z of the windscreen's top, slope of the windscreen (rise over run)] }
## in the car's own space (forward is -z). The model is centred on x by the pack.
## godot --headless --path . -s tools/bake_cockpit.gd   (CP_ONLY=id,id prints a few, CP_DEBUG=1 profiles)
const NB := 96
var out := {}


func _initialize() -> void:
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var keys = JSON.parse_string(FileAccess.get_file_as_string("res://data/paint_keys.json"))
	for car in cars:
		if keys.has(car.id):
			car.paint_key = keys[car.id].key
	var only := OS.get_environment("CP_ONLY")
	var warn := []
	for car in cars:
		if only != "" and not (car.id in only.split(",")):
			continue
		var m: Node3D = (load("res://assets/cars/" + car.file) as PackedScene).instantiate()
		get_root().add_child(m)
		var r := measure(m, car)
		m.free()
		out[car.id] = r
		if r.has("warn"):
			warn.append("%s %s" % [car.id, r.warn])
			r.erase("warn")
		if only != "":
			print("CP ", car.id, " ", car.type, " ", JSON.stringify(r))
	if only == "":
		var f := FileAccess.open("res://data/cockpit.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "", false))
		f.close()
	print("COCKPIT %d cars, %d with a fallback: %s" % [out.size(), warn.size(), str(warn)])
	quit()


static func _pts(m: Node3D) -> PackedVector3Array:
	return preload("res://tools/bake_cams.gd")._verts(m)


## The top of the body down the middle with the atlas colour there: [y, colour] per bin.
static func _top_colours(m: Node3D, z0: float, L: float, cx: float, half: float) -> Array:
	var top := []
	top.resize(NB)
	for i in NB:
		top[i] = [-INF, Color.BLACK]
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel") or mi.mesh == null:
			continue
		var t := Transform3D()
		var n: Node = mi
		while n != m and n is Node3D:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		for si in mi.mesh.get_surface_count():
			var mat = mi.mesh.surface_get_material(si)
			var img: Image = null
			if mat is BaseMaterial3D and mat.albedo_texture:
				img = mat.albedo_texture.get_image()
				if img and img.is_compressed():
					img.decompress()
			if img == null:
				continue
			var a: Array = mi.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var uv = a[Mesh.ARRAY_TEX_UV]
			var idx = a[Mesh.ARRAY_INDEX]
			if uv == null or idx == null:
				continue
			var iw := img.get_width()
			var ih := img.get_height()
			for k in idx.size() / 3:
				var pa: Vector3 = t * vs[idx[k * 3]]
				var pb: Vector3 = t * vs[idx[k * 3 + 1]]
				var pc: Vector3 = t * vs[idx[k * 3 + 2]]
				if minf(absf(pa.x - cx), minf(absf(pb.x - cx), absf(pc.x - cx))) > half:
					continue
				var ua: Vector2 = uv[idx[k * 3]]
				var ub: Vector2 = uv[idx[k * 3 + 1]]
				var uc: Vector2 = uv[idx[k * 3 + 2]]
				var e := maxf(pa.distance_to(pb), maxf(pb.distance_to(pc), pc.distance_to(pa)))
				var steps := clampi(int(e / 0.03), 1, 60)
				for u in steps + 1:
					for v in steps + 1 - u:
						var fu := float(u) / steps
						var fv := float(v) / steps
						var p := pa + (pb - pa) * fu + (pc - pa) * fv
						if absf(p.x - cx) > half:
							continue
						var bi := clampi(int((p.z - z0) / L * NB), 0, NB - 1)
						if p.y > top[bi][0]:
							var q := ua + (ub - ua) * fu + (uc - ua) * fv
							top[bi] = [p.y, img.get_pixel(clampi(int(fposmod(q.x, 1.0) * iw), 0, iw - 1), clampi(int(fposmod(q.y, 1.0) * ih), 0, ih - 1))]
	return top


## Window glass in the pack's atlases: dark greys in a gradient, or pale cyan (the 70s cars).
## Not the black trim (0x101010), and not the car's own paint (a black or grey car).
static func _glassy(c: Color, key: Color) -> bool:
	if Vector3(c.r - key.r, c.g - key.g, c.b - key.b).length() < 0.06:
		return false
	var v := maxf(c.r, maxf(c.g, c.b))
	var s := 0.0 if v <= 0.0 else (v - minf(c.r, minf(c.g, c.b))) / v
	if s < 0.14 and v > 0.075 and v < 0.36:
		return true
	# tinted glass: cyan to blue, fairly light
	return c.b > c.r + 0.12 and c.g > c.r + 0.08 and v > 0.3


static func measure(m: Node3D, car: Dictionary) -> Dictionary:
	var pts := _pts(m)
	var box := AABB(pts[0], Vector3.ZERO)
	for p in pts:
		box = box.expand(p)
	var cx := box.get_center().x
	var W := box.size.x
	var z0 := box.position.z
	var L := maxf(box.size.z, 0.1)
	var ws: Dictionary = car.wheels
	var zf: float = (float(ws.Wheel_FL[2]) + float(ws.Wheel_FR[2])) * 0.5
	var zr: float = (float(ws.Wheel_RL[2]) + float(ws.Wheel_RR[2])) * 0.5
	var bi := func(z: float) -> int: return clampi(int((z - z0) / L * NB), 0, NB - 1)
	var bz := func(i: int) -> float: return z0 + (i + 0.5) / NB * L
	# the top of the body down the middle
	var top := PackedFloat32Array()
	top.resize(NB)
	top.fill(-INF)
	for p in pts:
		if absf(p.x - cx) < W * 0.14:
			var i: int = bi.call(p.z)
			top[i] = maxf(top[i], p.y)
	for i in NB:
		if top[i] == -INF:
			top[i] = top[i - 1] if i > 0 else box.position.y
	# (update 107) a bin that only caught the underside (no roof vertex fell in it) is a hole in
	# the profile, not a dip in the roof: fill it from its neighbours
	for _pass in 2:
		for i in range(1, NB - 1):
			for w in [1, 2]:
				var a: float = top[maxi(i - w, 0)]
				var c: float = top[mini(i + w, NB - 1)]
				if top[i] < minf(a, c) - 0.25:
					top[i] = minf(a, c)
	var warn := ""
	var pk = car.get("paint_key", null)
	var key := Color(pk[0], pk[1], pk[2]) if pk is Array else Color(-1, -1, -1)
	var tc := _top_colours(m, z0, L, cx, W * 0.12)
	# the roof: the highest part between the axles (a rear wing sits behind the rear axle)
	var i_a: int = bi.call(zf + 0.25)
	var i_b: int = bi.call(zr - 0.1)
	# (update 107) taken over a third of a metre, so a narrow spike on the roof (an aerial, a
	# light bar, the lip of a spoiler) isn't read as the roof and the driver sat behind it
	var hold := 3
	var held := func(i: int) -> float:
		var lo := INF
		for j in range(maxi(i - hold, 0), mini(i + hold, NB - 1) + 1):
			lo = minf(lo, top[j])
		return lo
	var r_i := i_a
	var best := -INF
	for i in range(i_a, i_b + 1):
		var h: float = held.call(i)
		if h > best + 0.005:
			best = h
			r_i = i
	var roof_y: float = best
	# the roof panel: on from the top while it stays within a few cm of it (over any spike)
	var rf := r_i
	# (a rounded hatch roof falls away gently toward the screen: that is still roof)
	while rf > 0 and (top[rf - 1] > roof_y - 0.07 or (top[rf - 1] > roof_y - 0.16 and top[rf] - top[rf - 1] < (L / NB) * 0.25)):
		rf -= 1
	var rb := r_i
	while rb < NB - 1 and top[rb + 1] > roof_y - 0.09:
		rb += 1
	# the windscreen: down from the roof's front edge while it falls steeply
	var step: float = L / NB
	var cw := rf
	var i := rf - 1
	var fell := 0.0
	while i > 0:
		var drop := top[i + 1] - top[i]
		var slope := drop / step
		if fell > 0.18 and slope < 0.2:
			break
		fell += maxf(drop, 0.0)
		cw = i
		i -= 1
	var cowl_y: float = top[cw]
	var cowl_z: float = bz.call(cw) - step * 0.5
	var roof_fz: float = bz.call(rf) - step * 0.5
	var roof_bz: float = bz.call(rb) + step * 0.5
	# where the profile gives no clear break (a mid-engined car's nose runs on into the screen
	# in one curve), the glass itself shows where the screen starts: the first glass on the way
	# down from the roof that carries on up to the roof
	var g := rf - 1
	var gl := -1
	var miss := 0
	while g > 1:
		if tc[g][0] == -INF:
			g -= 1
			continue
		if _glassy(tc[g][1], key):
			gl = g
			miss = 0
		else:
			miss += 1
			if miss > 2 and gl >= 0:
				break
			if miss > 6:
				break
		g -= 1
	if gl >= 0 and gl > cw + 1:
		cw = gl
		cowl_y = top[cw]
		cowl_z = bz.call(cw) - step * 0.5
		fell = roof_y - cowl_y
	elif gl >= 0 and (fell < 0.18 or cowl_z > roof_fz - 0.2):
		cw = gl
		cowl_y = top[cw]
		cowl_z = bz.call(cw) - step * 0.5
		fell = roof_y - cowl_y
	if fell < 0.18 or cowl_z > roof_fz - 0.2:
		warn = "no windscreen"
		cowl_z = roof_fz - 0.6
		cowl_y = roof_y - 0.42
	# the driver: well back from the foot of the screen, under the roof with headroom
	var ez: float = maxf(roof_fz + 0.42, cowl_z + 1.02)
	ez = minf(ez, maxf(roof_bz - 0.12, roof_fz + 0.15))
	# (update 107) a long glass nose read as screen puts the dash out over the front wheels:
	# no real dash sits more than about 1.2 m ahead of the driver's eye
	if cowl_z < ez - 1.4:
		cowl_z = ez - 1.2
		cowl_y = minf(top[bi.call(cowl_z)], roof_y - 0.3)
	var slope_ws: float = (roof_y - cowl_y) / maxf(roof_fz - cowl_z, 0.05)
	var belt := cowl_y + 0.03
	var ey: float = minf(roof_y - 0.16, belt + 0.4)
	if ey < belt + 0.1:
		# a very low roof: sit as low as the roof allows and drop the sills under the eye
		belt = ey - 0.1
		if warn == "":
			warn = "low roof"
	# widths at the driver: outside of the skin at the sill and at the roof
	var hw_b := 0.0
	var hw_r := 0.0
	var floor_y := INF
	for p in pts:
		if absf(p.z - ez) > 0.22:
			continue
		var ax := absf(p.x - cx)
		if absf(p.y - belt) < 0.07:
			hw_b = maxf(hw_b, ax)
		if absf(p.y - (roof_y - 0.08)) < 0.06:
			hw_r = maxf(hw_r, ax)
	if hw_b < 0.4:
		hw_b = W * 0.46
		warn = "no sill width"
	if hw_r < 0.3 or hw_r > hw_b:
		hw_r = hw_b * 0.82
	hw_b = minf(hw_b, W * 0.5) - 0.05
	hw_r -= 0.05
	# the pack's bodies are open underneath: the floor sits a seated eye height under the eye
	floor_y = maxf(box.position.y + 0.14, ey - 1.08)
	var ex := -clampf(hw_b * 0.44, 0.26, 0.42)
	var r := {"eye": [snappedf(cx + ex, 0.001), snappedf(ey, 0.001), snappedf(ez, 0.001)],
		"cowl": [snappedf(cowl_y, 0.001), snappedf(cowl_z, 0.001)],
		"roof": [snappedf(roof_y, 0.001), snappedf(roof_fz, 0.001), snappedf(roof_bz, 0.001)],
		"belt": snappedf(belt, 0.001), "hw": [snappedf(hw_b, 0.001), snappedf(hw_r, 0.001)],
		"floor": snappedf(floor_y, 0.001), "cx": snappedf(cx, 0.001),
		"glass": [snappedf(roof_fz, 0.001), snappedf(slope_ws, 0.001)]}
	if warn != "":
		r.warn = warn
	if OS.get_environment("CP_DEBUG") != "":
		var row := ""
		for k in NB:
			row += "%.2f " % top[k]
		print(car.id, " z0 ", z0, " L ", L, " zf ", zf, " zr ", zr, "\n", row)
	return r
