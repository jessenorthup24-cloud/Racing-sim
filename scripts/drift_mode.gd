extends Node
## Drift events (build 26): a timed solo run where sliding scores points. A drift counts while the
## car is on the road and sliding more than MIN_ANGLE degrees above MIN_KMH. Points come from the
## angle and the speed; a chain of drifts with no break builds a multiplier, and a switch from one
## side to the other adds to it. A chain is banked after BANK_GAP seconds without a slide, and lost
## on a hit, a spin or a reset. The run ends when the clock runs out.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const MIN_ANGLE := 12.0
const MIN_KMH := 30.0
const FULL_ANGLE := 35.0      # angle for full points
const BANK_GAP := 1.5         # seconds without a slide that bank the chain
const STEP_T := 2.0           # seconds of sliding for each +0.5 on the multiplier
const MAX_MULT := 5.0
const RATE := 250.0           # points a second at full angle and 100 km/h

var race
var car
var duration := 90.0
var time_left := 90.0
var running := false
var total := 0
var chain := 0.0             # raw points in the chain, before the multiplier
var chain_t := 0.0           # seconds of sliding in the chain
var switches := 0
var idle := 0.0
var side := 0
var angle := 0.0             # current slide angle, degrees
var drifting := false
var best_chain := 0
var longest := 0.0
var chains := 0
var targets: Array = []      # bronze, silver, gold
var ghost_score := 0

var _ui: Control
var _score_l: Label
var _time_l: Label
var _target_l: Label
var _chain_box: Control
var _chain_l: Label
var _mult_l: Label
var _angle_bar: Control
var _pop_l: Label
var _pop_t := 0.0
var _tick := 0.0


func setup(r, c, secs: float, tg: Array) -> void:
	race = r
	car = c
	duration = secs
	time_left = secs
	targets = tg
	car.impact.connect(_on_impact)


func start() -> void:
	running = true


func mult() -> float:
	return minf(MAX_MULT, 1.0 + floorf(chain_t / STEP_T) * 0.5 + switches * 0.5)


func pending() -> int:
	return int(chain * mult())


## Signed slide angle in degrees (velocity against the car's nose), 0 when barely moving.
func _slide() -> float:
	var vl: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	vl.y = 0.0
	if vl.length() < 3.0:
		return 0.0
	return rad_to_deg(atan2(vl.x, -vl.z))


func step(delta: float) -> void:
	if not running:
		return
	time_left = maxf(time_left - delta, 0.0)
	var s := _slide()
	angle = absf(s)
	var kmh: float = car.linear_velocity.length() * 3.6
	if angle > 110.0 and kmh > 15.0:
		lose("Spun out")
	drifting = car.grounded >= 3 and angle > MIN_ANGLE and angle < 80.0 and kmh > MIN_KMH and car.off_road < 0.5
	if drifting:
		var af := clampf((angle - MIN_ANGLE) / (FULL_ANGLE - MIN_ANGLE), 0.0, 1.0) + clampf((angle - FULL_ANGLE) / 40.0, 0.0, 0.25)
		chain += RATE * af * (kmh / 100.0) * delta
		chain_t += delta
		idle = 0.0
		var sd := int(signf(s))
		if side != 0 and sd != side and chain_t > 0.5:
			switches += 1
			popup("Switch", UI.ACCENT)
		side = sd
	elif chain > 0.0:
		idle += delta
		if idle > BANK_GAP:
			bank()
	if time_left <= 0.0:
		bank()
		running = false


func bank() -> void:
	if chain <= 0.0:
		_reset_chain()
		return
	var pts := pending()
	total += pts
	chains += 1
	best_chain = maxi(best_chain, pts)
	longest = maxf(longest, chain_t)
	if pts >= 50:
		popup("+" + GameS.fmt_money(pts), UI.GOOD)
	_reset_chain()


func lose(why: String) -> void:
	if race and race.autopilot and chain > 0.0:
		print("DRIFT_LOST %s %.0f at %.1f" % [why, chain, race.race_time])
	if chain > 0.0 and pending() >= 20:
		popup(why + ", chain lost", UI.BAD)
		var sfx := get_node_or_null("/root/Sfx")
		if sfx and why != "Contact":   # no chime on a crash (Dec 14, Jesse)
			sfx.ui("racing", "position_lost", -10.0)
	_reset_chain()


func _reset_chain() -> void:
	chain = 0.0
	chain_t = 0.0
	switches = 0
	idle = 0.0
	side = 0


func _on_impact(_c, strength: float, _pos: Vector3, _other) -> void:
	if running and strength > 0.1:
		lose("Contact")


func medal() -> int:
	var m := 0
	for k in targets.size():
		if total >= int(targets[k]):
			m = k + 1
	return m


# ------------------------------------------------------------------ HUD
## The drift readout replaces position, lap and lap time: time left and score at the top,
## the live chain under the middle of the screen.
func build_hud(root: Control) -> void:
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui)
	var tc := UI.panel(Vector4(20, 8, 20, 10), Color(0.05, 0.055, 0.07, 0.62), 14)
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc.position = Vector2(-170, 16)
	tc.custom_minimum_size = Vector2(340, 0)
	_ui.add_child(tc)
	var v := UI.vbox(0)
	tc.add_child(v)
	var h := UI.hbox(18)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var tv := UI.vbox(0)
	tv.add_child(UI.caps("Time", 11))
	_time_l = UI.label("1:30", 30, UI.TEXT, UI.display(600))
	tv.add_child(_time_l)
	h.add_child(tv)
	var sep := ColorRect.new()
	sep.color = UI.LINE
	sep.custom_minimum_size = Vector2(1, 44)
	h.add_child(sep)
	var sv := UI.vbox(0)
	sv.add_child(UI.caps("Score", 11))
	_score_l = UI.label("0", 30, UI.TEXT, UI.display(700))
	_score_l.custom_minimum_size = Vector2(130, 0)
	sv.add_child(_score_l)
	h.add_child(sv)
	v.add_child(h)
	_target_l = UI.label("", 13, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_target_l)
	# live chain: points so far, the multiplier and an angle bar
	_chain_box = UI.vbox(2)
	_chain_box.set_anchors_preset(Control.PRESET_CENTER)
	_chain_box.position = Vector2(-160, 70)
	_chain_box.custom_minimum_size = Vector2(320, 0)
	_chain_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_chain_box)
	var ch := UI.hbox(10)
	ch.alignment = BoxContainer.ALIGNMENT_CENTER
	_chain_l = UI.label("", 34, UI.TEXT, UI.display(700))
	_mult_l = UI.label("", 24, UI.GOLD, UI.display(700))
	_mult_l.size_flags_vertical = Control.SIZE_SHRINK_END
	ch.add_child(_chain_l)
	ch.add_child(_mult_l)
	_chain_box.add_child(ch)
	_angle_bar = Control.new()
	_angle_bar.custom_minimum_size = Vector2(320, 6)
	_angle_bar.draw.connect(_draw_angle)
	_chain_box.add_child(_angle_bar)
	_pop_l = UI.label("", 20, UI.GOOD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	_chain_box.add_child(_pop_l)
	_chain_box.modulate.a = 0.0


func _draw_angle() -> void:
	var w := _angle_bar.size.x
	_angle_bar.draw_rect(Rect2(Vector2.ZERO, _angle_bar.size), Color(1, 1, 1, 0.12))
	var k := clampf(angle / 60.0, 0.0, 1.0)
	var col := UI.MUTED if angle < MIN_ANGLE else (UI.GOOD if angle < 50.0 else UI.GOLD)
	_angle_bar.draw_rect(Rect2(w * 0.5 - w * 0.5 * k, 0, w * k, _angle_bar.size.y), col)
	var fx := w * 0.5 * FULL_ANGLE / 60.0
	_angle_bar.draw_rect(Rect2(w * 0.5 - fx - 1, -2, 2, 10), Color(1, 1, 1, 0.5))
	_angle_bar.draw_rect(Rect2(w * 0.5 + fx - 1, -2, 2, 10), Color(1, 1, 1, 0.5))


func popup(text: String, col: Color) -> void:
	if _pop_l == null:
		return
	_pop_l.text = text
	_pop_l.add_theme_color_override("font_color", col)
	_pop_t = 1.4


func _process(delta: float) -> void:
	if _ui == null:
		return
	_angle_bar.queue_redraw()
	var show := chain > 0.0 or _pop_t > 0.0
	_chain_box.modulate.a = move_toward(_chain_box.modulate.a, 1.0 if show else 0.0, delta * 5.0)
	if _pop_t > 0.0:
		_pop_t -= delta
		if _pop_t <= 0.0:
			_pop_l.text = ""
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.05
	var tl := ceilf(time_left)
	_time_l.text = "%d:%02d" % [int(tl) / 60, int(tl) % 60]
	_time_l.add_theme_color_override("font_color", UI.BAD if time_left < 10.0 and running else UI.TEXT)
	_score_l.text = GameS.fmt_money(total)
	if chain > 0.0:
		_chain_l.text = "+" + GameS.fmt_money(int(chain))
		_chain_l.add_theme_color_override("font_color", UI.TEXT if drifting else UI.MUTED)
		_mult_l.text = "x%s" % (str(int(mult())) if mult() == floorf(mult()) else "%.1f" % mult())
	else:
		_chain_l.text = ""
		_mult_l.text = ""
	var m := medal()
	var names := ["Bronze", "Silver", "Gold"]
	if m < targets.size():
		_target_l.text = "%s at %s" % [names[m], GameS.fmt_money(int(targets[m]))]
		_target_l.add_theme_color_override("font_color", [UI.BRONZE, UI.SILVER, UI.GOLD][m])
	else:
		_target_l.text = "Gold"
		_target_l.add_theme_color_override("font_color", UI.GOLD)
	if ghost_score > 0:
		_target_l.text += "   ·   Ghost " + GameS.fmt_money(ghost_score)
