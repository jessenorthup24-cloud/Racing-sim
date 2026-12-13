extends SceneTree
## Photo mode wheel blur check (polish pass 2): puts each car on a floor, spins its wheels, turns
## the photo mode blur discs on and renders it from the front three quarters, the side and the
## rear three quarters to /tmp/wblur/<car>_<n>.png. APEX_CARS=id[:rim],id... (default: a spread
## of cars), APEX_KMH speed for the disc strength (default 120).
## xvfb-run godot --path . --rendering-driver vulkan --resolution 960x540 -s tools/wheel_blur_shot.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
const PhotoFx = preload("res://scripts/photo_fx.gd")

var cars := {}


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		cars[str(c.id)] = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(200, 1, 200)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	gm.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.2, 0.2, 0.22)
	gm.material_override = fm
	ground.add_child(gm)
	root.add_child(ground)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.6, 0.68)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.75)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	root.add_child(sun)
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/wblur")
	var ids := OS.get_environment("APEX_CARS").split(",", false)
	var kmh := float(OS.get_environment("APEX_KMH")) if OS.get_environment("APEX_KMH") != "" else 120.0
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	cam.current = true
	for entry in ids:
		var parts := entry.split(":")
		var base: Dictionary = cars[parts[0]]
		var sp := Perf.build(base)
		if parts.size() > 1:
			sp.rim_spec = cars[parts[1]]
		var car = CarScript.new()
		car.setup(sp, load("res://assets/cars/" + base.file))
		root.add_child(car)
		car.position = Vector3(0, 0.4, 0)
		car.freeze = true
		for i in 6:
			await physics_frame
		for w in car.wheels:
			w.contact = true
			w.omega = kmh / 3.6 / w.radius
		await process_frame
		PhotoFx.wheel_blur(car, kmh / 3.6, true)
		var L: float = base.dims.length
		var views := [Vector3(-0.55, 0.12, -1.0), Vector3(-1.0, 0.05, 0.0), Vector3(-0.6, 0.15, 0.9), Vector3(1.0, 0.1, -0.5)]
		var n := 0
		for d in views:
			var tgt := car.to_global(Vector3(0, 0.55, -(base.dims.front - base.dims.rear) * 0.0))
			cam.global_position = tgt + d.normalized() * (L * 0.75 + 1.2)
			cam.look_at(tgt, Vector3.UP)
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/wblur/%s_%d.png" % [entry.replace(":", "-"), n])
			n += 1
		# close on the front left wheel, the one Jesse's photo showed
		for wi in [0, 2]:
			var wp: Vector3 = car.wheels[wi].pivot.global_position
			cam.global_position = wp + car.global_transform.basis * Vector3(-1.6, 0.25, -0.9)
			cam.look_at(wp, Vector3.UP)
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/wblur/%s_%d.png" % [entry.replace(":", "-"), n])
			n += 1
		print("WBLUR ", entry, " ", base.name)
		car.queue_free()
		await process_frame
	quit()
