extends Node
## Photo mode from the pause menu (update 69): the race stays frozen at the moment you paused,
## the HUD and the menu go away. Update 76 (Jesse): the camera is free and stays wherever you
## move it (free_cam.gd), the focus blur no longer paints over tyre smoke and sparks, and the
## brake light trails are redrawn for this camera so they stay on the lamps. Focus blur,
## wheel spin blur and Save photo work as in the replay's photo mode. Back returns to the pause menu.

const UI = preload("res://scripts/ui.gd")
const PhotoFx = preload("res://scripts/photo_fx.gd")
const FreeCam = preload("res://scripts/free_cam.gd")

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
var _hidden: Array = []
var _bare := false   # controls tucked away for a clean frame
var _free
var _bar: Control
var _top: Control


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
	_build_ui()
	# the free camera takes over from the race camera's view, so nothing jumps
	_free.begin(_prev_cam)
	_fx(true)
	_flash("Drag to look, the pad moves, pinch to zoom, tap for a clean frame.")


func stop() -> void:
	if not active:
		return
	active = false
	_fx(false)
	if _free:
		_free.end()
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


func _process(_d: float) -> void:
	if not active:
		return
	PhotoFx.focus(_cam, _watched(), _blur)
	# the trails are built for the camera looking at them: redraw them for this one
	if race.trails:
		race.trails.step(race.cars, _cam, 0.0, false)


# ------------------------------------------------------------------ controls
func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 14
	add_child(_layer)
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
	h.add_child(UI.button("Find car", _find_car, false, 130, 48))
	h.add_child(UI.spacer(0, 0, true))
	_blur_b = UI.button("", _cycle_blur, false, 210, 48)
	h.add_child(_blur_b)
	h.add_child(UI.button("Save photo", _save, true, 190, 48))
	_bar = bar
	_top = top
	_free = FreeCam.new()
	_free.setup(_cam)
	_free.blockers = [bar, top]
	_free.tapped.connect(_toggle_bare)
	_layer.add_child(_free)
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
	_find_car()
	_fx(true)
	_refresh()


## Bring the car you are on back into view, from the side the camera is on.
func _find_car() -> void:
	if _free:
		_free.frame(_watched().global_position + Vector3.UP * 0.7, 7.5)


func _toggle_bare() -> void:
	_bare = not _bare
	_ui.visible = not _bare
	_free.controls_shown = not _bare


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
	_free.controls_shown = false
	_free.queue_redraw()
	var ha := _hint.modulate.a
	_hint.modulate.a = 0.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not active or _ui == null or not is_instance_valid(_ui):
		return
	var img := PhotoFx.stamp_logo(get_viewport().get_texture().get_image())
	_ui.visible = not _bare
	_free.controls_shown = not _bare
	_hint.modulate.a = ha
	last_photo = PhotoFx.save_image(img)
	if last_photo != "":
		_flash("Saved to your gallery, in Pictures, ATR Motorsport")
	else:
		_flash("Your phone didn't let the game save there. Your phone's screenshot still works.")
	print("PHOTO SAVED ", last_photo)
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and last_photo != "":
		sfx.ui("racing", "checkpoint", -8.0)


func _input(ev: InputEvent) -> void:
	if not active:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.physical_keycode == KEY_ESCAPE:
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
