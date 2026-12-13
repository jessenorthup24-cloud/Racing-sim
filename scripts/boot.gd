extends Node
## First scene. Loads a downloaded update pack if one is newer than this build, then creates
## the game services and opens the menu. Keep this file small: it cannot be updated over the air.

const BUILD := 110
const PACK := "user://ota/game.pck"
const PACK_INFO := "user://ota/game.json"


func _ready() -> void:
	if FileAccess.file_exists(PACK) and FileAccess.file_exists(PACK_INFO):
		var info = JSON.parse_string(FileAccess.get_file_as_string(PACK_INFO))
		if info is Dictionary and int(info.get("build", 0)) > BUILD:
			if ProjectSettings.load_resource_pack(PACK, true):
				print("OTA pack loaded: build ", info.build)
	var root := get_tree().root
	for svc in [["Game", "res://scripts/game.gd"], ["Sfx", "res://scripts/sfx.gd"], ["Ota", "res://scripts/ota.gd"]]:
		if root.get_node_or_null(svc[0]) == null:
			var n: Node = load(svc[1]).new()
			n.name = svc[0]
			root.add_child.call_deferred(n)
	await get_tree().process_frame
	await get_tree().process_frame
	var target := OS.get_environment("APEX_SCENE")
	get_tree().change_scene_to_file(target if target != "" else "res://scenes/menu.tscn")
