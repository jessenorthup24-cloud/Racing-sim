extends SceneTree
## Drift feel (build 37, Jesse: swinging into drifts was too arcadey, a handbrake yank gave a
## perfect slide with no weight). On a flat plane at about 80 km/h, four ways in:
##   yank   - full lock, handbrake held, full throttle, no correction: should overdo it and spin
##            or wash out, not settle into a neat slide
##   skill  - a short handbrake pull, then throttle and steering to hold about 30 degrees: holds
##   lift   - no handbrake: a lift and a flick of lock, then power: a slide starts and holds
##   grip   - the same lock with no handbrake and steady throttle: stays a grip turn
## Also reports how fast the tail swings out (time to 20 degrees and the peak yaw rate), which
## the old assist snapped to in a fraction of a second.
## godot --headless --fixed-fps 60 --path . -s tools/test_drift_feel.gd   (FEEL_CARS=id,id  FEEL_VERBOSE=1)
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
const KINDS := ["yank", "skill", "lift", "grip"]
var car
var t := 0.0
var by := {}
var cases := []
var ci := 0
var r := {}
var phase := ""
var verbose := OS.get_environment("FEEL_VERBOSE") != ""
var rows := []


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var ids := OS.get_environment("FEEL_CARS")
	var cars := ids.split(",") if ids != "" else PackedStringArray(["Car_067", "Car_256"])
	for id in cars:
		for preset in [0, 3]:
			for k in KINDS:
				cases.append([id, preset, k])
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
	car.drift_assist = true
	t = 0.0
	phase = "run"
	r = {"id": cases[ci][0], "preset": cases[ci][1], "kind": cases[ci][2], "hold": [], "spun": false, "t20": -1.0, "yaw_pk": 0.0, "max": 0.0}


func _slip() -> float:
	var vl: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	if vl.length() < 3.0:
		return 0.0
	return rad_to_deg(atan2(vl.x, maxf(-vl.z, 0.5)))


func _tick() -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	var s := _slip()
	var kind: String = r.kind
	if phase == "run":
		car.in_throttle = 1.0
		car.in_steer = 0.0
		if car.speed_abs >= 22.0 or t > 12.0:
			phase = "go"
			r.v0 = car.speed_abs * 3.6
			t = 0.0
		return
	match kind:
		"yank":
			car.in_steer = 1.0
			car.in_handbrake = 1.0 if t < 1.0 else 0.0
			car.in_throttle = 1.0
		"skill":
			car.in_handbrake = 1.0 if t < 0.3 else 0.0
			car.in_throttle = 0.3 if t < 0.6 else 0.8
			if t < 0.6:
				car.in_steer = 0.75
			else:
				# hold about 30 degrees: more lock when it drops, opposite lock past it
				car.in_steer = clampf(0.25 + 0.05 * (s + 30.0), -1.0, 1.0)
		"lift":
			car.in_handbrake = 0.0
			if t < 0.35:
				car.in_throttle = 0.0
				car.in_steer = 1.0
			else:
				car.in_throttle = 1.0
				car.in_steer = clampf(0.25 + 0.05 * (s + 30.0), -1.0, 1.0)
		"grip":
			car.in_handbrake = 0.0
			car.in_throttle = 0.5
			car.in_steer = 0.6
	var yaw: float = absf(car.angular_velocity.y)
	r.yaw_pk = maxf(r.yaw_pk, rad_to_deg(yaw))
	r.max = maxf(r.max, absf(s))
	if r.t20 < 0.0 and absf(s) > 20.0:
		r.t20 = t
	if t > 1.2:
		r.hold.append(absf(s))
	if absf(s) > 100.0:
		r.spun = true
	if verbose and int(t * 60) % 12 == 0:
		print("  %s %s t=%.2f slip=%.1f yaw=%.0f v=%.1f steer=%.2f drift=%.2f" % [r.id, kind, t, s, rad_to_deg(yaw), car.speed_abs * 3.6, car.in_steer, car.drift])
	if t >= 4.0 or r.spun:
		var h: Array = r.hold
		var band := 0
		for v in h:
			if v > 15.0 and v < 50.0:
				band += 1
		r.band = float(band) / maxf(1, h.size())
		r.v1 = car.speed_abs * 3.6
		print("FEEL %s %-10s %-5s to 20deg %.2f s  peak yaw %3.0f deg/s  max slide %3.0f  held 15-50 %3.0f%%  speed %.0f -> %.0f %s" % [
			r.id, "drift-tune" if r.preset == 3 else "stock", kind, r.t20, r.yaw_pk, r.max, r.band * 100.0, r.v0, r.v1, "SPUN" if r.spun else ""])
		rows.append(r.duplicate())
		ci += 1
		if ci >= cases.size():
			_verdict()
			return
		_spawn()


func _verdict() -> void:
	var ok := true
	var why := []
	for x in rows:
		if x.kind == "grip" and x.preset == 0 and x.max > 15.0:
			ok = false
			why.append("%s grip turn slid" % x.id)
		if x.preset != 3:
			continue
		match x.kind:
			"yank":
				# overdone: it spins or washes out of the band, not a neat slide
				if not x.spun and x.band > 0.6:
					ok = false
					why.append("%s yank held a neat slide" % x.id)
			"skill", "lift":
				if x.spun or x.band < 0.6:
					ok = false
					why.append("%s %s did not hold" % [x.id, x.kind])
		if x.kind in ["skill", "yank"] and x.t20 >= 0.0 and x.t20 < 0.3:
			ok = false
			why.append("%s %s snapped to 20 degrees in %.2f s" % [x.id, x.kind, x.t20])
	print("DRIFT FEEL ", "OK" if ok else "FAIL  " + ", ".join(why))
	quit(0 if ok else 1)
