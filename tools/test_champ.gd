extends SceneTree
## Championship scoring: points per round, countback when points are level, a retirement,
## the results screen data, and the final bonus. Calls Game.finish_race with made-up orders.
## Runs against user:// and puts back whatever save was there before.
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var stash := {}
var fails := 0


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func check(ok: bool, what: String, got = null) -> void:
	print(("PASS  " if ok else "FAIL  ") + what + ("" if got == null else "   " + str(got)))
	if not ok:
		fails += 1


func order(names: Array) -> Array:
	var out := []
	for i in names.size():
		out.append({"name": names[i], "pos": i + 1, "car": "x", "time": 60.0 + i, "best": 30.0, "player": names[i] == "You"})
	return out


func round_with(g, names: Array, you_retired := false) -> Dictionary:
	var e: Dictionary = g.event("D_champ")
	var car: String = g.current()
	g.pending = {"mode": "champ", "event": e.id, "track": e.tracks[0], "laps": 1, "car": car, "field": [], "grid": "mid",
		"reward": e.reward, "cls": e.cls, "goal": 0, "round": 0, "weather": "dry", "time": "day"}
	var o := order(names)
	var pos := names.find("You") + 1
	if you_retired:
		o = order(names.filter(func(n): return n != "You"))
		pos = 0
	return g.finish_race({"position": pos, "best_lap": 30.0, "damage": {}, "contacts": 0, "medal": 0, "order": o, "distance": 1000.0, "grid": 5, "fastest": false})


func _run() -> void:
	for svc in [["Game", "res://scripts/game.gd"], ["Sfx", "res://scripts/sfx.gd"], ["Ota", "res://scripts/ota.gd"]]:
		var n: Node = load(svc[1]).new()
		n.name = svc[0]
		root.add_child(n)
	var g = root.get_node("Game")
	await process_frame
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	# round 1: A wins, You second
	var r1: Dictionary = round_with(g, ["A", "You", "B", "C"])
	check(r1.champ.round == 1 and r1.champ.place == 2, "round 1: you are second", [r1.champ.round, r1.champ.place])
	check(int(r1.champ.gained.get("You", 0)) == 18, "round 1: 18 points for second", r1.champ.gained)
	check(not r1.champ.has("final"), "not over after round 1")
	# round 2: You win, A second: level on 43, you have a win each, countback goes to the latest round
	var r2: Dictionary = round_with(g, ["You", "A", "C", "B"])
	var t2: Array = r2.champ.table
	check(t2[0].points == t2[1].points and t2[0].points == 43, "round 2: you and A level on 43", [t2[0], t2[1]])
	check(t2[0].name == "You", "level on points and wins: the better latest finish leads", t2[0].name)
	check(r2.champ.was == 2 and r2.champ.place == 1, "round 2: up from second to first", [r2.champ.was, r2.champ.place])
	# round 3: you retire; A wins
	var r3: Dictionary = round_with(g, ["A", "You", "B", "C"], true)
	var cs: Dictionary = g.save.champ.D_champ
	check(int(cs.points.You) == 43 and cs.fin.You.back() == 99, "retiring scores nothing and counts as last", [cs.points.You, cs.fin.You])
	check(r3.champ.table[0].name == "A", "round 3: A leads after you retire", r3.champ.table[0])
	# countback on wins: B and C level, B has the win
	var t: Array = g.champ_table({"points": {"B": 30, "C": 30}, "fin": {"B": [1, 10], "C": [2, 2]}})
	check(t[0].name == "B", "level on points: more wins goes first", t)
	t = g.champ_table({"points": {"B": 30, "C": 30}, "fin": {"B": [3, 3], "C": [2, 5]}})
	check(t[0].name == "C", "level on points and wins: more seconds goes first", t)
	t = g.champ_table({"points": {"B": 5, "You": 0}, "fin": "bad"})
	check(t.size() == 2 and t[1].name == "You", "a damaged fin record is ignored", t)
	# round 4: you win, A last: A 25+18+25+12 = 80, You 18+25+0+25 = 68, B 63: you finish second
	var money0: int = g.money()
	var r4: Dictionary = round_with(g, ["You", "B", "C", "A"])
	check(r4.champ.get("final", 0) == 2, "final round: second in the championship", r4.champ.get("final", 0))
	check(not g.save.champ.has("D_champ"), "the season is cleared after the last round")
	check(g.money() > money0, "final round pays the race and the bonus", g.money() - money0)
	check(int(g.career_state("D_champ").get("best", 99)) == 2, "career keeps the best championship place", g.career_state("D_champ"))
	# an old save without fin loads and still ranks
	g.save.champ["C_champ"] = {"round": 1, "points": {"You": 25, "A": 18}, "field": [{"id": g.current(), "name": "A"}]}
	g._sanitize()
	var old_t: Array = g.champ_table(g.save.champ.get("C_champ", {"points": {}}))
	check(old_t.is_empty() or old_t[0].name == "You", "an older season without finishes still ranks by points", old_t)
	print("CHAMP TESTS ", "OK" if fails == 0 else "FAILED (%d)" % fails)
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
