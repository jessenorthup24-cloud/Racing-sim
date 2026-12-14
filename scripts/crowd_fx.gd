extends Node3D
## The crowd reacts (update 63). When you pass someone or have a big moment near the sidewalk,
## the people close by jump into a cheer, a few camera flashes go off and you hear them. Around
## the start/finish line some spectators wave flags, harder on the last lap and at the flag.
##
## Cheap for phones: the cheering is a uniform on the spectators' shared shader (four spots at
## most), the flashes are one MultiMesh of 16 billboards and the flags are one MultiMesh of a
## small cloth-and-pole mesh moved in the vertex shader. Nothing here runs per spectator on the CPU.

const CHEERS := ["res://assets/sfx/crowd/cheer_1.ogg", "res://assets/sfx/crowd/cheer_2.ogg", "res://assets/sfx/crowd/cheer_3.ogg"]
const REACH := 32.0          # metres from the event that people notice it
const CELL := 8.0
const FLASHES := 16
const FLAG_N := [8, 16, 22]  # flags by Quality (Low, Medium, High)

const FLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
varying float v_a;
void vertex() {
	// face the camera, and grow a little with distance so a far flash still reads
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o, CAMERA_POSITION_WORLD);
	float sz = INSTANCE_CUSTOM.y * (1.0 + d * 0.025);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sz, INV_VIEW_MATRIX[1] * sz, INV_VIEW_MATRIX[2], vec4(o, 1.0));
	v_a = INSTANCE_CUSTOM.x;
}
void fragment() {
	vec2 q = UV - 0.5;
	float r = length(q) * 2.0;
	float core = exp(-r * r * 9.0);
	float rays = (max(0.0, 1.0 - abs(q.x) * 30.0) + max(0.0, 1.0 - abs(q.y) * 30.0)) * max(0.0, 1.0 - r);
	ALBEDO = vec3(1.0, 0.97, 0.9) * (core * 2.5 + rays * 0.8) * v_a;
}
"""

const FLAG_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform float wave = 0.3;
varying vec3 v_col;
varying float v_cloth;
varying float v_check;
void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float ph = c.a * 43.7;
	float k = COLOR.r;
	// the cloth ripples away from the pole and droops when the waving is lazy
	VERTEX.z += sin(VERTEX.x * 7.0 - TIME * (6.0 + 6.0 * wave) + ph) * 0.11 * k;
	VERTEX.y -= k * k * 0.12 * (1.0 - wave);
	// the whole flag swings from the hand, side to side
	float a = sin(TIME * (2.2 + 3.4 * wave) + ph) * (0.22 + 0.6 * wave);
	float s = sin(a);
	float co = cos(a);
	VERTEX.xy = vec2(co * VERTEX.x - s * VERTEX.y, s * VERTEX.x + co * VERTEX.y);
	v_col = c.rgb;
	v_cloth = COLOR.g;
	v_check = step(fract(c.a * 3.1), 0.3);
}
void fragment() {
	vec3 col = v_col;
	if (v_check > 0.5) {
		vec2 g = floor(UV * vec2(6.0, 4.0));
		col = mod(g.x + g.y, 2.0) < 0.5 ? vec3(0.92) : vec3(0.05);
	}
	ALBEDO = mix(vec3(0.55, 0.55, 0.58), col, v_cloth);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
"""

const FLAG_COLOURS := [Color(0.85, 0.12, 0.12), Color(0.98, 0.8, 0.1), Color(0.12, 0.35, 0.85), Color(0.1, 0.62, 0.3),
		Color(0.95, 0.95, 0.95), Color(0.98, 0.45, 0.08), Color(0.55, 0.2, 0.75)]

var race
var b
var enabled := true
var spots := PackedVector3Array()
var grid := {}                 # Vector2i -> PackedInt32Array of spot indices
var bursts := []               # [Vector3 centre, strength, age]
var flashes := []              # [Vector3 pos, at (s, race clock), life]
var flags_mm: MultiMesh
var flags_mat: ShaderMaterial
var wave := 0.3
var wave_to := 0.3
var reactions := 0              # test stat
var flashes_fired := 0
var _flash_mm: MultiMesh
var _players: Array[AudioStreamPlayer3D] = []
var _next_player := 0
var _cheer_cd := 0.0
var _poll := 0.0
var _place := 0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _had_bursts := false
# update 64: the crowd you're driving past, a murmur most laps and a roar on the last one
var _roar: AudioStreamPlayer
var _roar_g := 0.0
var _final := false
var _finish_t := 0.0


func setup(r) -> void:
	race = r
	b = r.builder
	_rng.randomize()
	if b == null or b.crowd_spots.is_empty():
		enabled = false
		return
	spots = b.crowd_spots
	for i in spots.size():
		var c := _cell(spots[i])
		if not grid.has(c):
			grid[c] = PackedInt32Array()
		grid[c].append(i)
	_make_flashes()
	_make_flags()
	_roar = AudioStreamPlayer.new()
	_roar.stream = preload("res://scripts/car_audio.gd").stream("crowd", "roar_loop", true)
	_roar.volume_db = -80.0
	add_child(_roar)
	if _roar.stream:
		_roar.play()
		_roar.stream_paused = true
	for k in 2:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 14.0
		p.max_distance = 140.0
		p.attenuation_filter_cutoff_hz = 6000.0
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


## Spectators within REACH of p (horizontally).
func near(p: Vector3, reach := REACH) -> PackedInt32Array:
	var out := PackedInt32Array()
	var c := _cell(p)
	var n := int(ceil(reach / CELL))
	var r2 := reach * reach
	for dx in range(-n, n + 1):
		for dz in range(-n, n + 1):
			var cc := Vector2i(c.x + dx, c.y + dz)
			if not grid.has(cc):
				continue
			for i in grid[cc]:
				var q: Vector3 = spots[i]
				if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < r2:
					out.append(i)
	return out


## Something worth a cheer happened at p. strength 0..1 sets how many react and how loudly.
func react(p: Vector3, strength: float) -> bool:
	if not enabled:
		return false
	var who := near(p)
	if who.size() < 4:
		return false
	var c := Vector3()
	for i in who:
		c += spots[i]
	c /= who.size()
	strength = clampf(strength, 0.2, 1.0)
	# a fresh burst, or a stronger one where there already is one
	var merged := false
	for bu in bursts:
		if (bu[0] as Vector3).distance_to(c) < 20.0:
			bu[1] = maxf(bu[1] * maxf(0.0, 1.0 - bu[2] / 4.5), strength)
			bu[2] = 0.0
			merged = true
			break
	if not merged:
		if bursts.size() >= 4:
			bursts.pop_front()
		bursts.append([c, strength, 0.0])
	# camera flashes from the people watching it
	var n := int(round(2.0 + strength * 7.0))
	for k in n:
		var at: Vector3 = spots[who[_rng.randi() % who.size()]]
		var road := (p - at)
		road.y = 0.0
		var off := road.normalized() * 0.3 if road.length() > 0.1 else Vector3.ZERO
		flashes.append([at + Vector3(_rng.randf_range(-0.2, 0.2), 1.55 + _rng.randf_range(0.0, 0.25), 0) + off,
				_t + _rng.randf_range(0.05, 1.6), _rng.randf_range(0.09, 0.14)])
	# and the sound of it
	if _cheer_cd <= 0.0:
		_cheer_cd = 2.0
		var pl: AudioStreamPlayer3D = _players[_next_player]
		_next_player = (_next_player + 1) % _players.size()
		# stop before swapping the stream: a swap under a playing voice is one suspect in the
		# rare mixer crash late in a race (polish pass 3)
		if pl.playing:
			pl.stop()
		pl.stream = load(CHEERS[_rng.randi() % CHEERS.size()])
		if c.is_finite():
			pl.global_position = c + Vector3(0, 1.5, 0)
		pl.pitch_scale = _rng.randf_range(0.94, 1.06)
		pl.volume_db = _vol() + linear_to_db(0.45 + 0.55 * clampf(strength, 0.0, 2.0)) + 4.0
		pl.play()
	reactions += 1
	if OS.get_environment("APEX_TEST") != "":
		print("CROWD t%.1f react %.2f people %d" % [race.race_time, strength, who.size()])
	return true


func _vol() -> float:
	var g = race.game
	return linear_to_db(maxf(0.01, float(g.setting("sfx")) if g and g.setting("sfx") != null else 0.9))


## Called by the race: "pass", "hit", "final_lap", "finish".
func event(kind: String, data = null) -> void:
	if not enabled or race.player == null:
		return
	var pp: Vector3 = race.player.global_position
	match kind:
		"hit":
			if float(data) > 0.25:
				react(pp, 0.5 + float(data))
		"final_lap":
			wave_to = 0.65
			_final = true
		"finish":
			wave_to = 1.0
			_finish_t = 7.0
			react(pp, 1.0)


func _process(dt: float) -> void:
	if not enabled:
		return
	_t += dt
	_cheer_cd -= dt
	if OS.get_environment("APEX_CROWDTEST") != "" and fmod(_t, 2.0) < dt and race.player:
		react(race.player.global_position, 1.0)
	# places you take get a cheer from whoever saw them
	_poll -= dt
	if _poll <= 0.0 and race.phase == "racing" and race.player:
		_poll = 0.25
		var st: Dictionary = race.state.get(race.player, {})
		var p: int = st.get("pos", 0)
		if _place != 0 and p != 0 and p < _place and race.race_time > 4.0:
			react(race.player.global_position, 0.6 + 0.1 * (_place - p))
		_place = p
	_roar_step(dt)
	# bursts calm down over about four seconds
	var any := false
	var arr := PackedVector4Array()
	arr.resize(4)
	for k in range(bursts.size() - 1, -1, -1):
		bursts[k][2] += dt
		if bursts[k][2] > 4.5:
			bursts.remove_at(k)
	for k in bursts.size():
		var bu: Array = bursts[k]
		var a: float = bu[2]
		var w: float = bu[1] * clampf(a / 0.25, 0.0, 1.0) * clampf((4.5 - a) / 1.5, 0.0, 1.0)
		arr[k] = Vector4(bu[0].x, bu[0].y, bu[0].z, w)
		any = true
	if any or _had_bursts:
		b.crowd_mat.set_shader_parameter("burst", arr)
	_had_bursts = any
	_update_flashes()
	if flags_mat and absf(wave - wave_to) > 0.002:
		wave = move_toward(wave, wave_to, dt * 0.5)
		flags_mat.set_shader_parameter("wave", wave)


func _make_flashes() -> void:
	var qm := QuadMesh.new()
	qm.size = Vector2(0.5, 0.5)
	var sh := Shader.new()
	sh.code = FLASH_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_flash_mm = MultiMesh.new()
	_flash_mm.transform_format = MultiMesh.TRANSFORM_3D
	_flash_mm.use_custom_data = true
	_flash_mm.mesh = qm
	_flash_mm.instance_count = FLASHES
	_flash_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _flash_mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.extra_cull_margin = 16384.0
	add_child(mmi)


func _update_flashes() -> void:
	if flashes.is_empty():
		if _flash_mm.visible_instance_count != 0:
			_flash_mm.visible_instance_count = 0
		return
	var n := 0
	for k in range(flashes.size() - 1, -1, -1):
		var f: Array = flashes[k]
		var age: float = _t - float(f[1])
		if age > f[2]:
			flashes.remove_at(k)
			flashes_fired += 1
			continue
		if age < 0.0 or n >= FLASHES:
			continue
		# a pop then a quick fade, like a phone flash
		var a: float = 1.0 - age / float(f[2])
		_flash_mm.set_instance_transform(n, Transform3D(Basis(), f[0]))
		_flash_mm.set_instance_custom_data(n, Color(a * a, 1.0, 0, 0))
		n += 1
	_flash_mm.visible_instance_count = n


## Flags: a pole and a little cloth grid, one surface. COLOR.r is how far along the cloth (how
## much it ripples), COLOR.g is 1 on the cloth and 0 on the pole.
func _flag_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pw := 0.025
	# pole: two crossed thin quads from the hand up
	for q in [[Vector3(-pw, 0, 0), Vector3(pw, 0, 0)], [Vector3(0, 0, -pw), Vector3(0, 0, pw)]]:
		var a: Vector3 = q[0]
		var c: Vector3 = q[1]
		var top := Vector3(0, 1.35, 0)
		var low := Vector3(0, -0.15, 0)
		for v in [a + low, c + low, c + top, a + low, c + top, a + top]:
			st.set_color(Color(0, 0, 0))
			st.set_uv(Vector2.ZERO)
			st.set_normal(Vector3.FORWARD)
			st.add_vertex(v)
	# cloth: 6 x 3 cells off the top of the pole
	var cw := 0.8
	var ch := 0.5
	var nx := 6
	var ny := 3
	for ix in nx:
		for iy in ny:
			var u0 := float(ix) / nx
			var u1 := float(ix + 1) / nx
			var v0 := float(iy) / ny
			var v1 := float(iy + 1) / ny
			for uv in [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)]:
				st.set_color(Color(uv.x, 1, 0))
				st.set_uv(uv)
				st.set_normal(Vector3(0, 0, 1))
				st.add_vertex(Vector3(0.02 + uv.x * cw, 1.35 - uv.y * ch, 0))
	return st.commit()


func _make_flags() -> void:
	var q: int = clampi(b.quality, 0, 2)
	var line: Vector3 = b.track.pts[0]
	var cand := near(line, 60.0)
	if cand.size() < 3:
		return
	# spread them out: shuffle, then keep ones at least 2.5 m from those already chosen
	var order := Array(cand)
	order.shuffle()
	var chosen: Array[Vector3] = []
	for i in order:
		var p: Vector3 = spots[i]
		var ok := true
		for c in chosen:
			if c.distance_to(p) < 2.5:
				ok = false
				break
		if ok:
			chosen.append(p)
		if chosen.size() >= FLAG_N[q]:
			break
	var sh := Shader.new()
	sh.code = preload("res://scripts/toon.gd").code(FLAG_SHADER)
	flags_mat = ShaderMaterial.new()
	flags_mat.shader = sh
	flags_mat.set_shader_parameter("wave", wave)
	flags_mm = MultiMesh.new()
	flags_mm.transform_format = MultiMesh.TRANSFORM_3D
	flags_mm.use_custom_data = true
	flags_mm.mesh = _flag_mesh()
	flags_mm.instance_count = chosen.size()
	for k in chosen.size():
		var p: Vector3 = chosen[k]
		# face the road: towards the nearest point of the track
		var j: int = b.track.nearest(p)
		var to: Vector3 = b.track.pts[j] - p
		to.y = 0.0
		var z := to.normalized() if to.length() > 0.1 else Vector3.FORWARD
		var x := Vector3.UP.cross(z).normalized()
		var basis := Basis(x, Vector3.UP, z)
		if _rng.randf() < 0.5:
			basis = Basis(-x, Vector3.UP, -z)  # some hold it the other way (the cloth shows both sides)
		flags_mm.set_instance_transform(k, Transform3D(basis, p + Vector3(0, 1.3, 0) + z * 0.3 + basis.x * 0.2))
		var col: Color = FLAG_COLOURS[_rng.randi() % FLAG_COLOURS.size()]
		flags_mm.set_instance_custom_data(k, Color(col.r, col.g, col.b, _rng.randf()))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = flags_mm
	mmi.material_override = flags_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.visibility_range_end = 110.0
	add_child(mmi)


## How loud the crowd around you is: how many people stand within about 45 m of where you hear
## the race from, quiet on most laps, a roar on the last one and at the flag.
var _roar_poll := 0.0
var _roar_want := 0.0


func _roar_step(dt: float) -> void:
	if _roar == null or _roar.stream == null:
		return
	_finish_t -= dt
	_roar_poll -= dt
	if _roar_poll <= 0.0:
		_roar_poll = 0.3
		var cam := get_viewport().get_camera_3d()
		var dens := 0.0
		if cam:
			dens = clampf(float(near(cam.global_position, 45.0).size()) / 70.0, 0.0, 1.0)
		var level := 0.16
		if _final:
			level = 0.75
		if _finish_t > 0.0:
			level = 1.0
		elif race.phase == "finished":
			level = 0.3
		if not race.phase in ["racing", "finished"]:
			level = 0.0
		_roar_want = dens * level
	_roar_g = move_toward(_roar_g, _roar_want, dt * 0.6)
	if _roar_g < 0.01:
		if not _roar.stream_paused:
			_roar.stream_paused = true
		return
	if _roar.stream_paused:
		_roar.stream_paused = false
	var db := _vol() - 6.0 + linear_to_db(_roar_g)
	if absf(_roar.volume_db - db) > 0.25:
		_roar.volume_db = db
