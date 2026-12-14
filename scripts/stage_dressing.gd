extends RefCounted
## Dressing for a gravel rally stage (rework, Dec 13; Jesse: "it looks lackluster compared to the
## others and the terrain is boring and flat"). The hill country itself comes from the track file;
## this fills it the way a forest stage looks: pines thick on the hillsides with a few birches in the
## hollows, rock where the road is cut into the hill, a timber fence where the ground drops away,
## chevron boards on the hairpins, taped-off spectator points with tents at the jumps and hairpins,
## and log piles at the sawmill.
##
## The forest is thousands of trees, so they are home-made low-poly pines (about 60 triangles up
## close and a 6-triangle cone further off) drawn in batches of nearby trees, each batch dropping to
## the cheap cone past a distance set by the graphics quality.

const Toon = preload("res://scripts/toon.gd")

const CELL := 160.0                     # metres of ground per batch of trees
const NEAR_END := [110.0, 160.0, 210.0]  # full pines out to here (by quality), cones beyond
const FAR_END := [800.0, 1050.0, 1300.0]   # the far cones, by quality
const DENSITY := [0.55, 0.8, 1.0]        # share of the forest drawn, by quality

static var _mats := {}
static var _clear: Array = []   # chevron boards and log piles: no edge trees in front of them
static var _trunks: Array = []  # [foot, radius, height] of every tree near enough the road to hit
const SOLID_REACH := 52.0       # trees and rocks this close to a road are solid (Dec 14: no walls)
const SOLID_CELL := 64.0

# the edge forest (Dec 14): the strip of forest next to the road, out to EDGE_BAND metres past the
# bank's crest, is the Quaternius nature pack's trees and undergrowth (CC0), baked by
# tools/bake_stage_props.gd into one-draw meshes with a simplified copy
const EDGE_BAND := 10.0
const EDGE_CELL := 96.0
const EDGE_NEAR := [0.0, 55.0, 75.0]      # full-detail edge trees out to here (by quality)
const EDGE_END := [85.0, 120.0, 150.0]    # all the edge trees, by quality
const FLOOR_END := [50.0, 70.0, 90.0]     # the undergrowth
const EDGE_DENS := [0.6, 0.85, 1.0]
const EDGE_TREES := [["PineTree_3", 0.3, 2.6, 4.4], ["PineTree_2", 0.25, 2.4, 4.2], ["PineTree_5", 0.2, 3.0, 5.4], ["BirchTree_5", 0.15, 1.9, 2.8], ["CommonTree_Dead_3", 0.1, 2.6, 3.8]]


static func dress(b) -> Dictionary:
	var track = b.track
	var q: int = clampi(b.quality, 0, 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(track.id).trim_suffix("_r") + "stage")
	var mask := _road_mask(b)
	var spots := _spectator_points(track)
	_clear = []
	_trunks = []
	_forest(b, rng, mask, q, spots)
	_rocks(b, rng, mask)
	_edge_rocks(b, rng)
	_fences(b)
	_chevrons(b)
	_spectator_dressing(b, rng, spots)
	_sawmill(b, rng)
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = hash(str(track.id).trim_suffix("_r") + "edge")
	_edge_forest(b, rng2, q, spots)
	_canopy_floor(b, mask)
	_solid_props(b, mask)
	return {"spots": spots}


# ------------------------------------------------------------------ road distance
## Rough distance to the nearest road (any stretch), on the ground grid, out to 60 m.
static func _road_mask(b) -> Dictionary:
	var g: Dictionary = b.track_json_ground()
	var res: float = g.res
	var w: int = g.w
	var h: int = g.h
	var d := PackedFloat32Array()
	d.resize(w * h)
	d.fill(1e9)
	var track = b.track
	var reach := 60.0
	var rc := int(ceil(reach / res))
	for i in track.n:
		if not track.live(i):
			continue
		var p: Vector3 = track.pts[i]
		var ci := int(round((p.x - g.x0) / res))
		var cj := int(round((p.z - g.z0) / res))
		for jj in range(cj - rc, cj + rc + 1):
			if jj < 0 or jj >= h:
				continue
			for ii in range(ci - rc, ci + rc + 1):
				if ii < 0 or ii >= w:
					continue
				var dx: float = g.x0 + ii * res - p.x
				var dz: float = g.z0 + jj * res - p.z
				var dd: float = sqrt(dx * dx + dz * dz) - float(track.half[i])
				var k := jj * w + ii
				if dd < d[k]:
					d[k] = dd
	return {"d": d, "g": g}


## Distance from p to the edge of the nearest road (rough, a few metres either way; 1e9 = far).
static func _road_dist(mask: Dictionary, p: Vector3) -> float:
	var g: Dictionary = mask.g
	var ii := int(round((p.x - g.x0) / g.res))
	var jj := int(round((p.z - g.z0) / g.res))
	if ii < 0 or jj < 0 or ii >= g.w or jj >= g.h:
		return 1e9
	return mask.d[jj * g.w + ii]


# ------------------------------------------------------------------ meshes
static func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	Toon.std(m, false)
	_mats[key] = m
	return m


static func _cone(st: SurfaceTool, base: Vector3, r: float, hgt: float, sides: int, col: Color, col_top: Color, cap: bool) -> void:
	var tip := base + Vector3(0, hgt, 0)
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var p0 := base + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := base + Vector3(cos(a1) * r, 0, sin(a1) * r)
		st.set_color(col)
		st.add_vertex(p0)
		st.set_color(col_top)
		st.add_vertex(tip)
		st.set_color(col)
		st.add_vertex(p1)
		if cap:
			st.set_color(col.darkened(0.35))
			st.add_vertex(p0)
			st.add_vertex(p1)
			st.add_vertex(base)


static func _cyl(st: SurfaceTool, base: Vector3, r: float, hgt: float, sides: int, col: Color) -> void:
	st.set_color(col)
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var p0 := base + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := base + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var u := Vector3(0, hgt, 0)
		st.add_vertex(p0)
		st.add_vertex(p1 + u)
		st.add_vertex(p1)
		st.add_vertex(p0)
		st.add_vertex(p0 + u)
		st.add_vertex(p1 + u)


static func _finish(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	return st.commit()


static var _meshes := {}
static func mesh(kind: String) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var bark := Color(0.32, 0.22, 0.15)
	var g0 := Color(0.13, 0.25, 0.12)
	var g1 := Color(0.2, 0.36, 0.17)
	match kind:
		"pine":
			# three tiers of branches on a short trunk, about 10 m tall at scale 1
			_cyl(st, Vector3(0, -0.4, 0), 0.26, 2.6, 5, bark)
			_cone(st, Vector3(0, 1.5, 0), 2.5, 3.9, 8, g0, g1, true)
			_cone(st, Vector3(0, 4.0, 0), 1.95, 3.4, 8, g0.lerp(g1, 0.3), g1, true)
			_cone(st, Vector3(0, 6.3, 0), 1.3, 3.6, 7, g0.lerp(g1, 0.5), g1.lightened(0.1), false)
		"pine_far":
			_cone(st, Vector3(0, 1.0, 0), 2.3, 8.9, 6, g0, g1, false)
		"birch":
			_cyl(st, Vector3(0, -0.4, 0), 0.17, 7.0, 6, Color(0.88, 0.86, 0.8))
			var y0 := Color(0.42, 0.55, 0.2)
			var y1 := Color(0.58, 0.66, 0.26)
			_cone(st, Vector3(0, 3.2, 0), 1.9, 2.2, 7, y0, y1, true)
			_cone(st, Vector3(0, 3.2, 0), 1.9, -0.9, 7, y0, y0.darkened(0.2), false)
			_cone(st, Vector3(0, 5.0, 0), 1.6, 2.8, 7, y0.lerp(y1, 0.4), y1, true)
		"birch_far":
			_cyl(st, Vector3(0, -0.4, 0), 0.2, 4.0, 3, Color(0.85, 0.84, 0.78))
			_cone(st, Vector3(0, 3.0, 0), 1.8, 4.6, 5, Color(0.42, 0.55, 0.2), Color(0.58, 0.66, 0.26), true)
		"snag":
			# a dead, bare pine standing among the live ones
			_cyl(st, Vector3(0, -0.4, 0), 0.22, 9.0, 5, Color(0.42, 0.38, 0.34))
			_cone(st, Vector3(0, 8.4, 0), 0.22, 1.4, 5, Color(0.42, 0.38, 0.34), Color(0.5, 0.46, 0.4), false)
		"log":
			_cyl(st, Vector3(0, 0, 0), 0.3, 1.0, 7, Color(0.5, 0.36, 0.22))
	var m := _finish(st)
	m.surface_set_material(0, _mat("veg"))
	_meshes[kind] = m
	return m


# ------------------------------------------------------------------ batches
## Trees in batches of nearby ones, each batch with its own centre so the view distance is
## measured from the trees and not from the world's middle. Up close a batch is 160 m of
## ground per kind of tree; the far cones of every kind share one batch per 480 m, so the whole
## forest out to the far hills costs a few dozen draws.
static func _batch(groups: Dictionary, key: String, xf: Transform3D, col: Color, cell := CELL) -> void:
	var c := Vector2i(floori(xf.origin.x / cell), floori(xf.origin.z / cell))
	var k := "%s|%d|%d" % [key, c.x, c.y]
	if not groups.has(k):
		groups[k] = {"kind": key, "xf": [], "col": []}
	groups[k].xf.append(xf)
	groups[k].col.append(col)


static func _flush(b, groups: Dictionary, q: int) -> void:
	var near_end: float = NEAR_END[q]
	for k in groups:
		var g: Dictionary = groups[k]
		var centre := Vector3()
		for x in g.xf:
			centre += (x as Transform3D).origin
		centre /= g.xf.size()
		var kind: String = g.kind
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh(kind)
		mm.instance_count = g.xf.size()
		for i in g.xf.size():
			mm.set_instance_transform(i, (g.xf[i] as Transform3D).translated(-centre))
			mm.set_instance_color(i, g.col[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = centre
		mmi.name = "Forest_%s" % kind
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		match kind:
			"pine", "birch", "snag":
				mmi.visibility_range_end = near_end
				if q >= 2 and kind != "snag":
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			"pine_far":
				# the cones take over just inside where the full trees stop (they overlap a little)
				mmi.visibility_range_begin = near_end - 30.0
				mmi.visibility_range_end = FAR_END[q]
			_:
				mmi.visibility_range_end = 400.0
		b.add_child(mmi)


# ------------------------------------------------------------------ the forest
static func _forest(b, rng: RandomNumberGenerator, mask: Dictionary, q: int, spots: Array) -> void:
	var g: Dictionary = mask.g
	var res: float = g.res
	var w: int = g.w
	var h: int = g.h
	var data: Array = g.data
	var groups := {}
	var dens: float = DENSITY[q]
	var made := 0
	for j in range(1, h - 1):
		for i in range(1, w - 1):
			var y: float = data[j * w + i]
			if y < -0.8:
				continue
			var rd: float = mask.d[j * w + i]
			var x: float = g.x0 + i * res
			var z: float = g.z0 + j * res
			# clearings and thick stands: a slow patchwork over the hills
			var slope := absf(data[j * w + i + 1] - data[j * w + i - 1]) + absf(data[(j + 1) * w + i] - data[(j - 1) * w + i])
			slope /= 2.0 * res
			# one forest the road was cut through (Dec 14; Jesse: "a track built in the middle of a
			# forest, not a forest built around a track"): as thick by the road as anywhere else,
			# thinning only in the clearings and on the steep ground. The strip next to the road is
			# the edge forest's (_edge_forest), from the pack's trees.
			if rd < 4.0:
				continue
			var want := 1.5 * canopy(x, z)
			want *= clampf(1.25 - slope * 0.6, 0.2, 1.0) * dens
			var cnt := int(want) + (1 if rng.randf() < want - int(want) else 0)
			for c in cnt:
				var p := Vector3(x + rng.randf_range(-res * 0.5, res * 0.5), 0, z + rng.randf_range(-res * 0.5, res * 0.5))
				var prd := _road_dist(mask, p)
				if prd < 4.0 or (prd < 26.0 and _beyond_bank(b, p) < EDGE_BAND - 0.5):
					continue
				var near_spot := false
				for s in spots:
					if (s.pos as Vector3).distance_to(p) < s.r + 6.0:
						near_spot = true
						break
				if near_spot:
					continue
				p.y = b.ground_h(p)
				if p.y < -0.8:
					continue
				var low := clampf((30.0 - p.y) / 30.0, 0.0, 1.0)   # birches in the low, damp ground
				var kind := "pine"
				var roll := rng.randf()
				if roll < 0.08 + 0.22 * low:
					kind = "birch"
				elif roll < 0.1 + 0.22 * low:
					kind = "snag"
				var sc := rng.randf_range(0.85, 1.75)
				if kind == "birch":
					sc = rng.randf_range(0.9, 1.4)
				var yaw := rng.randf() * TAU
				var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.05))
				var xf := Transform3D(lean * Basis(Vector3.UP, yaw).scaled(Vector3(sc * rng.randf_range(0.9, 1.1), sc, sc * rng.randf_range(0.9, 1.1))), p)
				var tint := Color(1, 1, 1).lerp(Color(0.82, 0.95, 0.9), rng.randf()) * rng.randf_range(0.82, 1.12)
				tint.a = 1.0
				_batch(groups, kind, xf, tint)
				if prd < SOLID_REACH:
					_trunks.append([p, {"pine": 0.26, "birch": 0.17, "snag": 0.22}[kind] * sc, {"pine": 2.6, "birch": 6.0, "snag": 8.0}[kind] * sc])
				if kind != "snag":
					var ft := tint * (Color(1.5, 1.35, 0.85) if kind == "birch" else Color(1, 1, 1))
					ft.a = 1.0
					_batch(groups, "pine_far", xf, ft, CELL * 3.0)
				made += 1
	_flush(b, groups, q)
	b.forest_count = made


# ------------------------------------------------------------------ rock, fences, boards
## Rock showing where the road is cut into the hill, and boulders out on the slopes.
static func _rocks(b, rng: RandomNumberGenerator, mask: Dictionary) -> void:
	var track = b.track
	var s: float = b._s0()
	while s < b._s1():
		var i: int = track.at_dist(s)
		s += rng.randf_range(5.0, 11.0)
		for side in [-1.0, 1.0]:
			var r: Vector3 = track.right[i] * side
			var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var off: float = wall + rng.randf_range(4.5, 9.0)
			var p: Vector3 = track.pts[i] + r * off
			var gy: float = b.ground_h(p)
			var rise: float = gy - track.pts[i].y
			if rise < 1.6 or rng.randf() < 0.35 or _road_dist(mask, p) < 4.0:
				continue
			# a cutting: grey rock bedded into the bank, bigger the higher the cut
			p.y = gy - rng.randf_range(0.6, 1.2)
			b.place("Rock_%d" % rng.randi_range(1, 3), p, Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)), clampf(rise * 0.55, 1.6, 4.2) * rng.randf_range(0.8, 1.2), false)
	# boulders and scrub scattered on the hillsides near the road
	for k in 520:
		var i: int = track.at_dist(rng.randf_range(b._s0(), b._s1()))
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
		var p: Vector3 = track.pts[i] + track.right[i] * side * (wall + rng.randf_range(6.0, 60.0))
		if _road_dist(mask, p) < 6.0:
			continue
		p.y = b.ground_h(p)
		if p.y < -0.8:
			continue
		if k % 3 == 0:
			b.place("Rock_%d" % rng.randi_range(1, 3), p - Vector3(0, 0.4, 0), Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(1.2, 3.2), false)
		else:
			b.place(["Bush_1", "Bush_2", "Plant_1", "Grass"][k % 4], p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(1.2, 2.2), false)


## Rocks right at the road's edge (Dec 14: "no ... rocks etc. The fun of rally is the risk"),
## mostly on the inside of the bends where cutting the corner is quickest: solid, so a wheel that
## clips one kicks the car, and one hit square stops it. Never on a jump, the bridge or the start.
static func _edge_rocks(b, rng: RandomNumberGenerator) -> void:
	var track = b.track
	var sr = b.stage_road
	if sr == null:
		return
	var names := ["Rock_1", "Rock_2", "Rock_3"]
	# Each rock as place() draws it at scale 1: its points, where its true foot centre sits
	# (the FBX is turned on its side, so the prop's own "base" is off to one side and half way
	# up), and its reach from that centre. Dec 14: the collider stood where the rock wasn't.
	var shape := {}
	for nm in names:
		var info: Dictionary = b._prop(nm)
		if info.is_empty():
			continue
		var mxf: Transform3D = info.xf
		var o: Vector3 = mxf.basis * info.base
		var pts := PackedVector3Array()
		var mn := Vector3(INF, INF, INF)
		var mx := -mn
		var mesh: Mesh = info.mesh
		for si in mesh.get_surface_count():
			for v in mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				var q: Vector3 = mxf.basis * v - o
				pts.append(q)
				mn = mn.min(q)
				mx = mx.max(q)
		var foot := Vector3((mn.x + mx.x) * 0.5, mn.y, (mn.z + mx.z) * 0.5)
		var reach := 0.1
		for i in pts.size():
			pts[i] -= foot
			reach = maxf(reach, Vector2(pts[i].x, pts[i].z).length())
		shape[nm] = {"foot": foot, "pts": pts, "reach": reach}
	if shape.is_empty():
		return
	names = shape.keys()
	var made := 0
	var s: float = b._s0() + 40.0
	while s < b._s1() - 40.0:
		var i: int = track.at_dist(s)
		var c: float = sr.cb[i]
		var tight: float = clampf(absf(c) * 30.0, 0.0, 1.0)
		s += lerpf(26.0, 9.0, tight) * rng.randf_range(0.7, 1.3)
		if sr.calm[i] < 1.0 or rng.randf() > 0.25 + 0.65 * tight:
			continue
		# the inside of the bend. Near a tight bend, the inside of that bend too, never the outside
		# of its exit where a car that runs wide has to go; well clear of bends, either side
		var side := 1.0 if c > 0.0 else -1.0
		if tight < 0.3:
			var cm := 0.0
			for o in range(-30, 31, 3):
				var cq: float = sr.cb[track.idx(i + o)]
				if absf(cq) > absf(cm):
					cm = cq
			if absf(cm) > 0.003:
				side = 1.0 if cm > 0.0 else -1.0
			elif rng.randf() < 0.5:
				side = -side
		var h: float = track.half[i]
		var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
		# a boulder knee to waist high, its near face a short step off the road edge
		var rad: float = rng.randf_range(0.6, 1.0)
		# right at the edge in the tight bends, where cutting the inside is the risk; a little
		# further off along the straights
		var gap: float = lerpf(1.0, 0.25, tight)
		var off: float = h + rad + rng.randf_range(gap, maxf(minf(gap + 0.7, wall - h - rad - 0.2), gap + 0.05))
		var p: Vector3 = track.pts[i] + track.right[i] * side * off
		if not b._strip_clear(p, i):
			continue
		var nm: String = names[rng.randi() % names.size()]
		var sh: Dictionary = shape[nm]
		var sc: float = rad / sh.reach
		p.y = track.pts[i].y + sr.height(float(i), side * h) - 0.3
		var facing := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		var z := facing.normalized() if facing.length() > 0.05 else Vector3.FORWARD
		var turn := Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z)
		# move the prop so the rock's own foot centre lands on p
		b.place(nm, p - turn * (sh.foot * sc), z, sc, false)
		# solid as drawn: _solid_props gives every rock its own hull
		made += 1
	b.edge_rocks = made


## A timber fence along the top of the bank wherever the ground falls away from the road.
static func _fences(b) -> void:
	var track = b.track
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.46, 0.34, 0.22)
	wood.roughness = 1.0
	Toon.std(wood, false)
	var box: ArrayMesh = b.box_mesh()
	for side in [-1.0, 1.0]:
		var run := 0
		var gap := 0
		var prev := Vector3.ZERO
		var k: int = track.b0
		while k < track.b1:
			var i: int = track.idx(k)
			k += 2
			var r: Vector3 = track.right[i] * side
			var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var bs: Vector2 = b.bank_shape(i, side)
			var face: float = bs.x
			var hb: float = bs.y
			var top: Vector3 = track.pts[i] + r * (wall + face + 0.45) + Vector3(0, hb, 0)
			var drop: float = track.pts[i].y - b.ground_h(track.pts[i] + r * (wall + 9.0))
			# only where the ground really falls away (Dec 14: long fences made it look like a park)
			if gap > 0:
				gap -= 1
				run = 0
				continue
			if drop < 7.0 or not b._strip_clear(top, i):
				run = 0
				continue
			if run > 24:   # short runs with gaps, so a drop reads as a rough edge, not a paddock
				gap = 30
				run = 0
				continue
			var fb := Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i])
			b._queue("fencepost", box, Transform3D(b._sb(fb, Vector3(0.14, 1.15, 0.14)), top + Vector3(0, 0.45, 0)), Color(), false, wood)
			if run > 0:
				var mid := (top + prev) * 0.5
				var seg := top - prev
				var len: float = seg.length()
				if len < 6.0:
					var z := seg.normalized()
					var x := Vector3.UP.cross(z).normalized()
					var yb := Basis(x, z.cross(x), z)
					for hgt in [0.55, 0.95]:
						b._queue("fencerail", box, Transform3D(b._sb(yb, Vector3(0.07, 0.12, len + 0.1)), mid + Vector3(0, hgt, 0)), Color(), false, wood)
			prev = top
			run += 1


## Black and yellow chevron boards round the outside of the hairpins and the tightest bends.
static func _chevrons(b) -> void:
	var track = b.track
	var mat: ShaderMaterial = b._shader_mat("""shader_type spatial;
render_mode cull_disabled;
void fragment(){
	vec2 uv = UV;
	float c = fract((uv.x * 3.0 + abs(uv.y - 0.5) * 2.2) );
	float on = step(0.5, c);
	float edge = step(0.06, uv.y) * step(uv.y, 0.94) * step(0.03, uv.x) * step(uv.x, 0.97);
	ALBEDO = mix(vec3(0.05), mix(vec3(0.05), vec3(0.98, 0.78, 0.05), on), edge);
	ROUGHNESS = 0.7;
}""")
	var post := StandardMaterial3D.new()
	post.albedo_color = Color(0.3, 0.3, 0.3)
	Toon.std(post, false)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var box: ArrayMesh = b.box_mesh()
	var i: int = track.b0
	while i < track.b1:
		var ii: int = track.idx(i)
		var c: float = track.curv[ii]
		if absf(c) < 1.0 / 32.0:
			i += 1
			continue
		# the outside of the bend, a little past its middle, three boards facing the way in
		var side := 1.0 if c > 0.0 else -1.0   # curv > 0 turns right: the outside is the left (-right)
		side = -side
		var j: int = i
		while j < track.b1 and absf(track.curv[track.idx(j)]) >= 1.0 / 40.0:
			j += 1
		var mid: int = track.idx((i + j) / 2)
		for n in [-2, 0, 2]:
			var a: int = track.idx(mid + n * 3)
			var r: Vector3 = track.right[a] * side
			var wall: float = track.wall_r[a] if side > 0 else track.wall_l[a]
			var p: Vector3 = track.pts[a] + r * (wall + 2.4)
			if not b._strip_clear(p, a):
				continue
			p.y = maxf(b.ground_h(p), track.pts[a].y)
			# facing back down the road toward the driver coming in
			var face: Vector3 = -track.fwd[track.idx(mid - 18)]
			var z := Vector3(face.x, 0, face.z).normalized()
			var x := Vector3.UP.cross(z).normalized()
			var flip := 1.0 if side * c < 0.0 else -1.0
			_clear.append(p)
			b._queue("chevron", quad, Transform3D(Basis(x * 1.3 * flip, Vector3.UP * 0.9, z), p + Vector3(0, 1.4, 0)), Color(), false, mat)
			b._queue("chevpost", box, Transform3D(b._sb(Basis(x, Vector3.UP, z), Vector3(0.08, 1.0, 0.08)), p + Vector3(0, 0.45, 0) - z * 0.05), Color(), false, post)
		i = j + 20


# ------------------------------------------------------------------ spectators
## Where the crowds gather on a stage: at the jumps, the hairpins and the timing points, on the
## higher side of the road where there is a view. Each is a centre, a radius and the side.
static func _spectator_points(track) -> Array:
	var out := []
	var cand := []
	for jmp in track.jumps:
		cand.append(int(jmp[0]))
	var i: int = track.b0
	while i < track.b1:
		var ii: int = track.idx(i)
		if absf(track.curv[ii]) > 1.0 / 22.0:
			var j: int = i
			while j < track.b1 and absf(track.curv[track.idx(j)]) > 1.0 / 22.0:
				j += 1
			cand.append(track.idx((i + j) / 2))
			i = j + 40
		else:
			i += 1
	for cp in track.cps:
		cand.append(int(cp))
	for a in cand:
		a = track.idx(a)
		if not track.live(a):
			continue
		var p: Vector3 = track.pts[a]
		var dup := false
		for o in out:
			if (o.pos as Vector3).distance_to(p) < 60.0:
				dup = true
		if dup:
			continue
		# the outside of a bend for a hairpin, otherwise the side the hill rises on
		var c: float = track.curv[a]
		var side := -1.0 if c > 0.0 else 1.0
		out.append({"i": a, "pos": p, "r": 34.0, "side": side})
	return out


static func _spectator_dressing(b, rng: RandomNumberGenerator, spots: Array) -> void:
	var track = b.track
	var tape := StandardMaterial3D.new()
	tape.albedo_color = Color(1, 1, 1)
	var stripes: ShaderMaterial = b._shader_mat("""shader_type spatial;
render_mode cull_disabled;
varying vec3 wp;
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment(){ float s = step(0.5, fract((wp.x + wp.z) * 1.6)); ALBEDO = mix(vec3(0.95), vec3(0.85, 0.08, 0.06), s); ROUGHNESS = 0.8; }""")
	var stake := StandardMaterial3D.new()
	stake.albedo_color = Color(0.4, 0.3, 0.2)
	Toon.std(stake, false)
	var box: ArrayMesh = b.box_mesh()
	for sp in spots:
		var a: int = sp.i
		for side in [-1.0, 1.0]:
			var prev := Vector3.ZERO
			var have := false
			for k in range(-14, 15, 2):
				var i: int = track.idx(a + k)
				var r: Vector3 = track.right[i] * side
				var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var p: Vector3 = track.pts[i] + r * (wall + 3.2)
				if not b._strip_clear(p, i):
					have = false
					continue
				p.y = maxf(b.ground_h(p), track.pts[i].y + 0.5)
				var top := p + Vector3(0, 0.95, 0)
				b._queue("stake", box, Transform3D(b._sb(Basis(), Vector3(0.06, 1.0, 0.06)), p + Vector3(0, 0.45, 0)), Color(), false, stake)
				if have and prev.distance_to(top) < 9.0:
					var z := (top - prev).normalized()
					var x := Vector3.UP.cross(z).normalized()
					b._queue("tape", box, Transform3D(Basis(x * 0.02, z.cross(x) * 0.08, z * prev.distance_to(top)), (top + prev) * 0.5), Color(), false, stripes)
				prev = top
				have = true
		# a tent and a flag or two up behind the crowd on the spectators' side
		var side2: float = sp.side
		var i2: int = track.idx(a + rng.randi_range(-6, 6))
		var wall2: float = track.wall_r[i2] if side2 > 0 else track.wall_l[i2]
		var tp: Vector3 = track.pts[i2] + track.right[i2] * side2 * (wall2 + 13.0)
		if b._strip_clear(tp, i2):
			tp.y = b.ground_h(tp)
			b.place("tent", tp, -track.right[i2] * side2, 2.2)
		var fp: Vector3 = track.pts[i2] + track.right[i2] * side2 * (wall2 + 7.0) + track.fwd[i2] * 9.0
		if b._strip_clear(fp, i2):
			fp.y = b.ground_h(fp)
			b.place(["flagRed", "flagGreen", "bannerTowerRed"][rng.randi() % 3], fp, -track.right[i2] * side2, 2.0, false)


## Log piles by the road at the sawmill.
static func _sawmill(b, rng: RandomNumberGenerator) -> void:
	var track = b.track
	var at := -1.0
	for m in track.marks:
		if str(m.get("type", "")) == "sawmill":
			at = float(m.s)
	if at < 0.0:
		return
	var groups := {}
	for pile in 6:
		var i: int = track.at_dist(at + pile * 45.0 + rng.randf_range(-8, 8))
		var side := 1.0 if pile % 2 == 0 else -1.0
		var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
		var c: Vector3 = track.pts[i] + track.right[i] * side * (wall + 7.0)
		if not b._strip_clear(c, i):
			continue
		c.y = b.ground_h(c)
		_clear.append(c)
		var f: Vector3 = track.fwd[i]
		var along := Basis(f.cross(Vector3.UP).normalized(), Vector3.UP, f)
		# logs lying along the road, stacked in a pyramid
		var lb := Basis(along.x, -along.z, along.y)   # cylinder axis (local y) laid along the road
		var rows := 4
		for row in rows:
			for k in rows - row + 2:
				var p := c + along.x * ((k - (rows - row + 1) * 0.5) * 0.62) + Vector3(0, 0.3 + row * 0.54, 0) - f * 4.0
				_batch(groups, "log", Transform3D(lb.scaled(Vector3(1.0, 8.0, 1.0)), p), Color(1, 1, 1).darkened(rng.randf_range(0.0, 0.25)))
	_flush(b, groups, clampi(b.quality, 0, 2))


# ------------------------------------------------------------------ the edge forest (Dec 14)
## How thick the forest stands at (x, z), 0..1: full forest with slow clearings, thickets and thinner
## stands across the hills. The road is cut through it; nothing here knows where the road is.
static func canopy(x: float, z: float) -> float:
	var open := 0.5 + 0.5 * sin(x * 0.0093 + sin(z * 0.0061) * 2.3) * sin(z * 0.0117 - x * 0.0042 + 1.3)
	var f := 1.0 - smoothstep(0.74, 0.92, open) * 0.85
	f *= 0.7 + 0.3 * (0.5 + 0.5 * sin(x * 0.037 + z * 0.029 + sin(x * 0.011) * 3.0))
	return f


## Metres past the crest of the bank of the nearest road (negative: on the road, verge or bank).
static func _beyond_bank(b, p: Vector3) -> float:
	var track = b.track
	var i: int = track.nearest(p, 4)
	var lat: float = (p - track.pts[i]).dot(track.right[i])
	var side := 1.0 if lat > 0.0 else -1.0
	var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
	return absf(lat) - w - b.bank_shape(i, side).x - 0.9


static var _stage_meshes := {}
static var _reach := {}
static func stage_mesh(kind: String) -> Mesh:
	if _stage_meshes.has(kind):
		return _stage_meshes[kind]
	var m: ArrayMesh = (load("res://assets/props/stage/%s.res" % kind) as ArrayMesh).duplicate()
	if not _mats.has("pack"):
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 1.0
		Toon.std(mat, false)
		_mats["pack"] = mat
	m.surface_set_material(0, _mats["pack"])
	_stage_meshes[kind] = m
	return m


## How far the lowest 3.5 m of a piece at scale s reaches out from its trunk: low branches that
## must not hang out over the verge where a car drives.
static func _low_reach(kind: String, s: float) -> float:
	if not _reach.has(kind):
		# the widest the piece reaches below each tenth of its height
		var m := stage_mesh(kind)
		var top: float = maxf(m.get_aabb().end.y, 0.1)
		var prof := PackedFloat32Array()
		prof.resize(11)
		prof.fill(0.0)
		for v in m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var k := clampi(int(ceil(v.y / top * 10.0)), 0, 10)
			prof[k] = maxf(prof[k], Vector2(v.x, v.z).length())
		for k in range(1, 11):
			prof[k] = maxf(prof[k], prof[k - 1])
		_reach[kind] = [top, prof]
	var top2: float = _reach[kind][0]
	var k2 := clampi(int(3.5 / s / top2 * 10.0), 0, 10)
	return _reach[kind][1][k2] * s


static func _edge_ok(b, p: Vector3, spots: Array, start_end: Array) -> bool:
	for sp in spots:
		if (sp.pos as Vector3).distance_to(p) < sp.r * 0.45:
			return false
	for c in _clear:
		if (c as Vector3).distance_to(p) < 4.5:
			return false
	for e in start_end:
		if (e as Vector3).distance_to(p) < 22.0:
			return false
	return true


## The forest right beside the stage: trees from the crest of the bank back into the woods at no
## set distance, as thick as the forest is there, the nearest ones leaning in over the verge; ferns,
## bushes, mossy rocks and stumps on the bank and among the trees; fallen logs; and tufts of grass
## along the verge. Nothing stands in a row.
static func _edge_forest(b, rng: RandomNumberGenerator, q: int, spots: Array) -> void:
	var track = b.track
	var dens: float = EDGE_DENS[q]
	var trees := {}
	var under := {}
	var taken := {}   # 2 m cells holding a trunk
	var start_end := [track.pts[track.idx(track.b0)], track.pts[track.idx(track.b1 - 1)]]
	var made := 0
	var s: float = b._s0()
	var s1: float = b._s1()
	while s < s1:
		var i: int = track.at_dist(s)
		var f: Vector3 = track.fwd[i]
		for side in [-1.0, 1.0]:
			var r: Vector3 = track.right[i] * side
			var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var h: float = track.half[i]
			var bs: Vector2 = b.bank_shape(i, side)
			var crest: float = w + bs.x + 0.9
			var base: Vector3 = track.pts[i] + f * rng.randf_range(-0.5, 0.5)
			# trees: about one per 30 square metres of full forest
			var c0: Vector3 = base + r * (crest + 4.0)
			var cv: float = maxf(canopy(c0.x, c0.z), 0.6)   # the woods close in at the road even in a clearing
			if rng.randf() < EDGE_BAND / 30.0 * cv * dens:
				var u := rng.randf()
				var off: float = crest + 0.4 + EDGE_BAND * pow(u, 1.2)
				var roll := rng.randf()
				var kind: String = EDGE_TREES[0][0]
				var sc := 1.0
				var acc := 0.0
				for t in EDGE_TREES:
					acc += t[1]
					if roll < acc:
						kind = t[0]
						sc = rng.randf_range(t[2], t[3])
						break
				# young trees among the old
				if rng.randf() < 0.22 and kind.begins_with("Pine"):
					sc *= rng.randf_range(0.4, 0.65)
				# the lowest branches stay over the bank, not over the verge
				var reach := _low_reach(kind, sc)
				if off - reach < w + 0.6:
					off = w + 0.6 + reach
				var p: Vector3 = base + r * off
				var key := Vector2i(floori(p.x / 2.2), floori(p.z / 2.2))
				if not taken.has(key) and b._strip_clear(p, i) and _beyond_bank(b, p) > 0.2 and _edge_ok(b, p, spots, start_end):
					taken[key] = true
					var ii: int = track.nearest(p, 4)
					var lat: float = (p - track.pts[ii]).dot(track.right[ii])
					p.y = b.stage_side_y(ii, signf(lat), absf(lat)) - 0.15
					# the nearest trees lean a little out over the road, the rest any way
					var lean_dir: Vector3 = -r if off - crest < 3.0 else Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
					var lean_ax: Vector3 = Vector3.UP.cross(lean_dir).normalized()
					var lean := Basis(lean_ax, rng.randf_range(0.0, 0.1 if off - crest < 3.0 else 0.05))
					var xf := Transform3D(lean * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.12), sc)), p)
					var tint := Color(1, 1, 1).lerp(Color(0.86, 0.96, 0.88), rng.randf()) * rng.randf_range(0.85, 1.1)
					tint.a = 1.0
					_batch(trees, kind, xf, tint, EDGE_CELL)
					_trunks.append([p, (0.07 if kind.begins_with("Birch") else 0.09) * sc, 0.6 * sc])
					made += 1
			# undergrowth on the bank and among the trees
			if rng.randf() < 0.3 * dens:
				var off2: float = w + 0.4 + (crest - w + EDGE_BAND) * pow(rng.randf(), 1.4)
				var p2: Vector3 = base + r * off2
				if b._strip_clear(p2, i) and _edge_ok(b, p2, spots, start_end):
					p2.y = b.stage_side_y(i, side, off2) - 0.05
					var pick := rng.randf()
					var kind2 := "clump_fern"
					if pick < 0.22:
						kind2 = "clump_bush"
					elif pick < 0.38:
						kind2 = "clump_rocks"
					elif pick < 0.48:
						kind2 = "clump_stump"
					elif pick < 0.62:
						kind2 = "clump_tuft"
					var s2 := rng.randf_range(0.8, 1.5)
					_batch(under, kind2, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s2), p2), Color(1, 1, 1) * rng.randf_range(0.85, 1.1), EDGE_CELL * 0.5)
			# grass along the verge, thicker toward the bank
			if rng.randf() < 0.14 * dens and w - h > 1.4:
				var off3: float = lerpf(h + 1.0, w - 0.1, sqrt(rng.randf()))
				var p3: Vector3 = base + r * off3
				if b._strip_clear(p3, i):
					p3.y = b.stage_side_y(i, side, off3) - 0.05
					var s3 := rng.randf_range(0.5, 0.85)
					_batch(under, "clump_tuft", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s3, s3 * rng.randf_range(0.8, 1.2), s3)), p3), Color(1, 1, 1) * rng.randf_range(0.85, 1.1), EDGE_CELL * 0.5)
			# a fallen tree now and then, lying where it came down
			if rng.randf() < 0.025 * dens:
				var off4: float = crest + rng.randf_range(0.5, EDGE_BAND)
				var p4: Vector3 = base + r * off4
				if b._strip_clear(p4, i) and _beyond_bank(b, p4) > 0.0 and _edge_ok(b, p4, spots, start_end):
					p4.y = b.stage_side_y(i, side, off4) - 0.1
					var yaw := atan2(f.x, f.z) + (rng.randf_range(-0.4, 0.4) if rng.randf() < 0.5 else rng.randf() * TAU)
					var ls := rng.randf_range(1.3, 2.2)
					var tilt := Basis(Vector3(f.z, 0, -f.x).normalized(), rng.randf_range(-0.08, 0.08))
					_batch(under, "WoodLog_Moss", Transform3D(tilt * Basis(Vector3.UP, yaw).scaled(Vector3(ls * 0.9, ls * 0.9, ls)), p4), Color(1, 1, 1) * rng.randf_range(0.85, 1.05), EDGE_CELL * 0.5)
		s += 1.0
	# trees: full detail near, the simplified copy beyond (same batches, so never both)
	var near: float = EDGE_NEAR[q]
	for k in trees:
		var g: Dictionary = trees[k]
		if near > 0.0:
			_flush_one(b, g, stage_mesh(g.kind), 0.0, near, q >= 2, "Edge_%s" % g.kind)
		_flush_one(b, g, stage_mesh(g.kind + "_lo"), near, EDGE_END[q], q >= 2, "Edge_%s_lo" % g.kind)
	for k in under:
		var g: Dictionary = under[k]
		_flush_one(b, g, stage_mesh(g.kind + "_lo"), 0.0, FLOOR_END[q], false, "Floor_%s" % g.kind)
	b.edge_trees = made


static func _flush_one(b, g: Dictionary, m: Mesh, begin: float, end: float, shadow: bool, nm: String) -> void:
	var centre := Vector3()
	for x in g.xf:
		centre += (x as Transform3D).origin
	centre /= g.xf.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = m
	mm.instance_count = g.xf.size()
	for i in g.xf.size():
		mm.set_instance_transform(i, (g.xf[i] as Transform3D).translated(-centre))
		mm.set_instance_color(i, g.col[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = centre
	mmi.name = nm
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_begin = begin
	mmi.visibility_range_end = end
	b.add_child(mmi)
	if b.keep_groups:
		b.kept_edge.append([nm, g.xf.size()])


## The forest floor: where the trees stand thick the ground under them is needles, moss and shade,
## and grass grows only in the clearings (a texture of the forest's thickness for the ground shader).
static func _canopy_floor(b, mask: Dictionary) -> void:
	var g: Dictionary = mask.g
	var img := Image.create(g.w, g.h, false, Image.FORMAT_L8)
	for j in g.h:
		for i in g.w:
			var x: float = g.x0 + i * g.res
			var z: float = g.z0 + j * g.res
			img.set_pixel(i, j, Color(canopy(x, z), 0, 0))
	var tex := ImageTexture.create_from_image(img)
	var rect := Vector4(g.x0 - g.res * 0.5, g.z0 - g.res * 0.5, 1.0 / (g.w * g.res), 1.0 / (g.h * g.res))
	for m in [b.mats.ground, b.mats.bank]:
		m.set_shader_parameter("canopy_tex", tex)
		m.set_shader_parameter("canopy_rect", rect)
		m.set_shader_parameter("has_canopy", 1.0)


## Everything solid off a stage road (Dec 14; Jesse: "remove the invisible walls altogether ...
## Part of the thrill of rally is have high speed wrecks and tumbles"): a car that leaves the
## road meets the trees and rocks it can see. Each trunk is an upright cylinder and each rock
## the hull of its own drawn mesh, out to SOLID_REACH from any road, in one body per 64 m cell.
## Layer 2 only: the body hits them, the wheels (layer 1) never climb onto them.
static func _solid_props(b, mask: Dictionary) -> void:
	var cells := {}
	var made := 0
	for t in _trunks:
		var foot: Vector3 = t[0]
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(float(t[1]), 0.1)
		cyl.height = maxf(float(t[2]), 1.5) + 1.0
		var cs := CollisionShape3D.new()
		cs.shape = cyl
		cs.position = foot + Vector3(0, cyl.height * 0.5 - 0.5, 0)
		_solid_body(b, cells, foot).add_child(cs)
		made += 1
	var rocks := 0
	var hulls := {}
	for k in b._mm_groups:
		if not (k as String).begins_with("Rock_"):
			continue
		var g: Dictionary = b._mm_groups[k]
		var mesh: Mesh = g.mesh
		if not hulls.has(mesh):
			var pts := PackedVector3Array()
			for si in mesh.get_surface_count():
				pts.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
			hulls[mesh] = pts
		for xf in g.xf:
			var c: Vector3 = (xf as Transform3D).origin
			if _road_dist(mask, c) > SOLID_REACH:
				continue
			var local := PackedVector3Array()
			var ctr := Vector3.ZERO
			for v in hulls[mesh]:
				var w: Vector3 = (xf as Transform3D) * v
				local.append(w)
				ctr += w
			ctr /= maxf(local.size(), 1)
			for i in local.size():
				local[i] -= ctr
			var cvx := ConvexPolygonShape3D.new()
			cvx.points = local
			var cs := CollisionShape3D.new()
			cs.shape = cvx
			cs.position = ctr
			_solid_body(b, cells, ctr).add_child(cs)
			rocks += 1
	b.solid_trunks = made
	b.solid_rocks = rocks


static func _solid_body(b, cells: Dictionary, p: Vector3) -> StaticBody3D:
	var key := Vector2i(floori(p.x / SOLID_CELL), floori(p.z / SOLID_CELL))
	if not cells.has(key):
		var body: StaticBody3D = b._static_body(0)
		body.name = "StageSolid"
		body.collision_layer = 2
		cells[key] = body
	return cells[key]
