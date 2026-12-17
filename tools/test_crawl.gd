extends SceneTree
# Crawler check: godot --headless -s res://tools/test_crawl.gd  CAR=id  SLOPE=deg (0 = rock field)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var log_t := 0.0
var max_h := 0.0
var min_up := 1.0
var slope := 0.0

func _box(size: Vector3, xf: Transform3D, surface := 0) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	sb.add_child(cs)
	sb.transform = xf
	sb.set_meta("surface", surface)
	root.add_child(sb)

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CAR")
	var base: Dictionary = cars[0]
	for c in cars:
		if c.id == want:
			base = c
	slope = float(OS.get_environment("SLOPE"))
	var surf := int(OS.get_environment("SURF")) if OS.get_environment("SURF") != "" else 0
	_box(Vector3(600, 1, 1200), Transform3D(Basis(), Vector3(0, -0.5, -300)), surf)
	if slope > 0.0:
		# ramp starts at z = -20 and climbs towards -z
		var a := deg_to_rad(slope)
		var L := 80.0
		var basis := Basis(Vector3.RIGHT, a)
		var c := Vector3(0, sin(a) * L * 0.5 - 0.5 * cos(a), -20.0 - cos(a) * L * 0.5 - 0.5 * sin(a))
		_box(Vector3(20, 1, L), Transform3D(basis, c), surf)
		var top := Vector3(0, sin(a) * L - 0.5, -20.0 - cos(a) * L - 100.0)
		_box(Vector3(60, 1, 200), Transform3D(Basis(), top), surf)
	else:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in 140:
			var s := Vector3(rng.randf_range(0.5, 1.6), rng.randf_range(0.2, 0.7), rng.randf_range(0.5, 1.6))
			var p := Vector3(rng.randf_range(-6, 6), s.y * 0.3, -rng.randf_range(15, 120))
			_box(s, Transform3D(Basis(Vector3.UP, rng.randf() * 3.0).rotated(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)), p), surf)
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.4, 0)
	car.steer_assist = false
	print("CAR ", base.id, " wheels ", car.wheels.size(), " mass ", base.mass, " slope ", slope, " surf ", surf)
	physics_frame.connect(_tick)

func _tick() -> void:
	var dt := 1.0 / 120.0
	t += dt
	car.in_throttle = 1.0 if slope > 0.0 else 0.55
	car.in_brake = 0.0
	car.in_steer = 0.0
	max_h = maxf(max_h, car.global_position.y)
	min_up = minf(min_up, car.global_transform.basis.y.y)
	if OS.get_environment("CLOG") != "" and car.global_transform.basis.y.y < 0.5 and log_t > 0.25:
		print("  tilt t %.2f z %.1f v %.1f up %.2f fwd.y %.2f" % [t, car.global_position.z, car.speed * 3.6, car.global_transform.basis.y.y, car.global_transform.basis.z.y])
	log_t += dt
	if log_t >= 2.0:
		log_t = 0.0
		if OS.get_environment("WLOG") != "":
			for w in car.wheels:
				print("     %s front %s fz %d stat %d kap %.2f om %.1f dt %d fx %d c %s comp %.2f" % [w.name, w.front, w.fz, w.fz_static, w.kappa, w.omega, w.drive_t, w.fx, w.contact, w.comp])
			print("     tc %.2f thr %.2f" % [car.tc_cut, car.throttle_eff])
		print("  t %.0f  z %.1f  y %.1f  v %.1f km/h  gear %d  rpm %d  grounded %d  up %.2f" % [t, car.global_position.z, car.global_position.y, car.speed * 3.6, car.gear, car.rpm, car.grounded, car.global_transform.basis.y.y])
	if t > float(OS.get_environment("TLEN") if OS.get_environment("TLEN") != "" else "20"):
		print("RESULT max_h %.1f  min_up %.2f  final_z %.1f  flipped %s" % [max_h, min_up, car.global_position.z, str(min_up < 0.2)])
		quit()
