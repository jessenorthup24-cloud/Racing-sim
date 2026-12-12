extends Node
## Rear view mirror (update 83, Jesse: "we need a rear view mirror button"). A mirror button in the
## top bar (or D-pad down on a controller, M on a keyboard) shows a small mirror strip at the top of
## the screen with what's behind you, and hides it again. It remembers the choice.
##
## Frame rate comes first, so the mirror is cheap: a small picture, drawn 10 times a second, only
## while it's on screen, no anti-aliasing, a short view distance and no lamp shadows.

const UI = preload("res://scripts/ui.gd")
const SIZE := Vector2i(352, 96)     # pixels drawn
const SHOW := Vector2(400, 109)     # size on a 1280 x 720 screen

var race
var car
var vp: SubViewport
var cam: Camera3D
var frame: Control
var on := false
var _tick := 0
var frames := 0                     # test stat: pictures drawn


func setup(r, hud_root: Control) -> void:
	race = r
	car = r.player
	vp = SubViewport.new()
	vp.size = SIZE
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = 4.0
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.near = 0.3
	cam.far = 170.0
	cam.cull_mask = 1 | 2           # the road, cars and scenery; the underglow pools are on 2 too
	vp.add_child(cam)
	cam.current = true

	frame = Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UI.sb(Color(0.02, 0.02, 0.03, 0.9), Color(1, 1, 1, 0.22), 14))
	frame.set_anchors_preset(Control.PRESET_CENTER_TOP)
	frame.size = SHOW + Vector2(8, 8)
	frame.position = Vector2(-frame.size.x * 0.5, 8)
	var tr := TextureRect.new()
	tr.texture = vp.get_texture()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.flip_h = true                # a mirror shows things the other way round
	tr.position = Vector2(4, 4)
	tr.size = SHOW
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tr)
	frame.clip_contents = true
	hud_root.add_child(frame)
	set_on((r.game != null and r.game.setting("mirror") == true) or OS.get_environment("APEX_MIRROR") != "")


func toggle() -> void:
	set_on(not on)
	if race.game:
		race.game.set_setting("mirror", on)


func set_on(v: bool) -> void:
	on = v
	frame.visible = on
	if not on:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(_delta: float) -> void:
	if not on or not is_instance_valid(car) or not frame.is_visible_in_tree():
		return
	if race.get("replay") and race.replay and race.replay.active:
		return
	# just above the boot, looking back
	var d: Dictionary = car.spec.dims
	var t: Transform3D = car.global_transform
	var back := t.basis.z.normalized()
	var at: Vector3 = t * Vector3(0, float(d.height) * 0.92, -float(d.rear) + 0.15)
	cam.global_position = at
	cam.look_at(at + back * 10.0 - Vector3.UP * 0.6, Vector3.UP)
	_tick += 1
	if _tick % 3 == 0:              # 10 pictures a second at 30 fps
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		frames += 1
