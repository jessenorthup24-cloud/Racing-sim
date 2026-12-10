extends SceneTree
## Career logic tests: every event type's payout and bookkeeping, a full championship (won and
## retired from), dailies, medals, goals, levels, selling, and refunds for retired cars.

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


func _order(field: Array, player_pos: int) -> Array:
	var rows := []
	var names := []
	for f in field:
		names.append(f.name)
	var k := 0
	for p in range(1, names.size() + 2):
		if p == player_pos:
			rows.append({"name": "You", "pos": p, "player": true})
		elif k < names.size():
			rows.append({"name": names[k], "pos": p, "player": false})
			k += 1
	return rows


func _finish(pos: int, extra := {}) -> Dictionary:
	var p: Dictionary = g.pending
	var r := {"position": pos, "best_lap": 150.0, "damage": {}, "contacts": 0, "medal": 0, "order": _order(p.field, pos), "distance": 6000.0, "grid": 5, "fastest": false}
	for k in extra:
		r[k] = extra[k]
	return g.finish_race(r)


func _run() -> void:
	_fresh()
	var car: String = g.current()
	# single race: win pays the purse plus first-completion bonus and bonuses
	var e: Dictionary = g.event("D_sprint")
	var m0: int = g.money()
	g.start_event(e)
	check("race starts with a field", g.pending.field.size() == e.field and g.pending.mode == "race")
	var out := _finish(1, {"fastest": true})
	check("race win pays", g.money() > m0 + e.reward, out.notes)
	check("race win recorded", g.save.career.D_sprint.done and int(g.save.stats.wins) == 1)
	# repeat: no second completion bonus
	m0 = g.money()
	g.start_event(e)
	out = _finish(1)
	check("repeat pays less (no first bonus)", g.money() - m0 < int(e.reward * 1.5) and not "First completion bonus" in out.notes, g.money() - m0)
	# rewinds: two uses take 30% off the race's credits
	g.start_event(e)
	out = _finish(1)
	var full: int = out.earned
	g.start_event(e)
	out = _finish(1, {"rewinds": 2})
	var cut: int = out.earned
	check("two rewinds take 30%", absi(cut - int(full * 0.7)) <= 2 and out.notes.any(func(n): return str(n).begins_with("2 rewinds used")), [full, cut, out.notes])
	# endurance: tyres on, longer, pays more than a sprint
	var en: Dictionary = g.event("D_endurance")
	g.start_event(en)
	check("endurance has tyre wear", g.pending.get("tyres", false) and int(g.pending.laps) >= 5 and en.reward > e.reward * 2)
	out = _finish(1)
	check("endurance win recorded", g.save.career.D_endurance.done)
	# quick race pay grows with laps
	g.start_quick("riviera", 1, 5, 1)
	var r1: int = g.pending.reward
	g.start_quick("riviera", 5, 5, 1)
	check("quick race pay grows with laps", g.pending.reward > r1 * 1.6)
	# duel: loss pays a little, win pays the purse
	e = g.event("D_duel")
	g.start_event(e)
	check("duel has the rival", g.pending.field.size() == 1 and g.pending.field[0].name == GameS.RIVALS.D)
	out = _finish(2)
	check("duel loss: not done", not g.save.career.get("D_duel", {}).get("done", false))
	g.start_event(e)
	out = _finish(1)
	check("duel win: done", g.save.career.D_duel.done)
	# comeback: top 3 from the back
	e = g.event("D_comeback")
	g.start_event(e)
	check("comeback grid is the back", g.pending.grid == "back")
	out = _finish(5, {"grid": 11})
	check("comeback P5 fails", not out.success)
	g.start_event(e)
	out = _finish(3, {"grid": 11})
	check("comeback P3 succeeds", out.success and g.save.career.D_comeback.done)
	# clean race: any contact fails, and it is wet
	e = g.event("D_clean")
	g.start_event(e)
	check("clean race is wet", g.pending.weather == "wet")
	out = _finish(1, {"contacts": 2})
	check("clean with contact fails", not out.success)
	g.start_event(e)
	out = _finish(2)
	check("clean P2 no contact succeeds", out.success)
	# time trial: medals
	e = g.event("D_tt")
	g.start_event(e)
	out = _finish(0, {"medal": 3})
	check("hot lap gold", out.success and int(g.save.career.D_tt.medal) == 3 and int(g.save.stats.golds) == 1)
	g.start_event(e)
	out = _finish(0, {"medal": 3})
	check("gold again does not count twice", int(g.save.stats.golds) == 1)
	# championship: four rounds, win them all
	e = g.event("D_champ")
	for rnd in 4:
		g.start_event(e)
		check("champ round %d on %s" % [rnd + 1, e.tracks[rnd]], g.pending.track == e.tracks[rnd] and g.pending.round == rnd)
		if rnd == 2:
			check("champ round 3 is wet", g.pending.weather == "wet")
		out = _finish(1)
	check("champ won", out.champ.get("final", 0) == 1 and g.save.career.D_champ.done and int(g.save.stats.titles) == 1, out.champ)
	check("champ cleared from in-progress", not g.save.champ.has("D_champ"))
	check("title goal paid", "title1" in g.save.goals_claimed)
	# championship again, retiring from every round: last, no title bonus
	var t0 := int(g.save.stats.titles)
	for rnd in 4:
		g.start_event(e)
		var rows := _order(g.pending.field, 99).filter(func(x): return not x.player)
		for i in rows.size():
			rows[i].pos = i + 1
		out = g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 0, "order": rows, "distance": 900.0, "grid": 5, "fastest": false})
	check("retired season is last", out.champ.get("final", 0) == e.field + 1 and int(g.save.stats.titles) == t0, out.champ)
	# dailies
	var dl: Array = g.dailies()
	check("three dailies", dl.size() == 3)
	m0 = g.money()
	g.start_daily(dl[0])
	out = _finish(1)
	check("daily win completes it", g.dailies()[0].done and g.money() > m0)
	# quick race and practice
	g.start_quick("lakeside_r", 2, 5, 2, "random")
	check("quick race", g.pending.mode == "quick" and g.pending.weather in ["dry", "wet"] and g.pending.field.size() == 5)
	g.start_quick("lakeside", 2, 0, 1, "dry")
	check("no opponents is practice", g.pending.mode == "practice")
	# levels and goals
	check("xp and level", int(g.save.xp) > 0 and g.level() >= 2, "xp %d level %d" % [g.save.xp, g.level()])
	check("goals claimed", g.save.goals_claimed.size() >= 3, g.save.goals_claimed)
	# upgrades, sell
	g.add_money(5000000)
	var other: String = g.cars[100].id
	g.buy(other)
	g.upgrade(other, "engine")
	var resale: int = g.resale(other)
	m0 = g.money()
	check("sell", g.sell(other) and g.money() == m0 + resale and not g.owned(other))
	check("cannot sell the last car", not g.sell(g.current()))
	check("cannot buy without money", (func():
		g.save.money = 0
		return not g.buy(g.cars[200].id)).call())
	# retired cars are refunded on load
	g.save.owned["RaceCar_092"] = {"upgrades": {"engine": 2}, "tune": {}, "damage": {}}
	g.save.money = 1000
	g.save_game()
	g.free()
	g = GameS.new()
	root.add_child(g)
	check("retired car refunded", not g.owned("RaceCar_092") and int(g.refund.total) > 5000000 and int(g.save.money) == 1000 + int(g.refund.total), g.refund)
	# a car that cannot afford its repair can still race
	print("CAREER TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
