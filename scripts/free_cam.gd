extends Control
## A free camera for photo mode and replays (update 76, Jesse: photo mode should be a free camera
## that stays wherever you pan it). The camera doesn't follow or orbit anything: it stays where
## you leave it.
##
## Touch: the pad at the bottom left moves it (up is forward, the sides slide), the two buttons
## beside it raise and lower it, dragging anywhere else turns it, and two fingers pinch to zoom.
## A tap that doesn't move sends `tapped` (photo mode uses it for a clean frame).
## Controller: left stick moves, right stick turns, the triggers lower and raise.
## Keyboard: WASD moves, Q and E lower and raise, the mouse wheel zooms.
##
## This Control is the on-screen pad and buttons. It draws nothing outside them and takes no GUI
## input itself: the touches are read in _input, so a finger on the pad and one turning the view
## work at the same time. Touches that start on `blockers` (the owner's buttons) are left alone.

signal tapped

const UI = preload("res://scripts/ui.gd")

const MOVE := 7.0        # metres a second at full pad
const RISE := 3.5
const LOOK := 0.0045     # radians per pixel of drag, scaled to a 720-line screen
const FOV_MIN := 14.0
const FOV_MAX := 80.0

var cam: Camera3D
var on := false
var controls_shown := true   # false for a clean frame: touches still turn the view and tap back
var blockers: Array = []   # Controls whose touches the camera ignores
var yaw := 0.0
var pitch := 0.0
var fov := 42.0
var pad_v := Vector2.ZERO
var _rise := 0.0
var _zoom := 0.0
var _touch := {}          # index -> {"pos", "start", "role", "moved"}
var _pinch_d := 0.0
var _pad_c := Vector2.ZERO
var _pad_r := 70.0
var _btn: Array = []      # [rect, rise, zoom, label]


func setup(c: Camera3D) -> void:
	cam = c
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


## Take over from another camera's view, so switching to the free camera doesn't jump.
func begin(from: Camera3D) -> void:
	on = true
	visible = true
	_touch.clear()
	pad_v = Vector2.ZERO
	_rise = 0.0
	_zoom = 0.0
	if from and from != cam:
		cam.global_transform = from.global_transform
		fov = clampf(from.fov, FOV_MIN, FOV_MAX)
	_from_basis()
	cam.fov = fov
	cam.make_current()


func end() -> void:
	on = false
	visible = false
	_touch.clear()
	pad_v = Vector2.ZERO


## Put the camera `dist` behind and a little above a point, looking at it, from the side it is
## already on (used to bring a car back into view).
func frame(target: Vector3, dist := 7.0) -> void:
	var back := cam.global_position - target
	back.y = 0.0
	if back.length() < 0.5:
		back = Vector3(0, 0, 1)
	back = back.normalized()
	cam.global_position = target + back * dist + Vector3.UP * dist * 0.28
	aim(target)


func aim(target: Vector3) -> void:
	if cam.global_position.distance_to(target) > 0.05:
		cam.look_at(target, Vector3.UP)
	_from_basis()


func _from_basis() -> void:
	var f := -cam.global_transform.basis.z
	yaw = atan2(-f.x, -f.z)
	pitch = asin(clampf(f.y, -1.0, 1.0))


func _apply() -> void:
	cam.global_transform.basis = Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)
	cam.fov = fov


# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	if not on or cam == null:
		return
	# real time, so the camera still moves while the game is paused or a replay runs slow
	var dt := clampf(delta / maxf(Engine.time_scale, 0.01), 0.0, 0.1)
	var mv := pad_v
	var rise := _rise
	var zoom := _zoom
	for j in Input.get_connected_joypads():
		var lx := Input.get_joy_axis(j, JOY_AXIS_LEFT_X)
		var ly := Input.get_joy_axis(j, JOY_AXIS_LEFT_Y)
		if Vector2(lx, ly).length() > 0.18:
			mv = Vector2(lx, ly)
		var rx := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.18 or absf(ry) > 0.18:
			yaw -= rx * 2.2 * dt
			pitch = clampf(pitch - ry * 1.6 * dt, -1.45, 1.45)
		rise += Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
	var kv := Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if kv != Vector2.ZERO:
		mv = kv.normalized()
	rise += float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	var p := cam.global_position
	if mv != Vector2.ZERO:
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		var k := pow(minf(mv.length(), 1.0), 1.6) * MOVE
		p += (right * mv.x - fwd * mv.y).normalized() * k * dt
	p.y += clampf(rise, -1.0, 1.0) * RISE * dt
	if zoom != 0.0:
		fov = clampf(fov * pow(1.8, -zoom * dt), FOV_MIN, FOV_MAX)
	# stay above the road and kerbs under the camera
	var space := cam.get_world_3d().direct_space_state
	if space:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p - Vector3.UP * 40.0, 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			p.y = maxf(p.y, hit.position.y + 0.25)
	cam.global_position = p
	_apply()
	queue_redraw()


# ------------------------------------------------------------------ touch
func _input(ev: InputEvent) -> void:
	if not on:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			var role := _role_at(ev.position)
			if role == "":
				return
			_touch[ev.index] = {"pos": ev.position, "start": ev.position, "role": role, "moved": 0.0}
			if role == "pad":
				_pad_to(ev.position)
			elif role.begins_with("btn"):
				var b: Array = _btn[int(role.substr(3))]
				_rise = b[1]
				_zoom = b[2]
			_pinch_reset()
			get_viewport().set_input_as_handled()
		elif _touch.has(ev.index):
			var t: Dictionary = _touch[ev.index]
			_touch.erase(ev.index)
			if t.role == "pad":
				pad_v = Vector2.ZERO
			elif t.role.begins_with("btn"):
				_rise = 0.0
				_zoom = 0.0
			elif t.role == "look" and t.moved < 12.0 and _looks() == 0:
				tapped.emit()
			_pinch_reset()
			get_viewport().set_input_as_handled()
	elif ev is InputEventScreenDrag and _touch.has(ev.index):
		var t: Dictionary = _touch[ev.index]
		t.moved += ev.relative.length()
		t.pos = ev.position
		if t.role == "pad":
			_pad_to(ev.position)
		elif t.role == "look":
			var looks := _look_points()
			if looks.size() >= 2:
				# two fingers: pinch to zoom
				var d: float = looks[0].distance_to(looks[1])
				if _pinch_d > 0.0:
					fov = clampf(fov * _pinch_d / maxf(d, 1.0), FOV_MIN, FOV_MAX)
				_pinch_d = d
			else:
				var s := LOOK * 720.0 / maxf(get_viewport_rect().size.y, 1.0) * (fov / 42.0)
				yaw -= ev.relative.x * s
				pitch = clampf(pitch - ev.relative.y * s, -1.45, 1.45)
		get_viewport().set_input_as_handled()
	elif ev is InputEventMagnifyGesture:
		fov = clampf(fov / ev.factor, FOV_MIN, FOV_MAX)
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		fov = clampf(fov * (0.92 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.08), FOV_MIN, FOV_MAX)


func _role_at(p: Vector2) -> String:
	if controls_shown:
		if p.distance_to(_pad_c) <= _pad_r * 1.25:
			return "pad"
		for i in _btn.size():
			if (_btn[i][0] as Rect2).grow(6.0).has_point(p):
				return "btn%d" % i
	for b in blockers:
		if controls_shown and is_instance_valid(b) and b.is_visible_in_tree() and b.get_global_rect().has_point(p):
			return ""
	return "look"


func _pad_to(p: Vector2) -> void:
	var v := (p - _pad_c) / _pad_r
	pad_v = v.limit_length(1.0)


func _looks() -> int:
	return _look_points().size()


func _look_points() -> Array:
	var out := []
	for k in _touch:
		if _touch[k].role == "look":
			out.append(_touch[k].pos)
	return out


func _pinch_reset() -> void:
	_pinch_d = 0.0


# ------------------------------------------------------------------ drawing
func _draw() -> void:
	if not controls_shown:
		return
	var vs := get_viewport_rect().size
	var k := vs.y / 720.0
	_pad_r = 66.0 * k
	_pad_c = Vector2(36.0 * k + _pad_r, vs.y - 120.0 * k - _pad_r)
	var dim := Color(0.04, 0.05, 0.07, 0.5)
	var edge := Color(1, 1, 1, 0.55)
	draw_circle(_pad_c, _pad_r, dim)
	draw_arc(_pad_c, _pad_r, 0.0, TAU, 48, edge, 1.5 * k, true)
	# arrows round the pad, and the thumb
	for a in 4:
		var d := Vector2.UP.rotated(a * PI * 0.5)
		var tip := _pad_c + d * _pad_r * 0.82
		var side := d.orthogonal() * 6.0 * k
		draw_colored_polygon(PackedVector2Array([tip, tip - d * 9.0 * k + side, tip - d * 9.0 * k - side]), Color(1, 1, 1, 0.5))
	draw_circle(_pad_c + pad_v * _pad_r * 0.7, 24.0 * k, Color(1, 1, 1, 0.75 if pad_v != Vector2.ZERO else 0.4))
	# raise, lower and zoom
	var bw := 64.0 * k
	var bh := 46.0 * k
	var x0 := _pad_c.x + _pad_r + 18.0 * k
	var y0 := _pad_c.y - _pad_r
	_btn = [
		[Rect2(x0, y0, bw, bh), 1.0, 0.0, "Up"],
		[Rect2(x0, y0 + bh + 8.0 * k, bw, bh), -1.0, 0.0, "Down"],
		[Rect2(x0 + bw + 8.0 * k, y0, bw, bh), 0.0, 1.0, "Zoom +"],
		[Rect2(x0 + bw + 8.0 * k, y0 + bh + 8.0 * k, bw, bh), 0.0, -1.0, "Zoom -"],
	]
	var f := UI.body(600)
	var fs := int(14.0 * k)
	for b in _btn:
		var r: Rect2 = b[0]
		var held: bool = (_rise != 0.0 and _rise == b[1]) or (_zoom != 0.0 and _zoom == b[2])
		draw_rect(r, Color(1, 1, 1, 0.3) if held else dim, true)
		draw_rect(r, edge, false, 1.5 * k)
		var tw := f.get_string_size(b[3], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(f, Vector2(r.get_center().x - tw * 0.5, r.get_center().y + fs * 0.35), b[3], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9))
