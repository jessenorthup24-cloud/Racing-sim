extends RefCounted
## Photo mode extras (update 58, Jesse's asks): spinning wheels blur the way a camera sees them,
## the background and foreground soften around the car in focus, saved photos carry the Apex GT
## logo in the corner, and on Android the photo goes into the gallery through the phone's own
## media store (the game may not write to the Pictures folder directly there).

const WHEEL_BLUR := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
uniform vec3 rim_col : source_color = vec3(0.66, 0.67, 0.7);
uniform float amount = 0.0;
uniform float rim_r = 0.68;
void fragment() {
	vec2 d = UV - vec2(0.5);
	float r = length(d) * 2.0;
	// a spinning rim smears its spokes into rings: brightness varies with radius, not angle
	float rings = 0.9 + 0.07 * sin(r * 46.0) + 0.05 * sin(r * 113.0 + 1.3);
	vec3 c = rim_col * rings;
	// darker hub and a bright lip at the rim's edge
	c *= mix(0.55, 1.0, smoothstep(0.1, 0.24, r));
	c = mix(c, rim_col * 1.15 + vec3(0.04), smoothstep(rim_r - 0.07, rim_r - 0.02, r) * 0.6);
	float a = amount * (1.0 - smoothstep(rim_r - 0.015, rim_r + 0.02, r));
	// the tyre wall picks up a faint blur too
	float tyre = amount * 0.35 * smoothstep(rim_r, rim_r + 0.04, r) * (1.0 - smoothstep(0.94, 1.0, r));
	ALBEDO = mix(vec3(0.05), c, a / max(a + tyre, 0.001));
	ALPHA = clamp(a + tyre, 0.0, 1.0);
}
"""

static var _shader: Shader
static var _rim_cache := {}   # wheel mesh -> its rim colour


## Blur discs on a car's wheels, made the first time; amount from 0 (none) to 1.
static func wheel_blur(c, speed: float, on: bool) -> void:
	if not c.has_meta("wheel_blur"):
		if not on:
			return
		_make_discs(c)
	var amt := clampf((absf(speed) - 3.0) / 17.0, 0.0, 1.0) * 0.9 if on else 0.0
	for d in c.get_meta("wheel_blur"):
		if is_instance_valid(d):
			d.visible = amt > 0.01
			(d.material_override as ShaderMaterial).set_shader_parameter("amount", amt)


static func _make_discs(c) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = WHEEL_BLUR
	var discs: Array = []
	for w in c.wheels:
		if w.pivot == null:
			continue
		var side := -1.0 if w.left else 1.0
		var q := QuadMesh.new()
		q.size = Vector2(w.radius * 2.0, w.radius * 2.0)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("rim_col", _rim_colour(w))
		mi.material_override = m
		# the quad faces +z; turn it to face out along the axle, just outside the tyre's face
		mi.transform = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * (w.width * 0.5 + 0.012), 0.0, 0.0))
		mi.visible = false
		w.pivot.add_child(mi)
		discs.append(mi)
	c.set_meta("wheel_blur", discs)


## The rim's own colour: the average colour of the wheel mesh's face inside the tyre, on the
## outer side, read from its materials (textures included).
static func _rim_colour(w) -> Color:
	var mi := w.mesh as MeshInstance3D
	if mi == null:
		mi = w.mesh.find_child("*", true, false) as MeshInstance3D if w.mesh else null
	if mi == null or mi.mesh == null:
		return Color(0.66, 0.67, 0.7)
	if _rim_cache.has(mi.mesh):
		return _rim_cache[mi.mesh]
	var axle: Vector3 = (w.mesh_basis.inverse() * Vector3.RIGHT).normalized()
	var out := -1.0 if w.left else 1.0
	var sum := Vector3.ZERO
	var n := 0
	var r_rim: float = w.radius * 0.62
	for si in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(si) as BaseMaterial3D
		if mat == null:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(si)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uvs = arr[Mesh.ARRAY_TEX_UV]
		var img: Image = null
		if mat.albedo_texture:
			img = mat.albedo_texture.get_image()
			if img and img.is_compressed():
				img.decompress()
		var step := maxi(1, vs.size() / 400)
		for i in range(0, vs.size(), step):
			var p: Vector3 = vs[i] - w.hub
			var along := p.dot(axle)
			if along * out < 0.0:
				continue
			if (p - axle * along).length() > r_rim:
				continue
			var col: Color = mat.albedo_color
			if img and uvs is PackedVector2Array and i < uvs.size():
				var uv: Vector2 = uvs[i]
				var px := Vector2i(clampi(int(fposmod(uv.x, 1.0) * img.get_width()), 0, img.get_width() - 1), clampi(int(fposmod(uv.y, 1.0) * img.get_height()), 0, img.get_height() - 1))
				col *= img.get_pixelv(px)
			sum += Vector3(col.r, col.g, col.b)
			n += 1
	var res := Color(0.66, 0.67, 0.7)
	if n > 0:
		sum /= n
		res = Color(sum.x, sum.y, sum.z)
	_rim_cache[mi.mesh] = res
	return res


## Focus blur on the camera: sharp around the car, softer in front and behind. level 0 is off.
static func focus(cam: Camera3D, target: Vector3, level: int) -> void:
	if cam == null:
		return
	if level <= 0:
		if cam.has_meta("photo_dof"):
			cam.attributes = cam.get_meta("photo_dof_prev")
			cam.remove_meta("photo_dof")
		return
	var a: CameraAttributesPractical
	if cam.has_meta("photo_dof"):
		a = cam.get_meta("photo_dof")
	else:
		cam.set_meta("photo_dof_prev", cam.attributes)
		a = CameraAttributesPractical.new()
		var prev := cam.attributes as CameraAttributesPractical
		if prev:
			a.exposure_multiplier = prev.exposure_multiplier
			a.exposure_sensitivity = prev.exposure_sensitivity
		cam.set_meta("photo_dof", a)
		cam.attributes = a
	var d := cam.global_position.distance_to(target)
	a.dof_blur_far_enabled = true
	a.dof_blur_far_distance = d + 2.8
	a.dof_blur_far_transition = maxf(5.0, d * 1.1) / float(level)
	a.dof_blur_near_enabled = d > 3.5
	a.dof_blur_near_distance = maxf(0.3, d - 3.0)
	a.dof_blur_near_transition = minf(2.0, a.dof_blur_near_distance * 0.8)
	a.dof_blur_amount = 0.07 if level == 1 else 0.14


## The Apex GT logo in the bottom right corner of a saved photo.
static func stamp_logo(img: Image) -> Image:
	var out := img
	if out.get_format() != Image.FORMAT_RGBA8:
		out = img.duplicate()
		out.convert(Image.FORMAT_RGBA8)
	var tex: Texture2D = load("res://assets/ui/apexgt_logo_small.png")
	if tex == null:
		return out
	var logo := tex.get_image()
	if logo == null:
		return out
	if logo.is_compressed():
		logo.decompress()
	logo.convert(Image.FORMAT_RGBA8)
	var lw := int(out.get_width() * 0.17)
	var lh := int(float(lw) * logo.get_height() / maxf(logo.get_width(), 1.0))
	logo.resize(lw, lh, Image.INTERPOLATE_LANCZOS)
	var margin := int(out.get_width() * 0.022)
	out.blend_rect(logo, Rect2i(0, 0, lw, lh), Vector2i(out.get_width() - lw - margin, out.get_height() - lh - margin))
	return out


## Android: put the photo in the gallery through the media store, in Pictures/Apex GT.
## Returns "" on success, or what went wrong (for the log).
static func save_android(png: PackedByteArray, name: String) -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return "no AndroidRuntime"
	var rt = Engine.get_singleton("AndroidRuntime")
	var act = rt.getActivity()
	if act == null:
		return "no activity"
	var resolver = act.getContentResolver()
	if resolver == null:
		return "no resolver " + _exc()
	var uri_c := JavaClassWrapper.wrap("android.net.Uri")
	var cv_c := JavaClassWrapper.wrap("android.content.ContentValues")
	if uri_c == null or cv_c == null:
		return "no classes"
	var coll = uri_c.parse("content://media/external/images/media")
	var cv = cv_c.ContentValues()
	if coll == null or cv == null:
		return "no values " + _exc()
	cv.put("_display_name", name)
	cv.put("mime_type", "image/png")
	cv.put("relative_path", "Pictures/Apex GT")
	var uri = resolver.insert(coll, cv)
	if uri == null:
		return "insert failed " + _exc()
	var os = resolver.openOutputStream(uri)
	if os == null:
		return "no stream " + _exc()
	os.write(png)
	os.flush()
	os.close()
	var e := _exc()
	return "" if e == "" else "write: " + e


static func _exc() -> String:
	var e = JavaClassWrapper.get_exception()
	return str(e.toString()) if e else ""
