extends Node
## Game state: car roster, save file, money, garage, upgrades, repairs, career events,
## championships, daily challenges, settings and the hand-off to and from races.

const Perf = preload("res://scripts/perf.gd")
const SAVE_PATH := "user://save.json"
const VERSION := "0.1.3"

signal money_changed(value: int)
signal garage_changed

const TRACK_IDS := ["riviera", "lakeside", "oldcity", "corniche", "marina", "neon"]
const CLASS_PAY := {"D": 4000, "C": 9000, "B": 20000, "A": 45000, "S": 100000, "R": 230000}
const SPLIT := [1.0, 0.72, 0.52, 0.4, 0.3, 0.22, 0.16, 0.12, 0.09, 0.07, 0.05, 0.04]
const DIFFS := [
	{"name": "Easy", "skill": 0.82, "pay": 0.8},
	{"name": "Medium", "skill": 0.89, "pay": 1.0},
	{"name": "Hard", "skill": 0.95, "pay": 1.25},
	{"name": "Pro", "skill": 0.99, "pay": 1.55},
]
const DRIVERS := ["M. Varga", "L. Okafor", "S. Lindqvist", "K. Tanaka", "R. Moreau", "D. Alvarez", "E. Novak", "T. Brennan", "A. Rossi",
	"J. Whitfield", "N. Haddad", "P. Kowalski", "C. Duarte", "H. Sato", "F. Lehmann", "B. Okonkwo", "V. Petrov", "G. Marchetti", "I. Costa",
	"O. Fischer", "Y. Kim", "W. Ashford", "Z. Mendes", "Q. Laurent", "U. Bauer", "X. Ortega", "R. Nakamura", "L. Fontaine", "M. Reyes",
	"S. Holloway", "D. Ivanova", "T. Achterberg", "E. Castillo", "K. Lund", "A. Mbeki", "J. Sorensen", "N. Vidal", "P. Hart", "C. Romano"]
const RIVALS := {"D": "T. Brennan", "C": "K. Tanaka", "B": "G. Marchetti", "A": "S. Lindqvist", "S": "L. Fontaine", "R": "M. Varga"}

var cars: Array = []
var by_id := {}
var tracks := {}
var save := {}
var pending := {}
var last_result := {}
var _pi_cache := {}
var _events: Array = []


func _ready() -> void:
	cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	for c in cars:
		by_id[c.id] = c
	for t in TRACK_IDS:
		for suffix in ["", "_r"]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%s%s.json" % [t, suffix]))
			tracks[t + suffix] = {"id": t + suffix, "name": d.name, "city": d.city, "inspired": d.inspired, "theme": d.theme,
				"length": d.length, "laps": d.laps, "reverse": d.get("reverse", false), "night": d.theme in ["marina", "neon"]}
	load_game()
	_build_events()
	apply_settings()


# ------------------------------------------------------------------ save
func default_save() -> Dictionary:
	return {
		"version": VERSION, "money": 20000, "owned": {}, "current": "", "starter": false,
		"career": {}, "champ": {}, "records": {}, "daily": {"date": "", "done": []},
		"stats": {"races": 0, "wins": 0, "podiums": 0, "earned": 0, "distance": 0.0},
		"settings": {
			"controls": "buttons", "steer_sens": 1.0, "abs": true, "tc": true, "stability": false, "steer_assist": true,
			"auto_gears": true, "line": "full", "camera": 0, "units": "mph", "quality": 1, "fps": 60, "sfx": 0.9, "engine": 0.9,
			"haptics": true, "difficulty": 1, "damage": true, "tilt_invert": false,
		},
	}


func load_game() -> void:
	save = default_save()
	if FileAccess.file_exists(SAVE_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if d is Dictionary:
			for k in d:
				if k == "settings":
					for sk in d.settings:
						save.settings[sk] = d.settings[sk]
				else:
					save[k] = d[k]
	# drop cars that no longer exist after an update
	for id in save.owned.keys():
		if not by_id.has(id):
			save.owned.erase(id)
	if save.current != "" and not save.owned.has(save.current):
		save.current = save.owned.keys()[0] if not save.owned.is_empty() else ""


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(save))
		f.close()


## Racing line overlay: "off", "braking" (only where you need to slow) or "full".
func line_mode() -> String:
	var v = setting("line")
	if typeof(v) == TYPE_BOOL:
		return "full" if v else "off"
	return String(v) if String(v) in ["off", "braking", "full"] else "full"


func setting(key: String):
	return save.settings.get(key)


func set_setting(key: String, value) -> void:
	save.settings[key] = value
	save_game()
	apply_settings()


func apply_settings() -> void:
	Engine.max_fps = int(save.settings.fps)
	var vp := get_viewport()
	if vp:
		var q: int = save.settings.quality
		vp.scaling_3d_scale = [0.7, 0.85, 1.0][q]
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]


# ------------------------------------------------------------------ money & cars
func money() -> int:
	return int(save.money)


func add_money(n: int) -> void:
	save.money = int(save.money) + n
	if n > 0:
		save.stats.earned = int(save.stats.earned) + n
	money_changed.emit(int(save.money))
	save_game()


func base(id: String) -> Dictionary:
	return by_id.get(id, {})


func owned(id: String) -> bool:
	return save.owned.has(id)


func entry(id: String) -> Dictionary:
	if not save.owned.has(id):
		return {"upgrades": {}, "tune": {}, "damage": {}}
	return save.owned[id]


func spec(id: String, with_damage := true) -> Dictionary:
	var e := entry(id)
	return Perf.build(base(id), e.get("upgrades", {}), e.get("tune", {}), e.get("damage", {}) if with_damage else {})


func pi(id: String) -> int:
	if not owned(id):
		return int(base(id).pi)
	var e := entry(id)
	var key := id + JSON.stringify(e.get("upgrades", {})) + JSON.stringify(e.get("tune", {}))
	if not _pi_cache.has(key):
		_pi_cache[key] = Perf.pi(Perf.build(base(id), e.get("upgrades", {}), e.get("tune", {})))
	return _pi_cache[key]


func cls(id: String) -> Dictionary:
	return Perf.pi_class(pi(id))


func price(id: String) -> int:
	return int(base(id).price)


func resale(id: String) -> int:
	var spent := 0
	var e := entry(id)
	for cat in e.get("upgrades", {}):
		for lv in range(1, int(e.upgrades[cat]) + 1):
			spent += Perf.upgrade_cost(price(id), cat, lv)
	return int(round((price(id) * 0.6 + spent * 0.4) / 100.0) * 100)


func current() -> String:
	return save.current


func set_current(id: String) -> void:
	if owned(id):
		save.current = id
		save_game()
		garage_changed.emit()


func give_car(id: String) -> void:
	save.owned[id] = {"upgrades": {}, "tune": {}, "damage": {}, "races": 0, "wins": 0}
	save.current = id
	save_game()
	garage_changed.emit()


func buy(id: String) -> bool:
	if owned(id) or money() < price(id):
		return false
	add_money(-price(id))
	give_car(id)
	return true


func sell(id: String) -> bool:
	if not owned(id) or save.owned.size() <= 1:
		return false
	var v := resale(id)
	save.owned.erase(id)
	if save.current == id:
		save.current = save.owned.keys()[0]
	add_money(v)
	garage_changed.emit()
	return true


func upgrade_level(id: String, cat: String) -> int:
	return int(entry(id).get("upgrades", {}).get(cat, 0))


func upgrade(id: String, cat: String) -> bool:
	var lv := upgrade_level(id, cat)
	if lv >= 3:
		return false
	var cost := Perf.upgrade_cost(price(id), cat, lv + 1)
	if money() < cost:
		return false
	add_money(-cost)
	if not save.owned[id].has("upgrades"):
		save.owned[id].upgrades = {}
	save.owned[id].upgrades[cat] = lv + 1
	save_game()
	garage_changed.emit()
	return true


func downgrade(id: String, cat: String) -> void:
	var lv := upgrade_level(id, cat)
	if lv > 0:
		save.owned[id].upgrades[cat] = lv - 1
		save_game()
		garage_changed.emit()


func set_tune(id: String, key: String, value: float) -> void:
	if not save.owned[id].has("tune"):
		save.owned[id].tune = {}
	save.owned[id].tune[key] = value
	save_game()


func damage_level(id: String) -> float:
	var d: Dictionary = entry(id).get("damage", {})
	return clampf(d.get("body", 0.0) * 0.5 + d.get("engine", 0.0) * 0.25 + d.get("aero", 0.0) * 0.15 + d.get("susp", 0.0) * 0.1, 0.0, 1.0)


func repair_cost(id: String) -> int:
	var dmg := damage_level(id)
	if dmg <= 0.001:
		return 0
	return int(maxf(250.0, round(dmg * price(id) * 0.12 / 50.0) * 50.0))


func repair(id: String) -> bool:
	var c := repair_cost(id)
	if c <= 0 or money() < c:
		return false
	add_money(-c)
	save.owned[id].damage = {}
	save_game()
	garage_changed.emit()
	return true


func starter_choices() -> Array:
	var want := ["hatch", "jdm_classic", "sedan_classic", "muscle_classic", "hatch_tiny"]
	var out := []
	var used_types := []
	for t in want:
		var best = null
		for c in cars:
			if c.type == t and c.pi >= 230 and c.pi <= 395 and not c.type in used_types:
				if best == null or c.pi > best.pi:
					best = c
		if best != null:
			out.append(best.id)
			used_types.append(t)
		if out.size() == 3:
			break
	return out


# ------------------------------------------------------------------ opponents
func family(t: String) -> String:
	match t:
		"open_wheel", "vintage_open":
			return "formula"
		"proto", "gt1", "gt3":
			return "gt"
		"touring", "stock":
			return "touring"
		"trophy_truck":
			return "truck"
	return "road"


func opponents(player_id: String, n: int, skill: float, seed_v: int, cls_id: String = "") -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var p_pi := pi(player_id)
	var c = Perf.pi_class(p_pi) if cls_id == "" else Perf.CLASSES[Perf.class_index(cls_id)]
	var fam := family(base(player_id).type)
	var pool := []
	for car in cars:
		if car.id == player_id:
			continue
		if car.pi >= c.min - 40 and car.pi <= c.max and absi(int(car.pi) - p_pi) < 110:
			pool.append(car)
	var same := pool.filter(func(x): return family(x.type) == fam)
	if same.size() >= n:
		pool = same
	elif pool.size() < n:
		pool = cars.filter(func(x): return x.id != player_id and x.pi >= c.min - 80 and x.pi <= c.max + 40)
	pool.shuffle()
	var names := DRIVERS.duplicate()
	for i in names.size():
		var j := rng.randi() % names.size()
		var t = names[i]
		names[i] = names[j]
		names[j] = t
	var out := []
	for i in n:
		var car: Dictionary = pool[rng.randi() % pool.size()] if i >= pool.size() else pool[i]
		var sk := clampf(skill + rng.randf_range(-0.045, 0.03), 0.75, 1.0)
		out.append({"id": car.id, "skill": sk, "aggression": rng.randf_range(0.25, 0.9), "name": names[i % names.size()]})
	return out


# ------------------------------------------------------------------ career
func events() -> Array:
	return _events


func event(id: String) -> Dictionary:
	for e in _events:
		if e.id == id:
			return e
	return {}


func _build_events() -> void:
	_events.clear()
	var tier_names := {"D": "Club", "C": "Amateur", "B": "National", "A": "Pro", "S": "Elite", "R": "Legends"}
	var rot := TRACK_IDS.duplicate()
	var k := 0
	for c in Perf.CLASSES:
		var id: String = c.id
		var t := []
		for j in 6:
			t.append(rot[(k + j) % rot.size()])
		k += 1
		var laps := 2 if id in ["D", "C"] else 3
		var tn: String = tier_names[id]
		var pay: int = CLASS_PAY[id]
		_events.append({"id": id + "_sprint", "cls": id, "type": "race", "name": "%s Street Sprint" % tn, "tracks": [t[0]], "laps": laps, "field": 8, "reward": pay})
		_events.append({"id": id + "_night", "cls": id, "type": "race", "name": "%s Night Race" % tn, "tracks": ["neon" if id in ["D", "B", "S"] else "marina"], "laps": laps, "field": 10, "reward": int(pay * 1.1)})
		_events.append({"id": id + "_champ", "cls": id, "type": "champ", "name": "%s Championship" % tn, "tracks": [t[1], t[2] + "_r", t[3], t[4] + "_r"], "laps": laps, "field": 10, "reward": int(pay * 3.0)})
		_events.append({"id": id + "_tt", "cls": id, "type": "tt", "name": "%s Hot Lap" % tn, "tracks": [t[5]], "laps": 3, "field": 0, "reward": int(pay * 0.8)})
		_events.append({"id": id + "_duel", "cls": id, "type": "duel", "name": "Duel: %s" % RIVALS[id], "tracks": [t[2]], "laps": laps + 1, "field": 1, "reward": int(pay * 1.3)})
		_events.append({"id": id + "_comeback", "cls": id, "type": "overtake", "name": "%s Comeback" % tn, "tracks": [t[4]], "laps": laps, "field": 10, "reward": int(pay * 1.2), "goal": 3})
		_events.append({"id": id + "_clean", "cls": id, "type": "clean", "name": "%s Clean Race" % tn, "tracks": [t[3] + "_r"], "laps": laps, "field": 8, "reward": int(pay * 1.1), "goal": 5})


func event_desc(e: Dictionary) -> String:
	match e.type:
		"race":
			return "%d laps against %d drivers. Win for the full purse." % [e.laps, e.field]
		"champ":
			return "%d rounds, points 25-18-15-12-10-8-6-4-2-1. Bonus for the title." % e.tracks.size()
		"tt":
			return "Alone on track. Beat the target times for bronze, silver and gold."
		"duel":
			return "One-on-one with %s over %d laps. Beat the rival." % [RIVALS[e.cls], e.laps]
		"overtake":
			return "Start from the back of %d cars and finish in the top %d." % [e.field + 1, e.goal]
		"clean":
			return "Finish in the top %d without touching a wall or another car." % e.goal
	return ""


func career_state(eid: String) -> Dictionary:
	return save.career.get(eid, {})


func class_ok(car_id: String, cls_id: String) -> bool:
	return pi(car_id) <= Perf.CLASSES[Perf.class_index(cls_id)].max


func start_event(e: Dictionary) -> void:
	var car := current()
	var diff: Dictionary = DIFFS[int(setting("difficulty"))]
	var round_i := 0
	if e.type == "champ":
		var cs: Dictionary = save.champ.get(e.id, {})
		round_i = int(cs.get("round", 0))
	var track_id: String = e.tracks[round_i]
	var seed_v := hash(e.id + str(round_i)) + (0 if e.type == "champ" else Time.get_ticks_msec())
	var field: Array = []
	if e.type == "champ":
		var cs: Dictionary = save.champ.get(e.id, {})
		if cs.has("field"):
			field = cs.field
		else:
			field = opponents(car, e.field, diff.skill, hash(e.id), e.cls)
			save.champ[e.id] = {"round": 0, "points": {}, "field": field}
	elif e.type == "duel":
		field = opponents(car, 1, minf(1.0, diff.skill + 0.04), seed_v, e.cls)
		field[0].name = RIVALS[e.cls]
		field[0].aggression = 0.85
	elif e.type != "tt":
		field = opponents(car, e.field, diff.skill, seed_v, e.cls)
	pending = {"mode": e.type, "event": e.id, "track": track_id, "laps": e.laps, "car": car, "field": field,
		"grid": "back" if e.type == "overtake" else "mid", "reward": e.reward, "cls": e.cls, "goal": e.get("goal", 0), "round": round_i}
	_go_race()


func start_quick(track_id: String, laps: int, n_opp: int, diff_i: int) -> void:
	var car := current()
	var diff: Dictionary = DIFFS[diff_i]
	var field := opponents(car, n_opp, diff.skill, Time.get_ticks_msec())
	pending = {"mode": "quick" if n_opp > 0 else "practice", "event": "", "track": track_id, "laps": laps, "car": car, "field": field,
		"grid": "mid", "reward": int(CLASS_PAY[cls(car).id] * 0.5), "cls": cls(car).id, "goal": 0, "round": 0}
	_go_race()


func start_daily(d: Dictionary) -> void:
	var car := current()
	var diff: Dictionary = DIFFS[int(setting("difficulty"))]
	var field := []
	if d.type != "tt":
		field = opponents(car, d.field, diff.skill, hash(d.id))
	pending = {"mode": d.type, "event": "", "daily": d.id, "track": d.track, "laps": d.laps, "car": car, "field": field,
		"grid": "back" if d.type == "overtake" else "mid", "reward": d.reward, "cls": cls(car).id, "goal": d.get("goal", 0), "round": 0}
	_go_race()


func _go_race() -> void:
	get_tree().change_scene_to_file("res://scenes/race.tscn")


## Called by the race when the player takes the flag. Returns what the results screen shows.
func finish_race(r: Dictionary) -> Dictionary:
	var p: Dictionary = pending
	var car: String = p.car
	var diff: Dictionary = DIFFS[int(setting("difficulty"))]
	var pos: int = r.get("position", 0)  # 1-based, 0 = dnf/tt
	var earned := 0
	var notes := []
	var success := false
	save.stats.races = int(save.stats.races) + 1
	save.stats.distance = float(save.stats.distance) + float(r.get("distance", 0.0))
	if save.owned.has(car):
		save.owned[car].damage = r.get("damage", {})
		save.owned[car].races = int(save.owned[car].get("races", 0)) + 1
	var mult: float = diff.pay
	match p.mode:
		"race", "quick", "duel", "overtake", "clean", "champ":
			if pos >= 1:
				earned = int(p.reward * SPLIT[mini(pos - 1, SPLIT.size() - 1)] * mult)
				if p.mode == "champ":
					earned = int(earned * 0.45)
			if pos == 1:
				save.stats.wins = int(save.stats.wins) + 1
				if save.owned.has(car):
					save.owned[car].wins = int(save.owned[car].get("wins", 0)) + 1
			if pos >= 1 and pos <= 3:
				save.stats.podiums = int(save.stats.podiums) + 1
			success = pos == 1
			if p.mode == "overtake":
				success = pos >= 1 and pos <= int(p.goal)
				earned = int(p.reward * mult) if success else int(earned * 0.3)
			elif p.mode == "clean":
				success = pos >= 1 and pos <= int(p.goal) and r.get("contacts", 0) == 0
				earned = int(p.reward * mult) if success else int(earned * 0.3)
				if not success and r.get("contacts", 0) > 0:
					notes.append("Contact made: clean bonus lost")
			elif p.mode == "duel":
				success = pos == 1
				earned = int(p.reward * mult) if success else int(p.reward * 0.15 * mult)
		"tt":
			var medal: int = r.get("medal", 0)
			earned = int(p.reward * [0.0, 0.35, 0.6, 1.0][medal] * mult)
			success = medal >= (2 if p.has("daily") else 1)
	# first-time bonus
	if p.get("event", "") != "" and p.mode != "champ":
		var st: Dictionary = save.career.get(p.event, {})
		if success and not st.get("done", false):
			var bonus := int(p.reward * 0.5 * mult)
			earned += bonus
			notes.append("First completion bonus")
		var best: int = st.get("best", 99)
		if pos >= 1:
			best = mini(best, pos)
		save.career[p.event] = {"done": st.get("done", false) or success, "best": best, "medal": maxi(int(st.get("medal", 0)), int(r.get("medal", 0)))}
	# championship bookkeeping
	var champ_info := {}
	if p.mode == "champ":
		var cs: Dictionary = save.champ.get(p.event, {"round": 0, "points": {}, "field": p.field})
		var pts_table := [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]
		for row in r.get("order", []):
			var who: String = row.name
			var add: int = pts_table[row.pos - 1] if row.pos - 1 < pts_table.size() else 0
			cs.points[who] = int(cs.points.get(who, 0)) + add
		cs.round = int(cs.round) + 1
		var e := event(p.event)
		champ_info = {"round": cs.round, "of": e.tracks.size(), "points": cs.points.duplicate()}
		if cs.round >= e.tracks.size():
			var table := []
			for who in cs.points:
				table.append([cs.points[who], who])
			table.sort()
			table.reverse()
			var place := 1
			for i in table.size():
				if table[i][1] == "You":
					place = i + 1
			var bonus := int(e.reward * [1.0, 0.6, 0.35, 0.15][mini(place - 1, 3)] * mult) if place <= 4 else 0
			earned += bonus
			notes.append("Championship P%d: bonus $%s" % [place, fmt_money(bonus)])
			champ_info.final = place
			var st: Dictionary = save.career.get(p.event, {})
			save.career[p.event] = {"done": st.get("done", false) or place == 1, "best": mini(int(st.get("best", 99)), place)}
			save.champ.erase(p.event)
		else:
			save.champ[p.event] = cs
	# daily
	if p.has("daily") and success:
		if not p.daily in save.daily.done:
			save.daily.done.append(p.daily)
			earned += int(p.reward * mult)
			notes.append("Daily challenge complete")
	# records
	if r.get("best_lap", 0.0) > 0.0:
		var key: String = p.track + "|" + cls(car).id
		var old: float = save.records.get(key, 0.0)
		if old <= 0.0 or r.best_lap < old:
			save.records[key] = r.best_lap
			notes.append("New class record")
	if earned > 0:
		add_money(earned)
	save_game()
	last_result = {"earned": earned, "notes": notes, "success": success, "champ": champ_info, "repair": repair_cost(car)}
	return last_result


# ------------------------------------------------------------------ daily challenges
func today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d%02d%02d" % [d.year, d.month, d.day]


func dailies() -> Array:
	var date := today()
	if save.daily.date != date:
		save.daily = {"date": date, "done": []}
		save_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(date)
	var c = cls(current()).id if current() != "" else "D"
	var pay: int = CLASS_PAY[c]
	var out := []
	var t1: String = TRACK_IDS[rng.randi() % TRACK_IDS.size()] + ("_r" if rng.randf() < 0.5 else "")
	var t2: String = TRACK_IDS[rng.randi() % TRACK_IDS.size()]
	var t3: String = TRACK_IDS[rng.randi() % TRACK_IDS.size()] + ("_r" if rng.randf() < 0.5 else "")
	out.append({"id": date + "_win", "type": "race", "name": "Daily Sprint", "track": t1, "laps": 2, "field": 9, "reward": int(pay * 1.6), "desc": "Win a two-lap sprint in your current car."})
	out.append({"id": date + "_tt", "type": "tt", "name": "Daily Hot Lap", "track": t2, "laps": 3, "field": 0, "reward": int(pay * 1.2), "desc": "Set a lap fast enough for silver or better."})
	out.append({"id": date + "_comeback", "type": "overtake", "name": "Daily Comeback", "track": t3, "laps": 2, "field": 9, "reward": int(pay * 1.8), "goal": 3, "desc": "Start last of ten and finish on the podium."})
	for d in out:
		d.done = d.id in save.daily.done
	return out


static func fmt_money(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	var c := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		c += 1
		if c % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if n < 0 else "") + out


static func fmt_time(t: float) -> String:
	if t <= 0.0 or t >= 3600.0:
		return "--:--.---"
	var m := int(t / 60.0)
	var s := t - m * 60.0
	return "%d:%06.3f" % [m, s]
