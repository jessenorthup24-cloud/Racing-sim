extends Node3D
## A race weekend in one scene: builds the circuit, grids the field, runs the start lights,
## counts laps and positions, drives the AI, and hands the result back to the career.

const TrackData = preload("res://scripts/track_data.gd")
const Builder = preload("res://scripts/track_builder.gd")
const CarScript = preload("res://scripts/car.gd")
const AI = preload("res://scripts/ai_driver.gd")
const CarAudio = preload("res://scripts/car_audio.gd")
const Hud = preload("res://scripts/hud.gd")
const Cam = preload("res://scripts/camera_rig.gd")
const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const RaceFx = preload("res://scripts/race_fx.gd")
const Ghost = preload("res://scripts/ghost.gd")
const WET_GRIP := 0.8
const TT_BRONZE := 1.13
const TT_SILVER := 1.075
const TT_GOLD := 1.035

var game
var cfg: Dictionary
var track
var builder
var cars: Array = []
var ais := {}           # car -> AI
var state := {}         # car -> Dictionary
var player
var cam: Camera3D
var hud
var phase := "loading"  # loading, intro, lights, racing, finished
var race_time := 0.0
var go_time := 0.0
var lights_t := 0.0
var lights_n := 0
var hold := 0.0
var finish_order: Array = []
var player_finished := false
var finish_t := 0.0
var contacts := 0
var tt_targets := []
var skids
var _audio_t := 0.0
var _wrong_t := 0.0
var _stuck_t := 0.0
var paused_ui: Control
var results_ui: Control
var overlay: CanvasLayer
var loading: Control
var _headless := false
var autopilot := false
var _traj: FileAccess   # set by tools: the AI drives the player's car
var rline: Node3D
var grid_pos := 1
var _order: Array = []
var ghost: Node3D
var wet := false
var rain: GPUParticles3D
var _q := 1
var _wlog: FileAccess
var _wlog_on := OS.get_environment("APEX_WLOG") != ""
var _ui_test_on := OS.get_environment("APEX_UI_TEST") != ""
var _ui_step := 0


func _ready() -> void:
	game = get_node("/root/Game")
	cfg = game.pending
	if cfg.is_empty():
		cfg = {"mode": "quick", "track": "riviera", "laps": 2, "car": game.cars[0].id, "field": game.opponents(game.cars[0].id, 7, 0.9, 1), "grid": "mid", "reward": 1000, "cls": "D", "goal": 0, "round": 0}
	_headless = DisplayServer.get_name() == "headless"
	if OS.get_environment("APEX_TEST") != "":
		autopilot = true
		var e := func(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
		cfg = cfg.duplicate()
		cfg.track = e.call("APEX_TRACK", "riviera")
		cfg.car = e.call("APEX_CAR", cfg.car)
		cfg.laps = int(e.call("APEX_LAPS", "2"))
		cfg.mode = e.call("APEX_MODE", "quick")
		cfg.weather = e.call("APEX_WEATHER", "dry")
		var nf := int(e.call("APEX_FIELD", "7"))
		cfg.field = game.opponents(cfg.car, nf, 0.92, 5)
		if not game.owned(cfg.car):
			game.save.owned[cfg.car] = {"upgrades": {}, "tune": {}, "damage": {}}
		cfg.reward = 4000
		cfg.weather = cfg.get("weather", "dry")
		game.pending = cfg
	overlay = CanvasLayer.new()
	overlay.layer = 10
	add_child(overlay)
	_show_loading()
	await get_tree().process_frame
	await get_tree().process_frame
	_build()


func _show_loading() -> void:
	loading = ColorRect.new()
	(loading as ColorRect).color = UI.BG
	loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading.theme = UI.theme()
	overlay.add_child(loading)
	var info: Dictionary = game.tracks.get(cfg.track, {})
	var v := UI.vbox(6)
	v.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	v.position = Vector2(80, -80)
	loading.add_child(v)
	var what := "Quick race"
	if str(cfg.get("event", "")) != "":
		what = str(game.event(cfg.event).get("name", what))
	elif cfg.has("daily"):
		what = "Daily challenge"
	elif cfg.mode == "practice":
		what = "Practice"
	v.add_child(UI.label(what, 18, UI.MUTED, UI.body(500)))
	v.add_child(UI.heading(info.get("name", cfg.track), 64))
	var car_name: String = game.base(cfg.car).name if game.by_id.has(cfg.car) else ""
	var bits := "%s, %.2f km, after the %s" % [info.get("city", ""), info.get("length", 0.0) / 1000.0, info.get("inspired", "")]
	v.add_child(UI.label(bits, 16, UI.MUTED))
	v.add_child(UI.label("%s%s" % [car_name, "   In the rain" if str(cfg.get("weather", "dry")) == "wet" else ""], 16, UI.TEXT, UI.body(500)))
	v.add_child(UI.spacer(0, 26))
	# a thin line with a light running along it while the circuit is built
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(320, 3)
	var t0 := Time.get_ticks_msec()
	bar.draw.connect(func():
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.1))
		var k := fposmod((Time.get_ticks_msec() - t0) / 900.0, 1.0)
		var x := (k * 1.4 - 0.4) * bar.size.x
		bar.draw_rect(Rect2(maxf(x, 0.0), 0, minf(bar.size.x * 0.4, bar.size.x - maxf(x, 0.0)) + minf(x, 0.0), bar.size.y), UI.ACCENT))
	var redraw := Timer.new()
	redraw.wait_time = 0.016
	redraw.autostart = true
	redraw.timeout.connect(bar.queue_redraw)
	bar.add_child(redraw)
	v.add_child(bar)
	UI.slide_in(v, Vector2(0, 12), 0.4)


func _build() -> void:
	var q: int = game.setting("quality")
	var t0 := Time.get_ticks_msec()
	track = TrackData.load_track(cfg.track)
	var t1 := Time.get_ticks_msec()
	builder = Builder.new()
	add_child(builder)
	_q = q
	wet = str(cfg.get("weather", "dry")) == "wet"
	builder.build(track, q)
	if wet:
		builder.set_wet()
	if autopilot:
		print("TIMING track data %d ms, build %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
	skids = preload("res://scripts/skidmarks.gd").new()
	add_child(skids)
	_spawn()
	var lm: String = game.line_mode()
	if lm != "off":
		rline = preload("res://scripts/racing_line.gd").new()
		add_child(rline)
		rline.build(track, player, lm, builder.night)
	if cfg.mode in ["tt", "practice"]:
		ghost = Ghost.new()
		add_child(ghost)
		ghost.setup(cfg.track, game.cls(cfg.car).id)
	cam = Cam.new()
	add_child(cam)
	cam.target = player
	cam.mode = int(game.setting("camera"))
	cam.make_current()
	cam.far = 2500.0
	cam.near = 0.08
	cam.intro = 3.2 if not autopilot else 0.01
	if wet:
		rain = RaceFx.make_rain(self, q)
		RaceFx.make_rain_audio(self)
	hud = Hud.new()
	add_child(hud)
	hud.setup(self, player)
	hud.pause_pressed.connect(_pause)
	hud.camera_pressed.connect(_cycle_cam)
	hud.reset_pressed.connect(_reset_player)
	if (int(game.save.stats.races) < 2 and not autopilot) or OS.get_environment("APEX_HINTS") != "":
		hud.show_hints()
	_prepare_mode()
	var ld := loading
	var lt := ld.create_tween()
	lt.tween_property(ld, "modulate:a", 0.0, 0.45).set_trans(UI.TRANS).set_ease(UI.EASE)
	lt.tween_callback(ld.queue_free)
	phase = "intro"
	builder.set_start_lights(0)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui("ambience", "night_street_loop" if builder.night else "race_track_loop", -18.0)


func _spawn() -> void:
	var field: Array = cfg.field
	var n := field.size() + 1
	# faster AI to the front; the player slots in by the grid rule
	var order := []
	for f in field:
		order.append([float(game.base(f.id).pi) * f.skill, f])
	order.sort_custom(func(a, b): return a[0] > b[0])
	var slot_player := 0
	match cfg.grid:
		"back":
			slot_player = n - 1
		"mid":
			slot_player = int(round((n - 1) * 0.55))
	if cfg.mode == "duel":
		slot_player = 1
	var slot := 0
	var ai_i := 0
	for k in n:
		var c
		if k == slot_player:
			grid_pos = k + 1
			c = _make_car(cfg.car, true, "You", 1.0, 0.5, track.grid_pose(k))
		else:
			var f: Dictionary = order[ai_i][1]
			ai_i += 1
			c = _make_car(f.id, false, f.name, f.skill, f.aggression, track.grid_pose(k))
		slot += 1


func _make_car(id: String, is_player: bool, driver: String, skill: float, aggr: float, xf: Transform3D):
	var sp: Dictionary = game.spec(id) if is_player else Perf.build(game.base(id))
	if wet:
		sp.tire_mu = float(sp.tire_mu) * WET_GRIP
	var c := CarScript.new()
	c.name = ("Player" if is_player else "AI_" + str(cars.size()))
	var scn: PackedScene = load("res://assets/cars/" + sp.file)
	c.setup(sp, scn)
	c.is_player = is_player
	c.driver_name = driver
	c.damage_enabled = game.setting("damage")
	if is_player:
		var e: Dictionary = game.entry(id)
		c.damage = e.get("damage", {}).duplicate() if not e.get("damage", {}).is_empty() else {"engine": 0.0, "aero": 0.0, "susp": 0.0, "body": 0.0}
		for k in ["engine", "aero", "susp", "body"]:
			if not c.damage.has(k):
				c.damage[k] = 0.0
	add_child(c)
	c.global_transform = xf
	c.set_night(builder.night)
	c.frozen_input = true
	c.substeps = 4 if is_player else 3
	cars.append(c)
	state[c] = {"idx": track.nearest(xf.origin), "s": 0.0, "lap": 0, "lap_start": 0.0, "best": 0.0, "last": 0.0, "half": false, "finished": false,
		"finish": 0.0, "progress": 0.0, "dist": 0.0, "trace": PackedFloat32Array(), "best_trace": PackedFloat32Array(), "name": driver}
	var a := CarAudio.new()
	c.add_child(a)
	a.wet = wet
	a.setup(c, is_player, (0.0 if is_player else -3.0) + linear_to_db(maxf(0.01, game.setting("engine"))))
	c.set_meta("audio", a)
	if is_player:
		player = c
		c.abs_on = game.setting("abs")
		c.tc_on = game.setting("tc")
		c.stability_on = game.setting("stability")
		c.steer_assist = game.setting("steer_assist")
		c.auto_gears = game.setting("auto_gears")
		c.impact.connect(_on_player_impact)
		if builder.night or track.theme == "corniche":
			var hl := SpotLight3D.new()
			hl.spot_range = 70.0
			hl.spot_angle = 32.0
			hl.light_energy = 3.0
			hl.light_color = Color(1.0, 0.95, 0.85)
			hl.shadow_enabled = false
			hl.position = Vector3(0, 0.8, -sp.dims.front + 0.2)
			hl.rotation_degrees = Vector3(-6, 0, 0)
			c.add_child(hl)
	else:
		var ai := AI.new()
		ai.name = driver
		ai.setup(c, track, skill, aggr, hash(driver + str(cars.size())))
		ais[c] = ai
	_add_smoke(c)
	if wet:
		c.curb_grip = 0.72
	RaceFx.add_car_fx(c, builder.night, wet, _q)
	c.impact.connect(_count_hit)
	return c


func _count_hit(c, strength: float, p, _o) -> void:
	if strength > 0.03:
		c.set_meta("hits", c.get_meta("hits", 0) + 1)
	if strength > 0.08 and c.speed_abs > 5.0:
		# a shower of sparks from the impact
		c.scrape_t = 0.18
		c.scrape_point = p
		c.scrape_v = c.speed_abs


func _add_smoke(c) -> void:
	var p := GPUParticles3D.new()
	p.amount = 24
	p.lifetime = 1.4
	p.emitting = false
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 40.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 1.2
	pm.scale_max = 2.6
	var curve := CurveTexture.new()
	var cv := Curve.new()
	cv.add_point(Vector2(0, 0.3))
	cv.add_point(Vector2(1, 1))
	curve.curve = cv
	pm.scale_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(0.85, 0.85, 0.85, 0.35))
	grad.set_color(1, Color(0.85, 0.85, 0.85, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) * clampf(1.0 - d, 0.0, 1.0)))
	m.albedo_texture = ImageTexture.create_from_image(img)
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0, 0.3, c.wheels[2].pos.z)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(p)
	c.set_meta("smoke", p)


func _prepare_mode() -> void:
	if cfg.mode == "tt" or cfg.mode == "practice":
		# targets from the car's ideal speed profile (built without touching the player's assists)
		var ai := AI.new()
		ai.car = player
		ai.track = track
		ai.skill = 1.0
		ai.build_profile()
		var ideal := 0.0
		for i in track.n:
			ideal += track.step / maxf(ai.profile[i], 1.0)
		tt_targets = [ideal * TT_BRONZE, ideal * TT_SILVER, ideal * TT_GOLD]
		if autopilot:
			print("TT ideal %.2f targets %s" % [ideal, tt_targets])


# ------------------------------------------------------------------ main loop
func _physics_process(delta: float) -> void:
	if phase == "loading":
		return
	if phase == "intro":
		if cam.intro <= 0.0:
			phase = "lights"
			lights_t = 0.0
			hud.recenter_tilt()
			hud.show_message(game.tracks[cfg.track].name, _mode_line(), 2.6)
	elif phase == "lights":
		lights_t += delta
		var want := clampi(int(lights_t / 0.85), 0, 5)
		if want != lights_n and lights_n < 5:
			lights_n = want
			builder.set_start_lights(lights_n)
			hud.set_lights(lights_n)
			get_node("/root/Sfx").ui("racing", "countdown_beep", -6.0)
			if lights_n == 5:
				hold = randf_range(0.4, 1.4)
		if lights_n == 5:
			hold -= delta
			if hold <= 0.0:
				_go()
	elif phase == "racing" or phase == "finished":
		race_time += delta
		if autopilot and int(race_time * 120.0) % 12 == 0:
			if _traj == null:
				_traj = FileAccess.open("/tmp/traj.csv", FileAccess.WRITE)
			for c in cars:
				var a = ais.get(c)
				_traj.store_line("%.2f,%s,%.1f,%.1f,%.1f,%.2f,%.2f,%d" % [race_time, c.name, c.global_position.x, c.global_position.z, c.speed, a.lat_cmd if a else 0.0, track.lateral(c.global_position, state[c].idx), c.get_meta("hits", 0)])
		if autopilot and _wlog_on:
			if _wlog == null:
				_wlog = FileAccess.open("/tmp/wlog.csv", FileAccess.WRITE)
			for c in cars:
				var w0 = c.wheels[0]
				var w2 = c.wheels[2]
				_wlog.store_line("%.4f,%s,%.3f,%.3f,%.4f,%.4f,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%d" % [race_time, state[c].name, rad_to_deg(w0.steer), c.in_steer, w0.comp, w2.comp, w0.omega, c.speed, c.in_throttle, c.in_brake, c.tc_cut, c.gear, state[c].idx])
		if autopilot and int(race_time * 120.0) % 1200 == 0:
			var line := "T%5.1f " % race_time
			for c in cars:
				line += "%s:L%d s%.0f v%.0f | " % [state[c].name.substr(0, 6), state[c].lap, state[c].s, c.speed * 3.6]
			var pa = ais.get(player)
			print(line, " fps ", Engine.get_frames_per_second(), "  P gear ", player.gear, " rpm ", int(player.rpm), " thr ", snappedf(player.in_throttle, 0.01), " brk ", snappedf(player.in_brake, 0.01), " tgt ", int(pa.profile[state[player].idx] * 3.6) if pa else -1, " slip ", snappedf(player.slip_max, 0.01), " ground ", player.grounded)
	var on := phase == "racing" or phase == "finished"
	if on:
		RaceFx.update_draft(cars, delta)
		if ghost and not state[player].finished:
			ghost.record(race_time - state[player].lap_start, player.global_transform)
	# player input
	if player:
		if (phase == "finished" and player_finished) or autopilot:
			if not ais.has(player):
				var ai := AI.new()
				ai.setup(player, track, 0.9, 0.3, 7)
				ais[player] = ai
		else:
			_player_input(delta)
	for c in cars:
		var st: Dictionary = state[c]
		st.idx = track.track_index(c.global_position, st.idx, 24)
		c.set_meta("track_idx", st.idx)
		var s: float = track.progress(c.global_position, st.idx)
		if on:
			_lap_logic(c, st, s)
		st.s = s
		st.progress = (st.lap - 1) * track.length + s if st.lap >= 1 else s - track.length
	_pack_pressure(delta)
	for c in ais:
		ais[c].update(delta, cars, on)
	if on:
		_positions()


## Keep the field honest: AI well behind the player find a little extra pace (up to 2.5%), so a
## good start or one clean lap does not settle the race. Nobody ahead is slowed down.
var _pack_t := 0.0
func _pack_pressure(delta: float) -> void:
	_pack_t -= delta
	if _pack_t > 0.0 or player == null or not state.has(player) or cfg.mode in ["tt", "practice"] or autopilot:
		return
	_pack_t = 0.5
	var pp: float = state[player].progress
	for c in ais:
		if c == player:
			continue
		var behind: float = pp - float(state[c].progress)
		ais[c].boost = 1.0 + clampf((behind - 70.0) / 700.0, 0.0, 0.025)


func _player_input(delta: float) -> void:
	var thr := 1.0 if hud.gas else 0.0
	var brk := 1.0 if hud.brake else 0.0
	var steer: float = hud.steer_input()
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		thr = 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		brk = 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		steer = -1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		steer = 1.0
	player.in_throttle = thr
	player.in_brake = brk
	player.in_steer = steer
	player.in_handbrake = 1.0 if Input.is_physical_key_pressed(KEY_SPACE) else 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_C:
				_cycle_cam()
			KEY_ESCAPE, KEY_P:
				_pause()
			KEY_R:
				_reset_player()
			KEY_E:
				player.shift_up()
			KEY_Q:
				player.shift_down()


func _go() -> void:
	phase = "racing"
	builder.set_start_lights(0)
	hud.set_lights(5, true)
	get_tree().create_timer(1.2).timeout.connect(func(): hud.set_lights(0))
	get_tree().create_timer(5.0).timeout.connect(hud.hide_hints)
	hud.show_message("Go", "", 1.0, UI.GOOD)
	get_node("/root/Sfx").ui("racing", "countdown_go", -4.0)
	go_time = 0.0
	race_time = 0.0
	for c in cars:
		c.frozen_input = false
		c.in_brake = 0.0
		state[c].lap_start = 0.0


func _lap_logic(c, st: Dictionary, s: float) -> void:
	if st.finished:
		return
	var L: float = track.length
	var prev: float = st.s
	if s > L * 0.45 and s < L * 0.55:
		st.half = true
	var crossed: bool = prev > L - 60.0 and s < 60.0 and c.speed > 0.0
	# trace for live delta (player only)
	if c == player and st.lap >= 1:
		var b := int(s / 10.0)
		var tr: PackedFloat32Array = st.trace
		if tr.size() <= b:
			while tr.size() <= b:
				tr.append(race_time - st.lap_start)
			st.trace = tr
	if not crossed:
		return
	if st.lap == 0:
		st.lap = 1
		st.half = false
		return
	if not st.half:
		return
	st.half = false
	var lt: float = race_time - st.lap_start
	st.last = lt
	st.lap_start = race_time
	if c == player and ghost:
		if ghost.lap_done(lt, cfg.car) and not autopilot:
			hud.show_message("New ghost", GameS.fmt_time(lt), 1.6, UI.ACCENT)
			get_node("/root/Sfx").ui("racing", "new_record", -8.0)
		ghost.begin()
	var is_best: bool = st.best <= 0.0 or lt < st.best
	if is_best:
		st.best = lt
		if c == player:
			st.best_trace = st.trace
	if c == player:
		st.trace = PackedFloat32Array()
		var laps: int = cfg.laps
		if cfg.mode == "tt" or cfg.mode == "practice":
			var medal := _medal(st.best)
			var names := ["", "Bronze", "Silver", "Gold"]
			hud.show_message(GameS.fmt_time(lt), ("Best lap  ·  " + names[medal]) if is_best and medal > 0 else ("Best lap" if is_best else ""), 2.4, UI.GOLD if is_best else UI.TEXT)
			if is_best:
				get_node("/root/Sfx").ui("racing", "best_time", -6.0)
		else:
			if st.lap + 1 == laps:
				hud.show_message("Final lap", GameS.fmt_time(lt), 2.2)
				get_node("/root/Sfx").ui("racing", "final_lap", -6.0)
			elif st.lap < laps:
				hud.show_message("Lap %d" % (st.lap + 1), GameS.fmt_time(lt) + ("  ·  Best" if is_best else ""), 1.8)
				get_node("/root/Sfx").ui("racing", "lap_complete", -8.0)
	st.lap += 1
	if autopilot:
		print("LAP %s lap->%d time %.2f lt %.2f" % [st.name, st.lap, race_time, lt])
	if st.lap > cfg.laps:
		st.finished = true
		st.finish = race_time
		finish_order.append(c)
		if c == player:
			_player_finish()


func _medal(t: float) -> int:
	if t <= 0.0 or tt_targets.is_empty():
		return 0
	var m := 0
	for k in 3:
		if t <= tt_targets[k]:
			m = k + 1
	return m


func _positions() -> void:
	var order := cars.duplicate()
	order.sort_custom(func(a, b):
		var sa: Dictionary = state[a]
		var sb: Dictionary = state[b]
		if sa.finished and sb.finished:
			return sa.finish < sb.finish
		if sa.finished != sb.finished:
			return sa.finished
		return sa.progress > sb.progress)
	_order = order
	for i in order.size():
		var st: Dictionary = state[order[i]]
		var old: int = st.get("pos", i + 1)
		st.pos = i + 1
		if order[i] == player and old != i + 1 and phase == "racing" and race_time > 3.0:
			get_node("/root/Sfx").ui("racing", "position_up" if i + 1 < old else "position_down", -12.0)
			hud.position_changed(i + 1 < old)
	# wrong way and stuck checks for the player
	var ps: Dictionary = state[player]
	var f: Vector3 = track.fwd[ps.idx]
	var heading: float = (-player.global_transform.basis.z).dot(f)
	if heading < -0.4 and player.speed_abs > 4.0 and not player_finished:
		_wrong_t += get_physics_process_delta_time()
		if _wrong_t > 1.2:
			_wrong_t = -2.0
			hud.show_message("Wrong way", "", 1.6, UI.BAD)
	else:
		_wrong_t = maxf(0.0, _wrong_t)
	if player.speed_abs < 1.0 or player.global_transform.basis.y.y < 0.4:
		_stuck_t += get_physics_process_delta_time()
	else:
		_stuck_t = 0.0


func can_reset() -> bool:
	return phase == "racing" and _stuck_t > 1.5


func _reset_player() -> void:
	if phase != "racing":
		return
	var i: int = track.idx(state[player].idx - 3)
	player.reset_to(track.pose(i, track.line[i]))
	_stuck_t = 0.0


func _on_player_impact(_c, strength: float, _pos: Vector3, _other) -> void:
	if phase != "racing":
		return
	if strength > 0.03:
		contacts += 1
		if cfg.mode == "clean" and contacts == 1:
			hud.show_message("Contact", "Clean race bonus lost", 2.0, UI.BAD)
	cam.shake(clampf(strength * 0.8, 0.05, 0.6))
	if game.setting("haptics"):
		Input.vibrate_handheld(int(30 + strength * 120))


func player_info() -> Dictionary:
	var st: Dictionary = state.get(player, {})
	var lap_time := 0.0
	if phase == "racing" or phase == "finished":
		lap_time = race_time - st.get("lap_start", 0.0) if st.get("lap", 0) >= 1 else race_time
	var delta := 0.0
	var dv := false
	var bt: PackedFloat32Array = st.get("best_trace", PackedFloat32Array())
	var tr: PackedFloat32Array = st.get("trace", PackedFloat32Array())
	if not bt.is_empty() and tr.size() > 3 and tr.size() <= bt.size():
		delta = tr[tr.size() - 1] - bt[tr.size() - 1]
		dv = true
	# time to the cars either side in the running order, from the distance and our pace
	var ahead := -1.0
	var behind := -1.0
	var pi := _order.find(player)
	if pi >= 0 and phase == "racing" and not player_finished:
		var pace: float = maxf(player.speed_abs, 12.0)
		if pi > 0 and not state[_order[pi - 1]].finished:
			ahead = (float(state[_order[pi - 1]].progress) - float(st.progress)) / pace
		if pi < _order.size() - 1:
			behind = (float(st.progress) - float(state[_order[pi + 1]].progress)) / pace
	return {"pos": st.get("pos", 1), "count": cars.size(), "lap": maxi(1, st.get("lap", 1)), "laps": cfg.laps,
		"lap_time": lap_time if not player_finished else st.get("last", 0.0), "best": st.get("best", 0.0), "delta": delta, "delta_valid": dv,
		"ahead": ahead, "behind": behind}


func _mode_line() -> String:
	match cfg.mode:
		"tt":
			return "Bronze %s  ·  Silver %s  ·  Gold %s" % [GameS.fmt_time(tt_targets[0]), GameS.fmt_time(tt_targets[1]), GameS.fmt_time(tt_targets[2])]
		"practice":
			return "Practice  ·  %d laps" % cfg.laps
		"overtake":
			return "Finish in the top %d" % cfg.goal
		"clean":
			return "Top %d, no contact" % cfg.goal
		"duel":
			return "Beat " + cfg.field[0].name
		"champ":
			return "Round %d of %d" % [cfg.round + 1, game.event(cfg.event).tracks.size()]
	return "%d laps" % cfg.laps


var _shot_cfg := []
var _shot_next := 0.0
var _shot_n := 0
var _shot_pending := false


func _shots(delta: float) -> void:
	if _shot_cfg.is_empty():
		var e := OS.get_environment("APEX_SHOTS")
		if e == "":
			return
		var a := e.split(":")
		_shot_cfg = [float(a[0]), float(a[1]), float(a[2])]
		_shot_next = _shot_cfg[0]
		Engine.max_physics_steps_per_frame = 16
		DirAccess.make_dir_recursive_absolute("/tmp/shots")
		var f := OS.get_environment("APEX_FOLLOW")
		if f != "":
			for c in cars:
				if c.name == f:
					cam.target = c
					cam.snap()
	var vp := get_viewport()
	if _shot_pending:
		_shot_pending = false
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("/tmp/shots/shot_%04d.png" % _shot_n)
		print("SHOT ", _shot_n, " t ", snappedf(race_time, 0.1), "  draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			" objects ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			" prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			" vram MB ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
		_shot_n += 1
		return
	var t := race_time if phase in ["racing", "finished"] else -1.0
	var want: bool = t >= _shot_next and t <= _shot_cfg[1]
	vp.disable_3d = not want and t < _shot_cfg[1]
	if want:
		_shot_pending = true
		_shot_next += _shot_cfg[2]
		if OS.get_environment("APEX_LOOK") != "":
			cam.look_hold = true
			cam.look_yaw = wrapf(_shot_n * float(OS.get_environment("APEX_LOOK")), -PI, PI)
	if t > _shot_cfg[1]:
		get_tree().quit()


func _process(delta: float) -> void:
	if phase == "loading":
		return
	_shots(delta)
	if _ui_test_on and phase == "racing":
		_ui_test()
	if rline and player:
		rline.update(state[player].s, player.speed)
	if ghost and player and phase in ["racing", "finished"] and not state[player].finished:
		ghost.show_at(race_time - state[player].lap_start)
	for c in cars:
		RaceFx.update_car_fx(c)
	if rain:
		RaceFx.update_rain(rain, cam, cam.target if cam else player)
	# smoke, skids, nearest engines
	for c in cars:
		var sm: GPUParticles3D = c.get_meta("smoke")
		sm.emitting = c.skid > 0.35 and c.grounded >= 2
		skids.track_car(c)
	_audio_t -= delta
	if _audio_t <= 0.0:
		_audio_t = 0.4
		var others := cars.filter(func(x): return x != player)
		others.sort_custom(func(a, b): return a.global_position.distance_squared_to(cam.global_position) < b.global_position.distance_squared_to(cam.global_position))
		for i in others.size():
			others[i].get_meta("audio").set_active(i < 3)
	if player_finished and phase == "finished" and results_ui == null:
		finish_t -= delta
		if finish_t <= 0.0:
			_show_results()


# ------------------------------------------------------------------ finish
func _player_finish() -> void:
	player_finished = true
	phase = "finished"
	finish_t = 3.0
	var st: Dictionary = state[player]
	get_node("/root/Sfx").ui("racing", "race_finish", -4.0)
	if cfg.mode == "tt" or cfg.mode == "practice":
		var medal := _medal(st.best)
		hud.show_message(["Session over", "Bronze", "Silver", "Gold"][medal], "Best lap " + GameS.fmt_time(st.best), 3.0, [UI.TEXT, UI.BRONZE, UI.SILVER, UI.GOLD][medal])
	else:
		var p: int = st.pos
		hud.show_message("P%d" % p, "Finished", 3.0, UI.GOLD if p == 1 else UI.TEXT)


func _classification() -> Array:
	var rows := []
	for c in cars:
		var st: Dictionary = state[c]
		var t: float = st.finish
		if not st.finished:
			# project the finish from current pace
			var total: float = cfg.laps * track.length
			var done := maxf(st.progress, 1.0)
			var pace := done / maxf(race_time, 1.0)
			t = race_time + maxf(total - done, 0.0) / maxf(pace, 5.0)
		rows.append({"name": st.name, "car": c.display_name, "time": t, "best": st.best, "player": c == player})
	rows.sort_custom(func(a, b): return a.time < b.time)
	for i in rows.size():
		rows[i].pos = i + 1
	return rows


func _show_results() -> void:
	var rows := _classification()
	var ppos := 0
	for r in rows:
		if r.player:
			ppos = r.pos
	var st: Dictionary = state[player]
	var fastest = st.best > 0.0
	for c in cars:
		if c != player and state[c].best > 0.0 and state[c].best < st.best:
			fastest = false
	var res := {"position": ppos if not (cfg.mode in ["tt", "practice"]) else 0, "best_lap": st.best, "damage": player.damage.duplicate(),
		"contacts": contacts, "medal": _medal(st.best), "order": rows, "distance": st.progress, "grid": grid_pos,
		"fastest": fastest and cars.size() > 1}
	if OS.get_environment("APEX_TEST") != "":
		for r in rows:
			print("RESULT P%d %-14s %-32s time %s best %s" % [r.pos, r.name, r.car, GameS.fmt_time(r.time), GameS.fmt_time(r.best)])
		print("PLAYER contacts ", contacts, " damage ", player.damage)
		if OS.get_environment("APEX_RESULTS") == "":
			get_tree().quit()
			return
	var out: Dictionary = game.finish_race(res) if cfg.mode != "practice" else {"earned": 0, "notes": [], "success": false, "champ": {}, "repair": game.repair_cost(cfg.car)}
	results_ui = _results_panel(rows, out)
	overlay.add_child(results_ui)
	if out.get("level_up", false) or "New class record" in out.get("notes", []):
		get_tree().create_timer(0.6).timeout.connect(func(): get_node("/root/Sfx").ui("racing", "new_record", -6.0))
	elif not out.get("goals", []).is_empty():
		get_tree().create_timer(0.6).timeout.connect(func(): get_node("/root/Sfx").ui("racing", "checkpoint", -6.0))
	if OS.get_environment("APEX_RESULTS") != "":
		print("RESULTS ", out)
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/results.png")
		get_tree().quit()


func _results_panel(rows: Array, out: Dictionary) -> Control:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.045, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.theme = UI.theme()
	var p := UI.panel(Vector4(32, 26, 32, 26))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.custom_minimum_size = Vector2(860, 0)
	p.position = Vector2(-430, -300)
	bg.add_child(p)
	var v := UI.vbox(12)
	p.add_child(v)
	var head := UI.hbox()
	var hv := UI.vbox(2)
	hv.add_child(UI.caps(game.tracks[cfg.track].name, 13))
	var title := "Results"
	if cfg.mode == "tt":
		title = ["No medal", "Bronze", "Silver", "Gold"][_medal(state[player].best)]
	elif cfg.mode == "champ" and out.champ.has("final"):
		title = "Championship P%d" % out.champ.final
	elif cfg.mode in ["overtake", "clean", "duel", "race"] and cfg.event != "":
		title = "Success" if out.success else "Not this time"
	hv.add_child(UI.heading(title, 44))
	head.add_child(hv)
	head.add_child(UI.spacer(0, 0, true))
	var mv := UI.vbox(0)
	mv.add_child(UI.caps("Earned", 12))
	var earned_l := UI.money(0, 40, UI.GOOD if out.earned > 0 else UI.MUTED)
	mv.add_child(earned_l)
	UI.count_to(earned_l, 0.0, float(out.earned), func(x: float): return "$" + GameS.fmt_money(int(round(x))), 1.1)
	head.add_child(mv)
	v.add_child(head)
	v.add_child(UI.rule())
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 300)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := UI.vbox(2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	v.add_child(sc)
	var leader: float = rows[0].time
	for r in rows:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.06) if r.player else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, Vector4(10, 6, 10, 6)))
		var h := UI.hbox(14)
		row.add_child(h)
		var pl := UI.label(str(r.pos), 22, UI.ACCENT if r.player else UI.TEXT, UI.display(700))
		pl.custom_minimum_size = Vector2(34, 0)
		h.add_child(pl)
		var nl := UI.label(r.name, 17, UI.TEXT, UI.body(600))
		nl.custom_minimum_size = Vector2(170, 0)
		h.add_child(nl)
		var cl := UI.label(r.car, 15, UI.MUTED)
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cl.clip_text = true
		h.add_child(cl)
		h.add_child(UI.label("Best " + GameS.fmt_time(r.best), 14, UI.MUTED))
		var tl := UI.label(GameS.fmt_time(r.time) if r.pos == 1 else "+%.3f" % (r.time - leader), 17, UI.TEXT, UI.display(600))
		tl.custom_minimum_size = Vector2(110, 0)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(tl)
		list.add_child(row)
	if out.notes.size() > 2:
		sc.custom_minimum_size = Vector2(0, maxf(180.0, 300.0 - out.notes.size() * 22.0))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 22)
	flow.add_theme_constant_override("v_separation", 2)
	for n in out.notes:
		flow.add_child(UI.label(n, 15, UI.GOLD))
	v.add_child(flow)
	UI.stagger(list, 0.045, 0.3, 0.15)
	UI.stagger(flow, 0.08, 0.3, 0.15 + rows.size() * 0.045)
	if out.has("xp"):
		var xh := UI.hbox(12)
		xh.add_child(UI.caps("Driver level %d" % out.level, 12, UI.ACCENT if out.level_up else UI.MUTED))
		var bar := Control.new()
		bar.custom_minimum_size = Vector2(220, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var prog: float = game.level_progress()
		var shown := {"p": 0.0 if out.level_up else maxf(prog - 0.25, 0.0)}
		bar.draw.connect(func():
			bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.1))
			bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * shown.p, bar.size.y)), UI.ACCENT))
		var bt := bar.create_tween()
		bt.tween_interval(0.5)
		bt.tween_method(func(x: float):
			shown.p = x
			bar.queue_redraw(), shown.p, prog, 0.9).set_trans(UI.TRANS).set_ease(UI.EASE)
		xh.add_child(bar)
		xh.add_child(UI.label("+%d XP" % out.xp, 14, UI.TEXT, UI.body(600)))
		v.add_child(xh)
	if out.get("repair", 0) > 0:
		v.add_child(UI.label("Repairs needed: $%s (in the garage)" % GameS.fmt_money(out.repair), 15, UI.BAD))
	var bh := UI.hbox(12)
	bh.alignment = BoxContainer.ALIGNMENT_END
	if cfg.mode != "champ":
		bh.add_child(UI.button("Retry", _retry, false, 160))
	if cfg.mode == "champ" and not out.champ.has("final"):
		bh.add_child(UI.button("Next round", func(): game.start_event(game.event(cfg.event)), true, 220))
	bh.add_child(UI.button("Continue", _to_menu, cfg.mode != "champ" or out.champ.has("final"), 200))
	v.add_child(bh)
	UI.fade_in(bg, 0.3)
	_rise.call_deferred(p)
	return bg


func _rise(p: Control) -> void:
	if is_instance_valid(p):
		p.pivot_offset = p.size * 0.5
		p.scale = Vector2.ONE * 0.97
		var tw := p.create_tween()
		tw.tween_property(p, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(UI.EASE)


func _retry() -> void:
	if cfg.mode == "champ":
		_to_menu()
		return
	game.go_scene("res://scenes/race.tscn")


func _to_menu() -> void:
	game.go_scene("res://scenes/menu.tscn")


## Test hook: drive the in-race controls (camera, pause menu, pads, swipe look, reset, quit).
func _ui_test() -> void:
	var t := race_time
	if _ui_step == 0 and t > 2.0:
		_ui_step = 1
		for i in 4:
			_cycle_cam()
			print("UI camera -> ", Cam.MODES[cam.mode])
		var labels := []
		_pause()
		for b in paused_ui.find_children("*", "Button", true, false):
			labels.append(b.text)
		print("UI pause menu: ", labels)
		for b in paused_ui.find_children("*", "Button", true, false):
			if b.text.to_upper() == "RESUME":
				b.pressed.emit()
		print("UI resumed paused=", get_tree().paused, " ui=", paused_ui)
	elif _ui_step == 1 and t > 3.0:
		_ui_step = 2
		# touch the pads and swipe the middle of the screen
		for pad in ["gas", "brake", "left", "right"]:
			if hud.pads.has(pad):
				var ev := InputEventScreenTouch.new()
				ev.index = 3
				ev.position = hud.pads[pad].get_global_rect().get_center()
				ev.pressed = true
				hud._input(ev)
				var on: bool = {"gas": hud.gas, "brake": hud.brake, "left": hud.steer_l, "right": hud.steer_r}[pad]
				ev.pressed = false
				hud._input(ev)
				print("UI pad ", pad, " pressed=", on)
		var vs := get_viewport().get_visible_rect().size
		var down := InputEventScreenTouch.new()
		down.index = 5
		down.position = vs * 0.5
		down.pressed = true
		hud._input(down)
		var drag := InputEventScreenDrag.new()
		drag.index = 5
		drag.position = vs * 0.5 + Vector2(200, 0)
		drag.relative = Vector2(200, 40)
		hud._input(drag)
		print("UI swipe look yaw=", snappedf(cam.look_yaw, 0.01), " hold=", cam.look_hold)
		down.pressed = false
		hud._input(down)
	elif _ui_step == 2 and t > 5.0:
		_ui_step = 3
		print("UI look after release hold=", cam.look_hold, " yaw=", snappedf(cam.look_yaw, 0.01))
		_reset_player()
		print("UI reset done")
	elif _ui_step == 3 and t > 6.0:
		_ui_step = 4
		player.damage.body = 0.25
		_pause()
		for b in paused_ui.find_children("*", "Button", true, false):
			if b.text.to_upper() in ["QUIT TO MENU", "RETIRE FROM ROUND"]:
				print("UI pressing ", b.text)
				var tree := get_tree()
				if OS.get_environment("APEX_TEST") != "":
					tree.create_timer(2.0).timeout.connect(tree.quit)
				b.pressed.emit()
				break
		# a championship asks first
		for b in paused_ui.find_children("*", "Button", true, false):
			if is_instance_valid(b) and b.text.to_upper() == "RETIRE":
				print("UI confirming RETIRE")
				b.pressed.emit()


# ------------------------------------------------------------------ pause & camera
func _cycle_cam() -> void:
	cam.mode = (cam.mode + 1) % 4
	cam.snap()
	game.set_setting("camera", cam.mode)


func _pause() -> void:
	if paused_ui or results_ui:
		return
	get_tree().paused = true
	paused_ui = ColorRect.new()
	(paused_ui as ColorRect).color = Color(0.02, 0.025, 0.035, 0.75)
	paused_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	paused_ui.theme = UI.theme()
	paused_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.add_child(paused_ui)
	var v := UI.vbox(12)
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.position = Vector2(-160, -170)
	v.custom_minimum_size = Vector2(320, 0)
	paused_ui.add_child(v)
	v.add_child(UI.heading("Paused", 48))
	v.add_child(UI.button("Resume", _resume, true))
	if cfg.mode != "champ":
		v.add_child(UI.button("Restart", func(): game.go_scene("res://scenes/race.tscn")))
	if hud.tilt:
		v.add_child(UI.button("Recenter tilt", func():
			hud.recenter_tilt()
			_resume()))
	var line := "Assists: %s%s%s" % ["ABS " if player.abs_on else "", "TC " if player.tc_on else "", "Steer" if player.steer_assist else ""]
	v.add_child(UI.label(line, 14, UI.MUTED))
	if cfg.mode == "champ" and phase in ["intro", "lights", "racing"]:
		v.add_child(UI.button("Retire from round", _confirm_retire))
	else:
		v.add_child(UI.button("Quit to menu", _quit_race))
	UI.fade_in(paused_ui, 0.15)


## Leaving mid-race: the damage taken so far stays on the car.
func _quit_race() -> void:
	_keep_damage()
	_to_menu()


func _keep_damage() -> void:
	if player and game.owned(cfg.car) and player.damage_enabled and not player_finished:
		game.save.owned[cfg.car].damage = player.damage.duplicate()
		game.save_game()


## In a championship, leaving a round is a retirement: no points, and the season moves on.
func _confirm_retire() -> void:
	var v := UI.vbox(12)
	for c in paused_ui.get_children():
		c.queue_free()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.position = Vector2(-210, -130)
	v.custom_minimum_size = Vector2(420, 0)
	paused_ui.add_child(v)
	v.add_child(UI.heading("Retire?", 44))
	var l := UI.label("You score no points this round and the championship moves on. Damage stays on the car.", 16, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	var h := UI.hbox(10)
	h.add_child(UI.button("Keep racing", _resume, true, 190))
	h.add_child(UI.button("Retire", _retire, false, 190))
	v.add_child(h)


func _retire() -> void:
	get_tree().paused = false
	_keep_damage()
	var rows := []
	for r in _classification():
		if not r.player:
			rows.append(r)
	for i in rows.size():
		rows[i].pos = i + 1
	game.finish_race({"position": 0, "best_lap": 0.0, "damage": player.damage.duplicate(), "contacts": contacts, "medal": 0,
		"order": rows, "distance": maxf(state[player].progress, 0.0), "grid": grid_pos, "fastest": false})
	_to_menu()


func _resume() -> void:
	get_tree().paused = false
	if paused_ui:
		paused_ui.queue_free()
		paused_ui = null


func _exit_tree() -> void:
	# stop particle systems before their nodes leave the tree
	if rain:
		rain.emitting = false
		rain.queue_free()
		rain = null
	for c in cars:
		for m in ["spray", "sparks", "smoke"]:
			if c.has_meta(m):
				var p: GPUParticles3D = c.get_meta(m)
				p.emitting = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase == "racing":
		_pause()
