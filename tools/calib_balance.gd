extends SceneTree
# Front grip balance (update 59): most road cars run out of front grip well before the rear in a
# bend (the tyres at the front slide while the rear still has a third of its grip left), so the
# car pushes wide. For each car this tries a little more front grip and keeps the most it can
# take without the car getting looser than it was: steady bends on part and full throttle and a
# lift in the bend must not slide much more than stock. Prints one BAL line per car.
#   godot --headless --fixed-fps 120 --path . -s res://tools/calib_balance.gd  (CARS=id,id  SHARD=k/n)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var TRIMS: Array = [1.0, 1.02, 1.04, 1.06, 1.08]
var cg_mode := OS.get_environment("CGMODE") != ""
# scenario: [speed km/h, throttle mode]: cruise holds the speed, 0 lifts, 1 is full throttle
const SCEN := [[70.0, "cruise"], [110.0, "cruise"], [70.0, "lift"], [70.0, "full"]]
var dt := 1.0 / 120.0
var by := {}
var ids: Array = []
var car
var ci := 0
var ti := 0
var si := 0
var t := 0.0
var btn := 0.0
var acc := {}
var res := {}   # trim -> [ {lat, beta, bmax, amax} per scenario ]


func _init() -> void:
	if OS.get_environment("CGMODE") != "":
		TRIMS = [1.0, 1.06, 1.10]
	dt = 1.0 / float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	if OS.get_environment("CARS") != "":
		ids = Array(OS.get_environment("CARS").split(","))
	else:
		ids = by.keys()
		ids.sort()
	var sh := OS.get_environment("SHARD")
	if sh != "":
		var k := int(sh.split("/")[0])
		var n := int(sh.split("/")[1])
		var keep := []
		for i in ids.size():
			if i % n == k:
				keep.append(ids[i])
		ids = keep
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(9000, 1, 9000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	_spawn()
	physics_frame.connect(_tick)


func _spawn() -> void:
	if car:
		car.free()
	var base: Dictionary = by[ids[ci]]
	var spec := Perf.build(base, {})
	if not cg_mode:
		spec.grip_f = float(spec.get("grip_f", 1.0)) * float(TRIMS[ti])
	car = CarScript.new()
	if cg_mode:
		car.CORNER_GRIP = float(TRIMS[ti]) - 1.0
	car.setup(spec, load("res://assets/cars/" + base.file))
	root.add_child(car)
	var v: float = SCEN[si][0] / 3.6
	car.global_position = Vector3(0, 0.05, 4000)
	car.linear_velocity = -car.global_transform.basis.z * v
	for w in car.wheels:
		w.omega = v / w.radius
	car.steer_assist = true
	car.tc_on = true
	car.abs_on = true
	car.auto_gears = true
	t = 0.0
	btn = 0.0
	acc = {"lat": 0.0, "n": 0, "beta": 0.0, "bmax": 0.0}


func _tick() -> void:
	t += dt
	var v: float = SCEN[si][0]
	var mode: String = SCEN[si][1]
	var err: float = v / 3.6 - car.speed
	var cruise_thr := clampf(err * 0.6 + 0.3, 0.0, 1.0)
	const T0 := 2.0
	if t < T0:
		car.in_throttle = cruise_thr
		car.in_brake = clampf(-err * 0.3, 0.0, 1.0)
		car.in_steer = 0.0
		return
	btn = move_toward(btn, 1.0, dt * (2.6 + 3.2 * absf(btn)))
	car.in_steer = btn
	car.in_brake = 0.0
	match mode:
		"cruise":
			car.in_throttle = cruise_thr
			car.in_brake = clampf(-err * 0.3, 0.0, 1.0)
		"lift":
			car.in_throttle = 0.0
		"full":
			car.in_throttle = 1.0
	var tt := t - T0
	var lv: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	var beta := rad_to_deg(atan2(absf(lv.x), maxf(absf(lv.z), 1.0)))
	acc.bmax = maxf(acc.bmax, beta)
	if tt > 1.4 and tt < 2.6:
		acc.lat += absf(car.lat_g)
		acc.beta += beta
		acc.n += 1
	if tt >= 2.6:
		var spec: Dictionary = car.spec
		var vv: float = car.speed
		var amax: float = spec.tire_mu * Perf.ARCADE_GRIP * (1.0 + 0.5 * 1.225 * spec.cl_a * vv * vv / (car.mass * 9.81))
		if not res.has(ti):
			res[ti] = []
		res[ti].append({"use": acc.lat / maxf(acc.n, 1) / amax, "beta": acc.beta / maxf(acc.n, 1), "bmax": acc.bmax})
		si += 1
		if si >= SCEN.size():
			si = 0
			ti += 1
			if ti >= TRIMS.size():
				_report()
				ti = 0
				res = {}
				ci += 1
				if ci >= ids.size():
					quit()
					return
		_spawn()


func _report() -> void:
	var b0: Array = res[0]
	var pick := 0
	for i in range(1, TRIMS.size()):
		var r: Array = res[i]
		var ok := true
		# steady bends: average slide no more than a degree over stock (or under 6.5 degrees)
		for s in [0, 1]:
			if r[s].beta > maxf(6.5, b0[s].beta + 1.0) or r[s].bmax > maxf(10.0, b0[s].bmax + 2.0):
				ok = false
		# a lift or full throttle in the bend: the peak slide no more than 2 degrees over stock
		for s in [2, 3]:
			if r[s].bmax > maxf(9.0, b0[s].bmax + 2.0):
				ok = false
		if not ok:
			break
		pick = i
	var c: Dictionary = by[ids[ci]]
	var line := "BAL %s %s %s %d %.2f |" % [ids[ci], c.cls, c.drive, int(c.pi), TRIMS[pick]]
	for i in TRIMS.size():
		var r: Array = res[i]
		line += " %.2f:%d/%d %.0f/%.0f/%.0f/%.0f" % [TRIMS[i], int(r[0].use * 100), int(r[1].use * 100), r[0].bmax, r[1].bmax, r[2].bmax, r[3].bmax]
	print(line)
