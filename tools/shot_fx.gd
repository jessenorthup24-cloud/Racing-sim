extends SceneTree
## Renders toon tyre smoke, sparks and an impact flash to /tmp/fx_*.png (needs a GPU driver).
const StyleFx = preload("res://scripts/style_fx.gd")
const RaceFx = preload("res://scripts/race_fx.gd")
var frame := 0
var smoke: GPUParticles3D
var sp: GPUParticles3D
var holder: Node3D

func _init() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.45, 0.6)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	fl.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.18, 0.18, 0.19)
	fl.material_override = m
	root.add_child(fl)
	holder = Node3D.new()
	root.add_child(holder)
	# smoke as the race makes it
	smoke = GPUParticles3D.new()
	smoke.amount = 24
	smoke.lifetime = 1.4
	smoke.local_coords = false
	var spm := ParticleProcessMaterial.new()
	spm.direction = Vector3(0, 1, 0)
	spm.spread = 40.0
	spm.initial_velocity_min = 0.5
	spm.initial_velocity_max = 2.0
	spm.gravity = Vector3(0, 0.6, 0)
	smoke.process_material = spm
	var q := QuadMesh.new()
	var sm := StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.vertex_color_use_as_albedo = true
	# the race's cloud-shaped puffs (build 16): four shapes in a 2x2 sheet, one at random each
	sm.albedo_texture = load("res://scripts/race.gd").smoke_texture()
	sm.particles_anim_h_frames = 2
	sm.particles_anim_v_frames = 2
	spm.anim_offset_max = 1.0
	spm.angle_min = -180.0
	spm.angle_max = 180.0
	q.size = Vector2(1.4, 1.4)
	q.material = sm
	smoke.draw_pass_1 = q
	smoke.position = Vector3(-1.5, 0.3, 0)
	holder.add_child(smoke)
	smoke.emitting = true
	# sparks
	sp = GPUParticles3D.new()
	sp.amount = 48
	sp.lifetime = 0.45
	sp.local_coords = false
	var ppm := ParticleProcessMaterial.new()
	ppm.direction = Vector3(-1, 0.6, 0)
	ppm.spread = 60.0
	ppm.initial_velocity_min = 3.0
	ppm.initial_velocity_max = 9.0
	ppm.gravity = Vector3(0, -12, 0)
	ppm.particle_flag_align_y = true
	sp.process_material = ppm
	var sq := QuadMesh.new()
	var sqm := StandardMaterial3D.new()
	sqm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sqm.vertex_color_use_as_albedo = true
	sqm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sqm.cull_mode = BaseMaterial3D.CULL_DISABLED
	sq.material = sqm
	sp.draw_pass_1 = sq
	sp.top_level = true
	holder.add_child(sp)
	StyleFx.toon_sparks(holder, sp)
	sp.global_position = Vector3(2.0, 0.4, 0)
	sp.emitting = true
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.6, 6.5)
	root.add_child(cam)
	cam.look_at(Vector3(0, 0.6, 0))
	cam.make_current()
	process_frame.connect(_tick)

func _tick() -> void:
	frame += 1
	if frame == 40:
		StyleFx.flash(holder, Vector3(2.0, 0.5, 0))
	if frame in [42, 70]:
		root.get_viewport().get_texture().get_image().save_png("/tmp/fx_%d.png" % frame)
	if frame > 72:
		quit()
