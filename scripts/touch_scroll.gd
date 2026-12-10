extends Node
## Swipe to scroll any list on a touch screen. Godot's ScrollContainer only drags when the touch
## lands on empty space: on a button or a card the button takes the touch and the list never moves.
## This watches every press; once a finger moves far enough up or down it lets go of the button
## under it (so nothing is tapped by the swipe), scrolls the list under the finger and lets it
## glide on with the speed of the flick.

const START := 14.0      # pixels a finger moves before it counts as a swipe
const FRICTION := 5.0    # how quickly a flick slows down
const OFF := Vector2(-10000, -10000)

var _sc: ScrollContainer
var _start := Vector2.ZERO
var _from := 0.0
var _down := false
var _dragging := false
var _vel := 0.0
var _last_y := 0.0
var _last_t := 0
var _glide: ScrollContainer


func _input(event: InputEvent) -> void:
	# our own release of the button under the finger, far off screen (the window's stretch may
	# have scaled it, so look at the sign and size rather than the exact spot)
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and event.position.x < -5000.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_glide = null
			_sc = _list_at(event.position)
			_down = _sc != null
			_dragging = false
			_start = event.position
			_from = _sc.scroll_vertical if _sc else 0.0
			_vel = 0.0
			_last_y = event.position.y
			_last_t = Time.get_ticks_usec()
		elif _down:
			_down = false
			if _dragging:
				_dragging = false
				get_viewport().set_input_as_handled()
				if absf(_vel) > 120.0 and is_instance_valid(_sc):
					_glide = _sc
	elif event is InputEventMouseMotion and _down:
		if not is_instance_valid(_sc):
			_down = false
			return
		var d: Vector2 = event.position - _start
		if not _dragging and absf(d.y) > START and absf(d.y) > absf(d.x):
			_dragging = true
			_start = event.position
			_from = _sc.scroll_vertical
			_release_press()
		if _dragging:
			_sc.scroll_vertical = int(_from - (event.position.y - _start.y))
			var now := Time.get_ticks_usec()
			var dt := maxf((now - _last_t) / 1000000.0, 0.001)
			_vel = lerpf(_vel, -(event.position.y - _last_y) / dt, 0.5)
			_last_y = event.position.y
			_last_t = now
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _glide == null:
		return
	if not is_instance_valid(_glide) or not _glide.is_visible_in_tree() or absf(_vel) < 20.0:
		_glide = null
		return
	var before := _glide.scroll_vertical
	_glide.scroll_vertical = int(before + _vel * delta)
	if _glide.scroll_vertical == before:
		_glide = null
		return
	_vel *= exp(-FRICTION * delta)


## The button under the finger already saw the press: move off it and let go there, so it does
## not fire.
func _release_press() -> void:
	var mv := InputEventMouseMotion.new()
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	mv.position = OFF
	mv.global_position = OFF
	get_viewport().push_input(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = OFF
	up.global_position = OFF
	get_viewport().push_input(up)
	var f := get_viewport().gui_get_focus_owner()
	if f is BaseButton:
		(f as BaseButton).release_focus()


## The topmost list under a point that has more to show than fits.
func _list_at(p: Vector2) -> ScrollContainer:
	var best: ScrollContainer = null
	for n in get_tree().root.find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if not sc.is_visible_in_tree() or not sc.get_global_rect().has_point(p):
			continue
		var bar := sc.get_v_scroll_bar()
		if bar == null or bar.max_value - bar.page <= 1.0:
			continue
		best = sc
	return best
