extends SceneTree
## Tags each car with what it is best at: Drag, Circuit or All-round. PI rates lap pace, so within
## each class a straight line is fitted through quarter mile time against PI. A car that runs the
## quarter mile GAP seconds or more quicker than that line (a typical car of the same PI) is a Drag
## car; GAP or more slower and its pace comes from grip, brakes and aero, so it's a Circuit car; the
## rest are All-round. (Update 98: a fit in seconds, not ranks, so the quickest cars at the top of a
## class are tagged too.) Writes data/car_tags.json.
##   godot --headless --path . -s res://tools/gen_car_tags.gd
const Perf = preload("res://scripts/perf.gd")
const GAP := 0.3


func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var by_cls := {}
	for c in cars:
		var s := Perf.build(c)
		c["_et"] = Perf.drag_et(s, 402.34).x
		by_cls[str(c.cls)] = by_cls.get(str(c.cls), []) + [c]
	var out := {}
	var count := {}
	for k in by_cls:
		var list: Array = by_cls[k]
		var mx := 0.0
		var my := 0.0
		for c in list:
			mx += float(c.pi) / list.size()
			my += float(c._et) / list.size()
		var sxy := 0.0
		var sxx := 0.0
		for c in list:
			sxy += (float(c.pi) - mx) * (float(c._et) - my)
			sxx += pow(float(c.pi) - mx, 2)
		var slope := sxy / maxf(sxx, 1e-6)
		for c in list:
			var d := float(c._et) - (my + slope * (float(c.pi) - mx))
			var tag := "drag" if d <= -GAP else ("circuit" if d >= GAP else "allround")
			out[c.id] = tag
			count[tag] = int(count.get(tag, 0)) + 1
			if OS.get_environment("VERBOSE") != "":
				print("TAG %s %-28s %s pi %d et %.2f %s" % [k, c.name, c.id, c.pi, c._et, tag])
	print("COUNT ", count)
	var f := FileAccess.open("res://data/car_tags.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	quit()
