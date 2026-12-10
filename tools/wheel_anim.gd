extends SceneTree
# Side-on frames of a car's front wheel while it drives and steers, to see how the wheel moves.
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var cam: Camera3D

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var base: Dictionary = cars[0]
	for c in cars:
		if c.id == OS.get_environment("CAR"):
			base = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(4000, 1, 4000)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	pm.subdivide_depth = 400
	pm.subdivide_width = 400
	var mat := StandardMaterial3D.new()
	var tex := NoiseTexture2D.new()
	tex.noise = FastNoiseLite.new()
	tex.noise.frequency = 0.2
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(400, 400, 1)
	gm.mesh = pm
	gm.material_override = mat
	ground.add_child(gm)
	root.add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(0.5, 0.6, 0.7)
	we.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(we)
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.position = Vector3(0, 0.3, 0)
	cam = Camera3D.new()
	cam.fov = 40
	car.add_child(cam)
	var wl: Vector3 = car.wheels[0].pos
	cam.position = wl + Vector3(-2.4, 0.5, -0.8)
	cam.look_at_from_position(cam.position, wl, Vector3.UP)
	cam.current = true
	_run.call_deferred()

func _run() -> void:
	car.in_throttle = 0.6
	var mode := OS.get_environment("MODE")
	for i in 360:
		await physics_frame
	var n := 0
	for f in 48:
		var t := f / 60.0
		if mode == "steer":
			car.in_steer = sin(t * 6.0)
		if f == 0:
			cam.look_at(car.to_global(car.wheels[0].pos), car.global_transform.basis.y)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/wa/f_%02d.png" % n)
		var w0 = car.wheels[0]
		print("f ", n, " steer ", snappedf(rad_to_deg(w0.steer), 0.01), " pivrot ", w0.pivot.rotation, " spin ", snappedf(fposmod(w0.spin, TAU), 0.01), " mesh basis x ", w0.mesh.transform.basis.x)
		n += 1
	print("speed ", car.speed, " omega ", car.wheels[0].omega, " steer ", car.wheels[0].steer)
	quit()
