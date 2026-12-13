extends SceneTree
# Places every car's PI in its own class (build 103):  godot --headless -s res://tools/rate_classes.gd
# Run after tools/rate_cars.gd (and rarity.py). Works out each class's raw span, from the bottom
# of the class to its quickest car with every upgrade fitted, writes it into Perf.RAW_SPAN in
# scripts/perf.gd, and stores each car's raw stock rating (pi_raw) and its class PI (pi) in
# data/cars.json. Rerun it, then gen_drag_rivals.gd and the DRAG_RANGE table, when the cars,
# the upgrades or Perf.ref_lap change.
const Perf = preload("res://scripts/perf.gd")


func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var full := {}
	for k in Perf.UPGRADES:
		full[k] = 3
	var span := {}
	for c in Perf.CLASSES:
		span[c.id] = [maxi(int(c.min), 100), maxi(int(c.min), 100)]
	for c in cars:
		var raw := Perf.pi(Perf.build(c))
		var top := Perf.pi(Perf.build(c, full))
		c["pi_raw"] = raw
		c["cls"] = Perf.pi_class(raw).id
		c["_top"] = top
		span[c.cls][1] = maxi(int(span[c.cls][1]), top)
	# R is the open class: its range runs to the top of the scale
	span["R"][1] = 999
	var line := "const RAW_SPAN := {"
	var parts := []
	for c in Perf.CLASSES:
		parts.append("\"%s\": [%d, %d]" % [c.id, span[c.id][0], span[c.id][1]])
	line += ", ".join(parts) + "}"
	var src := FileAccess.get_file_as_string("res://scripts/perf.gd")
	var rx := RegEx.create_from_string("(?m)^const RAW_SPAN := \\{[^\\n]*\\}$")
	src = rx.sub(src, line)
	var fp := FileAccess.open("res://scripts/perf.gd", FileAccess.WRITE)
	fp.store_string(src)
	fp.close()
	# rate with the span just found (the loaded Perf still holds the old one)
	for c in cars:
		var cl: Dictionary = Perf.CLASSES[Perf.class_index(c.cls)]
		var lo_c := maxi(int(cl.min), 100)
		var sp: Array = span[c.cls]
		var f := func(raw: int) -> int:
			return clampi(int(round(lo_c + float(raw - int(sp[0])) * float(int(cl.max) - lo_c) / maxf(1.0, float(int(sp[1]) - int(sp[0]))))), lo_c, int(cl.max))
		c["pi"] = f.call(int(c.pi_raw))
		print("CAR %s %-28s %s raw %d..%d  PI %d..%d" % [c.id, c.name, c.cls, c.pi_raw, c._top, c.pi, f.call(int(c._top))])
		c.erase("_top")
	cars.sort_custom(func(a, b): return a.pi_raw < b.pi_raw)
	var f2 := FileAccess.open("res://data/cars.json", FileAccess.WRITE)
	f2.store_string(JSON.stringify(cars))
	f2.close()
	print(line)
	quit()
