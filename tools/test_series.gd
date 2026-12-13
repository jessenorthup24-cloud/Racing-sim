extends SceneTree
## Series tests: every car has a body type, every round can be entered with a car of its type
## and class, rival fields are all that type and in the class, rounds open one podium at a time,
## the bonus is paid once, and an out-of-class or wrong-type car cannot start.

const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var stash := {}
var fails := 0
var g


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func check(name: String, ok: bool, info = "") -> void:
	print(("PASS  " if ok else "FAIL  ") + name + ("" if str(info) == "" else "   [" + str(info) + "]"))
	if not ok:
		fails += 1


func _order(field: Array, player_pos: int) -> Array:
	var rows := []
	var k := 0
	for p in range(1, field.size() + 2):
		if p == player_pos:
			rows.append({"name": "You", "pos": p, "player": true})
		elif k < field.size():
			rows.append({"name": field[k].name, "pos": p, "player": false})
			k += 1
	return rows


func _finish(pos: int) -> Dictionary:
	var p: Dictionary = g.pending
	return g.finish_race({"position": pos, "best_lap": 150.0, "damage": {}, "contacts": 0, "medal": 0, "order": _order(p.field, pos), "distance": 6000.0, "grid": 5, "fastest": false})


## An unowned car of this body that upgrades can bring into the class, with those upgrades fitted.
func _fit_car(body: String, cls: String) -> String:
	var c: Dictionary = Perf.CLASSES[Perf.class_index(cls)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for x in g.cars:
		if g.body(x.id) != body or not g.can_reach(x.id, cls):
			continue
		var up: Dictionary = g.fit_upgrades(x.id, int(c.max), rng, int(c.min), int(c.max))
		var p := Perf.rating(x, Perf.build(x, up, {}))
		if p >= int(c.min) and p <= int(c.max):
			if not g.owned(x.id):
				g.give_car(x.id)
			g.save.owned[x.id].upgrades = up
			g._pi_cache.clear()
			return x.id
	return ""


func _run() -> void:
	g = GameS.new()
	root.add_child(g)
	g.set_meta("test_no_race", true)
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	var no_body: Array = g.cars.filter(func(x): return g.body(x.id) == "")
	check("every car has a body type", no_body.is_empty(), no_body.map(func(x): return x.type))
	check("11 series of six rounds", GameS.SERIES.size() == 11 and GameS.SERIES.all(func(s): return g.series_events(s.id).size() == 6))
	# every round: a car of that type can be fitted into its class, and the field is all that type, in class
	var bad_fit := []
	var bad_field := []
	for sr in GameS.SERIES:
		for e in g.series_events(sr.id):
			var car := _fit_car(sr.body, e.cls)
			if car == "":
				bad_fit.append(e.id)
				continue
			g.set_current(car)
			if not g.series_eligible(car, e):
				bad_fit.append(e.id + " (not eligible)")
				continue
			var field: Array = g.series_field(e, car, 0.9, hash(e.id))
			var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
			for f in field:
				var p := Perf.rating(g.base(f.id), Perf.build(g.base(f.id), f.get("up", {}), {}))
				if g.body(f.id) != sr.body or p < int(c.min) or p > int(c.max):
					bad_field.append("%s %s %d" % [e.id, f.id, p])
			if field.size() != int(e.field):
				bad_field.append("%s size %d" % [e.id, field.size()])
	check("every round has a car of its type that fits its class", bad_fit.is_empty(), bad_fit)
	check("every rival is the series type and in the class", bad_field.is_empty(), bad_field.slice(0, 8))
	# progression on the coupe series
	var evs: Array = g.series_events("coupe")
	var car0 := _fit_car("coupe", evs[0].cls)
	g.set_current(car0)
	check("round 1 open, round 2 shut", g.series_open(evs[0]) and not g.series_open(evs[1]))
	g.start_series(evs[0])
	check("series race starts with upgraded rivals", g.pending.get("series", "") == "coupe" and g.pending.field.size() == 8 and g.pending.field.any(func(f): return not f.get("up", {}).is_empty()))
	var out := _finish(5)
	check("fifth does not open round 2", not g.series_open(evs[1]))
	g.start_series(evs[0])
	out = _finish(2)
	check("a podium opens round 2", g.series_open(evs[1]) and out.notes.any(func(n): return str(n) == "Round 2 is open"), out.notes)
	# wrong type and wrong class are refused
	g.pending = {}
	var hatch := _fit_car("hatch", evs[0].cls) if g.series_def("hatch").classes.has(evs[0].cls) else ""
	if hatch != "":
		g.set_current(hatch)
		g.start_series(evs[0])
		check("a hatchback cannot start a coupe round", g.pending.is_empty())
	var car_s := _fit_car("coupe", "S")
	g.set_current(car_s)
	g.pending = {}
	g.start_series(evs[0])
	check("an S coupe cannot start a class %s round" % evs[0].cls, g.pending.is_empty())
	# win the rest; the bonus is paid once
	var m_before: int = g.money()
	var paid := 0
	for k in range(1, 6):
		var car := _fit_car("coupe", evs[k].cls)
		g.set_current(car)
		g.start_series(evs[k])
		out = _finish(1)
		for n in out.notes:
			if str(n).contains("complete: bonus"):
				paid += 1
	check("series bonus paid once at the end", paid == 1 and "coupe" in g.save.series_done and g.series_progress("coupe") == 6 and g.money() > m_before, [paid, g.series_progress("coupe")])
	g.set_current(_fit_car("coupe", evs[5].cls))
	g.start_series(evs[5])
	out = _finish(1)
	check("no second bonus", not out.notes.any(func(n): return str(n).contains("complete: bonus")))
	print("SERIES TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
