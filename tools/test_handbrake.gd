extends SceneTree
# Handbrake check on a flat plane (build 16): at 70 km/h with a little steering, pulling the
# handbrake for a moment should lock the rear wheels and swing the tail out (a bigger turn and a
# slide) compared with the same steering alone; held in a straight line it slows the car.
# godot --headless --fixed-fps 60 -s res://tools/test_handbrake.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var t := 0.0
var run := 0
var by := {}
var yaw0 := 0.0
var max_slip := 0.0
var res := []
var v0 := 0.0
const RUNS := [["steer", false], ["steer", true], ["straight", true]]


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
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
	var base: Dictionary = by["Car_256"]
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 2900)
	car.steer_assist = true
	car.stability_on = false
	car.drift_assist = OS.get_environment("HB_ASSIST") != ""
	t = 0.0
	max_slip = 0.0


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
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	var kind: String = RUNS[run][0]
	var hb: bool = RUNS[run][1]
	if t < 8.0 and car.speed_abs < 19.5:
		# build up to 70 km/h in a straight line
		car.in_throttle = 1.0
		car.in_steer = 0.0
		yaw0 = _yaw()
		v0 = car.speed_abs
		t = minf(t, 7.0)
		return
	if t < 8.0:
		t = 8.0
		yaw0 = _yaw()
		v0 = car.speed_abs
	var e := t - 8.0
	car.in_throttle = 0.0
	car.in_steer = 0.35 if kind == "steer" else 0.0
	car.in_handbrake = 1.0 if hb and e < 0.7 else 0.0
	max_slip = maxf(max_slip, _slip())
	if e >= 1.5:
		var turn := rad_to_deg(absf(wrapf(_yaw() - yaw0, -PI, PI)))
		res.append({"kind": kind, "hb": hb, "turn": turn, "slip": max_slip, "v": car.speed_abs * 3.6, "v0": v0 * 3.6})
		print("HB %s handbrake=%s  turn %.0f deg  max slide %.0f deg  speed %.0f -> %.0f km/h" % [kind, hb, turn, max_slip, v0 * 3.6, car.speed_abs * 3.6])
		run += 1
		if run >= RUNS.size():
			var ok: bool = res[1].turn > res[0].turn * 1.3 and res[1].slip > res[0].slip + 8.0 and res[2].v < res[2].v0 - 8.0
			print("HANDBRAKE TESTS ", "OK" if ok else "FAIL")
			quit(0 if ok else 1)
			return
		_spawn()
