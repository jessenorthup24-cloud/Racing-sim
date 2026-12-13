extends Node
## Dee on the radio (update 62): short calls from Dee, the mechanic from the story, during a race.
## Gaps, places won and lost, pressure from behind, a rival locking up ahead, M. Varga close by,
## knocks, the last lap and the result. Each call shows as a small card with Dee's line and plays a
## radio click and, where a recorded line exists, Dee's voice. Calls never pile up: one at a time,
## a few seconds apart, and the same call doesn't come round again for a while.

const UI = preload("res://scripts/ui.gd")
const VOICE_DIR := "res://assets/voice/dee/"

## id -> lines. Recorded lines live in assets/voice/dee/<id>_<n>.ogg (n from 1).
const LINES := {
	"start": ["Lights out. Keep it tidy into the first corner.", "Go, go! Clean start, that's all we need."],
	"gain": ["Nice move.", "Lovely, that's another one.", "Good pass. Now pull away."],
	"lose": ["Lost a place. Stay calm, you'll get it back.", "They got you there. Keep your head."],
	"lead": ["You're leading. Steady now.", "Nobody in front. Just drive."],
	"close_ahead": ["Gap's coming down. You're on them.", "Inside a second now. Look for a way past."],
	"close_behind": ["Someone's right on your gearbox. Cover the inside.", "Pressure behind. Don't leave them a gap."],
	"varga_behind": ["Varga's right behind you. Don't give an inch."],
	"varga_ahead": ["Varga's just ahead. Put the pressure on."],
	"nemesis": ["Watch out, you're making enemies out there.", "Watch your back, you have a new rival.", "That one's got it in for you now. Watch your back."],
	"nemesis_grid": ["Your nemesis is on the grid today. They haven't forgotten.", "Heads up, your nemesis is racing. Expect a fight."],
	"nemesis_behind": ["Your nemesis is right behind you. Don't give them an inch.", "They're coming for you. Cover the inside."],
	"nemesis_ahead": ["Your nemesis is just ahead. Time to settle this.", "There's your nemesis. Go and get them."],
	"rival_lock": ["They've locked up! Go, go!", "Big lockup ahead. That's your chance."],
	"hit_light": ["Bit of a tap there. Shake it off, you're fine.", "Easy! That's my paintwork you're leaning on.", "Felt that one from the garage. Still in one piece, crack on."],
	"hit_heavy": ["Ouch! That one's coming out of the repair budget.", "That was a big one. Keep it off the walls, yeah?", "Careful! I'll be up all night fixing that."],
	"half": ["Halfway. Keep it consistent."],
	"checkpoint": ["Checkpoint. Keep it flowing.", "Through the checkpoint. Good rhythm."],
	"last_stretch": ["Last checkpoint. Bring it home.", "Final stretch. Everything you've got."],
	"final_lap": ["Last lap. Bring it home.", "Final lap. Everything you've got."],
	"best_lap": ["That's your best lap. More of that.", "Quickest lap yet. Lovely."],
	"tyres": ["Tyres are going off. Be gentle in the slow corners."],
	"win": ["Get in! That's the win! Absolutely brilliant!", "Yes! First place! They never saw you coming!", "Winner! I told them you had it in you!", "That's how it's done! Take a bow, superstar!", "Champagne's on me tonight! What a drive!"],
	"podium": ["Podium! Get up there and soak it in!", "Top three! Next time, we take the top step.", "On the podium! Lovely stuff, we're getting close."],
	"tour_start": ["Grand Tour, round one. Six routes, one title. Let's make it count.", "Here we go, the Grand Tour. Pace yourself, it's a long trip."],
	"tour_last": ["Final round of the Grand Tour. Everything's on this one.", "Last route of the tour. Bring the title home."],
	"finish": ["That's the flag. Head up, we'll find more speed next time.", "Chequered flag. Back to the garage, I've got ideas.", "Done and dusted. We'll come back stronger."],
}
## more important calls can come sooner after the last one
const URGENT := ["rival_lock", "hit_heavy", "final_lap", "win", "podium", "finish", "start", "nemesis"]

var race
var _card: Control
var _card_sub: Label
var _card_text: Label
var _card_tw: Tween
const CarAudio = preload("res://scripts/car_audio.gd")
const ENG_DUCK := -4.0
var _eng_duck_to := 0.0


func _exit_tree() -> void:
	CarAudio.duck = 0.0
var _voice: AudioStreamPlayer
var _click: AudioStreamPlayer
var _since := 99.0          # seconds since the last call
var _used := {}             # id -> race time it was last used
var _poll := 0.0
var _pos := 0
var _pos_t := 0.0           # a new place has to hold a moment before Dee calls it
var _pos_said := 0
var _gap_ahead := 99.0
var _gap_behind := 99.0
var _half_said := false
var _tyres_said := false
var _started := false
var _queue: Array = []      # [id, sub] waiting for a gap between calls
var enabled := true
var lines_said := 0         # test stat
var _clips := {}            # loaded voice clips by path


func setup(r) -> void:
	race = r
	enabled = r.game == null or r.game.setting("radio") != false
	_voice = AudioStreamPlayer.new()
	add_child(_voice)
	_voice.finished.connect(func(): _duck(false))
	_click = AudioStreamPlayer.new()
	add_child(_click)
	# load every clip now, under the loading screen: loading one from storage the moment Dee
	# speaks was a stutter, worst at the green light (perf pass, build 80)
	if enabled:
		_clips["click"] = load(VOICE_DIR + "click.ogg") if ResourceLoader.exists(VOICE_DIR + "click.ogg") else null
		for id in LINES:
			for k in LINES[id].size():
				var path := VOICE_DIR + "%s_%d.ogg" % [id, k + 1]
				if ResourceLoader.exists(path):
					_clips[path] = load(path)


func _vol() -> float:
	var g = race.game
	return linear_to_db(maxf(0.01, float(g.setting("sfx")) if g and g.setting("sfx") != null else 0.9))


## A call from the race (lap done, knock, finish). Calls Dee would make anyway are polled below.
func event(kind: String, data = null) -> void:
	if not enabled:
		return
	match kind:
		"green":
			var c = race.cfg if race and "cfg" in race else {}
			if c is Dictionary and str(c.get("event", "")) == "grand_tour" and int(c.get("round", -1)) in [0, 5]:
				_say("tour_start" if int(c.round) == 0 else "tour_last")
			else:
				_say("start")
			# a nemesis on the grid (update 104): Dee says so once the start call is done
			var rv = race.rivals if race and "rivals" in race else null
			if rv and rv.nem != "" and rv._car_of(rv.nem) != null:
				_say("nemesis_grid", rv.nem)
		"lap":
			var done: int = data.done      # laps done before this one
			var laps: int = data.laps
			if data.final:
				_say("final_lap")
			elif data.best and done >= 1:
				_say("best_lap")
			elif not _half_said and laps >= 4 and (done + 1) * 2 >= laps:
				_half_said = true
				_say("half")
		"checkpoint":
			_say("last_stretch" if int(data.k) + 1 >= int(data.of) else "checkpoint")
		"hit":
			var s: float = data
			if s > 0.35:
				_say("hit_heavy")
			elif s > 0.15:
				_say("hit_light")
		"finish":
			var p: int = data
			_queue.clear()
			_say("win" if p == 1 else ("podium" if p <= 3 else "finish"), "P%d" % p, true)


func _process(delta: float) -> void:
	if CarAudio.duck != _eng_duck_to:
		CarAudio.duck = move_toward(CarAudio.duck, _eng_duck_to, delta * 16.0)
	_since += delta
	if not enabled or race == null or race.player == null:
		return
	if not _queue.is_empty() and _since > 3.0 and not _voice.playing:
		var q: Array = _queue.pop_front()
		_play(q[0], q[1])
	_poll -= delta
	if _poll > 0.0 or race.phase != "racing" or race.player_finished:
		return
	_poll = 0.25
	var st: Dictionary = race.state[race.player]
	var p: int = st.get("pos", 0)
	var t: float = race.race_time
	# places: wait until a new place has held for a second and a half
	if p != _pos:
		_pos = p
		_pos_t = 0.0
	else:
		_pos_t += 0.25
	if _pos_said == 0:
		_pos_said = p
	if _pos_t >= 1.5 and p != _pos_said and t > 10.0:
		if p < _pos_said:
			_say("lead" if p == 1 else "gain", "P%d" % p)
		else:
			_say("lose", "P%d" % p)
		_pos_said = p
	# gaps in seconds to the cars just ahead and behind
	var order: Array = race._order
	var i := order.find(race.player)
	var v := maxf(race.player.speed_abs, 12.0)
	var ga := 99.0
	var gb := 99.0
	var ahead = null
	var behind = null
	if i > 0:
		ahead = order[i - 1]
		ga = (float(race.state[ahead].progress) - float(st.progress)) / v
	if i >= 0 and i + 1 < order.size():
		behind = order[i + 1]
		gb = (float(st.progress) - float(race.state[behind].progress)) / v
	if t > 15.0:
		if ga < 0.8 and ga > 0.2 and _gap_ahead >= 1.2 and ahead != null and not race.state[ahead].finished:
			_say("nemesis_ahead" if _is_nemesis(ahead) else ("varga_ahead" if _is_varga(ahead) else "close_ahead"), "%.1f s ahead" % ga)
		if gb < 0.5 and _gap_behind >= 0.9 and behind != null:
			_say("nemesis_behind" if _is_nemesis(behind) else ("varga_behind" if _is_varga(behind) else "close_behind"), "%.1f s behind" % gb)
	if ga < 0.8 or ga > 1.2:
		_gap_ahead = ga
	if gb < 0.5 or gb > 0.9:
		_gap_behind = gb
	# a rival locking up just up the road
	for c in race.ais:
		var d = race.ais[c]
		if d.lock_t > 0.0 and c != race.player:
			var ds: float = float(race.state[c].progress) - float(st.progress)
			if ds > 3.0 and ds < 60.0:
				_say("rival_lock")
				break
	# tyres worn
	if race.tyres_on and not _tyres_said and race.player.tyre_wear > 0.55:
		_tyres_said = true
		_say("tyres")


func _is_nemesis(c) -> bool:
	return race.ais.has(c) and race.ais[c].hunting


## Straight away, over anything Dee was saying: a new nemesis (update 104).
func say_now(id: String, sub := "") -> void:
	if not enabled or not LINES.has(id):
		return
	_queue.clear()
	_used[id] = race.race_time
	if _voice.playing:
		_voice.stop()
	_play(id, sub)


func _is_varga(c) -> bool:
	return race.ais.has(c) and race.ais[c].name == "M. Varga"


func _say(id: String, sub := "", force := false) -> void:
	if not enabled or not LINES.has(id):
		return
	var t: float = race.race_time
	if not force and t - float(_used.get(id, -999.0)) < (60.0 if id in ["gain", "lose", "close_ahead", "close_behind"] else 30.0):
		return
	_used[id] = t
	var urgent := id in URGENT
	if force or (_since > (2.5 if urgent else 7.0) and not _voice.playing):
		_play(id, sub)
	elif urgent:
		_queue.push_front([id, sub])
	elif _queue.size() < 1:
		_queue.append([id, sub])


func _play(id: String, sub: String) -> void:
	var opts: Array = LINES[id]
	var k := randi() % opts.size()
	var text: String = opts[k]
	_since = 0.0
	lines_said += 1
	if OS.get_environment("APEX_TEST") != "":
		print("RADIO t%.1f %s: %s %s" % [race.race_time, id, text, sub])
	_show(text, sub)
	var click = _clips.get("click")
	if click:
		_click.stream = click
		_click.volume_db = _vol() - 10.0
		_click.play()
	var path := VOICE_DIR + "%s_%d.ogg" % [id, k + 1]
	if _clips.get(path) != null:
		_voice.stream = _clips[path]
		# (audio mix, build 81: up 2 dB, and the engines dip under it, so she carries on a phone)
		_voice.volume_db = _vol() + 1.0
		# a moment after the click, like someone keying the radio
		get_tree().create_timer(0.12).timeout.connect(func():
			if is_instance_valid(_voice):
				_duck(true)
				_voice.play())


## Music dips a little under Dee's voice, and comes back when she stops (not while paused).
## The engines and tyres dip a little too (build 81).
func _duck(on: bool) -> void:
	_eng_duck_to = ENG_DUCK if on else 0.0
	var g = race.game if race else null
	if g == null or g.music == null or (not on and race.paused_ui):
		return
	g.music.duck(on)


func _show(text: String, sub: String) -> void:
	if race.hud == null or race.hud.root == null:
		return
	# the card is built once (under the loading screen) and reused for every call, since
	# building it at the green light cost a stutter (perf pass, build 80)
	if not is_instance_valid(_card):
		_build_card()
	_card_sub.text = sub
	_card_sub.visible = sub != ""
	_card_text.text = text
	_card.visible = true
	_card.modulate.a = 0.0
	if _card_tw and _card_tw.is_valid():
		_card_tw.kill()
	_card_tw = _card.create_tween()
	_card_tw.tween_property(_card, "modulate:a", 1.0, 0.2)
	_card_tw.tween_interval(3.4)
	_card_tw.tween_property(_card, "modulate:a", 0.0, 0.5)
	_card_tw.tween_callback(_card.hide)


func _build_card() -> void:
	var pc := UI.panel(Vector4(16, 10, 18, 12), Color(0.05, 0.055, 0.07, 0.72), 14)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.anchor_top = 0.36
	pc.anchor_bottom = 0.36
	pc.offset_left = 20
	pc.custom_minimum_size = Vector2(0, 0)
	var h := UI.hbox(12)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(26, 30)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(func():
		# a handheld radio: body, aerial and three waves
		var c := UI.ACCENT
		icon.draw_rect(Rect2(3, 10, 12, 19), c, false, 2.0)
		icon.draw_line(Vector2(6, 10), Vector2(6, 2), c, 2.0)
		icon.draw_rect(Rect2(6, 14, 6, 4), c)
		for w in 3:
			icon.draw_arc(Vector2(15, 12), 4.0 + 3.5 * w, -0.9, 0.9, 8, c, 1.6))
	h.add_child(icon)
	var v := UI.vbox(2)
	var top := UI.hbox(8)
	top.add_child(UI.caps("Dee", 11, UI.ACCENT))
	_card_sub = UI.caps("x", 11)
	top.add_child(_card_sub)
	v.add_child(top)
	_card_text = UI.label("", 17, UI.TEXT, UI.body(600))
	_card_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_card_text.custom_minimum_size = Vector2(300, 0)
	v.add_child(_card_text)
	h.add_child(v)
	pc.add_child(h)
	race.hud.root.add_child(pc)
	_card = pc
	pc.visible = false
