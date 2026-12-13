extends RefCounted
## Per-car and race-wide visual effects: soft contact shadows, wall sparks, headlight beams at
## night, wheel spray and falling rain in the wet, plus the slipstream between cars.

const BEAM := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.94, 0.8);
uniform float energy = 0.055;
void fragment() {
	float along = 1.0 - UV.y;
	float edge = abs(dot(NORMAL, VIEW));
	ALBEDO = col * energy * pow(along, 2.2) * edge * edge;
}
"""

static var _shadow_tex: Texture2D
static var _dot_tex: Texture2D
static var _beam_mat: ShaderMaterial


static func shadow_texture() -> Texture2D:
	if _shadow_tex == null:
		# soft rounded rectangle, darkest under the middle of the car
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var u := absf((x + 0.5) / n * 2.0 - 1.0)
				var v := absf((y + 0.5) / n * 2.0 - 1.0)
				var d := Vector2(maxf(u - 0.55, 0.0) / 0.45, maxf(v - 0.62, 0.0) / 0.38).length()
				var a := clampf(1.0 - d, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
				img.set_pixel(x, y, Color(0, 0, 0, a * 0.82))
		img.generate_mipmaps()
		_shadow_tex = ImageTexture.create_from_image(img)
	return _shadow_tex


static func dot_texture() -> Texture2D:
	if _dot_tex == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
				var a := clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a * a))
		_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex


static func _ramp(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.set_color(0, cols[0])
	g.set_color(1, cols[cols.size() - 1])
	for i in range(1, cols.size() - 1):
		g.add_point(float(i) / (cols.size() - 1), cols[i])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


## Everything a car carries: shadow, sparks, beams (night), spray (wet).
static func add_car_fx(c, night: bool, wet: bool, quality: int) -> void:
	var d: Dictionary = c.spec.dims
	# contact shadow
	var dc := Decal.new()
	dc.texture_albedo = shadow_texture()
	dc.size = Vector3(d.width * 1.08, 1.4, d.length * 1.04)
	dc.position = Vector3(0, 0.45, -(d.front + d.rear) * 0.5)
	dc.upper_fade = 0.15
	dc.lower_fade = 0.6
	dc.cull_mask = 1
	dc.modulate = Color(1, 1, 1, 0.9 if not wet else 0.6)
	c.add_child(dc)
	# sparks
	var sp := GPUParticles3D.new()
	sp.amount = 48 if quality >= 1 else 24
	sp.lifetime = 0.45
	sp.emitting = false
	sp.local_coords = false
	sp.explosiveness = 0.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.6, 0)
	pm.spread = 75.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 9.0
	pm.gravity = Vector3(0, -12.0, 0)
	pm.particle_flag_align_y = true
	pm.color_ramp = _ramp([Color(1.0, 0.95, 0.7, 1.0), Color(1.0, 0.6, 0.15, 1.0), Color(0.9, 0.25, 0.05, 0.0)])
	sp.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.22)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(3.0, 2.2, 1.2)
	q.material = m
	sp.draw_pass_1 = q
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.top_level = true
	c.add_child(sp)
	c.set_meta("sparks", sp)
	# headlight beams through the night air
	if night:
		if _beam_mat == null:
			_beam_mat = ShaderMaterial.new()
			_beam_mat.shader = Shader.new()
			_beam_mat.shader.code = BEAM
		# each beam starts at its headlamp (build 18: they used to start well above the lamps)
		var tips := []
		if c.lamps and c.lamps.head_pts.size() == 2:
			tips = c.lamps.head_points(c)
		else:
			for side in [-1.0, 1.0]:
				tips.append(Vector3(side * d.width * 0.3, 0.65, -d.front))
		for tip in tips:
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.08
			cm.bottom_radius = 2.4
			cm.height = 16.0
			cm.radial_segments = 12
			cm.rings = 1
			cm.cap_top = false
			cm.cap_bottom = false
			cone.mesh = cm
			cone.material_override = _beam_mat
			cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# narrow end at the lamp, opening forward and slightly down
			cone.rotation_degrees = Vector3(90.0 - 4.0, 0, 0)
			# the narrow end (the cylinder's top) sits just ahead of the lamp
			var up_axis: Vector3 = cone.basis.y
			cone.position = (tip as Vector3) + Vector3(0, 0, -0.05) - up_axis * (cm.height * 0.5)
			c.add_child(cone)
	# spray off the tyres in the wet
	if wet:
		var w := GPUParticles3D.new()
		w.amount = 60 if quality >= 1 else 30
		w.lifetime = 0.9
		w.emitting = false
		w.local_coords = false
		var wp := ParticleProcessMaterial.new()
		wp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		wp.emission_box_extents = Vector3(d.width * 0.42, 0.1, 0.3)
		wp.direction = Vector3(0, 0.5, 1.0)
		wp.spread = 25.0
		wp.initial_velocity_min = 2.0
		wp.initial_velocity_max = 5.0
		wp.gravity = Vector3(0, -2.0, 0)
		wp.scale_min = 1.2
		wp.scale_max = 2.8
		var sc := CurveTexture.new()
		var cv := Curve.new()
		cv.add_point(Vector2(0, 0.35))
		cv.add_point(Vector2(1, 1.0))
		sc.curve = cv
		wp.scale_curve = sc
		wp.color_ramp = _ramp([Color(0.82, 0.86, 0.9, 0.0), Color(0.82, 0.86, 0.9, 0.22), Color(0.82, 0.86, 0.9, 0.0)])
		w.process_material = wp
		var wq := QuadMesh.new()
		wq.size = Vector2(1, 1)
		var wm := StandardMaterial3D.new()
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		wm.vertex_color_use_as_albedo = true
		wm.albedo_texture = dot_texture()
		wq.material = wm
		w.draw_pass_1 = wq
		w.position = Vector3(0, 0.25, c.wheels[2].pos.z + 0.4)
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.add_child(w)
		c.set_meta("spray", w)


static func update_car_fx(c, cam: Node3D = null) -> void:
	var sp: GPUParticles3D = c.get_meta("sparks") if c.has_meta("sparks") else null
	if sp:
		var on: bool = c.scrape_t > 0.0
		if on:
			sp.global_position = c.scrape_point
			var pm: ParticleProcessMaterial = sp.process_material
			var back: Vector3 = -c.linear_velocity.normalized()
			pm.direction = (back + Vector3.UP * 0.5).normalized()
			pm.initial_velocity_max = clampf(c.scrape_v * 0.35, 4.0, 14.0)
		if sp.emitting != on:
			sp.emitting = on
	var w: GPUParticles3D = c.get_meta("spray") if c.has_meta("spray") else null
	if w:
		# spray only near the camera (build 109): past 70 m it's a few grey pixels in the rain haze,
		# and every emitter that runs costs the phone a little each frame
		var near: bool = cam == null or c.global_position.distance_squared_to(cam.global_position) < 70.0 * 70.0
		var want: bool = c.speed > 11.0 and c.grounded >= 2 and near
		if w.emitting != want:
			w.emitting = want
		if want:
			var r := snappedf(clampf((c.speed - 8.0) / 40.0, 0.15, 1.0), 0.05)
			if r != w.amount_ratio:
				w.amount_ratio = r


## Rain that follows the camera: streaks fall through a box around the view, leaning back with speed.
static func make_rain(parent: Node, quality: int) -> GPUParticles3D:
	var r := GPUParticles3D.new()
	r.amount = [500, 1000, 1300][clampi(quality, 0, 2)]
	r.lifetime = 0.9
	r.local_coords = true
	r.preprocess = 1.0
	r.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 1.0, 16)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 3.0
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 20.0
	pm.gravity = Vector3(0, -6.0, 0)
	pm.particle_flag_align_y = true
	r.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.78, 0.82, 0.9, 0.32)
	q.material = m
	r.draw_pass_1 = q
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(r)
	return r


static func update_rain(r: GPUParticles3D, cam: Camera3D, car) -> void:
	if r == null or cam == null:
		return
	var f := -cam.global_transform.basis.z
	f.y = 0.0
	r.global_position = cam.global_position + f.normalized() * 8.0 + Vector3.UP * 9.0
	var pm: ParticleProcessMaterial = r.process_material
	var v: Vector3 = car.linear_velocity if car else Vector3.ZERO
	# in the emitter's frame the drops sweep back past a moving camera
	pm.gravity = Vector3(-v.x * 1.2, -6.0, -v.z * 1.2)


## Rain on the car and the road: a looping bed of soft noise with scattered drops, made here
## because the sound pack has no rain.
static func make_rain_audio(parent: Node) -> AudioStreamPlayer:
	var rate := 22050
	var n := rate * 3
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	var lp2 := 0.0
	var drop := 0.0
	for i in n:
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.45
		lp2 += (w - lp2) * 0.06
		if rng.randf() < 0.0012:
			drop = rng.randf_range(0.3, 0.8)
		drop *= 0.93
		var v := lp * 0.55 + lp2 * 0.6 + w * drop * 0.5
		# fade the ends into each other so the loop has no click
		var edge := minf(float(i) / 600.0, float(n - i) / 600.0)
		v *= clampf(0.85 + 0.15 * edge, 0.0, 1.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = data
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = n
	var p := AudioStreamPlayer.new()
	p.stream = st
	p.volume_db = -15.0
	parent.add_child(p)
	p.play()
	return p


## Slipstream: each car gets a 0..1 share from the closest car directly ahead of it.
static func update_draft(cars: Array, dt: float) -> void:
	for c in cars:
		var best := 0.0
		var fwd: Vector3 = -c.global_transform.basis.z
		var p: Vector3 = c.global_position
		if c.speed > 14.0:
			for o in cars:
				if o == c:
					continue
				var rel: Vector3 = o.global_position - p
				var along := rel.dot(fwd)
				if along < 3.0 or along > 30.0:
					continue
				var side := (rel - fwd * along).length()
				var cone := 1.1 + along * 0.035
				if side > cone:
					continue
				var s := clampf(1.0 - (along - 4.0) / 26.0, 0.0, 1.0) * clampf(1.0 - side / cone, 0.0, 1.0) * clampf(o.speed / 25.0, 0.0, 1.0)
				best = maxf(best, s)
		c.draft = move_toward(c.draft, best, dt * 2.5)
