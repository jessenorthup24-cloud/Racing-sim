extends SceneTree
## Night renders of cars' lamps: headlights (front), brake lights (rear) and reversing lights,
## as contact sheets in /tmp/lamps_front.png, /tmp/lamps_brake.png and /tmp/lamps_reverse.png.
##   CARS=Car_001,Car_002 xvfb-run -a godot --rendering-driver opengl3 --path . -s tools/lamp_shot.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
var cars := []
func _init() -> void:
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CARS").split(",")
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = Vector3(400, 1, 400)
	cs.shape = b; cs.position = Vector3(0, -0.5, 0); ground.add_child(cs)
	var gm := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(400, 400); gm.mesh = pm
	ground.add_child(gm); root.add_child(ground)
	var we := WorldEnvironment.new(); var env := Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.02, 0.02, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.25, 0.25, 0.3); env.ambient_light_energy = 0.6
	env.glow_enabled = true
	we.environment = env; root.add_child(we)
	var k := 0
	for c in all:
		if not (c.id in want): continue
		var car = CarScript.new()
		car.setup(Perf.build(c), load("res://assets/cars/" + c.file))
		root.add_child(car)
		car.position = Vector3(k * 8.0, 0.3, 0)
		car.steer_assist = false
		car.set_night(true)
		cars.append(car)
		k += 1
	_run.call_deferred()

func _shot(name: String, front: bool) -> void:
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	var imgs := []
	for car in cars:
		var p: Vector3 = car.global_position
		cam.position = p + (Vector3(1.6, 1.1, -4.0) if front else Vector3(-1.6, 1.2, 4.0))
		cam.look_at(p + Vector3(0, 0.5, 0), Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var im := root.get_texture().get_image()
		im.resize(400, 300)
		imgs.append(im)
	var cols := 3
	var sheet := Image.create(400 * cols, 300 * ceili(imgs.size() / float(cols)), false, imgs[0].get_format())
	for i in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, 400, 300), Vector2i((i % cols) * 400, (i / cols) * 300))
	sheet.save_png("/tmp/lamps_%s.png" % name)
	cam.queue_free()

func _run() -> void:
	for car in cars:
		car.in_steer = 1.0; car.in_brake = 1.0
	for i in 60: await physics_frame
	await _shot("front", true)
	for car in cars:
		car.in_steer = 0.0
	await _shot("brake", false)
	for car in cars:
		car.in_brake = 0.0; car.gear = -1
	for i in 10: await physics_frame
	await _shot("reverse", false)
	quit()
