extends SceneTree
## Save system tests: round trip, interrupted writes, damaged files, old formats, bad values.
## Runs against user:// and puts back whatever save was there before.

const GameS = preload("res://scripts/game.gd")
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json", "user://save.damaged.json"]
var stash := {}
var fails := 0


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func _game() -> Node:
	var g: Node = GameS.new()
	root.add_child(g)   # _ready loads data and the save
	return g


## Same content, ignoring whether a number is stored as int or float.
func same(a, b) -> bool:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not same(a[k], b[k]):
				return false
		return true
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not same(a[i], b[i]):
				return false
		return true
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) < 1e-9
	return typeof(a) == typeof(b) and a == b


func check(name: String, ok: bool) -> void:
	print(("PASS  " if ok else "FAIL  ") + name)
	if not ok:
		fails += 1


func _diff(a, b, path: String) -> void:
	if a is Dictionary and b is Dictionary:
		for k in a:
			if not b.has(k):
				print("   missing ", path, "/", k)
			else:
				_diff(a[k], b[k], path + "/" + str(k))
		for k in b:
			if not a.has(k):
				print("   extra ", path, "/", k)
	elif a is Array and b is Array:
		for i in mini(a.size(), b.size()):
			_diff(a[i], b[i], path + "[%d]" % i)
	elif str(a) != str(b) or typeof(a) != typeof(b):
		if not ((a is float or a is int) and (b is float or b is int) and absf(float(a) - float(b)) < 1e-9):
			print("   differs ", path, ": ", a, " vs ", b)
		else:
			pass


func _wipe() -> void:
	for p in FILES:
		DirAccess.remove_absolute(p)


func _run() -> void:
	# 1. fresh start
	var g := _game()
	check("fresh save is new", g.load_source == "new" and g.save.owned.is_empty() and int(g.save.money) == 20000)
	# 2. a full round trip of everything the career writes
	var car: String = g.starter_choices()[0]
	g.give_car(car)
	g.save.starter = true
	g.add_money(500000)
	var other: String = g.cars[40].id
	check("buy", g.buy(other))
	check("upgrade", g.upgrade(other, "engine") and g.upgrade(other, "engine"))
	g.set_tune(other, "final", 1.07)
	g.set_setting("controls", "tilt")
	g.set_setting("steer_sens", 1.35)
	g.save.career["D_sprint"] = {"done": true, "best": 1, "medal": 0}
	g.save.champ["D_champ"] = {"round": 2, "points": {"You": 43, "K. Tanaka": 40}, "field": g.opponents(other, 4, 0.9, 7)}
	g.save.records["riviera|D"] = 171.234567
	g.save.xp = 12345
	g.save.goals_claimed = ["win1", "race25"]
	g.save.stats.distance = 123456.789
	g.save_game()
	var snap: Dictionary = g.save.duplicate(true)
	g.free()
	g = _game()
	check("round trip: main file used", g.load_source == "main")
	check("round trip: identical", same(snap, g.save))
	if not same(snap, g.save):
		_diff(snap, g.save, "")
	check("round trip: upgrades are ints", g.upgrade_level(other, "engine") == 2 and typeof(g.save.owned[other].upgrades.engine) == TYPE_INT)
	check("round trip: tilt + sensitivity", g.setting("controls") == "tilt" and absf(g.setting("steer_sens") - 1.35) < 1e-6)
	check("round trip: float precision", absf(float(g.save.records["riviera|D"]) - 171.234567) < 1e-9)
	check("round trip: championship kept", int(g.save.champ.D_champ.round) == 2)
	var money_before := int(g.save.money)
	g.free()
	# 3. killed while writing: main file cut short -> previous good copy (backup)
	var main_txt := FileAccess.get_file_as_string("user://save.json")
	var f := FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(main_txt.substr(0, main_txt.length() / 2))
	f.close()
	g = _game()
	check("truncated main -> backup used", g.load_source == "backup" and not g.save.owned.is_empty())
	check("truncated main -> damaged copy kept", FileAccess.file_exists("user://save.damaged.json"))
	check("truncated main -> main rewritten and readable", GameS._read_json("user://save.json") != null)
	g.free()
	# 4. killed between writing the temp file and swapping it in
	_wipe()
	g = _game()
	g.give_car(car)
	g.save.starter = true
	g.add_money(777)
	var tmp_txt: String = JSON.stringify(g.save, "", true, true)
	g.free()
	DirAccess.remove_absolute("user://save.json")
	f = FileAccess.open("user://save.tmp.json", FileAccess.WRITE)
	f.store_string(tmp_txt)
	f.close()
	g = _game()
	check("unfinished swap -> temp copy recovered", g.load_source == "recovered" and int(g.save.money) == 20777)
	g.free()
	# 5. garbage everywhere
	_wipe()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string("{not json at all")
	f.close()
	g = _game()
	check("garbage file -> new save, no crash", g.load_source == "new" and g.save.owned.is_empty())
	g.free()
	# 6. wrong types and stale data from an old version
	_wipe()
	var old := {"version": "0.1.0", "money": "lots", "owned": {"Car_067": {"upgrades": {"engine": 7.0}, "damage": {"body": 3.0}}, "NoSuchCar": {}},
		"current": "NoSuchCar", "starter": true, "career": [], "champ": {"X": {"round": 1, "points": {}, "field": [{"id": "Gone"}]}},
		"records": {"a|D": -1.0, "b|D": 99.5}, "daily": {"date": 20261210}, "stats": {"wins": 3.0},
		"settings": {"quality": 9, "fps": 45, "line": true, "controls": "joystick", "abs": "yes", "camera": 2.0}}
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	g = _game()
	check("old save: money falls back", int(g.save.money) == 20000)
	check("old save: unknown car dropped, current fixed", not g.save.owned.has("NoSuchCar") and g.save.current == "Car_067")
	check("old save: upgrade clamped", g.upgrade_level("Car_067", "engine") == 3)
	check("old save: damage clamped", float(g.save.owned.Car_067.damage.body) == 1.0)
	check("old save: broken champ dropped", g.save.champ.is_empty())
	check("old save: bad record dropped", not g.save.records.has("a|D") and g.save.records.has("b|D"))
	check("old save: stats merged", int(g.save.stats.wins) == 3 and g.save.stats.has("races"))
	check("old save: settings sane", int(g.setting("quality")) <= 2 and not g.save.settings.has("fps") and g.setting("line") == "full" and g.setting("controls") == "buttons" and g.setting("abs") == true and int(g.setting("camera")) == 2)
	check("old save: new fields present", g.save.has("xp") and g.save.goals_claimed is Array)
	check("old save: wheel and vibration defaults", int(g.setting("haptics_level")) == 2 and absf(float(g.setting("wheel_sens")) - 1.0) < 1e-6)
	g.free()
	# 6a. the steering wheel and vibration strength (update 110) keep, and bad values are fixed
	_wipe()
	g = _game()
	g.set_setting("controls", "wheel")
	g.set_setting("wheel_sens", 1.4)
	g.set_setting("haptics_level", 3)
	g.save.settings.touch_layout = {"wheel": {"x": 0.12, "y": 0.8, "s": 1.2}}
	g.save_game()
	g.free()
	g = _game()
	check("wheel: steering mode kept", g.setting("controls") == "wheel" and absf(float(g.setting("wheel_sens")) - 1.4) < 1e-6)
	check("wheel: vibration strength kept", int(g.setting("haptics_level")) == 3)
	check("wheel: moved wheel kept", (g.setting("touch_layout") as Dictionary).has("wheel"))
	g.save.settings.haptics_level = 9
	g.save.settings.wheel_sens = 7.0
	g.save_game()
	g.free()
	g = _game()
	check("wheel: bad values clamped", int(g.setting("haptics_level")) == 3 and absf(float(g.setting("wheel_sens")) - 2.0) < 1e-6)
	# build 138: the cockpit camera (4) survives a reload; horizon tilt defaults to Full and clamps
	check("horizon tilt: defaults to Full", int(g.setting("tilt_horizon")) == 2)
	g.set_setting("camera", 4)
	g.set_setting("tilt_horizon", 1)
	g.save_game()
	g.free()
	g = _game()
	check("camera: cockpit kept after reload", int(g.setting("camera")) == 4)
	check("horizon tilt: Half kept", int(g.setting("tilt_horizon")) == 1)
	g.save.settings.tilt_horizon = 7
	g.save.settings.camera = 9
	g.save_game()
	g.free()
	g = _game()
	check("horizon tilt, camera: bad values clamped", int(g.setting("tilt_horizon")) == 2 and int(g.setting("camera")) == 4)
	g.free()
	# 6b. lap records and ghosts from before the street circuits were reshaped (build 10) go, once
	_wipe()
	DirAccess.make_dir_recursive_absolute("user://ghosts")
	for gname in ["riviera_A.ghost", "oldcity_r_B.ghost", "lakeside_A.ghost"]:
		var gf := FileAccess.open("user://ghosts/" + gname, FileAccess.WRITE)
		gf.store_8(1)
		gf.close()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"money": 5000, "owned": {"Car_067": {}}, "current": "Car_067", "starter": true, "records": {"riviera|A": 80.0, "oldcity_r|B": 90.0, "lakeside|A": 70.0}}))
	f.close()
	g = _game()
	check("reshaped circuits: old records dropped", not g.save.records.has("riviera|A") and not g.save.records.has("oldcity_r|B") and g.save.records.has("lakeside|A"))
	check("reshaped circuits: old ghosts dropped", not FileAccess.file_exists("user://ghosts/riviera_A.ghost") and not FileAccess.file_exists("user://ghosts/oldcity_r_B.ghost") and FileAccess.file_exists("user://ghosts/lakeside_A.ghost"))
	g.save.records["riviera|A"] = 75.0
	g.save_game()
	g.free()
	g = _game()
	check("reshaped circuits: new records kept", g.save.records.has("riviera|A"))
	g.free()
	DirAccess.remove_absolute("user://ghosts/lakeside_A.ghost")
	# 6c. rims (update 89): bought rims and the fitted one survive a reload; bad ones go
	_wipe()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"money": 5000, "owned": {"Car_067": {"rims": ["Car_011", "NoSuchRim", "Car_011", "Car_067"], "rim": "Car_011"}, "Car_118": {"rims": ["Car_263"], "rim": "Car_011"}}, "current": "Car_067", "starter": true}))
	f.close()
	g = _game()
	check("rims: bought rims kept, bad and repeated dropped", g.rims_owned("Car_067") == ["Car_011"])
	check("rims: fitted rim kept", g.rim("Car_067") == "Car_011")
	check("rims: a rim not bought for the car isn't fitted", g.rim("Car_118") == "" and g.rims_owned("Car_118") == ["Car_263"])
	g.add_money(10000)
	check("rims: buy and fit", g.fit_rim("Car_118", "Car_263") and g.rim("Car_118") == "Car_263")
	g.save_game()
	g.free()
	g = _game()
	check("rims: still fitted after reload", g.rim("Car_118") == "Car_263" and g.rim("Car_067") == "Car_011")
	g.free()
	# 6d. blocky cars retired (build 92): the car and rims taken from one are paid back
	_wipe()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"money": 1000, "owned": {"Car_219": {}, "Car_067": {"rims": ["Car_215", "Car_011"], "rim": "Car_215"}}, "current": "Car_219", "starter": true}))
	f.close()
	g = _game()
	check("retired: blocky car gone and paid back", not g.owned("Car_219") and int(g.save.money) == 1000 + 32500 + 600 and g.save.current == "Car_067")
	check("retired: its rim dropped, the other kept, none fitted", g.rims_owned("Car_067") == ["Car_011"] and g.rim("Car_067") == "")
	g.free()
	# 7. no cars at all -> starter offered again
	_wipe()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"money": 5000, "owned": {"Gone": {}}, "starter": true}))
	f.close()
	g = _game()
	check("no valid cars -> starter offered", g.save.starter == false and g.save.current == "")
	g.free()
	# 8. a purchase is saved as one step (money and car together)
	_wipe()
	g = _game()
	g.give_car(car)
	g.save.starter = true
	g.add_money(400000)
	var m0 := int(g.save.money)
	g.buy(other)
	g.free()
	g = _game()
	check("purchase atomic", g.owned(other) and int(g.save.money) == m0 - g.price(other))
	# 9. a whole career race result survives a restart
	g.pending = {"mode": "race", "event": "D_sprint", "track": "riviera", "laps": 2, "car": other, "field": [], "grid": "mid", "reward": 4000, "cls": "D", "goal": 0, "round": 0, "weather": "wet"}
	var out: Dictionary = g.finish_race({"position": 1, "best_lap": 160.5, "damage": {"body": 0.1}, "contacts": 0, "order": [], "distance": 6100.0, "grid": 5, "fastest": true})
	var after: Dictionary = g.save.duplicate(true)
	g.free()
	g = _game()
	check("race result persisted", same(after, g.save) and int(g.save.stats.wet_wins) == 1 and int(g.save.xp) > 0)
	if not same(after, g.save):
		_diff(after, g.save, "")
	print("RESULT notes ", out.notes, " xp ", out.xp, " level ", out.level)
	# 10. paint survives a restart; junk paint is dropped
	g.set_paint(other, "d81e2a", "metal")
	for oid in g.save.owned:
		if oid != other:
			g.save.owned[oid].paint = {"c": "zzzzzz", "f": "chrome"}
	g.save_game()
	g.free()
	g = _game()
	check("paint persisted", g.paint(other).c == "d81e2a" and g.paint(other).f == "metal")
	check("bad paint dropped", g.save.owned.values().filter(func(e): return e.has("paint") and e.paint.c == "zzzzzz").is_empty())
	# 11. backup code: round trip, damaged codes refused, restore keeps this phone's settings
	var code: String = g.backup_code()
	var snap2: Dictionary = g.save.duplicate(true)
	var rb: Dictionary = g.read_backup(code)
	check("backup code reads back", rb.ok and int(rb.data.money) == int(g.save.money))
	check("backup code: cut short refused", not g.read_backup(code.substr(0, code.length() - 12)).ok)
	check("backup code: wrong text refused", not g.read_backup("hello").ok)
	var tampered := code.replace(".%s." % code.split(".")[2], ".0000000000.")
	check("backup code: checksum checked", not g.read_backup(tampered).ok)
	g.add_money(-int(g.save.money) + 5)
	g.set_setting("units", "kmh")
	g.restore_backup(rb.data)
	check("restore: money back", int(g.save.money) == int(snap2.money))
	check("restore: settings kept", g.setting("units") == "kmh")
	g.free()
	g = _game()
	check("restore persisted", int(g.save.money) == int(snap2.money) and g.paint(other).c == "d81e2a")
	g.free()
	# 12. look-alike cars folded into one per body (build 12): owned ones become their twin
	_wipe()
	var lk := {"version": "0.9.0", "money": 1000, "starter": true, "current": "RaceCar_036",
		"owned": {"RaceCar_036": {"upgrades": {"engine": 2}, "paint": {"c": "112233", "f": "matte"}, "races": 4, "wins": 2},
			"Car_212": {"upgrades": {"engine": 1}}, "RaceCar_084": {}},
		"champ": {"S_champ": {"round": 1, "points": {"you": 10}, "field": [{"id": "RaceCar_036", "name": "A"}, {"id": "RaceCar_046", "name": "B"}]}}}
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(lk))
	f.close()
	g = _game()
	check("merged: look-alike gone from the dealer", not g.by_id.has("RaceCar_036") and g.by_id.has("RaceCar_046"))
	check("merged: owned look-alike becomes its twin", g.save.owned.has("RaceCar_046") and not g.save.owned.has("RaceCar_036"))
	check("merged: paint and upgrades carried", g.paint("RaceCar_046").c == "112233" and g.upgrade_level("RaceCar_046", "engine") == 2 and int(g.save.owned.RaceCar_046.wins) == 2)
	check("merged: current car follows", g.save.current == "RaceCar_046")
	check("merged: twin already owned is refunded", not g.save.owned.has("Car_212") and g.save.owned.has("RaceCar_084") and int(g.save.money) > 1000)
	check("merged: championship field kept", g.save.champ.has("S_champ") and str(g.save.champ.S_champ.field[0].id) == "RaceCar_046")
	g.free()
	g = _game()
	check("merged: settles once", g.merge_note.moved.is_empty() and g.save.owned.has("RaceCar_046"))
	g.free()
	# 13. grudges and the nemesis (update 104): kept across a reload, bad entries dropped
	_wipe()
	var rvs := {"version": "1.0.0", "money": 5000, "owned": {}, "nemesis": "K. Tanaka",
		"rivals": {"K. Tanaka": {"g": 0.72, "hits": 3, "passes": 2, "beaten": 1, "lost": 0, "races": 4},
			"M. Varga": {"g": 1.7, "hits": "x", "passes": -2},
			"Nobody Real": {"g": 0.5}, "E. Novak": "not a dict"}}
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(rvs))
	f.close()
	g = _game()
	check("rivals: kept", g.nemesis() == "K. Tanaka" and absf(g.grudge("K. Tanaka") - 0.72) < 1e-6 and int(g.save.rivals["K. Tanaka"].hits) == 3)
	check("rivals: bad values fixed", absf(g.grudge("M. Varga") - 1.0) < 1e-6 and int(g.save.rivals["M. Varga"].hits) == 0 and int(g.save.rivals["M. Varga"].passes) == 0)
	check("rivals: unknown names and broken entries dropped", not g.save.rivals.has("Nobody Real") and not g.save.rivals.has("E. Novak"))
	g.save_game()
	g.free()
	g = _game()
	check("rivals: round trip", g.nemesis() == "K. Tanaka" and absf(g.grudge("K. Tanaka") - 0.72) < 1e-6 and int(g.save.rivals["K. Tanaka"].passes) == 2)
	g.free()
	_wipe()
	f = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": "1.0.0", "money": 5000, "owned": {}, "nemesis": "L. Okafor", "rivals": {}}))
	f.close()
	g = _game()
	check("rivals: a nemesis with no grudge is cleared", g.nemesis() == "")
	g.free()
	# 14. how grudges move after a race, who becomes the nemesis, who's put on the grid
	check("nemesis: none below 0.5", GameS.pick_nemesis({"K. Tanaka": 0.45}, "") == "")
	check("nemesis: biggest from 0.5", GameS.pick_nemesis({"K. Tanaka": 0.55, "E. Novak": 0.7}, "") == "E. Novak")
	# build 149: a nemesis stays until the feud is settled; drivers settled lately are left out
	check("nemesis: kept until settled", GameS.pick_nemesis({"K. Tanaka": 0.5, "E. Novak": 0.9}, "K. Tanaka") == "K. Tanaka" \
		and GameS.pick_nemesis({"K. Tanaka": 0.0}, "K. Tanaka") == "K. Tanaka")
	check("nemesis: settled drivers skipped", GameS.pick_nemesis({"K. Tanaka": 0.9, "E. Novak": 0.6}, "", ["K. Tanaka"]) == "E. Novak")
	_wipe()
	g = _game()
	g.save.rivals = {"K. Tanaka": {"g": 0.48, "hits": 1, "passes": 1, "beaten": 1, "lost": 0, "races": 2}}
	g.save.nemesis = ""
	var order := [{"name": "You", "player": true, "pos": 1}, {"name": "K. Tanaka", "pos": 2}, {"name": "E. Novak", "pos": 3},
		{"name": "A. Rossi", "pos": 6}, {"name": "Nobody Real", "pos": 4}]
	var notes: Array = g.apply_rivals({"order": order, "rivals": {"gain": {"K. Tanaka": {"g": 0.1, "hits": 1, "passes": 0}}, "nemesis": ""}}, 1)
	# 0.48 - 0.05 fade + 0.1 hit + 0.07 for second place behind a win
	check("grudge: race gains", absf(g.grudge("K. Tanaka") - 0.6) < 1e-4 and int(g.save.rivals["K. Tanaka"].hits) == 2 and int(g.save.rivals["K. Tanaka"].races) == 3)
	var nem_note := notes.filter(func(n): return str(n).begins_with("K. Tanaka is your nemesis now"))
	check("grudge: new nemesis noted with the goal", g.nemesis() == "K. Tanaka" and not nem_note.is_empty() and str(nem_note[0]).contains("3 times") \
		and int(g.feud().get("bounty", 0)) > 0 and int(g.feud().get("wins", -1)) == 0)
	check("grudge: close finishers get a little", absf(g.grudge("E. Novak") - 0.04) < 1e-4 and not g.save.rivals.has("A. Rossi") and not g.save.rivals.has("Nobody Real"))
	notes = g.apply_rivals({"order": order, "rivals": {}}, 1)
	check("feud: finishing ahead scores", notes.has("Ahead of your nemesis K. Tanaka: 1 of 3") and int(g.feud().wins) == 1)
	var b0 := int(g.feud().bounty)
	var base0 := int(g.feud().base)
	notes = g.apply_rivals({"order": [{"name": "You", "player": true, "pos": 3}, {"name": "K. Tanaka", "pos": 1}], "rivals": {}}, 3)
	check("feud: losing raises the bounty", int(g.feud().bounty) == b0 + int(base0 * 0.25) and int(g.feud().losses) == 1 and g.nemesis() == "K. Tanaka" \
		and notes.filter(func(n): return str(n).begins_with("K. Tanaka beat you")).size() == 1)
	# saved and loaded mid-feud
	g.save_game()
	g.free()
	g = _game()
	check("feud: kept across a reload", g.nemesis() == "K. Tanaka" and int(g.feud().wins) == 1 and int(g.feud().losses) == 1)
	var f7 := []
	for n in ["M. Kerr", "L. Okafor", "S. Lindqvist", "R. Moreau", "D. Alvarez", "M. Varga", "T. Brennan"]:
		f7.append({"name": n, "skill": 0.8})
	g.save.rivals["E. Novak"] = {"g": 0.35, "hits": 0, "passes": 1, "beaten": 0, "lost": 0, "races": 2}
	var fg: Array = g.with_grudges(f7, "B")
	var fnames := fg.map(func(x): return x.name)
	check("grid: nemesis and grudge put on, Varga kept", "K. Tanaka" in fnames and "E. Novak" in fnames and "M. Varga" in fnames and fnames.size() == 7)
	# build 149: losing every race doesn't make a nemesis go away; only settling it does
	for i in 12:
		g.apply_rivals({"order": [{"name": "You", "player": true, "pos": 8}, {"name": "K. Tanaka", "pos": 1}], "rivals": {}}, 8)
	check("feud: a nemesis doesn't let go on their own", g.nemesis() == "K. Tanaka" and int(g.feud().losses) == 13)
	var bounty: int = int(g.feud().bounty)
	g.apply_rivals({"order": [{"name": "You", "player": true, "pos": 1}, {"name": "K. Tanaka", "pos": 2}], "rivals": {}}, 1)
	notes = g.apply_rivals({"order": [{"name": "You", "player": true, "pos": 1}, {"name": "K. Tanaka", "pos": 5}], "rivals": {}}, 1)
	check("feud: third win settles it and pays the bounty", g.nemesis() == "" and g.last_bounty == bounty and g.feud().is_empty() \
		and g.save.settled.has("K. Tanaka") and not g.save.rivals.has("K. Tanaka") and notes.filter(func(n): return str(n).begins_with("Nemesis settled")).size() == 1)
	# a settled driver can't come straight back, however big the grudge
	g.apply_rivals({"order": [{"name": "You", "player": true, "pos": 1}, {"name": "K. Tanaka", "pos": 2}], "rivals": {"gain": {"K. Tanaka": {"g": 0.9, "hits": 4, "passes": 0}}}}, 1)
	check("feud: settled drivers stay away a while", g.nemesis() != "K. Tanaka")
	# a nemesis from a save before build 149 gets a feud started
	g.save.feud = {}
	g.save.nemesis = "E. Novak"
	g.save.rivals["E. Novak"] = {"g": 0.6, "hits": 0, "passes": 1, "beaten": 0, "lost": 0, "races": 3}
	g.save_game()
	g.free()
	g = _game()
	check("feud: started for an old save's nemesis", g.nemesis() == "E. Novak" and str(g.feud().get("who", "")) == "E. Novak" and int(g.feud().bounty) > 0)
	g.free()
	# a save from before rally was taken out (build 136): its medals, Pinewood Pass records, ghosts
	# and variants go, other circuits' keep theirs, and a car on the Rally preset goes back to Stock
	_wipe()
	g = _game()
	g.save.records["pinewood@day-dry|D"] = 230.5
	g.save.records["pinewood_r|C"] = 240.5
	g.save.records["riviera@day-dry|D"] = 99.5
	g.save["rally"] = {"rally_D_1": {"medal": 2, "best": 210.0}, "rally_C_2": {"medal": 1}}
	g.save.variants.append("pinewood@dusk-fog")
	var rcar := "Car_155"
	g.give_car(rcar)
	g.save.owned[rcar].tune = {"arb_f": 0.3, "arb_r": 0.3, "diff": 0.5, "final": 1.04, "ride": 0.03, "preset": 5.0}
	g.save.owned[rcar]["tunes"] = [{"name": "Gravel", "tune": {"ride": 0.04, "preset": 5.0}}]
	DirAccess.make_dir_recursive_absolute("user://ghosts")
	for gf in ["pinewood@day-dry_D.ghost", "pinewood_r_C.ghost", "riviera@day-dry_D.ghost", "riviera_D.ghost"]:
		var gw := FileAccess.open("user://ghosts/" + gf, FileAccess.WRITE)
		gw.store_var({"t": 1})
		gw.close()
	g.save_game()
	g.free()
	g = _game()
	check("rally gone: its records dropped", not g.save.records.has("pinewood@day-dry|D") and not g.save.records.has("pinewood_r|C"))
	check("rally gone: other records kept", g.save.records.has("riviera@day-dry|D"))
	check("rally gone: medals dropped", not g.save.has("rally"))
	check("rally gone: stage variant dropped", not "pinewood@dusk-fog" in g.save.variants)
	check("rally gone: stage ghosts dropped, others kept", not FileAccess.file_exists("user://ghosts/pinewood@day-dry_D.ghost") and not FileAccess.file_exists("user://ghosts/pinewood_r_C.ghost") and FileAccess.file_exists("user://ghosts/riviera@day-dry_D.ghost") and FileAccess.file_exists("user://ghosts/riviera_D.ghost"))
	var rt: Dictionary = g.save.owned[rcar].tune
	check("rally preset: back to Stock", rt.is_empty() and g.tune_name(rt) == "Stock")
	check("rally preset: tune slot back to Stock", g.tune_name(g.save.owned[rcar].tunes[0].tune) == "Stock")
	for gf in ["riviera@day-dry_D.ghost", "riviera_D.ghost"]:
		DirAccess.remove_absolute("user://ghosts/" + gf)
	g.free()
	# 10b. garage edits (build 139): changes count only on Save; Discard and a restart drop them
	_wipe()
	g = _game()
	g.give_car("Car_155")
	g.edit_begin("Car_155")
	check("garage edit: nothing pending at the start", not g.edit_pending())
	g.set_paint("Car_155", "#ff0000", "gloss")
	g.set_tune("Car_155", "arb_r", 0.8)
	check("garage edit: a change is pending", g.edit_pending())
	g.save_game()
	var disk = GameS._read_json("user://save.json")
	check("garage edit: unsaved change kept off disk", not (disk.owned["Car_155"] as Dictionary).has("paint") and not (disk.owned["Car_155"].tune as Dictionary).has("arb_r"))
	g.edit_commit()
	disk = GameS._read_json("user://save.json")
	check("garage edit: Save writes it", not g.edit_pending() and str(disk.owned["Car_155"].paint.c) == "#ff0000" and absf(float(disk.owned["Car_155"].tune.arb_r) - 0.8) < 1e-6)
	g.set_tune("Car_155", "arb_r", 0.3)
	g.set_glow("Car_155", "#00ff00")
	g.edit_discard()
	check("garage edit: Discard puts it back", not g.edit_pending() and absf(float(g.save.owned["Car_155"].tune.arb_r) - 0.8) < 1e-6 and not (g.save.owned["Car_155"] as Dictionary).has("glow"))
	g.set_tune("Car_155", "diff", 0.9)
	g.save_game()
	g.free()
	g = _game()
	check("garage edit: unsaved change gone after a restart", not (g.save.owned["Car_155"].tune as Dictionary).has("diff") and absf(float(g.save.owned["Car_155"].tune.arb_r) - 0.8) < 1e-6)
	g.free()
	print("SAVE TESTS ", "OK" if fails == 0 else "%d FAILED" % fails, " (money check %d)" % money_before)
	# put the original save back
	_wipe()
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
