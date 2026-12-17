extends RefCounted
## The settings rows, shared by the main menu's Settings page and the in-race pause menu.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const LayoutEditor = preload("res://scripts/layout_editor.gd")
const TiltCal = preload("res://scripts/tilt_cal.gd")


## Controls, assists, display and sound into `v`. In a race, the AI level and damage stay as the
## race started (they change what the race pays), so they are left to the main menu.
static func add_rows(v: VBoxContainer, game, in_race := false) -> void:
	v.add_child(UI.label("Controls", 24, UI.TEXT, UI.display(600)))
	# the tilt rows only show with tilt steering, where they do something (polish pass 5)
	var tilt_rows := [slider_row("Tilt sensitivity", 0.5, 2.0, game.setting("steer_sens"), func(x): game.set_setting("steer_sens", x)),
		toggle_row(game, "Invert tilt", "tilt_invert", "Only if tilting right steers left on your phone"),
		button_row("Calibrate tilt", "Set straight ahead and full lock, then try it", "Calibrate", func(): pass),
		# horizon tilt (build 138): the view turns back against the phone so the horizon stays level
		choice_row("Level horizon", ["Off", "Half", "Full"], clampi(int(game.setting("tilt_horizon")), 0, 2), func(i): game.set_setting("tilt_horizon", i))]
	# calibration sets sensitivity and invert, so the two rows above follow it when it closes (update 54)
	var cal_b: Button = tilt_rows[2].get_child(tilt_rows[2].get_child_count() - 1)
	cal_b.pressed.connect(func():
		var cal = TiltCal.open(v.get_tree(), game)
		cal.closed.connect(func():
			var sl: HSlider = tilt_rows[0].get_child(1)
			sl.set_value_no_signal(float(game.setting("steer_sens")))
			var cb: CheckButton = tilt_rows[1].get_child(tilt_rows[1].get_child_count() - 1)
			cb.set_pressed_no_signal(bool(game.setting("tilt_invert")))))
	# the steering wheel (update 110): a wheel on the screen you turn with your thumb
	var wheel_rows := [slider_row("Wheel sensitivity", 0.5, 2.0, game.setting("wheel_sens"), func(x): game.set_setting("wheel_sens", x))]
	var modes := ["buttons", "tilt", "wheel"]
	v.add_child(choice_row("Steering", ["Buttons", "Tilt", "Wheel"], maxi(0, modes.find(game.setting("controls"))), func(i):
		game.set_setting("controls", modes[i])
		for r in tilt_rows:
			r.visible = i == 1
		for r in wheel_rows:
			r.visible = i == 2))
	for r in tilt_rows:
		r.visible = game.setting("controls") == "tilt"
		v.add_child(r)
	for r in wheel_rows:
		r.visible = game.setting("controls") == "wheel"
		v.add_child(r)
	# build 154: Manual is paddle shifting that drives itself (no throttle pedal: + paddle right,
	# − paddle left, the brake where the throttle was); Manual + pedal is the old manual
	var gi := 0 if game.setting("auto_gears") else (1 if game.setting("paddles") else 2)
	v.add_child(choice_row("Gears", ["Automatic", "Manual", "Manual + pedal"], gi, func(i):
		game.set_setting("auto_gears", i == 0)
		if i > 0:
			game.set_setting("paddles", i == 1)))
	v.add_child(choice_row("Camera", ["Chase", "Close", "Hood", "Bumper", "Cockpit"], int(game.setting("camera")), func(i): game.set_setting("camera", i)))
	v.add_child(choice_row("Racing line", ["Off", "Braking", "Full"], ["off", "braking", "full"].find(game.line_mode()), func(i): game.set_setting("line", ["off", "braking", "full"][i])))
	v.add_child(choice_row("Touch size", ["Small", "Medium", "Large"], int(game.setting("touch_size")), func(i): game.set_setting("touch_size", i)))
	v.add_child(slider_row("Touch opacity", 0.2, 1.0, game.setting("touch_opacity"), func(x): game.set_setting("touch_opacity", x)))
	v.add_child(toggle_row(game, "Left-handed", "left_handed", "Pedals on the left, steering on the right"))
	v.add_child(button_row("Button layout", "Move and resize the on-screen buttons", "Edit", func():
		LayoutEditor.open(v.get_tree(), game)))
	if not in_race:
		var pad_l := UI.label("Controllers work too: left stick steers, triggers are throttle and brake, A handbrake, Y rewind, X reset, bumpers shift, View changes camera, Menu pauses. In menus, B goes back and the bumpers change page.", 13, UI.MUTED)
		pad_l.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(pad_l)
	v.add_child(UI.spacer(0, 4))
	v.add_child(UI.label("Assists", 24, UI.TEXT, UI.display(600)))
	v.add_child(toggle_row(game, "Steering assist", "steer_assist", "Full input asks for the grip-limited angle"))
	v.add_child(toggle_row(game, "ABS", "abs", "Stops the wheels locking under braking"))
	v.add_child(toggle_row(game, "Traction control", "tc", "Trims power when the tyres spin"))
	v.add_child(toggle_row(game, "Stability control", "stability", "Catches slides"))
	if in_race:
		var nl := UI.label("AI level and damage are set from the main menu, before a race.", 13, UI.MUTED)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(nl)
	else:
		v.add_child(toggle_row(game, "Damage", "damage", "Contact costs performance and repairs"))
		var dn := []
		for d in GameS.DIFFS:
			dn.append(d.name)
		v.add_child(choice_row("AI level", dn, int(game.setting("difficulty")), func(i): game.set_setting("difficulty", i)))
		v.add_child(UI.label("Harder AI pays more: Easy 80%, Medium 100%, Hard 125%, Pro 155%.", 12, UI.MUTED))
	v.add_child(UI.spacer(0, 4))
	v.add_child(UI.label("Display and sound", 24, UI.TEXT, UI.display(600)))
	v.add_child(choice_row("Quality", ["Low", "Medium", "High"], int(game.setting("quality")), func(i): game.set_setting("quality", i)))
	# build 143: 60 draws the 3D a step smaller to hold every frame; 30 is the steady default
	v.add_child(choice_row("Frame rate", ["30 FPS", "60 FPS"], 1 if game.setting("fps60") else 0, func(i): game.set_setting("fps60", i == 1)))
	v.add_child(toggle_row(game, "Toon look", "toon", "Cel shading, outlines, colour grade and light trails" + (", from the next race" if in_race else "")))
	v.add_child(toggle_row(game, "Speed lines", "speed_lines", "Lines at the screen edges at high speed"))
	if in_race:
		v.add_child(UI.label("Shadows and effects follow Quality fully from the next race.", 12, UI.MUTED))
	v.add_child(toggle_row(game, "Show frame rate", "show_fps", "Frames per second in the corner during a race"))
	v.add_child(choice_row("Units", ["MPH", "KM/H"], 0 if game.setting("units") == "mph" else 1, func(i): game.set_setting("units", "mph" if i == 0 else "kmh")))
	v.add_child(slider_row("Engine volume", 0.0, 1.0, game.setting("engine"), func(x): game.set_setting("engine", x)))
	v.add_child(slider_row("Music volume", 0.0, 1.0, game.setting("music"), func(x): game.set_setting("music", x)))
	v.add_child(toggle_row(game, "Dee on the radio", "radio", "Short calls from Dee during a race: gaps, places, the last lap" + (", from the next race" if in_race else "")))
	if not in_race:
		v.add_child(songs_row(game))
	# vibration (update 110): off, or how strong the hits, kerbs and slides feel
	var hv: int = int(game.setting("haptics_level")) if game.setting("haptics") else 0
	v.add_child(choice_row("Vibration", ["Off", "Light", "Medium", "Strong"], hv, func(i):
		game.set_setting("haptics", i > 0)
		if i > 0:
			game.set_setting("haptics_level", i)
			Input.vibrate_handheld(60, [0.0, 0.4, 0.7, 1.0][i])))


## Favourite songs (build 47): tap a song to switch it on or off. The soundtrack only plays the
## ones left on, and the last one can't be switched off.
static func songs_row(game) -> Control:
	const MusicS = preload("res://scripts/music.gd")
	var box := UI.vbox(6)
	var top := UI.hbox(10)
	var l := UI.label("Songs", 16, UI.MUTED, UI.body(500))
	l.custom_minimum_size = Vector2(124, 0)
	top.add_child(l)
	var hint := UI.label("Tap a song to switch it off or on. Only the songs that are on play.", 13, UI.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(hint)
	box.add_child(top)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	var buttons := []
	var paint := func():
		var off: Array = game.setting("songs_off")
		for i in buttons.size():
			var on: bool = not MusicS.TRACKS[i][0] in off
			buttons[i].text = MusicS.TRACKS[i][1] if on else MusicS.TRACKS[i][1] + "  (off)"
			UI.paint(buttons[i], on, UI.CTA, 9, Vector4(10, 4, 10, 4), UI.CTA_TEXT, Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.1), UI.MUTED)
	for i in MusicS.TRACKS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 17)
		buttons.append(b)
		g.add_child(b)
		var sid: String = MusicS.TRACKS[i][0]
		b.pressed.connect(func():
			UI._click()
			var off: Array = (game.setting("songs_off") as Array).duplicate()
			if sid in off:
				off.erase(sid)
			elif off.size() < MusicS.TRACKS.size() - 1:
				off.append(sid)
			else:
				hint.text = "At least one song stays on."
				return
			game.save.settings.songs_off = off
			game.save_soon()
			if game.music and game.music.is_inside_tree():
				game.music.songs_changed()
			paint.call())
	paint.call()
	box.add_child(g)
	return box


static func choice_row(name: String, opts: Array, sel: int, cb: Callable) -> Control:
	var h := UI.hbox(12)
	var l := UI.label(name, 16, UI.MUTED, UI.body(500))
	l.custom_minimum_size = Vector2(124, 0)
	h.add_child(l)
	# one segmented control: a quiet track, the chosen option in barrier white
	var track := PanelContainer.new()
	track.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.06), Color(0, 0, 0, 0), 12, 0, Vector4(3, 3, 3, 3)))
	var seg := UI.hbox(2)
	track.add_child(seg)
	h.add_child(track)
	var buttons := []
	for i in opts.size():
		var b := Button.new()
		b.text = str(opts[i])
		b.custom_minimum_size = Vector2(maxf(50, 18 + str(opts[i]).length() * 10), 38)
		b.add_theme_font_size_override("font_size", 18)
		buttons.append(b)
		seg.add_child(b)
	var paint := func(k: int):
		for i in buttons.size():
			UI.paint(buttons[i], i == k, UI.CTA, 9, Vector4(12, 4, 12, 4), UI.CTA_TEXT)
	paint.call(sel)
	for i in buttons.size():
		var k := i
		buttons[i].pressed.connect(func():
			UI._click()
			cb.call(k)
			paint.call(k))
	return h


static func toggle_row(game, name: String, key: String, hint: String) -> Control:
	var h := UI.hbox(10)
	var vv := UI.vbox(0)
	vv.add_child(UI.label(name, 16, UI.TEXT, UI.body(500)))
	if hint != "":
		vv.add_child(UI.label(hint, 13, UI.MUTED))
	vv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(vv)
	h.add_child(UI.spacer(0, 0, true))
	var b := CheckButton.new()
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.button_pressed = bool(game.setting(key))
	b.toggled.connect(func(on):
		UI._click()
		game.set_setting(key, on))
	h.add_child(b)
	return h


static func slider_row(name: String, lo: float, hi: float, val: float, cb: Callable) -> Control:
	var h := UI.hbox(10)
	var l := UI.label(name, 16, UI.MUTED, UI.body(500))
	l.custom_minimum_size = Vector2(124, 0)
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 40.0
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(240, 32)
	s.value_changed.connect(cb)
	h.add_child(s)
	return h


static func button_row(name: String, hint: String, label: String, cb: Callable) -> Control:
	var h := UI.hbox(10)
	var vv := UI.vbox(0)
	vv.add_child(UI.label(name, 16, UI.TEXT, UI.body(500)))
	if hint != "":
		vv.add_child(UI.label(hint, 13, UI.MUTED))
	h.add_child(vv)
	h.add_child(UI.spacer(0, 0, true))
	h.add_child(UI.button(label, cb, false, 96, 42))
	return h
