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
		CarDecals.apply(m, [{"t": "words_00", "side": "both", "x": 0, "y": 0, "s": 1, "r": 0}, {"t": "iconsa_03", "side": "hood", "x": 0.0, "y": 0, "s": 0.5, "r": 0}])
		var n := m.get_node_or_null("Decals")
		if n == null or n.get_child_count() != 3:
			all_ok = false
			print("  no decals on ", car.id)
		CarDecals.apply(m, [])
		if m.get_node_or_null("Decals") != null and not m.get_node("Decals").is_queued_for_deletion():
			all_ok = false
		m.queue_free()
	ok(all_ok, "stickers land on 40 car models and come off again")
	var old := CarDecals.clean([{"t": "iconsa_03", "side": "top", "x": 0.6}, {"t": "iconsa_03", "side": "top", "x": -0.2}])
	ok(old[0].side == "hood" and old[1].side == "roof" and old[0].x == 0.0, "build 13 top stickers move to the hood or roof")
	ok(CarDecals.default_entry("swoosh_00").m == true and CarDecals.default_entry("words_00").m == false, "flames start mirrored, words do not")
	var ft := CarDecals.flipped("words_00")
	var a: Image = CarDecals.texture("words_00").get_image()
	var b: Image = ft.get_image()
	if a.is_compressed():
		a.decompress()
	ok(b.get_width() == a.get_width() and b.get_pixel(1, a.get_height() / 2).is_equal_approx(a.get_pixel(a.get_width() - 2, a.get_height() / 2)), "mirrored picture is flipped left to right")
	# roof and hood found on every car: hood ahead of the roof (cars face -z) and lower
	var bad_shape := []
	for car in cars:
		var m: Node3D = (load("res://assets/cars/" + car.file) as PackedScene).instantiate()
		get_root().add_child(m)
		var box := CarDecals.body_aabb(m)
		var sh := CarDecals.shape(m, box)
		var okk: bool = sh.hood.z < sh.roof.z and sh.hood.y <= sh.roof.y + 0.01 and sh.roof.y > box.position.y + box.size.y * 0.5
		if not okk:
			bad_shape.append("%s hood z%.2f y%.2f roof z%.2f y%.2f" % [car.id, sh.hood.z, sh.hood.y, sh.roof.z, sh.roof.y])
		m.queue_free()
	for l in bad_shape.slice(0, 10):
		print("  ", l)
	ok(bad_shape.size() == 0, "roof and hood found on all %d cars (%d odd)" % [cars.size(), bad_shape.size()])
	print("DECAL TESTS OK" if fails == 0 else "DECAL TESTS FAILED %d" % fails)
	quit()
