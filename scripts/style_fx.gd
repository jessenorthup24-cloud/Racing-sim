extends RefCounted
## The toon look's race effects (build 14): speed lines at the screen edges, taillight trails
## after dark, chunky cel-shaded tyre smoke and bright cartoon sparks with a flash on impact.

const SPEED_LINES := """
shader_type canvas_item;
uniform float amount = 0.0;
float h1(float x) { return fract(sin(x * 91.3458) * 47453.5453); }
void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = (SCREEN_UV - vec2(0.5, 0.46)) * vec2(aspect, 1.0);
	float r = length(p);
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;
	float rays = 110.0;
	float id = floor(a * rays);
	float f = fract(a * rays);
	// each ray flickers on and off a dozen times a second
	float tick = floor(TIME * 13.0);
	float h = h1(id * 1.37 + tick * 7.91);
	float on = step(1.0 - amount * 0.5, h);
	float thick = 0.12 + 0.25 * h1(id + tick);
	float lw = 1.0 - smoothstep(thick * 0.5, thick * 0.5 + 0.12, abs(f - 0.5));
	float start = mix(0.78, 0.5, amount) + h1(id * 3.1 + tick) * 0.18;
	float radial = smoothstep(start, start + 0.18, r);
	COLOR = vec4(1.0, 1.0, 1.0, on * lw * radial * amount * 0.42);
}
"""

const TRAIL := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
void fragment() {
	ALBEDO = COLOR.rgb * COLOR.a * 2.0;
}
"""


## A full-screen layer under the HUD; returns its material, whose "amount" the race sets.
static func make_speed_lines(parent: Node) -> ShaderMaterial:
	var layer := CanvasLayer.new()
	layer.layer = -1
	parent.add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SPEED_LINES
	rect.material = m
	layer.add_child(rect)
	rect.visible = false
	m.set_meta("rect", rect)
	return m


## speed in m/s: the lines start near 140 km/h and are full by about 260 km/h.
static func update_speed_lines(m: ShaderMaterial, speed: float, show: bool) -> void:
	var amt := clampf((speed - 39.0) / 33.0, 0.0, 1.0) if show else 0.0
	var rect: ColorRect = m.get_meta("rect")
	rect.visible = amt > 0.01
	m.set_shader_parameter("amount", amt)


# ------------------------------------------------------------------ toon smoke and sparks
static var _puff_tex: Texture2D
static var _star_tex: Texture2D


## A cartoon smoke puff: a flat disc, lit from the top left with a shade crescent and a soft
## ink edge.
static func puff_texture() -> Texture2D:
	if _puff_tex == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var p := Vector2(x + 0.5, y + 0.5) / n * 2.0 - Vector2.ONE
				var r := p.length()
				var a := clampf((0.96 - r) * n * 0.5, 0.0, 1.0)
				# shade: the disc offset toward the light, what is left over is in shade
				var lit := 1.0 if (p - Vector2(-0.22, -0.26)).length() < 0.78 else 0.0
				var c := lerpf(0.66, 1.0, lit)
				var edge := clampf((r - 0.84) * 8.0, 0.0, 1.0)
				c = lerpf(c, 0.38, edge)
				img.set_pixel(x, y, Color(c, c, c, a))
		img.generate_mipmaps()
		_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex


## A four-point star for the flash where cars hit.
static func star_texture() -> Texture2D:
	if _star_tex == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var p := (Vector2(x + 0.5, y + 0.5) / n * 2.0 - Vector2.ONE).abs()
				var d := pow(p.x, 0.5) + pow(p.y, 0.5)
				var a := clampf((1.0 - d) * 6.0, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		img.generate_mipmaps()
		_star_tex = ImageTexture.create_from_image(img)
	return _star_tex


## Turn a car's tyre smoke into toon puffs: solid, shaded discs that swell and then shrink away.
static func toon_smoke(p: GPUParticles3D) -> void:
	var pm: ParticleProcessMaterial = p.process_material
	pm.scale_min = 0.9
	pm.scale_max = 1.8
	var cv := Curve.new()
	cv.add_point(Vector2(0.0, 0.35))
	cv.add_point(Vector2(0.35, 1.0))
	cv.add_point(Vector2(1.0, 0.0))
	var ct := CurveTexture.new()
	ct.curve = cv
	pm.scale_curve = ct
	var g := Gradient.new()
	g.set_color(0, Color(0.95, 0.95, 0.97, 0.95))
	g.set_color(1, Color(0.9, 0.9, 0.93, 0.0))
	g.add_point(0.75, Color(0.93, 0.93, 0.95, 0.9))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var q: QuadMesh = p.draw_pass_1
	var m: StandardMaterial3D = q.material
	m.albedo_texture = puff_texture()
	m.alpha_scissor_threshold = 0.5
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	p.amount = 32


## Brighter, thicker sparks that stay solid until they burn out, and a star flash on impact.
static func toon_sparks(c, sp: GPUParticles3D) -> void:
	var pm: ParticleProcessMaterial = sp.process_material
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 0.85, 1.0))
	g.set_color(1, Color(1.0, 0.35, 0.05, 1.0))
	g.add_point(0.45, Color(1.0, 0.85, 0.2, 1.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var cv := Curve.new()
	cv.add_point(Vector2(0.0, 1.0))
	cv.add_point(Vector2(0.7, 0.8))
	cv.add_point(Vector2(1.0, 0.0))
	var ct := CurveTexture.new()
	ct.curve = cv
	pm.scale_curve = ct
	pm.initial_velocity_max = 11.0
	var q: QuadMesh = sp.draw_pass_1
	q.size = Vector2(0.06, 0.32)
	var m: StandardMaterial3D = q.material
	m.albedo_color = Color(4.0, 3.0, 1.4)
	# the flash
	var fl := GPUParticles3D.new()
	fl.amount = 2
	fl.lifetime = 0.16
	fl.one_shot = true
	fl.explosiveness = 1.0
	fl.emitting = false
	fl.local_coords = false
	var fm := ParticleProcessMaterial.new()
	fm.gravity = Vector3.ZERO
	fm.initial_velocity_min = 0.0
	fm.initial_velocity_max = 0.0
	fm.angle_min = -45.0
	fm.angle_max = 45.0
	fm.scale_min = 0.8
	fm.scale_max = 1.3
	var fcv := Curve.new()
	fcv.add_point(Vector2(0.0, 0.4))
	fcv.add_point(Vector2(0.3, 1.0))
	fcv.add_point(Vector2(1.0, 0.0))
	var fct := CurveTexture.new()
	fct.curve = fcv
	fm.scale_curve = fct
	fl.process_material = fm
	var fq := QuadMesh.new()
	fq.size = Vector2(1.4, 1.4)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.albedo_texture = star_texture()
	fmat.albedo_color = Color(3.0, 2.6, 1.6)
	fq.material = fmat
	fl.draw_pass_1 = fq
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fl.top_level = true
	c.add_child(fl)
	c.set_meta("flash", fl)


static func flash(c, at: Vector3) -> void:
	if not c.has_meta("flash"):
		return
	var fl: GPUParticles3D = c.get_meta("flash")
	fl.global_position = at
	fl.restart()


# ------------------------------------------------------------------ taillight trails
## Red streaks behind every car's tail lamps after dark, like a long-exposure photo. One mesh for
## the whole field, rebuilt each frame from a short history of where each lamp has been.
class Trails extends MeshInstance3D:
	const SAMPLES := 11
	const EVERY := 0.022
	const WIDTH := 0.04
	var im := ImmediateMesh.new()
	var hist := {}
	var _acc := 0.0

	func _init() -> void:
		mesh = im
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = TRAIL
		material_override = m
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_level = true
		extra_cull_margin = 16384.0

	func _lamps(c) -> Array:
		var out := []
		if c.lamps == null or c.lamps.tail_pts.is_empty():
			return out
		var xf: Transform3D = c.lamps.global_transform
		for p in c.lamps.tail_pts:
			out.append(xf * p)
		return out

	func clear() -> void:
		hist.clear()

	func step(cars: Array, cam: Camera3D, delta: float) -> void:
		_acc += delta
		var take := _acc >= EVERY
		if take:
			_acc = 0.0
		im.clear_surfaces()
		if cam == null:
			return
		var eye := cam.global_position
		var began := false
		for c in cars:
			var now := _lamps(c)
			if now.is_empty():
				continue
			var h: Array = hist.get(c, [])
			if take:
				if not h.is_empty() and (h[0][0] as Vector3).distance_to(now[0]) > 6.0:
					h.clear()
				h.push_front(now)
				if h.size() > SAMPLES:
					h.pop_back()
				hist[c] = h
			if h.size() < 2 or eye.distance_squared_to(now[0]) > 160.0 * 160.0 or c.speed_abs < 6.0:
				continue
			var glow: float = 0.55 + 0.45 * c.lamps.brake_level()
			for li in now.size():
				var prev: Vector3 = now[li]
				for j in h.size():
					if li >= h[j].size():
						break
					var cur: Vector3 = h[j][li]
					var seg := cur - prev
					if seg.length_squared() < 0.0004:
						prev = cur
						continue
					var side := seg.cross(eye - prev).normalized()
					var f0 := 1.0 - float(j) / h.size()
					var f1 := 1.0 - float(j + 1) / h.size()
					var w0 := side * WIDTH * (0.4 + 0.6 * f0)
					var w1 := side * WIDTH * (0.4 + 0.6 * f1)
					# fade out close to the camera, so the chase view is not crossed by wide stripes
					var n0 := smoothstep(4.0, 10.0, eye.distance_to(prev))
					var n1 := smoothstep(4.0, 10.0, eye.distance_to(cur))
					var c0 := Color(1.0, 0.1, 0.05, f0 * f0 * glow * n0)
					var c1 := Color(1.0, 0.1, 0.05, f1 * f1 * glow * n1)
					if not began:
						im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
						began = true
					im.surface_set_color(c0); im.surface_add_vertex(prev - w0)
					im.surface_set_color(c0); im.surface_add_vertex(prev + w0)
					im.surface_set_color(c1); im.surface_add_vertex(cur + w1)
					im.surface_set_color(c0); im.surface_add_vertex(prev - w0)
					im.surface_set_color(c1); im.surface_add_vertex(cur + w1)
					im.surface_set_color(c1); im.surface_add_vertex(cur - w1)
					prev = cur
		if began:
			im.surface_end()
