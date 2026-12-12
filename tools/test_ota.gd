extends SceneTree
## Update flow (build 34): nothing downloads until asked, progress is reported, a damaged
## download is refused, and a good one is ready to restart into.
## Needs a local server: APEX_OTA_BASE=http://127.0.0.1:8765 with manifest.json, badhash.json, old.json,
## and APEX_OTA_BUILD=<the build manifest.json offers> (one above data/build.json).

var fails := 0

func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1


func _wait_state(o, states: Array, secs := 30.0) -> bool:
	var t := 0.0
	while not o.state in states and t < secs:
		await process_frame
		t += 1.0 / 60.0
	return o.state in states


func _clean() -> void:
	for f in ["game.pck", "game.json", "game.pck.part"]:
		DirAccess.remove_absolute("user://ota/" + f)


func _new_ota(manifest: String):
	OS.set_environment("APEX_OTA_TEST", OS.get_environment("APEX_OTA_BASE") + "/" + manifest)
	var o: Node = load("res://scripts/ota.gd").new()
	root.add_child(o)
	return o


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_clean()
	var o = _new_ota("old.json")
	o.check()
	ok(await _wait_state(o, ["up_to_date"]), "an older build reads as up to date")
	o.queue_free()

	o = _new_ota("manifest.json")
	o.check()
	ok(await _wait_state(o, ["available"]), "a newer build shows as available")
	var want := int(OS.get_environment("APEX_OTA_BUILD")) if OS.get_environment("APEX_OTA_BUILD") != "" else 99
	ok(o.available_build == want and o.size_bytes > 0, "build and size read from the manifest")
	var t := 0.0
	while t < 1.0:
		await process_frame
		t += 1.0 / 60.0
	ok(o.state == "available" and not FileAccess.file_exists("user://ota/game.pck"), "nothing downloads until asked")
	var seen := [0]
	o.progress.connect(func(d, _tot): seen[0] = maxi(seen[0], d))
	o.download()
	ok(o.state == "downloading", "download starts on request")
	ok(await _wait_state(o, ["ready", "failed"], 60.0), "download finishes")
	ok(o.state == "ready", "good download is ready")
	ok(seen[0] > 0, "progress reported")
	ok(o.downloaded_build() == want, "pack and info written")
	o.queue_free()

	# a fresh start with the pack waiting offers the restart straight away
	o = _new_ota("manifest.json")
	ok(o.state == "ready", "a waiting pack offers restart at launch")
	o.queue_free()

	_clean()
	o = _new_ota("badhash.json")
	o.check()
	await _wait_state(o, ["available"])
	o.download()
	ok(await _wait_state(o, ["ready", "failed"], 60.0) and o.state == "failed", "a damaged download is refused")
	ok(not FileAccess.file_exists("user://ota/game.pck") and not FileAccess.file_exists("user://ota/game.pck.part"), "nothing left behind")
	o.queue_free()
	_clean()
	print("OTA TESTS OK" if fails == 0 else "OTA TESTS FAILED %d" % fails)
	quit()
