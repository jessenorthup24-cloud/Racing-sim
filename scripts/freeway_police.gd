extends Node
## Police chases on Freeway Loop (build 151). Patrol cars drive in the traffic with their lights
## off. Blow past one well over the limit, or crash near one, and its lights and siren come on:
## a pursuit.
##
## States: IDLE -> PURSUIT (any chasing unit within escape_distance and able to see you) ->
## COOLDOWN (out of range or out of sight: a countdown, 8 s at Heat 1, longer at higher Heat;
## seen again and it's back to PURSUIT) -> ESCAPED (the payout: a base reward by Heat, a bonus
## for the points scored during the chase, and a clean-escape bonus if you touched nothing) ->
## IDLE. BUSTED instead if you are held nearly stopped next to a unit for a few seconds: the
## chase bonus is lost, nothing else.
##
## Heat rises with time in the pursuit (high-speed near misses speed it up), from 1 to 3. Each
## step sends interceptors in from ahead, placed well up the road with their lights on so you see
## them coming; nothing is ever put behind you.
##
## The pursuit AI is fair: each unit has a top speed set by Heat against your car's own top speed
## (fixed for the chase, no rubber band), real acceleration, and a reaction delay before it
## swings into a gap. It only picks a lane it can see is clear far enough ahead and moves across
## at a limited rate, and it stays off the shoulders: threading a tight gap or using the
## shoulder makes it brake or go wide. A unit that hits traffic spins out for a moment.
##
## While in PURSUIT every point you score (cruising, near misses, chains) is multiplied.
##
## Everything to tune is exported below.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")

@export var chase_trigger_speed := 42.5            ## m/s you must pass a patrol at (95 mph); lower for slow cars, see _trigger_speed
@export var trigger_reach := 45.0                  ## metres from a patrol car that counts as passing it
@export var escape_distance := 300.0               ## metres from the nearest unit to start escaping
@export var cooldown_time: Array[float] = [8.0, 10.0, 12.5]   ## escape countdown by Heat
@export var heat_after: Array[float] = [40.0, 95.0]           ## seconds in pursuit to reach Heat 2 and 3
@export var cop_reaction_delay := 0.45             ## seconds before a unit swings into a gap it has picked
@export var cop_lateral_speed := 3.4               ## m/s a unit moves across the road
@export var cop_speed_factor: Array[float] = [0.95, 1.0, 1.04]   ## unit top speed, of your car's top speed, by Heat
@export var cop_accel: Array[float] = [5.2, 6.0, 7.0]         ## m/s2, by Heat
@export var max_units: Array[int] = [2, 3, 5]      ## units chasing at once, by Heat
@export var chase_multiplier: Array[float] = [1.5, 2.0, 3.0]  ## points multiplier in PURSUIT, by Heat
@export var heat_cash_rewards: Array[int] = [1500, 3500, 7500]  ## escape reward by Heat (class D; scaled by class like all freeway pay)
@export var near_miss_cash_rate := 0.06            ## dollars per point scored during the chase (class D)
@export var clean_escape_bonus := 1000             ## dollars for an escape without touching anything (class D)
@export var busted_time := 3.0                     ## seconds held nearly stopped by a unit
@export var patrol_count := 2                      ## patrol cars out in the traffic
@export var retrigger_wait := 12.0                 ## seconds after a chase ends before a new one can start
@export var lock_on := 6.0                         ## seconds a chase runs before you can start escaping

enum { IDLE, PURSUIT, COOLDOWN }

var race
var mode                 # freeway_mode.gd
var traffic              # freeway_traffic.gd
var player
var track
var state := IDLE
var heat := 0
var chase_t := 0.0
var heat_t := 0.0
var cool_left := 0.0
var chase_pts := 0.0     # points scored during this chase (after the multiplier)
var collided := false
var units: Array = []    # chasing
var cops: Array = []     # every police car
var escapes := 0
var busts := 0
var cash := 0            # escape money so far this drive
var nearest := 9999.0
var in_sight := false
var _bust_t := 0.0
var _wait := 0.0
var _scan := 0.0
var _player_top := 50.0
var _ray := PhysicsRayQueryParameters3D.new()
var _log := OS.get_environment("APEX_TEST") != ""
var _log_t := 0.0
var _test := OS.get_environment("APEX_COPS")   # test hook: "chase" starts one at once
var _lookback := OS.get_environment("APEX_COPLOOK") != ""   # test hook: the camera looks back at a close unit

# hud
# police radio (build 152): data/radio.json, one line at a time, music ducked under it
var _radio: AudioStreamPlayer
var _radio_lines := {}
var _radio_q: Array = []
var _radio_gap := 4.0
var _chatter_t := 22.0
var _radio_last := {}
var _cap: Label
var _cap_box: PanelContainer
var _cap_t := 0.0
var _ducked := false
const CHATTER_PAIRS := {2: 3, 6: 7}
var _wail: AudioStream
var _yelp: AudioStream
var _edge: ColorRect
var _edge_mat: ShaderMaterial
var _edge_a := 0.0
var _box: PanelContainer
var _state_l: Label
var _dist_l: Label
var _mult_l: Label
var _banner: PanelContainer
var _banner_tw: Tween

const EDGE_SHADER := """
shader_type canvas_item;
uniform float mode = 0.0;   // 1 pursuit, 2 cooldown
uniform float alpha = 0.0;
void fragment() {
	float down = 1.0 - UV.y;
	float t = TIME * 3.2;
	float a = step(0.5, fract(t));
	vec3 red = vec3(1.0, 0.1, 0.12);
	vec3 blue = vec3(0.15, 0.4, 1.0);
	vec3 c;
	float k;
	if (mode < 1.5) {
		// red on one half, blue on the other, swapping
		float left = step(UV.x, 0.5);
		c = mix(mix(blue, red, left), mix(red, blue, left), a);
		k = 0.75 + 0.25 * sin(TIME * 20.0);
	} else {
		c = mix(vec3(1.0, 0.72, 0.25), vec3(1.0), 0.25 + 0.25 * sin(TIME * 4.0));
		k = 0.6 + 0.3 * sin(TIME * 4.0);
	}
	COLOR = vec4(c, alpha * k * down * down);
}
"""


func setup(r, m) -> void:
	if OS.get_environment("APEX_HEATFAST") != "":
		heat_after = [8.0, 16.0]   # test hook: Heat climbs fast
	race = r
	mode = m
	traffic = m.traffic
	player = r.player
	track = r.track
	_ray.collision_mask = 1
	_ray.hit_back_faces = false
	var st: Dictionary = preload("res://scripts/perf.gd").stats(player.spec)
	_player_top = float(st.top_kmh) / 3.6
	traffic.cop_contact.connect(_on_cop_contact)
	_radio_setup()
	# patrol cars in white, interceptors in black, from the game's everyday road cars
	# build 152: the pack's police cars: patrol cars in traffic, interceptors and the pursuit car held back
	var patrols: Array = traffic.police_ids("patrol")
	var po: int = traffic.rng.randi() % patrols.size()
	patrols = patrols.slice(po) + patrols.slice(0, po)
	for k in patrol_count:
		cops.append(traffic.make_cop(patrols[k % patrols.size()]))
	var fast: Array = traffic.police_ids("interceptor")
	var fo: int = traffic.rng.randi() % fast.size()
	fast = fast.slice(fo) + fast.slice(0, fo)
	fast = fast.slice(0, 3) + traffic.police_ids("pursuit")
	for id in fast:
		var c = traffic.make_cop(id)
		c.reserve = true
		c.body.set_meta("interceptor", true)
		if str(traffic.police_data[id].role) == "pursuit":
			c.body.set_meta("pursuit", true)
		cops.append(c)
	# the first patrol car a little way up the road, so a chase is never far away
	var pc: Array = traffic._player_ci()
	var at_m := 520.0
	if _test in ["chase", "hold"]:
		at_m = 90.0
	elif _test == "behind":
		at_m = -70.0
	traffic._spawn(cops[0], int(pc[0]) + int(at_m / track.step), false)
	if _test in ["chase", "behind", "hold"]:
		await get_tree().create_timer(1.0).timeout
		var u = cops[0]
		if u.mode == 0:
			_start(u, "test")


func _trigger_speed() -> float:
	# a slow car can still get a chase going: never above 82% of its own top speed
	return minf(chase_trigger_speed, _player_top * 0.82)


func _cop_top() -> float:
	return clampf(_player_top * float(cop_speed_factor[clampi(heat - 1, 0, 2)]), 30.0, 95.0)


## Points scored now: the multiplier while the pursuit is on, and the chase's tally.
func chase_scale(pts: float) -> float:
	if state != PURSUIT:
		return pts
	var m := float(chase_multiplier[clampi(heat - 1, 0, 2)])
	chase_pts += pts * m
	return pts * m


func mult() -> float:
	return float(chase_multiplier[clampi(heat - 1, 0, 2)]) if state == PURSUIT else 1.0


func on_near_miss(relv: float) -> void:
	if state == PURSUIT and relv > 15.0:
		heat_t += 3.0


func on_player_crash() -> void:
	collided = true
	if state == IDLE and _wait <= 0.0:
		# a crash with a patrol car close enough to see it
		for c in cops:
			if c.mode == 0 and not c.pursuit and _same_side(c) and c.pos.distance_to(player.global_position) < 140.0 and _sees(c):
				_start(c, "crash")
				return


func on_player_touch() -> void:
	collided = true


# ---------------------------------------------------------------- per step
func step(delta: float) -> void:
	_wait = maxf(0.0, _wait - delta)
	for c in cops:
		if c.recover_t > 0.0:
			_recover(c, delta)
	for u in units.duplicate():
		if u.pursuit:
			_drive(u, delta)
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.12
		_look()
		if _test == "hold" and state == IDLE and _wait <= 0.0:
			# test hook (APEX_COPS=hold): a new chase as soon as one ends, from the nearest patrol car
			var best = null
			for c in cops:
				if c.mode == 0 and not c.pursuit and (best == null or c.dist_cam < best.dist_cam):
					best = c
			if best != null:
				_start(best, "test")
	match state:
		PURSUIT:
			chase_t += delta
			heat_t += delta
			if heat < 3 and heat_t > float(heat_after[heat - 1]):
				_heat_up()
			if not in_sight and chase_t > lock_on:
				state = COOLDOWN
				cool_left = float(cooldown_time[clampi(heat - 1, 0, 2)])
				_play("racing", "checkpoint", -10.0)
				radio("lost")
			# busted: held nearly stopped right next to a unit
			if player.speed_abs < 4.0 and nearest < 9.0:
				_bust_t += delta
				if _bust_t > busted_time:
					_bust()
			elif player.speed_abs < 2.0 and nearest < 150.0 and in_sight:
				# stopped dead with a unit watching: pulled over, a little slower
				_bust_t += delta * 0.6
				if _bust_t > busted_time:
					_bust()
			else:
				_bust_t = maxf(0.0, _bust_t - delta * 0.5)
		COOLDOWN:
			if in_sight:
				state = PURSUIT
				_play("racing", "position_down", -10.0)
				radio("regain")
			else:
				cool_left -= delta
				if cool_left <= 0.0:
					_escape()
	_hud(delta)
	_sirens()
	_radio_tick(delta)
	if _lookback and state == PURSUIT:
		race.look_back(nearest < 90.0)
	if _log:
		_log_t += delta
		if _log_t > 5.0:
			_log_t = 0.0
			var pat := ""
			for c in cops:
				if c.mode == 0 and not c.pursuit:
					var gp: float = traffic.gap_main(c.side, c.ci, float(traffic._player_ci()[0]))
					pat += " patrol side %d lane %d gap %.0f" % [c.side, c.lane, -gp * float(c.side) * float(c.side)]
			print("COPS state %s heat %d units %d nearest %.0f sight %s cool %.1f chase_pts %d cash %d escapes %d busts %d kmh %.0f trig %.0f%s" % [
				["IDLE", "PURSUIT", "COOLDOWN"][state], heat, units.size(), nearest, in_sight, cool_left, int(chase_pts), cash, escapes, busts, player.speed_abs * 3.6, _trigger_speed() * 3.6, pat])


## Who can see the player, how close they are, and patrol cars noticing someone flying past.
func _look() -> void:
	nearest = 9999.0
	in_sight = false
	var pp: Vector3 = player.global_position
	for u in units:
		var d: float = u.pos.distance_to(pp)
		if d < nearest:
			nearest = d
		if d < escape_distance and _sees(u):
			in_sight = true
	if state != IDLE:
		# drivers ahead of a siren move over to the right if they can (the polite ones)
		for u in units:
			if u.mode != 0:
				continue
			for o in traffic.side_lists[u.side]:
				if o.cop or o.heavy or o.lane >= 3 or o.polite < 0.45 or o.pending_lane >= 0 or absf(o.w - o.w_to) > 0.05:
					continue
				if absf(o.w - u.w) > 2.4:
					continue
				var d: float = traffic.gap_main(u.side, u.ci, o.ci)
				if d > 6.0 and d < 75.0 and traffic._lane_safe(o, o.lane + 1):
					traffic._start_change(o, o.lane + 1)
		# patrol cars that see you join in, up to this Heat's limit
		for c in cops:
			if c.mode == 0 and not c.pursuit and units.size() < int(max_units[clampi(heat - 1, 0, 2)]):
				if _same_side(c) and c.pos.distance_to(pp) < 180.0 and _sees(c):
					_join(c)
		return
	if _wait > 0.0:
		return
	# blow past a patrol car well over the limit
	for c in cops:
		if c.mode != 0 or c.pursuit or not _same_side(c):
			continue
		var rel: Vector3 = pp - c.pos
		if rel.length() > trigger_reach:
			continue
		var along: float = (player.linear_velocity - c.body.linear_velocity).dot(c.fwd)
		if player.speed_abs > _trigger_speed() and along > 4.0:
			_start(c, "speed")
			return


## On the player's carriageway (a unit across the median can't follow).
func _same_side(c) -> bool:
	var pm: Dictionary = traffic._player_main
	return not pm.is_empty() and int(pm.side) == c.side


func _sees(c) -> bool:
	var from: Vector3 = c.pos + Vector3(0, 1.6, 0)
	var to: Vector3 = player.global_position + Vector3(0, 1.0, 0)
	if from.distance_to(to) > escape_distance + 60.0:
		return false
	_ray.from = from
	_ray.to = to
	var hit: Variant = player.get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit.is_empty()


# ---------------------------------------------------------------- the chase
func _start(c, why: String) -> void:
	state = PURSUIT
	heat = 1
	chase_t = 0.0
	heat_t = 0.0
	chase_pts = 0.0
	collided = why == "crash"
	_bust_t = 0.0
	units.clear()
	_join(c)
	# a chirp, then the wail
	_one_shot(c, "siren_chirp", 0.0)
	radio("start", true)
	radio("ack")
	mode._popup("POLICE", "Heat 1  ·  lose them for the bonus", Color(1.0, 0.35, 0.35))
	if _log:
		print("COPS chase start (%s)" % why)


func _join(c) -> void:
	if c in units:
		return
	c.pursuit = true
	c.reserve = false
	c.mode = 0
	c.blink = 0
	c.hazard = false
	c.w_to = c.w
	c.pending_w = c.w
	c.react_t = 0.0
	c.lat_v = 0.0
	traffic.cop_lights(c, true)
	units.append(c)


func _release(c) -> void:
	c.pursuit = false
	if c.body.has_meta("interceptor"):
		c.reserve = true   # parked again once it's out of the way, and kept for the next chase
	traffic.cop_lights(c, false)
	if c.mode == 0:
		# back to normal driving in the nearest lane
		var aw: float = absf(c.w)
		var best := 0
		for k in 4:
			if absf(float(traffic.lane_c[k]) - aw) < absf(float(traffic.lane_c[best]) - aw):
				best = k
		c.lane = best
		c.w_to = traffic.lane_w(c.side, best)
		c.v_des = float(traffic.LANE_V[best]) * 0.93
		c.acc = 0.0
	units.erase(c)


func _heat_up() -> void:
	heat += 1
	heat_t = 0.0
	mode._popup("HEAT %d" % heat, "Units ahead  ·  x%.1f chase" % float(chase_multiplier[heat - 1]), Color(1.0, 0.35, 0.35))
	_play("racing", "final_lap", -6.0)
	radio("heat%d" % heat, true)
	# interceptors in from ahead, well up the road, lights on so you see them coming
	var n := 1 if heat == 2 else 2
	for k in n:
		_intercept()


func _intercept() -> void:
	var pm: Dictionary = traffic._player_main
	if pm.is_empty():
		return
	var order: Array = cops.duplicate()
	if heat >= 3:
		order.sort_custom(func(x, y): return x.body.has_meta("pursuit") and not y.body.has_meta("pursuit"))
	for c in order:
		if c.mode != -1 or not c.reserve:
			continue
		var side := int(pm.side)
		var dist := randf_range(650.0, 850.0)
		var ci: Variant = float(pm.ci) + float(side) * dist / track.step
		for tries in 16:
			if traffic._spawn(c, int(ci), true):
				if c.side == side:
					break
				traffic._park(c)   # it picked the other carriageway: try again
			ci += float(side) * 30.0 / track.step
		if c.mode == 0:
			c.v = 24.0
			_join(c)
			if _log:
				print("COPS interceptor in %.0f m ahead" % dist)
		return


func _escape() -> void:
	var k: float = float(GameS.CLASS_PAY.get(str(race.cfg.get("cls", "D")), 4000)) / 4000.0
	var base := int(float(heat_cash_rewards[clampi(heat - 1, 0, 2)]) * k)
	var nm := int(chase_pts * near_miss_cash_rate * k)
	var clean := int(float(clean_escape_bonus) * k) if not collided else 0
	var total := base + nm + clean
	cash += total
	escapes += 1
	mode.add_chase_cash(total)
	var lines := [["Heat %d" % heat, base], ["Chase points", nm]]
	if clean > 0:
		lines.append(["Clean escape", clean])
	_show_banner("ESCAPED!", lines, total, UI.GOOD)
	radio("escape", true)
	_play("racing", "cash_in", -4.0)
	if _log:
		print("COPS escaped heat %d: base %d chase %d clean %d total %d" % [heat, base, nm, clean, total])
	_end()


func _bust() -> void:
	busts += 1
	_show_banner("BUSTED", [["Chase bonus", -int(chase_pts * near_miss_cash_rate)]], 0, UI.BAD)
	_play("racing", "position_down", -4.0)
	radio("busted", true)
	if _log:
		print("COPS busted")
	_end()


## Reset mid-chase: the chase is given up (no teleporting out of a pursuit).
func abandon() -> void:
	if state == IDLE:
		return
	busts += 1
	_show_banner("CHASE ABANDONED", [["Chase bonus", -int(chase_pts * near_miss_cash_rate)]], 0, UI.BAD)
	_end()


func _end() -> void:
	for u in units.duplicate():
		_release(u)
	units.clear()
	state = IDLE
	heat = 0
	_wait = retrigger_wait


# ---------------------------------------------------------------- pursuit driving
## A unit chasing on a carriageway: speed and lane by itself, never through traffic.
func _drive(u, dt: float) -> void:
	if u.mode == 2:
		return
	var pm: Dictionary = traffic._player_main
	var top := _cop_top()
	var acc := float(cop_accel[clampi(heat - 1, 0, 2)])
	var v_t := top
	var want_w: float = u.w
	var same: Variant = not pm.is_empty() and int(pm.side) == u.side
	var gap := 9999.0
	if same:
		gap = traffic.gap_main(u.side, u.ci, float(pm.ci)) - (4.6 + u.length) * 0.5
		want_w = clampf(float(pm.w), traffic.lane_w(u.side, 0) if u.side > 0 else traffic.lane_w(u.side, 3), traffic.lane_w(u.side, 3) if u.side > 0 else traffic.lane_w(u.side, 0))
		if gap > 0.0:
			# behind: flat out, then close in on your speed
			if gap < 30.0:
				v_t = minf(top, float(pm.v) + gap * 0.55)
		else:
			# ahead (an interceptor): hold just in front of you, in your lane; if you stop, it stops
			var d := -gap
			var floor_v := float(pm.v) * 0.6 if float(pm.v) > 12.0 else 0.0
			v_t = clampf(float(pm.v) + (8.0 - d) * 0.4, floor_v, top) if d < 350.0 else 26.0
	else:
		v_t = 30.0
	# traffic in the way: a gap that is clear far enough ahead, picked after a reaction delay
	var look: Variant = 22.0 + u.v * 1.3
	var block := _blocker(u, u.w, look)
	if block.size() > 0:
		var bgap: float = block[0]
		if u.react_t <= 0.0 and absf(u.w_to - u.w) < 0.3:
			var pick := _clear_lane(u, want_w, look)
			if pick != 9999.0 and absf(pick - u.w) > 0.5:
				u.pending_w = pick
				u.react_t = cop_reaction_delay
		# until it's across: follow what's in front
		v_t = minf(v_t, float(block[1]) + maxf(bgap - 8.0, 0.0) * 0.45)
	elif u.react_t <= 0.0 and absf(want_w - u.w_to) > 1.0:
		# open road: drift across toward your line when the way across is clear
		var to := _lane_near(u, want_w)
		if _band_clear(u, to, -8.0, look):
			u.pending_w = to
			u.react_t = cop_reaction_delay
	if u.react_t > 0.0:
		u.react_t -= dt
		if u.react_t <= 0.0:
			u.w_to = u.pending_w
	# final approach: right onto your line
	if same and gap > 0.0 and gap < 12.0 and _band_clear(u, want_w, -2.0, gap + 4.0):
		u.w_to = float(pm.w)
	# longitudinal: real acceleration, a hard brake, a top speed fixed for the chase
	var a := clampf((v_t - u.v) * 1.6, -10.0, acc)
	u.v = clampf(u.v + a * dt, 0.0, top)
	u.acc = a
	u.brake = clampf(-a / 4.0, 0.0, 1.0) if a < -1.0 else 0.0
	# lateral: limited rate, eased
	var dw: float = u.w_to - u.w
	var lv := clampf(dw * 1.6, -cop_lateral_speed, cop_lateral_speed)
	u.lat_v = move_toward(u.lat_v, lv, dt * 6.0)
	u.w += u.lat_v * dt
	u.ci = traffic._ci(u.ci + float(u.side) * u.v * dt / track.step)
	traffic.steer_body(u, traffic.main_pose(u.side, u.ci, u.w), dt)


## The traffic vehicle in the band round w ahead: [gap, its speed], or [] when clear.
func _blocker(u, w: float, look: float) -> Array:
	var best := look
	var bv := 0.0
	var found := false
	for o in traffic.vehicles:
		if o == u or o.mode < 0:
			continue
		var ow: float
		var oci: float
		if o.mode == 0:
			if o.side != u.side:
				continue
			ow = o.w
			oci = o.ci
		elif o.mode == 2:
			var off := _offset(o.pos)
			if off.is_empty() or int(off[2]) != u.side:
				continue
			ow = off[1]
			oci = off[0]
		else:
			continue
		if absf(ow - w) > 2.4:
			continue
		var d: float = traffic.gap_main(u.side, u.ci, oci) - (o.length + u.length) * 0.5
		if d > -2.0 and d < best:
			best = d
			bv = o.v if o.mode == 0 else 0.0
			found = true
	return [best, bv] if found else []


func _offset(p: Vector3) -> Array:
	var i: int = track.nearest(p, 4)
	var w: float = (p - track.pts[i]).dot(track.right[i])
	if absf(w) > 24.0:
		return []
	return [float(i), w, 1 if w > 0.0 else -1]


func _band_clear(u, w: float, from: float, to: float) -> bool:
	for o in traffic.side_lists[u.side]:
		if o == u:
			continue
		if absf(o.w - w) > 2.4 and absf(o.w_to - w) > 2.4:
			continue
		var d: float = traffic.gap_main(u.side, u.ci, o.ci)
		if d > from - o.length and d < to + o.length:
			return false
	return true


func _lane_near(u, w: float) -> float:
	var best: float = traffic.lane_w(u.side, 0)
	for k in 4:
		var lw: float = traffic.lane_w(u.side, k)
		if absf(lw - w) < absf(best - w):
			best = lw
	return best


## The clear lane nearest the one it wants (the player's), or 9999 when every lane is blocked.
func _clear_lane(u, want: float, look: float) -> float:
	var lanes := []
	for k in 4:
		lanes.append(traffic.lane_w(u.side, k))
	lanes.sort_custom(func(a, b): return absf(a - want) + absf(a - u.w) * 0.6 < absf(b - want) + absf(b - u.w) * 0.6)
	for lw in lanes:
		if _band_clear(u, lw, -6.0, look):
			return lw
	return 9999.0


# ---------------------------------------------------------------- contact
func _on_cop_contact(c, other, rel: float) -> void:
	if other == player:
		collided = true
		if rel > 2.0:
			mode.hit_police(rel)
		if not c.pursuit:
			# rammed a patrol car: that's a chase
			if state == IDLE and _wait <= 0.0:
				_start(c, "rammed")
			elif state != IDLE:
				_join(c)
		elif rel > 16.0:
			_spin(c, 0.6)
		return
	if c.pursuit and other is RigidBody3D and other.has_meta("traffic") and rel > 6.0:
		# into the traffic: it loses it for a moment
		_spin(c, clampf(rel / 20.0, 0.3, 0.8))


func _spin(c, strength: float) -> void:
	if c.mode == 2:
		return
	units.erase(c)
	c.pursuit = false
	traffic._wreck(c, strength, false)
	c.recover_t = randf_range(2.2, 3.4)
	c.body.angular_velocity += Vector3(0, randf_range(-2.0, 2.0), 0)
	traffic.cop_lights(c, true, true)
	if state != IDLE:
		radio("spin")
	if _log:
		print("COPS unit spun out (%.2f)" % strength)


## After a spin: if it's on its wheels and on the carriageway, back into the chase.
func _recover(c, dt: float) -> void:
	c.recover_t -= dt
	if c.recover_t > 0.0:
		return
	c.recover_t = 0.0
	var b: RigidBody3D = c.body
	var off := _offset(b.global_position)
	if b.global_transform.basis.y.y < 0.7 or off.is_empty():
		traffic.cop_lights(c, false)
		return
	c.mode = 0
	c.side = int(off[2])
	c.ci = float(off[0])
	c.w = float(off[1])
	c.w_to = _lane_near(c, c.w)
	var hv: Vector3 = b.linear_velocity
	c.v = clampf(hv.length() * 0.6, 3.0, 20.0)
	c.fwd = track.fwd[int(off[0])] * float(c.side)
	b.gravity_scale = 0.0
	b.collision_mask = 2
	b.can_sleep = false
	b.sleeping = false
	b.angular_damp = 0.0
	b.linear_damp = 0.0
	c.hazard = false
	c.brake = 0.0
	if state != IDLE:
		_join(c)
	else:
		traffic.cop_lights(c, false)


# ---------------------------------------------------------------- police radio (build 152)
## Lines from data/radio.json (tools/gen_radio.py): chase calls and, between chases, patrol chatter.
## One at a time, a short gap between; an urgent call clears what was waiting. Music ducks under it.
func _radio_setup() -> void:
	var txt := FileAccess.get_file_as_string("res://data/radio.json")
	var d = JSON.parse_string(txt) if txt != "" else null
	if d is Dictionary:
		_radio_lines = d
	_radio = AudioStreamPlayer.new()
	_radio.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	_radio.volume_db = -3.0
	_radio.finished.connect(_radio_done)
	race.add_child(_radio)
	_wail = load("res://assets/sfx/traffic/siren_wail.ogg")
	_yelp = load("res://assets/sfx/traffic/siren_yelp.ogg")
	for st in [_wail, _yelp]:
		if st is AudioStreamOggVorbis:
			(st as AudioStreamOggVorbis).loop = true


## Queue a call; `urgent` drops whatever was waiting (a new chase event outranks old news).
func radio(ev: String, urgent := false) -> void:
	if not _radio_lines.has(ev) or float(race.game.setting("sfx")) <= 0.001:
		return
	if urgent:
		_radio_q.clear()
		_radio_gap = minf(_radio_gap, 0.4)
	if _radio_q.size() < 3 and not ev in _radio_q:
		_radio_q.append(ev)


func _radio_tick(delta: float) -> void:
	if _radio == null:
		return
	if _cap_box and _cap_t > 0.0:
		_cap_t -= delta
		_cap_box.modulate.a = clampf(_cap_t / 0.5, 0.0, 1.0)
	if state == IDLE:
		_chatter_t -= delta
		if _chatter_t <= 0.0:
			_chatter_t = randf_range(28.0, 62.0)
			if _radio_q.is_empty():
				radio("chatter")
	else:
		_chatter_t = maxf(_chatter_t, 25.0)
	if _radio.playing:
		return
	_radio_gap -= delta
	if _radio_gap > 0.0 or _radio_q.is_empty():
		return
	var ev: String = _radio_q.pop_front()
	if ev.begins_with("chatter#"):
		var pk := int(ev.get_slice("#", 1))
		var cp: Array = _radio_lines.get("chatter", [])
		if pk < cp.size():
			_radio_say(cp[pk])
		return
	var pool: Array = _radio_lines[ev]
	var i := randi() % pool.size()
	if pool.size() > 1 and i == int(_radio_last.get(ev, -1)):
		i = (i + 1) % pool.size()
	if ev == "chatter" and CHATTER_PAIRS.values().has(i):
		i = (i + 1) % pool.size()   # a reply never plays without its question
	_radio_last[ev] = i
	if ev == "chatter" and CHATTER_PAIRS.has(i):
		_radio_q.push_front("chatter#%d" % int(CHATTER_PAIRS[i]))
	_radio_say(pool[i])


func _radio_say(line: Dictionary) -> void:
	var st = load(str(line.file))
	if st == null:
		return
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = false
	_radio.stream = st
	_radio.play()
	if race.game.music and not _ducked:
		race.game.music.duck(true)
		_ducked = true
	if _cap:
		_cap.text = "%s:  %s" % ["DISPATCH" if str(line.who) == "dispatch" else "UNIT", str(line.text)]
		_cap_t = (st as AudioStream).get_length() + 1.2
		_cap_box.modulate.a = 1.0
		_cap_box.reset_size()


func _radio_done() -> void:
	# a chatter reply follows its question straight away
	if not _radio_q.is_empty() and str(_radio_q[0]).begins_with("chatter#"):
		var k := int(str(_radio_q.pop_front()).get_slice("#", 1))
		var pool: Array = _radio_lines.get("chatter", [])
		if k < pool.size():
			_radio_gap = 0.35
			await race.get_tree().create_timer(0.35).timeout
			if is_instance_valid(_radio) and not _radio.playing:
				_radio_say(pool[k])
				return
	_radio_gap = randf_range(1.0, 2.2)
	if _ducked and not race.get_tree().paused and race.game.music:
		race.game.music.duck(false)
		_ducked = false


## Pursuing units switch from the wail to the yelp when they're right on you (as real units do),
## and back to the wail once they drop away.
func _sirens() -> void:
	if _wail == null or _yelp == null:
		return
	var pp: Vector3 = player.global_position
	for u in units:
		var sp: AudioStreamPlayer3D = u.siren
		if sp == null or not sp.playing:
			continue
		var d: float = (u.body.global_position as Vector3).distance_to(pp)
		var want: AudioStream = sp.stream
		if d < 55.0:
			want = _yelp
		elif d > 85.0:
			want = _wail
		if want != sp.stream:
			sp.stream = want
			sp.play(randf() * 1.5)


# ---------------------------------------------------------------- sound and hud
func _play(folder: String, name: String, db: float) -> void:
	var sfx: Node = race.get_node_or_null("/root/Sfx")
	if sfx:
		sfx.ui(folder, name, db)


func _one_shot(c, name: String, db: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = load("res://assets/sfx/traffic/%s.ogg" % name)
	p.unit_size = 30.0
	p.max_distance = 600.0
	p.volume_db = db
	c.body.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func build_hud(root: Control) -> void:
	# the sirens bend in pitch as they close in and fall away (the camera tracks Doppler)
	if race.cam:
		race.cam.doppler_tracking = Camera3D.DOPPLER_TRACKING_PHYSICS_STEP
	_edge = ColorRect.new()
	_edge.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_edge.offset_bottom = 26
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = EDGE_SHADER
	_edge_mat = ShaderMaterial.new()
	_edge_mat.shader = sh
	_edge.material = _edge_mat
	root.add_child(_edge)
	root.move_child(_edge, 0)
	_box = UI.panel(Vector4(14, 8, 14, 10), Color(0.05, 0.055, 0.07, 0.62), 12)
	_box.position = Vector2(20, 168)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_box)
	var v := UI.vbox(0)
	_box.add_child(v)
	var h := UI.hbox(10)
	v.add_child(h)
	_state_l = UI.label("PURSUIT", 18, Color(1.0, 0.4, 0.4), UI.display(700))
	h.add_child(_state_l)
	_mult_l = UI.label("x1.5 CHASE", 18, UI.GOLD, UI.display(700))
	h.add_child(_mult_l)
	_dist_l = UI.label("", 15, UI.TEXT, UI.body(600))
	v.add_child(_dist_l)
	_box.modulate.a = 0.0
	# the chase's ending lands where the chase box was, on the left under the score, so the road
	# ahead stays clear (build 155: in the middle it covered the road just after an escape)
	_banner = UI.panel(Vector4(14, 8, 14, 10), Color(0.05, 0.055, 0.07, 0.72), 12)
	_banner.position = Vector2(20, 168)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.modulate.a = 0.0
	root.add_child(_banner)
	# the radio's words, small, in a dark strip under the status box
	_cap_box = UI.panel(Vector4(12, 6, 12, 7), Color(0.03, 0.04, 0.06, 0.72), 10)
	_cap_box.position = Vector2(20, 250)
	_cap_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cap_box.modulate.a = 0.0
	root.add_child(_cap_box)
	_cap = UI.label("", 14, Color(0.8, 0.88, 1.0), UI.body(600))
	_cap.custom_minimum_size = Vector2(460, 0)
	_cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cap_box.add_child(_cap)


func _dist_text(m: float) -> String:
	if race.game.setting("units") == "kmh":
		return "%d m" % int(m)
	return "%d ft" % int(m * 3.281)


var _hud_frame := -1
var _hud_dt := 0.0
var _state_col := -1
func _hud(delta: float) -> void:
	if _edge == null:
		return
	# once per drawn frame, not on every physics step
	_hud_dt += delta
	if Engine.get_process_frames() == _hud_frame:
		return
	_hud_frame = Engine.get_process_frames()
	delta = _hud_dt
	_hud_dt = 0.0
	var want := 0.0 if state == IDLE else (0.8 if state == PURSUIT else 0.55)
	_edge_a = move_toward(_edge_a, want, delta * 3.0)
	_edge_mat.set_shader_parameter("alpha", _edge_a)
	_edge_mat.set_shader_parameter("mode", 2.0 if state == COOLDOWN else 1.0)
	_box.modulate.a = move_toward(_box.modulate.a, 0.0 if state == IDLE else 1.0, delta * 4.0)
	# a new chase takes the place back from the last one's banner
	if state != IDLE and _banner.modulate.a > 0.0:
		if _banner_tw and _banner_tw.is_valid():
			_banner_tw.kill()
		_banner.modulate.a = move_toward(_banner.modulate.a, 0.0, delta * 4.0)
	if state == PURSUIT:
		_state_l.text = "HEAT %d" % heat
		if _state_col != PURSUIT:
			_state_col = PURSUIT   # a theme override change re-lays the label out: only when it changes
			_state_l.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
		_mult_l.text = "x%.1f CHASE" % mult()
		_mult_l.visible = true
		_dist_l.text = ("%s  ·  %s" % [_dist_text(nearest), "%d unit%s" % [units.size(), "" if units.size() == 1 else "s"]]) if nearest < 9000.0 else ""
		if _bust_t > 0.5:
			_dist_l.text = "PULL AWAY!  %.1f s" % maxf(busted_time - _bust_t, 0.0)
	elif state == COOLDOWN:
		_state_l.text = "ESCAPING  %.1f s" % maxf(cool_left, 0.0)
		if _state_col != COOLDOWN:
			_state_col = COOLDOWN
			_state_l.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
		_mult_l.visible = false
		_dist_l.text = "Heat %d  ·  stay out of sight" % heat


func _show_banner(title: String, lines: Array, total: int, col: Color) -> void:
	for ch in _banner.get_children():
		ch.queue_free()
	var v := UI.vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(v)
	var h := UI.hbox(10)
	v.add_child(h)
	h.add_child(UI.label(title, 22, col, UI.display(700)))
	if total > 0:
		h.add_child(UI.label("+$" + GameS.fmt_money(total), 22, UI.GOLD, UI.display(700)))
	var parts := []
	for ln in lines:
		var amt := int(ln[1])
		if amt == 0 and total > 0:
			continue
		parts.append("%s %s$%s" % [str(ln[0]), "+" if amt >= 0 else "-", GameS.fmt_money(absi(amt))])
	if total == 0:
		parts = ["Chase bonus lost"]
	var l := UI.label("  ·  ".join(parts), 14, UI.TEXT, UI.body(600))
	v.add_child(l)
	_banner.reset_size()
	if _banner_tw and _banner_tw.is_valid():
		_banner_tw.kill()
	_banner.modulate.a = 0.0
	_banner_tw = _banner.create_tween()
	_banner_tw.tween_property(_banner, "modulate:a", 1.0, 0.2)
	_banner_tw.tween_interval(3.5)
	_banner_tw.tween_property(_banner, "modulate:a", 0.0, 0.5)
	if _log:
		print("COPS banner %s %s" % [title, "  ·  ".join(parts)])
