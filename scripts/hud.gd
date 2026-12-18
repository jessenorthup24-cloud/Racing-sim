extends CanvasLayer
## Race HUD: position, lap, timing, speed and gear, minimap, start lights, messages, and the
## multi-touch driving controls (steer buttons, tilt or the steering wheel, throttle and brake pedals).

const UI = preload("res://scripts/ui.gd")
const Emblems := preload("res://scripts/emblems.gd")
const GameS = preload("res://scripts/game.gd")

signal pause_pressed
signal camera_pressed
signal look_back(down: bool)   # the look behind button held or let go (update 101)
signal reset_pressed
signal rewind_pressed
signal pit_pressed

var race
var car
var root: Control
var mirror_b: Button    # look behind while held (update 101; the rear view mirror before)
var pos_l: Label
var nem_l: Label
var pos_of: Label
var lap_l: Label
var lap_cap: Label
var time_l: Label
var best_l: Label
var delta_l: Label
var speed_l: Label
var unit_l: Label
var gear_l: Label
var rpm_bar: Control
var map: Control
var lights: Control
var tags: Control   # build 39: name and emblem over nearby rivals
var dial: Control   # build 38: the one needle speedometer at the bottom, also the launch gauge
var msg: Label
var msg_sub: Label
var dmg_l: Label
var assist_l: Label
var reset_b: Control
var rewind_b: Button
var pit_b: Button
var tyre_box: HBoxContainer
var tyre_l: Label
var tyre_bar: Control
var _pit_shown := ""
var _rw_left := -1
var _msg_t := 0.0
var _lights_on := 0
var _lights_green := false
var _tick := 0.0
var _dial_sig := []        # what the dial last drew (perf pass, build 164)
var _tags_drawn := false   # a name tag was drawn last frame

# touch
var pads := {}        # name -> Control
var drag := false     # drag runs: just the throttle (before the green) and a big Shift button
var touches := {}     # index -> pad name
var steer_l := false
var steer_r := false
var gas := false
var brake := false
var hand := false
var fps_l: Label
var _fps_t := 0.0
var tilt := false
var tilt_invert := false
## Horizon tilt (build 138): how much of the phone's own roll the camera takes back, so the road's
## horizon stays level with the real world while you steer by tilting. 0 off, 0.5 half, 1 full.
var horizon := 1.0
var _fake_roll := 0.0
var tilt_value := 0.0
var _tilt_zero := 0.0
var _tilt_f := 0.0
var _tilt_cal := false
var tilt_meter: Control
var _sensor_t := 0.0
var _btn_steer := 0.0
var gap_l: Label
var goal_l: Label
var _goal_col := Color(0, 0, 0, 0)
var top_left: Control      # position, lap and gaps
var timing: Control        # lap time, best and delta
var hints: Control   # how long the motion sensor has given nothing
var sens := 1.0
var manual := false
var paddles := false        # manual with paddles, the car accelerating by itself (build 154)
const SHIFT_AT := 0.86      # the share of the redline where the shift lights all flash
# the steering wheel (update 110, Jesse): turn it with a thumb, it springs back when let go
var wheel_mode := false
var wheel_sens := 1.0
var wheel_ang := 0.0       # radians, + clockwise (steers right)
var wheel_touch := -1      # the finger turning it
var _wheel_prev := 0.0     # that finger's last angle round the wheel's centre
const WHEEL_LOCK := 120.0  # degrees of turn for full lock at sensitivity 1


func setup(r, c) -> void:
	race = r
	car = c
	add_to_group("hud")
	var game := get_node("/root/Game")
	if OS.get_environment("APEX_CONTROLS") in ["buttons", "tilt", "wheel"]:
		game.save.settings.controls = OS.get_environment("APEX_CONTROLS")   # test hook
	_fake_roll = deg_to_rad(float(OS.get_environment("APEX_TILT_DEG"))) if OS.get_environment("APEX_TILT_DEG") != "" else 0.0
	_read_steer_settings(game)
	manual = not game.setting("auto_gears")
	paddles = paddle_mode(game) and not drag
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.theme()
	add_child(root)
	# rivals' name tags float over their cars as you close in (build 39, Jesse)
	tags = Control.new()
	tags.set_anchors_preset(Control.PRESET_FULL_RECT)
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tags.draw.connect(_draw_tags)
	root.add_child(tags)
	_build_top()
	_build_bottom()
	_build_pads()
	_build_center()
	game.pad_mode_changed.connect(func(on): set_touch_visible(not on))
	get_viewport().size_changed.connect(func(): reload_settings.call_deferred())
	fps_l = UI.label("", 14, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	fps_l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	fps_l.position = Vector2(-150, 92)
	fps_l.size = Vector2(300, 18)
	fps_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fps_l.visible = bool(game.setting("show_fps"))
	root.add_child(fps_l)


## After the pause menu's settings: steering mode, tilt, gears and the touch pads as now set.
func reload_settings() -> void:
	var game := get_node("/root/Game")
	_read_steer_settings(game)
	manual = not game.setting("auto_gears")
	paddles = paddle_mode(game) and not drag
	if fps_l:
		fps_l.visible = bool(game.setting("show_fps"))
	for n in pads:
		pads[n].queue_free()
	pads.clear()
	touches.clear()
	wheel_touch = -1
	wheel_ang = 0.0
	if tilt_meter:
		tilt_meter.queue_free()
		tilt_meter = null
	_build_pads()


func _read_steer_settings(game) -> void:
	tilt = game.setting("controls") == "tilt"
	wheel_mode = game.setting("controls") == "wheel"
	tilt_invert = bool(game.setting("tilt_invert"))
	horizon = [0.0, 0.5, 1.0][clampi(int(game.setting("tilt_horizon")), 0, 2)]
	sens = game.setting("steer_sens")
	wheel_sens = float(game.setting("wheel_sens"))


func _corner_panel() -> PanelContainer:
	var p := UI.panel(Vector4(16, 10, 16, 10), Color(0.05, 0.055, 0.07, 0.62), 14)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _build_top() -> void:
	# position + lap, top left
	var tl := _corner_panel()
	tl.position = Vector2(20, 16)
	root.add_child(tl)
	top_left = tl
	var h := UI.hbox(14)
	tl.add_child(h)
	var pv := UI.vbox(0)
	pv.add_child(UI.caps("Pos", 11))
	var ph := UI.hbox(2)
	pos_l = UI.label("1", 44, UI.TEXT, UI.display(700))
	pos_of = UI.label("/12", 20, UI.MUTED, UI.display(600))
	pos_of.size_flags_vertical = Control.SIZE_SHRINK_END
	ph.add_child(pos_l)
	ph.add_child(pos_of)
	pv.add_child(ph)
	h.add_child(pv)
	var sep := ColorRect.new()
	sep.color = UI.LINE
	sep.custom_minimum_size = Vector2(1, 44)
	h.add_child(sep)
	var lv := UI.vbox(0)
	lap_cap = UI.caps("Lap", 11)
	lv.add_child(lap_cap)
	lap_l = UI.label("1/3", 32, UI.TEXT, UI.display(600))
	lv.add_child(lap_l)
	h.add_child(lv)
	# gaps to the cars either side, under position and lap
	gap_l = UI.label("", 13, UI.MUTED, UI.body(500))
	gap_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tlv := UI.vbox(2)
	h.get_parent().remove_child(h)
	tlv.add_child(h)
	tlv.add_child(gap_l)
	# the event's goal and whether it is met right now (overtake, clean, duel, hot lap, round)
	goal_l = UI.label("", 13, UI.GOLD, UI.body(600))
	goal_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_l.visible = false
	tlv.add_child(goal_l)
	# your nemesis, when they're in the race (build 149): their place, the gap and the feud's score
	nem_l = UI.label("", 15, Color(1.0, 0.42, 0.36), UI.body(600))
	nem_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nem_l.visible = false
	tlv.add_child(nem_l)
	# tyre wear, only in long races: a label and a thin bar
	tyre_box = UI.hbox(8)
	tyre_l = UI.label("Tyres 100%", 13, UI.TEXT, UI.body(600))
	tyre_bar = Control.new()
	tyre_bar.custom_minimum_size = Vector2(64, 4)
	tyre_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tyre_bar.draw.connect(func():
		tyre_bar.draw_rect(Rect2(Vector2.ZERO, tyre_bar.size), Color(1, 1, 1, 0.12))
		var g: float = 1.0 - car.tyre_wear
		var col := UI.GOOD if g > 0.55 else (UI.GOLD if g > 0.3 else UI.BAD)
		tyre_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(tyre_bar.size.x * g, tyre_bar.size.y)), col))
	tyre_box.add_child(tyre_l)
	tyre_box.add_child(tyre_bar)
	tyre_box.visible = false
	tlv.add_child(tyre_box)
	tl.add_child(tlv)
	# timing, top centre
	var tc := _corner_panel()
	tc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc.position = Vector2(-120, 16)
	tc.custom_minimum_size = Vector2(240, 0)
	root.add_child(tc)
	timing = tc
	var tv := UI.vbox(0)
	time_l = UI.label("0:00.000", 30, UI.TEXT, UI.display(600), HORIZONTAL_ALIGNMENT_CENTER)
	tv.add_child(time_l)
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	best_l = UI.label("Best --:--.---", 13, UI.MUTED, UI.body(500))
	delta_l = UI.label("", 13, UI.GOOD, UI.body(600))
	bh.add_child(best_l)
	bh.add_child(delta_l)
	tv.add_child(bh)
	tc.add_child(tv)
	# minimap + buttons, top right
	map = Control.new()
	map.custom_minimum_size = Vector2(170, 170)
	map.size = Vector2(170, 170)
	map.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	map.position = Vector2(-190, 78)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map.draw.connect(_draw_map)
	root.add_child(map)
	var bar := UI.hbox(8)
	bar.anchor_left = 1.0
	bar.anchor_right = 1.0
	bar.offset_right = -20
	bar.offset_left = -20
	bar.offset_top = 16
	bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bar.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(bar)
	reset_b = _icon_button("reset", func(): pass)
	# heard as a touch in _input like the look-behind button: a GUI button only hears the first
	# finger, so with a thumb still on the gas a tap on reset never arrived (Jesse, Dec 13)
	reset_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(reset_b)
	pit_b = Button.new()
	pit_b.text = "Pit"
	pit_b.custom_minimum_size = Vector2(74, 50)
	pit_b.focus_mode = Control.FOCUS_NONE
	pit_b.add_theme_font_override("font", UI.display(700))
	pit_b.add_theme_font_size_override("font_size", 20)
	pit_b.pressed.connect(func(): pit_pressed.emit())
	pit_b.visible = false
	bar.add_child(pit_b)
	rewind_b = _icon_button("rewind", func(): rewind_pressed.emit()) as Button
	rewind_b.custom_minimum_size = Vector2(76, 50)
	rewind_b.visible = false
	bar.add_child(rewind_b)
	bar.add_child(_icon_button("cam", func(): camera_pressed.emit()))
	bar.add_child(_icon_button("pause", func(): pause_pressed.emit()))


func _icon_button(kind: String, cb: Callable) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(54, 50)
	b.add_theme_stylebox_override("normal", UI.sb(Color(0.05, 0.055, 0.07, 0.62), UI.LINE, 12))
	b.add_theme_stylebox_override("hover", UI.sb(Color(0.1, 0.11, 0.13, 0.8), UI.LINE, 12))
	b.add_theme_stylebox_override("pressed", UI.sb(UI.ACCENT.darkened(0.2), UI.ACCENT, 12))
	b.add_theme_stylebox_override("disabled", UI.sb(Color(0.05, 0.055, 0.07, 0.35), Color(1, 1, 1, 0.04), 12))
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.draw.connect(_draw_icon.bind(b, kind))
	return b


func _draw_icon(b: Control, kind: String) -> void:
	var c := b.size * 0.5
	var col := UI.TEXT
	match kind:
		"pause":
			b.draw_rect(Rect2(c + Vector2(-7, -9), Vector2(5, 18)), col)
			b.draw_rect(Rect2(c + Vector2(2, -9), Vector2(5, 18)), col)
		"mirror":
			# look behind: an arrow turning back on itself
			var on: bool = b.get_meta("on", false)
			var mc := UI.ACCENT if on else col
			b.draw_arc(c + Vector2(2, 0), 9, -PI * 0.5, PI * 0.5, 16, mc, 2.5, true)
			b.draw_line(c + Vector2(2, 9), c + Vector2(-12, 9), mc, 2.5, true)
			b.draw_colored_polygon(PackedVector2Array([c + Vector2(-15, 9), c + Vector2(-8, 3), c + Vector2(-8, 15)]), mc)
		"cam":
			b.draw_rect(Rect2(c + Vector2(-11, -6), Vector2(16, 13)), col, false, 2.0)
			b.draw_colored_polygon(PackedVector2Array([c + Vector2(6, -2), c + Vector2(12, -6), c + Vector2(12, 7), c + Vector2(6, 3)]), col)
		"rewind":
			var on := (b as Button).disabled == false
			var ic := col if on else Color(col, 0.35)
			var x0 := c.x - 24.0
			for k in 2:
				var x := x0 + k * 11.0
				b.draw_colored_polygon(PackedVector2Array([Vector2(x, c.y), Vector2(x + 12, c.y - 8), Vector2(x + 12, c.y + 8)]), ic)
			var f := UI.display(700)
			b.draw_string(f, Vector2(c.x + 8, c.y + 8), str(maxi(_rw_left, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ic)
		"reset":
			b.draw_arc(c, 9, -PI * 0.2, PI * 1.5, 24, col, 2.5, true)
			b.draw_colored_polygon(PackedVector2Array([c + Vector2(6, -11), c + Vector2(12, -4), c + Vector2(4, -3)]), col)


func _build_bottom() -> void:
	# the speedometer (build 38, Jesse: the needle dial where the speed readout was, the same dial
	# for the launch and the whole race). The labels below are kept, hidden, as the readout's text.
	var bc := Control.new()
	bc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc.position = Vector2(-130, -248)
	bc.size = Vector2(260, 244)
	bc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bc.draw.connect(_draw_speedo)
	root.add_child(bc)
	dial = bc
	# the look-behind button sits just left of the dial, where a thumb reaches it
	# (Jesse, Dec 12: up in the top bar it was too hard to get to)
	mirror_b = _icon_button("mirror", func(): pass) as Button
	mirror_b.position = Vector2(-22, 115)
	# read as a touch in _input like the pedals (update 101): a GUI button only hears the first
	# finger on the screen, so with a thumb on the gas a tap on it never arrived (Jesse: the
	# mirror wouldn't go away)
	mirror_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bc.add_child(mirror_b)
	speed_l = UI.label("0", 64, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	gear_l = UI.label("N", 40, UI.ACCENT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	unit_l = UI.label("MPH", 12, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	rpm_bar = Control.new()
	for n in [speed_l, gear_l, unit_l, rpm_bar]:
		n.visible = false
		bc.add_child(n)
	dmg_l = UI.label("", 12, UI.BAD, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	dmg_l.position = Vector2(20, 16)
	dmg_l.size = Vector2(220, 16)
	bc.add_child(dmg_l)
	assist_l = UI.label("", 11, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	assist_l.position = Vector2(20, 34)
	assist_l.size = Vector2(220, 14)
	bc.add_child(assist_l)


func _pad(name: String, rect: Rect2) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = rect.position
	c.size = rect.size
	c.set_meta("pressed", false)
	c.draw.connect(func(): draw_pad(c, name, c.get_meta("pressed", false)))
	root.add_child(c)
	pads[name] = c
	return c


## The default spot of each touch button, measured from the screen corner it sits in (x < 0:
## from the right edge), before Touch size and Left-handed.
const PAD_DEFAULTS := {
	"left": [Rect2(24, -214, 150, 190), false],
	"right": [Rect2(186, -214, 150, 190), false],
	"brake": [Rect2(-346, -200, 140, 176), true],
	"gas": [Rect2(-194, -250, 170, 226), true],
	"hand": [Rect2(-346, -318, 128, 104), true],
	"up": [Rect2(-112, -330, 88, 66), true],
	"down": [Rect2(-206, -330, 88, 66), true],
	"shift": [Rect2(24, -250, 230, 226), false],
	# drag runs (build 36): one big button on the right, Throttle to rev, then Shift after the green
	"drag": [Rect2(-254, -250, 230, 226), true],
	# nitrous (build 82): above the steering arrows, a tap opens the bottle
	"nos": [Rect2(24, -336, 150, 104), false],
	# the steering wheel (update 110): bottom left, where the arrows sit; nitrous moves beside it
	"wheel": [Rect2(20, -290, 270, 270), false],
	# manual with paddles (build 154): tall paddles at the screen's edges, at thumb height, + right
	# and − left as behind a wheel
	"pup": [Rect2(-130, -478, 106, 136), true],
	"pdown": [Rect2(24, -478, 106, 136), false],
}

## Where the brake and handbrake go with paddles: the brake takes the throttle's big spot.
const PADDLE_SPOTS := {"brake": Rect2(-194, -250, 170, 226), "hand": Rect2(-372, -214, 160, 190)}

const PAD_NAMES := {"left": "Steer left", "right": "Steer right", "brake": "Brake", "gas": "Throttle", "hand": "Handbrake", "up": "Shift up", "down": "Shift down", "shift": "Shift", "nos": "Nitrous", "wheel": "Steering wheel", "pup": "Shift up paddle", "pdown": "Shift down paddle"}


## Which buttons show: the steering arrows or the wheel (none with tilt), the shift buttons with
## manual gears.
static func pads_in_use(game) -> Array:
	var out := []
	if game.setting("controls") == "wheel":
		out.append("wheel")
	elif game.setting("controls") != "tilt":
		out += ["left", "right"]
	if paddle_mode(game):
		# it drives itself: no throttle pedal, the paddles change gear
		out += ["brake", "hand", "pup", "pdown"]
	else:
		out += ["brake", "gas", "hand"]
		if not game.setting("auto_gears"):
			out += ["up", "down"]
	out.append("nos")
	return out


## A button's default size before Touch size: the brake and handbrake are bigger with paddles.
static func pad_size(game, n: String) -> Vector2:
	if paddle_mode(game) and PADDLE_SPOTS.has(n):
		return (PADDLE_SPOTS[n] as Rect2).size
	return (PAD_DEFAULTS[n][0] as Rect2).size


## Manual gears with paddles and the car accelerating by itself (build 154, Jesse).
static func paddle_mode(game) -> bool:
	return not game.setting("auto_gears") and bool(game.setting("paddles"))


## Where each button goes on a screen of size `vs` (top-left rects): the default spot, scaled by
## Touch size and swapped by Left-handed, unless the button layout editor has moved it
## (settings.touch_layout: centre as a share of the screen and a size factor).
static func pad_rects(game, vs: Vector2, names: Array, use_layout := true) -> Dictionary:
	var k: float = [0.86, 1.0, 1.16][int(game.setting("touch_size"))]
	var lh: bool = game.setting("left_handed") or OS.get_environment("APEX_LH") != ""
	var lay: Dictionary = game.setting("touch_layout") if use_layout else {}
	var out := {}
	for n in names:
		var d: Rect2 = PAD_DEFAULTS[n][0]
		var right: bool = PAD_DEFAULTS[n][1]
		if paddle_mode(game) and PADDLE_SPOTS.has(n) and not "gas" in names:
			d = PADDLE_SPOTS[n]
		if lh and n in ["left", "right"]:
			# mirrored, the arrows keep their order: left arrow on the left of the pair
			d.position.x = 186 if n == "left" else 24
		if n == "nos" and "wheel" in names:
			# with the wheel, nitrous sits low beside it, in reach of the same thumb
			d.position = Vector2(304, -128)
		var rr := Rect2(d.position * k, d.size * k)
		if lh and not n in ["pup", "pdown"]:   # the paddles stay + right, − left
			right = not right
			rr.position.x = -(rr.position.x + rr.size.x)
		var pos := Vector2(vs.x + rr.position.x if right else rr.position.x, vs.y + rr.position.y)
		var r := Rect2(pos, rr.size)
		if lay.has(n):
			var e: Dictionary = lay[n]
			var sz: Vector2 = d.size * k * float(e.s)
			r = Rect2(Vector2(float(e.x) * vs.x, float(e.y) * vs.y) - sz * 0.5, sz)
		out[n] = r
	return out


func _build_pads() -> void:
	var game := get_node("/root/Game")
	var lh: bool = game.setting("left_handed") or OS.get_environment("APEX_LH") != ""
	if tilt:
		tilt_meter = Control.new()
		tilt_meter.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT if lh else Control.PRESET_BOTTOM_LEFT)
		tilt_meter.position = Vector2(-328, -120) if lh else Vector2(28, -120)
		tilt_meter.size = Vector2(300, 90)
		tilt_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tilt_meter.draw.connect(_draw_tilt)
		root.add_child(tilt_meter)
	var vs := get_viewport().get_visible_rect().size
	if drag:
		# one button: the throttle before the green, the Shift button after it (Jesse, build 36)
		_pad("gas", pad_rects(game, vs, ["drag"], false).drag)
		_pad("nos", pad_rects(game, vs, ["nos"]).nos)
	else:
		var names := pads_in_use(game)
		if race and not race.nitrous:
			names.erase("nos")
		var rects := pad_rects(game, vs, names)
		for n in rects:
			_pad(n, rects[n])
	var op: float = game.setting("touch_opacity")
	for n in pads:
		pads[n].modulate.a = op
	if tilt_meter:
		tilt_meter.modulate.a = op
	set_touch_visible(not game.pad_mode)


func visible_all(on: bool) -> void:
	if root:
		root.visible = on


## Hidden while a controller drives; back as soon as the screen is touched.
func set_touch_visible(on: bool) -> void:
	for n in pads:
		# the nitrous button stays: it shows the bottle filling (fired from the pad with D-pad up)
		pads[n].visible = on or n == "nos"
	if tilt_meter:
		tilt_meter.visible = on


static func draw_pad(c: Control, name: String, pressed: bool) -> void:
	if name == "gas" and c.get_meta("as_shift", false):
		name = "shift"
	if name == "wheel":
		draw_wheel(c, float(c.get_meta("ang", 0.0)), pressed)
		return
	var r := Rect2(Vector2.ZERO, c.size)
	var bg := Color(1, 1, 1, 0.16) if pressed else Color(0.04, 0.045, 0.06, 0.38)
	var border := UI.ACCENT if pressed and name in ["gas"] else (Color(1, 1, 1, 0.5) if pressed else Color(1, 1, 1, 0.22))
	var sbx := UI.sb(bg, border, 22, 2)
	c.draw_style_box(sbx, r)
	var m := c.size * 0.5
	var col := Color(1, 1, 1, 0.92 if pressed else 0.72)
	match name:
		"left":
			c.draw_colored_polygon(PackedVector2Array([m + Vector2(-22, 0), m + Vector2(14, -26), m + Vector2(14, 26)]), col)
		"right":
			c.draw_colored_polygon(PackedVector2Array([m + Vector2(22, 0), m + Vector2(-14, -26), m + Vector2(-14, 26)]), col)
		"gas":
			for k in 5:
				c.draw_rect(Rect2(m + Vector2(-30, -60 + k * 26), Vector2(60, 12)), col if k < 4 else Color(col, 0.4))
			c.draw_string(UI.display(700), Vector2(0, c.size.y - 18), "THROTTLE", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 15, col)
		"brake":
			c.draw_rect(Rect2(m + Vector2(-34, -34), Vector2(68, 44)), col, false, 3.0)
			c.draw_line(m + Vector2(-24, -12), m + Vector2(24, -12), col, 3.0)
			c.draw_string(UI.display(700), Vector2(0, c.size.y - 18), "BRAKE", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 15, col)
		"shift":
			# lights up green while the revs are in the shift band
			var hot: bool = c.get_meta("hot", false)
			if hot:
				c.draw_style_box(UI.sb(Color(UI.GOOD, 0.3), UI.GOOD, 22, 3), r)
			var sc := Color(UI.GOOD, 1.0) if hot else col
			c.draw_string(UI.display(700), Vector2(0, c.size.y * 0.5 + 6), "SHIFT", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 34, sc)
			c.draw_string(UI.body(600), Vector2(0, c.size.y - 22), "in the green", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 14, Color(sc, 0.7))
		"nos":
			# nitrous: the bottles ready as a pip, and the burn left as a bar while it runs
			# update 83: while the bottle refills, a bar fills along the bottom; "used" once both are gone
			var st: Array = c.get_meta("nos", [1, 0.0, -1.0])
			var ready: bool = int(st[0]) > 0
			var burn: float = float(st[1])
			var charge: float = float(st[2]) if st.size() > 2 else -1.0
			var nc := Color(0.45, 0.7, 1.0)
			if burn > 0.0:
				c.draw_style_box(UI.sb(Color(nc, 0.22), nc, 22, 2), r)
				c.draw_rect(Rect2(Vector2(14, c.size.y - 14), Vector2((c.size.x - 28) * burn, 5)), nc)
			elif not ready and charge >= 0.0:
				c.draw_rect(Rect2(Vector2(14, c.size.y - 14), Vector2(c.size.x - 28, 5)), Color(1, 1, 1, 0.12))
				c.draw_rect(Rect2(Vector2(14, c.size.y - 14), Vector2((c.size.x - 28) * charge, 5)), Color(nc, 0.7))
			var tc := Color(nc, 1.0) if (ready or burn > 0.0) else Color(1, 1, 1, 0.3)
			var sub := "NITROUS" if ready or burn > 0.0 else ("filling" if charge >= 0.0 else "used")
			c.draw_string(UI.display(700), Vector2(0, c.size.y * 0.5 + 4), "N2O", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 30, tc)
			c.draw_string(UI.body(600), Vector2(0, c.size.y - 22), sub, HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 13, Color(tc, 0.8))
		"pup", "pdown":
			# a paddle: + glows green when it's time to change up, − amber when the revs are too low
			var up := name == "pup"
			var hot: bool = c.get_meta("hot", false)
			var hc: Color = UI.GOOD if up else UI.GOLD
			if hot:
				c.draw_style_box(UI.sb(Color(hc, 0.32), hc, 22, 3), r)
			var pc := Color(hc, 1.0) if hot else col
			# the sign drawn as bars, so it's big and crisp at any size
			var ctr := Vector2(c.size.x * 0.5, c.size.y * 0.47)
			var arm := minf(c.size.x, c.size.y) * 0.2
			c.draw_line(ctr - Vector2(arm, 0), ctr + Vector2(arm, 0), pc, 7.0, true)
			if up:
				c.draw_line(ctr - Vector2(0, arm), ctr + Vector2(0, arm), pc, 7.0, true)
			c.draw_string(UI.display(700), Vector2(0, c.size.y - 16), "SHIFT UP" if up else "DOWN", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 14, Color(pc, 0.85))
			var gtxt: String = str(c.get_meta("gear", ""))
			if gtxt != "":
				c.draw_string(UI.display(700), Vector2(0, 30), gtxt, HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 16, Color(1, 1, 1, 0.45))
		"up":
			c.draw_string(UI.display(700), Vector2(0, c.size.y * 0.5 + 10), "+", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 30, col)
		"down":
			c.draw_string(UI.display(700), Vector2(0, c.size.y * 0.5 + 10), "−", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 30, col)
		"hand":
			# the dashboard handbrake sign: a P in a ring, with a bracket either side
			var cc := m + Vector2(0, -10)
			c.draw_arc(cc, 21.0, 0.0, TAU, 40, col, 3.0, true)
			c.draw_arc(cc, 30.0, deg_to_rad(130), deg_to_rad(230), 12, col, 3.0, true)
			c.draw_arc(cc, 30.0, deg_to_rad(-50), deg_to_rad(50), 12, col, 3.0, true)
			c.draw_string(UI.display(700), cc + Vector2(-30, 9), "P", HORIZONTAL_ALIGNMENT_CENTER, 60, 26, col)
			c.draw_string(UI.display(700), Vector2(0, c.size.y - 12), "HANDBRAKE", HORIZONTAL_ALIGNMENT_CENTER, c.size.x, 14, col)


## The on-screen steering wheel (update 110): a round rim with a grip on each side, three spokes,
## a hub and a stripe at twelve o'clock, all turned by `ang`. Behind it a faint track shows how far
## it is from straight ahead.
static func draw_wheel(c: Control, ang: float, pressed: bool) -> void:
	var m := c.size * 0.5
	var r := minf(c.size.x, c.size.y) * 0.5 - 4.0
	var col := Color(1, 1, 1, 0.92 if pressed else 0.74)
	var dark := Color(0.04, 0.045, 0.06, 0.42 if pressed else 0.34)
	c.draw_circle(m, r, dark)
	c.draw_arc(m, r, 0.0, TAU, 72, Color(1, 1, 1, 0.5 if pressed else 0.2), 2.0, true)
	# how far it's turned: an accent arc from twelve o'clock along the outer edge
	if absf(ang) > 0.02:
		var top := -PI * 0.5
		c.draw_arc(m, r - 3.0, top, top + ang, 32, Color(UI.ACCENT, 0.85), 4.0, true)
	c.draw_set_transform(m, ang, Vector2.ONE)
	var rr := r - 20.0
	var rim_w := clampf(r * 0.13, 12.0, 20.0)
	c.draw_arc(Vector2.ZERO, rr, 0.0, TAU, 72, col, rim_w, true)
	# thicker grips at quarter to three, where the thumbs go
	for side in [0.0, PI]:
		c.draw_arc(Vector2.ZERO, rr, side - 0.42, side + 0.42, 16, Color(col, minf(col.a + 0.08, 1.0)), rim_w + 6.0, true)
	# the stripe at twelve o'clock shows which way is straight ahead
	c.draw_arc(Vector2.ZERO, rr, -PI * 0.5 - 0.11, -PI * 0.5 + 0.11, 8, UI.ACCENT, rim_w + 2.0, true)
	# three spokes and a hub
	var hub := rr * 0.3
	var sw := clampf(r * 0.1, 9.0, 16.0)
	for a in [0.0, PI, PI * 0.5]:
		var d := Vector2(cos(a), sin(a))
		c.draw_line(d * hub * 0.8, d * (rr - rim_w * 0.4), col, sw, true)
	c.draw_circle(Vector2.ZERO, hub, Color(0.07, 0.075, 0.09, 0.95))
	c.draw_arc(Vector2.ZERO, hub, 0.0, TAU, 40, col, 3.0, true)
	c.draw_circle(Vector2.ZERO, hub * 0.32, Color(UI.ACCENT, 0.9))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tilt() -> void:
	var c := tilt_meter
	var w := c.size.x
	var y := 54.0
	c.draw_style_box(UI.sb(Color(0.04, 0.045, 0.06, 0.38), Color(1, 1, 1, 0.18), 18, 1), Rect2(Vector2.ZERO, c.size))
	var no_sensor := _sensor_t > 1.5
	c.draw_string(UI.body(600), Vector2(0, 26), "NO MOTION SENSOR" if no_sensor else "TILT", HORIZONTAL_ALIGNMENT_CENTER, w, 12, UI.BAD if no_sensor else UI.MUTED)
	c.draw_line(Vector2(24, y), Vector2(w - 24, y), Color(1, 1, 1, 0.2), 4.0, true)
	c.draw_line(Vector2(w * 0.5, y - 10), Vector2(w * 0.5, y + 10), Color(1, 1, 1, 0.35), 2.0, true)
	var x := w * 0.5 + tilt_value * (w * 0.5 - 24.0)
	c.draw_line(Vector2(w * 0.5, y), Vector2(x, y), UI.ACCENT, 4.0, true)
	c.draw_circle(Vector2(x, y), 9.0, UI.TEXT)


func _build_center() -> void:
	lights = Control.new()
	lights.set_anchors_preset(Control.PRESET_CENTER_TOP)
	lights.position = Vector2(-150, 96)
	lights.size = Vector2(300, 60)
	lights.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lights.draw.connect(func():
		if _lights_on <= 0 and not _lights_green:
			return
		lights.draw_style_box(UI.sb(Color(0.03, 0.03, 0.04, 0.85), UI.LINE, 16), Rect2(Vector2.ZERO, lights.size))
		for k in 5:
			var cc := Vector2(30 + k * 60, 30)
			var col := Color(0.18, 0.05, 0.05)
			if _lights_green:
				col = UI.GOOD
			elif k < _lights_on:
				col = Color(1.0, 0.12, 0.08)
			lights.draw_circle(cc, 18, col)
			if k < _lights_on or _lights_green:
				lights.draw_circle(cc, 24, Color(col, 0.18)))
	root.add_child(lights)
	msg = UI.label("", 54, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	msg.set_anchors_preset(Control.PRESET_CENTER)
	msg.position = Vector2(-400, -150)
	msg.size = Vector2(800, 70)
	root.add_child(msg)
	msg_sub = UI.label("", 18, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	msg_sub.set_anchors_preset(Control.PRESET_CENTER)
	msg_sub.position = Vector2(-400, -86)
	msg_sub.size = Vector2(800, 30)
	# polish pass 3: the grey line under a banner was lost over bright sky and paintwork
	msg_sub.add_theme_color_override("font_color", Color(0.92, 0.93, 0.95))
	msg_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	msg_sub.add_theme_constant_override("outline_size", 5)
	root.add_child(msg_sub)


## Full-width "YOU WIN!" banner for a first place (build 38). It pops in over the road with the
## fireworks and fades out before the results come up.
func show_win(sub := "") -> void:
	_msg_t = 0.0
	msg.modulate.a = 0.0
	msg_sub.modulate.a = 0.0
	var w := Control.new()
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(w)
	var big := UI.label("YOU WIN!", 112, UI.GOLD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	big.add_theme_color_override("font_outline_color", Color(0.25, 0.12, 0.0))
	big.add_theme_constant_override("outline_size", 14)
	big.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	big.add_theme_constant_override("shadow_offset_y", 6)
	big.set_anchors_preset(Control.PRESET_CENTER)
	big.position = Vector2(-500, -186)
	big.size = Vector2(1000, 130)
	big.pivot_offset = big.size * 0.5
	w.add_child(big)
	var sl := UI.label(sub, 22, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	sl.set_anchors_preset(Control.PRESET_CENTER)
	sl.position = Vector2(-400, -60)
	sl.size = Vector2(800, 32)
	w.add_child(sl)
	w.modulate.a = 0.0
	big.scale = Vector2.ONE * 0.3
	var tw := w.create_tween()
	tw.tween_property(w, "modulate:a", 1.0, 0.12)
	tw.parallel().tween_property(big, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(big, "scale", Vector2.ONE * 1.05, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(big, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(big, "scale", Vector2.ONE * 1.05, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(big, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(0.9)
	tw.tween_property(w, "modulate:a", 0.0, 0.4)
	tw.tween_callback(w.queue_free)


const TAG_NEAR := 18.0
const TAG_FAR := 46.0

## Each rival within reach gets a tag over the roof: emblem and name, fading in as you close in.
func _draw_tags() -> void:
	# drag races show the rival's tag too (Jesse, Dec 12)
	if race.phase in ["replay", "intro"] or race.results_ui != null or not root.visible:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var font: Font = UI.display(600)
	var game := get_node("/root/Game")
	var mine: String = game.driver_emblem()
	var cp := cam.global_position
	for c in race.cars:
		if c == car or not c.is_inside_tree() or not c.visible:
			continue
		var p: Vector3 = c.global_position + Vector3.UP * 1.75
		var d := cp.distance_to(p)
		if d > TAG_FAR or d < 2.5 or cam.is_position_behind(p):
			continue
		var a := clampf((TAG_FAR - d) / (TAG_FAR - TAG_NEAR), 0.0, 1.0)
		a = a * a * (3.0 - 2.0 * a)
		if a <= 0.02:
			continue
		var sp := cam.unproject_position(p)
		if not c.has_meta("emblem"):
			c.set_meta("emblem", Emblems.for_name(str(c.driver_name), mine))
		# compact and see-through (Jesse, Dec 12: they took up a lot of the screen)
		var k := clampf(30.0 / d, 0.75, 1.0)
		var es := 26.0 * k
		var fs := int(round(13.0 * k))
		var nm := str(c.driver_name)
		var tw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var w := es + 5.0 + tw + 9.0
		var h := es + 2.0
		var r := Rect2(sp.x - w * 0.5, sp.y - h, w, h)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.045, 0.06, 0.36 * a)
		sb.set_corner_radius_all(int(h * 0.5))
		# grudges (update 104): your nemesis wears a red tag and a NEMESIS label; a driver with a
		# grudge against you gets an amber edge
		var nem: bool = c.has_meta("nemesis")
		if nem:
			sb.bg_color = Color(0.55, 0.07, 0.04, 0.8 * a)
		elif float(c.get_meta("grudge", 0.0)) >= 0.3:
			sb.border_color = Color(UI.GOLD, 0.7 * a)
			sb.set_border_width_all(2)
		tags.draw_style_box(sb, r)
		if nem:
			# a solid red pill above the name, white letters, so it reads against any background
			var ls := int(round(10.0 * k))
			var lw := font.get_string_size("NEMESIS", HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
			var lh := ls + 5.0
			var lr := Rect2(sp.x - lw * 0.5 - 6.0, r.position.y - lh - 3.0, lw + 12.0, lh)
			var lb := StyleBoxFlat.new()
			lb.bg_color = Color(0.78, 0.1, 0.06, 0.92 * a)
			lb.set_corner_radius_all(int(lh * 0.5))
			tags.draw_style_box(lb, lr)
			tags.draw_string(font, Vector2(lr.position.x + 6.0, lr.position.y + lh * 0.5 + ls * 0.36), "NEMESIS", HORIZONTAL_ALIGNMENT_LEFT, -1, ls, Color(1, 1, 1, a))
		tags.draw_texture_rect(Emblems.tex(str(c.get_meta("emblem"))), Rect2(r.position + Vector2(1, 1), Vector2(es, es)), false, Color(1, 1, 1, 0.8 * a))
		tags.draw_string(font, Vector2(r.position.x + es + 5.0, r.position.y + h * 0.5 + fs * 0.36), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.85 * a))


## Flash the position number green or red when a place is won or lost.
func position_changed(gained: bool) -> void:
	pos_l.add_theme_color_override("font_color", UI.GOOD if gained else UI.BAD)
	pos_l.pivot_offset = pos_l.size * 0.5
	pos_l.scale = Vector2.ONE * 1.25
	var tw := pos_l.create_tween()
	tw.tween_property(pos_l, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.8)
	tw.tween_callback(func(): pos_l.add_theme_color_override("font_color", UI.TEXT))


## First races: how the controls work, shown on the grid and gone soon after the start.
func show_hints() -> void:
	hints = UI.panel(Vector4(22, 16, 22, 16), Color(0.04, 0.045, 0.06, 0.82), 16)
	hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints.set_anchors_preset(Control.PRESET_CENTER)
	hints.position = Vector2(-250, 10)
	hints.custom_minimum_size = Vector2(500, 0)
	var v := UI.vbox(6)
	v.add_child(UI.caps("How to drive", 12, UI.ACCENT))
	var steer_hint := "Hold ◀ ▶ to steer: a tap is a small correction"
	if tilt:
		steer_hint = "Tilt the phone like a wheel to steer"
	elif wheel_mode:
		steer_hint = "Turn the wheel with your thumb to steer: it straightens when you let go"
	var lines := [steer_hint,
		("You start in N: at the green tap + into first, quick for a perfect launch  ·  it accelerates by itself, hold BRAKE to slow  ·  + right, − left, in the green  ·  stop, then − for reverse" if paddles else "Right pedal: throttle  ·  left pedal: brake" + ("  ·  + and − change gear" if manual else "")),
		"Swipe the middle of the screen to look around the car",
		"Camera button changes the view  ·  the line on the road turns red where you should brake"]
	for l in lines:
		var lb := UI.label("•  " + l, 15, UI.TEXT, UI.body(500))
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD
		lb.custom_minimum_size = Vector2(456, 0)
		v.add_child(lb)
	hints.add_child(v)
	root.add_child(hints)


func hide_hints() -> void:
	if hints and is_instance_valid(hints):
		var h := hints
		hints = null
		var tw := h.create_tween()
		tw.tween_property(h, "modulate:a", 0.0, 0.6)
		tw.tween_callback(h.queue_free)


func _draw_speedo() -> void:
	if car == null:
		return
	# in the cockpit (update 106) the car's own dials show the revs, speed and gear, so the
	# screen's dial stays out of the way once the race is on (the launch gauge still shows)
	if not car.prestart and race != null and race.cam != null and race.cam.has_method("in_cockpit") and race.cam.in_cockpit():
		return
	var g := dial
	var c := Vector2(g.size.x * 0.5, 140.0)
	var r := 82.0
	var red: float = car.spec.redline
	var x := clampf(car.rpm_needle / red, 0.0, 1.0)
	var zones := []
	var hot := false
	var f := UI.display(700)
	var fb := UI.body(600)
	if car.prestart:
		# before the green: the launch zone on the same dial, and what to do above it
		var z: Vector2 = car.launch_zone()
		hot = x >= z.x and x <= z.y
		zones.append([z.x, z.y, Color(UI.GOOD, 0.95 if hot else 0.6)])
		var txt := "Hold it there" if hot else "Hold the needle in the green"
		var tw := fb.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		g.draw_style_box(UI.sb(Color(0.03, 0.03, 0.04, 0.85), UI.LINE, 10), Rect2(c.x - tw * 0.5 - 14.0, 6.0, tw + 28.0, 26.0))
		g.draw_string(fb, Vector2(c.x - tw * 0.5, 24.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.GOOD if hot else UI.TEXT)
	# manual gears (update 42): an amber band before the red tells you when to change up, and
	# the gear badge flashes while the needle is in it
	var shift_now := false
	var lights_on: bool = not car.prestart and manual and not car.spec.electric and car.gear > 0 and car.gear < car.spec.gears.size()
	if lights_on:
		shift_now = x >= SHIFT_AT
		zones.append([SHIFT_AT, 0.955, Color(UI.GOOD, 0.95 if shift_now else 0.45)])
	draw_dial(g, c, r, x, red, zones, hot)
	if lights_on:
		# build 154: shift lights over the dial, filling green as the revs climb to the shift point,
		# then all of them flash
		var n := 7
		var from := 0.6
		var lit := clampf((x - from) / (SHIFT_AT - from), 0.0, 1.0) * n
		var blink := shift_now and fmod(Time.get_ticks_msec() / 1000.0, 0.2) < 0.12
		var w := 15.0
		var gap := 7.0
		var x0 := c.x - (n * w + (n - 1) * gap) * 0.5
		var ly := c.y - r - 30.0
		g.draw_style_box(UI.sb(Color(0.03, 0.03, 0.04, 0.85), UI.LINE, 10), Rect2(x0 - 10.0, ly - 9.0, n * w + (n - 1) * gap + 20.0, 18.0))
		for i in n:
			var on := float(i) < lit
			var lc: Color = UI.GOOD if not shift_now else (UI.GOOD if blink else Color(UI.GOOD, 0.35))
			g.draw_circle(Vector2(x0 + i * (w + gap) + w * 0.5, ly), 5.5, lc if on else Color(1, 1, 1, 0.1))
	# the number in the gap at the bottom of the dial: revs on the line, then the speed
	var big := ("%d" % int(round(car.rpm / 10.0) * 10.0)) if car.prestart else speed_l.text
	var unit := "RPM" if car.prestart else unit_l.text
	var bs := f.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
	g.draw_string(f, Vector2(c.x - bs * 0.5, c.y + 56.0), big, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UI.GOOD if hot else UI.TEXT)
	var us := fb.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	g.draw_string(fb, Vector2(c.x - us * 0.5, c.y + 70.0), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UI.MUTED)
	# the gear in a badge on the dial's lower right
	var gc := c + Vector2(r * 0.86, r * 0.86)
	var flash := shift_now and fmod(Time.get_ticks_msec() / 1000.0, 0.24) < 0.14
	g.draw_circle(gc, 21.0, UI.GOOD if flash else Color(0.03, 0.03, 0.04, 0.92))
	g.draw_arc(gc, 21.0, 0.0, TAU, 32, UI.GOOD if shift_now else Color(UI.ACCENT, 0.9), 2.0, true)
	var gt := gear_l.text
	var gs := f.get_string_size(gt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	g.draw_string(f, gc + Vector2(-gs * 0.5, 9.0), gt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.05, 0.05, 0.06) if flash else (UI.GOOD if shift_now else UI.ACCENT))


## A round tachometer (build 33/34): 270 degrees from 0 to the redline, ticks every 1000 rpm,
## coloured zones given as [from, to, colour] shares of the redline, the red line at 92%,
## and a needle at frac. Shared by the start gauge and the drag shift meter.
static func draw_dial(g: Control, c: Vector2, r: float, frac: float, red: float, zones: Array, hot: bool) -> void:
	var a0 := deg_to_rad(135.0)
	var sweep := deg_to_rad(270.0)
	g.draw_circle(c, r + 6.0, Color(0.03, 0.03, 0.04, 0.88))
	g.draw_arc(c, r + 6.0, 0.0, TAU, 64, UI.LINE, 2.0, true)
	var band := 10.0
	var rb := r - 8.0
	g.draw_arc(c, rb, a0, a0 + sweep, 48, Color(1, 1, 1, 0.08), band)
	for z in zones:
		g.draw_arc(c, rb, a0 + sweep * float(z[0]), a0 + sweep * float(z[1]), 16, z[2], band)
	g.draw_arc(c, rb, a0 + sweep * 0.96, a0 + sweep, 8, Color(UI.BAD, 0.75), band)
	var f := UI.display(700)
	var k := 0
	while k * 1000.0 <= red + 1.0:
		var t := k * 1000.0 / red
		var ang := a0 + sweep * t
		var d := Vector2(cos(ang), sin(ang))
		g.draw_line(c + d * (rb - band * 0.5 - 2.0), c + d * (rb - band * 0.5 - 12.0), Color(1, 1, 1, 0.8), 2.0, true)
		var lab := str(k)
		var ls := f.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		var lp := c + d * (rb - 30.0)
		g.draw_string(f, lp + Vector2(-ls.x * 0.5, 6.0), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.75))
		if k * 1000.0 + 500.0 < red:
			var ah := a0 + sweep * (k * 1000.0 + 500.0) / red
			var dh := Vector2(cos(ah), sin(ah))
			g.draw_line(c + dh * (rb - band * 0.5 - 2.0), c + dh * (rb - band * 0.5 - 7.0), Color(1, 1, 1, 0.4), 1.5, true)
		k += 1
	var na := a0 + sweep * clampf(frac, 0.0, 1.0)
	var nd := Vector2(cos(na), sin(na))
	var ncol: Color = UI.GOOD if hot else (UI.BAD if frac > 0.96 else Color(1.0, 0.42, 0.2))
	g.draw_line(c - nd * 14.0, c + nd * (rb + 2.0), ncol, 4.0, true)
	g.draw_circle(c, 9.0, Color(0.12, 0.12, 0.14))
	g.draw_circle(c, 5.0, ncol)


func set_lights(n: int, green := false) -> void:
	_lights_on = n
	_lights_green = green
	lights.queue_redraw()


## A small card under the minimap naming the song that just started (build 20).
var _music_card: Control

func music_toast(title: String) -> void:
	if title == "":
		return
	if is_instance_valid(_music_card):
		_music_card.queue_free()
	var pc := _corner_panel()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.anchor_left = 1.0
	pc.anchor_right = 1.0
	pc.offset_left = -20
	pc.offset_right = -20
	pc.offset_top = 262
	pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var h := UI.hbox(10)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(22, 26)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(func():
		# two quavers joined by a beam
		var c := UI.ACCENT
		icon.draw_circle(Vector2(5, 21), 4.0, c)
		icon.draw_circle(Vector2(17, 18), 4.0, c)
		icon.draw_line(Vector2(8.5, 21), Vector2(8.5, 4), c, 2.0)
		icon.draw_line(Vector2(20.5, 18), Vector2(20.5, 1), c, 2.0)
		icon.draw_line(Vector2(8.5, 4), Vector2(20.5, 1), c, 4.0))
	h.add_child(icon)
	var v := UI.vbox(0)
	v.add_child(UI.caps("Now playing", 10))
	v.add_child(UI.label(title, 16, UI.TEXT, UI.body(600)))
	h.add_child(v)
	pc.add_child(h)
	root.add_child(pc)
	_music_card = pc
	pc.modulate.a = 0.0
	var tw := pc.create_tween()
	tw.tween_property(pc, "modulate:a", 1.0, 0.3)
	tw.tween_interval(4.0)
	tw.tween_property(pc, "modulate:a", 0.0, 0.6)
	tw.tween_callback(pc.queue_free)


var _warm_keep := {}


## Draws every HUD label's letters once under the loading screen, so the first gap or delta
## readout in the race doesn't stutter while its font is drawn (perf pass, build 80).
func warm_glyphs(s: String) -> void:
	for l in [gap_l, delta_l, dmg_l, assist_l, goal_l, nem_l, pos_l, lap_l, time_l, best_l, speed_l, gear_l]:
		if l:
			_warm_keep[l] = [l.text, l.visible]
			l.text = s
			l.visible = true


func end_warm_glyphs() -> void:
	for l in _warm_keep:
		if is_instance_valid(l):
			l.text = _warm_keep[l][0]
			l.visible = _warm_keep[l][1]
	_warm_keep.clear()


func show_message(text: String, sub := "", t := 2.0, color := UI.TEXT) -> void:
	msg.text = text.to_upper()
	msg.add_theme_color_override("font_color", color)
	msg_sub.text = sub
	_msg_t = t
	msg.modulate.a = 1.0
	msg_sub.modulate.a = 1.0
	msg.scale = Vector2.ONE * 1.12
	msg.pivot_offset = msg.size * 0.5
	var tw := msg.create_tween()
	tw.tween_property(msg, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------ touch input
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			var p := _pad_at(event.position)
			if reset_b and reset_b.is_visible_in_tree() and reset_b.get_global_rect().grow(10).has_point(event.position):
				touches[event.index] = "reset"
				reset_pressed.emit()
			elif mirror_b and mirror_b.is_visible_in_tree() and mirror_b.get_global_rect().grow(10).has_point(event.position):
				touches[event.index] = "back"
				look_back.emit(true)
			elif p == "wheel":
				# the newest thumb on the wheel turns it, from wherever the wheel is now
				for k in touches.keys():
					if touches[k] == "wheel":
						touches.erase(k)
				touches[event.index] = "wheel"
				wheel_touch = event.index
				_wheel_prev = _wheel_angle_at(event.position)
			elif p != "":
				touches[event.index] = p
				_on_pad_down(p)
			elif _in_look_zone(event.position):
				touches[event.index] = "look"
				_set_look_hold()
		else:
			if touches.has(event.index):
				if touches[event.index] == "back":
					look_back.emit(false)
				touches.erase(event.index)
			if event.index == wheel_touch:
				wheel_touch = -1
				_set_look_hold()
		_refresh_pads()
	elif event is InputEventScreenDrag:
		if touches.get(event.index, "") == "wheel":
			_turn_wheel(event.position)
		elif touches.get(event.index, "") == "look":
			var vs := get_viewport().get_visible_rect().size
			# drag across the whole screen for a full turn round the car
			race.cam.look(-event.relative.x / vs.x * TAU * 1.15, event.relative.y / vs.y * 1.6)
		elif touches.has(event.index):
			var p := _pad_at(event.position)
			# allow sliding between the steer buttons and between the pedals
			if p != "" and p != touches[event.index] and p in ["left", "right", "gas", "brake"] and not touches[event.index] in ["back", "reset"]:
				touches[event.index] = p
				_refresh_pads()


## Anywhere clear of the pedals, steering pads and the top bar can be swiped to look round the car.
func _in_look_zone(pos: Vector2) -> bool:
	var vs := get_viewport().get_visible_rect().size
	# drag runs keep the camera to its own cuts (Jesse, build 36), so no swiping there
	return pos.y > vs.y * 0.2 and race != null and race.cam != null and not drag


func _set_look_hold() -> void:
	if race == null or race.cam == null:
		return
	var held := false
	for k in touches:
		if touches[k] == "look":
			held = true
	race.cam.look_hold = held


func _pad_at(pos: Vector2) -> String:
	for name in pads:
		var c: Control = pads[name]
		if name == "wheel":
			# round: a little past the rim counts, the square's corners don't
			var gr := c.get_global_rect()
			if pos.distance_to(gr.get_center()) <= minf(gr.size.x, gr.size.y) * 0.5 + 18.0:
				return name
			continue
		var r := c.get_global_rect().grow(14)
		if r.has_point(pos):
			return name
	return ""


## The angle of a point round the wheel's centre, in radians.
func _wheel_angle_at(pos: Vector2) -> float:
	if not pads.has("wheel"):
		return 0.0
	var v: Vector2 = pos - pads.wheel.get_global_rect().get_center()
	return v.angle()


## The thumb moved on the wheel: turn it by the change in the thumb's angle round the centre, like
## a real wheel. Close to the hub the angle jumps about, so there it only follows along.
func _turn_wheel(pos: Vector2) -> void:
	if not pads.has("wheel"):
		return
	var gr: Rect2 = pads.wheel.get_global_rect()
	var a := _wheel_angle_at(pos)
	if pos.distance_to(gr.get_center()) > minf(gr.size.x, gr.size.y) * 0.13:
		var lock := deg_to_rad(WHEEL_LOCK) / clampf(wheel_sens, 0.5, 2.0)
		wheel_ang = clampf(wheel_ang + wrapf(a - _wheel_prev, -PI, PI), -lock, lock)
		_wheel_redraw()
	_wheel_prev = a


func _wheel_redraw() -> void:
	if pads.has("wheel") and absf(float(pads.wheel.get_meta("ang", 0.0)) - wheel_ang) > 0.002:
		pads.wheel.set_meta("ang", wheel_ang)
		pads.wheel.queue_redraw()


func _on_pad_down(p: String) -> void:
	if p == "gas" and drag and pads.has("gas") and pads.gas.get_meta("as_shift", false):
		race.drag_mode.shift()
	elif p == "shift":
		if race and race.drag_mode:
			race.drag_mode.shift()
	elif p == "nos":
		if race:
			race.player_nos()
	elif p == "up" or p == "pup":
		if race:
			race.player_shift(true)
		else:
			car.shift_up()
	elif p == "down" or p == "pdown":
		if race:
			race.player_shift(false)
		else:
			car.shift_down()
	if race and race.haptics:
		race.haptics.tap()


func _refresh_pads() -> void:
	var active := {}
	for k in touches:
		active[touches[k]] = true
	steer_l = active.has("left")
	steer_r = active.has("right")
	gas = active.has("gas")
	brake = active.has("brake")
	hand = active.has("hand")
	for name in pads:
		var c: Control = pads[name]
		var was: bool = c.get_meta("pressed", false)
		var now := active.has(name)
		if was != now:
			c.set_meta("pressed", now)
			c.queue_redraw()


## Steering from buttons or the phone's tilt, -1..1.
## Tilt reads the phone's roll like a steering wheel: Godot reports gravity in screen
## coordinates (x to the right of the screen, y up it), so rolling the right edge down pushes
## gravity toward +x whichever way round the phone is held. The angle is measured from the
## position the phone was in when the start lights came on.
func steer_input() -> float:
	if tilt:
		var r := _roll()
		if not _tilt_cal:
			_tilt_zero = r
			_tilt_cal = true
		_tilt_f = lerpf(_tilt_f, r - _tilt_zero, 0.4)
		var full := deg_to_rad(24.0) / maxf(sens, 0.2)
		var x := _tilt_f / full
		if absf(x) < 0.04:
			x = 0.0
		else:
			x = signf(x) * (absf(x) - 0.04) / 0.96
		if tilt_invert:
			x = -x
		# gentle around the centre for small corrections, full lock still at the same tilt
		x = signf(x) * pow(minf(absf(x), 1.0), 1.25)
		tilt_value = clampf(x, -1.0, 1.0)
		return tilt_value
	if wheel_mode:
		var lock := deg_to_rad(WHEEL_LOCK) / clampf(wheel_sens, 0.5, 2.0)
		var w := clampf(wheel_ang / lock, -1.0, 1.0)
		if absf(w) < 0.03:
			return 0.0
		w = signf(w) * (absf(w) - 0.03) / 0.97
		# a little softer round the centre for small corrections, full lock at the same turn
		return signf(w) * pow(absf(w), 1.15)
	# buttons build up like a keyboard wheel: a tap is a small correction, a hold is full lock;
	# letting go or switching sides returns quickly
	var want := (1.0 if steer_r else 0.0) - (1.0 if steer_l else 0.0)
	var dt := get_physics_process_delta_time()
	if want == 0.0 or signf(want) != signf(_btn_steer):
		_btn_steer = move_toward(_btn_steer, 0.0, dt * 7.0)
	if want != 0.0:
		var rate := 2.6 + 3.2 * absf(_btn_steer)
		_btn_steer = move_toward(_btn_steer, want, dt * rate)
	return _btn_steer


func _roll() -> float:
	if _fake_roll != 0.0:
		# test hook (APEX_TILT_DEG): the phone held level until the race starts, then turned
		return _fake_roll if race != null and str(race.get("phase")) == "racing" else 0.0
	var g := Input.get_gravity()
	if g.length() < 0.5:
		g = Input.get_accelerometer()
	if g.length() < 0.5:
		_sensor_t += get_process_delta_time()
		return _tilt_zero
	_sensor_t = 0.0
	return asin(clampf(g.x / g.length(), -1.0, 1.0))


## The phone's roll from straight ahead (radians, + with the right edge down), times the horizon
## setting: what the camera rolls by so the horizon stays level as the phone turns. 0 unless
## steering by tilt. Read after steer_input, which smooths it.
func horizon_roll() -> float:
	if not tilt or horizon <= 0.0:
		return 0.0
	var a := -_tilt_f if tilt_invert else _tilt_f
	return clampf(a, -0.7, 0.7) * horizon


## Take the current hold as straight ahead.
func recenter_tilt() -> void:
	_tilt_zero = _roll()
	_tilt_f = 0.0
	_tilt_cal = true


# ------------------------------------------------------------------ per-frame
var _pace_lo := 1.0
var _pace_hi := 0.0


func _process(delta: float) -> void:
	if car == null or race == null:
		return
	if tags:
		# (perf pass, build 164) the name tags redraw only while a rival is in reach or one was
		# drawn last frame (to clear it): a lone run (Freeway Loop, time trial) never draws any
		var tag_near := false
		var cp: Vector3 = race.cam.global_position if race.cam else car.global_position
		for c in race.cars:
			if c != car and is_instance_valid(c) and c.global_position.distance_squared_to(cp) < (TAG_FAR + 4.0) * (TAG_FAR + 4.0):
				tag_near = true
				break
		if tag_near or _tags_drawn:
			tags.queue_redraw()
		_tags_drawn = tag_near
	if fps_l and fps_l.visible:
		_fps_t -= delta
		# pacing (update 75): the spread of frame times over the last half second, so an even 30
		# reads "pace ±1 ms" and a stutter shows as a wide spread even when the average looks fine
		_pace_lo = minf(_pace_lo, delta)
		_pace_hi = maxf(_pace_hi, delta)
		if _fps_t <= 0.0:
			_fps_t = 0.5
			fps_l.text = "%d FPS" % roundi(Engine.get_frames_per_second())
			if _pace_hi > 0.0:
				fps_l.text += "  ·  pace ±%d ms" % roundi((_pace_hi - _pace_lo) * 500.0)
			_pace_lo = 1.0
			_pace_hi = 0.0
			if race.cpu_ms > 0.0:
				fps_l.text += "  ·  CPU %.0f ms" % race.cpu_ms
				# (build 164) the parts that are real work: the physics steps and preparing the drawing.
				# A big CPU figure with small parts means the frame is waiting on the screen, not working
				fps_l.text += " (physics %.0f, drawing %.0f)" % [race.pace_phys_ms, race.pace_draw_ms]
			if race.gpu_ms > 0.0:
				fps_l.text += "  ·  GPU %.0f ms" % race.gpu_ms
			if race.cpu_ms > 0.0 or race.gpu_ms > 0.0:
				var sc := get_viewport().scaling_3d_scale
				fps_l.text += "  ·  %d%% (%dp)" % [roundi(sc * 100.0), roundi(DisplayServer.window_get_size().y * sc)]
				var det: int = race.builder.detail if race.builder else 0
				if det > 0:
					fps_l.text += "  ·  detail -%d" % det
				if race.pace_resets > 0:
					fps_l.text += "  ·  screen reset x%d" % race.pace_resets
	if _msg_t > 0.0:
		_msg_t -= delta
		if _msg_t < 0.4:
			msg.modulate.a = _msg_t / 0.4
			msg_sub.modulate.a = _msg_t / 0.4
		if _msg_t <= 0.0:
			msg.text = ""
			msg_sub.text = ""
	_tick -= delta
	if dial.visible:
		# (perf pass, build 164) the dial redraws only when what it shows changes: the needle to
		# a third of a degree, the numbers, the gear and the camera. Before the start and in the
		# shift band it redraws every frame, for the blinking lights and badge
		var red: float = maxf(car.spec.redline, 1.0)
		var xr: float = car.rpm_needle / red
		var ck: bool = race.cam != null and race.cam.has_method("in_cockpit") and race.cam.in_cockpit()
		var sig := [int(xr * 800.0), speed_l.text, unit_l.text, gear_l.text, ck, manual]
		if car.prestart or (manual and xr >= SHIFT_AT * 0.97) or sig != _dial_sig:
			_dial_sig = sig
			dial.queue_redraw()
	if pads.has("nos") and car:
		# redraw the nitrous button only when what it shows changes
		var ns := [mini(car.nos_left, 1), snappedf(car.nos_t / car.NOS_TIME, 0.02), snappedf(car.nos_charge, 0.02) if car.nos_spare > 0 else -1.0]
		if ns != pads.nos.get_meta("nos", []):
			pads.nos.set_meta("nos", ns)
			pads.nos.queue_redraw()
	if paddles and car and pads.has("pup"):
		# the + paddle glows green at the shift point, the − amber when the revs sag too low
		var red: float = maxf(car.spec.redline, 1.0)
		var xr: float = car.rpm_needle / red
		var top: bool = car.gear >= car.spec.gears.size()
		var up_hot: bool = not car.prestart and car.gear > 0 and not top and not car.spec.electric and xr >= SHIFT_AT
		if race and race.await_launch:
			up_hot = fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.26   # the green is on: + into first
		var dn_hot: bool = not car.prestart and car.gear > 1 and not car.spec.electric and xr < 0.42 and car.in_brake < 0.2
		var gt: String = "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))   # N on the grid
		for pr in [["pup", up_hot], ["pdown", dn_hot]]:
			var pc: Control = pads[pr[0]]
			if pc.get_meta("hot", false) != pr[1] or str(pc.get_meta("gear", "")) != gt:
				pc.set_meta("hot", pr[1])
				pc.set_meta("gear", gt)
				pc.queue_redraw()
	if drag and pads.has("gas") and race and race.drag_mode:
		var dm = race.drag_mode
		var as_shift: bool = dm.running or dm.done
		var hot: bool = as_shift and dm.in_band()
		if pads.gas.get_meta("hot", false) != hot or pads.gas.get_meta("as_shift", false) != as_shift:
			pads.gas.set_meta("hot", hot)
			pads.gas.set_meta("as_shift", as_shift)
			pads.gas.queue_redraw()
	if tilt_meter:
		tilt_meter.queue_redraw()
	if wheel_mode and OS.get_environment("APEX_WHEELSHOT") != "" and pads.has("wheel"):
		wheel_ang = deg_to_rad(float(OS.get_environment("APEX_WHEELSHOT")))   # test hook: screenshots
		pads.wheel.set_meta("pressed", true)
		_wheel_redraw()
	elif wheel_mode and wheel_touch < 0 and wheel_ang != 0.0:
		# let go: the wheel springs back to straight ahead, full lock to centre in about a quarter second
		wheel_ang = move_toward(wheel_ang, 0.0, delta * 9.0)
		_wheel_redraw()
	if _tick > 0.0:
		return
	_tick = 0.05
	var game := get_node("/root/Game")
	var mph: bool = game.setting("units") == "mph"
	var v: float = absf(car.speed) * (2.23694 if mph else 3.6)
	speed_l.text = str(int(v))
	unit_l.text = "MPH" if mph else "KM/H"
	var g: int = car.gear
	gear_l.text = "R" if g < 0 else ("N" if g == 0 else str(g))
	var info: Dictionary = race.player_info()
	pos_l.text = str(info.pos)
	pos_of.text = "/" + str(info.count)
	var gt := []
	if info.ahead >= 0.0 and info.ahead < 60.0:
		gt.append("▲ %.1fs" % info.ahead)
	if info.behind >= 0.0 and info.behind < 60.0:
		gt.append("▼ %.1fs" % info.behind)
	gap_l.text = "    ".join(gt)
	gap_l.visible = gap_l.text != ""
	if race.has_method("goal_status"):
		var gs: Array = race.goal_status()
		if goal_l.text != gs[0]:
			goal_l.text = gs[0]
		if _goal_col != gs[1]:
			_goal_col = gs[1]
			goal_l.add_theme_color_override("font_color", gs[1])
		goal_l.visible = gs[0] != ""
	if race.has_method("nemesis_info"):
		var ni: Dictionary = race.nemesis_info()
		var nt := ""
		if not ni.is_empty() and race.phase == "racing":
			var ng: float = ni.gap
			nt = "NEMESIS %s  P%d  %s  ·  %d of %d" % [ni.name, ni.pos, ("▲ %.1fs" % ng) if ng > 0.0 else ("▼ %.1fs" % -ng), ni.wins, game.FEUD_WINS]
		if nem_l.text != nt:
			nem_l.text = nt
		nem_l.visible = nt != ""
	pos_l.get_parent().get_parent().visible = info.count > 1
	if float(info.get("route", 0.0)) > 0.0:
		# point to point: distance left instead of a lap count
		if lap_cap.text != "To go":
			lap_cap.text = "To go"
		var tg: float = info.to_go
		lap_l.text = ("%.1f km" % (tg / 1000.0)) if tg >= 1000.0 else ("%d m" % int(tg))
	else:
		lap_l.text = ("%d/%d" % [mini(info.lap, info.laps), info.laps]) if info.laps < 99 else str(info.lap)
	time_l.text = GameS.fmt_time(info.lap_time) if info.lap_time > 0.0 else "0:00.000"
	if float(info.get("route", 0.0)) > 0.0:
		var rec: float = float(info.get("record", 0.0))
		best_l.text = ("Record " + GameS.fmt_time(rec)) if rec > 0.0 else ""
	else:
		best_l.text = ("Ghost " + GameS.fmt_time(info.ghost)) if info.best <= 0.0 and info.get("ghost", 0.0) > 0.0 else ("Best " + GameS.fmt_time(info.best))
	if info.delta_valid:
		delta_l.text = ("+%.2f" % info.delta) if info.delta > -0.005 else ("−%.2f" % -info.delta)
		delta_l.add_theme_color_override("font_color", UI.BAD if info.delta > 0.0 else UI.GOOD)
	else:
		delta_l.text = ""
	var dmg: float = car.damage_total()
	dmg_l.text = "DAMAGE %d%%" % int(dmg * 100.0) if dmg > 0.04 else ""
	var a := []
	if car.abs_active:
		a.append("ABS")
	if car.tc_active:
		a.append("TC")
	if car.draft > 0.3:
		a.append("SLIPSTREAM")
	assist_l.text = "  ".join(a)
	# in the cockpit these sit up under the lap timer instead of on top of the car's own gauges
	var cockpit: bool = race.cam != null and race.cam.has_method("in_cockpit") and race.cam.in_cockpit()
	var top_y := 118.0 - dial.position.y
	dmg_l.position.y = top_y if cockpit else 16.0
	assist_l.position.y = (top_y + (18.0 if dmg_l.text != "" else 0.0)) if cockpit else 34.0
	assist_l.add_theme_color_override("font_color", UI.ACCENT if car.draft > 0.3 else UI.MUTED)
	reset_b.visible = race.can_reset()
	if race.tyres_on:
		tyre_box.visible = true
		tyre_l.text = "Tyres %d%%" % int(round((1.0 - car.tyre_wear) * 100.0))
		tyre_bar.queue_redraw()
		var ps: String = race.pit_status()
		pit_b.visible = ps != "none"
		if ps != _pit_shown:
			_pit_shown = ps
			pit_b.text = {"req": "Pit in", "pit": "In pit"}.get(ps, "Pit")
			var on := ps in ["req", "pit"]
			pit_b.add_theme_stylebox_override("normal", UI.sb(UI.ACCENT if on else Color(0.05, 0.055, 0.07, 0.62), UI.ACCENT if on else UI.LINE, 12))
			pit_b.add_theme_stylebox_override("hover", UI.sb(UI.ACCENT if on else Color(0.1, 0.11, 0.13, 0.8), UI.ACCENT if on else UI.LINE, 12))
			pit_b.add_theme_stylebox_override("pressed", UI.sb(UI.ACCENT.darkened(0.2), UI.ACCENT, 12))
			pit_b.disabled = ps == "pit"
	if race.rewind:
		rewind_b.visible = race.phase in ["racing", "finished", "rewind"] and not race.player_finished
		var can: bool = race.can_rewind()
		var n: int = race.rewind.left()
		if rewind_b.disabled == can or n != _rw_left:
			rewind_b.disabled = not can
			_rw_left = n
			rewind_b.queue_redraw()
	map.queue_redraw()


var _map_pts := PackedVector2Array()
var _map_xf := Transform2D()


func _draw_map() -> void:
	if not is_inside_tree() or car == null or not car.is_inside_tree():
		return
	var t = race.track
	if _map_pts.is_empty():
		var b: Rect2 = t.bounds
		var s := 150.0 / maxf(b.size.x, b.size.y)
		var off := Vector2(85, 85) - b.get_center() * s
		_map_xf = Transform2D(0.0, Vector2(s, s), 0.0, off)
		if t.p2p:
			# a route (update 83): the built road only, start to finish, open at both ends
			for k in range(0, t.finish_i + 1, 4):
				_map_pts.append(_map_xf * Vector2(t.pts[k].x, t.pts[k].z))
			_map_pts.append(_map_xf * Vector2(t.pts[t.finish_i].x, t.pts[t.finish_i].z))
		else:
			for i in range(0, t.n, 4):
				_map_pts.append(_map_xf * Vector2(t.pts[i].x, t.pts[i].z))
			_map_pts.append(_map_pts[0])
	map.draw_circle(Vector2(85, 85), 88, Color(0.04, 0.045, 0.06, 0.55))
	map.draw_polyline(_map_pts, Color(1, 1, 1, 0.16), 7.0, true)
	map.draw_polyline(_map_pts, Color(1, 1, 1, 0.75), 2.5, true)
	var sp: Vector3 = t.pts[0]
	map.draw_circle(_map_xf * Vector2(sp.x, sp.z), 3.5, UI.GOOD)
	if t.p2p:
		# the road behind you lit up, the checkpoints, and the finish
		var done := int(clampf(float(race.state[car].s) if int(race.state[car].lap) >= 1 else 0.0, 0.0, t.finish_s) / (t.step * 4.0)) + 1
		if done > 1:
			map.draw_polyline(_map_pts.slice(0, mini(done, _map_pts.size())), UI.ACCENT, 3.0, true)
		for cp in t.cps:
			map.draw_circle(_map_xf * Vector2(t.pts[int(cp)].x, t.pts[int(cp)].z), 3.0, Color(0.35, 0.8, 1.0))
		var fp: Vector3 = t.pts[t.finish_i]
		map.draw_circle(_map_xf * Vector2(fp.x, fp.z), 5.0, Color(0.1, 0.1, 0.1))
		map.draw_circle(_map_xf * Vector2(fp.x, fp.z), 3.5, UI.GOLD)
	for c in race.cars:
		if c == car or not c.is_inside_tree():
			continue
		var p: Vector3 = c.global_position
		map.draw_circle(_map_xf * Vector2(p.x, p.z), 4.0, Color(0.85, 0.87, 0.92))
	var pp: Vector3 = car.global_position
	map.draw_circle(_map_xf * Vector2(pp.x, pp.z), 6.5, UI.BG)
	map.draw_circle(_map_xf * Vector2(pp.x, pp.z), 5.0, UI.ACCENT)
