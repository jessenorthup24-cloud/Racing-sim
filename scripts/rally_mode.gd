extends Node
## Rally (update 112): a gravel stage run against the clock. It adds to a time trial on a route:
## - the stage's other drivers, with times worked out from what the player's own car can do on
##   the stage (the winner's time is the gold, third place silver, sixth bronze),
## - splits at each checkpoint against the stage leader, with the place you'd be in,
## - pace notes read off the road ahead: direction and how sharp (6 fast to 1 slow, hairpin,
##   square), long, tightens, opens, the gap to the next one, jumps, crests and the bridge, on a
##   card at the top of the screen and, where the clips exist, called by the co-driver,
## - dust thrown up behind the car on the gravel,
## - the stage results board for the results screen.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")
const CarAudio = preload("res://scripts/car_audio.gd")
const VOICE_DIR := "res://assets/voice/codriver/"
const DIST_WORDS := {50: "d50", 100: "d100", 150: "d150", 200: "d200", 250: "d250", 300: "d300"}
const GRADE_WORDS := ["", "one", "two", "three", "four", "five", "six"]
const ENG_DUCK := -5.0

var race
var track
var player
var rivals: Array = []      # [{name, car, car_id, time}] sorted by time
var notes: Array = []       # [{s0, s1, kind, dir, grade, mods, gap, text, words}] by s0
var ideal_cum := PackedFloat32Array()   # ideal seconds from the start to each sample
var ideal_total := 1.0
var stage_pos := 0          # where the player's time puts them, once finished
var voice_on := true
var notes_called := 0       # test stat

var _next := 0              # first note not yet passed
var _called := -1           # last note the co-driver has called
var _card: PanelContainer
var _arrow: Control
var _note_l: Label
var _then_l: Label
var _shown := -1
var _voice: AudioStreamPlayer
var _say: Array = []        # words waiting to be spoken
var _clips := {}
var _dust: GPUParticles3D
var _haze: GPUParticles3D   # dust left hanging in the air behind the car (Dec 14)
var _split_card: PanelContainer
var _ducked := false
var _split_tw: Tween


func setup(r, p, targets: Array, cum: PackedFloat32Array, event_id: String, cls_id: String) -> void:
	race = r
	track = r.track
	player = p
	ideal_cum = cum
	ideal_total = maxf(cum[cum.size() - 1], 1.0) if cum.size() > 0 else 1.0
	voice_on = r.game == null or r.game.setting("radio") != false
	_make_rivals(targets, event_id, cls_id)
	_build_notes()
	_voice = AudioStreamPlayer.new()
	_voice.bus = "Master"
	_voice.volume_db = _vol()
	add_child(_voice)
	_voice.finished.connect(_speak_next)
	CarAudio.duck = 0.0
	_make_dust()


func _exit_tree() -> void:
	# leave no dip behind for the next race
	CarAudio.duck = 0.0
	_duck(false)


# ------------------------------------------------------------------ rivals
func _make_rivals(t: Array, event_id: String, cls_id: String) -> void:
	rivals.clear()
	if t.size() < 3:
		return
	var gold: float = t[2]
	var silver: float = t[1]
	var bronze: float = t[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(event_id + "times")
	var times := [gold, lerpf(gold, silver, rng.randf_range(0.35, 0.6)), silver, lerpf(silver, bronze, rng.randf_range(0.2, 0.4)),
		lerpf(silver, bronze, rng.randf_range(0.6, 0.8)), bronze, bronze * rng.randf_range(1.015, 1.03), bronze * rng.randf_range(1.045, 1.08)]
	var who: Array = race.game.rally_rivals(event_id, cls_id) if race.game else []
	for i in times.size():
		var nm := "Driver %d" % (i + 1)
		var cid := ""
		if i < who.size():
			nm = str(who[i][0])
			cid = str(who[i][1])
		var cname: String = str(race.game.base(cid).name) if race.game and cid != "" else ""
		rivals.append({"name": nm, "car": cname, "car_id": cid, "time": float(times[i])})


## Where a time would put you among the stage's drivers (1 = stage win).
func place_for(t: float) -> int:
	var p := 1
	for rv in rivals:
		if float(rv.time) < t:
			p += 1
	return p


## The results board: the rivals and you, by time.
func rows(t: float) -> Array:
	var all := []
	for rv in rivals:
		all.append({"name": rv.name, "car": rv.car, "car_id": rv.car_id, "time": rv.time, "best": rv.time, "player": false})
	var me := {"name": "You", "car": str(race.game.base(race.cfg.car).name) if race.game else "", "car_id": str(race.cfg.car),
		"time": t if t > 0.0 else 99999.0, "best": t, "player": true}
	all.append(me)
	all.sort_custom(func(a, b): return float(a.time) < float(b.time))
	for i in all.size():
		all[i].pos = i + 1
		if all[i].player:
			stage_pos = i + 1
	return all


## A checkpoint: your time against the leader's split there, and the place it would give you.
func split(k: int, t: float, sample: int) -> void:
	if rivals.is_empty() or ideal_cum.is_empty():
		return
	var frac := ideal_cum[clampi(sample, 0, ideal_cum.size() - 1)] / ideal_total
	var lead: float = float(rivals[0].time) * frac
	var p := 1
	for rv in rivals:
		if float(rv.time) * frac < t:
			p += 1
	var d := t - lead
	var head := "Split %d  ·  P%d" % [k + 1, p]
	var sub := "%s%.2f to %s" % ["+" if d >= 0.0 else "−", absf(d), str(rivals[0].name)] if p > 1 else "Fastest so far, %.2f clear" % absf(d)
	race.hud.show_message(head, sub, 2.6, UI.GOOD if p == 1 else (UI.GOLD if p <= 3 else UI.TEXT))


# ------------------------------------------------------------------ pace notes
## Reads the road from the start to the finish: bends from the change of heading along the
## centre line, then jumps, crests and the bridge from the stage's own data.
func _build_notes() -> void:
	notes.clear()
	var last: int = track.finish_i
	var st: float = track.step
	var kap := PackedFloat32Array()
	kap.resize(last + 1)
	for i in last + 1:
		# flat headings: a jump or a crest bends the road up, not sideways
		var a: Vector3 = track.fwd[track.idx(i - 3)] * Vector3(1, 0, 1)
		var b: Vector3 = track.fwd[track.idx(i + 3)] * Vector3(1, 0, 1)
		a = a.normalized()
		b = b.normalized()
		var ang := acos(clampf(a.dot(b), -1.0, 1.0))
		var sgn := 1.0 if (b - a).dot(track.right[track.idx(i)]) > 0.0 else -1.0
		kap[i] = sgn * ang / (6.0 * st)
	# bends: runs one way past 1/320 m, short lulls inside a bend kept in it
	var thr := 1.0 / 320.0
	var i := 0
	var runs := []
	while i <= last:
		if absf(kap[i]) < thr:
			i += 1
			continue
		var sgn := signf(kap[i])
		var j := i
		var gap := 0
		var end := i
		while j <= last:
			if kap[j] * sgn >= thr:
				end = j
				gap = 0
			else:
				gap += 1
				if gap > 6:
					break
			j += 1
		runs.append([i, end, sgn])
		i = end + 1
	for rn in runs:
		var i0: int = rn[0]
		var i1: int = rn[1]
		var ang := 0.0
		var kmax := 0.0
		var k_in := 0.0
		var k_out := 0.0
		var third := maxi((i1 - i0) / 3, 1)
		for k in range(i0, i1 + 1):
			var a := absf(kap[k])
			ang += a * st
			kmax = maxf(kmax, a)
			if k <= i0 + third:
				k_in = maxf(k_in, a)
			if k >= i1 - third:
				k_out = maxf(k_out, a)
		var deg := rad_to_deg(ang)
		var r := 1.0 / maxf(kmax, 1e-4)
		var length := (i1 - i0) * st
		if deg < 14.0 and r > 150.0:
			continue
		var grade := 6
		for g in [[25.0, 1], [38.0, 2], [55.0, 3], [80.0, 4], [125.0, 5]]:
			if r < g[0]:
				grade = g[1]
				break
		var kind := "bend"
		if r < 20.0 and deg > 110.0:
			kind = "hairpin"
		elif deg > 70.0 and deg < 112.0 and r < 32.0 and length < 62.0:
			kind = "square"
		var mods := []
		if kind == "bend" and deg > 100.0 and length > 60.0:
			mods.append("long")
		if kind != "hairpin" and length > 24.0:
			if k_out > k_in * 1.6 and k_out > 1.0 / 90.0:
				mods.append("tightens")
			elif k_in > k_out * 1.6 and k_in > 1.0 / 90.0:
				mods.append("opens")
		notes.append({"s0": i0 * st, "s1": i1 * st, "kind": kind, "dir": "right" if rn[2] > 0.0 else "left", "grade": grade, "mods": mods, "deg": deg})
	for jp in track.jumps:
		var js: float = float(jp[0]) * st
		if js > 20.0 and js < last * st:
			notes.append({"s0": js - 6.0, "s1": js + 10.0, "kind": "jump" if float(jp[1]) >= 1.4 else "crest", "big": float(jp[1]) >= 2.0, "dir": "", "grade": 0, "mods": []})
	for m in track.marks:
		if str(m.get("type", "")) == "bridge":
			var bs: float = minf(float(m.get("s0_i", 0)), float(m.get("s1_i", 0))) * st
			if bs > 20.0 and bs < last * st:
				notes.append({"s0": bs, "s1": bs + 10.0, "kind": "bridge", "dir": "", "grade": 0, "mods": []})
	notes.sort_custom(func(a, b): return float(a.s0) < float(b.s0))
	notes.append({"s0": last * st - 1.0, "s1": last * st, "kind": "finish", "dir": "", "grade": 0, "mods": []})
	for k in notes.size():
		var n: Dictionary = notes[k]
		var gap := 9999.0
		if k + 1 < notes.size():
			gap = float(notes[k + 1].s0) - float(n.s1)
		n.gap = gap
		n.text = _note_text(n)
		n.words = _note_words(n)


func _note_text(n: Dictionary) -> String:
	match str(n.kind):
		"hairpin":
			return "Hairpin %s" % n.dir
		"square":
			return "Square %s" % n.dir
		"jump":
			return "Big jump" if n.get("big", false) else "Jump"
		"crest":
			return "Crest"
		"bridge":
			return "Bridge"
		"finish":
			return "Flat to finish"
	var t := "%s %d" % [str(n.dir).capitalize(), n.grade]
	if n.mods.has("long"):
		t = "Long " + t.to_lower()
	if n.mods.has("tightens"):
		t += " tightens"
	elif n.mods.has("opens"):
		t += " opens"
	return t


func _note_words(n: Dictionary) -> Array:
	match str(n.kind):
		"hairpin":
			return ["hairpin", n.dir]
		"square":
			return ["square", n.dir]
		"jump":
			return ["big_jump" if n.get("big", false) else "jump"]
		"crest":
			return ["crest"]
		"bridge":
			return ["bridge"]
		"finish":
			return ["flat", "finish"]
	var w := []
	if n.mods.has("long"):
		w.append("long")
	w.append(n.dir)
	w.append(GRADE_WORDS[n.grade])
	if n.mods.has("tightens"):
		w.append("tightens")
	elif n.mods.has("opens"):
		w.append("opens")
	return w


## The distance to the next note, as the co-driver says it ("into" when it comes straight after).
func _gap_text(gap: float) -> String:
	if gap < 30.0:
		return "into"
	if gap > 320.0:
		return ""
	return str(clampi(int(snappedf(gap, 50.0)), 50, 300))


func _gap_words(gap: float) -> Array:
	if gap < 30.0:
		return ["into"]
	if gap > 320.0:
		return []
	return [DIST_WORDS[clampi(int(snappedf(gap, 50.0)), 50, 300)]]


func build_hud(root: Control) -> void:
	_card = UI.panel(Vector4(18, 8, 22, 10), Color(0.05, 0.055, 0.07, 0.7), 14)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_card.position = Vector2(-190, 124)
	_card.custom_minimum_size = Vector2(380, 0)
	root.add_child(_card)
	var h := UI.hbox(14)
	_card.add_child(h)
	_arrow = Control.new()
	_arrow.custom_minimum_size = Vector2(64, 64)
	_arrow.draw.connect(_draw_arrow)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_arrow)
	var v := UI.vbox(0)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_note_l = UI.label("", 30, UI.TEXT, UI.display(700))
	v.add_child(_note_l)
	_then_l = UI.label("", 16, UI.MUTED, UI.body(600))
	v.add_child(_then_l)
	h.add_child(v)
	_card.modulate.a = 0.0


## The note's symbol: an arrow bent as far as the bend turns, for a jump or crest a hump.
func _draw_arrow() -> void:
	if _shown < 0 or _shown >= notes.size():
		return
	var n: Dictionary = notes[_shown]
	var c := Vector2(32, 34)
	var col := _note_col(n)
	var kind := str(n.kind)
	if kind in ["jump", "crest"]:
		var pts := PackedVector2Array()
		for k in 17:
			var x := -26.0 + k * 52.0 / 16.0
			pts.append(c + Vector2(x, 12.0 - 22.0 * cos(x / 26.0 * PI * 0.5)))
		_arrow.draw_polyline(pts, col, 6.0, true)
		if kind == "jump":
			_arrow.draw_line(c + Vector2(-6, -18), c + Vector2(6, -26), col, 4.0, true)
			_arrow.draw_line(c + Vector2(4, -16), c + Vector2(14, -22), col, 4.0, true)
		return
	if kind in ["bridge", "finish"]:
		if kind == "bridge":
			_arrow.draw_line(c + Vector2(-26, 0), c + Vector2(26, 0), col, 6.0, true)
			for x in [-18.0, 0.0, 18.0]:
				_arrow.draw_line(c + Vector2(x, 0), c + Vector2(x, 14), col, 4.0, true)
		else:
			for row in 3:
				for k in 4:
					if (row + k) % 2 == 0:
						_arrow.draw_rect(Rect2(c + Vector2(-24 + k * 12, -18 + row * 12), Vector2(12, 12)), col)
		return
	# turn: a stem up then an arc bending by the bend's angle, with a head
	var sgn := 1.0 if n.dir == "right" else -1.0
	var turn := deg_to_rad(clampf(float(n.get("deg", 60.0)), 25.0, 175.0))
	var pts2 := PackedVector2Array()
	var p := c + Vector2(-sgn * 6.0, 26.0)
	var hd := Vector2(0, -1)
	pts2.append(p)
	p += hd * 14.0
	pts2.append(p)
	var steps := 10
	var arc_len := 30.0 if n.grade >= 4 else 24.0
	for k in steps:
		hd = hd.rotated(sgn * turn / steps)
		p += hd * arc_len / steps
		pts2.append(p)
	_arrow.draw_polyline(pts2, col, 6.0, true)
	var side := hd.orthogonal()
	_arrow.draw_colored_polygon(PackedVector2Array([p + hd * 12.0, p + side * 8.0, p - side * 8.0]), col)


func _note_col(n: Dictionary) -> Color:
	if str(n.kind) in ["hairpin", "square"] or int(n.grade) in [1, 2]:
		return UI.BAD
	if str(n.kind) == "jump" or int(n.grade) == 3:
		return UI.GOLD
	return UI.TEXT


# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player) or not race.state.has(player):
		return
	var st: Dictionary = race.state[player]
	var s: float = float(st.s)
	if int(st.lap) < 1 and s > track.length * 0.5:
		s -= track.length   # still on the run-up to the start line
	if bool(st.finished):
		s = 1e9
	while _next < notes.size() and float(notes[_next].s1) < s:
		_next += 1
	# after a rewind the car is back behind notes already passed: pick them up again, so the
	# co-driver calls the bend the car is now heading into
	while _next > 0 and float(notes[_next - 1].s1) >= s:
		_next -= 1
		_called = mini(_called, _next - 1)
	# the call comes earlier the faster the car goes
	var ahead := clampf(player.speed_abs * 2.8 + 40.0, 70.0, 230.0)
	var want := -1
	if _next < notes.size() and float(notes[_next].s0) - s < ahead:
		want = _next
	if race.phase == "racing" and want >= 0 and want > _called:
		_call(want)
	if want != _shown:
		_shown = want
		if _card:
			if want < 0:
				_card.create_tween().tween_property(_card, "modulate:a", 0.0, 0.25)
			else:
				var n: Dictionary = notes[want]
				_note_l.text = n.text
				_note_l.add_theme_color_override("font_color", _note_col(n))
				var gt := _gap_text(float(n.gap))
				var nx := "" if want + 1 >= notes.size() else str(notes[want + 1].text)
				_then_l.text = ("" if gt == "" or nx == "" else ("into " + nx if gt == "into" else "%s then %s" % [gt, nx]))
				_card.modulate.a = 1.0
				_arrow.queue_redraw()
	_dust_step()
	var eng := ENG_DUCK if _ducked else 0.0
	if race.radio == null and CarAudio.duck != eng:
		CarAudio.duck = move_toward(CarAudio.duck, eng, delta * 16.0)


## The co-driver's level (build 133): the sound effects setting, 3 dB above the engines, as loud
## as Dee on the radio. Before it was a fixed -2 dB that the engine and the gravel drowned out.
func _vol() -> float:
	var g = race.game if race else null
	return linear_to_db(maxf(0.01, float(g.setting("sfx")) if g and g.setting("sfx") != null else 0.9)) + 3.0


## While the co-driver talks the engines dip 5 dB and the music dips as under Dee's voice, and
## they come back when the call ends.
func _duck(on: bool) -> void:
	if on == _ducked:
		return
	_ducked = on
	var g = race.game if race else null
	if g and g.music and not (not on and race.paused_ui):
		g.music.duck(on)


## The co-driver calls a note, and the one straight after it when they run together.
func _call(k: int) -> void:
	_called = k
	notes_called += 1
	if not voice_on or race.autopilot and OS.get_environment("APEX_VOICE") == "":
		return
	var words: Array = (notes[k].words as Array).duplicate()
	var g := float(notes[k].gap)
	if g < 30.0 and k + 1 < notes.size():
		words += ["into"]
		words += notes[k + 1].words
		_called = k + 1
		g = float(notes[k + 1].gap)
	words += _gap_words(g)
	if _voice.playing:
		_say += words
	else:
		_say = words
		_speak_next()


func _speak_next() -> void:
	while not _say.is_empty():
		var w: String = _say.pop_front()
		var path := VOICE_DIR + w + ".ogg"
		if not _clips.has(path):
			_clips[path] = load(path) if ResourceLoader.exists(path) else null
		if _clips[path] != null:
			_voice.stream = _clips[path]
			_voice.volume_db = _vol()
			_voice.play()
			_duck(true)
			return
	_duck(false)


# ------------------------------------------------------------------ dust
## Dust off the gravel: big soft puffs in the colour of the stage, more the faster you go and the
## more you slide. Kept few on Low.
func _make_dust() -> void:
	var p := GPUParticles3D.new()
	var q: int = int(race._q)
	p.amount = [22, 36, 50][clampi(q, 0, 2)]   # Dec 14: more dust (Jesse)
	p.lifetime = 1.0
	p.emitting = false
	# a trail that keeps its shape behind the car at any speed, so the chase camera always sees it
	p.local_coords = true
	var pm := ParticleProcessMaterial.new()
	var half := absf(float(player.wheels[2].pos.x))
	# thrown off the outside of each rear tyre, where the body does not hide it
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	var pts := Image.create(2, 1, false, Image.FORMAT_RGBF)
	pts.set_pixel(0, 0, Color(-maxf(half, 0.6) - 0.1, 0.0, 0.0))
	pts.set_pixel(1, 0, Color(maxf(half, 0.6) + 0.1, 0.0, 0.0))
	pm.emission_point_texture = ImageTexture.create_from_image(pts)
	pm.emission_point_count = 2
	pm.direction = Vector3(0, 0.25, 1.0)
	pm.spread = 22.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 7.0
	pm.gravity = Vector3(0, 0.3, 0)
	pm.damping_min = 2.0
	pm.damping_max = 3.2
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 0.8
	pm.scale_max = 1.4
	var cv := Curve.new()
	cv.max_value = 3.0
	cv.add_point(Vector2(0.0, 0.5))
	cv.add_point(Vector2(0.4, 1.2))
	cv.add_point(Vector2(1.0, 1.9))
	var ct := CurveTexture.new()
	ct.curve = cv
	pm.scale_curve = ct
	var shade := 0.4 if race.builder.night else (0.75 if race.builder.dusk else 1.0)
	var dc := Color(0.72, 0.6, 0.45) * shade
	var grad := Gradient.new()
	grad.set_color(0, Color(dc, 0.0))
	grad.set_color(1, Color(dc, 0.0))
	grad.add_point(0.1, Color(dc, 0.5))
	grad.add_point(0.55, Color(dc, 0.26))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(2.1, 2.1)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = race.smoke_texture()
	m.particles_anim_h_frames = 2
	m.particles_anim_v_frames = 2
	m.particles_anim_loop = false
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 0.6
	m.distance_fade_max_distance = 2.5
	m.disable_receive_shadows = true
	qm.material = m
	p.draw_pass_1 = qm
	p.position = Vector3(0, 0.25, float(player.wheels[2].pos.z) + 0.5)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -2, -12), Vector3(20, 10, 24))
	player.add_child(p)
	_dust = p
	# wet gravel throws no dust
	if race.wet:
		_dust.amount = maxi(_dust.amount / 3, 6)
	_make_haze(dc, m)


## The cloud a rally car leaves behind it (Dec 14; Jesse: "make it kick more dust up behind the
## tires and the dust sort of lingers"): world-space puffs that drift up and spread for a few
## seconds where the car passed, so the road behind hangs in a brown haze. Few, big and faint,
## to keep the overdraw low on a phone.
func _make_haze(dc: Color, base_mat: StandardMaterial3D) -> void:
	var p := GPUParticles3D.new()
	var q: int = int(race._q)
	p.amount = [14, 24, 36][clampi(q, 0, 2)]
	p.lifetime = [3.0, 4.0, 5.0][clampi(q, 0, 2)]
	p.emitting = false
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	var half := absf(float(player.wheels[2].pos.x))
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(maxf(half, 0.6) + 0.3, 0.2, 0.6)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 60.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0.25, 0.12, 0.1)   # a light drift on the air
	pm.damping_min = 0.4
	pm.damping_max = 0.8
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -8.0
	pm.angular_velocity_max = 8.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 0.9
	pm.scale_max = 1.4
	var cv := Curve.new()
	cv.max_value = 4.0
	cv.add_point(Vector2(0.0, 0.8))
	cv.add_point(Vector2(0.3, 2.0))
	cv.add_point(Vector2(1.0, 3.6))
	var ct := CurveTexture.new()
	ct.curve = cv
	pm.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(dc, 0.0))
	grad.set_color(1, Color(dc, 0.0))
	grad.add_point(0.08, Color(dc, 0.32))
	grad.add_point(0.45, Color(dc, 0.2))
	grad.add_point(0.8, Color(dc, 0.06))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(2.6, 2.6)
	var m: StandardMaterial3D = base_mat.duplicate()
	m.distance_fade_min_distance = 1.0
	m.distance_fade_max_distance = 4.0
	qm.material = m
	p.draw_pass_1 = qm
	p.position = Vector3(0, 0.4, float(player.wheels[2].pos.z) + 0.6)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# the puffs stay where they were made while the car drives on: a box big enough that the
	# cloud behind is never culled while the car is near it
	p.visibility_aabb = AABB(Vector3(-160, -20, -160), Vector3(320, 60, 320))
	if race.wet:
		p.amount = maxi(p.amount / 3, 4)
	player.add_child(p)
	_haze = p


func _dust_step() -> void:
	if _dust == null:
		return
	var v: float = player.speed_abs
	var on: bool = player.on_gravel > 0.3 and v > 5.0 and player.grounded >= 2 and race.phase in ["racing", "finished"]
	_dust.emitting = on
	if on:
		_dust.amount_ratio = clampf(v / 30.0 * 0.7 + player.skid * 0.5, 0.25, 1.0) * (0.35 if race.wet else 1.0)
	if _haze:
		var hz: bool = on and v > 8.0
		_haze.emitting = hz
		if hz:
			_haze.amount_ratio = clampf(v / 35.0 + player.skid * 0.4, 0.3, 1.0) * (0.3 if race.wet else 1.0)
