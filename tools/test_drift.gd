extends SceneTree
## Drift check on a flat plane (build 19). At about 80 km/h: steer right and pull the handbrake for
## a moment, then hold the slide on the throttle while steering to keep about 25 degrees of angle,
## then straighten up and drive out. Reports the angle held, the speed kept, how long the exit
## takes and whether the car snaps the other way or spins.
## godot --headless --fixed-fps 60 --path . -s tools/test_drift.gd   (DRIFT_CARS=id,id  DRIFT_VERBOSE=1)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var by := {}
var cases := []
var ci := 0
var r := {}
var phase := ""
var verbose := OS.get_environment("DRIFT_VERBOSE") != ""
var fails := 0
var lines := []


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var ids := OS.get_environment("DRIFT_CARS")
	var cars := ids.split(",") if ids != "" else PackedStringArray(["Car_067", "RaceCar_002", "Car_256"])
	for id in cars:
		for preset in [0, 3]:
			cases.append([id, preset])
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(8000, 1, 8000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	_spawn()
	physics_frame.connect(_tick)


func _spawn() -> void:
	if car:
		car.queue_free()
	var base: Dictionary = by[cases[ci][0]]
	var tune := Perf.preset_tune(base, cases[ci][1]) if cases[ci][1] > 0 else {}
	car = CarScript.new()
	car.setup(Perf.build(base, {}, tune), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 3800)
	car.steer_assist = true
	car.stability_on = false
	car.tc_on = true
	car.abs_on = true
	car.drift_assist = OS.get_environment("DRIFT_OFF") == ""
	t = 0.0
	phase = "run"
	r = {"id": cases[ci][0], "preset": cases[ci][1], "hold": [], "spun": false, "snap": 0.0, "exit_t": -1.0}


## Signed slide angle in degrees: negative when the car slides in a right-hand drift.
func _slip() -> float:
	var vl: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	if vl.length() < 3.0:
		return 0.0
	return rad_to_deg(atan2(vl.x, maxf(-vl.z, 0.5)))


func _vh() -> float:
	var v: Vector3 = car.linear_velocity
	return atan2(-v.x, -v.z)


func _tick() -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	var s := _slip()
	match phase:
		"run":
			car.in_throttle = 1.0
			car.in_steer = 0.0
			if car.speed_abs >= 22.0 or t > 12.0:
				phase = "entry"
				r.v0 = car.speed_abs * 3.6
				t = 0.0
		"entry":
			car.in_steer = 0.75
			car.in_throttle = 0.3
			car.in_handbrake = 1.0 if t < 0.35 else 0.0
			if t >= 0.6:
				phase = "hold"
				t = 0.0
				r.h0 = _vh()
		"hold":
			# a driver catching and holding the slide: more lock when the angle drops, opposite lock
			# when it grows past the target
			car.in_handbrake = 0.0
			car.in_throttle = 0.85
			if OS.get_environment("DRIFT_POLICY") == "neutral":
				car.in_steer = 0.0   # hands off the wheel: the slide should hold steady, not spin
			else:
				car.in_steer = clampf(0.25 + 0.045 * (s + 25.0), -1.0, 1.0)
			r.hold.append(s)
			if t >= 3.0:
				phase = "exit"
				r.v1 = car.speed_abs * 3.6
				r.turn = rad_to_deg(absf(wrapf(_vh() - r.h0, -PI, PI)))
				t = 0.0
		"exit":
			car.in_throttle = 0.6
			car.in_steer = clampf(0.03 * s, -1.0, 1.0)  # straighten: steer with the slide
			if r.exit_t < 0.0 and absf(s) < 6.0:
				r.exit_t = t
			if r.exit_t >= 0.0:
				r.snap = maxf(r.snap, s)  # swinging past straight the other way (positive)
			if t >= 3.0:
				r.v2 = car.speed_abs * 3.6
				_finish()
				return
	if absf(s) > 80.0:
		r.spun = true
	if verbose and int(t * 60) % 15 == 0:
		print("  %s t=%.2f slip=%.1f v=%.1f steer=%.2f thr=%.2f tc=%.2f" % [phase, t, s, car.speed_abs * 3.6, car.in_steer, car.throttle_eff, car.tc_cut])


func _finish() -> void:
	var h: Array = r.hold
	var in_band := 0
	var avg := 0.0
	for v in h:
		avg += v
		if v < -10.0 and v > -45.0:
			in_band += 1
	avg /= maxf(1, h.size())
	var band := float(in_band) / maxf(1, h.size())
	var line := "DRIFT %s %s  angle %.0f deg (%.0f%% of the hold in 10-45)  speed %.0f -> %.0f -> %.0f km/h  path turned %.0f deg  exit %.2f s  snap %.0f deg  %s" % [
		r.id, "drift-tune" if r.preset == 3 else "stock", avg, band * 100.0, r.v0, r.v1, r.v2, r.turn, r.exit_t, r.snap, "SPUN" if r.spun else ""]
	print(line)
	lines.append(r.duplicate())
	lines[-1]["band"] = band
	ci += 1
	if ci >= cases.size():
		var ok := true
		for x in lines:
			if x.preset == 3:
				ok = ok and not x.spun and x.band > 0.6 and x.v1 > x.v0 * 0.85 and x.turn > 45.0 and x.exit_t >= 0.0 and x.exit_t < 1.5 and x.snap < 15.0
		print("DRIFT TESTS ", "OK" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	_spawn()
