extends Node
## Swipe to scroll any list on a touch screen. Godot's ScrollContainer only drags when the touch
## lands on empty space: on a button or a card the button takes the touch and the list never moves.
## This watches every press; once a finger moves far enough it lets go of the button under it
## (so nothing is tapped by the swipe), scrolls the list under the finger and lets it glide on
## with the speed of the flick. Up and down scrolls a tall list, left and right a wide strip
## (build 24: the dealer's car strip and type chips), whichever way the finger first moves.

const START := 14.0      # pixels a finger moves before it counts as a swipe
const FRICTION := 5.0    # how quickly a flick slows down
const OFF := Vector2(-10000, -10000)

var _sc: ScrollContainer
var _cand_v: ScrollContainer   # the list under the press that scrolls up and down
var _cand_h: ScrollContainer   # and the one that scrolls left and right
var _horiz := false
var _start := Vector2.ZERO
var _from := 0.0
var _down := false
var _dragging := false
var _vel := 0.0
var _last := 0.0
var _last_t := 0
var _glide: ScrollContainer
var _glide_h := false


func _scroll_of(sc: ScrollContainer, h: bool) -> float:
	return float(sc.scroll_horizontal if h else sc.scroll_vertical)


func _set_scroll(sc: ScrollContainer, h: bool, v: float) -> void:
	if h:
		sc.scroll_horizontal = int(v)
	else:
		sc.scroll_vertical = int(v)


func _input(event: InputEvent) -> void:
	# our own release of the button under the finger, far off screen (the window's stretch may
	# have scaled it, so look at the sign and size rather than the exact spot)
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and event.position.x < -5000.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_glide = null
			_cand_v = _list_at(event.position, false)
			_cand_h = _list_at(event.position, true)
			_sc = null
			_down = _cand_v != null or _cand_h != null
			_dragging = false
			_start = event.position
			_vel = 0.0
			_last_t = Time.get_ticks_usec()
		elif _down:
			_down = false
			if _dragging:
				_dragging = false
				get_viewport().set_input_as_handled()
				if absf(_vel) > 120.0 and is_instance_valid(_sc):
					_glide = _sc
					_glide_h = _horiz
	elif event is InputEventMouseMotion and _down:
		var d: Vector2 = event.position - _start
		if not _dragging:
			var pick: ScrollContainer = null
			if absf(d.y) > START and absf(d.y) > absf(d.x):
				pick = _cand_v
				_horiz = false
			elif absf(d.x) > START and absf(d.x) > absf(d.y):
				pick = _cand_h
				_horiz = true
			if pick == null or not is_instance_valid(pick):
				if absf(d.x) > START * 3.0 or absf(d.y) > START * 3.0:
					_down = false
				return
			_sc = pick
			_dragging = true
			_start = event.position
			_from = _scroll_of(_sc, _horiz)
			_last = event.position.x if _horiz else event.position.y
			_release_press()
		if not is_instance_valid(_sc):
			_down = false
			return
		var at: float = event.position.x if _horiz else event.position.y
		var st: float = _start.x if _horiz else _start.y
		_set_scroll(_sc, _horiz, _from - (at - st))
		var now := Time.get_ticks_usec()
		var dt := maxf((now - _last_t) / 1000000.0, 0.001)
		_vel = lerpf(_vel, -(at - _last) / dt, 0.5)
		_last = at
		_last_t = now
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _glide == null:
		return
	if not is_instance_valid(_glide) or not _glide.is_visible_in_tree() or absf(_vel) < 20.0:
		_glide = null
		return
	var before := _scroll_of(_glide, _glide_h)
	_set_scroll(_glide, _glide_h, before + _vel * delta)
	if _scroll_of(_glide, _glide_h) == before:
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


## The topmost list under a point that has more to show than fits, up and down or (h) sideways.
func _list_at(p: Vector2, h := false) -> ScrollContainer:
	var best: ScrollContainer = null
	for n in get_tree().root.find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if not sc.is_visible_in_tree() or not sc.get_global_rect().has_point(p):
			continue
		var bar: ScrollBar = sc.get_h_scroll_bar() if h else sc.get_v_scroll_bar()
		if bar == null or bar.max_value - bar.page <= 1.0:
			continue
		if (sc.horizontal_scroll_mode if h else sc.vertical_scroll_mode) == ScrollContainer.SCROLL_MODE_DISABLED:
			continue
		best = sc
	return best
