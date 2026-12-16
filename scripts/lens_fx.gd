extends CanvasLayer
## Lens (build 144, Jesse: "do another graphics polish pass"): what the camera adds on top of the
## 3D, drawn under the HUD.
##
## Sun flare (day and dusk, not in fog or rain, Medium and High): when the sun is in shot, a warm
## glow sits on it with a thin horizontal streak, and a chain of faint coloured ghosts runs from
## it through the middle of the screen, the way light bounces between real lens elements. One ray
## toward the sun every few frames tells whether a building, a tree or a car is in the way; the
## flare fades in and out rather than popping. Looking right into it washes the frame a touch.
##
## Vignette (Medium and High): the corners fall off gently, a little more at night, to pull the
## eye to the car. One full-screen quad from a 64 px texture.
##
## All of it is a handful of textured quads with additive blending: no extra render pass.

var sun: DirectionalLight3D
var flare_on := false
var vis := 0.0
var _occluded := false
var _tick := 0
var _draw: Control
var _wash: ColorRect
var _glow_tex: Texture2D
var _ring_tex: Texture2D
var _sun_pos := Vector2.ZERO
var _tint := Color(1.0, 0.9, 0.75)
var _shot_path := OS.get_environment("APEX_LENS_SHOT")

const GHOSTS := [
	# [distance along sun -> centre (1 = the centre, beyond mirrors past it), size px, colour, kind 0 glow 1 ring]
	[0.42, 70.0, Color(1.0, 0.75, 0.4, 0.16), 0],
	[0.7, 26.0, Color(0.6, 1.0, 0.7, 0.2), 0],
	[1.18, 120.0, Color(0.45, 0.65, 1.0, 0.12), 1],
	[1.42, 40.0, Color(1.0, 0.55, 0.3, 0.16), 0],
	[1.75, 190.0, Color(0.75, 0.5, 1.0, 0.08), 1],
	[2.1, 60.0, Color(0.5, 0.9, 1.0, 0.1), 0],
]


static func _radial(stops: PackedFloat32Array, alphas: PackedFloat32Array, size := 128) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = stops
	var cols := PackedColorArray()
	for a in alphas:
		cols.append(Color(1, 1, 1, a))
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = size
	t.height = size
	return t


## `sun` null: vignette only. `night` deepens the vignette.
func setup(sun_light: DirectionalLight3D, with_flare: bool, night: bool, quality: int) -> void:
	layer = 0
	sun = sun_light
	flare_on = with_flare and sun != null and quality >= 1
	if quality >= 1:
		var vg := TextureRect.new()
		vg.texture = _radial(PackedFloat32Array([0.0, 0.55, 1.0]), PackedFloat32Array([0.0, 0.0, 1.0]), 64)
		vg.set_anchors_preset(Control.PRESET_FULL_RECT)
		vg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		vg.stretch_mode = TextureRect.STRETCH_SCALE
		vg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# the gradient reaches its edge at the middle of each side; the corners, past it, get the
		# full shade
		vg.modulate = Color(0, 0, 0, 0.42 if night else 0.3)
		vg.self_modulate = Color(1, 1, 1)
		add_child(vg)
	if not flare_on:
		return
	_glow_tex = _radial(PackedFloat32Array([0.0, 0.12, 0.4, 1.0]), PackedFloat32Array([1.0, 0.6, 0.12, 0.0]))
	_ring_tex = _radial(PackedFloat32Array([0.0, 0.7, 0.86, 1.0]), PackedFloat32Array([0.0, 0.05, 0.5, 0.0]))
	_tint = sun.light_color.lerp(Color(1, 1, 1), 0.3)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_wash = ColorRect.new()
	_wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wash.color = Color(_tint, 0.0)
	_wash.material = add
	_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wash)
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.material = add
	_draw.draw.connect(_paint)
	add_child(_draw)


func _process(delta: float) -> void:
	if not flare_on or _draw == null:
		return
	var cam := get_viewport().get_camera_3d()
	var want := 0.0
	if cam and is_instance_valid(sun) and sun.visible:
		var to_sun := sun.global_transform.basis.z.normalized()
		var far := cam.global_position + to_sun * 2000.0
		if to_sun.y > -0.02 and not cam.is_position_behind(far):
			var sp := cam.unproject_position(far)
			var vs := get_viewport().get_visible_rect().size
			var inside := Rect2(Vector2(-80, -80), vs + Vector2(160, 160)).has_point(sp)
			if inside:
				_sun_pos = sp
				# is anything in the way? one ray, every fourth frame
				_tick += 1
				if _tick % 4 == 0:
					var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + to_sun * 600.0)
					q.collision_mask = 0xFFFFFFFF
					_occluded = not cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
				var edge := clampf(minf(minf(sp.x, vs.x - sp.x), minf(sp.y, vs.y - sp.y)) / 140.0 + 0.6, 0.0, 1.0)
				want = 0.0 if _occluded else edge
	vis = move_toward(vis, want, delta * (3.0 if want > vis else 4.5))
	var vs2 := get_viewport().get_visible_rect().size
	var centred := 1.0 - clampf((_sun_pos - vs2 * 0.5).length() / (vs2.length() * 0.5), 0.0, 1.0)
	_wash.color = Color(_tint, vis * centred * centred * 0.12)
	_draw.queue_redraw()
	# test hook: APEX_LENS_SHOT=<path> saves the first frame with the flare fully in, then quits
	if vis > 0.9 and _shot_path != "":
		var path := _shot_path
		_shot_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		print("LENS shot ", path)
		get_tree().quit()


func _paint() -> void:
	if vis <= 0.005:
		return
	var vs := _draw.size
	var c := vs * 0.5
	var s := _sun_pos
	# glow on the sun, and a long thin horizontal streak through it
	var g := 360.0
	_draw.draw_texture_rect(_glow_tex, Rect2(s - Vector2(g, g) * 0.5, Vector2(g, g)), false, Color(_tint, 0.7 * vis))
	_draw.draw_texture_rect(_glow_tex, Rect2(s - Vector2(90, 90) * 0.5, Vector2(90, 90)), false, Color(1, 1, 1, 0.7 * vis))
	_draw.draw_texture_rect(_glow_tex, Rect2(s - Vector2(vs.x * 0.9, 16.0) * 0.5, Vector2(vs.x * 0.9, 16.0)), false, Color(_tint.lerp(Color(0.7, 0.85, 1.0), 0.4), 0.32 * vis))
	# ghosts along the line from the sun through the middle
	for gh in GHOSTS:
		var p: Vector2 = s + (c - s) * float(gh[0])
		var sz: float = gh[1]
		var col: Color = gh[2]
		col.a *= vis * 1.4
		_draw.draw_texture_rect(_ring_tex if int(gh[3]) == 1 else _glow_tex, Rect2(p - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, col)
