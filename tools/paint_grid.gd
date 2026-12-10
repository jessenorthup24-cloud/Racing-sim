extends SceneTree
## Renders a row of cars resprayed red so the paint keys can be checked by eye.
## godot --path . -s res://tools/paint_grid.gd -- Car_001,Car_002,...

const CarPaint = preload("res://scripts/car_paint.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ids: PackedStringArray = OS.get_cmdline_user_args()[0].split(",")
	var hex: String = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "d81e2a"
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var by := {}
	for c in cars:
		by[c.id] = c
	var root := Node3D.new()
	get_root().add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.22, 0.26)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.75)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.3
	root.add_child(sun)
	var cols := 4
	for i in ids.size():
		var b: Dictionary = by[ids[i]]
		var inst: Node3D = load("res://assets/cars/" + b.file).instantiate()
		root.add_child(inst)
		CarPaint.apply(inst)
		CarPaint.repaint(inst, ids[i], {"c": hex, "f": "gloss"})
		inst.position = Vector3((i % cols) * 7.0, 0, (i / cols) * 7.0)
		inst.rotation_degrees.y = 60
	var cam := Camera3D.new()
	root.add_child(cam)
	await process_frame
	var rows := (ids.size() + cols - 1) / cols
	cam.position = Vector3((cols - 1) * 3.5, 9 + rows * 4.0, (rows - 1) * 3.5 + 16 + rows * 3.0)
	cam.look_at(Vector3((cols - 1) * 3.5, 0, (rows - 1) * 3.5), Vector3.UP)
	cam.fov = 45
	cam.make_current()
	for k in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("/tmp/paint_grid.png")
	quit()
