extends SceneTree
# Handling check on a flat plane: brake-and-turn, lift-off in a bend, and a flick to see whether
# a car stays catchable.  godot --headless -s res://tools/test_handling.gd  (CARS=id,id,..)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var phase := 0
var test_i := 0
var car_i := 0
var ids: Array = []
var by := {}
var yaw0 := 0.0
var max_slip := 0.0
var max_lat := 0.0
var v0 := 0.0
var ground: StaticBody3D
const TESTS := ["trail", "full", "lift", "flick"]
const SPEED := 30.0   # m/s, about 108 km/h


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var want := OS.get_environment("CARS")
	ids = want.split(",") if want != "" else ["Car_256", "Car_067", "RaceCar_046", "RaceCar_002"]
	ground = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(4000, 1, 4000)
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
	var tn := {"ride": float(OS.get_environment("RIDE"))} if OS.get_environment("RIDE") != "" else {}
	car.setup(Perf.build(base, {}, tn), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 1900)
	car.steer_assist = true
	phase = 0
	t = 0.0


func _yaw() -> float:
	var f: Vector3 = -car.global_transform.basis.z
	return atan2(-f.x, -f.z)


func _tick() -> void:
	var dt := 1.0 / 60.0
	t += dt
	var test: String = TESTS[test_i]
	if phase == 0:
		car.in_throttle = 1.0 if car.speed < SPEED else 0.3
		car.in_brake = 0.0
		car.in_steer = 0.0
		if car.speed >= SPEED or t > 25.0:
			phase = 1
			t = 0.0
			yaw0 = _yaw()
			v0 = car.speed
			max_slip = 0.0
			max_lat = 0.0
		return
	# phase 1: the manoeuvre, 2.5 s
	match test:
		"trail":
			car.in_throttle = 0.0
			car.in_brake = 0.6
			car.in_steer = 0.7
		"full":
			car.in_throttle = 0.0
			car.in_brake = 1.0
			car.in_steer = 1.0
		"lift":
			car.in_throttle = 0.0 if t > 0.8 else 0.5
			car.in_brake = 0.0
			car.in_steer = 0.8
		"flick":
			car.in_throttle = 0.3
			car.in_brake = 0.0
			car.in_steer = 1.0 if t < 0.6 else (-1.0 if t < 1.2 else 0.0)
	var lv: Vector3 = car.linear_velocity
	if lv.length() > 3.0:
		var fwd: Vector3 = -car.global_transform.basis.z
		var slip := rad_to_deg(acos(clampf(fwd.dot(lv.normalized()), -1.0, 1.0)))
		max_slip = maxf(max_slip, slip)
	max_lat = maxf(max_lat, absf(car.lat_g))
	if OS.get_environment("HDEBUG") != "" and int(t * 60) % 15 == 0:
		var parts := []
		for w in car.wheels:
			parts.append("k%.2f a%.1f fz%d" % [w.kappa, rad_to_deg(w.alpha), w.fz])
		print("  t%.2f v%d beta? ", t, car.speed * 3.6, " | ".join(parts))
	if t > 2.5:
		var turned := rad_to_deg(absf(wrapf(_yaw() - yaw0, -PI, PI)))
		print("%-28s %-6s turned %5.1f deg  slip max %5.1f deg  lat %.2f g  speed %3d -> %3d km/h%s" % [by[ids[car_i]].name, test, turned, max_slip, max_lat, v0 * 3.6, car.speed * 3.6, "  SPUN" if max_slip > 35.0 else ""])
		test_i += 1
		if test_i >= TESTS.size():
			test_i = 0
			car_i += 1
			if car_i >= ids.size():
				quit()
				return
		_spawn()
