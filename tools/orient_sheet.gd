extends SceneTree
## Front three-quarter renders of every car model, looking at the end the game treats as the
## nose (-Z), with a red arrow on the floor pointing that way. Sheets of 42 in /tmp/orient/.
##   xvfb-run -a godot --path . --rendering-driver vulkan --rendering-method mobile -s tools/orient_sheet.gd
var all: Array
func _init() -> void:
	all = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CARS")
	if want != "":
		all = all.filter(func(c): return c.id in want.split(","))
	var we := WorldEnvironment.new(); var env := Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.55, 0.6, 0.66)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(1, 1, 1); env.ambient_light_energy = 0.7
	we.environment = env; root.add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); root.add_child(sun)
	var gm := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(40, 40); gm.mesh = pm
	var g := StandardMaterial3D.new(); g.albedo_color = Color(0.3, 0.32, 0.35); gm.material_override = g
	root.add_child(gm)
	var ar := MeshInstance3D.new(); var bx := BoxMesh.new(); bx.size = Vector3(0.25, 0.02, 4.0); ar.mesh = bx
	var am := StandardMaterial3D.new(); am.albedo_color = Color(1, 0, 0); am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; ar.material_override = am
	ar.position = Vector3(3.2, 0.02, -1.0); root.add_child(ar)
	var tip := MeshInstance3D.new(); var pr := PrismMesh.new(); pr.size = Vector3(1.0, 1.2, 0.03); tip.mesh = pr
	tip.material_override = am; tip.rotation_degrees = Vector3(-90, 0, 0); tip.position = Vector3(3.2, 0.03, -3.4); root.add_child(tip)
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/orient")
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true; cam.fov = 34
	var zs := -1.0 if OS.get_environment("REAR") == "" else 1.0
	cam.position = Vector3(4.2, 1.7, 6.0 * zs); cam.look_at(Vector3(0.0, 0.55, 0.6 * zs), Vector3.UP)
	var font := ThemeDB.fallback_font
	var tiles := []
	for i in all.size():
		var c: Dictionary = all[i]
		var m: Node3D = load("res://assets/cars/" + c.file).instantiate()
		root.add_child(m)
		for f in 3: await RenderingServer.frame_post_draw
		var im := root.get_texture().get_image()
		if OS.get_environment("CARS") != "": im.save_png("/tmp/orient/big_%s.png" % c.id)
		im.resize(320, 200)
		tiles.append([im, "%d %s" % [i, c.id]])
		m.queue_free()
		if tiles.size() == 36 or i == all.size() - 1:
			var sheet := Image.create(320 * 6, 214 * 7, false, im.get_format())
			for t in tiles.size():
				sheet.blit_rect(tiles[t][0], Rect2i(0, 0, 320, 200), Vector2i((t % 6) * 320, (t / 6) * 214))
			sheet.save_png("/tmp/orient/sheet_%02d.png" % (i / 36))
			var names := []
			for t in tiles: names.append(t[1])
			print("SHEET %d: %s" % [i / 42, ", ".join(names)])
			tiles.clear()
	quit()
