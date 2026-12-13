extends SceneTree
## Engine shake (update 112): on a flat plane, each car's body rocks a little at idle, twists
## further while revving on the line and settles back when the throttle is let go; an electric car
## stays still; the cockpit camera's undo takes most of it back out; and the cost per car is tiny.
## godot --headless --fixed-fps 60 --path . -s tools/test_shake.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
const IDS := ["Car_238", "Car_067", "Car_108", "RaceCar_002", "Car_256", "Car_027"]
var by := {}
var car
var ci := 0
var t := 0.0
var res := {}
var cur := {}
var fails := 0


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(400, 1, 400)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	_spawn()
	physics_frame.connect(_frame)


func _spawn() -> void:
	if car:
		car.queue_free()
	var base: Dictionary = by[IDS[ci]]
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 0)
	car.frozen_input = true
	car.prestart = true
	t = 0.0
	cur = {"idle": 0.0, "rev": 0.0, "after": 0.0, "undo": 0.0}


func _ang(xf: Transform3D) -> float:
	return rad_to_deg(xf.basis.get_rotation_quaternion().get_angle())


func _frame() -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	if t < 1.0:
		car.in_throttle = 0.0
	elif t < 3.0:
		# idle on the line
		car.in_throttle = 0.0
		cur.idle = maxf(cur.idle, _ang(car.shake_xf))
	elif t < 5.0:
		# rev in the green
		var z: Vector2 = car.launch_zone()
		car.in_throttle = 1.0 if car.rpm / car.spec.redline < (z.x + z.y) * 0.5 else 0.0
		cur.rev = maxf(cur.rev, _ang(car.shake_xf))
		var left: Transform3D = car.shake_xf * car.shake_undo(0.7)
		cur.undo = maxf(cur.undo, _ang(left))
	elif t < 6.0:
		car.in_throttle = 0.0
	elif t < 7.0:
		car.in_throttle = 0.0
		cur.after = maxf(cur.after, _ang(car.shake_xf))
	else:
		res[IDS[ci]] = cur
		print("SHAKE %-12s %-10s idle %.2f deg  revving %.2f deg  settled %.2f deg  cockpit sees %.2f deg" % [IDS[ci], car.spec.sound, cur.idle, cur.rev, cur.after, cur.undo])
		ci += 1
		if ci >= IDS.size():
			_report()
			return
		_spawn()


func _check(name: String, ok: bool) -> void:
	print(("PASS  " if ok else "FAIL  ") + name)
	if not ok:
		fails += 1


func _report() -> void:
	for id in IDS:
		var r: Dictionary = res[id]
		if by[id].get("electric", false):
			_check("%s electric stays still" % id, r.idle < 0.01 and r.rev < 0.01)
			continue
		_check("%s rocks at idle" % id, r.idle > 0.05 and r.idle < 1.0)
		_check("%s twists more while revving" % id, r.rev > r.idle * 1.2 and r.rev < 2.5)
		_check("%s settles after" % id, r.after < r.rev)
		_check("%s cockpit takes most of it out" % id, r.undo < r.rev * 0.45)
	_check("muscle car shakes more than the race car", res["Car_238"].rev > res["RaceCar_002"].rev)
	# cost: the shake for one car, many times over
	var n := 20000
	var t0 := Time.get_ticks_usec()
	for i in n:
		car._engine_shake(1.0 / 60.0)
	var us := float(Time.get_ticks_usec() - t0) / n
	print("SHAKE cost %.2f us per car per frame" % us)
	_check("cheap (under 20 us)", us < 20.0)
	print("SHAKE TESTS ", "OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)
