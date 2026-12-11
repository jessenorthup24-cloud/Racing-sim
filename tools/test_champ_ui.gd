extends SceneTree
## Starts a real championship round through the menu flow, retires from it with the pause
## menu (APEX_UI_TEST drives the race), and checks the season moved on with no points for that round.
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var stash := {}


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func _run() -> void:
	for svc in [["Game", "res://scripts/game.gd"], ["Sfx", "res://scripts/sfx.gd"], ["Ota", "res://scripts/ota.gd"]]:
		var n: Node = load(svc[1]).new()
		n.name = svc[0]
		root.add_child(n)
	var g = root.get_node("Game")
	await process_frame
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	g.start_event(g.event("D_champ"))
	for i in 60 * 40:
		await process_frame
		if current_scene and current_scene.name != "Race" and i > 60:
			break
	var cs: Dictionary = g.save.champ.get("D_champ", {})
	print("CHAMP after retire: scene=", current_scene.name if current_scene else "?", " round=", cs.get("round", -1), " you=", cs.get("points", {}).get("You", 0), " others=", cs.get("points", {}).size(), " races=", g.save.stats.races)
	var you_fin: Array = cs.get("fin", {}).get("You", [])
	print("CHAMP UI TEST ", "OK" if int(cs.get("round", -1)) == 1 and int(cs.get("points", {}).get("You", -1)) == 0 and you_fin == [99] else "FAILED")
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
