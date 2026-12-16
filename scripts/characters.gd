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
## Every clip of Jesse's two locomotion packs (build 146: "use all animations we can and animation
## blending for a natural weighty movement"). Loops: idle, walk, run, the walking and running
## strafes. Once: the jump and the turns on the spot (men 90 and 180 degrees, women 90; the
## women's "turn (2)" files carry no hip turn and are left out).
const LOOPS := ["idle", "walking", "running", "left_strafe", "right_strafe", "left_strafe_walk", "right_strafe_walk"]
const ONCE := ["jump", "left_turn", "right_turn", "left_turn_90", "right_turn_90"]
## the speeds each gender's clips were made at (m/s, from the hips' travel per loop), measured
const SPEEDS := {
	"m": {"walk": 1.54, "run": 4.04, "strafe_walk": 1.6, "strafe": 4.08},
	"f": {"walk": 1.55, "run": 3.48, "strafe_walk": 1.8, "strafe": 3.34},
}
## the turns: clip -> degrees (left +), as measured from the hips; the men's plain turn is a half turn
const TURNS := {
	"m": {"left_turn_90": 90.0, "right_turn_90": -90.0, "left_turn": 180.0, "right_turn": -180.0},
	"f": {"left_turn": 90.0, "right_turn": -90.0},
}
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


## The clips for a gender, with the hips held in place. Made once. A turn on the spot also
## has its turn taken out of the hips and kept as a curve (meta "yaw": [times, radians]): the hub
## turns the whole character along that curve, so the feet step round where they stand and the
## body ends facing the new way with no snap back.
static func library(g: String) -> AnimationLibrary:
	if _libs.has(g):
		return _libs[g]
	var lib := AnimationLibrary.new()
	var turns: Dictionary = TURNS.get(g, {})
	for clip in LOOPS + ONCE:
		if clip.contains("turn") and not turns.has(clip):
			continue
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
		if turns.has(clip):
			var rt := an.find_track(NodePath("Skeleton3D:Hips"), Animation.TYPE_ROTATION_3D)
			if rt >= 0 and an.track_get_key_count(rt) > 1:
				var times := PackedFloat32Array()
				var yaws := PackedFloat32Array()
				var q0: Quaternion = an.track_get_key_value(rt, 0)
				var y0 := 2.0 * atan2(q0.y, q0.w)
				var prev := 0.0
				for k in an.track_get_key_count(rt):
					var q: Quaternion = an.track_get_key_value(rt, k)
					var y := prev + wrapf(2.0 * atan2(q.y, q.w) - y0 - prev, -PI, PI)   # unwrapped
					prev = y
					times.append(an.track_get_key_time(rt, k))
					yaws.append(y)
					an.track_set_key_value(rt, k, Quaternion(Vector3.UP, -y) * q)
				# scale to the clean 90 / 180 the clip is meant to turn
				var want := deg_to_rad(float(turns[clip]))
				var got := yaws[yaws.size() - 1]
				if absf(got) > 0.1:
					for k in yaws.size():
						yaws[k] *= want / got
				an.set_meta("yaw", [times, yaws])
		an.loop_mode = Animation.LOOP_LINEAR if clip in LOOPS else Animation.LOOP_NONE
		lib.add_animation(clip, an)
	_libs[g] = lib
	return lib


## The turn a clip has made by time t (radians, left +).
static func turn_yaw(an: Animation, t: float) -> float:
	if an == null or not an.has_meta("yaw"):
		return 0.0
	var c: Array = an.get_meta("yaw")
	var times: PackedFloat32Array = c[0]
	var yaws: PackedFloat32Array = c[1]
	if t <= times[0]:
		return yaws[0]
	for k in range(1, times.size()):
		if t <= times[k]:
			var f := (t - times[k - 1]) / maxf(times[k] - times[k - 1], 0.0001)
			return lerpf(yaws[k - 1], yaws[k], f)
	return yaws[yaws.size() - 1]


## The blend tree that moves a character (build 146):
##   loco    idle -> walk -> run, by ground speed (synced cycles), a time scale above the run speed
##   strafe  running and walking sidesteps either way, by sideways speed (left +)
##   side    loco and strafe mixed by how much of the motion is sideways
##   turn    a turn on the spot fired over the top (which one by "turnsel")
##   jump    the jump fired over everything
static func _tree(g: String) -> AnimationNodeBlendTree:
	var sp: Dictionary = SPEEDS[g]
	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace1D.new()
	loco.sync = true
	loco.min_space = 0.0
	loco.max_space = float(sp.run)
	for pt in [["idle", 0.0], ["walking", float(sp.walk)], ["running", float(sp.run)]]:
		var an := AnimationNodeAnimation.new()
		an.animation = pt[0]
		loco.add_blend_point(an, pt[1])
	bt.add_node("loco", loco, Vector2(0, 0))
	var ts := AnimationNodeTimeScale.new()
	bt.add_node("ts", ts, Vector2(200, 0))
	bt.connect_node("ts", 0, "loco")
	var st := AnimationNodeBlendSpace1D.new()
	st.sync = true
	st.min_space = -float(sp.strafe)
	st.max_space = float(sp.strafe)
	for pt in [["right_strafe", -float(sp.strafe)], ["right_strafe_walk", -float(sp.strafe_walk)], ["idle", 0.0], ["left_strafe_walk", float(sp.strafe_walk)], ["left_strafe", float(sp.strafe)]]:
		var an := AnimationNodeAnimation.new()
		an.animation = pt[0]
		st.add_blend_point(an, pt[1])
	bt.add_node("strafe", st, Vector2(0, 200))
	var side := AnimationNodeBlend2.new()
	bt.add_node("side", side, Vector2(400, 100))
	bt.connect_node("side", 0, "ts")
	bt.connect_node("side", 1, "strafe")
	var sel := AnimationNodeTransition.new()
	sel.xfade_time = 0.0
	var turns: Array = TURNS[g].keys()
	sel.input_count = turns.size()
	for i in turns.size():
		sel.set_input_name(i, turns[i])
		var an := AnimationNodeAnimation.new()
		an.animation = turns[i]
		bt.add_node("t_" + turns[i], an, Vector2(400, 300 + i * 80))
	bt.add_node("turnsel", sel, Vector2(600, 300))
	for i in turns.size():
		bt.connect_node("turnsel", i, "t_" + turns[i])
	var tts := AnimationNodeTimeScale.new()
	bt.add_node("turnspeed", tts, Vector2(750, 300))
	bt.connect_node("turnspeed", 0, "turnsel")
	var turn := AnimationNodeOneShot.new()
	turn.fadein_time = 0.12
	turn.fadeout_time = 0.22
	bt.add_node("turn", turn, Vector2(900, 100))
	bt.connect_node("turn", 0, "side")
	bt.connect_node("turn", 1, "turnspeed")
	var ja := AnimationNodeAnimation.new()
	ja.animation = "jump"
	bt.add_node("jump_clip", ja, Vector2(900, 300))
	var jump := AnimationNodeOneShot.new()
	jump.fadein_time = 0.15
	jump.fadeout_time = 0.3
	bt.add_node("jump", jump, Vector2(1100, 100))
	bt.connect_node("jump", 0, "turn")
	bt.connect_node("jump", 1, "jump_clip")
	bt.connect_node("output", 0, "jump")
	return bt


## A character ready to stand in the world: the model, its palette material fixed, and an
## AnimationTree named "Anim" blending every clip (see _tree). Faces +z.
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
	var tree := AnimationTree.new()
	tree.name = "Anim"
	model.add_child(tree)   # root_node ".." is the model, where the Skeleton3D lives
	tree.add_animation_library("", library(str(c[2])))
	tree.tree_root = _tree(str(c[2]))
	tree.set_meta("g", str(c[2]))
	tree.active = true
	return root


## The character's AnimationTree (see _tree for its parameters).
static func anim(ch: Node) -> AnimationTree:
	return ch.find_child("Anim", true, false) as AnimationTree
