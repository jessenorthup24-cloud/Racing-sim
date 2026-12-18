extends Node3D
const Prof := preload("res://scripts/prof.gd")
## A race weekend in one scene: builds the circuit, grids the field, runs the start lights,
## counts laps and positions, drives the AI, and hands the result back to the career.

const DriverStyle = preload("res://scripts/driver_style.gd")
const TrackData = preload("res://scripts/track_data.gd")
const Builder = preload("res://scripts/track_builder.gd")
const Emblems := preload("res://scripts/emblems.gd")
const CarScript = preload("res://scripts/car.gd")
const AI = preload("res://scripts/ai_driver.gd")
const CarAudio = preload("res://scripts/car_audio.gd")
const Hud = preload("res://scripts/hud.gd")
const LensFx = preload("res://scripts/lens_fx.gd")
const CarShadow = preload("res://scripts/car_shadow.gd")
const Cam = preload("res://scripts/camera_rig.gd")
const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const RaceFx = preload("res://scripts/race_fx.gd")
const Ghost = preload("res://scripts/ghost.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")
const Variants = preload("res://scripts/variants.gd")
const StyleFx = preload("res://scripts/style_fx.gd")
const Shaders = preload("res://scripts/shaders.gd")
const Toon = preload("res://scripts/toon.gd")
const DriftMode = preload("res://scripts/drift_mode.gd")
const DragMode = preload("res://scripts/drag_mode.gd")
const CarGlow = preload("res://scripts/car_glow.gd")
const Haptics = preload("res://scripts/haptics.gd")
const StuntPark = preload("res://scripts/stunt_park.gd")
const OffroadPark = preload("res://scripts/offroad_park.gd")
const FreewayMode = preload("res://scripts/freeway_mode.gd")
const WET_GRIP := 0.8
const TT_BRONZE := 1.13
const TT_SILVER := 1.075
const TT_GOLD := 1.035
const PIT_SPEED := 16.7    # 60 km/h in the pit lane
const PIT_BOX := 140.0     # metres past the line where the crew waits
const PIT_END := 320.0     # pit exit
const PIT_TIME := 4.2      # seconds stationary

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
var _end_at := float(OS.get_environment("APEX_ENDAT")) if OS.get_environment("APEX_ENDAT") != "" else 0.0
var go_time := 0.0
var lights_t := 0.0
var lights_n := 0
var hold := 0.0
var finish_order: Array = []
var player_finished := false
var radio                  # Dee on the radio (update 62)
var rivals                 # grudges, the nemesis and rivals who learn your braking (update 104)
var crowd_fx               # the crowd reacts (update 63)
var haptics = Haptics.new()   # phone vibration: hits, crashes, kerbs, slides (update 110)
var _audible: Array = []   # rivals whose sound is on (update 64)
var track_life             # helicopter and night fireworks (update 65)
var finish_t := 0.0
var contacts := 0
var tt_targets := []
var skids
var _audio_t := 0.0
var _wrong_t := 0.0
var _stuck_t := 0.0
var _flip_t := 0.0     # player on its roof or side, for the auto reset
var _good_idx := -1    # last sample the player drove cleanly through, where a reset puts it
var _reset_cool := 0.0
var _reset_req := false
var paused_ui: Control
var _settings_seen := false   # the pause menu's settings were opened; apply them on resume
var results_ui: Control
var overlay: CanvasLayer
var loading: Control
var _headless := false
var autopilot := false
var await_launch := false   # Manual with paddles (build 154): in neutral after the green until + is tapped
var _launched_at := -1.0
var _traj: FileAccess   # set by tools: the AI drives the player's car
var rline: Node3D
var photo   # pause menu photo mode (update 69)
var grid_pos := 1
var passes := 0   # on-track position changes (test log)
var top_kmh := 0.0   # trophy cards (build 142): the player's top speed and nitrous shots this race
var nos_used := 0
var _order: Array = []
var ghost: Node3D
var wet := false
var rain: GPUParticles3D
var speed_lines: ShaderMaterial
var trails = null
var _q := 1
var _win_shot := float(OS.get_environment("APEX_WINSHOT")) if OS.get_environment("APEX_WINSHOT") != "" else 0.0
var _wlog: FileAccess
var _wlog_on := OS.get_environment("APEX_WLOG") != ""
var _ui_test_on := OS.get_environment("APEX_UI_TEST") != ""
var _hitlog := OS.get_environment("APEX_HITLOG") != ""
var _flip_at := float(OS.get_environment("APEX_FLIPT").get_slice(",", 0)) if OS.get_environment("APEX_FLIPT") != "" else -1.0
var _flip_log := 0.0
var _street_lights: Array = []
var _street_t := 0.0
var _ui_step := 0
var rewind            # rolls the race back a few seconds (not in time trials)
var _phase_before := "racing"
var _pad_look := false
var tyres_on := false
# nitrous (build 82): in races, test drives and drag runs; not in hot laps, practice or drift
# events, whose targets were set without it. Update 83: two uses a race, the bottle refilling by
# itself over 45 s after the first (Jesse); one use in a drag race
var nitrous := false
var _t_launch := OS.get_environment("APEX_LAUNCH")   # test hooks, read once
var _t_nos := OS.get_environment("APEX_NOSTEST")
var drift_mode = null   # drift events: the scoring, clock and readout
var stunt = null        # Stunt Park (build 117): the ramps, jumps and Only Up climb in the lot
var _force_smoke := OS.get_environment("APEX_FORCESMOKE") != ""   # test hook: the player always smokes
var skill = null        # style points chain in races: drift, overtakes, racing line (update 74)
var tt_ideal_cum := PackedFloat32Array()   # a route's ideal time from the start to each sample
var drag_mode = null    # drag runs: the strip, the shifts and the timing (build 33)
var _back_key := false   # M or D-pad down held: looking behind (update 101)
var replay     # tyre wear and pit stops (endurance events, 5+ lap races)
var _spin_test := float(OS.get_environment("APEX_SPIN_AT")) if OS.get_environment("APEX_SPIN_AT") != "" else -1.0
var _rw_test := float(OS.get_environment("APEX_REWIND_AT")) if OS.get_environment("APEX_REWIND_AT") != "" else -1.0


func _ready() -> void:
	if Prof.on:
		# test hook (APEX_PERFLOG): time the physics server's own step (Jolt, contacts, callbacks)
		# as the gap between the last script and the first script of the next step in one frame
		var m0 := _StepMark.new()
		m0.first = true
		m0.process_physics_priority = -1000000
		add_child(m0)
		var m1 := _StepMark.new()
		m1.process_physics_priority = 1000000
		add_child(m1)
	game = get_node("/root/Game")
	cfg = game.pending
	if cfg.is_empty():
		cfg = {"mode": "quick", "track": "riviera", "laps": 2, "car": game.cars[0].id, "field": game.opponents(game.cars[0].id, 7, 0.9, 1), "grid": "mid", "reward": 1000, "cls": "D", "goal": 0, "round": 0}
	_headless = DisplayServer.get_name() == "headless"
	if OS.get_environment("APEX_TEST") != "":
		autopilot = OS.get_environment("APEX_PADDLETEST") == ""
		if not autopilot:
			game.save.settings["auto_gears"] = false
			game.save.settings["paddles"] = true
		if OS.get_environment("APEX_SEED") != "":
			seed(int(OS.get_environment("APEX_SEED")))
		var e := func(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
		cfg = cfg.duplicate()
		cfg.track = e.call("APEX_TRACK", "riviera")
		cfg.car = e.call("APEX_CAR", cfg.car)
		cfg.laps = int(e.call("APEX_LAPS", "2"))
		cfg.mode = e.call("APEX_MODE", "quick")
		cfg.event = e.call("APEX_EVENT", "")
		cfg.goal = int(e.call("APEX_GOAL", "3"))
		cfg.weather = e.call("APEX_WEATHER", "dry")
		if OS.get_environment("APEX_NEMESIS") != "":
			# test hook (build 150): a driver of the field as your nemesis, one win into the feud
			var nmz := OS.get_environment("APEX_NEMESIS")
			game.save.rivals[nmz] = {"g": 0.7, "hits": 2, "passes": 1, "beaten": 1, "lost": 1, "races": 4}
			game.save.nemesis = nmz
			game.save.feud = game.new_feud(nmz, "D")
			game.save.feud.wins = 1
		var nf := int(e.call("APEX_FIELD", "7"))
		if OS.get_environment("APEX_KEEP_FIELD") == "":
			cfg.field = game.opponents(cfg.car, nf, 0.92, 5)
		if not game.owned(cfg.car):
			game.save.owned[cfg.car] = {"upgrades": {}, "tune": {}, "damage": {}}
		if OS.get_environment("APEX_PRESET") != "":
			# a test race on one of the car's tuning presets (0 Stock .. 4 Top speed)
			game.save.owned[cfg.car].tune = Perf.preset_tune(game.base(cfg.car), int(OS.get_environment("APEX_PRESET")), 0.0)
		cfg.reward = 4000
		cfg.weather = cfg.get("weather", "dry")
		cfg.tyres = OS.get_environment("APEX_TYRES") != ""
		cfg.time = e.call("APEX_TIME", "")
		cfg.erase("variant")
		if OS.get_environment("APEX_DRIFT") != "":
			# a drift event by id, as the Drift page starts it
			var de: Dictionary = game.drift_event(OS.get_environment("APEX_DRIFT"))
			cfg.mode = "drift"
			cfg.drift = de.id
			cfg.track = de.track
			cfg.time = de.time
			cfg.weather = de.weather
			cfg.secs = int(e.call("APEX_SECS", str(de.secs)))
			cfg.targets = de.targets
			cfg.field = []
			cfg.laps = 99
			cfg.reward = de.reward
		if OS.get_environment("APEX_DRAG") != "":
			# a drag run by id, as the Drag page starts it
			var ge: Dictionary = game.drag_event(OS.get_environment("APEX_DRAG"))
			cfg.mode = "drag"
			cfg.drag = ge.id
			cfg.track = "dragway"
			cfg.time = ge.time
			cfg.weather = "dry"
			cfg.dist = ge.dist
			cfg.field = [game.drag_rival(ge, cfg.car)]
			cfg.laps = 1
			cfg.reward = ge.reward
			cfg.cls = ge.cls
		game.pending = cfg
	if not cfg.has("variant"):
		# an older hand-off with no time of day: the circuit's own, as chosen weather
		game.pending = cfg
		game._set_variant()
		cfg = game.pending
	overlay = CanvasLayer.new()
	overlay.layer = 10
	add_child(overlay)
	var relay := preload("res://scripts/input_relay.gd").new()
	add_child(relay)
	relay.got.connect(_always_input)
	add_child(preload("res://scripts/touch_scroll.gd").new())
	_show_loading()
	await get_tree().process_frame
	await get_tree().process_frame
	if OS.get_environment("APEX_LOADSHOT") != "":
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/loading.png")
	_build()
	await _warm_up()
	_reveal()
	if OS.get_environment("APEX_LOOKBACK") != "":
		_test_look_back()
	if OS.get_environment("APEX_PAUSESHOT") != "":
		# a picture of the pause menu a few seconds into the race, then quit
		if OS.get_environment("APEX_PAUSEAT") != "":
			# race seconds, not real ones: the test renderer runs well below real time
			while race_time < float(OS.get_environment("APEX_PAUSEAT")):
				await get_tree().process_frame
		else:
			await get_tree().create_timer(9.0, true, false, true).timeout
		_pause()
		await get_tree().create_timer(0.8, true, false, true).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/pause.png")
		print("PAUSE player kmh %.0f skid %.2f smoke %s trails %s" % [player.speed_abs * 3.6, player.skid, player.get_meta("smoke").emitting, trails != null])
		if OS.get_environment("APEX_PAUSESHOT") == "credits":
			# test hook (build 153): the Credits page from the pause menu
			_pause_credits()
			await get_tree().create_timer(0.5, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/pause_credits.png")
			print("CREDITS SHOT saved")
		if OS.get_environment("APEX_PAUSESHOT") == "tile":
			# test hook (Race screen pictures, build 113): a clean photo mode frame of car
			# APEX_TILECAR (place in the car list, 0 = you) from APEX_TILECAM
			# "yaw,dist,height,aim,fov" (several split by ;), saved without the logo to APEX_TILEOUT_<n>.png
			_pause_photo()
			photo._toggle_bare()
			photo._hint.modulate.a = 0.0
			var tgt = cars[clampi(int(OS.get_environment("APEX_TILECAR")), 0, cars.size() - 1)] if OS.get_environment("APEX_TILECAR") != "" else player
			photo.watch_i = cars.find(tgt)
			photo._blur = int(OS.get_environment("APEX_TILEBLUR")) if OS.get_environment("APEX_TILEBLUR") != "" else 1
			var tb: Basis = tgt.global_transform.basis
			var views := (OS.get_environment("APEX_TILECAM") if OS.get_environment("APEX_TILECAM") != "" else "1.1,6.5,1.6,0.6,42").split(";")
			for vi in views.size():
				var tc: Array = views[vi].split(",")
				photo._free.cam.global_position = tgt.global_position + (tb.z.rotated(Vector3.UP, float(tc[0]))) * float(tc[1]) + Vector3.UP * float(tc[2])
				photo._free.fov = float(tc[4])
				photo._free.aim(tgt.global_position + Vector3.UP * float(tc[3]))
				photo._free._apply()
				photo._fx(true)
				await get_tree().create_timer(0.6, true, false, true).timeout
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s_%d.png" % [OS.get_environment("APEX_TILEOUT") if OS.get_environment("APEX_TILEOUT") != "" else "/tmp/tile", vi])
			print("TILE SHOT saved, car ", tgt.name, " kmh %.0f" % (tgt.speed_abs * 3.6))
		if OS.get_environment("APEX_PAUSESHOT") == "photo":
			# photo mode from the pause menu: orbit a little, save a photo, picture the controls
			_pause_photo()
			# test: put the free camera round the car at this angle, looking at it
			var ya := float(OS.get_environment("APEX_PHOTOYAW")) if OS.get_environment("APEX_PHOTOYAW") != "" else 1.1
			var pb: Basis = player.global_transform.basis
			photo._free.cam.global_position = player.global_position + (pb.z.rotated(Vector3.UP, ya)) * 6.5 + Vector3.UP * 1.6
			photo._free.aim(player.global_position + Vector3.UP * 0.6)
			if OS.get_environment("APEX_PHOTONOBLUR") == "":
				photo._cycle_blur()
			await get_tree().create_timer(0.3, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/pause_photo_ui0.png")
			await get_tree().create_timer(2.5, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/pause_photo_ui.png")
			await photo._save()
			await get_tree().create_timer(0.4, true, false, true).timeout
			photo.stop()
			await get_tree().create_timer(0.5, true, false, true).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/pause_after.png")
		get_tree().quit()


## Take the loading screen away and start the fly-round.
func _reveal() -> void:
	var ld := loading
	var lt := ld.create_tween()
	lt.tween_property(ld, "modulate:a", 0.0, 0.45).set_trans(UI.TRANS).set_ease(UI.EASE)
	lt.tween_callback(ld.queue_free)
	phase = "intro"


## Load-in warm-up (update 57; Jesse: the dips came "especially when first loading in"). The
## first time the phone draws a material, a particle effect or a stretch of the circuit it has to
## build the shader for it, and that showed as stutter in the first seconds of the fly-round and
## the race. Now, still under the loading screen, a few frames are drawn with every effect showing
## (tyre smoke, sparks, spray, the hit flash, speed lines, skid marks, lamps) and the camera looking
## round the circuit, so the building happens here instead.
func _warm_up() -> void:
	if _headless or OS.get_environment("APEX_NOWARM") != "":
		return
	var t0 := Time.get_ticks_msec()
	# the win confetti is made only at the finish; build its shaders now too, out of sight of
	# the player (perf pass, build 80: it was a stutter as you crossed the line in first)
	var fw_warm := preload("res://scripts/fireworks.gd").new()
	add_child(fw_warm)
	fw_warm.setup(track, player, _q, true)
	fw_warm.set_process(false)
	# the big race messages and Dee's radio card draw their letters for the first time at the
	# green light, which cost a stutter; draw every letter once now, under the loading screen
	var abc := "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789 .,!?'·:"
	hud.show_message(abc, abc, 0.05)
	if radio:
		radio._show(abc, abc.to_upper())
	hud.warm_glyphs("▲▼−+%/ " + abc)
	# and the sounds of the start and the race, loaded from storage now rather than when first heard
	for nm in ["countdown_beep", "countdown_go", "position_up", "position_down", "position_lost", "lap_complete", "final_lap",
			"race_finish", "best_time", "checkpoint", "new_record", "firework_launch", "firework_crackle", "cash_tick", "cash_in"]:
		CarAudio.stream("racing", nm)
	# the one-shot car sounds too: crashes, gear changes, backfires (a first crash was a stutter)
	for folder in ["crashes", "driving", "tyres"]:
		var seen := {}
		for f in DirAccess.get_files_at("res://assets/sfx/" + folder):
			var base := f.trim_suffix(".import").trim_suffix(".remap")
			if base.ends_with(".ogg") and not base.ends_with("_loop.ogg") and not seen.has(base):
				seen[base] = true
				CarAudio.stream(folder, base.trim_suffix(".ogg"))
	var shown: Array = []
	var parts: Array = []
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.push_back(ch)
		if n is GPUParticles3D or n is CPUParticles3D:
			parts.append([n, n.emitting, n.visible])
			n.visible = true
			n.emitting = true
		elif n is GeometryInstance3D and not n.visible:
			shown.append(n)
			n.visible = true
	var lines_rect: CanvasItem = speed_lines.get_meta("rect") if speed_lines else null
	if lines_rect:
		lines_rect.visible = true
		speed_lines.set_shader_parameter("amount", 0.6)
	var skid_n := -1
	if skids and skids.multimesh and skids.multimesh.instance_count > 0:
		skid_n = skids.multimesh.visible_instance_count
		skids.multimesh.visible_instance_count = 1
	for c in cars:
		if c.lamps:
			c.lamps.update(1.0, true)
	cam.set_physics_process(false)
	var keep_xf := cam.global_transform
	var keep_fov := cam.fov
	cam.fov = 70.0
	# two frames on the grid with everything going, then a look round the circuit both ways
	var views: Array = [null, null]
	var n_pts: int = track.pts.size()
	for k in 8:
		var i: int = int(float(k) / 8.0 * n_pts)
		views.append([i, 1])
		views.append([i, -1])
	for v in views:
		if v != null:
			var i: int = v[0]
			var p: Vector3 = track.pts[i] + Vector3.UP * 3.5
			var ahead: Vector3 = track.pts[track.idx(i + v[1] * 25)] + Vector3.UP * 1.0
			if p.distance_to(ahead) > 0.5:
				cam.global_position = p
				cam.look_at(ahead, Vector3.UP)
		await RenderingServer.frame_post_draw
	cam.global_transform = keep_xf
	cam.fov = keep_fov
	cam.set_physics_process(true)
	fw_warm.queue_free()
	hud.show_message("", "", 0.0)
	hud.end_warm_glyphs()
	if radio and is_instance_valid(radio._card):
		radio._card.hide()
	for n in shown:
		if is_instance_valid(n):
			n.visible = false
	for e in parts:
		var pn = e[0]
		if is_instance_valid(pn):
			pn.emitting = e[1]
			if not e[1]:
				# clear what the warm-up put in the air
				pn.restart()
				pn.emitting = false
			pn.visible = e[2]
	if lines_rect:
		lines_rect.visible = false
		speed_lines.set_shader_parameter("amount", 0.0)
	if skid_n >= 0:
		skids.multimesh.visible_instance_count = skid_n
	for c in cars:
		if c.lamps:
			c.lamps.update(0.0, false)
	if autopilot:
		print("WARMUP %d views, %d effects, %d hidden parts, %d ms" % [views.size(), parts.size(), shown.size(), Time.get_ticks_msec() - t0])


func _show_loading() -> void:
	loading = ColorRect.new()
	(loading as ColorRect).color = UI.BG
	loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading.theme = UI.theme()
	overlay.add_child(loading)
	var art := TextureRect.new()
	art.texture = load("res://assets/ui/atr_keyart.png")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	loading.add_child(art)
	var info: Dictionary = game.tracks.get(cfg.track, {})
	var p := UI.panel(Vector4(22, 16, 24, 18), Color(0.07, 0.085, 0.13, 0.8), 16)
	p.position = Vector2(26, 24)
	p.custom_minimum_size = Vector2(360, 0)
	loading.add_child(p)
	var v := UI.vbox(3)
	p.add_child(v)
	var what := "Quick race"
	if str(cfg.get("event", "")) != "":
		what = str(game.event(cfg.event).get("name", what))
	elif cfg.has("daily"):
		what = "Daily challenge"
	elif cfg.mode == "practice":
		what = "Practice"
	elif cfg.mode == "test":
		what = "Free drive" if cfg.track in ["stuntpark", "offroad"] else "Test drive"
	elif cfg.mode == "freeway":
		what = "Free drive in traffic"
	elif cfg.mode == "drift":
		what = str(game.drift_event(str(cfg.get("drift", ""))).get("name", "Drift"))
	elif cfg.mode == "drag":
		what = str(game.drag_event(str(cfg.get("drag", ""))).get("name", "Drag"))
	v.add_child(UI.label(what, 14, UI.MUTED, UI.body(500)))
	v.add_child(UI.heading(info.get("name", cfg.track), 32))
	v.add_child(UI.label(Variants.conditions(cfg.variant), 15, UI.ACCENT, UI.body(600)))
	var car_name: String = game.base(cfg.car).name if game.by_id.has(cfg.car) else ""
	var bits := "%s, %.2f km, after the %s" % [info.get("city", ""), info.get("length", 0.0) / 1000.0, info.get("inspired", "")]
	v.add_child(UI.label(bits, 14, UI.MUTED))
	v.add_child(UI.spacer(0, 6))
	v.add_child(UI.label(car_name, 15, UI.TEXT, UI.body(600)))
	# who's after you (update 104): your nemesis and anyone else with a grudge in this field
	var names: Array = []
	for f in cfg.get("field", []):
		if f is Dictionary:
			names.append(str(f.get("name", "")))
	if not cfg.mode in ["drift", "drag", "tt", "practice", "test"] and not names.is_empty():
		var nem: String = game.nemesis()
		if nem != "" and nem in names:
			v.add_child(UI.spacer(0, 4))
			v.add_child(UI.caps("Your nemesis is racing", 12, UI.BAD))
			v.add_child(UI.label(nem, 20, UI.TEXT, UI.display(600)))
			# what to do about it (build 149): the feud's score and the bounty
			var fd: Dictionary = game.feud()
			v.add_child(UI.label("Beat them: %d of %d  ·  bounty $%s" % [int(fd.get("wins", 0)), game.FEUD_WINS, game.fmt_money(int(fd.get("bounty", 0)))], 14, UI.GOLD, UI.body(600)))
		var after := []
		for gk in game.grudges():
			if gk[0] != nem and gk[0] in names:
				after.append(gk[0])
		if not after.is_empty():
			v.add_child(UI.label("Also after you: " + ", ".join(after), 14, UI.GOLD, UI.body(600)))
	# a thin red line along the bottom edge with a light running along it while the circuit is built
	var bar := Control.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -3
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t0 := Time.get_ticks_msec()
	bar.draw.connect(func():
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(0, 0, 0, 0.35))
		var k := fposmod((Time.get_ticks_msec() - t0) / 1100.0, 1.0)
		var x := (k * 1.4 - 0.4) * bar.size.x
		bar.draw_rect(Rect2(maxf(x, 0.0), 0, minf(bar.size.x * 0.4, bar.size.x - maxf(x, 0.0)) + minf(x, 0.0), bar.size.y), UI.ACCENT))
	var redraw := Timer.new()
	redraw.wait_time = 0.016
	redraw.autostart = true
	redraw.timeout.connect(bar.queue_redraw)
	bar.add_child(redraw)
	loading.add_child(bar)
	UI.fade_in(art, 0.3)
	UI.slide_in(p, Vector2(-14, 0), 0.4, 0.1)


func _build() -> void:
	var q: int = game.setting("quality")
	var t0 := Time.get_ticks_msec()
	track = TrackData.load_track(cfg.track)
	if track.p2p:
		cfg.laps = 1   # a point to point route is one run from the start to the finish
	var t1 := Time.get_ticks_msec()
	builder = Builder.new()
	add_child(builder)
	_q = q
	wet = str(cfg.get("weather", "dry")) == "wet"
	nitrous = not str(cfg.mode) in ["tt", "practice", "drift"] and OS.get_environment("APEX_NONOS") == ""
	builder.build(track, q, str(cfg.get("time", "")))
	if wet:
		builder.set_wet()
	elif str(cfg.get("weather", "dry")) == "fog":
		builder.set_fog()
	builder.apply_look()
	_make_street_lights(q)
	if cfg.track == "stuntpark":
		stunt = StuntPark.new()
		stunt.name = "StuntPark"
		add_child(stunt)
		stunt.build(self)
	elif cfg.track == "offroad":
		# Off-Road Playground (build 160): wild country for the crawlers, in the same slot
		stunt = OffroadPark.new()
		stunt.name = "Offroad"
		add_child(stunt)
		stunt.build(self)
	elif not track.fw.is_empty():
		# Freeway Loop (build 151): free driving in traffic, in the same slot as Stunt Park
		stunt = FreewayMode.new()
		stunt.name = "Freeway"
		add_child(stunt)
		stunt.build(self)
	if autopilot:
		print("TIMING track data %d ms, build %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
	skids = preload("res://scripts/skidmarks.gd").new()
	skids.set_meta("gravel", track.gravel)
	add_child(skids)
	tyres_on = bool(cfg.get("tyres", false)) or (int(cfg.laps) >= 5 and cfg.mode in ["quick", "race", "champ"])
	_spawn()
	if stunt:
		player.global_transform = stunt.start_xf
		stunt.player = player
		if stunt.has_method("start"):
			stunt.start(player)
	if tyres_on:
		var lap_wear := 0.15 if cfg.get("tyres", false) else 0.11
		for c in cars:
			c.wear_on = true
			c.wear_per_m = lap_wear / track.length
			if OS.get_environment("APEX_PITTEST") != "":
				state[c].pit_at = 0.0
	var lm: String = game.line_mode()
	if lm != "off" and track.fw.is_empty() and cfg.track != "offroad":   # no racing line on the freeway (build 151)
		rline = preload("res://scripts/racing_line.gd").new()
		add_child(rline)
		rline.build(track, player, lm, builder.night)
		rline.set_meta("mode", lm)
	if cfg.mode in ["tt", "practice"]:
		ghost = Ghost.new()
		add_child(ghost)
		ghost.setup(cfg.variant, game.cls(cfg.car).id)
	elif cfg.mode == "drift" and not cfg.has("daily"):
		ghost = Ghost.new()
		add_child(ghost)
		ghost.setup_key(str(cfg.get("drift", "drift_test")))
	cam = Cam.new()
	add_child(cam)
	cam.target = player
	cam.mode = int(game.setting("camera"))
	cam.make_current()
	cam.far = (2500.0 if cfg.track != "offroad" else 3200.0) if track.fw.is_empty() else 24000.0   # the freeway's mountains are 8 to 21 km out
	cam.near = 0.08
	cam.intro = 3.2 if not autopilot else 0.01
	if wet and OS.get_environment("APEX_NORAIN") == "":
		rain = RaceFx.make_rain(self, q)
		RaceFx.make_rain_audio(self)
	# the lens (build 144): sun flare by day and at dusk in clear weather, and a vignette
	var lens = LensFx.new()
	add_child(lens)
	lens.setup(builder.sun, not builder.night and not builder.fog and not wet, builder.night, q)
	hud = Hud.new()
	hud.drag = cfg.mode == "drag"
	add_child(hud)
	speed_lines = StyleFx.make_speed_lines(self)
	if Toon.on and (builder.night or builder.dusk) and q > 0:
		trails = StyleFx.Trails.new()
		add_child(trails)
	hud.setup(self, player)
	haptics.setup(game, self)
	if not cfg.mode in ["drift", "drag", "freeway"]:
		crowd_fx = preload("res://scripts/crowd_fx.gd").new()
		add_child(crowd_fx)
		crowd_fx.setup(self)
		track_life = preload("res://scripts/track_life.gd").new()
		add_child(track_life)
		track_life.setup(self)
	if not cfg.mode in ["tt", "practice", "test", "drift", "drag"] and cfg.get("field", []).size() > 0:
		radio = preload("res://scripts/radio.gd").new()
		add_child(radio)
		radio.setup(self)
	if not cfg.mode in ["test", "drift", "drag", "freeway"]:
		rivals = preload("res://scripts/rivals.gd").new()
		add_child(rivals)
		rivals.setup(self)
	if game.music:
		game.music.now_playing.connect(hud.music_toast)
		game.music.play("freeway" if cfg.mode == "freeway" and not game.music.freeway_tracks.is_empty() else "race")
		hud.music_toast(game.music.title())
	hud.pause_pressed.connect(_pause)
	hud.camera_pressed.connect(_cycle_cam)
	# the look behind button (update 101): held, or tapped for a moment, it turns the camera round;
	# it replaced the rear view mirror, which drew the scene a second time
	if cfg.mode != "drag":
		hud.look_back.connect(look_back)
	else:
		hud.mirror_b.visible = false
	hud.reset_pressed.connect(_reset_player)
	if ((int(game.save.stats.races) < 2 and not autopilot) or OS.get_environment("APEX_HINTS") != "") and cfg.mode != "drag":
		hud.show_hints()
	_prepare_mode()
	if cfg.mode == "drift":
		drift_mode = DriftMode.new()
		drift_mode.name = "Drift"
		add_child(drift_mode)
		var tg: Array = cfg.get("targets", game.drift_targets("", str(cfg.get("cls", "D")), int(cfg.get("secs", 60))))
		drift_mode.setup(self, player, float(cfg.get("secs", 60)), tg)
		drift_mode.ghost_score = ghost.play_score if ghost else 0
		if autopilot:
			print("DRIFT ghost %s score %d model %s" % [ghost.path() if ghost else "-", drift_mode.ghost_score, ghost.model != null if ghost else false])
		drift_mode.build_hud(hud.root)
		hud.top_left.visible = false
		hud.timing.visible = false
		hud.fps_l.position.y = 112
	if cfg.mode == "drag":
		drag_mode = DragMode.new()
		drag_mode.name = "Drag"
		add_child(drag_mode)
		var rv = cars[0] if cars[0] != player else cars[1]
		var rf: Dictionary = cfg.field[0]
		drag_mode.setup(self, player, rv, float(cfg.get("dist", 402.34)), float(rf.get("sharp", 0.6)), str(rf.name))
		drag_mode.build_hud(hud.root)
		hud.top_left.visible = false
		hud.timing.visible = false
		if hud.map:
			hud.map.visible = false
		for n in [hud.speed_l, hud.gear_l, hud.unit_l, hud.rpm_bar, hud.dial]:
			n.visible = false
		hud.fps_l.position.y = 112
		cam.side_dir = drag_mode.cam_side()
		cam.side_fwd = drag_mode.dir
		cam.mode = 0
		cam.snap()
	if stunt:
		stunt.build_hud(hud.root)
		if stunt.get("police") != null:
			stunt.police.build_hud(hud.root)
		hud.top_left.visible = false
		hud.timing.visible = false
		if hud.map:
			hud.map.visible = false
		hud.fps_l.position.y = 150
	# (build 161) no style points in the Off-Road Playground: no one to pass out there, and the
	# counter popped up for nothing while crawling
	if not cfg.mode in ["drift", "drag", "freeway"] and cfg.track != "offroad":
		skill = preload("res://scripts/skill_chain.gd").new()
		skill.name = "Skill"
		hud.root.add_child(skill)
		skill.setup(self, player)
	replay = preload("res://scripts/replay.gd").new()
	replay.name = "Replay"
	add_child(replay)
	replay.setup(self)
	if not cfg.mode in ["tt", "drift", "drag", "freeway"]:
		rewind = preload("res://scripts/rewind.gd").new()
		rewind.name = "Rewind"
		add_child(rewind)
		rewind.setup(self)
	hud.rewind_pressed.connect(rewind_now)
	hud.pit_pressed.connect(toggle_pit)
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
		order.append([float(f.get("pi", game.base(f.id).pi)) * f.skill, f])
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
			c = _make_car(f.id, false, f.name, f.skill, f.aggression, track.grid_pose(k), f.get("up", {}))
		slot += 1
	_pair_rivals()


## Rivals (update 61): drivers next to each other on the grid, so close in pace, are each other's
## nemesis and race each other harder. The story's rival, M. Varga, is after you.
func _pair_rivals() -> void:
	var list: Array = []
	for c in cars:
		if ais.has(c):
			list.append(c)
	for i in range(0, list.size() - 1, 2):
		ais[list[i]].nemesis = list[i + 1]
		ais[list[i + 1]].nemesis = list[i]
	for c in list:
		var d = ais[c]
		if d.name == "M. Varga":
			d.late_brake = 0.9
			d.stubborn = 0.95
			d.temper = 0.8
			if player:
				d.nemesis = player


func _make_car(id: String, is_player: bool, driver: String, skill: float, aggr: float, xf: Transform3D, up: Dictionary = {}):
	# AI drivers race in their own style (build 149): their kind's tune on this car, their wheels
	var stl: Dictionary = {} if (is_player or OS.get_environment("APEX_NOSTYLE") != "") else DriverStyle.style(driver)
	var sp: Dictionary = game.spec(id) if is_player else Perf.build(game.base(id), up, DriverStyle.tune(game.base(id), stl) if not stl.is_empty() else {})
	if wet:
		sp.tire_mu = float(sp.tire_mu) * WET_GRIP
	var c := CarScript.new()
	c.name = ("Player" if is_player else "AI_" + str(cars.size()))
	if is_player and game.rim(id) != "":
		sp.rim_spec = game.base(game.rim(id))
	elif not is_player and str(stl.get("rim", "")) != "" and game.by_id.has(str(stl.rim)) and str(stl.rim) != id:
		sp.rim_spec = game.base(str(stl.rim))
	var scn: PackedScene = load("res://assets/cars/" + sp.file)
	c.setup(sp, scn)
	if is_player:
		preload("res://scripts/car_paint.gd").repaint(c.model, id, game.paint(id))
		preload("res://scripts/car_decals.gd").apply(c.model, game.decals(id))
		CarGlow.apply(c.model, sp.dims, OS.get_environment("APEX_GLOW") if OS.get_environment("APEX_GLOW") != "" else game.glow(id))
		c.nos_hex = game.flame(id)
	elif stl.is_empty():
		c.nos_hex = CarGlow.FLAME[absi(hash(driver)) % CarGlow.FLAME.size()][0]
	else:
		# their paint, and on Medium and High their stickers and underglow (build 149)
		preload("res://scripts/car_paint.gd").repaint(c.model, id, stl.paint)
		if _q >= 1:
			preload("res://scripts/car_decals.gd").apply(c.model, stl.decals)
			if str(stl.glow) != "":
				CarGlow.apply(c.model, sp.dims, str(stl.glow))
			# build 150: an AI car's stickers and underglow (projected decals) fade out from 50 m
			for n in c.model.find_children("*", "Decal", true, false):
				if n is Decal:
					(n as Decal).distance_fade_enabled = true
					(n as Decal).distance_fade_begin = 50.0
					(n as Decal).distance_fade_length = 15.0
		c.nos_hex = str(stl.flame)
	c.is_player = is_player
	c.drift_assist = is_player
	c.driver_name = driver
	c.damage_enabled = game.setting("damage") and cfg.mode != "test"
	if is_player:
		var e: Dictionary = game.entry(id)
		c.damage = e.get("damage", {}).duplicate() if not e.get("damage", {}).is_empty() else {"engine": 0.0, "aero": 0.0, "susp": 0.0, "body": 0.0}
		for k in ["engine", "aero", "susp", "body"]:
			if not c.damage.has(k):
				c.damage[k] = 0.0
	add_child(c)
	c.global_transform = xf
	if is_player and c.damage_enabled:
		_old_scuffs(c)
	CarShadow.set_beam_strength(0.2 if builder.night else 0.09)
	c.set_night(builder.night or builder.dusk or builder.fog)
	c.frozen_input = true
	c.substeps = 4 if is_player else 3
	cars.append(c)
	state[c] = {"idx": track.nearest(xf.origin), "s": 0.0, "lap": 0, "lap_start": 0.0, "best": 0.0, "last": 0.0, "half": false, "finished": false,
		"finish": 0.0, "progress": 0.0, "dist": 0.0, "trace": PackedFloat32Array(), "best_trace": PackedFloat32Array(), "name": driver,
		"pit": "", "pit_t": 0.0, "pits": 0, "pit_at": 0.5 + 0.15 * float(hash(driver) % 100) / 100.0}
	c.add_to_group("cars")
	if track.gravel:
		c.stage_gravel = true
		c.gravel_grip = track.grip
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
		# the real headlight spot on High only (build 143); every car paints its own pool on the
		# road (car_shadow.gd beam), which costs no light
		if (builder.night or builder.dusk or builder.fog) and _q >= 2:
			var hl := SpotLight3D.new()
			hl.spot_range = 70.0
			hl.spot_angle = 32.0
			hl.light_energy = 3.0
			hl.light_color = Color(1.0, 0.95, 0.85)
			hl.shadow_enabled = false
			hl.position = Vector3(0, 0.8, -sp.dims.front + 0.2)
			if c.lamps and c.lamps.head_pts.size() == 2:
				var hp: Array = c.lamps.head_points(c)
				hl.position = ((hp[0] as Vector3) + (hp[1] as Vector3)) * 0.5 + Vector3(0, 0, 0.1)
			hl.rotation_degrees = Vector3(-6, 0, 0)
			c.add_child(hl)
	else:
		c.max_contacts_reported = 3
		var ai := AI.new()
		ai.name = driver
		# the AI level setting also sets how hard they race: Easy drivers give way, Pro ones fight
		var lvl := clampi(int(cfg.get("diff", game.setting("difficulty"))), 0, 3) if game else 1
		var aggr_eff := clampf(aggr * [0.7, 1.0, 1.15, 1.3][lvl], 0.1, 1.2)
		ai.setup(c, track, skill, aggr_eff, hash(driver + str(cars.size())))
		ais[c] = ai
	_add_smoke(c)
	if wet:
		c.curb_grip = 0.72
		c.slip_scale = WET_GRIP
	RaceFx.add_car_fx(c, builder.night, wet and OS.get_environment("APEX_NOSPRAY") == "", _q)
	if Toon.on:
		StyleFx.toon_sparks(c, c.get_meta("sparks"))
		if _q == 0 and not is_player:
			# Low keeps the ink line on your own car only
			Toon.strip_outline(c)
	c.impact.connect(_count_hit)
	return c


func _count_hit(c, strength: float, p, _o) -> void:
	if strength > 0.03:
		c.set_meta("hits", c.get_meta("hits", 0) + 1)
		if _hitlog:
			var ti: int = track.track_index(c.global_position, ais[c].idx if ais.has(c) else 0, 400)
			print("HIT %s %.2f idx %d lat %.1f half %.1f v %.0f other %s" % [ais[c].name if ais.has(c) else "You", strength, ti, track.lateral(c.global_position, ti), track.half[ti], c.speed_abs * 3.6, (_o.name if _o is Node else str(_o))])
			if ais.has(c) and _o != null and is_instance_valid(_o) and _o.has_method("reset_to"):
				var d = ais[c]
				print("   HITAI late %.1f lock %.2f chase %.2f sbs %.0f attack %.1f defend %.1f gap %.1f" % [d._late, d.lock_t, d.chase, d.side_by_side, d.attack_t, d.defend_t, d._gap(_o)])
		if _o != null and is_instance_valid(_o) and _o.has_method("reset_to"):
			c.set_meta("car_hits", c.get_meta("car_hits", 0) + 1)
			if ais.has(c):
				ais[c].on_hit(_o, strength)
			if rivals:
				rivals.hit(c, _o, strength)
	if strength > 0.08 and c.speed_abs > 5.0:
		# a shower of sparks from the impact
		c.scrape_t = 0.18
		c.scrape_point = p
		c.scrape_v = c.speed_abs
		if strength > 0.15:
			StyleFx.flash(c, p)


static var _smoke_tex: Texture2D


## Toon smoke puffs (build 16): four different cloud shapes in a 2x2 sheet, each a lumpy union of
## overlapping blobs rather than one round disc, flat lit from the top left with a shaded underside
## and a soft ink edge. Each particle takes one at random and a random turn, so no two match.
static func smoke_texture() -> Texture2D:
	if _smoke_tex == null:
		var cell := 64
		var n := cell * 2
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for k in 4:
			# a cloud: one big blob and a few smaller ones round its edge
			var blobs := [[Vector2(rng.randf_range(-0.08, 0.08), rng.randf_range(0.0, 0.1)), rng.randf_range(0.42, 0.5)]]
			var m := rng.randi_range(4, 6)
			for j in m:
				var ang := TAU * (float(j) + rng.randf_range(-0.3, 0.3)) / m
				var dist := rng.randf_range(0.3, 0.46)
				blobs.append([Vector2(cos(ang), sin(ang) * 0.85) * dist, rng.randf_range(0.2, 0.34)])
			var ox := (k % 2) * cell
			var oy := (k / 2) * cell
			for y in cell:
				for x in cell:
					var p := Vector2(x + 0.5, y + 0.5) / cell * 2.0 - Vector2.ONE
					var d := 9.0
					var dl := 9.0
					for bl in blobs:
						d = minf(d, p.distance_to(bl[0]) - float(bl[1]))
						# the lit part: the same blobs a little smaller, nudged toward the light
						dl = minf(dl, (p - Vector2(-0.07, -0.1)).distance_to(bl[0]) - float(bl[1]) * 0.86)
					var a := clampf(-d * cell * 0.5 + 0.5, 0.0, 1.0)
					var c := 1.0 if dl < 0.0 else 0.72
					c = lerpf(c, 0.5, clampf((d + 0.07) / 0.07, 0.0, 1.0))
					img.set_pixel(ox + x, oy + y, Color(c, c, c, a))
		img.generate_mipmaps()
		_smoke_tex = ImageTexture.create_from_image(img)
	return _smoke_tex


func _add_smoke(c) -> void:
	# tyre smoke (build 16): a few cloud-shaped toon puffs across the rear axle that swell and drift back.
	# Kept small and few, and faded out close to the camera, because big see-through quads in
	# front of the chase camera are what costs a phone the most.
	var p := GPUParticles3D.new()
	p.amount = 10 if _q == 0 else 14
	p.lifetime = 1.1
	p.emitting = false
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	var half := absf(float(c.wheels[2].pos.x))
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(maxf(half, 0.5), 0.05, 0.15)
	pm.direction = Vector3(0, 1, 0.4)
	pm.spread = 35.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.6
	pm.inherit_velocity_ratio = 0.2
	pm.gravity = Vector3(0, 0.4, 0)
	pm.damping_min = 0.8
	pm.damping_max = 1.4
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.anim_speed_min = 0.0
	pm.anim_speed_max = 0.0
	pm.scale_min = 0.7
	pm.scale_max = 1.2
	var cv := Curve.new()
	cv.max_value = 2.0
	cv.add_point(Vector2(0.0, 0.4))
	cv.add_point(Vector2(0.5, 1.0))
	cv.add_point(Vector2(1.0, 1.35))
	var curve := CurveTexture.new()
	curve.curve = cv
	pm.scale_curve = curve
	var shade := 0.45 if builder.night else (0.72 if builder.dusk else 1.0)
	var grad := Gradient.new()
	grad.set_color(0, Color(shade, shade, shade, 0.0))
	grad.set_color(1, Color(shade, shade, shade, 0.0))
	grad.add_point(0.1, Color(shade, shade, shade, 0.55))
	grad.add_point(0.5, Color(shade, shade, shade, 0.34))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.4, 1.4)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = smoke_texture()
	m.particles_anim_h_frames = 2
	m.particles_anim_v_frames = 2
	m.particles_anim_loop = false
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 0.5
	m.distance_fade_max_distance = 2.2
	m.disable_receive_shadows = true
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0, 0.25, c.wheels[2].pos.z)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 8, 16))
	c.add_child(p)
	c.set_meta("smoke", p)


func _prepare_mode() -> void:
	if cfg.mode in ["tt", "practice", "test"]:
		# targets from the car's ideal speed profile (built without touching the player's assists)
		var ai := AI.new()
		ai.car = player
		ai.track = track
		ai.skill = 1.0
		ai.build_profile()
		var ideal := 0.0
		if track.p2p:
			# a hot run is start line to finish from a standing start (update 83)
			tt_ideal_cum.resize(track.finish_i + 1)
			for i in track.finish_i:
				tt_ideal_cum[i] = ideal
				var launch: float = sqrt(2.0 * 7.0 * maxf(float(i) * track.step, 1.0) + 4.0)
				ideal += track.step / maxf(minf(ai.profile[i], launch), 1.0)
			tt_ideal_cum[track.finish_i] = ideal
		else:
			for i in track.n:
				ideal += track.step / maxf(ai.profile[i], 1.0)
		tt_targets = [ideal * TT_BRONZE, ideal * TT_SILVER, ideal * TT_GOLD]
		if autopilot:
			print("TT ideal %.2f targets %s" % [ideal, tt_targets])


# ------------------------------------------------------------------ main loop
## After dark the street lamps and floodlights throw real light: a few lights that follow the
## camera round the lap, each parked under the nearest lamp head, so the cars pass through pools
## of light. Lamps further off only glow.
func _make_street_lights(q: int) -> void:
	if not builder.night or builder.light_points.is_empty():
		return
	for i in [3, 5, 7][clampi(q, 0, 2)]:
		var l := OmniLight3D.new()
		l.omni_range = 22.0
		l.omni_attenuation = 1.4
		l.light_energy = 2.2
		l.light_color = Color(1.0, 0.86, 0.66)
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_street_lights.append(l)


func _move_street_lights() -> void:
	var at: Vector3 = cam.global_position if cam else player.global_position
	var fwd: Vector3 = -cam.global_basis.z if cam else Vector3.FORWARD
	var near := []
	for p: Vector3 in builder.light_points:
		var d: Vector3 = p - at
		var dd: float = d.length_squared()
		if dd > 140.0 * 140.0:
			continue
		# lamps ahead count as nearer than lamps behind
		near.append([dd * (0.5 if d.dot(fwd) > 0.0 else 1.6), p])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in _street_lights.size():
		var l: OmniLight3D = _street_lights[i]
		l.visible = i < near.size()
		if l.visible:
			l.global_position = near[i][1]


var _burn := float(OS.get_environment("APEX_BURN")) if OS.get_environment("APEX_BURN") != "" else 0.0
var _hiccup := float(OS.get_environment("APEX_HICCUP")) if OS.get_environment("APEX_HICCUP") != "" else 0.0


func _physics_process(delta: float) -> void:
	if Prof.on:
		var _p0 := Time.get_ticks_usec()
		_physics_process_body(delta)
		Prof.add("race", Time.get_ticks_usec() - _p0)
		return
	_physics_process_body(delta)


func _physics_process_body(delta: float) -> void:
	if phase == "loading":
		return
	if _flip_at >= 0.0 and phase == "racing":
		_flip_test()
	if _burn > 0.0 and phase == "racing":
		# test hook (APEX_BURN=ms): stand in for a slower phone processor, per physics step
		var t_end := Time.get_ticks_usec() + int(_burn * 1000.0)
		while Time.get_ticks_usec() < t_end:
			pass
		if _hiccup > 0.0 and race_time > _hiccup:
			_hiccup = 0.0
			OS.delay_msec(200)   # one long frame, as a phone gets now and then
	if phase == "replay":
		return
	if phase == "rewind":
		if rewind.step(delta):
			phase = _phase_before
			replay.cut(race_time)
			hud.show_message("Go", "", 0.6, UI.GOOD)
			if autopilot:
				var st1: Dictionary = state[player]
				print("REWIND_DONE t=%.2f s=%.1f lap=%d contacts=%d used=%d" % [race_time, st1.s, st1.lap, contacts, rewind.used])
		return
	if phase == "intro":
		if cam.intro <= 0.0 and stunt:
			# Stunt Park has no start: straight to driving
			player.prestart = false
			hud.recenter_tilt()
			_go()
			if stunt.get("intro_title") != null:
				hud.show_message(str(stunt.intro_title), str(stunt.intro_sub), 3.2)
			else:
				hud.show_message("Stunt Park", "Mega ramp on your left, Only Up on your right", 3.0)
		elif cam.intro <= 0.0:
			phase = "lights"
			lights_t = 0.0
			if player and not autopilot:
				player.prestart = true
				if hud.paddles and not drag_mode:
					# Manual with paddles: wait in neutral, revs held in the launch window
					player.gear = 0
					player.pending_gear = 0
			hud.recenter_tilt()
			hud.show_message(game.tracks[cfg.track].name, Variants.conditions(cfg.variant) + "  ·  " + _mode_line(), 2.6)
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
		if _t_launch != "" and player and lights_n >= 3:
			# test: rev in the middle of the green zone on the line, then log the getaway
			player.prestart = true
			player.frozen_input = true
			var zl: Vector2 = player.launch_zone()
			player.rpm = float(player.spec.redline) * (zl.x + zl.y) * 0.5
			player._rev_in = (zl.x + zl.y) * 0.5
		if OS.get_environment("APEX_LIGHTSHOT") != "" and lights_n == 4 and not has_meta("lightshot"):
			# gauge check: the start lights with the rev gauge, needle in the green
			set_meta("lightshot", true)
			player.prestart = true
			var z: Vector2 = player.launch_zone()
			player.rpm = float(player.spec.redline) * (z.x + z.y) * 0.5
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/lights.png")
			print("LIGHTSHOT saved")
		if lights_n == 5:
			hold -= delta
			if hold <= 0.0:
				_go()
	elif phase == "racing" or phase == "finished":
		if phase == "racing" and player and not player_finished:
			top_kmh = maxf(top_kmh, player.speed_abs * 3.6)
		race_time += delta
		if _t_launch != "" and player and race_time < 2.6:
			if _t_launch == "release":
				player.in_throttle = 0.0   # the thumb comes off the pedal at the green
			if int(race_time * 120.0) % 12 == 0:
				print("LAUNCHLOG t%.2f rpm %.2f kmh %.1f gear %d st %.2f thr %.2f in %.2f hold %.2f lrpm %.0f lt %.2f" % [race_time, player.rpm / float(player.spec.redline), player.speed * 3.6, player.gear, player.shift_timer, player.throttle_eff, player.in_throttle, player.launch_hold, player._launch_rpm, player.launch_t])
		if _t_nos != "" and player:
			# test hook (build 82): underglow in the given colour and nitrous from 3 s, again on refill
			if not player.model.has_node(CarGlow.NODE):
				CarGlow.apply(player.model, player.spec.dims, _t_nos)
			if race_time > 3.0 and player.fire_nos():
				print("NOSFIRE t%.2f kmh %.1f" % [race_time, player.speed * 3.6])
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
		if drag_mode:
			drag_mode.step(delta)
			if drag_mode.done and not player_finished:
				_player_finish()
		if drift_mode:
			drift_mode.step(delta)
			if ghost and drift_mode.running:
				ghost.record(race_time, player.global_transform)
			if not drift_mode.running and not player_finished:
				_player_finish()
		elif ghost and not state[player].finished:
			ghost.record(race_time - state[player].lap_start, player.global_transform)
		if skill and phase == "racing" and not player_finished:
			skill.step(delta)
		if rivals:
			rivals.step(delta)
	# player input; the camera's horizon follows the phone only while you're steering (build 138)
	cam.horizon_want = 0.0
	if drag_mode:
		if phase == "lights":
			var dg: float = 1.0 if hud.gas or Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP) else _pad_gas_amount()
			drag_mode.pre_step(delta, dg)
	elif player:
		if (phase == "finished" and player_finished) or (autopilot and (not stunt or (stunt.get("autodrive") == true and OS.get_environment("APEX_FWBOT") == ""))):
			if autopilot and hud.tilt and phase == "racing":
				hud.steer_input()   # test runs: the horizon still follows a faked tilt (APEX_TILT_DEG)
				cam.horizon_want = hud.horizon_roll()
			if not ais.has(player):
				var ai := AI.new()
				ai.setup(player, track, 0.9, 0.3, 7)
				ais[player] = ai
		elif rivals and rivals.driving():
			# a new nemesis on screen (update 104): your car drives itself for those seconds
			rivals.auto.update(delta, cars, on)
		else:
			_player_input(delta)
	for c in cars:
		var st: Dictionary = state[c]
		st.idx = track.track_index(c.global_position, st.idx, 24)
		c.set_meta("track_idx", st.idx)
		var s: float = track.progress(c.global_position, st.idx)
		if on and not drag_mode and not stunt:
			_lap_logic(c, st, s)
		st.s = s
		if st.pit in ["in", "stop", "out"]:
			_pit_update(c, st, delta)
		st.progress = (st.lap - 1) * track.length + s if st.lap >= 1 else s - track.length
	if stunt and phase == "racing":
		stunt.step(delta)
	_pack_pressure(delta)
	if nitrous and phase == "racing":
		_nos_refill(delta)
	# rivals think 60 times a second, half of them each physics step (the player's own autopilot
	# every step); their cars still run the full physics
	_ai_tick += 1
	var k := 0
	for c in ais:
		if track.p2p and state[c].finished:
			ais[c].park(delta, finish_order.find(c))
		elif c == player:
			ais[c].update(delta, cars, on)
		elif (k + _ai_tick) % 2 == 0:
			ais[c].update(delta * 2.0, cars, on)
		k += 1
	if on and drift_mode and autopilot and OS.get_environment("APEX_DRIFTBOT") != "":
		_drift_bot(delta)
	if on:
		_positions()
		if _spin_test > 0.0 and race_time > _spin_test:
			# test: turn every rival round on the spot, keeping its speed, as a big hit would
			_spin_test = -1.0
			for c in cars:
				if c != player:
					var lv: Vector3 = c.linear_velocity
					c.global_transform = Transform3D(c.global_transform.basis.rotated(Vector3.UP, PI), c.global_transform.origin)
					c.linear_velocity = Vector3.ZERO if OS.get_environment("APEX_SPIN_STOP") != "" else lv
					c.angular_velocity = Vector3.ZERO
			print("SPIN_AT t=%.2f" % race_time)
		if results_ui == null:
			replay.record()
		if rewind and not player_finished:
			rewind.tick(delta)
			if autopilot and _rw_test > 0.0 and race_time > _rw_test and phase != "rewind":
				_rw_test = -1.0 if rewind.used >= 1 else _rw_test + 6.0
				var st0: Dictionary = state[player]
				print("REWIND_AT t=%.2f s=%.1f lap=%d contacts=%d dmg=%s" % [race_time, st0.s, st0.lap, contacts, player.damage])
				rewind_now()


# ------------------------------------------------------------------ pit stops
## AI: one stop when the tyres are past their point and there are laps left to use new ones.
func _ai_wants_pit(c, st: Dictionary) -> bool:
	var laps_left: int = int(cfg.laps) - int(st.lap) + 1
	if int(st.pits) == 0 and c.tyre_wear > float(st.pit_at) and laps_left >= 2:
		return true
	return c.tyre_wear > 0.78 and laps_left >= 1


func pit_status() -> String:
	if not tyres_on or player == null or player_finished or not phase in ["racing", "finished", "rewind"]:
		return "none"
	var st: Dictionary = state[player]
	if st.pit == "req":
		return "req"
	if st.pit in ["in", "stop", "out"]:
		return "pit"
	if int(st.lap) >= int(cfg.laps):
		return "none"
	return "none" if player.tyre_wear < 0.12 and int(st.lap) < int(cfg.laps) - 2 else "ok"


## Ask the crew for new tyres next time over the line (tap again to cancel).
func toggle_pit() -> void:
	if not tyres_on or player_finished or phase != "racing":
		return
	var st: Dictionary = state[player]
	if st.pit == "req":
		st.pit = ""
		hud.show_message("Staying out", "", 1.2)
	elif st.pit == "":
		if int(st.lap) >= int(cfg.laps):
			hud.show_message("Last lap", "No time to stop", 1.4)
			return
		st.pit = "req"
		hud.show_message("Box this lap", "New tyres at the line", 1.6, UI.ACCENT)
		get_node("/root/Sfx").ui("racing", "checkpoint", -10.0)


func _pit_enter(c, st: Dictionary) -> void:
	if autopilot:
		print("PIT_IN %s t=%.1f wear %.2f" % [st.name, race_time, c.tyre_wear])
	st.pit = "in"
	c.pit_cap = PIT_SPEED
	c.set_ghost(999.0)
	if c == player:
		hud.show_message("Pit lane", "Limited to 60 km/h", 1.8)


func _pit_update(c, st: Dictionary, delta: float) -> void:
	var s: float = st.s
	if s > track.length * 0.6:
		s = 0.0   # still before the line after a rewind
	match st.pit:
		"in":
			if s >= PIT_BOX:
				c.pit_cap = 0.0
				if c.speed_abs < 0.8:
					st.pit = "stop"
					st.pit_t = PIT_TIME if c == player else PIT_TIME + randf_range(-0.4, 1.4)
					if c == player:
						get_node("/root/Sfx").ui("others", "impact_wrench_01", -4.0)
						get_node("/root/Sfx").ui("racing", "pit_stop", -6.0)
		"stop":
			st.pit_t -= delta
			if c == player:
				hud.show_message("%.1f" % maxf(st.pit_t, 0.0), "Changing tyres", 0.2)
				if st.pit_t < PIT_TIME * 0.5 and st.pit_t + delta >= PIT_TIME * 0.5:
					get_node("/root/Sfx").ui("others", "impact_wrench_02", -4.0)
			if st.pit_t <= 0.0:
				c.tyre_wear = 0.0
				st.pits = int(st.pits) + 1
				st.pit = "out"
				c.pit_cap = PIT_SPEED
				if c == player:
					hud.show_message("Go go go", "New tyres", 1.2, UI.GOOD)
		"out":
			if s >= PIT_END:
				if autopilot:
					print("PIT_OUT %s t=%.1f wear %.2f" % [st.name, race_time, c.tyre_wear])
				st.pit = ""
				c.pit_cap = -1.0
				c.ghost = 1.0


func can_rewind() -> bool:
	return rewind != null and phase in ["racing", "finished"] and not player_finished and results_ui == null and rewind.available()


## Roll the race back five seconds; each use takes 15% off this race's credits.
func rewind_now() -> void:
	if not can_rewind() or paused_ui:
		return
	_phase_before = phase
	phase = "rewind"
	_stuck_t = 0.0
	if rivals:
		rivals.end_cut()
		rivals.dirty()
	if skill:
		skill.lose()   # a rewind drops the running chain
	rewind.start()


## Keep the field honest: AI well behind the player find a little extra pace (up to 2.5%), so a
## good start or one clean lap does not settle the race. Nobody ahead is slowed down.
var _pack_t := 0.0
func _pack_pressure(delta: float) -> void:
	_pack_t -= delta
	if _pack_t > 0.0 or player == null or not state.has(player) or cfg.mode in ["tt", "practice", "test"] or autopilot:
		return
	_pack_t = 0.5
	var pp: float = state[player].progress
	for c in ais:
		if c == player:
			continue
		var behind: float = pp - float(state[c].progress)
		ais[c].boost = 1.0 + clampf((behind - 70.0) / 700.0, 0.0, 0.025)


func _pad_gas() -> bool:
	return _pad_gas_amount() > 0.3


## The right trigger as a 0..1 throttle (the drag strip's revs before the green).
func _pad_gas_amount() -> float:
	var g := 0.0
	for j in Input.get_connected_joypads():
		g = maxf(g, clampf((Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT) - 0.04) / 0.9, 0.0, 1.0))
	return g


func _player_input(delta: float) -> void:
	var thr := 1.0 if hud.gas else 0.0
	var brk := 1.0 if hud.brake else 0.0
	var steer: float = hud.steer_input()
	cam.horizon_want = hud.horizon_roll()
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		thr = 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		brk = 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		steer = -1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		steer = 1.0
	var hb := 1.0 if hud.hand or Input.is_physical_key_pressed(KEY_SPACE) else 0.0
	# controller: left stick steers, triggers are analogue throttle and brake, A is the handbrake
	for j in Input.get_connected_joypads():
		var sx := Input.get_joy_axis(j, JOY_AXIS_LEFT_X)
		if absf(sx) > 0.1:
			var x := (absf(sx) - 0.1) / 0.9
			steer = signf(sx) * pow(minf(x, 1.0), 1.35)
		var rt := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT)
		var lt := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		if rt > 0.04:
			thr = maxf(thr, clampf((rt - 0.04) / 0.9, 0.0, 1.0))
		if lt > 0.04:
			brk = maxf(brk, clampf((lt - 0.04) / 0.9, 0.0, 1.0))
		if Input.is_joy_button_pressed(j, JOY_BUTTON_A):
			hb = 1.0
		var rx := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if cam and not drag_mode and (absf(rx) > 0.2 or absf(ry) > 0.2):
			cam.look(-rx * delta * 3.2 if absf(rx) > 0.2 else 0.0, ry * delta * 1.6 if absf(ry) > 0.2 else 0.0)
			cam.look_hold = true
			_pad_look = true
		elif _pad_look and cam:
			cam.look_hold = false
			_pad_look = false
	if OS.get_environment("APEX_PADDLETEST") != "" and phase == "racing":
		# test hook (build 154): nobody at the wheel; the + paddle is tapped whenever it glows
		steer = clampf(-player.rotation.y * 0.0, -1.0, 1.0)
		if hud.pads.has("pup") and hud.pads.pup.get_meta("hot", false) and (not await_launch or race_time > float(OS.get_environment("APEX_PADDLETEST")) * 0.1):
			hud._on_pad_down("pup")
		if int(race_time * 2.0) != int((race_time - delta) * 2.0) or (race_time < 2.0 and int(race_time * 10.0) != int((race_time - delta) * 10.0)):
			print("PADDLE t %.1f kmh %.0f gear %d rpm %.0f thr %.1f eff %.2f hold %.2f lt %.2f frz %s st %.2f hot %s" % [race_time, player.speed_abs * 3.6, player.gear, player.rpm, player.in_throttle, player.throttle_eff, player.launch_hold, player.launch_t, player.frozen_input, player.shift_timer, hud.pads.pup.get_meta("hot", false) if hud.pads.has("pup") else "-"])
	# manual with paddles (build 154, Jesse): the car accelerates by itself; holding the brake
	# lifts off. On the grid it holds the revs in the launch window for you.
	if hud.paddles and not game.pad_mode:
		if player.prestart:
			var z: Vector2 = player.launch_zone()
			var xr: float = player.rpm / maxf(player.spec.redline, 1.0)
			thr = 1.0 if xr < lerpf(z.x, z.y, 0.45) else 0.0
		else:
			thr = 0.0 if brk > 0.05 else 1.0
	player.in_throttle = thr
	player.in_brake = brk
	player.in_steer = steer
	player.in_handbrake = hb


## The player's shifts (paddles, keys, shoulder buttons). Build 154, Manual with paddles: + before
## the green does nothing, + after it is the launch; reverse only from a standstill in first.
func player_shift(up: bool) -> void:
	if player == null:
		return
	if up and await_launch:
		paddle_launch()
		return
	if up and hud.paddles and _launched_at >= 0.0 and race_time - _launched_at < 0.5:
		return   # a double tap on + at the launch stays in first
	if hud.paddles and player.prestart:
		return
	if not up and hud.paddles and player.gear == 1 and player.speed_abs > 0.6:
		hud.show_message("", "Stop to shift into reverse", 1.0)
		return
	if up and hud.paddles and player.gear < 0 and player.speed_abs > 0.6:
		return
	if up:
		player.shift_up()
	else:
		player.shift_down()


## Into first after the green: the launch is graded on how quickly you got there.
func paddle_launch() -> void:
	await_launch = false
	_launched_at = race_time
	if hud.pads.has("pup"):
		hud.pads.pup.set_meta("hot", false)
		hud.pads.pup.queue_redraw()
	var react := race_time
	var kind := "perfect" if react <= 0.35 else ("good" if react <= 0.8 else "late")
	player.gear = 1
	player.pending_gear = 1
	player.shift_timer = 0.0
	player.frozen_input = false
	player.launch_as(kind)
	haptics.launch("good" if kind == "late" else kind)
	var note: String = {"perfect": "Perfect launch", "good": "Good launch", "late": "Late off the line"}[kind]
	hud.show_message("", "%s  ·  %.2f s" % [note, react], 1.4, UI.GOOD if kind == "perfect" else UI.TEXT)
	if OS.get_environment("APEX_PADDLETEST") != "":
		print("PADDLE launch %s %.2f s" % [kind, react])


## The player opens a bottle of nitrous (the N2O button, N or Shift, a stick click).
func player_nos() -> void:
	if not nitrous or player == null or phase != "racing" or player_finished:
		return
	if player.fire_nos():
		nos_used += 1
		get_node("/root/Sfx").ui("racing", "boost_pickup", -7.0)


func _unhandled_input(event: InputEvent) -> void:
	# letting go of M or D-pad down ends the look behind
	if _back_key and not event.is_pressed() and ((event is InputEventJoypadButton and event.button_index == JOY_BUTTON_DPAD_DOWN) or (event is InputEventKey and event.physical_keycode == KEY_M)):
		_back_key = false
		look_back(false)
	if event is InputEventJoypadButton and event.pressed:
		if paused_ui or results_ui:
			return
		match event.button_index:
			JOY_BUTTON_START:
				_pause()
			JOY_BUTTON_BACK:
				_cycle_cam()
			JOY_BUTTON_Y:
				rewind_now()
			JOY_BUTTON_B:
				toggle_pit()
			JOY_BUTTON_X:
				if can_reset():
					_reset_player()
			JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_A:
				if drag_mode:
					drag_mode.shift()
				elif event.button_index == JOY_BUTTON_A:
					pass
				elif player and not player.auto_gears:
					player_shift(true)
			JOY_BUTTON_LEFT_SHOULDER:
				if player and not player.auto_gears:
					player_shift(false)
			JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_DPAD_UP:
				# (build 162) in the off-road playground the right stick click is the diff lock
				if not (cfg.track == "offroad" and event.button_index == JOY_BUTTON_RIGHT_STICK):
					player_nos()
			JOY_BUTTON_DPAD_DOWN:
				_back_key = true
				look_back(true)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_C:
				_cycle_cam()
			KEY_M:
				_back_key = true
				look_back(true)
			KEY_ESCAPE, KEY_P:
				_pause()
			KEY_R:
				_reset_player()
			KEY_T, KEY_BACKSPACE:
				rewind_now()
			KEY_B:
				toggle_pit()
			KEY_E:
				if drag_mode:
					drag_mode.shift()
				else:
					player_shift(true)
			KEY_SPACE, KEY_ENTER:
				if drag_mode:
					drag_mode.shift()
			KEY_Q:
				player_shift(false)
			KEY_N, KEY_SHIFT:
				player_nos()


func _go() -> void:
	phase = "racing"
	if radio:
		radio.event("green")
	builder.set_start_lights(0)
	hud.set_lights(5, true)
	get_tree().create_timer(1.2).timeout.connect(func(): hud.set_lights(0))
	get_tree().create_timer(5.0).timeout.connect(hud.hide_hints)
	var start_note := ""
	var launch_kind := ""
	if player and player.prestart and hud.paddles and not drag_mode and player.gear == 0:
		# Manual with paddles: the getaway is the shift into first (see paddle_launch)
		await_launch = true
		start_note = "Tap  +  into first"
	elif player and player.prestart:
		launch_kind = player.launch()
		haptics.launch(launch_kind)
		if OS.get_environment("APEX_LAUNCH") != "":
			print("LAUNCHKIND %s rpm %.2f hold %.2f lrpm %.0f" % [launch_kind, player.rpm / float(player.spec.redline), player.launch_hold, player._launch_rpm])
		match launch_kind:
			"perfect":
				start_note = "Perfect launch"
			"good":
				start_note = "Good launch"
			"bog":
				start_note = "Bogged down, rev into the green"
			"spin":
				start_note = "Too many revs, wheelspin"
	hud.show_message("Go", start_note, 1.4 if start_note != "" else 1.0, UI.GOOD)
	get_node("/root/Sfx").ui("racing", "countdown_go", -4.0)
	go_time = 0.0
	race_time = 0.0
	if drift_mode:
		drift_mode.start()
		if ghost:
			ghost.begin()
	for c in cars:
		c.frozen_input = false
		c.in_brake = 0.0
		state[c].lap_start = 0.0
		c.nos_left = 1 if nitrous else 0
		c.nos_spare = (0 if drag_mode else 1) if nitrous else 0
		c.nos_charge = 0.0
	if await_launch:
		player.frozen_input = true   # held at launch revs in neutral until +
	if drag_mode:
		drag_mode.start(launch_kind)


func _lap_logic(c, st: Dictionary, s: float) -> void:
	if st.finished:
		return
	var L: float = track.length
	var prev: float = st.s
	if s > L * 0.45 and s < L * 0.55:
		st.half = true
	var crossed: bool = prev > L - 60.0 and s < 60.0 and c.speed > 0.0
	if track.p2p and st.lap >= 1:
		# a route (update 83): the checkpoints, then the finish line instead of the start line
		crossed = prev < track.finish_s and s >= track.finish_s and s < track.finish_s + 120.0
		st.half = true
		var cp: int = st.get("cp", 0)
		if cp < track.cps.size():
			var cs: float = int(track.cps[cp]) * track.step
			if prev < cs and s >= cs and s < cs + 120.0:
				st.cp = cp + 1
				if c == player:
					_checkpoint(st, cp, cs)
	# trace for live delta (player only)
	if c == player and st.lap >= 1:
		var b := int(s / 10.0)
		var tr: PackedFloat32Array = st.trace
		if tr.size() <= b:
			while tr.size() <= b:
				tr.append(race_time - st.lap_start)
			st.trace = tr
		if rivals:
			rivals.rec_speed(s, c.speed)
	if not crossed:
		return
	if st.lap == 0:
		st.lap = 1
		st.half = false
		# the live delta runs against the saved ghost lap from the first lap (polish pass 4)
		if c == player and ghost and not ghost.play_trace.is_empty() and st.best_trace.is_empty():
			st.best_trace = ghost.play_trace
		return
	if not st.half:
		return
	st.half = false
	var lt: float = race_time - st.lap_start
	st.last = lt
	st.lap_start = race_time
	if c == player and ghost:
		if ghost.lap_done(lt, cfg.car, st.trace) and not autopilot:
			hud.show_message("New ghost", GameS.fmt_time(lt), 1.6, UI.ACCENT)
			get_node("/root/Sfx").ui("racing", "new_record", -8.0)
		ghost.begin()
	var is_best: bool = st.best <= 0.0 or lt < st.best
	if is_best:
		st.best = lt
		if c == player:
			st.best_trace = st.trace
	# while the ghost is faster than anything this session, keep the delta against the ghost
	if c == player and ghost and not ghost.play_trace.is_empty() and ghost.play_time > 0.0 and ghost.play_time <= st.best:
		st.best_trace = ghost.play_trace
	if c == player:
		st.trace = PackedFloat32Array()
		if rivals:
			rivals.lap_done(lt)
		var laps: int = cfg.laps
		if cfg.mode == "drift":
			pass
		elif cfg.mode in ["tt", "practice", "test"]:
			var medal := _medal(st.best)
			var names := ["", "Bronze", "Silver", "Gold"]
			hud.show_message(GameS.fmt_time(lt), ("Best lap  ·  " + names[medal]) if is_best and medal > 0 else ("Best lap" if is_best else ""), 2.4, UI.GOLD if is_best else UI.TEXT)
			if is_best:
				get_node("/root/Sfx").ui("racing", "best_time", -6.0)
		else:
			if crowd_fx and st.lap + 1 == laps:
				crowd_fx.event("final_lap")
			if radio and st.lap < laps:
				radio.event("lap", {"final": st.lap + 1 == laps, "done": st.lap, "laps": laps, "best": is_best})
			if st.lap + 1 == laps:
				hud.show_message("Final lap", GameS.fmt_time(lt), 2.2)
				get_node("/root/Sfx").ui("racing", "final_lap", -6.0)
			elif st.lap < laps:
				hud.show_message("Lap %d" % (st.lap + 1), GameS.fmt_time(lt) + ("  ·  Best" if is_best else ""), 1.8)
				get_node("/root/Sfx").ui("racing", "lap_complete", -8.0)
	st.lap += 1
	if autopilot:
		print("LAP %s lap->%d time %.2f lt %.2f wear %.2f" % [st.name, st.lap, race_time, lt, c.tyre_wear])
	if st.lap > cfg.laps:
		st.finished = true
		st.finish = race_time
		st.pit = ""
		finish_order.append(c)
		if c == player:
			_player_finish()
	elif tyres_on:
		if st.pit == "req" or (c != player and _ai_wants_pit(c, st)) or (c == player and autopilot and _ai_wants_pit(c, st)):
			_pit_enter(c, st)


## The nitrous bottle fills back up after a burn while the car has a use left (update 83).
func _nos_refill(delta: float) -> void:
	for c in cars:
		if c.nos_left > 0 or c.nos_t > 0.0 or c.nos_spare <= 0 or state[c].finished:
			continue
		c.nos_charge += delta / c.NOS_REGEN
		if c.nos_charge >= 1.0:
			c.nos_charge = 0.0
			c.nos_left = 1
			c.nos_spare -= 1
			if c == player:
				get_node("/root/Sfx").ui("racing", "nitro_ready", -10.0)


## Metres left to the finish of a route.
func _to_go(st: Dictionary) -> float:
	if st.finished:
		return 0.0
	if int(st.lap) < 1:
		return track.finish_s
	return clampf(track.finish_s - float(st.s), 0.0, track.finish_s)


func _to_go_text(st: Dictionary) -> String:
	var m := _to_go(st)
	return ("%.1f km to go" % (m / 1000.0)) if m >= 1000.0 else ("%d m to go" % int(m))


## The player crosses a checkpoint of a route: the split, and how it compares with the ghost or
## the best run so far.
func _checkpoint(st: Dictionary, k: int, cs: float) -> void:
	var t: float = race_time - float(st.lap_start)
	var sub := GameS.fmt_time(t)
	var bt: PackedFloat32Array = st.get("best_trace", PackedFloat32Array())
	var b := int(cs / 10.0)
	var col := UI.TEXT
	if b < bt.size() and bt[b] > 0.0:
		var d: float = t - bt[b]
		sub += "  ·  %s%.2f" % ["+" if d >= 0.0 else "−", absf(d)]
		col = UI.BAD if d > 0.0 else UI.GOOD
	hud.show_message("Checkpoint %d" % (k + 1), sub, 2.0, col)
	get_node("/root/Sfx").ui("racing", "lap_complete", -8.0)
	if radio:
		radio.event("checkpoint", {"k": k, "of": track.cps.size()})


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
		if old > i + 1 and phase == "racing" and race_time > 8.0:
			passes += 1   # places gained on track by anyone, for the test log
		if order[i] == player and old != i + 1 and phase == "racing" and race_time > 3.0:
			get_node("/root/Sfx").ui("racing", "position_up" if i + 1 < old else "position_down", -12.0)
			hud.position_changed(i + 1 < old)
			if skill and i + 1 < old:
				skill.overtake()
	if rivals:
		rivals.positions()
	# wrong way and stuck checks for the player
	var ps: Dictionary = state[player]
	var f: Vector3 = track.fwd[ps.idx]
	var heading: float = (-player.global_transform.basis.z).dot(f)
	if heading < -0.4 and player.speed_abs > 4.0 and not player_finished and not stunt:
		_wrong_t += get_physics_process_delta_time()
		if _wrong_t > 1.2:
			_wrong_t = -2.0
			hud.show_message("Wrong way", "", 1.6, UI.BAD)
	else:
		_wrong_t = maxf(0.0, _wrong_t)
	# stuck or on its roof: the timer runs down rather than snapping back to zero, so a car
	# rocking on its roof or rolling down a bank still earns the reset button (Jesse, Dec 13:
	# flipped on the rally stage and the reset didn't work)
	var dt := get_physics_process_delta_time()
	var up: float = player.global_transform.basis.y.y
	if player.speed_abs < 1.0 or up < 0.4:
		_stuck_t += dt
	else:
		_stuck_t = maxf(0.0, _stuck_t - dt * 2.0)
	_reset_cool = maxf(0.0, _reset_cool - dt)
	# remember the last spot the car was driving cleanly, upright and on the road
	var lat: float = track.lateral(player.global_position, ps.idx)
	if up > 0.92 and player.speed_abs > 3.0 and absf(lat) < float(track.half[ps.idx]) - 0.5 and _safe_spot(ps.idx):
		_good_idx = ps.idx
	# on its roof or side for a few seconds: put it back on the road without a tap
	if phase == "racing" and not player_finished:
		_flip_t = _flip_t + dt if up < 0.25 else 0.0
		if _reset_req or _flip_t > 3.0:
			_do_reset()
	_reset_req = false


## Test hook (APEX_FLIPT=<race time>[,tap|auto]): rolls the player onto its roof at that time and
## logs the recovery. "tap" holds the gas with one finger and taps reset with a second, as on a
## phone; "auto" leaves it to the auto reset. Quits 9 s after the flip.
func _flip_test() -> void:
	var parts := OS.get_environment("APEX_FLIPT").split(",")
	var t0 := float(parts[0])
	var how := parts[1] if parts.size() > 1 else "tap"
	if race_time >= t0 and _flip_log == 0.0:
		ais.erase(player)
		autopilot = false
		var xf: Transform3D = player.global_transform
		xf.basis = xf.basis.rotated(xf.basis.z.normalized(), PI)
		xf.origin += Vector3.UP * 1.5
		player.global_transform = xf
		_flip_log = race_time
		if how == "tap":
			var g := InputEventScreenTouch.new()
			g.index = 0
			g.pressed = true
			g.position = get_viewport().get_final_transform() * hud.pads["gas"].get_global_rect().get_center()
			Input.parse_input_event(g)
	elif _flip_log > 0.0:
		var since := race_time - _flip_log
		if fmod(since, 0.5) < get_physics_process_delta_time():
			print("FLIP t %.1f up %.2f v %.1f stuck %.2f flip %.2f can %s idx %d good %d" % [since, player.global_transform.basis.y.y, player.speed_abs, _stuck_t, _flip_t, can_reset(), state[player].idx, _good_idx])
		if how == "tap" and absf(since - 2.5) < get_physics_process_delta_time() * 0.5:
			var r := InputEventScreenTouch.new()
			r.index = 1
			r.pressed = true
			r.position = get_viewport().get_final_transform() * hud.reset_b.get_global_rect().get_center()
			print("FLIP tap reset, visible %s" % hud.reset_b.is_visible_in_tree())
			Input.parse_input_event(r)
		if since > 9.0:
			get_tree().quit()


## A spot fit to put the car back down: not on a jump's run-up or landing.
func _safe_spot(i: int) -> bool:
	for j in track.jumps:
		var a: int = int(j[0])
		if absi(track.idx(i - a + track.n / 2) - track.n / 2) < int(ceil(45.0 / track.step)):
			return false
	return true


func can_reset() -> bool:
	if phase != "racing" or player_finished or _reset_cool > 0.0:
		return false
	if stunt:
		return true   # always there in Stunt Park: back to the last flag on the climb
	return _stuck_t > 1.0


## Asked for from the reset button or the pad: done on the next physics step, since a pose set
## from input handling, between steps, didn't stick on a car lying on its roof.
func _reset_player() -> void:
	_reset_req = true


func _do_reset() -> void:
	_reset_req = false
	if phase != "racing" or _reset_cool > 0.0:
		return
	if stunt:
		player.reset_to(stunt.reset_pose(player))
		_stuck_t = 0.0
		_flip_t = 0.0
		_reset_cool = 1.2
		if skill:
			skill.lose()
		return
	var i: int = _good_idx
	var cur: int = state[player].idx
	# never further back than ~120 m, nor ahead of where the car is
	var back: int = track.idx(cur - i)
	if i < 0 or back > int(120.0 / track.step) or back < 0:
		i = track.idx(cur - 3)
		for k in 40:
			if _safe_spot(i):
				break
			i = track.idx(i - 1)
	player.reset_to(track.pose(i, clampf(track.line[i], -track.half[i] + 1.5, track.half[i] - 1.5), 0.6))
	if skill:
		skill.lose()
	_stuck_t = 0.0
	_flip_t = 0.0
	_reset_cool = 1.2
	if drift_mode:
		drift_mode.lose("Reset")


## A car that comes to the race still damaged shows it (build 18): scuffs on the nose for engine
## damage and down a side or the tail for body damage, the same each race until it is repaired.
func _old_scuffs(c) -> void:
	var d: Dictionary = c.damage
	var r := RandomNumberGenerator.new()
	r.seed = hash(str(c.car_id) + "scuffs")
	var z := {}
	if float(d.get("engine", 0.0)) > 0.03:
		z.front = {"lvl": minf(float(d.engine) * 1.4, 1.0), "x": r.randf_range(-0.4, 0.4), "y": -0.2}
	var body := float(d.get("body", 0.0))
	if body > 0.03:
		var sides := ["left", "right", "rear"]
		var n := 1 if body < 0.35 else 2
		for k in n:
			var sd: String = sides.pop_at(r.randi_range(0, sides.size() - 1))
			z[sd] = {"lvl": minf(body * 1.2, 1.0), "x": r.randf_range(-0.6, 0.6), "y": r.randf_range(-0.5, 0.1)}
	if not z.is_empty():
		c.scuff = z
		c.show_scuffs(true)


func _on_player_impact(_c, strength: float, _pos: Vector3, _other) -> void:
	if phase != "racing":
		return
	if strength > 0.08 and rivals:
		rivals.dirty()
	if strength > 0.03:
		contacts += 1
		if cfg.mode == "clean" and contacts == 1:
			hud.show_message("Contact", "Clean race bonus lost", 2.0, UI.BAD)
	cam.shake(clampf(strength * 0.8, 0.05, 0.6))
	if radio:
		radio.event("hit", strength)
	if crowd_fx:
		crowd_fx.event("hit", strength)
	haptics.hit(strength, _other)


func player_info() -> Dictionary:
	var st: Dictionary = state.get(player, {})
	var lap_time := 0.0
	if phase in ["racing", "finished", "rewind"]:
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
	return {"ghost": ghost.play_time if ghost and key_is_lap_ghost() else 0.0, "pos": st.get("pos", 1), "count": cars.size(), "lap": maxi(1, st.get("lap", 1)), "laps": cfg.laps,
		"lap_time": lap_time if not player_finished else st.get("last", 0.0), "best": st.get("best", 0.0), "delta": delta, "delta_valid": dv,
		"ahead": ahead, "behind": behind, "to_go": _to_go(st) if track.p2p else -1.0, "route": track.finish_s if track.p2p else 0.0,
		"record": _route_record()}


## Your nemesis in this race (build 149), for the HUD: {"name", "pos", "gap" s (+ ahead of you,
## - behind), "wins"}, or {} when they aren't racing.
func nemesis_info() -> Dictionary:
	var nem: String = game.nemesis()
	if nem == "" or player == null or not state.has(player):
		return {}
	for c in cars:
		if c == player or not ais.has(c) or str(ais[c].name) != nem:
			continue
		var st: Dictionary = state[c]
		var pace: float = maxf(player.speed_abs, 12.0)
		var gap := (float(st.progress) - float(state[player].progress)) / pace
		return {"name": nem, "pos": int(st.get("pos", 0)), "gap": gap, "wins": int(game.feud().get("wins", 0))}
	return {}


## A route has no lap to beat (polish, update 94): the HUD shows your class record for this route
## and its conditions instead of an empty best lap.
var _rec_cache := -1.0
func _route_record() -> float:
	if not track.p2p or game == null:
		return 0.0
	if _rec_cache < 0.0:
		_rec_cache = float(game.save.records.get(str(cfg.get("variant", cfg.track)) + "|" + str(game.cls(cfg.car).id), 0.0))
	return _rec_cache


func key_is_lap_ghost() -> bool:
	return ghost != null and drift_mode == null


## The event's goal and how it stands right now, for the HUD (polish pass 4, build 30):
## [text, colour], or an empty text when the mode has no goal to track.
func goal_status() -> Array:
	if player == null or not state.has(player) or not phase in ["racing", "finished"]:
		return ["", UI.MUTED]
	var pos: int = int(state[player].get("pos", 1))
	match cfg.mode:
		"overtake":
			return ["Goal: top %d" % cfg.goal, UI.GOOD if pos <= int(cfg.goal) else UI.GOLD]
		"clean":
			if contacts > 0:
				return ["Contact made: clean bonus lost", UI.BAD]
			return ["Goal: top %d, no contact" % cfg.goal, UI.GOOD if pos <= int(cfg.goal) else UI.GOLD]
		"duel":
			if cfg.field.is_empty():
				return ["", UI.MUTED]
			return ["Goal: beat %s" % cfg.field[0].name, UI.GOOD if pos == 1 else UI.GOLD]
		"tt":
			if tt_targets.size() < 3:
				return ["", UI.MUTED]
			var m := _medal(float(state[player].get("best", 0.0)))
			if m >= 3:
				return ["Gold lap set", UI.GOLD]
			return ["Next: %s %s" % [["Bronze", "Silver", "Gold"][m], GameS.fmt_time(tt_targets[m])], UI.TEXT if m == 0 else UI.GOOD]
		"champ":
			return ["Round %d of %d" % [int(cfg.round) + 1, game.event(cfg.event).get("tracks", []).size()], UI.MUTED]
		"race":
			if cfg.get("series", "") != "":
				return ["Goal: podium opens the next round", UI.GOOD if pos <= 3 else UI.GOLD]
			if cfg.get("event", "") != "" or cfg.get("daily", "") != "":
				return ["Goal: win", UI.GOOD if pos == 1 else UI.GOLD]
	return ["", UI.MUTED]


func _mode_line() -> String:
	match cfg.mode:
		"tt":
			if track.gravel:
				return "Stage leader %s  ·  Gold is the stage win" % GameS.fmt_time(tt_targets[2])
			return "Bronze %s  ·  Silver %s  ·  Gold %s" % [GameS.fmt_time(tt_targets[0]), GameS.fmt_time(tt_targets[1]), GameS.fmt_time(tt_targets[2])]
		"practice":
			return "Practice  ·  %d laps" % cfg.laps
		"drift":
			return "Slide for points  ·  %d seconds" % int(cfg.get("secs", 60))
		"drag":
			return "%s against %s  ·  rev into the green" % [GameS.drag_dist_name(float(cfg.get("dist", 402.34))), str(cfg.field[0].name)]
		"test":
			return "Test drive  ·  nothing is saved"
		"overtake":
			return "Finish in the top %d" % cfg.goal
		"clean":
			return "Top %d, no contact" % cfg.goal
		"duel":
			return "Beat " + cfg.field[0].name
		"champ":
			return "Round %d of %d" % [cfg.round + 1, game.event(cfg.event).tracks.size()]
	if track.p2p:
		return "Point to point  ·  %.1f km" % (track.finish_s / 1000.0)
	return "%d laps%s" % [cfg.laps, "  ·  Tyres wear, pit with the Pit button" if tyres_on else ""]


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
		DirAccess.make_dir_recursive_absolute(Prof.shot_dir())
		var f := OS.get_environment("APEX_FOLLOW")
		if f != "":
			for c in cars:
				if c.name == f:
					cam.target = c
					cam.snap()
	var vp := get_viewport()
	if _shot_pending:
		_shot_pending = false
		if OS.get_environment("APEX_NOHUD") != "":   # test hook (build 151): pictures without the HUD
			hud.visible = false
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(Prof.shot_dir() + "/shot_%04d.png" % _shot_n)
		print("SHOT ", _shot_n, " t ", snappedf(race_time, 0.1), "  draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			" objects ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			" prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			" vram MB ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576,
			" cam ", cam.global_position, " car ", player.global_position if player else Vector3.ZERO)
		if OS.get_environment("APEX_PROBE") != "":   # test hook: what is the camera inside of
			var cp := cam.global_position
			for gi in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
				var g := gi as GeometryInstance3D
				if g is MultiMeshInstance3D:
					var mm: MultiMesh = (g as MultiMeshInstance3D).multimesh
					if mm == null or mm.mesh == null:
						continue
					var ab := mm.mesh.get_aabb()
					for k in mm.instance_count:
						var xf: Transform3D = g.global_transform * mm.get_instance_transform(k)
						if ab.grow(0.5).has_point(xf.affine_inverse() * cp):
							var mt: Material = g.material_override if g.material_override else mm.mesh.surface_get_material(0)
							print("PROBE mm ", g.name, " #", k, " ", xf.origin, " size ", ab.size * xf.basis.get_scale(), " ", mm.mesh.get_class(), " ", (mt as BaseMaterial3D).albedo_color if mt is BaseMaterial3D else mt)
				elif g.get_aabb().has_point(g.global_transform.affine_inverse() * cp):
					var mi := g as MeshInstance3D
					var mt2: Material = g.material_override if g.material_override else (mi.mesh.surface_get_material(0) if mi and mi.mesh and mi.mesh.get_surface_count() > 0 else null)
					print("PROBE ", g.get_path(), " ", g.global_position, " ", g.get_aabb().size, " ", (mt2 as BaseMaterial3D).albedo_color if mt2 is BaseMaterial3D else mt2, " cull ", (mt2 as BaseMaterial3D).cull_mode if mt2 is BaseMaterial3D else -1)
					if OS.get_environment("APEX_PROBE") == g.name:
						g.visible = false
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
		if OS.get_environment("APEX_CAMS") != "":
			# camera check: each shot in the next of these camera modes, e.g. "2,3"
			var ms := OS.get_environment("APEX_CAMS").split(",")
			cam.mode = int(ms[_shot_n % ms.size()])
	if t > _shot_cfg[1]:
		get_tree().quit()


var _fps_acc := 0.0
var _fps_n := 0
var _fps_t := 0.0
var _fps_on := -1
var _wall_last := 0
var _wall := PackedFloat32Array()   # APEX_FPSLOG: wall time of every racing frame, ms
var _gpuw := PackedFloat32Array()   # and the graphics time of each
var _hitch_t := 0.0


func _fps_log(delta: float) -> void:
	if OS.get_environment("APEX_HITCH") != "" and phase != "loading":
		# test: every long frame from the reveal on, then quit 15 s into the race
		_hitch_t += delta
		if delta > 0.05:
			print("HITCH %.0f ms at %.2f s (%s)" % [delta * 1000.0, _hitch_t, phase])
		if phase == "racing" and race_time > 15.0:
			print("HITCH END total %.1f s" % _hitch_t)
			get_tree().quit()
	if _fps_on < 0:
		_fps_on = 1 if OS.get_environment("APEX_FPSLOG") != "" else 0
		if _fps_on == 1:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if _fps_on == 0 or phase != "racing":
		_wall_last = 0
		return
	var now := Time.get_ticks_usec()
	if _wall_last > 0:
		_wall.append((now - _wall_last) / 1000.0)
	_wall_last = now
	_fps_t += delta
	var g_ms := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_gpuw.append(g_ms)
	_fps_acc += g_ms
	_fps_n += 1
	if _fps_t > 3.0:
		print("FPSLOG proc ms %.2f phys ms %.2f  frames %d in %.1f s  fps %.1f  gpu ms %.1f  cpu ms %.1f  draws %d prims %d" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, _fps_n, _fps_t, _fps_n / _fps_t, _fps_acc / _fps_n,
			RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		var vr := get_viewport().get_viewport_rid()
		var parts := []
		for ty in [["vis", RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE], ["shadow", RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]]:
			parts.append("%s obj %d draws %d prims %d" % [ty[0], RenderingServer.viewport_get_render_info(vr, ty[1], RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, ty[1], RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), RenderingServer.viewport_get_render_info(vr, ty[1], RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)])
		print("FPSPASS " + "  |  ".join(parts))
		_fps_t = 0.0
		_fps_acc = 0.0
		_fps_n = 0


## The frame watch (build 16, widened in build 23): every two seconds it looks at the frame rate
## and at where the time went. When the frame rate falls short of the setting:
## - if the graphics chip is the slow part, the 3D is drawn a little smaller (down to 50%);
## - if the processor is the slow part, or the 3D is already as small as it goes, the track draws
##   less (spectators nearer, shorter shadows, then no glow; track_builder.set_detail).
## With room to spare it goes back up, slowly, so it does not see-saw. The HUD readout shows
## the frame rate, processor and graphics times and the 3D size.
var _dyn_t := 0.0
var _dyn_n := 0
var _dyn_gpu := 0.0
var _dyn_cpu := 0.0
var _dyn_scale_changed := false
var _dyn_calm := 0.0      # seconds left before the next change is allowed
var _dyn_good := 0        # windows in a row with room to spare
var _dyn_need := 3        # calm windows needed before stepping back up (doubles after a bounce)
var _dyn_up_at := -100.0  # race time of the last step back up
var gpu_ms := 0.0
var cpu_ms := 0.0
var _ai_tick := 0


func _dyn_res(delta: float) -> void:
	if phase != "racing" or OS.get_environment("APEX_NODYN") != "":
		return
	var vp := get_viewport()
	var rid := vp.get_viewport_rid()
	if _dyn_n == 0 and _dyn_t == 0.0:
		RenderingServer.viewport_set_measure_render_time(rid, true)
	_dyn_gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	# processor time this frame: scripts, the physics steps it ran, and preparing the drawing
	var ticks := minf(float(Engine.physics_ticks_per_second) * delta, float(Engine.max_physics_steps_per_frame))
	_dyn_cpu += (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * ticks) * 1000.0 \
		+ RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_dyn_n += 1
	_dyn_t += delta
	_dyn_calm -= delta
	if _dyn_t < 2.0:
		return
	gpu_ms = _dyn_gpu / _dyn_n
	cpu_ms = _dyn_cpu / _dyn_n
	var fps := _dyn_n / _dyn_t
	_dyn_t = 0.0001
	_dyn_n = 0
	_dyn_gpu = 0.0
	_dyn_cpu = 0.0
	var target := float(Engine.max_fps if Engine.max_fps > 0 else 60)
	var budget := 1000.0 / target
	var top: float = game.render_scale()
	var lo := 0.5
	var s := vp.scaling_3d_scale
	var det: int = builder.detail if builder else 0
	if fps < target * 0.92:
		_dyn_good = 0
		if _dyn_calm > 0.0:
			return
		var gpu_bound := gpu_ms > budget * 0.8 or (cpu_ms < budget * 0.75)
		# a step back up that had to be undone soon after: wait twice as long before the next one,
		# so the picture doesn't keep going sharp and soft (perf pass, build 80)
		if race_time - _dyn_up_at < 15.0:
			_dyn_need = mini(_dyn_need * 2, 30)
			_dyn_up_at = -100.0
		# update 51: the 3D size first drops only to 85% of its top; then the track draws less
		# (spectators, prop shadows, shadow reach), which costs the same at any size, and only
		# then does the size go on down. High kept its sharpness and still fell short before,
		# because the shadow pass didn't get any cheaper as the picture shrank.
		var mid := maxf(lo, top * 0.85)
		if gpu_bound and s > mid + 0.01:
			vp.scaling_3d_scale = maxf(mid, s - 0.1)
			_dyn_scale_changed = true
			_dyn_calm = 3.0
		elif det < 2 and builder:
			builder.set_detail(det + 1)
			_dyn_calm = 3.0
		elif gpu_bound and s > lo + 0.01:
			vp.scaling_3d_scale = maxf(lo, s - 0.1)
			_dyn_scale_changed = true
			_dyn_calm = 3.0
		elif det < 3 and builder:
			builder.set_detail(det + 1)
			_dyn_calm = 3.0
		if autopilot:
			print("FRAMEWATCH down fps %.1f cpu %.1f gpu %.1f scale %.2f detail %d" % [fps, cpu_ms, gpu_ms, vp.scaling_3d_scale, builder.detail if builder else 0])
	elif fps > target * 0.97 and cpu_ms < budget * 0.7 and (gpu_ms <= 0.0 or gpu_ms < budget * 0.6):
		_dyn_good += 1
		# step back up after 3 calm windows (6 s); the drawing detail first, then the size
		if _dyn_good >= _dyn_need and _dyn_calm <= 0.0:
			_dyn_good = 0
			_dyn_up_at = race_time
			var mid_u := maxf(lo, top * 0.85)
			# back up in the reverse order: glow, the lower sizes, the track detail, the top size
			if det >= 3 and builder:
				builder.set_detail(det - 1)
			elif s < mid_u - 0.01:
				vp.scaling_3d_scale = minf(mid_u, s + 0.05)
				_dyn_scale_changed = true
			elif det > 0 and builder:
				builder.set_detail(det - 1)
			elif s < top - 0.01:
				vp.scaling_3d_scale = minf(top, s + 0.05)
				_dyn_scale_changed = true
			_dyn_calm = 4.0
	else:
		_dyn_good = 0


var _vsync_us := int(float(OS.get_environment("APEX_VSYNC")) * 1000.0) if OS.get_environment("APEX_VSYNC") != "" else 0


class _StepMark extends Node:
	static var end_us := 0
	static var end_frame := -1
	var first := false
	func _physics_process(_d: float) -> void:
		var now := Time.get_ticks_usec()
		if first:
			if end_frame == Engine.get_process_frames():
				Prof.add("server", now - end_us)
		else:
			end_us = now
			end_frame = Engine.get_process_frames()


## test hook: APEX_PERFLOG=<secs> prints how busy each frame was and what the scene holds, every <secs>,
## to find what builds up over a long session (Jesse's slow-down that a trip out of the app cleared)
var _plog_t := 0.0
var _plog_n := 0
var _plog_f0 := 0
var _plog_every := float(OS.get_environment("APEX_PERFLOG")) if OS.get_environment("APEX_PERFLOG") != "" else 0.0
func _perf_log(delta: float) -> void:
	_plog_t += delta
	_plog_n += 1
	if _plog_t < _plog_every:
		return
	print("PERF t %.0f fps %.1f proc %.2f ms phys %.2f ms nodes %d objs %d orphans %d bodies %d pairs %d draws %d" % [race_time,
		_plog_n / _plog_t, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	print("PERFRND rcpu %.2f rgpu %.2f objs %d prims %d draws %d shadow_objs %d shadow_draws %d" % [
		RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()),
		RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(get_viewport().get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
		RenderingServer.viewport_get_render_info(get_viewport().get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])
	print("PERFSTEP ms per physics step:" + Prof.dump(Engine.get_physics_frames() - _plog_f0))
	if _plog_f0 == 0 or OS.get_environment("APEX_PERFCLS") != "" and race_time > 20.0 and race_time < 31.0:
		var cls := {}
		var stack: Array = [get_tree().root]
		while not stack.is_empty():
			var nd: Node = stack.pop_back()
			var c := nd.get_class()
			if nd is CollisionObject3D or nd is Area3D or nd is AudioStreamPlayer3D or nd is VisibleOnScreenNotifier3D or nd is Light3D or nd is GPUParticles3D or nd is CPUParticles3D or nd is RayCast3D or nd is ShapeCast3D:
				cls[c] = cls.get(c, 0) + 1
			if nd is AudioStreamPlayer3D and (nd as AudioStreamPlayer3D).playing:
				var key := "playing3d:" + (str(nd.get_parent().get_parent().name) + "/" + str(nd.get_parent().name) + "/" + str(nd.name)).left(60)
				cls[key] = cls.get(key, 0) + 1
			if nd is AudioStreamPlayer and (nd as AudioStreamPlayer).playing:
				cls["playing2d"] = cls.get("playing2d", 0) + 1
			if nd.is_physics_processing():
				cls["pp:" + c] = cls.get("pp:" + c, 0) + 1
			if nd.is_processing():
				var scr = nd.get_script()
				var pk: String = "p:" + (scr.resource_path.get_file() if scr else c)
				cls[pk] = cls.get(pk, 0) + 1
			if nd is VisualInstance3D and (nd as Node3D).is_visible_in_tree():
				cls["vis:" + c] = cls.get("vis:" + c, 0) + 1
				if nd is GeometryInstance3D and (nd as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					cls["shadowcast"] = cls.get("shadowcast", 0) + 1
			if nd is Light3D and (nd as Light3D).shadow_enabled and (nd as Node3D).is_visible_in_tree():
				cls["shadowlight:" + c] = cls.get("shadowlight:" + c, 0) + 1
			stack.append_array(nd.get_children())
		print("PERFCLS ", cls)
	_plog_f0 = Engine.get_physics_frames()
	_plog_t = 0.0
	_plog_n = 0


func _process(delta: float) -> void:
	if _plog_every > 0.0:
		_perf_log(delta)
	if _vsync_us > 0:
		# test hook (APEX_VSYNC=ms): hold each frame to the next refresh, as a phone's screen does
		var now := Time.get_ticks_usec()
		OS.delay_usec(_vsync_us - now % _vsync_us)
	if phase == "racing" and race_time > 2.0 and OS.get_environment("APEX_DRAWPROBE") != "":
		load("res://tools/probe_draw.gd").new().dump(self)
		get_tree().quit()
		return
	_fps_log(delta)
	_dyn_res(delta)
	_pace_watch(delta)
	if cam and hud and hud.mirror_b and hud.mirror_b.get_meta("on", false) != cam.looking_back():
		hud.mirror_b.set_meta("on", cam.looking_back())   # lit for as long as the view is turned round
		hud.mirror_b.queue_redraw()
	if not _street_lights.is_empty() and player:
		_street_t -= delta
		if _street_t <= 0.0:
			_street_t = 0.2
			_move_street_lights()
	if phase == "loading":
		return
	_shots(delta)
	haptics.tick(delta, phase == "racing" and player != null and cam != null and cam.target == player and not state.get(player, {}).get("finished", false))
	if phase == "lights":
		haptics.line(delta)
	if _ui_test_on and phase == "racing":
		_ui_test()
	if rline and player:
		rline.update(state[player].s, player.speed)
	if ghost and drift_mode and phase in ["racing", "finished"]:
		ghost.show_at(race_time)
	elif ghost and player and phase in ["racing", "finished"] and not state[player].finished:
		ghost.show_at(race_time - state[player].lap_start)
	for c in cars:
		RaceFx.update_car_fx(c, cam)
	if rain:
		RaceFx.update_rain(rain, cam, cam.target if cam else player)
	if speed_lines and player:
		StyleFx.update_speed_lines(speed_lines, player.speed_abs, phase == "racing" and cam.target == player and bool(game.setting("speed_lines")))
	if trails and phase != "replay":   # the replay draws them itself, after it moves the cars
		trails.step(cars, cam, delta)
	# smoke, skids, nearest engines
	for c in cars:
		var sm: GPUParticles3D = c.get_meta("smoke")
		var near_cam: bool = cam == null or c.global_position.distance_squared_to(cam.global_position) < 70.0 * 70.0
		var live: bool = phase != "rewind" and (phase != "replay" or replay.playing)   # the replay records skids (update 76)
		sm.emitting = (near_cam and c.skid > 0.35 and c.grounded >= 2 and live and not track.gravel and cfg.track != "offroad") or (_force_smoke and c == player)
		if sm.emitting:
			sm.amount_ratio = clampf((c.skid - 0.3) / 0.4, 0.3, 1.0)
		if not phase in ["rewind", "replay"]:
			skids.track_car(c)
	_audio_t -= delta
	if _audio_t <= 0.0:
		_audio_t = 0.4
		var others := cars.filter(func(x): return x != player)
		others.sort_custom(func(a, b): return a.global_position.distance_squared_to(cam.global_position) < b.global_position.distance_squared_to(cam.global_position))
		# the nearest few, plus (update 64) up to two more that are sliding or locking up within
		# earshot, so a rival's squeal ahead is heard even when it isn't one of the nearest
		var n_near: int = 4 if _q >= 2 else 3
		var extra := 0
		_audible.clear()
		for i in others.size():
			var on: bool = i < n_near
			if not on and extra < 2 and others[i].skid > 0.4 and others[i].global_position.distance_squared_to(cam.global_position) < 90.0 * 90.0:
				on = true
				extra += 1
			others[i].get_meta("audio").set_active(on)
			if on:
				_audible.append(others[i])
	# where you hear the race from, and rivals alongside a little louder (update 64)
	if cam:
		CarAudio.listener_pos = cam.global_position
		var tgt = cam.target if cam.target else player
		CarAudio.listener_vel = tgt.linear_velocity if tgt is RigidBody3D else Vector3.ZERO
		for c in _audible:
			if is_instance_valid(c):
				var d: float = c.global_position.distance_to(cam.global_position)
				c.get_meta("audio").near_boost = 5.0 * clampf((16.0 - d) / 10.0, 0.0, 1.0)
	if player_finished and phase == "finished" and results_ui == null:
		finish_t -= delta
		if finish_t <= 0.0:
			_show_results()
	elif _win_shot > 0.0 and race_time > _win_shot and results_ui == null:
		# test hook (APEX_WINSHOT=seconds): play the win show mid-race, for screenshots
		_win_shot = 0.0
		_celebrate("Test")
	elif autopilot and _end_at > 0.0 and race_time > _end_at and results_ui == null:
		# test hook (APEX_ENDAT=seconds): show the results early, for screenshots on a slow renderer
		_end_at = 0.0
		_show_results()


# ------------------------------------------------------------------ finish
func _player_finish() -> void:
	player_finished = true
	phase = "finished"
	finish_t = 3.0
	if skill:
		skill.finish()
	var st: Dictionary = state[player]
	get_node("/root/Sfx").ui("racing", "race_finish", -4.0)
	if radio:
		radio.event("finish", int(st.get("pos", 0)))
	if crowd_fx:
		crowd_fx.event("finish")
	if track_life:
		track_life.finish_volley()
	if drag_mode:
		var et_p: float = float(drag_mode.et.get(player, 0.0))
		if drag_mode.won:
			_celebrate(("%.3f s" % et_p) if et_p > 0.0 else "")
		else:
			# polish pass 3: a loss shows both times, so you can see how far off the run was
			var et_r: float = float(drag_mode.et.get(drag_mode.rival, 0.0))
			var sub_l := ""
			if et_p > 0.0 and et_r > 0.0:
				sub_l = "You %.3f s  ·  %s %.3f s" % [et_p, drag_mode.rival_name, et_r]
			elif et_p > 0.0:
				sub_l = "%.3f s" % et_p
			hud.show_message("%s wins" % drag_mode.rival_name, sub_l, 3.0, UI.TEXT)
		get_node("/root/Sfx").ui("racing", "new_record" if drag_mode.won else "position_down", -8.0)
	elif drift_mode:
		var dm: int = drift_mode.medal()
		var sub := "Score " + GameS.fmt_money(drift_mode.total)
		if ghost and ghost.run_done(drift_mode.total, cfg.car, race_time):
			sub += "  ·  New best, ghost saved"
			drift_mode.set_meta("new_best", true)
		hud.show_message(["Time", "Bronze", "Silver", "Gold"][dm], sub, 3.0, [UI.TEXT, UI.BRONZE, UI.SILVER, UI.GOLD][dm])
	elif cfg.mode in ["tt", "practice", "test"]:
		var medal := _medal(st.best)
		hud.show_message(["Session over", "Bronze", "Silver", "Gold"][medal], "Best lap " + GameS.fmt_time(st.best), 3.0, [UI.TEXT, UI.BRONZE, UI.SILVER, UI.GOLD][medal])
	else:
		var p: int = st.pos
		if p == 1:
			_celebrate("1st of %d  ·  %s" % [cars.size(), GameS.fmt_time(float(st.finish) if float(st.finish) > 0.0 else race_time)])
		else:
			hud.show_message("P%d" % p, "Finished", 3.0, UI.TEXT)


## First place: confetti cannons either side of the road past the line and the YOU WIN! banner.
## The results wait a little longer so the show can play out (build 38).
func _celebrate(sub: String) -> void:
	finish_t = 4.4
	hud.show_win(sub)
	var fw := preload("res://scripts/fireworks.gd").new()
	add_child(fw)
	fw.setup(track, player, _q)


func _classification() -> Array:
	var rows := []
	for c in cars:
		var st: Dictionary = state[c]
		var t: float = st.finish
		if not st.finished:
			# project the finish from current pace
			var total: float = track.finish_s if track.p2p else cfg.laps * track.length
			var done := maxf(st.progress, 1.0)
			var pace := done / maxf(race_time, 1.0)
			t = race_time + maxf(total - done, 0.0) / maxf(pace, 5.0)
		rows.append({"name": st.name, "car": c.display_name, "car_id": str(c.car_id), "time": t, "best": st.best, "player": c == player, "done": st.finished, "progress": float(st.progress)})
	# cars still running keep their order on the road: a projection from average pace could put a
	# car that is behind on track ahead of the one in front of it (polish pass 2, build 28)
	var running := rows.filter(func(r): return not r.done)
	running.sort_custom(func(a, b): return a.progress > b.progress)
	for i in range(1, running.size()):
		running[i].time = maxf(running[i].time, running[i - 1].time + 0.1)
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
	var res := {"position": ppos if not (cfg.mode in ["tt", "practice", "test"]) else 0, "best_lap": st.best, "damage": player.damage.duplicate(),
		"contacts": contacts, "medal": _medal(st.best), "order": rows, "distance": st.progress, "grid": grid_pos,
		"fastest": fastest and cars.size() > 1, "rewinds": rewind.used if rewind else 0,
		"top_kmh": int(top_kmh), "nos_used": nos_used}
	if rivals:
		res.rivals = rivals.result()
	if skill:
		# style points pay credits (update 79): what was earned, what the deductions took off
		skill.finish()
		res.style = skill.total
		res.style_minus = skill.minus
		res.style_best = skill.best_chain
		res.style_cuts = skill.cuts
		res.style_contacts = skill.contacts
		res.style_knocks = skill.knocks
		res.style_drift = skill.drift_total
	if drag_mode:
		res.position = 1 if drag_mode.won else 2
		res.best_lap = 0.0
		res.drag_won = drag_mode.won
		res.drag_et = float(drag_mode.et.get(player, 0.0))
		res.drag_trap = float(drag_mode.trap.get(player, 0.0))
		res.distance = clampf(float(drag_mode.travelled(player)), 0.0, float(drag_mode.dist))
		res.fastest = false
	if drift_mode:
		res.position = 0
		res.best_lap = 0.0
		res.drift_score = drift_mode.total
		res.medal = drift_mode.medal()
		if autopilot:
			print("DRIFT score %d medal %d chains %d best_chain %d longest %.1f" % [drift_mode.total, res.medal, drift_mode.chains, drift_mode.best_chain, drift_mode.longest])
	if OS.get_environment("APEX_TEST") != "":
		print("PASSES %d" % passes)
		if _wall.size() > 10:
			# frame wall time per fifth of the race, to see anything that builds up as it goes
			var nb := 10
			var n5 := _wall.size() / nb
			var parts := []
			for k in nb:
				var a := _wall.slice(k * n5, (k + 1) * n5)
				var sum := 0.0
				for x in a:
					sum += x
				a.sort()
				parts.append("%.1f" % (sum / a.size()))
			print("WALLMS ", "  ".join(parts))
			var gs := 0.0
			for x in _gpuw:
				gs += x
			print("GPUMS avg %.2f over %d frames" % [gs / maxi(1, _gpuw.size()), _gpuw.size()])
		if rivals:
			print("RIVALRES ", rivals.result())
		for r in rows:
			print("RESULT P%d %-14s %-32s time %s best %s" % [r.pos, r.name, r.car, GameS.fmt_time(r.time), GameS.fmt_time(r.best)])
		print("PLAYER contacts ", contacts, " damage ", player.damage, " top_kmh %.0f nos %d" % [top_kmh, nos_used])
		for c in cars:
			var d = ais.get(c)
			print("AISTAT %-14s %-28s hits %d car_hits %d respawns %d spins %d back %.1f turns %d" % [String(d.name) if d else "?", c.spec.name, c.get_meta("hits", 0), c.get_meta("car_hits", 0), d.respawns if d else -1, d.spins if d else -1, d.back_t if d else 0.0, d.turnarounds if d else 0])
			if d:
				print("AIPERS %-14s late %.2f stub %.2f temper %.2f lockups %d wides %d passes %d dives %d" % [String(d.name), d.late_brake, d.stubborn, d.temper, d.lockups, d.wides, d.passes, d.dives])
		if OS.get_environment("APEX_RESULTS") == "":
			get_tree().quit()
			return
	if (drift_mode or drag_mode) and autopilot and OS.get_environment("APEX_RESULTS") == "":
		get_tree().quit()
		return
	var out: Dictionary = game.finish_race(res) if not cfg.mode in ["practice", "test"] else {"earned": 0, "notes": [], "success": false, "champ": {}, "repair": game.repair_cost(cfg.car)}
	if OS.get_environment("APEX_LONGWIN") != "":    # test hook: a winnings list as long as Jesse's
		var ls: Array = out.get("lines", [])
		for g in ["Fastest lap", "4 places gained", "First completion", "Style points", "Driver level 10", "Goal: Podium habit", "Goal: Road trip", "Goal: Purple sector", "Goal: Seasoned", "Goal: Night owl"]:
			ls.append([g, 2000])
		out["lines"] = ls
		out["level_up"] = true
		out["level"] = 10
		out["xp"] = 500
	if OS.get_environment("APEX_TIERSHOT") != "":   # test hook: show the tier banner
		out["tier_done"] = {"title": "Club tier complete", "sub": "Amateur (class C) events are next.", "story": GameS.STORY.D.close}
	if OS.get_environment("APEX_TITLESHOT") != "" and cfg.mode == "champ":   # test hook: end the season now
		var tp := int(OS.get_environment("APEX_TITLESHOT"))
		out.champ["final"] = tp
		out.champ["place"] = tp
	if cfg.mode == "champ" and out.get("champ", {}).has("final"):
		# the season's last round gets its own moment before the results (update 52)
		var card := _title_card(out)
		results_ui = card   # holds the finish so the results aren't built twice while the card is up
		overlay.add_child(card)
		_pad_focus_in.call_deferred(card)
		get_tree().create_timer(0.5).timeout.connect(func(): get_node("/root/Sfx").ui("racing", "new_record", -4.0))
		if OS.get_environment("APEX_RESULTS") != "":   # test hook: picture the card, then move on
			await get_tree().create_timer(3.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/title.png")
			card.queue_free()
		await card.tree_exited
	if skill:
		for key in ["style", "style_minus", "style_best", "style_cuts", "style_contacts", "style_knocks"]:
			out[key] = res.get(key, 0)
	results_ui = _results_panel(rows, out)
	hud.visible = false   # the driving controls and gauges have no use behind the results
	overlay.add_child(results_ui)
	_pad_focus_in.call_deferred(results_ui)
	if out.get("level_up", false) or out.has("tier_done") or "New class record" in out.get("notes", []):
		get_tree().create_timer(0.6).timeout.connect(func(): get_node("/root/Sfx").ui("racing", "new_record", -6.0))
	elif not out.get("goals", []).is_empty():
		get_tree().create_timer(0.6).timeout.connect(func(): get_node("/root/Sfx").ui("racing", "checkpoint", -6.0))
	if OS.get_environment("APEX_RESULTS") != "":
		print("RESULTS ", out)
		var rw_s := OS.get_environment("APEX_RESULTS_WAIT")
		await get_tree().create_timer(float(rw_s) if rw_s != "" else 1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/results.png")
		if OS.get_environment("APEX_VIDEO") != "":
			_open_replay()
			replay._set_cam(1)
			replay.t = 5.0
			await get_tree().create_timer(1.0).timeout
			await replay.export_video()
			await get_tree().create_timer(0.5).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/replay_video_done.png")
			get_tree().quit()
			return
		if OS.get_environment("APEX_REPLAY") != "":
			_open_replay()
			for shot in [["tv", 0, 6.0], ["chase", 1, 9.0], ["orbit", 2, 12.0], ["free", 3, 10.0]]:
				replay._set_cam(shot[1])
				replay.t = shot[2]
				await get_tree().create_timer(1.2).timeout
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("/tmp/replay_%s.png" % shot[0])
			replay._orbit_dist = float(OS.get_environment("APEX_ORBIT")) if OS.get_environment("APEX_ORBIT") != "" else replay._orbit_dist
			replay._photo_mode()
			await get_tree().create_timer(3.5).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/replay_photo.png")
			await replay._save_photo()
			await get_tree().create_timer(0.4).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/replay_saved.png")
			replay.stop()
			await get_tree().create_timer(0.6).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/replay_back.png")
		get_tree().quit()


func _results_panel(rows: Array, out: Dictionary) -> Control:
	var bg := ColorRect.new()
	bg.color = Color(0.028, 0.035, 0.055, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.theme = UI.theme()
	var p := UI.panel(Vector4(32, 26, 32, 26))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.custom_minimum_size = Vector2(1060, 0)
	p.position = Vector2(-530, -300)
	bg.add_child(p)
	var v := UI.vbox(12)
	p.add_child(v)
	var head := UI.hbox()
	var hv := UI.vbox(2)
	hv.add_child(UI.caps(game.variant_name(cfg.variant), 13))
	var title := "Results"
	if drag_mode:
		title = "You win" if drag_mode.won else "Not this time"
	elif drift_mode:
		title = ["No medal", "Bronze", "Silver", "Gold"][drift_mode.medal()]
	elif cfg.mode == "tt":
		title = ["No medal", "Bronze", "Silver", "Gold"][_medal(state[player].best)]
	elif cfg.mode == "champ" and out.champ.has("final"):
		title = "Championship P%d" % out.champ.final
	elif cfg.mode in ["overtake", "clean", "duel", "race"] and cfg.event != "":
		title = "Success" if out.success else "Not this time"
	hv.add_child(UI.heading(title, 44))
	var champ_t: Array = out.get("champ", {}).get("table", []) if cfg.mode == "champ" else []
	if not champ_t.is_empty() and not out.champ.has("final"):
		var pl_now: int = out.champ.place
		var was: int = out.champ.get("was", pl_now)
		var move := ""
		if was <= champ_t.size() and int(out.champ.round) > 1 and was != pl_now:
			move = ", up from P%d" % was if pl_now < was else ", down from P%d" % was
		hv.add_child(UI.label("Round %d of %d done. You're P%d in the championship%s." % [out.champ.round, out.champ.of, pl_now, move], 15, UI.GOLD))
	# the last career event of a class (update 42): say so, and what opens next
	if out.has("tier_done"):
		var tb := UI.hbox(10)
		var tt := UI.label(str(out.tier_done.title).to_upper(), 22, UI.GOLD, UI.display(700))
		tb.add_child(tt)
		if str(out.tier_done.sub) != "":
			var ts := UI.label(str(out.tier_done.sub), 15, UI.TEXT, UI.body(500))
			ts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			tb.add_child(ts)
		hv.add_child(tb)
		if str(out.tier_done.get("story", "")) != "":
			# the chapter's last line of the career story (build 48)
			var sl := UI.label(str(out.tier_done.story), 15, Color(UI.TEXT, 0.82), UI.body(500))
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sl.custom_minimum_size = Vector2(560, 0)
			hv.add_child(sl)
		tt.pivot_offset = Vector2(60, 14)
		tt.scale = Vector2(0.6, 0.6)
		var tw := tt.create_tween()
		tw.tween_interval(0.5)
		tw.tween_property(tt, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	head.add_child(hv)
	head.add_child(UI.spacer(0, 0, true))
	# the driver, with their emblem (build 39)
	var me := UI.hbox(10)
	me.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	me.add_child(Emblems.icon(game.driver_emblem(), 54))
	var mev := UI.vbox(0)
	mev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mev.add_child(UI.caps("Driver", 11))
	mev.add_child(UI.label(game.driver_name(), 20, UI.TEXT, UI.display(600)))
	me.add_child(mev)
	head.add_child(me)
	v.add_child(head)
	v.add_child(UI.rule())
	# left: the race itself; right: what it paid, counted up line by line into your credits
	var body := UI.hbox(26)
	v.add_child(body)
	var left := UI.vbox(12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(left)
	body.add_child(_winnings_box(out))
	if drift_mode:
		left.add_child(_drift_summary(out))
	if drag_mode:
		left.add_child(_drag_summary())
	var sc := ScrollContainer.new()
	sc.visible = drift_mode == null and drag_mode == null
	sc.custom_minimum_size = Vector2(0, 300)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := UI.vbox(2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var holder := UI.vbox(0)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_child(list)
	sc.add_child(holder)
	left.add_child(sc)
	# championship standings after this round, one tap away from the race result (polish pass 3)
	var slist: Control = null
	if not champ_t.is_empty():
		slist = _standings_list(champ_t, rows, out.champ.get("gained", {}))
		holder.add_child(slist)
	var leader: float = rows[0].time
	for r in rows:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.06) if r.player else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, Vector4(10, 6, 10, 6)))
		var h := UI.hbox(14)
		row.add_child(h)
		var pl := UI.label(str(r.pos), 22, UI.ACCENT if r.player else UI.TEXT, UI.display(700))
		pl.custom_minimum_size = Vector2(34, 0)
		h.add_child(pl)
		h.add_child(Emblems.icon(_emblem_of(r.name, r.player), 30))
		# your nemesis in red (update 104)
		var nl := UI.label(game.driver_name() if r.player else r.name, 17, UI.BAD if not r.player and r.name == game.nemesis() else UI.TEXT, UI.body(600))
		nl.custom_minimum_size = Vector2(150, 0)
		nl.clip_text = true
		h.add_child(nl)
		# the car's name in its rarity's colour (update 72)
		var rc: Color = UI.rarity(game.rarity(str(r.get("car_id", "")))).color if game.by_id.has(str(r.get("car_id", ""))) else UI.MUTED
		var cl := UI.label(r.car, 15, rc.lerp(UI.MUTED, 0.35))
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cl.clip_text = true
		h.add_child(cl)
		cl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if not track.p2p:
			# a route is one run: its time already says it (polish, update 94)
			h.add_child(UI.label(("Best " + GameS.fmt_time(r.best)) if r.best > 0.0 else "No full lap", 14, UI.MUTED))
		var gap: float = r.time - leader
		var tl := UI.label(GameS.fmt_time(r.time) if r.pos == 1 else (("+%.3f" % gap) if gap < 59.9995 else "+" + GameS.fmt_time(gap)), 17, UI.TEXT, UI.display(600))
		tl.custom_minimum_size = Vector2(110, 0)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(tl)
		list.add_child(row)
	if out.notes.size() > 2:
		sc.custom_minimum_size = Vector2(0, maxf(180.0, 300.0 - out.notes.size() * 22.0))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 22)
	flow.add_theme_constant_override("v_separation", 2)
	var shown_lines: bool = out.has("lines")
	for n in out.notes:
		# money lines are counted in the winnings column; the rest (unlocks, records) stay here
		if shown_lines and (str(n).contains("$") or n in ["First completion bonus", "Daily challenge complete"]):
			continue
		flow.add_child(UI.label(n, 15, UI.GOLD))
	left.add_child(flow)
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
	if slist:
		var final_r: bool = out.champ.has("final") or OS.get_environment("APEX_STANDINGS") != ""
		list.visible = not final_r
		slist.visible = final_r
		var ref := {}
		ref.b = UI.button("Race result" if final_r else "Standings", func():
			list.visible = not list.visible
			slist.visible = not list.visible
			ref.b.text = "Standings" if list.visible else "Race result", false, 180)
		bh.add_child(ref.b)
	if cfg.mode != "champ":
		bh.add_child(UI.button("Retry", _retry, false, 160))
	if cfg.mode == "champ" and not out.champ.has("final"):
		bh.add_child(UI.button("Next round", func(): game.start_event(game.event(cfg.event)), true, 220))
	if replay and replay.can_play():
		bh.add_child(UI.button("Replay", _open_replay, false, 150))
	bh.add_child(UI.button("Continue", _to_menu, cfg.mode != "champ" or out.champ.has("final"), 200))
	v.add_child(bh)
	UI.fade_in(bg, 0.3)
	_fit_rise.call_deferred(p, bg)
	return bg


## Keep the whole results panel, buttons included, on screen: centred, and shrunk to fit when a
## lot is going on (a level up, a class finished, a long winnings list) on a short screen.
func _fit_rise(p: Control, bg: Control) -> void:
	if not is_instance_valid(p):
		return
	var need := p.get_combined_minimum_size()
	var room := bg.size if bg.size.y > 10.0 else get_viewport().get_visible_rect().size
	var k := minf(1.0, minf((room.y - 16.0) / maxf(need.y, 1.0), (room.x - 16.0) / maxf(need.x, 1.0)))
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.size = need
	p.position = (room - need) * 0.5
	p.pivot_offset = need * 0.5
	p.scale = Vector2.ONE * k * 0.97
	var tw := p.create_tween()
	tw.tween_property(p, "scale", Vector2.ONE * k, 0.4).set_trans(Tween.TRANS_BACK).set_ease(UI.EASE)


## End of a championship (update 52): a trophy in gold, silver or bronze, the title line,
## points and the margin, your finish in every round, and gold confetti when you take it.
func _title_card(out: Dictionary) -> Control:
	var place: int = int(out.champ.final)
	var table: Array = out.champ.get("table", [])
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.025, 0.04, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.theme = UI.theme()
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	var col := UI.vbox(10)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(col)
	var e: Dictionary = game.event(cfg.event)
	var cap := UI.caps("%s  ·  Season over" % str(e.get("name", "Championship")), 15, UI.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(cap)
	# the trophy, drawn: cup, handles, stem and base, in the place's metal
	var metal: Color = [UI.GOLD, Color("c9d1d9"), Color("cd7f4a")][place - 1] if place <= 3 else Color(1, 1, 1, 0.22)
	var cup := Control.new()
	cup.custom_minimum_size = Vector2(0, 150)
	cup.draw.connect(func():
		var c := Vector2(cup.size.x * 0.5, 8)
		var dark := metal.darkened(0.35)
		var bowl := PackedVector2Array()
		for i in 21:
			var a := PI * float(i) / 20.0
			bowl.append(c + Vector2(-cos(a) * 52.0, 6.0 + sin(a) * 62.0))
		cup.draw_colored_polygon(bowl, metal)
		cup.draw_rect(Rect2(c + Vector2(-52, 0), Vector2(104, 10)), metal.lightened(0.15))
		for sx in [-1.0, 1.0]:
			cup.draw_arc(c + Vector2(sx * 54.0, 30.0), 18.0, PI * 0.5 - sx * PI * 0.5 - PI * 0.5, PI * 0.5 - sx * PI * 0.5 + PI * 0.5, 16, dark, 7.0)
		cup.draw_rect(Rect2(c + Vector2(-9, 66), Vector2(18, 30)), dark)
		cup.draw_rect(Rect2(c + Vector2(-34, 96), Vector2(68, 12)), metal)
		cup.draw_rect(Rect2(c + Vector2(-44, 108), Vector2(88, 22)), dark)
		var num := str(place)
		var f := UI.display(700)
		var w := f.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 44).x
		cup.draw_string(f, c + Vector2(-w * 0.5, 56), num, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, dark))
	col.add_child(cup)
	var title: String = ["CHAMPION", "RUNNER-UP", "THIRD OVERALL"][place - 1] if place <= 3 else "SEASON P%d" % place
	var big := UI.label(title, 76, metal if place <= 3 else UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(big)
	# points, wins and the margin to the driver either side
	var mine := {}
	var idx := place - 1
	if idx < table.size():
		mine = table[idx]
	var pts: int = int(mine.get("points", 0))
	var fin: Array = mine.get("fin", [])
	var wins := fin.count(1)
	var bits := ["%d points" % pts, "%d %s" % [wins, "win" if wins == 1 else "wins"]]
	if place == 1 and table.size() > 1:
		var gap: int = pts - int(table[1].points)
		bits.append("by %d %s from %s" % [gap, "point" if gap == 1 else "points", table[1].name] if gap > 0 else "on countback from %s" % table[1].name)
	elif place > 1 and table.size() > 0:
		var gap: int = int(table[0].points) - pts
		bits.append("%d behind %s" % [gap, table[0].name])
	var line := UI.label("  ·  ".join(bits), 20, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(line)
	# your finish in each round, as chips
	var chips := UI.hbox(8)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in fin.size():
		var fp: int = int(fin[i])
		var chip := PanelContainer.new()
		var cc: Color = UI.GOLD if fp == 1 else (Color(1, 1, 1, 0.12) if fp <= 3 else Color(1, 1, 1, 0.05))
		chip.add_theme_stylebox_override("panel", UI.sb(Color(cc, 0.22) if fp == 1 else cc, cc if fp == 1 else Color(0, 0, 0, 0), 10, 1, Vector4(12, 4, 12, 4)))
		chip.add_child(UI.label("R%d  %s" % [i + 1, "P%d" % fp if fp < 99 else "DNF"], 15, UI.GOLD if fp == 1 else UI.TEXT, UI.body(600)))
		chips.add_child(chip)
	col.add_child(chips)
	var extra := []
	for l in out.get("lines", []):
		if str(l[0]).begins_with("Championship P") and int(l[1]) > 0:
			extra.append("Season bonus $%s" % GameS.fmt_money(int(l[1])))
	if place == 1:
		var n: int = int(game.save.stats.get("titles", 1))
		extra.append("Your first title" if n <= 1 else "Title number %d" % n)
	if not extra.is_empty():
		col.add_child(UI.label("  ·  ".join(extra), 16, UI.GOLD, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER))
	col.add_child(UI.spacer(0, 6))
	var bh := UI.hbox()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_child(UI.button("See results", func(): bg.queue_free(), true, 240))
	col.add_child(bh)
	# entrance: the trophy drops in, the title grows, the rest fades up
	cup.modulate.a = 0.0
	big.pivot_offset = Vector2(0, 40)
	big.scale = Vector2(0.7, 0.7)
	big.modulate.a = 0.0
	var tw := bg.create_tween().set_parallel(true)
	tw.tween_property(cup, "modulate:a", 1.0, 0.4).set_delay(0.15)
	tw.tween_property(big, "modulate:a", 1.0, 0.3).set_delay(0.45)
	tw.tween_property(big, "scale", Vector2.ONE, 0.5).set_delay(0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	big.resized.connect(func(): big.pivot_offset = big.size * 0.5)
	for n in [line, chips, bh]:
		UI.fade_in(n, 0.35, 0.8)
	if place == 1:
		# gold and white confetti drifting down the whole screen
		var vp := get_viewport().get_visible_rect().size
		for k in 2:
			var cp := CPUParticles2D.new()
			cp.position = Vector2(vp.x * 0.5, -20)
			cp.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
			cp.emission_rect_extents = Vector2(vp.x * 0.55, 10)
			cp.amount = 70
			cp.lifetime = 5.0
			cp.preprocess = 1.5 if k == 0 else 0.0
			cp.direction = Vector2(0, 1)
			cp.spread = 25.0
			cp.gravity = Vector2(0, 60)
			cp.initial_velocity_min = 40.0
			cp.initial_velocity_max = 110.0
			cp.angular_velocity_min = -220.0
			cp.angular_velocity_max = 220.0
			cp.scale_amount_min = 4.0
			cp.scale_amount_max = 8.0
			cp.color = UI.GOLD if k == 0 else Color(1, 1, 1, 0.9)
			bg.add_child(cp)
			bg.move_child(cp, 0)
	return bg


## A driver's emblem: the player's own pick, or the one a rival's name always gets.
func _emblem_of(driver: String, is_player: bool) -> String:
	return game.driver_emblem() if is_player else Emblems.for_name(driver, game.driver_emblem())


## Winnings column (build 39, Jesse): each line of pay counts up in turn into the total, then
## the total pours into your credits.
func _winnings_box(out: Dictionary) -> Control:
	var lines: Array = out.get("lines", [])
	var total := 0
	for l in lines:
		total += int(l[1])
	var after: int = game.money()
	var before: int = after - total
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.08), 12, 1, Vector4(18, 14, 18, 14)))
	box.custom_minimum_size = Vector2(330, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var v := UI.vbox(6)
	box.add_child(v)
	v.add_child(UI.caps("Winnings", 12))
	var rows := []
	var lb := UI.vbox(4)
	# a long list (prize, bonuses, level, goals) scrolls in a window of 6 lines and follows the
	# count, so the buttons below always stay on screen (Jesse, Dec 12: 12 lines ran them off)
	var wsc: ScrollContainer = null
	if lines.size() > 6:
		wsc = ScrollContainer.new()
		wsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		wsc.custom_minimum_size = Vector2(0, 6 * 26)
		var lm := MarginContainer.new()
		lm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lm.add_theme_constant_override("margin_right", 12)   # room for the scroll bar
		lm.add_child(lb)
		wsc.add_child(lm)
		v.add_child(wsc)
	else:
		v.add_child(lb)
	for l in lines:
		var h := UI.hbox(10)
		var n := UI.label(str(l[0]), 15, UI.MUTED, UI.body(600))
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.clip_text = true
		h.add_child(n)
		var a := UI.label("", 18, UI.GOOD if int(l[1]) >= 0 else UI.BAD, UI.display(600))
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(a)
		h.modulate.a = 0.0
		lb.add_child(h)
		rows.append([h, a, int(l[1])])
	if lines.is_empty():
		lb.add_child(UI.label("No prize this time", 15, UI.MUTED, UI.body(600)))
	v.add_child(UI.rule())
	var th := UI.hbox(10)
	var tn := UI.label("Total", 17, UI.TEXT, UI.body(600))
	tn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(tn)
	var tl := UI.label("$0", 30, UI.GOOD if total > 0 else UI.MUTED, UI.display(700))
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	th.add_child(tl)
	v.add_child(th)
	var ch := UI.hbox(10)
	var cn := UI.label("Credits", 15, UI.MUTED, UI.body(600))
	cn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(cn)
	var cl := UI.label("$" + GameS.fmt_money(before), 24, UI.TEXT, UI.display(600))
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ch.add_child(cl)
	v.add_child(ch)
	if out.has("style"):
		# style points (update 79): earned, taken off and what is left, which paid the
		# "Style points" line above
		v.add_child(UI.rule())
		v.add_child(UI.caps("Style points", 12))
		var best := int(out.get("style_best", 0))
		var lost := int(out.get("style_minus", 0))
		var why := []
		for pair in [["style_cuts", "corner cut", "corner cuts"], ["style_contacts", "contact", "contacts"], ["style_knocks", "damage hit", "damage hits"]]:
			var nn := int(out.get(pair[0], 0))
			if nn > 0:
				why.append("%d %s" % [nn, pair[1] if nn == 1 else pair[2]])
		var srows := [["Earned" + (("  (best chain " + GameS.fmt_money(best) + ")") if best > 0 else ""), "+" + GameS.fmt_money(int(out.style)), UI.GOLD]]
		srows.append(["Lost" + (("  (" + ", ".join(why) + ")") if not why.is_empty() else ""), ("-" + GameS.fmt_money(lost)) if lost > 0 else "0", UI.BAD if lost > 0 else UI.MUTED])
		srows.append(["Kept", GameS.fmt_money(int(out.style) - lost), UI.TEXT])
		for sr in srows:
			var sh := UI.hbox(10)
			var sn := UI.label(sr[0], 14, UI.MUTED, UI.body(600))
			sn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sn.clip_text = true
			sh.add_child(sn)
			var sv := UI.label(sr[1], 16, sr[2], UI.body(600))
			sv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			sh.add_child(sv)
			v.add_child(sh)
	var money := func(x: float) -> String:
		return ("-$" if x < -0.5 else "$") + GameS.fmt_money(absi(int(round(x))))
	var sfx := get_node("/root/Sfx")
	var run := {"sum": 0}
	var tw := box.create_tween()
	tw.tween_interval(0.55)
	for r in rows:
		var h: Control = r[0]
		var a: Label = r[1]
		var amt: int = r[2]
		tw.tween_callback(func():
			sfx.ui("racing", "cash_tick", -10.0, 1.0)
			if wsc:
				wsc.ensure_control_visible(h)
			UI.fade_in(h, 0.15))
		var from := float(run.sum)
		tw.tween_method(func(x: float):
			a.text = ("+" + money.call(x - from)) if amt >= 0 else money.call(x - from)
			tl.text = money.call(x), from, from + amt, 0.45).set_trans(Tween.TRANS_QUART).set_ease(UI.EASE)
		tw.tween_callback(func(): sfx.ui("racing", "cash_tick", -9.0, 1.25))
		run.sum += amt
		tw.tween_interval(0.08)
	if total != 0:
		tw.tween_interval(0.35)
		tw.tween_method(func(x: float):
			tl.text = money.call(total * (1.0 - x))
			cl.text = "$" + GameS.fmt_money(int(round(before + total * x))), 0.0, 1.0, 1.0).set_trans(Tween.TRANS_QUART).set_ease(UI.EASE)
		tw.tween_callback(func():
			sfx.ui("racing", "cash_in", -6.0)
			tl.text = money.call(total)
			tl.modulate = Color(1, 1, 1, 0.55)
			cl.add_theme_color_override("font_color", UI.GOLD)
			cl.pivot_offset = cl.size * 0.5
			cl.scale = Vector2.ONE * 1.18)
		tw.tween_property(cl, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(UI.EASE)
	return box


## Championship standings rows: place, driver, car, points from this round, total.
func _standings_list(table: Array, rows: Array, gained: Dictionary) -> Control:
	var cars_by := {}
	for r in rows:
		cars_by[r.name] = r.car
	var box := UI.vbox(2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in table.size():
		var t: Dictionary = table[i]
		var me: bool = t.name == "You"
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.06) if me else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, Vector4(10, 6, 10, 6)))
		var h := UI.hbox(14)
		row.add_child(h)
		var pl := UI.label(str(i + 1), 22, UI.ACCENT if me else UI.TEXT, UI.display(700))
		pl.custom_minimum_size = Vector2(34, 0)
		h.add_child(pl)
		h.add_child(Emblems.icon(_emblem_of(t.name, me), 30))
		var nl := UI.label(game.driver_name() if me else t.name, 17, UI.TEXT, UI.body(600))
		nl.custom_minimum_size = Vector2(150, 0)
		nl.clip_text = true
		h.add_child(nl)
		var cl := UI.label(cars_by.get(t.name, ""), 15, UI.MUTED)
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cl.clip_text = true
		h.add_child(cl)
		var g: int = int(gained.get(t.name, 0))
		h.add_child(UI.label("+%d" % g if g > 0 else "", 14, UI.GOOD))
		var tl := UI.label("%d pts" % t.points, 17, UI.TEXT, UI.display(600))
		tl.custom_minimum_size = Vector2(110, 0)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(tl)
		box.add_child(row)
	return box


## Test driver for drift events (APEX_DRIFTBOT): the racing AI steers, and ahead of a tight
## corner the handbrake kicks the tail out, then the throttle holds the slide round it.
var _db_hb := 0.0
var _db_cool := 0.0


func _drift_bot(delta: float) -> void:
	var i: int = state[player].idx
	var steps := int(26.0 / track.step)
	var k := 0.0
	for j in range(4, steps):
		k = maxf(k, absf(track.curv_at(i + j)))
	var tight := k > 1.0 / 75.0
	_db_cool -= delta
	if tight and _db_cool <= 0.0 and player.speed > 13.0 and drift_mode.angle < 10.0:
		_db_hb = 0.28
		_db_cool = 1.6
	if _db_hb > 0.0:
		_db_hb -= delta
		player.in_handbrake = 1.0
		player.in_brake = 0.0
		player.in_throttle = 0.5
	elif drift_mode.angle > 10.0:
		player.in_throttle = clampf(0.6 + (32.0 - drift_mode.angle) * 0.025, 0.3, 1.0)
		player.in_brake = 0.0
		# hold a little lock into the bend, eased toward the line when running wide
		var side := signf(player.drift_beta)
		var wide: float = track.lateral(player.global_position, i) * signf(track.curv_at(i + 6))
		player.in_steer = lerpf(player.in_steer, -side * 0.3, clampf(0.7 - wide * 0.15, 0.0, 0.8))


## Drag results: both elapsed times and trap speeds side by side, then the launch and the shifts.
func _drag_summary() -> Control:
	var v := UI.vbox(10)
	var dm = drag_mode
	var rv = dm.rival
	var row := UI.hbox(30)
	for who in [[player, game.driver_name(), UI.ACCENT, game.pi(cfg.car)], [rv, dm.rival_name, UI.TEXT, int(cfg.field[0].get("pi", 0))]]:
		var c = who[0]
		var cv := UI.vbox(0)
		var nh := UI.hbox(8)
		nh.add_child(Emblems.icon(_emblem_of(who[1], c == player), 26))
		nh.add_child(UI.caps("%s  ·  %s" % [who[1], c.display_name], 12, who[2]))
		cv.add_child(nh)
		var e: float = float(dm.et.get(c, 0.0))
		cv.add_child(UI.label(("%.3f s" % e) if e > 0.0 else "Did not finish", 40, UI.TEXT, UI.display(700)))
		cv.add_child(UI.label("%s at the line  ·  PI %d" % [game.speed_text(float(dm.trap.get(c, 0.0))), int(who[3])], 15, UI.MUTED))
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(cv)
	v.add_child(row)
	var facts := HFlowContainer.new()
	facts.add_theme_constant_override("h_separation", 26)
	var ln: String = {"perfect": "Perfect launch", "good": "Good launch", "bog": "Bogged launch", "spin": "Wheelspin at the launch"}.get(dm.launch_grade, "Launch")
	facts.add_child(UI.label(ln, 16, UI.GOOD if dm.launch_grade == "perfect" else UI.TEXT, UI.body(600)))
	if not dm.shifts.is_empty():
		facts.add_child(UI.label("%d of %d shifts perfect" % [dm.perfect_shifts(), dm.shifts.size()], 16, UI.GOOD if dm.perfect_shifts() == dm.shifts.size() else UI.TEXT, UI.body(600)))
	if dm.shifts.count("late") > 0:
		facts.add_child(UI.label("%d late, on the limiter" % dm.shifts.count("late"), 16, UI.BAD))
	if dm.shifts.count("early") > 0:
		facts.add_child(UI.label("%d early" % dm.shifts.count("early"), 16, UI.GOLD))
	v.add_child(facts)
	if dm.et.has(player) and dm.et.has(rv):
		var gap: float = float(dm.et[rv]) - float(dm.et[player])
		v.add_child(UI.label(("Won by %.3f s" % gap) if gap >= 0.0 else ("%.3f s behind" % -gap), 15, UI.GOOD if gap >= 0.0 else UI.MUTED, UI.body(600)))
	return v


## Drift results: the score against the three targets, then the best chain and the ghost.
func _drift_summary(_out: Dictionary) -> Control:
	var v := UI.vbox(10)
	var dm = drift_mode
	var sh := UI.hbox(14)
	var sv := UI.vbox(0)
	sv.add_child(UI.caps("Score", 12))
	var sl := UI.label("0", 52, UI.TEXT, UI.display(700))
	sv.add_child(sl)
	UI.count_to(sl, 0.0, float(dm.total), func(x: float): return GameS.fmt_money(int(round(x))), 1.1)
	sh.add_child(sv)
	sh.add_child(UI.spacer(0, 0, true))
	var names := ["Bronze", "Silver", "Gold"]
	var cols := [UI.BRONZE, UI.SILVER, UI.GOLD]
	for k in 3:
		var tv := UI.vbox(0)
		var got: bool = dm.total >= int(dm.targets[k])
		tv.add_child(UI.caps(names[k], 12, cols[k] if got else UI.FAINT))
		tv.add_child(UI.label(GameS.fmt_money(int(dm.targets[k])), 22, UI.TEXT if got else UI.MUTED, UI.display(600)))
		sh.add_child(tv)
	v.add_child(sh)
	# a bar with the three targets marked and the score filled in
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 10)
	var top: float = maxf(float(dm.targets[2]) * 1.15, float(dm.total))
	bar.draw.connect(func():
		var w := bar.size.x
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.1))
		bar.draw_rect(Rect2(0, 0, w * clampf(float(dm.total) / top, 0.0, 1.0), bar.size.y), UI.ACCENT)
		for k2 in 3:
			var x := w * float(dm.targets[k2]) / top
			bar.draw_rect(Rect2(x - 1, -3, 2, bar.size.y + 6), cols[k2]))
	v.add_child(bar)
	var facts := HFlowContainer.new()
	facts.add_theme_constant_override("h_separation", 26)
	facts.add_child(UI.label("Best chain %s" % GameS.fmt_money(dm.best_chain), 16, UI.TEXT, UI.body(600)))
	facts.add_child(UI.label("Longest %.1f s" % dm.longest, 16, UI.MUTED))
	facts.add_child(UI.label("%d chain%s" % [dm.chains, "" if dm.chains == 1 else "s"], 16, UI.MUTED))
	v.add_child(facts)
	var gl := ""
	if dm.has_meta("new_best"):
		gl = "New best. Your ghost runs this line next time." if dm.ghost_score <= 0 else "New best, %s over your ghost. It now runs this line." % GameS.fmt_money(dm.total - dm.ghost_score)
	elif dm.ghost_score > 0:
		gl = "Your ghost scored %s. Watch it in the replay." % GameS.fmt_money(dm.ghost_score)
	if gl != "":
		v.add_child(UI.label(gl, 15, UI.GOOD, UI.body(600)))
	return v


## The replay poses the drift ghost at the same moment of its run.
func replay_ghost(t: float) -> void:
	if ghost and drift_mode:
		ghost.show_at(t)
		if autopilot and not has_meta("rg") and ghost.model:
			set_meta("rg", true)
			print("REPLAY_GHOST t=%.1f visible=%s at %s car at %s" % [t, ghost.model.visible, ghost.model.global_position, player.global_position])


func _open_replay() -> void:
	if results_ui == null:
		return
	results_ui.visible = false
	hud.visible_all(false)
	replay.start(func():
		results_ui.visible = true
		hud.visible_all(true)
		_pad_focus_in(results_ui))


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
		for i in Cam.ORDER.size():
			_cycle_cam()
			print("UI camera -> ", Cam.MODES[cam.mode])
		var labels := []
		_pause()
		for b in paused_ui.find_children("*", "Button", true, false):
			labels.append(b.text)
		print("UI pause menu: ", labels)
		# settings from the pause menu: switch ABS off, gears to manual and the camera, then back
		var was_abs: bool = game.setting("abs")
		var was_auto: bool = game.setting("auto_gears")
		var was_cam: int = int(game.setting("camera"))
		for b in paused_ui.find_children("*", "Button", true, false):
			if b.text == "Settings":
				b.pressed.emit()
		await get_tree().process_frame
		var rows := 0
		for cb in paused_ui.find_children("*", "CheckButton", true, false):
			rows += 1
		game.set_setting("abs", not was_abs)
		game.set_setting("auto_gears", not was_auto)
		game.set_setting("camera", Cam.next_mode(was_cam))
		for b in paused_ui.find_children("*", "Button", true, false):
			if b.text == "Back":
				b.pressed.emit()
		await get_tree().process_frame
		print("UI pause settings rows=", rows, " abs ", player.abs_on == (not was_abs), " gears ", player.auto_gears == (not was_auto),
			" manual pads ", (hud.pads.has("up") or hud.pads.has("pup")) == was_auto, " camera ", cam.mode == Cam.next_mode(was_cam))
		game.set_setting("abs", was_abs)
		game.set_setting("auto_gears", was_auto)
		game.set_setting("camera", was_cam)
		_apply_live_settings()
		for b in paused_ui.find_children("*", "Button", true, false):
			if b.text.to_upper() == "RESUME":
				b.pressed.emit()
		print("UI resumed paused=", get_tree().paused, " ui=", paused_ui)
	elif _ui_step == 1 and t > 3.0:
		_ui_step = 2
		# touch the pads and swipe the middle of the screen
		for pad in ["gas", "brake", "left", "right", "hand"]:
			if hud.pads.has(pad):
				var ev := InputEventScreenTouch.new()
				ev.index = 3
				ev.position = hud.pads[pad].get_global_rect().get_center()
				ev.pressed = true
				hud._input(ev)
				var on: bool = {"gas": hud.gas, "brake": hud.brake, "left": hud.steer_l, "right": hud.steer_r, "hand": hud.hand}[pad]
				ev.pressed = false
				hud._input(ev)
				print("UI pad ", pad, " pressed=", on)
		if hud.pads.has("wheel"):
			# the steering wheel (update 110): thumb on the right of the rim, turned a quarter
			# clockwise, steers right; let go and it straightens (checked at the next step)
			var wr: Rect2 = hud.pads.wheel.get_global_rect()
			var wc := wr.get_center()
			var rad := wr.size.x * 0.4
			var wt := InputEventScreenTouch.new()
			wt.index = 4
			wt.position = wc + Vector2(rad, 0)
			wt.pressed = true
			hud._input(wt)
			for k in 9:
				var wd := InputEventScreenDrag.new()
				wd.index = 4
				var a := (k + 1) * PI * 0.5 / 9.0
				wd.position = wc + Vector2(cos(a), sin(a)) * rad
				hud._input(wd)
			print("UI wheel turned deg=", snappedf(rad_to_deg(hud.wheel_ang), 1.0), " steer=", snappedf(hud.steer_input(), 0.01), " pressed=", hud.pads.wheel.get_meta("pressed", false))
			wt.pressed = false
			hud._input(wt)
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
		if hud.pads.has("wheel"):
			print("UI wheel after release deg=", snappedf(rad_to_deg(hud.wheel_ang), 1.0))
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
## Look behind (the button by the dial, D-pad down, M): while held, and for a moment after a tap.
func look_back(down: bool) -> void:
	if cam == null or (down and (cfg.mode == "drag" or paused_ui != null or results_ui != null)):
		if not down and cam:
			cam.look_back(false)
		return
	cam.look_back(down)


## Test (APEX_LOOKBACK=1): a tap looks back briefly, a hold looks back until let go, pause lets go,
## and the camera always comes back. Prints LOOKBACK lines, then quits.
func _test_look_back() -> void:
	var fwd := func() -> float:
		return -cam.global_transform.basis.z.dot(-player.global_transform.basis.z)
	var wait := func(t: float) -> void:
		var end := race_time + t
		while race_time < end:
			await get_tree().physics_frame
	while race_time < 5.0:
		await get_tree().physics_frame
	var ok := true
	var r := []
	r.append(["start", fwd.call() > 0.5])
	look_back(true); look_back(false)
	await wait.call(0.3)
	r.append(["tap back", fwd.call() < -0.5])
	await wait.call(1.5)
	r.append(["tap returns", fwd.call() > 0.5])
	look_back(true)
	await wait.call(3.0)
	r.append(["hold back", fwd.call() < -0.5])
	look_back(false)
	await wait.call(0.3)
	r.append(["release returns", fwd.call() > 0.5])
	look_back(true)
	await wait.call(9.5)
	r.append(["stuck hold gives up", fwd.call() > 0.5])
	look_back(false)
	look_back(true)
	_pause()
	await get_tree().create_timer(0.3, true, false, true).timeout
	r.append(["pause lets go", not cam.looking_back()])
	for x in r:
		print("LOOKBACK %-20s %s" % [x[0], "ok" if x[1] else "FAIL"])
		ok = ok and x[1]
	print("LOOKBACK %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit()


func _cycle_cam() -> void:
	cam.mode = Cam.next_mode(cam.mode)
	cam.snap()
	game.set_setting("camera", cam.mode)


func _pause() -> void:
	if paused_ui or results_ui:
		return
	get_tree().paused = true
	if cam:
		cam.look_back(false)
		cam.back_t = 0.0
	if game.music:
		game.music.duck(true)
	paused_ui = ColorRect.new()
	(paused_ui as ColorRect).color = Color(0.02, 0.025, 0.035, 0.6)
	# the race HUD steps aside while paused, so the menu stands on its own (polish pass, update 72)
	hud.visible = false
	paused_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	paused_ui.theme = UI.theme()
	paused_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.add_child(paused_ui)
	_pause_menu()
	UI.fade_in(paused_ui, 0.15)


func _pause_menu() -> void:
	for c in paused_ui.get_children():
		c.queue_free()
	# a panel in the middle, with where you stand in the race under the heading (update 72)
	var pp := UI.panel(Vector4(26, 20, 26, 22), UI.PANEL, 20)
	pp.set_anchors_preset(Control.PRESET_CENTER)
	pp.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pp.grow_vertical = Control.GROW_DIRECTION_BOTH
	if cfg.mode == "test":
		pp.position.x -= 180
	paused_ui.add_child(pp)
	var v := UI.vbox(10)
	v.custom_minimum_size = Vector2(320, 0)
	pp.add_child(v)
	v.add_child(UI.heading("Paused", 44))
	var where := _pause_line()
	if where != "":
		var wl := UI.label(where, 14, UI.MUTED)
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(wl)
	v.add_child(UI.button("Resume", _resume, true))
	if cfg.mode != "champ":
		v.add_child(UI.button("Restart", func(): game.go_scene("res://scenes/race.tscn")))
	v.add_child(UI.button("Settings", _pause_settings))
	v.add_child(UI.button("Credits", _pause_credits))
	# the frozen moment as a photo: free camera round any car (update 69)
	if phase != "loading" and not cars.is_empty():
		v.add_child(UI.button("Photo mode", _pause_photo))
	if hud.tilt:
		v.add_child(UI.button("Recenter tilt", func():
			hud.recenter_tilt()
			_resume()))
	var line := "Assists: %s%s%s" % ["ABS " if player.abs_on else "", "TC " if player.tc_on else "", "Steer" if player.steer_assist else ""]
	v.add_child(UI.label(line, 14, UI.MUTED))
	# the song playing, and a way past it (polish pass, update 44)
	if game.music and game.music.level() > 0.001 and game.music.title() != "":
		var mh := UI.hbox(10)
		var ml := UI.label("Music: " + game.music.title(), 14, UI.MUTED)
		ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ml.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ml.clip_text = true
		mh.add_child(ml)
		mh.add_child(UI.button("Next song", func():
			game.music.skip()
			ml.text = "Music: " + game.music.title(), false, 130, 40))
		v.add_child(mh)
	if cfg.mode == "test":
		_test_presets()
	if cfg.mode == "freeway" and stunt and stunt.has_method("finish"):
		# the drive pays out when it ends (build 151)
		v.add_child(UI.button("End drive  ·  collect $%s" % GameS.fmt_money(stunt.cash()), func():
			_resume()
			stunt.finish(), true))
	elif cfg.mode == "champ" and phase in ["intro", "lights", "racing"]:
		v.add_child(UI.button("Retire from round", _confirm_retire))
	elif cfg.mode == "test":
		v.add_child(UI.button("Back to garage", _quit_race))
	else:
		v.add_child(UI.button("Quit to menu", _quit_race))
	_pad_focus_in.call_deferred(paused_ui)


func _pause_photo() -> void:
	if photo == null:
		photo = preload("res://scripts/pause_photo.gd").new()
		photo.setup(self)
		add_child(photo)
	photo.start()


## Photo mode closed: back to the pause menu, still paused.
func photo_closed() -> void:
	if paused_ui:
		_pause_menu()


## Track and conditions, then where you stand: position and lap in a race, or the lap count.
func _pause_line() -> String:
	if not game.tracks.has(cfg.track):
		return ""
	var t: String = game.tracks[cfg.track].name
	if cfg.has("variant"):
		t += "  ·  " + Variants.conditions(cfg.variant)
	if player == null or not state.has(player) or drift_mode or drag_mode:
		return t
	if cfg.mode == "freeway" and stunt and stunt.has_method("pause_line"):
		return t + "\n" + stunt.pause_line()
	var st: Dictionary = state[player]
	var bits: Array = []
	if cars.size() > 1 and not cfg.mode in ["tt", "practice", "test"]:
		bits.append("P%d of %d" % [int(st.get("pos", 1)), cars.size()])
	if track.p2p:
		bits.append(_to_go_text(st))
	else:
		bits.append("Lap %d of %d" % [clampi(int(st.get("lap", 1)), 1, int(cfg.laps)), int(cfg.laps)])
	if float(st.get("best", 0.0)) > 0.0:
		bits.append("Best " + GameS.fmt_time(st.best))
	return t + "\n" + "  ·  ".join(bits)


## The game's settings over the paused race; changes take effect as soon as you go back.
func _pause_settings() -> void:
	_settings_seen = true
	for c in paused_ui.get_children():
		c.queue_free()
	var vs := get_viewport().get_visible_rect().size
	var w := minf(640.0, vs.x - 40.0)
	var p := UI.panel(Vector4(28, 22, 28, 22), UI.PANEL, 22)
	p.position = Vector2((vs.x - w) * 0.5, 20)
	p.size = Vector2(w, vs.y - 40)
	paused_ui.add_child(p)
	var outer := UI.vbox(12)
	p.add_child(outer)
	var top := UI.hbox(10)
	top.add_child(UI.heading("Settings", 40))
	top.add_child(UI.spacer(0, 0, true))
	top.add_child(UI.button("Back", _settings_back, true, 120, 46))
	outer.add_child(top)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(sc)
	var v := UI.vbox(14)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	SettingsPanel.add_rows(v, game, true)
	UI.fade_in(p, 0.12)
	_pad_focus_in.call_deferred(paused_ui)


## Credits (build 153): the music by other artists, each with its licence, and the other things the
## game uses that aren't its own. Opened from the pause menu; Back returns to it.
func _pause_credits() -> void:
	for c in paused_ui.get_children():
		c.queue_free()
	var vs := get_viewport().get_visible_rect().size
	var w := minf(680.0, vs.x - 40.0)
	var p := UI.panel(Vector4(28, 22, 28, 22), UI.PANEL, 22)
	p.position = Vector2((vs.x - w) * 0.5, 20)
	p.size = Vector2(w, vs.y - 40)
	paused_ui.add_child(p)
	var outer := UI.vbox(12)
	p.add_child(outer)
	var top := UI.hbox(10)
	top.add_child(UI.heading("Credits", 40))
	top.add_child(UI.spacer(0, 0, true))
	top.add_child(UI.button("Back", _pause_menu, true, 120, 46))
	outer.add_child(top)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(sc)
	var v := UI.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var section := func(t: String) -> void:
		v.add_child(UI.spacer(0, 8))
		v.add_child(UI.label(t.to_upper(), 16, UI.ACCENT, UI.display(700)))
	var item := func(title: String, sub: String) -> void:
		var l := UI.label(title, 18, UI.TEXT, UI.body(600))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
		var m := UI.label(sub, 14, UI.MUTED)
		m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(m)
	section.call("Freeway Loop music")
	var tracks: Array = game.music.freeway_tracks if game.music else []
	for t in tracks:
		var src := str(t.source)
		var where := "incompetech.com" if src.begins_with("incompetech") else "Wikimedia Commons"
		if src.contains("cut"):
			where += "  ·  32-bar cut"
		item.call("\"%s\"  ·  %s" % [t.title, t.artist], "%s  ·  %s" % [t.licence, where])
	var note := UI.label("Kevin MacLeod tracks: \"Title\" Kevin MacLeod (incompetech.com), licensed under Creative Commons: By Attribution 4.0 License, creativecommons.org/licenses/by/4.0. CC BY 3.0: creativecommons.org/licenses/by/3.0. The Commons beats are 32-bar cuts with a fade; every track is level-matched to the soundtrack.", 13, UI.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	section.call("Soundtrack")
	item.call("Original music", "Made for the game: the menu and race playlists.")
	section.call("Sound")
	item.call("Police siren", "Cut from \"Whelen.ogg\" on Wikimedia Commons, CC0 (public domain).")
	item.call("Police radio", "Lines written for the game, voiced with Kokoro TTS (Apache 2.0) and put through a radio filter.")
	section.call("Vehicles")
	item.call("Police cars", "Lowpoly Vehicle Mega Pack (Emergency & Service).")
	section.call("Fonts")
	item.call("Inter and Barlow Condensed", "SIL Open Font License 1.1.")
	UI.fade_in(p, 0.12)
	_pad_focus_in.call_deferred(paused_ui)


func _settings_back() -> void:
	_settings_seen = false
	_apply_live_settings()
	_pause_menu()


## Settings changed from the pause menu, applied to the race already running.
func _apply_live_settings() -> void:
	if player:
		player.abs_on = game.setting("abs")
		player.tc_on = game.setting("tc")
		player.stability_on = game.setting("stability")
		player.steer_assist = game.setting("steer_assist")
		player.auto_gears = game.setting("auto_gears")
	for c in cars:
		var a = c.get_meta("audio", null)
		if a:
			a.vol = (0.0 if c == player else -3.0) + linear_to_db(maxf(0.01, game.setting("engine")))
	if cam and cam.mode != int(game.setting("camera")):
		cam.mode = int(game.setting("camera"))
		cam.snap()
	var lm: String = "off" if track.gravel else game.line_mode()
	if rline and (lm == "off" or lm != rline.get_meta("mode", "")):
		rline.queue_free()
		rline = null
	if lm != "off" and rline == null and player:
		rline = preload("res://scripts/racing_line.gd").new()
		add_child(rline)
		rline.build(track, player, lm, builder.night)
		rline.set_meta("mode", lm)
	hud.reload_settings()


## Test drive (build 15): the tuning presets in the pause menu. A tap saves the preset on the car
## and restarts on the same circuit, so two setups can be felt back to back.
func _test_presets() -> void:
	if not game.owned(cfg.car):
		return
	var tp := UI.panel(Vector4(22, 18, 22, 20), UI.PANEL, 20)
	tp.set_anchors_preset(Control.PRESET_CENTER)
	tp.position = Vector2(30, -150)
	paused_ui.add_child(tp)
	var v := UI.vbox(10)
	v.custom_minimum_size = Vector2(320, 0)
	tp.add_child(v)
	var tune: Dictionary = game.entry(cfg.car).get("tune", {})
	var cur := int(tune.get("preset", -1.0)) if tune.has("preset") else (0 if tune.is_empty() or tune.keys() == ["ride"] else -1)
	v.add_child(UI.caps("Tuning preset" + ("" if cur >= 0 else "  ·  custom"), 12))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	for i in Perf.PRESETS.size():
		var b := Button.new()
		b.text = Perf.PRESETS[i].name
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.paint(b, i == cur, UI.CTA, 9, Vector4(10, 4, 10, 4), UI.CTA_TEXT, Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.12), UI.TEXT)
		var pi_ := i
		b.pressed.connect(func():
			UI._click()
			game.save.owned[cfg.car].tune = Perf.preset_tune(game.base(cfg.car), pi_, game.ride(cfg.car))
			game.save_game()
			game.go_scene("res://scenes/race.tscn"))
		g.add_child(b)
	v.add_child(g)
	var eff := Perf.preset_effect(cfg.car, cur) if cur > 0 else ""
	var dl := UI.label((Perf.PRESETS[cur].desc + ("\nOn this car: " + eff[0].to_lower() + eff.substr(1) if eff != "" else "")) if cur >= 0 else "Your own tune from the garage.", 13, UI.MUTED)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dl.custom_minimum_size = Vector2(320, 0)
	v.add_child(dl)
	# saved tunes (build 46): load one and restart, to feel two of your own tunes back to back
	var slots: Array = game.tune_slots(cfg.car)
	var any := false
	for t in slots:
		any = any or not (t as Dictionary).is_empty()
	if not any:
		return
	v.add_child(UI.caps("Saved tunes", 12))
	var sr := UI.hbox(8)
	for i in slots.size():
		var t: Dictionary = slots[i]
		var in_use := not t.is_empty() and JSON.stringify(t.tune) == JSON.stringify(tune)
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, "Empty" if t.is_empty() else str(t.name)]
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = t.is_empty()
		UI.paint(b, in_use, UI.CTA, 9, Vector4(8, 4, 8, 4), UI.CTA_TEXT, Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.12), UI.TEXT)
		var slot := i
		b.pressed.connect(func():
			UI._click()
			if game.load_tune_slot(cfg.car, slot):
				game.go_scene("res://scenes/race.tscn"))
		sr.add_child(b)
	v.add_child(sr)


## Freeway Loop (build 151): the drive is over. Pay out the score and show what it earned.
func end_freeway() -> void:
	if results_ui:
		return
	var res := {"position": 0, "best_lap": 0.0, "damage": player.damage.duplicate(), "contacts": contacts, "medal": 0,
		"order": [], "distance": 0.0, "grid": 0, "fastest": false, "rewinds": 0, "top_kmh": int(top_kmh), "nos_used": nos_used}
	res.merge(stunt.result(), true)
	if autopilot:
		print("FREEWAY result ", stunt.result())
	var out: Dictionary = game.finish_race(res)
	results_ui = stunt.results_panel(out)
	hud.visible = false
	overlay.add_child(results_ui)
	_pad_focus_in.call_deferred(results_ui)
	if OS.get_environment("APEX_RESULTS") != "":
		print("RESULTS ", out)
		if not _headless:
			await get_tree().create_timer(1.2).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/results.png")
		get_tree().quit()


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
	_pad_focus_in.call_deferred(paused_ui)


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
		"order": rows, "distance": maxf(state[player].progress, 0.0), "grid": grid_pos, "fastest": false,
		"rivals": rivals.result() if rivals else {}})
	_to_menu()


## Controller on the pause and results screens: Start or B resumes, focus lands on a button.
func _always_input(event: InputEvent) -> void:
	if photo and photo.active:
		return
	if paused_ui and event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_START, JOY_BUTTON_B]:
		_resume()
		get_viewport().set_input_as_handled()


func _pad_focus_in(c: Control) -> void:
	if game.pad_mode and is_instance_valid(c):
		var f := UI.first_focus(c)
		if f:
			f.grab_focus()


func _resume() -> void:
	if _settings_seen:
		_settings_seen = false
		_apply_live_settings()
	get_tree().paused = false
	if game.music:
		game.music.duck(false)
	if paused_ui:
		paused_ui.queue_free()
		paused_ui = null
	hud.visible = results_ui == null


func _exit_tree() -> void:
	CarAudio.listener_pos = Vector3.INF
	# the menus go back to the resolution Quality sets
	if _dyn_scale_changed and game:
		game.apply_settings()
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
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase in ["racing", "rewind"]:
		_pause()


## (build 164) frame pacing watch. Jesse's report: the game sometimes sits at 11 fps with the GPU
## idle most of the frame (GPU 24 ms, pace ±8 ms) until a trip out of the app and back puts it at a
## clean 30. The physics and scripts measure far under budget, so the frame is waiting on the
## screen, not working; coming back to the app rebuilds the screen's swap chain (and its frame
## pacer), which clears it. This does the same rebuild in place: when the frame rate stays well
## under the cap for 4 s while the measured work (physics, preparing the drawing, the GPU) is small,
## it asks for the swap chain again. At most once every 30 s. APEX_PACETEST=<sec> forces one then.
var pace_resets := 0
var pace_phys_ms := 0.0
var pace_draw_ms := 0.0
var _pw_t := 0.0
var _pw_n := 0
var _pw_phys := 0.0
var _pw_draw := 0.0
var _pw_gpu := 0.0
var _pw_bad := 0
var _pw_cool := 8.0
var _pw_refps := false
var _pw_test := float(OS.get_environment("APEX_PACETEST")) if OS.get_environment("APEX_PACETEST") != "" else -1.0
func _pace_watch(delta: float) -> void:
	if _pw_refps:
		# the new swap chain starts at the screen's own rate: hand it the cap again
		_pw_refps = false
		Engine.max_fps = Engine.max_fps
	var vp := get_viewport()
	var rid := vp.get_viewport_rid()
	if _pw_n == 0 and _pw_t == 0.0:
		RenderingServer.viewport_set_measure_render_time(rid, true)
	var ticks := minf(float(Engine.physics_ticks_per_second) * delta, float(Engine.max_physics_steps_per_frame))
	_pw_phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * ticks * 1000.0
	_pw_draw += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_pw_gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	_pw_n += 1
	_pw_t += delta
	_pw_cool -= delta
	if _pw_test > 0.0 and race_time > _pw_test:
		_pw_test = -1.0
		_pace_reset("test")
	if _pw_t < 2.0:
		return
	var fps := _pw_n / _pw_t
	pace_phys_ms = _pw_phys / _pw_n
	pace_draw_ms = _pw_draw / _pw_n
	var gpu := _pw_gpu / _pw_n
	_pw_t = 0.0001
	_pw_n = 0
	_pw_phys = 0.0
	_pw_draw = 0.0
	_pw_gpu = 0.0
	var cap := float(Engine.max_fps if Engine.max_fps > 0 else 60)
	var budget := 1000.0 / cap
	if get_tree().paused or fps >= cap * 0.7 or pace_phys_ms + pace_draw_ms > budget * 0.6 or gpu > budget * 0.75:
		_pw_bad = 0
		return
	_pw_bad += 1
	if _pw_bad >= 2 and _pw_cool <= 0.0:
		_pace_reset("fps %.1f phys %.1f draw %.1f gpu %.1f" % [fps, pace_phys_ms, pace_draw_ms, gpu])


func _pace_reset(why: String) -> void:
	_pw_bad = 0
	_pw_cool = 30.0
	pace_resets += 1
	print("PACE reset %d (%s)" % [pace_resets, why])
	DisplayServer.window_set_vsync_mode(DisplayServer.window_get_vsync_mode())
	_pw_refps = true
