extends Camera3D
const Prof := preload("res://scripts/prof.gd")
## Chase, close chase, hood, bumper and cockpit cameras with speed-sensitive field of view and shake.

const Cockpit = preload("res://scripts/cockpit.gd")
const HelmetCam = preload("res://scripts/helmet_cam.gd")

var target: Node3D
var mode := 0
const MODES := ["Chase", "Close", "Hood", "Bumper", "Cockpit"]
## The camera button's order: the cockpit (update 106) sits between the close chase and the hood.
const ORDER := [0, 1, 4, 2, 3]
## The cockpit view: built on first use for the player's car, shown only while it is the view.
var cockpit: Node3D = null
var _sway := Vector3.ZERO
## The helmet cam's overlay over the cockpit view (update 110): built with the cockpit, shown with it
var helmet: CanvasLayer = null
## (update 121) the soft cabin: a small camera that draws only the cockpit, at a fraction of the
## screen's size; its picture is laid softened over the view by the helmet layer. The main camera
## then leaves the cabin out, so the road and the world through the glass stay crystal clear.
var cabin_vp: SubViewport = null
var cabin_cam: Camera3D = null
var _cabin_scale := 0.4
var _cabin_sun: DirectionalLight3D = null
## the head turns into the corner and toward where a sliding car is going (update 121)
var head_yaw := 0.0
## Horizon tilt (build 138): with tilt steering the view rolls the way the phone turns, so the road's
## horizon stays level with the real world. race sets horizon_want (radians, + with the phone's right
## edge down) while the player steers, 0 otherwise; _roll eases to it.
var horizon_want := 0.0
var _roll := 0.0


static func next_mode(m: int) -> int:
	var i := ORDER.find(m)
	return ORDER[(i + 1) % ORDER.size()] if i >= 0 else 0
var _dir := Vector3.FORWARD  # direction the chase camera looks along (flat)
var _pos := Vector3.ZERO
var _shake := 0.0
var _fov := 62.0
var intro := 0.0
var orbit_center := Vector3.ZERO
# free look: the player swipes to swing the camera round the car; it drifts back behind on release
var look_yaw := 0.0
var look_pitch := 0.0
var look_hold := false
var _look_t := 0.0
## Drag runs (build 33): with the Chase camera, a side view from the player's side of the strip,
## a little behind the car and looking across and ahead, so both cars are in shot.
var side_dir := Vector3.ZERO
var side_fwd := Vector3.FORWARD
## Drag cuts (build 36, Jesse: no swiping, cut between angles during the run): "side" is the
## launch view above; the others ride with the car. drag_mode sets the shot as the run goes.
var drag_shot := "side"
var _shot_now := ""
## Look behind (update 101, Jesse: the mirror cost frame rate and wouldn't always go away). While
## the button is held, and for a moment after a tap, the camera turns to face back over the car,
## then cuts straight back. back_t counts down on its own, so the view can never stay stuck.
const BACK_TAP := 1.2               # seconds a quick tap shows what's behind
var back_hold := false
var back_t := 0.0
var _backed := false
var _held_t := 0.0
const BACK_MAX := 8.0
## A new nemesis (update 104): for a few seconds the camera leaves your car for theirs, low off
## their front corner and drifting slowly across, then cuts straight back to your car.
var focus: Node3D = null
var focus_t := 0.0
var _focus_len := 1.0


func focus_on(c: Node3D, t: float) -> void:
	focus = c
	focus_t = t
	_focus_len = maxf(t, 0.1)
	if c == null:
		snap()


func look_back(down: bool) -> void:
	back_hold = down
	if down:
		back_t = BACK_TAP


func looking_back() -> bool:
	return back_hold or back_t > 0.0
## Hood and bumper spots measured from each car's body (build 19, tools/bake_cams.gd):
## id -> [hood_y, hood_z, bumper_y, bumper_z] in the car's own space.
static var _cams := {}


static func cam_spot(car_id: String) -> Array:
	if _cams.is_empty():
		var f := FileAccess.open("res://data/cams.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_cams = d
		if _cams.is_empty():
			_cams = {"": []}
	return _cams.get(car_id, [])


## Swipe input in radians.
func look(dyaw: float, dpitch: float) -> void:
	look_yaw = wrapf(look_yaw + dyaw, -PI, PI)
	look_pitch = clampf(look_pitch + dpitch, -0.25, 0.9)
	_look_t = 1.4


func looking() -> bool:
	return look_hold or absf(look_yaw) > 0.004 or absf(look_pitch) > 0.004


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


func _side_view() -> bool:
	return side_dir != Vector3.ZERO and mode == 0 and not looking()


## Where a drag cut puts the camera and what it looks at, from the car and the strip's axes.
func _shot(name: String) -> Array:
	var car = target
	var d: Dictionary = car.spec.dims
	var p: Vector3 = car.global_position
	var f := side_fwd
	var sd := side_dir
	var L: float = d.length
	var W: float = d.width
	match name:
		"rear":
			# low behind the rear corner on the player's side, looking down the strip past the car
			return [p + sd * (W * 0.5 + 1.1) - f * (L * 0.5 + 2.6) + Vector3.UP * 0.45, p + f * 9.0 - sd * 0.4 + Vector3.UP * 0.7, 50.0]
		"high":
			# high off the player's side, a little ahead, both cars in the frame
			# aim across at the rival's lane, but stay on the player's car if the rival is far off
			return [p + sd * 11.0 - f * 2.0 + Vector3.UP * 6.5, p - sd * 2.4 + f * 3.5, 48.0]
		"wheel":
			# down by the front wheel, looking back along the flank
			return [p + sd * (W * 0.5 + 1.5) + f * (L * 0.5 + 0.5) + Vector3.UP * 0.35, p - f * (L * 0.35) + Vector3.UP * 0.5, 56.0]
	return []


func _side_pos() -> Vector3:
	var car = target
	var spd: float = car.linear_velocity.length()
	var back := 2.5 + clampf(spd * 0.05, 0.0, 3.5)
	return car.global_position + side_dir * 7.5 - side_fwd * back + Vector3.UP * 1.6


func _desired() -> Vector3:
	var car = target
	if _side_view():
		return _side_pos()
	var d: Dictionary = car.spec.dims
	var L: float = d.length
	var H: float = d.height
	var od := _dir.rotated(Vector3.UP, look_yaw)
	var dist := L * 0.5 + (2.6 if mode == 1 else 4.6)
	var h := H + (0.55 if mode == 1 else 1.15)
	# raise the camera over the car as the player swipes down
	var e := atan2(h - H * 0.5, dist) + look_pitch
	var r := Vector2(dist, h - H * 0.5).length()
	return car.global_position - od * r * cos(e) + Vector3.UP * (H * 0.5 + r * sin(e))


func _physics_process(delta: float) -> void:
	if Prof.on:
		var _p0 := Time.get_ticks_usec()
		_physics_process_body(delta)
		Prof.add("cam", Time.get_ticks_usec() - _p0)
		return
	_physics_process_body(delta)


func _physics_process_body(delta: float) -> void:
	if target == null:
		return
	var car = target
	var xf: Transform3D = car.global_transform
	var b := xf.basis
	var spd: float = car.linear_velocity.length()
	_roll = lerpf(_roll, horizon_want, 1.0 - exp(-delta * 14.0))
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
	if focus != null:
		if is_instance_valid(focus) and focus_t > 0.0:
			focus_t -= delta
			_focus_shot(focus)
			return
		focus = null
		snap()
	var d: Dictionary = car.spec.dims
	back_t = maxf(back_t - delta, 0.0)
	_held_t = _held_t + delta if back_hold else 0.0
	if _held_t > BACK_MAX:
		back_hold = false   # a lost finger lift (a pause, a call) can't leave the view turned round
	if looking_back() and side_dir == Vector3.ZERO:
		_look_behind(car, d)
		return
	if _backed:
		# straight back to the normal view, no swing round
		_backed = false
		snap()
	# free look eases back to straight behind once the finger is lifted
	if not look_hold and _look_t <= 0.0:
		var kl := 1.0 - exp(-delta * 3.5)
		look_yaw = wrapf(lerp_angle(look_yaw, 0.0, kl), -PI, PI)
		look_pitch = lerpf(look_pitch, 0.0, kl)
		if absf(look_yaw) < 0.004 and absf(look_pitch) < 0.004:
			look_yaw = 0.0
			look_pitch = 0.0
	elif not look_hold:
		_look_t -= delta
	var free := looking()
	var placed := true   # whether the branch below set the view afresh this tick (horizon roll)
	var cut := _shot(drag_shot) if _side_view() and drag_shot != "side" else []
	if not cut.is_empty():
		# a hard cut to the new angle, then it rides with the car
		global_position = cut[0]
		_pos = cut[0]
		placed = false
		look_at(cut[1], Vector3.UP)
		if _shot_now != drag_shot:
			_shot_now = drag_shot
			_fov = cut[2]
	elif _side_view():
		var des := _side_pos()
		# follow tight across and up, a touch looser along the strip so the launch pulls away
		var along := (des - _pos).dot(side_fwd)
		var rest := des - side_fwd * along
		_pos = rest + side_fwd * ((_pos - rest).dot(side_fwd) + along * (1.0 - exp(-delta * 25.0)))
		_pos = _pos.lerp(des, 1.0 - exp(-delta * 2.0))
		global_position = _pos
		look_at(car.global_position + side_fwd * 0.3 + Vector3.UP * (d.height * 0.4), Vector3.UP)
		placed = false   # the drag side shot is a camera on a stand: no horizon roll
	elif mode <= 1 or (free and mode != 4):
		# look along the nose, leaning a little toward the direction of travel in slides
		var nose := _flat(-b.z, _dir)
		var vel := _flat(car.linear_velocity, nose) if spd > 4.0 else nose
		if vel.dot(nose) < 0.0:
			vel = nose  # reversing: keep looking forward
		var want := (nose * 0.75 + vel * 0.25).normalized()
		var k := 1.0 - exp(-delta * (5.5 if mode == 0 else 7.5))
		if mode >= 2:
			want = nose
			k = 1.0
		_dir = _dir.slerp(want, k).normalized() if _dir.dot(want) > -0.95 else want
		var des := _desired()
		_pos = _pos.lerp(des, 1.0 - exp(-delta * (30.0 if free else 14.0)))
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
		var od := _dir.rotated(Vector3.UP, look_yaw)
		# looking ahead of the car from behind; at the car itself once swung round
		var ahead := 5.0 * clampf(1.0 - absf(look_yaw) * 0.9 - look_pitch * 1.2, 0.0, 1.0)
		look_at(car.global_position + od * ahead + Vector3.UP * (d.height * 0.55), Vector3.UP)
	elif mode == 4:
		# the cockpit: placed in _process, once the car's body has leaned for this frame
		placed = _cockpit() == null
		if _cockpit() == null:
			var sp := cam_spot(car.car_id)
			var p := Vector3(0, sp[0], sp[1]) if sp.size() == 4 else Vector3(0, d.height * 0.84, d.front * 0.05)
			global_transform = xf * Transform3D(Basis(), p)
	elif mode == 2:
		# just above the hood at the foot of the windscreen
		var sp := cam_spot(car.car_id)
		var p := Vector3(0, sp[0], sp[1]) if sp.size() == 4 else Vector3(0, d.height * 0.84, d.front * 0.05)
		global_transform = xf * Transform3D(Basis(), p)
	else:
		# just ahead of the nose at bumper height
		var sp := cam_spot(car.car_id)
		var p := Vector3(0, sp[2], sp[3]) if sp.size() == 4 else Vector3(0, 0.55, -d.front - 0.1)
		global_transform = xf * Transform3D(Basis(), p)
	if placed and absf(_roll) > 0.0005:
		# rolling the camera's right side down turns the picture the other way on screen, which
		# undoes the phone's turn in your hands
		rotate_object_local(Vector3.BACK, -_roll)
	var tf := 60.0 + clampf(spd * 3.6 / 300.0, 0.0, 1.0) * 14.0
	if mode == 4:
		# the cockpit: a natural eye's view, not a fisheye (Jesse, update 107: no super wide fov;
		# update 109: tighter still, so the road through the windscreen reads)
		tf = 48.0 + clampf(spd * 3.6 / 300.0, 0.0, 1.0) * 3.0
	elif mode >= 2:
		tf += 8.0
	if car.nos_t > 0.0:
		tf += 6.0 if mode != 4 else 2.5   # nitrous: the view opens up a little while the bottle burns (build 82)
	if _side_view():
		tf = 44.0 + clampf(spd * 3.6 / 300.0, 0.0, 1.0) * 8.0
		if not cut.is_empty():
			tf = cut[2] + clampf(spd * 3.6 / 300.0, 0.0, 1.0) * 6.0
	_fov = lerpf(_fov, tf, 1.0 - exp(-delta * 3.0))
	fov = _fov
	# shake: impacts, kerbs and a little at speed
	var s := _shake + (0.02 if car.on_curb else 0.0) + clampf(spd - 55.0, 0.0, 40.0) * 0.0006
	# loose gravel rattles the view too, more the rougher and faster it runs (Dec 13)
	# the body's own movement over the stage's uneven road does the rest (Dec 14: no made-up shake)
	s += car.rough * car.on_gravel * 0.004
	if mode == 4:
		s *= 0.5
	if s > 0.001:
		h_offset = randf_range(-1, 1) * s * 0.4
		v_offset = randf_range(-1, 1) * s * 0.4
	else:
		h_offset = 0.0
		v_offset = 0.0
	_shake = move_toward(_shake, 0.0, delta * 1.5)


func _cockpit() -> Node3D:
	if target == null or not ("is_player" in target) or not target.is_player:
		return null
	if cockpit != null and (not is_instance_valid(cockpit) or cockpit.car != target):
		cockpit = null
	if cockpit == null and target.model != null:
		cockpit = target.model.get_node_or_null("Cockpit")
		if cockpit == null:
			cockpit = Cockpit.make(target)
	return cockpit


## Whether the cockpit is the view right now (not during the intro, a nemesis cut, a look behind,
## a drag side shot, or while another camera such as photo mode or a replay has taken over).
func in_cockpit() -> bool:
	return mode == 4 and current and target != null and intro <= 0.0 and focus == null \
		and not looking_back() and not _side_view() and cockpit != null and is_instance_valid(cockpit)


func _ready() -> void:
	process_priority = 100   # after the cars have leaned their bodies for this frame
	cull_mask &= ~Cockpit.MIRROR_LAYER   # (update 129) the mirror's own shadowless sun is for the mirror alone


func _process(delta: float) -> void:
	# built once, early, for the player's car, so a switch to it mid-race doesn't stall a frame
	if target != null and current and (cockpit == null or not is_instance_valid(cockpit)):
		_cockpit()
	var live := in_cockpit()
	if cockpit != null and is_instance_valid(cockpit):
		cockpit.set_live(live)
	if helmet != null:
		helmet.visible = live
	if cabin_vp != null:
		cabin_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_DISABLED
	if not live:
		if near < 0.05:
			near = 0.08
		return
	near = 0.03
	var car = target
	# the head: a little lean against the g forces, and a free look round the cabin on a swipe
	var want := Vector3(clampf(-float(car.lat_g) * 0.012, -0.03, 0.03), clampf(-absf(float(car.long_g)) * 0.004, -0.01, 0.0), clampf(float(car.long_g) * 0.01, -0.025, 0.025))
	_sway = _sway.lerp(want, 1.0 - exp(-delta * 6.0))
	var head := Basis(Vector3.UP, look_yaw * 1.3) * Basis(Vector3.RIGHT, clampf(-look_pitch * 0.6, -0.5, 0.3))
	# (update 121, Jesse: the helmet cam should move like a head, turning a little left into a left
	# turn and right into a right, above all when drifting) a driver looks where the car is going
	# and into the corner ahead: toward the direction of travel when the car slides, plus a lead
	# from how fast it is turning; eased like a neck, not snapped
	var hy := 0.0
	var spd := float(car.linear_velocity.length())
	if spd > 3.0:
		var lv: Vector3 = car.global_transform.basis.inverse() * car.linear_velocity
		var travel := 0.0
		if -lv.z > 1.0:
			travel = atan2(-lv.x, -lv.z)      # + when the car is moving to the left of its nose
		var yr := float(car.angular_velocity.y)  # + turning left
		hy = clampf(travel * 0.6 + yr * 0.25, -0.4, 0.4) * clampf((spd - 3.0) / 6.0, 0.0, 1.0)
	head_yaw = lerpf(head_yaw, hy, 1.0 - exp(-delta * 3.5))
	var eye: Transform3D = cockpit.eye_xf()
	# the head turns about its own neck, so the eyes swing a touch the way it turns
	var neck := Basis(Vector3.UP, head_yaw)
	var eo: Vector3 = eye.origin + neck * Vector3(0, 0, -0.08) - Vector3(0, 0, -0.08)
	var xf := Transform3D(neck * eye.basis * head * Basis(Vector3.BACK, -float(car.lat_g) * 0.008), eo + _sway)
	# the body shakes with the engine (update 112); the seat soaks up most of it
	global_transform = car.model.global_transform * car.shake_undo(0.7) * xf
	if absf(_roll) > 0.0005:
		rotate_object_local(Vector3.BACK, -_roll)   # horizon tilt (build 138)
	var sc := get_tree().current_scene
	cockpit.rain = 1.0 if sc != null and sc.get("wet") == true else 0.0
	cockpit.tick(delta, get_tree().get_nodes_in_group("cars"))
	if helmet == null:
		helmet = HelmetCam.new()
		add_child(helmet)
		# Low graphics keeps the helmet's edge and skips the soft cabin
		var gm = get_node_or_null("/root/Game")
		var q := int(gm.setting("quality")) if gm and gm.has_method("setting") else 1
		if q > 0 and OS.get_environment("APEX_NOBLUR") == "":
			_cabin_scale = 0.5
			_make_cabin()
	if cabin_vp != null:
		_cabin_follow()
	helmet.place(self, bool(car.night), Vector2(-_sway.x * 0.6, _sway.y * 0.6))


func _make_cabin() -> void:
	cabin_vp = SubViewport.new()
	cabin_vp.name = "CabinView"
	cabin_vp.transparent_bg = true
	cabin_vp.msaa_3d = Viewport.MSAA_DISABLED
	cabin_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	cabin_vp.positional_shadow_atlas_size = 0
	cabin_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(cabin_vp)
	cabin_cam = Camera3D.new()
	cabin_cam.cull_mask = Cockpit.CABIN_LAYER
	# the cabin is all within arm's reach: a short far plane keeps its sun shadows to the cabin
	cabin_cam.far = 4.0
	var we := get_world_3d().environment if get_world_3d() else null
	var env: Environment = we.duplicate() if we else Environment.new()
	# no sky, glow or fog of its own: those are in the main view behind it
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.glow_enabled = false
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.ssao_enabled = false
	env.ssr_enabled = false
	cabin_cam.environment = env
	cabin_vp.add_child(cabin_cam)
	cabin_cam.current = true
	cull_mask &= ~Cockpit.CABIN_LAYER
	# a camera only sees the lights on its layers: the sun (and its shadow through the roof) and the
	# cabin lamp light the cabin here as they do in the main view
	_cabin_lights()
	cockpit.set_soft(true)
	helmet.set_cabin(cabin_vp.get_texture(), 1.5)


func _cabin_lights() -> void:
	# a camera only sees the lights on its layers. The cabin camera gets a light of its own along
	# the sun, without shadows (a second sun shadow for one small camera costs a phone too much),
	# dimmed to the shade the roof gives the cabin in the main view; and the cabin lamp
	if _cabin_sun == null or not is_instance_valid(_cabin_sun):
		for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			var sun := l as DirectionalLight3D
			if not sun.visible or sun.layers & Cockpit.CABIN_LAYER:
				continue
			_cabin_sun = DirectionalLight3D.new()
			_cabin_sun.name = "CabinSun"
			_cabin_sun.layers = Cockpit.CABIN_LAYER
			_cabin_sun.light_cull_mask = Cockpit.CABIN_LAYER
			_cabin_sun.light_color = sun.light_color
			_cabin_sun.light_energy = sun.light_energy * 0.45
			_cabin_sun.light_specular = sun.light_specular * 0.5
			_cabin_sun.shadow_enabled = false
			sun.add_child(_cabin_sun)
			break
	if cockpit != null and cockpit.lamp != null:
		cockpit.lamp.layers |= Cockpit.CABIN_LAYER


## Keep the cabin camera on the eye and its picture the screen's shape.
func _cabin_follow() -> void:
	if not cockpit.is_soft():
		cockpit.set_soft(true)
		_cabin_lights()
	var vs := get_viewport().get_visible_rect().size
	# follows the race's own 3D resolution scale, so a phone that has dropped it pays less here too
	var k := _cabin_scale * clampf(get_viewport().scaling_3d_scale, 0.5, 1.0)
	var want := Vector2i(maxi(int(vs.x * k), 16), maxi(int(vs.y * k), 16))
	if cabin_vp.size != want:
		cabin_vp.size = want
		helmet.cabin_size(want)
	cabin_cam.global_transform = global_transform
	cabin_cam.fov = fov
	cabin_cam.near = near
	cabin_cam.h_offset = h_offset
	cabin_cam.v_offset = v_offset


## Off the front corner of the focus car, low, drifting across its nose as the shot runs: the
## rival coming at you. Pulled in if a wall is in the way.
func _focus_shot(c) -> void:
	var d: Dictionary = c.spec.dims
	var k := clampf(1.0 - focus_t / _focus_len, 0.0, 1.0)
	var nose := _flat(-c.global_transform.basis.z, Vector3.FORWARD)
	var side := nose.cross(Vector3.UP).normalized()
	var at: Vector3 = c.global_position
	var L := float(d.length)
	var want: Vector3 = at + nose * (L * 0.5 + 5.2 - 1.4 * k) + side * lerpf(2.8, 1.2, k) + Vector3.UP * (0.75 + 0.25 * k)
	var from: Vector3 = at + Vector3.UP * 1.0
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, want, 1))
	if not hit.is_empty():
		want = hit.position - (want - from).normalized() * 0.35
	global_position = want
	look_at(at + nose * (L * 0.15) + Vector3.UP * (float(d.height) * 0.5), Vector3.UP)
	_fov = 38.0
	fov = _fov
	h_offset = 0.0
	v_offset = 0.0
	_pos = global_position


## Ahead of the car and above it, looking back over the roof at the road behind.
func _look_behind(car, d: Dictionary) -> void:
	_backed = true
	var nose := _flat(-car.global_transform.basis.z, _dir)
	var c: Vector3 = car.global_position
	var want: Vector3 = c + nose * (float(d.length) * 0.5 + 3.4) + Vector3.UP * (float(d.height) + 0.9)
	var from: Vector3 = c + Vector3.UP * 1.3
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, want, 1))
	if not hit.is_empty():
		want = hit.position - (want - from).normalized() * 0.35 + Vector3.UP * 0.4
	global_position = want
	look_at(c - nose * 6.0 + Vector3.UP * (float(d.height) * 0.6), Vector3.UP)
	_fov = 62.0
	fov = _fov
	h_offset = 0.0
	v_offset = 0.0
