extends RefCounted
## Phone vibration in a race (update 110, Jesse): a knock for every hit, a hard jolt for a crash,
## a medium bump for trading paint with another car, a quick rattle over the kerbs and along a
## barrier, and a light buzz while the car slides or drifts. Settings > Vibration sets Off,
## Light, Medium or Strong. Strength is the phone's vibration amplitude; phones that can't set
## it still feel the difference, because the light effects are short pulses with gaps between.

var game
var race
var car
var count := 0               # pulses sent (tests)
var last := {}               # the last pulse: kind, ms, amp (tests)
var _busy := 0.0             # a hit's buzz still running: the rumbles wait for it
var _next := 0.0             # time to the next rumble pulse

const AMP := [0.0, 0.4, 0.7, 1.0]
const CRASH := 0.35          # a hit this strong (0..1) is a crash


func setup(g, r) -> void:
	game = g
	race = r


func level() -> int:
	if game == null or not game.setting("haptics"):
		return 0
	return clampi(int(game.setting("haptics_level")), 1, 3)


func _buzz(kind: String, ms: int, amp: float) -> void:
	var lv := level()
	if lv <= 0 or ms <= 0:
		return
	var a := clampf(amp * AMP[lv], 0.04, 1.0)
	# Light also shortens the pulses a little, for phones that ignore the amplitude
	var d := maxi(8, int(ms * [1.0, 0.75, 1.0, 1.0][lv]))
	Input.vibrate_handheld(d, a)
	count += 1
	last = {"kind": kind, "ms": d, "amp": a}


## A tap on a touch button.
func tap() -> void:
	_buzz("tap", 12, 0.5)


## The player's car hit something: strength 0..1 from the car's impact signal.
func hit(strength: float, other) -> void:
	if strength < 0.01:
		return
	var with_car: bool = other != null and race != null and other in race.cars
	if strength >= CRASH:
		var ms := int(140 + (strength - CRASH) * 260.0)
		_buzz("crash", ms, 1.0)
		_busy = ms / 1000.0
	elif with_car:
		var ms := int(45 + strength * 140.0)
		_buzz("paint", ms, 0.6 + strength)
		_busy = ms / 1000.0
	else:
		var ms := int(35 + strength * 150.0)
		_buzz("hit", ms, 0.5 + strength)
		_busy = ms / 1000.0


## Every frame of the race: the rumbles that last, kerbs first, then a barrier scrape, then a
## slide or drift. `on` is false outside racing (lights, rewind, replay, results).
func tick(delta: float, on: bool) -> void:
	if race != null:
		car = race.player
	if not on or car == null or level() <= 0:
		_next = 0.0
		_busy = 0.0
		return
	if _busy > 0.0:
		_busy -= delta
		return
	_next -= delta
	if _next > 0.0:
		return
	var v: float = car.speed_abs
	if car.on_curb and v > 4.0:
		# a quick rattle that speeds up with the car, like running over the kerb's stripes
		_buzz("kerb", 20, 0.55 + clampf(v / 60.0, 0.0, 0.3))
		_next = clampf(1.8 / v, 0.05, 0.12)
	elif car.scrape_t > 0.0 and v > 6.0:
		_buzz("scrape", 28, 0.6)
		_next = 0.06
	else:
		var slide := maxf(car.skid, clampf(car.drift * 1.4, 0.0, 1.0))
		if slide > 0.22 and v > 5.0 and car.grounded > 0:
			# light: short soft pulses, a little stronger and closer together the harder it slides
			_buzz("slide", int(14 + 12 * slide), 0.16 + 0.22 * slide)
			_next = lerpf(0.12, 0.075, slide)
		elif car.on_gravel > 0.4 and v > 4.0 and car.grounded > 0 and car.rough > 0.08:
			# loose road: an uneven rattle, stronger and quicker the rougher and faster it runs
			_buzz("gravel", int(10 + 10 * car.rough), 0.14 + 0.3 * car.rough + clampf(v / 80.0, 0.0, 0.15))
			_next = randf_range(0.05, 0.13) * lerpf(1.3, 0.7, clampf(v / 35.0, 0.0, 1.0))
		else:
			_next = 0.03


## On the line before the green (update 112): a soft engine rumble while the player revs, quicker
## and a touch firmer as the revs climb, a firmer knock off the limiter, nothing at idle.
var _line_next := 0.0
var _line_lim := false


func line(delta: float) -> void:
	if race != null:
		car = race.player
	if car == null or level() <= 0 or not car.prestart or car.spec.get("electric", false):
		_line_next = 0.0
		_line_lim = false
		return
	var x: float = car.rpm / maxf(float(car.spec.redline), 1.0)
	var lim := x >= 0.94
	if lim and not _line_lim:
		_buzz("limiter", 30, 0.5)
		_line_next = 0.09
	_line_lim = lim
	_line_next -= delta
	if _line_next > 0.0:
		return
	if x < 0.3 or car.engine_load < 0.2:
		_line_next = 0.05
		return
	_buzz("rev", int(10 + 8 * x), 0.12 + 0.2 * x)
	_line_next = lerpf(0.16, 0.07, clampf((x - 0.3) / 0.6, 0.0, 1.0))


## The green, with real revs: one firm shove.
func launch(kind: String) -> void:
	if kind == "perfect" or kind == "good":
		_buzz("launch", 70 if kind == "perfect" else 50, 0.75 if kind == "perfect" else 0.6)
	elif kind == "spin":
		_buzz("launch", 40, 0.45)

