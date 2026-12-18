extends Node
## Game state: car roster, save file, money, garage, upgrades, repairs, career events,
## championships, daily challenges, settings and the hand-off to and from races.

const Perf = preload("res://scripts/perf.gd")
const Music = preload("res://scripts/music.gd")
const UI = preload("res://scripts/ui.gd")
const Variants = preload("res://scripts/variants.gd")
const CarDecals = preload("res://scripts/car_decals.gd")
const CarGlow = preload("res://scripts/car_glow.gd")
const CarRims = preload("res://scripts/car_rims.gd")
const Toon = preload("res://scripts/toon.gd")
const Trophies = preload("res://scripts/trophies.gd")
const SAVE_PATH := "user://save.json"
const VERSION := "0.4.0"
const FPS := 30   # locked, evenly paced (update 77: not a setting any more)
## Layout revision of the circuits. Build 10 moved apart road sections that overlapped on these
## layouts, so lap records and ghosts set on the old shapes are dropped once.
const LAYOUTS := 3
const LAYOUT_CHANGED := ["riviera", "riviera_r", "oldcity", "oldcity_r", "corniche", "corniche_r"]
## Revision 3 was Pinewood Pass's rebuild (build 135); rally is gone since build 136.

signal money_changed(value: int)
signal garage_changed

const TRACK_IDS := ["riviera", "lakeside", "oldcity", "corniche", "marina", "neon"]
## Point to point routes (update 83 on): one run from a start line to a finish, with checkpoints.
const ROUTE_IDS := ["cape", "citadel", "summit", "bay", "ridge", "dunes"]
## Rally (update 112 to build 135) was taken out in build 136 (Jesse: "Lets pull it out entirely").
## A save's rally medals, Pinewood Pass records and ghosts are dropped on load (_drop_rally).
const RALLY_GONE := ["pinewood", "pinewood_r"]
## Which class races each route in the career, as an extra event that a tier doesn't need.
const ROUTE_CAREER := {"B": "cape", "C": "citadel", "R": "summit", "S": "bay", "D": "ridge", "A": "dunes"}
## The Grand Tour (update 93): six rounds, one per route, opened once all six have been raced.
## The field takes the class of the car it was started with. [route, time of day, weather] per round.
const GRAND_TOUR := "grand_tour"
const GRAND_TOUR_ROUNDS := [["cape", "day", "dry"], ["citadel_r", "dusk", "dry"], ["bay", "night", "wet"],
	["ridge_r", "day", "fog"], ["dunes", "dusk", "dry"], ["summit", "night", "dry"]]
const CLASS_PAY := {"D": 4000, "C": 9000, "B": 20000, "A": 45000, "S": 100000, "R": 230000}
const STYLE_PER := 30000.0   # style points that pay one event prize (update 79)
const SPLIT := [1.0, 0.72, 0.52, 0.4, 0.3, 0.22, 0.16, 0.12, 0.09, 0.07, 0.05, 0.04]
const DIFFS := [
	{"name": "Easy", "skill": 0.82, "pay": 0.8},
	{"name": "Medium", "skill": 0.89, "pay": 1.0},
	{"name": "Hard", "skill": 0.95, "pay": 1.25},
	{"name": "Pro", "skill": 0.99, "pay": 1.55},
]
const DRIVERS := ["M. Kerr", "L. Okafor", "S. Lindqvist", "K. Tanaka", "R. Moreau", "D. Alvarez", "E. Novak", "T. Brennan", "A. Rossi",
	"J. Whitfield", "N. Haddad", "P. Kowalski", "C. Duarte", "H. Sato", "F. Lehmann", "B. Okonkwo", "V. Petrov", "G. Marchetti", "I. Costa",
	"O. Fischer", "Y. Kim", "W. Ashford", "Z. Mendes", "Q. Laurent", "U. Bauer", "X. Ortega", "R. Nakamura", "L. Fontaine", "M. Reyes",
	"S. Holloway", "D. Ivanova", "T. Achterberg", "E. Castillo", "K. Lund", "A. Mbeki", "J. Sorensen", "N. Vidal", "P. Hart", "C. Romano"]
## Conditions for each career event, class by class (D, C, B, A, S, R): [time of day, weather],
## "" for the circuit's own time. Early classes race in the light and the dry; later ones take
## the night, the rain and the fog. Championships list one entry per round.
const CAREER_CONDS := {
	"sprint": [["", "dry"], ["dusk", "dry"], ["day", "wet"], ["night", "dry"], ["dusk", "fog"], ["night", "wet"]],
	"night": [["night", "dry"], ["night", "dry"], ["night", "wet"], ["night", "dry"], ["night", "fog"], ["night", "wet"]],
	"tt": [["", "dry"], ["day", "dry"], ["dusk", "dry"], ["night", "dry"], ["dusk", "dry"], ["night", "dry"]],
	"duel": [["", "dry"], ["dusk", "dry"], ["night", "dry"], ["day", "fog"], ["night", "wet"], ["dusk", "wet"]],
	"comeback": [["", "dry"], ["day", "wet"], ["dusk", "dry"], ["night", "wet"], ["day", "fog"], ["night", "wet"]],
	"clean": [["", "wet"], ["day", "wet"], ["dusk", "wet"], ["night", "wet"], ["dusk", "wet"], ["night", "wet"]],
	"endurance": [["", "dry"], ["dusk", "dry"], ["day", "wet"], ["night", "dry"], ["dusk", "fog"], ["night", "wet"]],
	"p2p": [["", "dry"], ["", "dry"], ["", "dry"], ["", "dry"], ["", "dry"], ["", "dry"]],
	"champ": [
		[["", "dry"], ["", "dry"], ["", "wet"], ["dusk", "dry"]],
		[["day", "dry"], ["dusk", "dry"], ["night", "wet"], ["day", "dry"]],
		[["dusk", "dry"], ["night", "dry"], ["day", "wet"], ["day", "fog"]],
		[["night", "dry"], ["day", "fog"], ["dusk", "wet"], ["night", "dry"]],
		[["dusk", "fog"], ["night", "wet"], ["day", "dry"], ["night", "fog"]],
		[["night", "wet"], ["dusk", "fog"], ["night", "dry"], ["day", "wet"]],
	],
}
## Body types (build 22): every car belongs to one, shown in the dealer and used by the Series.
## [id, name, the car data types in it]
const BODIES := [
	["hatch", "Hatchback", ["hatch", "hatch_tiny"]],
	["sedan", "Sedan", ["sedan", "sedan_classic", "ev"]],
	["suv", "SUV", ["suv"]],
	["pickup", "Pickup truck", ["truck", "truck_classic", "ev_truck", "trophy_truck"]],
	["offroad", "Off-roader", ["crawler"]],
	["coupe", "Coupe", ["sports", "sports_classic", "jdm", "jdm_classic", "track_toy"]],
	["muscle", "Muscle", ["muscle", "muscle_classic", "hotrod"]],
	["gt", "GT", ["gt", "gt_classic", "gt3", "gt1"]],
	["super", "Supercar", ["super", "super_classic"]],
	["exotic", "Exotic", ["hyper"]],
	["touring", "Touring car", ["touring", "stock"]],
	["proto", "Prototype", ["proto"]],
]
## Series (build 22): six races for one body type, each race for one class. The classes step up
## through the ones that body type covers. Since build 103 upgrades keep a car in its own class,
## so each round is a class with at least two cars of the type (the rounds that asked for a car
## upgraded into a class the type has no cars in now stay in the class below).
const SERIES := [
	{"id": "hatch", "body": "hatch", "name": "Hatchback Series", "classes": ["D", "D", "C", "C", "C", "C"]},
	{"id": "sedan", "body": "sedan", "name": "Sedan Series", "classes": ["D", "D", "C", "C", "C", "C"]},
	{"id": "pickup", "body": "pickup", "name": "Pickup Truck Series", "classes": ["D", "D", "C", "C", "B", "B"]},
	{"id": "suv", "body": "suv", "name": "SUV Series", "classes": ["D", "D", "D", "D", "D", "D"]},
	{"id": "muscle", "body": "muscle", "name": "Muscle Series", "classes": ["D", "C", "C", "B", "B", "B"]},
	{"id": "coupe", "body": "coupe", "name": "Coupe Series", "classes": ["D", "C", "B", "A", "A", "A"]},
	{"id": "touring", "body": "touring", "name": "Touring Car Series", "classes": ["B", "B", "A", "A", "A", "A"]},
	{"id": "super", "body": "super", "name": "Supercar Series", "classes": ["B", "B", "A", "A", "A", "A"]},
	{"id": "gt", "body": "gt", "name": "GT Series", "classes": ["C", "B", "S", "S", "R", "R"]},
	{"id": "exotic", "body": "exotic", "name": "Exotic Series", "classes": ["A", "A", "S", "S", "S", "S"]},
	{"id": "proto", "body": "proto", "name": "Prototype Series", "classes": ["R", "R", "R", "R", "R", "R"]},
]
## Conditions for the six rounds of a series: [time, weather], "" for the circuit's own time.
const SERIES_CONDS := [["", "dry"], ["dusk", "dry"], ["", "dry"], ["night", "dry"], ["day", "wet"], ["night", "dry"]]
## Drift events (build 26): five tiers, one per class from D to S, four timed runs each.
## Each row: layout, time of day, weather, seconds, name.
const DRIFT_TIERS := [
	{"cls": "D", "name": "First smoke", "events": [
		["lakeside", "day", "dry", 75, "Park loops"], ["riviera", "day", "dry", 75, "Harbour hairpins"],
		["oldcity_r", "dusk", "dry", 90, "Old town, backwards"], ["neon", "night", "dry", 90, "Strip lights"]]},
	{"cls": "C", "name": "Street angles", "events": [
		["marina", "night", "dry", 90, "Bay after dark"], ["corniche", "dusk", "dry", 90, "Sunset sweepers"],
		["lakeside_r", "day", "dry", 90, "Park loops reversed"], ["riviera", "dusk", "wet", 90, "Slick harbour"]]},
	{"cls": "B", "name": "Night shift", "events": [
		["oldcity", "night", "dry", 105, "Boulevard at night"], ["neon_r", "night", "dry", 105, "Strip, wrong way"],
		["marina", "dusk", "dry", 105, "Bay at dusk"], ["corniche", "day", "fog", 105, "Coast in the fog"]]},
	{"cls": "A", "name": "Big angles", "events": [
		["riviera_r", "night", "dry", 105, "Harbour, reversed at night"], ["lakeside", "dusk", "wet", 120, "Rain in the park"],
		["oldcity_r", "night", "dry", 105, "Old town after dark"], ["neon", "dusk", "dry", 120, "Strip at dusk"]]},
	{"cls": "S", "name": "Smoke and mirrors", "events": [
		["corniche_r", "night", "dry", 120, "Coast road, reversed"], ["marina_r", "dusk", "dry", 120, "Bay, wrong way"],
		["riviera", "dusk", "fog", 120, "Harbour fog"], ["oldcity", "night", "wet", 120, "Wet boulevard"]]},
]
const DRIFT_PAY := [0.0, 0.3, 0.55, 0.9]   # share of the event reward a medal is worth
## Drag events (build 33): five tiers, one per class from D to S, four head-to-head runs each on
## Mesa Dragway. Each row: distance in metres, time of day, name, where the rival's PI sits in the
## class (0 its bottom, 1 its top), and how sharp the rival is off the line and on the shifts.
## The last run of each tier is against that class's top driver.
const DRAG_TIERS := [
	{"cls": "D", "name": "Street eighths", "boss": "Rosa Vega", "events": [
		[201.17, "dusk", "Eighth mile", 0.3, 0.45], [402.34, "dusk", "First quarter", 0.45, 0.55],
		[402.34, "night", "Midnight quarter", 0.6, 0.65], [804.67, "dusk", "Half mile against Rosa", 0.92, 0.8]]},
	{"cls": "C", "name": "Weekend warriors", "boss": "Dmitri Hale", "events": [
		[201.17, "day", "Noon eighth", 0.3, 0.5], [402.34, "dusk", "Sunset quarter", 0.45, 0.6],
		[402.34, "night", "Lights out quarter", 0.62, 0.7], [804.67, "night", "Half mile against Dmitri", 0.92, 0.82]]},
	{"cls": "B", "name": "Bracket kings", "boss": "June Okafor", "events": [
		[201.17, "night", "Night eighth", 0.3, 0.55], [402.34, "day", "Heat haze quarter", 0.5, 0.65],
		[402.34, "dusk", "Golden hour quarter", 0.65, 0.72], [804.67, "dusk", "Half mile against June", 0.93, 0.85]]},
	{"cls": "A", "name": "Big power", "boss": "Marco Lind", "events": [
		[201.17, "dusk", "Dusk eighth", 0.35, 0.6], [402.34, "night", "Night quarter", 0.5, 0.7],
		[402.34, "day", "Open desert quarter", 0.68, 0.78], [804.67, "night", "Half mile against Marco", 0.94, 0.88]]},
	{"cls": "S", "name": "Top of the strip", "boss": "Kai Mercer", "events": [
		[201.17, "night", "Short and sharp", 0.35, 0.65], [402.34, "dusk", "Fast quarter", 0.55, 0.75],
		[402.34, "night", "Last light quarter", 0.7, 0.82], [804.67, "dusk", "Half mile against Kai", 0.95, 0.9]]},
]
const DRAG_PAY := [0.5, 0.7, 0.85, 1.5]   # share of the class pay each run of a tier is worth, first win
const RIVALS := {"D": "T. Brennan", "C": "K. Tanaka", "B": "G. Marchetti", "A": "S. Lindqvist", "S": "L. Fontaine", "R": "M. Varga"}

var cars: Array = []
var by_id := {}
var tracks := {}
var save := {}
var pending := {}
var last_result := {}
var _pi_cache := {}
var _events: Array = []
var _series_events: Array = []
var _drift_events: Array = []
var _drag_events: Array = []
var _drift_targets := {}
var _pi_max := {}
var _body_of := {}


## The car id to use for an id that may name a look-alike that was folded into its twin.
func live_id(id: String) -> String:
	return str(merged[id].get("into", id)) if merged.has(id) else id


func _ready() -> void:
	_add_limiter()
	Input.joy_connection_changed.connect(func(_d, _c): _refresh_pads.call_deferred())
	_refresh_pads.call_deferred()
	# event prize cars (Dec 14) are in data/cars.json with an "event" id: known by id, so the garage,
	# races and tuning work with them, but kept out of the list every dealer, rival and pool reads
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		by_id[c.id] = c
		if str(c.get("event", "")) == "":
			cars.append(c)
	if FileAccess.file_exists("res://data/retired.json"):
		var rt = JSON.parse_string(FileAccess.get_file_as_string("res://data/retired.json"))
		if rt is Dictionary:
			retired = rt
	if FileAccess.file_exists("res://data/merged.json"):
		var mg = JSON.parse_string(FileAccess.get_file_as_string("res://data/merged.json"))
		if mg is Dictionary:
			merged = mg
	for t in TRACK_IDS:
		for suffix in ["", "_r"]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%s%s.json" % [t, suffix]))
			tracks[t + suffix] = {"id": t + suffix, "name": d.name, "city": d.city, "inspired": d.inspired, "theme": d.theme,
				"length": d.length, "laps": d.laps, "reverse": d.get("reverse", false), "night": d.theme in ["marina", "neon"]}
	for t in ROUTE_IDS:
		for suffix in ["", "_r"]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%s%s.json" % [t, suffix]))
			tracks[t + suffix] = {"id": t + suffix, "name": d.name, "city": d.city, "inspired": d.inspired, "theme": d.theme,
				"length": float(d.p2p.route), "laps": 1, "reverse": d.get("reverse", false), "night": false, "p2p": true,
				"cps": (d.p2p.cps as Array).size()}
	# the drag strip (build 33): not one of the circuits, so it stays out of every lap list
	var dw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/dragway.json"))
	tracks["dragway"] = {"id": "dragway", "name": dw.name, "city": dw.city, "inspired": dw.inspired, "theme": dw.theme,
		"length": dw.length, "laps": 1, "reverse": false, "night": false}
	# Stunt Park (build 117): a free drive lot of ramps, jumps and an Only Up climb, also kept out of every lap list
	var sp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/stuntpark.json"))
	tracks["stuntpark"] = {"id": "stuntpark", "name": sp.name, "city": sp.city, "inspired": sp.inspired, "theme": sp.theme,
		"length": sp.length, "laps": 1, "reverse": false, "night": false}
	# Off-Road Playground (build 160): a free drive in wild country, also kept out of every lap list
	tracks["offroad"] = {"id": "offroad", "name": "Off-Road Playground", "city": "Wild country", "inspired": "a 4x4 adventure park",
		"theme": "offroad", "length": 2048.0, "laps": 1, "reverse": false, "night": false}
	# Freeway Loop (build 151): free driving in traffic for points and cash, kept out of every lap list
	# (its data is 2 MB: the card's few facts are written here rather than read at start-up)
	tracks["freeway"] = {"id": "freeway", "name": "Freeway Loop", "city": "Saguaro Valley", "inspired": "a desert metro loop freeway",
		"theme": "freeway", "length": 17709.0, "laps": 1, "reverse": false, "night": false}
	for b in BODIES:
		for t in b[2]:
			_body_of[t] = b[0]
	load_game()
	_build_events()
	_build_series()
	_build_drift()
	_build_drag()
	# the soundtrack player lives beside the other services; made here so it can arrive over the air
	if get_tree().root.get_node_or_null("Music") == null:
		music = Music.new()
		music.name = "Music"
		get_tree().root.add_child.call_deferred(music)
	apply_settings()


# ------------------------------------------------------------------ driver profile (build 39)
const Emblems := preload("res://scripts/emblems.gd")
const PROFILE_NAME_MAX := 16


## The name shown for the player in results, tags and standings ("You" until one is set).
func driver_name() -> String:
	var n := str(save.profile.get("name", "")).strip_edges()
	return n if n != "" else "You"


func driver_emblem() -> String:
	return str(save.profile.get("emblem", "piston_skull"))


func set_profile(name: String, emblem: String) -> void:
	save.profile.name = name.strip_edges().left(PROFILE_NAME_MAX)
	if Emblems.valid(emblem):
		save.profile.emblem = emblem
	save_game()


# ------------------------------------------------------------------ save
func default_save() -> Dictionary:
	return {
		"version": VERSION, "money": 20000, "owned": {}, "current": "", "starter": false,
		"career": {}, "champ": {}, "records": {}, "variants": [], "daily": {"date": "", "done": []}, "series_done": [], "drift": {}, "drag": {},
		"stats": {"races": 0, "wins": 0, "podiums": 0, "earned": 0, "distance": 0.0},
		"xp": 0, "goals_claimed": [], "ghosts_meta": {}, "event_diff": {}, "routes_raced": [], "gifts": [], "profile": {"name": "", "emblem": "piston_skull"},
		"rivals": {}, "nemesis": "", "special": {}, "trophies": [], "trophy_new": [], "character": "",
		"feud": {}, "settled": {},
		"settings": {
			"controls": "buttons", "steer_sens": 1.0, "abs": true, "tc": true, "stability": false, "steer_assist": true,
			"auto_gears": true, "paddles": true, "line": "full", "camera": 0, "units": "mph", "quality": 1, "fps60": false, "sfx": 0.9, "engine": 0.9, "music": 0.6,
			"haptics": true, "haptics_level": 2, "wheel_sens": 1.0, "difficulty": 1, "damage": true, "tilt_invert": false, "tilt_horizon": 2,
			"touch_size": 1, "touch_opacity": 0.8, "left_handed": false, "toon": true, "speed_lines": true,
			"show_fps": false, "touch_layout": {}, "songs_off": [], "radio": true,
		},
	}


const BAK_PATH := "user://save.bak.json"
const TMP_PATH := "user://save.tmp.json"
const BAD_PATH := "user://save.damaged.json"

## Where the save came from on this launch: "main", "recovered" (an unfinished write) or
## "backup" (the main file was unreadable), or "new".
var load_source := "new"
var return_page := "home"   # the menu page to come back to after a race
var retired := {}            # cars taken out of the game: id -> {name, price}
var refund := {"total": 0, "names": []}   # paid back on this launch for retired cars
var merged := {}             # look-alike cars folded into their twin: id -> {into, name, price}
var merge_note := {"moved": [], "refunded": [], "total": 0}   # what happened to owned look-alikes on this launch
var _save_due := -1.0
var music: Node = null          # the soundtrack player (scripts/music.gd)


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	if txt.strip_edges() == "":
		return null
	var j := JSON.new()
	if j.parse(txt) != OK:
		return null
	return j.data if j.data is Dictionary and j.data.has("money") and j.data.has("owned") else null


func load_game() -> void:
	save = default_save()
	var had_file := FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(BAK_PATH)
	var d = _read_json(SAVE_PATH)
	load_source = "main"
	if d == null:
		if FileAccess.file_exists(SAVE_PATH):
			# keep a damaged file aside rather than overwrite it
			DirAccess.copy_absolute(SAVE_PATH, BAD_PATH)
		# a write that finished but was not yet moved into place is the newest good copy
		d = _read_json(TMP_PATH)
		load_source = "recovered"
		if d == null:
			d = _read_json(BAK_PATH)
			load_source = "backup"
	if d == null:
		load_source = "new"
	else:
		for k in d:
			if k == "settings" and d.settings is Dictionary:
				for sk in d.settings:
					save.settings[sk] = d.settings[sk]
			elif k == "stats" and d.stats is Dictionary:
				for sk in d.stats:
					save.stats[sk] = d.stats[sk]
			else:
				save[k] = d[k]
	_sanitize()
	# saves from before the Grand Tour (update 93): count the routes already raced, from the
	# route variants opened, the career runs and the class records
	if d != null and not d.has("routes_raced"):
		var rr := []
		var keys := []
		for v in save.variants:
			keys.append(Variants.parse(str(v)).base if Variants.valid(str(v)) else str(v))
		for k in save.records:
			keys.append(str(k).get_slice("|", 0).get_slice("@", 0).trim_suffix("_r"))
		for c in ROUTE_CAREER:
			if save.career.has(c + "_p2p"):
				keys.append(ROUTE_CAREER[c])
		for k in keys:
			for rid in ROUTE_IDS:
				if str(k).begins_with(rid) and not rid in rr:
					rr.append(rid)
		save.routes_raced = rr
	# saves from before driver levels: credit the races already run
	if d != null and not d.has("xp"):
		var st: Dictionary = save.stats
		save.xp = int(st.races) * 200 + int(st.wins) * 180 + int(st.podiums) * 80 + int(float(st.distance) / 1000.0 * 30.0)
	# phones with a flagship GPU start on High graphics (once: the player's choice sticks after)
	var old_v := str(save.get("version", "0.0.0"))
	if (not had_file or old_v.naturalnocasecmp_to("0.1.4") < 0) and high_end_gpu() and int(save.settings.quality) == 1:
		save.settings.quality = 2
	save.version = VERSION
	_one_time_refunds()
	_refresh_presets()
	if load_source in ["recovered", "backup"] or int(refund.total) > 0 or gift_note != "" or not merge_note.moved.is_empty() or not merge_note.refunded.is_empty():
		save_game()


var gift_note := ""   # a one-time refund paid on this launch, for the menu to say


## Per-car presets (build 125): a car's tune, or a saved tune slot, that is still a plain preset
## (no slider moved since) takes that preset as it now is for that car, so an update that re-tunes
## a car's presets reaches tunes already picked. Custom tunes are left as they are; ride height,
## which presets keep, stays as set.
func _refresh_presets() -> void:
	for id in save.owned.keys():
		if not by_id.has(id) or not save.owned[id] is Dictionary:
			continue
		var e: Dictionary = save.owned[id]
		var tune = e.get("tune", {})
		if tune is Dictionary and tune.has("preset"):
			e.tune = _preset_now(by_id[id], tune)
		var slots = e.get("tunes", [])
		if slots is Array:
			for k in slots.size():
				var sl = slots[k]
				if sl is Dictionary and sl.get("tune", null) is Dictionary and (sl.tune as Dictionary).has("preset"):
					sl.tune = _preset_now(by_id[id], sl.tune)


## A plain preset tune as that preset now is. The Rally preset (5) went with rally in build 136:
## a car left on it goes back to Stock at its stock ride height (Rally had set its own).
func _preset_now(b: Dictionary, tune: Dictionary) -> Dictionary:
	var i := int(tune.preset)
	if i < 0 or i >= Perf.PRESETS.size():
		return Perf.preset_tune(b, 0, 0.0)
	return Perf.preset_tune(b, i, float(tune.get("ride", 0.0)))


## One-time refunds, each paid once per save (update 97): the Raiden Aero GT-R's upgrades, bought
## for drag races when its PI promised more straight-line pace than it had. The parts stay on.
func _one_time_refunds() -> void:
	var gifts: Array = save.gifts
	if not "raiden_upgrades_97" in gifts:
		gifts.append("raiden_upgrades_97")
		var id := "Car_155"
		if save.owned.has(id) and by_id.has(id):
			var spent := 0
			for cat in save.owned[id].get("upgrades", {}):
				for lv in range(1, clampi(int(save.owned[id].upgrades[cat]), 0, 3) + 1):
					spent += Perf.upgrade_cost(price(id), str(cat), lv)
			if spent > 0:
				save.money = int(save.money) + spent
				gift_note = "Refunded $%s for the Raiden Aero GT-R's upgrades. The parts stay on." % fmt_money(spent)
	save.gifts = gifts


## Make every field the type and range the game expects, whatever an old or damaged file held.
func _sanitize() -> void:
	var def := default_save()
	# a save written before LAYOUTS existed has none: those were all on the first layouts
	var raw_layouts = save.get("layouts", 1)
	var old_layouts: int = int(raw_layouts) if (raw_layouts is int or raw_layouts is float) else 1
	for k in def:
		if not save.has(k) or typeof(save[k]) != typeof(def[k]) and not (def[k] is int and save[k] is float):
			save[k] = def[k]
	save.money = maxi(int(save.money), 0)
	save.xp = maxi(int(save.xp), 0)
	# the hub's walking character (build 145): one of the list, or none yet (asked on start)
	if save.character != "" and (load("res://scripts/characters.gd") as GDScript).info(save.character).is_empty():
		save.character = ""
	# drag runs before build 39 could log a negative distance
	if save.stats.has("distance"):
		save.stats.distance = maxf(float(save.stats.distance), 0.0)
	for k in save.drag.keys():
		if not save.drag[k] is Dictionary:
			save.drag.erase(k)
	for k in save.drift.keys():
		if not save.drift[k] is Dictionary:
			save.drift.erase(k)
	if save.has("rally"):
		_drop_rally()
	for k in save.event_diff.keys():
		var dv = save.event_diff[k]
		if dv is int or dv is float:
			save.event_diff[k] = clampi(int(dv), 0, DIFFS.size() - 1)
		else:
			save.event_diff.erase(k)
	save.current = str(save.current)
	_sanitize_rivals()
	var pf: Dictionary = save.profile
	pf.name = str(pf.get("name", "")).strip_edges().left(PROFILE_NAME_MAX)
	if not Emblems.valid(str(pf.get("emblem", ""))):
		pf.emblem = "piston_skull"
	save.starter = bool(save.starter)
	# look-alikes that were folded into one car per body: the owned one becomes its twin,
	# paint, upgrades and record included. If the twin is already owned, pay the look-alike back.
	var moved := {}
	for id in save.owned.keys():
		if merged.has(id):
			var into := str(merged[id].get("into", ""))
			var name_from := str(merged[id].get("name", id))
			if by_id.has(into) and not save.owned.has(into) and not moved.has(into):
				moved[into] = save.owned[id]
				merge_note.moved.append("%s is now the %s" % [name_from, by_id[into].name])
			else:
				var price := int(merged[id].get("price", 0))
				var spent := price
				var e1 = save.owned[id]
				if e1 is Dictionary and e1.get("upgrades") is Dictionary:
					for cat in e1.upgrades:
						for lv in range(1, clampi(int(e1.upgrades[cat]), 0, 3) + 1):
							spent += Perf.upgrade_cost(price, str(cat), lv)
				save.money = int(save.money) + spent
				merge_note.refunded.append(name_from)
				merge_note.total += spent
			if save.current == id:
				save.current = into
			save.owned.erase(id)
	for into in moved:
		save.owned[into] = moved[into]
	# cars: only ones that still exist, each with well-formed upgrades, tuning and damage
	var owned := {}
	for id in save.owned:
		if not by_id.has(id):
			if retired.has(id):
				# a car that left the game: pay back what it cost, upgrades included
				var price := int(retired[id].get("price", 0))
				var spent := price
				var e0 = save.owned[id]
				if e0 is Dictionary and e0.get("upgrades") is Dictionary:
					for cat in e0.upgrades:
						for lv in range(1, clampi(int(e0.upgrades[cat]), 0, 3) + 1):
							spent += Perf.upgrade_cost(price, str(cat), lv)
				save.money = int(save.money) + spent
				refund.total += spent
				refund.names.append(str(retired[id].get("name", id)))
			continue
		var e = save.owned[id]
		if not (e is Dictionary):
			e = {}
		var up := {}
		if e.get("upgrades") is Dictionary:
			for cat in e.upgrades:
				up[str(cat)] = clampi(int(e.upgrades[cat]), 0, 3)
		var tn := {}
		if e.get("tune") is Dictionary:
			for key in e.tune:
				tn[str(key)] = float(e.tune[key])
		var dm := {}
		if e.get("damage") is Dictionary:
			for key in ["engine", "aero", "susp", "body"]:
				if e.damage.has(key):
					dm[key] = clampf(float(e.damage[key]), 0.0, 1.0)
		owned[str(id)] = {"upgrades": up, "tune": tn, "damage": dm, "races": maxi(int(e.get("races", 0)), 0), "wins": maxi(int(e.get("wins", 0)), 0)}
		if e.get("decals") is Array:
			var dc := CarDecals.clean(e.decals)
			if not dc.is_empty():
				owned[str(id)].decals = dc
		if e.get("tunes") is Array:
			# saved tunes (build 46): up to TUNE_SLOTS slots, each empty ({}) or {"name", "tune"}
			var ts := []
			for i in TUNE_SLOTS:
				var t = e.tunes[i] if i < e.tunes.size() else {}
				if t is Dictionary and t.get("tune") is Dictionary:
					var tt := {}
					for key in t.tune:
						tt[str(key)] = float(t.tune[key])
					ts.append({"name": str(t.get("name", "Custom")).left(20), "tune": tt})
				else:
					ts.append({})
			owned[str(id)].tunes = ts
		if e.get("paint") is Dictionary:
			var hx := str(e.paint.get("c", "")).to_lower()
			var fn := str(e.paint.get("f", "gloss"))
			if (hx == "" or (hx.length() == 6 and hx.is_valid_hex_number())) and fn in ["gloss", "metal", "matte"]:
				owned[str(id)].paint = {"c": hx, "f": fn}
		if e.has("glow") and str(e.glow) != "" and CarGlow.valid_glow(str(e.glow)):
			owned[str(id)].glow = str(e.glow)
		if e.has("flame") and CarGlow.valid_flame(str(e.flame)):
			owned[str(id)].flame = str(e.flame)
		# rims (update 89): the ones bought for this car, and the one fitted
		if e.get("rims") is Array:
			var rr := []
			for x in e.rims:
				var rx := str(merged[str(x)].get("into", "")) if merged.has(str(x)) else str(x)
				if retired.has(rx) and not CarRims.valid(rx):
					# rims from a car that left the game (build 92): pay them back like the car
					# the shop's price: 2% of the car, to the nearest $100 (halves to even, as the catalog did)
					var q := float(retired[rx].get("price", 0)) * 0.02 / 100.0
					var qr := roundf(q)
					if absf(q - floorf(q) - 0.5) < 0.0001 and int(qr) % 2 == 1:
						qr -= 1.0
					var rp := clampi(int(qr) * 100, 600, 30000)
					save.money = int(save.money) + rp
					refund.total += rp
					refund.names.append("%s rims" % str(retired[rx].get("name", rx)))
					continue
				if CarRims.valid(rx) and not rr.has(rx) and rx != str(id):
					rr.append(rx)
			if not rr.is_empty():
				owned[str(id)].rims = rr
		if e.has("rim"):
			var rf := str(merged[str(e.rim)].get("into", "")) if merged.has(str(e.rim)) else str(e.rim)
			if owned[str(id)].get("rims", []).has(rf):
				owned[str(id)].rim = rf
	save.owned = owned
	if not save.owned.has(save.current):
		save.current = save.owned.keys()[0] if not save.owned.is_empty() else ""
	if save.owned.is_empty():
		save.starter = false   # nothing to drive: offer the starter choice again
	# championships in progress: drop any whose field no longer resolves
	var champ := {}
	for eid in save.champ:
		var cs = save.champ[eid]
		if not (cs is Dictionary) or not (cs.get("field") is Array) or not (cs.get("points") is Dictionary):
			continue
		var ok := true
		for f in cs.field:
			if f is Dictionary and merged.has(str(f.get("id", ""))):
				f.id = str(merged[str(f.id)].get("into", ""))
			if not (f is Dictionary) or not by_id.has(str(f.get("id", ""))):
				ok = false
		if ok:
			cs.round = maxi(int(cs.get("round", 0)), 0)
			if cs.has("fin") and not (cs.fin is Dictionary):
				cs.erase("fin")
			champ[eid] = cs
	save.champ = champ
	for eid in save.champ:
		var pts := {}
		for who in save.champ[eid].points:
			pts[str(who)] = int(save.champ[eid].points[who])
		save.champ[eid].points = pts
	for eid in save.career.keys():
		if not (save.career[eid] is Dictionary):
			save.career.erase(eid)
			continue
		var cr: Dictionary = save.career[eid]
		cr.done = bool(cr.get("done", false))
		cr.best = int(cr.get("best", 99))
		cr.medal = clampi(int(cr.get("medal", 0)), 0, 3)
	for key in save.records.keys():
		if not (save.records[key] is float or save.records[key] is int) or float(save.records[key]) <= 0.0:
			save.records.erase(key)
	# track variants with a podium or a medal: known ids only, each once
	var vs := []
	for vid in save.variants:
		if vid is String and Variants.valid(vid) and not vid in vs:
			vs.append(vid)
	save.variants = vs
	if old_layouts < 2:
		_drop_old_layout_times()
	save.layouts = LAYOUTS
	if not (save.daily.get("done") is Array):
		save.daily = def.daily
	save.daily.date = str(save.daily.get("date", ""))
	for sk in def.stats:
		if not save.stats.has(sk):
			save.stats[sk] = def.stats[sk]
	# counters are whole numbers; distance stays a float
	for sk in save.stats.keys():
		var sv = save.stats[sk]
		if sk == "distance":
			save.stats[sk] = maxf(float(sv), 0.0) if (sv is float or sv is int) else 0.0
		elif sv is float or sv is int:
			save.stats[sk] = maxi(int(sv), 0)
		elif sk == "class_wins" and sv is Dictionary:
			var cw := {}
			for c in sv:
				cw[str(c)] = int(sv[c])
			save.stats[sk] = cw
		elif sk == "title_classes" and sv is Array:
			var tc := []
			for c in sv:
				if not str(c) in tc:
					tc.append(str(c))
			save.stats[sk] = tc
		else:
			save.stats.erase(sk)
	var claimed := []
	for g in save.goals_claimed:
		if not str(g) in claimed:
			claimed.append(str(g))
	save.goals_claimed = claimed
	Trophies.sanitize(save)   # trophy cards (build 142)
	# settings: right type, valid choice
	var st: Dictionary = save.settings
	for sk in def.settings:
		var dv = def.settings[sk]
		var v = st.get(sk, dv)
		match typeof(dv):
			TYPE_BOOL:
				st[sk] = bool(v) if (v is bool or v is int or v is float) else dv
			TYPE_INT:
				st[sk] = int(v) if (v is int or v is float) else dv
			TYPE_FLOAT:
				st[sk] = float(v) if (v is int or v is float) else dv
			TYPE_STRING:
				st[sk] = str(v) if v is String else dv
			TYPE_DICTIONARY:
				st[sk] = v if v is Dictionary else dv.duplicate()
	# the moved touch buttons: centre as a share of the screen and a size factor, each in range
	var lay := {}
	for n in st.touch_layout:
		var e = st.touch_layout[n]
		if e is Dictionary and str(n) in ["left", "right", "gas", "brake", "hand", "up", "down", "nos", "wheel"]:
			lay[str(n)] = {"x": clampf(float(e.get("x", 0.5)), 0.0, 1.0), "y": clampf(float(e.get("y", 0.5)), 0.0, 1.0), "s": clampf(float(e.get("s", 1.0)), 0.5, 1.8)}
	st.touch_layout = lay
	# songs switched off (build 47): known song ids only, and never all of them
	var off := []
	if st.get("songs_off") is Array:
		var ids := []
		for t in Music.TRACKS:
			ids.append(t[0])
		for sid in st.songs_off:
			if str(sid) in ids and not str(sid) in off:
				off.append(str(sid))
		if off.size() >= ids.size():
			off = []
	st.songs_off = off
	if typeof(st.get("line")) != TYPE_STRING:
		st.line = line_mode_from(st.get("line"))
	st.controls = st.controls if st.controls in ["buttons", "tilt", "wheel"] else "buttons"
	st.haptics_level = clampi(st.haptics_level, 1, 3)
	st.wheel_sens = clampf(st.wheel_sens, 0.5, 2.0)
	st.units = st.units if st.units in ["mph", "kmh"] else "mph"
	st.line = st.line if st.line in ["off", "braking", "full"] else "full"
	# 0..4: the cockpit (4) came in update 106 and a save kept clamping it back to Bumper (build 138)
	st.camera = clampi(st.camera, 0, 4)
	st.tilt_horizon = clampi(int(st.get("tilt_horizon", 2)), 0, 2)
	st.quality = clampi(st.quality, 0, 2)
	st.difficulty = clampi(st.difficulty, 0, DIFFS.size() - 1)
	# update 77 (Jesse): the game always runs at a locked 30 and frame rate is no longer a setting,
	# so an old saved choice is dropped and can't come back
	st.erase("fps")
	st.erase("fps_v75")
	st.steer_sens = clampf(st.steer_sens, 0.5, 2.0)
	st.sfx = clampf(st.sfx, 0.0, 1.0)
	st.engine = clampf(st.engine, 0.0, 1.0)
	st.touch_size = clampi(st.touch_size, 0, 2)
	st.touch_opacity = clampf(st.touch_opacity, 0.2, 1.0)


static func line_mode_from(v) -> String:
	if v is bool:
		return "full" if v else "off"
	return "full"


## Lap records and ghosts from before a circuit's layout changed no longer mean anything.
func _drop_old_layout_times() -> void:
	for key in save.records.keys():
		if str(key).get_slice("|", 0) in LAYOUT_CHANGED:
			save.records.erase(key)
	var gd := "user://ghosts"
	if DirAccess.dir_exists_absolute(gd):
		for f in DirAccess.get_files_at(gd):
			for tid in LAYOUT_CHANGED:
				# "<track>_<class>.ghost": the class is one letter, so riviera_ never matches riviera_r_
				if f.begins_with(tid + "_") and f.trim_prefix(tid + "_").length() <= 8:
					DirAccess.remove_absolute(gd + "/" + f)


## Rally is gone (build 136): its medals and stage times, and the Pinewood Pass records
## ("<variant>|<class>") and ghosts ("<variant>_<class>.ghost"). Runs once: the
## save loses its "rally" entry here. The money a medal paid stays.
func _drop_rally() -> void:
	save.erase("rally")
	for key in save.records.keys():
		if str(key).get_slice("|", 0).get_slice("@", 0) in RALLY_GONE:
			save.records.erase(key)
	var gd := "user://ghosts"
	if DirAccess.dir_exists_absolute(gd):
		for f in DirAccess.get_files_at(gd):
			# "<variant>_<class>.ghost": the variant is the layout, or "<layout>@<time>-<weather>"
			var stem := f.trim_suffix(".ghost")
			var cut := stem.rfind("_")
			if f.ends_with(".ghost") and cut > 0 and stem.left(cut).get_slice("@", 0) in RALLY_GONE:
				DirAccess.remove_absolute(gd + "/" + f)
	var keep := []
	for vid in save.variants:
		if not str(vid).get_slice("@", 0) in RALLY_GONE:
			keep.append(vid)
	save.variants = keep


## Write the save safely: to a temporary file first, read it back, then swap it in and keep
## the previous save as a backup. A crash at any point leaves a readable copy.
func save_game() -> void:
	_save_due = -1.0
	var txt := JSON.stringify(_save_to_write(), "", true, true)
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if f == null:
		push_error("save: cannot write " + TMP_PATH)
		return
	f.store_string(txt)
	f.flush()
	f.close()
	if FileAccess.get_file_as_string(TMP_PATH) != txt:
		push_error("save: verify failed, keeping the old save")
		return
	if FileAccess.file_exists(SAVE_PATH) and _read_json(SAVE_PATH) != null:
		DirAccess.remove_absolute(BAK_PATH)
		DirAccess.rename_absolute(SAVE_PATH, BAK_PATH)
	if DirAccess.rename_absolute(TMP_PATH, SAVE_PATH) != OK:
		DirAccess.copy_absolute(TMP_PATH, SAVE_PATH)


# ------------------------------------------------------------------ garage edits (build 139)
## Jesse: "we need a save button on all of the tabs so we know for sure that the customization
## stuck". While the garage is open on a car, its looks and tune can change freely and show on the
## car (a test drive uses them too), but the save file keeps them as they were until Save. Discard
## puts them back; leaving the garage asks which.
const EDIT_KEYS := ["tune", "paint", "glow", "flame", "decals", "rim"]
var edit_id := ""
var _edit_snap := {}


func _edit_take(id: String) -> Dictionary:
	var e: Dictionary = save.owned.get(id, {})
	var d := {}
	for k in EDIT_KEYS:
		if e.has(k):
			d[k] = e[k].duplicate(true) if (e[k] is Dictionary or e[k] is Array) else e[k]
	return d


## Start editing a car (the garage opened on it). Unsaved edits to another car are dropped.
func edit_begin(id: String) -> void:
	if id == edit_id and owned(id):
		return
	if edit_pending():
		edit_discard()
	edit_id = id if owned(id) else ""
	_edit_snap = _edit_take(id) if edit_id != "" else {}


## Whether the car being edited differs from what is saved.
func edit_pending() -> bool:
	if edit_id == "" or not owned(edit_id):
		return false
	return JSON.stringify(_edit_take(edit_id), "", true) != JSON.stringify(_edit_snap, "", true)


func edit_commit() -> void:
	if edit_id != "" and owned(edit_id):
		_edit_snap = _edit_take(edit_id)
	save_game()


func edit_discard() -> void:
	if edit_id != "" and owned(edit_id):
		var e: Dictionary = save.owned[edit_id]
		for k in EDIT_KEYS:
			if _edit_snap.has(k):
				var v = _edit_snap[k]
				e[k] = v.duplicate(true) if (v is Dictionary or v is Array) else v
			else:
				e.erase(k)
		_pi_cache.clear()
	save_game()


## Done editing (the garage closed, after a save or a discard).
func edit_end() -> void:
	edit_id = ""
	_edit_snap = {}


## What goes to disk: the save, with the car being edited as it was last saved.
func _save_to_write() -> Dictionary:
	if not edit_pending():
		return save
	var out := save.duplicate()
	out.owned = (save.owned as Dictionary).duplicate()
	var e: Dictionary = (save.owned[edit_id] as Dictionary).duplicate()
	for k in EDIT_KEYS:
		if _edit_snap.has(k):
			e[k] = _edit_snap[k]
		else:
			e.erase(k)
	out.owned[edit_id] = e
	return out


## For rapid changes (sliders): write once things settle.
func save_soon() -> void:
	_save_due = 0.6


func _process(delta: float) -> void:
	if _save_due > 0.0:
		_save_due -= delta
		if _save_due <= 0.0:
			save_game()


func _notification(what: int) -> void:
	# the phone can close the app at any time once it is in the background
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST]:
		if _save_due > 0.0 or what != NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_game()


## Racing line overlay: "off", "braking" (only where you need to slow) or "full".
func line_mode() -> String:
	var v = setting("line")
	if typeof(v) == TYPE_BOOL:
		return "full" if v else "off"
	return String(v) if String(v) in ["off", "braking", "full"] else "full"


# ------------------------------------------------------------------ backup codes
## The whole save as one line of text, to keep somewhere safe (a note, an email to yourself)
## and paste back on this or another phone. Settings stay with the phone.
const CODE_TAG := "APEXGT1"  # kept from the Apex GT days so old backup codes still restore


func backup_code() -> String:
	var d := save.duplicate(true)
	d.erase("settings")
	var txt := JSON.stringify(d)
	var raw := txt.to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_GZIP)
	return "%s.%d.%s.%s" % [CODE_TAG, raw.size(), txt.md5_text().substr(0, 10), Marshalls.raw_to_base64(packed)]


## Read a backup code. Returns {"ok": true, "data": Dictionary} or {"ok": false, "why": String}.
func read_backup(code: String) -> Dictionary:
	var parts := code.strip_edges().replace("\n", "").replace(" ", "").split(".")
	if parts.size() != 4 or parts[0] != CODE_TAG:
		return {"ok": false, "why": "That is not an ATR Motorsport backup code."}
	var n := int(parts[1])
	if n <= 0 or n > 8 * 1024 * 1024:
		return {"ok": false, "why": "The backup code is damaged."}
	var packed := Marshalls.base64_to_raw(parts[3])
	if packed.is_empty():
		return {"ok": false, "why": "The backup code is incomplete. Copy all of it and try again."}
	var raw := packed.decompress(n, FileAccess.COMPRESSION_GZIP)
	var txt := raw.get_string_from_utf8()
	if raw.size() != n or txt.md5_text().substr(0, 10) != parts[2]:
		return {"ok": false, "why": "The backup code is incomplete. Copy all of it and try again."}
	var j := JSON.new()
	if j.parse(txt) != OK or not (j.data is Dictionary) or not j.data.has("money") or not j.data.has("owned"):
		return {"ok": false, "why": "The backup code is damaged."}
	return {"ok": true, "data": j.data}


## Replace progress with a backup (the current progress is written to save.bak.json first).
func restore_backup(d: Dictionary) -> void:
	save_game()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.copy_absolute(SAVE_PATH, BAK_PATH)
	var keep: Dictionary = save.settings.duplicate()
	save = default_save()
	for k in d:
		if k == "stats" and d.stats is Dictionary:
			for sk in d.stats:
				save.stats[sk] = d.stats[sk]
		elif k != "settings":
			save[k] = d[k]
	save.settings = keep
	_sanitize()
	save.version = VERSION
	save_game()
	money_changed.emit(int(save.money))


## Controller mode (Jesse, Dec 12): while a game controller is connected the on-screen controls
## stay hidden and the focus rings show; they come back when it disconnects. Phones list some
## built-in parts as controllers (fingerprint readers, pens, key panels), so those don't count.
signal pad_mode_changed(on: bool)
var pad_mode := false
const NOT_PADS := ["uinput", "fpc", "fingerprint", "gpio", "pen", "stylus", "virtual", "touch", "keypad", "sec_", "qwerty", "headset", "sensor"]


func real_pads() -> Array:
	var out := []
	for j in Input.get_connected_joypads():
		var nm := Input.get_joy_name(j).to_lower()
		var skip := false
		for w in NOT_PADS:
			if nm.contains(w):
				skip = true
				break
		if not skip:
			out.append(j)
	return out


func _refresh_pads() -> void:
	var on := not real_pads().is_empty()
	if on != pad_mode:
		_set_pad_mode(on)


func _input(event: InputEvent) -> void:
	# a controller that sends input is connected, even if its connection was missed
	if not pad_mode and ((event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5)):
		if real_pads().has(event.device):
			_set_pad_mode(true)


func _set_pad_mode(on: bool) -> void:
	pad_mode = on
	UI.set_pad_mode(on)
	pad_mode_changed.emit(on)


func setting(key: String):
	return save.settings.get(key)


func set_setting(key: String, value) -> void:
	save.settings[key] = value
	save_soon()
	apply_settings()


func apply_settings() -> void:
	if music and music.is_inside_tree():
		music.refresh()
	Toon.on = bool(save.settings.get("toon", true)) and OS.get_environment("APEX_TOONOFF") == ""
	# 30 or 60 (build 143, Jesse's graphics brief: "a locked 60 FPS on mid-to-high-end phones, an
	# absolute rock-solid 30 floor"). 30 stays the default; Settings > Frame rate picks 60, which
	# draws the 3D a step smaller (render_scale) to keep each 16.7 ms frame in budget.
	Engine.max_fps = 60 if fps60() else FPS
	# even pacing (update 75): the limiter keeps a fixed cadence of 33.3 ms (four refreshes of a
	# 120 Hz screen, two of a 60 Hz one), and the jitter fix snaps the physics to it, so every
	# frame runs the same number of 120 Hz physics steps (4 at 30, 2 at 60) instead of now 3,
	# now 5, which shows as a stutter even when the average is right
	Engine.physics_jitter_fix = 0.5
	# no physics catch-up beyond what the frame rate needs (build 109). It used to allow one step
	# more, so a slow frame could slow the game for a moment; on a phone that runs close to its
	# budget (rain races most of all) the fifth step made the frame miss the screen refresh, the
	# next frame then asked for five again, and the game stuck at 20 fps until a pause let it reset.
	# Now a slow frame slows the game by a hair for that frame and the next one is on time again.
	# APEX_MAXSTEPS=<n> allows n extra steps, for comparing in tests.
	var extra := int(OS.get_environment("APEX_MAXSTEPS")) if OS.get_environment("APEX_MAXSTEPS") != "" else 0
	Engine.max_physics_steps_per_frame = clampi(ceili(float(Engine.physics_ticks_per_second) / maxf(1.0, float(Engine.max_fps))) + extra, 2, 6)
	var vp := get_viewport()
	if vp:
		vp.scaling_3d_scale = render_scale()
		# FSR's sharpened upscale only exists in the Forward+ renderer; the game runs the Mobile one,
		# where asking for it only logs an error (found in update 74), so the plain stretch stays
		if RenderingServer.get_current_rendering_method() == "forward_plus":
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.fsr_sharpness = 0.2
		else:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X][quality()]
	var q2: int = quality()
	# High drew a 4096 shadow map (update 51: 2048, with tighter cascades in track_builder): the
	# shadow pass doesn't shrink with the 3D size, so on a phone it set High's floor
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048][q2], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW][q2])


## A limiter on the main output (polish pass 6, build 32): eight engines, a crash and the music
## can add up past full scale, which crackles on a phone speaker. This holds the peaks just under
## it and leaves quieter moments as they were. Added once at start, before any sound plays.
func _add_limiter() -> void:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.5
	lim.release = 0.12
	AudioServer.add_bus_effect(0, lim)


func quality() -> int:
	return clampi(int(save.settings.quality), 0, 2)


func fps60() -> bool:
	return bool(save.settings.get("fps60", false))


## How sharp the 3D is drawn for the Quality setting (build 23): a share of the screen, but no
## more rows than Low 720, Medium 900, High 1080. A phone screen with 1440 rows looks the same
## at 1080 and the graphics chip draws 44% fewer pixels.
func render_scale() -> float:
	var q := quality()
	# at a steady 30 each frame has twice the time, so the 3D aims higher: Low 900 rows,
	# Medium 1080 (full size on a 1080p screen), High 1440 (update 75)
	var share: float = [0.85, 1.0, 1.0][q]
	var vp := get_viewport()
	if vp == null:
		return share
	var rows := float(DisplayServer.window_get_size().y)
	if rows <= 0.0:
		return share
	# at 60 each frame has half the time: a step down (Low 720, Medium 900, High 1080)
	var cap: Array = [720, 900, 1080] if fps60() else [900, 1080, 1440]
	return clampf(minf(share, float(cap[q]) / rows), 0.5, 1.0)


static func high_end_gpu() -> bool:
	var n := RenderingServer.get_video_adapter_name().to_lower()
	for k in ["adreno (tm) 7", "adreno (tm) 8", "immortalis", "mali-g7", "mali-g9", "apple", "xclipse"]:
		if n.contains(k):
			return true
	return false


# ------------------------------------------------------------------ money & cars
func money() -> int:
	return int(save.money)


func add_money(n: int, persist := true) -> void:
	save.money = int(save.money) + n
	if n > 0:
		save.stats.earned = int(save.stats.earned) + n
	money_changed.emit(int(save.money))
	if persist:
		save_game()


func base(id: String) -> Dictionary:
	return by_id.get(id, {})


## Rarity 0 (Common) to 4 (Legendary), set per class in data/cars.json by tools/rarity.py.
func rarity(id: String) -> int:
	return int(base(id).get("rarity", 0))


func owned(id: String) -> bool:
	return save.owned.has(id)


func entry(id: String) -> Dictionary:
	if not save.owned.has(id):
		return {"upgrades": {}, "tune": {}, "damage": {}}
	return save.owned[id]


func spec(id: String, with_damage := true) -> Dictionary:
	var e := entry(id)
	return Perf.build(base(id), e.get("upgrades", {}), e.get("tune", {}), e.get("damage", {}) if with_damage else {})


## PI with a different set of parts (the garage's upgrade previews), cached like pi().
func pi_with(id: String, up: Dictionary) -> int:
	var e := entry(id)
	var key := id + JSON.stringify(up) + JSON.stringify(e.get("tune", {}))
	if not _pi_cache.has(key):
		_pi_cache[key] = Perf.rating(base(id), Perf.build(base(id), up, e.get("tune", {})))
	return _pi_cache[key]


func pi(id: String) -> int:
	if not owned(id):
		return int(base(id).pi)
	var e := entry(id)
	var key := id + JSON.stringify(e.get("upgrades", {})) + JSON.stringify(e.get("tune", {}))
	if not _pi_cache.has(key):
		_pi_cache[key] = Perf.rating(base(id), Perf.build(base(id), e.get("upgrades", {}), e.get("tune", {})))
	return _pi_cache[key]


func cls(id: String) -> Dictionary:
	return Perf.pi_class(pi(id))


var _car_tags := {}

## "speed", "accel", "traction", "handling" or "balanced": the car's strongest stat for its class, from
## data/car_tags.json (tools/gen_car_tags.gd, update 99).
func car_tag(id: String) -> String:
	if _car_tags.is_empty() and FileAccess.file_exists("res://data/car_tags.json"):
		_car_tags = JSON.parse_string(FileAccess.get_file_as_string("res://data/car_tags.json"))
	return str(_car_tags.get(id, "handling"))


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


## The car's paint: {"c": "rrggbb" or "" for factory, "f": "gloss" / "metal" / "matte"}.
func paint(id: String) -> Dictionary:
	return entry(id).get("paint", {"c": "", "f": "gloss"}) if owned(id) else {"c": "", "f": "gloss"}


func set_paint(id: String, hex: String, finish: String) -> void:
	if not owned(id):
		return
	save.owned[id].paint = {"c": hex, "f": finish}
	save_soon()


## Neon underglow colour (hex, "" for none) and nitrous flame colour of an owned car (build 82).
func glow(id: String) -> String:
	return str(entry(id).get("glow", "")) if owned(id) else ""


func flame(id: String) -> String:
	return str(entry(id).get("flame", CarGlow.FLAME_DEFAULT)) if owned(id) else CarGlow.FLAME_DEFAULT


func set_glow(id: String, hx: String) -> void:
	if not owned(id) or not CarGlow.valid_glow(hx):
		return
	if hx == "":
		save.owned[id].erase("glow")
	else:
		save.owned[id].glow = hx
	save_soon()


func set_flame(id: String, hx: String) -> void:
	if not owned(id) or not CarGlow.valid_flame(hx):
		return
	save.owned[id].flame = hx
	save_soon()


## Rims (update 89): the rim fitted to an owned car ("" for its own), and the ones bought for it.
## A rim is known by the id of the car it comes from (data/rims.json).
func rim(id: String) -> String:
	var r := str(entry(id).get("rim", "")) if owned(id) else ""
	return r if CarRims.valid(r) else ""


func rims_owned(id: String) -> Array:
	return entry(id).get("rims", []) if owned(id) else []


func has_rim(id: String, r: String) -> bool:
	return r == "" or r == id or rims_owned(id).has(r)


## Fit a rim: free when it's the car's own or already bought for this car, else it's bought now.
func fit_rim(id: String, r: String) -> bool:
	if not owned(id):
		return false
	if r == id:
		r = ""
	if r != "" and not CarRims.valid(r):
		return false
	if not has_rim(id, r):
		var cost := CarRims.price(r)
		if money() < cost:
			return false
		add_money(-cost, false)
		var arr: Array = save.owned[id].get("rims", []).duplicate()
		arr.append(r)
		save.owned[id].rims = arr
	if r == "":
		save.owned[id].erase("rim")
	else:
		save.owned[id].rim = r
	save_soon()
	return true


## Stickers on an owned car (see car_decals.gd).
func decals(id: String) -> Array:
	return entry(id).get("decals", []) if owned(id) else []


func set_decals(id: String, arr: Array) -> void:
	if not owned(id):
		return
	save.owned[id].decals = CarDecals.clean(arr)
	save_soon()


func ride(id: String) -> float:
	return float(entry(id).get("tune", {}).get("ride", 0.0))


func give_car(id: String) -> void:
	save.owned[id] = {"upgrades": {}, "tune": {}, "damage": {}, "races": 0, "wins": 0}
	save.current = id
	save_game()
	garage_changed.emit()


func buy(id: String) -> bool:
	if owned(id) or money() < price(id):
		return false
	add_money(-price(id), false)
	give_car(id)
	return true


func sell(id: String) -> bool:
	if not owned(id) or save.owned.size() <= 1 or is_prize(id):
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
	add_money(-cost, false)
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


## Saved tunes (build 46): a few slots per car to keep tunes you like and swap between them.
const TUNE_SLOTS := 3

func tune_slots(id: String) -> Array:
	var ts: Array = entry(id).get("tunes", []) if owned(id) else []
	var out := []
	for i in TUNE_SLOTS:
		out.append(ts[i] if i < ts.size() and ts[i] is Dictionary else {})
	return out


func tune_name(tune: Dictionary) -> String:
	if tune.is_empty() or tune.keys() == ["ride"]:
		return "Stock"
	if tune.has("preset"):
		var i := int(tune.preset)
		if i >= 0 and i < Perf.PRESETS.size():
			return str(Perf.PRESETS[i].name)
	return "Custom"


func save_tune_slot(id: String, slot: int) -> void:
	if not owned(id) or slot < 0 or slot >= TUNE_SLOTS:
		return
	var ts := tune_slots(id)
	var cur: Dictionary = entry(id).get("tune", {})
	ts[slot] = {"name": tune_name(cur), "tune": cur.duplicate(true)}
	save.owned[id].tunes = ts
	save_game()


func load_tune_slot(id: String, slot: int) -> bool:
	if not owned(id) or slot < 0 or slot >= TUNE_SLOTS:
		return false
	var t: Dictionary = tune_slots(id)[slot]
	if t.is_empty():
		return false
	save.owned[id].tune = (t.tune as Dictionary).duplicate(true)
	save_game()
	return true


func clear_tune_slot(id: String, slot: int) -> void:
	if not owned(id) or slot < 0 or slot >= TUNE_SLOTS:
		return
	var ts := tune_slots(id)
	ts[slot] = {}
	save.owned[id].tunes = ts
	save_game()


func set_tune(id: String, key: String, value: float) -> void:
	if not save.owned[id].has("tune"):
		save.owned[id].tune = {}
	save.owned[id].tune[key] = value
	save.owned[id].tune.erase("preset")   # a moved slider makes it a custom tune
	save_soon()


func damage_level(id: String) -> float:
	var d: Dictionary = entry(id).get("damage", {})
	return clampf(d.get("body", 0.0) * 0.5 + d.get("engine", 0.0) * 0.25 + d.get("aero", 0.0) * 0.15 + d.get("susp", 0.0) * 0.1, 0.0, 1.0)


func repair_cost(id: String) -> int:
	var dmg := damage_level(id)
	if dmg <= 0.001:
		return 0
	# build 18: never more than 12% of the car's price, and light damage costs far less than that
	var full := float(price(id)) * 0.12
	var c := full * pow(dmg, 1.3)
	return int(clampf(round(c / 50.0) * 50.0, minf(100.0, full), full))


func repair(id: String) -> bool:
	var c := repair_cost(id)
	if c <= 0 or money() < c:
		return false
	add_money(-c, false)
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
			var raw := int(c.get("pi_raw", c.pi))
			if c.type == t and raw >= 230 and raw <= 395 and not c.type in used_types:
				if best == null or raw > int(best.get("pi_raw", best.pi)):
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
	var c = Perf.pi_class(pi(player_id)) if cls_id == "" else Perf.CLASSES[Perf.class_index(cls_id)]
	var p_pi := clampi(pi(player_id), int(c.min), int(c.max))
	# rivals within 110 raw PI of the player, as before build 103; the class range is narrower
	# than that now, so the window is scaled to it
	var w := maxi(10, int(round(110.0 * Perf.class_scale(c.id))))
	var fam := family(base(player_id).type)
	var pool := []
	for car in cars:
		if car.id == player_id:
			continue
		# rivals are in the event's class, like the player has to be; a car rated below the window
		# comes along when its upgrades can bring it up into it (build 103: a fully upgraded car
		# rates at the top of its class, above every stock car there)
		if car.pi >= c.min and car.pi <= c.max and int(car.pi) - p_pi < w and (p_pi - int(car.pi) < w or pi_max(car.id) >= p_pi - w):
			pool.append(car)
	var same := pool.filter(func(x): return family(x.type) == fam)
	if same.size() >= n:
		pool = same
	elif pool.size() < n:
		pool = cars.filter(func(x): return x.id != player_id and x.pi >= c.min and x.pi <= c.max)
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
		var f := {"id": car.id, "skill": sk, "aggression": rng.randf_range(0.4, 0.95), "name": names[i % names.size()]}
		# a car under the window fits parts to land somewhere in it
		if p_pi - int(car.pi) >= w:
			var up := fit_upgrades(car.id, rng.randi_range(p_pi - w, p_pi), rng, int(c.min), int(c.max))
			if not up.is_empty():
				f.up = up
				f.pi = Perf.rating(base(car.id), Perf.build(base(car.id), up, {}))
		out.append(f)
	return out


# ------------------------------------------------------------------ body types and series
## A car's body type id ("coupe", "pickup", ...).
func body(id: String) -> String:
	return _body_of.get(str(base(id).get("type", "")), "coupe")


func body_name(b: String) -> String:
	for row in BODIES:
		if row[0] == b:
			return row[1]
	return b


## The highest PI a car reaches with every upgrade fitted (worked out once, then kept).
func pi_max(id: String) -> int:
	if not _pi_max.has(id):
		var full := {}
		for k in Perf.UPGRADES:
			full[k] = 3
		_pi_max[id] = Perf.rating(base(id), Perf.build(base(id), full, {}))
	return _pi_max[id]


## True when the car can be made to fit this class. Since build 103 a car stays in the class its
## stock PI puts it in, whatever its upgrades, so this is that class.
func can_reach(id: String, cls_id: String) -> bool:
	var c: Dictionary = Perf.CLASSES[Perf.class_index(cls_id)]
	return int(base(id).pi) <= c.max and pi_max(id) >= c.min


func _build_series() -> void:
	_series_events.clear()
	for si in SERIES.size():
		var sr: Dictionary = SERIES[si]
		for k in 6:
			var c: String = sr.classes[k]
			var ti := (si + k) % TRACK_IDS.size()
			var track_id: String = TRACK_IDS[ti] + ("_r" if (si + k) % 3 == 2 else "")
			var row: Array = SERIES_CONDS[k]
			var tm: String = row[0] if row[0] != "" else Variants.NATIVE[TRACK_IDS[ti]]
			_series_events.append({"id": "series_%s_%d" % [sr.id, k + 1], "cls": c, "type": "race", "series": sr.id, "body": sr.body,
				"round_i": k, "name": "%s, round %d" % [sr.name, k + 1], "tracks": [track_id], "laps": 2 if c in ["D", "C"] else 3,
				"field": 8, "reward": int(CLASS_PAY[c] * 1.15), "conds": [[tm, row[1]]]})


func series_def(sid: String) -> Dictionary:
	for sr in SERIES:
		if sr.id == sid:
			return sr
	return {}


func series_events(sid: String) -> Array:
	return _series_events.filter(func(e): return e.series == sid)


## A round is open once the round before it has a podium.
func series_open(e: Dictionary) -> bool:
	if int(e.round_i) == 0:
		return true
	return int(career_state("series_%s_%d" % [e.series, int(e.round_i)]).get("best", 99)) <= 3


## Rounds of a series finished on the podium.
func series_progress(sid: String) -> int:
	var n := 0
	for e in series_events(sid):
		if int(career_state(e.id).get("best", 99)) <= 3:
			n += 1
	return n


func series_bonus(sid: String) -> int:
	var sr := series_def(sid)
	return int(CLASS_PAY[sr.classes[5]] * 2.5) if not sr.is_empty() else 0


func series_eligible(car_id: String, e: Dictionary) -> bool:
	return car_id != "" and body(car_id) == e.body and class_ok(car_id, e.cls)


## The player's cars that may enter this round, best fit (highest PI under the limit) first.
func series_cars_owned(e: Dictionary) -> Array:
	var out: Array = save.owned.keys().filter(func(id): return series_eligible(id, e))
	out.sort_custom(func(a, b): return pi(a) > pi(b))
	return out


## The player's cars of this round's type that its class takes stock but whose upgrades
## (or lack of them) leave outside it now, so the round can say why and where to fix it.
func series_cars_near(e: Dictionary) -> Array:
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	var out: Array = save.owned.keys().filter(func(id):
		if body(id) != e.body or series_eligible(id, e):
			return false
		var stock: int = int(base(id).pi)
		return (stock >= int(c.min) and stock <= int(c.max)) or (pi(id) < int(c.min) and pi_max(id) >= int(c.min)))
	out.sort_custom(func(a, b): return absi(pi(a) - int(c.max)) < absi(pi(b) - int(c.max)))
	return out


## An example car for a type, to picture on its Series card: the one nearest the middle of
## that type's PI range, so it reads as typical rather than the slowest or wildest.
func body_example(b: String) -> String:
	var ids: Array = cars.filter(func(x): return body(x.id) == b and not bool(x.get("race", false))).map(func(x): return x.id)
	if ids.is_empty():
		ids = cars.filter(func(x): return body(x.id) == b).map(func(x): return x.id)
	if ids.is_empty():
		return ""
	ids.sort_custom(func(a, b2): return int(base(a).pi) < int(base(b2).pi))
	return ids[ids.size() / 2]


## Upgrade levels that bring a car up toward target PI without going over (opponents in the
## Series run upgraded cars of the same body so every class has a full field).
## Parts for a rival's car that bring its PI close to `target` without passing `hi`, and at
## least to `lo` when the parts allow it (one level at a time, categories in a shuffled order).
func fit_upgrades(id: String, target: int, rng: RandomNumberGenerator, lo := 0, hi := 999) -> Dictionary:
	var b: Dictionary = base(id)
	var up := {}
	if int(b.pi) >= target:
		return up
	var cats: Array = ["tires", "engine", "weight", "suspension", "brakes", "gearbox", "aero"]
	for i in range(cats.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = cats[i]
		cats[i] = cats[j]
		cats[j] = t
	var cap := mini(target, hi)
	for lv in range(1, 4):
		for cat in cats:
			if int(up.get(cat, 0)) != lv - 1:
				continue
			up[cat] = lv
			if Perf.rating(b, Perf.build(b, up, {})) > cap:
				if lv == 1:
					up.erase(cat)
				else:
					up[cat] = lv - 1
	# still under the class: any further step that stays inside it
	var p := Perf.rating(b, Perf.build(b, up, {}))
	var guard := 0
	while p < lo and guard < 21:
		guard += 1
		var moved := false
		for cat in cats:
			var cur := int(up.get(cat, 0))
			if cur >= 3:
				continue
			up[cat] = cur + 1
			var np := Perf.rating(b, Perf.build(b, up, {}))
			if np <= hi:
				p = np
				moved = true
				break
			if cur == 0:
				up.erase(cat)
			else:
				up[cat] = cur
		if not moved:
			break
	return up


func series_field(e: Dictionary, car_id: String, skill: float, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	var pool: Array = cars.filter(func(x): return x.id != car_id and body(x.id) == e.body and can_reach(x.id, e.cls))
	if pool.is_empty():
		return opponents(car_id, e.field, skill, seed_v, e.cls)
	pool.shuffle()
	var p_pi := clampi(pi(car_id), c.min, c.max)
	var names := DRIVERS.duplicate()
	for i in names.size():
		var j := rng.randi() % names.size()
		var t = names[i]
		names[i] = names[j]
		names[j] = t
	var out := []
	var k := 0
	var tries := 0
	# a type with only a car or two in the class (build 103) fills its grid with more of them
	while out.size() < int(e.field) and tries < maxi(pool.size(), int(e.field)) * 3:
		var car: Dictionary = pool[k % pool.size()]
		k += 1
		tries += 1
		var sc := Perf.class_scale(e.cls)
		var target := clampi(p_pi + rng.randi_range(int(round(-35 * sc)), int(round(25 * sc))), int(c.min), int(c.max))
		var up := fit_upgrades(car.id, target, rng, int(c.min), int(c.max))
		var rp := Perf.rating(base(car.id), Perf.build(base(car.id), up, {}))
		# rivals are in the class too, like the player
		if rp < int(c.min) or rp > int(c.max):
			continue
		var sk := clampf(skill + rng.randf_range(-0.045, 0.03), 0.75, 1.0)
		out.append({"id": car.id, "skill": sk, "aggression": rng.randf_range(0.4, 0.95), "name": names[out.size() % names.size()], "up": up, "pi": rp})
	if out.is_empty():
		return opponents(car_id, e.field, skill, seed_v, e.cls)
	return out


## The AI level for one event (update 45): the player can set it on the event's card; until
## then it follows the AI level setting. A championship keeps the level it was started on.
func event_diff(id: String) -> int:
	var cs = save.champ.get(id)
	if cs is Dictionary and cs.has("diff"):
		return clampi(int(cs.diff), 0, DIFFS.size() - 1)
	return clampi(int(save.event_diff.get(id, setting("difficulty"))), 0, DIFFS.size() - 1)


func set_event_diff(id: String, i: int) -> void:
	save.event_diff[id] = clampi(i, 0, DIFFS.size() - 1)
	save_soon()


func start_series(e: Dictionary) -> void:
	var car := current()
	if not series_eligible(car, e) or not series_open(e):
		push_warning("start_series: %s is not a class %s %s, or the round is shut" % [car, e.cls, e.body])
		return
	return_page = "series"
	var di := event_diff(e.id)
	var diff: Dictionary = DIFFS[di]
	var field := with_grudges(series_field(e, car, diff.skill, hash(e.id) + Time.get_ticks_msec()), e.cls)
	pending = {"mode": "race", "event": e.id, "series": e.series, "track": e.tracks[0], "laps": e.laps, "car": car, "field": field,
		"grid": "mid", "reward": e.reward, "cls": e.cls, "goal": 0, "round": 0, "diff": di,
		"weather": event_weather(e), "time": event_time(e), "tyres": false}
	_set_variant()
	_go_race()


# ------------------------------------------------------------------ drift (build 26)
func _build_drift() -> void:
	_drift_events.clear()
	var tg = JSON.parse_string(FileAccess.get_file_as_string("res://data/drift_targets.json")) if FileAccess.file_exists("res://data/drift_targets.json") else {}
	_drift_targets = tg if tg is Dictionary else {}
	for ti in DRIFT_TIERS.size():
		var tier: Dictionary = DRIFT_TIERS[ti]
		for k in tier.events.size():
			var row: Array = tier.events[k]
			var id := "drift_%s_%d" % [tier.cls, k + 1]
			_drift_events.append({"id": id, "cls": tier.cls, "tier": ti, "name": row[4], "track": row[0], "time": row[1],
				"weather": row[2], "secs": int(row[3]), "reward": int(CLASS_PAY[tier.cls] * 0.9), "targets": drift_targets(id, tier.cls, int(row[3]))})


## Bronze, silver and gold scores. They come from data/drift_targets.json (tools/calib_drift.gd
## works them out from each circuit's corners and a typical car of the class); a rough figure
## from the time and class stands in if that file has no entry.
func drift_targets(id: String, cls_id: String, secs: int) -> Array:
	var t = _drift_targets.get(id)
	if t is Array and t.size() == 3:
		return [int(t[0]), int(t[1]), int(t[2])]
	var per_s: float = {"D": 110.0, "C": 125.0, "B": 140.0, "A": 155.0, "S": 170.0}.get(cls_id, 120.0)
	var g := per_s * secs
	return [int(snappedf(g * 0.35, 50.0)), int(snappedf(g * 0.62, 50.0)), int(snappedf(g, 50.0))]


func drift_events() -> Array:
	return _drift_events


func drift_event(id: String) -> Dictionary:
	for e in _drift_events:
		if e.id == id:
			return e
	return {}


func drift_state(id: String) -> Dictionary:
	return save.drift.get(id, {})


## A tier opens once three runs of the tier before it have a medal.
func drift_tier_open(ti: int) -> bool:
	if ti <= 0:
		return true
	var n := 0
	for e in _drift_events:
		if int(e.tier) == ti - 1 and int(drift_state(e.id).get("medal", 0)) >= 1:
			n += 1
	return n >= 3


func drift_medals(ti: int) -> Array:
	var out := []
	for e in _drift_events:
		if int(e.tier) == ti:
			out.append(int(drift_state(e.id).get("medal", 0)))
	return out


func start_drift(e: Dictionary) -> void:
	var car := current()
	if not class_ok(car, e.cls) or not drift_tier_open(int(e.tier)):
		push_warning("start_drift: %s is not class %s, or the tier is shut" % [car, e.cls])
		return
	return_page = "drift"
	pending = {"mode": "drift", "event": "", "drift": e.id, "track": e.track, "laps": 99, "car": car, "field": [],
		"grid": "mid", "reward": e.reward, "cls": e.cls, "goal": 0, "round": 0, "secs": e.secs, "targets": e.targets,
		"weather": e.weather, "time": e.time, "tyres": false}
	_set_variant()
	_go_race()


## The pay for a drift run: the step up to a better medal than before, and a tenth of the
## medal's worth for a repeat.
func drift_result(p: Dictionary, r: Dictionary, mult: float, notes: Array) -> Dictionary:
	var id: String = p.drift
	var score := int(r.get("drift_score", 0))
	var medal := int(r.get("medal", 0))
	var st: Dictionary = drift_state(id)
	var old_medal := int(st.get("medal", 0))
	var old_best := int(st.get("best", 0))
	var earned := 0
	if medal > old_medal:
		earned = int(p.reward * (DRIFT_PAY[medal] - DRIFT_PAY[old_medal]) * mult)
		notes.append(["", "Bronze", "Silver", "Gold"][medal] + " for the first time")
	elif medal > 0:
		earned = int(p.reward * DRIFT_PAY[medal] * 0.1 * mult)
	if score > old_best:
		if old_best > 0:
			notes.append("New best, %s more than before" % fmt_money(score - old_best))
		st.best = score
	st.medal = maxi(old_medal, medal)
	st.runs = int(st.get("runs", 0)) + 1
	save.drift[id] = st
	var e := drift_event(id)
	if not e.is_empty() and medal >= 1 and old_medal == 0:
		var ti := int(e.tier)
		if ti + 1 < DRIFT_TIERS.size() and drift_tier_open(ti + 1) and not drift_tier_was_open(ti + 1, id):
			notes.append("%s drifts are open" % DRIFT_TIERS[ti + 1].cls)
	return {"earned": earned, "success": medal >= 1, "best": int(st.best) if st.has("best") else score, "old_best": old_best}


## Whether the tier was already open before this event's first medal.
func drift_tier_was_open(ti: int, just_won: String) -> bool:
	var n := 0
	for e in _drift_events:
		if int(e.tier) == ti - 1 and e.id != just_won and int(drift_state(e.id).get("medal", 0)) >= 1:
			n += 1
	return n >= 3


# ------------------------------------------------------------------ drag (build 33)
func _build_drag() -> void:
	_drag_events.clear()
	for ti in DRAG_TIERS.size():
		var tier: Dictionary = DRAG_TIERS[ti]
		for k in tier.events.size():
			var row: Array = tier.events[k]
			var id := "drag_%s_%d" % [tier.cls, k + 1]
			_drag_events.append({"id": id, "cls": tier.cls, "tier": ti, "k": k, "name": row[2], "dist": float(row[0]), "time": row[1],
				"spot": float(row[3]), "sharp": float(row[4]), "boss": k == tier.events.size() - 1,
				"reward": int(CLASS_PAY[tier.cls] * DRAG_PAY[k])})


func drag_events() -> Array:
	return _drag_events


func drag_event(id: String) -> Dictionary:
	for e in _drag_events:
		if e.id == id:
			return e
	return {}


func drag_state(id: String) -> Dictionary:
	return save.drag.get(id, {})


## A tier opens once three runs of the tier before it are won.
func drag_tier_open(ti: int) -> bool:
	if ti <= 0:
		return true
	return drag_wins(ti - 1) >= 3


func drag_wins(ti: int, leave_out := "") -> int:
	var n := 0
	for e in _drag_events:
		if int(e.tier) == ti and e.id != leave_out and bool(drag_state(e.id).get("won", false)):
			n += 1
	return n


## "1/8 mile", "1/4 mile" or "1/2 mile" for a distance in metres.
## A distance given in metres, in the player's units ("4.2 mi", "6.8 km"); `dp` decimals.
func dist_text(m: float, dp := 1) -> String:
	if setting("units") == "kmh":
		return ("%." + str(dp) + "f km") % (m / 1000.0)
	return ("%." + str(dp) + "f mi") % (m / 1609.344)


## A speed given in km/h, in the player's units ("145 mph").
func speed_text(kmh: float) -> String:
	if setting("units") == "kmh":
		return "%d km/h" % int(round(kmh))
	return "%d mph" % int(round(kmh / 1.609344))


static func drag_dist_name(m: float) -> String:
	if m < 300.0:
		return "1/8 mile"
	if m < 600.0:
		return "1/4 mile"
	return "1/2 mile"


## The rival for an event: always the same car and driver, so a lost run can be learned and won.
## Picked by straight-line pace (update 96): PI rates a car round a circuit, where grip, brakes
## and aero count, so a grippy car near the top of the class could lose half a second to a lower
## rated car with more power. Now the rival's time down the strip sits at the event's spot
## between a slow and a fast car of the class: 0 a stock car at the bottom of the class, 1 the
## quickest cars built up to the top of it. Its PI still keeps it inside the class.
func drag_rival(e: Dictionary, car_id: String) -> Dictionary:
	var best := {}
	# the campaign's rivals are worked out ahead in data/drag_rivals.json (tools/gen_drag_rivals.gd),
	# with a second pick for when you drive the first one's car
	if _drag_table.is_empty() and FileAccess.file_exists("res://data/drag_rivals.json"):
		_drag_table = JSON.parse_string(FileAccess.get_file_as_string("res://data/drag_rivals.json"))
	for row in _drag_table.get(str(e.id), []):
		if str(row.id) != car_id and by_id.has(str(row.id)):
			var up := {}
			for k in row.up:
				up[k] = int(row.up[k])
			best = {"id": str(row.id), "up": up, "pi": int(row.pi), "et": float(row.et)}
			break
	if best.is_empty():
		best = drag_rival_pick(e, [car_id])
	return _drag_rival_finish(e, best)


var _drag_table := {}


## Works out a rival for a run, leaving out the given cars (see drag_rival).
func drag_rival_pick(e: Dictionary, leave_out: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(e.id))
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	var dist := float(e.get("dist", 402.34))
	var pool: Array = cars.filter(func(x): return not leave_out.has(x.id) and can_reach(x.id, e.cls) and not bool(x.get("electric", false)))
	if pool.is_empty():
		pool = cars.filter(func(x): return not leave_out.has(x.id))
	pool.sort_custom(func(a, b): return str(a.id) < str(b.id))
	var rng_range: Vector2 = drag_range(e.cls, dist)
	var target_et := lerpf(rng_range.x, rng_range.y, float(e.spot))
	var best := {}
	var best_d := 99999.0
	for tries in 28:
		var car: Dictionary = pool[rng.randi() % pool.size()]
		var want := rng.randi_range(int(c.min), int(c.max))
		var up := fit_upgrades(car.id, want, rng, int(c.min), int(c.max))
		var bs := Perf.build(base(car.id), up, {})
		var rp := Perf.rating(base(car.id), bs)
		if rp < int(c.min) or rp > int(c.max):
			continue
		var et := Perf.drag_et(bs, dist).x
		if absf(et - target_et) < best_d:
			best_d = absf(et - target_et)
			best = {"id": car.id, "up": up, "pi": rp, "et": et}
		if best_d <= 0.04:
			break
	if best.is_empty():
		var car0: Dictionary = pool[0]
		best = {"id": car0.id, "up": {}, "pi": int(base(car0.id).pi), "et": Perf.drag_et(base(car0.id), dist).x}
	return best


func _drag_rival_finish(e: Dictionary, best: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(e.id) + "|name")
	var bs: Dictionary = Perf.build(base(str(best.id)), best.up, {})
	best.kw = int(round(float(bs.power_kw)))
	best.kg = int(round(float(bs.mass)))
	var lvl := clampi(int(setting("difficulty")), 0, 3)
	var names := ["J. Reyes", "P. Doyle", "N. Sato", "C. Walsh", "B. Ortiz", "H. Kerr", "V. Lund", "F. Adeyemi"]
	# a tier's runs each get a different driver (the same name turned up twice in a tier before)
	var ni := (int(e.tier) * 3 + int(e.k)) % names.size() if e.has("k") else rng.randi() % names.size()
	best.name = str(DRAG_TIERS[int(e.tier)].boss) if bool(e.boss) else names[ni]
	best.sharp = clampf(float(e.sharp) + (lvl - 1) * 0.08, 0.2, 0.97)
	# the time shown for the rival counts its reaction to the green, as drag_mode gives it
	best.et = float(best.get("et", 0.0)) + lerpf(0.32, 0.06, float(best.sharp)) + 0.03
	best.skill = 0.9
	best.aggression = 0.2
	return best


var _drag_ranges := {}
## drag_range for each class and distance, worked out ahead (it takes a while on a phone).
## Rerun drag_range with the table emptied if the cars or Perf.drag_et change.
const DRAG_RANGE := {"D|201": Vector2(10.34, 9.06), "D|402": Vector2(15.65, 13.45), "D|804": Vector2(24.43, 20.69), "C|201": Vector2(9.51, 8.39), "C|402": Vector2(14.21, 12.11), "C|804": Vector2(21.59, 18.55), "B|201": Vector2(8.61, 7.65), "B|402": Vector2(12.72, 11.09), "B|804": Vector2(19.23, 16.79), "A|201": Vector2(7.75, 6.35), "A|402": Vector2(11.16, 9.40), "A|804": Vector2(16.60, 14.31), "S|201": Vector2(7.24, 6.53), "S|402": Vector2(10.71, 9.57), "S|804": Vector2(16.53, 14.62), "R|201": Vector2(6.76, 6.02), "R|402": Vector2(9.87, 8.65), "R|804": Vector2(15.05, 13.21)}

## The slow and fast ends of a class down the strip, in seconds: the slow end is a middling stock
## car at the bottom of the class, the fast end the quickest quarter of the cars built right up to
## the top of it (since build 103 that is every part fitted, as upgrades stay inside the class). Worked out once per class and distance.
func drag_range(cls_id: String, dist: float) -> Vector2:
	var key := "%s|%d" % [cls_id, int(dist)]
	if _drag_ranges.has(key):
		return _drag_ranges[key]
	if DRAG_RANGE.has(key):
		return DRAG_RANGE[key]
	var c: Dictionary = Perf.CLASSES[Perf.class_index(cls_id)]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var lo_t := []
	var hi_t := []
	for x in cars:
		if bool(x.get("electric", false)) or not can_reach(x.id, cls_id):
			continue
		var b: Dictionary = base(x.id)
		var lo_up := fit_upgrades(x.id, int(c.min), rng, int(c.min), int(c.max))
		var lo_s := Perf.build(b, lo_up, {})
		if Perf.rating(b, lo_s) <= int(c.max):
			lo_t.append(Perf.drag_et(lo_s, dist).x)
		var hi_s := Perf.build(b, fit_upgrades(x.id, int(c.max), rng, int(c.min), int(c.max)), {})
		if Perf.rating(b, hi_s) <= int(c.max) and Perf.rating(b, hi_s) >= int(c.min):
			hi_t.append(Perf.drag_et(hi_s, dist).x)
	lo_t.sort()
	hi_t.sort()
	var r := Vector2(20.0, 10.0)
	if not lo_t.is_empty() and not hi_t.is_empty():
		r = Vector2(lo_t[lo_t.size() / 2], hi_t[int(hi_t.size() * 0.25)])
	_drag_ranges[key] = r
	return r


## Your car's time down the strip for a run of this length, as the drag pages show it.
func drag_time(id: String, dist: float) -> Vector2:
	return Perf.drag_et(spec(id, false), dist)


## The same with another set of parts (the garage's upgrade previews).
func drag_time_with(id: String, up: Dictionary, dist: float) -> Vector2:
	return Perf.drag_et(Perf.build(base(id), up, entry(id).get("tune", {})), dist)


func start_drag(e: Dictionary) -> void:
	var car := current()
	if not class_ok(car, e.cls) or not drag_tier_open(int(e.tier)):
		push_warning("start_drag: %s is not class %s, or the tier is shut" % [car, e.cls])
		return
	return_page = "drag"
	pending = {"mode": "drag", "event": "", "drag": e.id, "track": "dragway", "laps": 1, "car": car,
		"field": [drag_rival(e, car)], "grid": "mid", "reward": e.reward, "cls": e.cls, "goal": 0, "round": 0,
		"dist": e.dist, "weather": "dry", "time": e.time, "tyres": false}
	_set_variant()
	_go_race()


## The pay for a drag run: the full prize the first time it is won, a fifth of it for a repeat
## win, nothing for a loss. Keeps the best time.
func drag_result(p: Dictionary, r: Dictionary, mult: float, notes: Array) -> Dictionary:
	var id: String = p.drag
	var won := bool(r.get("drag_won", false))
	var et := float(r.get("drag_et", 0.0))
	var st: Dictionary = drag_state(id)
	var was_won := bool(st.get("won", false))
	var earned := 0
	if won and not was_won:
		earned = int(p.reward * mult)
		notes.append("First win here")
	elif won:
		earned = int(p.reward * 0.2 * mult)
	var old_best := float(st.get("best", 0.0))
	if et > 0.0 and (old_best <= 0.0 or et < old_best):
		if old_best > 0.0:
			notes.append("New best time, %.3f s quicker" % (old_best - et))
		st.best = et
	st.won = was_won or won
	st.runs = int(st.get("runs", 0)) + 1
	save.drag[id] = st
	var e := drag_event(id)
	if won and not was_won and not e.is_empty():
		var ti := int(e.tier)
		if ti + 1 < DRAG_TIERS.size() and drag_wins(ti) == 3:
			notes.append("%s drags are open" % DRAG_TIERS[ti + 1].cls)
	return {"earned": earned, "success": won}


# ------------------------------------------------------------------ career
func events() -> Array:
	return _events


func event(id: String) -> Dictionary:
	if id == GRAND_TOUR:
		return grand_tour_event()
	for e in _events:
		if e.id == id:
			return e
	for e in _series_events:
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
		var ci: int = k - 1
		var pay: int = CLASS_PAY[id]
		_events.append({"id": id + "_sprint", "cls": id, "type": "race", "name": "%s Street Sprint" % tn, "tracks": [t[0]], "laps": laps, "field": 8, "reward": pay})
		_events.append({"id": id + "_night", "cls": id, "type": "race", "name": "%s Night Race" % tn, "tracks": ["neon" if id in ["D", "B", "S"] else "marina"], "laps": laps, "field": 10, "reward": int(pay * 1.1)})
		_events.append({"id": id + "_champ", "cls": id, "type": "champ", "name": "%s Championship" % tn, "tracks": [t[1], t[2] + "_r", t[3], t[4] + "_r"], "laps": laps, "field": 10, "reward": int(pay * 3.0)})
		_events.append({"id": id + "_tt", "cls": id, "type": "tt", "name": "%s Hot Lap" % tn, "tracks": [t[5]], "laps": 3, "field": 0, "reward": int(pay * 0.8)})
		_events.append({"id": id + "_duel", "cls": id, "type": "duel", "name": "Duel: %s" % RIVALS[id], "tracks": [t[2]], "laps": laps + 1, "field": 1, "reward": int(pay * 1.3)})
		_events.append({"id": id + "_comeback", "cls": id, "type": "overtake", "name": "%s Comeback" % tn, "tracks": [t[4]], "laps": laps, "field": 10, "reward": int(pay * 1.2), "goal": 3})
		_events.append({"id": id + "_clean", "cls": id, "type": "clean", "name": "%s Clean Race" % tn, "tracks": [t[3] + "_r"], "laps": laps, "field": 8, "reward": int(pay * 1.1), "goal": 5})
		_events.append({"id": id + "_endurance", "cls": id, "type": "race", "name": "%s Endurance" % tn, "tracks": [t[1] + "_r"], "laps": 5 if id in ["D", "C"] else 6, "field": 10, "reward": int(pay * 2.4), "tyres": true})
		if ROUTE_CAREER.has(id):
			# a point to point run (update 83): extra, so the tier is complete without it
			var rid: String = ROUTE_CAREER[id]
			_events.append({"id": id + "_p2p", "cls": id, "type": "race", "name": "%s %s" % [tn, tracks[rid].name], "tracks": [rid], "laps": 1, "field": 10,
				"reward": int(pay * 1.4), "extra": true})
		# each event's (or round's) time of day and weather
		for e in _events:
			if e.cls != id:
				continue
			var kind: String = str(e.id).trim_prefix(id + "_")
			var rows: Array = CAREER_CONDS[kind][ci] if kind == "champ" else [CAREER_CONDS[kind][ci]]
			var conds := []
			for i in e.tracks.size():
				var row: Array = rows[mini(i, rows.size() - 1)]
				var tm: String = row[0] if row[0] != "" else Variants.NATIVE[str(e.tracks[i]).trim_suffix("_r")]
				conds.append([tm, row[1]])
			e.conds = conds


## The Grand Tour as an event (update 93). Its class is the one it was started in, or the current
## car's class before then, so the field always matches the car you enter with.
func grand_tour_event() -> Dictionary:
	var cs = save.champ.get(GRAND_TOUR)
	var c: String = str(cs.get("cls", "")) if cs is Dictionary else ""
	if Perf.class_index(c) < 0 or c == "":
		c = cls(current()).id if current() != "" else "D"
	var tr := []
	var conds := []
	for row in GRAND_TOUR_ROUNDS:
		tr.append(row[0])
		conds.append([row[1], row[2]])
	return {"id": GRAND_TOUR, "cls": c, "type": "champ", "name": "Grand Tour", "tracks": tr, "laps": 1, "field": 10,
		"reward": int(CLASS_PAY[c] * 4), "conds": conds, "grand": true}


## Routes raced at least once (base ids), for the Grand Tour's lock.
func routes_raced() -> Array:
	var out := []
	for t in save.get("routes_raced", []):
		var b := str(t).trim_suffix("_r")
		if b in ROUTE_IDS and not b in out:
			out.append(b)
	return out


func grand_tour_open() -> bool:
	return routes_raced().size() >= ROUTE_IDS.size()


func event_desc(e: Dictionary) -> String:
	if e.get("grand", false):
		return "All six routes back to back, points 25-18-15-12-10-8-6-4-2-1. The field matches your car's class."
	match e.type:
		"race":
			if tracks.get(str(e.tracks[0]), {}).get("p2p", false):
				return "Point to point, %.1f km against %d drivers, start to finish through %d checkpoints." % [tracks[e.tracks[0]].length / 1000.0, e.field, tracks[e.tracks[0]].cps]
			if e.get("tyres", false):
				return "%d laps against %d drivers. Tyres wear out: choose when to pit for new ones." % [e.laps, e.field]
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


## Weather for an event (or a championship round), from CAREER_CONDS.
func event_weather(e: Dictionary, round_i := 0) -> String:
	var c: Array = e.get("conds", [])
	return str(c[clampi(round_i, 0, c.size() - 1)][1]) if not c.is_empty() else "dry"


## Time of day for an event (or a championship round).
func event_time(e: Dictionary, round_i := 0) -> String:
	var c: Array = e.get("conds", [])
	return str(c[clampi(round_i, 0, c.size() - 1)][0]) if not c.is_empty() else ""


## The track variant an event (or a championship round) runs on.
func event_variant(e: Dictionary, round_i := 0) -> String:
	var i := clampi(round_i, 0, e.tracks.size() - 1)
	var t := event_time(e, i)
	if t == "":
		t = Variants.NATIVE[str(e.tracks[i]).trim_suffix("_r")]
	return Variants.make(str(e.tracks[i]), t, event_weather(e, i))


func q_weather(w: String) -> String:
	if w == "random":
		return "wet" if randf() < 0.4 else "dry"
	return w


func career_state(eid: String) -> Dictionary:
	return save.career.get(eid, {})


## A class's events take only cars rated in that class: PI from its minimum to its maximum.
func class_ok(car_id: String, cls_id: String) -> bool:
	var c: Dictionary = Perf.CLASSES[Perf.class_index(cls_id)]
	var p := pi(car_id)
	return p >= int(c.min) and p <= int(c.max)


## Owned cars that fit a class, best PI first (for switching straight from an event).
func cars_in_class(cls_id: String) -> Array:
	var out := []
	for id in save.owned:
		if class_ok(id, cls_id):
			out.append(id)
	out.sort_custom(func(a, b): return pi(a) > pi(b))
	return out


func start_event(e: Dictionary) -> void:
	var car := current()
	if not class_ok(car, e.cls):
		push_warning("start_event: %s (PI %d) is not class %s" % [car, pi(car), e.cls])
		return
	if e.get("grand", false) and not grand_tour_open() and not save.champ.has(e.id):
		push_warning("start_event: the Grand Tour opens once all six routes are raced")
		return
	return_page = "career"
	var di := event_diff(e.id)
	var diff: Dictionary = DIFFS[di]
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
			field = with_grudges(with_rival(opponents(car, e.field, diff.skill, hash(e.id), e.cls), e.cls), e.cls)
			save.champ[e.id] = {"round": 0, "points": {}, "field": field, "diff": di}
			if e.get("grand", false):
				save.champ[e.id].cls = e.cls
	elif e.type == "duel":
		field = opponents(car, 1, minf(1.0, diff.skill + 0.04), seed_v, e.cls)
		field[0].name = RIVALS[e.cls]
		field[0].aggression = 0.85
	elif e.type != "tt":
		field = with_grudges(with_rival(opponents(car, e.field, diff.skill, seed_v, e.cls), e.cls), e.cls)
	pending = {"mode": e.type, "event": e.id, "track": track_id, "laps": e.laps, "car": car, "field": field,
		"grid": "back" if e.type == "overtake" else "mid", "reward": e.reward, "cls": e.cls, "goal": e.get("goal", 0), "round": round_i, "diff": di,
		"weather": event_weather(e, round_i), "time": event_time(e, round_i), "tyres": e.get("tyres", false)}
	_set_variant()
	_go_race()


## The story's rival (build 50): from the amateur class up, M. Varga races in every career field,
## as its quickest driver, a little sharper and more aggressive than the rest.
const STORY_RIVAL := "M. Varga"

func with_rival(field: Array, c: String) -> Array:
	if field.is_empty() or Perf.class_index(c) < 1:
		return field
	var vi := -1
	var best := 0
	for i in field.size():
		if str(field[i].get("name", "")) == STORY_RIVAL:
			vi = i
		if float(field[i].skill) > float(field[best].skill):
			best = i
	if vi < 0:
		vi = best
		field[vi].name = STORY_RIVAL
	var top := 0.0
	for i in field.size():
		if i != vi:
			top = maxf(top, float(field[i].skill))
	field[vi].skill = minf(1.0, maxf(float(field[vi].skill), top) + 0.015)
	field[vi].aggression = maxf(float(field[vi].get("aggression", 0.6)), 0.8)
	return field


# ------------------------------------------------------------------ grudges and the nemesis
## Rivals who remember (update 104, Jesse: like Grid Legends, drivers make grudges with you during
## races and across races, remembering your crashes, overtakes and wins and wanting revenge).
## save.rivals: driver name -> {"g": grudge 0..1, "hits", "passes", "beaten", "lost", "races"}.
## A grudge rises when you hit a driver, pass them or beat them, and fades a little every race.
## The biggest grudge, once it is big enough, makes that driver your nemesis (save.nemesis), who
## races you harder and turns up in your fields. Their pace never changes with yours.
##
## The feud (build 149, Jesse: "audit the nemesis system. It needs to be fully cohesive. Right now
## im not sure what exactly the point is or how to beat the nemesis"): a nemesis is a feud you
## settle on the track. Finish ahead of them FEUD_WINS times in races they're in and it's over:
## you collect the bounty on them (set by your class when the feud starts, up a quarter each time
## they finish ahead of you), and they back off: their grudge is cleared and they can't be your
## nemesis again for SETTLE_RACES races. Until then they stay your nemesis whatever their grudge
## does (no letting it go on their own, no one else taking over), turn up in every race with a
## field, and hunt you. save.feud: {"who", "wins", "losses", "bounty", "base", "since"};
## save.settled: name -> races count when settled.
const GRUDGE_FADE := 0.05       # off every grudge after each race with a field
const NEMESIS_AT := 0.5         # grudge that makes a driver your nemesis
const RIVAL_AT := 0.3           # a grudge big enough to show and to pull a driver into your fields
const FEUD_WINS := 3            # times you finish ahead of your nemesis to settle it
const SETTLE_RACES := 15        # races a settled driver leaves you alone
const BOUNTY := [15000, 25000, 40000, 60000, 90000, 130000]   # by class D..R at the feud's start
const BOUNTY_UP := 0.25         # of the starting bounty, each time they finish ahead
var last_bounty := 0            # paid by the last apply_rivals (finish_race adds it)


func _sanitize_rivals() -> void:
	var rv: Dictionary = save.rivals
	for k in rv.keys():
		var e = rv[k]
		if not (e is Dictionary) or not (str(k) in DRIVERS or str(k) == STORY_RIVAL or str(k) in RIVALS.values()):
			rv.erase(k)
			continue
		e.g = clampf(float(e.get("g", 0.0)) if (e.get("g") is float or e.get("g") is int) else 0.0, 0.0, 1.0)
		for f in ["hits", "passes", "beaten", "lost", "races"]:
			var x = e.get(f, 0)
			e[f] = maxi(int(x), 0) if (x is int or x is float) else 0
	save.nemesis = str(save.nemesis)
	if save.nemesis != "" and not rv.has(save.nemesis):
		save.nemesis = ""
	# the feud (build 149): one for the nemesis, started now for a nemesis from an older save
	var fd = save.get("feud", {})
	if not (fd is Dictionary):
		fd = {}
	if save.nemesis == "":
		fd = {}
	elif str(fd.get("who", "")) != save.nemesis:
		fd = new_feud(save.nemesis, str(cls(current()).id) if current() != "" else "D")
	else:
		for f in ["wins", "losses", "bounty", "base", "since"]:
			var x = fd.get(f, 0)
			fd[f] = maxi(int(x), 0) if (x is int or x is float) else 0
		fd.wins = mini(int(fd.wins), FEUD_WINS - 1)
	save.feud = fd
	var st = save.get("settled", {})
	if not (st is Dictionary):
		st = {}
	for k in st.keys():
		var x = st[k]
		if not (x is int or x is float) or not (str(k) in DRIVERS or str(k) == STORY_RIVAL or str(k) in RIVALS.values()):
			st.erase(k)
		else:
			st[k] = int(x)
	save.settled = st


## A driver's grudge going into the next race (this race's fade already taken off).
func grudge_base(who: String) -> float:
	return maxf(0.0, float(save.rivals.get(who, {}).get("g", 0.0)) - GRUDGE_FADE)


func grudge(who: String) -> float:
	return float(save.rivals.get(who, {}).get("g", 0.0))


func nemesis() -> String:
	return str(save.nemesis)


## A new feud with who, the bounty set by the class you race in now.
func new_feud(who: String, c: String) -> Dictionary:
	var base: int = BOUNTY[clampi(Perf.class_index(c), 0, BOUNTY.size() - 1)]
	return {"who": who, "wins": 0, "losses": 0, "bounty": base, "base": base, "since": int(save.stats.get("races", 0))}


func feud() -> Dictionary:
	return save.get("feud", {}) if nemesis() != "" else {}


## The one line that says what to do about your nemesis.
func feud_goal() -> String:
	var fd := feud()
	if fd.is_empty():
		return ""
	var left := FEUD_WINS - int(fd.wins)
	return "Finish ahead of %s %s to settle it  ·  bounty %s" % [nemesis(), "once more" if left == 1 else "%d more times" % left, fmt_money(int(fd.bounty))]


## Drivers you've settled with lately, who can't be your nemesis yet.
func settled_now() -> Array:
	var out := []
	var n := int(save.stats.get("races", 0))
	for k in save.get("settled", {}):
		if n - int(save.settled[k]) < SETTLE_RACES:
			out.append(str(k))
	return out


## Who the nemesis is given everyone's grudges: the current one stays until the feud is settled
## on the track (build 149); otherwise the biggest grudge from NEMESIS_AT up, leaving out the
## drivers in skip (settled lately).
static func pick_nemesis(gs: Dictionary, cur: String, skip: Array = []) -> String:
	# build 149: a nemesis stays until the feud is settled on the track
	if cur != "":
		return cur
	var best := ""
	var best_g := 0.0
	for k in gs:
		if not str(k) in skip and float(gs[k]) > best_g:
			best = str(k)
			best_g = float(gs[k])
	return best if best_g >= NEMESIS_AT else ""


## Drivers holding a grudge, biggest first: [[name, g], ...] from min_g up.
func grudges(min_g := RIVAL_AT) -> Array:
	var out := []
	for k in save.rivals:
		var g := float(save.rivals[k].get("g", 0.0))
		if g >= min_g:
			out.append([str(k), g])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out


## The nemesis and the next biggest grudge come to your races: they take the names of two
## drivers in the field (their cars and pace stay the field's). The story's rival only races from
## the amateur class up, so Varga is left out of class D fields (unless he's your nemesis: a
## feud has to be raceable, build 149).
func with_grudges(field: Array, c: String) -> Array:
	if field.size() < 2:
		return field
	var want := []
	var nem := nemesis()
	if nem != "":
		want.append(nem)
	for gk in grudges():
		if want.size() >= 2:
			break
		if not gk[0] in want:
			want.append(gk[0])
	var names := field.map(func(f): return str(f.get("name", "")))
	var slot := field.size() - 1
	for who in want:
		if who in names or (who == STORY_RIVAL and Perf.class_index(c) < 1 and who != nem):
			continue
		while slot >= 0 and (str(field[slot].get("name", "")) == STORY_RIVAL or str(field[slot].get("name", "")) in want):
			slot -= 1
		if slot < 0:
			break
		field[slot].name = who
		names[slot] = who
		slot -= 1
	return field


## Your best clean lap on a track variant in a class, as speed every 10 m (update 104), kept in
## user://rivals/<variant>_<class>.lap. Rivals with a grudge brake later where you do.
const LEARN_DIR := "user://rivals"

func learn_key(variant: String, c: String) -> String:
	return (variant + "_" + c).replace("@", "_").replace("|", "_").replace("/", "_").replace(" ", "_")


func learned_lap(key: String) -> Dictionary:
	var path := "%s/%s.lap" % [LEARN_DIR, key]
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d = f.get_var()
	f.close()
	if d is Dictionary and d.get("v") is PackedFloat32Array and float(d.get("time", 0.0)) > 0.0:
		return d
	return {}


## Keeps the lap if it is the quickest clean one so far. Returns true when it was kept.
func keep_learned_lap(key: String, t: float, v: PackedFloat32Array) -> bool:
	if t <= 0.0 or v.size() < 4:
		return false
	var old := learned_lap(key)
	if not old.is_empty() and float(old.time) <= t:
		return false
	DirAccess.make_dir_recursive_absolute(LEARN_DIR)
	var f := FileAccess.open("%s/%s.lap" % [LEARN_DIR, key], FileAccess.WRITE)
	if f == null:
		return false
	f.store_var({"time": t, "v": v})
	f.close()
	return true


## After a race: this race's grudge gains (from race.gd: name -> {g, hits, passes}), the finishing
## order, and the nemesis the race ended with. Fades every grudge, adds the gains and the finish
## (you beat them: they want revenge; they beat you: some of it is settled), then picks the nemesis.
## Returns notes for the results.
func apply_rivals(r: Dictionary, pos: int) -> Array:
	var notes := []
	var info: Dictionary = r.get("rivals", {})
	var gains: Dictionary = info.get("gain", {})
	var raced := []
	for row in r.get("order", []):
		if row is Dictionary and not bool(row.get("player", false)):
			raced.append(row)
	if raced.is_empty():
		return notes
	var rv: Dictionary = save.rivals
	var before := nemesis()
	last_bounty = 0
	for k in rv:
		rv[k].g = maxf(0.0, float(rv[k].g) - GRUDGE_FADE)
	for row in raced:
		var who := str(row.get("name", ""))
		if who == "" or not (who in DRIVERS or who == STORY_RIVAL or who in RIVALS.values()):
			continue
		var gn: Dictionary = gains.get(who, {})
		var e: Dictionary = rv.get(who, {"g": 0.0, "hits": 0, "passes": 0, "beaten": 0, "lost": 0, "races": 0})
		e.g = float(e.g) + float(gn.get("g", 0.0))
		e.hits = int(e.hits) + int(gn.get("hits", 0))
		e.passes = int(e.passes) + int(gn.get("passes", 0))
		e.races = int(e.races) + 1
		var rp := int(row.get("pos", 0))
		if pos >= 1 and rp > pos:
			e.beaten = int(e.beaten) + 1
			# the places just behind you and, if you won, the driver you took it from
			if rp - pos <= 3:
				e.g = float(e.g) + (0.07 if pos == 1 and rp == 2 else 0.04)
		elif pos >= 1 and rp < pos:
			e.lost = int(e.lost) + 1
			e.g = float(e.g) - 0.08
		e.g = clampf(float(e.g), 0.0, 1.0)
		rv[who] = e
	# the feud (build 149): settled by finishing ahead of your nemesis FEUD_WINS times
	var settled_who := ""
	if before != "":
		var fd: Dictionary = save.feud if str(save.get("feud", {}).get("who", "")) == before else new_feud(before, str(p_cls()))
		for row in raced:
			if str(row.get("name", "")) != before:
				continue
			var np := int(row.get("pos", 0))
			if pos >= 1 and (np == 0 or np > pos):
				fd.wins = int(fd.wins) + 1
				if int(fd.wins) >= FEUD_WINS:
					settled_who = before
					last_bounty = int(fd.bounty)
					notes.append("Nemesis settled: %s backs off. Bounty +$%s" % [before, fmt_money(last_bounty)])
				else:
					notes.append("Ahead of your nemesis %s: %d of %d" % [before, int(fd.wins), FEUD_WINS])
			elif np >= 1:
				fd.losses = int(fd.losses) + 1
				fd.bounty = int(fd.bounty) + int(float(fd.base) * BOUNTY_UP)
				notes.append("%s beat you: their bounty is up to $%s" % [before, fmt_money(int(fd.bounty))])
		save.feud = fd
	if settled_who != "":
		save.settled[settled_who] = int(save.stats.get("races", 0))
		rv.erase(settled_who)
		save.nemesis = ""
		save.feud = {}
		before = ""
	# drivers who have let it all go are forgotten (their record goes with them)
	for k in rv.keys():
		if float(rv[k].g) <= 0.0 and str(k) != before:
			rv.erase(k)
	var gs := {}
	for k in rv:
		gs[k] = float(rv[k].g)
	var skip := settled_now()
	var nem := pick_nemesis(gs, before, skip)
	var said := str(info.get("nemesis", ""))
	# the race may already have named a new nemesis (the reveal)
	if before == "" and settled_who == "" and said != "" and not said in skip and rv.has(said):
		nem = said
	save.nemesis = nem
	if nem != before and nem != "":
		save.feud = new_feud(nem, str(p_cls()))
		notes.append("%s is your nemesis now: finish ahead of them %d times to settle it (bounty $%s)" % [nem, FEUD_WINS, fmt_money(int(save.feud.bounty))])
	return notes


## The class of the car the last race was run in (for a new feud's bounty).
func p_cls() -> String:
	var car := str(pending.get("car", current())) if pending is Dictionary else current()
	return str(cls(car).id) if car != "" else "D"


func is_route(layout: String) -> bool:
	return bool(tracks.get(layout, {}).get("p2p", false))


## How many circuit laps a route is worth, for its pay (a lap of a circuit is about 3.4 km).
func route_laps(layout: String) -> int:
	return clampi(roundi(float(tracks[layout].length) / 2600.0), 1, 5)


## A quick race on a track variant ("riviera_r@night-wet"; a plain layout id is its own time, dry).
func start_quick(vid: String, laps: int, n_opp: int, diff_i: int) -> void:
	return_page = "quick"
	# remembered for the next visit, also after the app is closed (polish pass 3, build 29)
	save.settings.quick_race = {"v": vid, "laps": laps, "opp": n_opp, "diff": diff_i}
	var car := current()
	var diff: Dictionary = DIFFS[diff_i]
	var field := with_grudges(opponents(car, n_opp, diff.skill, Time.get_ticks_msec()), cls(car).id)
	var v := Variants.parse(vid)
	var pay_laps := laps
	if is_route(v.layout):
		laps = 1   # a route is one run; it pays like a race of the same distance
		pay_laps = route_laps(v.layout)
	pending = {"mode": "quick" if n_opp > 0 else "practice", "event": "", "track": v.layout, "laps": laps, "car": car, "field": field,
		"grid": "mid", "reward": int(CLASS_PAY[cls(car).id] * 0.7 * (0.55 + 0.15 * pay_laps)), "cls": cls(car).id, "goal": 0, "round": 0,
		"diff": diff_i, "weather": v.weather, "time": v.time}
	_set_variant()
	_go_race()


## A test drive (build 15): the current car, as tuned, alone on a circuit with nothing at stake.
## No money, damage, records, ghosts or stats change, and the pause menu has the tuning presets.
func start_test(track_id: String) -> void:
	return_page = "garage"
	var car := current()
	pending = {"mode": "test", "event": "", "track": track_id, "laps": 99, "car": car, "field": [],
		"grid": "mid", "reward": 0, "cls": cls(car).id, "goal": 0, "round": 0, "weather": "dry", "time": "day"}
	_set_variant()
	_go_race()


## Freeway Loop (build 151): the current car in traffic on the freeway, by day, evening or night.
## Clean driving scores; the score pays out when the drive ends.
func start_freeway(time := "day") -> void:
	return_page = "home"
	var car := current()
	pending = {"mode": "freeway", "event": "", "track": "freeway", "laps": 999, "car": car, "field": [],
		"grid": "mid", "reward": 0, "cls": cls(car).id, "goal": 0, "round": 0, "weather": "dry", "time": time}
	_set_variant()
	_go_race()


## Stunt Park (build 117): free driving in the stunt lot, in the current car, in daylight.
func start_stunt() -> void:
	start_test("stuntpark")


## Off-Road Playground (build 160): free driving in wild country, in the current car, in daylight.
func start_offroad() -> void:
	start_test("offroad")


## Fill in the race's time of day (the circuit's own unless chosen) and its variant id.
func _set_variant() -> void:
	var base := str(pending.track).trim_suffix("_r")
	var t := str(pending.get("time", ""))
	if not t in Variants.TIMES:
		t = Variants.NATIVE.get(base, "day")
	var w := str(pending.get("weather", "dry"))
	if not w in Variants.WEATHERS:
		w = "dry"
	pending.time = t
	pending.weather = w
	pending.variant = Variants.make(str(pending.track), t, w)


## Open to race: a circuit's base variant always, the rest once the one before has a podium.
func variant_unlocked(vid: String) -> bool:
	var par := Variants.parent(vid)
	return par == "" or par in save.variants or vid in save.variants


## "Riviera Harbour Reverse" plus "Night, rain" for anything but the circuit's own conditions.
func variant_name(vid: String, with_conditions := true) -> String:
	var v := Variants.parse(vid)
	var n: String = tracks.get(v.layout, {}).get("name", v.layout)
	return n + ("  ·  " + Variants.conditions(vid) if with_conditions else "")


## How many of a circuit's 18 variants are open.
func variants_open(base: String) -> int:
	var n := 0
	for vid in Variants.all_for(base):
		if variant_unlocked(vid):
			n += 1
	return n


func start_daily(d: Dictionary) -> void:
	return_page = "daily"
	var car := current()
	var diff: Dictionary = DIFFS[int(setting("difficulty"))]
	var field := []
	if d.type == "drift":
		pending = {"mode": "drift", "event": "", "daily": d.id, "track": d.track, "laps": 99, "car": car, "field": [],
			"grid": "mid", "reward": d.reward, "cls": cls(car).id, "goal": 0, "round": 0, "secs": d.secs, "targets": d.targets,
			"weather": d.weather, "time": d.time, "tyres": false}
		_set_variant()
		_go_race()
		return
	if d.type == "drag":
		pending = {"mode": "drag", "event": "", "daily": d.id, "track": "dragway", "laps": 1, "car": car,
			"field": [drag_rival(d, car)], "grid": "mid", "reward": d.reward, "cls": cls(car).id, "goal": 0, "round": 0,
			"dist": d.dist, "weather": "dry", "time": d.time, "tyres": false}
		_set_variant()
		_go_race()
		return
	if d.type != "tt":
		field = with_grudges(opponents(car, d.field, diff.skill, hash(d.id)), cls(car).id)
	pending = {"mode": d.type, "event": "", "daily": d.id, "track": d.track, "laps": d.laps, "car": car, "field": field,
		"grid": "back" if d.type == "overtake" else "mid", "reward": d.reward, "cls": cls(car).id, "goal": d.get("goal", 0), "round": 0,
		"weather": d.get("weather", "dry"), "time": d.get("time", "")}
	_set_variant()
	_go_race()


var _fader: ColorRect
var _changing := false


## Every scene change fades through the backdrop colour instead of cutting.
func go_scene(path: String) -> void:
	if _changing:
		return
	_changing = true
	if _fader == null:
		var layer := CanvasLayer.new()
		layer.layer = 100
		layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(layer)
		_fader = ColorRect.new()
		_fader.color = Color(0.028, 0.035, 0.055)
		_fader.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fader.modulate.a = 0.0
		layer.add_child(_fader)
	_fader.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_fader, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tw.finished
	get_tree().paused = false
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame
	var tw2 := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw2.tween_property(_fader, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fader.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_changing = false


func _go_race() -> void:
	if has_meta("test_no_race"):
		# UI tests: report what would start instead of loading the race
		print("RACE_START mode=%s track=%s laps=%s field=%d car=%s weather=%s" % [pending.mode, pending.track, pending.laps, pending.field.size(), pending.car, pending.get("weather", "dry")])
		set_meta("last_race", pending.duplicate(true))
		return
	go_scene("res://scenes/race.tscn")


## Called by the race when the player takes the flag. Returns what the results screen shows.
const CHAMP_POINTS := [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]


## Championship standings, leader first: points, then most wins, then most seconds and so on
## (countback), then the better finish in the latest round. Rows: {name, points, fin}.
## (polish pass 3, build 29: ties used to fall to alphabetical order)
func champ_table(cs: Dictionary) -> Array:
	var fin: Dictionary = cs.get("fin", {}) if cs.get("fin") is Dictionary else {}
	var rows := []
	for who in cs.get("points", {}):
		var f = fin.get(str(who), [])
		rows.append({"name": str(who), "points": int(cs.points[who]), "fin": f if f is Array else []})
	rows.sort_custom(func(a, b):
		if a.points != b.points:
			return a.points > b.points
		for p in range(1, 11):
			var na: int = a.fin.count(p)
			var nb: int = b.fin.count(p)
			if na != nb:
				return na > nb
		var la: int = a.fin.back() if not a.fin.is_empty() else 99
		var lb: int = b.fin.back() if not b.fin.is_empty() else 99
		if la != lb:
			return la < lb
		return a.name < b.name)
	return rows


## The player's place in a standings table (one past the end when they have no row yet).
func _champ_place(table: Array) -> int:
	for i in table.size():
		if table[i].name == "You":
			return i + 1
	return table.size() + 1


## Whether every career event of a class is done (update 42: finishing a tier gets its moment).
func career_tier_done(c: String) -> bool:
	var any := false
	for e in _events:
		if e.cls != c or e.get("extra", false):
			continue
		any = true
		if not bool(save.career.get(e.id, {}).get("done", false)):
			return false
	return any


const TIER_NAMES := {"D": "Club", "C": "Amateur", "B": "National", "A": "Pro", "S": "Elite", "R": "Legends"}

## The career story (build 48): one short chapter per class, told on the Career page, with a closing
## line on the tier complete banner. Grounded street racing: a borrowed garage, a rival, a way up.
const STORY := {
	"D": {"title": "Borrowed keys", "intro": "Dee runs a small garage by the harbour and lends you a corner of it, as long as the rent gets paid in wins. Club nights are where everyone starts. Win enough of them and people learn your name.",
		"close": "The club regulars know your car now. Dee says the amateur nights are next, and tougher than they look."},
	"C": {"title": "Entry fees", "intro": "Amateur nights cost money to enter, and this field actually practises. One name keeps topping the timing sheets: M. Varga, who drives like the walls aren't there. Dee's advice is to race your own race.",
		"close": "You finished ahead of most of the people who laughed at your first car. Varga noticed."},
	"B": {"title": "On the map", "intro": "The national rounds travel between the cities, and sponsors watch from the pit wall. Dee calls in an old favour for a proper workshop slot. Varga is here too, now with a team behind them.",
		"close": "A small sponsor calls. It isn't much money, but your name goes on the car."},
	"A": {"title": "Paid to drive", "intro": "Pro racing is a job: travel, briefings, and a team that expects results. Dee can't make every round now, but texts after each one. Varga has a factory seat and wants the title.",
		"close": "You beat Varga over a season. Varga shakes your hand in the paddock and says the elite events are where it gets serious."},
	"S": {"title": "The top table", "intro": "Elite events run under the lights with the best drivers in the region, and every mistake ends up on the big screens. Dee comes back to watch from the same harbour wall where you started.",
		"close": "You're an elite driver now. Dee hands you the garage keys and says it's time to retire properly."},
	"R": {"title": "Legends", "intro": "The legends events bring together the fastest drivers and the rarest cars. There's no one left to prove anything to, except yourself, and Varga, who's back for one more season.",
		"close": "The sign over the harbour garage has your name on it now."},
}


## The chapter for a career class: its number, title and text, and whether it's open yet (the
## class before it is done, or you've already raced here) and finished.
func story_chapter(c: String) -> Dictionary:
	if not STORY.has(c):
		return {}
	var ci := Perf.class_index(c)
	var open := ci == 0 or career_tier_done(Perf.CLASSES[ci - 1].id)
	if not open:
		for e in _events:
			if e.cls == c and not career_state(e.id).is_empty():
				open = true
				break
	var prev: String = str(TIER_NAMES.get(Perf.CLASSES[ci - 1].id, "")) if ci > 0 else ""
	return {"n": ci + 1, "title": STORY[c].title, "intro": STORY[c].intro, "close": STORY[c].close,
		"open": open, "done": career_tier_done(c), "prev": prev}


func finish_race(r: Dictionary) -> Dictionary:
	var p: Dictionary = pending
	var tier_c: String = str(p.get("cls", "")) if str(p.get("event", "")) != "" and TIER_NAMES.has(str(p.get("cls", ""))) else ""
	var tier_before := tier_c != "" and career_tier_done(tier_c)
	var car: String = p.car
	# the level the race was run on (quick races and events carry their own; update 45)
	var diff: Dictionary = DIFFS[clampi(int(p.get("diff", setting("difficulty"))), 0, DIFFS.size() - 1)]
	var pos: int = r.get("position", 0)  # 1-based, 0 = dnf/tt
	var earned := 0
	last_bounty = 0
	var notes := []
	var success := false
	save.stats.races = int(save.stats.races) + 1
	save.stats.distance = float(save.stats.distance) + maxf(float(r.get("distance", 0.0)), 0.0)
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
		"drift":
			if p.has("daily"):
				# a daily run keeps the campaign's medals and ghosts out of it (update 43)
				var dm := int(r.get("medal", 0))
				earned = int(p.reward * DRIFT_PAY[clampi(dm, 0, 3)] * 0.25 * mult)
				success = dm >= 2
			else:
				var dr := drift_result(p, r, mult, notes)
				earned = int(dr.earned)
				success = bool(dr.success)
		"drag":
			if p.has("daily"):
				success = bool(r.get("drag_won", false))
				earned = int(p.reward * 0.2 * mult) if success else 0
			else:
				var gr := drag_result(p, r, mult, notes)
				earned = int(gr.earned)
				success = bool(gr.success)
		"freeway":
			# build 151: the score pays as it was earned (no AI level to scale it)
			earned = int(r.get("fw_cash", 0))
			var fb: Dictionary = save.get("freeway", {})
			var sc := int(r.get("fw_score", 0))
			if sc > int(fb.get("best", 0)) and sc > 0:
				notes.append("New best freeway score: %s" % fmt_money(sc))
				fb.best = sc
			fb.best_chain = maxi(int(fb.get("best_chain", 0)), int(r.get("fw_best_chain", 0)))
			fb.best_streak = maxf(float(fb.get("best_streak", 0.0)), float(r.get("fw_streak", 0.0)))
			fb.near = int(fb.get("near", 0)) + int(r.get("fw_near", 0))
			fb.km = float(fb.get("km", 0.0)) + float(r.get("distance", 0.0)) / 1000.0
			fb.drives = int(fb.get("drives", 0)) + 1
			save.freeway = fb
	# what this race paid, line by line, for the results card to count up (build 39)
	var lines := []
	if p.mode == "freeway":
		for ln in r.get("fw_lines", []):
			lines.append(ln)
	elif earned > 0:
		var base_l := "Prize"
		match p.mode:
			"race", "quick", "champ":
				base_l = "P%d prize" % pos
			"overtake", "clean", "duel":
				base_l = "Event prize" if success else "Prize"
			"tt", "drift":
				base_l = ["Prize", "Bronze prize", "Silver prize", "Gold prize"][clampi(int(r.get("medal", 0)), 0, 3)] if p.mode == "tt" else "Drift prize"
			"drag":
				base_l = "Win prize" if bool(r.get("drag_won", false)) else "Run prize"
		lines.append([base_l, earned])
	# racecraft bonuses on top of the prize: a clean race, the fastest lap, places made up
	var st0: Dictionary = save.stats
	var racing: bool = p.mode in ["race", "quick", "duel", "overtake", "clean", "champ"]
	var gained := 0
	var clean_run := false
	var fastest: bool = r.get("fastest", false)
	var wet_race: bool = str(p.get("weather", "dry")) == "wet"
	var base_t := str(p.get("track", "")).trim_suffix("_r")
	if racing and pos >= 1 and base_t in ROUTE_IDS:
		var rr: Array = save.get("routes_raced", [])
		if not base_t in rr:
			rr.append(base_t)
			save.routes_raced = rr
			if rr.size() == ROUTE_IDS.size() and not save.champ.has(GRAND_TOUR) and not save.career.has(GRAND_TOUR):
				notes.append("All six routes raced: the Grand Tour is open in Career")
	if racing and pos >= 1:
		var base_pay := int(p.reward * SPLIT[mini(pos - 1, SPLIT.size() - 1)] * mult * (0.45 if p.mode == "champ" else 1.0))
		gained = maxi(int(r.get("grid", pos)) - pos, 0)
		clean_run = int(r.get("contacts", 0)) == 0
		if clean_run and p.mode != "clean":
			var b := int(base_pay * 0.15)
			earned += b
			notes.append("Clean race +$%s" % fmt_money(b))
			lines.append(["Clean race", b])
		if fastest:
			var b2 := int(base_pay * 0.1) + 300
			earned += b2
			notes.append("Fastest lap +$%s" % fmt_money(b2))
			lines.append(["Fastest lap", b2])
		if gained > 0 and p.mode != "overtake":
			var b3 := int(base_pay * minf(0.06 * gained, 0.36))
			earned += b3
			notes.append("%d place%s gained +$%s" % [gained, "s" if gained > 1 else "", fmt_money(b3)])
			lines.append(["%d place%s gained" % [gained, "s" if gained > 1 else ""], b3])
		st0.overtakes = int(st0.get("overtakes", 0)) + gained
		if clean_run:
			st0.clean = int(st0.get("clean", 0)) + 1
		if fastest:
			st0.fastest = int(st0.get("fastest", 0)) + 1
		if str(p.get("event", "")) != "" and p.get("field") is Array and p.mode != "duel":
			# the story's rival (build 50): say how you did against Varga
			var vpos := 0
			for row in r.get("order", []):
				if row is Dictionary and str(row.get("name", "")) == STORY_RIVAL:
					vpos = int(row.get("pos", 0))
			if vpos > 0:
				notes.append("Ahead of Varga" if pos < vpos else "Varga finished ahead")
		if pos == 1:
			var cw: Dictionary = st0.get("class_wins", {})
			cw[p.cls] = int(cw.get(p.cls, 0)) + 1
			st0.class_wins = cw
			if wet_race:
				st0.wet_wins = int(st0.get("wet_wins", 0)) + 1
			if str(p.get("time", "")) == "night":
				st0.night_wins = int(st0.get("night_wins", 0)) + 1
	# grudges and the nemesis (update 104): races with a field, retired ones included
	if p.mode in ["race", "quick", "duel", "overtake", "clean", "champ"] and p.get("field") is Array and not (p.field as Array).is_empty():
		for n in apply_rivals(r, pos):
			notes.append(n)
	if p.mode == "tt" and int(r.get("medal", 0)) == 3:
		var key_g: String = p.get("event", "") if p.get("event", "") != "" else p.get("daily", "")
		if key_g != "" and (p.has("daily") or int(save.career.get(key_g, {}).get("medal", 0)) < 3):
			st0.golds = int(st0.get("golds", 0)) + 1
	# first-time bonus
	if p.get("event", "") != "" and p.mode != "champ":
		var st: Dictionary = save.career.get(p.event, {})
		if success and not st.get("done", false):
			var bonus := int(p.reward * 0.5 * mult)
			earned += bonus
			notes.append("First completion bonus")
			lines.append(["First completion", bonus])
		var best: int = st.get("best", 99)
		if pos >= 1:
			best = mini(best, pos)
		save.career[p.event] = {"done": st.get("done", false) or success, "best": best, "medal": maxi(int(st.get("medal", 0)), int(r.get("medal", 0)))}
		# series: a podium opens the next round; all six on the podium pays the series bonus
		if p.has("series"):
			var ev := event(p.event)
			var was_best: int = st.get("best", 99)
			if pos >= 1 and pos <= 3 and was_best > 3 and not ev.is_empty() and int(ev.round_i) < 5:
				notes.append("Round %d is open" % (int(ev.round_i) + 2))
			var sid: String = p.series
			if series_progress(sid) >= 6 and not sid in save.series_done:
				save.series_done.append(sid)
				var sb := int(series_bonus(sid) * mult)
				earned += sb
				notes.append("%s complete: bonus $%s" % [series_def(sid).get("name", "Series"), fmt_money(sb)])
				lines.append(["%s complete" % series_def(sid).get("name", "Series"), sb])
	# championship bookkeeping
	var champ_info := {}
	if p.mode == "champ":
		var cs: Dictionary = save.champ.get(p.event, {"round": 0, "points": {}, "field": p.field})
		if not (cs.get("fin") is Dictionary):
			cs.fin = {}
		var before := _champ_place(champ_table(cs))
		var round_pts := {}
		for row in r.get("order", []):
			var who: String = row.name
			var add: int = CHAMP_POINTS[row.pos - 1] if row.pos - 1 < CHAMP_POINTS.size() else 0
			cs.points[who] = int(cs.points.get(who, 0)) + add
			round_pts[who] = add
			var f: Array = cs.fin.get(who, [])
			f.append(int(row.pos))
			cs.fin[who] = f
		if not round_pts.has("You"):
			# retired: no points, and the round counts as a finish behind the whole field
			cs.points["You"] = int(cs.points.get("You", 0))
			var f: Array = cs.fin.get("You", [])
			f.append(99)
			cs.fin["You"] = f
		cs.round = int(cs.round) + 1
		var e := event(p.event)
		var table := champ_table(cs)
		var place := _champ_place(table)
		champ_info = {"round": cs.round, "of": e.tracks.size(), "points": cs.points.duplicate(), "gained": round_pts,
			"table": table, "place": place, "was": before}
		if cs.round >= e.tracks.size():
			var bonus := int(e.reward * [1.0, 0.6, 0.35, 0.15][mini(place - 1, 3)] * mult) if place <= 4 else 0
			earned += bonus
			notes.append("Championship P%d: bonus $%s" % [place, fmt_money(bonus)])
			if bonus > 0:
				lines.append(["Championship P%d" % place, bonus])
			champ_info.final = place
			if place == 1 and p.event == GRAND_TOUR:
				st0.grand_tours = int(st0.get("grand_tours", 0)) + 1
			elif place == 1:
				st0.titles = int(st0.get("titles", 0)) + 1
				var tc: Array = st0.get("title_classes", [])
				if not p.cls in tc:
					tc.append(p.cls)
				st0.title_classes = tc
			var st: Dictionary = save.career.get(p.event, {})
			save.career[p.event] = {"done": st.get("done", false) or place == 1, "best": mini(int(st.get("best", 99)), place)}
			save.champ.erase(p.event)
		else:
			save.champ[p.event] = cs
	# daily
	if p.has("daily") and success:
		if not p.daily in save.daily.done:
			save.daily.done.append(p.daily)
			st0.dailies = int(st0.get("dailies", 0)) + 1   # counted for the trophy cards (build 142)
			earned += int(p.reward * mult)
			notes.append("Daily challenge complete")
			lines.append(["Daily challenge", int(p.reward * mult)])
	# track variants: a podium (or a time-trial medal) opens the next ones on that circuit
	var vid := str(p.get("variant", p.track))
	var earned_variant: bool = (racing and pos >= 1 and pos <= 3 and p.field.size() > 0) or (p.mode == "tt" and int(r.get("medal", 0)) >= 1)
	if earned_variant and Variants.valid(vid) and not vid in save.variants:
		var opened := []
		if not variant_unlocked(vid):
			# raced in the career before it was open in Quick race: now it is
			var sv := Variants.parse(vid)
			opened.append(str(Variants.TIME_NAMES[sv.time]) + ("" if sv.weather == "dry" else " " + str(Variants.WEATHER_NAMES[sv.weather]).to_lower()) + (" reversed" if sv.rev else ""))
		save.variants.append(vid)
		for o in Variants.all_for(Variants.parse(vid).base):
			if Variants.parent(o) == vid:
				var ov := Variants.parse(o)
				opened.append(str(Variants.TIME_NAMES[ov.time]) + ("" if ov.weather == "dry" else " " + str(Variants.WEATHER_NAMES[ov.weather]).to_lower()) + (" reversed" if ov.rev else ""))
		if not opened.is_empty():
			notes.append("Unlocked on %s: %s" % [tracks.get(Variants.parse(vid).base, {}).get("name", ""), ", ".join(opened)])
	# records
	if r.get("best_lap", 0.0) > 0.0:
		var key: String = vid + "|" + cls(car).id
		var old: float = save.records.get(key, 0.0)
		if old <= 0.0 or r.best_lap < old:
			save.records[key] = r.best_lap
			notes.append("New class record")
	# style points pay (update 79): what's kept after the deductions, scaled to the event's
	# prize money, up to 30% of it
	var style_kept := int(r.get("style", 0)) - int(r.get("style_minus", 0))
	if style_kept > 0 and int(p.get("reward", 0)) > 0:
		var basis := float(p.reward) * (0.45 if p.mode == "champ" else 1.0)   # one round of a championship
		var sp := mini(int(style_kept * basis / STYLE_PER * mult), int(basis * 0.3 * mult))
		if sp > 0:
			earned += sp
			notes.append("Style points +$%s" % fmt_money(sp))
			lines.append(["Style points", sp])
	# rewinds: each one used takes 15% off what this race paid
	var rw := int(r.get("rewinds", 0))
	if rw > 0 and earned > 0:
		var cut := int(earned * minf(0.15 * rw, 0.45))
		earned -= cut
		notes.append("%d rewind%s used -$%s" % [rw, "" if rw == 1 else "s", fmt_money(cut)])
		lines.append(["%d rewind%s used" % [rw, "" if rw == 1 else "s"], -cut])
	# special events (Dec 14): drift points from this run count toward the event's prize car
	var sp_info := special_score(r, p, notes)
	# a settled nemesis pays its bounty in full (build 149), rewinds or not
	if last_bounty > 0 and p.mode in ["race", "quick", "duel", "overtake", "clean", "champ"]:
		earned += last_bounty
		lines.append(["Nemesis bounty", last_bounty])
	if earned > 0:
		add_money(earned, false)
	# driver XP: distance, result, clean driving and the fastest lap, more on harder AI
	var lv0 := level()
	var xp := 40 + int(maxf(float(r.get("distance", 0.0)), 0.0) / 1000.0 * 30.0)
	if racing and pos >= 1:
		xp += [220, 160, 130, 110, 95, 80, 70, 60, 55, 50, 45, 40][mini(pos - 1, 11)]
		xp += (50 if clean_run else 0) + (40 if fastest else 0) + 25 * gained
	elif p.mode in ["tt", "drift"]:
		xp += [0, 70, 120, 200][int(r.get("medal", 0))]
	elif p.mode == "drag":
		xp += 60 if bool(r.get("drag_won", false)) else 20
	elif p.mode == "freeway":
		xp += mini(int(r.get("fw_score", 0)) / 120, 900)
	if success:
		xp += 80
	if last_bounty > 0 and racing:
		xp += 300   # a nemesis settled (build 149)
	xp = int(xp * (0.8 + 0.4 * (mult - 0.8) / 0.75))
	save.xp = int(save.xp) + xp
	var lv1 := level()
	var level_cash := 0
	for n in range(lv0 + 1, lv1 + 1):
		level_cash += level_reward(n)
	if level_cash > 0:
		add_money(level_cash, false)
		notes.append("Driver level %d: +$%s" % [lv1, fmt_money(level_cash)])
		lines.append(["Driver level %d" % lv1, level_cash])
	var goals := claim_goals()
	for g in goals:
		notes.append("Goal: %s +$%s" % [g[0], fmt_money(g[1])])
		lines.append(["Goal: %s" % g[0], int(g[1])])
	# trophy cards (build 142): this race's counters, then any card it earned; the menu reveals them
	Trophies.on_race(self, p, r, pos, racing, gained)
	var cards := Trophies.claim(self)
	for c in cards:
		notes.append("Trophy card: %s +$%s" % [c.title, fmt_money(int(c.reward))])
		lines.append(["Trophy card: %s" % c.title, int(c.reward)])
	save_game()
	last_result = {"earned": earned, "notes": notes, "success": success, "champ": champ_info, "repair": repair_cost(car),
		"xp": xp, "level": lv1, "level_up": lv1 > lv0, "level_cash": level_cash, "goals": goals, "lines": lines,
		"cards": cards.map(func(c): return str(c.id))}
	if not sp_info.is_empty():
		last_result["special"] = sp_info
	if tier_c != "" and not tier_before and career_tier_done(tier_c):
		var ci := Perf.class_index(tier_c)
		var nxt := ""
		if ci + 1 < Perf.CLASSES.size():
			var nc: String = Perf.CLASSES[ci + 1].id
			nxt = "%s (class %s) events are next." % [TIER_NAMES[nc], nc]
		last_result["tier_done"] = {"title": "%s tier complete" % TIER_NAMES[tier_c], "sub": nxt if nxt != "" else "Every career event is done.",
			"story": str(STORY.get(tier_c, {}).get("close", ""))}
	return last_result


# ------------------------------------------------------------------ special events (Dec 14)
## Jesse (Dec 14): "Add this as a special event car. Accumulate 1,000,000 drift points in the next
## 2 weeks and win this drift car. It's a legendary". An event runs between fixed dates (UTC, from
## midnight to midnight in Arizona time), adds up drift points from every run that counts while
## it's on, and puts its car in the garage the moment the total reaches the target. The car can't
## be bought or sold: it's only ever won here. Points that count: a drift event's or daily drift
## run's score, and in races and time trials the drift part of every banked style
## chain (multiplier included). Test drives and Stunt Park have nothing at stake and count nothing.
const SPECIAL_EVENTS := [
	{"id": "drift_dec26", "car": "Event_Hoon", "kind": "drift", "target": 1000000,
		"start": "2026-12-14T07:00:00", "end": "2026-12-29T06:59:59", "ends_text": "Dec 28",
		"title": "Hoon-again Drift Challenge", "show_after": 259200},
]
var _sp_now := -1.0   # test hook APEX_SPNOW: a fixed clock (unix seconds)


func now_unix() -> float:
	if _sp_now < 0.0:
		var e := OS.get_environment("APEX_SPNOW")
		_sp_now = float(e) if e != "" else 0.0
	return _sp_now if _sp_now > 0.0 else Time.get_unix_time_from_system()


func special_start(ev: Dictionary) -> float:
	return Time.get_unix_time_from_datetime_string(str(ev.start))


func special_end(ev: Dictionary) -> float:
	return Time.get_unix_time_from_datetime_string(str(ev.end))


## The event's own save entry: {"pts": points so far, "won": true once the car is in the garage}.
func special_state(eid: String) -> Dictionary:
	if not save.get("special") is Dictionary:
		save.special = {}
	var st = save.special.get(eid)
	if not st is Dictionary:
		st = {"pts": 0, "won": false}
		save.special[eid] = st
	st.pts = maxi(int(st.get("pts", 0)), 0)
	st.won = bool(st.get("won", false))
	return st


## True while the event takes points (between its dates and not yet won).
func special_live(ev: Dictionary) -> bool:
	var t := now_unix()
	return t >= special_start(ev) and t <= special_end(ev) and not bool(special_state(ev.id).won)


## The event to show on Home and the Drift page: running, won, or ended a few days ago.
func special_shown() -> Dictionary:
	var t := now_unix()
	for ev in SPECIAL_EVENTS:
		if t >= special_start(ev) and t <= special_end(ev) + float(ev.get("show_after", 0)):
			return ev
	return {}


func special_event(eid: String) -> Dictionary:
	for ev in SPECIAL_EVENTS:
		if ev.id == eid:
			return ev
	return {}


## An event's prize car: never in the dealer, never sold.
func is_prize(id: String) -> bool:
	return str(base(id).get("event", "")) != ""


## The drift points a finished run scores for an event of the drift kind.
static func drift_points(r: Dictionary, p: Dictionary) -> int:
	if str(p.get("mode", "")) == "drift":
		return maxi(int(r.get("drift_score", 0)), 0)
	return maxi(int(r.get("style_drift", 0)), 0)


## Adds a finished run's points to every live event; gives the car when the target is reached.
## Returns what the results screen shows: {title, pts, total, target, won, car}.
func special_score(r: Dictionary, p: Dictionary, notes: Array) -> Dictionary:
	var info := {}
	for ev in SPECIAL_EVENTS:
		if not special_live(ev):
			continue
		var add := drift_points(r, p) if str(ev.kind) == "drift" else 0
		if add <= 0:
			continue
		var st := special_state(ev.id)
		var target := int(ev.target)
		st.pts = mini(int(st.pts) + add, 99999999)
		var cid := str(ev.car)
		info = {"id": ev.id, "title": ev.title, "pts": add, "total": int(st.pts), "target": target, "won": false, "car": cid}
		if int(st.pts) >= target:
			st.won = true
			info.won = true
			if not owned(cid) and by_id.has(cid):
				save.owned[cid] = {"upgrades": {}, "tune": {}, "damage": {}, "races": 0, "wins": 0}
				garage_changed.emit()
			notes.append("%s won: the %s is in your garage" % [ev.title, base(cid).name])
		else:
			notes.append("%s +%s drift points (%s of %s)" % [ev.title, fmt_money(add), fmt_money(int(st.pts)), fmt_money(target)])
	return info


# ------------------------------------------------------------------ driver level
## Total XP needed to reach a level (level 1 at 0).
static func xp_for_level(n: int) -> int:
	return int(round(500.0 * pow(float(n - 1), 1.4) / 50.0) * 50.0)


func level() -> int:
	var lv := 1
	while xp_for_level(lv + 1) <= int(save.xp):
		lv += 1
	return lv


## 0..1 through the current level.
func level_progress() -> float:
	var lv := level()
	var a := xp_for_level(lv)
	var b := xp_for_level(lv + 1)
	return clampf(float(int(save.xp) - a) / float(maxi(b - a, 1)), 0.0, 1.0)


static func level_reward(lv: int) -> int:
	return int(round((1000.0 + 500.0 * lv + 15.0 * lv * lv) / 100.0) * 100.0)


# ------------------------------------------------------------------ career goals
## Milestones with a cash reward, paid out at the end of the race that completes them.
const GOALS := [
	["win1", "First win", "Win a race", "wins", 1, 3000],
	["win5", "Regular winner", "Win 5 races", "wins", 5, 8000],
	["win25", "Front runner", "Win 25 races", "wins", 25, 30000],
	["win100", "Centurion", "Win 100 races", "wins", 100, 100000],
	["pod10", "Podium habit", "Finish on the podium 10 times", "podiums", 10, 7000],
	["pod50", "Silverware", "Finish on the podium 50 times", "podiums", 50, 35000],
	["race25", "Regular", "Start 25 races", "races", 25, 6000],
	["race150", "Lifer", "Start 150 races", "races", 150, 40000],
	["clean5", "Clean hands", "Finish 5 races without contact", "clean", 5, 9000],
	["clean30", "Surgeon", "Finish 30 races without contact", "clean", 30, 40000],
	["ovt25", "Late braker", "Make 25 overtakes", "overtakes", 25, 6000],
	["ovt150", "Dive bomber", "Make 150 overtakes", "overtakes", 150, 25000],
	["ovt500", "Through the field", "Make 500 overtakes", "overtakes", 500, 60000],
	["km100", "Road trip", "Drive 100 km", "km", 100, 8000],
	["km750", "Long haul", "Drive 750 km", "km", 750, 40000],
	["km3000", "Million-miler", "Drive 3,000 km", "km", 3000, 100000],
	["fl10", "Purple sector", "Set the fastest lap in 10 races", "fastest", 10, 15000],
	["wet1", "Rain master", "Win a race in the rain", "wet_wins", 1, 6000],
	["wet10", "Aquaplane", "Win 10 races in the rain", "wet_wins", 10, 30000],
	["night5", "Night owl", "Win 5 night races", "night_wins", 5, 15000],
	["gold3", "Hot lapper", "Earn 3 gold medals", "golds", 3, 12000],
	["gold12", "Stopwatch", "Earn 12 gold medals", "golds", 12, 45000],
	["title1", "Champion", "Win a championship", "titles", 1, 20000],
	["title6", "Grand slam", "Win the championship in every class", "title_classes", 6, 150000],
	["routes6", "Explorer", "Race all six point to point routes", "routes", 6, 20000],
	["gtour1", "Grand tourer", "Win the Grand Tour", "grand_tours", 1, 80000],
	["own3", "Collector", "Own 3 cars", "owned", 3, 10000],
	["own10", "Car park", "Own 10 cars", "owned", 10, 40000],
	["own30", "Museum", "Own 30 cars", "owned", 30, 120000],
	["clsC", "Moving up", "Win a race in class C", "win_C", 1, 8000],
	["clsB", "National level", "Win a race in class B", "win_B", 1, 15000],
	["clsA", "Pro ranks", "Win a race in class A", "win_A", 1, 30000],
	["clsS", "Elite", "Win a race in class S", "win_S", 1, 60000],
	["clsR", "Legend", "Win a race in class R", "win_R", 1, 120000],
	["lvl10", "Seasoned", "Reach driver level 10", "level", 10, 20000],
	["lvl25", "Veteran", "Reach driver level 25", "level", 25, 80000],
	# polish pass, update 41: the drift and drag campaigns and the Series count too
	["drift1", "First slide", "Earn a medal in a drift event", "drift_medals", 1, 4000],
	["driftg5", "Sideways", "Earn 5 gold medals in drift events", "drift_golds", 5, 25000],
	["driftg20", "Smoke show", "Earn gold in every drift event", "drift_golds", 20, 120000],
	["drag1", "Off the line", "Win a drag run", "drag_wins", 1, 4000],
	["drag10", "Strip regular", "Win 10 different drag runs", "drag_wins", 10, 25000],
	["drag20", "Top of the strip", "Win every drag run", "drag_wins", 20, 120000],
	["series1", "Series winner", "Finish a Series", "series_done", 1, 15000],
	["series5", "Body shop", "Finish 5 Series", "series_done", 5, 50000],
	["series11", "Every body", "Finish every Series", "series_done", 11, 150000],
]


func goal_value(key: String) -> int:
	var st: Dictionary = save.stats
	match key:
		"km":
			return int(float(st.get("distance", 0.0)) / 1000.0)
		"owned":
			return save.owned.size()
		"level":
			return level()
		"title_classes":
			return (st.get("title_classes", []) as Array).size()
		"drift_medals", "drift_golds":
			var n := 0
			for k in save.drift:
				var m := int((save.drift[k] as Dictionary).get("medal", 0))
				if m >= (3 if key == "drift_golds" else 1):
					n += 1
			return n
		"drag_wins":
			var w := 0
			for k in save.drag:
				if bool((save.drag[k] as Dictionary).get("won", false)):
					w += 1
			return w
		"series_done":
			return (save.series_done as Array).size()
		"routes":
			return routes_raced().size()
	if key.begins_with("win_"):
		return int((st.get("class_wins", {}) as Dictionary).get(key.substr(4), 0))
	return int(st.get(key, 0))


## Pay out any goals reached and not yet claimed. Returns [[name, reward], ...].
func claim_goals() -> Array:
	var out := []
	for g in GOALS:
		if g[0] in save.goals_claimed:
			continue
		if goal_value(g[3]) >= int(g[4]):
			save.goals_claimed.append(g[0])
			add_money(int(g[5]), false)
			out.append([g[1], int(g[5])])
	return out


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
	# some days the sprint is a point to point run instead (update 93)
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = hash(date + "_p2p")
	if rng3.randf() < 0.4:
		var rt: String = ROUTE_IDS[rng3.randi() % ROUTE_IDS.size()] + ("_r" if rng3.randf() < 0.5 else "")
		out[0].track = rt
		out[0].laps = 1
		out[0].desc = "Win a point to point run on %s in your current car." % tracks[rt].name
	out.append({"id": date + "_comeback", "type": "overtake", "name": "Daily Comeback", "track": t3, "laps": 2, "field": 9, "reward": int(pay * 1.8), "goal": 3, "desc": "Start last of ten and finish on the podium."})
	for d in out:
		d.done = d.id in save.daily.done
		var roll := rng.randf()
		d.weather = "wet" if roll < 0.3 else ("fog" if roll < 0.5 else "dry")
		if d.type == "tt":
			d.weather = "dry"
		d.time = Variants.TIMES[rng.randi() % Variants.TIMES.size()]
		d.variant = Variants.make(d.track, d.time, d.weather)
	# polish pass (update 43): a fourth challenge that takes turns, a drift run one day and a drag
	# race the next, from the campaign tier that matches your car's class
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = hash(date + "_side")
	var ti := clampi(Perf.class_index(c), 0, DRIFT_TIERS.size() - 1)
	# counted from the phone's own date, so the drift and drag days turn over with the rest of the set
	var day_n := int(Time.get_unix_time_from_datetime_string(date.substr(0, 4) + "-" + date.substr(4, 2) + "-" + date.substr(6, 2)) / 86400)
	if day_n % 2 == 0:
		var tier: Dictionary = DRIFT_TIERS[ti]
		var row: Array = tier.events[rng2.randi() % tier.events.size()]
		var did := "drift_%s_%d" % [tier.cls, tier.events.find(row) + 1]
		var tg := drift_targets(did, tier.cls, int(row[3]))
		if c == "R":
			tg = tg.map(func(x): return int(snappedf(float(x) * 1.12, 50.0)))
		out.append({"id": date + "_drift", "type": "drift", "name": "Daily Drift", "track": row[0], "laps": 99, "field": 0,
			"reward": int(pay * 1.4), "secs": int(row[3]), "targets": tg, "time": row[1], "weather": row[2],
			"desc": "Score silver or better in a %d-second drift run." % int(row[3]), "done": (date + "_drift") in save.daily.done})
	else:
		var tier: Dictionary = DRAG_TIERS[ti]
		var row: Array = tier.events[1 + rng2.randi() % 2]
		out.append({"id": date + "_drag", "type": "drag", "name": "Daily Drag", "track": "dragway", "laps": 1, "field": 1, "cls": c,
			"reward": int(pay * 1.4), "dist": float(row[0]), "spot": float(row[3]), "sharp": float(row[4]), "tier": ti, "boss": false,
			"time": row[1], "weather": "dry", "desc": "Beat a rival over a quarter mile.", "done": (date + "_drag") in save.daily.done})
	var last: Dictionary = out[out.size() - 1]
	last.variant = Variants.make(last.track, last.time, last.weather)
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
	# whole milliseconds first, so 59.9996 reads 1:00.000 and not 0:60.000
	var ms := int(round(t * 1000.0))
	return "%d:%02d.%03d" % [ms / 60000, (ms / 1000) % 60, ms % 1000]
