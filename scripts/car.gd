extends RigidBody3D
const Prof := preload("res://scripts/prof.gd")
## A car: raycast suspension with anti-roll bars, a combined-slip tyre model with load sensitivity,
## wheel spin dynamics integrated in substeps, engine torque curve, clutch, gearbox, differentials,
## brakes with bias, ABS and traction control, aerodynamic drag and downforce, and damage.

const Perf = preload("res://scripts/perf.gd")
const CarPaint = preload("res://scripts/car_paint.gd")
const CarLights = preload("res://scripts/car_lights.gd")
const CarDecals = preload("res://scripts/car_decals.gd")
const CarRims = preload("res://scripts/car_rims.gd")
const CarShadow = preload("res://scripts/car_shadow.gd")
const AIR := 1.225
const G := 9.81
const LOAD_SENS := 0.09
## Cornering grip while the car grips (update 59): extra sideways hold at the front, and twice that
## at the rear so the car stays as settled as before (it was the lift-off spins that grew).
var CORNER_GRIP := 0.10
const CORNER_REAR := 2.0
const ASSIST_CG := 1.0   # full input asks for the angle that uses the cornering grip too
const STEER_QUICK := 1.5
var _corner_scale := 1.0   # less on tall, narrow road cars that would tip onto two wheels

signal impact(car, strength: float, pos: Vector3, other)
signal shifted(car, gear: int)
signal nos_fired(car)

var spec: Dictionary
var car_id := ""
var display_name := ""
var is_player := false
var driver_name := ""

# --- inputs, written by the player controls or the AI every physics tick
var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0
var in_handbrake := 0.0
var auto_gears := true
var abs_on := true
var tc_on := true
var stability_on := false
var steer_assist := true
var frozen_input := false
var allow_auto_reverse := true   # player: hold brake at a stop to reverse
var force_reverse := false       # AI recovery
## Drift assist (build 19, the player's car): once a handbrake turn or a power slide starts, the
## slide angle follows the steering and throttle, so a drift is easy to hold and to straighten out
## of without losing much speed. drift is 0..1, how far the assist is engaged.
## Rev-up start (build 19): while the start lights count down the player can rev the engine with
## the throttle (brakes held, clutch in). launch() at the green judges the revs against
## launch_zone() and gives a strong, plain, bogged or wheelspinning getaway for a moment.
var prestart := false
var _rev_in := 0.0
var launch_t := 0.0
var launch_mul := 1.0
var launch_grip := 1.0
var launch_push := 0.0   # share of g pushed forward early in a good launch, fading over launch_t
var _launch_len := 1.0
# a perfect or good start carries the car off the line (build 82, Jesse: the revs fell away
# at the green and the throttle had to be pressed again): the throttle is held for the
# launch at least this much, and the clutch slips at the revs you launched with
var launch_hold := 0.0
# nitrous (build 82, Jesse: "a nice little boost but shouldnt be game breaking", 3 to 4 seconds).
# A bottle gives NOS_TIME seconds of boost; the race hands out the bottles.
const NOS_TIME := 3.5
const NOS_BOOST := 0.15   # more engine torque (traction control may take some of it in low gears)
const NOS_PUSH := 0.04    # and a push of this share of g, so a car short of grip still feels it
var nos_left := 0        # bottles ready
# update 83 (Jesse: "You get 2 uses per race. Meaning it's self regenerating over time", drag once):
# after a burn the bottle fills back up over NOS_REGEN seconds while uses are left
const NOS_REGEN := 45.0
var nos_spare := 0       # refills still to come this race
var nos_charge := 0.0    # 0..1 while the bottle refills
var nos_t := 0.0         # seconds of burn left
var nos_hex := "3d7bff"  # flame colour
var nos_fx: Node3D = null
var _launch_rpm := 0.0
var _zone := Vector2.ZERO   # launch_zone(), worked out once per spec
var contact_shadow: MeshInstance3D = null
var _beam: MeshInstance3D = null
var _shadow_fade := 1.0
var drift_assist := false
var drift := 0.0
var drift_beta := 0.0            # signed slide angle in radians (negative: tail out to the left)
var _drift_quiet := 0.0
var _prev_vdir := Vector3.ZERO
## Drift weight (build 37, Jesse: swinging in was too arcadey). _load is how much weight the nose
## carries from a lift, a brake or a flick of the wheel just before the entry; it makes the tail
## come round quicker and further. _spin_t is set when a slide is overdone: the assist lets go and
## the car spins as it would.
var _load := 0.0
var _spin_t := 0.0
var _last_steer_sign := 0.0
var _flick_t := 9.0
var _prev_thr := 0.0

# --- drivetrain state
var gear := 1  # -1 reverse, 0 neutral, 1.. forward
var rpm := 900.0
# what the dials show (build 82, Jesse: the drag needle glitched). The engine rpm saws by a few
# hundred rpm at 10 to 12 Hz while traction control works the wheelspin, and at 30 fps that reads
# as a stutter. An alpha-beta filter takes the saw out but tracks a rising rev with almost no lag,
# so the shift band still reads true.
var rpm_needle := 900.0
var _needle_v := 0.0
var throttle_eff := 0.0
var shift_timer := 0.0
var pending_gear := 1
var t_peak := 300.0
var reverse_hold := 0.0
var limiter := 0.0
var engine_load := 0.0
var _since_shift := 0.0
var dbg_te := 0.0
var tc_cut := 1.0
var assist_geo := 1.0
var assist_peak := 0.2

# --- telemetry for HUD, audio, AI
var speed := 0.0         # m/s along the car's forward
var speed_abs := 0.0
var _spring_vis := []   # (build 167) [spring mesh, rest transform, wheel index, rest length]
var lat_g := 0.0
var long_g := 0.0
var slip_max := 0.0
var skid := 0.0
var on_curb := false
var off_road := 0.0
# rally (update 112): the share of the wheels on gravel this step (surface 4), and the share of its
# tarmac grip a tyre has there. A gravel stage also widens the slip peak (slip_scale, set by the race),
# so the car moves around under you and a slide builds slowly and holds.
var on_gravel := 0.0
var gravel_grip := 0.66
var stage_gravel := false   # set by the race before the car's sounds are made
const GRAVEL_SLIDE := 0.95   # grip kept past the peak on gravel (tarmac: 0.90, race tyres 0.86)
const GRAVEL_ROLL := 0.016   # extra rolling drag on loose stones, a share of the wheel load
const MUD_ROLL := 0.045      # extra drag in deep mud, a share of the wheel load (build 162)
# (build 163) deep mud (surface 6, the ruts) and snow (7): the tyre sinks in, more the more it spins
# and the slower it rolls, and ploughing through costs drag in proportion to how deep it sits
const SINK_MUD := Vector2(0.18, 0.2)      # resting sink, extra when spinning hard (m); (build 169) deeper, (171) deeper again
const SINK_SNOW := Vector2(0.05, 0.08)   # packed snow on the trails
# (build 169, Jesse: "the mud isn't mud", "deep snow"): every soft ground takes the tyre in now,
# each by its own amount: soft mud, loose sand, and deep powder off the trails
const SINK_SOFT_MUD := Vector2(0.11, 0.16)
const SINK_SAND := Vector2(0.04, 0.07)
const SINK_DEEP_SNOW := Vector2(0.2, 0.14)
const SINK_DRAG := 0.32                  # extra rolling drag per metre sunk, a share of the load
# (build 171, Jesse: the mud still didn't act like mud) mud holds on to the tyre the faster it is
# pushed through, and a tyre spinning in it only digs: past the peak it keeps little of its pull
const MUD_VISC := 0.2     # drag per (m/s x m sunk), a share of the load, in mud and deep mud
const MUD_SLIDE := 0.62    # pull kept by a spinning tyre in mud (dry ground keeps 0.90, gravel 0.95)
# dirt feel (Jesse, Dec 13: "the dirt needs to feel like dirt, more slidey and bumpy than asphalt"):
# on gravel the tyre reaches its peak at a bigger slip angle, so the car drifts wider and a slide
# comes on gently and lasts. The bumps are in the stage's road itself (stage_road.gd, Dec 14:
# a made-up ripple added to the springs read as a car with no suspension)
const GRAVEL_PEAK := 1.45     # slip at peak grip on gravel, against tarmac
var rough := 0.0              # how hard the road is working the springs just now, 0..1 (for the buzz)
var grounded := 0
var abs_active := false
var tc_active := false

# --- damage 0..1
var damage := {"engine": 0.0, "aero": 0.0, "susp": 0.0, "body": 0.0}
var damage_enabled := true
## Scrapes that show on the body (build 18): side -> {"lvl", "x", "y"} (see CarDecals.scuffs).
var scuff := {}
var _scuff_shown := {}
var _scrape_acc := 0.0
var _last_hit_time := -10.0
var _deform_cooldown := 0.0
var _body_mesh: MeshInstance3D
var _pristine: ArrayMesh
var _deform_arrays := []

var wheels: Array = []
var model: Node3D
var _axle_vis := []   # (build 162) [axle node, rest transform, left wheel, right wheel]
var body_box: CollisionShape3D
var _ray_q := PhysicsRayQueryParameters3D.new()
## (QA pass, build 165) crawler tyres are swept as a cylinder of the tyre's size, not a single ray
## down the middle: a ray only finds a ledge once the hub is over it, so the body ran into the rock
## first and the truck sat against a step it should have walked up. The cylinder meets the step's
## edge at the front of the tyre, so the wheel rises onto it and the tyre's own push climbs it.
var _tyre_q: PhysicsShapeQueryParameters3D = null
var _tyre_shapes := {}   # radius*1000 + width -> CylinderShape3D
var _prev_vel := Vector3.ZERO
var substeps := 4
var steer_angle := 0.0
var _steer_smooth := 0.0
var vis_steer := 0.0   # front wheel angle shown on the model (centre of the axle, radians)
var mass_static := 1200.0
var half_track := 0.8
var wheelbase := 2.6
var _rear_roll_trim := 1.0
var _nan_dbg := OS.get_environment("APEX_NANDBG") != ""
var misalign := 0.0
var lights_mat: Array = []
var lamps = null  # CarLights: headlights, tail and brake lights, reversing lights
var brake_light := 0.0
var night := false
var ghost := 0.0          # seconds left passing through other cars (pit lane, after a reset)
# tyres: wear 0..1 costs up to 18% grip; only on in long races
var tyre_wear := 0.0
var wear_on := false
var wear_per_m := 0.0      # set by the race from the lap length
var pit_cap := -1.0        # m/s speed limit in the pit lane, 0 = stopped in the box, <0 = none
# set by the race each tick: 0..1 share of the slipstream of a car ahead
var draft := 0.0
var curb_grip := 0.96   # lower in the wet: painted kerbs get slippery
# in the rain (build 82) the tyres reach their lower peak grip at smaller slip, so they answer
# the wheel and the pedals as firmly as in the dry on a straight and only give up sooner at
# the limit: braking and hard cornering. 1.0 in the dry; the race sets it with the wet grip.
var slip_scale := 1.0
# wall scrapes (for sparks): time left, where, and how hard
var scrape_t := 0.0
var scrape_point := Vector3.ZERO
var scrape_v := 0.0
# visual body motion (roll and pitch from the g-forces)
var _roll := 0.0
var _pitch := 0.0
var _body_pivot := Vector3.ZERO


class Wheel:
	var name := ""
	var pivot: Node3D       # moves with suspension, steers
	var mesh: Node3D        # spins
	var pos := Vector3.ZERO # centre at static ride height (car local)
	var mount := Vector3.ZERO
	var radius := 0.33
	var width := 0.25
	var front := true
	var left := true
	var drive := 0.0        # share of axle torque routed here (set by diff each step)
	var omega := 0.0
	var spin := 0.0
	var steer := 0.0
	var travel := 0.12
	var comp := 0.0
	var comp_prev := 0.0
	var raw := 0.0          # compression before the travel limit (build 162: dampers keep working when bottomed)
	var raw_prev := 0.0
	var sink := 0.0         # how far the tyre has sunk into deep mud or snow (build 163)
	var k := 30000.0
	var c := 3000.0
	var fz := 0.0
	var fz_static := 3000.0
	var contact := false
	var hit := Vector3.ZERO
	var normal := Vector3.UP
	var grip := 1.0
	var surface := 0
	var kappa := 0.0
	var alpha := 0.0
	var fx := 0.0
	var fy := 0.0
	var brake_t := 0.0
	var drive_t := 0.0
	var inertia := 1.1
	var abs_cut := 1.0
	var mesh_basis := Basis()
	var hub := Vector3.ZERO      # hub centre in the wheel mesh's own space


func setup(car_spec: Dictionary, scene: PackedScene) -> void:
	spec = car_spec
	car_id = spec.id
	mud_tyres = str(spec.get("tyres", "")) == "mt"
	_rebound = 2.2 if mud_tyres else 1.0
	display_name = spec.name
	mass = spec.mass
	mass_static = spec.mass
	t_peak = Perf.torque_peak(spec)
	_zone = Vector2.ZERO
	misalign = spec.get("misalign", 0.0)
	collision_layer = 2
	collision_mask = 1 | 2
	contact_monitor = true
	max_contacts_reported = 6  # AI cars report 3 (race.gd)
	continuous_cd = true
	can_sleep = false
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.08
	gravity_scale = 1.0
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.25
	physics_material_override.bounce = 0.05

	model = scene.instantiate()
	add_child(model)
	_fix_materials(model)
	lamps = CarLights.make(car_id)
	if lamps:
		model.add_child(lamps)
		for m in lights_mat:
			m.emission_energy_multiplier = 0.25
	# rims (update 89): another car's wheels, fitted to this car's own wheel size
	var rim_fit := {}
	if not spec.get("rim_spec", {}).is_empty():
		rim_fit = CarRims.swap(model, spec, spec.rim_spec)
	var dims: Dictionary = spec.dims
	var ws: Dictionary = spec.wheels
	var fz_sum := 0.0
	# wheel geometry from the model
	var zf := 0.0
	var zr := 0.0
	var zm := 0.0
	# six-wheelers (build 159): the middle axle comes after the rear one, so wheels[0..3] stay
	# the front and rear pairs everywhere else; the middle pair is driven and braked as a rear axle
	var keys := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
	if ws.has("Wheel_ML") and ws.has("Wheel_MR"):
		keys += ["Wheel_ML", "Wheel_MR"]
	for key in keys:
		var w := Wheel.new()
		w.name = key
		var d: Array = ws[key]
		w.pos = Vector3(d[0], d[1], d[2])
		w.radius = d[3]
		w.width = d[4]
		w.front = key.begins_with("Wheel_F")
		w.left = key.ends_with("L")
		wheels.append(w)
		if w.front:
			zf = w.pos.z
		elif key.begins_with("Wheel_M"):
			zm = w.pos.z
		else:
			zr = w.pos.z
	_rear_axles = (wheels.size() - 2) / 2
	# a tandem steers about the middle of its two axles
	if _rear_axles > 1:
		zr = (zr + zm) * 0.5
	wheelbase = absf(zr - zf)
	_rear_roll_trim = 1.0
	if not spec.get("race", false):
		_rear_roll_trim = 1.0 - 0.45 * clampf((float(spec.cog_height) - 0.55) / 0.15, 0.0, 1.0)
	half_track = absf(wheels[0].pos.x)
	_corner_scale = 1.0
	if not spec.get("race", false):
		var ssf := half_track / maxf(float(spec.cog_height), 0.2) / (float(spec.tire_mu) * Perf.ARCADE_GRIP)
		_corner_scale = clampf((ssf - 1.0) / 0.25, 0.0, 1.0)
	# centre of mass from weight distribution and cog height
	var wf: float = spec.weight_front
	var z_cg: float = zr - wf * (zr - zf)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, spec.cog_height, z_cg)
	_body_pivot = Vector3(0, spec.cog_height, z_cg)
	var L: float = dims.length
	var W: float = dims.width
	var H: float = dims.height
	inertia = Vector3(mass * (H * H + L * L) / 12.0 * 0.85, mass * (W * W + L * L) / 12.0 * 0.85, mass * (W * W + H * H) / 12.0 * 0.9)
	if spec.type == "crawler":
		# (build 167, Jesse: "weighty but powerful") a crawler's weight sits in its axles, frame and
		# tyres, far out from the middle: slower to pitch and roll, so it rocks over obstacles
		# instead of bouncing off them, and feels heavy to turn
		inertia *= Vector3(1.4, 1.2, 1.4)
	# suspension: rates from ride frequency, travel deep enough for the static sag
	for w in wheels:
		var share: float = wf * 0.5 if w.front else (1.0 - wf) * 0.5 / _rear_axles
		var mc: float = mass * share
		var f: float = spec.spring_f if w.front else spec.spring_r
		w.k = mc * pow(TAU * f, 2.0)
		w.c = 2.0 * spec.damping * sqrt(w.k * mc)
		w.fz_static = mc * G
		var sag = w.fz_static / w.k
		w.travel = maxf(spec.travel, sag * 1.7)
		w.comp = sag
		w.comp_prev = sag
		w.raw = sag
		w.raw_prev = sag
		w.mount = w.pos + Vector3.UP * (w.travel - sag - float(spec.get("ride", 0.0)))
		w.inertia = 0.9 + 1.6 * w.radius * w.radius * (2.0 if spec.race else 1.6)
		fz_sum += w.fz_static
	# collision: a box over the body, clear of the ground
	var clear := 0.12 if spec.race else 0.17
	if spec.type in ["suv", "truck", "truck_classic", "trophy_truck", "ev_truck"]:
		clear = 0.32
	elif spec.type == "crawler":
		# crawlers (build 159): the box starts well up, so rocks reach the tyres before the body
		clear = clampf(wheels[0].pos.y + wheels[0].radius * 0.35, 0.45, 0.95)
	var top: float = maxf(H * 0.92, clear + 0.5)
	body_box = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(W * 0.9, top - clear, L * 0.94)
	body_box.shape = box
	body_box.position = Vector3(0, (top + clear) * 0.5, -(dims.front + dims.rear) * 0.5)
	add_child(body_box)
	# visual wheel pivots
	for w in wheels:
		var mi: Node3D = model.find_child(w.name, true, false)
		if mi == null:
			mi = model.find_child(w.name + "_*", true, false)
		w.pivot = Node3D.new()
		w.pivot.position = w.pos
		add_child(w.pivot)
		if mi:
			var t: Transform3D = mi.transform
			mi.get_parent().remove_child(mi)
			w.pivot.add_child(mi)
			# the pack poses front wheels already steered (some cambered): straighten the fitted
			# axle (tools/wheel_axes.py) onto the car's x axis and spin about the fitted hub
			if rim_fit.has(w.name):
				w.mesh_basis = rim_fit[w.name][0]
				w.hub = rim_fit[w.name][1]
			else:
				var ax_d: Array = spec.get("axles", {}).get(w.name, [])
				var a := Vector3.RIGHT
				if ax_d.size() == 6:
					a = Vector3(ax_d[0], ax_d[1], ax_d[2])
					w.hub = Vector3(ax_d[3], ax_d[4], ax_d[5])
				a = (t.basis * a).normalized()
				if a.x < 0.0:
					a = -a
				var fix := Basis(Quaternion(a, Vector3.RIGHT)) if a.x < 0.99995 else Basis()
				w.mesh_basis = fix * t.basis
			mi.transform = Transform3D(w.mesh_basis, -(w.mesh_basis * w.hub))
			w.mesh = mi
	# (build 162) solid axles cut out of the body (tools/offroad_export.py): unsprung, so they hang
	# from the car itself, not the leaning body, and follow their two wheels up, down and across
	for ax_d in [["Axle_F", 0, 1], ["Axle_R", 2, 3]]:
		var an: Node3D = model.find_child(ax_d[0], true, false)
		if an and wheels.size() > 3:
			var at: Transform3D = an.transform
			var par: Node = an.get_parent()
			while par != null and par != model:
				if par is Node3D:
					at = (par as Node3D).transform * at
				par = par.get_parent()
			an.get_parent().remove_child(an)
			add_child(an)
			an.transform = model.transform * at
			_axle_vis.append([an, an.transform, ax_d[1], ax_d[2]])
	# (build 167) coil springs (the Lo-Fi Crawler): each hangs from the body and stretches and
	# squashes with its wheel; its mesh runs down from its node to the axle
	for wi in wheels.size():
		var sp := model.find_child("Spring_" + wheels[wi].name.trim_prefix("Wheel_"), true, false) as MeshInstance3D
		if sp:
			_spring_vis.append([sp, sp.transform, wi, maxf(sp.mesh.get_aabb().size.y, 0.1)])
	_body_mesh = model.find_child("Body*", true, false) as MeshInstance3D
	# contact shadow (build 143): a soft dark patch where the car meets the ground
	contact_shadow = CarShadow.make(W, L)
	contact_shadow.position = Vector3(0, wheels[0].pos.y - wheels[0].radius + 0.025, -(dims.front + dims.rear) * 0.5)
	add_child(contact_shadow)
	_ray_q.collision_mask = 1
	_ray_q.exclude = [get_rid()]
	if spec.type == "crawler":
		_tyre_q = PhysicsShapeQueryParameters3D.new()
		_tyre_q.collision_mask = 1
		_tyre_q.exclude = [get_rid()]
		for w in wheels:
			var key := "%d:%d" % [int(w.radius * 1000.0), int(clampf(w.width, 0.2, 0.42) * 100.0)]
			if not _tyre_shapes.has(key):
				var cy := CylinderShape3D.new()
				cy.radius = w.radius * 0.96
				cy.height = clampf(w.width, 0.2, 0.42) * 0.8
				_tyre_shapes[key] = cy
			w.set_meta("tyre", _tyre_shapes[key])
	_ray_q.hit_from_inside = false


func _fix_materials(n: Node) -> void:
	CarPaint.apply(n, lights_mat)


## Open a bottle of nitrous. False when none is left, one is already burning, or the car can't go.
func fire_nos() -> bool:
	if nos_left <= 0 or nos_t > 0.0 or frozen_input or prestart or gear < 1:
		return false
	nos_left -= 1
	nos_t = NOS_TIME
	nos_charge = 0.0
	nos_fired.emit(self)
	return true


var _nos_vis := false


## The flames follow nos_t, which a rewind or a replay may also set.
func _nos_flames() -> void:
	var on := nos_t > 0.0
	if on == _nos_vis:
		return
	_nos_vis = on
	if nos_fx == null:
		if not on:
			return
		nos_fx = preload("res://scripts/nos_fx.gd").new()
		nos_fx.name = "NosFx"   # kept off the sticker and scuff layer (build 155)
		nos_fx.build(spec.dims, spec.type in ["suv", "truck", "truck_classic", "trophy_truck", "ev_truck", "van", "crawler"])
		model.add_child(nos_fx)
	nos_fx.set_colour(nos_hex)
	nos_fx.set_on(on)


func set_night(on: bool) -> void:
	night = on
	# with working lamps the model's own lamp paint only glows faintly (indicators, light bars);
	# the lamps themselves light up on top of it
	for m in lights_mat:
		m.emission_energy_multiplier = 0.25 if lamps else (2.6 if on else 0.6)
	if lamps:
		lamps.set_night(on)
	# the headlights' pool on the road ahead (build 143), riding with the contact shadow so it
	# stays on the ground and fades with it in the air
	if on and _beam == null and contact_shadow:
		_beam = CarShadow.beam(float(spec.dims.width))
		contact_shadow.add_child(_beam)
		_beam.position = Vector3(0, 0.01, (-float(spec.dims.front) - 6.6) - contact_shadow.position.z)
	if _beam:
		_beam.visible = on


# ---------------------------------------------------------------- physics
## The crawler tyre's sweep (QA pass, build 165): the cylinder goes from the mount down the travel;
## where it meets something before the plain ray's contact (a ledge's edge ahead of or beside the
## hub), that contact wins, as a ray-style hit whose distance gives the same squash.
func _tyre_cast(space: PhysicsDirectSpaceState3D, w: Wheel, origin: Vector3, up: Vector3, basis: Basis, hit: Dictionary) -> Dictionary:
	var shape: CylinderShape3D = w.get_meta("tyre")
	var r: float = shape.radius
	var lift := r * 0.5   # start a little above the mount so a squashed tyre still sweeps
	var span: float = w.travel + w.radius - r + lift
	_tyre_q.shape = shape
	_tyre_q.transform = Transform3D(Basis(up, basis.x, -basis.z), origin + up * lift)
	_tyre_q.motion = -up * span
	var fr := space.cast_motion(_tyre_q)
	if fr[1] >= 1.0:
		return hit
	var d := span * fr[0] - lift + r   # mount to the tyre's lowest point, as the ray measures it
	var ray_d: float = (hit.position - origin).dot(-up) if not hit.is_empty() else 1e9
	if d > ray_d - 0.02:
		return hit   # the ray already has the nearest ground under the tyre
	_tyre_q.transform = Transform3D(_tyre_q.transform.basis, origin + up * lift - up * span * fr[1])
	_tyre_q.motion = Vector3.ZERO
	var info := space.get_rest_info(_tyre_q)
	if info.is_empty():
		return hit
	var n: Vector3 = info.normal
	if n.dot(up) < 0.05:
		return hit   # a face leaning over the tyre (under a rock): not something to stand on
	var col: Object = instance_from_id(info.collider_id)
	# the contact sits on the tyre's line under the mount, at the swept depth, so the squash and the
	# lever arms read as a ray's would; the normal is the edge's, so the tyre pushes up the step
	return {"position": origin - up * d, "normal": n, "collider": col}


func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if Prof.on:
		var _p0 := Time.get_ticks_usec()
		_integrate_forces_body(st)
		Prof.add("car", Time.get_ticks_usec() - _p0)
		return
	_integrate_forces_body(st)


func _integrate_forces_body(st: PhysicsDirectBodyState3D) -> void:
	# frozen for a rewind or a replay: the pose is set from outside, no physics of our own
	if freeze:
		return
	var dt := st.step
	var xf := st.transform
	var basis := xf.basis
	var up := basis.y
	var fwd := -basis.z
	var right := basis.x
	var com_g := xf * center_of_mass
	var lv := st.linear_velocity
	var av := st.angular_velocity
	if OS.is_stdout_verbose() or _nan_dbg:
		if not (lv.is_finite() and av.is_finite() and xf.origin.is_finite()):
			print("NAN %s lv %s av %s pos %s steer %s" % [display_name, lv, av, xf.origin, steer_angle])
	speed = lv.dot(fwd)
	speed_abs = lv.length()
	var space := st.get_space_state()
	if ghost > 0.0:
		ghost -= dt
		if ghost <= 0.0:
			_unghost.call_deferred()

	_update_controls(dt)
	if launch_push > 0.0 and launch_t > 0.0 and grounded >= 3 and in_throttle > 0.5:
		st.apply_central_force(fwd * mass * G * launch_push * clampf(launch_t / _launch_len, 0.0, 1.0))
	if nos_t > 0.0 and grounded >= 3 and in_throttle > 0.5 and gear > 0 and shift_timer <= 0.0:
		st.apply_central_force(fwd * mass * G * NOS_PUSH * minf(1.0, nos_t * 2.0))

	# aero
	var v2 := speed * speed
	# a car tucked in behind another pushes through disturbed, slower air
	var drag = -lv * lv.length() * 0.5 * AIR * spec.cd_a * (1.0 - 0.34 * draft)
	st.apply_central_force(drag)
	var down = 0.5 * AIR * spec.cl_a * v2
	if down > 1.0:
		var bal: float = spec.aero_bal
		var zf: float = wheels[0].pos.z
		var zr: float = wheels[2].pos.z
		st.apply_force(-up * down * bal, basis * Vector3(0, 0.3, zf))
		st.apply_force(-up * down * (1.0 - bal), basis * Vector3(0, 0.3, zr))

	# --- suspension
	grounded = 0
	on_curb = false
	off_road = 0.0
	on_gravel = 0.0
	for w in wheels:
		var origin = xf * w.mount
		_ray_q.from = origin
		_ray_q.to = origin - up * (w.travel + w.radius)
		var hit := space.intersect_ray(_ray_q)
		if _tyre_q != null:
			hit = _tyre_cast(space, w, origin, up, basis, hit)
		w.comp_prev = w.comp
		w.raw_prev = w.raw
		if hit.is_empty():
			w.contact = false
			w.comp = 0.0
			w.raw = 0.0
			w.fz = 0.0
			w.sink = maxf(w.sink - 2.0 * dt, 0.0)
			continue
		var dist: float = (hit.position - origin).length()
		w.contact = true
		grounded += 1
		w.hit = hit.position
		w.normal = hit.normal
		var col: Object = hit.collider
		# one body with mixed ground (the off-road playground, build 160) says what is under the wheel
		w.surface = (col.surface_at(hit.position) if col.has_method("surface_at") else col.get_meta("surface", 0)) if col else 0
		if (w.surface >= 5 and w.surface <= 8) or w.surface == 3:
			# settles in slowly at rest, digs quickly while spinning, rides a little higher rolling
			var sk: Vector2 = SINK_MUD
			match w.surface:
				3: sk = SINK_SAND
				5: sk = SINK_SOFT_MUD
				7: sk = SINK_SNOW
				8: sk = SINK_DEEP_SNOW
			var tgt := sk.x * (1.0 - 0.35 * clampf(absf(speed) / 8.0, 0.0, 1.0)) + sk.y * clampf((absf(w.kappa) - 0.12) * 1.6, 0.0, 1.0)
			w.sink = move_toward(w.sink, tgt, (0.5 if tgt > w.sink else 0.22) * dt)
		else:
			w.sink = maxf(w.sink - 1.5 * dt, 0.0)
		w.raw = maxf(w.travel + w.radius - dist - w.sink, 0.0)
		w.comp = minf(w.raw, w.travel + 0.05)
		var share := 1.0 / wheels.size()
		match w.surface:
			1:
				w.grip = curb_grip
				on_curb = true
			2:
				w.grip = 0.62 if not mud_tyres else 0.94
				off_road += share
			3:
				w.grip = 0.45 if not mud_tyres else 0.82
				off_road += share
			4:
				w.grip = gravel_grip if not mud_tyres else maxf(gravel_grip, 0.95)
				on_gravel += share
			5:
				# deep mud on the off-road trails and river banks (build 162): little bite on road
				# tyres, mud tyres dig in; the drag below makes the truck work to keep moving
				w.grip = 0.34 if not mud_tyres else 0.62
				off_road += share
			6:
				w.grip = 0.28 if not mud_tyres else 0.56
				off_road += share
			7:
				w.grip = 0.42 if not mud_tyres else 0.74
				off_road += share
			8:
				# (build 169) deep powder: little bite, the tyre has to dig down to find any
				w.grip = 0.36 if not mud_tyres else 0.68
				off_road += share
			9:
				# (build 174, Jesse: "grip loss") the creek road's bed under the water: wet, slimy rock
				w.grip = 0.70 if not mud_tyres else 0.78
				off_road += share
			10:
				# (build 175, Jesse 20:50Z: "distinct physics per zone") shelf ice on the Ice River's edges:
				# glassy, almost no bite for road tyres, a little more for chunky mud tyres; nothing to sink in
				w.grip = 0.30 if not mud_tyres else 0.45
				off_road += share
			_:
				w.grip = 1.0
	if on_gravel > 0.0:
		var dz := 0.0
		for w in wheels:
			if w.contact and w.surface == 4:
				dz += absf(w.comp - w.comp_prev)
		rough = lerpf(rough, clampf(dz / dt / 1.6, 0.0, 1.0), 0.15)
	else:
		rough = lerpf(rough, 0.0, 0.15)
	# springs, dampers, bump stops, anti-roll bars
	# a tall road car with a stiff rear bar lifts its inside rear wheel in a long bend and then
	# slowly turns around on the one rear tyre left; real makers soften the rear on cars this
	# tall, so the rear bar counts for less the higher the weight sits (polish pass, build 27).
	# Tuned bars still move the balance the same way, just from a safer start.
	for axle in wheels.size() / 2:
		var wl: Wheel = wheels[axle * 2]
		var wr: Wheel = wheels[axle * 2 + 1]
		var arb: float = spec.arb_f if axle == 0 else spec.arb_r * _rear_roll_trim
		if low_range:
			arb *= 0.25   # low range disconnects the sway bars, so the axles twist and every tyre keeps its weight
		var roll := (wl.comp - wr.comp) * wl.k * arb * 1.2
		for side in 2:
			var w: Wheel = wl if side == 0 else wr
			if not w.contact:
				continue
			# (build 162) on a landing the wheel goes from hanging to squashed in one step, which read
			# as a shock absorber moving at 10+ m/s and threw the car back into the air or into a spin.
			# A real damper's speed is limited, the bump stop rubber gives, and no single corner
			# pushes more than a few times its share of the weight in one step
			# (build 162, landing pass 2) the damper reads the true squash, past the travel limit too:
			# when it was read off the clamped travel a bottomed-out wheel had no damping at all, and
			# its spring and bump stop threw the truck a metre back up. It also works harder on the
			# way back out (rebound), as real off-road shocks do, so a hard landing settles at once
			var cv: float = clampf((w.raw - w.raw_prev) / dt, -4.0, 2.5)
			var f: float = w.k * w.comp + w.c * (cv if cv > 0.0 else cv * _rebound)
			if w.raw > w.travel * 0.92:
				f += minf((w.raw - w.travel * 0.92) * w.k * 8.0, w.fz_static * 3.0)
			f += roll if w.left else -roll
			w.fz = clampf(f, 0.0, w.fz_static * 5.0)
			st.apply_force(up * w.fz, w.hit - xf.origin)

	# --- drivetrain torque
	var driven := _driven_wheels()
	var wheel_rpm := 0.0
	for w in driven:
		wheel_rpm += absf(w.omega)
	wheel_rpm = wheel_rpm / maxf(1, driven.size()) * 60.0 / TAU
	var ratio := _ratio()
	var t_engine := _engine(dt, wheel_rpm, ratio)
	if nos_t > 0.0:
		nos_t = maxf(0.0, nos_t - dt)
	if prestart:
		rpm_needle = rpm
		_needle_v = 0.0
	else:
		rpm_needle += _needle_v * dt
		var nr := rpm - rpm_needle
		rpm_needle += 0.08 * nr
		_needle_v += 0.004 * nr / dt
	var t_axle = t_engine * ratio * spec.final_drive * 0.9
	_split_torque(t_axle)
	_brakes()

	# --- tyres (substeps)
	var sub := substeps
	var h := dt / sub
	var mu: float = spec.tire_mu * tyre_grip() * Perf.ARCADE_GRIP
	var grip_f: float = spec.get("grip_f", 1.0)
	var grip_r: float = spec.get("grip_r", 1.0)
	# camber (build 140): sideways and straight-line grip at each end, 1.0 at stock camber
	var lat_f: float = spec.get("lat_f", 1.0)
	var lat_r: float = spec.get("lat_r", 1.0)
	var lon_f: float = spec.get("lon_f", 1.0)
	var lon_r: float = spec.get("lon_r", 1.0)
	var stiff: float = spec.tire_stiff
	if wear_on:
		tyre_wear = minf(1.0, tyre_wear + absf(speed) * dt * wear_per_m + dt * 0.0015 * clampf(slip_max - 1.1, 0.0, 1.5))
	var k_peak := (0.11 / stiff if not spec.race else 0.085 / stiff) * slip_scale
	var a_peak := deg_to_rad(9.0 if not spec.race else 6.5) / stiff * slip_scale
	# past the peak the tyres keep most of their grip and fall off slowly, so a slide is easy to
	# hold and to catch (arcade feel, build 12; was 0.80/0.74 over a narrower range)
	var slide := 0.90 if not spec.race else 0.86
	# cornering grip (update 59, Jesse: corners felt hard next to other racing games): while the car
	# is gripping, not sliding, drifting or on the handbrake, the tyres hold a little more sideways.
	# It fades out as the car starts to slide, so slides, drifts and handbrake turns are unchanged.
	var corner_k := 1.0
	if drift <= 0.05 and in_handbrake < 0.3 and speed > 3.0:
		var beta_c := absf(atan2(lv.dot(right), absf(speed)))
		corner_k = 1.0 + CORNER_GRIP * _corner_scale * (1.0 - smoothstep(deg_to_rad(7.0), deg_to_rad(14.0), beta_c)) * (1.0 - on_gravel)
	slip_max = 0.0
	skid = 0.0
	for w in wheels:
		w.fx = 0.0
		w.fy = 0.0
		if not w.contact or w.fz <= 0.0:
			# free wheel: spin down slowly, brakes and drive still act
			w.omega += (w.drive_t - signf(w.omega) * w.brake_t) / w.inertia * dt
			if absf(w.omega) < 0.5 and w.brake_t > 0.0:
				w.omega = 0.0
			continue
		var n = w.normal
		var wf_dir := fwd.rotated(up, -w.steer) if w.front else fwd
		var fdir = (wf_dir - n * wf_dir.dot(n)).normalized()
		var rdir = fdir.cross(n)
		var r_c = w.hit - com_g
		var vp := lv + av.cross(w.hit - (xf * center_of_mass))
		var vx := vp.dot(fdir)
		var vy := vp.dot(rdir)
		var load_ratio = w.fz / w.fz_static
		var mu_eff = mu * w.grip * (1.0 - LOAD_SENS * (load_ratio - 1.0)) * (grip_f if w.front else grip_r)
		if launch_grip != 1.0 and (spec.drive == "AWD" or (spec.drive == "FWD") == w.front):
			mu_eff *= launch_grip
		var fmax = mu_eff * w.fz
		var denom := maxf(absf(vx), 3.0)
		var tan_a := vy / denom
		var sy := tan_a / tan(a_peak)
		var fx_acc := 0.0
		var fy_acc := 0.0
		var loose_w: bool = w.surface >= 3 and w.surface <= 8   # (build 169) sand slides like the other loose ground; (175) wet rock 9 and ice 10 are not loose
		var slide_w := slide if not loose_w else (MUD_SLIDE if (w.surface == 5 or w.surface == 6) else GRAVEL_SLIDE)
		var peak_g := GRAVEL_PEAK if loose_w else 1.0
		sy /= peak_g
		var roll_k := 0.011 if w.surface != 4 else 0.011 + GRAVEL_ROLL
		if w.surface == 5:
			roll_k = 0.011 + MUD_ROLL
		elif w.surface == 6:
			roll_k = 0.011 + MUD_ROLL + w.sink * SINK_DRAG
		elif w.surface == 7:
			roll_k = 0.011 + 0.02 + w.sink * SINK_DRAG
		elif w.surface == 8:
			roll_k = 0.011 + 0.03 + w.sink * SINK_DRAG
		elif w.surface == 3:
			roll_k = 0.011 + 0.012 + w.sink * SINK_DRAG
		for s in sub:
			var kap = (w.omega * w.radius - vx) / denom
			var sx = kap / (k_peak * peak_g)
			# combined slip on a squarer curve than a circle: braking or driving costs less cornering
			# grip, so the car still turns while braking (arcade feel, build 12)
			var ax := absf(sx)
			var ay := absf(sy)
			var s_tot := pow(ax * ax * ax + ay * ay * ay, 1.0 / 3.0)
			var fn := 0.0
			if s_tot > 1e-5:
				if s_tot < 1.0:
					fn = sin(s_tot * PI * 0.5)
				else:
					fn = 1.0 - (1.0 - slide_w) * smoothstep(1.0, 4.0, s_tot)
				fn = fn * fmax / s_tot
			var fx = fn * sx * (lon_f if w.front else lon_r)
			var fy := -fn * sy * (corner_k if w.front else 1.0 + (corner_k - 1.0) * CORNER_REAR) * (lat_f if w.front else lat_r)
			fx -= signf(vx) * roll_k * w.fz * clampf(absf(vx), 0.0, 1.0)
			if w.surface == 5 or w.surface == 6:
				fx -= clampf(vx, -6.0, 6.0) * MUD_VISC * w.fz * (w.sink + 0.03)
			# wheel dynamics, implicit in the tyre's local slip stiffness so low speeds stay stable
			var slope = fmax * PI * 0.5 / (k_peak * peak_g) * (cos(s_tot * PI * 0.5) if s_tot < 1.0 else 0.04) * (lon_f if w.front else lon_r)
			var damp = 1.0 + h * slope * w.radius * w.radius / (w.inertia * denom)
			var om = w.omega + (w.drive_t - fx * w.radius) / w.inertia * h / damp
			var bd = w.brake_t / w.inertia * h
			if om > 0.0:
				om = maxf(0.0, om - bd)
			else:
				om = minf(0.0, om + bd)
			w.omega = om
			fx_acc += fx
			fy_acc += fy
			w.kappa = kap
		w.fx = fx_acc / sub
		w.fy = fy_acc / sub
		w.alpha = atan(tan_a)
		# anti-dive and anti-squat: the suspension geometry takes part of the braking and driving
		# pitch, so hard braking doesn't lift the rear wheels off the road (build 12)
		var lift: float = maxf(0.0, (com_g - w.hit).dot(up)) * 0.3
		st.apply_force(fdir * w.fx, w.hit + up * lift - xf.origin)
		st.apply_force(rdir * w.fy, w.hit - xf.origin)
		var sl: float = maxf(absf(w.kappa) / k_peak, absf(tan_a) / tan(a_peak))
		slip_max = maxf(slip_max, sl)
		if sl > 1.15 and speed_abs > 3.0:
			skid = maxf(skid, clampf((sl - 1.15) / 1.5, 0.0, 1.0))

	if diff_lock:
		# both wheels of a locked axle turn as one: share their spin by inertia each step, so in a
		# turn the inside tyre drags against the outside one, as a real locker does
		for lk_ax in wheels.size() / 2:
			var lk_l: Wheel = wheels[lk_ax * 2]
			var lk_r: Wheel = wheels[lk_ax * 2 + 1]
			var lk_om := (lk_l.omega * lk_l.inertia + lk_r.omega * lk_r.inertia) / (lk_l.inertia + lk_r.inertia)
			lk_l.omega = lk_om
			lk_r.omega = lk_om

	_drift_update(st, dt, lv, av, up, fwd, right)
	var drifting := drift > 0.05
	# --- stability aid (yaw damping) for the assist setting
	# (both aids stand back while the handbrake is pulled, which asks for the tail to come round,
	# and while the drift assist holds a slide)
	if stability_on and grounded >= 3 and in_handbrake < 0.5 and not drifting:
		var yaw := av.dot(up)
		var expected := speed * tan(steer_angle) / maxf(wheelbase, 1.0)
		var err := yaw - expected
		if absf(err) > 0.25:
			st.apply_torque(-up * err * mass * 0.9)

	# recovery aid, always on: once the car is clearly sliding sideways and the nose keeps
	# rotating faster than the steering asks, ease the spin so a slide can be caught
	if not stability_on and grounded >= 3 and speed > 8.0 and in_handbrake < 0.5 and not drifting:
		var beta := atan2(lv.dot(right), absf(speed))
		if absf(beta) > deg_to_rad(7.0):
			var yaw2 := av.dot(up)
			var expected2 := speed * tan(steer_angle) / maxf(wheelbase, 1.0)
			var err2 := yaw2 - expected2
			if absf(err2) > 0.3:
				st.apply_torque(-up * (err2 - signf(err2) * 0.3) * mass * 0.5)

	# g-forces for the HUD and camera
	var acc := (lv - _prev_vel) / dt
	_prev_vel = lv
	lat_g = lerpf(lat_g, acc.dot(right) / G, 0.1)
	long_g = lerpf(long_g, acc.dot(fwd) / G, 0.1)
	_check_contacts(st)


## The best revs for a start, as a share of the redline: x to y.
## Each car has its own (update 112), worked out from its power, gearing and grip by Perf.
func launch_zone() -> Vector2:
	if _zone == Vector2.ZERO:
		_zone = Perf.launch_zone(spec)
	return _zone


## Judge the revs as the lights go green and set up the getaway. Returns "perfect", "good",
## "bog" (too few revs) or "spin" (too many).
func launch() -> String:
	var z := launch_zone()
	var x := rpm / maxf(float(spec.redline), 1.0)
	var kind := "perfect"
	if x < z.x - 0.08:
		kind = "bog"
	elif x < z.x or x > z.y:
		kind = "good" if x <= z.y + 0.07 else "spin"
	return launch_as(kind)


## The getaway of a given kind (build 154: Manual with paddles judges it by how quickly you shift
## into first after the green, so it's set here rather than read off the revs). "late" is a slow
## shift: a plain pull away.
func launch_as(kind: String) -> String:
	launch_push = 0.0
	if kind == "late":
		launch_mul = 1.0
		launch_grip = 1.0
		launch_t = 0.9
	elif kind == "bog":
		launch_mul = 0.35
		launch_grip = 1.0
		launch_t = 1.0
	elif kind == "good":
		launch_mul = 1.05
		launch_grip = 1.0
		launch_push = 0.06
		launch_t = 1.4
	elif kind == "spin":
		launch_mul = 1.0
		launch_grip = 0.6
		launch_t = 1.1
	else:
		# a perfect launch feeds in just enough to hook up: a car with far more pull in first than
		# its tyres can hold gets its clutch slipped to match the grip (update 112), so on a big
		# muscle car the green is about control, not more power
		launch_mul = 1.15 * clampf(1.25 / maxf(Perf.launch_over(spec), 0.01), 0.6, 1.0)
		launch_grip = 1.05
		launch_push = 0.16
		launch_t = 1.8
	_launch_len = launch_t
	launch_hold = 1.0 if kind == "perfect" else (0.9 if kind == "good" else (0.6 if kind == "late" else 0.0))
	# an electric motor drives straight from rest; holding it at launch revs only costs torque
	_launch_rpm = rpm if launch_hold > 0.0 and not spec.electric else 0.0
	# the throttle you were holding on the line carries straight on, rather than easing in
	# from nothing (which dropped the needle to idle for a moment at the green)
	throttle_eff = maxf(throttle_eff, maxf(_rev_in, launch_hold))
	limiter = 0.0   # the line's limiter bounce (sound) never cuts the getaway
	prestart = false
	return kind


## The drift assist (build 19). It switches on with a handbrake turn, or with a power slide past
## 15 degrees when the stability aid is off, and off again once the car has run straight for a
## moment. While on, it turns the car so the slide angle heads for a target set by the controls:
## more throttle or more lock into the corner swings the tail further out (up to about 45 degrees),
## lifting or steering the other way brings it back in, and opposite lock straightens the car with
## no snap the other way. Sliding tyres scrub speed, so a push along the direction of travel keeps
## most of it while the throttle is on, and a pull toward the inside carries the car round the bend.
func _drift_update(st: PhysicsDirectBodyState3D, dt: float, lv: Vector3, av: Vector3, up: Vector3, fwd: Vector3, right: Vector3) -> void:
	var flat := lv - up * lv.dot(up)
	var v := flat.length()
	var vdir := flat / v if v > 0.5 else fwd
	var w_v := 0.0
	if _prev_vdir != Vector3.ZERO:
		w_v = _prev_vdir.cross(vdir).dot(up) / dt
	_prev_vdir = vdir
	drift_beta = atan2(lv.dot(right), maxf(speed, 1.0))
	if not drift_assist or grounded < 3 or v < 6.0 or speed < 4.0:
		drift = move_toward(drift, 0.0, dt * 4.0)
		_drift_quiet = 0.0
		return
	var b_abs := absf(drift_beta)
	# a loose rear and a locked diff (the Drift preset) slide sooner, further and keep more speed
	var loose := clampf((1.0 - float(spec.get("grip_r", 1.0))) / 0.08, 0.0, 1.0) * 0.6 + (0.4 if spec.get("lsd", 0.0) > 0.9 else 0.0)
	# weight on the nose: braking, lifting off the throttle or flicking the wheel from one side to
	# the other loads the front and lightens the rear for a moment
	var ss := signf(in_steer) if absf(in_steer) > 0.3 else 0.0
	_flick_t += dt
	if ss != 0.0:
		if _last_steer_sign != 0.0 and ss != _last_steer_sign:
			_flick_t = 0.0
		_last_steer_sign = ss
	var lifting := _prev_thr - in_throttle > 0.02 * 60.0 * dt or (in_throttle < 0.15 and _prev_thr < 0.15)
	_prev_thr = in_throttle
	var load_in := 0.0
	if in_brake > 0.25:
		load_in = 1.0
	elif lifting:
		load_in = 0.7
	if _flick_t < 0.5:
		load_in = maxf(load_in, 0.9)
	_load = move_toward(_load, load_in, dt * (5.0 if load_in > _load else 1.6))
	_spin_t = maxf(_spin_t - dt, 0.0)
	var engage := false
	if _spin_t <= 0.0:
		if in_handbrake > 0.3 and absf(in_steer) > 0.2 and v > 8.0:
			engage = true
		elif not stability_on and b_abs > deg_to_rad(15.0 - 6.0 * loose) and throttle_eff > 0.4 and v > 10.0:
			engage = true
	if engage:
		# the assist comes in over a moment, sooner with the weight thrown forward (build 143,
		# Jesse: drifting felt toy-like: it now takes most of half a second to fully take hold,
		# so the first instant of a slide is the car's own momentum, not the assist's)
		drift = minf(1.0, drift + dt * (1.5 + 2.4 * _load))
		_drift_quiet = 0.0
	elif drift > 0.0:
		_drift_quiet = _drift_quiet + dt if b_abs < deg_to_rad(4.0) else 0.0
		if _drift_quiet > 0.25 or _spin_t > 0.0:
			drift = move_toward(drift, 0.0, dt * (6.0 if _spin_t > 0.0 else 4.0))
	if drift <= 0.0:
		return
	# which way the tail is out: -1 for a right-hand drift (tail out left), +1 for a left-hand one
	var side := signf(drift_beta) if b_abs > 0.02 else -signf(in_steer)
	if side == 0.0:
		side = -1.0
	var into := clampf(in_steer * -side, -1.0, 1.0)   # + steering into the corner, - opposite lock
	var thr := clampf(throttle_eff, 0.0, 1.0)
	# the angle the controls ask for: throttle and lock into the corner swing it wider, opposite
	# lock and lifting bring it back. Full lock and full throttle ask for more than the car holds.
	var target := 6.0 + 26.0 * thr + (24.0 * into if into > 0.0 else 34.0 * into)
	if in_handbrake > 0.3:
		target += 8.0 * _load
	target = deg_to_rad(clampf(target * (1.0 + 0.12 * loose), 0.0, 70.0)) * side
	# overdone: past the angle the car can hold, without opposite lock, the assist lets go
	# (build 143: 54 -> 48 degrees; overcooking a slide without catching it now costs you)
	var spin_at := deg_to_rad(48.0 + 8.0 * loose)
	if b_abs > spin_at and into > -0.35:
		_spin_t = 1.6
		return
	# yaw rate that brings the slide angle to the target. It only catches an over-rotating tail as
	# far as the player counter-steers or lifts, and only swings it further as far as the
	# throttle and lock ask, so the car carries its own momentum in between.
	var err := target - drift_beta
	var over := err * side < 0.0
	# weight (build 143): the assist does less of the work. A tail that swings past the angle is
	# caught only as far as you counter-steer or lift, and one that wants more angle only gets it
	# from throttle and lock; in between the car carries its own yaw, so a drift has to be flown
	var help := 0.18 + 0.72 * clampf(maxf(-into, 0.0) * 1.5 + (1.0 - thr) * 0.6, 0.0, 1.0) if over else 0.3 + 0.6 * clampf(thr * 0.7 + maxf(into, 0.0) * 0.5, 0.0, 1.0)
	var r_want := w_v + clampf(err, -0.5, 0.5) * 1.9 * help
	var r_now := av.dot(up)
	var inv: Vector3 = st.inverse_inertia
	var i_yaw := 1.0 / maxf(inv.y, 1e-6)
	# a heavy body: the turn builds up rather than snapping, quicker with weight on the nose
	var cap := mass * (2.9 + 2.0 * _load)
	var tq := clampf((r_want - r_now) * i_yaw * 5.0, -cap, cap)
	st.apply_torque(up * tq * drift)
	# keep the speed: sliding tyres drag, the push along the travel makes up some of it on throttle
	# (a held drift bleeds speed slowly; it no longer gains on the straight-line speed)
	# (build 143) the push only makes up for the scrub inside the sweet spot, about 15 to 40
	# degrees with the throttle balanced; too shallow, too deep or all on the throttle and the
	# slide eats speed. A clean drift carries its speed; a messy one doesn't gain any.
	var deg := rad_to_deg(b_abs)
	var sweet := smoothstep(8.0, 16.0, deg) * (1.0 - smoothstep(38.0, 50.0, deg))
	var balance := 1.0 - 0.45 * clampf((thr - 0.85) / 0.15, 0.0, 1.0)
	var keep := mass * G * (0.012 + (0.06 + 0.03 * loose) * thr * balance) * sweet * drift
	if in_brake > 0.3 or in_handbrake > 0.3:
		keep = 0.0
	st.apply_central_force(vdir * keep)
	# and carry the car round the corner: a pull toward the inside of the slide, more with more
	# lock (build 143: about two thirds of what it was; more of the line is yours to hold)
	var pull := mass * G * (0.12 + 0.16 * maxf(into, 0.0)) * clampf(b_abs / deg_to_rad(18.0), 0.0, 1.0) * drift
	st.apply_central_force(vdir.cross(up) * -side * pull)


var _driven_cache: Array = []
var _rear_axles := 1          # 2 on a six-wheeler (build 159)
var _rebound := 1.0           # rebound damping against bump: 2.2 on the crawlers' off-road shocks (162)
var mud_tyres := false        # crawlers' tyres keep their bite on grass, sand and gravel
## Low range (build 161, the Off-Road Playground's 4LO button): every ratio 2.7 times shorter,
## held in first, the throttle sets a walking crawl speed, and the brakes hold the truck still on a
## slope when both pedals are off, so it can be inched up a rock without rolling back.
## (build 170, Jesse: "The 4lo doesnt give any power at all") was 4.0: with the crawlers' short
## first gear that put the redline at about 8 km/h, under the crawl speed, so with the pedal down the
## engine sat on its rev limiter, which cut the power to nothing many times a second, and on a
## climb the tyres spun up into it and the truck stalled. 2.7 is a real crawler's transfer case
## (2.5 to 4), still nearly three times the pull at the wheels, and leaves the crawl speed in the revs.
const LOW_RANGE := 2.7
const CRAWL_SPEED := 3.2   # m/s with the throttle flat in low range
var low_range := false
## Drive modes for the crawlers (build 162, Jesse: "Diff lock and 4Hi"). two_wd sends the power to
## the rear axle only (lighter steering, the tail steps out on mud); with it off the transfer case
## is in four-wheel drive, high range (4HI) or low (low_range, 4LO). diff_lock locks each axle so
## both its wheels turn together: a wheel in the air can't spin the power away, at the cost of the
## truck pushing wide and the tyres scrubbing in a tight turn.
var two_wd := false
var diff_lock := false


## The wheels the engine drives (made once; the drive layout doesn't change in a race).
func _driven_wheels() -> Array:
	if two_wd and wheels.size() > 2:
		return wheels.slice(2)
	if _driven_cache.size() == 0:
		match spec.drive:
			"FWD":
				_driven_cache = [wheels[0], wheels[1]]
			"RWD":
				_driven_cache = wheels.slice(2)
			_:
				_driven_cache = wheels
	return _driven_cache


func _ratio() -> float:
	if gear == 0 or shift_timer > 0.0:
		return 0.0
	var lr := LOW_RANGE if low_range else 1.0
	if gear < 0:
		return (-3.2 if not spec.electric else -1.0 * spec.gears[0]) * lr
	return spec.gears[clampi(gear - 1, 0, spec.gears.size() - 1)] * lr


func _engine(dt: float, wheel_rpm: float, ratio: float) -> float:
	var red: float = spec.redline
	var idle: float = 900.0 if not spec.electric else 0.0
	var thr := throttle_eff
	var fd: float = spec.final_drive
	_since_shift += dt
	if shift_timer > 0.0:
		shift_timer -= dt
		thr = 0.0
		# revs fall (or blip up) toward the gear being selected
		var r_new := _gear_ratio(pending_gear)
		var tgt := maxf(idle, absf(wheel_rpm * r_new * fd))
		rpm = lerpf(rpm, tgt, 1.0 - exp(-dt * 18.0))
		if shift_timer <= 0.0:
			gear = pending_gear
			_since_shift = 0.0
			shifted.emit(self, gear)
		engine_load = 0.0
		return 0.0
	if prestart and frozen_input:
		# revving on the line: the needle climbs while the throttle is held and drops when it is
		# let go, a little slower than in a free rev so it can be held in the green with taps
		# update 112: a sharper rise, quickest on the light high-revving engines, so a stab of the
		# throttle snaps the revs up the way a real free rev does
		var tgt := idle + _rev_in * (red - idle)
		var span := red - idle
		var snap: float = {"race_car": 1.4, "supercar": 1.35, "sports_car": 1.3, "rally_car": 1.3, "truck": 0.9, "van": 0.95}.get(spec.get("sound", "car"), 1.15)
		rpm = move_toward(rpm, tgt, dt * span * (snap if tgt > rpm else 0.8))
		if rpm >= red * 0.995:
			rpm = red * 0.95   # limiter
		engine_load = _rev_in
		return 0.0
	var coupled := absf(wheel_rpm * ratio * fd) if ratio != 0.0 else 0.0
	if ratio == 0.0:
		var target := idle + thr * (red - idle) * 0.85
		rpm = lerpf(rpm, target, 1.0 - exp(-dt * 8.0))
	else:
		var launch := idle + thr * (0.55 if not spec.race else 0.62) * red
		if spec.electric:
			launch = 0.0
		# clutch slips below the launch revs when pulling away, then locks to the wheels
		var pulling_away := absi(gear) == 1 and absf(speed) < 9.0
		if _launch_rpm > 0.0 and gear == 1:
			# a launched start slips the clutch at the revs you launched with, so the needle stays
			# in the green while the car pulls away, then follows the wheels
			launch = maxf(launch, _launch_rpm)
			pulling_away = absf(speed) < 14.0
		rpm = coupled if (coupled >= launch or not pulling_away) else launch
		rpm = maxf(rpm, idle)
	var thr_in := thr
	if low_range and ratio != 0.0:
		# (build 170) in low range the engine never hits a hard cut: the power eases off over the last
		# few hundred revs instead, so a spinning tyre can't switch the drive off and on
		thr *= clampf((red - rpm) / (red * 0.1), 0.15, 1.0)
	elif rpm >= red:
		limiter = 0.06
	var cut := false
	if limiter > 0.0:
		limiter -= dt
		thr = 0.0
		cut = true
	rpm = minf(rpm, red * 1.02)
	engine_load = thr
	var x := rpm / red
	var t := t_peak * Perf.torque_shape(spec, x) * thr * tc_cut * launch_mul
	if nos_t > 0.0:
		t *= 1.0 + NOS_BOOST
	# (build 171) only while the truck rolls the way the gear drives it: rolling back in first, the
	# drag pushed it on backwards and a crawler ran away down a ledge stair
	if thr_in < 0.05 and not cut and ratio != 0.0 and coupled > idle * 1.3 + 200.0 and speed * signf(ratio) > 0.3:
		t -= t_peak * (0.10 + 0.18 * x) * (0.4 if spec.electric else 1.0)
	# automatic gearbox, judged on the revs the wheels give in each gear
	if auto_gears and gear > 0 and not spec.electric and _since_shift > 0.35 and not low_range:
		var n: int = spec.gears.size()
		var up_rpm := red * lerpf(0.72, 0.965, clampf(throttle_eff * 1.3, 0.0, 1.0))
		var road_rpm := absf(speed) / _drive_radius() * 60.0 / TAU
		var w_rpm := minf(absf(wheel_rpm), road_rpm * 1.08) * fd
		var cur_rpm := w_rpm * _gear_ratio(gear)
		var spin_rpm := absf(wheel_rpm) * fd * _gear_ratio(gear)
		if (cur_rpm > up_rpm or (spin_rpm > red * 0.97 and road_rpm * fd * _gear_ratio(gear) > up_rpm * 0.82)) and gear < n and grounded >= 2:
			_shift(gear + 1)
		elif gear > 1 and _since_shift > 0.8:
			var lo_rpm := w_rpm * _gear_ratio(gear - 1)
			var down_rpm := red * (0.4 if in_brake < 0.2 else 0.74)
			if cur_rpm < down_rpm and lo_rpm < red * 0.9:
				_shift(gear - 1)
	return t


func _drive_radius() -> float:
	var w: Wheel = _driven_wheels()[0]
	return w.radius


func _gear_ratio(g: int) -> float:
	var lr := LOW_RANGE if low_range else 1.0
	if g < 0:
		return (-3.2 if not spec.electric else -float(spec.gears[0])) * lr
	if g == 0:
		return 0.0
	return spec.gears[clampi(g - 1, 0, spec.gears.size() - 1)] * lr


func _shift(g: int) -> void:
	if g == gear or shift_timer > 0.0:
		return
	pending_gear = g
	shift_timer = spec.shift_time
	if g < gear:
		shift_timer *= 0.7


func shift_up() -> void:
	if gear < 0:
		_shift(1)
	elif gear < spec.gears.size():
		_shift(gear + 1)


func shift_down() -> void:
	if gear > 1:
		_shift(gear - 1)
	elif gear == 1 and speed < 1.5:
		_shift(-1)


func _split_torque(t_axle: float) -> void:
	for w in wheels:
		w.drive_t = 0.0
	if t_axle == 0.0:
		return
	var lsd: float = spec.lsd if spec.diff == "lsd" else 0.0
	match spec.drive:
		"FWD":
			_axle_torque(0, t_axle, lsd)
		"RWD":
			for ax in _rear_axles:
				_axle_torque(1 + ax, t_axle / _rear_axles, lsd)
		_:
			if two_wd:
				for ax in _rear_axles:
					_axle_torque(1 + ax, t_axle / _rear_axles, lsd)
				return
			if mud_tyres or low_range:
				# crawler: locked centre and transfer case, so each axle pulls with the weight it carries
				var loads := []
				var tot := 0.0
				for ax in wheels.size() / 2:
					var l: float = maxf(wheels[ax * 2].fz + wheels[ax * 2 + 1].fz, 0.0)
					loads.append(l)
					tot += l
				for ax in wheels.size() / 2:
					var share: float = loads[ax] / tot if tot > 100.0 else 2.0 / wheels.size()
					_axle_torque(ax, t_axle * share, lsd)
				return
			var fs: float = spec.awd_front
			# centre coupling: send torque away from the axle that spins faster
			var of_: float = (absf(wheels[0].omega) + absf(wheels[1].omega)) * 0.5
			var or_ := 0.0
			for i in range(2, wheels.size()):
				or_ += absf(wheels[i].omega)
			or_ /= float(wheels.size() - 2)
			var bias := clampf((or_ - of_) * 0.08, -0.25, 0.25)
			fs = clampf(fs + bias, 0.15, 0.85)
			_axle_torque(0, t_axle * fs, lsd)
			for ax in _rear_axles:
				_axle_torque(1 + ax, t_axle * (1.0 - fs) / _rear_axles, lsd)


func _axle_torque(axle: int, t: float, lsd: float) -> void:
	var wl: Wheel = wheels[axle * 2]
	var wr: Wheel = wheels[axle * 2 + 1]
	var diffw := wl.omega - wr.omega
	# open diff splits evenly; the LSD moves torque toward the slower wheel
	if diff_lock:
		# a locked axle: the torque goes with the weight, so a wheel in the air can't spin away
		# with it (build 161 did this in low range; 162 gives it its own switch)
		var fl := maxf(wl.fz, 0.0)
		var fr := maxf(wr.fz, 0.0)
		var sh := fl / (fl + fr) if fl + fr > 100.0 else 0.5
		wl.drive_t = t * sh
		wr.drive_t = t * (1.0 - sh)
		return
	var lock := clampf(diffw * lsd * 120.0, -absf(t) * 0.45, absf(t) * 0.45)
	wl.drive_t = t * 0.5 - lock
	wr.drive_t = t * 0.5 + lock


func _brakes() -> void:
	var total: float = mass * G * (0.95 + 0.55 * spec.brake) * 0.36
	var bias: float = spec.brake_bias
	abs_active = false
	for w in wheels:
		var b = in_brake * total * (bias * 0.5 if w.front else (1.0 - bias) * 0.5 / _rear_axles) * w.radius / 0.33
		if gear < 0:
			b = 0.0
		if in_handbrake > 0.0 and not w.front:
			b = maxf(b, in_handbrake * total * (0.9 - 0.45 * drift))
		if abs_on and in_brake > 0.1 and w.contact and speed_abs > 3.0:
			# ABS holds the tyre just under its peak, and further under while it is also turning,
			# so braking leaves room for steering
			var kp: float = (0.11 if not spec.race else 0.085) / spec.tire_stiff * slip_scale
			var ap := tan(deg_to_rad(9.0 if not spec.race else 6.5) / spec.tire_stiff * slip_scale)
			var sy_w := absf(tan(w.alpha)) / ap
			var lim := -kp * clampf(1.0 - 0.5 * sy_w, 0.45, 0.95)
			if w.kappa < lim:
				# down to almost nothing: on a tall or short car hard braking takes most of the
				# weight off the rear wheels, and a floor of a quarter of the brake still locked them
				# and turned the car sideways (polish pass, build 27)
				w.abs_cut = maxf(0.04, w.abs_cut - clampf((lim - w.kappa) / kp * 1.2, 0.06, 0.3))
				abs_active = true
			else:
				# come back fast when the tyre is well under its peak, gently close to it
				w.abs_cut = minf(1.0, w.abs_cut + (0.05 if w.kappa < lim * 0.75 else 0.14))
			b *= w.abs_cut
		else:
			w.abs_cut = 1.0
		w.brake_t = b
	# auto hold at a standstill
	if in_throttle < 0.05 and speed_abs < 0.6 and gear >= 0:
		for w in wheels:
			w.brake_t = maxf(w.brake_t, 800.0)


func _update_controls(dt: float) -> void:
	if launch_t > 0.0:
		launch_t -= dt
		if launch_t <= 0.0:
			launch_mul = 1.0
			launch_grip = 1.0
			launch_push = 0.0
			launch_hold = 0.0
			_launch_rpm = 0.0
	if frozen_input:
		_rev_in = in_throttle if prestart else 0.0
		in_throttle = 0.0
		in_brake = 1.0
	if pit_cap >= 0.0:
		# pit lane limiter: no throttle over the limit, firm brakes in the box
		if pit_cap <= 0.01:
			in_throttle = 0.0
			in_brake = 1.0
		elif speed > pit_cap:
			in_throttle = 0.0
			in_brake = maxf(in_brake, clampf((speed - pit_cap) * 0.25, 0.0, 0.8))
		elif speed > pit_cap - 1.5:
			in_throttle = minf(in_throttle, 0.25)
	# a good start keeps pulling on its own until the launch is over; a touch of the brake ends it
	if launch_hold > 0.0 and not frozen_input:
		# (the brake held on the line is still on for the first moment after the green)
		if in_brake > 0.5 and _launch_len - launch_t > 0.3:
			launch_hold = 0.0
			_launch_rpm = 0.0
		else:
			in_throttle = maxf(in_throttle, launch_hold)
			in_brake = 0.0
	# reverse: hold brake at a stop to back up, brake pedal becomes the throttle
	var thr := in_throttle
	var brk := in_brake
	if force_reverse:
		gear = -1
		shift_timer = 0.0
		thr = 0.0
		brk = 0.0
		throttle_eff = move_toward(throttle_eff, in_throttle, dt * 9.0)
	elif gear < 0 and not allow_auto_reverse:
		gear = 1
		shift_timer = 0.0
	if not force_reverse and allow_auto_reverse and gear >= 0 and speed < 0.8 and in_brake > 0.5 and in_throttle < 0.1 and not frozen_input and not (pit_cap >= 0.0 and pit_cap <= 0.01):
		reverse_hold += dt
		if reverse_hold > 0.35:
			gear = -1
			shift_timer = 0.0
	else:
		reverse_hold = 0.0
	if force_reverse:
		thr = in_throttle
	elif gear < 0:
		if in_throttle > 0.1:
			if speed < -0.5:
				brk = in_throttle
				thr = 0.0
			else:
				gear = 1
				shift_timer = 0.0
		else:
			thr = in_brake
			brk = 0.0
	if low_range:
		# low range: first only, the pedal asks for a crawl speed, the brakes hold on a slope
		if gear > 1:
			gear = 1
			pending_gear = 1
			shift_timer = 0.0
		# (build 170) the crawl speed never asks for more than the first gear's revs can give, and the
		# governor watches the tyres as well as the truck: when they spin up past the crawl speed on
		# a ledge or in mud the pedal eases back so they claw instead of the engine racing off
		var v_top: float = spec.redline * 0.88 / maxf(absf(_gear_ratio(1)) * spec.final_drive, 0.01) * TAU / 60.0 * _drive_radius()
		var want := minf(CRAWL_SPEED, v_top) * thr
		var ws := 0.0
		for w in _driven_wheels():
			ws += absf(w.omega) * w.radius
		ws /= maxf(_driven_wheels().size(), 1)
		var fwd_v := speed * (1.0 if gear >= 0 else -1.0)
		var over := maxf(fwd_v - want, ws - absf(speed) - 0.6 - 0.25 * want)
		if thr > 0.02 and over > 0.0:
			thr *= clampf(1.0 - over * 0.8, 0.3, 1.0) if fwd_v < want else clampf(1.0 - over * 1.5, 0.0, 1.0)
		if thr < 0.03 and brk < 0.03 and absf(speed) < 1.2 and not frozen_input:
			brk = 0.55
		elif gear != 0 and absf(speed) > maxf(want, 1.0) + 0.6:
			# (QA pass, build 165) the low gears hold the truck back downhill: it walks off a ledge
			# near crawl speed instead of rolling away (it ran off Boulder Alley's top at 15 km/h)
			brk = maxf(brk, clampf((absf(speed) - maxf(want, 1.0) - 0.6) * 0.35, 0.0, 0.6))
	in_brake = brk
	# traction control: trims engine torque when the driven tyres' combined slip passes the peak
	tc_active = false
	var tc_target := 1.0
	# (build 162) not in low range: the crawl governor already holds the speed, and a cut each time
	# a tyre slips on a ledge left the truck sat dead on the rock; a crawler claws up with some spin
	if tc_on and thr > 0.0 and gear > 0 and not low_range:
		var worst := 0.0
		var kp = (0.11 if not spec.race else 0.085) / spec.tire_stiff * slip_scale
		var ap := tan(deg_to_rad(9.0 if not spec.race else 6.5) / spec.tire_stiff * slip_scale)
		for w in _driven_wheels():
			if w.contact and w.kappa > 0.02:
				var sx: float = w.kappa / kp
				var sy: float = tan(w.alpha) / ap
				if mud_tyres and speed_abs < 4.0:
					# crawling: the slip angle is noise at walking pace, so judge the spin alone
					sy = 0.0
				if drift > 0.05:
					# the drift assist holds the slide: let the wheels spin up, cut only a wild spin
					worst = maxf(worst, sx * 0.3)
				else:
					worst = maxf(worst, sqrt(sx * sx + sy * sy) * clampf(sx * 2.0, 0.0, 1.0))
		if worst > 0.92:
			tc_target = clampf(1.0 - (worst - 0.92) * 2.2, 0.06, 1.0)
			tc_active = true
	tc_cut = move_toward(tc_cut, tc_target, dt * (30.0 if tc_target < tc_cut else 4.0))
	throttle_eff = move_toward(throttle_eff, thr, dt * 9.0)
	# steering
	var lock := deg_to_rad(spec.steer_lock)
	var target := in_steer
	if steer_assist and speed_abs > 4.0:
		# full input asks for roughly the peak-grip steering angle at this speed
		var a_lat: float = spec.tire_mu * Perf.ARCADE_GRIP * tyre_grip() * G * (1.0 + 0.5 * AIR * spec.cl_a * speed_abs * speed_abs / (mass * G)) * assist_geo * (1.0 + CORNER_GRIP * _corner_scale * ASSIST_CG) * lerpf(1.0, gravel_grip if not mud_tyres else maxf(gravel_grip, 0.95), on_gravel)
		var geo := atan(wheelbase * a_lat / (speed_abs * speed_abs))
		var peak := deg_to_rad(9.0 if not spec.race else 6.5) * slip_scale * lerpf(1.0, GRAVEL_PEAK, on_gravel)
		var lim_a := clampf(geo + peak * assist_peak, deg_to_rad(3.0), lock)
		target = in_steer * lim_a / lock
		# counter-steer help when the rear steps out
		var vel_local := global_transform.basis.inverse() * linear_velocity
		var slip_ang := atan2(vel_local.x, maxf(-vel_local.z, 1.0))
		# only when the rear is really stepping out, never to add lock. A car cornering hard on
		# grip runs a few degrees of body slip too, so in a bend it takes the rear tyres sliding
		# more than the fronts, or a slide past 7.5 degrees, to call it oversteer (polish pass, build
		# 27: the old test read a fast sweeper as a slide and pulsed the steering about once a
		# second). Easing in over a few degrees keeps it from switching on and off.
		var os_amt := 0.0
		if speed > 6.0:
			if absf(in_steer) < 0.15:
				os_amt = clampf((absf(slip_ang) - 0.07) / 0.05, 0.0, 1.0)
			elif signf(slip_ang) != signf(in_steer):
				# average slip angles over wheels on the ground only: a lifted inside wheel keeps its
				# last slip angle, which made a tall hatchback look planted while it was rotating
				var a_f := 0.0
				var a_r := 0.0
				var n_f := 0
				var n_r := 0
				for w in wheels:
					if not w.contact:
						continue
					if w.front:
						a_f += absf(w.alpha)
						n_f += 1
					else:
						a_r += absf(w.alpha)
						n_r += 1
				a_f /= maxf(n_f, 1)
				a_r /= maxf(n_r, 1)
				var rear_out := clampf((a_r - a_f - deg_to_rad(1.0)) / deg_to_rad(3.0), 0.0, 1.0)
				var big := clampf((absf(slip_ang) - deg_to_rad(7.5)) / deg_to_rad(4.0), 0.0, 1.0)
				# yaw rate well above what the steering asks for is the earliest sign of a slide
				var yaw := (global_transform.basis.inverse() * angular_velocity).y
				var want := absf(speed * tan(steer_angle) / maxf(wheelbase, 1.0))
				var yaw_x := clampf((absf(yaw) - want * 1.15 - 0.05) / maxf(want * 0.3, 0.1), 0.0, 1.0)
				os_amt = maxf(maxf(rear_out, yaw_x) * clampf((absf(slip_ang) - 0.06) / 0.04, 0.0, 1.0), big)
		if os_amt > 0.0:
			target += clampf(slip_ang * 1.2, -0.6, 0.6) * (1.0 - absf(in_steer) * 0.5) * os_amt
	if drift > 0.05 and lock > 0.01:
		# in a drift the front wheels point along the slide (opposite lock), with the input on top
		var along := clampf(drift_beta * 0.85 / lock, -1.0, 1.0) + in_steer * 0.25
		target = lerpf(target, along, drift)
	# the player's wheels follow the input a little quicker (update 59: sharper turn-in); the
	# rivals keep the rate their driving was tuned on
	var rate := (6.0 if absf(target) > absf(_steer_smooth) else 8.0) * (STEER_QUICK if is_player else 1.0)
	_steer_smooth = move_toward(_steer_smooth, clampf(target, -1.0, 1.0), dt * rate)
	steer_angle = _steer_smooth * lock + misalign
	# ackermann
	if absf(steer_angle) > 0.001:
		var r := wheelbase / tan(absf(steer_angle))
		var inner := atan(wheelbase / maxf(r - half_track, 0.5))
		var outer := atan(wheelbase / (r + half_track))
		var s := signf(steer_angle)
		# turning right (s>0): right wheel is inner
		wheels[0].steer = s * (outer if s > 0 else inner)
		wheels[1].steer = s * (inner if s > 0 else outer)
	else:
		wheels[0].steer = steer_angle
		wheels[1].steer = steer_angle
	brake_light = in_brake


# ---------------------------------------------------------------- visuals
## The front wheels on the model follow the steering input, not only the few degrees the steering
## assist hands the tyres at speed: full input shows full lock when slow, easing to about half lock
## at high speed. Counter-steer and the AI's own steering still show whenever they are larger.
func _update_vis_steer(delta: float) -> void:
	if freeze:
		return  # a replay or rewind sets vis_steer from its recording
	var lock := deg_to_rad(spec.get("steer_lock", 32.0))
	var k := lerpf(1.0, 0.5, clampf((speed_abs - 4.0) / 36.0, 0.0, 1.0))
	var from_input := clampf(in_steer, -1.0, 1.0) * lock * k
	var want := from_input if absf(from_input) > absf(steer_angle) else steer_angle
	vis_steer = move_toward(vis_steer, want, delta * deg_to_rad(420.0))


## Visual angle of one front wheel, with Ackermann (the inside wheel turns further).
func _wheel_vis_angle(w) -> float:
	var a := vis_steer
	if absf(a) < 0.001:
		return a
	var r := wheelbase / tan(absf(a))
	var inner := atan(wheelbase / maxf(r - half_track, 0.5))
	var outer := atan(wheelbase / (r + half_track))
	var s := signf(a)
	var right_wheel: bool = w == wheels[1]
	# turning right (s > 0): the right wheel is the inner one
	return s * (inner if right_wheel == (s > 0) else outer)


## Scuffs and dents are looks only, and each costs a few milliseconds to draw. In a pile-up
## several cars made theirs in the same frame, a stutter (perf pass, build 80); now they wait in
## a short queue and only one car makes one a frame. The player's own never waits.
static var _vis_frame := -1
var _vis_queue: Array = []


func _queue_vis(item: Array) -> void:
	if _vis_queue.size() < 8:
		_vis_queue.append(item)


func _vis_step() -> void:
	var f := Engine.get_process_frames()
	if not is_player and f == _vis_frame:
		return
	_vis_frame = f
	var it: Array = _vis_queue.pop_front()
	if it[0] == "dent":
		_deform(it[1], it[2], it[3])
	else:
		add_scuff(to_global(it[1]), it[2])


func _process(delta: float) -> void:
	if not _vis_queue.is_empty():
		_vis_step()
	if nos_t > 0.0 or _nos_vis:
		_nos_flames()
	_update_vis_steer(delta)
	for w in wheels:
		if w.pivot == null:
			continue
		var y = w.mount.y - (w.travel - w.comp) if w.contact else w.mount.y - w.travel
		w.pivot.position = Vector3(w.pos.x, y, w.pos.z)
		w.spin += w.omega * delta
		# camber (build 140): the tops of the wheels lean in by the tuned angle
		# (build 149) shown at CarDecals.CAMBER_VIS times the angle, as in the garage: a few degrees
		# can't be seen on a phone
		var cam: float = deg_to_rad(float(spec.get("camber_f" if w.front else "camber_r", -1.0)) * 2.2)
		w.pivot.rotation = Vector3(0, -_wheel_vis_angle(w) if w.front else 0.0, cam if w.left else -cam)
		if w.mesh:
			# spin about the axle, keeping the wheel's own orientation (left wheels are mirrored)
			var bb: Basis = Basis(Vector3.RIGHT, -fposmod(w.spin, TAU)) * w.mesh_basis
			w.mesh.transform = Transform3D(bb, -(bb * w.hub))
	for a in _axle_vis:
		var wl: Wheel = wheels[a[2]]
		var wr: Wheel = wheels[a[3]]
		if wl.pivot == null or wr.pivot == null:
			continue
		var yl: float = wl.pivot.position.y - wl.pos.y
		var yr: float = wr.pivot.position.y - wr.pos.y
		var base: Transform3D = a[1]
		var tilt := atan2(yr - yl, maxf(wr.pos.x - wl.pos.x, 0.5))
		a[0].transform = Transform3D(Basis(Vector3(0, 0, 1), tilt) * base.basis, base.origin + Vector3(0, (yl + yr) * 0.5, 0))
	for sv in _spring_vis:
		var sw: Wheel = wheels[sv[2]]
		if sw.pivot == null:
			continue
		var l0: float = sv[3]
		var b0: Transform3D = sv[1]
		var k := clampf((l0 - (sw.pivot.position.y - sw.pos.y)) / l0, 0.35, 1.9)
		sv[0].transform = Transform3D(b0.basis * Basis.from_scale(Vector3(1.0, k, 1.0)), b0.origin)
	# the body leans on its springs: soft road cars roll and dive, race cars barely move
	if model:
		var soft := 1.0 if not spec.race else 0.35
		var crawl: bool = spec.type == "crawler"
		var k_roll := deg_to_rad(2.6) * soft * (1.75 / clampf(spec.spring_f, 0.9 if crawl else 1.2, 3.5))
		var k_pitch := deg_to_rad(1.5) * soft * (1.75 / clampf(spec.spring_f, 0.9 if crawl else 1.2, 3.5))
		var air := grounded < 2
		var want_r := 0.0 if air else clampf(lat_g, -1.6, 1.6) * k_roll
		var want_p := 0.0 if air else clampf(long_g, -1.6, 1.2) * k_pitch
		# (build 167) a crawler's heavy body sways into a lean and back, it doesn't snap
		var kk := 1.0 - exp(-delta * (3.5 if crawl else 9.0))
		_roll = lerpf(_roll, want_r, kk)
		_pitch = lerpf(_pitch, want_p, kk)
		var rb := Basis.from_euler(Vector3(_pitch, 0.0, _roll))
		var lean := Transform3D(rb, _body_pivot - rb * _body_pivot)
		shake_xf = _engine_shake(delta)
		model.transform = lean * shake_xf
	if contact_shadow:
		# on the ground under the wheels, fading out in the air (the wheels touch at their pivots
		# less the radius; the body leans above it on its own)
		var gy := 0.0
		var gn := 0
		for w in wheels:
			if w.contact and w.pivot:
				gy += w.pivot.position.y - w.radius
				gn += 1
		if gn > 0:
			contact_shadow.position.y = gy / gn + 0.025
		_shadow_fade = move_toward(_shadow_fade, float(gn) / wheels.size(), delta * 4.0)
		contact_shadow.set_instance_shader_parameter("fade", _shadow_fade)
	if scrape_t > 0.0:
		scrape_t -= delta
	if lamps:
		lamps.update(brake_light, gear < 0)
	# cars with no separate brake lamps fall back to brightening their whole lights material
	if not lights_mat.is_empty() and not (lamps and lamps.has_lamp[1]):
		var e := (2.6 if night else 0.6) + brake_light * 2.0
		lights_mat[0].emission_energy_multiplier = e
	if _deform_cooldown > 0.0:
		_deform_cooldown -= delta


# ---------------------------------------------------------------- engine shake
## The body shakes on its mounts with the engine (update 112, Jesse: cars sat dead still while
## revving). Three parts, all strongest standing still and fading as the car gets going:
## - idle shudder: a quick rock and bob that eases as the revs rise (a lumpy lope on muscle cars
##   and trucks, a tight buzz on race cars),
## - torque reaction: a longitudinal engine twists the body about its length as it revs (front
##   engine, rear drive), a transverse one rocks it fore and aft, and a stab of the throttle
##   kicks it over further and lets it settle back on the springs,
## - a fine buzz near the redline.
## Electric cars stay still. shake_xf is the shake alone; the cockpit camera takes out most of it.
const SHAKE := {
	# idle rock (deg), lope (0 smooth .. 1 lumpy), torque twist (deg), high rev buzz (deg), rock Hz
	"muscle_car": [0.6, 1.0, 1.7, 0.14, 7.0], "truck": [0.55, 0.6, 1.35, 0.11, 5.5],
	"van": [0.4, 0.3, 0.95, 0.09, 6.5], "car": [0.34, 0.25, 0.9, 0.09, 8.0],
	"sports_car": [0.25, 0.2, 0.8, 0.1, 9.0], "supercar": [0.22, 0.25, 0.75, 0.11, 9.5],
	"rally_car": [0.3, 0.35, 0.85, 0.11, 9.0], "race_car": [0.18, 0.15, 0.45, 0.13, 11.0]}
var shake_xf := Transform3D.IDENTITY
var shake_on := true
var _sh_t := 0.0
var _sh_tw := 0.0          # torque twist angle (rad) on its spring
var _sh_tv := 0.0          # and its rate
var _sh_prev_rpm := 900.0
var _sh_seed := 0.0
var _sh_jit := Vector2.ZERO


func _engine_shake(delta: float) -> Transform3D:
	if not shake_on or spec.get("electric", false) or delta <= 0.0:
		_sh_tw = 0.0
		_sh_tv = 0.0
		return Transform3D.IDENTITY
	if _sh_seed == 0.0:
		_sh_seed = randf_range(1.0, 50.0)
	var p: Array = SHAKE.get(spec.get("sound", "car"), SHAKE.car)
	var a_rock: float = p[0]
	var lope: float = p[1]
	var a_tw: float = p[2]
	var a_bz: float = p[3]
	var hz0: float = p[4]
	var red: float = maxf(float(spec.redline), 1.0)
	var x := clampf(rpm / red, 0.0, 1.05)
	var still := clampf(1.0 - speed_abs / 12.0, 0.0, 1.0)
	var fade := 0.12 + 0.88 * still * (1.0 if grounded >= 2 else 0.3)
	_sh_t += delta
	var t := _sh_t + _sh_seed
	# idle shudder: rock (roll) and a little bob, rougher at idle, the lope beating slowly
	var idle_k := clampf(1.0 - (x - 0.08) * 2.0, 0.35, 1.0)
	var hz := hz0 * (1.0 + 0.35 * x)
	var beat := 1.0 - lope * 0.6 * (0.5 + 0.5 * sin(t * 2.3 + sin(t * 0.9) * 2.0))
	var rock := deg_to_rad(a_rock) * idle_k * beat * (sin(t * TAU * hz) + 0.35 * sin(t * TAU * hz * 1.73 + 1.1))
	var bob := 0.004 * (a_rock / 0.3) * idle_k * beat * sin(t * TAU * hz * 0.5 + 0.7)
	# torque reaction on a spring: steady twist with the load, a kick as the revs climb
	var rate := (rpm - _sh_prev_rpm) / (red * delta)
	_sh_prev_rpm = rpm
	var load := clampf(engine_load, 0.0, 1.0) if prestart or speed_abs < 3.0 else clampf(throttle_eff, 0.0, 1.0) * 0.5
	var want := deg_to_rad(a_tw) * (0.8 * load * (0.5 + 0.5 * x) + 0.5 * clampf(rate * 0.8, -0.6, 1.0))
	var k := 140.0
	var c := 9.0
	_sh_tv += (k * (want - _sh_tw) - c * _sh_tv) * delta
	_sh_tw += _sh_tv * delta
	_sh_tw = clampf(_sh_tw, -deg_to_rad(a_tw) * 1.4, deg_to_rad(a_tw) * 1.4)
	# a fine buzz high in the revs (smoothed noise, so it trembles rather than strobes)
	var bz := deg_to_rad(a_bz) * smoothstep(0.45, 0.95, x) * (0.5 + 0.5 * load)
	var kj := 1.0 - exp(-delta * 40.0)
	_sh_jit = _sh_jit.lerp(Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * bz, kj)
	var soft := 1.0 if not spec.get("race", false) else 0.6
	var roll := (rock + _sh_jit.x) * fade * soft
	var pitch := _sh_jit.y * fade * soft
	var y := bob * fade * soft
	# longitudinal engines (rear and all-wheel drive) twist about the length of the car;
	# transverse ones (front-wheel drive) rock fore and aft
	if spec.get("drive", "RWD") == "FWD":
		pitch += _sh_tw * 0.6 * fade * soft
	else:
		roll += _sh_tw * fade * soft
	var b := Basis.from_euler(Vector3(pitch, 0.0, roll))
	return Transform3D(b, _body_pivot - b * _body_pivot + Vector3(0.0, y, 0.0))


## Most of the shake taken back out, for the cockpit camera (the seat soaks up the rest).
func shake_undo(k: float) -> Transform3D:
	return Transform3D.IDENTITY.interpolate_with(shake_xf.affine_inverse(), k)


# ---------------------------------------------------------------- damage
func _check_contacts(st: PhysicsDirectBodyState3D) -> void:
	var n := st.get_contact_count()
	if n == 0:
		return
	var now := Time.get_ticks_msec() / 1000.0
	# sliding along a barrier at speed throws sparks
	if speed_abs > 7.0:
		for i in n:
			var col := st.get_contact_collider_object(i)
			if col is StaticBody3D and int(col.get_meta("surface", 0)) == 0:
				var cp := st.get_contact_local_position(i)
				if (cp - st.transform.origin).dot(st.transform.basis.y) > 0.28:
					scrape_t = 0.12
					scrape_point = cp
					scrape_v = speed_abs
					# grinding along a barrier wears the paint on that side (looks only)
					_scrape_acc += 0.0015 * clampf(speed_abs / 30.0, 0.3, 1.5)
					if _scrape_acc > 0.03:
						_queue_vis(["scuff", to_local(cp), _scrape_acc])
						_scrape_acc = 0.0
					break
	for i in n:
		var imp := st.get_contact_impulse(i)
		var j := imp.length()
		if j < mass * 0.6:
			continue
		var dv := j / mass  # m/s change
		if now - _last_hit_time < 0.25:
			continue
		_last_hit_time = now
		var p := st.get_contact_local_position(i)
		var other := st.get_contact_collider_object(i)
		var strength := clampf((dv - 0.6) / 9.0, 0.0, 1.0)
		impact.emit(self, strength, p, other)
		if damage_enabled and strength > 0.02:
			_apply_damage(p, severity(dv, (global_transform.basis.inverse() * imp).normalized()), strength, imp)


## How much a hit hurts the car (build 18): nothing for bumps and nudges, little for glancing
## scrapes, a lot only for big changes of speed, and most when it lands on the nose or tail
## (head-on hits and wrecks). dv: change of speed in m/s; dir: the hit's direction in car space.
static func severity(dv: float, dir: Vector3) -> float:
	var s := clampf((dv - 2.5) / 18.0, 0.0, 1.0)
	s = pow(s, 1.6)
	return s * lerpf(0.5, 1.0, absf(dir.z))


func _apply_damage(world_pos: Vector3, sev: float, strength: float, imp: Vector3) -> void:
	var lp := to_local(world_pos)
	var front := lp.z < 0.0
	if sev > 0.0:
		damage.body = clampf(damage.body + sev * 0.55, 0.0, 1.0)
		if front:
			damage.engine = clampf(damage.engine + sev * 0.45, 0.0, 1.0)
			damage.aero = clampf(damage.aero + sev * 0.3, 0.0, 1.0)
		else:
			damage.aero = clampf(damage.aero + sev * 0.2, 0.0, 1.0)
		if sev > 0.15:
			damage.susp = clampf(damage.susp + sev * 0.35, 0.0, 1.0)
		# performance loss now
		spec.power_kw = spec.power_kw * (1.0 - 0.08 * sev * (1.0 if front else 0.3))
		t_peak = Perf.torque_peak(spec)
		_zone = Vector2.ZERO
		misalign = (0.05 * damage.susp) * (1.0 if lp.x > 0.0 else -1.0)
	# the look follows the hit itself: scuffed paint for a touch, dents for a real knock
	if strength > 0.03:
		_queue_vis(["scuff", to_local(world_pos), 0.08 + strength * 0.5 + sev])
	if strength > 0.12 and _deform_cooldown <= 0.0:
		_deform_cooldown = 0.35
		_queue_vis(["dent", lp, minf(strength * 0.7 + sev, 1.0), (global_transform.basis.inverse() * imp).normalized()])


## Scuff the paint where the car was hit or scraped (world position), by `amount` (0..1).
func add_scuff(world_pos: Vector3, amount: float) -> void:
	if model == null or not model.is_inside_tree():
		return
	var spot := CarDecals.scuff_spot(model, model.global_transform.affine_inverse() * world_pos)
	if spot.is_empty():
		return
	var side: String = spot.side
	var z: Dictionary = scuff.get(side, {"lvl": 0.0, "x": spot.x, "y": spot.y})
	var lvl := minf(float(z.lvl) + amount, 1.0)
	if lvl > 0.0:
		var k := amount / lvl
		z.x = lerpf(float(z.x), float(spot.x), k)
		z.y = lerpf(float(z.y), float(spot.y), k)
	z.lvl = lvl
	scuff[side] = z
	show_scuffs()


## Draw the scuffs as they are now (only when one has grown enough to see).
func show_scuffs(force := false) -> void:
	var need := force or scuff.size() != _scuff_shown.size()
	for k in scuff:
		if absf(float(scuff[k].lvl) - float(_scuff_shown.get(k, -1.0))) > 0.04:
			need = true
	if not need:
		return
	_scuff_shown.clear()
	for k in scuff:
		_scuff_shown[k] = float(scuff[k].lvl)
	CarDecals.scuffs(model, scuff)


## The body mesh as it is now (dents are never made in place, so this is a safe snapshot).
func body_mesh_ref() -> Mesh:
	if _body_mesh == null:
		return null
	# the cockpit view cuts the glasshouse off a copy: snapshots keep the whole body (update 106)
	var m := _body_mesh.mesh
	return m.get_meta("cockpit_src") if m and m.has_meta("cockpit_src") else m


## Put back a body mesh from a snapshot: undoes dents made since.
func restore_body(m: Mesh) -> void:
	if _body_mesh == null or m == null or _body_mesh.mesh == m:
		return
	if not m.has_meta("deformable") and _pristine:
		m = _pristine
	_body_mesh.mesh = m


func _deform(lp: Vector3, strength: float, dir: Vector3) -> void:
	if _body_mesh == null or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 80.0:
		return
	var src := body_mesh_ref()
	if not (src is ArrayMesh) or not src.has_meta("deformable"):
		# first dent: a copy of the body with its paint baked into the surfaces
		var base := ArrayMesh.new()
		for s in src.get_surface_count():
			var arr0 := src.surface_get_arrays(s)
			base.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr0)
			base.surface_set_material(s, _body_mesh.get_active_material(s))
		base.set_meta("deformable", true)
		for s in base.get_surface_count():
			_body_mesh.set_surface_override_material(s, null)
		_pristine = base
		src = base
	# each dent makes a new mesh so earlier ones stay intact for rewinds
	var am := ArrayMesh.new()
	am.set_meta("deformable", true)
	var radius := 0.6 + strength * 0.9
	var depth := 0.05 + strength * 0.16
	# `dir` is the hit's impulse on this car (it points into the body), so the panel goes in with
	# it. Build 155: it was pushed the other way, so a knock raised a bulge instead of a dent.
	var push := dir.normalized() if dir.length() > 0.1 else (Vector3(0, 0.3, 0) - lp).normalized()
	var surfaces := []
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var mat := src.surface_get_material(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var has_n := norms.size() == verts.size()
		var changed := false
		for i in verts.size():
			var d := verts[i].distance_to(lp)
			if d < radius:
				var f := 1.0 - d / radius
				verts[i] += push * depth * f * f
				changed = true
				# the dent's sides catch the light: each normal leans toward the dent's middle
				# as much as the panel slopes there (the slope of depth * f^2 across the panel)
				if has_n and d > 0.001:
					var n := norms[i]
					var to_mid := (lp - verts[i])
					to_mid = (to_mid - n * to_mid.dot(n)).normalized()
					var slope := 2.0 * depth * f / radius * absf(push.dot(n))
					norms[i] = (n + to_mid * slope * 1.6).normalized()
		arr[Mesh.ARRAY_VERTEX] = verts
		if has_n:
			arr[Mesh.ARRAY_NORMAL] = norms
		surfaces.append([arr, mat, changed])
	for s in surfaces:
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s[0])
		am.surface_set_material(am.get_surface_count() - 1, s[1])
	_body_mesh.mesh = am


func damage_total() -> float:
	return clampf(damage.body * 0.5 + damage.engine * 0.25 + damage.aero * 0.15 + damage.susp * 0.1, 0.0, 1.0)


func tyre_grip() -> float:
	return 1.0 - 0.18 * pow(tyre_wear, 1.5)


## Pass through other cars for t seconds (pit lane, resets); slightly see-through meanwhile.
func set_ghost(t: float) -> void:
	ghost = maxf(ghost, t)
	if collision_layer != 4:
		collision_layer = 4
		collision_mask = 1
		_see_through(0.45)


func _unghost() -> void:
	if ghost > 0.0 or not is_inside_tree():
		return
	# wait until nobody is overlapping before becoming solid again
	for o in get_tree().get_nodes_in_group("cars"):
		if o != self and o.global_position.distance_to(global_position) < 5.0:
			ghost = 0.3
			return
	collision_layer = 2
	collision_mask = 1 | 2
	_see_through(0.0)


func _see_through(a: float) -> void:
	if model == null:
		return
	for mi in model.find_children("*", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).transparency = a


func tyre_state() -> Array:
	return [tyre_wear, pit_cap, ghost, collision_layer]


func set_tyre_state(a: Array) -> void:
	tyre_wear = a[0]
	pit_cap = a[1]
	ghost = a[2]
	if int(a[3]) == 4:
		collision_layer = 4
		collision_mask = 1
		_see_through(0.45)
	else:
		collision_layer = 2
		collision_mask = 1 | 2
		_see_through(0.0)


func reset_to(xf: Transform3D) -> void:
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_vel = Vector3.ZERO
	_prev_vdir = Vector3.ZERO
	drift = 0.0
	for w in wheels:
		w.omega = 0.0
	gear = 1
	shift_timer = 0.0
	set_ghost(2.0)
