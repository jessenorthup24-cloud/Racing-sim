extends SceneTree
# Cornering audit (update 59): how much of a car's grip the player can use in a bend.
# For each car, tuning preset and speed: cruise straight, then hold the steer button the way the
# touch buttons build up (and the steering assist as the game sets it), keeping the speed with
# the throttle. Prints how fast the car turns in, the lateral g it settles at against the most its
# tyres can give, the turn radius, and front and rear slip.
#   godot --headless --path . -s res://tools/corner_audit.gd   (CARS=id,id PRESETS=0,1,2 SPEEDS=60,100 INPUT=1.0 BRAKE=1)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var dt := 1.0 / 120.0
var t := 0.0
var jobs: Array = []
var job_i := 0
var by := {}
var btn := 0.0
var m := {}
var input := 1.0
var brake_test := false


func _init() -> void:
	dt = 1.0 / float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var ids: Array = Array(OS.get_environment("CARS").split(",")) if OS.get_environment("CARS") != "" else ["Car_067", "Car_118", "Car_128", "Car_091", "RaceCar_034"]
	var presets: Array = Array(OS.get_environment("PRESETS").split(",")) if OS.get_environment("PRESETS") != "" else ["0"]
	var speeds: Array = Array(OS.get_environment("SPEEDS").split(",")) if OS.get_environment("SPEEDS") != "" else ["50", "80", "120"]
	input = float(OS.get_environment("INPUT")) if OS.get_environment("INPUT") != "" else 1.0
	brake_test = OS.get_environment("BRAKE") != ""
	for id in ids:
		for p in presets:
			for v in speeds:
				jobs.append([id, int(p), float(v)])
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
		car.queue_free()
	var j: Array = jobs[job_i]
	var base: Dictionary = by[j[0]]
	car = CarScript.new()
	car.setup(Perf.build(base, {}, Perf.preset_tune(base, j[1])), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 4000)
	car.steer_assist = OS.get_environment("NOASSIST") == ""
	car.is_player = true
	if OS.get_environment("OLD") != "":
		car.CORNER_GRIP = 0.0
	car.tc_on = true
	car.abs_on = true
	car.auto_gears = true
	if OS.get_environment("GF") != "":
		car.spec.grip_f = float(car.spec.get("grip_f", 1.0)) * float(OS.get_environment("GF"))
	if OS.get_environment("GR") != "":
		car.spec.grip_r = float(car.spec.get("grip_r", 1.0)) * float(OS.get_environment("GR"))
	t = 0.0
	btn = 0.0
	m = {"y90": -1.0, "lat": [], "af": [], "ar": [], "beta": [], "yawmax": 0.0, "v0": 0.0, "p0": Vector3.ZERO, "h0": 0.0, "steer": [], "yaws": []}


func _cruise(v: float) -> void:
	var err: float = v / 3.6 - car.speed
	car.in_throttle = clampf(err * 0.6 + 0.3, 0.0, 1.0)
	car.in_brake = clampf(-err * 0.3, 0.0, 1.0)


func _tick() -> void:
	t += dt
	var j: Array = jobs[job_i]
	var v: float = j[2]
	const T0 := 7.0
	if t < T0:
		_cruise(v)
		car.in_steer = 0.0
		return
	# the touch buttons: a hold builds up to the input over about a quarter second
	var rate := 2.6 + 3.2 * absf(btn)
	btn = move_toward(btn, input, dt * rate)
	car.in_steer = btn
	if brake_test:
		car.in_throttle = 0.0
		car.in_brake = 1.0 if t < T0 + 1.2 else 0.0
	elif OS.get_environment("THR") != "":
		car.in_throttle = float(OS.get_environment("THR"))
		car.in_brake = 0.0
	else:
		_cruise(v)
	var tt := t - T0
	if tt < dt * 1.5:
		m.v0 = car.speed
	var up: Vector3 = car.global_transform.basis.y
	var yaw: float = absf(car.angular_velocity.dot(up))
	m.yawmax = maxf(m.yawmax, yaw)
	var lv: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	var beta := rad_to_deg(atan2(absf(lv.x), maxf(-lv.z, 1.0)))
	var af := 0.0
	var ar := 0.0
	for w in car.wheels:
		if w.front:
			af += rad_to_deg(absf(w.alpha)) * 0.5
		else:
			ar += rad_to_deg(absf(w.alpha)) * 0.5
	var win: Array = [1.6, 3.0] if not brake_test else [0.4, 1.2]
	if tt > win[0] and tt < win[1]:
		m.lat.append(absf(car.lat_g))
		m.af.append(af)
		m.ar.append(ar)
		m.beta.append(beta)
		m.steer.append(rad_to_deg(absf(car.steer_angle)))
	m.yaws.append([tt, yaw])
	if tt >= win[1]:
		var base: Dictionary = by[j[0]]
		var spec: Dictionary = car.spec
		var vv: float = car.speed
		var amax: float = spec.tire_mu * Perf.ARCADE_GRIP * (1.0 + 0.5 * 1.225 * spec.cl_a * vv * vv / (car.mass * 9.81))
		var lat := _avg(m.lat)
		var radius := vv * vv / maxf(lat * 9.81, 0.01)
		var yfin := 0.0
		var nf := 0
		for e in m.yaws:
			if e[0] > win[0]:
				yfin += e[1]
				nf += 1
		yfin /= maxf(nf, 1)
		for e in m.yaws:
			if e[1] >= 0.9 * yfin:
				m.y90 = e[0]
				break
		print("CORNER %-22s %s %-4d %-7s v%3d  in %.2f  lat %.2fg of %.2fg (%3d%%)  R %5.1fm  slipF %4.1f slipR %4.1f beta %4.1f  steer %4.1f/%4.1f  y90 %.2fs  v_end %3d" % [
			base.name.substr(0, 22), base.cls, base.pi, Perf.PRESETS[j[1]].name, int(v), input, lat, amax, int(lat / amax * 100.0),
			radius, _avg(m.af), _avg(m.ar), _avg(m.beta), _avg(m.steer), spec.steer_lock, m.y90, int(vv * 3.6)])
		job_i += 1
		if job_i >= jobs.size():
			quit()
			return
		_spawn()


var _yg := 0.0
func _steady_yaw_guess() -> float:
	# 90% of the yaw rate the car settles at, learned from the run so far (peak seen)
	return m.yawmax * 0.999 if t - 7.0 > 1.2 else 1e9


func _avg(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for x in a:
		s += x
	return s / a.size()
