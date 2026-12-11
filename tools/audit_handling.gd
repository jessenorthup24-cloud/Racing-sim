extends SceneTree
# Handling audit (polish pass, build 27): drives a spread of cars through the same tests on a flat
# plane and prints one line per test, so changes to the physics can be compared car by car.
#   accel  full throttle from a stop: 0-100, 0-200, quarter mile, top speed, gear changes
#   brake  full brakes from 100 km/h: distance, how far the nose wanders
#   circle full lock held at 70 km/h: cornering g, rear slide angle, spin
#   step   half lock at 120 km/h: time to settle into the turn
#   flick  left-right flick at 110 km/h with a little throttle: slide, roll, spin
#   slalom four quick changes of direction at 90 km/h
#   wall   a barrier hit at 8, 20 and 40 degrees at 100 km/h (TESTS=wall,wall,wall)
#   godot --headless --path . -s res://tools/audit_handling.gd  (CARS=id,id  TESTS=accel,brake)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var dt := 1.0 / 120.0
var phase := 0
var test_i := 0
var car_i := 0
var ids: Array = []
var tests: Array = ["accel", "brake", "circle", "step", "flick", "slalom"]
var by := {}
var m := {}
var yaw0 := 0.0
var p0 := Vector3.ZERO
var wall: StaticBody3D
var wall_ang := [8.0, 20.0, 40.0]
var wall_i := 0


func _init() -> void:
	dt = 1.0 / float(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var want := OS.get_environment("CARS")
	if want != "":
		ids = Array(want.split(","))
	else:
		# two of each type: the slowest and the fastest by rating
		var types := {}
		for id in by:
			var c: Dictionary = by[id]
			if not types.has(c.type):
				types[c.type] = []
			types[c.type].append(c)
		for ty in types:
			var a: Array = types[ty]
			a.sort_custom(func(x, y): return x.pi < y.pi)
			ids.append(a[0].id)
			if a.size() > 1:
				ids.append(a[-1].id)
	if OS.get_environment("TESTS") != "":
		tests = Array(OS.get_environment("TESTS").split(","))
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
	var base: Dictionary = by[ids[car_i]]
	car = CarScript.new()
	car.setup(Perf.build(base, {}), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 4300)
	car.steer_assist = true
	car.tc_on = OS.get_environment("NOTC") == ""
	car.abs_on = true
	car.auto_gears = true
	phase = 0
	t = 0.0
	m = {"slip": 0.0, "lat": 0.0, "roll": 0.0, "lift": 0, "shifts": 0, "down": 0, "last_gear": 1, "t100": -1.0, "t200": -1.0, "tq": -1.0, "vq": 0.0, "vmax": 0.0, "yawr": []}


func _yaw() -> float:
	var f: Vector3 = -car.global_transform.basis.z
	return atan2(-f.x, -f.z)


func _slip() -> float:
	var lv: Vector3 = car.linear_velocity
	if lv.length() < 3.0:
		return 0.0
	var fwd: Vector3 = -car.global_transform.basis.z
	return rad_to_deg(acos(clampf(fwd.dot(lv.normalized()), -1.0, 1.0)))


func _hold(v_kmh: float) -> void:
	# cruise to a speed before the manoeuvre
	var err: float = v_kmh / 3.6 - car.speed
	car.in_throttle = clampf(err * 0.6 + 0.25, 0.0, 1.0)
	car.in_brake = clampf(-err * 0.3, 0.0, 1.0)
	car.in_steer = 0.0


func _sample() -> void:
	m.slip = maxf(m.slip, _slip())
	m.lat = maxf(m.lat, absf(car.lat_g))
	var up: Vector3 = car.global_transform.basis.y
	var roll := rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
	m.roll = maxf(m.roll, roll)
	var off := 0
	for w in car.wheels:
		if not w.contact:
			off += 1
	m.lift = maxi(m.lift, off)


func _tick() -> void:
	t += dt
	var test: String = tests[test_i]
	var nm: String = "%s [%s %s %d]" % [by[ids[car_i]].name.substr(0, 22), by[ids[car_i]].cls, by[ids[car_i]].type, by[ids[car_i]].pi]
	var line := ""
	match test:
		"accel":
			car.in_throttle = 1.0 if t > 0.3 else 0.0
			car.in_brake = 0.0
			car.in_steer = 0.0
			var kmh: float = car.speed * 3.6
			if car.gear != m.last_gear:
				if car.gear > m.last_gear:
					m.shifts += 1
				else:
					m.down += 1
				m.last_gear = car.gear
			if m.t100 < 0 and kmh >= 100.0:
				m.t100 = t - 0.3
			if m.t200 < 0 and kmh >= 200.0:
				m.t200 = t - 0.3
			var d: float = car.global_position.distance_to(Vector3(0, 0, 4300))
			if m.tq < 0 and d >= 402.3:
				m.tq = t - 0.3
				m.vq = kmh
			m.vmax = maxf(m.vmax, kmh)
			m.slip = maxf(m.slip, _slip())
			if OS.get_environment("TRACE") != "" and t < 4.0 and int(round(t / dt)) % 6 == 0:
				var ws := []
				for w in car.wheels:
					ws.append("%s k%.2f fz%d fx%d" % [w.name.substr(6), w.kappa, w.fz, w.fx])
				print("  t %.2f kmh %d gear %d slip %.1f yaw %.3f tc %.2f | %s" % [t, kmh, car.gear, _slip(), car.angular_velocity.y, car.tc_cut, " ".join(ws)])
			if t > 45.0 or d > 3000.0:
				line = "accel  0-100 %5.2f s  0-200 %5.2f s  1/4 mi %5.2f s @ %3d  top %3d km/h  shifts %d down %d  wander %.1f deg" % [m.t100, m.t200, m.tq, m.vq, m.vmax, m.shifts, m.down, m.slip]
		"brake":
			if phase == 0:
				_hold(100.0)
				if car.speed * 3.6 >= 99.5 and t > 2.0:
					phase = 1
					t = 0.0
					p0 = car.global_position
					yaw0 = _yaw()
			else:
				car.in_throttle = 0.0
				car.in_brake = 1.0
				car.in_steer = 0.0
				_sample()
				if OS.get_environment("TRACE") != "" and int(round(t / dt)) % 6 == 0:
					var ws := []
					for w in car.wheels:
						ws.append("%s k%.2f fz%d fx%d abs%.2f" % [w.name.substr(6), w.kappa, w.fz, w.fx, w.abs_cut])
					print("  t %.2f kmh %d yaw %.3f turned %.2f | %s" % [t, car.speed * 3.6, car.angular_velocity.y, rad_to_deg(wrapf(_yaw() - yaw0, -PI, PI)), " ".join(ws)])
				if car.speed < 0.3 or t > 12.0:
					line = "brake  100-0 %5.1f m in %.2f s  nose turned %.1f deg  slide %.1f" % [p0.distance_to(car.global_position), t, rad_to_deg(absf(wrapf(_yaw() - yaw0, -PI, PI))), m.slip]
		"circle":
			if phase == 0:
				_hold(70.0)
				if absf(car.speed * 3.6 - 70.0) < 1.0 and t > 3.0:
					phase = 1
					t = 0.0
			else:
				var err: float = 70.0 / 3.6 - car.speed
				car.in_throttle = clampf(err * 0.5 + 0.3, 0.0, 1.0)
				car.in_brake = 0.0
				car.in_steer = 1.0
				if t > 2.0:
					_sample()
				if t > 6.0:
					line = "circle 70 km/h full lock: %.2f g  slide %.1f deg  speed %3d km/h%s" % [m.lat, m.slip, car.speed * 3.6, "  SPUN" if m.slip > 35.0 else ""]
		"step":
			if phase == 0:
				_hold(120.0)
				if absf(car.speed * 3.6 - 120.0) < 1.0 and t > 3.0:
					phase = 1
					t = 0.0
			else:
				car.in_throttle = 0.45
				car.in_brake = 0.0
				car.in_steer = 0.5
				var yr: float = car.angular_velocity.y
				m.yawr.append([t, absf(yr)])
				if OS.get_environment("TRACE") != "" and int(round(t / dt)) % 6 == 0:
					var ws := []
					for w in car.wheels:
						ws.append("%s a%.1f fz%d fy%d k%.2f" % [w.name.substr(6), rad_to_deg(w.alpha), w.fz, w.fy, w.kappa])
					print("  t %.2f yaw %.3f kmh %d steer %.3f beta %.1f lat %.2f | %s" % [t, yr, car.speed * 3.6, car.steer_angle, rad_to_deg(car.drift_beta), car.lat_g, " ".join(ws)])
				_sample()
				if t > 3.0:
					var fin: float = m.yawr[-1][1]
					var t63 := -1.0
					var peak := 0.0
					for s in m.yawr:
						peak = maxf(peak, s[1])
						if t63 < 0 and s[1] >= fin * 0.63:
							t63 = s[0]
					line = "step   120 km/h half lock: turn-in %.2f s  overshoot %3d%%  %.2f g  slide %.1f" % [t63, int((peak / maxf(fin, 0.01) - 1.0) * 100.0), m.lat, m.slip]
		"flick":
			if phase == 0:
				_hold(110.0)
				if absf(car.speed * 3.6 - 110.0) < 1.0 and t > 3.0:
					phase = 1
					t = 0.0
			else:
				car.in_throttle = 0.3
				car.in_brake = 0.0
				car.in_steer = 1.0 if t < 0.6 else (-1.0 if t < 1.2 else 0.0)
				_sample()
				if t > 3.5:
					var settled := _slip() < 8.0
					line = "flick  110 km/h: slide %.1f deg  roll %.1f deg  wheels up %d  %s%s" % [m.slip, m.roll, m.lift, "settled" if settled else "STILL SLIDING", "  SPUN" if m.slip > 40.0 else ""]
		"wall":
			# a barrier like the track's (friction 0.6) on the car's left, hit at an angle at 100 km/h
			if phase == 0:
				_hold(100.0)
				if absf(car.speed * 3.6 - 100.0) < 1.0 and t > 3.0:
					phase = 1
					t = 0.0
					var a: float = deg_to_rad(wall_ang[wall_i])
					var fwd: Vector3 = -car.global_transform.basis.z
					var lft: Vector3 = -car.global_transform.basis.x
					var c: Vector3 = car.global_position + fwd * 6.0 + lft * 1.4
					# wall direction: car heading rotated away by the angle, so the car drives into it
					var wd: Vector3 = fwd.rotated(Vector3.UP, -a)
					if wall:
						wall.queue_free()
					wall = StaticBody3D.new()
					wall.collision_layer = 1
					var pm := PhysicsMaterial.new()
					pm.friction = 0.6
					pm.bounce = 0.1
					wall.physics_material_override = pm
					var cs := CollisionShape3D.new()
					var bx := BoxShape3D.new()
					bx.size = Vector3(0.6, 1.2, 200.0)
					cs.shape = bx
					wall.add_child(cs)
					root.add_child(wall)
					wall.global_transform = Transform3D(Basis.looking_at(wd, Vector3.UP), c + wd * 90.0 + Vector3.UP * 0.6)
					yaw0 = _yaw()
					m.v_in = car.speed_abs
					m.vmin = 999.0
					m.yv = 0.0
			else:
				car.in_throttle = 0.5
				car.in_brake = 0.0
				car.in_steer = 0.0
				_sample()
				m.vmin = minf(m.vmin, car.speed_abs)
				m.yv = maxf(m.yv, car.linear_velocity.y)
				if t > 2.5:
					line = "wall   %2d deg at 100: lowest %3d km/h, after %3d km/h, nose turned %5.1f deg, roll %.1f, lift %.1f m/s%s" % [int(wall_ang[wall_i]), m.vmin * 3.6, car.speed_abs * 3.6, rad_to_deg(wrapf(_yaw() - yaw0, -PI, PI)), m.roll, m.yv, "  SPUN" if m.slip > 40.0 else ""]
					wall_i = (wall_i + 1) % wall_ang.size()
		"slalom":
			if phase == 0:
				_hold(90.0)
				if absf(car.speed * 3.6 - 90.0) < 1.0 and t > 3.0:
					phase = 1
					t = 0.0
			else:
				car.in_throttle = 0.4
				car.in_brake = 0.0
				var k := int(t / 0.7)
				car.in_steer = 0.0 if k >= 4 else (0.8 if k % 2 == 0 else -0.8)
				_sample()
				if t > 4.5:
					line = "slalom 90 km/h: slide %.1f deg  roll %.1f  %.2f g  wheels up %d%s" % [m.slip, m.roll, m.lat, m.lift, "  SPUN" if m.slip > 40.0 else ""]
	if line != "":
		print("%-46s %s" % [nm, line])
		test_i += 1
		if test_i >= tests.size():
			test_i = 0
			car_i += 1
			if car_i >= ids.size():
				quit()
				return
		_spawn()
