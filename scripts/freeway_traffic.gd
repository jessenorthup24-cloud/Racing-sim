extends Node3D
const Prof := preload("res://scripts/prof.gd")
## Freeway Loop traffic (build 151). Everyday cars, pickups, box trucks and semis driving both
## carriageways and the interchange ramps around the player.
##
## How a vehicle drives:
##   - on a carriageway it holds a lane: a position along the centreline (centre index) and a
##     lateral offset, which slides between lane centres for a lane change;
##   - on a ramp it follows the interchange's closed ramp lane (aux lane, flyover, aux lane,
##     flyover) by distance along it;
##   - its speed comes from the Intelligent Driver Model: it eases up to its own cruising speed
##     (by lane and by driver), closes on the car ahead and brakes smoothly, harder when cut up;
##   - it changes lane when held up and the gap is safe (the player's car counts), signals first
##     (some drivers barely), keeps right when the right lane is free, and trucks keep right;
##   - some are heading for the next exit: they work over to lane 4, signal into the aux lane and
##     leave up the ramp; ramp traffic comes down onto the aux lane and signals to merge into lane 4
##     when there's a gap, and lane 4 drivers sometimes move over to let them in;
##   - brake lights, blinkers, hazards after a crash, headlights and tail lights after dark.
## Bodies are real rigid bodies driven by velocity: a touch from the player pushes them with real
## mass, and a proper hit turns them loose (a wreck) to slide and spin to a stop.
## Only vehicles near the player exist; the rest are recycled ahead and behind out of sight.

const CarPaint = preload("res://scripts/car_paint.gd")
const CarShadow = preload("res://scripts/car_shadow.gd")
const Toon = preload("res://scripts/toon.gd")

signal crashed(veh, strength: float)
signal touched(veh, strength: float)

const LANE_V := [33.0, 30.5, 28.0, 25.5]     # cruising speed by lane (m/s), lane 0 inside
const TRUCK_V := 24.0
const WINDOW_AHEAD := 880.0
const WINDOW_BEHIND := 420.0

var race
var track
var fb                  # freeway_build.gd
var player
var n := 0
var step := 2.0
var lane_c: Array = []
var aux_c := 19.65
var q := 2
var night := false
var vehicles: Array = []
var ramps: Array = []   # per interchange: {pts, s, ci, side, len, vcap, key: {side*1e6+ci: k}}
var target_count := 40
var rng := RandomNumberGenerator.new()
var _tick := 0.0
var _audio: Array = []
var _lamp_mat: ShaderMaterial
var _flare_mat: ShaderMaterial
var _truck_mat: StandardMaterial3D
var _pool_ids: Array = []
var _player_main := {}   # the player's carriageway coordinates this tick
var _player_ramp := {}
var stats := {"lane_changes": 0, "exits": 0, "merges": 0, "brakes_hard": 0, "wrecks": 0, "recycled": 0}
var _log := OS.get_environment("APEX_TEST") != ""
var _step_n := 0
## the carriageway vehicles on each side (+1 A, -1 B), rebuilt every step: the searches for the
## car ahead and for a gap look at one side only
var side_lists := {1: [], -1: []}
var _pts := PackedVector3Array()
var _right := PackedVector3Array()
var _bank := PackedFloat32Array()
var prof_us := 0      # test runs: time spent in _physics_process (microseconds) and steps
var prof_n := 0

const LAMP_SHADER := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
instance uniform float brake = 0.0;
instance uniform float blink_l = 0.0;
instance uniform float blink_r = 0.0;
instance uniform float phase = 0.0;
uniform float night = 0.0;
varying vec4 k;
void vertex() { k = COLOR; }
void fragment() {
	// k.r: 0 head, 0.5 tail, 1 reversing; k.g: 0 left, 1 right; k.b: 1 on the outer half (the indicator)
	float on = step(0.5, fract(TIME * 1.45 + phase));
	float bl = mix(blink_l, blink_r, k.g) * on * k.b;
	vec3 c;
	float e;
	if (k.r < 0.25) {
		c = vec3(1.0, 0.96, 0.86);
		e = mix(0.25, 4.0, night);
	} else if (k.r < 0.75) {
		c = vec3(1.0, 0.05, 0.03);
		e = mix(0.35, 1.6, night) + brake * mix(3.5, 5.0, night);
	} else {
		c = vec3(0.9);
		e = 0.05;
	}
	if (bl > 0.5) {
		c = vec3(1.0, 0.55, 0.05);
		e = 6.0;
	}
	ALBEDO = c * 0.5;
	EMISSION = c * e;
	ROUGHNESS = 0.2;
}
"""

const FLARE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;
instance uniform float brake = 0.0;
varying vec3 col;
varying float face;
varying float kind;
varying float dist;
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 nn = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 to_cam = normalize(-c);
	face = clamp(dot(nn, to_cam), 0.0, 1.0);
	kind = UV2.y;
	dist = length(c);
	float sz = UV2.x * (0.8 + dist * 0.014);
	c += to_cam * 0.35;
	c.x += UV.x * sz * 3.0;
	c.y += UV.y * sz;
	VERTEX = c;
	col = COLOR.rgb;
}
void fragment() {
	vec2 p = vec2(UV.x * 3.0, UV.y);
	float r2 = dot(p, p);
	float core = exp(-r2 * 14.0);
	float halo = exp(-r2 * 2.4) * 0.3;
	float streak = exp(-abs(p.y) * 16.0) * exp(-abs(p.x) * 1.0) * 0.4;
	float k = mix(1.0, 0.45 + brake * 1.4, kind);
	float fade = 1.0 - smoothstep(900.0, 1600.0, dist);
	ALBEDO = col * (core * 1.5 + halo + streak) * pow(face, 1.4) * k * fade;
}
"""


class Veh:
	var body: RigidBody3D
	var vis: Node3D
	var wheels: Array = []        # [pivot, radius]
	var lamps: GeometryInstance3D
	var flares: GeometryInstance3D
	var mats: Array = []          # unique materials (outline toggled near the camera)
	var outlined := true
	var id := ""
	var name := ""
	var kind := "car"             # car, truck (box truck), semi, police
	var heavy := false            # a truck: slower, keeps right
	var cop := false              # a police car (freeway_police.gd)
	var pursuit := false          # chasing the player: driven by freeway_police.gd, not here
	var reserve := false          # a police car held back for the chase (never spawned by the traffic)
	var lightbar: GeometryInstance3D
	var flash: GeometryInstance3D
	var siren: AudioStreamPlayer3D
	var react_t := 0.0
	var pending_w := 0.0
	var recover_t := 0.0
	var lamp_key := -1
	var skip := 0.0                # time saved up while a far car is updated every other step
	var length := 4.6
	var width := 1.9
	var height := 1.5
	var front := 2.3              # distance from the body origin to the nose
	var mode := -1                # -1 parked, 0 carriageway, 1 ramp, 2 wreck
	var side := 1
	var ci := 0.0
	var w := 0.0
	var w_to := 0.0
	var lane := 1
	var ramp := -1
	var rs := 0.0
	var v := 28.0
	var v_des := 28.0
	var acc := 0.0
	var brake := 0.0
	var blink := 0
	var blink_t := 0.0
	var signal_for := 0.0
	var pending_lane := -1
	var lc_cool := 0.0
	var exit_ic := -1
	var merge := true
	var polite := 0.5
	var aggr := 0.5
	var t_gap := 1.3
	var horn_cool := 0.0
	var hazard := false
	var wreck_t := 0.0
	var pos := Vector3.ZERO
	var fwd := Vector3.FORWARD
	var up := Vector3.UP
	var vel := Vector3.ZERO
	var lat_v := 0.0
	var roll := 0.0
	var pitch := 0.0
	var roll_dist := 0.0          # wheel travel since the last drawn frame (the wheels turn at draw time)
	var near_scored := false
	var near_gap := 99.0
	var passed_side := 0
	var player_rel := 0.0
	var dist_cam := 0.0
	var mass := 1500.0
	var horn := "horn_car_1"


# ---------------------------------------------------------------- setup
func setup(r) -> void:
	race = r
	track = r.track
	fb = r.builder.freeway
	player = r.player
	n = track.n
	step = track.step
	_pts = track.pts
	_right = track.right
	_bank = PackedFloat32Array(track.fw.bank)
	lane_c = track.fw.lane_c
	aux_c = float(track.fw.aux_c)
	q = int(r._q)
	night = r.builder.night or r.builder.dusk
	rng.seed = int(OS.get_environment("APEX_SEED")) if OS.get_environment("APEX_SEED") != "" else Time.get_ticks_usec()
	target_count = [28, 42, 54][clampi(q, 0, 2)]
	if OS.get_environment("APEX_TRAFFIC") != "":
		target_count = int(OS.get_environment("APEX_TRAFFIC"))
	_materials()
	_ramps()
	_pick_pool()
	for k in target_count:
		var veh := _make_vehicle(k)
		vehicles.append(veh)
	_seed_traffic()
	_make_audio()


func _materials() -> void:
	var sh := Shader.new()
	sh.code = LAMP_SHADER
	_lamp_mat = ShaderMaterial.new()
	_lamp_mat.shader = sh
	_lamp_mat.set_shader_parameter("night", 1.0 if night else 0.0)
	var fs := Shader.new()
	fs.code = FLARE_SHADER
	_flare_mat = ShaderMaterial.new()
	_flare_mat.shader = fs
	_flare_mat.render_priority = 4
	_truck_mat = StandardMaterial3D.new()
	_truck_mat.vertex_color_use_as_albedo = true
	_truck_mat.roughness = 0.5
	_truck_mat.metallic = 0.2
	_truck_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	Toon.std(_truck_mat, true)


func _ramps() -> void:
	for ic in track.fw.ics:
		var lane: Array = ic.lane
		var pts := PackedVector3Array()
		var ss := PackedFloat32Array()
		var cis := PackedInt32Array()
		var sides := PackedInt32Array()
		var key := {}
		var s := 0.0
		for k in lane.size():
			var r: Array = lane[k]
			var p := Vector3(r[0], r[1], r[2])
			if k > 0:
				s += p.distance_to(pts[k - 1])
			pts.append(p)
			ss.append(s)
			cis.append(int(r[3]))
			sides.append(int(r[4]))
			if int(r[3]) >= 0:
				key[int(r[4]) * 1000000 + int(r[3])] = k
		var total := s + pts[pts.size() - 1].distance_to(pts[0])
		# a speed cap from the curve: about 3 m/s2 sideways, never over 26 m/s
		var vcap := PackedFloat32Array()
		vcap.resize(pts.size())
		for k in pts.size():
			var a: Vector3 = pts[(k - 4 + pts.size()) % pts.size()]
			var b: Vector3 = pts[k]
			var c: Vector3 = pts[(k + 4) % pts.size()]
			var ab := Vector2(b.x - a.x, b.z - a.z)
			var bc := Vector2(c.x - b.x, c.z - b.z)
			var ang := absf(ab.angle_to(bc))
			var rad := (ab.length() + bc.length()) * 0.5 / maxf(ang, 1e-4)
			vcap[k] = clampf(sqrt(3.2 * rad), 13.0, 26.0)
		# look ahead: brake in time for the curve
		for pass_i in 2:
			for k in range(pts.size() - 1, -1, -1):
				var nk := (k + 1) % pts.size()
				var d: float = pts[k].distance_to(pts[nk])
				vcap[k] = minf(vcap[k], sqrt(vcap[nk] * vcap[nk] + 2.0 * 1.8 * d))
		ramps.append({"pts": pts, "s": ss, "ci": cis, "side": sides, "len": total, "vcap": vcap, "key": key, "ic": int(ic.i)})


## The road cars traffic is drawn from: everyday sedans, hatchbacks, SUVs and pickups mostly,
## the odd sports car or muscle car, never a race car.
func _pick_pool() -> void:
	var common := []
	var rare := []
	for c in race.game.cars:
		if bool(c.get("race", false)) or str(c.file).begins_with("race") or str(c.file).begins_with("event"):
			continue
		var t := str(c.type)
		if t in ["sedan", "sedan_classic", "hatch", "hatch_tiny", "suv", "truck", "truck_classic", "ev", "ev_truck"]:
			common.append(str(c.id))
		elif t in ["sports", "muscle", "jdm", "touring", "gt", "muscle_classic", "sports_classic", "jdm_classic"]:
			rare.append(str(c.id))
	common.shuffle()
	rare.shuffle()
	_pool_ids = common
	_pool_ids.append_array(rare.slice(0, 8))


# ---------------------------------------------------------------- vehicles
func _make_vehicle(k: int) -> Veh:
	var veh := Veh.new()
	var roll_k := rng.randf()
	if roll_k < 0.07:
		veh.kind = "semi"
	elif roll_k < 0.14:
		veh.kind = "truck"
	veh.heavy = veh.kind != "car"
	veh.name = "Traffic_%d" % k
	var body := RigidBody3D.new()
	body.name = veh.name
	body.collision_layer = 2
	body.collision_mask = 2
	body.gravity_scale = 0.0
	body.can_sleep = false
	body.contact_monitor = true
	body.max_contacts_reported = 2
	body.continuous_cd = false
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.angular_damp = 0.0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.5
	pm.bounce = 0.05
	body.physics_material_override = pm
	body.set_meta("traffic", true)
	veh.body = body
	add_child(body)
	if veh.kind == "car":
		_build_car(veh, _pool_ids[k % _pool_ids.size()])
	else:
		_build_truck(veh)
	body.mass = veh.mass
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# the box reaches down near the road, so a nose can't wedge under it and lever it over
	var bottom := 0.1
	var top := veh.height * 0.88
	box.size = Vector3(veh.width * 0.92, top - bottom, veh.length * 0.96)
	cs.shape = box
	cs.position = Vector3(0, (top + bottom) * 0.5, 0)
	# the weight low down, as in a car
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, 0.9 if veh.heavy else 0.45, 0)
	body.add_child(cs)
	body.body_entered.connect(_on_contact.bind(veh))
	_park(veh)
	return veh


func _build_car(veh: Veh, id: String) -> void:
	var base: Dictionary = race.game.base(id)
	veh.id = id
	veh.mass = float(base.get("mass", 1450.0))
	var dims: Dictionary = base.dims
	var scn: PackedScene = load("res://assets/cars/" + str(base.file))
	var model: Node3D = scn.instantiate()
	CarPaint.apply(model, [])
	# everyday colours: lots of white, silver, grey and black, some blue and red
	var paints := ["f2f2f0", "f2f2f0", "b8bcc2", "b8bcc2", "4a4f57", "141518", "141518", "1b2a5e", "3d8bfd", "d81e2a", "8a1c22", "125c3a", "c9b28f", "6b7078", ""]
	var hex: String = paints[rng.randi() % paints.size()]
	if hex != "":
		CarPaint.repaint(model, id, {"c": hex, "f": "metal" if rng.randf() < 0.6 else "gloss"})
	veh.vis = _make_vis(veh)
	veh.vis.add_child(model)
	# the car's own length and nose: centre the body on its wheelbase so it turns about the middle
	var fz := float(dims.front)
	var rz := float(dims.rear)
	var mid := -(fz + rz) * 0.5
	model.position = Vector3(0, 0, -mid)
	veh.length = fz - rz
	veh.front = veh.length * 0.5
	veh.width = minf(float(dims.width), 2.2) * 0.92
	veh.height = float(dims.height)
	# wheels: the pack poses front wheels steered, so straighten each onto the car's axle (as car.gd)
	var ws: Dictionary = base.wheels
	for key in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var mi: Node3D = model.find_child(key, true, false)
		if mi == null:
			mi = model.find_child(key + "_*", true, false)
		if mi == null:
			mi = model.find_child(key + ".*", true, false)
		if mi == null:
			continue
		var d: Array = ws[key]
		var pv := Node3D.new()
		pv.position = Vector3(d[0], d[1], d[2])
		model.add_child(pv)
		var t: Transform3D = mi.transform
		mi.owner = null
		mi.get_parent().remove_child(mi)
		pv.add_child(mi)
		var ax_d: Array = base.get("axles", {}).get(key, [])
		var a := Vector3.RIGHT
		var hub := Vector3(d[0], d[1], d[2])
		if ax_d.size() == 6:
			a = Vector3(ax_d[0], ax_d[1], ax_d[2])
			hub = Vector3(ax_d[3], ax_d[4], ax_d[5])
		a = (t.basis * a).normalized()
		if a.x < 0.0:
			a = -a
		var fix := Basis(Quaternion(a, Vector3.RIGHT)) if a.x < 0.99995 else Basis()
		var mb := fix * t.basis
		mi.transform = Transform3D(mb, -(mb * hub))
		if mi is GeometryInstance3D:
			(mi as GeometryInstance3D).visibility_range_end = 140.0
		veh.wheels.append([pv, float(d[3])])
	for g in model.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if gi.visibility_range_end == 0.0:
			gi.visibility_range_end = 420.0
			gi.visibility_range_end_margin = 30.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if gi is MeshInstance3D:
			var m3 := gi as MeshInstance3D
			for si in m3.mesh.get_surface_count():
				var mt := m3.get_surface_override_material(si)
				if mt != null and mt.next_pass != null:
					veh.mats.append([mt, mt.next_pass])
	_lamps_from_data(veh, id, model)
	_shadow(veh)
	veh.horn = ["horn_car_1", "horn_car_2", "horn_car_3"][rng.randi() % 3]


## The car's own lamp faces (data/lights) as one mesh with what each face is in its colour:
## head, tail or reversing, which side, and whether it's on the outer half (the indicator).
func _lamps_from_data(veh: Veh, id: String, model: Node3D) -> void:
	var path := "res://data/lights/%s.bin" % id
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var heads: Array = []
	var tails: Array = []
	for k in 3:
		var nv := f.get_32()
		if nv == 0:
			continue
		var fl := f.get_buffer(nv * 12).to_float32_array()
		var vv := PackedVector3Array()
		vv.resize(nv)
		var mn := [1e9, 1e9]
		var mx := [0.0, 0.0]
		for i in nv:
			vv[i] = Vector3(fl[i * 3], fl[i * 3 + 1], fl[i * 3 + 2])
			var sd := 0 if vv[i].x < 0.0 else 1
			mn[sd] = minf(mn[sd], absf(vv[i].x))
			mx[sd] = maxf(mx[sd], absf(vv[i].x))
		var sums := [Vector3.ZERO, Vector3.ZERO]
		var cnt := [0, 0]
		# a triangle at a time so each face keeps one meaning
		for i in range(0, nv - 2, 3):
			var c3: Vector3 = (vv[i] + vv[i + 1] + vv[i + 2]) / 3.0
			var sd := 0 if c3.x < 0.0 else 1
			var outer := 1.0 if absf(c3.x) > lerpf(mn[sd], mx[sd], 0.5) else 0.0
			var col := Color([0.0, 0.5, 1.0][k], float(sd), outer, 1.0)
			for j in 3:
				verts.append(vv[i + j])
				cols.append(col)
				sums[sd] += vv[i + j]
				cnt[sd] += 1
		for sd in 2:
			if cnt[sd] > 0:
				if k == 0:
					heads.append(sums[sd] / cnt[sd])
				elif k == 1:
					tails.append(sums[sd] / cnt[sd])
	f.close()
	if verts.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "TrafficLamps"
	mi.mesh = am
	mi.material_override = _lamp_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 420.0
	model.add_child(mi)
	mi.set_instance_shader_parameter("phase", rng.randf())
	veh.lamps = mi
	if night:
		veh.flares = _make_flares(heads, tails, Vector3(0, 0, -1), model)


func _make_flares(heads: Array, tails: Array, fwd: Vector3, parent: Node3D) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cnt := 0
	for pair in [[heads, fwd, Color(1.0, 0.93, 0.8), 0.34, 0.0], [tails, -fwd, Color(1.0, 0.12, 0.06), 0.26, 1.0]]:
		for pt in pair[0]:
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				st.set_normal(pair[1])
				st.set_color(pair[2])
				st.set_uv(corner)
				st.set_uv2(Vector2(pair[3], pair[4]))
				st.add_vertex(pt)
			for i in [0, 1, 2, 0, 2, 3]:
				st.add_index(cnt + i)
			cnt += 4
	if cnt == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "Flares"
	mi.mesh = st.commit()
	mi.material_override = _flare_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 3.0
	parent.add_child(mi)
	return mi


## (perf pass, build 164) everything that is only looks hangs off its own node that follows the body
## once per drawn frame (30 a second), not under the physics body, where every one of the 120
## physics steps a second moved each mesh, lamp and shadow of every car in the traffic again
func _make_vis(veh: Veh) -> Node3D:
	var vis := Node3D.new()
	vis.name = "Vis"
	vis.top_level = true
	veh.body.add_child(vis)
	return vis


func _process(_delta: float) -> void:
	for veh: Veh in vehicles:
		if veh.mode == -1:
			continue
		var xf: Transform3D = veh.body.global_transform
		if veh.roll != 0.0 or veh.pitch != 0.0:
			xf.basis = xf.basis * Basis.from_euler(Vector3(veh.pitch, 0, veh.roll))
		veh.vis.global_transform = xf
		if veh.roll_dist != 0.0:
			for wh in veh.wheels:
				(wh[0] as Node3D).rotate_x(-veh.roll_dist / maxf(float(wh[1]), 0.2))
			veh.roll_dist = 0.0


func _shadow(veh: Veh) -> void:
	var sh := CarShadow.make(veh.width, veh.length)
	sh.position = Vector3(0, 0.03, 0)
	sh.visibility_range_end = 120.0
	veh.vis.add_child(sh)
	if night:
		var bm := CarShadow.beam(veh.width)
		bm.position = Vector3(0, 0.05, -veh.front - 8.0)
		bm.visibility_range_end = 170.0
		veh.vis.add_child(bm)


# ---------------------------------------------------------------- police cars
## The lightbar: dark when off; on, red on the left and blue on the right flash in turn.
const LIGHTBAR_SHADER := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
instance uniform float on = 0.0;
instance uniform float phase = 0.0;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float t = TIME * 3.2 + phase;
	float a = step(0.5, fract(t));
	float strobe = step(0.5, fract(t * 4.0));
	float left = step(lp.x, 0.0);
	vec3 col = mix(vec3(0.15, 0.35, 1.0), vec3(1.0, 0.06, 0.05), left);
	float lit = on * mix(a, 1.0 - a, left) * mix(0.55, 1.0, strobe);
	ALBEDO = mix(col * 0.32 + 0.04, col * 0.6, on * 0.6);
	EMISSION = col * lit * 7.0;
	ROUGHNESS = 0.25;
}
"""
## The lights on the road round the car: one quad added onto what's under it, no light at all.
const FLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
instance uniform float on = 0.0;
instance uniform float phase = 0.0;
uniform float strength = 0.3;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float t = TIME * 3.2 + phase;
	float a = step(0.5, fract(t));
	vec3 col = mix(vec3(1.0, 0.05, 0.04), vec3(0.1, 0.3, 1.0), a);
	float fall = 1.0 - smoothstep(0.0, 1.0, length(p * vec2(1.0, 0.8)));
	ALBEDO = col * fall * fall * strength * on;
}
"""
var _bar_mat: ShaderMaterial
var _flash_mat: ShaderMaterial

## A police car for the chase (freeway_police.gd): a road car in white (patrol) or black
## (interceptor), a lightbar on the roof, the flash on the road and a siren, all off for now.
## The police cars (build 152): one GLB of the pack's patrol cars, interceptors and pursuit car, each a root
## P<nnn> holding its Body and four wheels (hub at the origin); data/police.json has sizes, wheels and lightbar.
var _police_lib: Node3D
var police_data := {}

func police_ids(role: String) -> Array:
	_police_load()
	var out := []
	for k in police_data:
		if str(police_data[k].role) == role:
			out.append(k)
	out.sort()
	return out


func _exit_tree() -> void:
	# the police model library lives outside the tree: free it with the traffic
	if is_instance_valid(_police_lib):
		_police_lib.free()
	_police_lib = null


func _police_load() -> void:
	if _police_lib != null:
		return
	police_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/police.json"))
	var scn: PackedScene = load("res://assets/police/police_cars.glb")
	_police_lib = scn.instantiate()


func _build_police(veh: Veh, pid: String) -> void:
	_police_load()
	var d: Dictionary = police_data[pid]
	veh.id = pid
	veh.mass = 1800.0
	var src: Node3D = _police_lib.get_node(pid)
	var model: Node3D = src.duplicate()
	model.position = Vector3.ZERO
	veh.vis = _make_vis(veh)
	veh.vis.add_child(model)
	veh.length = float(d.length)
	veh.front = veh.length * 0.5
	veh.width = minf(float(d.width), 2.2) * 0.92
	veh.height = float(d.height)
	for key in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var mi: Node3D = model.get_node_or_null("%s_%s" % [pid, key])
		if mi == null or not d.wheels.has(key):
			continue
		veh.wheels.append([mi, float(d.wheels[key][3])])
		if mi is GeometryInstance3D:
			(mi as GeometryInstance3D).visibility_range_end = 140.0
	for g in model.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if gi.visibility_range_end == 0.0:
			gi.visibility_range_end = 700.0
			gi.visibility_range_end_margin = 40.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lamps_from_data(veh, pid, model)
	_shadow(veh)


func make_cop(id: String, _hex := "") -> Veh:
	if _bar_mat == null:
		var sh := Shader.new()
		sh.code = LIGHTBAR_SHADER
		_bar_mat = ShaderMaterial.new()
		_bar_mat.shader = sh
		var fs := Shader.new()
		fs.code = FLASH_SHADER
		_flash_mat = ShaderMaterial.new()
		_flash_mat.shader = fs
		_flash_mat.set_shader_parameter("strength", 0.9 if night else 0.28)
	var veh := Veh.new()
	veh.kind = "police"
	veh.cop = true
	veh.name = "Police_%d" % vehicles.size()
	var body := RigidBody3D.new()
	body.name = veh.name
	body.collision_layer = 2
	body.collision_mask = 2
	body.gravity_scale = 0.0
	body.can_sleep = false
	body.contact_monitor = true
	body.max_contacts_reported = 3
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	var pm := PhysicsMaterial.new()
	pm.friction = 0.5
	pm.bounce = 0.05
	body.physics_material_override = pm
	body.set_meta("traffic", true)
	body.set_meta("cop", true)
	veh.body = body
	add_child(body)
	if id.begins_with("P"):
		_build_police(veh, id)
	else:
		_build_car(veh, id)
		CarPaint.repaint(veh.vis.get_child(0), id, {"c": _hex if _hex != "" else "f2f2f0", "f": "gloss"})
	veh.mass = maxf(veh.mass, 1700.0)
	body.mass = veh.mass
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var top := veh.height * 0.88
	box.size = Vector3(veh.width * 0.92, top - 0.1, veh.length * 0.96)
	cs.shape = box
	cs.position = Vector3(0, (top + 0.1) * 0.5, 0)
	body.add_child(cs)
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, 0.45, 0)
	# the lightbar across the roof, a little behind the middle; on the pack's cars, over their own bar
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(minf(veh.width * 0.62, 1.3), 0.12, 0.3)
	bar.position = Vector3(0, veh.height - 0.02, 0.25)
	if police_data.has(id):
		var bd: Array = police_data[id].bar
		var hh := maxf(float(bd[4]), 0.09)
		bm.size = Vector3(float(bd[3]) + 0.04, hh + 0.02, float(bd[5]) + 0.04)
		bar.position = Vector3(float(bd[0]), float(bd[1]) + float(bd[4]) * 0.5 - hh * 0.5, float(bd[2]))
	bar.mesh = bm
	bar.material_override = _bar_mat
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.visibility_range_end = 1400.0
	veh.vis.add_child(bar)
	bar.set_instance_shader_parameter("phase", rng.randf())
	veh.lightbar = bar
	var fl := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8.0, 11.0)
	fl.mesh = plane
	fl.material_override = _flash_mat
	fl.position = Vector3(0, 0.07, 0)
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fl.visibility_range_end = 260.0
	fl.visible = false
	veh.vis.add_child(fl)
	veh.flash = fl
	var sp := AudioStreamPlayer3D.new()
	var st: AudioStream = load("res://assets/sfx/traffic/siren_wail.ogg")
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	sp.stream = st
	sp.unit_size = 26.0
	sp.max_distance = 900.0
	sp.volume_db = -8.0
	sp.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	sp.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	body.add_child(sp)
	veh.siren = sp
	veh.horn = "horn_car_3"
	body.body_entered.connect(_on_contact.bind(veh))
	_park(veh)
	vehicles.append(veh)
	return veh


## Lights and siren on or off.
func cop_lights(veh: Veh, on: bool, siren := true) -> void:
	if veh.lightbar:
		veh.lightbar.set_instance_shader_parameter("on", 1.0 if on else 0.0)
	if veh.flash:
		veh.flash.visible = on
		veh.flash.set_instance_shader_parameter("on", 1.0 if on else 0.0)
	if veh.siren:
		if on and siren and not veh.siren.playing:
			veh.siren.play(rng.randf() * 3.0)
		elif (not on or not siren) and veh.siren.playing:
			veh.siren.stop()


# ---------------------------------------------------------------- trucks (made here)
var _truck_cache := {}

func _build_truck(veh: Veh) -> void:
	var semi := veh.kind == "semi"
	var variant := rng.randi() % 4
	var key := "%s%d" % [veh.kind, variant]
	veh.vis = _make_vis(veh)
	if not _truck_cache.has(key):
		_truck_cache[key] = _truck_mesh(semi, variant)
	var td: Dictionary = _truck_cache[key]
	var mi := MeshInstance3D.new()
	mi.mesh = td.mesh
	mi.material_override = _truck_mat
	mi.visibility_range_end = 520.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	veh.vis.add_child(mi)
	for ax in td.axles:
		var pv := Node3D.new()
		pv.position = Vector3(0, float(ax[1]), float(ax[0]))
		veh.vis.add_child(pv)
		var wm := MeshInstance3D.new()
		wm.mesh = td.wheel
		wm.material_override = _truck_mat
		wm.visibility_range_end = 160.0
		pv.add_child(wm)
		veh.wheels.append([pv, float(ax[1])])
	var lm := MeshInstance3D.new()
	lm.mesh = td.lamps
	lm.material_override = _lamp_mat
	lm.visibility_range_end = 520.0
	lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	veh.vis.add_child(lm)
	lm.set_instance_shader_parameter("phase", rng.randf())
	veh.lamps = lm
	veh.length = float(td.length)
	veh.front = veh.length * 0.5
	veh.width = 2.55
	veh.height = float(td.height)
	veh.mass = 14000.0 if semi else 7500.0
	veh.horn = "horn_truck"
	if night:
		veh.flares = _make_flares(td.heads, td.tails, Vector3(0, 0, -1), veh.vis)
	_shadow(veh)


## A truck as one vertex-coloured mesh (body) plus a shared wheel pair and a lamp mesh.
## Semi: a conventional cab with a long hood, sleeper, stacks, tanks and a 16 m trailer.
## Box truck: a cab-over with a 7 m box.
func _truck_mesh(semi: bool, variant: int) -> Dictionary:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cab_cols := [Color(0.85, 0.12, 0.1), Color(0.95, 0.95, 0.94), Color(0.1, 0.22, 0.5), Color(0.15, 0.15, 0.16)]
	var cab: Color = cab_cols[variant]
	var trailer_c: Variant = [Color(0.93, 0.93, 0.92), Color(0.86, 0.87, 0.88), Color(0.93, 0.93, 0.92), Color(0.62, 0.66, 0.7)][variant]
	var chrome := Color(0.8, 0.82, 0.85)
	var dark := Color(0.08, 0.08, 0.09)
	var glass := Color(0.12, 0.16, 0.2)
	var length := 21.0 if semi else 9.6
	var half_l := length * 0.5
	var nose := -half_l
	var axles: Array = []
	var heads: Array = []
	var tails: Array = []
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := 4.05 if semi else 3.6
	if semi:
		# tractor: hood, cab, sleeper (z grows toward the back)
		_tbox(st, Vector3(0, 1.45, nose + 1.1), Vector3(1.05, 0.55, 1.1), cab)              # hood
		_tbox(st, Vector3(0, 1.05, nose + 0.15), Vector3(1.2, 0.45, 0.15), chrome)          # bumper
		_tbox(st, Vector3(0, 1.55, nose + 0.05), Vector3(0.62, 0.45, 0.05), chrome)         # grille
		_tbox(st, Vector3(0, 2.15, nose + 2.95), Vector3(1.2, 1.15, 0.8), cab)              # cab
		_tbox(st, Vector3(0, 2.75, nose + 2.13), Vector3(1.1, 0.42, 0.03), glass)           # windscreen
		_tbox(st, Vector3(0, 2.4, nose + 4.45), Vector3(1.2, 1.4, 0.75), cab)               # sleeper
		_tbox(st, Vector3(0, 3.95, nose + 4.2), Vector3(1.15, 0.12, 1.0), cab.darkened(0.15)) # roof fairing
		for sx in [-1.0, 1.0]:
			_tbox(st, Vector3(sx * 1.22, 2.75, nose + 2.5), Vector3(0.03, 0.4, 0.45), glass)  # side windows
			_tbox(st, Vector3(sx * 1.32, 2.6, nose + 2.0), Vector3(0.04, 0.32, 0.08), chrome) # mirrors
			_tbox(st, Vector3(sx * 0.95, 0.95, nose + 4.4), Vector3(0.3, 0.3, 0.75), chrome)  # fuel tanks
			_tbox(st, Vector3(sx * 1.05, 3.6, nose + 3.75), Vector3(0.09, 1.0, 0.09), chrome) # stacks
			_tbox(st, Vector3(sx * 1.12, 1.25, nose + 1.15), Vector3(0.1, 0.32, 0.55), dark)  # fenders
		_tbox(st, Vector3(0, 0.85, nose + 4.6), Vector3(0.6, 0.18, 2.6), dark)               # frame
		# trailer
		var t0 := nose + 5.2
		_tbox(st, Vector3(0, 2.45, t0 + 8.0), Vector3(1.3, 1.55, 8.0), trailer_c)
		_tbox(st, Vector3(0, 0.95, t0 + 8.0), Vector3(1.25, 0.06, 8.0), trailer_c.darkened(0.3))  # rail
		if variant == 1:
			_tbox(st, Vector3(0, 3.6, t0 + 0.55), Vector3(0.9, 0.5, 0.4), Color(0.5, 0.52, 0.55))  # reefer unit
		if variant == 0 or variant == 2:
			for sx in [-1.0, 1.0]:
				_tbox(st, Vector3(sx * 1.305, 2.1, t0 + 8.0), Vector3(0.01, 0.16, 7.6), [Color(0.1, 0.3, 0.6), Color(0.1, 0.3, 0.6), Color(0.8, 0.2, 0.1), Color(0.8, 0.2, 0.1)][variant])
		_tbox(st, Vector3(0, 2.45, t0 + 16.02), Vector3(1.28, 1.5, 0.02), trailer_c.darkened(0.1))  # doors
		_tbox(st, Vector3(0, 2.45, t0 + 16.04), Vector3(0.02, 1.48, 0.02), dark)
		_tbox(st, Vector3(0, 0.75, t0 + 15.5), Vector3(1.2, 0.08, 0.1), Color(0.9, 0.5, 0.1))      # under-ride bar
		for sx in [-1.0, 1.0]:
			_tbox(st, Vector3(sx * 0.95, 0.55, t0 + 14.0), Vector3(0.2, 0.3, 0.02), dark)          # mud flaps
		axles = [[nose + 1.6, 0.52], [nose + 4.0, 0.52], [nose + 5.4, 0.52], [t0 + 13.2, 0.52], [t0 + 14.5, 0.52]]
		# marker lights along the trailer: amber, lit after dark
		for z in range(0, 16, 4):
			for sx in [-1.0, 1.0]:
				_lamp_quad(lamps, Vector3(sx * 1.31, 1.1, t0 + 1.0 + z), Vector3(sx, 0, 0), 0.08, Color(0.0, 0.5 if sx > 0 else 0.0, 0.0, 1.0))
		var rz := t0 + 16.06
		for sx in [-1.0, 1.0]:
			_lamp_quad(lamps, Vector3(sx * 1.0, 1.05, rz), Vector3(0, 0, 1), 0.14, Color(0.5, 1.0 if sx > 0 else 0.0, 1.0, 1.0))
			_lamp_quad(lamps, Vector3(sx * 0.75, 1.05, rz), Vector3(0, 0, 1), 0.12, Color(0.5, 1.0 if sx > 0 else 0.0, 0.0, 1.0))
			tails.append(Vector3(sx * 0.9, 1.05, rz))
			_lamp_quad(lamps, Vector3(sx * 0.95, 1.45, nose - 0.02), Vector3(0, 0, -1), 0.16, Color(0.0, 1.0 if sx > 0 else 0.0, 0.0, 1.0))
			_lamp_quad(lamps, Vector3(sx * 1.15, 1.45, nose + 0.1), Vector3(0, 0, -1), 0.1, Color(0.0, 1.0 if sx > 0 else 0.0, 1.0, 1.0))
			heads.append(Vector3(sx * 0.95, 1.45, nose - 0.02))
	else:
		_tbox(st, Vector3(0, 1.6, nose + 1.0), Vector3(1.15, 1.2, 1.0), cab)                 # cab-over
		_tbox(st, Vector3(0, 2.15, nose - 0.02), Vector3(1.05, 0.45, 0.03), glass)
		_tbox(st, Vector3(0, 0.6, nose + 0.05), Vector3(1.18, 0.22, 0.08), chrome)
		for sx in [-1.0, 1.0]:
			_tbox(st, Vector3(sx * 1.2, 2.1, nose + 0.15), Vector3(0.04, 0.3, 0.06), dark)
		var b0 := nose + 2.2
		_tbox(st, Vector3(0, 2.15, b0 + 3.6), Vector3(1.27, 1.45, 3.6), trailer_c)
		_tbox(st, Vector3(0, 0.6, b0 + 3.4), Vector3(0.55, 0.15, 3.4), dark)
		_tbox(st, Vector3(0, 2.15, b0 + 7.22), Vector3(1.24, 1.4, 0.02), trailer_c.darkened(0.12))
		_tbox(st, Vector3(0, 0.6, b0 + 7.0), Vector3(1.1, 0.07, 0.08), Color(0.9, 0.5, 0.1))
		axles = [[nose + 1.3, 0.5], [b0 + 5.6, 0.5]]
		var rz := b0 + 7.25
		for sx in [-1.0, 1.0]:
			_lamp_quad(lamps, Vector3(sx * 1.0, 0.95, rz), Vector3(0, 0, 1), 0.13, Color(0.5, 1.0 if sx > 0 else 0.0, 1.0, 1.0))
			_lamp_quad(lamps, Vector3(sx * 0.72, 0.95, rz), Vector3(0, 0, 1), 0.11, Color(0.5, 1.0 if sx > 0 else 0.0, 0.0, 1.0))
			tails.append(Vector3(sx * 0.9, 0.95, rz))
			_lamp_quad(lamps, Vector3(sx * 0.85, 0.95, nose - 0.04), Vector3(0, 0, -1), 0.15, Color(0.0, 1.0 if sx > 0 else 0.0, 0.0, 1.0))
			_lamp_quad(lamps, Vector3(sx * 1.1, 0.95, nose - 0.02), Vector3(0, 0, -1), 0.09, Color(0.0, 1.0 if sx > 0 else 0.0, 1.0, 1.0))
			heads.append(Vector3(sx * 0.85, 0.95, nose - 0.04))
	st.generate_normals()
	var mesh := st.commit()
	# a pair of wheels on an axle: tyres and silver hubs, both sides
	var ws := SurfaceTool.new()
	ws.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		_wheel(ws, Vector3(sx * 1.05, 0, 0), 0.52, 0.32 if semi else 0.28)
	ws.generate_normals()
	return {"mesh": mesh, "wheel": ws.commit(), "lamps": lamps.commit(), "axles": axles, "length": length, "height": height, "heads": heads, "tails": tails}


func _tbox(st: SurfaceTool, c: Vector3, h: Vector3, col: Color) -> void:
	var p := [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1), Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]
	var faces := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [3, 7, 6, 2], [0, 1, 5, 4]]
	for f in faces:
		for tri in [[0, 1, 2], [0, 2, 3]]:
			for k in tri:
				var v: Vector3 = p[f[k]]
				st.set_color(col)
				st.add_vertex(c + v * h)


func _wheel(st: SurfaceTool, c: Vector3, r: float, w: float) -> void:
	var seg := 12
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var p0 := Vector3(0, cos(a0) * r, sin(a0) * r)
		var p1 := Vector3(0, cos(a1) * r, sin(a1) * r)
		for sx in [-0.5, 0.5]:
			var o := c + Vector3(sx * w, 0, 0)
			var hub := Color(0.75, 0.76, 0.78)
			for v in [o, o + p0 * (0.55 if true else 1.0), o + p1 * 0.55]:
				st.set_color(hub)
				st.add_vertex(v)
			for v in [o + p0 * 0.55, o + p0, o + p1]:
				st.set_color(Color(0.07, 0.07, 0.08))
				st.add_vertex(v)
			for v in [o + p0 * 0.55, o + p1, o + p1 * 0.55]:
				st.set_color(Color(0.07, 0.07, 0.08))
				st.add_vertex(v)
		var a := c + Vector3(-0.5 * w, 0, 0)
		var b := c + Vector3(0.5 * w, 0, 0)
		for v in [a + p0, b + p0, b + p1, a + p0, b + p1, a + p1]:
			st.set_color(Color(0.06, 0.06, 0.07))
			st.add_vertex(v)


func _lamp_quad(st: SurfaceTool, c: Vector3, nrm: Vector3, s: float, col: Color) -> void:
	var x := Vector3(0, 1, 0).cross(nrm).normalized() if absf(nrm.y) < 0.9 else Vector3.RIGHT
	if x.length() < 0.5:
		x = Vector3.RIGHT
	var y := nrm.cross(x).normalized()
	var p := [c - x * s - y * s * 0.6, c + x * s - y * s * 0.6, c + x * s + y * s * 0.6, c - x * s + y * s * 0.6]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_color(col)
		st.set_normal(nrm)
		st.add_vertex(p[k] + nrm * 0.01)


# ---------------------------------------------------------------- places on the road
func _ci(i: float) -> float:
	return fposmod(i, float(n))


## Pose on a carriageway: position, forward (direction of travel), up.
func main_pose(side: int, ci: float, w: float) -> Array:
	var c := _ci(ci)
	var i0 := int(c)
	var i1 := (i0 + 1) % n
	var t := c - i0
	# the road data held here (reading it through the builder each time was half the cost)
	var r0: Vector3 = _right[i0]
	var r1: Vector3 = _right[i1]
	var p0: Vector3 = _pts[i0] + r0 * w + Vector3(0, -_bank[i0] * w, 0)
	var p1: Vector3 = _pts[i1] + r1 * w + Vector3(0, -_bank[i1] * w, 0)
	var p := p0.lerp(p1, t)
	var f := (p1 - p0).normalized() * float(side)
	var up: Vector3 = (Vector3.UP + r0 * _bank[i0]).normalized()
	return [p, f, up]


func ramp_pose(rk: int, s: float) -> Array:
	var r: Dictionary = ramps[rk]
	var ss: PackedFloat32Array = r.s
	var pts: PackedVector3Array = r.pts
	var L: float = r.len
	s = fposmod(s, L)
	var k := ss.bsearch(s) - 1
	k = clampi(k, 0, pts.size() - 1)
	var k1 := (k + 1) % pts.size()
	var seg := (ss[k1] if k1 > 0 else L) - ss[k]
	var t := clampf((s - ss[k]) / maxf(seg, 1e-3), 0.0, 1.0)
	var p: Vector3 = pts[k].lerp(pts[k1], t)
	var f: Vector3 = (pts[k1] - pts[k]).normalized()
	return [p, f, Vector3.UP, k]


func _ramp_k(rk: int, s: float) -> int:
	var r: Dictionary = ramps[rk]
	var ss: PackedFloat32Array = r.s
	return clampi(ss.bsearch(fposmod(s, r.len)) - 1, 0, ss.size() - 1)


func lane_w(side: int, lane: int) -> float:
	if lane >= 4:
		return float(side) * aux_c
	return float(side) * float(lane_c[lane])


## Signed distance from a to b along a carriageway (+ when b is ahead of a in the travel direction).
func gap_main(side: int, ci_a: float, ci_b: float) -> float:
	var d := fposmod(ci_b - ci_a + n * 0.5, float(n)) - n * 0.5
	return d * step * float(side)


# ---------------------------------------------------------------- spawning
func _park(veh: Veh) -> void:
	veh.mode = -1
	veh.body.visible = false
	veh.body.process_mode = Node.PROCESS_MODE_DISABLED
	veh.body.global_position = Vector3(0, -500 - vehicles.size() * 10, 0)
	veh.body.freeze = true


func _player_ci() -> Array:
	var p: Vector3 = player.global_position
	var i: int = track.nearest(p, 4)
	var w: float = (p - track.pts[i]).dot(track.right[i])
	var heading: float = (-player.global_transform.basis.z).dot(track.fwd[i])
	return [i, w, heading]


func _seed_traffic() -> void:
	_track_player()
	var pc := _player_ci()
	for veh: Veh in vehicles:
		for tries in 30:
			var ahead := rng.randf_range(-WINDOW_BEHIND * 0.8, WINDOW_AHEAD)
			# the player starts from rest: nothing just behind (it would be on top of them at once)
			# and a clear stretch ahead
			if ahead > -220.0 and ahead < 60.0:
				continue
			var dir := 1 if float(pc[2]) >= 0.0 else -1
			if _spawn(veh, int(pc[0]) + dir * int(ahead / step), false):
				break


## Put a vehicle on the road near centre index around_ci; ramp traffic if an interchange is near.
func _spawn(veh: Veh, around_ci: int, hidden: bool) -> bool:
	var ci := float(_ci(float(around_ci)))
	# on an interchange's ramp lane now and then
	if veh.kind == "car" and rng.randf() < 0.18:
		for rk in ramps.size():
			var dd: float = absf(gap_main(1, float(ramps[rk].ic), ci))
			if dd < 500.0:
				var s := rng.randf() * float(ramps[rk].len)
				var pose := ramp_pose(rk, s)
				if hidden and _visible(pose[0]):
					return false
				if _ramp_busy(rk, s, 30.0, veh):
					return false
				_place_ramp(veh, rk, s)
				return true
	# two thirds on the player's own carriageway, where the weaving is
	var own := 1
	if not _player_main.is_empty():
		own = int(_player_main.side)
	var side := own if rng.randf() < 0.68 else -own
	var lane := _lane_for(veh, rng.randi() % 4)
	var w := lane_w(side, lane)
	var pose := main_pose(side, ci, w)
	if hidden and _visible(pose[0]):
		return false
	# room in that lane (traffic and the player)
	for o: Veh in vehicles:
		if o == veh or o.mode != 0 or o.side != side:
			continue
		if absf(o.w - w) < 2.4 and absf(gap_main(side, ci, o.ci)) < 30.0 + o.length:
			return false
	if not _player_main.is_empty() and int(_player_main.side) == side and absf(float(_player_main.w) - w) < 3.0 and absf(gap_main(side, ci, float(_player_main.ci))) < 60.0:
		return false
	veh.mode = 0
	veh.side = side
	veh.ci = ci
	veh.lane = lane
	veh.w = w
	veh.w_to = w
	_driver(veh)
	veh.v = veh.v_des * rng.randf_range(0.9, 1.0)
	_activate(veh, pose)
	return true


func _place_ramp(veh: Veh, rk: int, s: float) -> void:
	veh.mode = 1
	veh.ramp = rk
	veh.rs = s
	_driver(veh)
	var r: Dictionary = ramps[rk]
	veh.v = minf(veh.v_des, float(r.vcap[_ramp_k(rk, s)]))
	veh.merge = rng.randf() < 0.82
	_activate(veh, ramp_pose(rk, s))


func _driver(veh: Veh) -> void:
	veh.aggr = clampf(rng.randfn(0.45, 0.22), 0.0, 1.0)
	veh.polite = clampf(rng.randfn(0.5, 0.25), 0.0, 1.0)
	veh.t_gap = lerpf(1.6, 0.85, veh.aggr)
	var base: float = TRUCK_V if veh.heavy else float(LANE_V[clampi(veh.lane, 0, 3)]) * (0.93 if veh.cop else 1.0)
	veh.v_des = base * lerpf(0.92, 1.1, veh.aggr) * rng.randf_range(0.97, 1.03)
	veh.exit_ic = -1
	if veh.kind != "semi" and not veh.cop and rng.randf() < 0.22:
		veh.exit_ic = 0   # leaves at the next interchange on its way
	veh.blink = 0
	veh.signal_for = 0.0
	veh.pending_lane = -1
	veh.lc_cool = rng.randf_range(2.0, 6.0)
	veh.hazard = false
	veh.near_scored = false
	veh.near_gap = 99.0
	veh.passed_side = 0


func _lane_for(veh: Veh, want: int) -> int:
	if veh.heavy:
		return 2 + rng.randi() % 2
	if veh.cop:
		return 1 + rng.randi() % 2
	return want


func _activate(veh: Veh, pose: Array) -> void:
	var p: Vector3 = pose[0]
	var f: Vector3 = pose[1]
	var up: Vector3 = pose[2]
	veh.pos = p
	veh.fwd = f
	veh.up = up
	veh.body.process_mode = Node.PROCESS_MODE_INHERIT
	veh.body.freeze = false
	veh.body.gravity_scale = 0.0
	veh.body.collision_mask = 2
	veh.body.can_sleep = false
	veh.body.sleeping = false
	veh.body.visible = true
	veh.body.global_transform = Transform3D(_basis(f, up), p)
	veh.body.linear_velocity = f * veh.v
	veh.body.angular_velocity = Vector3.ZERO
	veh.wreck_t = 0.0


func _basis(f: Vector3, up: Vector3) -> Basis:
	var z := -f.normalized()
	var x := up.cross(z).normalized()
	var y := z.cross(x).normalized()
	return Basis(x, y, z)


func _visible(p: Vector3) -> bool:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return false
	var d := p.distance_to(cam.global_position)
	if d > 700.0:
		return false
	if d < 160.0:
		return true
	return not cam.is_position_behind(p)


func _ramp_busy(rk: int, s: float, room: float, me: Veh) -> bool:
	var L: float = ramps[rk].len
	for o: Veh in vehicles:
		if o == me or o.mode != 1 or o.ramp != rk:
			continue
		var d := fposmod(o.rs - s + L * 0.5, L) - L * 0.5
		if absf(d) < room:
			return true
	return false


# ---------------------------------------------------------------- per step
func _physics_process(delta: float) -> void:
	if player == null:
		return
	if race.phase == "loading":
		# hold everyone on their spot until the race starts
		for veh: Veh in vehicles:
			if veh.mode >= 0 and veh.mode != 2:
				veh.body.global_transform = Transform3D(_basis(veh.fwd, veh.up), veh.pos)
				veh.body.linear_velocity = Vector3.ZERO
				veh.body.angular_velocity = Vector3.ZERO
		return
	var _t0 := Time.get_ticks_usec()
	_step_n += 1
	_tick += delta
	_track_player()
	side_lists[1] = []
	side_lists[-1] = []
	for v0: Veh in vehicles:
		if v0.mode == 0:
			(side_lists[v0.side] as Array).append(v0)
	var think := false
	if _tick >= 0.05:
		_tick = 0.0
		think = true
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cpos: Vector3 = cam.global_position if cam else player.global_position
	# each car thinks 20 times a second, a sixth of them on each step, so no step carries it all
	var slot := _step_n % 6
	var vi := -1
	for veh: Veh in vehicles:
		vi += 1
		if veh.pursuit:
			veh.dist_cam = veh.pos.distance_to(cpos)
			continue
		match veh.mode:
			-1:
				continue
			2:
				_wreck_step(veh, delta)
			_:
				if vi % 6 == slot and (veh.dist_cam < 500.0 or (_step_n / 6) % 2 == 0):
					_think(veh, 0.1 if veh.dist_cam >= 500.0 else 0.05)
				# 60 times a second up close (the body carries its velocity between), every 4th
				# physics step past 180 m and every 8th past 450 m, the time carried over
				var every := 2 if veh.dist_cam < 180.0 else (4 if veh.dist_cam < 450.0 else 8)
				if every > 1 and (_step_n + vi) % every != 0:
					veh.skip += delta
				else:
					_drive(veh, delta + veh.skip)
					veh.skip = 0.0
		veh.dist_cam = veh.pos.distance_to(cpos)
	if think:
		_recycle()
		_update_audio()
		if _force_wreck > 0.0:
			_force_wreck_tick()
	if _log:
		prof_us += Time.get_ticks_usec() - _t0
		prof_n += 1
	if Prof.on:
		Prof.add("traffic", Time.get_ticks_usec() - _t0)


func _track_player() -> void:
	var pc := _player_ci()
	var w: float = pc[1]
	_player_main = {}
	_player_ramp = {}
	var pv: Vector3 = player.linear_velocity
	if absf(w) < 25.5 and absf(player.global_position.y - track.pts[int(pc[0])].y) < 4.0:
		var side := 1 if w > 0.0 else -1
		var along: float = pv.dot(track.fwd[int(pc[0])]) * float(side)
		var frac: Variant = (player.global_position - track.pts[int(pc[0])]).dot(track.fwd[int(pc[0])]) / step
		_player_main = {"side": side, "ci": float(pc[0]) + frac, "w": w, "v": along}
		return
	# on a ramp?
	for rk in ramps.size():
		var r: Dictionary = ramps[rk]
		if absf(gap_main(1, float(r.ic), float(pc[0]))) > 700.0:
			continue
		var pts: PackedVector3Array = r.pts
		var best := 1e9
		var bk := -1
		for k in range(0, pts.size(), 3):
			var d := pts[k].distance_squared_to(player.global_position)
			if d < best:
				best = d
				bk = k
		if best < 64.0:
			var f: Vector3 = (pts[(bk + 1) % pts.size()] - pts[bk]).normalized()
			_player_ramp = {"ramp": rk, "s": float(r.s[bk]), "v": pv.dot(f)}
			return


## Decisions, 20 times a second: speed (IDM), lane changes, exits and merges.
func _think(veh: Veh, dt: float) -> void:
	veh.lc_cool -= dt
	veh.horn_cool -= dt
	var lead := _leader(veh)
	var gap: float = lead[0]
	var lv: float = lead[1]
	var by_player: bool = lead[2]
	var vd := veh.v_des
	if veh.mode == 1:
		var r: Dictionary = ramps[veh.ramp]
		var k := _ramp_k(veh.ramp, veh.rs)
		vd = minf(vd, float(r.vcap[k]))
		# speed up on the aux lane to merge at freeway speed
		if int(r.ci[k]) >= 0:
			vd = maxf(vd, 25.0)
	var a := _idm(veh, vd, gap, lv)
	if by_player and a < -4.0 and veh.horn_cool <= 0.0 and gap < 25.0:
		# cut up by the player: a blast on the horn
		veh.horn_cool = rng.randf_range(4.0, 9.0)
		_honk(veh)
	if a < -3.5:
		stats.brakes_hard += 1
	veh.acc = a
	if veh.mode == 0:
		_lane_logic(veh, gap, lv)
	elif veh.mode == 1:
		_ramp_logic(veh)


## The vehicle ahead: [gap bumper to bumper, its speed along, whether it is the player]
func _leader(veh: Veh) -> Array:
	var best := 400.0
	var best_v := 60.0
	var is_p := false
	if veh.mode == 0:
		for o: Veh in side_lists[veh.side]:
			if o == veh:
				continue
			if absf(o.w - veh.w) > 2.5 and absf(o.w - veh.w_to) > 2.5 and absf(o.w_to - veh.w) > 2.0:
				continue
			var d := gap_main(veh.side, veh.ci, o.ci) - (o.length + veh.length) * 0.5
			if d > -1.0 and d < best:
				best = maxf(d, 0.1)
				best_v = o.v if o.mode != 2 else 0.0
		# a wreck sliding on the carriageway
		for o: Veh in vehicles:
			if o.mode == 2 and o.pos.distance_to(veh.pos) < best + 10.0:
				var rel := o.pos - veh.pos
				var ahead := rel.dot(veh.fwd)
				var lat := absf(rel.dot(veh.fwd.cross(veh.up)))
				if ahead > 0.0 and lat < 2.6 and ahead - (o.length + veh.length) * 0.5 < best:
					best = maxf(ahead - (o.length + veh.length) * 0.5, 0.1)
					best_v = 0.0
		if not _player_main.is_empty() and int(_player_main.side) == veh.side and absf(float(_player_main.w) - veh.w) < 2.5:
			var d := gap_main(veh.side, veh.ci, float(_player_main.ci)) - (4.6 + veh.length) * 0.5
			if d > -1.0 and d < best:
				best = maxf(d, 0.1)
				best_v = float(_player_main.v)
				is_p = true
	elif veh.mode == 1:
		var L: float = ramps[veh.ramp].len
		for o: Veh in vehicles:
			if o == veh or o.mode != 1 or o.ramp != veh.ramp:
				continue
			var d := fposmod(o.rs - veh.rs, L) - (o.length + veh.length) * 0.5
			if d > -1.0 and d < best:
				best = maxf(d, 0.1)
				best_v = o.v
		if not _player_ramp.is_empty() and int(_player_ramp.ramp) == veh.ramp:
			var d := fposmod(float(_player_ramp.s) - veh.rs, L) - (4.6 + veh.length) * 0.5
			if d > -1.0 and d < best:
				best = maxf(d, 0.1)
				best_v = float(_player_ramp.v)
				is_p = true
		# on the aux lane: carriageway traffic in the aux lane too
		var r: Dictionary = ramps[veh.ramp]
		var k := _ramp_k(veh.ramp, veh.rs)
		if int(r.ci[k]) >= 0:
			var side := int(r.side[k])
			var ci := float(r.ci[k])
			for o: Veh in side_lists[side]:
				if absf(o.w - side * aux_c) < 2.4:
					var d := gap_main(side, ci, o.ci) - (o.length + veh.length) * 0.5
					if d > -1.0 and d < best:
						best = maxf(d, 0.1)
						best_v = o.v
	return [best, best_v, is_p]


func _idm(veh: Veh, vd: float, gap: float, lv: float) -> float:
	var amax := 0.75 if veh.heavy else 1.7
	var bc := 1.5 if veh.heavy else 2.2
	var s0 := 3.0
	var dv := veh.v - lv
	var ss := s0 + maxf(0.0, veh.v * veh.t_gap + veh.v * dv / (2.0 * sqrt(amax * bc)))
	var a := amax * (1.0 - pow(veh.v / maxf(vd, 1.0), 4.0) - pow(ss / maxf(gap, 0.1), 2.0))
	return clampf(a, -9.0, amax)


func _lane_logic(veh: Veh, gap: float, lv: float) -> void:
	# lane changes in progress
	if absf(veh.w - veh.w_to) > 0.05:
		return
	if veh.signal_for > 0.0:
		veh.signal_for -= 0.05
		if veh.signal_for <= 0.0 and veh.pending_lane >= 0:
			if _lane_safe(veh, veh.pending_lane):
				veh.lane = veh.pending_lane
				veh.w_to = lane_w(veh.side, veh.lane)
				stats.lane_changes += 1
			veh.pending_lane = -1
			veh.blink = 0 if absf(veh.w - veh.w_to) < 0.05 else veh.blink
		return
	veh.blink = 0
	# heading off at an interchange: work right toward lane 4, then into the aux lane
	if veh.exit_ic >= 0 or veh.lane == 4:
		var aux := _aux_here(veh)
		if aux >= 0 and veh.lane == 3:
			_start_change(veh, 4)
			return
		if _ic_ahead(veh, 1600.0) and veh.lane < 3 and veh.lc_cool <= 0.0:
			_start_change(veh, veh.lane + 1)
			return
	if veh.lc_cool > 0.0:
		return
	var max_lane := 3
	var min_lane := 2 if veh.heavy else 0
	# held up: overtake on the left, or the right if that lane is moving better
	if gap < 70.0 and lv < veh.v_des - 2.5:
		if veh.lane > min_lane and _lane_better(veh, veh.lane - 1, gap, lv) and _lane_safe(veh, veh.lane - 1):
			_start_change(veh, veh.lane - 1)
			return
		if veh.lane < max_lane and veh.aggr > 0.35 and _lane_better(veh, veh.lane + 1, gap, lv) and _lane_safe(veh, veh.lane + 1):
			_start_change(veh, veh.lane + 1)
			return
	# keep right when there's room
	if veh.lane < max_lane and rng.randf() < 0.04 + 0.08 * veh.polite:
		var ahead := _lane_gap(veh, veh.lane + 1)
		if float(ahead[0]) > 140.0 and _lane_safe(veh, veh.lane + 1):
			_start_change(veh, veh.lane + 1)
			return
	# a car waiting to merge from the aux lane: lane 4 drivers sometimes move over
	if veh.lane == 3 and veh.polite > 0.55 and _merger_near(veh) and _lane_safe(veh, 2):
		_start_change(veh, 2)


func _start_change(veh: Veh, to: int) -> void:
	veh.pending_lane = to
	veh.blink = -1 if (lane_w(veh.side, to) - veh.w) * veh.side < 0.0 else 1
	# some barely signal
	veh.signal_for = rng.randf_range(0.3, 0.7) if veh.aggr > 0.8 else rng.randf_range(1.2, 2.6)
	veh.lc_cool = rng.randf_range(5.0, 12.0)


## [gap ahead, speed ahead, gap behind, speed behind] in a lane (the player counts)
func _lane_gap(veh: Veh, lane: int) -> Array:
	var w := lane_w(veh.side, lane)
	var ga := 500.0
	var va := 60.0
	var gb := 500.0
	var vb := 0.0
	for o: Veh in side_lists[veh.side]:
		if o == veh:
			continue
		if absf(o.w - w) > 2.4 and absf(o.w_to - w) > 2.4:
			continue
		var d := gap_main(veh.side, veh.ci, o.ci)
		var room := absf(d) - (o.length + veh.length) * 0.5
		if d >= 0.0 and room < ga:
			ga = room
			va = o.v
		elif d < 0.0 and room < gb:
			gb = room
			vb = o.v
	if not _player_main.is_empty() and int(_player_main.side) == veh.side and absf(float(_player_main.w) - w) < 2.6:
		var d := gap_main(veh.side, veh.ci, float(_player_main.ci))
		var room := absf(d) - (4.6 + veh.length) * 0.5
		if d >= 0.0 and room < ga:
			ga = room
			va = float(_player_main.v)
		elif d < 0.0 and room < gb:
			gb = room
			vb = float(_player_main.v)
	return [ga, va, gb, vb]


func _lane_safe(veh: Veh, lane: int) -> bool:
	var g := _lane_gap(veh, lane)
	var need_a := maxf(8.0, veh.v * 0.6 + (veh.v - float(g[1])) * 2.0)
	var need_b := maxf(7.0, float(g[3]) * 0.7 + (float(g[3]) - veh.v) * 2.6)
	return float(g[0]) > need_a and float(g[2]) > need_b


func _lane_better(veh: Veh, lane: int, gap: float, lv: float) -> bool:
	var g := _lane_gap(veh, lane)
	return float(g[0]) > gap + 25.0 or (float(g[0]) > 45.0 and float(g[1]) > lv + 2.0)


## The interchange index whose aux span this carriageway vehicle is in, or -1.
func _aux_here(veh: Veh) -> int:
	var g := float(track.fw.gore) / step
	for rk in ramps.size():
		var d := fposmod(veh.ci - float(ramps[rk].ic) + n * 0.5, float(n)) - n * 0.5
		# well inside the aux lane: from its start to 60 m before the exit
		var lo := -g + 5.0
		var hi := g - 30.0
		if veh.side < 0:
			var t := lo
			lo = -hi
			hi = -t
		if d > lo and d < hi:
			return rk
	return -1


func _ic_ahead(veh: Veh, dist: float) -> bool:
	for rk in ramps.size():
		var d := gap_main(veh.side, veh.ci, float(ramps[rk].ic))
		if d > 0.0 and d < dist:
			return true
	return false


func _merger_near(veh: Veh) -> bool:
	for o: Veh in vehicles:
		if o.mode == 1 and o.blink != 0:
			var r: Dictionary = ramps[o.ramp]
			var k := _ramp_k(o.ramp, o.rs)
			if int(r.ci[k]) >= 0 and int(r.side[k]) == veh.side:
				var d := gap_main(veh.side, veh.ci, float(r.ci[k]))
				if d > -10.0 and d < 70.0:
					return true
	return false


## On the ramp lane: merge from the aux lane into lane 4 when there's a gap.
func _ramp_logic(veh: Veh) -> void:
	var r: Dictionary = ramps[veh.ramp]
	var k := _ramp_k(veh.ramp, veh.rs)
	var ci := int(r.ci[k])
	if ci < 0:
		veh.blink = 0
		return
	if not veh.merge:
		veh.blink = 0
		return
	var side := int(r.side[k])
	# the lane-4 traffic alongside, as if this vehicle were already there
	veh.blink = -1
	if veh.signal_for <= 0.0:
		veh.signal_for = rng.randf_range(0.8, 1.6)
	veh.signal_for -= 0.05
	if veh.signal_for > 0.0:
		return
	var probe := Veh.new()
	probe.side = side
	probe.ci = float(ci)
	probe.w = side * aux_c
	probe.v = veh.v
	probe.length = veh.length
	if _lane_safe_probe(probe, veh):
		veh.mode = 0
		veh.side = side
		veh.ci = float(ci)
		veh.w = side * aux_c
		veh.lane = 3
		veh.w_to = lane_w(side, 3)
		veh.blink = -1
		veh.exit_ic = -1 if rng.randf() < 0.8 else 0
		veh.lc_cool = rng.randf_range(6.0, 12.0)
		veh.v_des = (TRUCK_V if veh.heavy else float(LANE_V[3])) * lerpf(0.92, 1.1, veh.aggr)
		stats.merges += 1


func _lane_safe_probe(probe: Veh, me: Veh) -> bool:
	var w := lane_w(probe.side, 3)
	for o: Veh in side_lists[probe.side]:
		if o == me or absf(o.w - w) > 2.4:
			continue
		var d := gap_main(probe.side, probe.ci, o.ci)
		var room := absf(d) - (o.length + probe.length) * 0.5
		if d >= 0.0 and room < maxf(8.0, probe.v * 0.5):
			return false
		if d < 0.0 and room < maxf(8.0, o.v * 0.7 + (o.v - probe.v) * 2.5):
			return false
	if not _player_main.is_empty() and int(_player_main.side) == probe.side and absf(float(_player_main.w) - w) < 2.8:
		var d := gap_main(probe.side, probe.ci, float(_player_main.ci))
		if absf(d) < maxf(14.0, float(_player_main.v) * 0.8):
			return false
	return true


## Move along: the reference point advances by speed; the body is steered onto it by velocity.
func _drive(veh: Veh, dt: float) -> void:
	veh.v = maxf(0.0, veh.v + veh.acc * dt)
	veh.brake = clampf(-veh.acc / 3.0, 0.0, 1.0) if veh.acc < -0.6 else 0.0
	var pose: Array
	if veh.mode == 0:
		veh.ci = _ci(veh.ci + float(veh.side) * veh.v * dt / step)
		# lateral: ease toward the lane, a lane change takes about 3.5 s
		var dw := veh.w_to - veh.w
		var lat_max := lerpf(0.9, 1.5, veh.aggr) * (0.6 if veh.heavy else 1.0)
		var want := clampf(dw * 1.2, -lat_max, lat_max)
		veh.lat_v = move_toward(veh.lat_v, want, dt * 1.6)
		veh.w += veh.lat_v * dt
		if absf(dw) < 0.03:
			veh.w = veh.w_to
			veh.lat_v = 0.0
			if veh.blink != 0 and veh.signal_for <= 0.0:
				veh.blink = 0
		pose = main_pose(veh.side, veh.ci, veh.w)
		# into the aux lane far enough: onto the ramp lane
		if veh.lane == 4 and absf(veh.w) > aux_c - 0.4:
			var rk := _aux_here(veh)
			if rk >= 0:
				var key := veh.side * 1000000 + int(round(veh.ci))
				if ramps[rk].key.has(key):
					var kk: int = ramps[rk].key[key]
					veh.mode = 1
					veh.ramp = rk
					veh.rs = float(ramps[rk].s[kk])
					veh.blink = 0
					veh.merge = rng.randf() < 0.15
					veh.exit_ic = -1
					stats.exits += 1
					pose = ramp_pose(rk, veh.rs)
			else:
				# missed it: back into lane 4
				veh.lane = 3
				veh.w_to = lane_w(veh.side, 3)
	else:
		veh.rs = fposmod(veh.rs + veh.v * dt, float(ramps[veh.ramp].len))
		pose = ramp_pose(veh.ramp, veh.rs)
	steer_body(veh, pose, dt)


## Put the body on the reference pose by velocity, with the looks (wheels, lean, lamps).
func steer_body(veh: Veh, pose: Array, dt: float) -> void:
	var p: Vector3 = pose[0]
	var f: Vector3 = pose[1]
	var up: Vector3 = pose[2]
	# a lane change turns the nose a touch
	if veh.mode == 0 and absf(veh.lat_v) > 0.01:
		var r := f.cross(up).normalized()
		f = (f + r * veh.lat_v * float(veh.side) / maxf(veh.v, 5.0)).normalized()
	veh.pos = p
	veh.fwd = f
	veh.up = up
	var body := veh.body
	var xf := body.global_transform
	var err := p - xf.origin
	if err.length() > 3.0 or (body.linear_velocity - f * veh.v).length() > 9.0:
		if player.global_position.distance_to(xf.origin) < veh.length + 6.0 and not veh.pursuit:
			# shoved well off its line by the player: it has lost it
			_wreck(veh, 0.4)
			return
		# off its line with nobody near (a hitch in the frame rate): back onto it
		body.global_transform = Transform3D(_basis(f, up), p)
		body.linear_velocity = f * veh.v
		body.angular_velocity = Vector3.ZERO
		xf = body.global_transform
		err = Vector3.ZERO
	body.linear_velocity = f * veh.v + err * (7.0 if err.length() < 0.6 else 3.0)
	var want_b := _basis(f, up)
	var qe := (Quaternion(want_b) * Quaternion(xf.basis.orthonormalized()).inverse()).normalized()
	var ang := qe.get_angle()
	if ang > PI:
		ang -= TAU
	var axis := qe.get_axis() if ang > 1e-4 else Vector3.UP
	body.angular_velocity = axis * ang * 9.0
	# looks: wheels turn, the body leans into a lane change and dips under braking (only where it shows)
	if veh.dist_cam < 140.0:
		veh.roll_dist += veh.v * dt
		veh.roll = lerpf(veh.roll, clampf(veh.lat_v * float(veh.side) * 0.018, -0.03, 0.03), dt * 3.0)
		veh.pitch = lerpf(veh.pitch, clampf(-veh.acc * 0.006, -0.02, 0.035), dt * 4.0)
	_lamp_state(veh)


func _lamp_state(veh: Veh) -> void:
	if veh.lamps == null:
		return
	var bl := veh.blink
	var l := 1.0 if bl < 0 or veh.hazard else 0.0
	var r := 1.0 if bl > 0 or veh.hazard else 0.0
	# only when something changed: each call is a trip to the renderer
	var key := int(veh.brake * 20.0) * 4 + int(l) * 2 + int(r)
	if key != veh.lamp_key:
		veh.lamp_key = key
		veh.lamps.set_instance_shader_parameter("brake", veh.brake)
		veh.lamps.set_instance_shader_parameter("blink_l", l)
		veh.lamps.set_instance_shader_parameter("blink_r", r)
		if veh.flares:
			veh.flares.set_instance_shader_parameter("brake", veh.brake)
	# the ink outline only up close (it doubles the draw)
	var want := veh.dist_cam < 55.0
	if want != veh.outlined:
		veh.outlined = want
		for pair in veh.mats:
			(pair[0] as Material).next_pass = pair[1] if want else null


# ---------------------------------------------------------------- contact and wrecks
signal cop_contact(cop, other, rel: float)

func _on_contact(other: Node, veh: Veh) -> void:
	if veh.mode == -1:
		return
	if veh.cop:
		var rv: float = 0.0
		if other is RigidBody3D:
			rv = ((other as RigidBody3D).linear_velocity - veh.body.linear_velocity).length()
		cop_contact.emit(veh, other, rv)
		return
	if other is RigidBody3D and other.has_meta("cop") and veh.mode != 2:
		var rv2: float = ((other as RigidBody3D).linear_velocity - veh.body.linear_velocity).length()
		if rv2 > 4.0:
			_wreck(veh, clampf(rv2 / 20.0, 0.2, 1.0), false)
		return
	if other == player and veh.mode == 2:
		# into a wreck: that's a crash too (no new wreck, but the chain goes)
		var rw: float = (player.linear_velocity - veh.body.linear_velocity).length()
		if rw > 6.0 and veh.horn_cool <= 0.0:
			veh.horn_cool = 1.0
			touched.emit(veh, 1.0)
		return
	if other == player:
		var rel: float = (player.linear_velocity - veh.body.linear_velocity).length()
		if rel > 3.5 and veh.mode != 2:
			_wreck(veh, clampf(rel / 20.0, 0.2, 1.0))
		elif veh.mode != 2:
			touched.emit(veh, clampf(rel / 10.0, 0.0, 1.0))
			veh.horn_cool = 0.0
			if veh.horn_cool <= 0.0:
				_honk(veh)
				veh.horn_cool = 5.0
			veh.acc = -5.0
	elif other is RigidBody3D and other.has_meta("traffic") and veh.mode != 2:
		var ov: Veh = null
		for o: Veh in vehicles:
			if o.body == other:
				ov = o
		if ov and ov.mode == 2:
			_wreck(veh, 0.4, false)


func _wreck(veh: Veh, strength: float, by_player := true) -> void:
	if veh.mode == 2:
		return
	veh.mode = 2
	veh.hazard = true
	veh.blink = 0
	veh.brake = 1.0
	veh.wreck_t = 0.0
	veh.body.gravity_scale = 1.0
	veh.body.collision_mask = 1 | 2
	# a wreck that has come to rest goes to sleep (no contacts, no solving) until something hits it
	veh.body.can_sleep = true
	veh.body.angular_damp = 2.5
	veh.body.linear_damp = 0.35
	# keep what the hit gave it, but not a launch
	var lv := veh.body.linear_velocity
	if lv.y > 1.5:
		veh.body.linear_velocity = Vector3(lv.x, 1.5, lv.z)
	veh.body.angular_velocity = veh.body.angular_velocity.limit_length(2.2)
	stats.wrecks += 1
	if by_player:
		crashed.emit(veh, strength)
	_lamp_state(veh)


func _wreck_step(veh: Veh, dt: float) -> void:
	veh.wreck_t += dt
	veh.pos = veh.body.global_position
	veh.v = veh.body.linear_velocity.length()
	# tyres scrub it down; it comes to rest with its hazards on
	# (not once it has gone to sleep at rest: setting a velocity would wake it)
	var lv := veh.body.linear_velocity
	var hv := Vector3(lv.x, 0, lv.z)
	if hv.length() > 0.1 and not veh.body.sleeping:
		veh.body.linear_velocity = lv - hv.normalized() * minf(hv.length(), 4.5 * dt)
	veh.roll_dist += veh.v * dt * 0.3
	veh.brake = 1.0
	_lamp_state(veh)
	if veh.pos.y < -50.0:
		_park(veh)


func _honk(veh: Veh) -> void:
	if veh.dist_cam > 90.0:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load("res://assets/sfx/traffic/%s.ogg" % veh.horn)
	p.unit_size = 14.0
	p.max_distance = 160.0
	p.volume_db = -2.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	p.pitch_scale = rng.randf_range(0.95, 1.05)
	veh.body.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


## test hook (APEX_FWWRECK=<secs>): every <secs> the nearest moving car within 90 m of the player
## is turned loose as a wreck with a shove, to pile wrecks up round the player
var _force_wreck := float(OS.get_environment("APEX_FWWRECK")) if OS.get_environment("APEX_FWWRECK") != "" else 0.0
var _force_t := 0.0
func _force_wreck_tick() -> void:
	_force_t += 0.05
	if _force_t < _force_wreck:
		return
	_force_t = 0.0
	var best: Veh = null
	var bd := 90.0
	for veh: Veh in vehicles:
		if veh.mode == 0 and not veh.cop:
			var d := veh.pos.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = veh
	if best:
		_wreck(best, 0.5, false)
		best.body.angular_velocity += Vector3(0, rng.randf_range(-2.0, 2.0), 0)
		print("FWWRECK forced (%.0f m) wrecks now %d" % [bd, vehicles.filter(func(o): return o.mode == 2).size()])


# ---------------------------------------------------------------- recycling
func _recycle() -> void:
	var pc := _player_ci()
	var pci: int = pc[0]
	var dir := 1 if float(pc[2]) >= 0.0 else -1
	for veh: Veh in vehicles:
		if veh.pursuit or (veh.cop and veh.recover_t > 0.0):
			continue
		if veh.mode == -1:
			if veh.reserve:
				continue
			var at := pci + dir * int(rng.randf_range(650.0, WINDOW_AHEAD) / step)
			if rng.randf() < 0.25:
				at = pci - dir * int(rng.randf_range(300.0, WINDOW_BEHIND) / step)
			_spawn(veh, at, true)
			continue
		var d := 0.0
		if veh.mode == 0:
			d = gap_main(dir, float(pci), veh.ci)
		else:
			var vi: int = track.nearest(veh.pos, 6)
			d = gap_main(dir, float(pci), float(vi))
		var gone := d > WINDOW_AHEAD + 150.0 or d < -WINDOW_BEHIND - 80.0
		if veh.mode == 2 and veh.wreck_t > 25.0 and veh.dist_cam > 220.0:
			gone = true
		if gone and not _visible(veh.pos):
			_park(veh)
			stats.recycled += 1


# ---------------------------------------------------------------- sound
func _make_audio() -> void:
	var roll: AudioStream = load("res://assets/sfx/tyres/asphalt_roll_loop.ogg")
	for k in 5:
		var p := AudioStreamPlayer3D.new()
		p.stream = roll
		p.unit_size = 9.0
		p.max_distance = 110.0
		p.volume_db = -6.0
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		add_child(p)
		_audio.append([p, null])
	var amb := AudioStreamPlayer.new()
	amb.stream = load("res://assets/sfx/ambience/city_traffic_loop.ogg")
	amb.volume_db = -20.0
	amb.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(amb)
	amb.play()


func _update_audio() -> void:
	var near: Array = []
	for veh: Veh in vehicles:
		if veh.mode >= 0 and veh.dist_cam < 110.0:
			near.append(veh)
	near.sort_custom(func(a, b): return a.dist_cam < b.dist_cam)
	for k in _audio.size():
		var slot: Array = _audio[k]
		var p: AudioStreamPlayer3D = slot[0]
		if k < near.size():
			var veh: Veh = near[k]
			if p.get_parent() != veh.body:
				p.get_parent().remove_child(p)
				veh.body.add_child(p)
				p.position = Vector3.ZERO
				p.play(rng.randf() * 2.0)
			p.pitch_scale = clampf(0.55 + veh.v / 34.0, 0.5, 1.6) * (0.8 if veh.heavy else 1.0)
			p.volume_db = -9.0 + (5.0 if veh.heavy else 0.0)
			slot[1] = veh
		elif p.playing:
			p.stop()
			slot[1] = null


## The traffic vehicle nearest a point within r, or null (used for scoring).
func active() -> Array:
	var out: Array = []
	for veh: Veh in vehicles:
		if veh.mode >= 0:
			out.append(veh)
	return out
