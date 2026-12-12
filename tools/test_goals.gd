extends SceneTree

const Perf = preload("res://scripts/perf.gd")
## Goals for the drift and drag campaigns and the Series (update 41): counted from the save,
## so runs done before the update count too, and each pays once.

const GameS = preload("res://scripts/game.gd")
const Variants = preload("res://scripts/variants.gd")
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
	# finishing the last career event of a class says so, once (update 42)
	g.set_meta("test_no_race", true)
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	for e in g.events():
		if e.cls == "D" and e.id != "D_sprint":
			g.save.career[e.id] = {"done": true, "best": 1}
	check("tier not done with one left", not g.career_tier_done("D"))
	g.start_event(g.event("D_sprint"))
	var out: Dictionary = _finish(g, 2)
	check("no tier banner when the last event is not won", not out.has("tier_done"))
	g.start_event(g.event("D_sprint"))
	out = _finish(g, 1)
	check("tier banner on the last event", out.has("tier_done") and str(out.tier_done.title) == "Club tier complete" and str(out.tier_done.sub).contains("Amateur"), out.get("tier_done"))
	g.start_event(g.event("D_sprint"))
	out = _finish(g, 1)
	check("tier banner only once", not out.has("tier_done"))
	# the fourth daily: a drift run or a drag race, kept out of the campaigns (update 43)
	var ds: Array = g.dailies()
	check("four dailies", ds.size() == 4, ds.size())
	var side: Dictionary = ds[3]
	check("fourth is drift or drag", side.type in ["drift", "drag"] and Variants.valid(side.variant), [side.type, side.variant])
	var drift_d := {"id": "t_drift", "type": "drift", "track": "lakeside", "secs": 75, "targets": [1000, 2000, 3000], "reward": 5000, "time": "day", "weather": "dry"}
	var drag_d := {"id": "t_drag", "type": "drag", "track": "dragway", "dist": 402.34, "spot": 0.5, "sharp": 0.6, "tier": 0, "boss": false, "cls": "D", "reward": 5000, "time": "dusk", "weather": "dry"}
	var drift_before: Dictionary = g.save.drift.duplicate(true)
	var drag_before: Dictionary = g.save.drag.duplicate(true)
	g.start_daily(drift_d)
	check("daily drift starts a drift run", g.pending.mode == "drift" and g.pending.daily == "t_drift" and int(g.pending.secs) == 75 and not g.pending.has("drift"))
	var m1: int = g.money()
	out = g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 1, "order": [], "distance": 900.0, "drift_score": 1200})
	check("bronze is not enough", not out.success and not "t_drift" in g.save.daily.done)
	g.start_daily(drift_d)
	out = g.finish_race({"position": 0, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 2, "order": [], "distance": 900.0, "drift_score": 2200})
	check("silver completes it and pays", out.success and "t_drift" in g.save.daily.done and g.money() > m1)
	check("drift campaign untouched", g.save.drift == drift_before)
	g.start_daily(drag_d)
	check("daily drag starts a drag run with a rival", g.pending.mode == "drag" and g.pending.field.size() == 1 and float(g.pending.dist) > 400.0)
	out = g.finish_race({"position": 1, "best_lap": 0.0, "damage": {}, "contacts": 0, "medal": 0, "order": [], "distance": 402.0, "drag_won": true, "drag_et": 14.2})
	check("a drag win completes it", out.success and "t_drag" in g.save.daily.done)
	check("drag campaign untouched", g.save.drag == drag_before)
	# AI level per event (update 45)
	g.set_setting("difficulty", 1)
	check("event follows the setting until set", g.event_diff("D_night") == 1)
	g.set_event_diff("D_night", 3)
	check("event keeps its own level", g.event_diff("D_night") == 3 and g.event_diff("D_tt") == 1)
	g.start_event(g.event("D_night"))
	check("the race runs on it", int(g.pending.diff) == 3 and g.pending.field.all(func(f): return float(f.skill) >= 0.94), g.pending.field.map(func(f): return f.skill))
	var pay_pro := int(_finish(g, 2).lines[0][1])
	g.set_event_diff("D_night", 0)
	g.start_event(g.event("D_night"))
	var pay_easy := int(_finish(g, 2).lines[0][1])
	check("pay follows the event's level", pay_pro > pay_easy * 1.8, [pay_pro, pay_easy])
	g.start_quick("riviera", 2, 5, 3)
	var qp := int(_finish(g, 2).lines[0][1])
	g.start_quick("riviera", 2, 5, 0)
	var qe := int(_finish(g, 2).lines[0][1])
	check("quick race pays on its own level", qp > qe * 1.8, [qp, qe])
	g.set_event_diff("D_champ", 2)
	g.start_event(g.event("D_champ"))
	g.set_event_diff("D_champ", 0)
	check("a championship keeps the level it started on", g.event_diff("D_champ") == 2 and int(g.pending.diff) == 2)
	g.save.event_diff["junk"] = "x"
	g.save.event_diff["big"] = 9
	g._sanitize()
	check("bad levels cleaned", not g.save.event_diff.has("junk") and int(g.save.event_diff.big) == 3)
	# saved tunes (build 46)
	var cid: String = g.current()
	g.save.owned[cid].tune = Perf.preset_tune(g.base(cid), 3, 0.0)
	g.save_tune_slot(cid, 0)
	g.set_tune(cid, "steer", 22.0)
	g.save_tune_slot(cid, 2)
	var ts: Array = g.tune_slots(cid)
	check("three slots, drift and custom saved", ts.size() == 3 and str(ts[0].name) == "Drift" and (ts[1] as Dictionary).is_empty() and str(ts[2].name) == "Custom", ts)
	g.save.owned[cid].tune = {}
	check("load an empty slot does nothing", not g.load_tune_slot(cid, 1) and g.entry(cid).tune.is_empty())
	check("load restores the drift tune", g.load_tune_slot(cid, 0) and float(g.entry(cid).tune.steer) == 40.0 and int(g.entry(cid).tune.preset) == 3)
	g.set_tune(cid, "steer", 30.0)
	check("editing after load leaves the slot alone", float(g.tune_slots(cid)[0].tune.steer) == 40.0)
	g.save.owned[cid].tunes = [{"name": "A", "tune": {"steer": "25"}}, "junk", 5, {"name": "x"}]
	g._sanitize()
	ts = g.tune_slots(cid)
	check("bad slots cleaned", ts.size() == 3 and float(ts[0].tune.steer) == 25.0 and (ts[1] as Dictionary).is_empty() and (ts[2] as Dictionary).is_empty(), ts)
	g.clear_tune_slot(cid, 0)
	check("clear a slot", (g.tune_slots(cid)[0] as Dictionary).is_empty())
	# career story (build 48)
	g.save.career = {}
	var all_cls := true
	for c in Perf.CLASSES:
		all_cls = all_cls and GameS.STORY.has(c.id)
	check("a chapter for every class", all_cls)
	check("chapter 1 open from the start", g.story_chapter("D").open and not g.story_chapter("D").done)
	check("chapter 2 waits for the club tier", not g.story_chapter("C").open and g.story_chapter("C").prev == "Club")
	for e in g.events():
		if e.cls == "D":
			g.save.career[e.id] = {"done": true, "best": 1}
	check("finishing the club tier opens chapter 2", g.story_chapter("D").done and g.story_chapter("C").open)
	var words := ""
	for c in GameS.STORY:
		words += " " + (str(GameS.STORY[c].title) + " " + str(GameS.STORY[c].intro) + " " + str(GameS.STORY[c].close)).to_lower()
	var bad := []
	for w in ["ghost", "spirit", "curse", "fortune", "seance", "séance", "occult", "magic", "haunt", "witch", "demon", "devil", "omen", "tarot", "psychic", " he ", " she ", " his ", " her "]:
		if w in words:
			bad.append(w)
	check("story stays grounded", bad.is_empty(), bad)
	# the story's rival in career fields (build 50)
	g.start_event(g.event("D_sprint"))
	check("no Varga in the club class", not g.pending.field.any(func(f): return f.name == "M. Varga"))
	var ccar := ""
	for c in g.cars:
		if g.base(c.id).pi >= 430 and g.base(c.id).pi <= 480:
			ccar = c.id
			break
	g.give_car(ccar)
	g.set_current(ccar)
	g.start_event(g.event("C_sprint"))
	var vn: Array = g.pending.field.filter(func(f): return f.name == "M. Varga")
	var top := 0.0
	for f in g.pending.field:
		if f.name != "M. Varga":
			top = maxf(top, float(f.skill))
	check("Varga races once in an amateur field, as its quickest", vn.size() == 1 and float(vn[0].skill) >= top, g.pending.field.map(func(f): return [f.name, f.skill]))
	out = _finish(g, 1)
	check("results say you beat Varga", "Ahead of Varga" in out.notes, out.notes)
	g.start_event(g.event("C_sprint"))
	out = _finish(g, g.pending.field.size() + 1)
	check("results say Varga beat you", "Varga finished ahead" in out.notes, out.notes)
	# favourite songs (build 47)
	g.name = "Game"
	await process_frame
	var mu = root.get_node_or_null("Music")
	check("music player made", mu != null)
	var n_songs: int = mu.TRACKS.size()
	check("all songs on by default", mu.enabled().size() == n_songs, mu.enabled().size())
	g.save.settings.songs_off = ["boulevard", "corniche"]
	mu.songs_changed()
	check("off songs left out of the shuffle", mu.enabled().size() == n_songs - 2 and not "boulevard" in mu._order and not "corniche" in mu._order and mu._order.size() == n_songs - 2, mu._order)
	var all_off: Array = []
	for t in mu.TRACKS:
		all_off.append(str(t[0]))
	all_off.append_array(["junk", "corniche"])
	g.save.settings.songs_off = all_off
	g._sanitize()
	check("all off is cleaned back to all on", (g.setting("songs_off") as Array).is_empty() and mu.enabled().size() == n_songs, g.setting("songs_off"))
	g.save.settings.songs_off = ["junk", "neon_drift", "neon_drift"]
	g._sanitize()
	check("unknown and repeated songs cleaned", g.setting("songs_off") == ["neon_drift"], g.setting("songs_off"))
	g.save.settings.songs_off = "x"
	g._sanitize()
	check("bad songs setting cleaned", g.setting("songs_off") == [])
	print("GOALS TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	g.queue_free()
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()


func _finish(g, pos: int) -> Dictionary:
	var names := []
	for f in g.pending.field:
		names.append(f.name)
	var rows := []
	var k := 0
	for p in range(1, names.size() + 2):
		if p == pos:
			rows.append({"name": "You", "pos": p, "player": true})
		elif k < names.size():
			rows.append({"name": names[k], "pos": p, "player": false})
			k += 1
	return g.finish_race({"position": pos, "best_lap": 150.0, "damage": {}, "contacts": 0, "medal": 0, "order": rows, "distance": 6000.0, "grid": 5, "fastest": false})
