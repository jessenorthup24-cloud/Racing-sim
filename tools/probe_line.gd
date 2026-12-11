extends SceneTree
## Prints the track around a stretch: curvature, racing line, road half width, walls and the AI
## speed profile for one car. TRACK=id CAR=id FROM=idx TO=idx (STEP=k).
func _init() -> void:
	var TD = load("res://scripts/track_data.gd")
	var t = TD.load_track(OS.get_environment("TRACK"))
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var spec: Dictionary = {}
	for c in cars:
		if c.id == OS.get_environment("CAR"):
			spec = c
	var ai = load("res://scripts/ai_driver.gd").new()
	var fake := {"spec": spec}
	ai.track = t
	ai.car = fake
	ai.skill = 0.95
	ai.build_profile()
	var a := int(OS.get_environment("FROM"))
	var b := int(OS.get_environment("TO"))
	var st := int(OS.get_environment("STEP")) if OS.get_environment("STEP") != "" else 2
	print("n ", t.n, " step ", t.step)
	for i in range(a, b, st):
		var j: int = t.idx(i)
		print("%4d curv %+.4f line %+5.1f half %4.1f wl %5.1f wr %5.1f prof %5.1f km/h" % [j, t.curv[j], t.line[j], t.half[j], t.wall_l[j], t.wall_r[j], ai.profile[j] * 3.6])
	quit()
