## Test-only timing of the physics step's scripts (APEX_PERFLOG): time per part, read and cleared by
## race.gd's perf log
static var on := OS.get_environment("APEX_PERFLOG") != ""
static var us := {}
static var n := {}

static func add(key: String, t: int) -> void:
	us[key] = us.get(key, 0) + t
	n[key] = n.get(key, 0) + 1

static func dump(steps: int) -> String:
	var out := ""
	for k in us:
		out += " %s %.2f" % [k, float(us[k]) / maxi(steps, 1) / 1000.0]
	us.clear()
	n.clear()
	return out


## test shots folder: APEX_SHOTDIR, or /tmp/shots
static func shot_dir() -> String:
	var d := OS.get_environment("APEX_SHOTDIR")
	return d if d != "" else "/tmp/shots"
