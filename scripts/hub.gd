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

const CUSTOMS_AT := Vector3(0, 0, 420)   # the shop stands far off in the same world, out of sight
const CUSTOMS_FLOOR := 0.18
const CUSTOMS_LAYER := 16
const WALK := 1.75
const RUN := 4.0
const CAM_DIST := 4.6
const CAM_H := 1.45

var menu
var game
var space := "hall"
var active := false
var player: Node3D
var _ch: Node3D
var _anim: AnimationPlayer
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
static var _props_src: Node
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
	if _props_src == null:
		_props_src = (load(PROPS) as PackedScene).instantiate()
	var src := _props_src.get_node_or_null(name) as MeshInstance3D
	if src == null:
		push_warning("hub prop missing: " + name)
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = src.mesh
	mi.name = name
	for i in src.mesh.get_surface_count():
		var m := src.mesh.surface_get_material(i) as BaseMaterial3D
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
func _sign(parent: Node3D, text: String, pos: Vector3, size := 64, col := Color(1.0, 0.8, 0.5)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.display(700)
	l.font_size = size
	l.pixel_size = 0.006
	l.modulate = Color(col.r * 1.6, col.g * 1.6, col.b * 1.6)
	l.outline_size = 0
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
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.size = Vector2(px)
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
	d.position = Vector3(-5.6, 0, -13.0)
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
	_station("dealer", "hall", _hw(-3.85, -13.0), _hdir(-1, 0), _hw(-5.6, -13.0, 1.0), 1.5, "dealer", "Dealer")
	# --- trophy cards: a lit glass cabinet of cups across the aisle, and a desk in front of it
	# with the three big ones
	var t := Node3D.new()
	t.position = Vector3(6.1, 0, -13.0)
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
	_sign(t, "TROPHIES", Vector3(0, 2.75, 0), 64)
	_station("cards", "hall", _hw(3.85, -13.0), _hdir(1, 0), _hw(5.5, -13.0, 1.2), 1.7, "cards", "Trophy cards")
	# --- the race board: a big screen on the far wall, and the goals board beside it
	var rb := Node3D.new()
	rb.position = Vector3(0, 0, -38.15)
	hall.add_child(rb)
	_box(rb, Vector3(8.4, 4.4, 0.16), Vector3(0, 3.4, 0), "dark")
	_screen(rb, "race", Vector2(8.0, 4.0), Vector3(0, 3.4, 0.09), Vector2i(1024, 512))
	_box(rb, Vector3(8.4, 0.05, 0.1), Vector3(0, 1.17, 0.1), "glow")
	_sign(rb, "RACE", Vector3(0, 6.1, 0.1), 120, Color(1.0, 0.35, 0.28))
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
	lk.position = Vector3(-6.2, 0, 24.0)
	lk.rotation.y = PI * 0.5
	hall.add_child(lk)
	prop("locker", lk, Vector3(-0.66, 0, 0))
	prop("locker", lk, Vector3(0.66, 0, 0))
	_box(lk, Vector3(1.9, 0.08, 0.42), Vector3(0, 0.42, 0.85), "oak")
	for sx in [-0.8, 0.8]:
		_box(lk, Vector3(0.06, 0.42, 0.36), Vector3(sx, 0.21, 0.85), "steel")
	_sign(lk, "LOCKER", Vector3(0, 2.45, 0), 56)
	_station("locker", "hall", _hw(-4.3, 24.0), _hdir(-1, 0), _hw(-6.2, 24.0, 1.0), 1.5, "locker", "Change character")
	# --- a lounge across from it: a sofa on a rug, a jukebox, the coffee corner, plants
	var lg := Node3D.new()
	lg.position = Vector3(5.6, 0, 24.0)
	lg.rotation.y = -PI * 0.5   # facing the aisle
	hall.add_child(lg)
	prop("rug", lg, Vector3(0, 0, 1.0))
	prop("sofa", lg, Vector3(0, 0, 0))
	prop("side_table", lg, Vector3(0, 0, 1.6))
	prop("coffee_machine", lg, Vector3(-0.2, 0.45, 1.6), 0.4)
	prop("jukebox", lg, Vector3(-2.3, 0, -0.35))
	prop("plant_palm", lg, Vector3(1.75, 0, -0.3))
	prop("floor_lamp", lg, Vector3(-1.55, 0, -0.35))
	prop("foosball", hall, Vector3(4.6, 0, 18.0), PI * 0.5)
	prop("fridge", hall, Vector3(-6.45, 0, 28.0), PI * 0.5)
	prop("plant_tall", hall, Vector3(-6.5, 0, 20.6))
	# the far wall: a clock and a painting either side of the race board
	prop("clock", hall, Vector3(5.6, 3.9, -38.8))
	prop("art_river", hall, Vector3(6.0, 1.6, -38.8))
	prop("plant_palm", hall, Vector3(-4.6, 0, -37.9))
	prop("plant_palm", hall, Vector3(4.6, 0, -37.9))
	# --- the way out to the shop, over the hall's doors at the near end
	_sign(hall, "LO-FI CUSTOMS  ›", Vector3(0, 4.3, 38.9), 96, Color(0.4, 0.9, 1.0)).rotation.y = PI
	_box(hall, Vector3(5.0, 0.05, 0.06), Vector3(0, 3.7, 39.0), "glow")
	_station("to_customs", "hall", _hw(0, 37.6), _hdir(0, 1), _hw(0, 38.9, 2.0), 2.4, "customs", "Lo-Fi Customs")
	refresh_boards()


## Fill the live screens: the race board, the goals board and the dealer's monitor.
func refresh_boards() -> void:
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
		var ev := UI.label("Tap the board to pick an event", 26, UI.GOLD, UI.body(600))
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
	stations.append({"id": id, "space": sp, "stand": stand, "face": face, "pick": pick, "pick_r": pick_r, "action": action, "label": label})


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
	_sign(_customs, "TUNING  ·  UPGRADES  ·  PAINT", Vector3(-4.2, 3.25, -6.3), 58, Color(1.0, 0.85, 0.45))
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
	_station("to_hall", "customs", _cw(0, 6.9), Vector3(0, 0, 1), _cw(0, 7.9, 2.0), 3.0, "hall", "Garage")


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
	nm.agent_radius = 0.35
	nm.agent_height = 1.7
	nm.agent_max_climb = 0.25
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	var obstacles: Array = []   # [x, z, half x, half z, yaw] in the place's own frame
	var rect: Rect2
	if sp == "hall":
		rect = Rect2(-7.3, -37.6, 14.6, 76.2)
		menu._hall_pivot.add_child(region)
		region.position.y = _hall_floor
		obstacles = [[-5.4, -13.0, 1.1, 1.3, 0.0], [5.6, -13.0, 1.0, 1.8, 0.0], [-6.1, 24.0, 0.9, 1.3, 0.0], [-6.4, -38.3, 1.4, 0.4, 0.0],
			[5.4, 24.0, 1.6, 2.6, 0.0], [4.6, 18.0, 0.7, 0.95, 0.0], [-6.45, 28.0, 0.45, 0.55, 0.0], [-6.5, 20.6, 0.35, 0.35, 0.0], [4.6, -37.9, 0.4, 0.4, 0.0], [-4.6, -37.9, 0.4, 0.4, 0.0], [0.0, -38.1, 4.3, 0.3, 0.0]]
		_bounds[sp] = [region, Rect2(-15.6, -38.8, 31.2, 77.6), 5.6]
	else:
		rect = Rect2(-9.8, -6.3, 19.6, 13.8)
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
		src.add_projected_obstruction(PackedVector3Array([c + Vector3(-hx, 0, -hz), c + Vector3(hx, 0, -hz), c + Vector3(hx, 0, hz), c + Vector3(-hx, 0, hz)]), -1.0, 4.0, false)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	region.navigation_mesh = nm
	_regions[sp] = region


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
	_clip = ""
	_play("idle")


func _play(clip: String, speed := 1.0) -> void:
	if _anim == null:
		return
	if clip != _clip:
		_clip = clip
		_anim.play(clip, 0.22)
	_anim.speed_scale = speed


## Put the player at a place's entrance (or a given spot), facing into it.
func spawn(sp: String, at := Vector3.INF, face := Vector3.ZERO) -> void:
	space = sp
	_path = PackedVector3Array()
	_target = ""
	if at == Vector3.INF:
		if sp == "hall":
			at = _hw(0, 34.5)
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
	if on:
		cam.make_current()
		_place_cam(1.0)
		refresh_boards()
	else:
		_press.clear()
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
	_hint = UI.label("Tap to walk  ·  Drag to look around", 16, Color(UI.TEXT, 0.8), UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -64
	_hint.offset_bottom = -30
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hint)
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
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		idx = 0
		pos = event.position
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventScreenDrag:
		idx = event.index
		pos = event.position
		motion = event.relative
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		idx = 0
		pos = event.position
		motion = event.relative
	else:
		return false
	if pressed:
		_press[idx] = [pos, Time.get_ticks_msec(), false]
		return true
	if released:
		var pr = _press.get(idx)
		_press.erase(idx)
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
		elif _press.size() == 2:
			_dist = clampf(_dist - motion.y * 0.01, 2.6, 7.0)
		return true
	return false


## A tap on the screen: a station, a car, or a spot on the floor.
func tap(pos: Vector2) -> void:
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var best := {}
	var best_t := INF
	for s in _all_stations():
		if s.space != space:
			continue
		var t := _ray_sphere(from, dir, s.pick, s.pick_r)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = s
	var fy := floor_y(space)
	var floor_t := INF
	if absf(dir.y) > 0.0001:
		floor_t = (fy - from.y) / dir.y
		if floor_t < 0.0:
			floor_t = INF
	if not best.is_empty() and best_t < floor_t + 1.5:
		_go_station(best)
		return
	if floor_t < INF:
		var p := from + dir * floor_t
		walk_to(p, "")
		_show_marker(p)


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
			out.append({"id": "car_" + str(id), "space": "hall", "stand": _hw(side * 6.4, local.z), "face": _hdir(side, 0), "pick": c + Vector3(0, 0.7, 0), "pick_r": 2.2, "action": "car:" + str(id), "label": game.base(str(id)).name})
		# the car on the plinth
		var cur: String = game.current()
		if cur != "":
			var to_p := (player.global_position - Vector3(0, player.global_position.y, 0))
			to_p.y = 0.0
			var near := to_p.normalized() * 6.2 if to_p.length() > 0.1 else _hdir(0, 1) * 6.2
			out.append({"id": "plinth", "space": "hall", "stand": Vector3(near.x, _hall_floor, near.z), "face": -to_p.normalized(), "pick": Vector3(0, 0.7, 0), "pick_r": 2.8, "action": "car:" + cur, "label": game.base(cur).name})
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
	if not active:
		return
	var moving := false
	if _path.size() >= 2 and _pi < _path.size():
		var pos := player.global_position
		var nxt: Vector3 = _path[_pi]
		nxt.y = pos.y
		var to := nxt - pos
		var left := 0.0
		for k in range(_pi, _path.size() - 1):
			left += (_path[k] as Vector3).distance_to(_path[k + 1])
		left += to.length()
		var want := RUN if left > 7.0 else WALK
		_speed = move_toward(_speed, want, delta * 6.0)
		if to.length() < 0.12:
			_pi += 1
			if _pi >= _path.size():
				_path = PackedVector3Array()
				_arrive()
		else:
			var step := minf(_speed * delta, to.length())
			player.global_position = pos + to.normalized() * step
			var h := atan2(to.x, to.z)
			_heading = lerp_angle(_heading, h, minf(1.0, delta * 10.0))
			moving = true
	if not moving:
		_speed = move_toward(_speed, 0.0, delta * 8.0)
		if _face_dir != Vector3.ZERO and _target == "":
			_heading = lerp_angle(_heading, atan2(_face_dir.x, _face_dir.z), minf(1.0, delta * 8.0))
	player.global_position.y = floor_y(space)
	player.rotation.y = _heading
	if _speed > 2.6:
		_play("running", _speed / Characters.RUN_SPEED)
	elif _speed > 0.2:
		_play("walking", _speed / Characters.WALK_SPEED)
	else:
		_play("idle")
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


func _arrive() -> void:
	var action := _target
	_target = ""
	_bubble_text("")
	if action == "":
		return
	# turn to it, then use it
	var f := _face_dir
	var tw := create_tween()
	tw.tween_method(func(k: float):
		_heading = lerp_angle(_heading, atan2(f.x, f.z), k), 0.0, 1.0, 0.25)
	tw.tween_callback(func(): _use(action))


func _use(action: String) -> void:
	_play("idle")
	match action:
		"customs":
			_travel("customs")
		"hall":
			_travel("hall")
		_:
			use_station.emit(action)


## Through the doors: the roll-up doors lift, a fade, and the other place.
func _travel(to: String) -> void:
	_busy = true
	if to == "hall" and _customs_anim and _customs_anim.has_animation("Door_Open"):
		_customs_anim.play("Door_Open")
	var tw := create_tween()
	tw.tween_interval(0.35 if to == "hall" else 0.0)
	tw.tween_property(_fade, "color:a", 1.0, 0.35)
	tw.tween_callback(func():
		if to == "customs" and _customs_anim and _customs_anim.has_animation("Door_Close"):
			_customs_anim.play("Door_Close")
			_customs_anim.seek(_customs_anim.current_animation_length, true)
		spawn(to)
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
	if delta >= 1.0:
		cam.global_position = want
	else:
		cam.global_position = cam.global_position.lerp(want, minf(1.0, delta * 9.0))
	cam.look_at(tgt, Vector3.UP)


# ------------------------------------------------------------------ character preview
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
