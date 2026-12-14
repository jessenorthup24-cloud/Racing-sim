extends RefCounted
const Perf = preload("res://scripts/perf.gd")
## Drives a car round the racing line with a per-car speed profile built from that car's grip,
## power and downforce. Handles traffic: follows, picks a side to overtake, holds its line
## side by side, defends into braking zones, and recovers from spins.

const G := 9.81
const AIR := 1.225
var AI_PEAK := float(OS.get_environment("APEX_AIPEAK")) if OS.get_environment("APEX_AIPEAK") != "" else 0.25
var AI_BRK := float(OS.get_environment("APEX_AIBRK")) if OS.get_environment("APEX_AIBRK") != "" else 0.45

var car
var track
var name := ""
var skill := 0.9          # 0.8 .. 1.0, how close to the limit it drives
var aggression := 0.5     # 0..1, how readily it dives for a gap
var consistency := 0.9
var idx := 0
var s := 0.0
var lat := 0.0            # current lateral position from the centreline
var lat_off := 0.0        # wanted offset from the racing line
var lat_cmd := 0.0
var profile := PackedFloat32Array()
var stuck := 0.0
var flip_t := 0.0
var reverse_t := 0.0
var decide_t := 0.0
var mistake := 0.0
var mistake_t := 0.0
var blocked := 0.0
var rng := RandomNumberGenerator.new()
var active := false
var boost := 1.0
var respawns := 0
var rec := 0            # 1 while turning round after a spin or a hit (update 57)
var rec_t := 0.0         # seconds spent turning round
var rec_rev := false     # backing up, as in a three-point turn
var rec_still := 0.0     # seconds pushing without moving (a wall or a car in the way)
var rec_dir := 0         # which way the nose swings (+1 right, -1 left), chosen once
var rec_phase_t := 0.0   # seconds in the current forward or backing-up leg
var rec_wait := 0.0      # seconds spent waiting for traffic to pass
var turnarounds := 0     # test stat
var back_t := 0.0   # seconds spent facing backwards while moving (test stat)
var _trace := OS.get_environment("APEX_AITRACE") != ""
var _trace_a := int(OS.get_environment("APEX_AITRACE").get_slice(",", 0)) if OS.get_environment("APEX_AITRACE") != "" else 0
var _trace_b := int(OS.get_environment("APEX_AITRACE").get_slice(",", 1)) if OS.get_environment("APEX_AITRACE") != "" else 0
var spins := 0
var _spun := false
# personality (update 61). Jesse wanted rivals that feel like people: some brake later than they
# should and lock up, some run wide under pressure, some defend hard, and they race each other,
# not only you. Each driver gets three traits that only change how they drive (where they brake,
# how much room they leave, how hard they push for a place), never a scripted event.
var late_brake := 0.5     # how deep into a braking zone it goes when racing someone
var stubborn := 0.5       # how hard it defends: covers more, gives way later
var temper := 0.5         # how much a knock gets to it
var nemesis = null        # the driver it most wants to beat
var grudge := {}          # car -> 0..1, after being hit by that car, fades over about a minute
var _late := 0.0          # metres deeper than usual it is braking into this zone
var _zone := false        # inside a braking zone
var lock_t := 0.0         # brakes stamped on hard enough to lock the wheels
var lockups := 0          # test stats
var dives := 0
var _stamped := false
var wides := 0
var passes := 0
var _wide := false
var _ahead_id := 0
var form := 0.0           # a driver's pace wanders a little over a race: some laps they're on it
var form_to := 0.0
var form_t := 0.0
var chase := 0.0          # 0..1, closing on someone it wants to beat: pushing harder
# grudges that last (update 104): what it holds against you from earlier races and this one, and
# whether you are its nemesis, which has it hunting you: defending every time and diving for the
# inside. Neither touches its pace; that stays the car's and the driver's.
var vs_player := 0.0
var hunting := false
# learning from your laps (update 104): on bends where your best clean lap here brakes later than
# this driver would, it moves its braking point that share of the way toward yours, never later
# than its tyres can stop it. Apex speeds stay its own.
var learned := 0           # test stat: samples moved
var _drive_k := {}


func setup(c, t, sk: float, agg: float, seed_v: int) -> void:
	car = c
	track = t
	skill = sk
	aggression = agg
	rng.seed = seed_v
	consistency = clampf(0.75 + sk * 0.2 + rng.randf_range(-0.05, 0.05), 0.7, 0.99)
	react = clampf(0.5 - sk * 0.38 + rng.randf_range(-0.06, 0.12), 0.1, 0.55)
	var a01 := clampf(agg, 0.0, 1.0)
	late_brake = clampf(0.35 * a01 + rng.randf_range(0.0, 0.65), 0.0, 1.0)
	stubborn = clampf(0.3 * a01 + rng.randf_range(0.0, 0.7), 0.0, 1.0)
	temper = rng.randf()
	car.steer_assist = false
	car.stability_on = true
	car.allow_auto_reverse = false
	car.abs_on = true
	car.tc_on = true
	car.auto_gears = true
	idx = track.nearest(car.global_position)
	# keep the grid lane at the start and merge onto the line once moving
	lat_off = track.lateral(car.global_position, idx) - track.line[idx]
	lat_cmd = lat_off
	build_profile()


## Share of its grip a car has to turn with going over a crest
const CREST_GRIP := 0.55
## Share of smooth gravel's grip the AI plans on over a rough stage road (Dec 14)
const STAGE_BUMPS := 0.82


## Target speed at every sample along the racing line for this car.
func build_profile() -> void:
	var n: int = track.n
	var sp: Dictionary = car.spec
	var m: float = sp.mass
	var mu: float = sp.tire_mu * Perf.ARCADE_GRIP * (0.86 + 0.13 * skill) * float(track.grip)
	if track.gravel:
		mu *= STAGE_BUMPS   # a rough stage road: the tyres skip over it and grip less than smooth gravel
	var cl: float = 0.5 * AIR * sp.cl_a / m
	var cd: float = 0.5 * AIR * sp.cd_a / m
	var p: float = sp.power_kw * 1000.0 * 0.85
	var drive_frac := 1.0
	if sp.drive == "FWD":
		drive_frac = sp.weight_front * 0.9
	elif sp.drive == "RWD":
		drive_frac = (1.0 - sp.weight_front) * 1.1
	var r_w := 0.33
	for k in sp.wheels:
		r_w = sp.wheels[k][3]
	var gears: Array = sp.gears
	var v_gear: float = sp.redline * TAU / 60.0 * r_w / (sp.final_drive * float(gears[gears.size() - 1]))
	# racing line curvature from the circumradius of three points 6 m apart
	var kap := PackedFloat32Array()
	kap.resize(n)
	var k := 3
	for i in n:
		var a: Vector3 = track.line_point(i - k)
		var b: Vector3 = track.line_point(i)
		var c: Vector3 = track.line_point(i + k)
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var bc := Vector2(c.x - b.x, c.z - b.z)
		var ac := Vector2(c.x - a.x, c.z - a.z)
		var area := absf(ab.cross(ac)) * 0.5
		var den := ab.length() * bc.length() * ac.length()
		kap[i] = 4.0 * area / den if den > 1e-4 else 0.0
	var ks := PackedFloat32Array()
	ks.resize(n)
	for i in n:
		var mx := 0.0
		for j in range(-2, 3):
			mx = maxf(mx, kap[(i + j + n) % n])
		ks[i] = mx
	profile.resize(n)
	for i in n:
		var lim := v_gear
		var den := ks[i] - mu * cl
		if den > 1e-5:
			lim = minf(lim, sqrt(mu * G / den))
		profile[i] = lim
	# a crest or jump in a bend (Dec 14): over the top the car goes light and the tyres have little
	# to turn with, so a rally driver lifts for it rather than sliding wide off the far side
	for jp in track.jumps:
		var j: int = int(jp[0])
		for o in range(-4, 14):
			var q: int = (j + o + n) % n
			if ks[q] > 0.0015:
				profile[q] = minf(profile[q], sqrt(mu * G * CREST_GRIP / ks[q]))
	if track.p2p:
		# the hidden leg of a route is never driven: nothing on it to brake for (update 83)
		for i in n:
			if not track.live(i):
				profile[i] = v_gear
	_drive_k = {"cl": cl, "cd": cd, "p": p, "m": m, "mu": mu, "drive_frac": drive_frac, "v_gear": v_gear}
	_lim = profile.duplicate()
	profile = _passes(_lim, 0.86 + 0.1 * skill)


var _lim := PackedFloat32Array()


## The speed profile from each sample's cornering limit: accelerating out of every bend as the
## power and grip allow, and braking into the next at brake_eff of the tyres' grip.
func _passes(lim: PackedFloat32Array, brake_eff: float) -> PackedFloat32Array:
	var n: int = track.n
	var out := lim.duplicate()
	var cl: float = _drive_k.cl
	var cd: float = _drive_k.cd
	var p: float = _drive_k.p
	var m: float = _drive_k.m
	var mu: float = _drive_k.mu
	var drive_frac: float = _drive_k.drive_frac
	var ds: float = track.step
	for pass_i in 2:
		var cur := out[n - 1]
		for i in n:
			cur = minf(cur, out[i])
			out[i] = cur
			var down := cl * cur * cur
			var f := minf(p / maxf(cur, 2.0) / m, mu * (G + down) * drive_frac) - cd * cur * cur - 0.12
			cur = sqrt(maxf(0.0, cur * cur + 2.0 * f * ds))
	for pass_i in 2:
		var cur := out[0]
		for j in n:
			var i := n - 1 - j
			cur = minf(cur, out[i])
			out[i] = cur
			var dec := mu * (G + cl * cur * cur) * brake_eff + cd * cur * cur
			cur = sqrt(cur * cur + 2.0 * dec * ds)
	return out


## Learn from the player's best clean lap here (speed every 10 m of the lap, from race.gd): where
## the player carries more speed into a braking zone, move this driver's profile share of the way
## up toward it, capped by the same tyres braking at their full grip. Corners themselves (the
## cornering limit and the speed out of them) are unchanged, so it brakes later, nothing more.
func learn(vp: PackedFloat32Array, share: float) -> void:
	learned = 0
	if share <= 0.0 or vp.size() < 4 or _lim.is_empty():
		return
	var n: int = track.n
	var cap := _passes(_lim, 1.0)
	var step: float = track.step
	for i in n:
		var b := int(float(i) * step / 10.0)
		if b >= vp.size():
			break
		var v := float(vp[b])
		# only braking zones: the profile here is set by a bend ahead, not by power or the bend itself
		var braking: bool = profile[i] < float(_lim[i]) - 0.5 and profile[i] > profile[track.idx(i + 1)] + 0.01
		if not braking or v <= profile[i] + 0.3:
			continue
		var want := minf(profile[i] + share * (v - profile[i]), cap[i])
		if want > profile[i]:
			profile[i] = want
			learned += 1
	# smooth the joins: no step up the profile can ask for more than the brakes give back
	var cl: float = _drive_k.cl
	var cd: float = _drive_k.cd
	var mu: float = _drive_k.mu
	var cur := profile[0]
	for j in n:
		var i := n - 1 - j
		cur = minf(cur, profile[i])
		profile[i] = cur
		var dec := mu * (G + cl * cur * cur) + cd * cur * cur
		cur = sqrt(cur * cur + 2.0 * dec * step)


var race_t := 0.0
var _cars: Array = []
var react := 0.3          # start reaction time
var pressure := 0.0       # 0..1, someone right behind
var side_by_side := 0.0   # >0 we hold the inside of the next bend, <0 the outside
# racecraft (build 12): each driver has a line of their own that wanders a little, attacks with a
# late dive on the inside, and makes one defensive move per corner. Fair: no catch-up speed,
# no moving over on a car that is already alongside.
var wander := 0.0         # own line: metres off the racing line, drifts slowly
var wander_to := 0.0
var wander_t := 0.0
var attack_t := 0.0       # committed to a move up the inside: hold that line, don't defend
var defend_used := false  # one defensive move per approach
var defend_t := 0.0
var hp_prev := 0.0
var sat_t := 0.0          # how long the steering has been at the grip limit
var _prog_s := 0.0
var _prog_t := 0.0


func update(dt: float, cars: Array, race_on: bool) -> void:
	if race_on:
		race_t += dt
	if not race_on or race_t < react:
		# on the grid, and the moment it takes to react to the lights going out
		car.in_throttle = 0.0 if not race_on else 0.15
		car.in_brake = 1.0
		car.in_steer = 0.0
		return
	_cars = cars
	var pos: Vector3 = car.global_position
	idx = int(car.get_meta("track_idx", -1)) if car.has_meta("track_idx") else track.track_index(pos, idx, 20)
	s = track.progress(pos, idx)
	lat = track.lateral(pos, idx)
	var v: float = car.speed
	var n: int = track.n
	# -------- traffic awareness (decisions a few times a second)
	decide_t -= dt
	var follow_v := INF
	if decide_t <= 0.0:
		decide_t = 0.25
		_decide(cars)
	pressure = move_toward(pressure, 0.0, dt * 0.5)
	var chase_to := 0.0
	# braking soon for a bend: within stopping distance plus a margin the profile drops
	var brake_soon := profile[track.idx(idx + int((v * v / 16.0 + 20.0) / track.step))] < v - 3.0 or _zone
	side_by_side = 0.0
	# cars alongside: the racing line may swing across the road, but we never swing into a car
	var wall_r := INF
	var wall_l := -INF
	var bend := 0.0
	for k in range(6, 34, 4):
		bend += track.curv[track.idx(idx + k)]
	for o in cars:
		if o == car or o.ghost > 0.0 or car.ghost > 0.0:
			continue
		var ds := _gap(o)
		var olat: float = track.lateral(o.global_position, track.idx(idx + int(ds / track.step)))
		var dlat: float = olat - lat
		if ds < 0.0 and ds > -14.0 and absf(dlat) < 2.6:
			pressure = minf(1.0, pressure + dt * 1.5)
		if ds > 3.0 and ds < 45.0:
			# someone just up the road: a driver who wants that place pushes to close the gap
			chase_to = maxf(chase_to, clampf((45.0 - ds) / 30.0, 0.0, 1.0) * clampf((0.45 + 0.55 * aggression) * _fight(o) / 1.4, 0.0, 1.0))
		if ds > -3.0 and ds < 5.0 and absf(dlat) > 1.4 and absf(dlat) < 4.0 and absf(bend) > 0.05:
			# wheel to wheel into a bend: the inside car has the corner
			var inside := signf(-dlat) == signf(bend)
			side_by_side = 1.0 if inside else -1.0
		if ds > 0.0 and ds < 30.0 and (absf(dlat) < 2.3 or (ds < 14.0 and absf(dlat) < 3.0 and absf(bend) > 0.05)):
			# car ahead in our path: hold a gap that shrinks with speed difference
			var ov: float = o.speed
			# chasing on a straight it tucks in closer behind, which puts that driver under pressure;
			# coming up to a braking zone it drops back to its usual gap
			var tuck := 0.0 if brake_soon else 0.3 * chase
			var want := ov + (ds - 5.5 - maxf(v, 0.0) * 0.22 * (1.0 - tuck) - 4.0 * hp_prev) * 0.8
			follow_v = minf(follow_v, maxf(want, 0.0))
		if ds > -5.5 and ds < 7.0 and absf(dlat) < 5.0:
			if dlat > 0.0:
				wall_r = minf(wall_r, olat - 2.3)
			else:
				wall_l = maxf(wall_l, olat + 2.3)
		if absf(ds) < 6.5 and absf(dlat) < 2.9:
			# alongside: lean away so we do not lean on them
			var push := (2.9 - absf(dlat)) * (-signf(dlat) if dlat != 0.0 else 1.0)
			lat_off += push * dt * (2.5 - 1.0 * stubborn)
	# hairpins: single file on the racing line, no room for two abreast
	var hp := 0.0
	for k in range(0, 24, 3):
		hp = maxf(hp, absf(track.curv[track.idx(idx + k)]))
	hp = clampf((hp - 0.05) / 0.05, 0.0, 1.0)
	if hp > 0.0:
		lat_off = move_toward(lat_off, 0.0, dt * 2.5 * hp)
	lat_off = clampf(lat_off, -4.5, 4.5)
	chase = move_toward(chase, chase_to, dt * 0.5)
	# own line: a driver doesn't trace the ideal line to the centimetre
	wander_t -= dt
	if wander_t <= 0.0:
		wander_t = rng.randf_range(2.5, 6.0)
		var w := 0.3 + 0.8 * (1.0 - skill) + 0.35 * clampf(aggression, 0.0, 1.0)
		wander_to = rng.randf_range(-w, w)
	wander = move_toward(wander, wander_to, dt * 0.35)
	attack_t = maxf(0.0, attack_t - dt)
	defend_t = maxf(0.0, defend_t - dt)
	if defend_t <= 0.0 and absf(bend) < 0.03:
		defend_used = false
	if car.pit_cap >= 0.0:
		# pit lane: keep to the right-hand edge, out of the way
		lat_off = move_toward(lat_off, track.half[idx] - 2.2 - track.line[idx], dt * 3.0)
	# -------- steering: pure pursuit on the (offset) racing line
	var look := clampf(6.0 + absf(v) * 0.42, 8.0, 40.0)
	var ti: int = track.idx(idx + int(look / track.step))
	var half: float = track.half[ti]
	lat_cmd = move_toward(lat_cmd, lat_off, dt * 2.4)
	# in very tight hairpins keep a car's width off the inside kerb so long cars do not clip it
	var margin := 1.3 + 1.3 * clampf((absf(track.curv[ti]) - 0.04) / 0.05, 0.0, 1.0)
	# own line on the straights only: through a bend the car holds the racing line
	var calm := clampf(1.0 - absf(bend) * 8.0, 0.0, 1.0)
	var off := clampf(track.line[ti] + lat_cmd + wander * calm, -half + margin, half - margin)
	if wall_l > -INF or wall_r < INF:
		if wall_l > wall_r:
			off = (wall_l + wall_r) * 0.5
		else:
			var lo := maxf(wall_l, minf(lat, off))
			var hi := minf(wall_r, maxf(lat, off))
			off = (lo + hi) * 0.5 if lo > hi else clampf(off, lo, hi)
		off = clampf(off, -half + margin * 0.6, half - margin * 0.6)
	var tgt: Vector3 = track.pts[ti] + track.right[ti] * off
	var local: Vector3 = car.global_transform.affine_inverse() * tgt
	var alpha := atan2(local.x, -local.z)
	var wb: float = car.wheelbase
	var delta := atan(2.0 * wb * sin(alpha) / look)
	var lock := deg_to_rad(car.spec.steer_lock)
	# never ask for more angle than the front tyres can use at this speed
	var spd := maxf(absf(v), 4.0)
	var a_lat: float = car.spec.tire_mu * Perf.ARCADE_GRIP * G * (1.0 + 0.5 * AIR * car.spec.cl_a * spd * spd / (car.mass * G))
	var peak: float = deg_to_rad(9.0 if not car.spec.race else 6.5) * car.slip_scale * lerpf(1.0, car.GRAVEL_PEAK, car.on_gravel)   # smaller in the rain (build 82), wider on gravel
	var lim := clampf(atan(wb * a_lat / (spd * spd)) + peak * AI_PEAK, deg_to_rad(2.5), lock)
	# asking for more lock than the tyres have: the car is running wide, so lift and scrub speed
	if absf(delta) > lim and v > 8.0:
		sat_t = minf(sat_t + dt * clampf((absf(delta) - lim) / lim, 0.3, 1.0) * 2.0, 1.0)
	else:
		sat_t = maxf(sat_t - dt * 1.5, 0.0)
	delta = clampf(delta, -lim, lim)
	var steer := clampf(delta / lock, -1.0, 1.0)
	# turned round by a hit (update 56: Jesse saw a rival race backwards): the line is behind the
	# car, where the steering above comes out near zero, so the car kept rolling backwards down the
	# road. Turn hard toward the line instead, the other way while still rolling backwards, so the
	# nose swings round.
	if local.z > 0.0:
		var side := signf(local.x) if absf(local.x) > 0.05 else 1.0
		steer = side * (-1.0 if v < -1.0 else 1.0)
	# catch slides: steer into the yaw
	var vel_local: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
	var slip_ang := atan2(vel_local.x, maxf(-vel_local.z, 1.0))
	# only for a real slide (polish pass 2, build 28): a car cornering hard on grip runs a few
	# degrees of body slip, and catching that as a slide took most of the lock away in every fast
	# bend, so the cars ran wide into the wall. Now it takes the nose turning faster than the
	# steering asks, or the car well sideways.
	if v > 5.0 and absf(slip_ang) > 0.05:
		var yaw: float = (car.global_transform.basis.inverse() * car.angular_velocity).y
		var want := absf(v * tan(car.steer_angle) / maxf(wb, 1.0))
		var yaw_x := clampf((absf(yaw) - want * 1.15 - 0.05) / maxf(want * 0.3, 0.1), 0.0, 1.0)
		var big := clampf((absf(slip_ang) - 0.11) / 0.07, 0.0, 1.0)
		var os_amt := maxf(big, yaw_x * clampf((absf(slip_ang) - 0.05) / 0.04, 0.0, 1.0))
		steer += clampf(slip_ang * 1.4, -0.5, 0.5) * os_amt
	if not _spun and absf(slip_ang) > 1.1 and v > 5.0:
		spins += 1
	_spun = absf(slip_ang) > (0.7 if _spun else 1.1) and v > 3.0
	car.in_steer = clampf(steer, -1.0, 1.0)
	for o in grudge.keys():
		grudge[o] = float(grudge[o]) - dt / 60.0
		if grudge[o] <= 0.0 or not is_instance_valid(o):
			grudge.erase(o)
	# running wide: the steering asks for more than the tyres have (test stat)
	var off_line := absf(lat - (track.line[idx] + lat_cmd))
	if not _wide and sat_t > 0.5 and off_line > 1.6:
		wides += 1
	_wide = sat_t > 0.2 and off_line > (0.8 if _wide else 1.6)
	# -------- speed
	var ahead := int(clampf(v * 0.12, 1.0, 8.0) / track.step) + 1
	# a braking zone coming: decide once how late to brake into it. Racing someone for the place
	# (diving up the inside, covering it, wheel to wheel, or close to its nemesis or someone it has
	# a grudge with) a late braker goes deeper than it should. Sometimes that's a good move, and
	# sometimes the wheels lock and the car runs wide, which the tyres decide, not a script.
	var zone := profile[track.idx(idx + ahead + int(25.0 / track.step))] < v - 5.0
	if zone and not _zone:
		var racing := 0.0
		if attack_t > 0.0 or side_by_side != 0.0:
			racing = 1.0
		elif defend_t > 0.0 and pressure > 0.3:
			racing = 0.8
		else:
			for o in cars:
				if o == car or o.ghost > 0.0:
					continue
				var d := absf(_gap(o))
				if d < 12.0 and _fight(o) > 1.2:
					racing = 0.6
					break
		racing = maxf(racing, maxf(chase * 0.7, pressure * 0.6))
		# not with a car right in front in the same lane: there is nowhere to go but its gearbox
		if follow_v < INF and side_by_side == 0.0:
			racing = 0.0
		var p_late := racing * (0.15 + 0.55 * late_brake) + (1.0 - consistency) * 0.4 * (0.5 + pressure)
		# a late braker brakes a bit later into every bend anyway: quicker, and hard on the tyres
		_late = rng.randf_range(4.0, 6.0 + 12.0 * late_brake) if rng.randf() < p_late else 2.5 * late_brake * rng.randf_range(0.6, 1.2)
		_stamped = false
		if _late > 3.5:
			dives += 1
	elif not zone and _zone:
		_late = 0.0
	_zone = zone
	var vt := profile[track.idx(idx + ahead)]
	if _late > 0.0:
		# braking that many metres later: the speed it could still shed in the extra distance
		vt = sqrt(vt * vt + 2.0 * 8.5 * _late)
	vt *= (0.9 + 0.1 * skill) * boost
	# worn tyres: corner speed goes with the square root of grip
	vt *= sqrt(car.tyre_grip())
	# off the line costs grip
	vt *= 1.0 - clampf(absf(lat_cmd) - 1.5, 0.0, 4.0) * 0.015
	# off the line in a hairpin the radius shrinks fast
	vt *= 1.0 - hp * clampf(absf(lat_cmd), 0.0, 3.0) * 0.05
	vt *= 1.0 - 0.12 * sat_t
	# pushing: a little more speed through the bends while it chases, once it has a clear run
	if follow_v == INF:
		vt *= 1.0 + 0.02 * chase
	# form: on it for a while, then off it a bit
	form_t -= dt
	if form_t <= 0.0:
		form_t = rng.randf_range(8.0, 20.0)
		form_to = rng.randf_range(-1.0, 1.0) * (0.006 + 0.01 * (1.0 - consistency))
	form = move_toward(form, form_to, dt * 0.001)
	vt *= 1.0 + form
	hp_prev = hp
	if mistake_t > 0.0:
		mistake_t -= dt
		vt *= mistake
	elif rng.randf() < dt * (1.0 - consistency) * 0.25 * (1.0 + 3.0 * pressure + 1.5 * chase):
		mistake_t = rng.randf_range(0.6, 1.6)
		mistake = rng.randf_range(0.82, 0.95) if rng.randf() < 0.7 else rng.randf_range(1.03, 1.07)
	if side_by_side > 0.0:
		# alongside on the inside: brake a touch later, a stubborn one later still
		vt *= 1.0 + 0.02 * clampf(aggression, 0.0, 1.0) + 0.015 * stubborn
	elif side_by_side < 0.0:
		# on the outside: most concede rather than crash, a stubborn one tries round the outside
		vt *= 0.965 + 0.025 * stubborn
	if follow_v < vt and side_by_side == 0.0:
		# a car has come across in front: forget the late dive and brake for it
		_late = 0.0
	vt = minf(vt, follow_v)
	if car.pit_cap >= 0.0:
		vt = minf(vt, car.pit_cap)
	var err := vt - v
	var thr := 0.0
	var brk := 0.0
	if err > 0.0:
		thr = clampf(0.35 + err * 0.4, 0.0, 1.0)
	elif err < -0.6:
		brk = clampf(-err * AI_BRK, 0.0, 1.0)
	else:
		thr = 0.25
	# braked late: it stamps on the pedal and, if it has left it too late, the wheels lock (the ABS
	# is a car's, but a late braker stamps through it for a moment)
	if _late > 3.5 and err < -1.5 and v > 12.0:
		brk = 1.0
		if not _stamped:
			# the moment it stamps on the pedal: the later it left it, the likelier the wheels lock
			_stamped = true
			if rng.randf() < 0.25 + 0.5 * clampf(_late / 18.0, 0.0, 1.0) * (1.2 - skill * 0.5):
				lock_t = rng.randf_range(0.3, 0.7)
				lockups += 1
	if lock_t > 0.0:
		lock_t -= dt
		if OS.get_environment("APEX_LOCKDBG") != "" and Engine.get_physics_frames() % 6 == 0:
			print("LOCK %s v %.0f skid %.2f slip %.2f" % [name, v * 3.6, car.skid, car.slip_max])
		brk = 1.0
		thr = 0.0
		car.abs_on = lock_t <= 0.0
	else:
		car.abs_on = true
	# sliding: ease off
	if car.slip_max > 1.6:
		thr *= 0.5
	if absf(car.in_steer) > 0.85 and v > 12.0:
		thr *= 0.75
	car.in_throttle = thr
	car.in_brake = brk
	car.in_handbrake = 0.0
	if race_on and car.nos_left > 0 and car.nos_t <= 0.0 and thr > 0.95 and brk == 0.0 and rec == 0:
		_nitrous(dt, v)
	if _trace and Engine.get_physics_frames() % 15 == 0 and idx >= _trace_a and idx <= _trace_b:
		print("TR %s idx %d lat %+.1f line %+.1f off %+.1f latoff %+.1f wander %+.1f v %.0f vt %.0f steer %+.2f slip %+.2f wl %.1f wr %.1f" % [name, idx, lat, track.line[idx], off, lat_off, wander, v * 3.6, vt * 3.6, car.in_steer, slip_ang, wall_l, wall_r])
	if race_on:
		# facing against the track while moving (test stat)
		var fw: Vector3 = -car.global_transform.basis.z
		if fw.dot(track.fwd[track.idx(idx)]) < -0.3 and car.linear_velocity.length() > 3.0:
			back_t += dt
			if OS.get_environment("APEX_BACKDBG") != "" and Engine.get_physics_frames() % 30 == 0:
				print("BACK %s t%.1f s%.0f v %.1f gear %d thr %.2f brk %.2f steer %.2f rev %s rec %d" % [name, race_t, s, v, car.gear, car.in_throttle, car.in_brake, car.in_steer, car.force_reverse, rec])
		if car.pit_cap < 0.0 and _turn_round(dt, v, cars):
			return
	_recover(dt, v)


## Nitrous (build 82): opened on a straight long enough to use the whole bottle, at full throttle
## and pointing down the road. Not at a fixed spot: a driver chasing someone or being chased goes
## for it sooner, and one that is sliding or sat at the grip limit waits.
## After the finish of a point to point route (update 83): ease off, move over to one side of
## the run-off and come to a stop short of the closed road. slot: which side and how far along.
func park(dt: float, slot: int) -> void:
	var pos: Vector3 = car.global_position
	idx = track.track_index(pos, idx, 20)
	var v: float = car.speed
	var side := -1.0 if slot % 2 == 0 else 1.0
	var stop_i: int = track.b1 - 1 - int((22.0 + floorf(slot / 2.0) * 11.0) / track.step)
	var togo: float = float(track.idx(stop_i - idx)) * track.step
	if togo > track.length * 0.5:
		togo = 0.0
	var vt := clampf(sqrt(2.0 * 3.0 * togo), 0.0, 22.0)
	var ti: int = track.idx(idx + int(maxf(10.0, v * 0.8) / track.step))
	var tgt: Vector3 = track.pts[ti] + track.right[ti] * side * maxf(float(track.half[ti]) - 2.4, 0.0)
	var local: Vector3 = car.global_transform.affine_inverse() * tgt
	var alpha := atan2(local.x, -local.z)
	var lock := deg_to_rad(car.spec.steer_lock)
	car.in_steer = clampf(atan(2.0 * car.wheelbase * sin(alpha) / maxf(10.0, v * 0.8)) / lock, -1.0, 1.0)
	if v > vt + 1.0:
		car.in_throttle = 0.0
		car.in_brake = clampf((v - vt) / 8.0, 0.2, 1.0)
	elif v < vt - 2.0 and togo > 4.0:
		car.in_throttle = 0.35
		car.in_brake = 0.0
	else:
		car.in_throttle = 0.0
		car.in_brake = 0.15 if togo > 4.0 else 1.0


func _nitrous(dt: float, v: float) -> void:
	if race_t < 3.0 or sat_t > 0.05 or car.slip_max > 1.0 or absf(car.in_steer) > 0.35:
		return
	# the road over the next three and a half seconds must be no slower than now
	var reach: float = v * float(car.NOS_TIME) + 30.0
	var n: int = int(reach / float(track.step))
	for k in range(1, 6):
		if profile[track.idx(idx + n * k / 5)] < v + 4.0:
			return
	var urge := 0.35 + 0.5 * aggression + 1.2 * chase + 0.8 * pressure
	if rng.randf() < dt * urge:
		car.fire_nos()


## Turning round after a spin or a hit (update 57). Jesse wanted rivals that sort themselves out
## the way a driver would, not ones put back on the road by a rule. A car pointing well away from
## the way the race goes (more than about 65 degrees) does what a driver does:
## - still rolling backwards fast: off the throttle, a little brake and the wheel turned so the
##   nose swings round (the car turns the opposite way to its steering while rolling backwards);
## - slow: a three-point turn. Forward on full lock while the road ahead has room, back up on the
##   opposite lock when it runs out or something is in the way, and forward again;
## - before pulling across the road it waits for cars coming up fast behind, and it won't back
##   into a car.
## It hands back to the normal driving once the nose points within 30 degrees of the road. Only a
## car still pointing the wrong way after 20 seconds is put back on the road, as a last resort.
func _turn_round(dt: float, v: float, cars: Array) -> bool:
	var fw: Vector3 = -car.global_transform.basis.z
	fw.y = 0.0
	if fw.length() < 0.2:
		return false
	fw = fw.normalized()
	var tf: Vector3 = track.fwd[track.idx(idx)]
	var e := atan2(fw.cross(tf).dot(Vector3.UP), fw.dot(tf))   # > 0: the road goes off to the left
	var ae := absf(e)
	if rec == 0:
		if ae > deg_to_rad(65.0) and (absf(v) < 12.0 or ae > deg_to_rad(110.0)):
			rec = 1
			rec_t = 0.0
			rec_rev = false
			rec_still = 0.0
			rec_wait = 0.0
			rec_dir = 0
			rec_phase_t = 0.0
			turnarounds += 1
		else:
			return false
	if ae < deg_to_rad(30.0) and (v > -1.0 or not car.force_reverse):
		rec = 0
		car.force_reverse = false
		_prog_t = 0.0
		_prog_s = s
		return false
	rec_t += dt
	# flipped, or still at it long after any driver would have managed: last resort
	var up: Vector3 = car.global_transform.basis.y
	flip_t = flip_t + dt if up.y < 0.35 else 0.0
	if flip_t > 1.5 or rec_t > 20.0:
		if OS.get_environment("APEX_AIDBG") != "":
			print("RECFAIL %s t%.0f flip %.1f rec_t %.1f" % [name, race_t, flip_t, rec_t])
		rec = 0
		respawn()
		return true
	stuck = 0.0
	_prog_t = 0.0
	_prog_s = s
	# which way to swing the nose, chosen once: the short way round, or, pointing nearly straight
	# back, toward the side of the road with more room (a U-turn sweeps across the road)
	var rt: Vector3 = track.right[idx]
	var half_w: float = track.half[idx]
	var c := fw.dot(rt)
	if rec_dir == 0:
		if ae < deg_to_rad(140.0):
			rec_dir = -1 if e > 0.0 else 1
		else:
			var want_lat := -signf(lat) if absf(lat) > 0.3 else 1.0
			var car_rt: Vector3 = car.global_transform.basis.x
			rec_dir = 1 if car_rt.dot(rt) * want_lat > 0.0 else -1
	var turn := float(rec_dir)   # forward steering that swings the nose round
	car.in_handbrake = 0.0
	if v < -4.0 and not car.force_reverse:
		# rolling backwards from the spin: let it roll, wheel over, and swing round
		car.in_throttle = 0.0
		car.in_brake = 0.25
		car.in_steer = -turn
		return true
	# what is around: a car close behind the tail, and traffic coming up the road
	var car_behind := false
	var traffic := false
	var me: Vector3 = car.global_position
	for o in cars:
		if o == car:
			continue
		var d: Vector3 = o.global_position - me
		if d.length() < 7.0 and d.dot(fw) < -1.0:
			car_behind = true
		var ds := _gap(o)
		if ds < -4.0 and ds > -45.0 and float(o.speed) > 8.0:
			var olat: float = track.lateral(o.global_position, track.idx(idx + int(ds / track.step)))
			# heading for the part of the road we are about to cross
			if absf(olat - lat) < 6.0 or float(o.speed) * 1.4 > -ds:
				traffic = true
	# pushing but not moving: a wall or a car is in the way, so go the other way
	if absf(v) < 0.4 and car.in_throttle > 0.2 and rec_phase_t > 1.0:
		rec_still += dt
	else:
		rec_still = maxf(0.0, rec_still - dt)
	rec_phase_t += dt
	# nose and tail against the road's edges: forward until the nose nears the edge it is heading
	# for, back until the tail nears the other one
	var edge := half_w - 1.1
	var lat_nose := lat + c * 2.3
	var lat_tail := lat - c * 2.3
	if rec_phase_t > 0.5:
		if rec_rev:
			var tail_edge := (c < -0.1 and lat_tail > edge) or (c > 0.1 and lat_tail < -edge)
			if tail_edge or car_behind or rec_still > 1.0 or ae < deg_to_rad(55.0) or rec_phase_t > 3.0:
				rec_rev = false
				rec_still = 0.0
				rec_phase_t = 0.0
		else:
			var nose_edge := (c > 0.1 and lat_nose > edge) or (c < -0.1 and lat_nose < -edge)
			if (nose_edge and ae > deg_to_rad(45.0)) or rec_still > 1.0:
				if not car_behind:
					rec_rev = true
					rec_still = 0.0
					rec_phase_t = 0.0
	if OS.get_environment("APEX_RECDBG") != "" and int(rec_t * 2.0) != int((rec_t - dt) * 2.0):
		print("REC %s t%.1f e %.0f v %.1f rev %s dir %d nose %.1f tail %.1f behind %s traffic %s wait %.1f still %.1f lat %.1f half %.1f" % [name, race_t, rad_to_deg(e), v, rec_rev, rec_dir, lat_nose, lat_tail, car_behind, traffic, rec_wait, rec_still, lat, half_w])
	if traffic and rec_wait < 6.0 and v < 3.0:
		# hold still and let them by
		rec_wait += dt
		car.force_reverse = false
		car.in_throttle = 0.0
		car.in_brake = 1.0
		car.in_steer = turn if not rec_rev else -turn
		return true
	# still rolling the old way: stop first, wheel already over for the next leg
	if (rec_rev and v > 0.6) or (not rec_rev and v < -0.6):
		car.force_reverse = false
		car.in_throttle = 0.0
		car.in_brake = 1.0
		car.in_steer = -turn if rec_rev else turn
		rec_phase_t = minf(rec_phase_t, 0.3)
		return true
	# pointing well enough down the road with room ahead: the normal driving takes it from here
	if not rec_rev and ae < deg_to_rad(50.0) and absf(lat_nose) < edge:
		rec = 0
		_prog_t = 0.0
		_prog_s = s
		return false
	var limit := 3.5 if rec_rev else 6.0
	var thr := 0.6 if absf(v) < limit else 0.0
	car.force_reverse = rec_rev
	car.in_throttle = thr
	car.in_brake = 0.0 if absf(v) < limit + 1.5 else 0.4
	car.in_steer = -turn if rec_rev else turn
	return true


## How much this driver wants to beat that car: more for its nemesis and for whoever knocked it.
func _fight(o) -> float:
	var f := 1.0
	if o == nemesis:
		f += 0.5
	if vs_player > 0.0 and o != null and o.is_player:
		f += vs_player * (0.5 + 0.6 * temper)
	f += float(grudge.get(o, 0.0)) * (0.4 + 0.8 * temper)
	return f


## Hit by another car (from the race): it remembers who did it for a while.
func on_hit(o, strength: float) -> void:
	if o == null or o == car or not is_instance_valid(o):
		return
	grudge[o] = minf(1.0, float(grudge.get(o, 0.0)) + clampf(strength * 4.0, 0.15, 0.6))


func _gap(o) -> float:
	# the race finds every car's place on the track each physics step (track_idx); searching for it
	# again here, for every rival from every rival, was most of the AI's time (perf pass, build 80)
	var oi: int = int(o.get_meta("track_idx", -1))
	if oi < 0:
		oi = track.track_index(o.global_position, idx, 30)
	var os: float = track.progress(o.global_position, oi)
	var d := os - s
	if d > track.length * 0.5:
		d -= track.length
	elif d < -track.length * 0.5:
		d += track.length
	return d


func _decide(cars: Array) -> void:
	# choose a side for the car in front if it is slower; else drift back to the line
	var best_ds := INF
	var target = null
	for o in cars:
		if o == car or o.ghost > 0.0:
			continue
		var ds := _gap(o)
		if ds > 0.0 and ds < 40.0 and ds < best_ds:
			var olat: float = track.lateral(o.global_position, track.idx(idx + int(ds / track.step)))
			if absf(olat - lat) < 3.2:
				best_ds = ds
				target = o
	# passes made (test stat): the car that was just ahead is now just behind
	if _ahead_id != 0:
		var prev = instance_from_id(_ahead_id)
		if prev != null and is_instance_valid(prev):
			var pg := _gap(prev)
			if pg < 0.0 and pg > -12.0:
				passes += 1
				_ahead_id = 0
	if target != null:
		_ahead_id = target.get_instance_id()
	elif _ahead_id != 0:
		var prev2 = instance_from_id(_ahead_id)
		if prev2 == null or not is_instance_valid(prev2) or absf(_gap(prev2)) > 25.0:
			_ahead_id = 0
	var fight := _fight(target) if target != null else 1.0
	var agg := clampf(aggression * fight, 0.0, 1.3)
	# hairpins and chicanes are single file: queue through them and try again after
	var tight_zone := target != null and (_tight(idx + 6) or _tight(idx + int(best_ds / track.step)))
	if target != null and not tight_zone and car.speed > target.speed - 2.5 + (1.0 - agg) * 3.0:
		var ti: int = track.idx(idx + int(best_ds / track.step))
		var half: float = track.half[ti]
		var olat: float = track.lateral(target.global_position, ti)
		var line_here: float = track.line[ti]
		var room_r := half - olat - 1.3
		var room_l := olat + half - 1.3
		# prefer the inside of the next bend
		var c := 0.0
		for k in range(4, 40, 4):
			c += track.curv[track.idx(ti + k)]
		var pref := 1.0 if c > 0.0 else -1.0
		var side := pref
		if (pref > 0.0 and room_r < 2.6) or (pref < 0.0 and room_l < 2.6):
			side = -pref
		var room := room_r if side > 0.0 else room_l
		if room >= 2.4:
			var want := olat + side * 2.9 - line_here
			lat_off = clampf(want, -half + 1.3 - line_here, half - 1.3 - line_here)
			blocked = 0.0
			# a braking zone just ahead and we're on the inside of it: commit to the dive
			var v_now: float = car.speed
			# hold the inside line into it rather than drifting back to the racing line
			var v_bend := profile[track.idx(idx + int(45.0 / track.step))]
			if race_t > 20.0 and room >= 3.0 and side == pref and best_ds < 22.0 and v_bend < v_now * 0.85 and rng.randf() < 0.35 + 0.6 * agg:
				attack_t = 2.2
		else:
			blocked += 0.25
	elif attack_t <= 0.0:
		# back towards its own line, without snapping onto it
		lat_off = move_toward(lat_off, 0.0, 0.25 * (0.5 + 0.5 * (1.0 - aggression)))
	# defend: one move per corner. Into a braking zone, cover the inside; on a straight, move to
	# the side the car behind has pulled out to, but never once it is already alongside.
	if defend_used or attack_t > 0.0 or target != null or _tight(idx + 8):
		return
	var threat = null
	var t_ds := -INF
	for o in cars:
		if o == car or o.ghost > 0.0:
			continue
		var ds := _gap(o)
		if ds < -6.0 and ds > -16.0 and ds > t_ds:
			threat = o
			t_ds = ds
	# only a car that is coming at us, and not one about to run into the back of us
	if threat == null or threat.speed < car.speed - 2.0 or threat.speed > car.speed + 6.0:
		return
	# hunting you: it covers every move you make; anyone else only sometimes
	if not (hunting and threat.is_player) and rng.randf() > 0.2 + 0.45 * clampf(aggression, 0.0, 1.0) + 0.35 * stubborn:
		return
	var c2 := 0.0
	for k in range(8, 40, 4):
		c2 += track.curv[track.idx(idx + k)]
	var here: float = track.line[idx]
	var hw: float = track.half[idx] - 1.6
	if absf(c2) > 0.08:
		# cover the inside of the coming bend
		lat_off = clampf(lat_off + signf(c2) * (1.6 + 1.2 * stubborn), -hw - here, hw - here)
	else:
		var tl: float = track.lateral(threat.global_position, track.idx(idx + int(t_ds / track.step)))
		var dl: float = tl - lat
		if absf(dl) < 1.2:
			return
		lat_off = clampf(lat_off + signf(dl) * (1.1 + 0.8 * stubborn), -hw - here, hw - here)
	defend_used = true
	defend_t = 4.0


func _recover(dt: float, v: float) -> void:
	if car.pit_cap >= 0.0:
		# slow or stopped on purpose in the pits
		stuck = 0.0
		_prog_t = 0.0
		_prog_s = s
		car.force_reverse = false
		return
	var up: Vector3 = car.global_transform.basis.y
	if up.y < 0.35:
		flip_t += dt
	else:
		flip_t = 0.0
	if race_t > 6.0 and ((absf(v) < 1.5 and car.in_throttle > 0.3) or (car.force_reverse and stuck > 0.0)):
		stuck += dt
	elif v > 3.0:
		stuck = maxf(0.0, stuck - dt * 2.0)
	# nose in a wall or a car: back out, steering away, then try forward again; each try takes 3.6 s
	var cyc := fmod(stuck, 3.6)
	if stuck > 1.6 and cyc > 1.6 and cyc < 3.4 or (stuck > 1.6 and stuck < 3.4):
		# back out of the wall, steering away from it
		car.force_reverse = true
		car.in_throttle = 0.7
		car.in_brake = 0.0
		car.in_steer = signf(lat) * 0.9 * (1.0 if int(stuck / 3.6) % 2 == 0 else -0.6)
	else:
		car.force_reverse = false
	# put back on the road only after three tries at backing out (update 57: was after one)
	if stuck > 12.0 or flip_t > 1.5:
		respawn()
		return
	# whatever the cause (wedged in a pile-up, rocking between reverse and drive), a car that
	# has gained under 15 m of track in 12 s goes back on the road just past the jam (update 57:
	# was 25 m in 7 s; the car now gets longer to sort itself out first)
	_prog_t += dt
	if _prog_t >= 12.0:
		var gained := fposmod(s - _prog_s, track.length)
		if gained > track.length * 0.5:
			gained = 0.0
		if OS.get_environment("APEX_AIDBG") != "" and gained < 60.0 and race_t > 9.0:
			print("AIDBG %s t%.0f s%.0f gained %.1f v %.1f thr %.2f brk %.2f steer %.2f rev %s stuck %.1f lat %.1f latoff %.1f up %.2f grounded %d slip %.2f" % [name, race_t, s, gained, car.speed, car.in_throttle, car.in_brake, car.in_steer, car.force_reverse, stuck, lat, lat_off, car.global_transform.basis.y.y, car.grounded, car.slip_max])
		if race_t > 9.0 and gained < 15.0:
			respawn(true)
		_prog_t = 0.0
		_prog_s = s


func _tight(j: int) -> bool:
	for k in range(-3, 9):
		if absf(track.curv[track.idx(j + k)]) > 0.045:
			return true
	return false


var _resp_t := -100.0
var _resp_s := -1000.0


func respawn(clear_ahead := false) -> void:
	# put back at the same spot again soon after: something there keeps catching it, so go past it
	var ds := absf(fposmod(s - _resp_s + track.length * 0.5, track.length) - track.length * 0.5)
	if race_t - _resp_t < 25.0 and ds < 60.0:
		clear_ahead = true
	_resp_t = race_t
	_resp_s = s
	respawns += 1
	var i: int = track.idx(idx - 4)
	var lat_p: float = track.line[i]
	# never put a car down inside a hairpin: from a standstill it cannot make the turn
	if _tight(i):
		clear_ahead = true
	if clear_ahead:
		# first spot past the trouble, out of tight bends, with no car within 8 m
		var found := false
		for k in [6, 10, 15, 21, 28, 36, 46, 58, 72]:
			var j: int = track.idx(idx + k)
			if _tight(j):
				continue
			for lo in [0.0, -3.0, 3.0]:
				var l: float = clampf(track.line[j] + lo, -track.half[j] + 2.0, track.half[j] - 2.0)
				var p: Vector3 = track.pts[j] + track.right[j] * l
				var free := true
				for c in _cars:
					if c != car and c.global_position.distance_to(p) < 8.0:
						free = false
						break
				if free:
					i = j
					lat_p = l
					found = true
					break
			if found:
				break
	if OS.get_environment("APEX_AIDBG") != "":
		print("RESPAWN %s t%.0f clear %s from s%.0f idx %d -> idx %d lat %.1f pos %s" % [name, race_t, clear_ahead, s, idx, i, lat_p, track.pose(i, lat_p).origin])
	car.reset_to(track.pose(i, lat_p))
	idx = i
	s = track.progress(track.pts[i], i)
	_prog_s = s
	_prog_t = 0.0
	stuck = 0.0
	flip_t = 0.0
	car.force_reverse = false
	lat_off = 0.0
	lat_cmd = 0.0
	lock_t = 0.0
	_late = 0.0
	car.abs_on = true
