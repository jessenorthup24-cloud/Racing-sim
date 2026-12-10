extends Node
## Plays interface and race announcer one-shots without position.

var _pool: Array = []
var volume := 0.0


func _ready() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


func ui(folder: String, name: String, db := 0.0, pitch := 1.0) -> void:
	var s := preload("res://scripts/car_audio.gd").stream(folder, name, false)
	if s == null:
		return
	for p in _pool:
		if not p.playing:
			p.stream = s
			p.volume_db = db + volume
			p.pitch_scale = pitch
			p.play()
			return
