extends SceneTree
## Preset evaluator (Dec 14, per-car presets): drives many cars at once on a flat plane, each car
## a ghost so they pass through one another, and measures how a tune handles in a set of short
## scenarios. tools/tune_presets.py feeds it batches and searches each car's presets with it.
##   EVAL_IN=batch.json EVAL_OUT=out.json godot --headless --fixed-fps 120 --path . -s res://tools/preset_eval.gd
## batch.json: [{"key": str, "car": id, "tune": {...}, "scen": ["bend", ...]}, ...]
## Every car runs with the player's default assists (ABS, traction control, steering assist and the
## drift assist on, stability off), started already rolling at the scenario's speed.
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
const SLOTS := 24

## name: [start speed m/s, length s]
const SCEN := {
	"bend": [25.0, 3.0],     # steady half lock at 90 km/h, holding speed: how far it turns
	"slow": [13.0, 3.0],     # a slow bend at 47 km/h on most of the lock
	"lift": [25.0, 3.0],     # in a bend, then off the throttle: does the rear snap round
	"exit": [11.0, 3.0],     # a slow bend, then full throttle: traction and power oversteer
	"flick": [25.0, 2.6],    # a quick left-right: how far it slides and how fast it settles
	"trail": [30.0, 1.6],    # braking into a bend: stability under braking
	"hsb": [42.0, 3.0],      # a fast sweeper at 150 km/h
	"d_skill": [22.0, 4.0],  # a short handbrake pull, then hold about 30 degrees on the throttle
	"d_lift": [22.0, 4.0],   # a lift and a flick of lock, then power and hold the slide
	"d_yank": [22.0, 4.0],   # full lock, handbrake and throttle, no correction: should overdo it
	"d_long": [22.0, 8.0],   # a handbrake entry, then a long slide held near 35 degrees on throttle and lock
	"d_switch": [22.0, 7.0], # a slide one way, a flick into a slide the other way, held again
	"straight": [22.0, 70.0],  # flat out from 80 km/h: top speed and time over 1500 and 3000 m
	"launch": [0.0, 30.0],   # from a standstill: 0-100 and 0-160
	# rally (Dec 14, the Rally preset): on gravel, with the race's gravel-stage suspension
	"r_bend": [20.0, 3.5],   # a gravel bend at 72 km/h on half lock, holding speed
	"r_exit": [10.0, 3.5],   # a slow gravel bend, then full throttle: traction on dirt
	"r_flick": [22.0, 3.2],  # a pendulum flick left-right on gravel, then a held bend: does it come back
	"r_brake": [25.0, 2.5],  # hard braking on gravel with a little lock: how much speed goes, does it stay straight
	# 100 km/h over swells, potholes and two crests on six lines across the rough ground (other bumps,
	# other holes each time): how much the bumps throw it about
	"r_rl0": [18.0, 9.0], "r_rl1": [18.0, 9.0], "r_rl2": [18.0, 9.0], "r_rl3": [18.0, 9.0],
	"r_rl4": [18.0, 9.0], "r_rl5": [18.0, 9.0],
	"r_rbend": [16.0, 5.0],  # a bend held over the same rough ground
}
## gravel areas, to the side of the tarmac plane: a flat one and a rough one
const GRAVEL_X := 3000.0
const ROUGH_X := 5000.0
const ROUGH_W := 240     # metres across
const ROUGH_L := 700     # metres long (towards -z)
const SETTLE := 0.6

var by := {}
var jobs: Array = []   # [key, car, tune, scen]
var ji := 0
var agents: Array = []
var out := {}
var models := {}


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var batch: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("EVAL_IN")))
	for b in batch:
		for s in b.scen:
			jobs.append([str(b.key), str(b.car), b.tune, str(s)])
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(4000, 1, 14000)
	cs.shape = bx
	cs.position = Vector3(0, -0.5, -6000)
	ground.add_child(cs)
	root.add_child(ground)
	# flat gravel
	var gg := StaticBody3D.new()
	gg.set_meta("surface", 4)
	var gcs := CollisionShape3D.new()
	var gbx := BoxShape3D.new()
	gbx.size = Vector3(1500, 1, 3000)
	gcs.shape = gbx
	gcs.position = Vector3(GRAVEL_X, -0.5, -1200)
	gg.add_child(gcs)
	root.add_child(gg)
	_rough_ground()
	for i in SLOTS:
		agents.append(null)
	physics_frame.connect(_tick)


## Rough gravel: long swells and dips that twist side to side, a ripple of small bumps, potholes and
## two crests, at heights like stage_road.gd's (a few tens of centimetres). The same every run.
func _rough_ground() -> void:
	var w := ROUGH_W + 1
	var l := ROUGH_L + 1
	var hm := HeightMapShape3D.new()
	hm.map_width = w
	hm.map_depth = l
	var d := PackedFloat32Array()
	d.resize(w * l)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1214
	var holes := []
	for k in 900:
		holes.append([rng.randf_range(0, ROUGH_W), rng.randf_range(30, ROUGH_L - 10), rng.randf_range(0.5, 1.2), rng.randf_range(0.06, 0.16)])
	for zi in l:
		var z := float(zi)   # 0 at the start, growing along -z
		var calm := clampf((z - 25.0) / 20.0, 0.0, 1.0)
		for xi in w:
			var x := float(xi)
			var h := 0.28 * sin(z / 9.0 + 0.7) * sin(z / 23.0) + 0.16 * sin(z / 14.0 + x / 11.0) + 0.07 * sin(z / 3.1 + 1.3) * sin(x / 2.3) + 0.04 * sin(z / 1.7 + x * 0.9)
			for c in [[150.0, 1.1], [380.0, 1.4]]:
				var u: float = z - c[0]
				if u > -16.0 and u < 0.0:
					h += c[1] * (1.0 - cos((u + 16.0) / 16.0 * PI)) * 0.5
				elif u >= 0.0 and u < 10.0:
					h += c[1] * (1.0 + cos(u / 10.0 * PI)) * 0.5
			d[zi * w + xi] = h * calm
	for hole in holes:
		var cx: float = hole[0]
		var cz: float = hole[1]
		var r: float = hole[2]
		for zi in range(maxi(0, int(cz - r) - 1), mini(l, int(cz + r) + 2)):
			for xi in range(maxi(0, int(cx - r) - 1), mini(w, int(cx + r) + 2)):
				var q := Vector2(xi - cx, zi - cz).length() / r
				if q < 1.0:
					d[zi * w + xi] -= float(hole[3]) * (1.0 - q * q)
	hm.map_data = d
	var body := StaticBody3D.new()
	body.set_meta("surface", 4)
	var cs := CollisionShape3D.new()
	cs.shape = hm
	# the heightmap is centred on its node; row 0 sits at z = 0 and the rows run towards -z
	cs.rotation_degrees = Vector3(0, 180, 0)
	cs.position = Vector3(ROUGH_X, 0.0, -float(ROUGH_L) * 0.5)
	body.add_child(cs)
	root.add_child(body)
	# flat run-in behind the start
	var pad := CollisionShape3D.new()
	var pb := BoxShape3D.new()
	pb.size = Vector3(ROUGH_W, 1, 200)
	pad.shape = pb
	pad.position = Vector3(ROUGH_X, -0.5, 100.0)
	body.add_child(pad)


## Where each straight-line run crosses the rough ground, across from its middle.
func _lane(sc: String) -> float:
	return {"r_rl0": -75.0, "r_rl1": -25.0, "r_rl2": 25.0, "r_rl3": 75.0, "r_rl4": -50.0, "r_rl5": 50.0}.get(sc, 0.0)


## The race's gravel-stage suspension (race.gd _rally_setup, Dec 14): rally runs are scored on it.
func _rally_spec(sp: Dictionary) -> Dictionary:
	var s := sp.duplicate()
	s.ride = float(s.get("ride", 0.0)) + 0.07
	s.cog_height = float(s.cog_height) + 0.05
	s.travel = float(s.get("travel", 0.12)) + 0.11
	s.spring_f = float(s.spring_f) * 0.7
	s.spring_r = float(s.spring_r) * 0.7
	s.damping = float(s.damping) * 1.3
	if float(s.get("cl_a", 0.0)) > 0.05:
		s.cl_a = float(s.cl_a) * 0.85
	return s


func _model(file: String) -> PackedScene:
	if not models.has(file):
		models[file] = load("res://assets/cars/" + file)
	return models[file]


func _start(i: int) -> void:
	if ji >= jobs.size():
		agents[i] = null
		return
	var j: Array = jobs[ji]
	ji += 1
	var base: Dictionary = by[j[1]]
	var car = CarScript.new()
	var rally: bool = str(j[3]).begins_with("r_")
	var sp := Perf.build(base, {}, j[2])
	if rally:
		sp = _rally_spec(sp)
		car.stage_gravel = true
		car.gravel_grip = 0.66   # track_data.gd GRAVEL_GRIP
	car.setup(sp, _model(base.file))
	root.add_child(car)
	car.collision_layer = 4
	car.collision_mask = 1
	car.damage_enabled = false
	car.steer_assist = true
	car.stability_on = false
	car.tc_on = true
	car.abs_on = true
	car.drift_assist = true
	# every car starts on the same spot (they are ghosts to each other), so the same tune always
	# gives the same numbers whichever slot runs it
	car.global_position = Vector3(0.0, 0.32, 0.0)
	if rally:
		car.global_position = Vector3(ROUGH_X + _lane(j[3]), 0.5, 60.0) if (str(j[3]).begins_with("r_rl") or j[3] == "r_rbend") else Vector3(GRAVEL_X, 0.5, 0.0)
	var v0: float = SCEN[j[3]][0]
	if v0 > 0.0:
		car.linear_velocity = Vector3(0, 0, -v0)
		for w in car.wheels:
			w.omega = v0 / w.radius
		var g := 1
		while g < car.spec.gears.size():
			var r: float = absf(car._gear_ratio(g)) * car.spec.final_drive * v0 / car._drive_radius() * 60.0 / TAU
			if r < 0.8 * car.spec.redline:
				break
			g += 1
		car.gear = g
		car.pending_gear = g
	agents[i] = {"car": car, "job": j, "t": -SETTLE, "v0": v0, "m": {"spun": false, "max": 0.0}, "acc": [0.0, 0], "p0": Vector3.ZERO, "yaw0": 0.0, "hold": [], "lift_max": 0.0,
		"n": 0, "contact": 0, "bottom": 0, "air": 0, "roll": 0.0, "rs": [0.0, 0.0, 0.0, 0]}


func _slip(car) -> float:
	var vl: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	if vl.length() < 3.0:
		return 0.0
	return rad_to_deg(atan2(vl.x, maxf(-vl.z, 0.5)))


func _yaw(car) -> float:
	var f: Vector3 = -car.global_transform.basis.z
	return atan2(-f.x, -f.z)


func _hold(car, v: float) -> float:
	return clampf(0.3 + (v - car.speed) * 0.6, 0.0, 1.0)


func _tick() -> void:
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var busy := false
	for i in SLOTS:
		var a = agents[i]
		if a == null:
			if ji < jobs.size():
				_start(i)
				busy = true
			continue
		busy = true
		if _step(a, dt):
			_finish(a)
			a.car.queue_free()
			agents[i] = null
			_start(i)
	if not busy and ji >= jobs.size():
		var f := FileAccess.open(OS.get_environment("EVAL_OUT"), FileAccess.WRITE)
		f.store_string(JSON.stringify(out))
		f.close()
		quit()


func _step(a: Dictionary, dt: float) -> bool:
	var car = a.car
	a.t += dt
	var t: float = a.t
	var sc: String = a.job[3]
	var m: Dictionary = a.m
	car.in_handbrake = 0.0
	car.in_brake = 0.0
	if t < 0.0:
		car.in_steer = 0.0
		car.in_throttle = _hold(car, a.v0) if a.v0 > 0.0 else 0.0
		a.p0 = car.global_position
		a.yaw0 = _yaw(car)
		return false
	var s := _slip(car)
	var sa := absf(s)
	if sa > 100.0:
		m.spun = true
	m.max = maxf(m.max, sa)
	var dur: float = SCEN[sc][1]
	match sc:
		"bend", "slow", "hsb":
			car.in_steer = {"bend": 0.5, "slow": 0.85, "hsb": 0.22}[sc]
			car.in_throttle = _hold(car, a.v0)
			if t > 0.6:
				a.acc[0] += sa
				a.acc[1] += 1
		"lift":
			car.in_steer = 0.55
			car.in_throttle = _hold(car, a.v0) if t < 1.2 else 0.0
			if t >= 1.2:
				a.lift_max = maxf(a.lift_max, sa)
		"exit":
			car.in_steer = 0.6
			car.in_throttle = _hold(car, a.v0) if t < 0.5 else 1.0
			if t < 0.5:
				m.v_in = car.speed
		"flick":
			car.in_steer = 0.6 if t < 0.5 else (-0.6 if t < 1.1 else 0.0)
			car.in_throttle = _hold(car, a.v0)
		"trail":
			car.in_steer = 0.32
			car.in_throttle = 0.0
			car.in_brake = 0.8
		"d_skill":
			car.in_handbrake = 1.0 if t < 0.3 else 0.0
			car.in_throttle = 0.3 if t < 0.6 else 0.8
			car.in_steer = 0.75 if t < 0.6 else clampf(0.25 + 0.05 * (s + 30.0), -1.0, 1.0)
		"d_lift":
			if t < 0.35:
				car.in_throttle = 0.0
				car.in_steer = 1.0
			else:
				car.in_throttle = 1.0
				car.in_steer = clampf(0.25 + 0.05 * (s + 30.0), -1.0, 1.0)
		"d_long":
			car.in_handbrake = 1.0 if t < 0.3 else 0.0
			if t < 0.6:
				car.in_throttle = 0.4
				car.in_steer = 0.8
			else:
				car.in_throttle = clampf(0.75 + 0.03 * (35.0 - absf(s)), 0.3, 1.0)
				car.in_steer = clampf(0.25 + 0.05 * (s + 35.0), -1.0, 1.0)
		"d_switch":
			car.in_handbrake = 1.0 if t < 0.3 else 0.0
			if t < 0.6:
				car.in_throttle = 0.4
				car.in_steer = 0.8
			elif t < 3.0:
				car.in_throttle = clampf(0.75 + 0.03 * (35.0 - absf(s)), 0.3, 1.0)
				car.in_steer = clampf(0.25 + 0.05 * (s + 35.0), -1.0, 1.0)
			elif t < 3.45:
				car.in_throttle = 0.35
				car.in_steer = -1.0
			else:
				car.in_throttle = clampf(0.75 + 0.03 * (35.0 - absf(s)), 0.3, 1.0)
				car.in_steer = -clampf(0.25 + 0.05 * (-s + 35.0), -1.0, 1.0)
		"d_yank":
			car.in_steer = 1.0
			car.in_handbrake = 1.0 if t < 1.0 else 0.0
			car.in_throttle = 1.0
		"straight", "launch":
			car.in_steer = 0.0
			car.in_throttle = 1.0
			var kmh: float = car.speed * 3.6
			var d: float = car.global_position.distance_to(a.p0)
			m.vmax = maxf(m.get("vmax", 0.0), kmh)
			for k in [[100.0, "t100"], [160.0, "t160"]]:
				if not m.has(k[1]) and kmh >= k[0]:
					m[k[1]] = t
			for k in [[400.0, "d400"], [1500.0, "d1500"], [3000.0, "d3000"]]:
				if not m.has(k[1]) and d >= k[0]:
					m[k[1]] = t
			# flat out on a long straight: stop once the speed has stopped climbing
			if sc == "straight" and fmod(t, 2.0) < dt:
				if m.has("d1500") and kmh - float(a.get("v_mark", 0.0)) < 0.08:
					return true
				a.v_mark = kmh
	if sc.begins_with("r_"):
		match sc:
			"r_bend":
				car.in_steer = 0.5
				car.in_throttle = _hold(car, a.v0)
				if t > 0.8:
					a.acc[0] += sa
					a.acc[1] += 1
			"r_exit":
				car.in_steer = 0.6
				car.in_throttle = _hold(car, a.v0) if t < 0.5 else 1.0
				if t < 0.5:
					m.v_in = car.speed
			"r_flick":
				car.in_steer = 0.7 if t < 0.6 else (-0.7 if t < 1.3 else -0.35)
				car.in_throttle = _hold(car, a.v0)
				if t > 2.4:
					m.late = maxf(float(m.get("late", 0.0)), sa)
			"r_brake":
				car.in_steer = 0.1
				car.in_throttle = 0.0
				car.in_brake = 1.0
			"r_rl0", "r_rl1", "r_rl2", "r_rl3", "r_rl4", "r_rl5":
				# up to 100 km/h and held there (a quick stage pace that every class reaches, so it's
				# the chassis that's tested, not the power), steering only to keep straight down the
				# line (heading, its rate and the distance off it, like a driver holding a straight)
				car.in_throttle = _hold(car, 27.8)
				var yaw := wrapf(_yaw(car) - a.yaw0, -PI, PI)
				var lat: float = car.global_position.x - ROUGH_X - _lane(sc)
				car.in_steer = clampf(-1.8 * yaw - 0.35 * car.angular_velocity.y - 0.05 * lat, -1.0, 1.0)
				if t > 0.5:
					a.rs[0] += sa
					a.rs[1] += pow(rad_to_deg(car.angular_velocity.y), 2)
					a.rs[2] += lat * lat
					a.rs[3] += 1
					a.lat_max = maxf(float(a.get("lat_max", 0.0)), absf(lat))
			"r_rbend":
				car.in_steer = 0.35
				car.in_throttle = _hold(car, a.v0)
				if t > 0.8:
					a.acc[0] += sa
					a.acc[1] += 1
		# how the car rides: wheels on the ground, bump stops hit, all four off the ground, body roll
		a.n += 1
		var on := 0
		for w in car.wheels:
			if w.contact:
				on += 1
				if w.comp > w.travel * 0.92:
					a.bottom += 1
		a.contact += on
		if on == 0:
			a.air += 1
		a.roll = maxf(a.roll, rad_to_deg(absf(asin(clampf(car.global_transform.basis.x.y, -1.0, 1.0)))))
		if car.global_transform.basis.y.y < 0.3:
			m.spun = true   # on its side or roof
		if sc.begins_with("r_rl"):
			m.d = absf(car.global_position.z - a.p0.z)
	if sc.begins_with("d_") and t > 1.2:
		a.hold.append(sa)
	if sc.begins_with("d_"):
		# drift points the way the drift events count them (drift_mode.gd)
		var kmh2: float = car.speed_abs * 3.6
		if car.grounded >= 3 and sa > 12.0 and sa < 80.0 and kmh2 > 30.0:
			var af := clampf((sa - 12.0) / 23.0, 0.0, 1.0) + clampf((sa - 35.0) / 40.0, 0.0, 0.25)
			m.pts = float(m.get("pts", 0.0)) + 250.0 * af * (kmh2 / 100.0) * dt
	return t >= dur or m.spun


func _finish(a: Dictionary) -> void:
	var car = a.car
	var m: Dictionary = a.m
	var sc: String = a.job[3]
	m.turn = rad_to_deg(absf(wrapf(_yaw(car) - a.yaw0, -PI, PI)))
	m.v1 = car.speed
	m.yr = rad_to_deg(absf(car.angular_velocity.y))
	if a.acc[1] > 0:
		m.mslip = a.acc[0] / a.acc[1]
	if sc == "lift":
		m.lmax = a.lift_max
	if sc == "exit" or sc == "r_exit":
		m.dv = car.speed - float(m.get("v_in", a.v0))
	if sc.begins_with("r_") and a.n > 0:
		m.contact = float(a.contact) / (4.0 * a.n)
		m.bottom = float(a.bottom) / float(a.n)
		m.air = float(a.air) / float(a.n)
		m.roll = a.roll
	if sc.begins_with("r_rl") and a.rs[3] > 0:
		m.slip_mean = a.rs[0] / a.rs[3]               # degrees sideways, on average
		m.yr_rms = sqrt(a.rs[1] / a.rs[3])            # degrees a second of yaw, rms
		m.lat_rms = sqrt(a.rs[2] / a.rs[3])           # metres off the line, rms
		m.lat_max = float(a.get("lat_max", 0.0))
	if sc.begins_with("d_"):
		var band := 0
		for v in a.hold:
			if v > 15.0 and v < 50.0:
				band += 1
		m.band = float(band) / maxf(1.0, a.hold.size())
	var key: String = a.job[0]
	if not out.has(key):
		out[key] = {}
	out[key][sc] = m
