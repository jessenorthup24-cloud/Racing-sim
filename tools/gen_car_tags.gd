extends SceneTree
## Tags each car with what it is best at (update 97): Drag, Circuit or All-round. Within its own
## class, a car whose quarter mile ranks well above its PI rank is a Drag car (power and weight),
## one whose PI ranks well above its quarter mile is a Circuit car (grip, brakes, aero), and the
## rest are All-round. Writes data/car_tags.json.
##   godot --headless --path . -s res://tools/gen_car_tags.gd
const Perf = preload("res://scripts/perf.gd")
const GAP := 0.2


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
		var n := maxi(list.size() - 1, 1)
		var by_pi := list.duplicate()
		by_pi.sort_custom(func(a, b): return float(a.pi) > float(b.pi))
		var by_et := list.duplicate()
		by_et.sort_custom(func(a, b): return float(a._et) < float(b._et))
		for c in list:
			var d := float(by_et.find(c)) / n - float(by_pi.find(c)) / n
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
