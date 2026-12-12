extends Node3D
## Life around the track (update 65): a TV helicopter that follows you over the circuit (from
## Jesse's aircraft pack), and on night variants fireworks over the city now and then, with a bigger volley over the line when you finish.
##
## Cheap for phones: the helicopter is one small model with no shadow, and the fireworks are a
## pool of three particle bursts reused over and over, with no lights. At night the helicopter
## carries one searchlight with no shadow (update 71).

const HELI := "res://assets/props/helicopter/helicopter.glb"
const ROTOR_SPEED := 13.0       # rad/s: quick enough to read as spinning, slow enough not to strobe
const TAIL_SPEED := 30.0
const BURST_N := [50, 90, 130]  # sparks per firework by Quality
const FW_COLOURS := [Color(1.0, 0.3, 0.3), Color(1.0, 0.8, 0.25), Color(0.3, 0.75, 1.0), Color(0.45, 1.0, 0.5),
		Color(0.9, 0.45, 1.0), Color(1.0, 0.55, 0.15), Color(1.0, 1.0, 1.0)]

var race
var b
var heli: Node3D
var rotor: Node3D
var tail: Node3D
var beacon: MeshInstance3D
# rotors spin about their own hubs (update 71, Jesse: the propeller was wobbly). The model's two
# rotor meshes came out of the pack tipped 25 degrees about x, so turning them about their node's
# up axis swung a tilted disc round. Each is levelled once and then spun about its true axis.
const ROTOR_TILT := -0.4366     # radians about x that level both rotor discs
const ROTOR_HUB := Vector3(0.009, 0.068, 0.033)   # blade centre in the rotor mesh
const TAIL_HUB := Vector3(0.003, 0.02, -0.02)
var _rotor_base: Transform3D
var _tail_base: Transform3D
var _rotor_a := 0.0
var _tail_a := 0.0
# night searchlight (update 71): one spot light with no shadow, plus a faint beam
var spot: SpotLight3D
var beam: MeshInstance3D
var _spot_aim := Vector3.ZERO
const SPOT_ANGLE := 11.0
var _heli_snd: AudioStreamPlayer3D
var _hvel := Vector3.ZERO
var _alt := 60.0
var _side := 1.0
var _side_t := 0.0
var _yaw := 0.0
var _bank := 0.0
var _t := 0.0
var fireworks_on := false
var _bursts: Array[GPUParticles3D] = []
var _next_burst := 0
var _fw_t := 4.0
var _volley := []               # [time, Vector3] queued shells
var _rng := RandomNumberGenerator.new()
var shells := 0                 # test stat


func setup(r) -> void:
	race = r
	b = r.builder
	_rng.randomize()
	var q: int = clampi(b.quality, 0, 2)
	_alt = 18.0
	_make_heli()
	fireworks_on = b.night
	if fireworks_on:
		for k in 3:
			_bursts.append(_make_burst(BURST_N[q]))


func _make_heli() -> void:
	if not ResourceLoader.exists(HELI):
		return
	var scn: PackedScene = load(HELI)
	heli = Node3D.new()
	add_child(heli)
	# the model's nose points down +x; turn it to face -z like everything else here
	var model: Node3D = scn.instantiate()
	model.rotation.y = PI * 0.5
	model.scale = Vector3.ONE * 1.5
	heli.add_child(model)
	rotor = model.find_child("rotor", true, false)
	tail = model.find_child("tail", true, false)
	if rotor:
		_rotor_base = rotor.transform
	if tail:
		_tail_base = tail.transform
	for m in heli.find_children("*", "GeometryInstance3D", true, false):
		(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(m as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# a red beacon on top, blinking, so it reads at night
	beacon = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	sm.radial_segments = 8
	sm.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(3.0, 0.2, 0.15)
	sm.material = mat
	beacon.mesh = sm
	beacon.position = Vector3(-0.8, 3.0, 0.0)
	beacon.scale = Vector3.ONE * 0.6
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(beacon)
	if b.night:
		_make_spot(clampi(b.quality, 0, 2))
	_heli_snd = AudioStreamPlayer3D.new()
	_heli_snd.stream = preload("res://scripts/car_audio.gd").stream("ambience", "helicopter_loop", true)
	_heli_snd.unit_size = 34.0
	_heli_snd.max_distance = 320.0
	_heli_snd.attenuation_filter_cutoff_hz = 3500.0
	_heli_snd.volume_db = _vol() - 4.0
	heli.add_child(_heli_snd)
	if _heli_snd.stream:
		_heli_snd.play()
	# start somewhere above the grid
	var p0: Vector3 = b.track.pts[0]
	heli.global_position = p0 + Vector3(-30, _alt, 20)


func _vol() -> float:
	var g = race.game
	return linear_to_db(maxf(0.01, float(g.setting("sfx")) if g and g.setting("sfx") != null else 0.9))


## Who the camera crew is following: you (whatever the camera is watching, in a replay).
func _subject() -> Node3D:
	var cam := get_viewport().get_camera_3d()
	if cam and "target" in cam and cam.target is RigidBody3D:
		return cam.target
	return race.player


func _process(dt: float) -> void:
	_t += dt
	if heli:
		_fly(dt)
	if fireworks_on:
		_fireworks(dt)


func _fly(dt: float) -> void:
	if rotor:
		_rotor_a = fmod(_rotor_a + ROTOR_SPEED * dt, TAU)
		rotor.transform = _rotor_base * _spin_about(ROTOR_HUB, Vector3.UP, _rotor_a)
	if tail:
		_tail_a = fmod(_tail_a + TAIL_SPEED * dt, TAU)
		tail.transform = _tail_base * _spin_about(TAIL_HUB, Vector3.BACK, _tail_a)
	if beacon:
		beacon.visible = fmod(_t, 1.2) < 0.15
	var s = _subject()
	if s == null:
		return
	var sv: Vector3 = s.linear_velocity if s is RigidBody3D else Vector3.ZERO
	# now and then the crew swaps sides of the road
	_side_t -= dt
	if _side_t <= 0.0:
		_side_t = _rng.randf_range(18.0, 35.0)
		_side = -_side if _rng.randf() < 0.5 else _side
	# hold station over the road a little ahead of them, where the camera behind you can see it
	# (over the road there are no buildings to fly into)
	var st: Dictionary = race.state.get(s, {})
	var tr = b.track
	var sd: float = float(st.get("s", 0.0)) + 80.0 + sv.length() * 0.6
	var i: int = tr.at_dist(fposmod(sd, tr.length))
	var target: Vector3 = tr.pts[i] + tr.right[i] * (5.0 * _side)
	target.y = tr.pts[i].y + _alt + 4.0 * sin(_t * 0.13)
	# a soft spring towards the shot, with a top speed a real helicopter could manage
	var to := target - heli.global_position
	var want := to * 1.3
	var vmax := 85.0
	if want.length() > vmax:
		want = want.normalized() * vmax
	var acc := (want - _hvel) * 1.6
	if acc.length() > 14.0:
		acc = acc.normalized() * 14.0
	_hvel += acc * dt
	heli.global_position += _hvel * dt
	# nose along the way it flies (or at the cars when hovering), banked into turns, tipped forward
	var flat := Vector3(_hvel.x, 0, _hvel.z)
	var look: Vector3 = flat if flat.length() > 6.0 else (s.global_position - heli.global_position)
	look.y = 0.0
	if look.length() > 0.1:
		var yaw := atan2(-look.x, -look.z)
		var dy := wrapf(yaw - _yaw, -PI, PI)
		_yaw += dy * (1.0 - exp(-dt * 1.5))
		var lat := acc.dot(Basis(Vector3.UP, _yaw).x)
		_bank = lerpf(_bank, clampf(-lat * 0.035, -0.4, 0.4), 1.0 - exp(-dt * 2.0))
	var pitch := -clampf(flat.length() / 85.0, 0.0, 1.0) * 0.22
	heli.global_transform.basis = Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, _bank)
	if spot:
		_sweep(dt, s, sv)
	if OS.get_environment("APEX_HELICAM") != "":
		_heli_cam()


## A level rotor disc turned by a about axis through its hub: level first, then spin.
func _spin_about(hub: Vector3, axis: Vector3, a: float) -> Transform3D:
	var level := Basis(Vector3.RIGHT, ROTOR_TILT)
	var h := level * hub
	return Transform3D(Basis.IDENTITY, h) * Transform3D(Basis(axis, a), Vector3.ZERO) * Transform3D(level, -h)


# ---- night searchlight ----

## The light hangs under the nose and sweeps the road round the car it follows, now and then
## settling on the car itself. No shadow, a short range and one light: cheap on High. The beam
## is an additive cone that fades along its length, so the light reads in the night air.
func _make_spot(_q: int) -> void:
	spot = SpotLight3D.new()
	spot.light_color = Color(1.0, 0.95, 0.85)
	spot.light_energy = 14.0
	spot.light_specular = 0.25
	spot.spot_angle = SPOT_ANGLE
	spot.spot_angle_attenuation = 0.6
	spot.spot_attenuation = 0.4
	spot.spot_range = 60.0
	spot.shadow_enabled = false
	spot.light_bake_mode = Light3D.BAKE_DISABLED
	add_child(spot)
	beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.006                                     # x length: about 0.2 m at the lamp
	cm.bottom_radius = tan(deg_to_rad(SPOT_ANGLE)) * 1.0   # scaled with the beam's length
	cm.height = 1.0
	cm.radial_segments = 12
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float strength = 0.3;
void fragment() {
	float along = UV.y;                     // 0 at the lamp, 1 at the ground
	float edge = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = vec3(1.0, 0.94, 0.82) * strength * (1.0 - along) * (1.0 - along) * edge;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	cm.material = mat
	beam.mesh = cm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(beam)


func _sweep(dt: float, s: Node3D, _sv: Vector3) -> void:
	# the crew scans the road under and just behind the helicopter, where the chase camera sees the
	# pool of light coming up; when the car is close it holds the car for a few seconds
	var ground: Vector3 = heli.global_position
	ground.y = s.global_position.y
	var to_car: Vector3 = s.global_position - ground
	var near := to_car.length() < 45.0
	var aim: Vector3 = ground + to_car.limit_length(18.0)
	var lock := near and fmod(_t, 16.0) > 11.0
	if lock:
		aim = s.global_position
	else:
		var r := 8.0 + 5.0 * sin(_t * 0.31)
		aim += Vector3(cos(_t * 0.9), 0.0, sin(_t * 0.67 + 0.8)) * r
	_spot_aim = aim if _spot_aim == Vector3.ZERO else _spot_aim.lerp(aim, 1.0 - exp(-dt * (3.0 if lock else 2.0)))
	var from: Vector3 = heli.global_transform * Vector3(0.0, 0.6, -2.2)   # under the nose
	var d := _spot_aim - from
	var len := d.length()
	if len < 1.0:
		return
	var dir := d / len
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	spot.global_transform = Transform3D(Basis.looking_at(dir, up), from)
	spot.spot_range = len + 14.0
	# the cylinder stands on y, lamp end at +y: lay it along the beam, scaled to the ground
	var side := dir.cross(up).normalized()
	var fwd := side.cross(dir)
	beam.global_transform = Transform3D(Basis(side * len, -dir * len, fwd * len), from + dir * len * 0.5)


# ---- fireworks (night variants) ----

func _fireworks(dt: float) -> void:
	_fw_t -= dt
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _fw_t <= 0.0 and race.phase in ["racing", "finished"]:
		_fw_t = _rng.randf_range(7.0, 15.0) if OS.get_environment("APEX_FWTEST") == "" else 1.5
		# one to three shells somewhere off to the side of where you're looking, over the city
		var f := -cam.global_transform.basis.z
		f.y = 0.0
		f = f.normalized()
		var r := f.cross(Vector3.UP)
		var centre := cam.global_position + f * _rng.randf_range(200.0, 320.0) + r * _rng.randf_range(-150.0, 150.0)
		for k in _rng.randi_range(1, 3):
			_volley.append([_t + k * _rng.randf_range(0.3, 0.8), centre + Vector3(_rng.randf_range(-40, 40), _rng.randf_range(55, 95), _rng.randf_range(-40, 40))])
	for k in range(_volley.size() - 1, -1, -1):
		if _t >= _volley[k][0]:
			_shell(_volley[k][1], cam)
			_volley.remove_at(k)


## A big volley over the line when you take the flag at night.
func finish_volley() -> void:
	if not fireworks_on:
		return
	var p0: Vector3 = b.track.pts[0]
	var f: Vector3 = b.track.fwd[0]
	for k in 5:
		_volley.append([_t + 0.4 + k * 0.45, p0 + f * (30.0 + k * 12.0) + Vector3(_rng.randf_range(-30, 30), _rng.randf_range(55, 85), _rng.randf_range(-30, 30))])
	_fw_t = 9.0


func _shell(at: Vector3, cam: Camera3D) -> void:
	var ps: GPUParticles3D = _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % _bursts.size()
	ps.global_position = at
	var col: Color = FW_COLOURS[_rng.randi() % FW_COLOURS.size()]
	var col2: Color = FW_COLOURS[_rng.randi() % FW_COLOURS.size()]
	var pm: ParticleProcessMaterial = ps.process_material
	pm.color_ramp = _ramp([Color(2.2, 2.1, 1.9, 1.0), col * 1.8, col2 * 1.2, Color(col2, 0.0)])
	pm.initial_velocity_min = _rng.randf_range(24.0, 30.0)
	pm.initial_velocity_max = pm.initial_velocity_min + 5.0
	ps.restart()
	ps.emitting = true
	shells += 1
	# the bang arrives a little after the flash, as far away as it is
	var d := cam.global_position.distance_to(at)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		var vol := -6.0 - clampf((d - 80.0) / 25.0, 0.0, 12.0)
		var pitch := _rng.randf_range(0.85, 1.1)
		get_tree().create_timer(minf(d / 343.0, 1.2)).timeout.connect(func(): sfx.ui("racing", "firework_crackle", vol, pitch))
	if OS.get_environment("APEX_TEST") != "":
		print("FIREWORK t%.1f d %.0f" % [race.race_time, d])


func _make_burst(n: int) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.amount = n
	ps.lifetime = 2.6
	ps.one_shot = true
	ps.explosiveness = 0.95
	ps.emitting = false
	ps.local_coords = false
	ps.visibility_aabb = AABB(Vector3(-45, -45, -45), Vector3(90, 90, 90))
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 15.0
	pm.initial_velocity_max = 19.0
	pm.gravity = Vector3(0, -4.0, 0)
	pm.damping_min = 7.0
	pm.damping_max = 9.0
	pm.particle_flag_align_y = true
	pm.color_ramp = _ramp([Color(3, 3, 3, 1), Color(3, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	ps.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 5.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	ps.draw_pass_1 = q
	add_child(ps)
	return ps


func _ramp(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 0.6, 1.0])
	g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


## Test hook (APEX_HELICAM=1): a camera off to the side of the helicopter, for screenshots of the
## rotors and the searchlight.
var _hc: Camera3D
func _heli_cam() -> void:
	if _hc == null:
		_hc = Camera3D.new()
		_hc.fov = 55.0
		_hc.far = 2000.0
		add_child(_hc)
	var mid: Vector3 = heli.global_position.lerp(_spot_aim if spot else heli.global_position + Vector3.DOWN * 10.0, 0.45)
	var side: Vector3 = heli.global_transform.basis.x
	_hc.global_position = mid + side * 34.0 + Vector3.UP * 4.0
	_hc.look_at(mid, Vector3.UP)
	_hc.make_current()
