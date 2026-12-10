extends Camera3D
## Chase, close chase, hood and bumper cameras with speed-sensitive field of view and shake.

var target: Node3D
var mode := 0
const MODES := ["Chase", "Close", "Hood", "Bumper"]
var _dir := Vector3.FORWARD  # direction the chase camera looks along (flat)
var _pos := Vector3.ZERO
var _shake := 0.0
var _fov := 62.0
var intro := 0.0
var orbit_center := Vector3.ZERO


func snap() -> void:
	if target == null:
		return
	_dir = _flat(-target.global_transform.basis.z, Vector3.FORWARD)
	_pos = _desired()
	global_position = _pos


static func _flat(v: Vector3, fallback: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.01 else fallback


func shake(a: float) -> void:
	_shake = maxf(_shake, a)


func _desired() -> Vector3:
	var car = target
	var d: Dictionary = car.spec.dims
	var L: float = d.length
	var H: float = d.height
	match mode:
		0:
			return car.global_position - _dir * (L * 0.5 + 4.6) + Vector3.UP * (H + 1.15)
		1:
			return car.global_position - _dir * (L * 0.5 + 2.6) + Vector3.UP * (H + 0.55)
	return car.global_position


func _physics_process(delta: float) -> void:
	if target == null:
		return
	var car = target
	var xf: Transform3D = car.global_transform
	var b := xf.basis
	var spd: float = car.linear_velocity.length()
	if intro > 0.0:
		intro -= delta
		var a := intro * 0.45 + 1.2
		var r := 9.0 + intro * 1.5
		global_position = car.global_position + Vector3(sin(a) * r, 2.2 + intro * 0.5, cos(a) * r)
		look_at(car.global_position + Vector3.UP * 0.6, Vector3.UP)
		fov = 55.0
		if intro <= 0.0:
			snap()
		return
	var d: Dictionary = car.spec.dims
	if mode <= 1:
		# look along the nose, leaning a little toward the direction of travel in slides
		var nose := _flat(-b.z, _dir)
		var vel := _flat(car.linear_velocity, nose) if spd > 4.0 else nose
		if vel.dot(nose) < 0.0:
			vel = nose  # reversing: keep looking forward
		var want := (nose * 0.75 + vel * 0.25).normalized()
		var k := 1.0 - exp(-delta * (5.5 if mode == 0 else 7.5))
		_dir = _dir.slerp(want, k).normalized() if _dir.dot(want) > -0.95 else want
		var des := _desired()
		_pos = _pos.lerp(des, 1.0 - exp(-delta * 14.0))
		# keep height tight to the car so crests do not swing the camera
		_pos.y = lerpf(_pos.y, des.y, 1.0 - exp(-delta * 20.0))
		# never end up behind a barrier: pull in along the line of sight
		var from: Vector3 = car.global_position + Vector3.UP * 1.3
		var q := PhysicsRayQueryParameters3D.create(from, _pos, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var dir := (_pos - from).normalized()
			global_position = hit.position - dir * 0.35 + Vector3.UP * 0.4
		else:
			global_position = _pos
		look_at(car.global_position + _dir * 5.0 + Vector3.UP * (d.height * 0.55), Vector3.UP)
	elif mode == 2:
		global_transform = xf * Transform3D(Basis(), Vector3(0, d.height * 0.84, d.front * 0.05))
	else:
		global_transform = xf * Transform3D(Basis(), Vector3(0, 0.55, -d.front + 0.1))
	var tf := 60.0 + clampf(spd * 3.6 / 300.0, 0.0, 1.0) * 14.0
	if mode >= 2:
		tf += 8.0
	_fov = lerpf(_fov, tf, 1.0 - exp(-delta * 3.0))
	fov = _fov
	# shake: impacts, kerbs and a little at speed
	var s := _shake + (0.02 if car.on_curb else 0.0) + clampf(spd - 55.0, 0.0, 40.0) * 0.0006
	if s > 0.001:
		h_offset = randf_range(-1, 1) * s * 0.4
		v_offset = randf_range(-1, 1) * s * 0.4
	else:
		h_offset = 0.0
		v_offset = 0.0
	_shake = move_toward(_shake, 0.0, delta * 1.5)
