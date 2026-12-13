extends Node
## Drag runs (build 33): two cars side by side on Mesa Dragway, seen from the side. Before the
## green the player holds the throttle to keep the revs in the green zone; the launch is judged on
## the revs as the light changes. After the green the throttle stays down by itself and the car
## holds its lane: the player's only job is the shifts. Each shift is judged on the revs when the
## Shift button is pressed: in the green band it is a perfect shift (quicker, with a small shove),
## a little either side of it is good, well before it is early, and sitting on the limiter is late.
## The rival does the same, as sharp off the line and on the shifts as the event makes it.
## Elapsed time (ET) is measured from the green to the moment the nose crosses the distance, and
## the trap speed is the speed there.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const LANE := 3.6          # metres either side of the strip's centre
const BAND := Vector2(0.86, 0.96)   # share of the redline for a perfect shift
const GOOD_BELOW := 0.07   # how far under the band still counts as a good shift
const TIMEOUT := 60.0

var race
var car          # the player
var rival
var rival_name := ""
var dist := 402.34
var sharp := 0.6  # rival: 0 sloppy, 1 near perfect
var running := false
var done := false
var t := 0.0
var won := false

var line_pos := Vector3.ZERO   # a point on the start line, strip centre
var dir := Vector3.FORWARD     # down the strip, flat
var side := Vector3.RIGHT      # across the strip, to the player's lane
var lanes := {}                # car -> lane centre offset along `side`
var et := {}                   # car -> elapsed time at the distance
var trap := {}                 # car -> km/h at the distance
var launch_grade := ""
var rival_launch := ""
var shifts := []               # the player's shift grades in order
var _late_flag := false        # the player sat on the limiter in this gear
var _lim_t := 0.0
var _rival_react := 0.1
var _rival_target := 0.9
var _rival_rev := 0.64
var _after := 0.0
var _bot_shift := 0.9
var _rival_nos_at := 2.5   # seconds after the green the rival opens its bottle (build 82)
# camera cuts through the run (build 36): the launch from the side, then three angles in an
# order that changes from run to run
var _shots := ["rear", "wheel", "high"]
const CUTS := [0.0, 0.42, 0.76]   # share of the distance for the 2nd and 3rd cut; the 1st is time based

var _ui: Control
var _top: Control
var _tach: Control
var _time_l: Label
var _vs_l: Label
var _grade_l: Label
var _grade_t := 0.0


func setup(r, player, opp, distance: float, rival_sharp: float, opp_name: String) -> void:
	race = r
	car = player
	rival = opp
	rival_name = opp_name
	dist = distance
	sharp = rival_sharp
	var tr = race.track
	dir = tr.fwd[0]
	dir.y = 0.0
	dir = dir.normalized()
	side = tr.right[0]
	side.y = 0.0
	side = side.normalized()
	line_pos = tr.pts[0]
	_stage(car, LANE)
	_stage(rival, -LANE)
	race.ais.erase(rival)
	for c in [car, rival]:
		# drag runs rev loudest of all on the line (update 112)
		if c.has_meta("audio"):
			c.get_meta("audio").line_lift = 6.0
		c.auto_gears = false
		c.drift_assist = false
		c.allow_auto_reverse = false
		c.gear = 1
	rival.tc_on = true
	rival.stability_on = true
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(rival_name + str(dist))
	# how far into the launch zone the rival holds the revs, how quick it reacts and where it shifts
	var z: Vector2 = rival.launch_zone()
	var miss := (1.0 - sharp) * 0.22
	_rival_rev = clampf((z.x + z.y) * 0.5 + rng.randf_range(-miss, miss), 0.3, 0.95)
	_rival_react = lerpf(0.32, 0.06, sharp) + rng.randf_range(0.0, 0.06)
	_pick_rival_shift()
	_bot_shift = BAND.x + 0.04


## Put a car square in its lane with its nose just behind the line.
func _stage(c, lat: float) -> void:
	lanes[c] = lat
	var front: float = float(c.spec.dims.front)
	var p: Vector3 = line_pos + side * lat - dir * (front + 0.3)
	p.y = line_pos.y + 0.4
	c.global_transform = Transform3D(Basis(side, Vector3.UP, -dir), p)
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO


func _pick_rival_shift() -> void:
	var spread := (1.0 - sharp) * 0.14
	_rival_target = clampf(lerpf(0.8, 0.92, sharp) + randf_range(-spread, spread * 0.6), 0.7, 1.0)


## The camera rig's side view: from the player's side of the strip, looking across.
func cam_side() -> Vector3:
	return side


## Before the green: the player revs with the throttle, the rival holds its revs.
func pre_step(delta: float, gas: float) -> void:
	for c in [car, rival]:
		if not c.prestart:
			c.prestart = true
	if race.autopilot:
		car.in_throttle = _rev_to(car, 0.5 * (car.launch_zone().x + car.launch_zone().y))
	else:
		car.in_throttle = gas   # a controller's trigger revs by how far it's pressed
	rival.in_throttle = _rev_to(rival, _rival_rev)
	_tach_redraw()


func _rev_to(c, x: float) -> float:
	var now: float = c.rpm / maxf(float(c.spec.redline), 1.0)
	return clampf(x + (x - now) * 3.0, 0.0, 1.0)


## The green: the rival launches on the revs it held (the player's launch is judged by the race).
func start(player_launch: String) -> void:
	_shots.shuffle()
	running = true
	t = 0.0
	# a sharper rival opens its nitrous at a better moment: once it has traction, not off the line
	_rival_nos_at = lerpf(randf_range(1.0, 4.5), randf_range(1.6, 2.6), sharp) * (0.5 if dist < 300.0 else 1.0)
	launch_grade = player_launch
	_green_f = Engine.get_physics_frames()
	if OS.get_environment("APEX_DRAG_TAP") != "":
		# test: a tap left over from revving, just after the green
		get_tree().create_timer(0.15).timeout.connect(shift)
	rival_launch = rival.launch()
	rival.frozen_input = true
	race.get_tree().create_timer(_rival_react).timeout.connect(func(): rival.frozen_input = false)


func step(delta: float) -> void:
	if not running and not done:
		return
	t += delta
	for c in [car, rival]:
		_steer(c)
		if et.has(c) or done:
			c.in_throttle = 0.0
			c.in_brake = 0.55 if c.speed > 2.0 else 1.0
		else:
			c.in_throttle = 1.0
			c.in_brake = 0.0
			var d := travelled(c)
			if d >= dist:
				et[c] = t
				trap[c] = c.speed_abs * 3.6
				var st: Dictionary = race.state[c]
				st.finished = true
				st.finish = t
				race.finish_order.append(c)
				if c == car:
					get_node("/root/Sfx").ui("racing", "checkpoint", -6.0)
	_direct()
	if not done:
		_rival_shifts()
		if race.autopilot and not et.has(car):
			_bot()
		_watch_limiter(delta)
		var p_in := et.has(car)
		var r_in := et.has(rival)
		if p_in and (r_in or t - float(et[car]) > 4.0):
			_finish(true)
		elif r_in and p_in:
			_finish(true)
		elif t > TIMEOUT:
			_finish(false)
	else:
		_after += delta
	if _grade_t > 0.0:
		_grade_t -= delta
		if _grade_t <= 0.0 and _grade_l:
			_grade_l.text = ""
	_hud_update()
	if _t_needle and not done:
		print("NL %.4f f%d g%d rpm %d spd %.1f st %.2f thr %.2f nd %d" % [t, Engine.get_process_frames(), car.gear, int(car.rpm), car.speed * 3.6, car.shift_timer, car.throttle_eff, int(car.rpm_needle)])


## Which camera angle this moment of the run gets.
func _direct() -> void:
	if race.cam == null:
		return
	var shot := "side"
	if t >= 1.1:
		var k := 0
		var frac := travelled(car) / maxf(dist, 1.0)
		for i in range(1, CUTS.size()):
			if frac >= CUTS[i]:
				k = i
		shot = _shots[k]
		if OS.get_environment("APEX_DRAGSHOT") != "":
			shot = OS.get_environment("APEX_DRAGSHOT")
	race.cam.drag_shot = shot


func _finish(ok: bool) -> void:
	done = true
	running = false
	won = ok and et.has(car) and (not et.has(rival) or float(et[car]) <= float(et[rival]))
	if race.autopilot:
		print("DRAG done won %s et %.3f trap %.0f rival et %s launch %s rival_launch %s shifts %s" % [won, float(et.get(car, 0.0)), float(trap.get(car, 0.0)),
			"%.3f" % float(et[rival]) if et.has(rival) else "-", launch_grade, rival_launch, shifts])


## Metres the car's nose is past the start line, along the strip.
func travelled(c) -> float:
	var nose: Vector3 = c.global_position + (-c.global_transform.basis.z) * float(c.spec.dims.front)
	return (nose - line_pos).dot(dir)


## Hold the lane: steer back toward the lane centre and keep the nose pointing down the strip.
func _steer(c) -> void:
	var off: float = (c.global_position - line_pos).dot(side) - float(lanes[c])
	var nose: Vector3 = -c.global_transform.basis.z
	var head: float = nose.dot(side)
	var k := clampf(1.0 - c.speed_abs / 90.0, 0.35, 1.0)
	c.in_steer = clampf(-(off * 0.07 + head * 1.4) * k, -0.35, 0.35)
	c.in_handbrake = 0.0


const LAUNCH_GRACE := 0.9   # seconds after the green
var _green_f := -100000


## Player's Shift button.
func shift() -> void:
	if not running or et.has(car) or car.shift_timer > 0.0 or car.gear >= car.spec.gears.size():
		return
	var x: float = car.rpm / maxf(float(car.spec.redline), 1.0)
	var g := _grade(x)
	# update 57 (Jesse: a tap left over from revving for the launch turned into an early shift
	# right after a perfect start): in the first moment after the green a press that would be an
	# early shift is taken as part of the launch, not a shift. A press with the needle up in the
	# shift band still shifts, so a real quick shift is never lost.
	if g == "early" and not _late_flag and float(Engine.get_physics_frames() - _green_f) / Engine.physics_ticks_per_second < LAUNCH_GRACE:
		return
	if _late_flag:
		g = "late"
	shifts.append(g)
	_late_flag = false
	_lim_t = 0.0
	_do_shift(car, g)
	var txt: String = {"perfect": "Perfect shift", "good": "Good shift", "early": "Early shift", "late": "Late shift"}[g]
	var col: Color = {"perfect": UI.GOOD, "good": UI.TEXT, "early": UI.GOLD, "late": UI.BAD}[g]
	_show_grade(txt, col)
	if g == "perfect":
		get_node("/root/Sfx").ui("racing", "checkpoint", -14.0)


func _grade(x: float) -> String:
	if x >= BAND.x and x <= BAND.y:
		return "perfect"
	if x > BAND.y or x >= BAND.x - GOOD_BELOW:
		return "good"
	return "early"


## A perfect shift is quicker and gives a short shove; the others take the car's usual time.
func _do_shift(c, g: String) -> void:
	c._shift(c.gear + 1)
	if g == "perfect":
		c.shift_timer *= 0.55
		if c.launch_t <= 0.0:
			c.launch_push = 0.05
			c.launch_t = 0.45
			c._launch_len = 0.45


func _watch_limiter(delta: float) -> void:
	if car.limiter > 0.0 and car.shift_timer <= 0.0 and car.gear < car.spec.gears.size():
		_lim_t += delta
		if _lim_t > 0.2 and not _late_flag:
			_late_flag = true
			_show_grade("Shift now", UI.BAD)
	else:
		_lim_t = maxf(0.0, _lim_t - delta)


func _rival_shifts() -> void:
	if rival.nos_left > 0 and t >= _rival_nos_at and not et.has(rival):
		rival.fire_nos()
	if et.has(rival) or rival.frozen_input or rival.shift_timer > 0.0 or rival.gear >= rival.spec.gears.size():
		return
	var x: float = rival.rpm / maxf(float(rival.spec.redline), 1.0)
	if x >= _rival_target or rival.limiter > 0.0:
		_do_shift(rival, _grade(x) if rival.limiter <= 0.0 else "late")
		_pick_rival_shift()


func _bot() -> void:
	if car.nos_left > 0 and t > 1.5:
		race.player_nos()
	if car.shift_timer > 0.0 or car.gear >= car.spec.gears.size():
		return
	if car.rpm / maxf(float(car.spec.redline), 1.0) >= _bot_shift:
		shift()


func perfect_shifts() -> int:
	return shifts.count("perfect")


func in_band() -> bool:
	if car == null or not running or et.has(car):
		return false
	var x: float = car.rpm / maxf(float(car.spec.redline), 1.0)
	return x >= BAND.x and car.gear < car.spec.gears.size()


# ------------------------------------------------------------------ readout
func build_hud(root: Control) -> void:
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui)
	var tc := UI.panel(Vector4(20, 8, 20, 10), Color(0.05, 0.055, 0.07, 0.62), 14)
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc.position = Vector2(-210, 14)
	tc.custom_minimum_size = Vector2(420, 0)
	_ui.add_child(tc)
	var v := UI.vbox(2)
	tc.add_child(v)
	_vs_l = UI.label("%s  ·  You vs %s" % [GameS.drag_dist_name(dist), rival_name], 13, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_vs_l)
	_time_l = UI.label("0.000", 30, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_time_l)
	# both cars along the distance: you in the accent colour, the rival in white
	_top = Control.new()
	_top.custom_minimum_size = Vector2(380, 18)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_progress)
	v.add_child(_top)
	# the tach: a round dial at the bottom centre with the shift band, the gear and the
	# speed (build 34, Jesse: the same dial as the start gauge)
	_tach = Control.new()
	_tach.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tach.position = Vector2(-120, -262)
	_tach.size = Vector2(240, 252)
	_tach.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tach.draw.connect(_draw_tach)
	_ui.add_child(_tach)
	_grade_l = UI.label("", 26, UI.GOOD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	_grade_l.set_anchors_preset(Control.PRESET_CENTER)
	_grade_l.position = Vector2(-200, 40)
	_grade_l.custom_minimum_size = Vector2(400, 0)
	_grade_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_grade_l)


var _hud_frame := -1
var _t_needle := OS.get_environment("APEX_NEEDLELOG") != ""   # test hook


func _show_grade(txt: String, col: Color) -> void:
	if _grade_l == null:
		return
	_grade_l.text = txt
	_grade_l.add_theme_color_override("font_color", col)
	_grade_t = 0.9


func _hud_update() -> void:
	if _time_l == null:
		return
	# once a drawn frame, not every physics tick (build 82): the timer text was laid out four
	# times a frame and the dial queued as often
	var fr := Engine.get_process_frames()
	if fr == _hud_frame:
		return
	_hud_frame = fr
	if et.has(car):
		_time_l.text = "%.3f  ·  %s" % [float(et[car]), race.game.speed_text(float(trap[car]))]
	else:
		_time_l.text = "%.3f" % t
	_top.queue_redraw()
	_tach_redraw()


func _tach_redraw() -> void:
	if _tach:
		_tach.queue_redraw()


func _draw_progress() -> void:
	var c := _top
	var w := c.size.x
	var y := c.size.y * 0.5
	c.draw_line(Vector2(0, y), Vector2(w, y), Color(1, 1, 1, 0.18), 4.0, true)
	c.draw_line(Vector2(w - 1, 2), Vector2(w - 1, c.size.y - 2), UI.TEXT, 2.0)
	if rival:
		var kr := clampf(travelled(rival) / dist, 0.0, 1.0)
		c.draw_circle(Vector2(w * kr, y), 6.0, Color(1, 1, 1, 0.85))
	if car:
		var kp := clampf(travelled(car) / dist, 0.0, 1.0)
		c.draw_circle(Vector2(w * kp, y), 7.0, UI.ACCENT)


func _draw_tach() -> void:
	if car == null or race.phase == "intro":
		return
	var g := _tach
	if car.prestart or race.phase == "lights":
		# before the green this same dial is the launch gauge (build 38, Jesse: always the same)
		var lc := Vector2(g.size.x * 0.5, 116.0)
		var z: Vector2 = car.launch_zone()
		var lx := clampf(car.rpm / float(car.spec.redline), 0.0, 1.0)
		var inz := lx >= z.x and lx <= z.y
		race.hud.draw_dial(g, lc, 106.0, lx, car.spec.redline, [[z.x, z.y, Color(UI.GOOD, 0.95 if inz else 0.6)]], inz)
		var lf := UI.display(700)
		var rp := "%d" % int(round(car.rpm / 10.0) * 10.0)
		var rs := lf.get_string_size(rp, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		g.draw_string(lf, Vector2(lc.x - rs * 0.5, lc.y + 66.0), rp, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, UI.GOOD if inz else UI.TEXT)
		var lb := UI.body(600)
		var lt := "Hold it there" if inz else "Hold the needle in the green"
		var lw := lb.get_string_size(lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		g.draw_style_box(UI.sb(Color(0.03, 0.03, 0.04, 0.85), UI.LINE, 10), Rect2(lc.x - lw * 0.5 - 14.0, 226.0, lw + 28.0, 26.0))
		g.draw_string(lb, Vector2(lc.x - lw * 0.5, 244.0), lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.GOOD if inz else UI.TEXT)
		return
	var c := Vector2(g.size.x * 0.5, 116.0)
	var red: float = car.spec.redline
	var x := clampf(car.rpm_needle / red, 0.0, 1.0)
	var top_gear: bool = car.gear >= car.spec.gears.size()
	var hot := x >= BAND.x and not top_gear
	var zones := []
	if not top_gear:
		zones.append([BAND.x - GOOD_BELOW, BAND.x, Color(UI.GOOD, 0.22)])
		zones.append([BAND.x, BAND.y, Color(UI.GOOD, 0.95 if hot else 0.55)])
	race.hud.draw_dial(g, c, 106.0, x, red, zones, hot)
	var f := UI.display(700)
	var gear := str(car.gear) if car.shift_timer <= 0.0 else "·"
	var gs := f.get_string_size(gear, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
	g.draw_string(f, Vector2(c.x - gs * 0.5, c.y + 62.0), gear, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, UI.GOOD if hot else UI.TEXT)
	# speed in the player's units, read from the race readout it replaces
	var hud = race.hud
	if hud and hud.speed_l:
		var sp: String = hud.speed_l.text + " " + hud.unit_l.text.to_lower()
		var ss := f.get_string_size(sp, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		g.draw_string(f, Vector2(c.x - ss * 0.5, c.y + 84.0), sp, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UI.TEXT)
	var msg := "Top gear" if top_gear else ("Shift now" if hot else "Shift in the green")
	if et.has(car):
		msg = ""
	if msg != "":
		var fb := UI.body(600)
		var mw := fb.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		g.draw_style_box(UI.sb(Color(0.03, 0.03, 0.04, 0.85), UI.LINE, 10), Rect2(c.x - mw * 0.5 - 14.0, 226.0, mw + 28.0, 26.0))
		g.draw_string(fb, Vector2(c.x - mw * 0.5, 244.0), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UI.GOOD if hot else UI.TEXT)
