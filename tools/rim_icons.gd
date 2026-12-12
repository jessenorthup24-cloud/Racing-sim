extends SceneTree
## Renders the rim shop's icons (update 89) into one atlas, assets/ui/rims_atlas.png:
## each rim in data/rims.json, face on from outside, in list order, ICON px square, COLS a row.
## Run with a renderer: xvfb-run godot --path . --rendering-driver vulkan --rendering-method mobile -s tools/rim_icons.gd

const CarRims = preload("res://scripts/car_rims.gd")
const ICON := 96
const COLS := 16


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cars := {}
	var f := FileAccess.open("res://data/cars.json", FileAccess.READ)
	for c in JSON.parse_string(f.get_as_text()):
		cars[str(c.id)] = c
	var rims: Array = CarRims.all()
	var vp := SubViewport.new()
	vp.size = Vector2i(ICON * 2, ICON * 2)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.25
	cam.position = Vector3(-4, 0, 0)
	vp.add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	vp.add_child(sun)
	sun.look_at_from_position(Vector3(-3, 3, -2), Vector3.ZERO, Vector3.UP)
	var mi := MeshInstance3D.new()
	vp.add_child(mi)
	var rows := int(ceil(rims.size() / float(COLS)))
	var atlas := Image.create(ICON * COLS, ICON * rows, false, Image.FORMAT_RGBA8)
	var n := 0
	for r in rims:
		var donor: Dictionary = cars[str(r.car)]
		var dw: Dictionary = CarRims._donor(donor)
		CarRims._wheels.clear()
		if not dw.has("Wheel_FL"):
			n += 1
			continue
		var w: Dictionary = dw.Wheel_FL
		mi.mesh = w.mesh
		for i in w.mesh.get_surface_count():
			mi.set_surface_override_material(i, w.mats[i])
		# radius 1, hub on the origin, axle along x, the rim's face towards the camera
		var unit := {"wheels": {"Wheel_FL": [0, 0, 0, 1.0, float(donor.wheels.Wheel_FL[4]) / float(donor.wheels.Wheel_FL[3])]}}
		var fit: Array = CarRims.fit(donor, "Wheel_FL", unit, w.basis)
		var b: Basis = fit[0]
		mi.transform = Transform3D(b, -(b * Vector3(fit[1])))
		await process_frame
		await process_frame
		await process_frame
		var img := vp.get_texture().get_image()
		img.resize(ICON, ICON, Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RGBA8)
		atlas.blit_rect(img, Rect2i(0, 0, ICON, ICON), Vector2i((n % COLS) * ICON, (n / COLS) * ICON))
		n += 1
	atlas.save_png("res://assets/ui/rims_atlas.png")
	print("RIM ICONS ", n, " rows ", rows)
	quit()
