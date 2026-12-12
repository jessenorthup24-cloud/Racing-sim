extends Node
## Photo mode from the pause menu (update 69): the race stays frozen at the moment you paused,
## the HUD and the menu go away, and a free camera orbits the car you pick. Focus blur, wheel
## spin blur and Save photo work as in the replay's photo mode. Back returns to the pause menu.

const UI = preload("res://scripts/ui.gd")
const PhotoFx = preload("res://scripts/photo_fx.gd")

var race
var active := false
var watch_i := 0
var last_photo := ""
var _cam: Camera3D
var _prev_cam: Camera3D
var _layer: CanvasLayer
var _ui: Control
var _car_l: Label
var _hint: Label
var _blur_b: Button
var _blur := 1
var _yaw := 0.0
var _pitch := 0.22
var _dist := 7.5
var _drag := false
var _drag_d := 0.0
var _hidden: Array = []
var _bare := false   # controls tucked away for a clean frame


func setup(r) -> void:
	race = r
	process_mode = Node.PROCESS_MODE_ALWAYS


func start() -> void:
	if active:
		return
	active = true
	watch_i = maxi(0, race.cars.find(race.player))
	_prev_cam = get_viewport().get_camera_3d()
	# everything drawn over the race goes: HUD, pause menu, speed lines, captions
	_hidden.clear()
	for n in race.get_children():
		if n is CanvasLayer and n.visible:
			n.visible = false
			_hidden.append(n)
	if race.rline and race.rline.visible:
		race.rline.visible = false
		_hidden.append(race.rline)
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 42.0
		_cam.near = 0.08
		_cam.far = 2500.0
		add_child(_cam)
	# start just behind and above the car, where the race camera was looking from
	var c = _watched()
	var back: Vector3 = (_prev_cam.global_position - c.global_position) if _prev_cam else c.global_transform.basis.z * 6.0
	back.y = 0.0
	_yaw = atan2(back.x, back.z) if back.length() > 0.5 else atan2(c.global_transform.basis.z.x, c.global_transform.basis.z.z)
	_pitch = 0.22
	_dist = 7.5
	_cam.make_current()
	_build_ui()
	_place()
	_fx(true)
	_flash("Drag to move round the car, pinch to zoom, tap for a clean frame.")


func stop() -> void:
	if not active:
		return
	active = false
	_fx(false)
	if _layer:
		_layer.queue_free()
		_layer = null
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.make_current()
	race.photo_closed()


func _watched():
	var cs: Array = race.cars
	return cs[clampi(watch_i, 0, cs.size() - 1)]


func _fx(on: bool) -> void:
	for c in race.cars:
		PhotoFx.wheel_blur(c, c.speed, on)
	PhotoFx.focus(_cam, _watched(), _blur if on else 0)


func _place() -> void:
	var c = _watched()
	var target: Vector3 = c.global_position + Vector3.UP * 0.7
	var off := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _dist
	var p := target + off
	# keep the camera above the road surface under it
	var ground: float = c.global_position.y + 0.25
	p.y = maxf(p.y, ground)
	_cam.global_position = p
	_cam.look_at(target, Vector3.UP)


func _process(_d: float) -> void:
	if not active:
		return
	_place()
	PhotoFx.focus(_cam, _watched(), _blur)


# ------------------------------------------------------------------ controls
func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 14
	add_child(_layer)
	var surf := Control.new()
	surf.set_anchors_preset(Control.PRESET_FULL_RECT)
	surf.mouse_filter = Control.MOUSE_FILTER_PASS
	surf.gui_input.connect(_surface_input)
	_layer.add_child(surf)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UI.theme()
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_ui)
	var top := UI.panel(Vector4(18, 10, 18, 12), Color(0.05, 0.06, 0.09, 0.7), 14)
	top.position = Vector2(20, 16)
	_ui.add_child(top)
	var tv := UI.vbox(0)
	tv.add_child(UI.label("Photo mode", 13, UI.MUTED, UI.body(500)))
	_car_l = UI.label("", 22, UI.TEXT, UI.display(700))
	tv.add_child(_car_l)
	top.add_child(tv)
	var bar := UI.panel(Vector4(16, 10, 16, 10), Color(0.05, 0.06, 0.09, 0.78), 16)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 20
	bar.offset_right = -20
	bar.offset_top = -86
	bar.offset_bottom = -16
	_ui.add_child(bar)
	var h := UI.hbox(10)
	bar.add_child(h)
	h.add_child(UI.button("Back", stop, false, 110, 48))
	h.add_child(UI.button("<", func(): _switch(-1), false, 56, 48))
	h.add_child(UI.button(">", func(): _switch(1), false, 56, 48))
	h.add_child(UI.spacer(0, 0, true))
	_blur_b = UI.button("", _cycle_blur, false, 210, 48)
	h.add_child(_blur_b)
	h.add_child(UI.button("Save photo", _save, true, 190, 48))
	_hint = UI.label("", 16, UI.TEXT, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.position = Vector2(-420, 24)
	_hint.size = Vector2(840, 30)
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_hint.add_theme_constant_override("shadow_offset_y", 2)
	_hint.modulate.a = 0.0
	_layer.add_child(_hint)
	_bare = false
	_refresh()
	UI.fade_in(_ui, 0.2)
	if race.game.pad_mode:
		var f := UI.first_focus(_ui)
		if f:
			f.grab_focus.call_deferred()


func _refresh() -> void:
	if _ui == null:
		return
	var c = _watched()
	var nm: String = race.state[c].name if race.state.has(c) else ""
	var car_name: String = race.game.base(c.car_id).name if race.game.by_id.has(c.car_id) else c.display_name
	_car_l.text = "%s, %s" % [nm, car_name] if nm != "" else car_name
	_blur_b.text = "Focus blur: " + ["Off", "Soft", "Strong"][_blur]


func _switch(d: int) -> void:
	watch_i = (watch_i + d + race.cars.size()) % race.cars.size()
	_fx(true)
	_refresh()


func _cycle_blur() -> void:
	_blur = (_blur + 1) % 3
	_refresh()


func _flash(text: String) -> void:
	if _hint == null:
		return
	_hint.text = text
	_hint.modulate.a = 1.0
	var tw := _hint.create_tween()
	tw.tween_interval(2.6)
	tw.tween_property(_hint, "modulate:a", 0.0, 0.6)


func _save() -> void:
	if not active:
		return
	_ui.visible = false
	var ha := _hint.modulate.a
	_hint.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not active or _ui == null or not is_instance_valid(_ui):
		return
	var img := PhotoFx.stamp_logo(get_viewport().get_texture().get_image())
	_ui.visible = not _bare
	_hint.modulate.a = ha
	last_photo = PhotoFx.save_image(img)
	if last_photo != "":
		_flash("Saved to your gallery, in Pictures, Apex GT")
	else:
		_flash("Your phone didn't let the game save there. Your phone's screenshot still works.")
	print("PHOTO SAVED ", last_photo)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and last_photo != "":
		sfx.ui("racing", "checkpoint", -8.0)


func _surface_input(ev: InputEvent) -> void:
	if ev is InputEventScreenDrag or (ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var rel: Vector2 = ev.relative
		_drag_d += rel.length()
		if _drag_d > 10.0:
			_drag = true
		_yaw -= rel.x * 0.008
		_pitch = clampf(_pitch + rel.y * 0.005, -0.05, 1.3)
	elif ev is InputEventScreenTouch or ev is InputEventMouseButton:
		if ev is InputEventMouseButton and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_dist = clampf(_dist * (0.9 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 3.0, 30.0)
			return
		if ev.pressed:
			_drag_d = 0.0
		else:
			if not _drag:
				# a tap tucks the controls away for a clean frame, and brings them back
				_bare = not _bare
				_ui.visible = not _bare
			_drag = false
			_drag_d = 0.0


func _input(ev: InputEvent) -> void:
	if not active:
		return
	if ev is InputEventMagnifyGesture:
		_dist = clampf(_dist / ev.factor, 3.0, 30.0)
	elif ev is InputEventKey and ev.pressed and not ev.echo and ev.physical_keycode == KEY_ESCAPE:
		stop()
		get_viewport().set_input_as_handled()
	elif ev is InputEventJoypadButton and ev.pressed:
		match ev.button_index:
			JOY_BUTTON_B, JOY_BUTTON_START:
				stop()
			JOY_BUTTON_LEFT_SHOULDER:
				_switch(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				_switch(1)
			JOY_BUTTON_Y:
				_cycle_blur()
			JOY_BUTTON_X:
				_save()
			_:
				return
		get_viewport().set_input_as_handled()
	for j in Input.get_connected_joypads():
		var rx := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.2 or absf(ry) > 0.2:
			_yaw -= rx * 0.04
			_pitch = clampf(_pitch + ry * 0.02, -0.05, 1.3)
