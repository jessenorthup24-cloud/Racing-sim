extends Node
## Freeway Loop's free drive (build 151, Jesse: "a free drive mode that awards you points and
## currency for clean driving on the freeway"). Plugs into race.gd where Stunt Park does (the
## race's `stunt` slot): no laps, no start lights, its own HUD and reset.
##
## Scoring, all of it lost in a crash:
##   - Cruising: points every second you hold freeway speed in a lane, more the faster you go
##     (nothing on the shoulder, going the wrong way, or under 90 km/h). These bank as you go.
##   - Skills go into a chain with a multiplier: a near miss (passing traffic within 1.5 m,
##     more the closer and faster: Near miss, Close call, Razor close), threading the needle
##     between two cars side by side, a weave (three near misses inside five seconds),
##     slipstreaming a truck. Each one adds x0.25 to the multiplier (up to x5). Five quiet seconds
##     bank the chain; a crash into traffic or a barrier loses it, a touch costs a step.
##   - Clean streak: distance since your last crash, with bonuses at 2, 5, 10, 20 and 40 km.
## The score pays cash at the end (End drive in the pause menu), scaled to your car's class like
## race prizes, and adds driver XP. Bests are kept.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const Traffic = preload("res://scripts/freeway_traffic.gd")
const Police = preload("res://scripts/freeway_police.gd")

const CRUISE_MIN := 25.0          # m/s (90 km/h)
const NEAR_GAP := 1.5             # metres side to side that count as a near miss
const BANK_GAP := 5.0
const MULT_STEP := 0.25
const MULT_MAX := 5.0
const STREAK := [2.0, 5.0, 10.0, 20.0, 40.0]          # km (miles: STREAK_MI)
const STREAK_MI := [1.0, 3.0, 6.0, 12.0, 25.0]
const STREAK_PTS := [1000, 3000, 7500, 18000, 45000]
const PAY_RATE := 0.06            # dollars per point in class D (scaled by class)

var race
var track
var player
var traffic
var police               # freeway_police.gd: patrol cars and chases (build 151)
var chase_cash := 0      # escape money this drive
var start_xf := Transform3D()
var autodrive := true             # test runs: the player's car is driven (lane keeping)
var intro_title := "Freeway Loop"
var intro_sub := "Clean driving pays. Near misses build the chain."

# score
var total := 0.0                  # banked points
var cruise_pts := 0.0
var chain := 0.0
var mult := 1.0
var chain_t := 0.0
var chain_label := ""
var chain_n := 0
var best_chain := 0
var near_misses := 0
var threads := 0
var weaves := 0
var drafts_t := 0.0
var wrecks := 0
var touches := 0
var barrier_hits := 0
var distance := 0.0
var streak := 0.0
var best_streak := 0.0
var streak_k := 0
var top_kmh := 0.0
var _cool := 0.0                  # no scoring for a moment after a crash
var _near_log: Array = []         # times of recent near misses (weave) and sides (thread)
var _draft_on := 0.0
var _wrong := 0.0
var _shoulder := false
var _rumble_t := 0.0
var _last_pos := Vector3.ZERO
var _ended := false
var on_main := false

# hud
var _root: Control
var _score_l: Label
var _sub_l: Label
var _cash_l: Label
var _chain_box: PanelContainer
var _chain_l: Label
var _mult_l: Label
var _chain_bar: ColorRect
var _pop: VBoxContainer
var _warn_l: Label
var _font: Font

var _bot := OS.get_environment("APEX_FWBOT") != ""
var _log := OS.get_environment("APEX_TEST") != ""
var _end_at := float(OS.get_environment("APEX_FWEND")) if OS.get_environment("APEX_FWEND") != "" else 0.0
var _bot_lane := 1
var _ramp_follow := -1
var _bot_stuck := 0.0
var _bot_t := 0.0


func build(r) -> void:
	race = r
	track = r.track
	var fw: Dictionary = track.fw
	var ics: Array = fw.ics
	# start in lane 2 of the A carriageway, a kilometre before the first interchange
	var k: int = (int(ics[0].i) - int(1000.0 / track.step) + track.n) % track.n
	if OS.get_environment("APEX_FWSTART") != "":
		k = int(OS.get_environment("APEX_FWSTART"))
	var w: float = float(fw.lane_c[1])
	var fb = r.builder.freeway
	var p: Vector3 = fb.at(k, w, 0.6)
	var f: Vector3 = track.fwd[k]
	start_xf = Transform3D(Basis.looking_at(f, Vector3.UP), p)
	if OS.get_environment("APEX_FWSIDE") == "-1":
		# test hook: start on carriageway B, heading its way
		var pb: Vector3 = fb.at(k, -w, 0.6)
		start_xf = Transform3D(Basis.looking_at(-f, Vector3.UP), pb)
	if OS.get_environment("APEX_FWRAMP") != "":
		# test hook: start on the first interchange's ramp lane at this distance along it
		var lane: Array = ics[0].lane
		var j := clampi(int(OS.get_environment("APEX_FWRAMP")), 0, lane.size() - 2)
		var a := Vector3(lane[j][0], lane[j][1], lane[j][2])
		var c := Vector3(lane[j + 1][0], lane[j + 1][1], lane[j + 1][2])
		start_xf = Transform3D(Basis.looking_at((c - a).normalized(), Vector3.UP), a + Vector3(0, 0.6, 0))
		_ramp_follow = 0


## Called once the player's car exists.
func start(p) -> void:
	player = p
	_last_pos = p.global_position
	traffic = Traffic.new()
	traffic.name = "Traffic"
	race.add_child(traffic)
	traffic.setup(race)
	traffic.crashed.connect(_on_crash)
	traffic.touched.connect(_on_touch)
	player.impact.connect(_on_impact)
	police = Police.new()
	police.name = "Police"
	add_child(police)
	police.setup(race, self)
	if race.game.music == null:
		pass


func reset_pose(car) -> Transform3D:
	# back onto the nearest carriageway lane the right way round, slowed to a stop
	var p: Vector3 = car.global_position
	var i: int = track.nearest(p, 6)
	var w: float = (p - track.pts[i]).dot(track.right[i])
	var side := 1.0 if w >= 0.0 else -1.0
	var fw: Dictionary = track.fw
	var lane_w: float = float(fw.lane_c[3]) * side
	var fb = race.builder.freeway
	var k := i
	# a clear spot: step back along the carriageway until no traffic is close
	for tries in 30:
		var q: Vector3 = fb.at(k, lane_w, 0.6)
		var clear := true
		if traffic:
			for veh in traffic.active():
				if veh.pos.distance_to(q) < 25.0:
					clear = false
		if clear:
			break
		k = (k - int(side) * 10 + track.n) % track.n
	var pos: Vector3 = fb.at(k, lane_w, 0.6)
	var f: Vector3 = track.fwd[k] * side
	_lose_chain("RESET")
	if police:
		police.abandon()
	return Transform3D(Basis.looking_at(f, Vector3.UP), pos)


# ---------------------------------------------------------------- per step
func step(delta: float) -> void:
	if player == null or _ended:
		return
	var _t0 := Time.get_ticks_usec()
	_step(delta)
	if _log:
		prof_us += Time.get_ticks_usec() - _t0
		prof_n += 1


var prof_us := 0
var prof_n := 0
var _nm_flip := false


func _step(delta: float) -> void:
	if _bot:
		_bot_drive(delta)
	if _end_at > 0.0 and race.race_time > _end_at:
		finish()
		return
	var p: Vector3 = player.global_position
	var moved := Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
	_last_pos = p
	if moved < 20.0:
		distance += moved
		streak += moved
	best_streak = maxf(best_streak, streak)
	var kmh: float = player.speed_abs * 3.6
	top_kmh = maxf(top_kmh, kmh)
	_cool = maxf(0.0, _cool - delta)
	# where are we: carriageway, side, lateral, which way
	var i: int = track.nearest(p, 6)
	var w: float = (p - track.pts[i]).dot(track.right[i])
	var fw: Dictionary = track.fw
	var side := 1.0 if w >= 0.0 else -1.0
	var aw := absf(w)
	var row: Array = fw.side_a[i] if side > 0.0 else fw.side_b[i]
	var outer: float = maxf(float(row[2]), float(fw.edge))
	on_main = aw < outer + 3.4 and absf(p.y - track.pts[i].y) < 3.0
	var heading: float = (-player.global_transform.basis.z).dot(track.fwd[i]) * side
	var wrong: bool = on_main and heading < -0.3 and player.speed_abs > 5.0
	_wrong = _wrong + delta if wrong else 0.0
	var lane_lo := float(fw.in_sh)
	_shoulder = on_main and (aw < lane_lo - 0.4 or aw > outer + 0.5)
	# rumble strips
	var on_rumble := on_main and ((aw > outer + 0.3 and aw < outer + 0.85) or (aw > 2.1 and aw < 2.7))
	_rumble_t -= delta
	if on_rumble and player.speed_abs > 8.0 and _rumble_t <= 0.0:
		_rumble_t = 0.42
		var sfx: Node = race.get_node_or_null("/root/Sfx")
		if sfx:
			sfx.ui("tyres", "rumble_strip", -8.0, clampf(player.speed_abs / 30.0, 0.7, 1.4))
		if race.haptics and race.haptics.has_method("hit"):
			race.haptics.hit(0.05, null)
	# cruising points
	var scoring := _cool <= 0.0 and not wrong and not _shoulder
	if scoring and player.speed_abs > CRUISE_MIN:
		var rate := 2.0 + (kmh - 90.0) * 0.12
		var add: float = police.chase_scale(rate * delta)
		cruise_pts += add
		total += add
	# skills against the traffic
	_nm_flip = not _nm_flip
	if scoring and _nm_flip:
		# 60 times a second is plenty to see a car go past
		_near_misses(delta * 2.0)
		_draft(delta * 2.0)
	# clean streak milestones
	var mi: bool = race.game.setting("units") != "kmh"
	var at_m: float = (STREAK_MI[streak_k] * 1609.344 if mi else STREAK[streak_k] * 1000.0) if streak_k < STREAK.size() else 1e12
	if streak >= at_m:
		var pts: int = STREAK_PTS[streak_k]
		total += pts
		_popup(("%d MILE%s CLEAN" % [int(STREAK_MI[streak_k]), "" if int(STREAK_MI[streak_k]) == 1 else "S"]) if mi else ("%d KM CLEAN" % int(STREAK[streak_k])), "+" + GameS.fmt_money(pts), UI.GOLD)
		var sfx2: Node = race.get_node_or_null("/root/Sfx")
		if sfx2:
			sfx2.ui("racing", "checkpoint", -6.0)
		streak_k += 1
	# the chain banks after a quiet spell
	if chain > 0.0:
		chain_t += delta
		if chain_t > BANK_GAP:
			_bank()
	police.step(delta)
	_update_hud(delta)
	if _log:
		_log_t += delta
		if _log_t > 10.0:
			_log_t = 0.0
			var act: Array = traffic.active()
			var onr := 0
			var wr := 0
			var near_ahead := 0
			var own_side := 0
			for veh in act:
				var dd: float = veh.pos.distance_to(player.global_position)
				if veh.mode == 0 and traffic._player_main.has("side") and veh.side == int(traffic._player_main.side):
					own_side += 1
					if dd < 300.0:
						near_ahead += 1
			print("FWDENS own side %d, within 300 m %d, parked %d" % [own_side, near_ahead, traffic.vehicles.size() - act.size()])
			for veh in act:
				if veh.mode == 1:
					onr += 1
				elif veh.mode == 2:
					wr += 1
			print("FWPROF traffic %.0f us/step  mode+police %.0f us/step" % [float(traffic.prof_us) / maxi(traffic.prof_n, 1), float(prof_us) / maxi(prof_n, 1)])
			traffic.prof_us = 0
			traffic.prof_n = 0
			prof_us = 0
			prof_n = 0
			print("FW t%.0f kmh %.0f lane %d score %d chain %d x%.2f near %d wrecks %d streak %.1f km dist %.1f km | traffic %d active, %d on ramps, %d wrecks %s" % [
				race.race_time, kmh, _bot_lane, int(total), int(chain), mult, near_misses, wrecks, streak / 1000.0, distance / 1000.0,
				act.size(), onr, wr, str(traffic.stats)])


var _log_t := 0.0


## A near miss is decided as you go past: the closest the two sides came while alongside.
func _near_misses(_delta: float) -> void:
	if traffic == null:
		return
	var p: Vector3 = player.global_position
	var pv: Vector3 = player.linear_velocity
	var pw: float = 1.9
	if player.spec.has("dims"):
		pw = minf(float(player.spec.dims.width), 2.2) * 0.9
	var pl: float = 4.6
	for veh in traffic.active():
		if veh.mode == 2:
			continue
		var rel: Vector3 = p - veh.pos
		if rel.length_squared() > 30.0 * 30.0:
			veh.near_gap = 99.0
			veh.passed_side = 0
			continue
		var f: Vector3 = veh.fwd
		var r: Vector3 = f.cross(veh.up).normalized()
		var along := rel.dot(f)
		var lat := rel.dot(r)
		var reach: float = (veh.length + pl) * 0.5
		var gap: float = absf(lat) - (veh.width + pw) * 0.5
		var relv: float = pv.dot(f) - veh.v
		if absf(along) < reach + 1.0:
			veh.near_gap = minf(veh.near_gap, gap)
			veh.passed_side = 1 if lat > 0.0 else -1
		elif along > reach + 1.0 and veh.near_gap < 50.0:
			# just gone past it
			if veh.near_gap < NEAR_GAP and veh.near_gap > -0.2 and relv > 3.0 and not veh.near_scored:
				_near(veh, maxf(veh.near_gap, 0.0), relv)
			veh.near_gap = 99.0
		elif along < -reach - 2.0:
			veh.near_gap = 99.0
			veh.near_scored = false


func _near(veh, gap: float, relv: float) -> void:
	veh.near_scored = true
	near_misses += 1
	var closeness := 1.0 - gap / NEAR_GAP
	var spd := clampf(relv * 3.6 / 40.0, 0.6, 2.2)
	var pts := (110.0 + 320.0 * closeness * closeness) * spd
	if veh.heavy:
		pts *= 1.35
	var label := "NEAR MISS"
	if gap < 0.45:
		label = "RAZOR CLOSE"
	elif gap < 0.9:
		label = "CLOSE CALL"
	var now := Time.get_ticks_msec() / 1000.0
	# threading: a near miss on the other side within a moment
	for e in _near_log:
		if now - float(e[0]) < 0.9 and int(e[1]) != veh.passed_side:
			threads += 1
			_skill("THREAD THE NEEDLE", 520.0)
			break
	_near_log.append([now, veh.passed_side])
	while _near_log.size() > 6:
		_near_log.pop_front()
	var recent := 0
	for e in _near_log:
		if now - float(e[0]) < 5.0:
			recent += 1
	_skill(label + (" · TRUCK" if veh.heavy else (" · POLICE" if veh.cop else "")), pts)
	if recent >= 3 and recent % 3 == 0:
		weaves += 1
		_skill("WEAVE", 380.0)
	police.on_near_miss(relv)
	var sfx: Node = race.get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui("racing", "near_miss", -6.0 + closeness * 3.0, clampf(0.9 + closeness * 0.2, 0.9, 1.15))
		if relv > 14.0 and veh.dist_cam < 30.0:
			sfx.ui("traffic", "passby_%d" % (1 + randi() % 2), -4.0, clampf(relv / 25.0, 0.8, 1.3))
	# a big speed difference past someone's door: sometimes they lean on the horn
	if relv > 16.0 and randf() < 0.3 and veh.horn_cool <= 0.0:
		veh.horn_cool = 6.0
		traffic._honk(veh)


## Tucked in behind a truck at speed: slipstream points.
func _draft(delta: float) -> void:
	var p: Vector3 = player.global_position
	var found := false
	for veh in traffic.active():
		if not veh.heavy or veh.mode == 2:
			continue
		var rel: Vector3 = p - veh.pos
		var ahead: float = -rel.dot(veh.fwd) - veh.length * 0.5
		var lat := absf(rel.dot(veh.fwd.cross(veh.up)))
		if ahead > 2.0 and ahead < 16.0 and lat < 1.4 and player.speed_abs > 22.0:
			found = true
			break
	if found:
		_draft_on += delta
		if _draft_on > 1.2:
			drafts_t += delta
			chain += 60.0 * delta
			chain_t = 0.0
			if chain_label != "SLIPSTREAM" and _draft_on < 1.3:
				_skill("SLIPSTREAM", 80.0)
	else:
		_draft_on = 0.0


func _skill(label: String, pts: float) -> void:
	pts = police.chase_scale(pts)
	chain += pts
	chain_t = 0.0
	chain_n += 1
	chain_label = label
	mult = minf(MULT_MAX, mult + MULT_STEP)
	_popup(label, "+%d" % int(pts), UI.TEXT)


func _bank() -> void:
	var got := chain * mult
	total += got
	best_chain = maxi(best_chain, int(got))
	if got >= 1.0:
		_popup("BANKED", "+" + GameS.fmt_money(int(got)), UI.GOOD)
		var sfx: Node = race.get_node_or_null("/root/Sfx")
		if sfx:
			sfx.ui("racing", "drift_bank", -6.0)
	chain = 0.0
	chain_n = 0
	mult = 1.0
	chain_t = 0.0
	chain_label = ""


func _lose_chain(why: String) -> void:
	if chain > 0.0:
		_popup(why, "Chain lost  −" + GameS.fmt_money(int(chain * mult)), UI.BAD)
	chain = 0.0
	chain_n = 0
	mult = 1.0
	chain_t = 0.0
	chain_label = ""


func _on_crash(_veh, strength: float) -> void:
	wrecks += 1
	police.on_player_crash()
	_lose_chain("WRECKED")
	if streak > 500.0:
		_popup("CLEAN STREAK ENDED", race.game.dist_text(streak), UI.BAD)
	streak = 0.0
	streak_k = 0
	_cool = 2.5
	var sfx: Node = race.get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui("crashes", "crash_car_0%d" % (1 + randi() % 3), -2.0 + strength * 3.0)


func _on_touch(_veh, _strength: float) -> void:
	touches += 1
	police.on_player_touch()
	if _strength >= 0.9:
		# into a wreck at speed
		_lose_chain("CRASH")
	elif mult > 1.0:
		mult = maxf(1.0, mult - 1.0)
		_popup("CONTACT", "Multiplier down", UI.BAD)
	var sfx: Node = race.get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui("crashes", "side_swipe_0%d" % (1 + randi() % 2), -6.0)


func _on_impact(_c, strength: float, _pos: Vector3, other) -> void:
	if other is StaticBody3D and strength > 0.1:
		barrier_hits += 1
		police.on_player_touch()
		_lose_chain("BARRIER")
		if strength > 0.3:
			streak = 0.0
			streak_k = 0
			_cool = 1.5


# ---------------------------------------------------------------- test driver
## Lane keeping at a set speed, moving over to pass slower traffic (APEX_FWBOT, or any autopilot run).
func _bot_drive(delta: float) -> void:
	var p: Vector3 = player.global_position
	# stuck (a wreck or a wall): reset, as a player would
	_bot_stuck = _bot_stuck + delta if player.speed_abs < 2.0 and race.phase == "racing" and OS.get_environment("APEX_BOTV") != "0" else 0.0
	if _bot_stuck > 4.0:
		_bot_stuck = 0.0
		print("FWBOT reset at ", p)
		race._reset_player()
	if _ramp_follow >= 0:
		# follow the ramp lane: aim 14 m along it, hold ramp speed
		var r: Dictionary = traffic.ramps[_ramp_follow]
		var pts: PackedVector3Array = r.pts
		var best := 1e9
		var bk := 0
		for k in pts.size():
			var d := pts[k].distance_squared_to(p)
			if d < best:
				best = d
				bk = k
		var tgt: Vector3 = pts[(bk + 7) % pts.size()]
		var to := (tgt - p)
		to.y = 0.0
		var fwd: Vector3 = -player.global_transform.basis.z
		fwd.y = 0.0
		var ang := fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP)
		player.in_steer = clampf(-ang * 2.2, -1.0, 1.0)
		var want: float = float(r.vcap[bk]) * 0.95
		player.in_throttle = 1.0 if player.speed_abs < want - 1.0 else 0.0
		player.in_brake = clampf((player.speed_abs - want) / 6.0, 0.0, 1.0)
		player.in_handbrake = 0.0
		return
	var i: int = track.nearest(p, 6)
	var fw: Dictionary = track.fw
	var w: float = (p - track.pts[i]).dot(track.right[i])
	var bs := 1.0 if w >= 0.0 else -1.0   # the carriageway the bot is on
	if OS.get_environment("APEX_FWWRONG") != "":
		# test hook: drive the wrong way down this carriageway (into the oncoming traffic) at
		# APEX_BOTV (default 8 m/s, about 18 mph), holding lane 1; turns round from the start
		var wv := float(OS.get_environment("APEX_BOTV")) if OS.get_environment("APEX_BOTV") != "" else 8.0
		var ti: int = track.idx(i - int(bs) * int(14.0 / track.step))
		var tgt2: Vector3 = track.pts[ti] + track.right[ti] * float(fw.lane_c[1]) * bs
		var to2 := tgt2 - p
		to2.y = 0.0
		var f2: Vector3 = -player.global_transform.basis.z
		f2.y = 0.0
		var ang2 := f2.normalized().signed_angle_to(to2.normalized(), Vector3.UP)
		player.in_steer = clampf(-ang2 * 2.2, -1.0, 1.0)
		player.in_throttle = 1.0 if player.speed_abs < wv - 1.0 else (0.3 if player.speed_abs < wv else 0.0)
		player.in_brake = clampf((player.speed_abs - wv - 2.0) / 6.0, 0.0, 1.0)
		player.in_handbrake = 0.0
		return
	_bot_t -= delta
	var target_v := float(OS.get_environment("APEX_BOTV")) if OS.get_environment("APEX_BOTV") != "" else 52.0
	# traffic ahead in my lane: pick the lane with the most room
	if _bot_t <= 0.0:
		_bot_t = 0.4
		var best_lane := _bot_lane
		var best_room := -1.0
		for ln in range(maxi(0, _bot_lane - 1), mini(3, _bot_lane + 1) + 1):
			var lw: float = float(fw.lane_c[ln]) * bs
			var room := 300.0
			for veh in traffic.active():
				if veh.mode != 0 or veh.side != int(bs):
					continue
				var d: float = traffic.gap_main(int(bs), float(i), veh.ci)
				if d > -6.0 and absf(veh.w - lw) < 2.6:
					room = minf(room, d)
			if ln == _bot_lane:
				room += 15.0
			if room > best_room:
				best_room = room
				best_lane = ln
		_bot_lane = best_lane
	var lw2: float = float(fw.lane_c[_bot_lane]) * bs
	var ahead_gap := 300.0
	var ahead_v := 60.0
	for veh in traffic.active():
		if veh.mode == 0 and veh.side == int(bs) and absf(veh.w - w) < 2.4:
			var d: float = traffic.gap_main(int(bs), float(i), veh.ci) - veh.length * 0.5 - 2.3
			if d > 0.0 and d < ahead_gap:
				ahead_gap = d
				ahead_v = veh.v
	var rt: Vector3 = track.right[i]
	var e: float = w - lw2
	var f: Vector3 = -player.global_transform.basis.z
	var h := f.dot(rt)
	player.in_steer = clampf(bs * (-0.09 * e - 1.4 * h), -0.6, 0.6)
	var v: float = player.speed_abs
	var want := target_v if ahead_gap > 60.0 else minf(target_v, ahead_v + ahead_gap * 0.35)
	player.in_throttle = 1.0 if v < want - 1.0 else (0.3 if v < want else 0.0)
	player.in_brake = 0.0 if v < want + 3.0 else clampf((v - want) / 10.0, 0.0, 1.0)
	player.in_handbrake = 0.0


# ---------------------------------------------------------------- hud
func build_hud(root: Control) -> void:
	_root = root
	_font = UI.display(700)
	var panel := UI.panel(Vector4(18, 10, 18, 12), Color(0.05, 0.055, 0.07, 0.62), 14)
	panel.position = Vector2(20, 16)
	root.add_child(panel)
	var v := UI.vbox(0)
	panel.add_child(v)
	v.add_child(UI.label("FREEWAY LOOP", 13, UI.MUTED, UI.body(600)))
	_score_l = UI.label("0", 40, UI.TEXT, UI.display(700))
	v.add_child(_score_l)
	_sub_l = UI.label("Clean 0.0 km", 14, UI.MUTED, UI.body(600))
	v.add_child(_sub_l)
	_cash_l = UI.label("$0", 16, UI.GOLD, UI.body(600))
	v.add_child(_cash_l)
	# the chain: a box on the right that counts up, with the multiplier and a bar running down to the bank
	_chain_box = UI.panel(Vector4(18, 10, 18, 12), Color(0.05, 0.055, 0.07, 0.7), 14)
	_chain_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_chain_box.position = Vector2(-150, 18)
	_chain_box.custom_minimum_size = Vector2(300, 0)
	root.add_child(_chain_box)
	var cv := UI.vbox(2)
	_chain_box.add_child(cv)
	var ch := UI.hbox(10)
	cv.add_child(ch)
	_chain_l = UI.label("0", 34, UI.TEXT, UI.display(700))
	_chain_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch.add_child(_chain_l)
	_mult_l = UI.label("x1.0", 34, UI.GOLD, UI.display(700))
	ch.add_child(_mult_l)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.12)
	bar_bg.custom_minimum_size = Vector2(0, 4)
	cv.add_child(bar_bg)
	_chain_bar = ColorRect.new()
	_chain_bar.color = UI.GOLD
	_chain_bar.size = Vector2(264, 4)
	bar_bg.add_child(_chain_bar)
	_chain_box.modulate.a = 0.0
	# pop-ups under the chain
	_pop = UI.vbox(2)
	_pop.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pop.position = Vector2(-200, 118)
	_pop.custom_minimum_size = Vector2(400, 0)
	_pop.alignment = BoxContainer.ALIGNMENT_BEGIN
	_pop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_pop)
	_warn_l = UI.label("", 30, UI.BAD, UI.display(700))
	_warn_l.set_anchors_preset(Control.PRESET_CENTER)
	_warn_l.position = Vector2(-200, -150)
	_warn_l.custom_minimum_size = Vector2(400, 0)
	_warn_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_warn_l)


func _popup(title: String, sub: String, col: Color) -> void:
	if _pop == null:
		return
	if _log:
		print("FWPOP %s %s  total %d chain %d x%.2f" % [title, sub, int(total), int(chain), mult])
	var h := UI.hbox(10)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var a := UI.label(title, 22, col, UI.display(700))
	var b := UI.label(sub, 20, UI.TEXT if col != UI.BAD else UI.BAD, UI.display(600))
	h.add_child(a)
	h.add_child(b)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pop.add_child(h)
	_pop.move_child(h, 0)
	while _pop.get_child_count() > 3:   # build 155: a fourth line reached down to the road
		var old := _pop.get_child(_pop.get_child_count() - 1)
		_pop.remove_child(old)
		old.queue_free()
	h.modulate.a = 0.0
	var tw := h.create_tween()
	tw.tween_property(h, "modulate:a", 1.0, 0.12)
	tw.tween_interval(1.8)
	tw.tween_property(h, "modulate:a", 0.0, 0.5)
	tw.tween_callback(h.queue_free)


var _hud_frame := -1
var _hud_dt := 0.0
func _update_hud(delta: float) -> void:
	if _score_l == null:
		return
	# once per drawn frame, not on every physics step (a changed label is re-shaped each time)
	_hud_dt += delta
	if Engine.get_process_frames() == _hud_frame:
		return
	_hud_frame = Engine.get_process_frames()
	delta = _hud_dt
	_hud_dt = 0.0
	_score_l.text = GameS.fmt_money(int(total))
	_sub_l.text = "Clean %s  ·  %d near misses" % [race.game.dist_text(streak), near_misses]
	_cash_l.text = "$" + GameS.fmt_money(cash())
	var show := chain > 0.0
	_chain_box.modulate.a = move_toward(_chain_box.modulate.a, 1.0 if show else 0.0, delta * 5.0)
	if show:
		_chain_l.text = GameS.fmt_money(int(chain))
		_mult_l.text = "x%.2f" % mult if fmod(mult * 4.0, 2.0) != 0.0 else "x%.1f" % mult
		_chain_bar.size.x = 264.0 * clampf(1.0 - chain_t / BANK_GAP, 0.0, 1.0)
	var warn := ""
	if _wrong > 0.6:
		warn = "WRONG WAY"
	elif _shoulder and player.speed_abs > 15.0:
		warn = "ON THE SHOULDER"
	elif not on_main and player.speed_abs > 3.0:
		warn = ""
	_warn_l.text = warn


## The pause screen's line: score, money, and any chase on.
func pause_line() -> String:
	var t := "%s points  ·  $%s  ·  clean %s" % [GameS.fmt_money(int(total)), GameS.fmt_money(cash()), race.game.dist_text(streak)]
	if police and police.state != police.IDLE:
		t += "\nPolice chase on (Heat %d): ending the drive now gives up the escape bonus" % police.heat
	return t


## Hitting a police car: as hitting traffic (freeway_police.gd).
func hit_police(rel: float) -> void:
	if rel > 6.0:
		_lose_chain("HIT POLICE")
	elif mult > 1.0:
		mult = maxf(1.0, mult - 1.0)
		_popup("CONTACT", "Multiplier down", UI.BAD)


## What the drive pays so far: the score, and any police escapes.
func cash() -> int:
	return score_cash() + chase_cash


func score_cash() -> int:
	var cls := str(race.cfg.get("cls", "D"))
	var k: float = float(GameS.CLASS_PAY.get(cls, 4000)) / 4000.0
	return int(total * PAY_RATE * k)


## An escape's payout (freeway_police.gd).
func add_chase_cash(amount: int) -> void:
	chase_cash += amount


# ---------------------------------------------------------------- end of the drive
## End drive (pause menu): bank the chain, pay out, show the results.
func finish() -> void:
	if _ended:
		return
	if chain > 0.0:
		_bank()
	_ended = true
	race.end_freeway()


func result() -> Dictionary:
	var lines := []
	var cruise_cash := int(cruise_pts * PAY_RATE * float(GameS.CLASS_PAY.get(str(race.cfg.get("cls", "D")), 4000)) / 4000.0)
	var all_cash := cash()
	var sc := score_cash()
	lines.append(["Clean cruising", cruise_cash])
	if sc - cruise_cash > 0:
		lines.append(["Near misses and chains", sc - cruise_cash])
	if chase_cash > 0:
		lines.append(["Police escapes (%d)" % police.escapes, chase_cash])
	return {"fw_score": int(total), "fw_cash": all_cash, "fw_lines": lines, "fw_near": near_misses, "fw_threads": threads,
		"fw_weaves": weaves, "fw_best_chain": best_chain, "fw_streak": best_streak, "fw_wrecks": wrecks, "fw_top": int(top_kmh),
		"distance": distance, "fw_escapes": police.escapes, "fw_busts": police.busts}


## The results card: the run in numbers, what it paid, and the way back.
func results_panel(out: Dictionary) -> Control:
	var bg := ColorRect.new()
	bg.color = Color(0.028, 0.035, 0.055, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.theme = UI.theme()
	var p := UI.panel(Vector4(34, 26, 34, 26))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.custom_minimum_size = Vector2(860, 0)
	bg.add_child(p)
	var v := UI.vbox(12)
	p.add_child(v)
	v.add_child(UI.caps(race.game.variant_name(race.cfg.variant), 13))
	var head := UI.hbox(16)
	v.add_child(head)
	var hv := UI.vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	hv.add_child(UI.heading("Drive over", 44))
	hv.add_child(UI.label("%s points  ·  %s driven" % [GameS.fmt_money(int(total)), race.game.dist_text(distance)], 17, UI.MUTED))
	var earned := int(out.get("earned", 0))
	var ev := UI.vbox(0)
	head.add_child(ev)
	ev.add_child(UI.caps("Earned", 13))
	var el := UI.label("$" + GameS.fmt_money(earned), 40, UI.GOLD, UI.display(700))
	ev.add_child(el)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var rows := [
		["Near misses", str(near_misses)], ["Best chain", GameS.fmt_money(best_chain)],
		["Threaded", str(threads)], ["Weaves", str(weaves)],
		["Longest clean run", race.game.dist_text(best_streak)], ["Top speed", race.game.speed_text(top_kmh)],
		["Crashes", str(wrecks)], ["Slipstream", "%.0f s" % drafts_t],
		["Police escapes", str(police.escapes)], ["Busted", str(police.busts)],
	]
	for r in rows:
		grid.add_child(UI.label(str(r[0]), 16, UI.MUTED))
		grid.add_child(UI.label(str(r[1]), 18, UI.TEXT, UI.body(600)))
	var lines: Array = out.get("lines", [])
	if not lines.is_empty():
		var lv := UI.vbox(4)
		v.add_child(lv)
		for ln in lines:
			var h := UI.hbox(10)
			var a := UI.label(str(ln[0]), 16, UI.TEXT)
			a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(a)
			var amt := int(ln[1])
			h.add_child(UI.label(("+$" if amt >= 0 else "-$") + GameS.fmt_money(absi(amt)), 16, UI.GOLD if amt >= 0 else UI.BAD, UI.body(600)))
			lv.add_child(h)
	for nt in out.get("notes", []):
		if str(nt).begins_with("New best") or str(nt).begins_with("Driver level"):
			v.add_child(UI.label(str(nt), 16, UI.GOOD, UI.body(600)))
	var bh := UI.hbox(12)
	v.add_child(UI.spacer(0, 4))
	v.add_child(bh)
	bh.add_child(UI.button("Drive again", func():
		race.game.start_freeway(str(race.cfg.get("time", "day"))), true, 220))
	bh.add_child(UI.button("Back to garage", func(): race._to_menu(), false, 220))
	UI.fade_in(bg, 0.25)
	return bg
