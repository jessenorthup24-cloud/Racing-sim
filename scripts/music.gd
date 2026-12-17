extends Node
## Soundtrack player: twelve original EDM and hip hop tracks made for the game (tools/music), shuffled,
## with crossfades.
## Created by Game at start-up. Menus and races each get their own track; pause ducks it.

const TRACKS := [
	["night_shift", "Night Shift"],
	["riviera_rush", "Riviera Rush"],
	["boulevard", "Boulevard"],
	["neon_drift", "Neon Drift"],
	["corniche", "Corniche"],
	["harbour_lights", "Harbour Lights"],
	["apex_drop", "Apex Drop"],
	["overtake", "Overtake"],
	["golden_hour", "Golden Hour"],
	["redline", "Redline"],
	["sunset_cruise", "Sunset Cruise"],
	["pit_lane", "Pit Lane"],
]
## Freeway Loop (build 152): its own playlist of hip hop instrumentals by other artists under free
## licences (data/freeway_music.json: id, title, artist, licence, source), credited as each one starts.
var freeway_tracks: Array = []
const FADE := 1.2
const MENU_DB := -3.0
const DUCK_DB := -9.0

signal now_playing(title: String)

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _order: Array = []
var _pos := 0
var _mode := ""        # "menu", "race" or ""
var _duck := 0.0
var _title := ""
var _id := ""
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	var fj := FileAccess.get_file_as_string("res://data/freeway_music.json")
	var fd = JSON.parse_string(fj) if fj != "" else null
	if fd is Array:
		freeway_tracks = fd
	_a = _player()
	_b = _player()
	_shuffle()


func _player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Master"
	p.volume_db = -80.0
	p.finished.connect(_on_finished.bind(p))
	add_child(p)
	return p


## The songs left on in Settings (build 47). Never empty: with everything off, all of them play.
func enabled() -> Array:
	var game := get_node_or_null("/root/Game")
	var off = game.setting("songs_off") if game else []
	var out := []
	for t in TRACKS:
		if not (off is Array and t[0] in off):
			out.append(t[0])
	if out.is_empty():
		for t in TRACKS:
			out.append(t[0])
	return out


## Settings changed which songs are on: deal a fresh order from them, and move off a song that
## was just switched off.
func songs_changed() -> void:
	_shuffle()
	if _mode != "" and _mode != "freeway" and _cur() != null and _cur().playing and not _id in enabled():
		_next()


func current_id() -> String:
	return _id


func _shuffle() -> void:
	var last: String = _id
	_order = enabled()
	if _mode == "freeway" and not freeway_tracks.is_empty():
		_order = []
		for t in freeway_tracks:
			_order.append(str(t.id))
	for i in range(_order.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = _order[i]
		_order[i] = _order[j]
		_order[j] = tmp
	if _order.size() > 1 and _order[0] == last:
		_order.append(_order.pop_front())
	_pos = 0


func level() -> float:
	var game := get_node_or_null("/root/Game")
	return clampf(float(game.setting("music")) if game else 0.6, 0.0, 1.0)


func _target_db() -> float:
	var v := level()
	if v <= 0.001:
		return -80.0
	return linear_to_db(v) + (MENU_DB if _mode == "menu" else 0.0) + _duck


func title() -> String:
	return _title


## Start a fresh track for this part of the game ("menu" or "race"). A menu keeps its track
## if one is already playing in the menus.
func play(mode: String) -> void:
	if OS.get_environment("APEX_NOMUSIC") != "":
		return
	if not is_inside_tree():
		play.call_deferred(mode)
		return
	if mode == _mode and _cur() != null and _cur().playing:
		return
	var relist := (mode == "freeway") != (_mode == "freeway")
	_mode = mode
	_duck = 0.0
	if relist:
		_shuffle()
	_next()


func stop(fade := FADE) -> void:
	_mode = ""
	for p in [_a, _b]:
		if p.playing:
			_fade(p, -80.0, fade, true)


func duck(on: bool) -> void:
	_duck = DUCK_DB if on else 0.0
	var p := _cur()
	if p and p.playing:
		_fade(p, _target_db(), 0.25, false)


## Re-read the volume setting (called when the slider moves).
func refresh() -> void:
	var p := _cur()
	if p == null:
		return
	if level() <= 0.001:
		p.volume_db = -80.0
		return
	if not p.playing and _mode != "":
		_next()
		return
	p.volume_db = _target_db()


## Move on to the next song now (update 43+: the Next song button in the pause menu).
func skip() -> void:
	if _mode == "" or level() <= 0.001:
		return
	_next()


func _cur() -> AudioStreamPlayer:
	return _a if _a.has_meta("cur") else (_b if _b.has_meta("cur") else null)


func _next() -> void:
	if level() <= 0.001:
		return
	if _pos >= _order.size():
		_shuffle()
	var id: String = _order[_pos]
	_pos += 1
	_id = id
	var s = load("res://assets/music/%s.ogg" % id)
	if s == null:
		return
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = false
	var old := _cur()
	var nu := _b if old == _a else _a
	if old:
		old.remove_meta("cur")
		_fade(old, -80.0, FADE, true)
	nu.set_meta("cur", true)
	nu.stream = s
	nu.volume_db = -40.0
	nu.play()
	_fade(nu, _target_db(), FADE * 0.8, false)
	for t in TRACKS:
		if t[0] == id:
			_title = t[1]
	for t in freeway_tracks:
		if str(t.id) == id:
			_title = "%s  ·  %s  (%s)" % [t.title, t.artist, t.licence]
	print("Music: ", _title, " (", _mode, ")")
	now_playing.emit(_title)


func _fade(p: AudioStreamPlayer, db: float, time: float, stop_after: bool) -> void:
	if p.has_meta("tw"):
		var old_tw = p.get_meta("tw")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	var tw := create_tween()
	tw.tween_property(p, "volume_db", db, time)
	if stop_after:
		tw.tween_callback(p.stop)
	p.set_meta("tw", tw)


func _on_finished(p: AudioStreamPlayer) -> void:
	if p.has_meta("cur") and _mode != "":
		_next()


func _exit_tree() -> void:
	for p in [_a, _b]:
		if p:
			p.stop()
			p.stream = null
			if p.has_meta("tw"):
				p.remove_meta("tw")
