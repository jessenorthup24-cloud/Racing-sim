extends Node
## Rivals who remember (update 104). Jesse wanted drivers who make grudges with you during a race
## and across races, remembering your crashes, overtakes and wins and wanting revenge, like the
## nemesis drivers in Grid Legends, and rivals who learn from the way you drive.
## - Hitting a driver, passing them and beating them raises their grudge (saved per driver in
##   game.save.rivals; game.gd fades it a little every race and adds the finish).
## - The biggest grudge, once big enough, makes that driver your nemesis: it hunts you (defends
##   every time, dives up the inside, brakes later racing you) and turns up in your fields.
## - The moment a driver becomes your nemesis in a race, the camera cuts to them for a few
##   seconds while your car drives itself, and Dee warns you. Once a race at most.
## - Rivals with a grudge, and Varga, move their braking points toward your best clean lap on
##   that track in that class, never later than their own tyres allow. Nobody's pace follows yours.

const AI = preload("res://scripts/ai_driver.gd")
const UI = preload("res://scripts/ui.gd")
const CUT := 3.4            # seconds the camera stays on a new nemesis
const QUIET_END := 450.0    # no cut this close to the finish: it waits for the results instead

var race
var game
var gain := {}              # driver name -> {"g", "hits", "passes"} this race
var live := {}              # driver name -> grudge now (going in, plus this race)
var nem := ""               # the nemesis now
var revealed := false       # the cut has played this race
var pending = null          # a new nemesis's car, waiting for a moment the cut can play
var cut_t := 0.0
var auto = null             # drives your car during the cut
var learn := {}             # your best clean lap here: {"time", "v": speed every 10 m}
var _key := ""
var _assists := {}
var _hit_cd := {}
var _pass_cd := {}
var _pass_g := {}
var _ahead := {}
var _vtr := PackedFloat32Array()
var _lap_clean := true
var _cuts0 := 0
var _banner: CanvasLayer
var _test := OS.get_environment("APEX_TEST") != ""
var _t_nem := float(OS.get_environment("APEX_NEMTEST")) if OS.get_environment("APEX_NEMTEST") != "" else -1.0


func setup(r) -> void:
	race = r
	game = r.game
	nem = game.nemesis()
	_key = game.learn_key(str(r.cfg.get("variant", r.cfg.track)), str(game.cls(r.cfg.car).id))
	learn = game.learned_lap(_key)
	if OS.get_environment("APEX_LEARNTEST") != "":
		learn = _test_lap()
	if OS.get_environment("APEX_NOLEARN") != "":
		learn = {}
	# test hook: starting grudges by grid order, "1=0.6,3=0.35" (the first rival on the grid at 0.6)
	var tg := {}
	for part in OS.get_environment("APEX_GRUDGE").split(",", false):
		tg[int(part.get_slice("=", 0))] = float(part.get_slice("=", 1))
	var k := 0
	for c in race.cars:
		if c == race.player or not race.ais.has(c):
			continue
		k += 1
		var d = race.ais[c]
		var g: float = game.grudge_base(d.name)
		if tg.has(k):
			g = tg[k]
		live[d.name] = g
		d.vs_player = g
		c.set_meta("grudge", g)
	if not tg.is_empty():
		nem = _pick()
	var nc = _car_of(nem)
	if nc:
		_hunt(nc)
	for c in race.ais:
		if c != race.player:
			_teach(c)
	if _test:
		var bits := []
		for c in race.ais:
			if c != race.player:
				var d = race.ais[c]
				bits.append("%s g%.2f%s learn %d" % [d.name, live.get(d.name, 0.0), " NEMESIS" if d.hunting else "", d.learned])
		print("RIVALS key %s lap %s nemesis '%s': %s" % [_key, str(learn.get("time", 0.0)), nem, ", ".join(bits)])


func _car_of(who: String):
	if who == "":
		return null
	for c in race.ais:
		if c != race.player and race.ais[c].name == who:
			return c
	return null


## Your nemesis: hunts you, and is as sharp on the brakes as its tyres allow where you are.
func _hunt(c) -> void:
	var d = race.ais[c]
	if d.hunting:
		return
	d.hunting = true
	d.nemesis = race.player
	d.late_brake = maxf(d.late_brake, 0.8)
	d.stubborn = maxf(d.stubborn, 0.85)
	d.temper = maxf(d.temper, 0.7)
	d.aggression = minf(d.aggression + 0.15, 1.2)
	c.set_meta("nemesis", true)


func _share(d) -> float:
	if d.hunting:
		return 0.75
	var g: float = live.get(d.name, 0.0)
	if g >= game.RIVAL_AT:
		return minf(0.3 + 0.6 * g, 0.6)
	if d.name == game.STORY_RIVAL:
		return 0.5
	if OS.get_environment("APEX_LEARNTEST") != "":
		return float(OS.get_environment("APEX_LEARNTEST"))
	return 0.0


func _teach(c) -> void:
	if learn.is_empty():
		return
	var d = race.ais[c]
	var sh := _share(d)
	if sh > 0.0:
		d.learn(learn.v, sh)


## Test hook: a lap braking at the tyres' full grip everywhere, from the first rival's own car.
func _test_lap() -> Dictionary:
	for c in race.ais:
		if c != race.player:
			var d = race.ais[c]
			var cap: PackedFloat32Array = d._passes(d._lim, 1.0)
			var v := PackedFloat32Array()
			var step: float = race.track.step
			v.resize(int(float(cap.size()) * step / 10.0) + 1)
			for i in cap.size():
				var b := int(float(i) * step / 10.0)
				v[b] = maxf(v[b], cap[i])
			return {"time": 1.0, "v": v}
	return {}


func _pick() -> String:
	var gs := {}
	for k in game.save.rivals:
		gs[k] = game.grudge_base(str(k))
	for k in live:
		gs[k] = live[k]
	return game.pick_nemesis(gs, nem, game.settled_now())


func add(c, amount: float, kind: String) -> void:
	if not race.ais.has(c) or c == race.player:
		return
	var d = race.ais[c]
	var who: String = d.name
	var gn: Dictionary = gain.get(who, {"g": 0.0, "hits": 0, "passes": 0})
	gn.g = float(gn.g) + amount
	gn[kind] = int(gn.get(kind, 0)) + 1
	gain[who] = gn
	var g := clampf(float(live.get(who, 0.0)) + amount, 0.0, 1.0)
	live[who] = g
	d.vs_player = g
	c.set_meta("grudge", g)
	if _test:
		print("GRUDGE t%.1f %s %s +%.2f -> %.2f" % [race.race_time, who, kind, amount, g])
	# a grudge that has grown big enough to learn from your laps learns now
	if g >= game.RIVAL_AT and g - amount < game.RIVAL_AT:
		_teach(c)
	var n2 := _pick()
	if n2 != nem and n2 != "":
		var nc = _car_of(n2)
		if nc == null:
			return
		var oc = _car_of(nem)
		if oc:
			oc.remove_meta("nemesis")
		nem = n2
		_hunt(nc)
		_teach(nc)
		if not revealed:
			pending = nc
		if _test:
			print("NEMESIS t%.1f %s" % [race.race_time, n2])


## A car hit by another (race.gd _count_hit): you hitting a rival.
func hit(c, o, strength: float) -> void:
	if o != race.player or cut_t > 0.0 or race.phase != "racing" or race.player_finished:
		return
	if not race.ais.has(c) or strength <= 0.03:
		return
	if race.race_time - float(_hit_cd.get(c, -99.0)) < 1.5:
		return
	_hit_cd[c] = race.race_time
	var amt := clampf(strength * 0.9, 0.04, 0.22)
	# from behind: you ran into them
	if race.ais[c]._gap(race.player) < -1.0:
		amt *= 1.4
	add(c, amt, "hits")


## Places changed (race.gd _positions): a rival you just passed on the road.
func positions() -> void:
	if race.phase != "racing" or race.player_finished or cut_t > 0.0:
		_ahead.clear()
		return
	var ps: Dictionary = race.state[race.player]
	var pp: int = ps.get("pos", 0)
	for c in race.ais:
		if c == race.player:
			continue
		var st: Dictionary = race.state[c]
		var ahead: bool = int(st.get("pos", 0)) < pp
		if race.race_time > 8.0 and _ahead.get(c, ahead) and not ahead and not st.finished and str(st.get("pit", "")) == "":
			var gap := float(ps.progress) - float(st.progress)
			var who: String = race.ais[c].name
			if gap < 30.0 and race.race_time - float(_pass_cd.get(c, -99.0)) > 8.0 and float(_pass_g.get(who, 0.0)) < 0.18:
				_pass_cd[c] = race.race_time
				_pass_g[who] = float(_pass_g.get(who, 0.0)) + 0.06
				add(c, 0.06, "passes")
		_ahead[c] = ahead


func step(delta: float) -> void:
	if _t_nem > 0.0 and race.race_time > _t_nem and race.phase == "racing":
		# test hook: the nearest rival takes a grudge big enough to become your nemesis
		_t_nem = -1.0
		var best = null
		var bd := INF
		for c in race.ais:
			if c != race.player:
				var dd: float = absf(race.ais[c]._gap(race.player))
				if dd < bd:
					bd = dd
					best = c
		if best:
			add(best, 0.7, "hits")
	if cut_t > 0.0:
		_lap_clean = false
		cut_t -= delta
		if cut_t <= 0.0 or race.phase != "racing":
			end_cut()
	elif pending != null and _can_cut():
		start_cut(pending)


func _can_cut() -> bool:
	if not is_instance_valid(pending) or race.phase != "racing" or race.player_finished or race.race_time < 8.0 or race.paused_ui:
		return false
	var st: Dictionary = race.state[race.player]
	if str(st.get("pit", "")) != "":
		return false
	var total: float = race.track.finish_s if race.track.p2p else float(race.cfg.laps) * race.track.length
	return total - float(st.progress) > QUIET_END


func driving() -> bool:
	return cut_t > 0.0 and auto != null


## The reveal: Jesse offered two ways, your car driving itself or everyone pausing. Your car
## drives itself (a steady driver, the race keeps going), so nobody gets a free run at you and
## the race doesn't stop dead mid-corner.
func start_cut(c) -> void:
	pending = null
	revealed = true
	cut_t = CUT
	var p = race.player
	_assists = {"abs_on": p.abs_on, "tc_on": p.tc_on, "stability_on": p.stability_on, "steer_assist": p.steer_assist,
		"auto_gears": p.auto_gears, "allow_auto_reverse": p.allow_auto_reverse}
	auto = AI.new()
	auto.name = "auto"
	auto.setup(p, race.track, 0.92, 0.15, 77)
	auto.race_t = 30.0   # past the start: no reaction delay
	auto.react = 0.0
	var who: String = race.ais[c].name
	if race.cam and race.cam.has_method("focus_on"):
		race.cam.focus_on(c, CUT)
	if race.hud:
		race.hud.visible_all(false)
	_show_banner(who, why(who) + "\nFinish ahead of them %d times to settle it" % game.FEUD_WINS)
	if race.radio:
		race.radio.say_now("nemesis", who)
	if _test:
		print("NEMCUT t%.1f %s (%s)" % [race.race_time, who, why(who)])


func end_cut() -> void:
	if auto == null and cut_t <= 0.0:
		return
	cut_t = 0.0
	auto = null
	var p = race.player
	for k in _assists:
		p.set(k, _assists[k])
	p.force_reverse = false
	if race.cam and race.cam.has_method("focus_on"):
		race.cam.focus_on(null, 0.0)
	if race.hud and race.results_ui == null and race.phase != "replay":
		race.hud.visible_all(true)
	if is_instance_valid(_banner):
		_banner.queue_free()
	if _test:
		print("NEMCUT_END t%.1f" % race.race_time)


## What you've done to them, for the banner and the grid: hits, passes and wins over them.
func why(who: String) -> String:
	var e: Dictionary = game.save.rivals.get(who, {})
	var gn: Dictionary = gain.get(who, {})
	var hits := int(e.get("hits", 0)) + int(gn.get("hits", 0))
	var passes := int(e.get("passes", 0)) + int(gn.get("passes", 0))
	var beaten := int(e.get("beaten", 0))
	var parts := []
	if hits > 0:
		parts.append("You've hit them %s" % _times(hits))
	if passes > 0:
		parts.append("passed them %s" % _times(passes))
	if beaten > 0:
		parts.append("beaten them %s" % _times(beaten))
	if parts.is_empty():
		return "They want revenge"
	var s: String = parts[0]
	if parts.size() == 2:
		s += " and " + parts[1]
	elif parts.size() == 3:
		s += ", " + parts[1] + " and " + parts[2]
	return s


static func _times(n: int) -> String:
	return "once" if n == 1 else ("twice" if n == 2 else "%d times" % n)


func _show_banner(who: String, sub: String) -> void:
	if is_instance_valid(_banner):
		_banner.queue_free()
	_banner = CanvasLayer.new()
	_banner.layer = 20
	add_child(_banner)
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.theme = UI.theme()
	_banner.add_child(box)
	# cinema bars
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.94)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 0.885
		bar.anchor_bottom = 0.115 if top else 1.0
		box.add_child(bar)
	var v := UI.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.anchor_left = 0.055
	v.anchor_top = 0.6
	v.anchor_right = 0.9
	v.anchor_bottom = 0.86
	v.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(v)
	var stripe := ColorRect.new()
	stripe.color = UI.BAD
	stripe.custom_minimum_size = Vector2(64, 4)
	stripe.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(stripe)
	v.add_child(UI.caps("New nemesis", 16, UI.BAD))
	var nm := UI.heading(who, 50)
	v.add_child(nm)
	v.add_child(UI.label(sub, 18, UI.TEXT, UI.body(500)))
	box.modulate.a = 0.0
	var tw := box.create_tween()
	tw.tween_property(box, "modulate:a", 1.0, 0.25)
	tw.tween_interval(maxf(CUT - 0.65, 0.5))
	tw.tween_property(box, "modulate:a", 0.0, 0.35)


## Your lap and its speed every 10 m (race.gd _lap_logic, from the first full lap).
func rec_speed(s: float, v: float) -> void:
	var b := int(s / 10.0)
	if b < 0 or b > 20000:
		return
	while _vtr.size() <= b:
		_vtr.append(maxf(v, 0.0))


func dirty() -> void:
	_lap_clean = false


## A lap done: a clean one quicker than the one kept here is kept for the rivals to learn from.
## Clean means no knock above a tap, no rewind, no corner cut, and you drove all of it.
func lap_done(lt: float) -> void:
	var cuts: int = race.skill.cuts if race.skill else 0
	var ok: bool = _lap_clean and cuts == _cuts0 and not race.track.p2p
	if race.autopilot and OS.get_environment("APEX_LEARNREC") == "":
		ok = false
	if ok and game.keep_learned_lap(_key, lt, _vtr):
		learn = {"time": lt, "v": _vtr}
		if _test:
			print("LEARNREC %s %.2f %d" % [_key, lt, _vtr.size()])
	_vtr = PackedFloat32Array()
	_lap_clean = true
	_cuts0 = cuts


func result() -> Dictionary:
	return {"gain": gain, "nemesis": nem, "revealed": revealed}
