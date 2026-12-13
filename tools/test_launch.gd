extends SceneTree
## Rev-up start check (build 19) on a flat plane: on the line the needle climbs while the throttle
## is held, falls when it is let go and bounces off the limiter; at the green a launch with the revs
## in the green band covers more ground in 3 s than the old plain start, and too few revs or too
## many cover less than a launch in the band.
## godot --headless --fixed-fps 60 --path . -s tools/test_launch.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var by := {}
var car
var t := 0.0
var ci := 0
var cases := []
var res := {}
var phase := ""
var target := 0.0
var p0 := Vector3.ZERO
var rev_ok := true
var notes := []
var zones_ok := true
# a road car, a race car, a hatch, then (update 112) a big muscle car, a truck, an AWD turbo and an
# electric car, each with its own launch zone
const IDS := ["Car_067", "RaceCar_002", "Car_256", "Car_238", "Car_109", "Car_108", "Car_027"]


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by[c.id] = c
	for id in IDS:
		for kind in ["plain", "bog", "zone", "spin"]:
			cases.append([id, kind])
	# every car has its own green (update 112): the zones differ, sit well clear of the limiter
	# and of idle, and are a usable width
	var starts := {}
	for id in by:
		var z: Vector2 = Perf.launch_zone(Perf.build(by[id]))
		starts[snappedf(z.x, 0.01)] = true
		if z.x < 0.35 or z.y > 0.86 or z.y - z.x < 0.11 or z.y - z.x > 0.23:
			zones_ok = false
			print("ZONE out of range %s %s" % [id, z])
	print("ZONES %d cars, %d different starts" % [by.size(), starts.size()])
	zones_ok = zones_ok and starts.size() >= 15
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
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.global_position = Vector3(0, 0.3, 3800)
	car.frozen_input = true
	car.prestart = cases[ci][1] != "plain"
	t = 0.0
	phase = "settle"
	var z: Vector2 = car.launch_zone()
	if cases[ci][1] == "zone":
		print("ZONE %s %.2f-%.2f (%d-%d rpm)" % [cases[ci][0], z.x, z.y, int(z.x * car.spec.redline), int(z.y * car.spec.redline)])
	target = {"plain": 0.0, "bog": 0.0, "zone": (z.x + z.y) * 0.5, "spin": 1.0}[cases[ci][1]]


func _tick() -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	t += dt
	var red: float = car.spec.redline
	match phase:
		"settle":
			car.in_throttle = 0.0
			if t > 1.0:
				phase = "rev"
				t = 0.0
		"rev":
			# a thumb on a throttle button: press while under the target, let go above it
			if cases[ci][1] == "spin":
				car.in_throttle = 1.0
			elif target > 0.0:
				car.in_throttle = 1.0 if car.rpm / red < target else 0.0
			else:
				car.in_throttle = 0.0
			if ci == 2 and t > 0.4 and t < 0.45:
				# needle check on one car: it has climbed and is under the redline
				rev_ok = rev_ok and car.rpm > 2500.0 and car.rpm < red
			if t > 2.5:
				var kind := "plain"
				if car.prestart:
					kind = car.launch()
				notes.append("%s %s rpm %.0f%% -> %s" % [cases[ci][0], cases[ci][1], car.rpm / red * 100.0, kind])
				car.frozen_input = false
				car.in_brake = 0.0
				p0 = car.global_position
				phase = "go"
				t = 0.0
		"go":
			car.in_throttle = 1.0
			car.in_brake = 0.0
			if t >= 3.0:
				var d: float = (car.global_position - p0).length()
				res[cases[ci][0] + ":" + cases[ci][1]] = d
				print("LAUNCH %s %-5s %s  %.1f m in 3 s" % [cases[ci][0], cases[ci][1], notes[-1], d])
				ci += 1
				if ci >= cases.size():
					_report()
					return
				_spawn()


func _report() -> void:
	var ok := rev_ok and zones_ok
	for id in IDS:
		var pl: float = res[id + ":plain"]
		var zo: float = res[id + ":zone"]
		ok = ok and zo > pl + 1.0 and res[id + ":bog"] < zo - 2.0 and res[id + ":spin"] < zo - 1.0
	print("LAUNCH TESTS ", "OK" if ok else "FAIL", "  (needle ok ", rev_ok, ", zones ok ", zones_ok, ")")
	quit(0 if ok else 1)
