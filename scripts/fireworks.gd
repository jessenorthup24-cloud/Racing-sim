extends Node3D
## Win celebration (build 38): three confetti cannons on each side of the road just past the
## finish line, fired in pairs one after another, each pair followed by a burst up in the sky.

const PAIRS := 3
const GAP := 0.32           # seconds between pairs
const COLORS := [Color(1.0, 0.82, 0.2), Color(1.0, 0.25, 0.35), Color(0.2, 0.75, 1.0),
	Color(0.35, 1.0, 0.45), Color(0.85, 0.4, 1.0), Color(1.0, 1.0, 1.0)]

var _queue := []            # [time, node, kind]
var _t := 0.0
var _life := 7.0


## Place the cannons along the track ahead of `car`, spaced so the car reaches each pair just
## after it fires. `quality` 0 halves the particle counts.
func setup(track, car: Node3D, quality: int, silent := false) -> void:
	var v: float = maxf(car.linear_velocity.length() if "linear_velocity" in car else 30.0, 12.0)
	var i0: int = track.nearest(car.global_position)
	var n: int = track.pts.size()
	var scale_q := 1.0 if quality >= 1 else 0.5
	var audio := preload("res://scripts/car_audio.gd")
	for k in PAIRS:
		var ahead := clampf(v * (k * GAP + 0.45), 10.0, 70.0)
		var idx := (i0 + int(round(ahead / track.step))) % n
		var p: Vector3 = track.pts[idx]
		var f: Vector3 = track.fwd[idx]
		var r: Vector3 = track.right[idx]
		for side in [-1.0, 1.0]:
			var wall: float = track.wall_r[idx] if side > 0.0 else track.wall_l[idx]
			var off: float = minf(float(track.half[idx]) + 1.2, wall - 0.6) if wall > 0.0 else float(track.half[idx]) + 1.2
			var base: Vector3 = p + r * side * off
			var c: Node3D = _cannon(base, r * -side, f, scale_q)
			_queue.append([k * GAP, c, "fire"])
			_queue.append([k * GAP, c, "flash"])
			_queue.append([k * GAP + 0.55, c, "burst"])
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and not silent:
		for k in PAIRS:
			get_tree().create_timer(k * GAP).timeout.connect(func(): sfx.ui("racing", "firework_launch", -6.0, 0.95 + 0.08 * k))
		get_tree().create_timer(0.8).timeout.connect(func(): sfx.ui("racing", "firework_crackle", -5.0))
		get_tree().create_timer(1.3).timeout.connect(func(): sfx.ui("racing", "firework_crackle", -8.0, 1.12))


func _process(delta: float) -> void:
	_t += delta
	for q in _queue.duplicate():
		if _t >= q[0]:
			_queue.erase(q)
			var node: Node3D = q[1]
			var ps: GPUParticles3D = node.get_meta(q[2])
			ps.restart()
			ps.emitting = true
	_life -= delta
	if _life <= 0.0:
		queue_free()


func _cannon(base: Vector3, inward: Vector3, f: Vector3, sq: float) -> Node3D:
	var c := Node3D.new()
	add_child(c)
	c.global_position = base
	# a short dark tube tipped a little toward the road
	var tube := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.16
	cm.bottom_radius = 0.2
	cm.height = 0.9
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(0.08, 0.08, 0.1)
	mm.metallic = 0.6
	mm.roughness = 0.4
	cm.material = mm
	tube.mesh = cm
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var up := (Vector3.UP + inward * 0.18).normalized()
	tube.basis = Basis(Quaternion(Vector3.UP, up))
	tube.position = up * 0.45
	c.add_child(tube)
	var tip := up * 0.95
	# confetti: paper squares shot straight up, tumbling and drifting down
	var cf := _particles(int(280 * sq), 3.8)
	cf.position = tip
	var pm := ParticleProcessMaterial.new()
	pm.direction = up
	pm.spread = 12.0
	pm.initial_velocity_min = 18.0
	pm.initial_velocity_max = 30.0
	pm.gravity = Vector3(0, -6.0, 0)
	pm.damping_min = 5.0
	pm.damping_max = 9.0
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -540.0
	pm.angular_velocity_max = 540.0
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	pm.turbulence_enabled = false
	pm.color_initial_ramp = _ramp_multi()
	pm.color_ramp = _fade([0.0, 0.8, 1.0])
	cf.process_material = pm
	cf.draw_pass_1 = _quad(Vector2(0.26, 0.17), 1.15, true)
	c.add_child(cf)
	c.set_meta("fire", cf)
	var fl := _particles(int(70 * sq), 0.9)
	fl.position = tip
	var fm := ParticleProcessMaterial.new()
	fm.direction = up
	fm.spread = 6.0
	fm.initial_velocity_min = 20.0
	fm.initial_velocity_max = 34.0
	fm.gravity = Vector3(0, -9.0, 0)
	fm.damping_min = 6.0
	fm.damping_max = 9.0
	fm.particle_flag_align_y = true
	fm.color_ramp = _ramp([Color(2.8, 2.6, 2.0, 1.0), Color(2.4, 1.6, 0.6, 1.0), Color(1.0, 0.5, 0.1, 0.0)])
	fl.process_material = fm
	fl.draw_pass_1 = _quad(Vector2(0.08, 0.9), 1.0, false)
	c.add_child(fl)
	c.set_meta("flash", fl)
	# burst: a ring of bright sparks high above the cannon
	var b := _particles(int(110 * sq), 1.8)
	b.position = tip + up * 7.5 + f * 12.0
	var bm := ParticleProcessMaterial.new()
	bm.direction = Vector3.UP
	bm.spread = 180.0
	bm.initial_velocity_min = 9.0
	bm.initial_velocity_max = 12.0
	bm.gravity = Vector3(0, -4.0, 0)
	bm.damping_min = 3.0
	bm.damping_max = 4.0
	bm.particle_flag_align_y = true
	var col: Color = COLORS[randi() % 5]
	bm.color_ramp = _ramp([Color(2.6, 2.5, 2.2, 1.0), col * 2.2, Color(col, 0.0)])
	b.process_material = bm
	b.draw_pass_1 = _quad(Vector2(0.12, 0.8), 1.0, false)
	c.add_child(b)
	c.set_meta("burst", b)
	return c


func _particles(amount: int, life: float) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.amount = maxi(amount, 8)
	ps.lifetime = life
	ps.one_shot = true
	ps.explosiveness = 0.88
	ps.emitting = false
	ps.local_coords = false
	ps.visibility_aabb = AABB(Vector3(-30, -5, -30), Vector3(60, 45, 60))
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ps


func _quad(size: Vector2, energy: float, bill: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = size
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if bill:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(energy, energy, energy)
	q.material = m
	return q


func _ramp(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


func _ramp_multi() -> GradientTexture1D:
	# hard steps so each piece of paper gets one clean colour
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in COLORS.size():
		offs.append(float(i) / COLORS.size())
		cols.append(COLORS[i] * 1.25)
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


func _fade(offs: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offs)
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t
