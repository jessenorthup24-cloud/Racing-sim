extends Node3D
## Stunt Park (build 117, Jesse: "a test drive course called Stunt Park ... ramps and platforms. A
## mega ramp and an Only Up style ramp and platform course"). A free drive lot with nothing at
## stake, reached from the Garage. data/tracks/stuntpark.json is only the shell: a perimeter road
## round an open lot (track_builder.gd leaves out the barrier on its inside). Everything in the lot
## is built here:
##   - the Mega Ramp: a long access ramp up to a deck 30 m up, a steep roll-in, a kicker, a 20 m
##     gap and a long landing back down to the lot;
##   - the Only Up climb: a spiral of floating round platforms joined by ramps of different kinds
##     (wide, narrow, split, steep, jumps over gaps), 18 steps and about 55 m up, with checkpoint
##     flags every few steps. Fall off and you land wherever you land; Reset takes you back to the
##     last flag you touched;
##   - three jump lanes (small, medium, big kickers with landings), a row of table tops, and a
##     raised plaza with a second tier and a drop-off jump.
## All of it is one mesh with vertex colours (one draw call) and one collision shape, so it costs
## the phone very little. The HUD shows the air time and distance of each jump and the climb.

const Toon := preload("res://scripts/toon.gd")
const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")

const PAD := Color(0.47, 0.47, 0.49)
const CONC := Color(0.64, 0.63, 0.61)
const STEEL := Color(0.3, 0.32, 0.36)
const ORANGE := Color(0.96, 0.46, 0.08)
const WHITE := Color(0.93, 0.93, 0.92)
const YELLOW := Color(0.98, 0.8, 0.1)
const DARK := Color(0.12, 0.12, 0.14)
const RED := Color(0.86, 0.16, 0.16)
const BLUE := Color(0.16, 0.42, 0.86)
const TEAL := Color(0.1, 0.62, 0.6)
const GREEN := Color(0.2, 0.75, 0.35)
const GOLDC := Color(0.98, 0.76, 0.18)

## The climb: tower centre, radius, and the connector kinds in order (one per step up).
const CLIMB_C := Vector3(100, 0, -140)
const CLIMB_R := 52.0
const CLIMB_A0 := 114.0   # degrees round from +x toward +z: the base faces the start pad
const STEPS := ["ramp", "ramp", "narrow", "ramp", "jump", "ramp", "split", "steep", "jump",
		"narrow", "ramp", "beam", "jump", "steep", "split", "narrow", "jump", "beam"]
## Rises are kept gentle enough for the slowest car in the game to make every step (tested in a D class).
const RISE := {"ramp": 3.5, "narrow": 3.0, "jump": 2.0, "steep": 5.0, "split": 3.0, "beam": 2.0}
const CHECKPOINTS := [4, 8, 12, 16]

var race
var track
var player
var start_xf := Transform3D()
var mega_xf := Transform3D()

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _faces := PackedVector3Array()

## Climb platforms: {"p": centre of the top, "r": radius, "h": height, "out": direction on}
var plats: Array = []
var cp := 0               # last checkpoint platform touched (0 = the base)
var on_plat := -1
var top_plat := 0         # highest platform stood on this climb
var best_h := 0.0
var climb_t0 := -1.0
var best_climb := 0.0
var _flags := {}          # platform index -> flag material

# airtime
var _air := false
var _air_t := 0.0
var _air_p := Vector3.ZERO
var _air_top := 0.0
var _ground_t := 0.0
var best_air := 0.0
var best_dist := 0.0

var _test := ""           # test hook APEX_STUNT=mega|climb|jumps: drives the car by script and logs
var _tk := 0
var _tt := 0.0
var _tline := [Vector3.ZERO, Vector3.FORWARD]
var _tlog: Array = []
var _tmax := Vector3.ZERO

var _panel: PanelContainer
var _air_l: Label
var _climb_l: Label
var _head_l: Label


func build(r) -> void:
	race = r
	track = r.track
	_pad()
	_mega()
	_climb()
	_jumps()
	_plaza()
	_commit()
	_signs()
	start_xf = _pose(Vector3(0, 0, 80), Vector3(0, 0, -1))
	mega_xf = _pose(Vector3(-112, 30.0, -264), Vector3(0, 0, 1))   # on the deck, lined up with the roll-in
	_test = OS.get_environment("APEX_STUNT")
	if _test == "view":
		_tk = -1


## A car on the ground at p, nose along f.
func _pose(p: Vector3, f: Vector3, lift := 0.45) -> Transform3D:
	f = Vector3(f.x, 0, f.z).normalized()
	var rgt := f.cross(Vector3.UP).normalized()
	return Transform3D(Basis(rgt, Vector3.UP, -f), p + Vector3.UP * lift)


# ------------------------------------------------------------------ geometry
func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color, collide := true) -> void:
	var nrm := (b - a).cross(c - a)
	if nrm.length_squared() < 1e-10:
		return
	nrm = nrm.normalized()
	for p in [a, b, c]:
		_v.append(p)
		_n.append(nrm)
		_c.append(col)
	if collide:
		_faces.append_array([a, b, c])


## A quad a-b-c-d; its normal is turned to face `out` (the side it is seen from).
func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out: Vector3, collide := true) -> void:
	var nrm := (b - a).cross(d - a)
	if nrm.dot(out) < 0.0:
		_tri(a, d, c, col, collide)
		_tri(a, c, b, col, collide)
	else:
		_tri(a, b, c, col, collide)
		_tri(a, c, d, col, collide)


## A box: centre, size, turned `yaw` radians about up.
func _box(c: Vector3, s: Vector3, yaw: float, top: Color, side: Color, collide := true) -> void:
	var b := Basis(Vector3.UP, yaw)
	var h := s * 0.5
	var pts: Array = []
	for k in 8:
		var o := Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1))
		pts.append(c + b * o)
	# faces by corner bits: x (1), y (2), z (4)
	_quad(pts[2], pts[3], pts[7], pts[6], top, b.y, collide)      # top
	_quad(pts[0], pts[1], pts[5], pts[4], side.darkened(0.3), -b.y, collide)
	_quad(pts[1], pts[3], pts[7], pts[5], side, b.x, collide)
	_quad(pts[0], pts[2], pts[6], pts[4], side, -b.x, collide)
	_quad(pts[4], pts[5], pts[7], pts[6], side, b.z, collide)
	_quad(pts[0], pts[1], pts[3], pts[2], side, -b.z, collide)


## A smooth profile (s, h) through control points, sampled about every `step` metres
## (Catmull-Rom; the first and last points are kept exactly).
func _smooth(prof: Array, step := 1.5) -> Array:
	var out: Array = []
	var n := prof.size()
	for k in n - 1:
		var p0: Vector2 = prof[maxi(k - 1, 0)]
		var p1: Vector2 = prof[k]
		var p2: Vector2 = prof[k + 1]
		var p3: Vector2 = prof[mini(k + 2, n - 1)]
		var m := maxi(1, int(ceil((p2.x - p1.x) / step)))
		for j in m:
			var t := float(j) / m
			var t2 := t * t
			var t3 := t2 * t
			var h := 0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * t + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3)
			out.append(Vector2(lerpf(p1.x, p2.x, t), h))
	out.append(prof[n - 1])
	return out


## A driving strip along a profile: o is the point at s = 0 on the ground, d the heading.
## solid: filled down to the ground; otherwise a deck on steel legs. rails: low walls both sides.
## stripe: edge lines in that colour (none if alpha 0). lip: a yellow and black band at the end.
func _strip(o: Vector3, d: Vector3, w: float, prof: Array, top: Color, side: Color, solid: bool,
		rails := false, stripe := WHITE, lip := false, legs := true) -> void:
	d = Vector3(d.x, 0, d.z).normalized()
	var rt := d.cross(Vector3.UP).normalized()
	var hw := w * 0.5
	var sw := minf(0.45, w * 0.08)
	var th := 0.7
	var pts := _smooth(prof)
	var last_leg := -100.0
	for k in pts.size() - 1:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[k + 1]
		var ca := o + d * a.x + Vector3.UP * a.y
		var cb := o + d * b.x + Vector3.UP * b.y
		var up := (cb - ca).cross(rt).normalized()
		if up.y < 0.0:
			up = -up
		# top in three lanes: edge stripe, middle, edge stripe
		var lanes := [[-hw, -hw + sw, stripe], [-hw + sw, hw - sw, top], [hw - sw, hw, stripe]] if stripe.a > 0.0 else [[-hw, hw, top]]
		for ln in lanes:
			_quad(ca + rt * ln[0], ca + rt * ln[1], cb + rt * ln[1], cb + rt * ln[0], ln[2], up)
		# sides
		for sd: float in [-1.0, 1.0]:
			var ea := ca + rt * hw * sd
			var eb := cb + rt * hw * sd
			var ba := Vector3(ea.x, 0.0, ea.z) if solid else ea - up * th
			var bb := Vector3(eb.x, 0.0, eb.z) if solid else eb - up * th
			if solid and a.y < 0.02 and b.y < 0.02:
				continue
			_quad(ea, eb, bb, ba, side, rt * sd)
			if rails:
				var ra := ea + Vector3.UP * 1.0
				var rb := eb + Vector3.UP * 1.0
				var ia := ea - rt * sd * 0.35
				var ib := eb - rt * sd * 0.35
				_quad(ia, ib, rb - rt * sd * 0.35, ra - rt * sd * 0.35, WHITE if (int(a.x / 4.0) % 2 == 0) else RED, -rt * sd)
				_quad(ra - rt * sd * 0.35, rb - rt * sd * 0.35, rb, ra, DARK, Vector3.UP)
				_quad(ea, eb, rb, ra, side, rt * sd)
		if not solid:
			var ua := ca - up * th
			var ub := cb - up * th
			_quad(ua - rt * hw, ua + rt * hw, ub + rt * hw, ub - rt * hw, STEEL, -up)
			if legs and a.x - last_leg >= 12.0 and a.y > 1.5:
				last_leg = a.x
				for sd: float in [-0.8, 0.8]:
					var lp := ca + rt * hw * sd
					_box(Vector3(lp.x, (lp.y - th) * 0.5, lp.z), Vector3(0.6, lp.y - th, 0.6), atan2(d.x, d.z), STEEL, STEEL)
	# end faces
	for e in [0, pts.size() - 1]:
		var p: Vector2 = pts[e]
		var c := o + d * p.x + Vector3.UP * p.y
		if p.y < 0.05:
			continue
		var bot := Vector3(c.x, 0.0, c.z) if solid else c - Vector3.UP * th
		var f := -d if e == 0 else d
		_quad(c - rt * hw, c + rt * hw, bot + rt * hw, bot - rt * hw, side, f)
	if lip:
		var p: Vector2 = pts[pts.size() - 1]
		var q: Vector2 = pts[pts.size() - 2]
		var c := o + d * p.x + Vector3.UP * p.y
		var cq := o + d * q.x + Vector3.UP * q.y
		var dir := (c - cq).normalized()
		var up := dir.cross(rt).normalized()
		if up.y < 0.0:
			up = -up
		var n := 8
		for j in n:
			var x0 := -hw + w * float(j) / n
			var x1 := -hw + w * float(j + 1) / n
			var a := c - dir * 0.9 + up * 0.02
			var b := c + up * 0.02
			_quad(a + rt * x0, a + rt * x1, b + rt * x1, b + rt * x0, YELLOW if j % 2 == 0 else DARK, up, false)


## A round floating platform: top at p.y, `r` across half, `t` thick.
func _disk(p: Vector3, r: float, top: Color, side: Color, t := 1.4, rim := WHITE) -> void:
	var seg := 20
	var ri := r - 0.6
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var e0 := Vector3(cos(a0), 0, sin(a0))
		var e1 := Vector3(cos(a1), 0, sin(a1))
		_tri(p, p + e1 * ri, p + e0 * ri, top)
		_quad(p + e0 * ri, p + e1 * ri, p + e1 * r, p + e0 * r, rim, Vector3.UP)
		_quad(p + e0 * r, p + e1 * r, p + e1 * r - Vector3.UP * t, p + e0 * r - Vector3.UP * t, side, e0 + e1)
		# a tapered underside, like a floating island
		var bot := p - Vector3.UP * (t + r * 0.45)
		_tri(p + e0 * r - Vector3.UP * t, p + e1 * r - Vector3.UP * t, bot, side.darkened(0.35))


## Every triangle so far into one mesh and one collision shape.
func _commit() -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_COLOR] = _c
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	Toon.std(mat, false)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "StuntParkMesh"
	mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "StuntParkBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", 0)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.6
	pm.bounce = 0.05
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(_faces)
	cs.shape = sh
	body.add_child(cs)
	add_child(body)
	if race and race.autopilot:
		print("STUNTPARK %d triangles, %d collision faces, %d climb platforms" % [_v.size() / 3, _faces.size() / 3, plats.size()])


# ------------------------------------------------------------------ the lot
## The paved infield: a fan from the middle to the perimeter road's centre line, just under the road.
func _pad() -> void:
	var cen := Vector3.ZERO
	for p in track.pts:
		cen += p
	cen /= float(track.pts.size())
	cen.y = -0.03
	var n: int = track.n
	for i in range(0, n, 2):
		var a: Vector3 = track.pts[i]
		var b: Vector3 = track.pts[(i + 2) % n]
		_tri(cen, Vector3(a.x, -0.03, a.z), Vector3(b.x, -0.03, b.z), PAD)
	# painted markings: the start box and lane lines toward each area (look only)
	_paint_rect(Vector3(0, 0, 80), Vector2(10, 16), 0.0, WHITE)
	_paint_rect(Vector3(0, 0, 80), Vector2(9.4, 15.4), 0.0, PAD.lightened(0.08))


func _paint_rect(c: Vector3, s: Vector2, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	var y := Vector3.UP * 0.01
	var hx := b.x * s.x * 0.5
	var hz := b.z * s.y * 0.5
	_quad(c - hx - hz + y, c + hx - hz + y, c + hx + hz + y, c - hx + hz + y, col, Vector3.UP, false)


# ------------------------------------------------------------------ mega ramp
func _mega() -> void:
	var x := -112.0
	# access ramp: up the west side heading north, from the lot to the deck 30 m up
	_strip(Vector3(-150, 0, 40), Vector3(0, 0, -1), 12.0,
		[Vector2(0, 0), Vector2(20, 0.6), Vector2(40, 2.2), Vector2(250, 28.0), Vector2(272, 29.7), Vector2(290, 30.0)],
		CONC.lightened(0.15), CONC, true, true, YELLOW)
	# the deck: 66 x 42 m, rails all round except the two openings
	var dy := 30.0
	_box(Vector3(-129, dy - 0.5, -271), Vector3(66, 1.0, 42), 0.0, ORANGE.lightened(0.25), STEEL)
	for lx in [-156.0, -102.0]:
		for lz in [-286.0, -256.0]:
			_box(Vector3(lx, (dy - 1.0) * 0.5, lz), Vector3(2.0, dy - 1.0, 2.0), 0.0, STEEL, STEEL)
	var rail := func(a: Vector3, b: Vector3):
		var m := (a + b) * 0.5
		var l := a.distance_to(b)
		_box(m + Vector3.UP * 0.55, Vector3(0.6, 1.1, l) if absf(a.x - b.x) < 0.1 else Vector3(l, 1.1, 0.6), 0.0, DARK, WHITE)
	rail.call(Vector3(-162, dy, -292), Vector3(-96, dy, -292))      # north
	rail.call(Vector3(-162, dy, -292), Vector3(-162, dy, -250))     # west
	rail.call(Vector3(-96, dy, -292), Vector3(-96, dy, -250))       # east
	rail.call(Vector3(-162, dy, -250), Vector3(-156, dy, -250))     # south, between the openings
	rail.call(Vector3(-144, dy, -250), Vector3(-119, dy, -250))
	rail.call(Vector3(-105, dy, -250), Vector3(-96, dy, -250))
	# roll-in, run-up and kicker, heading south off the deck
	_strip(Vector3(x, 0, -250), Vector3(0, 0, 1), 14.0,
		[Vector2(0, 30.0), Vector2(6, 29.6), Vector2(14, 27.8), Vector2(24, 24.0), Vector2(34, 19.0), Vector2(44, 13.5),
		Vector2(52, 10.0), Vector2(60, 8.4), Vector2(68, 8.0), Vector2(86, 8.0)],
		ORANGE, STEEL, false, true, WHITE)
	_strip(Vector3(x, 0, -250), Vector3(0, 0, 1), 14.0,
		[Vector2(86, 8.0), Vector2(90, 8.15), Vector2(94, 8.9), Vector2(98, 10.3), Vector2(101, 11.5), Vector2(103, 12.3)],
		ORANGE, STEEL, false, false, WHITE, true)
	# the gap (20 m), then the landing: long and convex, back down to the lot
	_strip(Vector3(x, 0, -250), Vector3(0, 0, 1), 18.0,
		[Vector2(123, 12.6), Vector2(133, 12.3), Vector2(148, 11.0), Vector2(163, 8.6), Vector2(178, 5.7),
		Vector2(193, 3.0), Vector2(208, 1.0), Vector2(220, 0.1), Vector2(226, 0.0)],
		ORANGE, CONC, true, false, WHITE)
	# gap markers on the lot
	_paint_rect(Vector3(x, 0, -250 + 113), Vector2(14, 20), 0.0, DARK)
	_paint_rect(Vector3(x, 0, -250 + 113), Vector2(13, 19), 0.0, YELLOW.darkened(0.2))


# ------------------------------------------------------------------ the Only Up climb
func _climb() -> void:
	var a := deg_to_rad(CLIMB_A0)
	var h := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 113
	var n := STEPS.size()
	for k in n + 1:
		var rr := CLIMB_R + (rng.randf_range(-4.0, 4.0) if k > 0 and k < n else 0.0)
		var p := CLIMB_C + Vector3(cos(a), 0, sin(a)) * rr + Vector3.UP * h
		var rad := 7.5
		if k == 0:
			rad = 11.0
		elif k == n:
			rad = 11.0
		elif k in CHECKPOINTS:
			rad = 9.0
		plats.append({"p": p, "r": rad, "h": h})
		if k < n:
			h += RISE[STEPS[k]]
			a += deg_to_rad(45.0)
	# the column the climb winds round
	var top_h: float = plats[n].h
	var col_h := top_h + 14.0
	for k in 12:
		var a0 := TAU * k / 12
		var a1 := TAU * (k + 1) / 12
		var r := 7.0
		var e0 := Vector3(cos(a0), 0, sin(a0)) * r + CLIMB_C
		var e1 := Vector3(cos(a1), 0, sin(a1)) * r + CLIMB_C
		var bands := 10
		for j in bands:
			var y0 := col_h * j / bands
			var y1 := col_h * (j + 1) / bands
			_quad(e0 + Vector3.UP * y0, e1 + Vector3.UP * y0, e1 + Vector3.UP * y1, e0 + Vector3.UP * y0 + Vector3.UP * (y1 - y0), WHITE if j % 2 == 0 else RED, e0 + e1 - CLIMB_C * 2.0)
	# platforms
	for k in plats.size():
		var pl: Dictionary = plats[k]
		var t := float(k) / n
		var col := Color.from_hsv(fposmod(0.52 - t * 0.6, 1.0), 0.62, 0.95)
		if k in CHECKPOINTS:
			col = GREEN
		if k == n:
			col = GOLDC
		if k == 0:
			_paint_disk(pl.p, pl.r, col)
		else:
			_disk(pl.p, pl.r, col, col.darkened(0.45), 1.4, WHITE if k != n else DARK)
	# connectors
	for k in n:
		_connector(k, STEPS[k])
	# where each platform leads on to, for the respawn heading
	for k in plats.size():
		var nx: int = mini(k + 1, n)
		var pv: int = maxi(k - 1, 0)
		var dd: Vector3 = (plats[nx].p - plats[k].p) if nx != k else (plats[k].p - plats[pv].p)
		plats[k].out = Vector3(dd.x, 0, dd.z).normalized()


func _paint_disk(p: Vector3, r: float, col: Color) -> void:
	var seg := 24
	for k in seg:
		var e0 := Vector3(cos(TAU * k / seg), 0, sin(TAU * k / seg))
		var e1 := Vector3(cos(TAU * (k + 1) / seg), 0, sin(TAU * (k + 1) / seg))
		var y := Vector3.UP * 0.012
		_tri(p + y, p + e1 * r + y, p + e0 * r + y, col.darkened(0.15) if k % 2 == 0 else col, false)


func _connector(k: int, kind: String) -> void:
	var A: Dictionary = plats[k]
	var B: Dictionary = plats[k + 1]
	var pa: Vector3 = A.p
	var pb: Vector3 = B.p
	var d := Vector3(pb.x - pa.x, 0, pb.z - pa.z)
	var dist := d.length()
	d /= dist
	var s0: float = A.r - 0.25
	var s1: float = dist - (B.r - 0.25)
	var ha: float = A.h - 0.01
	var hb: float = B.h - 0.01
	var o := Vector3(pa.x, 0, pa.z)
	var solid: bool = k == 0
	var white := WHITE.darkened(0.06)
	match kind:
		"ramp", "steep":
			_strip(o, d, 9.0 if kind == "ramp" else 8.0, [Vector2(s0, ha), Vector2(s0 + 2.0, ha + 0.05), Vector2(s1 - 2.0, hb - 0.05), Vector2(s1, hb)],
				white, STEEL, solid, false, RED, false, false)
		"narrow":
			_strip(o, d, 4.6, [Vector2(s0, ha), Vector2(s0 + 2.0, ha + 0.05), Vector2(s1 - 2.0, hb - 0.05), Vector2(s1, hb)],
				white, STEEL, solid, false, BLUE, false, false)
		"beam":
			_strip(o, d, 3.6, [Vector2(s0, ha), Vector2(s0 + 3.0, ha + 0.1), Vector2(s1 - 3.0, hb - 0.1), Vector2(s1, hb)],
				YELLOW, STEEL, solid, false, DARK, false, false)
		"split":
			# two narrow lanes with a hole between them
			var rt := d.cross(Vector3.UP).normalized()
			for sd: float in [-1.0, 1.0]:
				_strip(o + rt * sd * 3.2, d, 3.4, [Vector2(s0, ha), Vector2(s0 + 2.0, ha + 0.05), Vector2(s1 - 2.0, hb - 0.05), Vector2(s1, hb)],
					white, STEEL, solid, false, ORANGE, false, false)
		"jump":
			# a ramp to a lip a metre above the next platform, then a 5 m gap
			var gap := 5.0
			var lip := hb + 0.6
			var e := s1 - gap
			var mid := s0 + (e - s0) * 0.45
			_strip(o, d, 8.0, [Vector2(s0, ha), Vector2(s0 + 2.0, ha + 0.05), Vector2(mid, lerpf(ha, lip, 0.45)), Vector2(e - 2.5, lip - 0.55), Vector2(e, lip)],
				white, STEEL, solid, false, RED, true, false)


## A checkpoint flag on a platform's rim: a pole and a flag that turns gold once touched.
func _flag(k: int) -> void:
	var pl: Dictionary = plats[k]
	var out: Vector3 = pl.out
	var rt := out.cross(Vector3.UP).normalized()
	var base: Vector3 = pl.p + rt * (pl.r - 1.2)
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12
	cm.bottom_radius = 0.12
	cm.height = 6.0
	cm.radial_segments = 6
	pole.mesh = cm
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = WHITE
	pole.material_override = pmat
	pole.position = base + Vector3.UP * 3.0
	add_child(pole)
	var fl := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.08, 1.6, 2.6)
	fl.mesh = bm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = GREEN
	fmat.emission_enabled = true
	fmat.emission = GREEN
	fmat.emission_energy_multiplier = 0.4
	Toon.std(fmat, false)
	fl.material_override = fmat
	fl.position = base + Vector3.UP * 5.1 + out * 1.3
	fl.basis = Basis.looking_at(rt, Vector3.UP)
	add_child(fl)
	_flags[k] = fmat


# ------------------------------------------------------------------ jumps and platforms
func _jumps() -> void:
	# three lanes heading south: small, medium and big kickers, each with its landing
	# each landing starts on the ground right after its kicker and rises to a knuckle, so a car
	# that comes up short lands on an upslope rather than hitting a wall
	var lanes := [
		[-40.0, 9.0, [Vector2(0, 0), Vector2(3, 0.2), Vector2(7, 1.2)], [Vector2(8, 0), Vector2(15, 1.3), Vector2(18, 1.3), Vector2(30, 0)]],
		[-80.0, 10.0, [Vector2(0, 0), Vector2(4, 0.3), Vector2(8, 1.2), Vector2(11, 2.4)], [Vector2(12, 0), Vector2(24, 2.5), Vector2(28, 2.5), Vector2(48, 0)]],
		[-120.0, 11.0, [Vector2(0, 0), Vector2(5, 0.4), Vector2(10, 1.6), Vector2(14, 3.2)], [Vector2(15, 0), Vector2(36, 3.4), Vector2(42, 3.4), Vector2(72, 0)]],
	]
	for ln in lanes:
		var o := Vector3(ln[0], 0, 150)
		var kick: Array = ln[2]
		var land: Array = ln[3]
		_strip(o, Vector3(0, 0, 1), ln[1], kick, RED, CONC, true, false, WHITE, true)
		_strip(o, Vector3(0, 0, 1), ln[1] + 4.0, land, BLUE, CONC, true, false, WHITE)
		_paint_rect(o + Vector3(0, 0, -18), Vector2(ln[1], 30), 0.0, PAD.darkened(0.12))
	# table tops in a row
	for t in 3:
		var z0 := 150.0 + t * 42.0
		_strip(Vector3(0, 0, z0), Vector3(0, 0, 1), 12.0,
			[Vector2(0, 0), Vector2(3, 0.25), Vector2(9, 2.3), Vector2(11, 2.6), Vector2(22, 2.6), Vector2(24, 2.3), Vector2(31, 0.25), Vector2(34, 0)],
			TEAL, CONC, true, false, WHITE)


func _plaza() -> void:
	# a raised plaza 4 m up, a ramp onto it from the north and one off it to the west
	_box(Vector3(105, 2.0, 180), Vector3(70, 4.0, 60), 0.0, TEAL.lightened(0.15), CONC)
	_strip(Vector3(92, 0, 110), Vector3(0, 0, 1), 14.0, [Vector2(0, 0), Vector2(6, 0.3), Vector2(34, 3.7), Vector2(40, 4.0)],
		CONC.lightened(0.15), CONC, true, false, YELLOW)
	_strip(Vector3(70, 0, 185), Vector3(-1, 0, 0), 14.0, [Vector2(0, 4.0), Vector2(5, 3.8), Vector2(26, 0.3), Vector2(32, 0)],
		CONC.lightened(0.15), CONC, true, false, YELLOW)
	# the second tier, 10 m up, with a ramp from the plaza and a drop-off kicker at its far end
	_box(Vector3(123, 7.0, 190), Vector3(26, 6.0, 30), 0.0, ORANGE.lightened(0.2), CONC)
	_strip(Vector3(123, 0, 152), Vector3(0, 0, 1), 10.0, [Vector2(0, 4.0), Vector2(4, 4.2), Vector2(19, 9.8), Vector2(23, 10.0)],
		CONC.lightened(0.15), CONC, true, false, YELLOW)
	_strip(Vector3(123, 0, 175), Vector3(0, 0, 1), 10.0, [Vector2(21, 10.0), Vector2(26, 10.3), Vector2(30, 11.2)],
		RED, CONC, true, false, WHITE, true)
	# its landing on the lot past the plaza's south edge
	_strip(Vector3(123, 0, 175), Vector3(0, 0, 1), 20.0, [Vector2(31, 6.0), Vector2(36, 5.7), Vector2(58, 2.6), Vector2(84, 0)],
		BLUE, CONC, true, false, WHITE)
	# a run of small rollers along the east side
	_strip(Vector3(160, 0, 40), Vector3(0, 0, -1), 12.0,
		[Vector2(0, 0), Vector2(6, 1.2), Vector2(12, 0), Vector2(18, 1.2), Vector2(24, 0), Vector2(30, 1.2), Vector2(36, 0), Vector2(42, 1.2), Vector2(48, 0)],
		YELLOW, CONC, true, false, Color(0, 0, 0, 0))


func _signs() -> void:
	for k in CHECKPOINTS + [plats.size() - 1]:
		_flag(k)
	var sign := func(text: String, p: Vector3, face: Vector3, size: int, col: Color):
		var l := Label3D.new()
		l.text = text
		l.font = UI.display(700)
		l.font_size = size
		l.outline_size = int(size / 6)
		l.modulate = col
		l.outline_modulate = DARK
		l.pixel_size = 0.035
		l.shaded = false
		l.double_sided = false
		add_child(l)
		l.global_position = p
		l.basis = Basis.looking_at(-face, Vector3.UP)
	# the arch over the start box
	for sx in [-8.0, 8.0]:
		var post := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.8, 9.0, 0.8)
		post.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = STEEL.lightened(0.2)
		Toon.std(m, false)
		post.material_override = m
		post.position = Vector3(sx, 4.5, 72)
		add_child(post)
	var beam := MeshInstance3D.new()
	var beam_m := BoxMesh.new()
	beam_m.size = Vector3(17.0, 2.4, 0.6)
	beam.mesh = beam_m
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = ORANGE
	Toon.std(bmat, false)
	beam.material_override = bmat
	beam.position = Vector3(0, 8.4, 72)
	add_child(beam)
	sign.call("STUNT PARK", Vector3(0, 8.4, 72.4), Vector3(0, 0, 1), 96, WHITE)
	sign.call("MEGA RAMP", Vector3(-150, 4.0, 52), Vector3(0, 0, 1), 110, ORANGE)
	var base: Vector3 = plats[0].p
	var toward := (Vector3(0, 0, 80) - base)
	toward.y = 0.0
	sign.call("ONLY UP", base + toward.normalized() * 13.0 + Vector3.UP * 5.0, toward.normalized(), 120, Color.from_hsv(0.52, 0.6, 1.0))
	sign.call("JUMPS", Vector3(-80, 4.0, 128), Vector3(0, 0, -1), 96, RED.lightened(0.3))
	sign.call("TABLES", Vector3(0, 4.0, 140), Vector3(0, 0, -1), 80, TEAL.lightened(0.3))
	sign.call("PLAZA", Vector3(92, 4.5, 104), Vector3(0, 0, -1), 80, TEAL.lightened(0.3))
	var top: Dictionary = plats[plats.size() - 1]
	sign.call("SUMMIT", top.p + Vector3.UP * 6.0, -top.out, 110, GOLDC)


# ------------------------------------------------------------------ driving
## Where Reset puts you: on the climb, the last flag you touched; elsewhere, upright where you are
## (on whatever is under you), or the start box if nothing is.
func reset_pose(car) -> Transform3D:
	var p: Vector3 = car.global_position
	var near_climb := Vector2(p.x - CLIMB_C.x, p.z - CLIMB_C.z).length() < CLIMB_R + 30.0
	if cp > 0 and near_climb:
		return platform_pose(cp)
	var f: Vector3 = -car.global_transform.basis.z
	f.y = 0.0
	if f.length() < 0.1:
		f = Vector3(0, 0, -1)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 60.0, 1)
	q.exclude = [car.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return start_xf
	return _pose(hit.position, f, 0.6)


func platform_pose(k: int) -> Transform3D:
	var pl: Dictionary = plats[k]
	return _pose(pl.p - pl.out * (pl.r * 0.45), pl.out, 0.6)


func step(delta: float) -> void:
	if player == null:
		return
	if _test != "":
		_drive_test(delta)
	var p: Vector3 = player.global_position
	var t: float = race.race_time
	# airtime: from the moment all four wheels leave the ground to a settled landing
	var grounded: int = player.grounded
	if not _air:
		if grounded == 0 and player.speed_abs > 6.0:
			_air = true
			_air_t = t
			_air_p = p
			_air_top = p.y
			_ground_t = 0.0
	else:
		_air_top = maxf(_air_top, p.y)
		if grounded >= 2:
			_ground_t += get_physics_process_delta_time()
			if _ground_t > 0.12:
				_air = false
				var air := t - _air_t - _ground_t
				var dist := Vector2(p.x - _air_p.x, p.z - _air_p.z).length()
				if air > 0.8:
					var best := air > best_air
					best_air = maxf(best_air, air)
					best_dist = maxf(best_dist, dist)
					var flipped: bool = player.global_transform.basis.y.y < 0.3
					race.hud.show_message("%.1f s air" % air, "%.0f m  ·  %.0f m high" % [dist, _air_top - minf(_air_p.y, p.y)] + ("  ·  best" if best else ""),
						1.8, UI.BAD if flipped else (UI.GOLD if best else UI.TEXT))
					if best and air > 1.5:
						get_node("/root/Sfx").ui("racing", "best_time", -10.0)
		else:
			_ground_t = 0.0
	# the climb: which platform you stand on
	on_plat = -1
	if grounded >= 2:
		for k in plats.size():
			var pl: Dictionary = plats[k]
			if absf(p.y - pl.h) < 2.0 and Vector2(p.x - pl.p.x, p.z - pl.p.z).length() < pl.r + 0.5:
				on_plat = k
				break
	if on_plat >= 0:
		var last: int = plats.size() - 1
		if on_plat == 0:
			top_plat = 0
		elif on_plat == 1 and climb_t0 < 0.0:
			climb_t0 = t
		if on_plat > top_plat:
			top_plat = on_plat
		if on_plat in CHECKPOINTS and on_plat > cp:
			cp = on_plat
			if _flags.has(cp):
				(_flags[cp] as StandardMaterial3D).albedo_color = GOLDC
				(_flags[cp] as StandardMaterial3D).emission = GOLDC
			race.hud.show_message("Checkpoint", "%d of %d  ·  %.0f m up" % [CHECKPOINTS.find(cp) + 1, CHECKPOINTS.size(), plats[cp].h], 1.8, UI.GOOD)
			get_node("/root/Sfx").ui("racing", "checkpoint", -6.0)
		if on_plat == last and cp != last:
			cp = last
			if _flags.has(last):
				(_flags[last] as StandardMaterial3D).albedo_color = GOLDC
			var secs: float = t - climb_t0 if climb_t0 >= 0.0 else 0.0
			var best := best_climb <= 0.0 or secs < best_climb
			if secs > 0.0 and best:
				best_climb = secs
			race.hud.show_message("Summit", "%.0f m up  ·  %s" % [plats[last].h, GameS.fmt_time(secs)] + ("  ·  best" if best else ""), 3.5, UI.GOLD)
			get_node("/root/Sfx").ui("racing", "new_record", -6.0)
	var near_climb := Vector2(p.x - CLIMB_C.x, p.z - CLIMB_C.z).length() < CLIMB_R + 30.0
	if near_climb and grounded >= 2:
		best_h = maxf(best_h, p.y)


## The readout, top left: the last big jump, the climb and two shortcuts.
func build_hud(root: Control) -> void:
	_panel = UI.panel(Vector4(16, 10, 16, 12), Color(0.05, 0.055, 0.07, 0.62), 14)
	_panel.position = Vector2(20, 16)
	root.add_child(_panel)
	var v := UI.vbox(2)
	_panel.add_child(v)
	_head_l = UI.label("STUNT PARK", 20, UI.TEXT, UI.display(700))
	v.add_child(_head_l)
	_air_l = UI.label("Best air  —", 15, UI.MUTED, UI.body(600))
	v.add_child(_air_l)
	_climb_l = UI.label("Only Up  ·  not started", 15, UI.MUTED, UI.body(600))
	v.add_child(_climb_l)
	var h := UI.hbox(8)
	v.add_child(UI.spacer(0, 4))
	v.add_child(h)
	for b in [["Mega ramp", func(): _teleport(mega_xf)], ["Climb", func(): _teleport(platform_pose(cp))], ["Start", func(): _teleport(start_xf)]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(0, 40)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_override("font", UI.display(700))
		btn.add_theme_font_size_override("font_size", 16)
		var cb: Callable = b[1]
		btn.pressed.connect(func():
			UI._click()
			cb.call())
		h.add_child(btn)


func _teleport(xf: Transform3D) -> void:
	if race.phase != "racing" or player == null:
		return
	player.reset_to(xf)
	_air = false


func _process(_delta: float) -> void:
	if _air_l == null:
		return
	_air_l.text = ("Best air  %.1f s  ·  %.0f m" % [best_air, best_dist]) if best_air > 0.0 else "Best air  —"
	var last: int = plats.size() - 1
	if top_plat > 0 or cp > 0:
		var t := "Only Up  ·  step %d of %d  ·  best %.0f m" % [top_plat, last, best_h]
		if best_climb > 0.0:
			t += "  ·  top in " + GameS.fmt_time(best_climb)
		_climb_l.text = t
	else:
		_climb_l.text = "Only Up  ·  %d steps, %.0f m to the top" % [last, plats[last].h]


# ------------------------------------------------------------------ test hook
## Holds the car on a line (a point and a heading) at full throttle.
func _hold_line(a: Vector3, d: Vector3, thr := 1.0) -> void:
	var rt := d.cross(Vector3.UP).normalized()
	var p: Vector3 = player.global_position
	var e := (p - a).dot(rt)
	var f: Vector3 = -player.global_transform.basis.z
	var h := f.dot(rt)
	player.in_steer = clampf(-0.12 * e - 1.6 * h, -1.0, 1.0)
	player.in_throttle = thr
	player.in_brake = 0.0
	player.in_handbrake = 0.0


func _start_leg(xf: Transform3D, a: Vector3, d: Vector3) -> void:
	player.reset_to(xf)
	_air = false
	_tline = [a, d]
	_tt = 0.0
	_tmax = Vector3(0, -100, 0)


func _drive_test(delta: float) -> void:
	_tt += delta
	var p: Vector3 = player.global_position
	_tmax.y = maxf(_tmax.y, p.y)
	match _test:
		"mega":
			if _tk == 0:
				_start_leg(mega_xf, Vector3(-112, 0, 0), Vector3(0, 0, 1))
				_tk = 1
			_hold_line(_tline[0], _tline[1])
			if int(_tt * 10.0) != int((_tt - delta) * 10.0) and int(_tt * 10.0) % 5 == 0:
				print("MEGA t%.1f z%.1f y%.1f kmh%.0f grounded%d up%.2f" % [_tt, p.z, p.y, player.speed * 3.6, player.grounded, player.global_transform.basis.y.y])
			if _tt > 14.0:
				print("MEGA_DONE best_air %.2f dist %.1f end z%.1f y%.1f upright %.2f" % [best_air, best_dist, p.z, p.y, player.global_transform.basis.y.y])
				_finish_test()
		"climb":
			var last := plats.size() - 1
			if _tk == 0 or _tk > last:
				if _tk > last:
					var ok := 0
					for r in _tlog:
						ok += 1 if r.ok else 0
					print("CLIMB_DONE %d of %d steps made, summit %.0f m, checkpoint %d" % [ok, last, plats[last].h, cp])
					_finish_test()
					return
				_tk = 1
				_leg_climb(0)
			var k := _tk - 1
			var nx: Dictionary = plats[k + 1]
			var lane := Vector3(plats[k].p.x, 0, plats[k].p.z)
			if STEPS[k] == "split":
				lane += (plats[k].out as Vector3).cross(Vector3.UP) * 3.2
			_hold_line(lane, plats[k].out, 1.0 if STEPS[k] in ["jump", "steep"] else 0.75)
			if OS.get_environment("APEX_STUNT_LOG") != "" and int(_tt * 10.0) != int((_tt - delta) * 10.0) and int(_tt * 10.0) % 2 == 0:
				var a0: Vector3 = Vector3(plats[k].p.x, 0, plats[k].p.z)
				var dd: Vector3 = plats[k].out
				print("  k%d %s t%.1f s%.1f lat%.1f y%.1f kmh%.0f g%d up%.2f" % [k + 1, STEPS[k], _tt, (p - a0).dot(dd), (p - a0).dot(dd.cross(Vector3.UP)), p.y, player.speed * 3.6, player.grounded, player.global_transform.basis.y.y])
			if on_plat == k + 1:
				_tlog.append({"ok": true})
				print("CLIMB step %d %s ok in %.1f s, top y %.1f" % [k + 1, STEPS[k], _tt, _tmax.y])
				_tk += 1
				if _tk <= last:
					_leg_climb(_tk - 1)
			elif _tt > 12.0 or p.y < float(nx.h) - 8.0 and p.y < float(plats[k].h) - 3.0:
				_tlog.append({"ok": false})
				print("CLIMB step %d %s FAILED at x%.1f y%.1f z%.1f kmh%.0f (want y %.1f)" % [k + 1, STEPS[k], p.x, p.y, p.z, player.speed * 3.6, nx.h])
				var back := reset_pose(player)
				print("CLIMB reset goes to y%.1f (checkpoint %d)" % [back.origin.y, cp])
				_tk += 1
				if _tk <= last:
					_leg_climb(_tk - 1)
		"view":
			# screenshots from fixed spots (with APEX_SHOTS=1.5:13:1.5): the whole park, the climb, the ramp
			var views := [
				[Vector3(230, 140, 300), Vector3(-10, 0, -60)],
				[Vector3(10, 26, -20), Vector3(100, 32, -150)],
				[Vector3(-30, 32, -150), Vector3(-118, 14, -215)],
				[Vector3(30, 24, 60), Vector3(-70, 0, 175)],
				[Vector3(150, 20, 90), Vector3(110, 4, 185)],
				[],
				[],
			]
			var i := int(_tt / 1.5)
			if i >= views.size():
				_finish_test()
				return
			if i != _tk:
				_tk = i
				var v: Array = views[i]
				if v.is_empty():
					race.cam.make_current()
					player.reset_to(platform_pose(9 if i == 5 else 0))
					player.in_throttle = 0.0
				else:
					var c := get_node_or_null("ViewCam") as Camera3D
					if c == null:
						c = Camera3D.new()
						c.name = "ViewCam"
						c.far = 2500.0
						c.fov = 60.0
						add_child(c)
					c.look_at_from_position(v[0], v[1], Vector3.UP)
					c.make_current()
		"jumps":
			var lanes := [[-40.0, 110.0], [-80.0, 110.0], [-120.0, 100.0], [0.0, 120.0], [123.0, 178.0]]
			if _tk == 0 or _tt > 9.0:
				if _tk > 0:
					print("JUMP lane %d best_air %.2f dist %.1f end y%.1f upright %.2f" % [_tk, best_air, best_dist, p.y, player.global_transform.basis.y.y])
					best_air = 0.0
					best_dist = 0.0
				if _tk >= lanes.size():
					_finish_test()
					return
				var ln: Array = lanes[_tk]
				var y := 10.0 if _tk == 4 else 0.0
				_start_leg(_pose(Vector3(ln[0], y, ln[1]), Vector3(0, 0, 1)), Vector3(ln[0], 0, 0), Vector3(0, 0, 1))
				_tk += 1
			_hold_line(_tline[0], _tline[1])
			if OS.get_environment("APEX_STUNT_LOG") != "" and int(_tt * 10.0) != int((_tt - delta) * 10.0) and int(_tt * 10.0) % 3 == 0:
				print("  lane%d t%.1f z%.1f y%.1f kmh%.0f g%d up%.2f" % [_tk, _tt, p.z, p.y, player.speed * 3.6, player.grounded, player.global_transform.basis.y.y])


func _leg_climb(k: int) -> void:
	_start_leg(platform_pose(k), Vector3(plats[k].p.x, 0, plats[k].p.z), plats[k].out)


func _finish_test() -> void:
	_test = ""
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()
