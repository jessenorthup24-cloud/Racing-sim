extends Node
## Race rewind. Keeps the last ten seconds of every car (pose, motion, engine, tyres, damage, dents,
## AI state) and of the race clock, and rolls the whole race back five seconds when asked.
## Three uses per race; each one takes 15% off the credits for that race.

const UI = preload("res://scripts/ui.gd")
const RATE := 10.0   # snapshots a second (perf pass, build 80: was 20; the 5x playback needs no more)
const KEEP := 10.0
const BACK := 5.0
const USES := 3
const PENALTY := 0.15
const PLAY_SPEED := 5.0   # the rewind plays back at five times real speed
const HOLD := 0.65        # a beat before the race resumes

const CAR_PROPS := ["gear", "pending_gear", "shift_timer", "rpm", "throttle_eff", "reverse_hold", "limiter",
	"_since_shift", "tc_cut", "draft", "ghost", "misalign", "_steer_smooth", "steer_angle", "vis_steer", "_prev_vel",
	"_roll", "_pitch", "force_reverse", "brake_light", "scrape_t", "_deform_cooldown", "nos_t", "nos_left", "nos_spare", "nos_charge"]
const AI_PROPS := ["idx", "s", "lat", "lat_off", "lat_cmd", "stuck", "flip_t", "reverse_t", "decide_t", "mistake",
	"mistake_t", "blocked", "race_t", "_prog_s", "_prog_t", "pressure", "side_by_side", "active", "react", "boost"]

var race
var buf: Array = []
var used := 0
var playing := false
var _t := 0.0
var _pos := 0.0        # playback position in snapshots (fractional)
var _target := 0
var _hold := 0.0
var _layer: CanvasLayer
var _fx: Control
var _snd: AudioStreamPlayer


func setup(r) -> void:
	race = r


func left() -> int:
	return USES - used


func available() -> bool:
	return not playing and used < USES and buf.size() >= int(RATE * 1.0)


## Called every physics tick while the race runs.
func tick(delta: float) -> void:
	if playing:
		return
	_t -= delta
	if _t > 0.0:
		return
	_t += 1.0 / RATE
	if _t < 0.0:
		_t = 0.0
	buf.append(_snap())
	if buf.size() > int(KEEP * RATE):
		buf.pop_front()


func _snap() -> Dictionary:
	var s := {"t": race.race_time, "contacts": race.contacts, "fo": race.finish_order.size(), "cars": {}}
	if race.ghost:
		s.ghost = race.ghost.rec
	for c in race.cars:
		var w := PackedFloat32Array()
		for wh in c.wheels:
			w.append_array([wh.omega, wh.comp, wh.comp_prev, wh.steer, wh.spin])
		var props := []
		for p in CAR_PROPS:
			props.append(c.get(p))
		var d := {"xf": c.global_transform, "lv": c.linear_velocity, "av": c.angular_velocity, "w": w, "p": props,
			"dmg": c.damage.duplicate(), "hits": c.get_meta("hits", 0), "mesh": c.body_mesh_ref(), "scuff": c.scuff.duplicate(true),
			"race": race.state[c].duplicate()}
		var ai = race.ais.get(c)
		if ai:
			var ap := []
			for p in AI_PROPS:
				ap.append(ai.get(p))
			d.ai = ap
			d.rng = ai.rng.state
		if c.has_method("tyre_state"):
			d.tyre = c.tyre_state()
		s.cars[c] = d
	return s


## Start rolling back. Returns false when there is nothing to rewind to.
func start() -> bool:
	if not available():
		return false
	used += 1
	playing = true
	_target = maxi(0, buf.size() - 1 - int(BACK * RATE))
	_pos = float(buf.size() - 1)
	_hold = HOLD
	# the present moment is the first frame of the playback
	buf.append(_snap())
	_pos = float(buf.size() - 1)
	for c in race.cars:
		c.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		c.freeze = true
		_pause_audio(c, true)
	_show_fx()
	if OS.get_environment("APEX_RWSHOT") != "":
		get_tree().create_timer(0.5).timeout.connect(func():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/rewind.png"))
	return true


func _pause_audio(c, on: bool) -> void:
	var a = c.get_meta("audio") if c.has_meta("audio") else null
	if a == null:
		return
	for ch in a.get_children():
		if ch is AudioStreamPlayer3D:
			ch.stream_paused = on
	# cars far from the player stay asleep after the rewind
	if not on and a.has_method("reapply"):
		a.reapply()


## Advance the rewind playback; returns true once the race should resume.
func step(delta: float) -> bool:
	if not playing:
		return true
	if _pos > float(_target):
		_pos = maxf(float(_target), _pos - delta * RATE * PLAY_SPEED)
		var i := int(floor(_pos))
		var k := _pos - i
		var a: Dictionary = buf[i]
		var b: Dictionary = buf[mini(i + 1, buf.size() - 1)]
		for c in race.cars:
			if a.cars.has(c) and b.cars.has(c):
				var xa: Transform3D = a.cars[c].xf
				var xb: Transform3D = b.cars[c].xf
				var xf := xa.interpolate_with(xb, k)
				c.global_transform = xf
				var lv: Vector3 = (a.cars[c].lv as Vector3).lerp(b.cars[c].lv, k)
				c.speed = lv.dot(-xf.basis.z)
				c.speed_abs = lv.length()
		race.race_time = lerpf(a.t, b.t, k)
		if _pos <= float(_target):
			_apply(buf[_target])
			if race.cam and race.cam.has_method("snap"):
				race.cam.snap()
		return false
	_hold -= delta
	if _hold > 0.0:
		return false
	_resume(buf[_target])
	return true


## Put every car and the race clock back exactly as they were.
func _apply(s: Dictionary) -> void:
	race.race_time = s.t
	race.contacts = s.contacts
	while race.finish_order.size() > int(s.fo):
		race.finish_order.pop_back()
	if race.ghost and s.has("ghost"):
		race.ghost.rec = s.ghost
	for c in race.cars:
		if not s.cars.has(c):
			continue
		var d: Dictionary = s.cars[c]
		c.global_transform = d.xf
		var w: PackedFloat32Array = d.w
		for j in c.wheels.size():
			var wh = c.wheels[j]
			wh.omega = w[j * 5]
			wh.comp = w[j * 5 + 1]
			wh.comp_prev = w[j * 5 + 2]
			wh.raw = wh.comp
			wh.raw_prev = wh.comp_prev
			wh.steer = w[j * 5 + 3]
			wh.spin = w[j * 5 + 4]
		for j in CAR_PROPS.size():
			c.set(CAR_PROPS[j], d.p[j])
		c.damage = d.dmg.duplicate()
		c.set_meta("hits", d.hits)
		c.restore_body(d.mesh)
		c._vis_queue.clear()   # scuffs and dents still waiting belong to the future that was undone
		if d.has("scuff"):
			c.scuff = d.scuff.duplicate(true)
			c.show_scuffs(true)
		race.state[c] = d.race.duplicate()
		var ai = race.ais.get(c)
		if ai and d.has("ai"):
			for j in AI_PROPS.size():
				ai.set(AI_PROPS[j], d.ai[j])
			ai.rng.state = d.rng
		if d.has("tyre") and c.has_method("set_tyre_state"):
			c.set_tyre_state(d.tyre)


func _resume(s: Dictionary) -> void:
	playing = false
	# keep the history up to the point we went back to, so another rewind goes further back
	buf.resize(_target + 1)
	_t = 1.0 / RATE
	for c in race.cars:
		c.freeze = false
		c.sleeping = false
		if s.cars.has(c):
			c.linear_velocity = s.cars[c].lv
			c.angular_velocity = s.cars[c].av
		_pause_audio(c, false)
	_hide_fx()


# ------------------------------------------------------------------ look and sound
const FX_SHADER := """shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float amount = 1.0;
uniform float t = 0.0;
void fragment(){
	vec2 uv = SCREEN_UV;
	float wob = sin(uv.y * 90.0 + t * 40.0) * 0.0012 * amount;
	vec3 c;
	c.r = texture(screen_tex, uv + vec2(0.003 * amount + wob, 0.0)).r;
	c.g = texture(screen_tex, uv + vec2(wob, 0.0)).g;
	c.b = texture(screen_tex, uv - vec2(0.003 * amount - wob, 0.0)).b;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, vec3(l) * vec3(0.86, 0.92, 1.08), 0.55 * amount);
	float scan = 0.94 + 0.06 * sin(uv.y * 720.0);
	float band = smoothstep(0.0, 0.02, abs(fract(uv.y * 1.5 - t * 0.9) - 0.5));
	c *= mix(1.0, scan * (0.9 + 0.1 * band), amount);
	vec2 d = uv - 0.5;
	c *= 1.0 - dot(d, d) * 0.9 * amount;
	COLOR = vec4(c, 1.0);
}"""


func _show_fx() -> void:
	if _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = 5
		add_child(_layer)
		var root := Control.new()
		root.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(root)
		var r := ColorRect.new()
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = FX_SHADER
		r.material = m
		root.add_child(r)
		var tag := UI.hbox(12)
		tag.set_anchors_preset(Control.PRESET_CENTER)
		tag.position = Vector2(-90, -150)
		tag.custom_minimum_size = Vector2(180, 0)
		tag.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(40, 30)
		icon.draw.connect(func():
			for k in 2:
				var x := 4.0 + k * 17.0
				icon.draw_colored_polygon(PackedVector2Array([Vector2(x, 15), Vector2(x + 17, 3), Vector2(x + 17, 27)]), UI.TEXT))
		tag.add_child(icon)
		var l := UI.label("Rewind", 30, UI.TEXT, UI.display(700))
		tag.add_child(l)
		root.add_child(tag)
		var left_l := UI.label("", 15, UI.TEXT, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
		left_l.name = "Left"
		left_l.set_anchors_preset(Control.PRESET_CENTER)
		left_l.position = Vector2(-200, -108)
		left_l.size = Vector2(400, 24)
		root.add_child(left_l)
		_fx = root
		_snd = AudioStreamPlayer.new()
		_snd.stream = _rewind_sound()
		_snd.volume_db = -8.0
		add_child(_snd)
	var ll: Label = _fx.get_node("Left")
	var n := left()
	ll.text = ("%d rewind%s left" % [n, "" if n == 1 else "s"]) if n > 0 else "No rewinds left"
	_layer.visible = true
	_fx.modulate.a = 0.0
	var tw := _fx.create_tween()
	tw.tween_property(_fx, "modulate:a", 1.0, 0.12)
	set_process(true)
	if _snd:
		_snd.play()


func _hide_fx() -> void:
	if _fx == null:
		return
	var tw := _fx.create_tween()
	tw.tween_property(_fx, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func(): _layer.visible = false)


var _ft := 0.0
func _process(delta: float) -> void:
	if _fx == null or not _layer.visible:
		return
	_ft += delta
	var r := _fx.get_child(0) as ColorRect
	(r.material as ShaderMaterial).set_shader_parameter("t", _ft)


## A short tape-spool whirr, made here so it needs no file.
static func _rewind_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.1)
	var data := PackedByteArray()
	data.resize(n * 2)
	var ph := 0.0
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var t := float(i) / n
		var f := 180.0 + 900.0 * t * t
		ph += TAU * f / rate
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.18)
		var env := smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.75, 1.0, t))
		var v := (sin(ph) * 0.35 + sin(ph * 2.01) * 0.15 + lp * 0.5) * env * 0.5
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s
