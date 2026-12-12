extends SceneTree
## Drag campaign tests (build 33): the twenty runs on Mesa Dragway, the rivals' PI sitting where
## each event puts it in the class, tiers opening on three wins, class rules at the start, the pay
## for a first win, a repeat and a loss, the best time kept, and the shift grades.
## godot --headless --fixed-fps 60 --path . -s tools/test_drag.gd

const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const DM = preload("res://scripts/drag_mode.gd")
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


func _car_in(cls: String) -> String:
	for x in g.cars:
		if Perf.pi_class(Perf.pi(Perf.build(x, {}))).id == cls:
			if not g.owned(x.id):
				g.give_car(x.id)
			g.save.owned[x.id].upgrades = {}
			g._pi_cache.clear()
			return x.id
	return ""


func _finish(won: bool, et: float) -> Dictionary:
	return g.finish_race({"position": 1 if won else 2, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 0, "order": [], "distance": 402.0,
		"grid": 1, "fastest": false, "drag_won": won, "drag_et": et, "drag_trap": 160.0})


func _run() -> void:
	g = GameS.new()
	root.add_child(g)
	g.set_meta("test_no_race", true)
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	var evs: Array = g.drag_events()
	check("20 drag runs, 4 per class D to S", evs.size() == 20 and ["D", "C", "B", "A", "S"].all(func(c): return evs.filter(func(e): return e.cls == c).size() == 4))
	check("the strip is in the track list", g.tracks.has("dragway") and float(g.tracks.dragway.length) > 3000.0)
	check("the last run of each class is the boss", evs.filter(func(e): return e.boss).size() == 5 and evs.filter(func(e): return e.boss).all(func(e): return e.k == 3 and e.dist > 800.0))
	# rivals: in class, PI rising through the tier, the same every time
	var bad := []
	var c_any := _car_in("D")
	for e in evs:
		var r: Dictionary = g.drag_rival(e, c_any)
		var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
		if int(r.pi) < int(c.min) or int(r.pi) > int(c.max):
			bad.append("%s pi %d" % [e.id, r.pi])
		if g.drag_rival(e, c_any).id != r.id or g.drag_rival(e, c_any).pi != r.pi:
			bad.append(e.id + " not fixed")
		if r.id == c_any:
			bad.append(e.id + " same car")
	check("every rival is in the class and the same each time", bad.is_empty(), bad)
	# rivals are picked by time down the strip since build 96, so compare both over a quarter mile
	var rise := []
	for cls in ["D", "C", "B", "A", "S"]:
		var tier := evs.filter(func(e): return e.cls == cls)
		var r0: Dictionary = g.drag_rival(tier[0], c_any)
		var r3: Dictionary = g.drag_rival(tier[3], c_any)
		var t0 := Perf.drag_et(Perf.build(g.base(r0.id), r0.up, {}), 402.34).x
		var t3 := Perf.drag_et(Perf.build(g.base(r3.id), r3.up, {}), 402.34).x
		if t3 >= t0 - 0.2:
			rise.append("%s %.2f->%.2f" % [cls, t0, t3])
	check("the boss is well quicker than the first rival over a quarter mile", rise.is_empty(), rise)
	check("bosses are named drivers", g.drag_rival(evs[3], c_any).name == "Rosa Vega" and g.drag_rival(evs[19], c_any).name == "Kai Mercer")
	# tiers and class rules
	check("D open, C shut at the start", g.drag_tier_open(0) and not g.drag_tier_open(1))
	var d_car := _car_in("D")
	var c_car := _car_in("C")
	g.set_current(c_car)
	if g.has_meta("last_race"):
		g.remove_meta("last_race")
	g.start_drag(evs[0])
	check("a C car cannot start a D run", not g.has_meta("last_race"))
	g.set_current(d_car)
	g.start_drag(evs[1])
	var lr: Dictionary = g.get_meta("last_race", {})
	check("a D car starts it on the strip against one rival", lr.get("mode", "") == "drag" and lr.track == "dragway" and lr.field.size() == 1 and absf(float(lr.dist) - 402.34) < 0.01 and str(lr.variant).begins_with("dragway"), lr.get("mode", ""))
	g.remove_meta("last_race")
	g.set_current(c_car)
	g.start_drag(evs[4])
	check("C runs stay shut before three D wins", not g.has_meta("last_race"))
	# pay
	var mult: float = GameS.DIFFS[int(g.setting("difficulty"))].pay
	g.set_current(d_car)
	g.start_drag(evs[0])
	g.pending = g.get_meta("last_race")
	var out := _finish(false, 12.5)
	check("a loss pays nothing and is not a win", out.earned == 0 and not out.success and not g.drag_state(evs[0].id).get("won", false), out.earned)
	out = _finish(true, 12.1)
	check("a first win pays the prize", out.earned >= int(evs[0].reward * mult) and out.success, out.earned)
	out = _finish(true, 12.3)
	check("a repeat win pays a fifth", out.earned >= int(evs[0].reward * 0.2 * mult) and out.earned < int(evs[0].reward * 0.2 * mult) + 1, out.earned)
	check("the best time is kept", absf(float(g.drag_state(evs[0].id).best) - 12.1) < 0.001 and int(g.drag_state(evs[0].id).runs) == 3)
	for k in [1, 2]:
		g.pending = {"mode": "drag", "drag": evs[k].id, "car": d_car, "reward": evs[k].reward, "field": [], "track": "dragway", "cls": "D"}
		out = _finish(true, 15.0)
	check("three D wins open the C runs", g.drag_tier_open(1) and out.notes.any(func(n): return str(n).contains("C drags are open")), out.notes)
	# the save survives a reload
	g.save_game()
	var g2 = GameS.new()
	root.add_child(g2)
	check("drag results load back", bool(g2.drag_state(evs[1].id).get("won", false)) and g2.drag_tier_open(1))
	g2.free()
	# shift grades
	var dm = DM.new()
	check("shift grades by the revs", dm._grade(0.9) == "perfect" and dm._grade(0.83) == "good" and dm._grade(0.98) == "good" and dm._grade(0.6) == "early")
	dm.free()
	check("distance names", GameS.drag_dist_name(201.17) == "1/8 mile" and GameS.drag_dist_name(402.34) == "1/4 mile" and GameS.drag_dist_name(804.67) == "1/2 mile")
	print("DRAG TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
