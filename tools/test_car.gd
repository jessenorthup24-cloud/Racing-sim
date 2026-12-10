extends SceneTree
# Straight-line test on a flat plane: godot --headless -s res://tools/test_car.gd  (CAR=id)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var log_t := 0.0
var phase := 0

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CAR")
	var base: Dictionary = cars[0]
	for c in cars:
		if c.id == want:
			base = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(400, 1, 4000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 1900)
	car.steer_assist = false
	print("CAR ", base.name, " ", base.type, " ", base.drive, " mass ", base.mass, " kW ", base.power_kw, " PI ", base.pi, " gears ", base.gears, " fd ", base.final_drive, " red ", base.redline)
	physics_frame.connect(_tick)

func _tick() -> void:
	var dt := 1.0 / 120.0
	t += dt
	if phase == 0:
		car.in_throttle = 1.0
		car.in_brake = 0.0
		if t > 18.0:
			phase = 1
			print("--- braking at ", snappedf(car.speed * 3.6, 0.1))
	elif phase == 1:
		car.in_throttle = 0.0
		car.in_brake = 1.0
		if car.speed < 0.5:
			print("stopped at t ", snappedf(t, 0.01))
			phase = 2
			t = 0.0
	elif phase == 2:
		car.in_throttle = 0.6
		car.in_steer = 1.0
		car.in_brake = 0.0
		if t > 12.0:
			quit()
	log_t += dt
	if log_t >= 1.0:
		log_t = 0.0
		var w0 = car.wheels[0]
		var w2 = car.wheels[2]
		print("   TE %d  dRL %d dRR %d bRL %d  omL %.1f omR %.1f lim %.2f shift %.2f" % [car.dbg_te, car.wheels[2].drive_t, car.wheels[3].drive_t, car.wheels[2].brake_t, car.wheels[2].omega, car.wheels[3].omega, car.limiter, car.shift_timer])
		print("t %5.1f v %6.1f km/h gear %d rpm %5d thrEff %.2f  FZ f %5d r %5d  kap f %.2f r %.2f  fx f %5d r %5d  om r %.1f  latg %.2f  y %.2f ground %d tc %s" % [t, car.speed * 3.6, car.gear, car.rpm, car.throttle_eff, w0.fz, w2.fz, w0.kappa, w2.kappa, w0.fx, w2.fx, w2.omega, car.lat_g, car.global_position.y, car.grounded, car.tc_active])
