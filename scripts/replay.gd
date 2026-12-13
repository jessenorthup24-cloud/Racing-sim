extends Node
## Race replays and photo mode. Every car is recorded at 20 Hz from the green light to the
## results; a rewind cuts the recording back so the replay shows the race as it stood.
## Playback freezes the cars and poses them from the recording; three cameras (trackside TV,
## chase, orbit), speed and scrubbing; photo mode hides everything for a clean picture.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const PhotoFx = preload("res://scripts/photo_fx.gd")
const FreeCam = preload("res://scripts/free_cam.gd")
const VideoExport = preload("res://scripts/video_export.gd")
const CLIP := 30.0       # seconds a video export takes, from where the replay is
const RATE := 20.0
const N := 20   # px py pz qx qy qz qw steer speed rpm throttle lat_g long_g brake skid scrape(x y z v) nitrous
const SPEEDS := [0.25, 0.5, 1.0, 2.0, 4.0]

var race
var times := PackedFloat32Array()
var rec := {}            # car -> PackedFloat32Array
var _next := 0.0
var active := false
var t := 0.0
var playing := true
var speed_i := 2
var watch_i := 0
var cam_mode := 0        # 0 TV, 1 chase, 2 orbit, 3 free (update 76)
const CAM_NAMES := ["TV", "Chase", "Orbit", "Free"]
var _free                # free camera (free_cam.gd), shares _cam
var _exporting := false
var _ex_t0 := 0.0
var _ex_i := 0
var _ex_cancel := false
var _ex_layer: CanvasLayer
var _ex_label: Label
var _cam: Camera3D       # TV and orbit camera
var _tv_pts: Array = []
var _tv_i := -1
var _orbit_yaw := 0.6
var _orbit_pitch := 0.32
var _orbit_dist := 9.0
var _layer: CanvasLayer
var _ui: Control
var _time_l: Label
var _car_l: Label
var _slider: HSlider
var _play_b: Button
var _speed_b: Button
var _cam_b: Button
var _photo := false
var _photo_hint: Label
var _save_b: Button   # photo mode: saves the shot to the phone's Pictures (update 53)
var last_photo := ""
var _blur_b: Button   # photo mode: focus blur Off, Soft, Strong (update 58)
var _blur_level := int(OS.get_environment("APEX_DOFLVL")) if OS.get_environment("APEX_DOFLVL") != "" else 1
const PHOTO_BLUR_READY := true
var _drag := false
var _drag_d := 0.0
var _back_cb: Callable
var _prev_phase := "finished"


func setup(r) -> void:
	race = r


func length() -> float:
	return times[times.size() - 1] if times.size() > 0 else 0.0


## Called every physics tick while the race runs.
func record() -> void:
	if active:
		return
	var rt: float = race.race_time
	if rt < _next:
		return
	_next = rt + 1.0 / RATE
	times.append(rt)
	for c in race.cars:
		if not rec.has(c):
			rec[c] = PackedFloat32Array()
		var a: PackedFloat32Array = rec[c]
		var xf: Transform3D = c.global_transform
		var q := xf.basis.get_rotation_quaternion()
		var st: float = c.vis_steer
		# update 76: tyre smoke and barrier sparks are recorded too, so the replay shows them
		var sv: float = c.scrape_v if c.scrape_t > 0.0 else 0.0
		var sp: Vector3 = c.scrape_point
		a.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w, st, c.speed, c.rpm, c.throttle_eff, c.lat_g, c.long_g, c.brake_light,
			c.skid, sp.x, sp.y, sp.z, sv, 1.0 if c.nos_t > 0.0 else 0.0])
		rec[c] = a


## A rewind took the race back to time rt: drop what came after.
func cut(rt: float) -> void:
	var k := times.size()
	while k > 0 and times[k - 1] > rt:
		k -= 1
	times.resize(k)
	for c in rec:
		var a: PackedFloat32Array = rec[c]
		a.resize(k * N)
		rec[c] = a
	_next = rt


func can_play() -> bool:
	return times.size() > int(RATE * 2.0)


# ------------------------------------------------------------------ playback
func start(back: Callable) -> void:
	if not can_play() or active:
		return
	active = true
	_back_cb = back
	_prev_phase = race.phase
	race.phase = "replay"
	t = 0.0
	playing = true
	speed_i = 2
	watch_i = maxi(0, race.cars.find(race.player))
	for c in race.cars:
		c.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		c.freeze = true
		c.frozen_input = true
		for m in ["smoke", "spray", "sparks"]:
			if c.has_meta(m):
				c.get_meta(m).emitting = false
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 40.0
		_cam.far = 2500.0
		_cam.near = 0.08
		add_child(_cam)
		_build_tv_points()
	if race.rline:
		race.rline.visible = false
	_build_ui()
	_set_cam(0)
	_apply(0.0)


func stop() -> void:
	if not active:
		return
	active = false
	_photo = false
	_photo_fx()
	for c in race.cars:
		c.nos_t = 0.0
		for m in ["smoke", "sparks", "spray"]:
			if c.has_meta(m):
				c.get_meta(m).speed_scale = 1.0
				c.get_meta(m).emitting = false
	if _free:
		_free.end()
	if _layer:
		_layer.queue_free()
		_layer = null
	race.cam.target = race.player
	race.cam.make_current()
	race.phase = _prev_phase
	if race.rline:
		race.rline.visible = true
	if _back_cb.is_valid():
		_back_cb.call()


func _build_tv_points() -> void:
	# trackside cameras every ~110 m, off the outside of the road and up a little
	var tr = race.track
	var stepn := int(110.0 / tr.step)
	var i := 0
	while i < tr.n:
		var side := -1.0 if tr.curv[i] > 0.0 else 1.0
		# high on a pole, like a broadcast camera, so trees and fences do not get in the way
		var p: Vector3 = tr.pts[i] + tr.right[i] * side * (tr.half[i] + 4.0) + Vector3.UP * 13.0
		_tv_pts.append([i, p])
		i += stepn


func _apply(time: float) -> void:
	if times.is_empty():
		return
	if race.has_method("replay_ghost"):
		race.replay_ghost(time)
	# binary search for the sample pair around time
	var lo := 0
	var hi := times.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if times[mid] <= time:
			lo = mid
		else:
			hi = mid
	var ta: float = times[lo]
	var tb: float = times[hi]
	var k := clampf((time - ta) / maxf(tb - ta, 1e-4), 0.0, 1.0) if hi != lo else 0.0
	for c in race.cars:
		if not rec.has(c):
			continue
		var a: PackedFloat32Array = rec[c]
		var i0 := lo * N
		var i1 := hi * N
		if i1 + N > a.size():
			continue
		var p := Vector3(a[i0], a[i0 + 1], a[i0 + 2]).lerp(Vector3(a[i1], a[i1 + 1], a[i1 + 2]), k)
		var q := Quaternion(a[i0 + 3], a[i0 + 4], a[i0 + 5], a[i0 + 6]).slerp(Quaternion(a[i1 + 3], a[i1 + 4], a[i1 + 5], a[i1 + 6]), k)
		c.global_transform = Transform3D(Basis(q), p)
		var sp := lerpf(a[i0 + 8], a[i1 + 8], k)
		c.vis_steer = lerpf(a[i0 + 7], a[i1 + 7], k)
		for w in c.wheels:
			if w.front:
				w.steer = c.vis_steer
			w.omega = sp / maxf(w.radius, 0.1) * (1.0 if playing else 0.0) * SPEEDS[speed_i]
			w.contact = true
		c.speed = sp
		c.speed_abs = absf(sp)
		c.rpm = lerpf(a[i0 + 9], a[i1 + 9], k)
		c.throttle_eff = lerpf(a[i0 + 10], a[i1 + 10], k)
		c.lat_g = lerpf(a[i0 + 11], a[i1 + 11], k)
		c.long_g = lerpf(a[i0 + 12], a[i1 + 12], k)
		c.brake_light = lerpf(a[i0 + 13], a[i1 + 13], k)
		c.grounded = 4
		c.skid = lerpf(a[i0 + 14], a[i1 + 14], k)
		c.off_road = 0.0
		c.nos_t = a[(i0 if k < 0.5 else i1) + 19]
		# sparks where the car met a barrier, while the replay plays
		var sv: float = a[i0 + 18] if k < 0.5 else a[i1 + 18]
		if sv > 0.0 and playing:
			var j := i0 if k < 0.5 else i1
			c.scrape_t = 0.06
			c.scrape_point = Vector3(a[j + 15], a[j + 16], a[j + 17])
			c.scrape_v = sv



func _process(delta: float) -> void:
	if not active:
		return
	if _exporting:
		# a video frame: exactly 1/30 s on from the last, however long drawing it took
		var fd := 1.0 / VideoExport.RATE
		t = minf(_ex_t0 + _ex_i * fd, length())
		_apply(t)
		_update_cam(fd)
		# the chase and bumper cameras follow on physics ticks, which the export slows down;
		# step them here by the same 1/30 s, in the four ticks they'd get live
		if is_instance_valid(race.cam):
			for k in 4:
				race.cam._physics_process(fd / 4.0)
		_effects(fd)
		return
	if playing:
		t += delta * SPEEDS[speed_i]
		if t >= length():
			t = length()
			playing = false
			_refresh_ui()
	_apply(t)
	_update_cam(delta)
	_effects(delta)
	if _photo:
		_photo_fx()
	if _slider and not _slider.has_meta("drag"):
		_slider.set_value_no_signal(t)
	if _time_l:
		_time_l.text = "%s / %s" % [GameS.fmt_time(t), GameS.fmt_time(length())]


## Smoke, sparks and spray run at the replay's speed (frozen while it is paused), and the light
## trails are drawn for the camera in use, after the cars have moved (update 76: drawn before,
## for the chase camera, they hung a car length behind the lamps).
func _effects(delta: float) -> void:
	var rate: float = SPEEDS[speed_i] if playing else 0.0
	for c in race.cars:
		for m in ["smoke", "sparks", "spray"]:
			if c.has_meta(m):
				c.get_meta(m).speed_scale = rate
	if race.trails:
		var cur := get_viewport().get_camera_3d()
		race.trails.step(race.cars, cur, delta * rate, cur == race.cam)


func _watched():
	var cs: Array = race.cars
	return cs[clampi(watch_i, 0, cs.size() - 1)]


func _set_cam(m: int) -> void:
	var from := get_viewport().get_camera_3d()
	cam_mode = m
	var c = _watched()
	if m == 3:
		# free: starts from the view you were on and stays where you leave it
		_free.begin(from)
		_free.controls_shown = true
		_refresh_ui()
		return
	_free.end()
	if m == 1:
		race.cam.target = c
		race.cam.mode = 0
		race.cam.snap()
		race.cam.make_current()
	else:
		_cam.make_current()
		_tv_i = -1
	_refresh_ui()


func _update_cam(delta: float) -> void:
	var c = _watched()
	var target: Vector3 = c.global_position + Vector3.UP * 0.8
	match cam_mode:
		0:
			# the trackside camera nearest ahead of the car; cut to the next when it passes
			var tr = race.track
			var ci: int = c.get_meta("track_idx", tr.nearest(c.global_position)) if c.has_meta("track_idx") else tr.nearest(c.global_position)
			var best := -1
			var best_d := INF
			for k in _tv_pts.size():
				var d := fposmod(float(_tv_pts[k][0] - ci) * tr.step + 30.0, tr.length)
				if d < best_d:
					best_d = d
					best = k
			if best != _tv_i:
				_tv_i = best
				_cam.global_position = _tv_pts[best][1]
			var dist := _cam.global_position.distance_to(target)
			_cam.look_at(target, Vector3.UP)
			_cam.fov = clampf(rad_to_deg(2.0 * atan(5.5 / maxf(dist, 1.0))), 9.0, 55.0)
		2:
			if not _drag:
				_orbit_yaw += delta * 0.25
			var off := Vector3(sin(_orbit_yaw) * cos(_orbit_pitch), sin(_orbit_pitch), cos(_orbit_yaw) * cos(_orbit_pitch)) * _orbit_dist
			_cam.global_position = target + off
			_cam.look_at(target, Vector3.UP)
			_cam.fov = 42.0


# ------------------------------------------------------------------ controls
func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 12
	add_child(_layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UI.theme()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_ui)
	# a touch surface behind the controls: drag to orbit, tap in photo mode to come back
	var surf := Control.new()
	surf.set_anchors_preset(Control.PRESET_FULL_RECT)
	surf.mouse_filter = Control.MOUSE_FILTER_PASS
	surf.gui_input.connect(_surface_input)
	_layer.add_child(surf)
	_layer.move_child(surf, 0)
	# top: what you are watching
	var top := UI.panel(Vector4(18, 10, 18, 12), Color(0.05, 0.06, 0.09, 0.7), 14)
	top.position = Vector2(20, 16)
	_ui.add_child(top)
	var tv := UI.vbox(0)
	tv.add_child(UI.label("Replay", 13, UI.MUTED, UI.body(500)))
	_car_l = UI.label("", 22, UI.TEXT, UI.display(700))
	tv.add_child(_car_l)
	top.add_child(tv)
	# bottom bar
	var bar := UI.panel(Vector4(16, 10, 16, 10), Color(0.05, 0.06, 0.09, 0.78), 16)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 20
	bar.offset_right = -20
	bar.offset_top = -86
	bar.offset_bottom = -16
	_ui.add_child(bar)
	var h := UI.hbox(10)
	bar.add_child(h)
	_play_b = UI.button("Pause", func():
		if t >= length():
			t = 0.0
		playing = not playing
		_refresh_ui(), true, 104, 48)
	h.add_child(_play_b)
	_speed_b = UI.button("1x", func():
		speed_i = (speed_i + 1) % SPEEDS.size()
		_refresh_ui(), false, 70, 48)
	h.add_child(_speed_b)
	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = length()
	_slider.step = 0.01
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.custom_minimum_size = Vector2(200, 32)
	_slider.value_changed.connect(func(v):
		t = v
		_tv_i = -1)
	_slider.drag_started.connect(func(): _slider.set_meta("drag", true))
	_slider.drag_ended.connect(func(_c): _slider.remove_meta("drag"))
	h.add_child(_slider)
	_time_l = UI.label("", 15, UI.TEXT, UI.body(500))
	_time_l.custom_minimum_size = Vector2(150, 0)
	h.add_child(_time_l)
	h.add_child(UI.button("<", func(): _switch_car(-1), false, 48, 48))
	h.add_child(UI.button(">", func(): _switch_car(1), false, 48, 48))
	_cam_b = UI.button("TV", func(): _set_cam((cam_mode + 1) % CAM_NAMES.size()), false, 96, 48)
	h.add_child(_cam_b)
	h.add_child(UI.button("Photo", _photo_mode, false, 96, 48))
	h.add_child(UI.button("Video", export_video, false, 96, 48))
	h.add_child(UI.button("Done", stop, false, 96, 48))
	_photo_hint = UI.label("Photo mode: drag to look around, Save photo keeps it, tap anywhere else for the controls.", 16, UI.TEXT, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
	_photo_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_photo_hint.position = Vector2(-400, 24)
	_photo_hint.size = Vector2(800, 30)
	_photo_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_photo_hint.add_theme_constant_override("shadow_offset_y", 2)
	_photo_hint.modulate.a = 0.0
	_layer.add_child(_photo_hint)
	_save_b = UI.button("Save photo", _save_photo, true, 190, 54)
	_save_b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_save_b.offset_left = -214
	_save_b.offset_top = -78
	_save_b.offset_right = -24
	_save_b.offset_bottom = -24
	_save_b.visible = false
	_layer.add_child(_save_b)
	_blur_b = UI.button("", _cycle_blur, false, 210, 54)
	_blur_b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_blur_b.offset_left = -444
	_blur_b.offset_top = -78
	_blur_b.offset_right = -234
	_blur_b.offset_bottom = -24
	_blur_b.visible = false
	_layer.add_child(_blur_b)
	_blur_text()
	_free = FreeCam.new()
	_free.setup(_cam)
	_free.blockers = [bar, top, _save_b, _blur_b]
	_free.tapped.connect(func():
		if _photo:
			_leave_photo())
	_layer.add_child(_free)
	_free.end()
	UI.fade_in(_ui, 0.25)
	_refresh_ui()
	if race.game.pad_mode:
		_play_b.grab_focus.call_deferred()


func _refresh_ui() -> void:
	if _ui == null:
		return
	_play_b.text = "Pause" if playing else ("Replay" if t >= length() else "Play")
	_speed_b.text = ("%sx" % str(SPEEDS[speed_i])).replace("0.", ".")
	_cam_b.text = CAM_NAMES[cam_mode]
	var c = _watched()
	_car_l.text = "%s, %s" % [race.state[c].name, race.game.base(c.car_id).name if race.game.by_id.has(c.car_id) else c.display_name]


func _switch_car(d: int) -> void:
	watch_i = (watch_i + d + race.cars.size()) % race.cars.size()
	_set_cam(cam_mode)


func _photo_mode() -> void:
	_photo = true
	playing = false
	if cam_mode != 3:
		_set_cam(3)
	_ui.visible = false
	_save_b.visible = true
	_blur_b.visible = PHOTO_BLUR_READY
	_photo_fx()
	_flash_hint("Photo mode: drag to look, the pad moves, pinch to zoom, tap for the replay controls.")


func _leave_photo() -> void:
	_photo = false
	_ui.visible = true
	_save_b.visible = false
	_blur_b.visible = false
	_photo_fx()


## Wheel blur on every car and focus blur on the camera while in photo mode, off otherwise.
func _photo_fx() -> void:
	for c in race.cars:
		PhotoFx.wheel_blur(c, c.speed, PHOTO_BLUR_READY and _photo and active)
	var on := _photo and active
	var live := get_viewport().get_camera_3d()
	for cam in [_cam, race.cam]:
		if cam:
			PhotoFx.focus(cam, _watched(), _blur_level if on and cam == live else 0)


func _cycle_blur() -> void:
	_blur_level = (_blur_level + 1) % 3
	_blur_text()
	_photo_fx()


func _blur_text() -> void:
	if _blur_b:
		_blur_b.text = "Focus blur: " + ["Off", "Soft", "Strong"][_blur_level]


func _flash_hint(text: String) -> void:
	_photo_hint.text = text
	_photo_hint.modulate.a = 1.0
	var tw := _photo_hint.create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(_photo_hint, "modulate:a", 0.0, 0.6)


## Save the shot without the button or the hint in it: into Pictures/ATR Motorsport, where the phone's
## gallery finds it; if the phone won't allow that, say so (a screenshot still works).
func _save_photo() -> void:
	if not _photo:
		return
	_save_b.visible = false
	_blur_b.visible = false
	_free.controls_shown = false
	_free.queue_redraw()
	var hint_a := _photo_hint.modulate.a
	_photo_hint.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(_save_b):
		return   # replay closed while the shot was taken
	var img := PhotoFx.stamp_logo(get_viewport().get_texture().get_image())
	_save_b.visible = _photo
	_blur_b.visible = _photo and PHOTO_BLUR_READY
	_free.controls_shown = true
	_photo_hint.modulate.a = hint_a
	last_photo = PhotoFx.save_image(img)
	if last_photo != "":
		_flash_hint("Saved to your gallery, in Pictures, ATR Motorsport")
	else:
		_flash_hint("Your phone didn't let the game save there. Your phone's screenshot still works.")
	print("PHOTO SAVED ", last_photo)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and last_photo != "":
		sfx.ui("racing", "checkpoint", -8.0)


func _surface_input(ev: InputEvent) -> void:
	if cam_mode == 3:
		return   # the free camera reads its own touches
	if ev is InputEventScreenDrag or (ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var rel: Vector2 = ev.relative
		_drag_d += rel.length()
		if _drag_d > 10.0:
			_drag = true
		if cam_mode == 2:
			_orbit_yaw -= rel.x * 0.008
			_orbit_pitch = clampf(_orbit_pitch + rel.y * 0.005, 0.03, 1.2)
		elif cam_mode == 1:
			race.cam.look(-rel.x * 0.008, rel.y * 0.004)
	elif ev is InputEventScreenTouch or ev is InputEventMouseButton:
		if ev is InputEventMouseButton and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_orbit_dist = clampf(_orbit_dist * (0.9 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 4.0, 30.0)
			return
		if ev.pressed:
			_drag_d = 0.0
		else:
			if not _drag and _photo:
				_leave_photo()
			_drag = false
			_drag_d = 0.0


func _unhandled_input(ev: InputEvent) -> void:
	if not active:
		return
	if ev is InputEventMagnifyGesture:
		_orbit_dist = clampf(_orbit_dist / ev.factor, 4.0, 30.0)
	if ev is InputEventJoypadButton and ev.pressed:
		match ev.button_index:
			JOY_BUTTON_B:
				if _photo:
					_leave_photo()
				else:
					stop()
			JOY_BUTTON_LEFT_SHOULDER:
				_switch_car(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				_switch_car(1)
			JOY_BUTTON_Y:
				_set_cam((cam_mode + 1) % CAM_NAMES.size())
			JOY_BUTTON_X:
				_photo_mode()
			JOY_BUTTON_A:
				if _photo:
					_save_photo()
		get_viewport().set_input_as_handled()
	# right stick orbits
	for j in Input.get_connected_joypads():
		var rx := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.2 or absf(ry) > 0.2:
			_orbit_yaw -= rx * 0.04
			_orbit_pitch = clampf(_orbit_pitch + ry * 0.02, 0.03, 1.2)


# ------------------------------------------------------------------ video export (update 78)
## Make a video of the next CLIP seconds from where the replay is, in the camera you're on, and
## put it in the gallery. The picture is drawn at an exact 30 frames a second whatever the phone
## manages live; the controls are hidden and a tap stops it.
func export_video() -> void:
	if _exporting or not active:
		return
	_photo = false
	_photo_fx()
	var ve = VideoExport.new()
	add_child(ve)
	var screen := Vector2(DisplayServer.window_get_size())
	ve.setup(get_viewport().get_texture(), screen)
	if not ve.open():
		print("VIDEO failed to start: ", ve.error)
		ve.queue_free()
		_flash_hint("Your phone wouldn't make a video (%s)." % ve.error.left(80))
		return
	_exporting = true
	_ex_cancel = false
	_ex_t0 = t if t < length() - 1.0 else 0.0
	var clip := CLIP
	if OS.get_environment("APEX_VIDEO") != "":
		clip = float(OS.get_environment("APEX_VIDEO"))
	var n := int(minf(clip, length() - _ex_t0) * VideoExport.RATE)
	_ex_i = 0
	playing = true
	_layer.visible = false
	_ex_layer = CanvasLayer.new()
	_ex_layer.layer = 30
	add_child(_ex_layer)
	# the progress sits in the strip beside the 16:9 frame, so it isn't in the video
	var m := VideoExport.side_margin(screen)
	var vs := get_viewport().get_visible_rect().size
	_ex_label = UI.label("", 15, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	_ex_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_ex_label.add_theme_constant_override("shadow_offset_y", 2)
	_ex_label.position = Vector2(4, vs.y * 0.4)
	_ex_label.size = Vector2(maxf(vs.x * m - 8.0, 110.0), 120)
	_ex_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_ex_layer.add_child(_ex_label)
	var max_fps := Engine.max_fps
	Engine.max_fps = 0
	if is_instance_valid(race.cam):
		race.cam.set_physics_process(false)
	var last := Time.get_ticks_usec()
	var ok := true
	while _ex_i <= n and not _ex_cancel and active:
		await RenderingServer.frame_post_draw
		if _ex_i >= 1:
			ok = ve.push(ve.grab())
			if not ok:
				break
		_ex_label.text = "Making video\n%d%%\n\nTap to stop" % int(100.0 * _ex_i / maxf(n, 1))
		_ex_i += 1
		# keep smoke and the chase camera moving 1/30 s a frame, however long a frame takes
		var now := Time.get_ticks_usec()
		var dt := maxf((now - last) / 1000000.0, 0.001)
		last = now
		Engine.time_scale = clampf((1.0 / VideoExport.RATE) / dt, 0.02, 1.0)
	Engine.time_scale = 1.0
	Engine.max_fps = max_fps
	if is_instance_valid(race.cam):
		race.cam.set_physics_process(true)
	var where := ""
	if ok and not _ex_cancel:
		_ex_label.text = "Saving video"
		await get_tree().process_frame
		where = ve.finish()
	else:
		ve.cancel()
	print("VIDEO frames %d saved %s error %s empty %d" % [ve.frames, where, ve.error, ve.blank])
	_exporting = false
	playing = false
	_ex_layer.queue_free()
	_ex_layer = null
	if is_instance_valid(_layer):
		_layer.visible = true
		_refresh_ui()
		if _ex_cancel:
			_flash_hint("Video stopped.")
		elif where != "":
			var fixed := (" %d frames had to be redrawn." % ve.blank) if ve.blank > 0 else ""
			_flash_hint("Video saved to your gallery, in Movies, ATR Motorsport (%d seconds).%s" % [int(ve.frames / VideoExport.RATE), fixed])
		else:
			_flash_hint("The video didn't save (%s)." % ve.error.left(80))
	ve.queue_free()


func _input(ev: InputEvent) -> void:
	if _exporting and ((ev is InputEventScreenTouch and ev.pressed) or (ev is InputEventJoypadButton and ev.pressed)):
		_ex_cancel = true
		get_viewport().set_input_as_handled()
