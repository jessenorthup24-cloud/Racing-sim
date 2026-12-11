extends Node
## Over-the-air updates (build 34, Jesse: make the player aware and let them start it).
## The menu asks check(); when the manifest has a newer build the menu shows a card and the
## player taps Download. The pack downloads with progress, is checked against the manifest's
## size and hash, then the player taps Restart to apply it. Nothing downloads on its own.

signal state_changed(state: String)
signal progress(done_bytes: int, total_bytes: int)
signal status(text: String)
signal update_ready(build: int, notes: String)   # kept for older menus

const MANIFEST := "https://raw.githubusercontent.com/jessenorthup24-cloud/racing-sim-updates/main/manifest.json"
const DIR := "user://ota"
const RECHECK := 900.0   # seconds between checks while the game stays open

## idle, checking, available, downloading, ready, failed, up_to_date, need_apk
var state := "idle"
var available_build := 0
var notes := ""
var size_bytes := 0
var last_status := "Not checked yet"
var dismissed := false   # the player tapped Later on the card this session
var checked := false     # kept for the tests

var _manifest := {}
var _http: HTTPRequest
var _dl: HTTPRequest
var _last_check := -1.0e9


## The build this session is running (the pack boot loaded, or the app's own).
func running_build() -> int:
	var b: int = load("res://scripts/boot.gd").BUILD
	var vf := "res://data/build.json"
	if FileAccess.file_exists(vf):
		var d = JSON.parse_string(FileAccess.get_file_as_string(vf))
		if d is Dictionary:
			b = maxi(b, int(d.get("build", 0)))
	return b


## The newest build on this phone, downloaded or running.
func installed_build() -> int:
	return maxi(running_build(), downloaded_build())


func downloaded_build() -> int:
	if FileAccess.file_exists(DIR + "/game.json") and FileAccess.file_exists(DIR + "/game.pck"):
		var info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/game.json"))
		if info is Dictionary:
			return int(info.get("build", 0))
	return 0


func _ready() -> void:
	status.connect(func(t): if t != "": last_status = t)
	# a pack downloaded earlier but not running yet (the app was never restarted)
	var d := downloaded_build()
	if d > running_build():
		var info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/game.json"))
		available_build = d
		notes = str(info.get("notes", "")) if info is Dictionary else ""
		_set_state("ready", "Update %d is downloaded: restart to use it" % d)


func _set_state(s: String, text := "") -> void:
	state = s
	if text != "":
		status.emit(text)
	state_changed.emit(s)


func _enabled() -> bool:
	if OS.get_environment("APEX_OTA_TEST") != "":
		return true
	return not (OS.has_feature("editor") or DisplayServer.get_name() == "headless")


## Asks the server whether a newer build is out. Quiet when it isn't; force skips the
## wait between checks (the Settings button).
func check(force := false) -> void:
	if not _enabled() or state in ["checking", "downloading", "ready"]:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not force and now - _last_check < RECHECK:
		return
	_last_check = now
	checked = true
	DirAccess.make_dir_recursive_absolute(DIR)
	if _http == null:
		_http = HTTPRequest.new()
		_http.max_redirects = 10
		_http.timeout = 20.0
		add_child(_http)
		_http.request_completed.connect(_on_manifest)
	_set_state("checking", "Checking for updates…")
	var test := OS.get_environment("APEX_OTA_TEST")
	var url := MANIFEST if test == "" else test
	if _http.request(url + "?t=%d" % int(Time.get_unix_time_from_system())) != OK:
		_set_state("failed", "Couldn't check for updates")


func _on_manifest(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_set_state("failed", "Couldn't reach the update server")
		return
	var m = JSON.parse_string(body.get_string_from_utf8())
	if not (m is Dictionary):
		_set_state("failed", "The update info didn't read right")
		return
	var b := int(m.get("build", 0))
	if b <= running_build() or str(m.get("pck", "")) == "":
		_set_state("up_to_date", "Up to date")
		return
	if int(m.get("min_apk", 0)) > load("res://scripts/boot.gd").BUILD:
		_set_state("need_apk", "A new app version is out: install the latest APK")
		return
	_manifest = m
	available_build = b
	notes = str(m.get("notes", ""))
	size_bytes = int(m.get("size", 0))
	if downloaded_build() >= b:
		_set_state("ready", "Update %d is downloaded: restart to use it" % b)
		return
	_set_state("available", "Update %d is available" % b)


## Starts the download the player asked for.
func download() -> void:
	if state != "available" and state != "failed":
		return
	if _manifest.is_empty():
		check(true)
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	if _dl:
		_dl.queue_free()
	_dl = HTTPRequest.new()
	_dl.max_redirects = 10
	_dl.download_file = DIR + "/game.pck.part"
	_dl.use_threads = true
	_dl.download_chunk_size = 262144
	add_child(_dl)
	_dl.request_completed.connect(_on_pack.bind(available_build))
	if _dl.request(str(_manifest.get("pck", ""))) != OK:
		_set_state("failed", "The download couldn't start")
		return
	_set_state("downloading", "Downloading update %d…" % available_build)


func _process(_d: float) -> void:
	if state == "downloading" and _dl:
		var total := _dl.get_body_size()
		if total <= 0:
			total = size_bytes
		progress.emit(_dl.get_downloaded_bytes(), total)


func _on_pack(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray, b: int) -> void:
	var part := DIR + "/game.pck.part"
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		DirAccess.remove_absolute(part)
		_set_state("failed", "The download stopped. Check your connection and try again.")
		return
	var want_size := int(_manifest.get("size", 0))
	var want_hash := str(_manifest.get("sha256", ""))
	var f := FileAccess.open(part, FileAccess.READ)
	var got := f.get_length() if f else 0
	if f:
		f.close()
	if (want_size > 0 and got != want_size) or (want_hash != "" and FileAccess.get_sha256(part) != want_hash):
		DirAccess.remove_absolute(part)
		_set_state("failed", "The download came through damaged. Try again.")
		return
	var d := DirAccess.open(DIR)
	if d.file_exists("game.pck"):
		d.remove("game.pck")
	d.rename("game.pck.part", "game.pck")
	var j := FileAccess.open(DIR + "/game.json", FileAccess.WRITE)
	j.store_string(JSON.stringify({"build": b, "notes": notes}))
	j.close()
	_set_state("ready", "Update %d is downloaded: restart to use it" % b)
	update_ready.emit(b, notes)


## Saves and restarts the app so the boot scene loads the new pack.
func restart() -> void:
	var game := get_node_or_null("/root/Game")
	if game and game.has_method("save_game"):
		game.save_game()
	OS.set_restart_on_exit(true)
	get_tree().quit()
