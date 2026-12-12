extends SceneTree
## Works out each drag event's rival ahead (update 96), so the Drag page opens at once on a phone:
## a first pick and a second for when the player drives the first one's car. Writes
## data/drag_rivals.json.   godot --headless --path . -s res://tools/gen_drag_rivals.gd
const GameS = preload("res://scripts/game.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var g: Node = GameS.new()
	root.add_child(g)
	await process_frame
	var out := {}
	for e in g.drag_events():
		var a: Dictionary = g.drag_rival_pick(e, [])
		var b: Dictionary = g.drag_rival_pick(e, [a.id])
		out[e.id] = [a, b]
		print("RIVAL %s %s pi %d et %.2f / %s pi %d et %.2f" % [e.id, a.id, a.pi, a.et, b.id, b.pi, b.et])
	var f := FileAccess.open("res://data/drag_rivals.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	quit()
