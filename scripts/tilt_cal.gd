extends CanvasLayer
## Tilt calibration (update 54): hold the phone the way you drive and set straight, then turn it
## to where you want full lock. That sets Tilt sensitivity (and Invert tilt, if the phone reports
## the other way round), and a live wheel and bar let you try it before Done. Opened from
## Settings, in the menus or paused, when steering is set to Tilt.

signal closed

const UI = preload("res://scripts/ui.gd")
const BASE_LOCK := 24.0   # degrees of roll for full lock at sensitivity 1 (as hud.gd steers)

var game
var root: Control
var step := 0              # 0 set straight, 1 set full lock, 2 try it
var zero := 0.0
var shown := 0.0           # smoothed roll from straight, radians
var no_sensor_t := 0.0
var title_l: Label
var body_l: Label
var info_l: Label
var main_b: Button
var redo_b: Button
var wheel: Control
var bar: Control
var _measured := 0.0       # degrees turned for full lock at the last Set full lock


static func open(tree: SceneTree, g) -> Node:
	var e := new()
	e.game = g
	tree.root.add_child(e)
	return e


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.07, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)
	var row := UI.hbox(48)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 80
	row.offset_right = -80
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(row)
	# left: the wheel and the steering bar, both live
	var lv := UI.vbox(18)
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(lv)
	wheel = Control.new()
	wheel.custom_minimum_size = Vector2(300, 300)
	wheel.draw.connect(_draw_wheel)
	lv.add_child(wheel)
	bar = Control.new()
	bar.custom_minimum_size = Vector2(300, 34)
	bar.draw.connect(_draw_bar)
	lv.add_child(bar)
	# right: what to do now
	var rv := UI.vbox(14)
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.custom_minimum_size = Vector2(520, 0)
	row.add_child(rv)
	rv.add_child(UI.caps("Tilt steering", 14, UI.MUTED))
	title_l = UI.heading("", 40)
	rv.add_child(title_l)
	body_l = UI.label("", 18, UI.TEXT, UI.body(500))
	body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_l.custom_minimum_size = Vector2(500, 0)
	rv.add_child(body_l)
	info_l = UI.label("", 15, UI.MUTED, UI.body(500))
	info_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_l.custom_minimum_size = Vector2(500, 0)
	rv.add_child(info_l)
	var bh := UI.hbox(12)
	main_b = UI.button("", _main, true, 220)
	bh.add_child(main_b)
	redo_b = UI.button("Start over", func(): _set_step(0), false, 170)
	bh.add_child(redo_b)
	bh.add_child(UI.button("Cancel", _close, false, 140))
	rv.add_child(bh)
	_set_step(0)
	UI.fade_in(root, 0.2)
	if game.pad_mode:
		main_b.grab_focus.call_deferred()


func _set_step(s: int) -> void:
	step = s
	redo_b.visible = s > 0
	info_l.text = ""
	info_l.add_theme_color_override("font_color", UI.MUTED)
	match s:
		0:
			title_l.text = "Set straight ahead"
			body_l.text = "Hold the phone the way you hold it to drive, with the wheel pointing straight, then tap Set straight."
			main_b.text = "Set straight"
		1:
			title_l.text = "Set full lock"
			body_l.text = "Now turn the phone to the right like a steering wheel, as far as you want full lock to be, and tap Set full lock."
			main_b.text = "Set full lock"
		2:
			title_l.text = "Try it"
			body_l.text = "Turn the phone both ways. The wheel and the bar show what the car would get. Races still take straight ahead from how you hold the phone at the start lights."
			main_b.text = "Done"
			_show_saved()


func _main() -> void:
	match step:
		0:
			zero = _roll()
			shown = 0.0
			_set_step(1)
		1:
			var a := rad_to_deg(_roll() - zero)
			if absf(a) < 8.0:
				info_l.text = "Turn it a little further: full lock needs at least 8 degrees, or the car would twitch."
				info_l.add_theme_color_override("font_color", UI.BAD)
				return
			_measured = absf(a)
			game.set_setting("tilt_invert", a < 0.0)
			game.set_setting("steer_sens", clampf(snappedf(BASE_LOCK / absf(a), 0.0375), 0.5, 2.0))
			_set_step(2)
		2:
			_close()


func _show_saved() -> void:
	var sens: float = game.setting("steer_sens")
	var lock := BASE_LOCK / sens
	var txt := "Full lock at about %d degrees of tilt (sensitivity %.2f)." % [roundi(lock), sens]
	if bool(game.setting("tilt_invert")):
		txt += " Your phone reports tilt the other way round, so Invert tilt is now on."
	if _measured > lock + 1.0:
		txt += " You turned further than that, which is the widest the game allows."
	elif _measured > 0.0 and _measured < lock - 1.0:
		txt += " You turned less than that, which is the tightest the game allows."
	info_l.text = txt


func _close() -> void:
	closed.emit()
	queue_free()


## The phone's roll like a steering wheel, as the race reads it (see hud.gd steer_input).
func _roll() -> float:
	var fake := OS.get_environment("APEX_TILT_FAKE")
	if fake != "":   # test hook: the roll in degrees at each step, e.g. "0:28:12"
		var parts := fake.split(":")
		return deg_to_rad(float(parts[mini(step, parts.size() - 1)]))
	var g := Input.get_gravity()
	if g.length() < 0.5:
		g = Input.get_accelerometer()
	if g.length() < 0.5:
		return zero
	return asin(clampf(g.x / g.length(), -1.0, 1.0))


func _has_sensor() -> bool:
	if OS.get_environment("APEX_TILT_FAKE") != "":
		return true
	return Input.get_gravity().length() >= 0.5 or Input.get_accelerometer().length() >= 0.5


func _steer() -> float:
	# the same curve the race uses: a small dead zone, gentle round the middle
	var full := deg_to_rad(BASE_LOCK) / maxf(float(game.setting("steer_sens")), 0.2)
	var x := shown / full
	if absf(x) < 0.04:
		x = 0.0
	else:
		x = signf(x) * (absf(x) - 0.04) / 0.96
	if bool(game.setting("tilt_invert")):
		x = -x
	return clampf(signf(x) * pow(minf(absf(x), 1.0), 1.25), -1.0, 1.0)


func _process(delta: float) -> void:
	var r := _roll() - zero
	shown = lerpf(shown, r, minf(1.0, delta * 14.0))
	if not _has_sensor():
		no_sensor_t += delta
		if no_sensor_t > 1.0 and step < 2:
			info_l.text = "No motion sensor found on this device, so tilt steering can't work here. Buttons will."
			info_l.add_theme_color_override("font_color", UI.BAD)
	wheel.queue_redraw()
	bar.queue_redraw()


func _draw_wheel() -> void:
	var c := wheel.size * 0.5
	var rad := minf(c.x, c.y) - 12.0
	# before full lock is set, the wheel turns with the phone itself; after, with the steering
	var ang := shown if step < 2 else _steer() * deg_to_rad(90.0)
	wheel.draw_arc(c, rad, 0.0, TAU, 64, Color(1, 1, 1, 0.14), 18.0, true)
	var col := UI.ACCENT if step == 2 else UI.TEXT
	var spoke := func(a: float, w: float):
		var d := Vector2(sin(a + ang), -cos(a + ang))
		wheel.draw_line(c + d * 26.0, c + d * (rad - 6.0), col, w, true)
	spoke.call(PI * 0.5, 12.0)
	spoke.call(-PI * 0.5, 12.0)
	spoke.call(PI, 12.0)
	wheel.draw_circle(c, 30.0, Color(0.12, 0.13, 0.17))
	wheel.draw_arc(c, 30.0, 0.0, TAU, 32, col, 4.0, true)
	# the top mark, so straight ahead is easy to see
	var top := Vector2(sin(ang), -cos(ang))
	wheel.draw_line(c + top * (rad - 10.0), c + top * (rad + 10.0), UI.GOLD, 8.0, true)


func _draw_bar() -> void:
	var w := bar.size.x
	var h := bar.size.y
	bar.draw_rect(Rect2(0, h * 0.5 - 4.0, w, 8.0), Color(1, 1, 1, 0.12))
	bar.draw_rect(Rect2(w * 0.5 - 1.0, 4.0, 2.0, h - 8.0), Color(1, 1, 1, 0.35))
	if step < 2:
		return
	var s := _steer()
	var x := w * 0.5 + s * (w * 0.5 - 12.0)
	bar.draw_rect(Rect2(minf(x, w * 0.5), h * 0.5 - 4.0, absf(x - w * 0.5), 8.0), UI.ACCENT)
	bar.draw_circle(Vector2(x, h * 0.5), 11.0, UI.TEXT if absf(s) < 0.999 else UI.GOLD)
