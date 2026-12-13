extends SceneTree
## Cockpit check (update 106): sits each car on a strip of road with a few blocks ahead, turns the
## cockpit on and renders the driver's view, a wider look across the cabin from the passenger
## seat, and the outside (the body must be whole there) to /tmp/cpshot/<car>_<view>.png.
## APEX_CARS=id,id (default: one of each kind), APEX_NIGHT=1 for night, APEX_RAIN=1 for rain,
## APEX_STEER=-1..1 to turn the wheel, APEX_DMG=0..1 body damage.
## xvfb-run godot --path . --rendering-driver vulkan --resolution 1280x720 -s tools/cockpit_shot.gd
const CarScript = preload("res://scripts/car.gd")
const Perf = preload("res://scripts/perf.gd")
const Cockpit = preload("res://scripts/cockpit.gd")
const DEFAULT := ["Car_101", "RaceCar_035", "Car_035", "Car_067", "Car_255", "Car_143"]

var cars := {}
var night := OS.get_environment("APEX_NIGHT") == "1"
var env: Environment
var sun: DirectionalLight3D


func _init() -> void:
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		cars[str(c.id)] = c
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(400, 1, 400)
	cs.shape = b
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	root.add_child(ground)
	_mesh(ground, Vector3(400, 0.02, 400), Vector3(0, -0.01, 0), Color(0.32, 0.4, 0.28))
	_mesh(ground, Vector3(12, 0.02, 400), Vector3(0, 0.0, -150), Color(0.2, 0.2, 0.22))
	for i in 40:
		_mesh(ground, Vector3(0.2, 0.025, 3.0), Vector3(0, 0.0, -8.0 - i * 9.0), Color(0.9, 0.9, 0.9))
	for sd: float in [-1.0, 1.0]:
		_mesh(ground, Vector3(0.25, 0.025, 400), Vector3(sd * 5.6, 0.0, -150), Color(0.9, 0.9, 0.9))
		for i in 12:
			_mesh(ground, Vector3(3, 6 + (i % 4) * 3, 6), Vector3(sd * 14.0, 3 + (i % 4) * 1.5, -20.0 - i * 18.0), Color.from_hsv(fmod(i * 0.13, 1.0), 0.35, 0.8))
	# a car ahead and one behind
	for z: float in [-22.0, 14.0, 30.0]:
		_mesh(ground, Vector3(2.0, 1.2, 4.4), Vector3(2.8 if z < 0 else (-2.6 if z < 20 else 1.0), 0.7, z), Color(0.2, 0.35, 0.8) if z < 20 else Color(0.85, 0.2, 0.15))
		if z > 0:
			(ground.get_child(ground.get_child_count() - 1) as GeometryInstance3D).layers |= 1 << 14   # seen in the mirror
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.58, 0.72, 0.9) if not night else Color(0.02, 0.025, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.74) if not night else Color(0.1, 0.11, 0.16)
	env.ambient_light_energy = 1.0 if not night else 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 150, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.0 if not night else 0.05
	root.add_child(sun)
	_run.call_deferred()


func _mesh(p: Node, size: Vector3, at: Vector3, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	mi.material_override = m
	mi.position = at
	p.add_child(mi)


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/cpshot/%s.png" % name)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/cpshot")
	var ids: Array = Array(OS.get_environment("APEX_CARS").split(",", false))
	if ids.is_empty():
		ids = DEFAULT
	var steer := float(OS.get_environment("APEX_STEER")) if OS.get_environment("APEX_STEER") != "" else 0.0
	var tag := ("night" if night else "day") + ("_rain" if OS.get_environment("APEX_RAIN") == "1" else "")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	for id in ids:
		var base: Dictionary = cars[id]
		var sp := Perf.build(base)
		var car = CarScript.new()
		car.is_player = true
		car.setup(sp, load("res://assets/cars/" + base.file))
		root.add_child(car)
		car.position = Vector3(-2.6, 0.4, 0)
		car.freeze = true
		if night:
			car.set_night(true)
		for i in 6:
			await physics_frame
		var t0 := Time.get_ticks_msec()
		var k = Cockpit.make(car)
		var ms := Time.get_ticks_msec() - t0
		if k == null:
			print("COCKPIT none for ", id)
			car.queue_free()
			continue
		var tris := 0
		var surf := 0
		for mi in k.find_children("*", "MeshInstance3D", true, false):
			surf += mi.mesh.get_surface_count()
			for s in mi.mesh.get_surface_count():
				var a = mi.mesh.surface_get_arrays(s)
				var ix = a[Mesh.ARRAY_INDEX]
				tris += (ix.size() if ix != null and ix.size() > 0 else a[Mesh.ARRAY_VERTEX].size()) / 3
		print("COCKPIT %s %s kind %s trim %d: %d tris, %d surfaces, built in %d ms" % [id, base.name, k.st.kind, k.st.trim, tris, surf, ms])
		k.set_live(true)
		k.rain = 1.0 if OS.get_environment("APEX_RAIN") == "1" else 0.0
		if OS.get_environment("APEX_DMG") != "":
			car.damage.body = float(OS.get_environment("APEX_DMG"))
		var lock := deg_to_rad(float(sp.get("steer_lock", 32.0)))
		car.vis_steer = steer * lock
		car.rpm_needle = float(sp.redline) * 0.82
		car.speed_abs = 31.0
		car.gear = 3
		for i in 30:
			k.tick(1.0 / 30.0, [car])
			await process_frame
		cam.near = 0.03
		cam.fov = 56.0
		cam.global_transform = car.model.global_transform * k.eye_xf()
		await _shot("%s_%s_eye" % [id, tag])
		# across the cabin from behind the passenger's shoulder
		var e: Vector3 = k.eye
		cam.global_transform = car.model.global_transform * Transform3D(Basis(), Vector3(-e.x * 0.15, e.y + 0.06, e.z + 0.28))
		cam.look_at(car.model.to_global(Vector3(e.x * 0.6, e.y - 0.32, e.z - 0.75)), Vector3.UP)
		cam.fov = 70.0
		await _shot("%s_%s_cabin" % [id, tag])
		# the wheel and gauges close up
		cam.global_transform = car.model.global_transform * Transform3D(Basis(), e + Vector3(0.12, -0.1, -0.12))
		cam.look_at(car.model.to_global(k.W + Vector3(0, 0.05, -0.05)), Vector3.UP)
		cam.fov = 50.0
		await _shot("%s_%s_wheel" % [id, tag])
		k.set_live(false)
		cam.near = 0.05
		cam.fov = 40.0
		var L: float = base.dims.length
		var tgt: Vector3 = car.to_global(Vector3(0, 0.6, 0))
		cam.global_position = tgt + Vector3(-0.6, 0.25, -1.0).normalized() * (L * 0.75 + 1.4)
		cam.look_at(tgt, Vector3.UP)
		await _shot("%s_%s_out" % [id, tag])
		car.queue_free()
		await process_frame
	quit()
