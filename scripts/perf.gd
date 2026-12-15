extends RefCounted
## Car performance maths shared by the garage, dealer, AI and the physics: builds a car's
## effective spec from its base data plus upgrades, tuning and damage, and rates it (PI).

const AIR := 1.225
const G := 9.81
## Extra tyre grip on every car for a more forgiving, arcade feel (build 12). Each car keeps its
## own grip relative to the others; the AI and the racing line plan with the same figure.
const ARCADE_GRIP := 1.08

const CLASSES := [
	{"id": "D", "min": 0, "max": 399, "color": Color("7fd4a8")},
	{"id": "C", "min": 400, "max": 499, "color": Color("6fb7ff")},
	{"id": "B", "min": 500, "max": 599, "color": Color("b48cff")},
	{"id": "A", "min": 600, "max": 699, "color": Color("ff7a8a")},
	{"id": "S", "min": 700, "max": 799, "color": Color("ffb14a")},
	{"id": "R", "min": 800, "max": 999, "color": Color("ff5a36")},
]

const UPGRADES := {
	"engine": {"name": "Engine", "desc": "Intake, exhaust, cams and ECU", "levels": ["Stock", "Street", "Sport", "Race"], "cost": [0.0, 0.10, 0.19, 0.32]},
	"weight": {"name": "Weight", "desc": "Lighter panels, seats and glass", "levels": ["Stock", "Street", "Sport", "Race"], "cost": [0.0, 0.08, 0.15, 0.26]},
	"tires": {"name": "Tires", "desc": "Compound and width", "levels": ["Stock", "Sport", "Semi-slick", "Slick"], "cost": [0.0, 0.05, 0.11, 0.19]},
	"brakes": {"name": "Brakes", "desc": "Pads, discs and calipers", "levels": ["Stock", "Street", "Sport", "Race"], "cost": [0.0, 0.04, 0.08, 0.13]},
	"suspension": {"name": "Suspension", "desc": "Springs, dampers and anti-roll bars", "levels": ["Stock", "Street", "Sport", "Race"], "cost": [0.0, 0.05, 0.10, 0.17]},
	"aero": {"name": "Aero", "desc": "Splitter, diffuser and wing", "levels": ["Stock", "Lip", "Sport wing", "Race aero"], "cost": [0.0, 0.05, 0.11, 0.19]},
	"gearbox": {"name": "Gearbox", "desc": "Faster shifts and closer ratios", "levels": ["Stock", "Street", "Sport", "Sequential"], "cost": [0.0, 0.04, 0.09, 0.15]},
}

## Tuning presets (build 15): Stock, Agile, Stable, Drift and Top speed (a Rally one from build 131 went with rally in 136). Since build 125 each car
## has its own (data/presets.json, from tools/tune_presets.py): every slider worked out for that car
## by driving it headless in a set of bends, lifts, flicks, slides and straights, so Agile really
## rotates more on a heavy sedan and a light hatch alike without turning unruly, Stable is planted,
## Drift holds long slides and Top speed gains top speed on that car's own gearing and wing. The
## build 15 rules below are only the fallback for a car the file doesn't list.
## "d" values are added to stock; plain values are set outright.
const PRESETS := [
	{"name": "Stock", "desc": "The car as it left the factory."},
	{"name": "Agile", "desc": "Turns in sharper and rotates more through bends. Easier to slide, so go gently on the throttle.", "d": {"arb_f": -0.2, "arb_r": 0.1, "bias": -0.05, "steer": 4.0}, "diff_m": 0.6},
	{"name": "Stable", "desc": "Planted and forgiving, with more traction out of bends. Slower to turn in.", "d": {"arb_f": 0.2, "arb_r": -0.25, "bias": 0.04}, "diff_add": 0.2, "aero": 1.25},
	{"name": "Drift", "desc": "Loose rear, locked diff and lots of steering lock. Steer the slide with the throttle.", "set": {"arb_f": 0.15, "arb_r": 0.85, "diff": 1.0, "steer": 40.0, "bias": 0.55}, "final": 1.06},
	{"name": "Top speed", "desc": "Gearing and downforce set for the most top speed on long straights.", "final": 0.88, "aero": 0.7},
]

static var _car_presets := {}
static var _car_presets_read := false


## The effect alone, for the test drive pause panel ("Turns 12% further in bends.").
static func preset_effect(car_id: String, i: int) -> String:
	var c: Dictionary = car_presets().get(car_id, {})
	return str(c.get(str(i), {}).get("effect", ""))


## Each car's own presets (build 125): {car id: {"1": {"tune": {...}, "note": "..."}, ...}}.
static func car_presets() -> Dictionary:
	if not _car_presets_read:
		_car_presets_read = true
		var path := "res://data/presets.json"
		if FileAccess.file_exists(path):
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if d is Dictionary:
				_car_presets = d
	return _car_presets


## What a preset changes on this car and what it does, in a line, or "" (build 125).
static func preset_note(car_id: String, i: int) -> String:
	var c: Dictionary = car_presets().get(car_id, {})
	return str(c.get(str(i), {}).get("note", ""))


## The tune a preset gives on this car (base spec). Keeps the car's ride height unless the preset sets one.
static func preset_tune(base: Dictionary, i: int, ride: float = 0.0) -> Dictionary:
	var p: Dictionary = PRESETS[clampi(i, 0, PRESETS.size() - 1)]
	var t := {}
	if i <= 0:
		if absf(ride) > 0.0001:
			t["ride"] = ride
		return t
	var own: Dictionary = car_presets().get(str(base.get("id", "")), {}).get(str(i), {})
	if own.has("tune"):
		for k in own.tune:
			t[k] = float(own.tune[k])
		if t.has("aero") and float(base.cl_a) <= 0.05:
			t.erase("aero")
		if not own.tune.has("ride"):
			t["ride"] = ride   # presets keep the car's ride height
		t["ride"] = clampf(float(t["ride"]), -0.05, 0.05)
		t["preset"] = float(i)
		return t
	var stock := {"arb_f": float(base.arb_f), "arb_r": float(base.arb_r), "bias": float(base.brake_bias), "steer": float(base.steer_lock)}
	var lims := {"arb_f": [0.0, 1.0], "arb_r": [0.0, 1.0], "bias": [0.5, 0.78], "steer": [18.0, 40.0], "diff": [0.0, 1.0]}
	for k in p.get("d", {}):
		t[k] = clampf(stock[k] + float(p.d[k]), lims[k][0], lims[k][1])
	for k in p.get("set", {}):
		t[k] = float(p.set[k])
	var lsd0: float = float(base.lsd) if base.diff == "lsd" else 0.0
	if p.has("diff_m"):
		t["diff"] = clampf(lsd0 * float(p.diff_m), 0.0, 1.0)
	if p.has("diff_add"):
		t["diff"] = clampf(lsd0 + float(p.diff_add), 0.0, 1.0)
	if p.has("final"):
		t["final"] = float(p.final)
	if p.has("aero") and float(base.cl_a) > 0.05:
		t["aero"] = float(p.aero)
	t["ride"] = float(p.get("ride", ride))
	t["preset"] = float(i)
	return t


## Camber (build 140, Jesse: "we need to add camber to tuning"): degrees, front and rear, 0 to -4.
## A tyre leaning in stands flatter on the road when the body rolls in a bend, so more negative
## camber holds more sideways at that end, best near -2.5; it also stands on less of its tread in a
## straight line, so it brakes and puts power down a little worse. Stock cars sit near -1 (race
## cars near -2.5), and stock camber changes nothing from the handling before build 140: the grip
## below is measured against the car's own stock camber.
const CAMBER_MIN := -4.0
const CAMBER_MAX := 0.0
const CAMBER_LAT := 0.10    # sideways grip gained at the best camber over none (10%)
const CAMBER_BEST := -2.5
const CAMBER_LON := 0.025   # straight-line grip lost per degree


static func camber_stock(base: Dictionary) -> Vector2:
	return Vector2(-2.8, -2.0) if bool(base.get("race", false)) else Vector2(-1.2, -1.0)


static func camber_lat(c: float) -> float:
	var x := (c - CAMBER_BEST) / CAMBER_BEST
	return 1.0 + CAMBER_LAT * (1.0 - x * x)


static func camber_lon(c: float) -> float:
	return 1.0 - CAMBER_LON * absf(c)


const TUNE_DEFAULT := {"final": 1.0, "bias": -1.0, "arb_f": -1.0, "arb_r": -1.0, "aero": 1.0, "diff": -1.0, "steer": -1.0, "ride": 0.0}


static func build(base: Dictionary, upg: Dictionary = {}, tune: Dictionary = {}, damage: Dictionary = {}) -> Dictionary:
	var s := base.duplicate(true)
	var e: int = upg.get("engine", 0)
	var w: int = upg.get("weight", 0)
	var t: int = upg.get("tires", 0)
	var b: int = upg.get("brakes", 0)
	var su: int = upg.get("suspension", 0)
	var a: int = upg.get("aero", 0)
	var gb: int = upg.get("gearbox", 0)
	s.power_kw = base.power_kw * [1.0, 1.08, 1.17, 1.28][e]
	s.mass = base.mass * [1.0, 0.96, 0.92, 0.87][w]
	s.tire_mu = base.tire_mu * [1.0, 1.05, 1.10, 1.16][t]
	s.tire_stiff = base.tire_stiff * [1.0, 1.04, 1.08, 1.13][t]
	s.brake = base.brake * [1.0, 1.12, 1.25, 1.40][b]
	s.spring_f = base.spring_f * [1.0, 1.12, 1.25, 1.42][su]
	s.spring_r = base.spring_r * [1.0, 1.12, 1.25, 1.42][su]
	s.damping = min(0.75, base.damping + [0.0, 0.04, 0.08, 0.13][su])
	s.cog_height = base.cog_height - [0.0, 0.012, 0.025, 0.04][su]
	s.cl_a = base.cl_a + [0.0, 0.22, 0.48, 0.85][a]
	s.cd_a = base.cd_a + [0.0, 0.015, 0.035, 0.06][a]
	s.shift_time = base.shift_time * [1.0, 0.8, 0.6, 0.42][gb]
	if gb >= 2 and not base.electric:
		# closer ratios: pull the top end down a little, the first gear up
		var gr: Array = base.gears.duplicate()
		for i in gr.size():
			var k := float(i) / float(maxi(1, gr.size() - 1))
			gr[i] = gr[i] * lerpf(0.95, 1.04, k)
		s.gears = gr
	# tuning
	s.final_drive = base.final_drive * tune.get("final", 1.0)
	var bias: float = tune.get("bias", -1.0)
	if bias > 0.0:
		s.brake_bias = bias
	var af: float = tune.get("arb_f", -1.0)
	if af >= 0.0:
		s.arb_f = af
	var ar: float = tune.get("arb_r", -1.0)
	if ar >= 0.0:
		s.arb_r = ar
	# less wing also means less drag from it (and more wing, more drag)
	s.cd_a = s.cd_a + 0.08 * s.cl_a * (float(tune.get("aero", 1.0)) - 1.0)
	s.cl_a = s.cl_a * tune.get("aero", 1.0)
	# balance (build 15): a stiffer bar at one end costs that end grip, the way load transfer does
	# on a real car. The tyre model alone made the bars almost invisible, so the presets and
	# sliders felt the same; this makes a stiffer front push and a stiffer rear rotate.
	# Only the balance moves: softer bars at both ends give no free grip.
	var shift := clampf(0.1 * ((float(s.arb_f) - float(base.arb_f)) - (float(s.arb_r) - float(base.arb_r))), -0.1, 0.1)
	s.grip_f = 1.0 - shift
	s.grip_r = 1.0 + shift
	# camber (build 140): sideways and straight-line grip at each end, against stock camber
	var cs := camber_stock(base)
	s.camber_f = clampf(float(tune.get("camber_f", cs.x)), CAMBER_MIN, CAMBER_MAX)
	s.camber_r = clampf(float(tune.get("camber_r", cs.y)), CAMBER_MIN, CAMBER_MAX)
	s.lat_f = camber_lat(s.camber_f) / camber_lat(cs.x)
	s.lat_r = camber_lat(s.camber_r) / camber_lat(cs.y)
	s.lon_f = camber_lon(s.camber_f) / camber_lon(cs.x)
	s.lon_r = camber_lon(s.camber_r) / camber_lon(cs.y)
	var df: float = tune.get("diff", -1.0)
	if df >= 0.0:
		s.lsd = df
		s.diff = "lsd" if df > 0.02 else "open"
	var st: float = tune.get("steer", -1.0)
	if st > 0.0:
		s.steer_lock = st
	# ride height (build 13): metres up or down from stock. Lower sits the weight lower and, on a
	# car with wings or a splitter, seals the floor for more downforce; it also leaves less
	# suspension travel before the car bottoms out.
	var rh := clampf(float(tune.get("ride", 0.0)), -0.05, 0.05)
	s.ride = rh
	s.cog_height = s.cog_height + rh * 0.9
	if s.cl_a > 0.05:
		s.cl_a = s.cl_a * (1.0 - rh * 2.5)
	s.travel = maxf(0.05, float(base.get("travel", 0.12)) + rh * 0.6)
	# damage: engine (front), aero, alignment
	if not damage.is_empty():
		s.power_kw *= 1.0 - 0.35 * clampf(damage.get("engine", 0.0), 0.0, 1.0)
		s.cl_a *= 1.0 - 0.5 * clampf(damage.get("aero", 0.0), 0.0, 1.0)
		s.cd_a *= 1.0 + 0.25 * clampf(damage.get("aero", 0.0), 0.0, 1.0)
		s.misalign = 0.05 * clampf(damage.get("susp", 0.0), 0.0, 1.0)
	return s


## The best revs for a standing start, as a share of the redline: x to y (update 112, Jesse:
## every car showed the same green). Worked out from the car itself: how hard first gear pulls
## against the grip of the driven tyres (a car that overpowers its tyres launches lower, a weak one
## higher), where the engine makes its power (high-revving engines want more revs), how flat the
## torque is (a torquey engine pulls from low down, and its window is wider), a turbo's spool, and
## the drivetrain (all-wheel drive can take more revs, front-wheel drive fewer). Electric cars pull
## from rest, so theirs sits low. The window stays between 12% and 22% of the redline wide, and its
## top stays clear of the limiter so too many revs is still a wheelspin.
static func launch_zone(spec: Dictionary) -> Vector2:
	var over := launch_over(spec)
	var lo := log(maxf(over, 0.05))
	var c := 0.0
	var w := 0.0
	if spec.get("electric", false):
		c = 0.52 - 0.06 * clampf(lo, -0.5, 1.0)
		w = 0.18
	else:
		var f: float = spec.get("torque_flat", 0.4)
		c = 0.63 - 0.08 * clampf(lo, -0.6, 1.1) + 0.3 * (float(spec.get("peak_frac", 0.78)) - 0.78) - 0.12 * (f - 0.4)
		if spec.get("turbo", false):
			c += 0.05
		c += {"AWD": 0.03, "FWD": -0.02}.get(spec.get("drive", "RWD"), 0.0)
		if spec.get("race", false):
			c += 0.02
		w = 0.17 + 0.08 * (f - 0.4) - 0.025 * clampf(lo, 0.0, 1.1) - (0.015 if spec.get("race", false) else 0.0)
	c = clampf(c, 0.42, 0.74)
	w = clampf(w, 0.12, 0.22)
	return Vector2(c - 0.45 * w, minf(c + 0.55 * w, 0.86))


## First gear's pull at 60% of the redline over what the driven tyres can hold at rest (1 = just
## at the limit of grip, 2 = twice what they can put down).
static func launch_over(spec: Dictionary) -> float:
	var ws: Dictionary = spec.get("wheels", {})
	var drive: String = spec.get("drive", "RWD")
	var r := 0.0
	var n := 0
	for key in ws:
		var front: bool = String(key).begins_with("Wheel_F")
		if drive == "AWD" or (drive == "FWD") == front:
			r += float(ws[key][3])
			n += 1
	r = r / n if n > 0 else 0.33
	var wf: float = spec.get("weight_front", 0.55)
	var tr := minf(float(spec.get("cog_height", 0.5)) / maxf(float(spec.get("wheelbase", 2.6)), 1.0) * 0.8, 0.2)
	var share: float = {"RWD": 1.0 - wf + tr, "FWD": wf - tr}.get(drive, 1.0)
	var grip: float = float(spec.get("tire_mu", 1.0)) * float(spec.get("mass", 1300.0)) * G * share
	var gears: Array = spec.get("gears", [3.0])
	var pull := torque_peak(spec) * torque_shape(spec, 0.6) * float(gears[0]) * float(spec.get("final_drive", 3.5)) / maxf(r, 0.1)
	return pull / maxf(grip, 1.0)


## Normalised torque shape (1.0 at the torque peak) at rpm fraction x of redline.
static func torque_shape(spec: Dictionary, x: float) -> float:
	if spec.get("electric", false):
		return 1.0 if x < 0.35 else 0.35 / x
	var flat: float = spec.get("torque_flat", 0.4)
	var peaky := 0.30 + 0.70 * smoothstep(0.08, 0.62, x) - 0.28 * smoothstep(0.80, 1.02, x)
	var torquey := 0.62 + 0.38 * smoothstep(0.05, 0.32, x) - 0.30 * smoothstep(0.55, 1.02, x)
	var v := lerpf(peaky, torquey, flat)
	if spec.get("turbo", false):
		v *= 0.82 + 0.18 * smoothstep(0.25, 0.45, x)
	return v


## Peak torque (Nm) so that the curve makes the rated power at the power peak.
static func torque_peak(spec: Dictionary) -> float:
	var red: float = spec.redline
	if spec.get("electric", false):
		var w := 0.35 * red * TAU / 60.0
		return spec.power_kw * 1000.0 / w
	var best := 0.0
	for i in range(30, 101):
		var x := i / 100.0
		var p := torque_shape(spec, x) * x
		best = max(best, p)
	return spec.power_kw * 1000.0 / (best * red * TAU / 60.0)


## Laps a point-mass car round a fixed reference course; returns seconds.
static func ref_lap(spec: Dictionary) -> float:
	var m: float = spec.mass
	var mu: float = spec.tire_mu * (0.97 + 0.03 * spec.get("tire_stiff", 1.0))
	var cl: float = spec.cl_a
	var cd: float = spec.cd_a
	var p: float = spec.power_kw * 1000.0 * 0.86
	var drive_frac := 1.0
	match spec.drive:
		"FWD":
			drive_frac = spec.weight_front * 0.92
		"RWD":
			drive_frac = (1.0 - spec.weight_front) * 1.12
		_:
			drive_frac = 1.0
	var r_wheel := 0.33
	var ws: Dictionary = spec.wheels
	for k in ws:
		r_wheel = ws[k][3]
	var top_gear: float = spec.gears[spec.gears.size() - 1]
	var v_gear: float = spec.redline * TAU / 60.0 * r_wheel / (spec.final_drive * top_gear)
	var brake_cap: float = G * (0.9 + 0.55 * spec.brake)
	# course: [length, radius] (radius 0 = straight)
	var course := [[420, 0], [60, 22], [180, 0], [90, 55], [260, 0], [45, 12], [140, 0], [120, 90], [520, 0],
		[70, 30], [110, 0], [150, 140], [300, 0], [55, 18], [200, 0], [80, 40], [160, 0]]
	var ds := 4.0
	var curv := PackedFloat32Array()
	for seg in course:
		var n := int(seg[0] / ds)
		for i in n:
			curv.append(0.0 if seg[1] == 0 else 1.0 / float(seg[1]))
	var n2 := curv.size()
	var vmax := PackedFloat32Array()
	vmax.resize(n2)
	for i in n2:
		var k := curv[i]
		var lim := v_gear
		if k > 0.0:
			var den := k - mu * 0.5 * AIR * cl / m
			if den > 0.0:
				lim = min(lim, sqrt(mu * G / den))
		vmax[i] = lim
	# forward (accelerate) and backward (brake) passes on a closed loop, twice for wrap
	var v := PackedFloat32Array()
	v.resize(n2)
	var cur := 10.0
	for pass_i in 2:
		for i in n2:
			cur = min(cur, vmax[i])
			v[i] = cur
			var down := 0.5 * AIR * cl * cur * cur
			var trac := mu * (m * G + down) * drive_frac
			var f: float = min(p / max(cur, 1.0), trac) - 0.5 * AIR * cd * cur * cur - 0.012 * m * G
			cur = sqrt(max(0.0, cur * cur + 2.0 * f / m * ds))
	cur = v[0]
	for pass_i in 2:
		for j in n2:
			var i := n2 - 1 - j
			cur = min(cur, v[i])
			v[i] = cur
			var down := 0.5 * AIR * cl * cur * cur
			var dec: float = min(mu * (G + down / m), brake_cap) + 0.5 * AIR * cd * cur * cur / m
			cur = sqrt(cur * cur + 2.0 * dec * ds)
	var tsum := 0.0
	for i in n2:
		tsum += ds / max(v[i], 1.0)
	return tsum


## Straight-line pace (update 96): a quick run of a car down a drag strip from a clean launch,
## perfect shifts and one nitrous burn, as the drag races run. Returns (seconds, km/h at the line).
## PI rates a car round a circuit, where grip and brakes count; this is what wins a drag race,
## so the drag pages show it next to PI and pick each rival by it.
static func drag_et(spec: Dictionary, dist: float) -> Vector2:
	var m: float = spec.mass
	# fitted to 17 cars run down the strip in the game (update 96): within 0.2 s on average
	var mu: float = spec.tire_mu * ARCADE_GRIP * 0.85
	var red: float = spec.redline
	var tp := torque_peak(spec)
	var r_wheel := 0.33
	var ws: Dictionary = spec.wheels
	for k in ws:
		r_wheel = ws[k][3]
	var gears: Array = spec.gears
	var fd: float = spec.final_drive
	var wf: float = spec.weight_front
	var drive: String = spec.drive
	var elec: bool = spec.get("electric", false)
	var cd: float = spec.cd_a
	var cl: float = spec.cl_a
	var dt := 0.01
	var v := 0.0
	var x := 0.0
	var t := 0.0
	var g := 0
	var shift_left := 0.0
	var nos_t := 0.0
	var nos_used := false
	var launch_rpm := red * (0.55 if elec else 0.66)
	while x < dist and t < 60.0:
		var ratio: float = gears[g] * fd
		var rpm := v / r_wheel * ratio * 60.0 / TAU
		if not elec and g == 0:
			rpm = maxf(rpm, launch_rpm)
		var f := 0.0
		if shift_left > 0.0:
			shift_left -= dt
		else:
			var xr := clampf(rpm / red, 0.0, 1.0)
			var tq := tp * torque_shape(spec, xr) * (1.15 if t < 0.6 else 1.0)
			if nos_t > 0.0:
				tq *= 1.15
			f = tq * ratio / r_wheel * 0.9
			if rpm >= red * 0.995:
				f = 0.0
			var down := 0.5 * AIR * cl * v * v
			var load := m * G
			# weight moves back under power: the rear tyres gain, the fronts lose
			var shift_w := clampf(f / maxf(m * G, 1.0) * 0.22, 0.0, 0.2)
			var on_driven := 1.0
			match drive:
				"FWD":
					on_driven = (wf - shift_w) * 1.45
				"RWD":
					on_driven = ((1.0 - wf) + shift_w) * 0.9
			f = minf(f, mu * (load * on_driven + down * (0.5 if drive != "AWD" else 1.0)))
			if nos_t > 0.0:
				f += m * G * 0.04
			if rpm >= red * 0.91 and g < gears.size() - 1 and not elec:
				g += 1
				shift_left = float(spec.shift_time) * 0.55
		if not nos_used and t >= 1.5:
			nos_used = true
			nos_t = 3.5
		nos_t = maxf(0.0, nos_t - dt)
		f -= 0.5 * AIR * cd * v * v + 0.012 * m * G
		v = maxf(0.0, v + f / m * dt)
		x += v * dt
		t += dt
	return Vector2(t + 0.2, v * 3.6)


const T_SLOW := 135.0
const T_FAST := 63.0

static func pi(spec: Dictionary) -> int:
	var t := ref_lap(spec)
	var x := clampf((T_SLOW - t) / (T_SLOW - T_FAST), 0.0, 1.2)
	return clampi(int(round(100.0 + 899.0 * pow(x, 1.25))), 100, 999)


## A car keeps the class its stock PI puts it in (build 103): upgrades move it up inside that
## class and never out of it. Each class's PI range is spread over the raw ratings its cars can
## reach, from the bottom of the class to its quickest car with every upgrade fitted, so a stock
## car sits low in the range, a fully upgraded one near the top, and the order of cars by pace
## is kept: a better car stays ahead, stock or upgraded. Worked out by tools/rate_classes.gd from
## the roster; rerun it when the cars, the upgrades or ref_lap change.
const RAW_SPAN := {"D": [100, 527], "C": [400, 617], "B": [500, 723], "A": [600, 808], "S": [700, 892], "R": [800, 999]}


## The class PI for a raw rating (pi()) of a car whose stock class is cls_id.
static func rate(cls_id: String, raw: int) -> int:
	var c: Dictionary = CLASSES[class_index(cls_id)]
	var lo_c := maxi(int(c.min), 100)
	var span: Array = RAW_SPAN.get(cls_id, [lo_c, int(c.max)])
	var r := float(lo_c) + float(raw - int(span[0])) * float(int(c.max) - lo_c) / maxf(1.0, float(int(span[1]) - int(span[0])))
	return clampi(int(round(r)), lo_c, int(c.max))


## Raw PI points per class PI point in a class (the class range is narrower than what its cars
## reach with upgrades). Windows and spreads written in raw PI go through this.
static func class_scale(cls_id: String) -> float:
	var c: Dictionary = CLASSES[class_index(cls_id)]
	var lo_c := maxi(int(c.min), 100)
	var span: Array = RAW_SPAN.get(cls_id, [lo_c, int(c.max)])
	return float(int(c.max) - lo_c) / maxf(1.0, float(int(span[1]) - int(span[0])))


## The class PI of a built spec for a car (base data): rated round the reference course, then
## placed in the car's own stock class.
static func rating(base: Dictionary, spec: Dictionary) -> int:
	return rate(str(base.get("cls", pi_class(int(base.get("pi_raw", base.get("pi", 100)))).id)), pi(spec))


static func pi_class(p: int) -> Dictionary:
	for c in CLASSES:
		if p <= c.max:
			return c
	return CLASSES[CLASSES.size() - 1]


static func class_index(id: String) -> int:
	for i in CLASSES.size():
		if CLASSES[i].id == id:
			return i
	return 0


static func upgrade_cost(car_price: int, cat: String, level: int) -> int:
	var f: float = UPGRADES[cat].cost[level]
	return int(round(max(car_price * f, 300.0 * level) / 50.0) * 50)


## Stat bars 0..1 for the garage and dealer.
static func stats(spec: Dictionary) -> Dictionary:
	var pw: float = spec.power_kw / spec.mass
	var top := pow(2.0 * spec.power_kw * 1000.0 * 0.86 / (AIR * spec.cd_a), 1.0 / 3.0)
	return {
		"speed": clampf((top * 3.6 - 120.0) / 260.0, 0.04, 1.0),
		"accel": clampf(pow(pw / 0.75, 0.7), 0.04, 1.0),
		"handling": clampf((spec.tire_mu - 0.75) / 1.0 + spec.cl_a * 0.06, 0.04, 1.0),
		"braking": clampf((spec.brake - 0.8) / 1.3 + (spec.tire_mu - 0.8) * 0.4, 0.04, 1.0),
		"top_kmh": top * 3.6,
		"pw": pw,
	}
