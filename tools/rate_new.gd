extends SceneTree
# Rates only some cars (PI, class, price) in data/cars.json and leaves every other car as it is:
#   IDS=Off_ godot --headless -s res://tools/rate_new.gd    (ids starting with any of the given words)
# Same formula as tools/rate_cars.gd, with the class PI from Perf.rate as the dealer shows it.
const Perf = preload("res://scripts/perf.gd")
const PREMIUM := {"crawler": 0.9, "suv": 0.85, "truck": 0.8}

func _init() -> void:
	var pre: PackedStringArray = OS.get_environment("IDS").split(" ", false)
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	for c in cars:
		var hit := false
		for p in pre:
			if str(c.id).begins_with(p):
				hit = true
		if not hit:
			continue
		var s := Perf.build(c)
		var raw := Perf.pi(s)
		var cls: String = Perf.pi_class(raw).id
		c["pi_raw"] = raw
		c["cls"] = cls
		c["pi"] = Perf.rate(cls, raw)
		var mult: float = PREMIUM.get(c.type, 1.0)
		var price: float = 4000.0 * exp(raw / 140.0) * mult * (0.92 + 0.16 * c.quality)
		var step: float = 500.0 if price < 50000 else (1000.0 if price < 250000 else 5000.0)
		c["price"] = int(round(price / step) * step)
		print("RATED ", c.id, " raw ", raw, " cls ", cls, " pi ", c.pi, " price ", c.price, " lap ", snappedf(Perf.ref_lap(s), 0.1))
	var f := FileAccess.open("res://data/cars.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(cars))
	f.close()
	quit()
