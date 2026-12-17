extends SceneTree
# Renders studio thumbnails of every car: godot --path . -s res://tools/thumbs.gd
var vp: SubViewport
var cam: Camera3D
var holder: Node3D

func _init() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(480, 270)
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new(); we.environment = env; vp.add_child(we)
	var key := DirectionalLight3D.new(); key.rotation_degrees = Vector3(-38, -35, 0); key.light_energy = 1.3; vp.add_child(key)
	var rim := DirectionalLight3D.new(); rim.rotation_degrees = Vector3(-15, 150, 0); rim.light_energy = 0.7; rim.light_color = Color(0.8, 0.88, 1.0); vp.add_child(rim)
	cam = Camera3D.new(); cam.fov = 30; vp.add_child(cam)
	holder = Node3D.new(); vp.add_child(holder)
	_run.call_deferred()

func _aabb(n: Node, xf: Transform3D, acc: Array) -> void:
	if n is MeshInstance3D:
		var a: AABB = (xf * n.transform) * n.get_aabb()
		acc[0] = a if acc[0] == null else acc[0].merge(a)
	for c in n.get_children():
		if c is Node3D:
			_aabb(c, xf * (n as Node3D).transform if n is Node3D else xf, acc)

func _run() -> void:
	var out := ProjectSettings.globalize_path("res://assets/thumbs")
	DirAccess.make_dir_recursive_absolute(out)
	var only := OS.get_environment("THUMB_ONLY")
	# event prize cars (Dec 14) are .glb files under event/, named for their car id in cars.json
	var ev_ids := {}
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json")):
		if str(c.file).begins_with("event/"):
			ev_ids[str(c.file).get_file()] = str(c.id)
	for prefix in ["race", "road", "event", "offroad"]:
		var dir := "res://assets/cars/%s" % prefix
		for f in DirAccess.get_files_at(dir):
			if not (f.ends_with(".gltf") or f.ends_with(".glb") and ev_ids.has(f)):
				continue
			var id: String = ev_ids.get(f, f.get_basename())
			if only != "" and not id in only.split(","):
				continue
			var scn: PackedScene = load(dir + "/" + f)
			var inst := scn.instantiate()
			holder.add_child(inst)
			var acc := [null]
			_aabb(inst, Transform3D.IDENTITY, acc)
			var bb: AABB = acc[0]
			var c := bb.get_center()
			var r := bb.size.length() * 0.5
			var dirv := Vector3(-0.62, 0.3, -0.72).normalized()  # front-left 3/4 (car faces -Z)
			cam.position = c + dirv * (r / tan(deg_to_rad(cam.fov * 0.5)) * 0.74)
			cam.look_at(c + Vector3(0, -0.1, 0), Vector3.UP)
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			img.save_png(out + "/" + id + ".png")
			inst.queue_free()
			await process_frame
	print("THUMBS DONE")
	quit()
