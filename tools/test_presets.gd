extends SceneTree
# Tuning preset check on a flat plane (build 15): for each preset, how far the car turns in a
# steady bend, how much it slides, its 0-100 km/h time and its speed after 20 s flat out.
# godot --headless -s res://tools/test_presets.gd  (CARS=id,id,..)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var phase := 0
var test_i := 0
var pre_i := 0
var car_i := 0
var ids: Array = []
var by := {}
var yaw0 := 0.0
var max_slip := 0.0
var slip_sum := 0.0
var n := 0
var t100 := -1.0
var t160 := -1.0
var t400 := -1.0
var p0 := Vector3.ZERO
var vmax := 0.0
var res := {}
const TESTS := ["bend", "power", "accel"]
const SPEED := 25.0


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var want := OS.get_environment("CARS")
	ids = want.split(",") if want != "" else ["Car_256", "Car_067", "RaceCar_046"]
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(6000, 1, 6000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	_spawn()
	physics_frame.connect(_tick)


func _spawn() -> void:
	if car:
		car.queue_free()
	var base: Dictionary = by[ids[car_i]]
	car = CarScript.new()
	car.setup(Perf.build(base, {}, Perf.preset_tune(base, pre_i)), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 2900)
	car.steer_assist = true
	phase = 0 if TESTS[test_i] != "accel" else 1
	t = 0.0
	max_slip = 0.0
	slip_sum = 0.0
	n = 0
	t100 = -1.0
	t160 = -1.0
	t400 = -1.0
	p0 = car.global_position
	vmax = 0.0
	yaw0 = _yaw()


func _yaw() -> float:
	var f: Vector3 = -car.global_transform.basis.z
	return atan2(-f.x, -f.z)


func _slip() -> float:
	var lv: Vector3 = car.linear_velocity
	if lv.length() < 3.0:
		return 0.0
	var fwd: Vector3 = -car.global_transform.basis.z
	return rad_to_deg(acos(clampf(fwd.dot(lv.normalized()), -1.0, 1.0)))


func _tick() -> void:
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	t += dt
	var test: String = TESTS[test_i]
	if phase == 0:
		car.in_throttle = 1.0 if car.speed < SPEED else 0.25
		car.in_brake = 0.0
		car.in_steer = 0.0
		if car.speed >= SPEED or t > 25.0:
			phase = 1
			t = 0.0
			yaw0 = _yaw()
		return
	var done := false
	match test:
		"bend":
			# steady bend: half steering, throttle to hold speed
			car.in_steer = 0.5
			car.in_throttle = 0.45 if car.speed < SPEED else 0.2
			if t > 0.5:
				slip_sum += _slip()
				n += 1
			done = t > 3.0
		"power":
			# full lock and full throttle from a rolling start: how much the rear steps out
			car.in_steer = 1.0
			car.in_throttle = 1.0
			done = t > 2.5
		"accel":
			car.in_steer = 0.0
			car.in_throttle = 1.0
			if OS.get_environment("ADEBUG") != "" and int(t * 120) % 60 == 0:
				print("  t%.1f v%d gear %s rpm %d thr %.2f slip %.2f" % [t, car.speed * 3.6, car.gear, car.rpm, car.in_throttle, car.slip_max])
			if t100 < 0.0 and car.speed * 3.6 >= 100.0:
				t100 = t
			if t160 < 0.0 and car.speed * 3.6 >= 160.0:
				t160 = t
			if t400 < 0.0 and car.global_position.distance_to(p0) >= 400.0:
				t400 = t
			vmax = maxf(vmax, car.speed * 3.6)
			done = t > 50.0
	max_slip = maxf(max_slip, _slip())
	if done:
		var key: String = ids[car_i]
		if not res.has(key):
			res[key] = {}
		if not res[key].has(pre_i):
			res[key][pre_i] = {}
		var r: Dictionary = res[key][pre_i]
		match test:
			"bend":
				r.turn = rad_to_deg(absf(wrapf(_yaw() - yaw0, -PI, PI)))
				r.bslip = slip_sum / maxf(1, n)
			"power":
				r.pslip = max_slip
			"accel":
				r.t100 = t100
				r.t160 = t160
				r.t400 = t400
				r.v20 = vmax
		test_i += 1
		if test_i >= TESTS.size():
			test_i = 0
			print("%-14s %-10s bend %5.1f deg  slip %4.1f  | power slide %5.1f deg | 0-100 %5.2f s 0-160 %5.2f s 400 m %5.2f s | top %3d km/h" % [key, Perf.PRESETS[pre_i].name, r.turn, r.bslip, r.pslip, r.t100, r.t160, r.t400, int(r.v20)])
			pre_i += 1
			if pre_i >= Perf.PRESETS.size():
				pre_i = 0
				car_i += 1
				if car_i >= ids.size():
					quit()
					return
		_spawn()
