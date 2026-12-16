extends RefCounted
## Trophy cards (build 142, Jesse): 50 collectible car cards, one for each trophy. A card names no
## car: a plain description of the vehicle, the year and country, and a fact about its engineering
## or racing era (data/trophies.json, from tools/gen_trophies.py). A trophy is a stat reaching a
## number; reaching it puts the card in the album and pays its cash reward. Cards earned in a
## race wait in save.trophy_new until the menu shows them (the slide-up, flip and confetti in
## trophy_card.gd), so a card earned just before the app closes is still revealed next time.
##
## The save keeps "trophies" (ids collected, in the order earned) and "trophy_new" (ids not yet
## revealed). The extra counters live in save.stats with the other career numbers.

const PATH := "res://data/trophies.json"
const Perf = preload("res://scripts/perf.gd")

static var _defs: Array = []
static var _by_id: Dictionary = {}


static func defs() -> Array:
	if _defs.is_empty():
		var txt := FileAccess.get_file_as_string(PATH)
		var d = JSON.parse_string(txt)
		if d is Array:
			for c in d:
				if c is Dictionary and c.has("id"):
					_defs.append(c)
					_by_id[str(c.id)] = c
	return _defs


static func def(id: String) -> Dictionary:
	defs()
	return _by_id.get(id, {})


static func count() -> int:
	return defs().size()


## Keep only known card ids, once each; anything not yet revealed must also be collected.
static func sanitize(save: Dictionary) -> void:
	defs()
	var got := []
	if save.get("trophies") is Array:
		for t in save.trophies:
			if _by_id.has(str(t)) and not str(t) in got:
				got.append(str(t))
	save.trophies = got
	var nw := []
	if save.get("trophy_new") is Array:
		for t in save.trophy_new:
			if str(t) in got and not str(t) in nw:
				nw.append(str(t))
	save.trophy_new = nw


static func has(game, id: String) -> bool:
	return id in game.save.get("trophies", [])


## How far along a trophy's stat is. Everything the career goals count comes from goal_value.
static func value(game, key: String) -> int:
	match key:
		"same_car_wins":
			var best := 0
			for id in game.save.owned:
				best = maxi(best, int((game.save.owned[id] as Dictionary).get("wins", 0)))
			return best
		"maxed":
			var n := 0
			for id in game.save.owned:
				var ups: Dictionary = (game.save.owned[id] as Dictionary).get("upgrades", {})
				var full := true
				for cat in Perf.UPGRADES:
					if int(ups.get(cat, 0)) < 3:
						full = false
						break
				if full:
					n += 1
			return n
	return int(game.goal_value(key))


## 0..1 along the way to the card.
static func progress(game, c: Dictionary) -> float:
	return clampf(float(value(game, str(c.key))) / maxf(float(c.target), 1.0), 0.0, 1.0)


static func _bump(st: Dictionary, key: String, by := 1) -> void:
	st[key] = int(st.get(key, 0)) + by


static func _max(st: Dictionary, key: String, v: int) -> void:
	st[key] = maxi(int(st.get(key, 0)), v)


## The race's part in the trophies: counters the career goals don't keep. Called by
## game.finish_race before the cards are claimed.
static func on_race(game, p: Dictionary, r: Dictionary, pos: int, racing: bool, gained: int) -> void:
	var st: Dictionary = game.save.stats
	var nos := int(r.get("nos_used", 0))
	_bump(st, "nos", nos)
	_bump(st, "rewinds", int(r.get("rewinds", 0)))
	_max(st, "top_kmh", int(r.get("top_kmh", 0)))
	_max(st, "best_chain", int(r.get("style_best", 0)))
	if not racing:
		return
	if pos < 1:
		st.win_streak = 0   # retired
		return
	_max(st, "big_gain", gained)
	var dmg: Dictionary = r.get("damage", {}) if r.get("damage") is Dictionary else {}
	var dl := clampf(float(dmg.get("body", 0.0)) * 0.5 + float(dmg.get("engine", 0.0)) * 0.25 + float(dmg.get("aero", 0.0)) * 0.15 + float(dmg.get("susp", 0.0)) * 0.1, 0.0, 1.0)
	var untouched := true
	for k in dmg:
		if float(dmg[k]) > 0.001:
			untouched = false
	var laps := int(p.get("laps", 1))
	if laps >= 3 and int(r.get("contacts", 0)) == 0 and untouched:
		_bump(st, "nodamage")
	if dl >= 0.5:
		_bump(st, "wrecked")
	if pos != 1:
		st.win_streak = 0
		return
	_bump(st, "win_streak")
	_max(st, "best_streak", int(st.win_streak))
	if str(p.get("weather", "dry")) == "fog":
		_bump(st, "fog_wins")
	if str(p.get("track", "")).trim_suffix("_r") == "riviera":
		_bump(st, "riviera_wins")
	if laps >= 5:
		_bump(st, "long_wins")
	var field := (p.field as Array).size() if p.get("field") is Array else 0
	if field >= 3 and int(r.get("grid", 0)) >= field + 1:
		_bump(st, "back_wins")
	var opts: Dictionary = game.save.settings
	if not bool(opts.get("auto_gears", true)):
		_bump(st, "manual_wins")
	if not bool(opts.get("abs", true)) and not bool(opts.get("tc", true)):
		_bump(st, "noassist_wins")
	if nos == 0:
		_bump(st, "nonos_wins")


## Collect every card whose trophy is reached: pays it and queues the reveal. Returns the new
## cards' definitions. The caller saves.
static func claim(game) -> Array:
	var out := []
	var got: Array = game.save.trophies
	for c in defs():
		if str(c.id) in got:
			continue
		if value(game, str(c.key)) >= int(c.target):
			got.append(str(c.id))
			game.save.trophy_new.append(str(c.id))
			game.add_money(int(c.reward), false)
			out.append(c)
	return out


## What the collection has paid so far.
static func earned(game) -> int:
	var n := 0
	for id in game.save.trophies:
		n += int(def(str(id)).get("reward", 0))
	return n
