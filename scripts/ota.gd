extends Node
## Over-the-air updates: checks a manifest on the game's GitHub releases, downloads a newer
## game pack in the background and tells the menu, which offers a restart to apply it.

signal update_ready(build: int, notes: String)
signal status(text: String)

const MANIFEST := "https://raw.githubusercontent.com/jessenorthup24-cloud/racing-sim-updates/main/manifest.json"
const DIR := "user://ota"
var http: HTTPRequest
var pending_build := 0
var notes := ""
var checked := false
var last_status := "Not checked yet"


func installed_build() -> int:
	var b: int = load("res://scripts/boot.gd").BUILD
	if FileAccess.file_exists(DIR + "/game.json"):
		var info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/game.json"))
		if info is Dictionary:
			b = maxi(b, int(info.get("build", 0)))
	var vf := "res://data/build.json"
	if FileAccess.file_exists(vf):
		var d = JSON.parse_string(FileAccess.get_file_as_string(vf))
		if d is Dictionary:
			b = maxi(b, int(d.get("build", 0)))
	return b


func _ready() -> void:
	status.connect(func(t): if t != "": last_status = t)


func check() -> void:
	var testing := OS.get_environment("APEX_OTA_TEST") != ""
	if checked or ((OS.has_feature("editor") or DisplayServer.get_name() == "headless") and not testing):
		return
	checked = true
	DirAccess.make_dir_recursive_absolute(DIR)
	http = HTTPRequest.new()
	http.max_redirects = 10
	http.timeout = 20.0
	add_child(http)
	http.request_completed.connect(_on_manifest)
	status.emit("Checking for updates…")
	var url := MANIFEST if not testing else OS.get_environment("APEX_OTA_TEST")
	if http.request(url + "?t=%d" % int(Time.get_unix_time_from_system())) != OK:
		status.emit("Update check failed")


func _on_manifest(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		status.emit("Update server unreachable")
		return
	var m = JSON.parse_string(body.get_string_from_utf8())
	if not (m is Dictionary):
		return
	var b := int(m.get("build", 0))
	if int(m.get("min_apk", 0)) > load("res://scripts/boot.gd").BUILD:
		status.emit("New app version out: install the latest APK")
		return
	if b <= installed_build() or str(m.get("pck", "")) == "":
		status.emit("Up to date")
		return
	pending_build = b
	notes = str(m.get("notes", ""))
	status.emit("Downloading update…")
	var dl := HTTPRequest.new()
	dl.max_redirects = 10
	dl.download_file = DIR + "/game.pck.part"
	dl.use_threads = true
	add_child(dl)
	dl.request_completed.connect(_on_pack.bind(b))
	dl.request(str(m.get("pck", "")))


func _on_pack(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray, b: int) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		status.emit("Update failed, will retry next launch")
		return
	var d := DirAccess.open(DIR)
	if d.file_exists("game.pck"):
		d.remove("game.pck")
	d.rename("game.pck.part", "game.pck")
	var f := FileAccess.open(DIR + "/game.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"build": b, "notes": notes}))
	f.close()
	status.emit("Update %d ready: reopen the app" % b)
	update_ready.emit(b, notes)


func restart() -> void:
	OS.set_restart_on_exit(true)
	get_tree().quit()
