extends SceneTree
## Drift campaign tests (build 26): the twenty events and their targets, tiers opening on medals,
## class rules at the start, the pay for medals and repeats, the scoring (angle, speed, chains,
## multiplier, switches, contact) and the ghost that keeps only a better run.
## godot --headless --fixed-fps 60 --path . -s tools/test_drift_mode.gd

const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const DM = preload("res://scripts/drift_mode.gd")
const Ghost = preload("res://scripts/ghost.gd")
const Variants = preload("res://scripts/variants.gd")
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json", "user://ghosts/drift_test_unit.ghost"]
var stash := {}
var fails := 0
var g


class StubCar extends Node3D:
	signal impact(car, strength: float, pos: Vector3, other)
	var linear_velocity := Vector3.ZERO
	var grounded := 4
	var off_road := 0.0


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


## A car of the class among those in the game, with no upgrades.
func _car_in(cls: String) -> String:
	for x in g.cars:
		if Perf.pi_class(Perf.pi(Perf.build(x, {}))).id == cls:
			if not g.owned(x.id):
				g.give_car(x.id)
			g.save.owned[x.id].upgrades = {}
			g._pi_cache.clear()
			return x.id
	return ""


func _finish(score: int, medal: int) -> Dictionary:
	return g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": medal, "order": [], "distance": 3000.0,
		"grid": 1, "fastest": false, "drift_score": score})


## Slide the stub at this angle and speed for secs, stepping the scorer at 60 Hz.
func _slide(dm, car: StubCar, deg: float, kmh: float, secs: float) -> void:
	var v := kmh / 3.6
	var a := deg_to_rad(deg)
	car.linear_velocity = Vector3(sin(a) * v, 0, -cos(a) * v)
	for i in int(secs * 60.0):
		dm.step(1.0 / 60.0)


func _run() -> void:
	g = GameS.new()
	root.add_child(g)
	g.set_meta("test_no_race", true)
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	# events
	var evs: Array = g.drift_events()
	check("20 drift events, 4 per class D to S", evs.size() == 20 and ["D", "C", "B", "A", "S"].all(func(c): return evs.filter(func(e): return e.cls == c).size() == 4))
	var bad := []
	for e in evs:
		var t: Array = e.targets
		if not (int(t[0]) > 0 and int(t[0]) < int(t[1]) and int(t[1]) < int(t[2])):
			bad.append(e.id + " targets")
		if not g.tracks.has(e.track) or not e.time in Variants.TIMES or not e.weather in Variants.WEATHERS:
			bad.append(e.id + " track")
	check("targets rise bronze to gold, tracks and conditions exist", bad.is_empty(), bad)
	check("targets come from the calibration file", FileAccess.file_exists("res://data/drift_targets.json") and g._drift_targets.size() == 20)
	# tiers and class rules
	check("D tier open, C shut at the start", g.drift_tier_open(0) and not g.drift_tier_open(1))
	var d_car := _car_in("D")
	var c_car := _car_in("C")
	g.set_current(c_car)
	if g.has_meta("last_race"):
		g.remove_meta("last_race")
	g.start_drift(evs[0])
	check("a C car cannot start a D drift", not g.has_meta("last_race"))
	g.set_current(d_car)
	g.start_drift(evs[0])
	var lr: Dictionary = g.get_meta("last_race", {})
	check("a D car starts it as a timed solo run", lr.get("mode", "") == "drift" and lr.field.is_empty() and int(lr.secs) == int(evs[0].secs) and lr.targets == evs[0].targets, lr.get("mode", ""))
	g.remove_meta("last_race")
	g.set_current(c_car)
	g.start_drift(evs[4])
	check("C drifts stay shut before three D medals", not g.has_meta("last_race"))
	# pay: first bronze, then gold pays the step up, a repeat pays a tenth
	var mult: float = GameS.DIFFS[int(g.setting("difficulty"))].pay
	g.set_current(d_car)
	g.start_drift(evs[0])
	g.pending = g.get_meta("last_race")
	var out := _finish(int(evs[0].targets[0]) + 10, 1)
	check("first bronze pays 30% of the reward", out.earned >= int(evs[0].reward * 0.3 * mult) and out.success, out.earned)
	out = _finish(int(evs[0].targets[2]) + 10, 3)
	var step := int(evs[0].reward * (0.9 - 0.3) * mult)
	check("gold after bronze pays the difference", out.earned >= step and out.earned < step + 2000, [out.earned, step])
	out = _finish(int(evs[0].targets[2]) + 5, 3)
	check("a repeat gold pays a tenth", out.earned < int(evs[0].reward * 0.1 * mult) + 1500 and g.drift_state(evs[0].id).medal == 3, out.earned)
	check("best score kept", int(g.drift_state(evs[0].id).best) == int(evs[0].targets[2]) + 10)
	for k in [1, 2]:
		g.pending = {"mode": "drift", "drift": evs[k].id, "car": d_car, "reward": evs[k].reward, "field": [], "track": evs[k].track, "cls": "D"}
		out = _finish(int(evs[k].targets[0]) + 1, 1)
	check("three D medals open the C drifts", g.drift_tier_open(1) and out.notes.any(func(n): return str(n).contains("C drifts are open")), out.notes)
	# scoring
	var car := StubCar.new()
	root.add_child(car)
	var dm = DM.new()
	root.add_child(dm)
	dm.setup(null, car, 30.0, [1000, 2000, 3000])
	dm.start()
	_slide(dm, car, 5.0, 80.0, 1.0)
	check("under 12 degrees scores nothing", dm.chain == 0.0)
	_slide(dm, car, 30.0, 20.0, 1.0)
	check("under 30 km/h scores nothing", dm.chain == 0.0)
	_slide(dm, car, 35.0, 100.0, 1.0)
	check("35 degrees at 100 km/h: 250 points a second", absf(dm.chain - 250.0) < 6.0, dm.chain)
	_slide(dm, car, 35.0, 100.0, 3.1)
	check("the multiplier grows with a held slide", absf(dm.mult() - 2.0) < 0.01, dm.mult())
	_slide(dm, car, -35.0, 100.0, 0.5)
	check("a switch to the other side adds a half", absf(dm.mult() - 2.5) < 0.01 and dm.switches == 1, dm.mult())
	var pend: int = dm.pending()
	_slide(dm, car, 0.0, 100.0, 1.7)
	check("a break of 1.5 s banks the chain", dm.total == pend and dm.chain == 0.0 and dm.chains == 1, [dm.total, pend])
	_slide(dm, car, 30.0, 80.0, 2.0)
	car.impact.emit(car, 0.4, Vector3.ZERO, null)
	check("a hit loses the chain", dm.chain == 0.0 and dm.total == pend)
	_slide(dm, car, 30.0, 80.0, 1.0)
	car.off_road = 1.0
	var c0: float = dm.chain
	_slide(dm, car, 30.0, 80.0, 0.5)
	check("off the road scores nothing", dm.chain == c0)
	car.off_road = 0.0
	_slide(dm, car, 30.0, 80.0, 30.0)
	check("the clock ends the run and banks the last chain", not dm.running and dm.time_left == 0.0 and dm.chain == 0.0 and dm.total > pend, dm.total)
	check("medal from the targets", dm.medal() == (3 if dm.total >= 3000 else (2 if dm.total >= 2000 else (1 if dm.total >= 1000 else 0))))
	# ghost: keeps only a better score
	var gh = Ghost.new()
	root.add_child(gh)
	gh.setup_key("drift_test_unit")
	gh.begin()
	for i in 200:
		gh.record(i / 20.0, Transform3D(Basis(), Vector3(i, 0, 0)))
	check("first run saves a ghost", gh.run_done(500, d_car, 10.0))
	var gh2 = Ghost.new()
	root.add_child(gh2)
	gh2.setup_key("drift_test_unit")
	check("the saved ghost loads with its score", gh2.play_score == 500 and gh2.play.size() == 200 * 7, gh2.play_score)
	gh2.begin()
	for i in 200:
		gh2.record(i / 20.0, Transform3D(Basis(), Vector3(i, 1, 0)))
	check("a lower score does not replace it", not gh2.run_done(400, d_car, 10.0))
	check("a higher score does", gh2.run_done(900, d_car, 10.0))
	check("the ghost on show stays the one raced against", gh2.play_score == 500)
	print("DRIFT MODE TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
