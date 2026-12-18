extends RefCounted
## The toon look (build 14): cel-shaded light (a hard edge between lit and shade, a hard-edged
## highlight) on the cars and the world, and an ink outline round the cars. Settings > Toon look
## switches it; it is read when a race or the showroom builds its materials.

static var on := true

const INK := Color(0.035, 0.035, 0.05)

const OUTLINE := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, fog_disabled;
uniform vec4 ink : source_color = vec4(0.035, 0.035, 0.05, 1.0);
uniform float width = 0.011;
void vertex() {
	// thicker in metres further away, so the line keeps a steady weight on screen
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(wp - CAMERA_POSITION_WORLD);
	VERTEX += normalize(NORMAL) * width * clamp(d * 0.12, 0.8, 6.0);
	// past 60 m the line is under a pixel: fold the shell to a point so it draws nothing (build 16)
	if (d > 60.0) {
		VERTEX = vec3(0.0);
	}
}
void fragment() {
	ALBEDO = ink.rgb;
}
"""

static var _outline: ShaderMaterial


## Cel shading on a standard material (cars, props).
static func std(m: BaseMaterial3D, rim := true) -> void:
	if not on or m == null:
		return
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	if rim and m.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL:
		# a light rim on the silhouette (build 143: brighter and whiter, the paint's Fresnel edge)
		m.rim_enabled = true
		m.rim = maxf(m.rim if m.rim_enabled else 0.0, 0.45)
		m.rim_tint = 0.35


## Cel shading in a spatial shader's source. `specular`: false keeps the normal soft highlight
## (the road, whose sheen should read as asphalt rather than a painted blob).
static func code(src: String, specular := true) -> String:
	if not on or not src.contains("shader_type spatial"):
		return src
	if src.contains("unshaded"):
		return src
	# a shader that turns the sun's specular off keeps it off (the playground water: the hard toon
	# highlight laid a flat pale band over a shallow creek and it read as a grey road)
	var modes := "diffuse_toon" + (", specular_toon" if specular and not src.contains("specular_disabled") else "")
	var lines := src.split("\n")
	for i in lines.size():
		if lines[i].strip_edges().begins_with("render_mode"):
			lines[i] = lines[i].replace(";", ", " + modes + ";")
			return "\n".join(lines)
	return src.replace("shader_type spatial;", "shader_type spatial;\nrender_mode " + modes + ";")


## The shared ink outline, drawn as a second pass on a material.
static func outline() -> ShaderMaterial:
	if _outline == null:
		var sh := Shader.new()
		sh.code = OUTLINE
		_outline = ShaderMaterial.new()
		_outline.shader = sh
	return _outline


static func add_outline(m: Material) -> void:
	if not on or m == null:
		return
	m.next_pass = outline()


## Take the ink outline off every surface of a car (Low quality keeps it on the player only).
static func strip_outline(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(i)
			if m and m.next_pass == _outline:
				m.next_pass = null
	for c in n.get_children():
		strip_outline(c)


# ------------------------------------------------------------------ colour grading
## A set palette for each time of day (build 14): cool shade and warm light, a little more colour
## and a gentle S-curve. Applied as a 3D lookup table after tone mapping.
const GRADES := {
	"day": {"shade": Color(0.9, 0.96, 1.08), "light": Color(1.05, 1.01, 0.93), "sat": 1.12, "s": 0.22},
	"dusk": {"shade": Color(0.9, 0.84, 1.1), "light": Color(1.1, 0.97, 0.84), "sat": 1.14, "s": 0.22},
	"night": {"shade": Color(0.84, 0.94, 1.14), "light": Color(1.1, 1.0, 0.86), "sat": 1.16, "s": 0.26},
	"rain": {"shade": Color(0.9, 0.97, 1.07), "light": Color(1.02, 1.0, 0.97), "sat": 1.04, "s": 0.18},
	"fog": {"shade": Color(0.95, 0.98, 1.04), "light": Color(1.03, 1.0, 0.96), "sat": 1.0, "s": 0.12},
}
const LUT_N := 17
static var _luts := {}


static func grade_lut(mood: String) -> ImageTexture3D:
	if _luts.has(mood):
		return _luts[mood]
	var g: Dictionary = GRADES.get(mood, GRADES.day)
	var shade: Color = g.shade
	var light: Color = g.light
	var sat: float = g.sat
	var s: float = g.s
	var imgs: Array[Image] = []
	for b in LUT_N:
		var img := Image.create(LUT_N, LUT_N, false, Image.FORMAT_RGB8)
		for gi in LUT_N:
			for r in LUT_N:
				var c := Vector3(r, gi, b) / float(LUT_N - 1)
				var lum := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				c = Vector3(lum, lum, lum) + (c - Vector3(lum, lum, lum)) * sat
				var t := lum * lum * (3.0 - 2.0 * lum)
				var tint := Vector3(lerpf(shade.r, light.r, t), lerpf(shade.g, light.g, t), lerpf(shade.b, light.b, t))
				c *= tint
				c = c.clamp(Vector3.ZERO, Vector3.ONE)
				var sc := c * c * (Vector3(3, 3, 3) - 2.0 * c)
				c = c.lerp(sc, s)
				img.set_pixel(r, gi, Color(c.x, c.y, c.z))
		imgs.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, LUT_N, LUT_N, LUT_N, false, imgs)
	_luts[mood] = tex
	return tex


static func grade(env: Environment, mood: String) -> void:
	if not on or env == null:
		return
	env.adjustment_enabled = true
	env.adjustment_color_correction = grade_lut(mood)
