extends SceneTree
## Vibration (update 110): which buzz each kind of event gives, how the level scales it, and that
## the rumbles wait for a hit's buzz and stop outside racing.
## godot --headless --path . -s tools/test_haptics.gd

const Haptics = preload("res://scripts/haptics.gd")

var fails := 0


class FakeGame:
	var s := {"haptics": true, "haptics_level": 2}
	func setting(k):
		return s[k]


class FakeCar:
	var speed_abs := 30.0
	var on_curb := false
	var scrape_t := 0.0
	var skid := 0.0
	var drift := 0.0
	var grounded := 4
	var on_gravel := 0.0   # rally (build 116) and rough road (build 122) read these
	var rough := 0.0


class LineCar:
	var prestart := true
	var rpm := 900.0
	var engine_load := 0.0
	var spec := {"redline": 7000.0, "electric": false}


class FakeRace:
	var player
	var cars := []


func check(name: String, ok: bool) -> void:
	print(("PASS  " if ok else "FAIL  ") + name)
	if not ok:
		fails += 1


func _init() -> void:
	var g := FakeGame.new()
	var r := FakeRace.new()
	var me := FakeCar.new()
	var rival := FakeCar.new()
	r.player = me
	r.cars = [me, rival]
	var h := Haptics.new()
	h.setup(g, r)
	# hits
	h.hit(0.1, rival)
	check("trading paint", h.last.kind == "paint" and h.last.ms > 45)
	h.hit(0.1, null)
	check("hitting a wall", h.last.kind == "hit")
	h.hit(0.8, null)
	check("crash is long and full", h.last.kind == "crash" and h.last.ms >= 250 and absf(h.last.amp - 0.7) < 0.01)
	var crash_ms: int = h.last.ms
	# the rumbles wait while the crash buzz runs
	me.on_curb = true
	var n := h.count
	h.tick(0.05, true)
	check("rumbles wait for a hit's buzz", h.count == n)
	for k in int(crash_ms / 50.0) + 2:
		h.tick(0.05, true)
	check("kerb rattle after it", h.last.kind == "kerb")
	# kerb pulses at a steady rate
	n = h.count
	for k in 60:
		h.tick(1.0 / 60.0, true)
	var per_s := h.count - n
	check("kerb rattle rate at 30 m/s (%d a second)" % per_s, per_s >= 8 and per_s <= 20)
	me.on_curb = false
	me.scrape_t = 0.1
	h.tick(1.0, true)
	check("barrier scrape", h.last.kind == "scrape")
	me.scrape_t = 0.0
	# light slide buzz
	me.drift = 0.6
	h.tick(1.0, true)
	check("drift buzz is light", h.last.kind == "slide" and h.last.amp < 0.35)
	var drift_amp: float = h.last.amp
	me.drift = 0.0
	me.skid = 0.5
	h.tick(1.0, true)
	check("slide buzz", h.last.kind == "slide")
	me.skid = 0.05
	n = h.count
	for k in 30:
		h.tick(1.0 / 60.0, true)
	check("gripping: nothing", h.count == n)
	# outside racing: nothing
	me.skid = 0.6
	n = h.count
	for k in 30:
		h.tick(1.0 / 60.0, false)
	check("not racing: nothing", h.count == n)
	# levels
	g.s.haptics_level = 3
	me.drift = 0.6
	me.skid = 0.0
	h.tick(1.0, true)
	check("strong is stronger", h.last.amp > drift_amp)
	g.s.haptics_level = 1
	h.hit(0.8, null)
	check("light crash is softer", h.last.amp < 0.5)
	# on the line (update 112): quiet at idle, a rumble while revving, a knock off the limiter
	g.s.haptics_level = 2
	var lc := LineCar.new()
	r.player = lc
	n = h.count
	for k in 60:
		h.line(1.0 / 60.0)
	check("line idle: nothing", h.count == n)
	lc.rpm = 4200.0
	lc.engine_load = 1.0
	n = h.count
	for k in 60:
		h.line(1.0 / 60.0)
	var mid_n := h.count - n
	check("line rev rumble (%d a second)" % mid_n, mid_n >= 4 and mid_n <= 12 and h.last.kind == "rev" and h.last.amp < 0.4)
	lc.rpm = 6650.0
	h.line(1.0 / 60.0)
	check("limiter knock", h.last.kind == "limiter")
	h.launch("perfect")
	check("launch shove", h.last.kind == "launch" and h.last.ms >= 60)
	lc.prestart = false
	n = h.count
	for k in 30:
		h.line(1.0 / 60.0)
	check("after the green: no line rumble", h.count == n)
	r.player = me
	g.s.haptics = false
	n = h.count
	h.hit(0.8, null)
	h.tap()
	h.tick(1.0, true)
	check("off: nothing at all", h.count == n)
	print("HAPTICS TESTS ", "OK" if fails == 0 else "FAILED (%d)" % fails)
	quit(1 if fails else 0)
