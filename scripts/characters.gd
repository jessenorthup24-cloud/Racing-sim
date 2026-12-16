extends RefCounted
## The player's character (build 145, Jesse: "At the start of the game we want the player to select
## a character"). 34 low-poly people from his BlendPoly Ultimate Characters pack, all on one
## 49-bone skeleton, animated by his two locomotion packs on that same rig: the women walk, run
## and stand with the female set, the men with the male set. No retargeting: the tracks name the
## bones directly.
##
## The packs move the hips forward through the walk and run (root motion). The hub moves the
## character itself, so the hips' forward and sideways travel is taken out of each clip once when
## it loads and kept only up and down: the feet stay under the body and the clips loop in place.
## The pack's material asks for vertex colour as albedo, and the vertex colours are black: that
## is turned off so the palette texture shows.

const Toon = preload("res://scripts/toon.gd")
const DIR := "res://assets/characters/models/"
const ANIM_DIR := "res://assets/characters/anims/"
const CLIPS := ["idle", "walking", "running"]
## walk and run speeds the clips were made at (m/s, from their hips' travel per loop)
const WALK_SPEED := 1.54
const RUN_SPEED := 4.04

## [file id, name on screen, "m" or "f"]
const LIST := [
	["SM_Character_Male_Hoodie", "Street", "m"],
	["SM_Character_Male_Casual1", "Weekend", "m"],
	["SM_Character_Male_Casual2", "Easygoing", "m"],
	["SM_Character_Male_Jacket", "Jacket", "m"],
	["SM_Character_Male_T_shirt", "Tee", "m"],
	["SM_Character_Male_Beach", "Beach", "m"],
	["SM_Character_Man_Fitness", "Athlete", "m"],
	["SM_Character_BusinessMan_Shirt", "Manager", "m"],
	["SM_Character_BusinessMan_Suit", "Executive", "m"],
	["SM_Character_Male_Engineer", "Engineer", "m"],
	["SM_Character_Male_Constructor", "Builder", "m"],
	["SM_Character_FactoryMan", "Mechanic", "m"],
	["SM_Character_Male_Doctor", "Doctor", "m"],
	["SM_Character_Male_FireMan", "Firefighter", "m"],
	["SM_Character_Male_Police", "Officer", "m"],
	["SM_Character_Male_Teacher", "Teacher", "m"],
	["SM_Character_Male_Greengrocer", "Grocer", "m"],
	["SM_Character_Male_Waiter1", "Waiter", "m"],
	["SM_Character_Male_Waiter2", "Bartender", "m"],
	["SM_Character_Male_Prisoner", "Jailbird", "m"],
	["SM_Character_Woman_Casual1", "Weekend", "f"],
	["SM_Character_Women_Casual2", "Easygoing", "f"],
	["SM_Character_Woman_Casual3", "Street", "f"],
	["SM_Character_Women_Coat", "Coat", "f"],
	["SM_Character_Women_Beach", "Beach", "f"],
	["SM_Character_Women_Fitness", "Athlete", "f"],
	["SM_Character_BusinessWoman", "Executive", "f"],
	["SM_Character_Women_Doctor", "Doctor", "f"],
	["SM_Character_Women_Police", "Officer", "f"],
	["SM_Character_Women_Teacher", "Teacher", "f"],
	["SM_Character_Women_Greengrocer", "Grocer", "f"],
	["SM_Character_Woman_Waiter1", "Waitress", "f"],
	["SM_Character_Woman_Waiter2", "Barista", "f"],
	["SM_Character_Women_Prisoner", "Jailbird", "f"],
]

static var _libs := {}   # "m" / "f" -> AnimationLibrary


static func ids() -> Array:
	return LIST.map(func(c): return c[0])


static func info(id: String) -> Array:
	for c in LIST:
		if c[0] == id:
			return c
	return []


static func display_name(id: String) -> String:
	var c := info(id)
	return str(c[1]) if not c.is_empty() else ""


static func gender(id: String) -> String:
	var c := info(id)
	return str(c[2]) if not c.is_empty() else "m"


## The clips for a gender, with the hips held in place. Made once.
static func library(g: String) -> AnimationLibrary:
	if _libs.has(g):
		return _libs[g]
	var lib := AnimationLibrary.new()
	for clip in CLIPS:
		var path: String = ANIM_DIR + ("female/" if g == "f" else "male/") + str(clip) + ".fbx"
		if not ResourceLoader.exists(path):
			continue
		var sc: Node = load(path).instantiate()
		var aps := sc.find_children("*", "AnimationPlayer", true, false)
		if aps.is_empty():
			sc.free()
			continue
		var ap: AnimationPlayer = aps[0]
		var an: Animation = ap.get_animation(ap.get_animation_list()[0]).duplicate(true)
		sc.free()
		var hip := an.find_track(NodePath("Skeleton3D:Hips"), Animation.TYPE_POSITION_3D)
		if hip >= 0 and an.track_get_key_count(hip) > 0:
			var p0: Vector3 = an.track_get_key_value(hip, 0)
			for k in an.track_get_key_count(hip):
				var p: Vector3 = an.track_get_key_value(hip, k)
				an.track_set_key_value(hip, k, Vector3(p0.x, p.y, p0.z))
		an.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(clip, an)
	_libs[g] = lib
	return lib


## A character ready to stand in the world: the model, its palette material fixed, and an
## AnimationPlayer named "Anim" with the idle, walk and run clips, playing idle. Faces +z.
static func make(id: String) -> Node3D:
	var c := info(id)
	if c.is_empty():
		id = LIST[0][0]
		c = LIST[0]
	var root := Node3D.new()
	root.name = "Character"
	var model: Node3D = load(DIR + id + ".fbx").instantiate()
	root.add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for i in m.mesh.get_surface_count():
			var sm = m.mesh.surface_get_material(i)
			if sm is StandardMaterial3D:
				var d: StandardMaterial3D = sm.duplicate()
				d.vertex_color_use_as_albedo = false
				d.albedo_color = Color(1, 1, 1)
				d.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				d.roughness = 0.85
				d.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				d.rim_enabled = true
				d.rim = 0.3
				d.rim_tint = 0.5
				Toon.std(d)
				m.set_surface_override_material(i, d)
	var ap := AnimationPlayer.new()
	ap.name = "Anim"
	model.add_child(ap)
	ap.add_animation_library("", library(str(c[2])))
	if ap.has_animation("idle"):
		ap.play("idle")
	return root


## The character's AnimationPlayer.
static func anim(ch: Node) -> AnimationPlayer:
	var n := ch.find_child("Anim", true, false)
	return n as AnimationPlayer
