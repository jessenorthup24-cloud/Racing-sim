extends SceneTree
# Step-steer test: accelerate to V km/h, then hold steer S with throttle to keep speed.
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var log_t := 0.0
var phase := 0
var vt := 60.0
var steer := 0.3
var acc := [0.0, 0.0, 0.0, 0.0]

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CAR")
	vt = float(OS.get_environment("V")) if OS.get_environment("V") != "" else 60.0
	steer = float(OS.get_environment("S")) if OS.get_environment("S") != "" else 0.3
	var base: Dictionary = cars[0]
	for c in cars:
		if c.id == want:
			base = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(4000, 1, 4000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.position = Vector3(0, 0.3, 0)
	car.steer_assist = OS.get_environment("ASSIST") != ""
	if OS.get_environment("GK") != "":
		car.assist_geo = float(OS.get_environment("GK"))
		car.assist_peak = float(OS.get_environment("PK"))
	print("CAR ", base.name, " ", base.type, " ", base.drive, " mass ", base.mass, " mu ", base.tire_mu, " wf ", base.weight_front, " cog ", base.cog_height)
	physics_frame.connect(_tick)

func _tick() -> void:
	var dt := 1.0 / 120.0
	t += dt
	var v: float = car.speed * 3.6
	if phase == 0:
		car.in_throttle = clampf((vt - v) * 0.2, 0.0, 1.0)
		car.in_brake = 0.0
		if v >= vt - 1.0:
			phase = 1
			t = 0.0
			print("--- steer ", steer)
	elif phase == 1:
		car.in_steer = steer
		car.in_throttle = clampf((vt - v) * 0.1 + 0.15, 0.0, 1.0)
		if t > 2.5:
			acc[0] += car.lat_g
			acc[1] += absf(rad_to_deg(car.wheels[0].alpha))
			acc[2] += car.speed * 3.6
			acc[3] += 1.0
		if t > 6.0:
			print("SUMMARY latg %.3f alphaF %.1f v %.1f" % [acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3]])
			quit()
	log_t += dt
	if log_t >= (0.25 if phase == 1 else 2.0):
		log_t = 0.0
		var lv: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
		var beta := rad_to_deg(atan2(lv.x, -lv.z))
		var yaw := rad_to_deg(car.angular_velocity.y)
		print("t %4.2f v %5.1f steerAng %5.1f yaw %6.1f deg/s beta %6.1f latg %.2f  aF %.1f aR %.1f  fyF %5d fyR %5d fzFL %5d fzFR %5d" % [t, v, rad_to_deg(car.steer_angle), yaw, beta, car.lat_g, rad_to_deg(car.wheels[0].alpha), rad_to_deg(car.wheels[2].alpha), car.wheels[0].fy, car.wheels[2].fy, car.wheels[0].fz, car.wheels[1].fz])
