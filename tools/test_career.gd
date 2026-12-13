extends SceneTree
## Career logic tests: every event type's payout and bookkeeping, a full championship (won and
## retired from), dailies, medals, goals, levels, selling, and refunds for retired cars.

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


func _uniq(a: Array) -> int:
	var d := {}
	for x in a:
		d[x] = true
	return d.size()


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
	check("four dailies", dl.size() == 4 and ["drift", "drag"].has(str(dl[3].type)))
	m0 = g.money()
	g.start_daily(dl[0])
	out = _finish(1)
	check("daily win completes it", g.dailies()[0].done and g.money() > m0)
	# quick race and practice
	g.start_quick("lakeside_r@night-wet", 2, 5, 2)
	check("quick race on a variant", g.pending.mode == "quick" and g.pending.track == "lakeside_r" and g.pending.weather == "wet"
		and g.pending.time == "night" and g.pending.variant == "lakeside_r@night-wet" and g.pending.field.size() == 5, g.pending.get("variant"))
	g.start_quick("lakeside", 2, 0, 1)
	check("no opponents is practice", g.pending.mode == "practice" and g.pending.time == "day" and g.pending.weather == "dry")
	# track variants: 18 a circuit, the base open, a podium opens the next ones
	var V = preload("res://scripts/variants.gd")
	check("18 variants a circuit, all distinct", V.all_for("marina").size() == 18 and _uniq(V.all_for("marina")) == 18)
	check("every variant id reads back", V.all_for("neon").all(func(x): return V.valid(x)))
	g.save.variants.clear()
	check("base open, others shut", g.variant_unlocked("corniche") and not g.variant_unlocked("corniche@night-dry")
		and not g.variant_unlocked("corniche_r") and not g.variant_unlocked("corniche@dusk-wet"))
	check("club sprint runs at the circuit's own time, dry", (func():
		g.start_event(g.event("D_sprint"))
		return g.pending.time == V.NATIVE[str(g.pending.track).trim_suffix("_r")] and g.pending.weather == "dry" and g.pending.variant == g.pending.track).call())
	check("a D car cannot start a class R event", (func():
		g.pending = {}
		g.start_event(g.event("R_night"))
		return g.pending.is_empty() and not g.class_ok(g.current(), "R") and not g.class_ok(g.current(), "S")).call())
	var d_car: String = g.current()
	var r_car: String = g.cars.filter(func(x): return int(x.pi) >= 800)[0].id
	g.give_car(r_car)
	g.set_current(r_car)
	check("class limits are both ends", g.class_ok(r_car, "R") and not g.class_ok(r_car, "S") and not g.class_ok(r_car, "D") and g.cars_in_class("R") == [r_car])
	check("legends night race is night in the rain", (func():
		g.start_event(g.event("R_night"))
		return g.pending.time == "night" and g.pending.weather == "wet" and g.pending.variant.ends_with("@night-wet")).call(), g.pending.get("variant"))
	check("class R rivals are all class R", g.pending.field.all(func(f): return int(g.base(f.id).pi) >= 800), g.pending.field.map(func(f): return int(g.base(f.id).pi)))
	g.set_current(d_car)
	g.sell(r_car)
	# build 103: upgrades raise a car's PI inside its own class and never take it out
	var all_up := {}
	for k in Perf.UPGRADES:
		all_up[k] = 3
	var left := []
	var tops := {}
	for x in g.cars:
		var r := Perf.rating(x, Perf.build(x, all_up))
		if Perf.pi_class(r).id != str(x.cls) or r <= int(x.pi):
			left.append("%s %d->%d" % [x.id, int(x.pi), r])
		tops[x.cls] = maxi(int(tops.get(x.cls, 0)), r)
	check("every car fully upgraded stays in its class, higher than stock", left.is_empty(), left.slice(0, 6))
	check("the quickest car of each class tops out at the class limit", Perf.CLASSES.all(func(c): return int(tops.get(c.id, 0)) == int(c.max)), tops)
	var steps_ok := true
	var stepped := {}
	for cat in ["engine", "tires", "weight", "aero", "brakes", "suspension", "gearbox"]:
		for lv in range(1, 4):
			var nx := stepped.duplicate()
			nx[cat] = lv
			if g.pi_with(d_car, nx) < g.pi_with(d_car, stepped):
				steps_ok = false
			stepped = nx
	check("each part in the garage raises PI or keeps it", steps_ok and g.pi_with(d_car, stepped) > g.pi(d_car), [g.pi(d_car), g.pi_with(d_car, stepped)])
	var d_cls: String = g.cls(d_car).id
	g.save.owned[d_car].upgrades = all_up.duplicate()
	g._pi_cache.clear()
	g.save_game()
	g.free()
	g = GameS.new()
	root.add_child(g)
	check("a saved, fully upgraded car loads in its own class", g.cls(d_car).id == d_cls and g.class_ok(d_car, d_cls) and g.pi(d_car) > int(g.base(d_car).pi), [d_cls, g.pi(d_car)])
	var opp: Array = g.opponents(d_car, 7, 0.9, 11)
	var cd: Dictionary = Perf.CLASSES[Perf.class_index(d_cls)]
	check("rivals of a fully upgraded car are in its class and fit parts to keep up", opp.size() == 7 and opp.all(func(f):
		var r := Perf.rating(g.base(f.id), Perf.build(g.base(f.id), f.get("up", {}), {}))
		return r >= int(cd.min) and r <= int(cd.max)) and opp.any(func(f): return not f.get("up", {}).is_empty()),
		opp.map(func(f): return [f.id, f.get("pi", g.base(f.id).pi)]))
	var conds_ok := true
	for ev in g.events():
		if ev.conds.size() != ev.tracks.size() or not V.valid(g.event_variant(ev, ev.tracks.size() - 1)) or (ev.type == "tt" and g.event_weather(ev) != "dry"):
			conds_ok = false
	check("every event has conditions for every round", conds_ok)
	var kinds := {}
	for ev in g.events():
		for i in ev.tracks.size():
			kinds[g.event_time(ev, i) + "-" + g.event_weather(ev, i)] = true
	check("the career covers every time and weather", kinds.size() == 9, kinds.keys())
	check("dailies carry a variant", g.dailies().all(func(d): return V.valid(d.variant) and d.variant.begins_with(d.track)))
	g.start_quick("corniche", 2, 5, 1)
	out = _finish(4)
	check("fourth opens nothing", not g.variant_unlocked("corniche@night-dry") and not "corniche" in g.save.variants)
	g.start_quick("corniche", 2, 5, 1)
	out = _finish(3)
	check("podium opens the next five", g.variant_unlocked("corniche@night-dry") and g.variant_unlocked("corniche@day-dry")
		and g.variant_unlocked("corniche@dusk-wet") and g.variant_unlocked("corniche@dusk-fog") and g.variant_unlocked("corniche_r")
		and not g.variant_unlocked("corniche@night-wet") and g.variants_open("corniche") >= 6, out.notes)
	check("unlock is in the notes", out.notes.any(func(n): return str(n).begins_with("Unlocked on")), out.notes)
	g.start_quick("corniche@night-dry", 2, 5, 1)
	out = _finish(1, {"best_lap": 99.0})
	check("night podium opens night rain, fog and reverse", g.variant_unlocked("corniche@night-wet") and g.variant_unlocked("corniche_r@night-dry"))
	check("records are kept per variant", g.save.records.has("corniche@night-dry|" + g.cls(g.current()).id) and float(g.save.records["corniche@night-dry|" + g.cls(g.current()).id]) == 99.0)
	g.start_quick("corniche@night-wet", 2, 0, 1)
	out = _finish(1)
	check("practice opens nothing", not g.variant_unlocked("corniche_r@night-wet"))
	var shut_ev := {}
	for ev in g.events():
		if ev.type == "race" and not ev.get("tyres", false) and not g.variant_unlocked(g.event_variant(ev)):
			shut_ev = ev
			break
	var keep_car: String = g.current()
	var ec: Dictionary = preload("res://scripts/perf.gd").CLASSES[preload("res://scripts/perf.gd").class_index(shut_ev.cls)]
	var fit_car: String = g.cars.filter(func(x): return int(x.pi) >= int(ec.min) and int(x.pi) <= int(ec.max))[0].id
	if not g.owned(fit_car):
		g.give_car(fit_car)
	g.set_current(fit_car)
	g.start_event(shut_ev)
	var av: String = g.pending.variant
	out = _finish(2)
	check("a career podium opens its variant in quick race", g.variant_unlocked(av) and out.notes.any(func(n): return str(n).begins_with("Unlocked on")), [av, out.notes])
	g.set_current(keep_car)
	if fit_car != keep_car:
		g.sell(fit_car)
	g.save.variants.append("nowhere@day-dry")
	g.save.variants.append("corniche")
	g._sanitize()
	check("unknown and doubled variants are dropped", not "nowhere@day-dry" in g.save.variants and g.save.variants.count("corniche") == 1)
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
