extends Node3D
## Engine, tyre, wind and impact sound for one car. The engine crossfades the pack's five
## on-throttle loops (pitched between the rpm each was recorded at) and its off-throttle loop.

const ENGINES := {"car": {"idle": 850, "redline": 6500, "loops": [["idle", 840.0], ["low", 1980.0], ["mid", 3390.0], ["high", 4800.0], ["redline", 6210.0]], "decel": 3960.0}, "sports_car": {"idle": 950, "redline": 8500, "loops": [["idle", 960.0], ["low", 2460.0], ["mid", 4350.0], ["high", 6240.0], ["redline", 8130.0]], "decel": 5100.0}, "muscle_car": {"idle": 700, "redline": 6000, "loops": [["idle", 690.0], ["low", 1770.0], ["mid", 3090.0], ["high", 4410.0], ["redline", 5730.0]], "decel": 3630.0}, "truck": {"idle": 600, "redline": 2400, "loops": [["idle", 600.0], ["low", 960.0], ["mid", 1410.0], ["high", 1860.0], ["redline", 2310.0]], "decel": 1590.0}, "supercar": {"idle": 1000, "redline": 9000, "loops": [["idle", 990.0], ["low", 2610.0], ["mid", 4590.0], ["high", 6600.0], ["redline", 8610.0]], "decel": 5400.0}, "rally_car": {"idle": 1100, "redline": 8000, "loops": [["idle", 1110.0], ["low", 2490.0], ["mid", 4200.0], ["high", 5940.0], ["redline", 7650.0]], "decel": 4890.0}, "race_car": {"idle": 4000, "redline": 18000, "loops": [["idle", 3990.0], ["low", 6810.0], ["mid", 10290.0], ["high", 13800.0], ["redline", 17310.0]], "decel": 11700.0}, "van": {"idle": 800, "redline": 4500, "loops": [["idle", 810.0], ["low", 1530.0], ["mid", 2460.0], ["high", 3390.0], ["redline", 4320.0]], "decel": 2820.0}}

static var _cache := {}

var car
var positional := true
var engine := "car"
var loops: Array = []
var gains := PackedFloat32Array()
var tyre: Node
var wind: Node
var scrape: Node
var active := true
var vol := 0.0
var _last_gear := 1
var _curb_t := 0.0
var electric := false
var wet := false
var roll: Node       # tyre noise on the road (player)
var offroad: Node
## (build 169) the off-road ground under the tyres: mud sucking and slapping, snow crunching,
## sand hissing; each as loud as the share of wheels on it and the speed or wheelspin
var mud_l: Node
var snow_l: Node
var sand_l: Node
var slip: Node       # slipstream rush (player)
var absnd: Node
var _scrape_g := 0.0
var _shots: Array = []
# update 64: a rival close by is louder (race sets this), and every rival's pitch bends as it
# closes on or pulls away from where you hear it from (race sets the listener every frame)
var near_boost := 0.0
var _dop := 1.0
static var listener_pos := Vector3.INF
static var listener_vel := Vector3.ZERO
## Engines and tyres dip by this many dB while Dee talks, so her voice carries over the
## field on a phone speaker (audio mix, build 81). Radio eases it in and out.
static var duck := 0.0
var _shot_i := 0
## Revving on the line and the getaway (update 112, Jesse: the revs on the line were weak, most of
## all in drag races). The line revs now play the on-throttle loops (before, the line's throttle
## never reached the sound, so the revs played the thin overrun loop), run louder on the grid and
## for the first seconds after the green, bounce off the limiter with a crackle, and a launch with
## real revs barks. Drag runs set a bigger lift (line_lift).
var line_lift := 3.5          # dB on top while revving on the line
var _launch_lift := 0.0       # dB that fades out over the first seconds after the green
var _bang_t := 0.0            # limiter crackle: seconds to the next allowed pop
var _was_pre := false
var _lim_was := false
static var _bus := -1
const START := {"car": "car_start", "sports_car": "sports_car_start", "muscle_car": "muscle_car_start", "supercar": "supercar_start",
	"rally_car": "rally_car_start", "race_car": "race_car_start", "truck": "truck_start", "van": "van_start"}


static func stream(folder: String, name: String, loop := false) -> AudioStream:
	var path := "res://assets/sfx/%s/%s.ogg" % [folder, name]
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return null
	var s: AudioStream = load(path)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = loop
	_cache[path] = s
	return s


func setup(c, is_player: bool, volume_db: float) -> void:
	car = c
	positional = not is_player
	vol = volume_db
	engine = c.spec.sound
	electric = c.spec.electric
	if electric:
		for nm in ["electric_car_slow_loop", "electric_car_mid_loop", "electric_car_fast_loop"]:
			var p := _player()
			p.stream = stream("engines", nm, true)
			p.volume_db = -80.0
			p.play()
			loops.append([p, 0.0])
	else:
		if not ENGINES.has(engine):
			engine = "car"
		var e: Dictionary = ENGINES[engine]
		for st in e.loops:
			var p := _player()
			p.stream = stream("engines", "%s_%s_loop" % [engine, st[0]], true)
			p.volume_db = -80.0
			p.play()
			loops.append([p, st[1]])
		var d := _player()
		d.stream = stream("engines", "%s_decel_loop" % engine, true)
		d.volume_db = -80.0
		d.play()
		loops.append([d, e.decel])
	if not positional:
		var bus := engine_bus()
		for l in loops:
			l[0].bus = bus
	gains.resize(loops.size())
	tyre = _player()
	tyre.stream = stream("tyres", "tyre_squeal_loop", true)
	tyre.volume_db = -80.0
	tyre.play()
	scrape = _player()
	scrape.stream = stream("crashes", "guardrail_scrape_loop", true)
	scrape.volume_db = -80.0
	# started once and paused when quiet: no stop and start for every brush with a wall
	if scrape.stream:
		scrape.play()
		scrape.stream_paused = true
	if not positional:
		wind = _player()
		wind.stream = stream("cabin", "wind_fast_loop", true)
		wind.volume_db = -80.0
		wind.play()
		roll = _loop("tyres", "asphalt_roll_loop")
		# rally (update 112): on a gravel stage the off-road loop is stones crunching under the tyres
		offroad = _loop("tyres", "gravel_roll_loop" if car.stage_gravel else "grass_roll_loop")
		slip = _loop("racing", "slipstream_loop")

		absnd = _loop("tyres", "abs_brake")
		# the engine firing up on the grid
		_shot("driving", "electric_car_start" if electric else START.get(engine, "car_start"), -6.0)
	c.impact.connect(_on_impact)
	c.shifted.connect(_on_shift)


func _loop(folder: String, nm: String) -> Node:
	var p := _player()
	p.stream = stream(folder, nm, true)
	p.volume_db = -80.0
	if p.stream:
		p.play()
	return p


func _player() -> Node:
	var p: Node
	if positional:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 12.0
		p3.max_distance = 220.0
		p3.attenuation_filter_cutoff_hz = 6000.0
		p3.panning_strength = 0.8
		p = p3
	else:
		p = AudioStreamPlayer.new()
	p.bus = "Master"
	add_child(p)
	return p


## The player's own engine goes through a bus of its own (update 112) with a lift in the low mids
## that a phone speaker can still play, and a compressor that keeps the rev loud and even. Made
## once, the first time it's needed.
static func engine_bus() -> String:
	if _bus < 0 or _bus >= AudioServer.bus_count or AudioServer.get_bus_name(_bus) != "Engine":
		_bus = AudioServer.get_bus_index("Engine")
		if _bus < 0:
			AudioServer.add_bus()
			_bus = AudioServer.bus_count - 1
			AudioServer.set_bus_name(_bus, "Engine")
			AudioServer.set_bus_send(_bus, "Master")
			var eq := AudioEffectEQ6.new()
			# 32, 100, 320, 1000, 3200, 10000 Hz
			eq.set_band_gain_db(1, 2.0)
			eq.set_band_gain_db(2, 4.5)
			eq.set_band_gain_db(3, 2.0)
			AudioServer.add_bus_effect(_bus, eq)
			var cmp := AudioEffectCompressor.new()
			cmp.threshold = -18.0
			cmp.ratio = 3.5
			cmp.attack_us = 2000.0
			cmp.release_ms = 120.0
			cmp.gain = 2.0
			AudioServer.add_bus_effect(_bus, cmp)
	return "Engine"


func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	# pause rather than stop: the race wakes the three nearest cars every 0.4 s, and stopping and
	# restarting playbacks that often could crash the audio mixer mid-race (polish pass 2, build 28)
	for l in loops:
		if l[0].stream:
			l[0].stream_paused = not on
	if tyre.stream:
		tyre.stream_paused = not on
	if not on and scrape.stream:
		scrape.stream_paused = true
		_scrape_g = 0.0
	# a sleeping car's players stop processing too: a positional player otherwise recomputes its
	# panning every physics tick even while paused, and that churn is what could crash the mixer
	var pm := Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	for l in loops:
		l[0].process_mode = pm
	tyre.process_mode = pm
	scrape.process_mode = pm


## Put the players back in the state that matches active, after something else paused them.
func reapply() -> void:
	var was := active
	active = not was
	set_active(was)


## Set a volume only when it moved by a quarter dB or went silent: each change rebuilds the
## playback's mix settings in the audio server, so a car no longer does that for every sound
## on every frame (polish pass 2, build 28)
func _setv(p, db: float) -> void:
	if not is_finite(db):
		db = -80.0
	if db > -79.9:
		db += duck
	var cur: float = p.volume_db
	if absf(cur - db) > 0.25 or ((db <= -79.9) != (cur <= -79.9)):
		p.volume_db = db


## Polish pass 3: every pitch goes through here. A NaN or runaway value (a car flung by a crash,
## a listener position not set yet) reached the audio server unchecked, and a bad resampling
## step in the mixer thread is the likely cause of the rare crash near the end of a race.
## Non-finite values are dropped, the rest clamped to a sane range, and tiny changes skipped.
static func _pitch(p, v: float, lo := 0.05, hi := 4.0) -> void:
	if p == null or not is_finite(v):
		return
	v = clampf(v, lo, hi)
	if absf(p.pitch_scale - v) > 0.002:
		p.pitch_scale = v


func _process(delta: float) -> void:
	if car == null or not active:
		return
	var k := 1.0 - exp(-delta * 22.0)
	var lift := 0.0
	if positional:
		lift = near_boost
		var dop := 1.0
		if listener_pos != Vector3.INF:
			var to: Vector3 = listener_pos - car.global_position
			var d := to.length()
			if d > 0.5:
				to /= d
				# sound speed 343 m/s, the shift a touch stronger than real so a pass reads
				var vs: float = car.linear_velocity.dot(to) * 2.0
				var vl: float = listener_vel.dot(to) * 2.0
				dop = clampf((343.0 - vl) / (343.0 - vs), 0.8, 1.25)
		_dop = lerpf(_dop, dop, 1.0 - exp(-delta * 8.0))
		if not is_finite(_dop):
			_dop = 1.0
	lift += _line(delta)
	if electric:
		var sp: float = clampf(absf(car.speed) / 75.0, 0.0, 1.0)
		var w := [clampf(1.0 - sp * 2.5, 0.0, 1.0), clampf(1.0 - absf(sp - 0.45) * 2.6, 0.0, 1.0), clampf((sp - 0.4) * 2.0, 0.0, 1.0)]
		for j in 3:
			gains[j] = lerpf(gains[j], w[j] * (0.55 + 0.45 * car.throttle_eff), k)
			_pitch(loops[j][0], (0.8 + sp * 0.5) * _dop)
			_setv(loops[j][0], vol + lift + maxf(linear_to_db(gains[j]), -80.0))
	else:
		var e: Dictionary = ENGINES[engine]
		var red: float = car.spec.redline
		var x := clampf((car.rpm - 900.0) / maxf(red - 900.0, 1.0), 0.0, 1.05)
		var r: float = e.idle + x * (e.redline - e.idle)
		var at := []
		for j in 5:
			at.append(loops[j][1])
		var i := 0
		while i < 3 and r > at[i + 1]:
			i += 1
		var t := clampf((r - at[i]) / (at[i + 1] - at[i]), 0.0, 1.0)
		var near_idle := clampf(1.0 - (r - at[0]) / (at[1] - at[0]), 0.0, 1.0)
		var thr: float = car.throttle_eff
		if car.prestart:
			# on the line the throttle goes to the revs, not the wheels: engine_load carries it
			thr = maxf(thr, car.engine_load)
		var on := maxf(thr, near_idle)
		if car.limiter > 0.0:
			on *= 0.5
		var want := PackedFloat32Array()
		want.resize(loops.size())
		want[i] = cos(t * PI * 0.5) * sqrt(on)
		want[i + 1] = sin(t * PI * 0.5) * sqrt(on)
		want[loops.size() - 1] = sqrt(1.0 - on) * clampf(x * 3.0, 0.0, 1.0)
		for j in loops.size():
			gains[j] = lerpf(gains[j], want[j], k)
			var p = loops[j][0]
			_pitch(p, r / loops[j][1] * _dop, 0.3, 3.0)
			_setv(p, vol + lift + maxf(linear_to_db(gains[j]), -80.0))
	# tyres
	var sk: float = car.skid if car.grounded > 0 else 0.0
	sk *= 1.0 - 0.85 * car.on_gravel   # stones don't squeal: the slide is heard in the gravel loop
	_setv(tyre, (vol - 4.0) + (near_boost if positional else 0.0) * 1.5 + maxf(linear_to_db(clampf(sk, 0.0, 1.0)), -80.0))
	_pitch(tyre, (0.9 + sk * 0.2) * _dop)
	if wind:
		var w := clampf((absf(car.speed) - 8.0) / 70.0, 0.0, 1.0)
		_setv(wind, vol - 10.0 + maxf(linear_to_db(w), -80.0))
	# grinding along a barrier
	var want_s := 1.0 if car.scrape_t > 0.0 else 0.0
	_scrape_g = move_toward(_scrape_g, want_s, delta * (12.0 if want_s > _scrape_g else 4.0))
	if _scrape_g > 0.01:
		if scrape.stream_paused:
			scrape.stream_paused = false
		_setv(scrape, vol - 3.0 + linear_to_db(_scrape_g))
		_pitch(scrape, 0.8 + car.speed_abs / 60.0, 0.8, 1.4)
	elif not scrape.stream_paused:
		scrape.stream_paused = true
	if roll:
		var spd: float = absf(car.speed)
		var on_road = car.grounded > 0 and car.off_road <= 0.0 and car.on_gravel < 0.5
		var rg := clampf(spd / 55.0, 0.0, 1.0) if on_road else 0.0
		_setv(roll, vol - (14.0 if not wet else 8.0) + maxf(linear_to_db(rg), -80.0))
		_pitch(roll, (0.8 + spd / 90.0) * (1.25 if wet else 1.0), 0.5, 3.0)
		var og := clampf(spd / 30.0, 0.0, 1.0) if car.off_road > 0.0 else 0.0
		if car.on_gravel > 0.0:
			# louder and higher as the car slides or spins its wheels on the stones
			og = maxf(og, clampf(spd / 34.0, 0.15, 0.85) * car.on_gravel + clampf(car.skid, 0.0, 1.0) * 0.5)
			_pitch(offroad, 0.8 + spd / 70.0 + car.skid * 0.25, 0.8, 1.6)
		var soft := 0.0
		var sh := _ground_shares()
		if mud_l == null and sh != Vector3.ZERO:
			# made the first time the tyres touch soft ground, so cars on tarmac never carry them
			mud_l = _loop("tyres", "mud_roll_loop")
			snow_l = _loop("tyres", "snow_roll_loop")
			sand_l = _loop("tyres", "sand_roll_loop")
		if mud_l:
			soft = sh.x + sh.y + sh.z
			var spin := 0.0
			for w in car.wheels:
				if w.contact:
					spin = maxf(spin, absf(w.kappa))
			var drive := clampf(spd / 18.0, 0.0, 1.0) * 0.8 + clampf(spin * 0.8, 0.0, 0.7)
			drive = minf(drive, 1.0) if car.grounded > 0 else 0.0
			_setv(mud_l, vol - 7.0 + maxf(linear_to_db(sh.x * drive), -80.0))
			_pitch(mud_l, 0.85 + spd / 60.0 + spin * 0.1, 0.7, 1.5)
			_setv(snow_l, vol - 4.0 + maxf(linear_to_db(sh.y * drive), -80.0))
			_pitch(snow_l, 0.85 + spd / 50.0, 0.7, 1.6)
			_setv(sand_l, vol - 9.0 + maxf(linear_to_db(sh.z * drive), -80.0))
			_pitch(sand_l, 0.8 + spd / 45.0 + spin * 0.1, 0.7, 1.6)
		_setv(offroad, vol - 8.0 + maxf(linear_to_db(minf(og, 1.0) * (1.0 - minf(soft, 1.0) * 0.8)), -80.0))
		_setv(slip, vol - 16.0 + maxf(linear_to_db(clampf((car.draft - 0.2) * 1.5, 0.0, 1.0)), -80.0))
		_setv(absnd, vol - 12.0 if (car.abs_active and spd > 5.0) else -80.0)
	# kerbs
	_curb_t -= delta
	if car.on_curb and absf(car.speed) > 8.0 and _curb_t <= 0.0:
		_curb_t = 0.45
		_shot("tyres", "rumble_strip", -8.0)


## The line and the getaway: returns the extra dB for the engine this frame, and plays the
## limiter crackle and the launch bark.
func _line(delta: float) -> float:
	var pre: bool = car.prestart
	var x: float = car.rpm / maxf(float(car.spec.redline), 1.0)
	if _bang_t > 0.0:
		_bang_t -= delta
	if pre:
		# a hit on the limiter on the line: the revs bounce (the loops dip for a moment) and,
		# on a car with some bark, a pop now and then
		var lim: bool = x >= 0.94
		if lim and not _lim_was:
			car.limiter = maxf(car.limiter, 0.07)
			if not electric and _bang_t <= 0.0 and (car.spec.race or engine in ["muscle_car", "sports_car", "supercar", "rally_car", "race_car"]) and randf() < 0.55:
				_shot("driving", "backfire_0%d" % (1 + randi() % 3), -9.0)
				_bang_t = 0.6
		_lim_was = lim
		if car.limiter > 0.0:
			car.limiter -= delta
	elif _was_pre:
		# the green: a launch with real revs barks, and the engine stays up front for a few seconds
		_launch_lift = line_lift + 1.5
		if not electric and x > 0.4:
			if car.spec.get("turbo", false) and engine != "truck":
				_shot("driving", "anti_lag_01", -10.0)
			elif engine in ["muscle_car", "sports_car", "supercar", "rally_car", "race_car"] or car.spec.race:
				_shot("driving", "backfire_0%d" % (1 + randi() % 3), -7.0)
	_was_pre = pre
	if _launch_lift > 0.0:
		_launch_lift = maxf(0.0, _launch_lift - delta * (line_lift + 1.5) / 3.0)
	if pre:
		# louder the harder it's revved, so the idle on the grid stays where it was
		return line_lift * clampf((x - 0.12) * 2.5, 0.0, 1.0)
	return _launch_lift


func _on_shift(_c, g: int) -> void:
	if not active or electric:
		return
	if g > _last_gear and car.spec.race:
		_shot("driving", "%s_gear_shift" % engine if engine in ["race_car", "rally_car", "sports_car", "supercar"] else "car_gear_shift", -6.0)
		if randf() < 0.35:
			_shot("driving", "backfire_0%d" % (1 + randi() % 3), -8.0)
	elif g > _last_gear and car.spec.get("turbo", false) and randf() < 0.6:
		_shot("driving", "turbo_blow_off_0%d" % (1 + randi() % 2), -10.0)
	elif g > _last_gear and g >= 2 and not positional:
		# your own road car gets a soft clunk on each upshift too (polish pass 6, build 32)
		_shot("driving", "car_gear_shift", -14.0)
	_last_gear = g


func _on_impact(_c, strength: float, pos: Vector3, other) -> void:
	var is_car: bool = other != null and other is RigidBody3D
	var nm: String
	if strength > 0.55:
		nm = "crash_heavy_01" if not is_car else "crash_car_0%d" % (1 + randi() % 3)
	elif strength > 0.2:
		nm = ("crash_wall_0%d" % (1 + randi() % 3)) if not is_car else ("side_swipe_0%d" % (1 + randi() % 2))
	else:
		nm = ("fender_bender_0%d" % (1 + randi() % 3)) if is_car else ("metal_scrape_0%d" % (1 + randi() % 2))
	_shot("crashes", nm, -2.0 + strength * 4.0, pos)


func _shot(folder: String, nm: String, db: float, at: Vector3 = Vector3.INF) -> void:
	var s := stream(folder, nm, false)
	if s == null or not is_inside_tree():
		return
	# a few players per car, reused in turn, rather than a new node for every bump and gear change
	# that is freed when it ends: creating and freeing players that fast could crash the audio
	# mixer mid-race (polish pass 2, build 28)
	if _shots.size() < 3:
		var np: Node
		if positional:
			var n3 := AudioStreamPlayer3D.new()
			n3.unit_size = 14.0
			n3.max_distance = 200.0
			np = n3
		else:
			np = AudioStreamPlayer.new()
		add_child(np)
		_shots.append(np)
	var p: Node = _shots[_shot_i % _shots.size()]
	_shot_i += 1
	if positional and at != Vector3.INF and at.is_finite():
		(p as AudioStreamPlayer3D).global_position = at
	if p.playing:
		p.stop()
	p.stream = s
	p.volume_db = vol + db if is_finite(db) else -80.0
	p.play()


## The share of wheels touching mud (x), snow (y) and sand (z)
func _ground_shares() -> Vector3:
	var v := Vector3.ZERO
	var n := 0
	for w in car.wheels:
		n += 1
		if not w.contact:
			continue
		match w.surface:
			5, 6:
				v.x += 1.0
			7, 8:
				v.y += 1.0
			3:
				v.z += 1.0
	return v / maxf(float(n), 1.0)
