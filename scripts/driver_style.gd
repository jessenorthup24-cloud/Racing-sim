extends RefCounted
## Every AI driver's own look and setup (build 149, Jesse: "opponent AI cars need to have some
## personalization. Maybe some decals, their own tuning, neon etc. So they have a little
## character."). A driver keeps one style in every race, whatever car the event puts them in:
## worked out from their name, so the same driver always looks the same.
##
## Five kinds of driver:
##   street   loud colour, underglow, a swoosh down the sides, aftermarket wheels, slammed, Agile
##   racer    livery colours, a number-board style icon and a word on the doors, Stable, no neon
##   show     pearl-ish metallic, pink/purple/cyan glow, wheels, lowest and most camber, Agile
##   sleeper  dark matte, no stickers, no glow, factory wheels, factory setup
##   drift    bright, stickers everywhere (swoosh, word, hood icon), green/cyan glow, wheels, Agile
## The story rival and the class rivals are set by hand. Tunes come from each car's own presets
## (data/presets.json, the same the player picks from), so they're tested setups; the drift
## preset itself is left to the player (the AI is set up to race, not slide).

const ARCH := ["street", "racer", "show", "sleeper", "drift"]
const COLOURS := {
	"street": ["ff2338", "ff7a00", "ffd400", "2bd96a", "00c8e5", "ff2bd6", "2f6bff"],
	"racer": ["f2f2f2", "1b4fd6", "d41616", "141414", "f5c400", "0a7a3d", "ff6a00"],
	"show": ["8a3dff", "ff2bd6", "00c2d1", "e8e8f0", "ff6f91", "c9a227"],
	"sleeper": ["1a1a1a", "2b2f36", "3a3f47", "4d5359", "1c2a3a", "2e2a26"],
	"drift": ["ff2338", "ffe600", "00e5ff", "ff7a00", "9b4dff", "f4f4f4", "39ff88"],
}
const FINISH := {"street": ["gloss", "metal"], "racer": ["gloss"], "show": ["metal"], "sleeper": ["matte", "matte", "gloss"], "drift": ["gloss", "matte"]}
const GLOWS := {"street": ["00e5ff", "2f6bff", "ff2338", "ffe600", "2bff6a"], "show": ["ff2bd6", "8a3dff", "00e5ff"], "drift": ["2bff6a", "00e5ff", "ffe600"]}
## [preset index (Perf.PRESETS: 0 Stock, 1 Agile, 2 Stable), ride (m), extra front/rear camber]; kept
## within about a second a lap of the factory setup (a headless race on Riviera, build 149)
const SETUP := {"street": [1, -0.035, -0.8], "racer": [2, -0.02, 0.0], "show": [1, -0.03, -1.0], "sleeper": [0, 0.0, 0.0], "drift": [1, -0.03, -1.2]}
## a few wheel donors shared by the grid (each one's wheels load once a session)
const RIM_DONORS := 8

## hand-set: the story rival and the class rivals
const FIXED := {
	"M. Varga": {"arch": "sleeper", "c": "121212", "f": "matte", "glow": "ff2338", "flame": "ff3a1f", "rim": 0, "decals": [["swoosh_04", "both"]]},
	"T. Brennan": {"arch": "racer", "c": "1b4fd6", "f": "gloss", "glow": "", "flame": "3d7bff", "rim": 1},
	"K. Tanaka": {"arch": "street", "c": "f2f2f2", "f": "gloss", "glow": "00e5ff", "flame": "2de2ff", "rim": 2},
	"G. Marchetti": {"arch": "racer", "c": "d41616", "f": "gloss", "glow": "", "flame": "ff3a1f", "rim": 3},
	"S. Lindqvist": {"arch": "show", "c": "e8e8f0", "f": "metal", "glow": "8a3dff", "flame": "9b4dff", "rim": 4},
	"L. Fontaine": {"arch": "show", "c": "c9a227", "f": "metal", "glow": "ffe600", "flame": "ff9a1f", "rim": 5},
}

static var _decal_ids := {}
static var _cache := {}


static func _ids(g: String) -> Array:
	if _decal_ids.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/decals.json")) if FileAccess.file_exists("res://data/decals.json") else []
		for e in (d if d is Array else []):
			var grp := str(e.get("g", ""))
			if not _decal_ids.has(grp):
				_decal_ids[grp] = []
			# the two "badge" words name a title, not a team: left to the player
			if not str(e.id).begins_with("badge_"):
				_decal_ids[grp].append(str(e.id))
	return _decal_ids.get(g, [])


static func _rim_ids() -> Array:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/rims.json")) if FileAccess.file_exists("res://data/rims.json") else []
	var out := []
	for e in (d if d is Array else []):
		out.append(str(e.get("car", "")))
		if out.size() >= RIM_DONORS:
			break
	return out


## {"arch", "paint": {"c", "f"}, "glow", "flame", "rim": donor car id or "", "decals": [...],
##  "preset", "ride", "camber"} for a driver.
static func style(driver: String) -> Dictionary:
	if _cache.has(driver):
		return _cache[driver]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(driver + "#style149")
	var fx: Dictionary = FIXED.get(driver, {})
	# the five kinds dealt out evenly down the driver list (a driver from elsewhere: by name)
	var di: int = GameS.DRIVERS.find(driver)
	var arch: String = fx.get("arch", ARCH[(di * 2 + di / 5) % ARCH.size()] if di >= 0 else ARCH[rng.randi() % ARCH.size()])
	var pick := func(a: Array): return a[rng.randi() % a.size()]
	var s := {"arch": arch}
	s.paint = {"c": fx.get("c", pick.call(COLOURS[arch])), "f": fx.get("f", pick.call(FINISH[arch]))}
	s.glow = fx.get("glow", pick.call(GLOWS[arch]) if GLOWS.has(arch) and rng.randf() < 0.85 else "")
	s.flame = fx.get("flame", pick.call([["3d7bff"], ["9b4dff"], ["ff3dc8"], ["ff3a1f"], ["ff9a1f"], ["3dff7a"], ["2de2ff"]])[0])
	var rims := _rim_ids()
	var ri := int(fx.get("rim", -1))
	if ri < 0 and arch != "sleeper" and rng.randf() < 0.75 and not rims.is_empty():
		ri = rng.randi() % rims.size()
	s.rim = rims[ri % rims.size()] if ri >= 0 and not rims.is_empty() else ""
	# stickers by kind
	var dec := []
	var add := func(id: String, side: String, x: float, y: float, sc: float):
		dec.append({"t": id, "side": side, "x": x, "y": y, "s": sc, "r": 0.0})
	if fx.has("decals"):
		for d in fx.decals:
			add.call(d[0], d[1], 0.0, 0.0, 1.1)
	else:
		var sw := _ids("swoosh")
		var ic := _ids("icons")
		var wd := _ids("words")
		match arch:
			"street":
				if not sw.is_empty():
					add.call(pick.call(sw), "both", 0.0, -0.1, 1.15)
			"racer":
				if not ic.is_empty():
					add.call(pick.call(ic), "both", 0.05, 0.05, 0.55)
				if not wd.is_empty():
					add.call(pick.call(wd), "both", -0.45, -0.25, 0.7)
			"show":
				if not sw.is_empty() and rng.randf() < 0.6:
					add.call(pick.call(sw), "both", 0.0, 0.0, 1.0)
			"drift":
				if not sw.is_empty():
					add.call(pick.call(sw), "both", 0.0, -0.15, 1.2)
				if not wd.is_empty():
					add.call(pick.call(wd), "rear", 0.0, 0.1, 0.8)
				if not ic.is_empty():
					add.call(pick.call(ic), "hood", 0.0, 0.0, 0.6)
	s.decals = dec
	var su: Array = SETUP[arch]
	s.preset = int(su[0])
	s.ride = float(su[1])
	s.camber = float(su[2])
	_cache[driver] = s
	return s


## The tune a driver runs on a car: their kind's preset on that car's own presets, their ride
## height, and a touch more camber for the stance (kept inside the tuning range).
static func tune(base: Dictionary, s: Dictionary) -> Dictionary:
	var t: Dictionary = Perf.preset_tune(base, int(s.preset), float(s.ride))
	var cs := Perf.camber_stock(base)
	var cf := float(t.get("camber_f", cs.x)) + float(s.camber)
	var cr := float(t.get("camber_r", cs.y)) + float(s.camber) * 0.6
	t["camber_f"] = clampf(cf, Perf.CAMBER_MIN, Perf.CAMBER_MAX)
	t["camber_r"] = clampf(cr, Perf.CAMBER_MIN, Perf.CAMBER_MAX)
	return t


## A word for the pre-race card and the nemesis card: "street", "show car"...
static func kind_name(s: Dictionary) -> String:
	return {"street": "Street", "racer": "Racer", "show": "Show car", "sleeper": "Sleeper", "drift": "Drifter"}.get(str(s.get("arch", "")), "")


const Perf = preload("res://scripts/perf.gd")
const GameS = preload("res://scripts/game.gd")
