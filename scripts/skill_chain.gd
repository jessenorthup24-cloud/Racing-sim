extends Control
## Skill points in races (update 74, Jesse): drifting, overtaking and riding the racing line score
## points into a chain. While a chain runs, a thin line leads from the car to a small box that
## counts up and fills toward the next multiplier step. A chain is banked after BANK_GAP seconds
## with nothing scored (the box flashes green and fades) and lost on a real hit or a long trip off
## the road (red, then gone). Banked points add up to the race's style score on the results.
##
## Update 79 (Jesse): style points pay credits, and cutting corners, hitting other cars and damaging
## your own car take points off. Each deduction shows as a red "-N" tag under the counter with
## what caused it; the results list points earned, points lost and what they paid.
##
## Cheap: one Control that draws a line, two rectangles and two strings, and only while a chain
## runs or fades.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")

const BANK_GAP := 2.5          # seconds with nothing scored that bank the chain
const DRIFT_MIN := 12.0        # degrees of slide that count as a drift
const DRIFT_FULL := 35.0
const DRIFT_KMH := 40.0
const DRIFT_RATE := 220.0      # points a second at full angle and 100 km/h
const LINE_NEAR := 1.1         # metres from the racing line that count as on it
const LINE_KMH := 50.0
const LINE_RATE := 45.0        # points a second at 100 km/h
const OVERTAKE := 300
const STEP := 1000.0           # raw points for each +0.5 on the multiplier
const MAX_MULT := 4.0
const HIT := 0.3               # an impact this strong loses the chain
const CUT := 400               # points off for cutting a corner
const CONTACT := 120           # points off for touching another car, more the harder it is
const CONTACT_K := 900.0
const KNOCK := 150             # points off for knocking your own car (a wall or a barrier)
const KNOCK_K := 1200.0
const KNOCK_MIN := 0.08        # a hit this soft is a brush, not damage

var race
var car
var total := 0                 # banked this race
var minus := 0                 # taken off this race
var cuts := 0
var contacts := 0
var knocks := 0
var _pen_val := 0              # the red tag: how much, what for, how long it stays
var _pen_label := ""
var _pen_t := 0.0
var _cut_cool := 0.0
var _log := OS.get_environment("APEX_TEST") != ""
var _test_pen := float(OS.get_environment("APEX_PENALTY")) if OS.get_environment("APEX_PENALTY") != "" else -1.0
var _hit_cool := 0.0
var best_chain := 0
var drift_total := 0           # banked points that came from drifting (Dec 14: the drift event counts these)
var _drift_raw := 0.0          # raw drift points in the running chain
var chain := 0.0               # raw points in the chain
var bonus_steps := 0           # extra multiplier steps from overtakes and new skills
var idle := 0.0
var label := ""                # the skill scoring right now
var _last_kind := ""
var _state := 0                # 0 hidden, 1 running, 2 banked, 3 lost
var _fade := 0.0
var _shown := 0.0              # the number on the box, counting up to the chain
var _anchor := Vector2.ZERO
var _box := Vector2.ZERO
var _seen := false
var _pop := 0.0
var _off_t := 0.0
var _font: Font
var _font_b: Font


func setup(r, c) -> void:
	race = r
	car = c
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UI.body(600)
	_font_b = UI.display(700)
	car.impact.connect(_on_impact)


func mult() -> float:
	return minf(MAX_MULT, 1.0 + 0.5 * (floorf(chain / STEP) + bonus_steps))


func pending() -> int:
	return int(chain * mult())


## How full the box is: progress toward the next multiplier step.
func fill() -> float:
	if mult() >= MAX_MULT:
		return 1.0
	return fmod(chain, STEP) / STEP


## Points left after the deductions (can go below zero; it pays nothing then).
func net() -> int:
	return total - minus


func penalty(kind: String, pts: int) -> void:
	minus += pts
	if _log:
		print("STYLE PENALTY %s %d" % [kind, pts])
	if _pen_t > 0.0 and _pen_label == kind:
		_pen_val += pts
	else:
		_pen_val = pts
	_pen_label = kind
	_pen_t = 1.8
	queue_redraw()
	# no chime when a car hits something (Dec 14; Jesse: "remove the annoying wreck chime sound.
	# It doesnt fit"): the crash itself is heard. A cut corner still gets its note.
	var sfx := get_node_or_null("/root/Sfx")
	if sfx and kind == "CORNER CUT":
		sfx.ui("racing", "position_lost", -13.0, 0.85)


func overtake() -> void:
	_score("OVERTAKE", OVERTAKE)
	bonus_steps += 1
	_pop = 1.0


func _score(kind: String, pts: float) -> void:
	if _state != 1:
		_state = 1
		chain = 0.0
		bonus_steps = 0
		_shown = 0.0
		_last_kind = ""
		_fade = 0.0
		_seen = false
		_drift_raw = 0.0
	if kind == "DRIFT":
		_drift_raw += pts
	if kind != _last_kind and _last_kind != "" and kind != "OVERTAKE":
		bonus_steps += 1   # mixing skills builds the multiplier
	if kind != "OVERTAKE":
		_last_kind = kind
	label = kind
	chain += pts
	idle = 0.0


func step(dt: float) -> void:
	var kmh: float = car.linear_velocity.length() * 3.6
	var scored := false
	# drift: the slide angle against the nose, on the road
	var vl: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	vl.y = 0.0
	var ang := absf(rad_to_deg(atan2(vl.x, -vl.z))) if vl.length() > 3.0 else 0.0
	if car.grounded >= 3 and ang > DRIFT_MIN and ang < 80.0 and kmh > DRIFT_KMH and car.off_road < 0.5:
		var af := clampf((ang - DRIFT_MIN) / (DRIFT_FULL - DRIFT_MIN), 0.0, 1.0)
		_score("DRIFT", DRIFT_RATE * af * (kmh / 100.0) * dt)
		scored = true
	elif kmh > LINE_KMH and car.off_road < 0.1 and race.track and not race.track.gravel:   # a rally stage draws no line
		# riding the racing line: close to the line's lateral offset at this point of the lap
		var st: Dictionary = race.state.get(car, {})
		var i: int = int(st.get("idx", 0))
		var tr = race.track
		if i >= 0 and i < tr.line.size():
			var lat: float = (car.global_position - tr.pts[i]).dot(tr.right[i])
			if absf(lat - tr.line[i]) < LINE_NEAR:
				_score("RACE LINE", LINE_RATE * (kmh / 100.0) * dt)
				scored = true
	if _test_pen >= 0.0 and race.race_time >= _test_pen:   # test hook
		_test_pen = -1.0
		contacts += 1
		penalty("CONTACT", 380)
	# cutting a corner: two wheels off on the inside of a real bend
	_cut_cool = maxf(0.0, _cut_cool - dt)
	_hit_cool = maxf(0.0, _hit_cool - dt)
	if car.off_road >= 0.5 and kmh > 30.0 and _cut_cool <= 0.0 and race.track:
		var st2: Dictionary = race.state.get(car, {})
		var tr2 = race.track
		var j: int = int(st2.get("idx", 0))
		if j >= 0 and j < tr2.n:
			var turn: float = (tr2.fwd[tr2.idx(j + 4)] - tr2.fwd[tr2.idx(j - 4)]).dot(tr2.right[j])
			var lat2: float = (car.global_position - tr2.pts[j]).dot(tr2.right[j])
			if absf(turn) > 0.12 and signf(turn) == signf(lat2) and absf(lat2) > tr2.half[j] + 0.4:
				cuts += 1
				_cut_cool = 3.0
				lose()
				penalty("CORNER CUT", CUT)
	# a long trip off the road ends the chain
	if car.off_road > 0.5:
		_off_t += dt
		if _off_t > 1.2 and _state == 1:
			lose()
	else:
		_off_t = 0.0
	if _state == 1 and not scored:
		idle += dt
		if idle > BANK_GAP:
			_bank()
	_shown = lerpf(_shown, float(pending()), 1.0 - exp(-dt * 9.0))
	if _state >= 2:
		_fade += dt
		if _fade > 1.1:
			_state = 0
	_pop = maxf(0.0, _pop - dt * 3.0)
	_pen_t = maxf(0.0, _pen_t - dt)
	if _state != 0 or _seen or _pen_t > 0.0:
		queue_redraw()


func _bank() -> void:
	var p := pending()
	if p < 20:
		_state = 0
		queue_redraw()
		return
	total += p
	drift_total += int(_drift_raw * mult())
	_drift_raw = 0.0
	best_chain = maxi(best_chain, p)
	_shown = float(p)
	label = "BANKED"
	_state = 2
	_fade = 0.0
	_pop = 1.0
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui("racing", "checkpoint", -14.0, 1.2)


func lose() -> void:
	if _state != 1:
		return
	label = "LOST"
	_drift_raw = 0.0
	_state = 3
	_fade = 0.0


## The race is over: bank whatever is running.
func finish() -> void:
	if _state == 1:
		_bank()


func _on_impact(_c, strength: float, _pos: Vector3, other) -> void:
	if strength > HIT:
		lose()
	if _hit_cool > 0.0 or race.phase != "racing" or race.player_finished:
		return
	if other is RigidBody3D and other.has_signal("impact"):
		if strength > 0.03:
			contacts += 1
			_hit_cool = 0.8
			penalty("CONTACT", CONTACT + int(CONTACT_K * strength))
	elif strength > KNOCK_MIN:
		knocks += 1
		_hit_cool = 0.8
		penalty("DAMAGE", KNOCK + int(KNOCK_K * strength))


func _draw() -> void:
	_seen = _state != 0 or _pen_t > 0.0
	if not _seen:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# the line starts at the car's right rear quarter
	var b: Basis = car.global_transform.basis
	var p3: Vector3 = car.global_position + b.x * 1.0 + b.z * 1.2 + Vector3.UP * 0.5
	if cam.is_position_behind(p3):
		return
	var vs := get_viewport_rect().size
	var k := vs.y / 720.0
	var a := cam.unproject_position(p3)
	_anchor = a if _anchor == Vector2.ZERO else _anchor.lerp(a, 0.35)
	# smaller and tighter to the car with thinner lines (build 82, Jesse: it was a distraction)
	# build 141 (Jesse: "slightly tighter to the car ... flip upside down it comes down on screen and
	# doesnt cover up other drivers or inhibit the players view"): the box now hangs below and to the
	# right of the car, closer in, over the road already driven rather than the road ahead. _box is
	# the middle of the box's top edge; the caption sits under the box.
	var bw := 128.0 * k
	var bh := 32.0 * k
	var want := _anchor + Vector2(70.0 * k, 26.0 * k)
	want.x = clampf(want.x, bw * 0.5 + 12.0 * k, vs.x - bw * 0.5 - 12.0 * k)
	# kept clear of the speedometer and pedals along the bottom; build 150: high enough that the
	# caption under the box also clears the speedometer's top (it ran into ABS / SLIPSTREAM there)
	want.y = clampf(want.y, 120.0 * k, vs.y - 276.0 * k)
	_box = want if _box == Vector2.ZERO else _box.lerp(want, 0.25)
	if _pen_t > 0.0:
		_draw_penalty(k, bw, bh)
	if _state == 0:
		return
	var alpha := 1.0 if _state == 1 else clampf(1.0 - (_fade - 0.5) / 0.6, 0.0, 1.0)
	var col := Color(1, 1, 1, 0.7 * alpha)
	var acc := UI.GOLD
	if _state == 2:
		col = Color(UI.GOOD, 0.8 * alpha)
		acc = UI.GOOD
	elif _state == 3:
		col = Color(UI.BAD, 0.8 * alpha)
		acc = UI.BAD
	var lw := maxf(1.0, 0.9 * k)
	var line_col := Color(col, col.a * 0.6)
	# the leader: out from the car, then down to the middle of the box's top edge
	var elbow := Vector2(_box.x, _anchor.y)
	draw_circle(_anchor, 1.8 * k, line_col)
	draw_line(_anchor, elbow, line_col, lw, true)
	draw_line(elbow, _box, line_col, lw, true)
	var s := 1.0 + _pop * 0.06
	var r := Rect2(_box - Vector2(bw * 0.5 * s, 0.0), Vector2(bw * s, bh * s))
	draw_rect(r, Color(0.04, 0.05, 0.07, 0.45 * alpha), true)
	# the box fills toward the next multiplier step
	var f := fill() if _state == 1 else 1.0
	draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color(acc, 0.18 * alpha), true)
	draw_rect(r, col, false, lw)
	var txt := "+" + GameS.fmt_money(int(round(_shown)))
	var fs := int(19.0 * k * s)
	var tw := _font_b.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font_b, Vector2(r.get_center().x - tw * 0.5, r.position.y + r.size.y * 0.5 + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(acc.lightened(0.15), alpha))
	# what is scoring, and the multiplier, under the box
	var cap := label
	if _state == 1 and mult() > 1.0:
		cap += "   x" + (str(mult()) if fmod(mult(), 1.0) > 0.01 else str(int(mult())))
	var cs := int(12.0 * k)
	var cy := r.end.y + cs + 3.0 * k
	draw_string(_font, Vector2(r.position.x + 3.0 * k, cy + 1.0 * k), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, Color(0, 0, 0, 0.45 * alpha))
	draw_string(_font, Vector2(r.position.x + 2.0 * k, cy), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, Color(1, 1, 1, 0.72 * alpha))


## The red deduction tag, under the counter (or where the counter would be).
func _draw_penalty(k: float, bw: float, bh: float) -> void:
	var alpha := clampf(_pen_t / 0.5, 0.0, 1.0)
	var pop := clampf((_pen_t - 1.5) / 0.3, 0.0, 1.0)
	var w := bw * 0.86
	var h := bh * 0.8
	# under the counter and its caption, or in the counter's place when no chain runs (build 141)
	var top := _box.y + bh + 22.0 * k if _state != 0 else _box.y
	var r := Rect2(Vector2(_box.x - w * 0.5, top), Vector2(w, h))
	r = r.grow(pop * 2.0 * k)
	draw_rect(r, Color(0.16, 0.02, 0.03, 0.5 * alpha), true)
	draw_rect(r, Color(UI.BAD, 0.8 * alpha), false, maxf(1.0, 0.9 * k))
	var txt := "-" + GameS.fmt_money(_pen_val)
	var fs := int(16.0 * k)
	var tw := _font_b.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font_b, Vector2(r.get_center().x - tw * 0.5, r.get_center().y + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(UI.BAD.lightened(0.25), alpha))
	var cs := int(11.0 * k)
	var cw := _font.get_string_size(_pen_label, HORIZONTAL_ALIGNMENT_LEFT, -1, cs).x
	var cp := Vector2(r.get_center().x - cw * 0.5, r.end.y + cs + 2.0 * k)
	draw_string(_font, cp + Vector2(1, 1) * k, _pen_label, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, Color(0, 0, 0, 0.6 * alpha))
	draw_string(_font, cp, _pen_label, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, Color(1, 0.72, 0.72, alpha))
