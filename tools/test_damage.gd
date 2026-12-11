extends SceneTree
## Damage balance check (build 18): bumps and scrapes do next to nothing, big hits on the nose or
## tail do the most, and a repair never costs more than 12% of the car's price.
## Run: godot --headless --path . -s tools/test_damage.gd

const Car = preload("res://scripts/car.gd")

const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var ok := true
var stash := {}


func check(name: String, cond: bool, info = "") -> void:
	print(("PASS " if cond else "FAIL ") + name + ("  " + str(info) if str(info) != "" else ""))
	if not cond:
		ok = false


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
	_run.call_deferred()


func _run() -> void:
	var nose := Vector3(0, 0, -1)
	var side := Vector3(1, 0, 0)
	check("a bump does nothing", Car.severity(2.0, nose) == 0.0)
	check("a nudge at 4 m/s is tiny", Car.severity(4.0, nose) < 0.03, Car.severity(4.0, nose))
	check("a glancing scrape is minor", Car.severity(6.0, side) < 0.05, Car.severity(6.0, side))
	check("a solid hit is moderate", Car.severity(12.0, nose) > 0.15 and Car.severity(12.0, nose) < 0.45, Car.severity(12.0, nose))
	check("a head-on wreck is heavy", Car.severity(24.0, nose) > 0.85, Car.severity(24.0, nose))
	check("side hits count less than head-on", Car.severity(15.0, side) < Car.severity(15.0, nose) * 0.6)
	var g = load("res://scripts/game.gd").new()
	root.add_child(g)
	var worst := 0.0
	var light := 0.0
	var n := 0
	for id in ["Car_067", "RaceCar_092", "RaceCar_002"]:
		if g.base(id).is_empty():
			continue
		g.save.owned[id] = {"upgrades": {}, "tune": {}, "damage": {"body": 1.0, "engine": 1.0, "aero": 1.0, "susp": 1.0}}
		var full: int = g.repair_cost(id)
		worst = maxf(worst, float(full) / g.price(id))
		g.save.owned[id].damage = {"body": 0.1}
		light = maxf(light, float(g.repair_cost(id)) / g.price(id))
		n += 1
	check("cars checked", n > 0, n)
	check("a full repair is at most 12% of the price", worst <= 0.1201, worst)
	check("light damage costs under 1% of the price", light < 0.01, light)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
		if stash.has(p):
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_string(stash[p])
			f.close()
	print("DAMAGE TESTS OK" if ok else "DAMAGE TESTS FAIL")
	quit()
