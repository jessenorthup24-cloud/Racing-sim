extends SceneTree
## Trophy card tests (build 142): the 50 cards load with art, race results earn the right cards
## once each, pay their reward and queue the reveal, and the save keeps them through a reload.
##   godot --headless --path . -s tools/test_trophies.gd

const GameS = preload("res://scripts/game.gd")
const Trophies = preload("res://scripts/trophies.gd")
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


func _fresh() -> void:
	if g:
		g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	g = GameS.new()
	root.add_child(g)
	g.set_meta("test_no_race", true)
	g.give_car(g.starter_choices()[0])
	g.save.starter = true


func _race(pos: int, extra := {}, pend := {}) -> Dictionary:
	g.start_event(g.event("D_sprint"))
	for k in pend:
		g.pending[k] = pend[k]
	var p: Dictionary = g.pending
	var rows := []
	for i in p.field.size() + 1:
		rows.append({"name": "You" if i + 1 == pos else "AI%d" % i, "pos": i + 1, "player": i + 1 == pos})
	var r := {"position": pos, "best_lap": 150.0, "damage": {}, "contacts": 1, "medal": 0, "order": rows, "distance": 6000.0, "grid": 5, "fastest": false}
	for k in extra:
		r[k] = extra[k]
	return g.finish_race(r)


func _run() -> void:
	var defs := Trophies.defs()
	check("50 cards", defs.size() == 50, defs.size())
	var ids := {}
	var names := {}
	var art_ok := true
	var keys_ok := true
	for c in defs:
		ids[c.id] = true
		names[c.title] = true
		if not ResourceLoader.exists(str(c.art)):
			art_ok = false
			print("  missing art ", c.art)
	check("ids and headlines unique", ids.size() == 50 and names.size() == 50)
	check("no car names on the cards", defs.all(func(c): return not c.has("name")))
	check("every card has its picture", art_ok)
	_fresh()
	for c in defs:
		var v = Trophies.value(g, str(c.key))
		if not (v is int):
			keys_ok = false
	check("every trophy stat reads", keys_ok)
	check("fresh save: nothing collected", g.save.trophies.is_empty() and g.save.trophy_new.is_empty())
	# first race: card #01 (start a race)
	var m0: int = g.money()
	var out := _race(4)
	check("first race earns card #01", "tc01" in g.save.trophies and "tc01" in g.save.trophy_new, g.save.trophies)
	check("its reward is paid and listed", out.lines.any(func(l): return str(l[0]) == "Trophy card: Brass-Era Tourer") and g.money() - m0 >= 2500, out.lines)
	check("result carries the new card", "tc01" in out.get("cards", []))
	out = _race(4)
	check("a card is earned once", g.save.trophies.count("tc01") == 1 and not "tc01" in out.get("cards", []))
	# a win with manual gears, no assists, no nitrous, on Riviera at the back of the grid, in fog
	g.save.settings.auto_gears = false
	g.save.settings["abs"] = false
	g.save.settings.tc = false
	var p_field: int = g.event("D_sprint").field
	out = _race(1, {"grid": p_field + 1, "contacts": 0, "nos_used": 0, "top_kmh": 140}, {"track": "riviera", "weather": "fog", "laps": 5})
	for want in [["tc19", "back of the grid win"], ["tc47", "manual gears win"], ["tc37", "no assists win"], ["tc43", "no nitrous win"], ["tc08", "Riviera win"], ["tc12", "fog win"], ["tc18", "5 lap win"], ["tc44", "class D win"], ["tc03", "clean, undamaged 3+ laps"]]:
		check("earned: " + want[1], want[0] in g.save.trophies)
	check("not earned yet: 200 mph", not "tc21" in g.save.trophies)
	out = _race(2, {"top_kmh": 330, "nos_used": 3, "rewinds": 1, "damage": {"body": 0.9, "engine": 0.6}})
	check("earned: 200 mph, rewind, wrecked", "tc21" in g.save.trophies and "tc30" in g.save.trophies and "tc32" in g.save.trophies, g.save.trophies)
	check("not earned: 350 km/h", not "tc50" in g.save.trophies)
	check("top speed kept", int(g.save.stats.top_kmh) == 330 and int(g.save.stats.nos) == 3)
	check("a loss ends the win streak", int(g.save.stats.win_streak) == 0)
	for i in 3:
		_race(1)
	check("three wins in a row: Stratosphere", "tc24" in g.save.trophies, g.save.stats.best_streak)
	# a card reached in the menu (owning cars) is collected by claim
	var before: int = g.save.trophies.size()
	for c in g.cars.slice(0, 12):
		if not g.owned(c.id):
			g.give_car(c.id)
	var got := Trophies.claim(g)
	check("own 10 cars: Dakar Nine from claim", got.any(func(c): return c.id == "tc34") and g.save.trophies.size() > before)
	# fully upgraded car
	var car: String = g.current()
	for cat in GameS.Perf.UPGRADES:
		if not g.save.owned[car].has("upgrades"):
			g.save.owned[car].upgrades = {}
		g.save.owned[car].upgrades[cat] = 3
	Trophies.claim(g)
	check("full upgrades: Two-J Supreme", "tc41" in g.save.trophies)
	# reload: kept, junk dropped
	g.save.trophies.append("bogus")
	g.save.trophy_new.append("tc50")   # not collected: can't be waiting for a reveal
	g.save_game()
	var keep: Array = g.save.trophies.duplicate()
	g.free()
	g = GameS.new()
	root.add_child(g)
	check("save keeps the album", g.save.trophies.size() == keep.size() - 1 and not "bogus" in g.save.trophies and not "tc50" in g.save.trophy_new)
	check("collection value adds up", Trophies.earned(g) > 0)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(stash[p])
	print("TROPHY TESTS %s (%d failed)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
