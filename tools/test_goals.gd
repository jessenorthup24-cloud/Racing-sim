extends SceneTree
## Goals for the drift and drag campaigns and the Series (update 41): counted from the save,
## so runs done before the update count too, and each pays once.

const GameS = preload("res://scripts/game.gd")
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var stash := {}
var fails := 0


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


func _run() -> void:
	var g = GameS.new()
	root.add_child(g)
	await process_frame
	var ids := []
	for k in g.GOALS:
		ids.append(k[0])
	check("goal ids unique", ids.size() == Array(ids).reduce(func(a, x): return a if x in a else a + [x], []).size())
	check("nothing new reached on a fresh save", g.goal_value("drift_medals") == 0 and g.goal_value("drag_wins") == 0 and g.goal_value("series_done") == 0)
	g.save.drift = {"a": {"medal": 3, "best": 5000}, "b": {"medal": 1}, "c": {"medal": 3}}
	g.save.drag = {"x": {"won": true}, "y": {"won": false}}
	g.save.series_done = ["hatch"]
	check("drift medals counted", g.goal_value("drift_medals") == 3, g.goal_value("drift_medals"))
	check("drift golds counted", g.goal_value("drift_golds") == 2, g.goal_value("drift_golds"))
	check("drag wins counted", g.goal_value("drag_wins") == 1)
	check("series counted", g.goal_value("series_done") == 1)
	var m0: int = g.money()
	var got: Array = g.claim_goals()
	var names := got.map(func(x): return x[0])
	check("new goals pay", "First slide" in names and "Off the line" in names and "Series winner" in names, names)
	check("credits added", g.money() == m0 + got.reduce(func(a, x): return a + int(x[1]), 0))
	check("pay once", g.claim_goals().is_empty())
	g.save.drift["junk"] = 5
	g._sanitize()
	check("bad drift entry dropped", not g.save.drift.has("junk"))
	print("GOALS TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.queue_free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
