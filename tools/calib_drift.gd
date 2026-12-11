extends SceneTree
## Drift targets (build 26): for each drift event, a typical car of its class is walked round the
## circuit from the grid for the event's time, at 80% of its cornering speed, sliding at 28 degrees
## through every bend tighter than 110 m, with the same chain and multiplier rules as the game.
## That run's score sets the targets: bronze 28%, silver 50%, gold 78% (20, 40 and 68% in class D;
## lowered in build 37 when drift entries got weightier). Writes data/drift_targets.json.
## godot --headless --path . -s tools/calib_drift.gd
const GameS = preload("res://scripts/game.gd")
const Perf = preload("res://scripts/perf.gd")
const TrackData = preload("res://scripts/track_data.gd")
const AI = preload("res://scripts/ai_driver.gd")
const DM = preload("res://scripts/drift_mode.gd")


class Stub:
	var spec: Dictionary


func _init() -> void:
	var cars: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var by_cls := {}
	for c in cars:
		var sp := Perf.build(c, {})
		var k: String = Perf.pi_class(Perf.pi(sp)).id
		if not by_cls.has(k):
			by_cls[k] = []
		by_cls[k].append([Perf.pi(sp), sp])
	var out := {}
	for ti in GameS.DRIFT_TIERS.size():
		var tier: Dictionary = GameS.DRIFT_TIERS[ti]
		var list: Array = by_cls[tier.cls]
		list.sort_custom(func(a, b): return a[0] < b[0])
		var ref: Dictionary = list[int(list.size() * 0.7)][1]
		for k in tier.events.size():
			var row: Array = tier.events[k]
			var id := "drift_%s_%d" % [tier.cls, k + 1]
			var est := _estimate(row[0], ref, float(row[3]), row[2] == "wet")
			# the first tier is gentler while the controls are new
			# build 37: drift entries take more skill now, so the bar sits a little lower
			var f: Array = [0.2, 0.4, 0.68] if ti == 0 else [0.28, 0.5, 0.78]
			var t := [int(snappedf(est * f[0], 50.0)), int(snappedf(est * f[1], 50.0)), int(snappedf(est * f[2], 50.0))]
			out[id] = t
			print("%-10s %-11s %4ds  est %6d  targets %s" % [id, row[0], row[3], est, t])
	var f := FileAccess.open("res://data/drift_targets.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	quit()


func _estimate(layout: String, spec: Dictionary, secs: float, wet: bool) -> int:
	var track = TrackData.load_track(layout)
	var sp := spec.duplicate()
	if wet:
		sp.tire_mu = float(sp.tire_mu) * 0.8
	var stub := Stub.new()
	stub.spec = sp
	var ai := AI.new()
	ai.car = stub
	ai.track = track
	ai.skill = 1.0
	ai.build_profile()
	var t := 0.0
	var i := 0
	var total := 0.0
	var chain := 0.0
	var chain_t := 0.0
	var idle := 0.0
	var side := 0
	var switches := 0
	var ang := 28.0
	var af := clampf((ang - DM.MIN_ANGLE) / (DM.FULL_ANGLE - DM.MIN_ANGLE), 0.0, 1.0)
	# a standing start: the first 4 seconds bring the car up to speed
	t = 4.0
	i = int(60.0 / track.step)
	while t < secs:
		var v: float = ai.profile[i % track.n] * 0.8
		var dt: float = track.step / maxf(v, 3.0)
		var c: float = track.curv_at(i)
		var kmh := v * 3.6
		if absf(c) > 1.0 / 110.0 and kmh > DM.MIN_KMH:
			chain += DM.RATE * af * kmh / 100.0 * dt
			chain_t += dt
			idle = 0.0
			var sd := int(signf(c))
			if side != 0 and sd != side and chain_t > 0.5:
				switches += 1
			side = sd
		elif chain > 0.0:
			idle += dt
			if idle > DM.BANK_GAP:
				total += chain * minf(DM.MAX_MULT, 1.0 + floorf(chain_t / DM.STEP_T) * 0.5 + switches * 0.5)
				chain = 0.0
				chain_t = 0.0
				switches = 0
				side = 0
		t += dt
		i += 1
	total += chain * minf(DM.MAX_MULT, 1.0 + floorf(chain_t / DM.STEP_T) * 0.5 + switches * 0.5)
	return int(total)
