extends SceneTree
# Rates every car (PI, class, price) and writes data/cars.json:  godot --headless -s res://tools/rate_cars.gd
const Perf = preload("res://scripts/perf.gd")
const PREMIUM := {"hyper": 1.5, "super_classic": 1.25, "gt_classic": 1.3, "muscle_classic": 1.1, "hotrod": 1.05, "proto": 1.35,
	"open_wheel": 1.45, "gt1": 1.3, "gt3": 1.1, "trophy_truck": 0.9, "suv": 0.85, "truck": 0.8, "ev": 1.1, "ev_truck": 1.0, "vintage_open": 1.4}

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars_base.json"))
	var by_type := {}
	var t0 := Time.get_ticks_msec()
	for c in cars:
		var s := Perf.build(c)
		var lap := Perf.ref_lap(s)
		var p := Perf.pi(s)
		c["pi"] = p
		c["cls"] = Perf.pi_class(p).id
		var mult: float = PREMIUM.get(c.type, 1.0)
		var price: float = 4000.0 * exp(p / 140.0) * mult * (0.92 + 0.16 * c.quality)
		var step: float = 500.0 if price < 50000 else (1000.0 if price < 250000 else 5000.0)
		c["price"] = int(round(price / step) * step)
		if not by_type.has(c.type):
			by_type[c.type] = []
		by_type[c.type].append([p, snappedf(lap, 0.1)])
	print("rated in ", Time.get_ticks_msec() - t0, " ms")
	for t in by_type:
		var a: Array = by_type[t]
		a.sort()
		print(t, " n=", a.size(), " PI ", a[0][0], "..", a[a.size() - 1][0], "  lap ", a[a.size() - 1][1], "..", a[0][1])
	var counts := {}
	for c in cars:
		counts[c.cls] = counts.get(c.cls, 0) + 1
	print(counts)
	cars.sort_custom(func(a, b): return a.pi < b.pi)
	var f := FileAccess.open("res://data/cars.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(cars))
	f.close()
	print("cheapest: ", cars[0].name, " ", cars[0].price, "  dearest: ", cars[cars.size() - 1].name, " ", cars[cars.size() - 1].price)
	quit()
