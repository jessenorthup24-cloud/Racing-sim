extends SceneTree
## Dev check for rims (update 89): renders a car from both sides with a rim fitted, to /tmp/rimcheck_*.png.
## APEX_CAR=<car id> APEX_RIM=<donor id> xvfb-run godot --path . --rendering-driver vulkan -s tools/rim_check.gd
const CarRims = preload("res://scripts/car_rims.gd")
const CarPaint = preload("res://scripts/car_paint.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cars := {}
	for c in JSON.parse_string(FileAccess.open("res://data/cars.json", FileAccess.READ).get_as_text()):
		cars[str(c.id)] = c
	var own: Dictionary = cars[OS.get_environment("APEX_CAR")]
	var rim := OS.get_environment("APEX_RIM")
	var vp := SubViewport.new()
	vp.size = Vector2i(800, 450)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.3, 0.32, 0.36)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.8, 0.85)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	vp.add_child(sun)
	sun.look_at_from_position(Vector3(3, 5, 2), Vector3.ZERO, Vector3.UP)
	var inst: Node3D = (load("res://assets/cars/" + str(own.file)) as PackedScene).instantiate()
	vp.add_child(inst)
	CarPaint.apply(inst)
	if rim != "":
		CarRims.apply_static(inst, own, cars[rim])
	var cam := Camera3D.new()
	vp.add_child(cam)
	var n := 0
	for p in [Vector3(-2.2, 0.5, 0), Vector3(2.2, 0.5, 0), Vector3(-1.6, 0.5, -1.6), Vector3(1.6, 0.5, 1.6)]:
		cam.look_at_from_position(p, Vector3(0, 0.5, 0), Vector3.UP)
		for i in 4:
			await process_frame
		vp.get_texture().get_image().save_png("/tmp/rimcheck_%d.png" % n)
		n += 1
	quit()
