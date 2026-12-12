extends SceneTree
## Tags each car with its strongest stat for its class (update 99, Jesse: show a car's highest
## potential, like top speed, handling or traction). Four stats, each measured on the stock car:
##   speed     top speed: the lower of the aero limit and the top gear at the redline
##   accel     pulling power once rolling: quarter mile time less the first 60 ft (Perf.drag_et)
##   traction  getting the power down off the line: the 60 ft time (grip, drive layout, weight)
##   handling  grip in a 150 km/h bend: tyre grip plus downforce
## Within each class each stat is compared with cars of the same PI (a straight-line fit of the
## stat against PI), and the tag is the stat where the car sits furthest above that line. A car with nothing
## BALANCED or more above the line is tagged Balanced. Writes data/car_tags.json.
##   godot --headless --path . -s res://tools/gen_car_tags.gd     (VERBOSE=1 lists every car)
const Perf = preload("res://scripts/perf.gd")
const KEYS := ["speed", "accel", "traction", "handling"]
const BALANCED := 0.35   # nothing stands out this far above the line: Balanced


static func measure(s: Dictionary) -> Dictionary:
	var top: float = Perf.stats(s).top_kmh
	var r := 0.33
	if s.has("wheels"):
		for w in s.wheels.values():
			r = float(w[3])
			break
	var gears: Array = s.get("gears", [])
	if gears.size() > 0 and not bool(s.get("electric", false)):
		var gear_top: float = float(s.redline) / 60.0 * TAU * r / (float(gears[-1]) * float(s.final_drive)) * 3.6
		top = minf(top, gear_top)
	var t60 := Perf.drag_et(s, 18.29).x
	var et := Perf.drag_et(s, 402.34).x
	var v := 150.0 / 3.6
	var grip: float = float(s.tire_mu) * (1.0 + float(s.get("cl_a", 0.0)) * 0.5 * Perf.AIR * v * v / (float(s.mass) * 9.81))
	# bigger is better for every stat
	return {"speed": top, "accel": -(et - t60), "traction": -t60, "handling": grip}


func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var by_cls := {}
	for c in cars:
		c["_m"] = measure(Perf.build(c))
		by_cls[str(c.cls)] = by_cls.get(str(c.cls), []) + [c]
	var out := {}
	var count := {}
	for k in by_cls:
		var list: Array = by_cls[k]
		# each stat against PI: a straight line through the class, and how far each car sits above
		# it in standard deviations, so a car is compared with cars of the same rating
		var rank := {}
		for key in KEYS:
			var mx := 0.0
			var my := 0.0
			for c in list:
				mx += float(c.get("pi_raw", c.pi)) / list.size()
				my += float(c._m[key]) / list.size()
			var sxy := 0.0
			var sxx := 0.0
			for c in list:
				sxy += (float(c.get("pi_raw", c.pi)) - mx) * (float(c._m[key]) - my)
				sxx += pow(float(c.get("pi_raw", c.pi)) - mx, 2)
			var slope := sxy / maxf(sxx, 1e-6)
			var res := {}
			var ss := 0.0
			for c in list:
				res[c.id] = float(c._m[key]) - (my + slope * (float(c.get("pi_raw", c.pi)) - mx))
				ss += pow(res[c.id], 2) / list.size()
			var sd := maxf(sqrt(ss), 1e-6)
			for c in list:
				rank[c.id + key] = res[c.id] / sd
		for c in list:
			var best := "handling"
			var bv := -INF
			for key in KEYS:
				if rank[c.id + key] > bv:
					bv = rank[c.id + key]
					best = key
			if bv < BALANCED:
				best = "balanced"
			out[c.id] = best
			count[best] = int(count.get(best, 0)) + 1
			if OS.get_environment("VERBOSE") != "":
				print("TAG %s %-28s %s pi %d  spd %3.0f %+.1f  acc %+.1f  trc %+.1f  hnd %+.1f  -> %s" % [k, c.name, c.id, c.pi, c._m.speed, rank[c.id + "speed"], rank[c.id + "accel"], rank[c.id + "traction"], rank[c.id + "handling"], best])
	print("COUNT ", count)
	var f := FileAccess.open("res://data/car_tags.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	quit()
