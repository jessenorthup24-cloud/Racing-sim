extends RefCounted
## Track variants: every circuit in each direction, at each time of day and in each weather.
## A variant id is the layout id ("riviera", "riviera_r") for the circuit as it was first built
## (its own time of day, dry), otherwise "<layout>@<time>-<weather>", e.g. "riviera_r@night-wet".
##
## Unlocking, per circuit: the base variant is open from the start. A podium (or a time-trial
## medal) on a variant opens the next ones:
##   base, dry                      -> the other two times of day, dry
##   any time, dry, normal          -> that time in rain and in fog, and that time in reverse
##   any time, rain or fog, normal  -> the same in reverse

const TIMES := ["day", "dusk", "night"]
const WEATHERS := ["dry", "wet", "fog"]
const TIME_NAMES := {"day": "Day", "dusk": "Evening", "night": "Night"}
const WEATHER_NAMES := {"dry": "Dry", "wet": "Rain", "fog": "Fog"}
## Each circuit's own time of day, as it was built before variants.
const NATIVE := {"riviera": "day", "marina": "night", "oldcity": "day", "neon": "night", "corniche": "dusk", "lakeside": "day", "dragway": "dusk", "stuntpark": "day", "offroad": "day", "freeway": "day", "cape": "day", "citadel": "dusk", "summit": "night", "bay": "night", "ridge": "day", "dunes": "dusk"}


static func make(layout: String, time: String, weather: String) -> String:
	var base := layout.trim_suffix("_r")
	if time == NATIVE.get(base, "day") and weather == "dry":
		return layout
	return "%s@%s-%s" % [layout, time, weather]


## {layout, base, rev, time, weather} for a variant id (an unknown id reads as its base).
static func parse(vid: String) -> Dictionary:
	var layout := vid.get_slice("@", 0)
	var base := layout.trim_suffix("_r")
	var time: String = NATIVE.get(base, "day")
	var weather := "dry"
	if vid.contains("@"):
		var rest := vid.get_slice("@", 1)
		var t := rest.get_slice("-", 0)
		var w := rest.get_slice("-", 1)
		if t in TIMES:
			time = t
		if w in WEATHERS:
			weather = w
	return {"layout": layout, "base": base, "rev": layout.ends_with("_r"), "time": time, "weather": weather}


static func valid(vid: String) -> bool:
	var p := parse(vid)
	return NATIVE.has(p.base) and make(p.layout, p.time, p.weather) == vid


## The 18 variants of a circuit in the order they open up.
static func all_for(base: String) -> Array:
	var native: String = NATIVE.get(base, "day")
	var times := [native]
	for t in TIMES:
		if t != native:
			times.append(t)
	var out := []
	for t in times:
		for w in WEATHERS:
			for rev in [false, true]:
				out.append(make(base + ("_r" if rev else ""), t, w))
	return out


## The variant whose podium opens this one; "" for a circuit's base variant.
static func parent(vid: String) -> String:
	var p := parse(vid)
	var native: String = NATIVE.get(p.base, "day")
	if p.rev:
		return make(p.base, p.time, p.weather)
	if p.weather != "dry":
		return make(p.base, p.time, "dry")
	if p.time != native:
		return make(p.base, native, "dry")
	return ""


## "Night, rain" style label for the conditions alone.
static func conditions(vid: String) -> String:
	var p := parse(vid)
	return "%s, %s" % [TIME_NAMES[p.time], WEATHER_NAMES[p.weather].to_lower()]
