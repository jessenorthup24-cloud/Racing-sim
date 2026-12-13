extends RefCounted
## Photo mode extras (update 58, Jesse's asks): spinning wheels blur the way a camera sees them,
## the background and foreground soften around the car in focus, saved photos carry the ATR Motorsport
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
	// a spinning rim smears its spokes into rings: the real rim stays faintly visible underneath
	// (ghosted spokes, as a camera sees them) under a see-through ring blur in the rim's colour
	float rings = 0.92 + 0.06 * sin(r * 46.0) + 0.04 * sin(r * 113.0 + 1.3);
	vec3 c = rim_col * rings;
	c *= mix(0.6, 1.0, smoothstep(0.1, 0.24, r));
	c = mix(c, rim_col * 1.12 + vec3(0.03), smoothstep(rim_r - 0.07, rim_r - 0.02, r) * 0.5);
	float a = amount * 0.55 * smoothstep(0.04, 0.2, r) * (1.0 - smoothstep(rim_r - 0.02, rim_r + 0.015, r));
	// the tyre wall picks up a faint smear too
	float tyre = amount * 0.22 * smoothstep(rim_r, rim_r + 0.04, r) * (1.0 - smoothstep(0.93, 0.99, r));
	ALBEDO = mix(vec3(0.06), c, a / max(a + tyre, 0.001));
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
	# polish pass 2: eases in with speed, a crawl barely smears and it is full from about 90 km/h
	var amt := smoothstep(2.0, 25.0, absf(speed)) if on else 0.0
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
		# polish pass 2 (Jesse: the discs stuck out past the tyre and sat off the wheel): size and
		# place each disc from the wheel mesh as drawn, not the physics radius and width. Front
		# wheels come steered in the pack, so their stored width was the steered box (up to twice
		# the tyre), and fitted rims and flipped models drew a different wheel again.
		var g := _wheel_geom(w)
		var r_out: float = g[0]
		var q := QuadMesh.new()
		q.size = Vector2(r_out * 2.0, r_out * 2.0)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("rim_col", _rim_colour(w))
		m.set_shader_parameter("rim_r", g[2])
		mi.material_override = m
		# the quad faces +z; turn it to face out along the axle, just outside the tyre's face
		mi.transform = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * (g[1] + 0.006), 0.0, 0.0))
		mi.visible = false
		w.pivot.add_child(mi)
		discs.append(mi)
	c.set_meta("wheel_blur", discs)


## The wheel as drawn, in its pivot's space (the hub sits at the pivot, the axle along x):
## [tyre radius, how far the outer face sits along the axle, rim radius as a share of the tyre].
## Falls back to the physics size when the mesh can't be read.
static func _wheel_geom(w) -> Array:
	var fallback := [w.radius, w.width * 0.5, 0.68]
	if w.mesh == null:
		return fallback
	var out := -1.0 if w.left else 1.0
	var inv: Transform3D = w.pivot.global_transform.affine_inverse()
	var pts: Array = []   # [radius, along the axle outward, luminance]
	var meshes: Array = []
	if w.mesh is MeshInstance3D:
		meshes.append(w.mesh)
	meshes.append_array(w.mesh.find_children("*", "MeshInstance3D", true, false))
	for mi in meshes:
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var xf: Transform3D = inv * mi.global_transform
		for si in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uvs = arr[Mesh.ARRAY_TEX_UV]
			var mat := mi.get_active_material(si) as BaseMaterial3D
			var img: Image = null
			if mat and mat.albedo_texture:
				img = mat.albedo_texture.get_image()
				if img and img.is_compressed():
					img.decompress()
			var step := maxi(1, vs.size() / 1500)
			for i in range(0, vs.size(), step):
				var p: Vector3 = xf * vs[i]
				var col := Color(0.5, 0.5, 0.5)
				if mat:
					col = mat.albedo_color
					if img and uvs is PackedVector2Array and i < uvs.size():
						var uv: Vector2 = uvs[i]
						col *= img.get_pixelv(Vector2i(clampi(int(fposmod(uv.x, 1.0) * img.get_width()), 0, img.get_width() - 1), clampi(int(fposmod(uv.y, 1.0) * img.get_height()), 0, img.get_height() - 1)))
				pts.append([Vector2(p.y, p.z).length(), p.x * out, col.get_luminance()])
	if pts.size() < 12:
		return fallback
	var r_out := 0.0
	var face := -1e9
	var back := 1e9
	for p in pts:
		r_out = maxf(r_out, p[0])
		face = maxf(face, p[1])
		back = minf(back, p[1])
	if r_out < w.radius * 0.5 or r_out > w.radius * 1.6 or face < 0.0:
		return fallback
	# rim size: the tyre is the dark rubber at the tread; the rim is the brighter part of the
	# outer half, out to its lip. Dark or one-texture wheels keep the usual share.
	var tread: Array = []
	for p in pts:
		if p[0] > r_out * 0.94:
			tread.append(p[2])
	tread.sort()
	var tyre_l: float = tread[tread.size() / 2] if not tread.is_empty() else 0.1
	var mid := (face + back) * 0.5
	var rims: Array = []
	for p in pts:
		if p[1] >= mid and p[0] < r_out * 0.9 and p[2] > tyre_l + 0.12:
			rims.append(p[0])
	var rim := 0.68
	if rims.size() >= 8:
		rims.sort()
		rim = clampf(rims[int(rims.size() * 0.95)] / r_out, 0.5, 0.86)
	return [r_out, face, rim]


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


## Focus blur: the car in focus stays sharp and everything around it softens, more the further
## from the car on screen, like a long lens. Done on screen around the car's outline (the phone
## renderer's distance buffer and its own depth of field weren't reliable enough to trust).
const FOCUS_BLUR := """
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 c_min = vec2(0.4);  // the car's outline on screen (0..1)
uniform vec2 c_max = vec2(0.6);
uniform float ramp = 0.25;       // share of the screen height to reach full blur
uniform float max_px = 8.0;      // blur radius in pixels at full blur (at 720 high)
const int TAPS = 16;
void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}
float coc(vec2 uv, float aspect) {
	// distance outside the car's box, in screen heights; the road under the car blurs a bit
	// more slowly sideways than up and down, so the ground leads into the car
	vec2 d = max(max(c_min - uv, uv - c_max), vec2(0.0));
	d.x *= aspect * 0.8;
	return smoothstep(0.0, ramp, length(d));
}
void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float c0 = coc(uv, aspect);
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float rad = c0 * max_px * VIEWPORT_SIZE.y / 720.0;
	vec3 acc = texture(screen_tex, uv).rgb;
	if (rad > 0.5) {
		float lod = log2(max(rad / 3.0, 1.0));
		acc = textureLod(screen_tex, uv, lod).rgb;
		float wsum = 1.0;
		for (int i = 0; i < TAPS; i++) {
			float a = float(i) * 2.39996;
			float r = sqrt((float(i) + 0.5) / float(TAPS));
			vec2 u = clamp(uv + vec2(cos(a), sin(a)) * r * rad * px, vec2(0.0), vec2(1.0));
			// keep the sharp car from smearing out over the soft surroundings
			float w = max(coc(u, aspect), 0.1);
			acc += textureLod(screen_tex, u, lod).rgb * w;
			wsum += w;
		}
		acc /= wsum;
	}
	ALBEDO = acc;
}
"""
static var _focus_shader: Shader


## level 0 is off, 1 soft, 2 strong.
static func focus(cam: Camera3D, car, level: int) -> void:
	if cam == null:
		return
	var q: MeshInstance3D = cam.get_meta("photo_focus") if cam.has_meta("photo_focus") else null
	if level <= 0 or car == null:
		if q and is_instance_valid(q):
			q.visible = false
		return
	if q == null or not is_instance_valid(q):
		if _focus_shader == null:
			_focus_shader = Shader.new()
			_focus_shader.code = FOCUS_BLUR
		q = MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1, 1)
		q.mesh = qm
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.extra_cull_margin = 16384.0
		var m := ShaderMaterial.new()
		m.shader = _focus_shader
		# drawn first among the see-through things (update 76): it blurs a copy of the solid scene,
		# so drawn last it painted over the tyre smoke, sparks and light trails, which is why they
		# went missing or looked cut off in photos. They now draw over it, sharp.
		m.render_priority = -128
		q.material_override = m
		q.position = Vector3(0, 0, -1.0)
		cam.add_child(q)
		cam.set_meta("photo_focus", q)
	# the car's outline on screen from the corners of its body box
	var vp := cam.get_viewport().get_visible_rect().size
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	var bb = car.body_box
	var xf: Transform3D = car.global_transform
	var ext := Vector3(1.0, 0.7, 2.3)
	if bb and bb.shape is BoxShape3D:
		xf = xf * bb.transform
		ext = (bb.shape as BoxShape3D).size * 0.5
	var any := false
	for i in 8:
		var p := xf * Vector3(ext.x * (1 if i & 1 else -1), ext.y * (1 if i & 2 else -1) - (0.25 if not (i & 2) else 0.0), ext.z * (1 if i & 4 else -1))
		if cam.is_position_behind(p):
			continue
		var sp := cam.unproject_position(p) / vp
		lo = lo.min(sp)
		hi = hi.max(sp)
		any = true
	if not any:
		q.visible = false
		return
	q.visible = true
	var mat := q.material_override as ShaderMaterial
	var pad := Vector2(0.012, 0.012)
	mat.set_shader_parameter("c_min", lo - pad)
	mat.set_shader_parameter("c_max", hi + pad)
	mat.set_shader_parameter("ramp", 0.22 if level == 1 else 0.16)
	mat.set_shader_parameter("max_px", 5.0 if level == 1 else 10.0)


## The ATR Motorsport logo in the bottom right corner of a saved photo.
static func stamp_logo(img: Image) -> Image:
	var out := img
	if out.get_format() != Image.FORMAT_RGBA8:
		out = img.duplicate()
		out.convert(Image.FORMAT_RGBA8)
	var tex: Texture2D = load("res://assets/ui/atr_logo.png")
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


## Save a finished photo where the phone's gallery finds it, in Pictures/ATR Motorsport. Returns the
## path it went to, or "" when the phone wouldn't allow it (shared by replay and pause photo mode).
static func save_image(img: Image) -> String:
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var name := "ATR_%s.png" % stamp
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if OS.get_name() == "Android" and OS.get_environment("APEX_PHOTO_LOCAL") == "":
		# update 58: Android keeps the game out of Pictures, so hand the photo to the phone's
		# media store, which files it in the gallery (Jesse's S24 refused the direct write)
		var err := save_android(img.save_png_to_buffer(), name)
		if err != "":
			print("PHOTO android save failed: ", err)
			return ""
		return "Pictures/ATR Motorsport".path_join(name)
	if dir == "" or OS.get_environment("APEX_PHOTO_LOCAL") != "":
		dir = OS.get_user_data_dir()
	dir = dir.path_join("ATR Motorsport")
	if not DirAccess.make_dir_recursive_absolute(dir) in [OK, ERR_ALREADY_EXISTS]:
		return ""
	var path := dir.path_join(name)
	if img.save_png(path) == OK and FileAccess.file_exists(path):
		return path
	return ""


## Android: put the photo in the gallery through the media store, in Pictures/ATR Motorsport.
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
	cv.put("relative_path", "Pictures/ATR Motorsport")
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
