extends SceneTree
# Top-down render of a car's front wheels at full right and full left lock.
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var car
var cam: Camera3D
var n := 0

func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var base: Dictionary = cars[0]
	for c in cars:
		if c.id == OS.get_environment("CAR"):
			base = c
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
	ground.add_child(gm)
	root.add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, 30, 0)
	root.add_child(sun)
	car = CarScript.new()
	car.setup(Perf.build(base), load("res://assets/cars/" + base.file))
	root.add_child(car)
	car.position = Vector3(0, 0.3, 0)
	car.steer_assist = false
	cam = Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(-2.2, 2.6, -6.5)
	cam.current = true
	_run.call_deferred()

func _run() -> void:
	var wp: Vector3 = car.to_global(car.wheels[0].pos)
	cam.position = wp + Vector3(-2.6, 1.3, -1.9)
	cam.look_at(wp, Vector3.UP)
	for st in [1.0, -1.0, 0.0]:
		car.in_steer = st
		car.in_brake = 1.0
		for i in 90:
			await physics_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/wheel_%d.png" % n)
		print("steer ", st, " FL ", snappedf(rad_to_deg(car.wheels[0].steer), 0.1), " FR ", snappedf(rad_to_deg(car.wheels[1].steer), 0.1))
		n += 1
	quit()
