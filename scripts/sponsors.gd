extends RefCounted
## Trackside sponsors (build 91): Jesse's made-up sponsors. Strip banners hang in runs on the
## catch fence, mostly on the run into a corner, and big billboards stand on posts behind the
## fence at the end of the straights, turned to face the cars coming at them. All of the art is
## one atlas and one material, built into a few meshes, so it costs a handful of draw calls.

const ATLAS := "res://assets/props/sponsors/sponsors_atlas.jpg"
const AW := 2048.0
const BILLS := 4      # 1024 x 512 each, two a row across the top half
const STRIPS := 9     # 680 x 270 each, three a row in the bottom half
const BAN_L := 4.0    # a strip banner on the fence: 4.0 m by 1.6 m
const BAN_H := 1.6
const BAN_Y := 1.3    # its bottom edge above the road, just over the barrier
const BB_W := 10.0    # billboard face: 10 m by 5 m
const BB_H := 5.0
const BB_Y := 3.6     # its bottom edge above the ground


static func _bill_uv(k: int) -> Rect2:
	return Rect2(float(k % 2) * 1024.0 / AW, float(k / 2) * 512.0 / AW, 1024.0 / AW, 512.0 / AW)


static func _strip_uv(k: int) -> Rect2:
	var x := float(k % 3) * 682.0 + 2.0
	var y := 1024.0 + float(k / 3) * 280.0 + 5.0
	return Rect2(x / AW, y / AW, 680.0 / AW, 270.0 / AW)


## A quad from a (bottom left as seen from the front) to b (bottom right), h metres tall,
## facing nrm. UVs from the atlas rect.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, h: float, nrm: Vector3, uv: Rect2) -> void:
	var up := Vector3(0, h, 0)
	var c := [a, b, b + up, a + up]
	var u := [Vector2(uv.position.x, uv.end.y), Vector2(uv.end.x, uv.end.y), Vector2(uv.end.x, uv.position.y), Vector2(uv.position.x, uv.position.y)]
	# front face is counter-clockwise seen from the front (Godot culls clockwise back faces)
	var order := [0, 2, 1, 0, 3, 2] if (b - a).cross(up).dot(nrm) > 0.0 else [0, 1, 2, 0, 2, 3]
	for q in order:
		st.set_normal(nrm)
		st.set_uv(u[q])
		st.add_vertex(c[q])


static func place(b) -> void:
	var t = b.track
	if not ResourceLoader.exists(ATLAS):
		return
	var tex: Texture2D = load(ATLAS)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.8
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.emission_enabled = true
	mat.emission_texture = tex
	# printed vinyl by day, lit boards after dark
	mat.emission_energy_multiplier = 0.85 if b.night else (0.45 if b.dusk else 0.12)
	var panel := StandardMaterial3D.new()
	panel.albedo_color = Color(0.13, 0.13, 0.15)
	panel.roughness = 0.9
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(t.id) + "_sponsors")
	var cells := {}    # 300 m cell -> SurfaceTool, so far-off banners cull with their cell
	var lo: int = t.b0 + 8
	var hi: int = t.b1 - 8
	var n_ban := 0
	var n_bb := 0
	var strip_next := rng.randi() % STRIPS
	var bill_next := rng.randi() % BILLS

	# ---- strip banners on the catch fence
	for side in [-1.0, 1.0]:
		var k := lo + rng.randi_range(4, 30)
		while k < hi - 12:
			var i: int = t.idx(k)
			# how hard the road bends 60 to 160 m ahead: banners crowd the braking zones
			var ahead := 0.0
			for j in range(30, 80, 5):
				ahead = maxf(ahead, absf(t.curv[t.idx(k + j)]))
			var p_run := 0.65 if ahead > 1.0 / 90.0 else 0.22
			if rng.randf() > p_run or b._in_tunnel(i):
				k += 14
				continue
			var count := rng.randi_range(3, 7)
			var placed := 0
			var s0: float = float(k) * t.step
			for _c in count:
				var ia: int = t.at_dist(s0)
				var ib: int = t.at_dist(s0 + BAN_L)
				if b._in_tunnel(ia) or b._in_tunnel(ib) or abs(t.idx(ib - ia)) > 6:
					break
				var wa: float = t.wall_r[ia] if side > 0 else t.wall_l[ia]
				var wb: float = t.wall_r[ib] if side > 0 else t.wall_l[ib]
				if absf(wa - wb) > 0.6:
					break
				var pa: Vector3 = t.pts[ia] + t.right[ia] * side * (wa + 0.18) + Vector3(0, BAN_Y, 0)
				var pb: Vector3 = t.pts[ib] + t.right[ib] * side * (wb + 0.18) + Vector3(0, BAN_Y, 0)
				var nrm: Vector3 = -(t.right[ia] * side)
				nrm.y = 0.0
				nrm = nrm.normalized()
				# facing the right-hand fence the direction of travel runs to your left
				var a := pb if side > 0 else pa
				var c := pa if side > 0 else pb
				var cell := Vector2i(floori(pa.x / 300.0), floori(pa.z / 300.0))
				if not cells.has(cell):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					cells[cell] = st
				_quad(cells[cell], a, c, BAN_H, nrm, _strip_uv(strip_next))
				strip_next = (strip_next + 1 + rng.randi() % 2) % STRIPS
				placed += 1
				n_ban += 1
				s0 += BAN_L + 0.35
			k += int((s0 - float(k) * t.step) / t.step) + rng.randi_range(45, 110)

	# ---- billboards on posts at the end of the straights
	var last_bb := -100000
	var k2 := lo + 20
	var max_bb := 10
	while k2 < hi - 20 and n_bb < max_bb:
		var i: int = t.idx(k2)
		var here := absf(t.curv[i])
		var ahead := 0.0
		var dir := 0.0
		for j in range(25, 70, 5):
			var cv: float = t.curv[t.idx(k2 + j)]
			if absf(cv) > ahead:
				ahead = absf(cv)
				dir = signf(cv)
		if here > 1.0 / 250.0 or ahead < 1.0 / 70.0 or k2 - last_bb < 120 or b._in_tunnel(i):
			k2 += 6
			continue
		# on the outside of the coming bend, where the driver is looking
		var side := -dir if dir != 0.0 else 1.0
		var w: float = t.wall_r[i] if side > 0 else t.wall_l[i]
		var r: Vector3 = t.right[i] * side
		var f: Vector3 = t.fwd[i]
		# just behind the fence, turned a little toward the cars coming at it, so it clears the
		# building fronts on the city circuits
		var base: Vector3 = t.pts[i] + r * (w + 3.4)
		var face: Vector3 = (-r * 0.93 - f * 0.36)
		face.y = 0.0
		face = face.normalized()
		var along := Vector3.UP.cross(face).normalized()   # left to right, seen from the front
		var lp := base - along * (BB_W * 0.5)
		var rp := base + along * (BB_W * 0.5)
		var ok := true
		for q in [base, lp, rp]:
			var qi: int = t.nearest(q, 4)
			var qw: float = maxf(t.wall_l[qi], t.wall_r[qi])
			if Vector2(t.pts[qi].x - q.x, t.pts[qi].z - q.z).length() < qw + 1.2 or not b._strip_clear(q, i) or b.is_water(q):
				ok = false
		if ok:
			for sp in b._spots:
				if Vector2(sp.x - base.x, sp.z - base.z).length() < BB_W * 0.5 + 1.5:
					# a tree, lamp or landmark: only near the posts' line matters
					var dl: float = absf((sp - base).dot(face))
					if dl < 2.5:
						ok = false
						break
		if not ok:
			k2 += 6
			continue
		var gy: float = minf(b.ground_h(lp), b.ground_h(rp))
		gy = minf(gy, b.ground_h(base))
		var bot := maxf(gy + BB_Y, t.pts[i].y + 4.0)   # always above the catch fence
		var bb := Basis(along, Vector3.UP, face)
		# two posts and a dark back panel, batched with the rest of the scenery
		for px in [-0.32, 0.32]:
			var pp: Vector3 = base + along * (BB_W * px) - face * 0.25
			var py: float = b.ground_h(pp)
			var hh := bot + BB_H * 0.5 - py
			b._queue("stone", b.box_mesh(), Transform3D(b._sb(bb, Vector3(0.45, hh, 0.45)), Vector3(pp.x, py + hh * 0.5, pp.z)), Color(), true, b._stone_mat())
		var pc := base - face * 0.2
		b._queue("sp_panel", b.box_mesh(), Transform3D(b._sb(bb, Vector3(BB_W + 0.5, BB_H + 0.5, 0.3)), Vector3(pc.x, bot + BB_H * 0.5, pc.z)), Color(), true, panel)
		var a2 := Vector3(lp.x, bot, lp.z) + face * 0.0
		var c2 := Vector3(rp.x, bot, rp.z)
		var cell2 := Vector2i(floori(base.x / 300.0), floori(base.z / 300.0))
		if not cells.has(cell2):
			var st2 := SurfaceTool.new()
			st2.begin(Mesh.PRIMITIVE_TRIANGLES)
			cells[cell2] = st2
		_quad(cells[cell2], a2, c2, BB_H, face, _bill_uv(bill_next))
		bill_next = (bill_next + 1) % BILLS
		b._spots.append(base)
		last_bb = k2
		n_bb += 1
		k2 += 120

	for cell in cells:
		var st: SurfaceTool = cells[cell]
		b._add_mesh(st.commit_to_arrays(), mat, false)
	if OS.get_environment("APEX_TEST") != "":
		print("SPONSORS banners %d billboards %d meshes %d" % [n_ban, n_bb, cells.size()])
