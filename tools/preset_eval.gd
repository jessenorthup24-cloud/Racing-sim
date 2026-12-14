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
}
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
	for i in SLOTS:
		agents.append(null)
	physics_frame.connect(_tick)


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
	car.setup(Perf.build(base, {}, j[2]), _model(base.file))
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
	agents[i] = {"car": car, "job": j, "t": -SETTLE, "v0": v0, "m": {"spun": false, "max": 0.0}, "acc": [0.0, 0], "p0": Vector3.ZERO, "yaw0": 0.0, "hold": [], "lift_max": 0.0}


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
	if sc == "exit":
		m.dv = car.speed - float(m.get("v_in", a.v0))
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
