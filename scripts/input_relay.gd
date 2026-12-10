extends Node
## Passes on input that nothing else used, even while the game is paused (for controller
## buttons on pause and results screens).

signal got(event: InputEvent)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _unhandled_input(event: InputEvent) -> void:
	got.emit(event)
