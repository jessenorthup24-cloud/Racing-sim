extends Node3D
## The garage hub (build 145, Jesse: "We are turning the garage into a hub where players walk
## around. Instead of a main menu, there should be a desk with a computer the player walks up to
## for dealer. A desk with a tool box where the player can tune his vehicle. A desk with trophies
## to view his trophy cards." Then his Lo-Fi Customs model "for the tuning and upgrades shop").
##
## Two places: his luxury garage hall, where the cars stand in their bays and the current one on
## the plinth in the middle, and the Lo-Fi Customs shop next door, through the hall's doors.
##
##   hall:    a computer desk (Dealer), a trophy cabinet (Trophy cards), the race board on the far
##            wall (Race), the goals board beside it (Goals), a locker (change character), the
##            way out to Lo-Fi Customs, and every car: tap one to walk over and drive it.
##   customs: the current car in a service bay, the tool chests (Tuning, upgrades, paint), the
##            office computer (Dealer) and the roll-up doors back to the hall.
##
## Tap to walk (Jesse's pick): a tap on the floor walks there round anything in the way, a tap on
## a desk, board or car walks up to it and opens it; a drag turns the camera, which sits behind
## the player (third person) and swings in behind as they walk. Paths come from a navigation
## mesh baked once per place when the menu opens, from the floor less the furniture and cars.
## The pages (dealer, garage, race...) are the menu's own, opened over the 3D; closing one comes
## back to walking.

const Characters = preload("res://scripts/characters.gd")
const UI = preload("res://scripts/ui.gd")
const Shaders = preload("res://scripts/shaders.gd")
const Toon = preload("res://scripts/toon.gd")
const CarShadow = preload("res://scripts/car_shadow.gd")

signal use_station(action: String)

## build 154 (Jesse: "everything in the hub is far too spread out... somewhat close to each other in
## the back of the showroom"): the desks, boards, locker and the shop's door gather round the race
## board on the far wall, in the hall's own frame
const DESK_Z := -29.0      # the dealer's desk and the trophy cabinet, either side of the aisle
const LOUNGE_Z := -22.5    # the locker and the lounge, just in front of them
const BOARD_CAM := Vector3(-22.0, 3.0, 3.0)   # Race page camera: hall z, height, aim height on the board (build 156)
const DOOR_X := 10.0       # the doors to Lo-Fi Customs, in the far wall right of the race board, past the trophies
const CUSTOMS_AT := Vector3(0, 0, 420)   # the shop stands far off in the same world, out of sight
const CUSTOMS_FLOOR := 0.18
const CUSTOMS_LAYER := 16
## weight (build 146): how fast the player gets going and stops (m/s per s), how fast they can
## turn walking and at a run (rad/s), and the turns on the spot played a little brisker
const ACCEL := 2.6
const DECEL := 3.6
const TURN_WALK := 6.5
const TURN_RUN := 3.2
const TURN_CLIP_SPEED := 1.3
const CAM_DIST := 4.6
const CAM_H := 1.45

var menu
var game
var space := "hall"
var active := false
var player: Node3D
var _ch: Node3D
var _anim: AnimationTree
var _sp: Dictionary = Characters.SPEEDS["m"]
var _g := "m"
var _yaw_rate := 0.0
var _accel := 0.0
var _lat := 0.0              # sideways speed while side-stepping (left +)
var _strafe_to := Vector3.INF
var _turning := ""           # the turn on the spot playing
var _turn_t := 0.0
var _turn_from := 0.0
var _turn_k := 1.0
var _turn_then := Callable()
var _jump_t := 0.0
var _side_w := 0.0
var turns_played := 0       # for the hub test
var _race_lit: Array = []   # the race board's screen and RACE sign, kept on behind the Race page (build 156)
var shots_taken := 0        # Race/Tune by a car sent the player to a station (build 155, for the hub test)
# build 147 (Jesse: "switch to a normal virtual joystick and interact button for movement")
const JOY_R := 95.0
var _joy_idx := -1           # the finger on the stick
var _joy_center := Vector2.ZERO
var _joy_vec := Vector2.ZERO
var _joy_ui: Control
var _use_ui: PanelContainer
var _use_l: Label
var _use_k: Label
var _use_row: HBoxContainer
var _use_btns: Array = []   # [Control, action]: the card's buttons, hit by hand like the stick
var _use_key := ""          # the station and car the card was built for
var _clip := ""
var cam: Camera3D
var _yaw := 0.0
var _pitch := 0.3
var _dist := CAM_DIST
var _cam_follow := true
var _path := PackedVector3Array()
var _pi := 0
var _target := ""          # the station the player is walking to ("" a plain walk)
var _face_dir := Vector3.ZERO
var _speed := 0.0
var _heading := 0.0
var _press := {}           # touch/mouse: index -> [start pos, time, dragged]
var _hall_floor := 0.0
var stations: Array = []   # {id, space, stand, face, pick, pick_r, action, label}
var _regions := {}         # space -> NavigationRegion3D
var _bounds := {}          # space -> [Transform3D to world, Rect2 in local xz, ceiling]
var _marker: MeshInstance3D
var _customs: Node3D
var _customs_anim: AnimationPlayer
var _customs_lights: Array = []
var _hud: CanvasLayer
var _fade: ColorRect
var _hint: Label
var _bubble: Label
var _busy := false         # a transition is running
var _boards := {}          # board id -> SubViewport (live screens)
# polish (build 146)
var _touch := {}           # touch index -> where the finger is now (pinch zoom)
var _rings: Array = []     # [station, ring] floor markers
var _prompt: Label         # what the nearest desk does, over it
var _near := {}            # the station the player stands at, if any
var _tall := {}            # space -> [[world xz, radius]]: posts the camera keeps in front of
var _steps: AudioStreamPlayer
var _step_streams: Array = []
var _step_t := 0.0
var _amb: AudioStreamPlayer
var _amb_t := 8.0
var _user_dist := CAM_DIST
var _cards_l: Label3D
var _signs: Array = []       # the gold labels and live screens: shown only while walking (they'd glow through the pages)


func setup(m) -> void:
	menu = m
	game = m.game
	_hall_floor = -float(m.PLINTH_H)
	_hall_props()
	_build_customs()
	_bake_nav("hall")
	_bake_nav("customs")
	_make_player()
	cam = Camera3D.new()
	cam.fov = 58.0
	cam.near = 0.1
	cam.far = 260.0
	add_child(cam)
	_make_marker()
	_make_hud()
	_make_rings()
	_hall_lamps()
	_make_audio()
	_tall["customs"] = [[Vector2(_cw(3.3, 0.8).x, _cw(3.3, 0.8).z), 0.35], [Vector2(_cw(7.3, 0.8).x, _cw(7.3, 0.8).z), 0.35]]
	spawn("hall")


# ------------------------------------------------------------------ coordinates
func _hall_xf() -> Transform3D:
	return (menu._hall_pivot as Node3D).global_transform if menu._hall_pivot else Transform3D()


## A point in the hall's own frame (x across, -z down toward the race board) to the world.
func _hw(x: float, z: float, y := 0.0) -> Vector3:
	var p: Vector3 = _hall_xf() * Vector3(x, 0, z)
	return Vector3(p.x, _hall_floor + y, p.z)


func _hdir(x: float, z: float) -> Vector3:
	return (_hall_xf().basis * Vector3(x, 0, z)).normalized()


func _cw(x: float, z: float, y := 0.0) -> Vector3:
	return CUSTOMS_AT + Vector3(x, CUSTOMS_FLOOR + y, z)


## Where the showroom camera stands to look at the race board behind the Race page (build 156):
## [camera position, look-at point], or [] before the hall is built.
func board_view() -> Array:
	if menu._hall_pivot == null:
		return []
	return [_hw(0, BOARD_CAM.x, BOARD_CAM.y), _hw(0, -38.15, BOARD_CAM.z)]


## The race board's screen and sign on or off while a page is open (the walking view shows them all).
func race_lit(on: bool) -> void:
	for n in _race_lit:
		if is_instance_valid(n):
			(n as Node3D).visible = on


func floor_y(sp: String) -> float:
	return _hall_floor if sp == "hall" else CUSTOMS_AT.y + CUSTOMS_FLOOR


# ------------------------------------------------------------------ materials
static var _mats := {}


static func mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"oak":
			m.albedo_color = Color(0.42, 0.25, 0.13)
			m.roughness = 0.45
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
		"dark":
			m.albedo_color = Color(0.06, 0.065, 0.075)
			m.roughness = 0.35
			m.metallic = 0.4
		"steel":
			m.albedo_color = Color(0.55, 0.58, 0.62)
			m.metallic = 0.85
			m.roughness = 0.28
		"red":
			m.albedo_color = Color(0.72, 0.06, 0.05)
			m.roughness = 0.3
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
			m.clearcoat_roughness = 0.08
		"gold":
			m.albedo_color = Color(0.95, 0.68, 0.22)
			m.metallic = 1.0
			m.roughness = 0.18
		"glass":
			m.albedo_color = Color(0.6, 0.75, 0.85, 0.16)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.04
			m.metallic_specular = 1.0
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"leather":
			m.albedo_color = Color(0.08, 0.07, 0.07)
			m.roughness = 0.55
		"locker":
			m.albedo_color = Color(0.16, 0.24, 0.34)
			m.metallic = 0.6
			m.roughness = 0.35
		"glow":
			m.albedo_color = Color(0, 0, 0)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.72, 0.38)
			m.emission_energy_multiplier = 3.0
		"cork":
			m.albedo_color = Color(0.5, 0.36, 0.22)
			m.roughness = 0.95
	_mats[key] = m
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mkey: String, layer := 1) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat(mkey)
	mi.position = pos
	mi.layers = layer
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mkey: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 14
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat(mkey)
	mi.position = pos
	parent.add_child(mi)
	return mi


## The props from Jesse's low-poly asset pack (assets/hub/hub_props.glb, cut from it by
## tools/hub_props.txt): furniture, trophies, workshop kit. All share one palette texture, so one
## material serves them all; trophies get a polished metal one in gold, silver or bronze.
const PROPS := "res://assets/hub/hub_props.glb"
static var _prop_meshes := {}   # name -> Mesh (the GLB is loaded once and freed: build 150)
static var _prop_mats := {}


static func _prop_mat(kind: String, base: BaseMaterial3D) -> Material:
	if _prop_mats.has(kind):
		return _prop_mats[kind]
	var m := StandardMaterial3D.new()
	if kind == "glass":
		m.albedo_color = Color(0.7, 0.8, 0.9, 0.25)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic_specular = 1.0
	else:
		m.albedo_texture = base.albedo_texture
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		m.roughness = 0.62
		m.metallic_specular = 0.45
		if base.emission_enabled and base.emission_texture:
			m.emission_enabled = true
			m.emission_texture = base.emission_texture
			m.emission = Color(0, 0, 0)   # added to the texture: only its lit cells glow
			m.emission_energy_multiplier = 1.6
		m.rim_enabled = true
		m.rim = 0.25
		m.rim_tint = 0.5
		match kind:
			"gold":
				m.albedo_color = Color(1.45, 1.12, 0.5)
				m.metallic = 0.9
				m.roughness = 0.22
			"silver":
				m.albedo_color = Color(1.25, 1.25, 1.3)
				m.metallic = 0.9
				m.roughness = 0.2
			"bronze":
				m.albedo_color = Color(1.15, 0.85, 0.65)
				m.metallic = 0.85
				m.roughness = 0.28
	_prop_mats[kind] = m
	return m


## A prop from the pack: name as in the GLB, under parent, at a local spot, turned by yaw, scaled;
## kind picks the trophy metal ("" the plain palette).
static func prop(name: String, parent: Node3D, pos: Vector3, yaw := 0.0, scl := 1.0, kind := "") -> MeshInstance3D:
	if _prop_meshes.is_empty():
		var sc: Node = (load(PROPS) as PackedScene).instantiate()
		for c in sc.get_children():
			if c is MeshInstance3D:
				_prop_meshes[String(c.name)] = (c as MeshInstance3D).mesh
		sc.free()
	var mesh: Mesh = _prop_meshes.get(name)
	if mesh == null:
		push_warning("hub prop missing: " + name)
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = name
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i) as BaseMaterial3D
		var k := kind
		if m and str(m.resource_name).contains("glass"):
			k = "glass"
		mi.set_surface_override_material(i, _prop_mat(k if k != "" else "plain", m if m else StandardMaterial3D.new()))
	mi.position = pos
	mi.rotation.y = yaw
	mi.scale = Vector3.ONE * scl
	parent.add_child(mi)
	return mi


## A glowing sign over a station: big display letters that bloom slightly.
func _sign(parent: Node3D, text: String, pos: Vector3, size := 64, col := Color(1.0, 0.8, 0.5), flat := false) -> Label3D:
	var l := Label3D.new()
	_signs.append(l)
	l.text = text
	l.font = UI.display(700)
	# build 147 (Jesse: "make the hub labels bigger and golden so they stick out"): gold, half as
	# big again, a dark outline, and turned to face the camera round the vertical
	l.font_size = size
	l.pixel_size = 0.0092
	var gold := Color(1.0, 0.78, 0.3)
	l.modulate = Color(gold.r * 1.7, gold.g * 1.7, gold.b * 1.7)
	l.outline_size = 14
	l.outline_modulate = Color(0.14, 0.08, 0.02, 0.95)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED if flat else BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = pos
	l.double_sided = false
	l.no_depth_test = false
	l.render_priority = 2
	parent.add_child(l)
	return l


## A live screen: a small 2D page drawn once into a texture on a 3D panel, redrawn when told.
func _screen(parent: Node3D, key: String, size_m: Vector2, pos: Vector3, px := Vector2i(640, 360)) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = px
	vp.transparent_bg = false
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.world_2d = World2D.new()   # each screen draws only its own page
	add_child(vp)
	var root := Control.new()
	root.size = Vector2(px)   # fixed size, no anchors (anchors and a set size fight)
	root.theme = UI.theme()
	vp.add_child(root)
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size_m
	mi.mesh = qm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = vp.get_texture()
	sm.albedo_color = Color(1.25, 1.25, 1.25)
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mi.material_override = sm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	_boards[key] = vp
	_signs.append(mi)   # off with the signs while a page is open (build 150): no glowing board behind it
	return vp


func _screen_root(key: String) -> Control:
	var vp: SubViewport = _boards.get(key)
	if vp == null:
		return null
	var root: Control = vp.get_child(0)
	for c in root.get_children():
		c.queue_free()
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return root


# ------------------------------------------------------------------ the hall
func _hall_props() -> void:
	var hall := Node3D.new()
	hall.name = "HubProps"
	menu._hall_pivot.add_child(hall)
	hall.position.y = _hall_floor
	# --- dealer: a computer desk on the left of the aisle, facing across it: a racing seat at a
	# curved screen that shows the dealership
	var d := Node3D.new()
	d.position = Vector3(-5.6, 0, DESK_Z)
	d.rotation.y = PI * 0.5   # its front (+z) faces +x, the aisle
	hall.add_child(d)
	prop("desk_black", d, Vector3(0, 0, -0.1))
	prop("monitor_curved", d, Vector3(0, 0.8, -0.32))
	_screen(d, "dealer", Vector2(0.9, 0.3), Vector3(0, 1.02, -0.245), Vector2i(810, 270))
	prop("keyboard", d, Vector3(0.05, 0.8, 0.05))
	prop("gaming_chair", d, Vector3(0.1, 0, 0.72), PI + 0.25)
	prop("plant_tall", d, Vector3(1.25, 0, -0.35))
	prop("bin", d, Vector3(-1.15, 0, -0.25), 0.3, 0.7)
	prop("pendant", d, Vector3(0, 4.35, -0.1))
	_sign(d, "DEALER", Vector3(0, 2.35, -0.3), 72)
	_station("dealer", "hall", _hw(-3.85, DESK_Z), _hdir(-1, 0), _hw(-5.6, DESK_Z, 1.0), 1.5, "dealer", "Dealer")
	# --- trophy cards: a lit glass cabinet of cups across the aisle, and a desk in front of it
	# with the three big ones
	var t := Node3D.new()
	t.position = Vector3(6.1, 0, DESK_Z)
	t.rotation.y = -PI * 0.5
	hall.add_child(t)
	_box(t, Vector3(2.4, 0.5, 0.6), Vector3(0, 0.25, 0), "oak")
	_box(t, Vector3(2.4, 0.08, 0.6), Vector3(0, 2.36, 0), "oak")
	_box(t, Vector3(2.4, 1.86, 0.04), Vector3(0, 1.43, -0.28), "dark")
	for sx in [-1.18, 1.18]:
		_box(t, Vector3(0.05, 1.86, 0.6), Vector3(sx, 1.43, 0), "oak")
	for sh in [0.98, 1.55]:
		_box(t, Vector3(2.3, 0.03, 0.52), Vector3(0, sh, 0), "glass")
	_box(t, Vector3(2.32, 1.84, 0.02), Vector3(0, 1.43, 0.29), "glass")
	_box(t, Vector3(2.2, 0.03, 0.04), Vector3(0, 2.3, 0.22), "glow")
	var kinds := ["gold", "silver", "bronze"]
	var row_i := 0
	for row in [0.5, 1.0, 1.57]:
		for k in 5:
			var kind: String = kinds[(k + row_i) % 3]
			var nm: String = ("cup_" if (k + row_i) % 2 == 0 else "plinth_") + kind
			prop(nm, t, Vector3(-0.9 + k * 0.45, row, 0.0), 0.0, 0.9 if row > 1.2 else 1.0, kind)
		row_i += 1
	for k in 3:
		prop(["medal_a", "medal_b", "medal_c"][k], t, Vector3(-0.35 + k * 0.35, 2.0, -0.25), 0.0, 1.2, "")
	prop("desk_wood", t, Vector3(0, 0, 1.05))
	prop("cup_gold", t, Vector3(0, 0.94, 1.05), 0.2, 1.35, "gold")
	prop("cup_silver", t, Vector3(-0.5, 0.94, 1.0), -0.3, 1.1, "silver")
	prop("cup_bronze", t, Vector3(0.5, 0.94, 1.0), 0.4, 1.1, "bronze")
	prop("pendant", t, Vector3(0, 4.35, 1.05))
	prop("plant_leafy", t, Vector3(1.55, 0, 0.6))
	_sign(t, "TROPHIES", Vector3(0, 3.2, 0), 64)
	_cards_l = _sign(t, "", Vector3(0, 2.68, 0.1), 26, Color(1.0, 0.86, 0.5))
	_station("cards", "hall", _hw(3.85, DESK_Z), _hdir(1, 0), _hw(5.5, DESK_Z, 1.2), 1.7, "cards", "Trophy cards")
	# --- the race board: a big screen on the far wall, and the goals board beside it
	var rb := Node3D.new()
	rb.position = Vector3(0, 0, -38.15)
	hall.add_child(rb)
	_box(rb, Vector3(8.4, 4.4, 0.16), Vector3(0, 3.4, 0), "dark")
	_screen(rb, "race", Vector2(8.0, 4.0), Vector3(0, 3.4, 0.09), Vector2i(1024, 512))
	_race_lit = [_signs[_signs.size() - 1]]
	_box(rb, Vector3(8.4, 0.05, 0.1), Vector3(0, 1.17, 0.1), "glow")
	_race_lit.append(_sign(rb, "RACE", Vector3(0, 6.1, 0.1), 120, Color(1.0, 0.35, 0.28)))
	_station("race", "hall", _hw(0, -33.0), _hdir(0, -1), _hw(0, -38.15, 3.4), 4.2, "race", "Race")
	var gb := Node3D.new()
	gb.position = Vector3(-6.4, 0, -38.7)
	hall.add_child(gb)
	_box(gb, Vector3(2.6, 1.9, 0.1), Vector3(0, 2.0, 0), "cork")
	_screen(gb, "goals", Vector2(2.4, 1.7), Vector3(0, 2.0, 0.06), Vector2i(480, 340))
	_sign(gb, "GOALS", Vector3(0, 3.3, 0.1), 56)
	_station("daily", "hall", _hw(-6.0, -34.6), _hdir(0, -1), _hw(-6.4, -38.7, 2.0), 1.7, "daily", "Goals")
	# --- the locker: change character
	var lk := Node3D.new()
	lk.position = Vector3(-6.2, 0, LOUNGE_Z)
	lk.rotation.y = PI * 0.5
	hall.add_child(lk)
	prop("locker", lk, Vector3(-0.66, 0, 0))
	prop("locker", lk, Vector3(0.66, 0, 0))
	_box(lk, Vector3(1.9, 0.08, 0.42), Vector3(0, 0.42, 0.85), "oak")
	for sx in [-0.8, 0.8]:
		_box(lk, Vector3(0.06, 0.42, 0.36), Vector3(sx, 0.21, 0.85), "steel")
	_sign(lk, "LOCKER", Vector3(0, 2.45, 0), 56)
	_station("locker", "hall", _hw(-4.3, LOUNGE_Z), _hdir(-1, 0), _hw(-6.2, LOUNGE_Z, 1.0), 1.5, "locker", "Change character")
	# --- a lounge across from it: a sofa on a rug, a jukebox, the coffee corner, plants
	var lg := Node3D.new()
	lg.position = Vector3(5.6, 0, LOUNGE_Z)
	lg.rotation.y = -PI * 0.5   # facing the aisle
	hall.add_child(lg)
	prop("rug", lg, Vector3(0, 0, 1.0))
	prop("sofa", lg, Vector3(0, 0, 0))
	prop("side_table", lg, Vector3(0, 0, 1.6))
	prop("coffee_machine", lg, Vector3(-0.2, 0.45, 1.6), 0.4)
	prop("jukebox", lg, Vector3(-2.3, 0, -0.35))
	prop("plant_palm", lg, Vector3(1.75, 0, -0.3))
	prop("floor_lamp", lg, Vector3(-1.55, 0, -0.35))
	prop("foosball", hall, Vector3(4.6, 0, LOUNGE_Z + 5.0), PI * 0.5)
	prop("fridge", hall, Vector3(-6.45, 0, LOUNGE_Z + 3.6), PI * 0.5)
	prop("plant_tall", hall, Vector3(-6.5, 0, LOUNGE_Z - 3.2))
	# the far wall: a clock and a painting out past the boards
	prop("clock", hall, Vector3(-11.5, 4.1, -38.8))
	prop("art_river", hall, Vector3(-11.5, 1.6, -38.8))
	prop("plant_palm", hall, Vector3(-4.6, 0, -37.9))
	prop("plant_palm", hall, Vector3(4.6, 0, -37.9))
	# --- Lo-Fi Customs (build 154, Jesse: "should be a door"): a pair of doors in the back wall
	# beside the race board, under a neon sign; they swing open as you go through
	_customs_door(hall)
	_station("to_customs", "hall", _hw(DOOR_X, -35.4), _hdir(0, -1), _hw(DOOR_X, -38.6, 1.6), 1.8, "customs", "Lo-Fi Customs")
	refresh_boards()


## The doors to Lo-Fi Customs (build 154): a steel frame in the far wall, two dark leaves with a
## cyan strip each, a dark passage behind, and the shop's neon over it. _door_swing opens them.
var _door_l: Node3D
var _door_r: Node3D
var _shop_door_l: Node3D   # the same doors on the shop's side, back to the hall (build 156)
var _shop_door_r: Node3D

func _customs_door(hall: Node3D) -> void:
	var lr := _double_doors(hall, Vector3(DOOR_X, 0, -38.62), 0.0, "LO-FI CUSTOMS", "CustomsDoor")
	_door_l = lr[0]
	_door_r = lr[1]


## A pair of swinging doors in a wall (build 154, both sides from 156): the frame, a dark lit
## passage behind, two leaves hung on their outer edges, a floor line and a neon sign. Returns
## the two hinges [left, right]; the doors face the node's +z.
func _double_doors(parent: Node3D, at: Vector3, yaw: float, label: String, nm: String, glow := 0.35) -> Array:
	var dr := Node3D.new()
	dr.name = nm
	dr.position = at
	dr.rotation.y = yaw
	parent.add_child(dr)
	var out := [null, null]
	const W := 2.6    # the opening
	const H := 3.1
	# the passage behind: dark, with a cool glow deep in it, so open doors show a way through
	var back := _box(dr, Vector3(W, H, 0.04), Vector3(0, H * 0.5, -0.16), "dark")
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.01, 0.015, 0.02)
	bm.emission_enabled = true
	bm.emission = Color(0.1, 0.45, 0.6)
	bm.emission_energy_multiplier = glow
	back.material_override = bm
	# the frame
	_box(dr, Vector3(W + 0.44, 0.22, 0.34), Vector3(0, H + 0.11, 0), "dark")
	for sx in [-1.0, 1.0]:
		_box(dr, Vector3(0.22, H + 0.22, 0.34), Vector3(sx * (W * 0.5 + 0.11), (H + 0.22) * 0.5, 0), "dark")
	var cyan := StandardMaterial3D.new()
	cyan.albedo_color = Color(0, 0, 0)
	cyan.emission_enabled = true
	cyan.emission = Color(0.3, 0.85, 1.0)
	cyan.emission_energy_multiplier = 3.2
	var trim := _box(dr, Vector3(W + 0.2, 0.035, 0.05), Vector3(0, H + 0.02, 0.17), "dark")
	trim.material_override = cyan
	# the two leaves, hung on their outer edges
	for side in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(side * W * 0.5, 0, 0.02)
		dr.add_child(hinge)
		var lw := W * 0.5 - 0.02
		_box(hinge, Vector3(lw, H - 0.04, 0.07), Vector3(-side * lw * 0.5, H * 0.5, 0), "dark")
		# a tall window of smoked glass and a lit pull bar by the meeting edge
		_box(hinge, Vector3(lw - 0.36, H * 0.55, 0.075), Vector3(-side * lw * 0.5, H * 0.6, 0), "glass")
		var bar := _box(hinge, Vector3(0.05, 1.1, 0.05), Vector3(-side * (lw - 0.14), 1.15, 0.07), "steel")
		bar.material_override = cyan
		out[0 if side < 0.0 else 1] = hinge
	# a line of light on the floor in front, and the sign over it
	var fl := _box(dr, Vector3(W, 0.01, 0.06), Vector3(0, 0.006, 0.45), "dark")
	fl.material_override = cyan
	_sign(dr, label, Vector3(0, H + 0.75, 0.2), 64, Color(0.4, 0.9, 1.0), true)
	return out


## Swing the doors open (toward the room they face) or shut: the hall's, or with shop the
## shop's own pair back to the hall.
func _door_swing(open: bool, secs := 0.45, shop := false) -> void:
	var l: Node3D = _shop_door_l if shop else _door_l
	var r: Node3D = _shop_door_r if shop else _door_r
	if l == null or r == null:
		return
	var a := deg_to_rad(100.0) if open else 0.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT if open else Tween.EASE_OUT)
	tw.tween_property(l, "rotation:y", -a, secs)
	tw.tween_property(r, "rotation:y", a, secs)


## Fill the live screens: the race board, the goals board and the dealer's monitor.
func refresh_boards() -> void:
	if _cards_l:
		var tr: GDScript = load("res://scripts/trophies.gd")
		_cards_l.text = "%d / %d CARDS" % [game.save.trophies.size(), tr.defs().size()]
	var r := _screen_root("race")
	if r:
		var bg := ColorRect.new()
		bg.color = Color(0.03, 0.035, 0.05)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.add_child(bg)
		var v := UI.vbox(10)
		v.position = Vector2(48, 36)
		v.size = Vector2(928, 440)
		r.add_child(v)
		v.add_child(UI.label("RACE", 84, UI.TEXT, UI.display(700)))
		var row := UI.hbox(18)
		for nm in ["Career", "Series", "Drift", "Drag", "Quick race"]:
			var chip := PanelContainer.new()
			chip.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.14), 10, 1, Vector4(18, 10, 18, 10)))
			chip.add_child(UI.label(nm, 30, UI.TEXT, UI.display(600)))
			row.add_child(chip)
		v.add_child(row)
		var cur: String = game.current()
		if cur != "":
			v.add_child(UI.label("Driving: %s" % game.base(cur).name, 30, UI.MUTED, UI.body(600)))
		var ev := UI.label("Pick an event", 26, UI.GOLD, UI.body(600))
		v.add_child(ev)
		var stripe := ColorRect.new()
		stripe.color = UI.ACCENT
		stripe.size = Vector2(1024, 8)
		stripe.position = Vector2(0, 504)
		r.add_child(stripe)
	var g := _screen_root("goals")
	if g:
		var bg2 := ColorRect.new()
		bg2.color = Color(0.06, 0.05, 0.04)
		bg2.set_anchors_preset(Control.PRESET_FULL_RECT)
		g.add_child(bg2)
		var v2 := UI.vbox(8)
		v2.position = Vector2(26, 22)
		v2.size = Vector2(428, 300)
		g.add_child(v2)
		v2.add_child(UI.label("TODAY", 40, UI.GOLD, UI.display(700)))
		var n := 0
		for dl in game.dailies():
			if n >= 4:
				break
			n += 1
			var line := UI.label(("✓  " if dl.done else "•  ") + str(dl.get("title", dl.get("name", "Challenge"))), 22, UI.MUTED if dl.done else UI.TEXT, UI.body(600))
			line.clip_text = true
			v2.add_child(line)
		# your nemesis and the feud's score (build 149)
		if game.nemesis() != "":
			var fd: Dictionary = game.feud()
			var nl := UI.label("NEMESIS  %s  %d/%d" % [game.nemesis(), int(fd.get("wins", 0)), game.FEUD_WINS], 22, Color(1.0, 0.42, 0.36), UI.display(700))
			nl.clip_text = true
			v2.add_child(nl)
	var dm := _screen_root("dealer")
	if dm:
		var bg3 := ColorRect.new()
		bg3.color = Color(0.04, 0.06, 0.1)
		bg3.set_anchors_preset(Control.PRESET_FULL_RECT)
		dm.add_child(bg3)
		var logo := TextureRect.new()
		logo.texture = load("res://assets/ui/atr_logo.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.position = Vector2(120, 60)
		logo.size = Vector2(400, 130)
		dm.add_child(logo)
		var l := UI.label("DEALERSHIP", 44, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
		l.position = Vector2(0, 220)
		l.size = Vector2(640, 60)
		dm.add_child(l)
		var l2 := UI.label("%d cars for sale" % game.cars.size(), 26, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
		l2.position = Vector2(0, 280)
		l2.size = Vector2(640, 40)
		dm.add_child(l2)


func _station(id: String, sp: String, stand: Vector3, face: Vector3, pick: Vector3, pick_r: float, action: String, label: String) -> void:
	stations.append({"id": id, "space": sp, "stand": stand, "face": face, "pick": pick, "pick_r": pick_r, "action": action, "label": label, "zone": ZONES.get(id, Rect2())})


## Where standing counts as "next to" each desk, board and door (build 147), in the place's own
## frame (the hall's x across / z along; the shop's from its origin): the whole front of the race
## board, the length of the tool chests, the office doorway.
const ZONES := {
	"dealer": Rect2(-5.0, -30.6, 2.2, 3.2),
	"cards": Rect2(3.0, -30.8, 2.0, 3.6),
	"race": Rect2(-4.4, -38.0, 8.8, 5.4),
	"daily": Rect2(-8.2, -38.2, 3.6, 4.4),
	"locker": Rect2(-5.6, -24.2, 2.3, 3.4),
	"to_customs": Rect2(DOOR_X - 1.6, -38.2, 3.2, 3.6),
	"toolbox": Rect2(-9.7, -6.7, 11.0, 2.4),
	"office": Rect2(2.9, -5.3, 7.6, 3.0),
	"to_hall": Rect2(-6.5, 5.0, 13.0, 3.0),
}


# ------------------------------------------------------------------ Lo-Fi Customs
func _build_customs() -> void:
	_customs = Node3D.new()
	_customs.name = "LoFiCustoms"
	_customs.position = CUSTOMS_AT
	add_child(_customs)
	var shop: Node3D = load("res://assets/customs/customs.glb").instantiate()
	_customs.add_child(shop)
	_customs_anim = shop.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _customs_anim and _customs_anim.has_animation("Door_Close"):
		# the roll-up doors start down; they lift when the player leaves
		_customs_anim.play("Door_Close")
		_customs_anim.seek(_customs_anim.current_animation_length, true)
	var q: int = game.quality()
	for n in shop.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.layers = CUSTOMS_LAYER | 1
		var nm := str(mi.name)
		# the grass, trees and planters out front never show from inside: leave their shadows off
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m == null:
				continue
			var up := _upgrade_shop_mat(m)
			if up:
				mi.set_surface_override_material(i, up)
	# lights: warm work lamps under the roof strips, a cool fill by the doors, and a key over the
	# service bay that alone casts a shadow, so the car sits on the epoxy
	var lamps := [Vector3(-6, 4.4, -3), Vector3(6, 4.4, -3), Vector3(-6, 4.4, 4), Vector3(6, 4.4, 4), Vector3(0, 4.4, 0.5), Vector3(7.0, 2.6, -6.0)]
	var cnt: int = [3, 5, 6][q]
	for i in cnt:
		var o := OmniLight3D.new()
		o.position = lamps[i]
		o.omni_range = 11.0
		o.omni_attenuation = 1.2
		o.light_energy = 2.2 if i < 5 else 1.2
		o.light_color = Color(1.0, 0.9, 0.78) if i % 2 == 0 else Color(0.9, 0.94, 1.0)
		o.light_specular = 0.6
		o.shadow_enabled = false
		_customs.add_child(o)
		_customs_lights.append(o)
	var key := SpotLight3D.new()
	key.position = Vector3(-5.3, 4.6, 2.4)
	key.look_at_from_position(key.position, Vector3(-5.3, 0.2, 1.6), Vector3.UP)
	key.spot_range = 9.0
	key.spot_angle = 42.0
	key.light_energy = 4.0
	key.light_color = Color(1.0, 0.95, 0.88)
	key.shadow_enabled = q >= 1
	_customs.add_child(key)
	_customs_lights.append(key)
	if q >= 2 or (q >= 1 and int(ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count", 64)) <= 8):
		var rp := ReflectionProbe.new()
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.size = Vector3(22, 6, 17)
		rp.position = Vector3(0, 2.5, 0)
		rp.box_projection = true
		rp.interior = true
		rp.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		rp.intensity = 0.5
		_customs.add_child(rp)
	for l in _customs_lights:
		l.visible = false
	# a sign on the tool chests, and the stations
	_sign(_customs, "TUNING  ·  UPGRADES  ·  PAINT", Vector3(-4.2, 3.3, -6.2), 46, Color(1.0, 0.85, 0.45), true)
	_sign(_customs, "OFFICE", Vector3(4.3, 2.0, -4.1), 40, Color(0.6, 0.85, 1.0))
	# workshop kit from the pack: a generator and cable reel by the chests, parts laid out by the
	# car in the bay, an extinguisher by the doors, crates in the corner, a chair in the office
	prop("generator", _customs, Vector3(1.95, CUSTOMS_FLOOR, -5.9), -0.5)
	prop("cable_reel", _customs, Vector3(2.0, CUSTOMS_FLOOR, -4.7), 0.3)
	prop("car_battery", _customs, Vector3(-3.55, CUSTOMS_FLOOR, 5.6), 0.4)
	prop("gear", _customs, Vector3(-3.5, CUSTOMS_FLOOR, -1.4))
	prop("bolts", _customs, Vector3(-3.45, CUSTOMS_FLOOR, -0.8), 0.7)
	prop("wrench", _customs, Vector3(-3.6, CUSTOMS_FLOOR, -1.0), 1.1)
	prop("extinguisher", _customs, Vector3(-7.4, CUSTOMS_FLOOR, 7.35))
	prop("first_aid", _customs, Vector3(-2.6, CUSTOMS_FLOOR + 1.35, -7.62))
	prop("crate", _customs, Vector3(9.75, CUSTOMS_FLOOR, 1.5), 0.1)
	prop("crate", _customs, Vector3(9.8, CUSTOMS_FLOOR + 1.0, 1.45), -0.15, 0.85)
	prop("office_chair", _customs, Vector3(6.6, CUSTOMS_FLOOR, -4.75), PI + 0.3)
	prop("plant_leafy", _customs, Vector3(10.2, CUSTOMS_FLOOR, -4.5))
	_station("toolbox", "customs", _cw(-4.2, -5.4), Vector3(0, 0, -1), _cw(-4.2, -7.0, 0.9), 2.6, "garage", "Tuning")
	_station("office", "customs", _cw(4.3, -3.4), Vector3(0.4, 0, -1).normalized(), _cw(6.6, -6.4, 1.2), 1.8, "dealer", "Dealer")
	# build 156 (Jesse: "Lo fi customs needs the same double doors inside that it has to access
	# them from the garage"): the hall's doors, in the wall between the roll-up doors
	var lr := _double_doors(_customs, Vector3(0, CUSTOMS_FLOOR, 7.6), PI, "GARAGE", "HallDoor", 0.08)
	_shop_door_l = lr[0]
	_shop_door_r = lr[1]
	for mi in (_customs.get_node("HallDoor") as Node3D).find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).layers = CUSTOMS_LAYER | 1
	_station("to_hall", "customs", _cw(0, 6.4), Vector3(0, 0, 1), _cw(0, 7.6, 1.6), 3.0, "hall", "Garage")


## Jesse: "You will have to upgrade the graphics a bit." The shop's materials are flat colours:
## the epoxy floor gets a deep gloss with a fine flake and the polish wearing in patches, the
## concrete and asphalt a grain, the steel and red tool chests real metal and lacquer, the lamps
## a stronger glow.
func _upgrade_shop_mat(m: StandardMaterial3D) -> Material:
	match m.resource_name:
		"epoxy":
			var fl := ShaderMaterial.new()
			fl.shader = Shader.new()
			fl.shader.code = EPOXY
			fl.set_shader_parameter("tint", m.albedo_color)
			fl.set_shader_parameter("fx_noise", Shaders.noise_tex())
			return fl
		"concrete", "asphalt", "stone":
			var g := ShaderMaterial.new()
			g.shader = Shader.new()
			g.shader.code = GRIT
			g.set_shader_parameter("tint", m.albedo_color)
			g.set_shader_parameter("rough", m.roughness)
			g.set_shader_parameter("fx_noise", Shaders.noise_tex())
			return g
	var d: StandardMaterial3D = m.duplicate()
	match m.resource_name:
		"steel", "door":
			d.metallic = 0.85
			d.roughness = 0.26
		"red", "red_dark", "yellow":
			d.roughness = 0.3
			d.clearcoat_enabled = true
			d.clearcoat = 1.0
			d.clearcoat_roughness = 0.06
		"emission":
			d.emission_energy_multiplier = 4.0
		"glass":
			d.albedo_color = Color(0.04, 0.08, 0.12)
			d.roughness = 0.06
			d.metallic = 0.3
		"charcoal", "black", "navy", "oil":
			d.roughness = minf(d.roughness, 0.45)
		"gold":
			d.metallic = 1.0
			d.roughness = 0.2
	d.rim_enabled = true
	d.rim = 0.2
	d.rim_tint = 0.5
	return d


const BLOB := """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = vec3(0.0);
	ALPHA = 0.55 * (1.0 - smoothstep(0.1, 1.0, d));
}
"""

const EPOXY := """shader_type spatial;
uniform vec4 tint : source_color;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(fx_noise, wp.xz * 0.12).r;
	float n2 = texture(fx_noise, wp.xz * 0.9 + 3.0).g;
	float flake = smoothstep(0.82, 0.9, texture(fx_noise, wp.xz * 9.0).b);
	vec3 c = tint.rgb * (0.88 + 0.2 * n) * (0.96 + 0.08 * n2);
	c += vec3(0.04) * flake;
	ALBEDO = c;
	// a deep gloss, scuffed in patches where cars and creepers have rolled
	ROUGHNESS = clamp(0.08 + 0.22 * smoothstep(0.45, 0.8, n) + 0.06 * n2, 0.04, 0.5);
	SPECULAR = 0.6;
	CLEARCOAT = 0.8;
	CLEARCOAT_ROUGHNESS = 0.05;
}
"""

const GRIT := """shader_type spatial;
uniform vec4 tint : source_color;
uniform float rough = 0.9;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(fx_noise, wp.xz * 0.2 + wp.y * 0.3).r;
	float g = texture(fx_noise, wp.xz * 3.1 + wp.y).g;
	ALBEDO = tint.rgb * (0.82 + 0.28 * n) * (0.92 + 0.16 * g);
	ROUGHNESS = clamp(rough - 0.12 * n, 0.3, 1.0);
}
"""


# ------------------------------------------------------------------ navigation
## The walkable floor of a place, less what stands on it, baked to a navigation mesh.
func _bake_nav(sp: String) -> void:
	var src := NavigationMeshSourceGeometryData3D.new()
	var nm := NavigationMesh.new()
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5    # whole cells (0.25): no rounding warning
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.25
	# the region is kept and its mesh replaced when the hall is baked again (parked cars change)
	var region: NavigationRegion3D = _regions.get(sp)
	var fresh := region == null
	if fresh:
		region = NavigationRegion3D.new()
	var obstacles: Array = []   # [x, z, half x, half z, yaw] in the place's own frame
	var rect: Rect2
	if sp == "hall":
		# build 154: the whole floor, bays included, so you can walk round the parked cars
		rect = Rect2(-15.3, -38.2, 30.6, 76.6)
		if fresh:
			menu._hall_pivot.add_child(region)
			region.position.y = _hall_floor
		obstacles = [[-5.4, DESK_Z, 1.1, 1.3, 0.0], [5.6, DESK_Z, 1.0, 1.8, 0.0], [-6.1, LOUNGE_Z, 0.9, 1.3, 0.0], [-6.4, -38.3, 1.4, 0.4, 0.0],
			[5.4, LOUNGE_Z, 1.6, 2.6, 0.0], [4.6, LOUNGE_Z + 5.0, 0.7, 0.95, 0.0], [-6.45, LOUNGE_Z + 3.6, 0.45, 0.55, 0.0], [-6.5, LOUNGE_Z - 3.2, 0.35, 0.35, 0.0],
			[4.6, -37.9, 0.4, 0.4, 0.0], [-4.6, -37.9, 0.4, 0.4, 0.0], [0.0, -38.1, 4.3, 0.3, 0.0]]
		# each parked car, the shape of its body
		for id in menu._parked:
			var mdl = menu._parked[id]
			if mdl == null or not is_instance_valid(mdl) or not (mdl as Node3D).visible:
				continue
			var hf := _car_half(str(id))
			var tf: Transform3D = (mdl as Node3D).transform
			obstacles.append([tf.origin.x, tf.origin.z, hf.x, hf.y, (mdl as Node3D).rotation.y])
		_bounds[sp] = [region, Rect2(-15.6, -38.8, 31.2, 77.6), 5.6]
	else:
		rect = Rect2(-9.8, -6.3, 19.6, 13.8)
		if fresh:
			_customs.add_child(region)
			region.position.y = CUSTOMS_FLOOR
		# the car in its bay, the lift posts, the office, the tool chests, the wall-side kit
		obstacles = [[-5.3, 1.9, 1.3, 2.7, 0.0], [3.3, 0.8, 0.3, 0.3, 0.0], [7.3, 0.8, 0.3, 0.3, 0.0], [6.8, -5.9, 4.1, 2.0, 0.0],
			[-4.2, -6.9, 5.6, 0.7, 0.0], [-9.9, -1.8, 0.6, 2.4, 0.0], [9.9, -1.8, 0.6, 2.4, 0.0], [-9.8, 3.6, 0.6, 0.6, 0.0], [9.8, 3.6, 0.6, 0.6, 0.0],
			[1.95, -5.9, 0.5, 0.5, 0.0], [2.0, -4.7, 0.35, 0.35, 0.0], [9.75, 1.5, 0.6, 0.6, 0.0], [-7.4, 7.35, 0.25, 0.25, 0.0]]
		_bounds[sp] = [region, Rect2(-10.5, -7.5, 21.0, 15.3), 4.6]
	var f := PackedVector3Array([Vector3(rect.position.x, 0, rect.position.y), Vector3(rect.end.x, 0, rect.position.y), Vector3(rect.end.x, 0, rect.end.y),
		Vector3(rect.position.x, 0, rect.position.y), Vector3(rect.end.x, 0, rect.end.y), Vector3(rect.position.x, 0, rect.end.y)])
	src.add_faces(f, Transform3D())
	if sp == "hall":
		# the plinth in the middle
		var circ := PackedVector3Array()
		for k in 20:
			var a := TAU * k / 20.0
			circ.append(Vector3(cos(a) * 5.75, 0, sin(a) * 5.75))
		src.add_projected_obstruction(circ, -1.0, 4.0, false)
	for o in obstacles:
		var c := Vector3(o[0], 0, o[1])
		var hx: float = o[2]
		var hz: float = o[3]
		var bs := Basis(Vector3.UP, float(o[4]))
		src.add_projected_obstruction(PackedVector3Array([c + bs * Vector3(-hx, 0, -hz), c + bs * Vector3(hx, 0, -hz), c + bs * Vector3(hx, 0, hz), c + bs * Vector3(-hx, 0, hz)]), -1.0, 4.0, false)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	region.navigation_mesh = nm
	_regions[sp] = region


## Half the footprint of a car (across, along), from its measured body, with a little room.
func _car_half(id: String) -> Vector2:
	var d: Dictionary = game.base(id).get("dims", {})
	if d.is_empty():
		return Vector2(1.05, 2.5)
	return Vector2(float(d.get("width", 2.0)) * 0.5 + 0.08, maxf(absf(float(d.get("front", 2.4))), absf(float(d.get("rear", 2.4)))) + 0.08)


## The parked cars as they stand now: when it changes the hall's floor is baked again.
var _nav_sig := ""
var _nav_t := 0.0

func _parked_sig() -> String:
	var out := ""
	for id in menu._parked:
		var mdl = menu._parked[id]
		if mdl != null and is_instance_valid(mdl) and (mdl as Node3D).visible:
			out += "%s@%.1f,%.1f;" % [id, (mdl as Node3D).position.x, (mdl as Node3D).position.z]
	return out


# ------------------------------------------------------------------ the player
func _make_player() -> void:
	player = Node3D.new()
	player.name = "Player"
	add_child(player)
	set_character(str(game.save.get("character", "")))
	# a soft round shadow at the feet
	var sh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)
	sh.mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = BLOB
	sm.render_priority = -10
	sh.material_override = sm
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position.y = 0.015
	sh.name = "Blob"
	player.add_child(sh)


func set_character(id: String) -> void:
	if _ch:
		_ch.queue_free()
	_ch = Characters.make(id)
	player.add_child(_ch)
	_anim = Characters.anim(_ch)
	_g = str(_anim.get_meta("g", "m"))
	_sp = Characters.SPEEDS[_g]
	_turning = ""
	_jump_t = 0.0
	_lat = 0.0
	_strafe_to = Vector3.INF


func walk_speed() -> float:
	return float(_sp.walk)


func run_speed() -> float:
	return float(_sp.run)


## Put the player at a place's entrance (or a given spot), facing into it.
func spawn(sp: String, at := Vector3.INF, face := Vector3.ZERO) -> void:
	space = sp
	_path = PackedVector3Array()
	_target = ""
	_speed = 0.0
	_lat = 0.0
	_strafe_to = Vector3.INF
	_turning = ""
	_turn_then = Callable()
	if at == Vector3.INF:
		if sp == "hall":
			# between the car on the plinth and the desks, facing them (build 154)
			at = _hw(0, -15.0)
			face = _hdir(0, -1)
		else:
			at = _cw(0, 5.6)
			face = Vector3(0, 0, -1)
	player.global_position = at
	_heading = atan2(face.x, face.z)
	player.rotation.y = _heading
	_yaw = _heading + PI
	_cam_follow = true
	for l in _customs_lights:
		l.visible = sp == "customs"
	_place_cam(1.0)


func set_active(on: bool) -> void:
	active = on
	player.visible = on
	if _hud:
		_hud.visible = on
	for l in _signs:
		(l as Node3D).visible = on
	if on:
		_dist = _user_dist
		cam.make_current()
		_place_cam(1.0)
		refresh_boards()
		if game.pad_mode:
			_hint.text = "Left stick to walk  ·  Ⓐ uses what you're next to  ·  Start for pause"
		# coming back from a page: up out of black, so the cut to the walking camera is soft
		if not _busy:
			_fade.color.a = 1.0
			create_tween().tween_property(_fade, "color:a", 0.0, 0.3)
	else:
		_press.clear()
		_touch.clear()
		_joy_idx = -1
		_joy_vec = Vector2.ZERO
		_marker.visible = false


func _make_marker() -> void:
	_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.28
	tm.outer_radius = 0.36
	tm.rings = 24
	tm.ring_segments = 4
	_marker.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.75, 0.35, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker.material_override = m
	_marker.scale = Vector3(1, 0.15, 1)
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	add_child(_marker)


func _make_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 2
	add_child(_hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.theme()
	_hud.add_child(root)
	_joy_ui = Control.new()
	_joy_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joy_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joy_ui.draw.connect(_draw_joy)
	root.add_child(_joy_ui)
	# what you're next to (build 154, Jesse: "should be more sleek and should have an option to go
	# to the race hub"): a dark card, what it is, and a row of buttons; a car gets Drive, Tune and Race
	_use_ui = PanelContainer.new()
	_use_ui.add_theme_stylebox_override("panel", UI.sb(Color(0.045, 0.05, 0.07, 0.88), Color(1, 1, 1, 0.13), 20, 1, Vector4(18, 13, 18, 16)))
	_use_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_ui.custom_minimum_size = Vector2(300, 0)
	_use_ui.visible = false
	var uv := UI.vbox(4)
	uv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_use_ui.add_child(uv)
	_use_k = UI.label("", 13, Color(UI.GOLD, 0.9), UI.display(600))
	_use_k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_child(_use_k)
	_use_l = UI.label("", 25, UI.TEXT, UI.display(700))
	_use_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_child(_use_l)
	uv.add_child(UI.spacer(0, 6))
	_use_row = UI.hbox(8)
	_use_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_child(_use_row)
	root.add_child(_use_ui)
	_hint = UI.label("Stick to walk  ·  Drag to look around  ·  Walk up to a car or a desk to use it", 16, Color(UI.TEXT, 0.8), UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -64
	_hint.offset_bottom = -30
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hint)
	_prompt = UI.label("", 26, UI.CTA_TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	_prompt.add_theme_stylebox_override("normal", UI.sb(Color(1.0, 0.78, 0.36, 0.95), Color(0, 0, 0, 0), 16, 0, Vector4(16, 6, 16, 6)))
	_prompt.visible = false
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_prompt)
	_bubble = UI.label("", 20, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	_bubble.add_theme_stylebox_override("normal", UI.sb(Color(0.05, 0.06, 0.09, 0.82), Color(1, 1, 1, 0.16), 14, 1, Vector4(16, 6, 16, 6)))
	_bubble.visible = false
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bubble)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fl := CanvasLayer.new()
	fl.layer = 30
	add_child(fl)
	fl.add_child(_fade)


# ------------------------------------------------------------------ input
## The menu hands its unhandled input here while the hub is up.
func handle_input(event: InputEvent) -> bool:
	if not active or _busy or _preview:
		return false
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START:
		menu._go("settings")
		return true
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y:
		jump()
		return true
	if event.is_action_pressed("ui_accept") and not event is InputEventMouseButton:
		if not _near.is_empty():
			interact()
			return true
		return false
	# Ⓧ: the card's last button (a car's Race)
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X:
		if not _near.is_empty() and _use_btns.size() > 1:
			interact(str(_use_btns[-1][1]))
			return true
	# only touches count: a phone's touch also comes as a mouse event, and on a computer the
	# project turns the mouse into touches (emulate_touch_from_mouse), so mouse events are doubles
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		return event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	var idx := -1
	var pos := Vector2.ZERO
	var pressed := false
	var released := false
	var motion := Vector2.ZERO
	if event is InputEventScreenTouch:
		idx = event.index
		pos = event.position
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventScreenDrag:
		idx = event.index
		pos = event.position
		motion = event.relative
	else:
		return false
	var vs := get_viewport().get_visible_rect().size
	if pressed:
		# the gold button (hit here rather than as a GUI button, so it works with a thumb on the stick)
		if _use_ui.visible:
			for ub in _use_btns:
				var c: Control = ub[0]
				if Rect2(c.global_position, c.size).grow(8.0).has_point(pos):
					_press_btn(c)
					interact(str(ub[1]))
					return true
			if Rect2(_use_ui.global_position, _use_ui.size).has_point(pos):
				return true   # the card itself: nothing, and not a look-drag either
		# the stick: anywhere in the lower left, it centres where the thumb lands
		if _joy_idx == -1 and pos.x < vs.x * 0.45 and pos.y > vs.y * 0.32:
			_joy_idx = idx
			_joy_center = Vector2(clampf(pos.x, JOY_R + 20.0, vs.x * 0.45), clampf(pos.y, vs.y * 0.32, vs.y - JOY_R - 20.0))
			_joy_vec = ((pos - _joy_center) / JOY_R).limit_length(1.0)
			return true
		_press[idx] = [pos, Time.get_ticks_msec(), false]
		_touch[idx] = pos
		if _press.size() == 2:
			for k in _press:
				_press[k][2] = true   # a second finger: a pinch, not a tap
		return true
	if released and idx == _joy_idx:
		_joy_idx = -1
		_joy_vec = Vector2.ZERO
		return true
	if motion != Vector2.ZERO and idx == _joy_idx:
		_joy_vec = ((pos - _joy_center) / JOY_R).limit_length(1.0)
		return true
	if released:
		var pr = _press.get(idx)
		_press.erase(idx)
		_touch.erase(idx)
		if pr != null and not pr[2] and Time.get_ticks_msec() - int(pr[1]) < 450:
			tap(pos)
		return true
	if motion != Vector2.ZERO and _press.has(idx):
		var pr2: Array = _press[idx]
		if not pr2[2] and (pos - (pr2[0] as Vector2)).length() > 14.0:
			pr2[2] = true
		if pr2[2] and _press.size() == 1:
			_yaw -= motion.x * 0.0065
			_pitch = clampf(_pitch + motion.y * 0.004, 0.05, 0.95)
			_cam_follow = false
		elif _press.size() == 2 and _touch.size() == 2:
			var ks := _touch.keys()
			var before: float = (_touch[ks[0]] as Vector2).distance_to(_touch[ks[1]])
			_touch[idx] = pos
			var after: float = (_touch[ks[0]] as Vector2).distance_to(_touch[ks[1]])
			_dist = clampf(_dist * before / maxf(after, 1.0), 2.6, 7.5)
			_user_dist = _dist
		_touch[idx] = pos
		return true
	return false


## A tap on the screen (not on the stick or the button): on the player, a jump.
func tap(pos: Vector2) -> void:
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	if _ray_sphere(from, dir, player.global_position + Vector3(0, 0.95, 0), 0.5) >= 0.0:
		jump()


## Use what the player is next to: turn to it, then open it.
func interact(action := "") -> void:
	if _near.is_empty() or _busy or _turning != "" or menu.modal != null:
		return
	_path = PackedVector3Array()
	_strafe_to = Vector3.INF
	_speed = 0.0
	_target = action if action != "" else str(_near.action)
	_face_dir = _near.face
	if _target.begins_with("race:") or _target.begins_with("tune:"):
		# build 155: off to the race board or the shop straight away, no turn to the car first
		var a := _target
		_target = ""
		_use(a)
		return
	if _near.has("car_tf"):
		# face the car itself, from wherever round it you stand
		var to: Vector3 = (_near.car_tf as Transform3D).origin - player.global_position
		to.y = 0.0
		if to.length() > 0.1:
			_face_dir = to.normalized()
	_arrive()


## The card's buttons as the station wants them: [label, action], the first is what Ⓐ and arriving do.
func _actions(st: Dictionary) -> Array:
	var act := str(st.action)
	if act.begins_with("drive:") or act.begins_with("race:"):
		var id := act.get_slice(":", 1)
		if str(st.id) == "plinth":
			return [["RACE  ›", "race:" + id], ["TUNE", "tune:" + id]]
		return [["DRIVE", "drive:" + id], ["TUNE", "tune:" + id], ["RACE  ›", "race:" + id]]
	var verb: String = {"dealer": "BROWSE CARS", "cards": "VIEW CARDS", "race": "PICK AN EVENT", "daily": "VIEW GOALS",
		"locker": "CHANGE", "customs": "GO IN", "hall": "BACK TO THE SHOWROOM", "garage": "TUNE & UPGRADE"}.get(act, "OPEN")
	return [[verb, act]]


func _press_btn(c: Control) -> void:
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2.ONE * 0.94, 0.06)
	tw.tween_property(c, "scale", Vector2.ONE, 0.12)


## Build the card for the station you're at (only when it changes).
func _fill_card(st: Dictionary) -> void:
	var key := "%s|%s|%s|%s" % [st.id, st.action, game.current(), game.pad_mode]
	if key == _use_key:
		return
	_use_key = key
	var act := str(st.action)
	if str(st.id) == "plinth":
		_use_k.text = "ON THE STAND  ·  DRIVING"
	elif act.begins_with("drive:"):
		_use_k.text = "PARKED  ·  YOURS"
	else:
		_use_k.text = {"customs": "THROUGH THE DOORS", "hall": "THROUGH THE DOORS"}.get(act, "")
	_use_k.visible = _use_k.text != ""
	_use_l.text = str(st.label).to_upper()
	for c in _use_row.get_children():
		c.queue_free()
	_use_btns.clear()
	var acts := _actions(st)
	for i in acts.size():
		var primary := i == 0
		var b := PanelContainer.new()
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.custom_minimum_size = Vector2(0, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_stylebox_override("panel", UI.sb(Color(1.0, 0.78, 0.36) if primary else Color(1, 1, 1, 0.07), Color(0, 0, 0, 0) if primary else Color(1, 1, 1, 0.22), 12, 0 if primary else 1, Vector4(16, 8, 16, 8)))
		var glyph := ""
		if game.pad_mode:
			glyph = "Ⓐ  " if primary else ("Ⓧ  " if i == acts.size() - 1 else "")
		var l := UI.label(glyph + str(acts[i][0]), 18, UI.CTA_TEXT if primary else UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
		_use_row.add_child(b)
		_use_btns.append([b, acts[i][1]])
	_use_ui.reset_size()


func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var cc := oc.dot(oc) - r * r
	var h := b * b - cc
	if h < 0.0:
		return -1.0
	return -b - sqrt(h)


## Every station, the parked cars included (they move as cars are bought and sold).
func _all_stations() -> Array:
	var out := stations.duplicate()
	if space == "hall" and menu:
		for id in menu._parked:
			var mdl = menu._parked[id]
			if mdl == null or not is_instance_valid(mdl) or not mdl.visible:
				continue
			var c: Vector3 = (mdl as Node3D).global_position
			var local: Vector3 = _hall_xf().affine_inverse() * c
			var side := signf(local.x)
			# build 154: the floor runs round the cars, so "next to" is anywhere round the body
			out.append({"id": "car_" + str(id), "space": "hall", "stand": _hw(side * 6.4, local.z), "face": _hdir(side, 0), "pick": c + Vector3(0, 0.7, 0), "pick_r": 2.2,
				"action": "drive:" + str(id), "label": game.base(str(id)).name, "car_tf": (mdl as Node3D).global_transform, "half": _car_half(str(id))})
		# the car on the plinth
		var cur: String = game.current()
		if cur != "":
			var to_p := (player.global_position - Vector3(0, player.global_position.y, 0))
			to_p.y = 0.0
			var near := to_p.normalized() * 6.2 if to_p.length() > 0.1 else _hdir(0, 1) * 6.2
			out.append({"id": "plinth", "space": "hall", "stand": Vector3(near.x, _hall_floor, near.z), "face": -to_p.normalized(), "pick": Vector3(0, 0.7, 0), "pick_r": 2.8, "action": "race:" + cur, "label": game.base(cur).name})
	return out


func _go_station(s: Dictionary) -> void:
	_bubble_text(str(s.label))
	walk_to(s.stand, str(s.action))
	_face_dir = s.face
	_show_marker(s.stand)


func walk_to(p: Vector3, action: String) -> void:
	var map := get_world_3d().navigation_map
	var from := player.global_position
	var to := NavigationServer3D.map_get_closest_point(map, p)
	_strafe_to = Vector3.INF
	# a short step to the side is a sidestep, still facing the same way (the strafe clips)
	var d := Vector3(to.x - from.x, 0, to.z - from.z)
	var fwd := Vector3(sin(_heading), 0, cos(_heading))
	if _speed < 0.3 and _turning == "" and d.length() > 0.25 and d.length() < 2.4 and absf(d.normalized().dot(fwd)) < 0.45:
		_path = PackedVector3Array()
		_strafe_to = Vector3(to.x, from.y, to.z)
		_target = action
		if action == "":
			_face_dir = Vector3.ZERO
		_cam_follow = true
		return
	_path = NavigationServer3D.map_get_path(map, from, to, true)
	_pi = 0
	_target = action
	if action == "":
		_face_dir = Vector3.ZERO
	if _path.size() < 2:
		# already there (or no path): use it now
		_path = PackedVector3Array()
		if action != "":
			_arrive()
	_cam_follow = true


func _show_marker(p: Vector3) -> void:
	_marker.global_position = Vector3(p.x, floor_y(space) + 0.03, p.z)
	_marker.visible = true
	_marker.scale = Vector3(1.4, 0.15, 1.4)
	var tw := _marker.create_tween()
	tw.tween_property(_marker, "scale", Vector3(1.0, 0.15, 1.0), 0.25).set_trans(Tween.TRANS_BACK)


func _bubble_text(t: String) -> void:
	_bubble.text = t
	_bubble.visible = t != ""
	_bubble.reset_size()


# ------------------------------------------------------------------ the loop
func _process(delta: float) -> void:
	_nav_t -= delta
	if _nav_t <= 0.0 and menu and _regions.has("hall"):
		_nav_t = 0.6
		var sig := _parked_sig()
		if sig != _nav_sig:
			_nav_sig = sig
			_bake_nav("hall")
	if not active:
		return
	var moving := _locomote(delta)
	var rs := _right_stick() if not _preview else Vector2.ZERO
	if rs != Vector2.ZERO:
		_yaw -= rs.x * delta * 2.2
		_pitch = clampf(_pitch + rs.y * delta * 1.2, 0.05, 0.95)
		_cam_follow = false
	player.global_position.y = floor_y(space)
	player.rotation.y = _heading
	_animate(delta)
	if _cam_follow and moving and not _preview:
		_yaw = lerp_angle(_yaw, _heading + PI, minf(1.0, delta * 1.6))
	_place_cam(delta)
	# the name of what's being walked to floats over the player's head
	if _bubble.visible:
		var head := player.global_position + Vector3(0, 2.1, 0)
		if cam.is_position_behind(head):
			_bubble.modulate.a = 0.0
		else:
			_bubble.modulate.a = 1.0
			_bubble.position = cam.unproject_position(head) - _bubble.size * Vector2(0.5, 1.0)
	if _marker.visible and not moving:
		_marker.visible = false
	if _hint.modulate.a > 0.0 and moving:
		_hint.create_tween().tween_property(_hint, "modulate:a", 0.0, 0.8)
	_near = _nearest() if _turning == "" else _near
	_update_joy()
	for r in _rings:
		var st: Dictionary = r[0]
		(r[1] as MeshInstance3D).visible = st.space == space and not _preview
		var want_n := 1.0 if (not _near.is_empty() and _near.id == st.id) else 0.0
		var cur: float = move_toward(float(r[2]), want_n, delta * 4.0)
		if cur != float(r[2]):
			r[2] = cur
			(r[1] as GeometryInstance3D).set_instance_shader_parameter("near", cur)
	_update_prompt()
	_sounds(delta, moving)


func _arrive() -> void:
	var action := _target
	_target = ""
	_bubble_text("")
	if action == "":
		return
	# turn to face it (a real turn on the spot when it's well round), then use it
	var f := _face_dir
	var err := wrapf(atan2(f.x, f.z) - _heading, -PI, PI)
	if absf(err) > deg_to_rad(50.0):
		_start_turn(err, func(): _use(action))
		return
	var tw := create_tween()
	var h0 := _heading
	tw.tween_method(func(k: float):
		_heading = h0 + err * k, 0.0, 1.0, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): _use(action))


func _use(action: String) -> void:
	match action:
		"customs":
			_travel("customs")
		"hall":
			_travel("hall")
		_:
			if action.begins_with("race:") or action.begins_with("tune:"):
				menu.hub_pick(action.get_slice(":", 1))
				_use_key = ""
				_shoot_to("race" if action.begins_with("race:") else "toolbox")
				return
			if action.begins_with("car:") or action.begins_with("drive:"):
				use_station.emit(action)
				_use_key = ""
				return
			# lean in toward the desk and dip to black, then the page opens out of it
			_busy = true
			_user_dist = _dist
			var tw := create_tween()
			tw.set_parallel(true)
			tw.tween_property(self, "_dist", maxf(2.4, _dist * 0.6), 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			tw.tween_property(_fade, "color:a", 1.0, 0.24).set_delay(0.06)
			tw.set_parallel(false)
			tw.tween_callback(func():
				_busy = false
				use_station.emit(action)
				if not active:
					_dist = _user_dist
				create_tween().tween_property(_fade, "color:a", 0.0, 0.3))


## Build 155 (Jesse: Race or Tune by a car "needs to shoot over to the race board or to lofi
## customs for tuning rather than pulling them up right here at the round table"): a quick dip to
## black, the player stands at that station (through the doors for the shop, where the car waits in
## the service bay), the camera glides in from a step back over their shoulder, then the station
## opens as if they'd walked up to it. Back leaves them standing there.
func _shoot_to(sid: String) -> void:
	var st := {}
	for s in stations:
		if str(s.id) == sid:
			st = s
	if st.is_empty():
		use_station.emit("race" if sid == "race" else "garage")
		return
	_busy = true
	_path = PackedVector3Array()
	_strafe_to = Vector3.INF
	_speed = 0.0
	_target = ""
	_bubble_text("")
	_marker.visible = false
	var keep := _dist
	var to_sp := str(st.space)
	shots_taken += 1
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		var other := to_sp != space
		spawn(to_sp, st.stand, st.face)
		if other:
			_door_swing(false, 0.01)
			menu.hub_space_changed(to_sp)
		_pitch = 0.5
		_dist = keep * 1.8
		_place_cam(1.0))
	tw.tween_property(_fade, "color:a", 0.0, 0.26)
	tw.parallel().tween_property(self, "_dist", keep, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_pitch", 0.3, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.12)
	tw.tween_callback(func():
		_busy = false
		_use(str(st.action)))


## Through the doors: the roll-up doors lift, a fade, and the other place.
func _travel(to: String) -> void:
	_busy = true
	# through a pair of swinging doors either way (build 156): the roll-up doors stay down
	_door_swing(true, 0.45, to == "hall")
	var tw := create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(_fade, "color:a", 1.0, 0.35)
	tw.tween_callback(func():
		if to == "hall":
			# out through the shop's doors in the far wall, which swing shut behind
			_door_swing(false, 0.01, true)
			spawn("hall", _hw(DOOR_X, -36.2), _hdir(0, 1))
			_door_swing(true, 0.01)
			get_tree().create_timer(0.55).timeout.connect(func(): _door_swing(false, 0.6))
		else:
			# in through the shop's own pair, which swing shut behind
			_door_swing(false, 0.01)
			spawn(to, _cw(0, 5.2), Vector3(0, 0, -1))
			_door_swing(true, 0.01, true)
			get_tree().create_timer(0.55).timeout.connect(func(): _door_swing(false, 0.6, true))
		menu.hub_space_changed(to))
	tw.tween_interval(0.15)
	tw.tween_property(_fade, "color:a", 0.0, 0.4)
	tw.tween_callback(func(): _busy = false)


func _place_cam(delta: float) -> void:
	if player == null or cam == null:
		return
	var tgt := player.global_position + Vector3(0, CAM_H, 0)
	var off := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _dist
	if _preview:
		tgt = player.global_position + Vector3(0, 1.0, 0)
		off = Vector3(sin(_heading) * 0.97, 0.12, cos(_heading) * 0.97) * 3.4
		cam.v_offset = -0.42
	var want := tgt + off
	# stay inside the room: walls and ceiling
	var b: Array = _bounds.get(space, [])
	if not b.is_empty():
		var reg: Node3D = b[0]
		var r: Rect2 = b[1]
		var local := reg.global_transform.affine_inverse() * want
		local.x = clampf(local.x, r.position.x + 0.4, r.end.x - 0.4)
		local.z = clampf(local.z, r.position.y + 0.4, r.end.y - 0.4)
		local.y = minf(local.y, float(b[2]) - 0.4)
		want = reg.global_transform * local
	# keep the camera this side of a post rather than behind it
	for c in _tall.get(space, []):
		var a2 := Vector2(tgt.x, tgt.z)
		var b2 := Vector2(want.x, want.z)
		var ab := b2 - a2
		var l2 := ab.length_squared()
		if l2 < 0.01:
			continue
		var tt := clampf((c[0] - a2).dot(ab) / l2, 0.0, 1.0)
		if (a2 + ab * tt).distance_to(c[0]) < float(c[1]) + 0.25 and tt > 0.05:
			want = tgt.lerp(want, clampf(tt - (float(c[1]) + 0.4) / sqrt(l2), 0.2, 1.0))
	if delta >= 1.0:
		cam.global_position = want
	else:
		cam.global_position = cam.global_position.lerp(want, minf(1.0, delta * 9.0))
	cam.look_at(tgt, Vector3.UP)


# ------------------------------------------------------------------ movement with weight (build 146)
## One step of moving the player: the stick, a sidestep, or the path, with acceleration, braking
## ahead of the stop, a limited turning rate (slower at a run), slowing while the heading is off,
## and a turn on the spot before setting off the other way. Returns whether they're moving.
func _locomote(delta: float) -> bool:
	var map := get_world_3d().navigation_map
	var pos := player.global_position
	var want_dir := Vector3.ZERO
	var want_speed := 0.0
	var prev := _speed
	if _jump_t > 0.0:
		_jump_t -= delta
	var stick := _stick() if (menu.modal == null and not _busy and not _preview) else Vector2.ZERO
	if _turning != "":
		_update_turn(delta)
		_speed = move_toward(_speed, 0.0, DECEL * 2.0 * delta)
		_yaw_rate = 0.0
		return false
	if stick != Vector2.ZERO:
		_path = PackedVector3Array()
		_strafe_to = Vector3.INF
		_target = ""
		_face_dir = Vector3.ZERO
		_bubble_text("")
		var cf := Vector3(-sin(_yaw), 0, -cos(_yaw))
		var cr := Vector3(-cf.z, 0, cf.x)
		want_dir = (cr * stick.x - cf * stick.y).normalized()
		want_speed = run_speed() if stick.length() > 0.85 else walk_speed() * clampf(stick.length() / 0.6, 0.4, 1.0)
		_cam_follow = true
	elif _strafe_to != Vector3.INF:
		# sidestep: the feet go sideways, the body keeps facing ahead
		var to := Vector3(_strafe_to.x - pos.x, 0, _strafe_to.z - pos.z)
		var left_v := Vector3(cos(_heading), 0, -sin(_heading))   # the character's left
		var side := to.dot(left_v)
		if absf(side) < 0.05 or to.length() < 0.06:
			_lat = 0.0
			_strafe_to = Vector3.INF
			_arrive()
			return false
		var want_lat := signf(side) * minf(float(_sp.strafe), sqrt(2.0 * DECEL * absf(side)) + 0.1)
		_lat = move_toward(_lat, want_lat, (ACCEL if absf(want_lat) > absf(_lat) else DECEL) * delta)
		var np := pos + (left_v * _lat + to.normalized() * 0.0) * delta
		player.global_position = NavigationServer3D.map_get_closest_point(map, np)
		_speed = 0.0
		return absf(_lat) > 0.05
	elif _path.size() >= 2 and _pi < _path.size():
		var nxt: Vector3 = _path[_pi]
		var to := Vector3(nxt.x - pos.x, 0, nxt.z - pos.z)
		while _pi < _path.size() - 1 and to.length() < 0.4:
			_pi += 1
			nxt = _path[_pi]
			to = Vector3(nxt.x - pos.x, 0, nxt.z - pos.z)
		var left := to.length()
		for k in range(_pi, _path.size() - 1):
			left += (_path[k] as Vector3).distance_to(_path[k + 1])
		if _pi >= _path.size() - 1 and to.length() < 0.1:
			player.global_position = Vector3(nxt.x, pos.y, nxt.z)
			_path = PackedVector3Array()
			_speed = 0.0
			_arrive()
			return false
		want_dir = to.normalized()
		var cruise := run_speed() if left > 7.0 else walk_speed()
		want_speed = minf(cruise, sqrt(2.0 * DECEL * left) + 0.12)
	_lat = move_toward(_lat, 0.0, DECEL * delta)
	if want_dir != Vector3.ZERO:
		var err := wrapf(atan2(want_dir.x, want_dir.z) - _heading, -PI, PI)
		# from a standstill, well round: a turn on the spot first (for the stick only a U-turn)
		if _speed < 0.3 and absf(err) > deg_to_rad(120.0 if stick != Vector2.ZERO else 65.0):
			_start_turn(err)
			return false
		var rate := lerpf(TURN_WALK, TURN_RUN, clampf(_speed / run_speed(), 0.0, 1.0))
		var dh := clampf(err, -rate * delta, rate * delta)
		_heading += dh
		_yaw_rate = lerpf(_yaw_rate, dh / maxf(delta, 0.0001), minf(1.0, delta * 10.0))
		want_speed *= clampf(cos(err), 0.3, 1.0)
	else:
		_yaw_rate = lerpf(_yaw_rate, 0.0, minf(1.0, delta * 8.0))
		if _face_dir != Vector3.ZERO and _target == "":
			_heading = lerp_angle(_heading, atan2(_face_dir.x, _face_dir.z), minf(1.0, delta * 4.0))
	if _jump_t > 0.0:
		want_speed = 0.0
	_speed = move_toward(_speed, want_speed, (ACCEL if want_speed > _speed else DECEL) * delta)
	_accel = lerpf(_accel, (_speed - prev) / maxf(delta, 0.0001), minf(1.0, delta * 6.0))
	if _speed > 0.01:
		var np := pos + Vector3(sin(_heading), 0, cos(_heading)) * _speed * delta
		player.global_position = NavigationServer3D.map_get_closest_point(map, np)
	return _speed > 0.05


## A turn on the spot toward err (radians, left +): the 90 or (men) 180 degree clip, its own
## turn curve scaled to the angle wanted; then is called when it's done.
func _start_turn(err: float, then := Callable()) -> void:
	var turns: Dictionary = Characters.TURNS[_g]
	var best := ""
	var best_d := INF
	for clip in turns:
		var a := deg_to_rad(float(turns[clip]))
		if signf(a) != signf(err):
			continue
		var dd := absf(absf(a) - absf(err))
		if dd < best_d:
			best_d = dd
			best = clip
	if best == "" or _anim == null:
		_heading += err
		if then.is_valid():
			then.call()
		return
	_turning = best
	turns_played += 1
	_turn_t = 0.0
	_turn_from = _heading
	_turn_k = clampf(err / deg_to_rad(float(turns[best])), 0.55, 1.4)
	_turn_then = then
	_speed = 0.0
	_anim.set("parameters/turnsel/transition_request", best)
	_anim.set("parameters/turnspeed/scale", TURN_CLIP_SPEED)
	_anim.set("parameters/turn/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _update_turn(delta: float) -> void:
	_turn_t += delta * TURN_CLIP_SPEED
	var an := _anim.get_animation(_turning) if _anim else null
	var length := an.length if an else 0.0
	_heading = _turn_from + Characters.turn_yaw(an, _turn_t) * _turn_k
	# done a touch before the clip ends, so walking blends in as the last step lands
	if _turn_t >= length - 0.12:
		_heading = _turn_from + Characters.turn_yaw(an, length) * _turn_k
		_turning = ""
		var then := _turn_then
		_turn_then = Callable()
		if then.is_valid():
			then.call()


## Jump on the spot (tap your own character, or Y on a pad, or after picking a character).
func jump() -> void:
	if _anim == null or _jump_t > 0.0 or _turning != "":
		return
	var an := _anim.get_animation("jump")
	_jump_t = an.length if an else 1.5
	_anim.set("parameters/jump/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Feed the blend tree, and lean the body into turns and with a change of speed.
func _animate(delta: float) -> void:
	if _anim == null:
		return
	var run := run_speed()
	_anim.set("parameters/loco/blend_position", minf(_speed, run))
	_anim.set("parameters/ts/scale", maxf(1.0, _speed / run))
	_anim.set("parameters/strafe/blend_position", _lat)
	var w := absf(_lat) / maxf(absf(_lat) + _speed, 0.001) if (absf(_lat) + _speed) > 0.02 else 0.0
	_side_w = move_toward(_side_w, w, delta * 5.0)
	_anim.set("parameters/side/blend_amount", _side_w)
	var roll := clampf(-_yaw_rate * _speed * 0.03, -0.13, 0.13)
	var pitch := clampf(_accel * 0.022, -0.05, 0.07)
	_ch.rotation.z = lerpf(_ch.rotation.z, roll, minf(1.0, delta * 6.0))
	_ch.rotation.x = lerpf(_ch.rotation.x, pitch, minf(1.0, delta * 6.0))


# ------------------------------------------------------------------ joystick and use button (build 147)
func _joy_rest() -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	return Vector2(JOY_R + 70.0, vs.y - JOY_R - 70.0)


func _draw_joy() -> void:
	if not active or _preview or game.pad_mode and _joy_idx < 0:
		return
	var c := _joy_center if _joy_idx >= 0 else _joy_rest()
	var on := _joy_idx >= 0
	_joy_ui.draw_circle(c, JOY_R, Color(0.03, 0.04, 0.07, 0.42 if on else 0.3))
	_joy_ui.draw_arc(c, JOY_R, 0.0, TAU, 48, Color(1, 1, 1, 0.38 if on else 0.22), 3.0, true)
	var k := c + _joy_vec * JOY_R * 0.62
	_joy_ui.draw_circle(k, 40.0, Color(1, 1, 1, 0.82 if on else 0.55))
	_joy_ui.draw_arc(k, 40.0, 0.0, TAU, 32, Color(1.0, 0.78, 0.3, 0.9 if on else 0.5), 3.0, true)


func _update_joy() -> void:
	_joy_ui.queue_redraw()
	var show := not _near.is_empty() and not _busy and not _preview and _turning == "" and menu.modal == null
	if show:
		_fill_card(_near)
		var vs := get_viewport().get_visible_rect().size
		_use_ui.position = Vector2(vs.x - _use_ui.size.x - 44.0, vs.y - _use_ui.size.y - 44.0)
	if show != _use_ui.visible:
		_use_ui.visible = show
		if show:
			_use_ui.pivot_offset = _use_ui.size * Vector2(1.0, 1.0)
			_use_ui.scale = Vector2.ONE * 0.92
			_use_ui.modulate.a = 0.0
			var tw := _use_ui.create_tween().set_parallel(true)
			tw.tween_property(_use_ui, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(_use_ui, "modulate:a", 1.0, 0.16)


# ------------------------------------------------------------------ polish (build 146)
const RING := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
instance uniform float near = 0.0;
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float band = smoothstep(0.66, 0.78, d) * (1.0 - smoothstep(0.86, 0.98, d));
	float inner = (1.0 - smoothstep(0.0, 0.8, d)) * 0.18;
	float pulse = 0.55 + 0.45 * sin(TIME * 2.6);
	float a = band * (0.35 + 0.65 * near) * mix(pulse, 1.0, near) + inner * near;
	ALBEDO = vec3(1.0, 0.72, 0.32) * a * 1.4;
}
"""


## A soft gold ring on the floor where each desk, board and door is used from: it pulses
## gently, and lights up when the player stands on it.
func _make_rings() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.3, 1.3)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = RING
	pm.material = sm
	for st in stations:
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = Vector3(st.stand.x, floor_y(st.space) + 0.012, st.stand.z)
		_rings.append([st, mi, 0.0])


## Warm light pooled on the desks, the lounge and the locker, so the hub's corners read
## (Medium and High: plain omni lights, no shadows).
func _hall_lamps() -> void:
	if int(game.quality()) < 1:
		return
	for l in [[-5.75, -13.0, 2.7, 6.0, 1.6], [5.1, -13.0, 2.7, 6.0, 1.6], [4.9, 24.0, 2.6, 6.5, 1.5], [-5.1, 24.0, 2.6, 5.5, 1.3], [5.9, 22.5, 1.5, 3.0, 0.9]]:
		var o := OmniLight3D.new()
		o.light_color = Color(1.0, 0.8, 0.58)
		o.omni_range = l[3]
		o.omni_attenuation = 1.4
		o.light_energy = l[4]
		o.light_specular = 0.4
		o.shadow_enabled = false
		add_child(o)
		o.global_position = _hw(l[0], l[1], l[2])


func _make_audio() -> void:
	for k in 3:
		var w := load("res://assets/sfx/hub/step_%d.wav" % (k + 1))
		if w:
			_step_streams.append(w)
	_steps = AudioStreamPlayer.new()
	_steps.max_polyphony = 2
	add_child(_steps)
	_amb = AudioStreamPlayer.new()
	add_child(_amb)


func _sfx_db() -> float:
	var v = game.setting("sfx") if game.has_method("setting") else 0.9
	return linear_to_db(maxf(0.01, float(v) if v != null else 0.9))


## Footfalls in time with the walk or run cycle, and now and then an impact wrench in the shop.
func _sounds(delta: float, moving: bool) -> void:
	var v := maxf(_speed, absf(_lat))
	if (v > 0.25 or _turning != "") and _anim and not _step_streams.is_empty() and _jump_t <= 0.0:
		# a footfall per stride: 0.79 m at a walk, 1.41 m at a run (the clips' own steps)
		var stride := lerpf(0.79, 1.41, clampf((v - walk_speed()) / (run_speed() - walk_speed()), 0.0, 1.0))
		_step_t += (delta / 0.42) if _turning != "" else (v * delta / stride)
		if _step_t >= 1.0:
			_step_t -= 1.0
			_steps.stream = _step_streams[randi() % _step_streams.size()]
			_steps.pitch_scale = randf_range(0.9, 1.1) * (1.05 if v > 2.6 else 1.0)
			_steps.volume_db = (-13.0 if v > 2.6 else (-19.0 if _turning != "" else -17.0)) + _sfx_db()
			_steps.play()
	else:
		_step_t = 0.0
	if space == "customs":
		_amb_t -= delta
		if _amb_t <= 0.0:
			_amb_t = randf_range(14.0, 30.0)
			_amb.stream = load("res://assets/sfx/others/impact_wrench_0%d.ogg" % (1 + randi() % 2))
			_amb.volume_db = -22.0 + _sfx_db()
			_amb.pitch_scale = randf_range(0.95, 1.05)
			_amb.play()


## The stick (or arrow keys, D-pad): walk straight where it points, relative to the camera.
func _stick() -> Vector2:
	if _joy_idx >= 0:
		return _joy_vec if _joy_vec.length() > 0.12 else Vector2.ZERO
	var v := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	for j in Input.get_connected_joypads():
		var a := Vector2(Input.get_joy_axis(j, JOY_AXIS_LEFT_X), Input.get_joy_axis(j, JOY_AXIS_LEFT_Y))
		if a.length() > v.length():
			v = a
	return v if v.length() > 0.2 else Vector2.ZERO


func _right_stick() -> Vector2:
	for j in Input.get_connected_joypads():
		var a := Vector2(Input.get_joy_axis(j, JOY_AXIS_RIGHT_X), Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y))
		if a.length() > 0.2:
			return a
	return Vector2.ZERO


## The station whose spot the player stands on (within 1.6 m), in this place.
func _nearest() -> Dictionary:
	var best := {}
	var bd := INF
	var me := Vector2(player.global_position.x, player.global_position.z)
	for st in _all_stations():
		if st.space != space:
			continue
		# inside its zone (desks, boards, doors), or within 2 m of its spot (cars)
		var ds := me.distance_to(Vector2(st.stand.x, st.stand.z))
		var d := ds - 2.0
		if st.has("car_tf"):
			# within 1.6 m of the car's body, any side
			var lc: Vector3 = (st.car_tf as Transform3D).affine_inverse() * player.global_position
			var hf: Vector2 = st.half
			var gap := Vector2(maxf(absf(lc.x) - hf.x, 0.0), maxf(absf(lc.z) - hf.y, 0.0)).length()
			d = gap - 1.6
		var z: Rect2 = st.get("zone", Rect2())
		if z.has_area():
			var lp: Vector3 = (_hall_xf().affine_inverse() * player.global_position) if space == "hall" else (player.global_position - CUSTOMS_AT)
			d = -1.0 + ds * 0.01 if z.has_point(Vector2(lp.x, lp.z)) else INF
		if d < 0.0 and d < bd:
			bd = d
			best = st
	return best


func _update_prompt() -> void:
	# build 149: the gold USE button and the gold signs say it; a tag over the thing only hid it
	_prompt.visible = false
	return
	var show := not _near.is_empty() and _target == "" and _path.is_empty() and not _busy and menu.modal == null and not _preview
	if show:
		var at: Vector3 = _near.pick + Vector3(0, 0.55, 0)
		if cam.is_position_behind(at):
			show = false
		else:
			_prompt.text = str(_near.label)
			_prompt.reset_size()
			_prompt.position = cam.unproject_position(at) - _prompt.size * Vector2(0.5, 1.0)
	_prompt.visible = show



var _preview := false


## The camera swings round in front of the player to show off the outfit (character select). On
## the first start the player stands by the plinth, the car behind them.
func preview(on: bool, first := false) -> void:
	_preview = on
	_path = PackedVector3Array()
	_target = ""
	_speed = 0.0
	_bubble_text("")
	_marker.visible = false
	_face_dir = Vector3.ZERO   # nothing may steer the player back round to the locker (build 148)
	for l in _signs:
		(l as Node3D).visible = not on and active   # no gold label behind the character's head
	if on:
		if first:
			spawn("hall", _hw(0, 9.6), _hdir(0, 1))
		else:
			_heading += PI   # turn round, back to the locker, to face the camera
		_hint.visible = false
	else:
		_yaw = _heading + PI
		_pitch = 0.3
		_dist = CAM_DIST
		cam.v_offset = 0.0
		_hint.visible = true
	_place_cam(1.0)


# ------------------------------------------------------------------ the car in the shop
## Where the menu's car stands while the player is in the shop: the left service bay, nose to
## the doors.
func bay_xf() -> Transform3D:
	return Transform3D(Basis(), _cw(-5.3, 1.9, 0.0))
