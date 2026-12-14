extends SceneTree
## Special event tests (Dec 14, the Hoon-again drift challenge): the prize car is out of the dealer
## and every pool but known by id, the event shows only around its dates, drift points from drift
## runs and from style chains count while it's on, the car is given at the target and can't be
## sold, and nothing counts before the start, after the end or once it's won.
## godot --headless --fixed-fps 60 --path . -s tools/test_special.gd

const GameS = preload("res://scripts/game.gd")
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


func _drift_run(score: int) -> Dictionary:
	g.start_drift(g.drift_events()[0])
	g.pending = g.get_meta("last_race")
	return g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 0, "order": [], "distance": 3000.0,
		"grid": 1, "fastest": false, "drift_score": score})


func _race_run(style_drift: int) -> Dictionary:
	g.pending = {"mode": "tt", "event": "", "track": g.drift_events()[0].track, "laps": 1, "car": g.current(), "field": [],
		"grid": "mid", "reward": 0, "cls": g.cls(g.current()).id, "goal": 0, "round": 0}
	return g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 0, "order": [], "distance": 3000.0,
		"grid": 1, "fastest": false, "style_drift": style_drift})


func _run() -> void:
	g = GameS.new()
	root.add_child(g)
	g.set_meta("test_no_race", true)
	var start_car: String = g.starter_choices()[0]
	g.give_car(start_car)
	g.save.starter = true
	var ev: Dictionary = g.special_event("drift_dec26")
	var cid := str(ev.car)
	check("the prize car is in the car data", g.by_id.has(cid) and g.is_prize(cid))
	check("and in no dealer or rival list", g.cars.filter(func(c): return c.id == cid).is_empty())
	check("legendary, class A", int(g.base(cid).rarity) == 4 and g.cls(cid).id == "A", [g.base(cid).rarity, g.cls(cid).id, g.pi(cid)])
	var t0: float = g.special_start(ev)
	var t1: float = g.special_end(ev)
	check("runs two weeks: Dec 14 to the end of Dec 28, Arizona time", absf((t1 - t0) - 15.0 * 86400.0) < 2.0 and Time.get_datetime_string_from_unix_time(int(t0)) == "2026-12-14T07:00:00", [t0, t1])
	g._sp_now = t0 - 60.0
	check("not shown before it starts", g.special_shown().is_empty())
	_drift_run(50000)
	check("nothing counts before it starts", int(g.special_state(ev.id).pts) == 0)
	g._sp_now = t0 + 3600.0
	check("shown once it starts", g.special_shown().get("id", "") == ev.id and g.special_live(ev))
	var out := _drift_run(120000)
	check("a drift run's score counts", int(g.special_state(ev.id).pts) == 120000 and out.get("special", {}).get("pts", 0) == 120000, g.special_state(ev.id))
	check("the results say so", (out.notes as Array).any(func(n): return str(n).contains("drift points")), out.notes)
	_race_run(30000)
	check("style chain drifts in a time trial count", int(g.special_state(ev.id).pts) == 150000)
	_race_run(0)
	check("a run with no drifting adds nothing", int(g.special_state(ev.id).pts) == 150000)
	g.save.special[ev.id].pts = 990000
	out = _drift_run(20000)
	check("the target gives the car", g.owned(cid) and bool(g.special_state(ev.id).won) and out.special.won, g.special_state(ev.id))
	check("without switching cars", g.current() != cid)
	check("the prize can't be sold", not g.sell(cid) and g.owned(cid))
	var pts: int = int(g.special_state(ev.id).pts)
	_drift_run(40000)
	check("nothing more counts once won", int(g.special_state(ev.id).pts) == pts)
	# saved and loaded
	g.save_game()
	var g2 = GameS.new()
	root.add_child(g2)
	check("the win and the car survive a reload", g2.owned(cid) and bool(g2.special_state(ev.id).won))
	g2.free()
	# after the end
	g.save.special = {}
	g.save.owned.erase(cid)
	g._sp_now = t1 + 60.0
	_drift_run(50000)
	check("nothing counts after the end", int(g.special_state(ev.id).pts) == 0 and not g.owned(cid))
	check("still shown for a few days after", g.special_shown().get("id", "") == ev.id and not g.special_live(ev))
	g._sp_now = t1 + 4.0 * 86400.0
	check("then gone", g.special_shown().is_empty())
	print("SPECIAL EVENT TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
