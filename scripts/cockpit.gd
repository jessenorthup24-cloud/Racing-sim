extends Node3D
## The cockpit view (update 106, Jesse: "extremely well done, attention to detail, exotic should
## feel exotic and luxurious"). The cars have no insides, so each player car gets one built from
## its own measured cabin (tools/bake_cockpit.gd -> data/cockpit.json): a dash, a binnacle with
## live gauges, a steering wheel that turns with the car, seats, doors, a roof lining and pillars,
## the windscreen with rain and wipers, and a driver with hands on the wheel. The trim
## follows the kind of car (cockpit_look.gd). Built only for the player, only once the cockpit
## camera is first used, and the body's glasshouse is cut away only while it is the live view.

const Geo = preload("res://scripts/cockpit_geo.gd")
const Look = preload("res://scripts/cockpit_look.gd")
const Driver = preload("res://scripts/cockpit_driver.gd")

static var _data := {}

var car = null
var cab := {}
var st := {}
var eye := Vector3.ZERO           # model space
var mats := {}
var cluster: ShaderMaterial
var hub_lcd: ShaderMaterial
var screen: ShaderMaterial
var leds: ShaderMaterial
var glass: ShaderMaterial
var mirror: ShaderMaterial
## The rear view mirror's picture: a tiny camera looking back from the glass, drawn every few
## frames (update 107). Since update 129 it draws the whole world behind, not only the cars.
## A camera only sees the lights on its layers: the race's sun sits on SUN_LAYER, which the mirror
## leaves out, so the mirror doesn't draw the sun's shadows a second time (that cost about a third
## of the frame rate); the mirror gets a shadowless sun of its own on MIRROR_LAYER, which the main
## view leaves out.
const MIRROR_LAYER := 1 << 14
const SUN_LAYER := 1 << 13
var _mirror_sun: DirectionalLight3D = null
## (update 121) the helmet cam's soft cabin: the cabin's meshes move to this layer, drawn by a
## small camera of their own and laid softened over the view; the world, the glass and the
## mirror's picture stay on the main layer, sharp
const CABIN_LAYER := 1 << 15
var _soft := false
var _mirror_face: MeshInstance3D = null
var _mirror_hole: MeshInstance3D = null
var mirror_vp: SubViewport = null
var mirror_cam: Camera3D = null
var _mirror_every := 3
var _mirror_xf := Transform3D()
var _mirror_n := 0
var wheel: Node3D                  # turns with the steering
var wheel_xf := Transform3D()      # its rest place
var wheel_r := 0.18
var wheel_lock := 2.4              # rim turn at full lock, radians
## The windscreen's corners in this node's space (top left, top right, bottom right, bottom left),
## for the helmet cam to keep that part of the screen sharp (update 110)
var glass_pts: Array = []
var wipers: Array = []             # [pivot Node3D, sign]
var driver: Node3D = null
var lamp: OmniLight3D = null
var rain := 0.0
var _wipe := 0.0
var _wipe_on := false
var _live := false
var _crops := []                   # [MeshInstance3D, shown mesh, cropped mesh]
var _ds := 1.0                     # cabin scale (small cars get a smaller wheel)
var _units_kmh := false
var _redline := 7.0


static func cabin(id: String) -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open("res://data/cockpit.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_data = d
		if _data.is_empty():
			_data = {"": {}}
	return _data.get(id, {})


## A cockpit for this car, added to its model (hidden until set_live). null when it can't be built.
static func make(c) -> Node3D:
	var d := cabin(str(c.car_id))
	if d.is_empty() or c.model == null:
		return null
	var k = new()
	k.name = "Cockpit"
	k.car = c
	k.cab = d
	k.visible = false
	c.model.add_child(k)
	k._build()
	return k


## Every surface of a mesh as one, positions only: a shadow caster.
static func _merged(m: Mesh) -> ArrayMesh:
	var pts := PackedVector3Array()
	for si in m.get_surface_count():
		var a := m.surface_get_arrays(si)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx = a[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() > 0:
			for i: int in idx:
				pts.append(v[i])
		else:
			pts.append_array(v)
	var out := ArrayMesh.new()
	if pts.size() >= 3:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = pts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var sm := StandardMaterial3D.new()
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED   # casts from both faces, like the cabin did
		out.surface_set_material(0, sm)
	return out


func eye_xf() -> Transform3D:
	# a look down onto the road and the dash, so the wheel and gauges fill the bottom of the
	# narrower (update 107) view as they do from a real seat
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-8.5)), eye)


# --------------------------------------------------------------------- build
func _paint_colour() -> Color:
	var gm = Engine.get_main_loop().root.get_node_or_null("/root/Game")
	var hex := ""
	if gm and gm.has_method("paint"):
		var p = gm.paint(str(car.car_id))
		if p is Dictionary:
			hex = str(p.get("c", ""))
	if hex != "":
		return Color.html(hex)
	var f := FileAccess.open("res://data/paint_keys.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary and d.has(str(car.car_id)):
			var k: Array = d[str(car.car_id)].get("key", [])
			if k.size() == 3:
				return Color(float(k[0]), float(k[1]), float(k[2]))
	return Color(0.7, 0.1, 0.08)


func _build() -> void:
	var gm = Engine.get_main_loop().root.get_node_or_null("/root/Game")
	if gm and gm.has_method("setting"):
		_units_kmh = str(gm.setting("units")) == "kmh"
		# the mirror's own little render: rarer on Low graphics, more often on High
		_mirror_every = [6, 3, 2][clampi(int(gm.setting("quality")), 0, 2)]
	var spec: Dictionary = car.spec
	_redline = float(spec.get("redline", 7000)) / 1000.0
	st = Look.style(spec, _paint_colour())
	mats = Look.materials(st)
	cluster = Look.shader_mat("cluster")
	screen = Look.shader_mat("screen")
	leds = Look.shader_mat("leds")
	glass = Look.shader_mat("glass")
	mirror = Look.shader_mat("mirror")
	cluster.set_shader_parameter("accent", st.accent)
	screen.set_shader_parameter("accent", st.glow)
	var ck := {"eco": 0, "classic": 1, "classic_lux": 1, "sport": 0, "truck": 4, "ev": 5, "lux": 2, "race": 3}
	var kind: int = ck.get(st.kind, 0)
	if st.kind == "sport" and st.get("digital", false):
		kind = 2
	if bool(spec.get("electric", false)) and kind != 3:
		kind = 5
	cluster.set_shader_parameter("kind", kind)
	cluster.set_shader_parameter("redline", _redline)
	cluster.set_shader_parameter("units", 1.0 if _units_kmh else 0.0)
	var top := 160.0 if not _units_kmh else 260.0
	var vmax := float(spec.get("pi", 500)) / 1000.0
	if st.kind in ["lux", "race"] or vmax > 0.6:
		top = 220.0 if not _units_kmh else 360.0
	cluster.set_shader_parameter("smax", top)
	mats["cluster"] = cluster
	mats["screen"] = screen
	mats["leds"] = leds
	mats["glass"] = glass
	mats["mirror"] = mirror
	var g := Geo.new()
	_frame()
	_dash(g)
	_doors(g)
	_floor_and_seats(g)
	_roof(g)
	if st.get("cage", false):
		_cage(g)
	var body := MeshInstance3D.new()
	body.name = "Cabin"
	body.mesh = g.commit(mats)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	# the cabin's shadow (the roof over the driver) from one merged surface: one draw in the
	# shadow pass instead of one per material
	var sh := MeshInstance3D.new()
	sh.name = "CabinShadow"
	sh.mesh = _merged(body.mesh)
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(sh)
	# the steering wheel is its own mesh so it can turn
	wheel = Node3D.new()
	wheel.name = "Wheel"
	wheel.transform = wheel_xf
	add_child(wheel)
	var gw := Geo.new()
	_wheel(gw)
	var wm := MeshInstance3D.new()
	wm.mesh = gw.commit(mats)
	wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wheel.add_child(wm)
	_wipers()
	_glass()
	# the cabin lamp: a soft fill so the cabin isn't lost in the roof's shadow, warmer at night
	lamp = OmniLight3D.new()
	lamp.light_color = st.glow.lerp(Color.WHITE, 0.55)
	lamp.omni_range = 1.5
	lamp.light_energy = 0.3
	lamp.shadow_enabled = false
	lamp.light_specular = 0.2
	lamp.position = Vector3(_cx, eye.y + 0.05, eye.z - 0.1)
	add_child(lamp)
	driver = Driver.make(self)


# cabin measurements, in the model's space
var _cx := 0.0
var _side := -1.0
var _xd := 0.0
var _xp := 0.0
var _hw := 0.7
var _hwr := 0.6
var _F := 0.3
var _cy := 1.0
var _cz := -0.8
var _ry := 1.4
var _rzf := -0.3
var _rzb := 1.0
var _belt := 1.0
var _slope := 0.6
var W := Vector3.ZERO              # wheel centre
var _wz := Vector3.BACK            # wheel axis toward the driver
var CC := Vector3.ZERO             # cluster centre
var _cw := 0.3                     # cluster width
var _zr := 0.0                     # back edge of the dash
var _dt := 1.0                     # dash top
var _seat := Vector3.ZERO          # driver's hip point


func _frame() -> void:
	var d := cab
	eye = Vector3(d.eye[0], d.eye[1], d.eye[2])
	_cx = float(d.get("cx", 0.0))
	_side = signf(eye.x - _cx) if absf(eye.x - _cx) > 0.01 else -1.0
	_xd = eye.x
	_xp = 2.0 * _cx - eye.x
	_hw = float(d.hw[0]) - 0.02
	_hwr = float(d.hw[1])
	_F = float(d.floor)
	_cy = float(d.cowl[0])
	_cz = float(d.cowl[1])
	_ry = float(d.roof[0])
	_rzf = float(d.roof[1])
	_rzb = float(d.roof[2])
	_belt = float(d.belt)
	_slope = float(d.glass[1]) if d.has("glass") else 0.6
	# (update 107) in a very low car the eye sat level with the bonnet and saw only dash: sit up
	# so the road shows over it, keeping a few cm under the headlining
	var rise := 0.11 + 0.06 * clampf((eye.z - _cz) - 0.9, 0.0, 1.0)
	if eye.y < _cy + rise:
		eye.y = maxf(eye.y, minf(_cy + rise, _ry - 0.085))
	_ds = clampf((_hw - 0.55) / 0.25, 0.0, 1.0) * 0.12 + 0.9
	var race: bool = st.kind == "race"
	var tilt := deg_to_rad(20.0 if not st.kind in ["truck"] else 32.0)
	if race:
		tilt = deg_to_rad(12.0)
	_wz = Vector3(0, sin(tilt), cos(tilt))
	var back := 0.52 if not race else 0.45
	var down := 0.36 if not race else 0.33
	if st.kind == "truck":
		down = 0.4
	W = eye + Vector3(0, -down, -back)
	W.x = _xd
	W.z = maxf(W.z, _cz + 0.42)
	wheel_r = (0.185 if st.wheel in ["truck", "wood"] else (0.15 if race else 0.172)) * _ds
	if st.wheel == "rally":
		wheel_r = 0.17
	var wy := _wz.cross(Vector3.RIGHT)
	wheel_xf = Transform3D(Basis(Vector3.RIGHT, wy, _wz), W)
	wheel_lock = deg_to_rad(110.0) if race else deg_to_rad(150.0)
	# the cluster, seen through the top of the wheel (race cars: the display sits on the wheel)
	var through := W + wy * (wheel_r * (0.6 if not race else 0.66))
	var dv := through - eye
	CC = eye + dv * (1.32 if not race else 1.55)
	CC.x = _xd
	# sized as in the real thing: the dials fill the wheel's upper opening
	_cw = 0.34 * _ds
	if st.kind == "lux":
		_cw = 0.36 * _ds
	elif race:
		_cw = 0.22
	_zr = CC.z - 0.025
	_dt = minf(_cy + 0.03, eye.y - 0.2)
	_seat = Vector3(_xd, eye.y - 0.74, eye.z + 0.12)


static func _face(at: Vector3, toward: Vector3) -> Transform3D:
	var z := (toward - at).normalized()
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x).normalized()
	return Transform3D(Basis(x, y, z), at)


## A flat rectangle of w x h centred on xf, facing its +z.
static func _panel(g, k: String, xf: Transform3D, w: float, h: float, uv := Rect2(0, 0, 1, 1)) -> void:
	var a := xf * Vector3(-w * 0.5, h * 0.5, 0)
	var b := xf * Vector3(w * 0.5, h * 0.5, 0)
	var c := xf * Vector3(w * 0.5, -h * 0.5, 0)
	var d := xf * Vector3(-w * 0.5, -h * 0.5, 0)
	g.quad(k, a, b, c, d, uv)


## A four-sided panel a b c d (in order round its edge), turned to face the point `toward`.
static func _q(g, k: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, toward: Vector3, uv := Rect2(0, 0, 1, 1)) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(toward - (a + c) * 0.5) < 0.0:
		g.quad(k, b, a, d, c, Rect2(uv.position + Vector2(uv.size.x, 0), Vector2(-uv.size.x, uv.size.y)))
	else:
		g.quad(k, a, b, c, d, uv)


## Path frames running along the car's width (+x) for a profile given as (forward, up) points.
static func _across(x0: float, x1: float, n := 2) -> Array:
	var f := []
	var b := Basis(Vector3(0, 0, -1), Vector3.UP, Vector3.RIGHT)
	for i in n:
		f.append(Transform3D(b, Vector3(lerpf(x0, x1, float(i) / (n - 1)), 0, 0)))
	return f


## (z, y) points -> a profile for _across: (forward, up).
static func _zy(pts: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for q in pts:
		p.append(Vector2(-float(q.x), float(q.y)))
	return p


# ---------------------------------------------------------------------- dash
func _dash(g) -> void:
	var k_dash := "plastic"
	var k_top := "plastic"
	var k_trim := "plastic_lt"
	match st.kind:
		"lux":
			# as in a real exotic: a dark top and hood (no glare), the hide's colour below
			k_dash = "leather"
			k_top = "alcantara"
			k_trim = "carbon"
		"sport":
			k_dash = "plastic"
			k_top = "alcantara" if st.get("alcantara", false) else "leather2"
			k_trim = "carbon" if st.get("carbon", false) else "alu"
		"classic", "classic_lux":
			k_dash = "leather2"
			k_top = "leather2"
			k_trim = "wood"
		"truck":
			k_dash = "plastic"
			k_top = "plastic"
			k_trim = "alu" if st.trim >= 2 else "plastic_lt"
		"ev":
			# a dark top (a pale one glares in the windscreen), the pale leather as the trim band
			k_dash = "leather2"
			k_top = "leather2"
			k_trim = "wood" if st.trim >= 2 else "leather"
		"race":
			k_dash = "carbon"
			k_top = "alcantara"
			k_trim = "carbon"
		_:
			k_trim = "piano" if st.trim >= 1 else "plastic_lt"
	var x0 := _cx - _hw + 0.01
	var x1 := _cx + _hw - 0.01
	var wy := W.y
	var knee := wy - 0.3
	var face_lo := wy - 0.1
	# the dash body (race cars: a flat carbon panel with an open lower half)
	var prof: Array = [
		Vector2(_zr, _dt), Vector2(lerpf(_zr, _cz, 0.5), _dt + 0.015), Vector2(_cz + 0.02, _cy - 0.005),
		Vector2(_cz - 0.06, _cy - 0.08), Vector2(_cz - 0.06, _F + 0.22),
		Vector2(_zr - 0.12, knee), Vector2(_zr + 0.015, face_lo), Vector2(_zr + 0.04, _dt - 0.045),
	]
	if st.kind == "race":
		prof = [Vector2(_zr, _dt), Vector2(_cz + 0.02, _cy - 0.005), Vector2(_cz - 0.04, _cy - 0.06),
			Vector2(_zr - 0.03, face_lo + 0.02), Vector2(_zr + 0.02, face_lo + 0.04), Vector2(_zr + 0.035, _dt - 0.03)]
	g.sweep(k_dash, _zy(prof), _across(x0, x1, 2), true, true, Vector2(1, 1))
	# a padded top in the trim's leather, with a seam along its back edge
	var tp: Array = [Vector2(_cz + 0.03, _cy + 0.002), Vector2(lerpf(_zr, _cz, 0.5), _dt + 0.022),
		Vector2(_zr - 0.005, _dt + 0.008), Vector2(_zr + 0.035, _dt - 0.03)]
	g.sweep(k_top, _zy(tp), _across(x0 + 0.005, x1 - 0.005, 2), false, false)
	if st.kind in ["lux", "classic_lux", "sport", "ev"] or (st.kind == "race"):
		var sy := _dt + 0.004
		g.tube("stitch", PackedVector3Array([Vector3(x0 + 0.02, sy + 0.006, _zr + 0.003), Vector3(x1 - 0.02, sy + 0.006, _zr + 0.003)]), 0.0022, 4, false)
	# a speaker grille in the middle of the dash top
	var top_y := func(z: float) -> float:
		for i in tp.size() - 1:
			var p0: Vector2 = tp[i]
			var p1: Vector2 = tp[i + 1]
			if (z - p0.x) * (z - p1.x) <= 0.0:
				return lerpf(p0.y, p1.y, (z - p0.x) / (p1.x - p0.x if absf(p1.x - p0.x) > 0.0001 else 1.0))
		return _dt
	# (update 110, Jesse: a black line on the lower windscreen) the demister slot is gone: seen
	# from the seat at a grazing angle it read as a thin black line under the glass, not a vent
	if st.kind != "race":
		var gz := _cz + 0.16
		g.box("grille", Transform3D(Basis(), Vector3(_cx, top_y.call(gz) + 0.001, gz)), Vector3(0.14, 0.003, 0.06), 0.002, Vector2(1, 1))
	# a trim band across the face at vent height, and a light strip under it
	var band_y := wy + 0.035
	var bz := _zr + 0.022
	var bh := 0.045 if st.kind != "classic" else 0.07
	var lane_x0 := x0 + 0.02
	var lane_x1 := x1 - 0.02
	# leave the binnacle out of the band in front of the driver
	var bx0 := _xd - _cw * 0.62
	var bx1 := _xd + _cw * 0.62
	if st.kind in ["classic", "classic_lux"]:
		# classics: a full wood fascia over the dash face, following its slant, with the gauges
		# set into it rather than a strip running past them
		_fascia(g, k_trim, lane_x0, lane_x1, bx0, bx1, face_lo)
	for seg in ([] if st.kind in ["classic", "classic_lux"] else [[lane_x0, bx0], [bx1, lane_x1]]):
		var s0: float = seg[0]
		var s1: float = seg[1]
		if s1 - s0 < 0.05:
			continue
		var sh := Geo.rrect(0.008, bh * 0.5, 0.006, 1)
		var pr := PackedVector2Array()
		for q in sh:
			pr.append(Vector2(-q.x, q.y))
		var fr := _across(s0, s1, 2)
		for i in fr.size():
			var t: Transform3D = fr[i]
			t.origin += Vector3(0, band_y, bz)
			fr[i] = t
		g.sweep(k_trim, pr, fr, true, true, Vector2(1, 1))
		if st.kind in ["lux", "sport", "ev", "race", "classic_lux"] or st.trim >= 3:
			var lp := Geo.rrect(0.003, 0.0035, 0.0, 0)
			var lf := _across(s0 + 0.01, s1 - 0.01, 2)
			for i in lf.size():
				var t: Transform3D = lf[i]
				t.origin += Vector3(0, band_y - bh * 0.5 - 0.008, bz + 0.004)
				lf[i] = t
			g.sweep("glow", lp, lf, true, true)
	# air vents: round turbines in exotics and classics, slatted boxes elsewhere
	var vz := _zr + 0.03
	var vy := band_y + 0.003
	var vents := [x0 + 0.1, x1 - 0.1, _cx - 0.09, _cx + 0.09]
	for vx: float in vents:
		var xf := Transform3D(Basis(), Vector3(vx, vy, vz))
		if st.kind in ["lux", "classic", "classic_lux", "ev"] or (st.kind == "sport" and st.trim >= 2):
			_vent_round(g, xf, 0.042 if st.kind != "classic" else 0.036)
		else:
			_vent_slats(g, xf, Vector2(0.15, 0.06))
	_binnacle(g)
	_centre(g)
	# a badge plate on the passenger side
	if st.kind in ["lux", "classic_lux", "sport"]:
		var px := _xp
		var plate := Transform3D(Basis(), Vector3(px, wy - 0.02, _zr + 0.04))
		g.box("alu", plate, Vector3(0.16, 0.016, 0.004), 0.003, Vector2(4, 4))
	# the steering column and its shroud
	var col0 := W - _wz * 0.06
	var col1 := W - _wz * 0.32
	g.tube("plastic", PackedVector3Array([col0, col1]), 0.032, 10, true)
	g.box("plastic", Transform3D(Basis(Vector3.RIGHT, -asin(_wz.y)), (col0 + col1) * 0.5 + Vector3(0, -0.01, 0)), Vector3(0.12, 0.085, 0.2), 0.03)
	# stalks for the lights and wipers (race cars have none)
	if st.kind != "race":
		for sd: float in [-1.0, 1.0]:
			var a := col0 - _wz * 0.04 + Vector3(sd * 0.05, 0.0, 0)
			g.tube("plastic", PackedVector3Array([a, a + Vector3(sd * 0.13, -0.015, 0.03)]), 0.006, 6, true)
	# pedals under the dash
	var pz := minf(_cz + 0.2, eye.z - 0.85)
	var py := _F + 0.14
	var pedals := [[0.11 * -_side, "alu"], [0.0, "alu"]]
	if not car.auto_gears and st.kind in ["classic", "sport", "race", "classic_lux"]:
		pedals.append([-0.11 * -_side, "alu"])
	for p in pedals:
		var pxf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-25.0)), Vector3(_xd + float(p[0]) * 0.9, py, pz))
		g.box("rubber" if st.kind in ["eco", "truck"] else "alu", pxf, Vector3(0.06 if float(p[0]) * _side < 0 else 0.075, 0.1, 0.012), 0.008)


## The wood fascia of a classic's dash: a thin lacquered panel on the dash face from just above
## the knees to under the top roll, cut round the binnacle, with a chrome bead along its top.
func _fascia(g, k: String, x0: float, x1: float, bx0: float, bx1: float, face_lo: float) -> void:
	var ylo := face_lo + 0.012
	var yhi := _dt - 0.05
	var zlo := _zr + 0.015 + 0.007
	var zhi := _zr + 0.04 + 0.007
	var zat := func(y: float) -> float: return lerpf(zlo, zhi, clampf((y - ylo) / maxf(yhi - ylo, 0.01), 0.0, 1.0))
	var slab := func(xa: float, xb: float, ya: float, yb: float) -> void:
		if xb - xa < 0.02 or yb - ya < 0.012:
			return
		var pf: Array = [Vector2(zat.call(ya), ya), Vector2(zat.call(yb), yb), Vector2(zat.call(yb) - 0.01, yb), Vector2(zat.call(ya) - 0.01, ya)]
		g.sweep(k, _zy(pf), _across(xa, xb, 2), true, true, Vector2(3, 1), false)
	slab.call(x0, bx0, ylo, yhi)
	slab.call(bx1, x1, ylo, yhi)
	var ch := _cw / (2.6 if st.kind == "race" else 2.15)   # (update 107) taller, so the two dials read big and round
	slab.call(bx0, bx1, ylo, CC.y - ch * 0.5 - 0.03)
	for seg in [[x0, bx0], [bx1, x1]]:
		var a: float = seg[0]
		var b: float = seg[1]
		if b - a > 0.03:
			g.tube("chrome", PackedVector3Array([Vector3(a, yhi + 0.002, zhi + 0.001), Vector3(b, yhi + 0.002, zhi + 0.001)]), 0.0035, 6, true)
			g.tube("chrome", PackedVector3Array([Vector3(a, ylo - 0.002, zlo + 0.001), Vector3(b, ylo - 0.002, zlo + 0.001)]), 0.003, 6, true)


func _vent_round(g, xf: Transform3D, r: float) -> void:
	# a turned bezel, a deep throat, and the blades fanned like a jet's
	var face := xf * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
	g.lathe("chrome" if st.kind in ["classic", "classic_lux"] else "alu", face, PackedVector2Array([
		Vector2(r * 0.86, -0.006), Vector2(r * 1.06, 0.0), Vector2(r * 1.05, 0.006), Vector2(r * 0.88, 0.01)]), 20)
	g.disc("black", xf * Transform3D(Basis(), Vector3(0, 0, -0.012)).rotated_local(Vector3.UP, PI), r * 0.88, 16)
	for i in 6:
		var a := TAU * i / 6.0
		var bl := xf * Transform3D(Basis(Vector3(0, 0, 1), a) * Basis(Vector3.UP, 0.6), Vector3(cos(a), sin(a), 0) * r * 0.42 + Vector3(0, 0, -0.004))
		g.box("alu", bl, Vector3(r * 0.85, 0.0025, 0.01))
	g.lathe("alu", xf * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.0)), PackedVector2Array([
		Vector2(0.001, -0.004), Vector2(r * 0.2, -0.004), Vector2(r * 0.2, 0.006), Vector2(0.001, 0.008)]), 12)


func _vent_slats(g, xf: Transform3D, size: Vector2) -> void:
	g.box("alu" if st.trim >= 1 or st.kind == "sport" else "plastic_lt", xf, Vector3(size.x + 0.012, size.y + 0.012, 0.01), 0.005)
	g.box("black", xf * Transform3D(Basis(), Vector3(0, 0, 0.004)), Vector3(size.x, size.y, 0.006), 0.0)
	for i in 4:
		var y := -size.y * 0.5 + size.y * (i + 0.5) / 4.0
		g.box("plastic", xf * Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, y, 0.008)), Vector3(size.x - 0.004, 0.0025, 0.012))


func _binnacle(g) -> void:
	var race: bool = st.kind == "race"
	var cw := _cw
	var ch := cw / (2.6 if race else 2.15)
	var xf := _face(CC, eye)
	# the gauges themselves: one quad drawn by the cluster shader
	_panel(g, "cluster", xf, cw, ch)
	# a bezel round them
	var bez := "chrome" if st.kind in ["classic", "classic_lux"] else ("carbon" if st.get("carbon", false) else "piano")
	g.box(bez, xf * Transform3D(Basis(), Vector3(0, 0, -0.006)), Vector3(cw + 0.014, ch + 0.014, 0.01), 0.006)
	# the hood over them, swept from the dash's edge to just behind the gauges
	var k := "leather2" if st.kind in ["classic_lux", "ev"] else ("alcantara" if race or st.get("alcantara", false) else "plastic")
	var rx := cw * 0.5 + 0.035
	var ry := ch * 0.5 + 0.045
	var arch := PackedVector2Array()
	var n := 14
	for i in n + 1:
		var a := PI * i / n
		arch.append(Vector2(cos(a) * rx, sin(a) * ry * 0.75 + ch * 0.18))
	for i in range(n, -1, -1):
		var a := PI * i / n
		arch.append(Vector2(cos(a) * (rx - 0.012), sin(a) * (ry * 0.75 - 0.012) + ch * 0.18))
	var c0 := CC + Vector3(0, 0, -0.03)
	var c1 := Vector3(CC.x, CC.y, maxf(_zr + 0.045, CC.z + 0.07))
	var hb := Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK)
	g.sweep(k, arch, [Transform3D(hb, c0), Transform3D(hb, c1)], true, true, Vector2(1, 1))
	# fill the hood's sides down to the dash
	for sd: float in [-1.0, 1.0]:
		var sx: float = CC.x + sd * (rx - 0.006)
		var top := CC.y + ch * 0.18
		var a := Vector3(sx, top, c1.z)
		var b := Vector3(sx, top, c0.z)
		var c := Vector3(sx, _dt - 0.04, c0.z)
		var d := Vector3(sx, _dt - 0.04, c1.z)
		_q(g, k, a, b, c, d, Vector3(sx + sd, a.y, a.z))
	# the backing behind the gauges
	_panel(g, "black", xf * Transform3D(Basis(), Vector3(0, 0, -0.012)), rx * 2.0, ry * 1.7)
	if st.kind in ["lux", "sport", "classic_lux"]:
		var sp := PackedVector3Array()
		for i in 15:
			var a := PI * i / 14.0
			sp.append(Vector3(CC.x + cos(a) * (rx - 0.006), CC.y + sin(a) * (ry * 0.75 - 0.006) + ch * 0.18, c1.z + 0.002))
		g.tube("stitch", sp, 0.0016, 3, false, Vector3.BACK)
	# shift lights on the hood's lip, where the wheel doesn't carry them
	if st.get("shift_leds", false) and not (race or st.wheel == "flat"):
		var lxf := _face(Vector3(CC.x, CC.y + ry * 0.75 + ch * 0.18 - 0.008, c1.z + 0.002), eye)
		_panel(g, "leds", lxf, cw * 0.7, 0.012)
	# race cars: a carbon display panel for the data screen and a pit-limiter light
	if race:
		g.box("carbon", xf * Transform3D(Basis(), Vector3(0, -ch * 0.5 - 0.03, -0.01)), Vector3(cw + 0.08, 0.05, 0.02), 0.004)


func _centre(g) -> void:
	var cx := _cx
	var race: bool = st.kind == "race"
	var wy := W.y
	var sy := wy - 0.08
	var sz := _zr + 0.03
	# the centre stack: a panel tilted back toward the driver
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-12.0))
	var sk := "piano" if st.kind in ["lux", "ev", "eco", "sport"] else ("wood" if st.kind in ["classic", "classic_lux"] else ("carbon" if race else "plastic"))
	var sxf := Transform3D(tilt, Vector3(cx, sy, sz))
	g.box(sk, sxf, Vector3(0.24, 0.2, 0.03), 0.01)
	if race:
		# the switch panel: rows of guarded toggles, the ignition and starter, a fire switch
		var px := Transform3D(tilt, Vector3(cx, sy, sz + 0.017))
		g.box("plate", px, Vector3(0.22, 0.17, 0.004), 0.0)
		for row in 2:
			for i in 4:
				var b := px * Transform3D(Basis(Vector3.RIGHT, 0.4), Vector3(-0.075 + i * 0.05, 0.045 - row * 0.05, 0.006))
				g.box("black", b, Vector3(0.022, 0.016, 0.008), 0.002)
				g.tube("alu", PackedVector3Array([b.origin, b.origin + b.basis.y * 0.002 + b.basis.z * 0.018]), 0.0025, 6, true)
				g.disc("lit" if (row + i) % 3 == 0 else "glow", px * Transform3D(Basis(Vector3.UP, PI), Vector3(-0.075 + i * 0.05, 0.065 - row * 0.05, 0.003)), 0.003, 8)
		g.lathe("red", px * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, -0.06, 0.0)), PackedVector2Array([
			Vector2(0.001, 0), Vector2(0.018, 0), Vector2(0.018, 0.008), Vector2(0.015, 0.012), Vector2(0.001, 0.013)]), 16)
		g.lathe("yellow", px * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.07, -0.06, 0.0)), PackedVector2Array([
			Vector2(0.001, 0), Vector2(0.013, 0), Vector2(0.013, 0.01), Vector2(0.001, 0.011)]), 12)
	else:
		# the screen, or a radio in older and plainer cars
		var tall: bool = st.kind in ["ev"] or (st.kind == "lux" and st.trim >= 3)
		var w := 0.2 if not tall else 0.16
		var h := 0.12 if not tall else 0.18
		if st.kind in ["classic", "classic_lux"]:
			w = 0.18
			h = 0.05
		var scr := Transform3D(tilt, Vector3(cx, sy + (0.02 if not tall else 0.0), sz + 0.0165))
		screen.set_shader_parameter("kind", 1 if st.kind in ["classic", "classic_lux", "truck"] or (st.kind == "eco" and st.trim < 2) else 0)
		screen.set_shader_parameter("aspect", w / h)
		_panel(g, "screen", scr, w, h)
		g.box("chrome" if st.kind in ["classic", "classic_lux"] else "piano", scr * Transform3D(Basis(), Vector3(0, 0, -0.003)), Vector3(w + 0.012, h + 0.012, 0.004), 0.004)
		# climate knobs under it
		for i in 3:
			var kx := -0.07 + i * 0.07
			var kxf := scr * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(kx, -h * 0.5 - 0.035, 0.0))
			var km := "chrome" if st.kind in ["classic", "classic_lux"] else "alu"
			if i == 1 and st.kind in ["lux", "sport"]:
				km = "red"
			g.lathe(km, kxf, PackedVector2Array([Vector2(0.001, 0), Vector2(0.016, 0), Vector2(0.017, 0.012), Vector2(0.014, 0.018), Vector2(0.001, 0.019)]), 16)
	# the console between the seats, its armrest, and the gear selector
	var ck := "leather" if st.kind in ["lux", "classic_lux", "ev"] else ("carbon" if race else "plastic")
	var c_front := _zr + 0.05
	var c_back := eye.z + 0.3
	var c_top := _seat.y + 0.12
	var prof: Array = [Vector2(c_front, sy - 0.11), Vector2(c_front + 0.08, c_top + 0.03), Vector2(c_back, c_top + 0.05), Vector2(c_back, _F), Vector2(c_front - 0.04, _F)]
	var cp := PackedVector2Array()
	for q in prof:
		cp.append(Vector2(-q.x, q.y))
	# swept across a narrow width: the console tunnel
	g.sweep(ck, cp, _across(cx - 0.11, cx + 0.11, 2), true, true, Vector2(2, 2))
	# a trim panel on its top around the selector
	var tk := "carbon" if st.get("carbon", false) else ("wood" if st.get("wood", false) else ("alu" if st.trim >= 2 else "plastic_lt"))
	var top_a := Vector3(cx, c_top + 0.032, lerpf(c_front + 0.08, c_back, 0.18))
	var top_b := Vector3(cx, c_top + 0.045, lerpf(c_front + 0.08, c_back, 0.62))
	var tb := Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK)
	var ang := atan2(top_b.y - top_a.y, top_b.z - top_a.z)
	g.box(tk, Transform3D(Basis(Vector3.RIGHT, -ang), (top_a + top_b) * 0.5 + Vector3(0, 0.004, 0)), Vector3(0.17, 0.006, top_a.distance_to(top_b)), 0.003, Vector2(3, 3))
	# armrest
	if not race:
		g.box("leather" if st.kind != "eco" else "cloth", Transform3D(tb, Vector3(cx, c_top + 0.075, c_back - 0.12)), Vector3(0.18, 0.05, 0.24), 0.02, Vector2(2, 2))
	var gp := (top_a + top_b) * 0.5 + Vector3(0, 0.01, 0)
	match st.kind:
		"lux":
			# exotic: a bridge of gear buttons (R, launch, auto) instead of a lever
			for i in 3:
				var bx := gp + Vector3(-0.045 + i * 0.045, 0.012, 0)
				g.box("alu", Transform3D(tb, bx), Vector3(0.036, 0.014, 0.05), 0.006)
				g.box("lit" if i != 0 else "red", Transform3D(tb, bx + Vector3(0, 0.0075, 0)), Vector3(0.02, 0.002, 0.008))
			g.tube("carbon", PackedVector3Array([gp + Vector3(-0.08, 0.0, 0.04), gp + Vector3(-0.08, 0.03, 0.0), gp + Vector3(0.08, 0.03, 0.0), gp + Vector3(0.08, 0.0, 0.04)]), 0.006, 6, true, Vector3.BACK)
		"race":
			# a sequential lever with a big knob
			g.tube("alu", PackedVector3Array([gp, gp + Vector3(0, 0.16, -0.02)]), 0.008, 8, true)
			g.lathe("black", Transform3D(Basis(), gp + Vector3(0, 0.15, -0.02)), PackedVector2Array([Vector2(0.001, 0), Vector2(0.02, 0.01), Vector2(0.022, 0.04), Vector2(0.001, 0.05)]), 12)
		"classic", "classic_lux":
			# a chrome stick with a wooden ball and a leather boot
			g.lathe("leather2", Transform3D(Basis(), gp), PackedVector2Array([Vector2(0.05, 0), Vector2(0.035, 0.02), Vector2(0.02, 0.05), Vector2(0.008, 0.07)]), 12)
			g.tube("chrome", PackedVector3Array([gp, gp + Vector3(0, 0.17, 0.01)]), 0.006, 8, true)
			var bb := gp + Vector3(0, 0.19, 0.01)
			g.lathe("wood", Transform3D(Basis(), bb - Vector3(0, 0.022, 0)), PackedVector2Array([Vector2(0.001, 0), Vector2(0.016, 0.006), Vector2(0.023, 0.022), Vector2(0.016, 0.038), Vector2(0.001, 0.044)]), 14)
		_:
			# a selector with a leather boot and a stitched knob
			g.lathe("leather2", Transform3D(Basis(), gp), PackedVector2Array([Vector2(0.045, 0), Vector2(0.03, 0.02), Vector2(0.015, 0.05), Vector2(0.01, 0.07)]), 12)
			g.lathe("leather", Transform3D(Basis(), gp + Vector3(0, 0.07, 0)), PackedVector2Array([Vector2(0.001, 0), Vector2(0.015, 0.004), Vector2(0.022, 0.03), Vector2(0.02, 0.05), Vector2(0.001, 0.056)]), 12)
	# a red starter button on the console in exotics and sports cars (race cars carry theirs above)
	if st.kind in ["lux", "sport"]:
		g.lathe("red", Transform3D(Basis(), top_a + Vector3(0.05 * -_side, 0.004, 0.01)), PackedVector2Array([Vector2(0.001, 0), Vector2(0.014, 0), Vector2(0.014, 0.006), Vector2(0.011, 0.009), Vector2(0.001, 0.01)]), 14)
		g.lathe("chrome", Transform3D(Basis(), top_a + Vector3(0.05 * -_side, 0.001, 0.01)), PackedVector2Array([Vector2(0.013, 0), Vector2(0.018, 0), Vector2(0.018, 0.005), Vector2(0.013, 0.006)]), 14)


# --------------------------------------------------------------------- doors
func _doors(g) -> void:
	var dk := "leather2"
	var pk := "leather"
	var tk := "plastic_lt"
	match st.kind:
		"lux":
			pk = "quilt" if st.get("quilt", false) else "alcantara"
			tk = "carbon"
		"sport":
			pk = "alcantara" if st.get("alcantara", false) else "leather"
			tk = "carbon" if st.get("carbon", false) else "alu"
		"classic", "classic_lux":
			pk = "quilt" if st.get("quilt", false) else "leather"
			tk = "wood"
		"race":
			dk = "carbon"
			pk = "carbon"
			tk = "carbon"
		"truck":
			dk = "plastic"
			pk = "leather" if st.trim >= 2 else "plastic_lt"
			tk = "alu" if st.trim >= 2 else "plastic"
		"eco":
			dk = "plastic"
			pk = "cloth" if st.get("cloth", false) else "leather"
			tk = "piano" if st.trim >= 1 else "plastic"
		"ev":
			tk = "wood" if st.trim >= 2 else "piano"
	var z0 := _cz + 0.02
	var z1 := minf(_rzb - 0.1, eye.z + 0.7)
	for sd: float in [-1.0, 1.0]:
		var x: float = _cx + sd * _hw
		var inward := Vector3(-sd, 0, 0)
		# the door card from the floor up to the window, with a sill and a top cap
		var a := Vector3(x, _belt - 0.03, z0)
		var b := Vector3(x, _belt - 0.03, z1)
		var c := Vector3(x, _F + 0.04, z1)
		var d := Vector3(x, _F + 0.04, z0)
		# seen from inside, so the left door lists the other way round
		_q(g, dk, a, b, c, d, eye, Rect2(0, 0, 4, 2))
		# the top cap at the window line
		g.box("leather" if st.kind != "race" else "carbon", Transform3D(Basis(), Vector3(x - sd * 0.03, _belt - 0.02, (z0 + z1) * 0.5)), Vector3(0.07, 0.03, z1 - z0), 0.012, Vector2(3, 3))
		# a padded insert, a trim strip and a light line along it
		var ins_y := lerpf(_F, _belt, 0.62)
		var izc := lerpf(z0, z1, 0.55)
		g.box(pk, Transform3D(Basis(), Vector3(x - sd * 0.012, ins_y, izc)), Vector3(0.02, 0.16, (z1 - z0) * 0.62), 0.008, Vector2(5, 5))
		g.box(tk, Transform3D(Basis(), Vector3(x - sd * 0.02, ins_y + 0.105, izc)), Vector3(0.01, 0.025, (z1 - z0) * 0.7), 0.004, Vector2(3, 3))
		if st.kind in ["lux", "sport", "ev", "classic_lux"] or st.trim >= 3:
			g.box("glow", Transform3D(Basis(), Vector3(x - sd * 0.026, ins_y + 0.088, izc)), Vector3(0.002, 0.004, (z1 - z0) * 0.66))
		# the armrest and the pull
		var ar := Vector3(x - sd * 0.06, lerpf(_F, _belt, 0.38), lerpf(z0, z1, 0.6))
		g.box("leather" if st.kind != "race" else "carbon", Transform3D(Basis(), ar), Vector3(0.09, 0.05, (z1 - z0) * 0.4), 0.02, Vector2(3, 3))
		if st.kind == "race":
			# a fabric loop to pull the door
			g.tube("belt", PackedVector3Array([ar + Vector3(sd * 0.03, 0.06, -0.06), ar + inward * 0.03 + Vector3(0, 0.1, -0.02), ar + Vector3(sd * 0.03, 0.06, 0.06)]), 0.006, 4, false)
		else:
			var hz := lerpf(z0, z1, 0.32)
			var hy := lerpf(_F, _belt, 0.7)
			var hm := "chrome" if st.kind in ["classic", "classic_lux", "lux"] else "alu"
			g.tube(hm, PackedVector3Array([Vector3(x - sd * 0.015, hy, hz - 0.05), Vector3(x - sd * 0.035, hy, hz - 0.03), Vector3(x - sd * 0.035, hy, hz + 0.05), Vector3(x - sd * 0.015, hy, hz + 0.07)]), 0.006, 6, true)
			# window switches on the armrest
			for i in 2:
				g.box("black", Transform3D(Basis(), ar + Vector3(0, 0.028, -0.06 + i * 0.03)), Vector3(0.025, 0.006, 0.018), 0.003)
		# a speaker low on the front of the door: turned metal ring and a grille
		if st.kind != "race":
			var spk := Transform3D(Basis(Vector3.UP, -sd * PI * 0.5), Vector3(x - sd * 0.021, lerpf(_F, _belt, 0.2), lerpf(z0, z1, 0.22)))
			var r := 0.065 if st.kind != "eco" else 0.055
			g.disc("grille", spk * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), r, 18)
			g.lathe("alu" if st.kind in ["lux", "sport", "ev"] else "plastic_lt", spk * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO), PackedVector2Array([Vector2(r, 0), Vector2(r + 0.01, 0.002), Vector2(r + 0.01, 0.006), Vector2(r, 0.007)]), 20)
		# the sill
		g.box("alu" if st.kind in ["lux", "sport", "race"] else "plastic", Transform3D(Basis(), Vector3(x - sd * 0.04, _F + 0.05, (z0 + z1) * 0.5)), Vector3(0.08, 0.04, z1 - z0), 0.01, Vector2(4, 4))
		# the kick panel ahead of the door, into the footwell
		var kk := Vector3(x, _F + 0.04, z0)
		var kt := Vector3(x, _belt - 0.03, z0)
		var kc := Vector3(x - sd * 0.25, _cy - 0.1, _cz - 0.06)
		var kf := Vector3(x - sd * 0.25, _F + 0.1, _cz - 0.06)
		_q(g, "plastic", kt, kc, kf, kk, eye)


# ------------------------------------------------------------ floor and seats
func _floor_and_seats(g) -> void:
	var z0 := _cz - 0.1
	var z1 := _rzb
	var x0 := _cx - _hw
	var x1 := _cx + _hw
	_q(g, "carpet", Vector3(x0, _F, z0), Vector3(x1, _F, z0), Vector3(x1, _F, z1), Vector3(x0, _F, z1), eye, Rect2(0, 0, (x1 - x0), (z1 - z0)))
	# a footrest by the pedals and floor mats with a metal heel plate
	for sx: float in [_xd, _xp]:
		g.box("rubber" if st.kind in ["eco", "truck"] else "carpet", Transform3D(Basis(), Vector3(sx, _F + 0.006, lerpf(z0, eye.z, 0.45))), Vector3(0.42, 0.01, 0.55), 0.01, Vector2(2, 2))
	g.box("alu", Transform3D(Basis(), Vector3(_xd + 0.05 * -_side, _F + 0.013, lerpf(z0, eye.z, 0.45) - 0.1)), Vector3(0.16, 0.003, 0.12), 0.0, Vector2(4, 4))
	for sx: float in [_xd, _xp]:
		_seat_at(g, Vector3(sx, _seat.y, _seat.z), sx == _xd)
	# behind the seats: a bulkhead or the rear bench, so nothing outside shows through
	var bz := minf(_seat.z + 0.42, _rzb - 0.05)
	var bk := "carpet" if st.kind in ["lux", "race", "sport"] else "leather2"
	_q(g, bk, Vector3(x1, _belt, bz), Vector3(x0, _belt, bz), Vector3(x0, _F, bz), Vector3(x1, _F, bz), eye, Rect2(0, 0, 3, 2))


func _seat_at(g, hp: Vector3, driver_seat: bool) -> void:
	var race: bool = st.kind == "race"
	var bucket: bool = race or st.kind == "lux" or (st.kind == "sport" and st.trim >= 2)
	var sk := "leather"
	var ik := "quilt" if st.get("quilt", false) else ("alcantara" if st.get("alcantara", false) else "leather")
	if st.kind == "eco" and st.get("cloth", false):
		sk = "leather2"
		ik = "cloth"
	if race:
		sk = "carbon"
		ik = "alcantara"
	var w := 0.5 if not race else 0.46
	# cushion
	var cush := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(8.0)), hp + Vector3(0, -0.06, -0.18))
	g.box(sk, cush, Vector3(w, 0.1, 0.48), 0.04, Vector2(3, 3))
	g.box(ik, cush * Transform3D(Basis(), Vector3(0, 0.052, 0.02)), Vector3(w * 0.52, 0.012, 0.4), 0.006, Vector2(3, 3))
	# backrest: a curved shell with bolsters, leaning back
	var lean := deg_to_rad(16.0 if not race else 10.0)
	var bb := Basis(Vector3.RIGHT, -lean)
	var back := Transform3D(bb, hp + Vector3(0, 0.3, 0.08))
	var bprof := PackedVector2Array()
	var half := w * 0.5
	var bol := 0.09 if bucket else 0.05
	for q in [Vector2(-half, 0.0), Vector2(-half - 0.01, -bol), Vector2(-half + 0.07, -bol * 0.8), Vector2(-half + 0.1, -0.01),
		Vector2(half - 0.1, -0.01), Vector2(half - 0.07, -bol * 0.8), Vector2(half + 0.01, -bol), Vector2(half, 0.0), Vector2(half - 0.03, 0.06), Vector2(-half + 0.03, 0.06)]:
		bprof.append(Vector2(q.x, -q.y))
	# the profile is in (x across, forward): sweep it up the seat back
	var bpath := []
	var hgt := 0.62 if bucket else 0.56
	for i in 5:
		var t := float(i) / 4.0
		var narrow := 1.0 - 0.18 * t * t
		var o := back * Vector3(0, -0.3 + hgt * t, 0)
		bpath.append(Transform3D(Basis(bb.x * narrow, -bb.z, bb.y), o))
	g.sweep(sk, bprof, bpath, true, true, Vector2(3, 3))
	# the centre panel (quilted in exotics) and its stitching
	var cp := back * Transform3D(Basis(), Vector3(0, -0.03, -0.012))
	g.box(ik, cp, Vector3(w * 0.5, hgt * 0.72, 0.014), 0.008, Vector2(3, 3))
	if not race:
		for sx: float in [-1.0, 1.0]:
			g.box("stitch", cp * Transform3D(Basis(), Vector3(sx * w * 0.26, 0.0, -0.007)), Vector3(0.003, hgt * 0.7, 0.002))
	# headrest: built into a bucket (with the slot for the harness), separate on others
	var top := back * Vector3(0, -0.3 + hgt, 0)
	if bucket:
		g.box(sk, Transform3D(bb, top + bb.y * 0.1), Vector3(w * 0.62, 0.2, 0.09), 0.04, Vector2(3, 3))
		if race:
			for sx: float in [-1.0, 1.0]:
				g.box("black", Transform3D(bb, top + bb.y * 0.04 + bb.x * sx * 0.08 - bb.z * 0.046), Vector3(0.06, 0.02, 0.002))
		elif st.kind == "lux":
			# an embossed badge on the headrest in the stitch colour
			g.disc("stitch", Transform3D(bb, top + bb.y * 0.11 - bb.z * 0.046) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), 0.03, 16)
	else:
		for sx: float in [-1.0, 1.0]:
			g.tube("chrome", PackedVector3Array([top + bb.x * sx * 0.06, top + bb.x * sx * 0.06 + bb.y * 0.08]), 0.005, 6, false)
		g.box(sk, Transform3D(bb, top + bb.y * 0.15), Vector3(0.26, 0.15, 0.08), 0.035, Vector2(3, 3))
	# race harness: two shoulder straps, lap belts and a buckle
	if race:
		var buckle := hp + Vector3(0, 0.03, -0.25)
		for sx: float in [-1.0, 1.0]:
			var s0 := top + bb.x * sx * 0.08 - bb.z * 0.05
			g.sweep("belt", PackedVector2Array([Vector2(-0.025, -0.002), Vector2(0.025, -0.002), Vector2(0.025, 0.002), Vector2(-0.025, 0.002)]),
				Geo.frames(PackedVector3Array([s0, hp + Vector3(sx * 0.08, 0.42, -0.12), buckle + Vector3(sx * 0.03, 0.06, 0)]), Vector3.BACK), true, false)
			g.sweep("belt", PackedVector2Array([Vector2(-0.025, -0.002), Vector2(0.025, -0.002), Vector2(0.025, 0.002), Vector2(-0.025, 0.002)]),
				Geo.frames(PackedVector3Array([hp + Vector3(sx * 0.24, 0.0, 0.0), hp + Vector3(sx * 0.15, 0.08, -0.15), buckle + Vector3(sx * 0.02, 0, 0)]), Vector3.UP), true, false)
		g.lathe("alu", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), buckle), PackedVector2Array([Vector2(0.001, -0.01), Vector2(0.035, -0.01), Vector2(0.035, 0.01), Vector2(0.001, 0.012)]), 16)
	# the seat rails
	for sx: float in [-1.0, 1.0]:
		g.box("black", Transform3D(Basis(), Vector3(hp.x + sx * w * 0.32, _F + 0.03, hp.z - 0.15)), Vector3(0.025, 0.03, 0.5), 0.004)


# ------------------------------------------------------- roof, pillars, mirror
func _roof(g) -> void:
	var hk := "headliner"
	var pk := "headliner" if not st.kind in ["lux", "race", "sport"] else "alcantara"
	var gy0 := _cy + 0.01
	var hwc := _hw * 0.93
	var hwt := _hwr * 0.95
	var bl := Vector3(_cx - hwc, gy0, _cz)
	var br := Vector3(_cx + hwc, gy0, _cz)
	var tl := Vector3(_cx - hwt, _ry - 0.035, _rzf)
	var tr := Vector3(_cx + hwt, _ry - 0.035, _rzf)
	# A-pillars: a rounded wedge along each windscreen edge
	for e in [[bl, tl, -1.0], [br, tr, 1.0]]:
		var p0: Vector3 = e[0]
		var p1: Vector3 = e[1]
		var sd: float = e[2]
		var pts := PackedVector3Array([p0 + Vector3(sd * 0.035, 0, 0), p1 + Vector3(sd * 0.045, 0, 0)])
		# a broad, flat trim turned toward the cabin, like a real pillar cover, not a round bar
		var prof := Geo.rrect(0.044, 0.016, 0.012, 2)
		var turn := Transform2D(-sd * 0.45, Vector2.ZERO)
		for i in prof.size():
			prof[i] = turn * prof[i]
		var fr := Geo.frames(pts, Vector3.UP)
		g.sweep(pk, prof, fr, true, true, Vector2(2, 2))
		# a grab handle and a tweeter on the pillar's foot
		if st.kind != "race":
			var tw := p0.lerp(p1, 0.12) + Vector3(-sd * 0.03, 0, 0.02)
			g.disc("grille", _face(tw, eye) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), 0.016, 10)
	# the roof lining from the windscreen header to the back, gently domed
	var lprof := PackedVector2Array()
	var nseg := 8
	for i in nseg + 1:
		var t := float(i) / nseg
		var x := lerpf(-_hwr, _hwr, t)
		lprof.append(Vector2(x, -0.03 - 0.035 * sin(t * PI)))
	var lfr := []
	for z: float in [_rzf - 0.02, _rzb + 0.05]:
		lfr.append(Transform3D(Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK), Vector3(_cx, _ry, z)))
	g.sweep(hk, lprof, lfr, false, false, Vector2(2, 2))
	# the header rail across the top of the windscreen and roof rails down the sides
	g.box(pk, Transform3D(Basis(), Vector3(_cx, _ry - 0.045, _rzf + 0.015)), Vector3(_hwr * 2.0, 0.03, 0.05), 0.012, Vector2(2, 2))
	for sd: float in [-1.0, 1.0]:
		g.box(pk, Transform3D(Basis(), Vector3(_cx + sd * (_hwr - 0.02), _ry - 0.07, (_rzf + _rzb) * 0.5)), Vector3(0.04, 0.035, _rzb - _rzf), 0.014, Vector2(2, 2))
		# B-pillar behind the doors
		var bz := minf(_rzb - 0.1, eye.z + 0.7)
		var b0 := Vector3(_cx + sd * _hw, _belt - 0.02, bz)
		var b1 := Vector3(_cx + sd * (_hwr - 0.01), _ry - 0.06, bz + 0.05)
		var bprof := Geo.rrect(0.05, 0.022, 0.014, 2)
		g.sweep(pk, bprof, Geo.frames(PackedVector3Array([b0, b1]), Vector3.BACK), true, false, Vector2(2, 2))
		# a frame of the side window: a thin top rail from the A-pillar back
		# sun visors (not in race cars)
		if st.kind != "race":
			var vx: float = _cx + sd * (_hwr * 0.5)
			var vxf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(4.0)), Vector3(vx, _ry - 0.066, _rzf + 0.1))
			g.box(hk, vxf, Vector3(_hwr * 0.7, 0.014, 0.16), 0.007, Vector2(2, 2))
			g.box("chrome", vxf * Transform3D(Basis(), Vector3(-sd * _hwr * 0.37, 0.0, 0.0)), Vector3(0.012, 0.03, 0.02))
	# the roof console: map lights and, in race cars, the fire-system pull
	# (flush with the lining and in its colour, so it doesn't read as a slab over the mirror)
	var con := Transform3D(Basis(), Vector3(_cx, _ry - 0.068, _rzf + 0.2))
	g.box(pk, con, Vector3(0.16, 0.014, 0.1), 0.007)
	for sx: float in [-1.0, 1.0]:
		g.box("plastic_lt", con * Transform3D(Basis(), Vector3(sx * 0.045, -0.0075, 0.0)), Vector3(0.04, 0.002, 0.024), 0.001)
	if st.kind == "race":
		g.lathe("red", con * Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0, -0.008, -0.03)), PackedVector2Array([Vector2(0.001, 0), Vector2(0.007, 0), Vector2(0.007, 0.018), Vector2(0.012, 0.024), Vector2(0.001, 0.027)]), 12)
	# the rear view mirror on its stem
	# half a metre ahead of the eyes, hung from the glass
	var mz := minf(eye.z - 0.5, _rzf + 0.1)
	var my := minf(_cy + (mz - _cz) * _slope - 0.06, eye.y + 0.06)
	var mxf := _face(Vector3(_cx, my, mz), eye + Vector3(0, 0.02, 0))
	var stem := Vector3(_cx, _cy + (mz - 0.04 - _cz) * _slope + 0.005, mz - 0.04)
	g.tube("black", PackedVector3Array([stem, Vector3(_cx, my + 0.02, mz - 0.01)]), 0.007, 6, false)
	g.box("black", mxf * Transform3D(Basis(), Vector3(0, 0, -0.012)), Vector3(0.23, 0.064, 0.02), 0.02)
	# the mirror's glass is a mesh of its own so its picture stays sharp when the cabin is softened;
	# a matching cut-out on the cabin layer clears the softened cabin from in front of it
	var gf := Geo.new()
	_panel(gf, "mirror", mxf * Transform3D(Basis(), Vector3(0, 0, -0.001)), 0.214, 0.05)
	_mirror_face = MeshInstance3D.new()
	_mirror_face.name = "MirrorFace"
	_mirror_face.mesh = gf.commit(mats)
	_mirror_face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mirror_face)
	var gh := Geo.new()
	_panel(gh, "hole", mxf * Transform3D(Basis(), Vector3(0, 0, -0.0005)), 0.214, 0.05)
	_mirror_hole = MeshInstance3D.new()
	_mirror_hole.name = "MirrorHole"
	_mirror_hole.mesh = gh.commit({"hole": _hole_mat()})
	_mirror_hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mirror_hole.layers = CABIN_LAYER
	_mirror_hole.visible = false
	add_child(_mirror_hole)
	mirror.set_shader_parameter("aspect", 0.214 / 0.05)
	_mirror_xf = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-1.5)), Vector3(_cx, my + 0.01, mz))
	mirror_vp = SubViewport.new()
	mirror_vp.size = Vector2i(320, 76)
	mirror_vp.transparent_bg = false
	mirror_vp.msaa_3d = Viewport.MSAA_DISABLED
	mirror_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	mirror_vp.positional_shadow_atlas_size = 0
	mirror_vp.mesh_lod_threshold = 4.0
	mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(mirror_vp)
	mirror_cam = Camera3D.new()
	mirror_cam.fov = 11.0
	# (update 129, Jesse: the mirror was still broken; it showed a drawn grey road with a dashed line
	# on the rally stage) the mirror now draws the real world behind: the road, the scenery and the
	# cars, under the race's own sky and light. Its near plane starts just past the car's own tail,
	# so the car's body, the cabin and the driver never get in the way.
	mirror_cam.near = clampf(_tail_z() - mz + 0.15, 0.5, 6.0)
	mirror_cam.far = 80.0   # (fps) the road behind within 80 m: a longer view cost half as many triangles again
	mirror_cam.cull_mask = 0xFFFFF & ~CABIN_LAYER & ~SUN_LAYER
	mirror_vp.add_child(mirror_cam)
	mirror_cam.current = true
	mirror.set_shader_parameter("view", mirror_vp.get_texture())


func _cage(g) -> void:
	var ck := "cage"
	mats["cage"] = Look._std(Color(0.85, 0.85, 0.87) if hash(str(car.car_id)) % 2 == 0 else st.paint, 0.45, 0.3)
	var r := 0.022
	var hz := _seat.z + 0.32
	var xl := _cx - _hw + 0.06
	var xr := _cx + _hw - 0.06
	var top := _ry - 0.08
	# main hoop behind the seats
	g.tube(ck, PackedVector3Array([Vector3(xl, _F, hz), Vector3(xl, top - 0.08, hz), Vector3(xl + 0.08, top, hz), Vector3(xr - 0.08, top, hz), Vector3(xr, top - 0.08, hz), Vector3(xr, _F, hz)]), r, 10, false, Vector3.BACK)
	# A-pillar bars and the roof bars between them
	var fz := _rzf + 0.06
	for sd: float in [-1.0, 1.0]:
		var x: float = _cx + sd * (_hw - 0.07)
		var xt: float = _cx + sd * (_hwr - 0.06)
		g.tube(ck, PackedVector3Array([Vector3(x, _F + 0.05, _cz + 0.12), Vector3(x, _cy + 0.02, _cz + 0.12), Vector3(xt, top, fz), Vector3(xt, top, hz)]), r, 10, false, Vector3(sd, 0, 0))
		# door bars: an X across the door
		g.tube(ck, PackedVector3Array([Vector3(x, _F + 0.12, _cz + 0.2), Vector3(x + sd * 0.01, _belt - 0.06, hz - 0.05)]), r * 0.9, 8, false)
		g.tube(ck, PackedVector3Array([Vector3(x, _belt - 0.06, _cz + 0.2), Vector3(x + sd * 0.01, _F + 0.12, hz - 0.05)]), r * 0.9, 8, false)
	# the dash bar under the windscreen and a diagonal in the hoop
	g.tube(ck, PackedVector3Array([Vector3(xl + 0.02, _cy - 0.06, _cz + 0.12), Vector3(xr - 0.02, _cy - 0.06, _cz + 0.12)]), r * 0.9, 8, false)
	g.tube(ck, PackedVector3Array([Vector3(xl, top - 0.06, hz), Vector3(xr, _F + 0.1, hz)]), r * 0.9, 8, false)
	# padding on the bar beside the driver's head
	var pad := Vector3(_cx + _side * (_hw - 0.07), eye.y - 0.02, eye.z + 0.2)
	g.box("rubber", Transform3D(Basis(), pad), Vector3(0.06, 0.07, 0.3), 0.03)
	# a window net on the driver's side
	var nx := _cx + _side * (_hw + 0.01)
	# woven straps rather than a fine mesh, which shimmers on a phone screen
	var ny0 := _belt
	var ny1 := _ry - 0.1
	var nz0 := eye.z - 0.2
	var nz1 := eye.z + 0.3
	for i in 6:
		var z := lerpf(nz0, nz1, i / 5.0)
		g.box("rubber", Transform3D(Basis(), Vector3(nx, (ny0 + ny1) * 0.5, z)), Vector3(0.008, ny1 - ny0, 0.016), 0.003)
	for i in 5:
		var y := lerpf(ny0, ny1, i / 4.0)
		g.box("rubber", Transform3D(Basis(), Vector3(nx - _side * 0.004, y, (nz0 + nz1) * 0.5)), Vector3(0.008, 0.016, nz1 - nz0), 0.003)
	# a fire extinguisher by the passenger's seat
	var fe := Vector3(_xp, _F + 0.12, _seat.z - 0.48)
	g.tube("red", PackedVector3Array([fe + Vector3(-0.15, 0, 0), fe + Vector3(0.15, 0, 0)]), 0.045, 12, true, Vector3.UP)
	g.box("alu", Transform3D(Basis(), fe + Vector3(-0.2, 0, 0)), Vector3(0.06, 0.05, 0.05), 0.01)


# ---------------------------------------------------------------- the wheel
func _wheel(g) -> void:
	var R := wheel_r
	var I := Transform3D()   # the wheel's own space: x right, y up, z toward the driver
	var grip := "leather"
	var rr := 0.017
	match st.wheel:
		"flat", "race":
			grip = "alcantara"
		"wood":
			grip = "wood"
			rr = 0.012
		"truck":
			rr = 0.02
		"rally":
			grip = "alcantara"
			rr = 0.018
	# the rim
	var pts: PackedVector3Array
	match st.wheel:
		"flat":
			pts = Geo.squircle_pts(I, R, R * 0.92, 2.4, 40, 0.24)
		"race":
			pts = Geo.squircle_pts(I, R * 1.12, R * 0.7, 3.2, 40, 0.0)
		"ev":
			pts = Geo.squircle_pts(I, R * 1.05, R * 0.85, 3.0, 40, 0.18)
		_:
			pts = Geo.squircle_pts(I, R, R, 2.0, 40, 0.0)
	pts.append(pts[0])
	var ring := PackedVector3Array()
	for p in pts:
		ring.append(p)
	var rim_prof := Geo.circle(rr, 10)
	var fr := Geo.frames(ring, Vector3(0, 0, 1))
	# keep the profile's y pointing toward the driver all round
	for i in fr.size():
		var f: Transform3D = fr[i]
		var t := f.basis.z
		var y := Vector3(0, 0, 1)
		var x := y.cross(t).normalized()
		fr[i] = Transform3D(Basis(x, y, t), f.origin)
	g.sweep(grip, rim_prof, fr, true, false, Vector2(4, 4))
	# leather on the thumb grips of sporty wheels, alcantara round the top, a centre marker
	if st.wheel in ["flat", "sport", "rally"]:
		var top := PackedVector3Array()
		for i in 7:
			var a := PI * 0.5 + (i - 3) * 0.035
			top.append(Vector3(cos(a) * R * (0.98 if st.wheel != "flat" else 0.97), sin(a) * R * (0.92 if st.wheel == "flat" else 1.0), 0))
		g.tube("yellow" if st.wheel == "rally" else "red", top, rr + 0.0012, 10, false, Vector3.BACK)
	if st.wheel in ["flat", "sport"]:
		# stitching along the rim's inner edge
		var inner := PackedVector3Array()
		for p in pts:
			inner.append(p * (1.0 - (rr * 0.9) / R) + Vector3(0, 0, 0.004))
		g.tube("stitch", inner, 0.0015, 3, false, Vector3.BACK)
	if st.wheel == "race":
		# grips on the sides
		for sx: float in [-1.0, 1.0]:
			g.tube("rubber", PackedVector3Array([Vector3(sx * R * 1.1, -R * 0.45, 0), Vector3(sx * R * 1.13, 0.0, 0), Vector3(sx * R * 1.1, R * 0.45, 0)]), rr + 0.006, 10, true, Vector3.BACK)
	# spokes
	var sk := "alu"
	match st.wheel:
		"flat", "race":
			sk = "carbon"
		"eco", "truck", "ev":
			sk = "plastic"
		"wood":
			sk = "alu"   # brushed alloy reads better than chrome with no reflections
	var spokes := [0.0, PI] if st.wheel != "truck" else [0.0, PI, -PI * 0.35, -PI * 0.65]
	if st.wheel in ["flat", "sport", "eco", "ev", "wood"]:
		spokes.append(-PI * 0.5)
	if st.wheel == "rally":
		spokes = [PI * 0.17, PI * 0.83, -PI * 0.5]
	# (update 108) modern wheels: two lower spokes in a V, as most road cars have
	if st.wheel in ["eco", "ev", "sport"]:
		spokes = [0.0, PI, -PI * 0.36, -PI * 0.64]
	var modern: bool = st.wheel in ["flat", "sport", "eco", "ev", "truck"]
	for a: float in spokes:
		var d := Vector3(cos(a), sin(a), 0)
		var sl := R * (1.1 if st.wheel == "race" else 1.0) - rr
		var c := d * (sl * 0.5 + 0.02)
		var w := 0.03 if st.wheel != "wood" else 0.026
		var th := 0.012 if st.wheel != "wood" else 0.004
		var dish := Vector3(0, 0, -0.03) if st.wheel == "rally" else Vector3.ZERO
		var side_spoke := absf(sin(a)) < 0.1
		if modern and side_spoke:
			w = 0.046   # the side spokes carry the switches
		elif modern and a < 0.0:
			w = 0.022
		g.box(sk, Transform3D(Basis(Vector3.BACK, a), c + dish * 0.5), Vector3(sl - 0.02, w, th), 0.005)
		if st.wheel == "wood":
			# a classic's drilled alloy spoke: a row of holes down each blade
			for k in 4:
				var hp := d * (0.05 + k * (sl - 0.075) / 3.6)
				g.disc("black", Transform3D(Basis(Vector3.UP, PI), hp + Vector3(0, 0, th * 0.5 + 0.0008)), 0.0055 - k * 0.0006, 10)
		elif modern and side_spoke and st.wheel != "flat":
			# a glossy switch panel on each side spoke: four buttons with lit symbols
			var pc := d * (R * 0.5) + Vector3(0, 0, 0.0075)
			g.box("piano", Transform3D(Basis(), pc), Vector3(R * 0.34, 0.036, 0.004), 0.004)
			for k in 4:
				var bx := (k % 2) * 2.0 - 1.0
				var by := (k / 2) * 2.0 - 1.0
				var bp := pc + Vector3(bx * R * 0.075, by * 0.009, 0.0028)
				g.box("black", Transform3D(Basis(), bp), Vector3(R * 0.12, 0.014, 0.003), 0.002)
				g.box("lit", Transform3D(Basis(), bp + Vector3(0, 0, 0.0017)), Vector3(0.006, 0.0018, 0.0005))
	# the hub: an airbag pad, or a carbon plate with buttons and a display
	match st.wheel:
		"race":
			var plate := Transform3D(Basis(), Vector3(0, 0, 0.005))
			g.box("carbon", plate, Vector3(R * 1.7, R * 1.05, 0.025), 0.02)
			# the data display in the middle, and rows of coloured buttons and rotary knobs
			_panel(g, "hub_lcd", plate * Transform3D(Basis(), Vector3(0, R * 0.12, 0.0131)), R * 0.72, R * 0.72 / 2.2)
			var cols := ["red", "yellow", "lit", "glow"]
			for i in 4:
				for sx: float in [-1.0, 1.0]:
					var bp := Vector3(sx * (R * 0.55 + (i % 2) * R * 0.18), R * 0.25 - (i / 2) * R * 0.28, 0.019)
					g.lathe(cols[(i + (1 if sx > 0 else 0)) % cols.size()], Transform3D(Basis(Vector3.RIGHT, PI * 0.5), bp), PackedVector2Array([Vector2(0.001, 0), Vector2(0.009, 0), Vector2(0.009, 0.004), Vector2(0.001, 0.005)]), 10)
			for sx: float in [-1.0, 1.0]:
				var kp := Vector3(sx * R * 0.28, -R * 0.3, 0.019)
				g.lathe("alu", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), kp), PackedVector2Array([Vector2(0.001, 0), Vector2(0.014, 0), Vector2(0.013, 0.012), Vector2(0.001, 0.013)]), 12)
			hub_lcd = Look.shader_mat("cluster")
			hub_lcd.set_shader_parameter("kind", 3)
			hub_lcd.set_shader_parameter("aspect", 2.2)
			hub_lcd.set_shader_parameter("redline", _redline)
			hub_lcd.set_shader_parameter("accent", st.accent)
			mats["hub_lcd"] = hub_lcd
		_:
			var hk := "plastic" if st.wheel in ["eco", "truck", "ev", "sport"] else ("leather" if st.wheel == "wood" else "carbon")
			if st.wheel == "flat":
				hk = "carbon"
			var bm := "chrome" if st.wheel == "wood" else ("stitch" if st.kind == "lux" else "alu")
			if st.wheel == "wood":
				# (update 108) a classic: a small chrome boss and horn push, so the dials show over it
				g.lathe("chrome", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -0.008)), PackedVector2Array([
					Vector2(0.034, 0.0), Vector2(0.034, 0.01), Vector2(0.026, 0.022), Vector2(0.001, 0.026)]), 20)
				g.lathe("black", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.0185)), PackedVector2Array([
					Vector2(0.001, 0), Vector2(0.021, 0), Vector2(0.02, 0.003), Vector2(0.001, 0.004)]), 16)
				g.lathe(bm, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.0225)), PackedVector2Array([
					Vector2(0.001, 0), Vector2(0.013, 0), Vector2(0.012, 0.002), Vector2(0.001, 0.003)]), 16)
			else:
				# (update 108) an airbag pad as in a modern car: wider than tall and set low in the
				# wheel, so the dials show in the opening above it
				var pw := R * (0.78 if st.wheel != "truck" else 0.9)
				var ph := R * (0.58 if st.wheel != "truck" else 0.66)
				var pad := Transform3D(Basis(), Vector3(0, -R * 0.1, 0.004))
				g.box(hk, pad, Vector3(pw, ph, 0.034), 0.016)
				g.box(hk, pad * Transform3D(Basis(), Vector3(0, -ph * 0.02, 0.016)), Vector3(pw * 0.86, ph * 0.8, 0.006), 0.012)
				# a badge in the middle
				g.lathe(bm, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), pad.origin + Vector3(0, ph * 0.08, 0.019)), PackedVector2Array([
					Vector2(0.001, 0), Vector2(0.015, 0), Vector2(0.014, 0.003), Vector2(0.001, 0.004)]), 16)
			if st.wheel == "flat":
				# exotics: the drive-mode dial on the lower spoke and lit buttons either side
				g.lathe("red", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -R * 0.55, 0.006)), PackedVector2Array([
					Vector2(0.001, 0), Vector2(0.017, 0), Vector2(0.017, 0.01), Vector2(0.012, 0.014), Vector2(0.001, 0.015)]), 16)
				g.box("lit", Transform3D(Basis(), Vector3(0.008, -R * 0.55, 0.0215)), Vector3(0.004, 0.012, 0.002))
				for sx: float in [-1.0, 1.0]:
					for i in 2:
						g.box("black", Transform3D(Basis(), Vector3(sx * R * 0.55, R * 0.04 - i * 0.03, 0.008)), Vector3(0.026, 0.018, 0.008), 0.004)
						g.box("lit", Transform3D(Basis(), Vector3(sx * R * 0.55, R * 0.04 - i * 0.03, 0.0125)), Vector3(0.012, 0.003, 0.001))
	# shift lights across the top of flat-bottom and race wheels
	if st.wheel in ["flat", "race"] and st.get("shift_leds", false):
		var ly := R * (0.92 if st.wheel == "flat" else 0.7) - rr - 0.012
		_panel(g, "leds", Transform3D(Basis(), Vector3(0, ly, 0.012)), R * 0.95, 0.012)
		g.box("carbon", Transform3D(Basis(), Vector3(0, ly, 0.004)), Vector3(R * 1.02, 0.02, 0.012), 0.004)
	# paddles behind the wheel
	if st.get("paddles", false):
		var pk := "carbon" if st.get("carbon", false) else "alu"
		for sx: float in [-1.0, 1.0]:
			var pp := Transform3D(Basis(Vector3.BACK, sx * 0.25), Vector3(sx * R * 0.72, R * 0.18, -0.035))
			g.box(pk, pp, Vector3(0.11, 0.06, 0.006), 0.02)


# --------------------------------------------------- wipers, glass and lamp
func _wipers() -> void:
	# two arms parked at the foot of the windscreen; they sweep only in the rain
	var hwc := _hw * 0.93
	for i in 2:
		var px := _cx + lerpf(-hwc, hwc, 0.22 if i == 0 else 0.62)
		var piv := Node3D.new()
		var at := Vector3(px, _cy + 0.03, _cz - 0.04)
		# the glass plane: up the windscreen and across
		var up := Vector3(0, _slope, 1).normalized() * Vector3(1, 1, 1)
		up = Vector3(0, up.y, up.z)
		var n := Vector3.RIGHT.cross(up).normalized()
		piv.transform = Transform3D(Basis(Vector3.RIGHT, up, n), at)
		add_child(piv)
		var arm := Node3D.new()
		piv.add_child(arm)
		var g := Geo.new()
		var L := hwc * 0.95
		g.box("black", Transform3D(Basis(), Vector3(L * 0.5, 0, 0.01)), Vector3(L, 0.012, 0.01), 0.003)
		g.box("rubber", Transform3D(Basis(), Vector3(L * 0.55, 0, 0.003)), Vector3(L * 0.85, 0.008, 0.006))
		var mi := MeshInstance3D.new()
		mi.mesh = g.commit(mats)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arm.add_child(mi)
		wipers.append(arm)


func _glass() -> void:
	var hwc := _hw * 0.93
	var hwt := _hwr * 0.95
	var g := Geo.new()
	var bl := Vector3(_cx - hwc, _cy + 0.005, _cz - 0.01)
	var br := Vector3(_cx + hwc, _cy + 0.005, _cz - 0.01)
	var tl := Vector3(_cx - hwt, _ry - 0.03, _rzf - 0.01)
	var tr := Vector3(_cx + hwt, _ry - 0.03, _rzf - 0.01)
	# seen from the driver: top-left, top-right, bottom-right, bottom-left; u across, v down
	_q(g, "glass", tl, tr, br, bl, eye)
	glass_pts = [tl, tr, br, bl]
	var mi := MeshInstance3D.new()
	mi.name = "Glass"
	mi.mesh = g.commit(mats)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.sorting_offset = 1.0
	add_child(mi)
	glass.set_shader_parameter("aspect", (hwc + hwt) / maxf(tl.distance_to(bl), 0.2))
	glass.set_shader_parameter("pivot_a", Vector2(0.22, 0.0))
	glass.set_shader_parameter("pivot_b", Vector2(0.62, 0.0))
	glass.set_shader_parameter("wiper_len", hwc * 0.95 / maxf(tl.distance_to(bl), 0.2))


## A cut-out: where it is the nearest thing, it clears the cabin camera's picture to see-through.
static func _hole_mat() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_sub, depth_draw_always, cull_disabled, shadows_disabled, fog_disabled;
void fragment() {
	// subtracts a full alpha (and colour) from what the cabin camera drew behind it
	ALBEDO = vec3(1.0);
	ALPHA = 1.0;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	# drawn after every other see-through surface in the cabin, so none paints back over it
	m.render_priority = Material.RENDER_PRIORITY_MAX
	return m


## (update 121) Move the cabin to its own layer for the helmet cam's soft focus, or back.
## The glass (rain and wipe marks on it) and the mirror's glass stay on the main layer.
func set_soft(on: bool) -> void:
	_soft = on
	for n in find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi == _mirror_hole or gi == _mirror_face or gi.name == "Glass" or gi.get_parent() == mirror_vp:
			continue
		if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		gi.layers = CABIN_LAYER if on else 1
	if _mirror_hole:
		_mirror_hole.visible = on


func is_soft() -> bool:
	return _soft


# ------------------------------------------------------------ live view
## How far back the car's own body reaches, in its model's space (cars face -Z): the mirror's
## camera starts past it.
func _tail_z() -> float:
	var z := _rzb + 1.2
	for mi in _bodies():
		var bb: AABB = _xf_to_model(mi) * (mi as MeshInstance3D).get_aabb()
		z = maxf(z, bb.end.z)
	return z


## Show the cockpit and cut the glasshouse off the body, or put the body back.
func set_live(on: bool) -> void:
	if on == _live:
		return
	_live = on
	visible = on
	if on:
		_crop()
	else:
		_uncrop()
	if mirror_vp:
		mirror_vp.render_target_update_mode = SubViewport.UPDATE_ONCE if on else SubViewport.UPDATE_DISABLED
		if on:
			_mirror_light()


## The mirror's own light, taken afresh each time the cockpit comes on (the weather can change the
## haze): the race's light and air, and a sun along the race's, in its colour and strength,
## without shadows.
func _mirror_light() -> void:
	# the race's own light, haze and colour, but no sky and no glow to draw a second time: those
	# cost the most for a strip of glass (the sky behind is a plain colour, the haze's)
	var we: Environment = get_world_3d().environment if get_world_3d() else null
	if we != null:
		var me: Environment = we.duplicate()
		me.background_mode = Environment.BG_COLOR
		me.background_color = we.fog_light_color   # the sky behind: the race's haze colour
		me.sky = null
		me.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		if we.ambient_light_source != Environment.AMBIENT_SOURCE_COLOR:
			me.ambient_light_color = we.fog_light_color.lerp(Color(0.8, 0.82, 0.86), 0.4)
		me.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		me.glow_enabled = false
		me.fog_aerial_perspective = 0.0   # (it reads the sky's light, which the mirror doesn't draw)
		me.fog_sky_affect = 0.0
		mirror_cam.environment = me
	if _mirror_sun != null and is_instance_valid(_mirror_sun):
		return
	for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		var sun := l as DirectionalLight3D
		if not sun.visible or not (sun.layers & SUN_LAYER):
			continue
		_mirror_sun = DirectionalLight3D.new()
		_mirror_sun.name = "MirrorSun"
		_mirror_sun.layers = MIRROR_LAYER
		_mirror_sun.light_color = sun.light_color
		_mirror_sun.light_energy = sun.light_energy
		_mirror_sun.light_specular = sun.light_specular
		_mirror_sun.shadow_enabled = false
		sun.add_child(_mirror_sun)
		return


func is_live() -> bool:
	return _live


func _bodies() -> Array:
	var out := []
	for mi in car.model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel") or mi.mesh == null or is_ancestor_of(mi):
			continue
		if mi.get_parent() is Decal:
			continue
		out.append(mi)
	return out


func _xf_to_model(n: Node3D) -> Transform3D:
	var t := Transform3D()
	var p: Node = n
	while p != car.model and p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _crop() -> void:
	_uncrop()
	for mi in _bodies():
		var src: Mesh = mi.mesh
		var cut := _cut(src, _xf_to_model(mi), mi)
		if cut:
			_crops.append([mi, src, cut])
			mi.mesh = cut


func _uncrop() -> void:
	for c in _crops:
		var mi: MeshInstance3D = c[0]
		if is_instance_valid(mi) and mi.mesh == c[2]:
			mi.mesh = c[1]
	_crops.clear()


## The body without the cabin's top half: triangles over the window line inside the cabin go.
## (update 110, Jesse: the left mirror was a black wedge) the body's own door mirrors stand just
## outside the doors by the screen's foot; cutting part of one left a jagged dark sail, so a triangle
## wholly out there, low and forward, stays whole.
func _door_mirror(a: Vector3, b: Vector3, c: Vector3) -> bool:
	for p: Vector3 in [a, b, c]:
		if absf(p.x - _cx) < _hw + 0.03 or p.y > _belt + 0.32 or p.z > _cz + 0.55 or p.z < _cz - 0.35:
			return false
	return true


func _cut(src: Mesh, xf: Transform3D, mi: MeshInstance3D) -> ArrayMesh:
	var y0 := _belt - 0.02
	var z0 := _cz - 0.02
	var z1 := _rzb + 0.25
	var xr := _hw + 0.08
	var out := ArrayMesh.new()
	if src.has_meta("deformable"):
		out.set_meta("deformable", true)
	var any := false
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		var has_idx: bool = idx != null and (idx as PackedInt32Array).size() > 0
		var n: int = (idx as PackedInt32Array).size() if has_idx else v.size()
		var keep := PackedInt32Array()
		for t in range(0, n, 3):
			var i0: int = idx[t] if has_idx else t
			var i1: int = idx[t + 1] if has_idx else t + 1
			var i2: int = idx[t + 2] if has_idx else t + 2
			# (update 107) a triangle goes if any corner is in the cabin's top half, so long thin
			# triangles of a low-poly body don't leave spikes standing in the screen; wider at the
			# glass, so the corners of the body's own screen and pillars stay out of the side windows
			var inside := false
			for vi: int in [i0, i1, i2]:
				var c := xf * v[vi]
				if c.y > y0 + 0.02 and c.z > z0 and c.z < z1 and absf(c.x - _cx) < (xr if c.y < _belt + 0.05 else xr + 0.22):
					inside = true
				# (update 110) well inside the doors a corner near the belt line is the body's own
				# door top reaching in (a long triangle from the wing), which stood over the door card
				# as a dark wedge by the mirror
				elif c.y > _belt - 0.08 and c.z > z0 and c.z < z1 and absf(c.x - _cx) < _hw - 0.04:
					inside = true
			if inside and _door_mirror(xf * v[i0], xf * v[i1], xf * v[i2]):
				inside = false
			if inside:
				any = true
				continue
			keep.append(i0)
			keep.append(i1)
			keep.append(i2)
		if keep.is_empty():
			keep = PackedInt32Array([0, 0, 0])   # keep the surface so material slots still line up
		arr[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m: Material = mi.get_active_material(s)
		out.surface_set_material(out.get_surface_count() - 1, m)
	if not any:
		return null
	out.set_meta("cockpit_src", src)
	return out


## Called every frame by the camera while the cockpit is the view.
func tick(delta: float, _others: Array) -> void:
	if not _live or car == null:
		return
	# a dent replaces the body mesh: cut the new one
	for c in _crops:
		var mi: MeshInstance3D = c[0]
		if is_instance_valid(mi) and mi.mesh != c[2]:
			_crop()
			break
	# the wheel turns with the front wheels
	var lock := deg_to_rad(float(car.spec.get("steer_lock", 32.0)))
	var turn := clampf(float(car.vis_steer) / maxf(lock, 0.01), -1.2, 1.2)
	var ang := -turn * wheel_lock   # vis_steer > 0 turns right: clockwise as the driver sees it
	wheel.transform = wheel_xf * Transform3D(Basis(Vector3.BACK, ang), Vector3.ZERO)
	# gauges
	var kmh := float(car.speed_abs) * 3.6
	var sp := kmh if _units_kmh else kmh / 1.609
	var rpm := float(car.rpm_needle) / 1000.0
	var sh := clampf((rpm / _redline - 0.72) / 0.26, 0.0, 1.0)
	var night: bool = car.night
	for m in [cluster, hub_lcd]:
		if m == null:
			continue
		m.set_shader_parameter("rpm", rpm)
		m.set_shader_parameter("speed", sp)
		m.set_shader_parameter("gear", int(car.gear))
		m.set_shader_parameter("shift", sh if rpm < _redline * 0.985 else 1.0)
		m.set_shader_parameter("night", 1.0 if night else 0.0)
		m.set_shader_parameter("wear", float(car.tyre_wear))
		m.set_shader_parameter("nos", clampf(float(car.nos_t) / 3.5, 0.0, 1.0) if car.nos_t > 0.0 else (1.0 if car.nos_left > 0 else 0.0))
		m.set_shader_parameter("abs_on", 1.0 if car.abs_active else 0.0)
		m.set_shader_parameter("tc_on", 1.0 if car.tc_active else 0.0)
	leds.set_shader_parameter("rpm", sh)
	leds.set_shader_parameter("flash", 1.0 if rpm >= _redline * 0.985 and car.gear > 0 else 0.0)
	var gp: Vector3 = car.global_position
	screen.set_shader_parameter("pos", Vector2(gp.x, gp.z))
	var fwd: Vector3 = -car.global_transform.basis.z
	screen.set_shader_parameter("heading", atan2(fwd.x, -fwd.z))
	screen.set_shader_parameter("night", 1.0 if night else 0.0)
	# night: the light strips glow, the cabin lamp comes on
	var gm: StandardMaterial3D = mats["glow"]
	gm.albedo_color = Color(st.glow) * (1.6 if night else 0.45)
	lamp.light_energy = 0.55 if night else 0.3
	# rain, the wipers and cracks once the car is badly hurt
	glass.set_shader_parameter("rain", rain)
	glass.set_shader_parameter("night", 1.0 if night else 0.0)
	glass.set_shader_parameter("speed", float(car.speed_abs))
	var dmg: Dictionary = car.damage
	glass.set_shader_parameter("crack", clampf((float(dmg.get("body", 0.0)) - 0.45) / 0.45, 0.0, 1.0))
	_wipe_on = rain > 0.01
	if _wipe_on or _wipe > 0.0:
		_wipe += delta * 1.3
		if not _wipe_on and fmod(_wipe, 2.0) < delta * 1.4:
			_wipe = 0.0
	var phase := fmod(_wipe, 2.0)
	var swing := (phase if phase < 1.0 else 2.0 - phase)
	swing = smoothstep(0.0, 1.0, swing)
	var wa := swing * deg_to_rad(105.0)
	for i in wipers.size():
		var arm: Node3D = wipers[i]
		arm.transform = Transform3D(Basis(Vector3.BACK, wa), Vector3.ZERO)
		# (update 110, Jesse: a black line on the lower windscreen) parked, they sit under the
		# bonnet's edge in a real car; here they only read as dark bars, so they show only while wiping
		arm.visible = _wipe_on or wa > 0.001
	glass.set_shader_parameter("wipe_a", wa)
	glass.set_shader_parameter("wipe_b", wa)
	# the mirror: its camera draws the world behind every few frames
	if mirror_cam and is_inside_tree():
		mirror_cam.global_transform = global_transform * _mirror_xf
		_mirror_n += 1
		# (fps) drawn every few frames, by the graphics setting: it shows the road behind now, so it
		# always moves, cars behind or not
		if _mirror_n % _mirror_every == 0:
			mirror_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	mirror.set_shader_parameter("night", 1.0 if night else 0.0)
	mirror.set_shader_parameter("speed", float(car.speed_abs))
	if driver:
		driver.tick(delta, ang)


## Where on the rim the hands go, in the model's space: [left, right], turned with the wheel.
func grip_points(ang: float) -> Array:
	var out := []
	for sd: float in [-1.0, 1.0]:
		var a := (PI if sd < 0 else 0.0) + ang * (1.0 if absf(ang) < 1.9 else 1.9 / absf(ang) * 1.0)
		out.append(rim_point(a, ang))
	return out


## (update 129) The point of the rim at angle a round the column (0 is the right side, as the
## driver sees it) with the wheel turned by ang: on the turned rim itself, so a hand put there holds
## the oval race wheels as well as the round ones.
func rim_point(a: float, ang: float) -> Vector3:
	var r := wheel_r * (1.1 if st.wheel == "race" else 0.98)
	var f := a - ang
	var p := Vector3(cos(f) * r, sin(f) * r * (0.7 if st.wheel == "race" else 1.0), 0.0)
	return wheel_xf * (Basis(Vector3.BACK, ang) * p + Vector3(0, 0.01, 0))
