extends SceneTree
## Sticker data checks: cleaning a save entry, the 8-decal limit and what lands on a car model.
## godot --headless --path . -s tools/test_decals.gd
const CarDecals = preload("res://scripts/car_decals.gd")
var fails := 0

func ok(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	if not c:
		fails += 1

func _initialize() -> void:
	ok(CarDecals.list().size() == 102, "102 stickers listed")
	var bad = [{"t": "nope"}, 5, {"t": "words_00", "side": "sideways", "x": 9, "y": -9, "s": 50, "r": 400}]
	var c := CarDecals.clean(bad)
	ok(c.size() == 1 and c[0].side == "both" and c[0].x == 1.0 and c[0].y == -1.0 and c[0].s == CarDecals.SIZE_MAX and absf(c[0].r - 40.0) < 0.01, "bad entries dropped, numbers clamped")
	var many := []
	for i in 10:
		many.append({"t": "iconsa_0%d" % (i % 5), "side": "both"})
	ok(CarDecals.clean(many).size() == 4, "both sides counts as 2, 8 decals at most")
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var all_ok := true
	for car in cars.slice(0, 40):
		var m: Node3D = (load("res://assets/cars/" + car.file) as PackedScene).instantiate()
		get_root().add_child(m)
		CarDecals.apply(m, [{"t": "words_00", "side": "both", "x": 0, "y": 0, "s": 1, "r": 0}, {"t": "iconsa_03", "side": "top", "x": 0.5, "y": 0, "s": 0.5, "r": 0}])
		var n := m.get_node_or_null("Decals")
		if n == null or n.get_child_count() != 3:
			all_ok = false
			print("  no decals on ", car.id)
		CarDecals.apply(m, [])
		if m.get_node_or_null("Decals") != null and not m.get_node("Decals").is_queued_for_deletion():
			all_ok = false
		m.queue_free()
	ok(all_ok, "stickers land on 40 car models and come off again")
	print("DECAL TESTS OK" if fails == 0 else "DECAL TESTS FAILED %d" % fails)
	quit()
