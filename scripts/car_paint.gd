extends RefCounted
const Toon = preload("res://scripts/toon.gd")
## Turns the pack's matte atlas materials into glossy car paint: a lower roughness under a
## clear coat on the body (glass and trim come along, which reads as polished), satin rims,
## plain rubber on the tyres. Each surface gets its own copy so damage and lights stay per car.

const BODY_ROUGH := 0.42      # times the atlas roughness (0.4) -> ~0.17
const COAT := 0.7
const COAT_ROUGH := 0.06
const WHEEL_ROUGH := 0.85
# build 143 (Jesse's graphics brief): a Fresnel rim on the paint, so every crease and roof edge
# catches the light at a glancing angle, and dark, glossy tinted glass where a car has its own
# window material (most cars paint their windows into the body atlas; those get the coat's gloss)
const RIM := 0.5
const RIM_TINT := 0.3
const GLASS_TINT := Color(0.22, 0.25, 0.3)


# (build 166, Jesse's photo of the Mesa Sunburst from below) the off-road trucks' atlas paints the
# tyres, axles and chassis in near-black (sRGB 16 and 28). Lit by the cel shading and the tone curve
# that came out as a flat black cut-out with no tread, no shape and no light on it. Those texels are
# raised to a dark rubber and steel grey (the two shades keep their order), matte and without the
# clear coat; everything else on the truck looks as before.
const LIFT := Color(0.24, 0.23, 0.215)   # sRGB, the darkest a tyre or chassis texel may be
const LIFT_SHADER := """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_rough = false;
uniform vec4 albedo_mul : source_color = vec4(1.0);
uniform vec3 lift : source_color = vec3(0.24, 0.23, 0.215);
uniform float rough = 0.2;        // the surface's own roughness (times the atlas's when it has one)
uniform float metal = 0.15;
uniform float coat = 0.7;
uniform float coat_rough = 0.06;
uniform float rim = 0.5;
uniform float rim_tint = 0.3;
uniform vec3 bounce = vec3(0.95, 0.85, 0.72);
uniform float fill = 0.45;
void fragment() {
	vec3 lin = texture(albedo_tex, UV).rgb * albedo_mul.rgb;
	float l = max(max(lin.r, lin.g), lin.b);
	float k = 1.0 - smoothstep(0.012, 0.03, l);   // 1 on the near-black texels
	ALBEDO = max(lin, lift * clamp(0.62 + l * 30.0, 0.0, 1.0));
	float r = has_rough ? texture(rough_tex, UV).g * rough / 0.42 * 0.42 : rough;
	ROUGHNESS = mix(r, 0.88, k);
	METALLIC = mix(metal, 0.0, k);
	SPECULAR = mix(0.6, 0.3, k);
	CLEARCOAT = mix(coat, 0.0, k);
	CLEARCOAT_ROUGHNESS = coat_rough;
	RIM = rim * (1.0 - 0.6 * k);
	RIM_TINT = rim_tint;
	// light bounced up off the ground onto the underside, and a little fill on the dark parts, so
	// the chassis, axles and the tyres' inner faces read in shade instead of as a black hole
	float down = clamp(-(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, 0.0, 1.0);
	EMISSION = ALBEDO * (bounce * (0.35 + 0.65 * down) * (0.4 + 0.6 * k) + fill * k);
}"""
static var _lift_sh := {}


static func _lift_shader(spec: bool) -> Shader:
	var key := "%s%s" % [spec, Toon.on]
	if not _lift_sh.has(key):
		var sh := Shader.new()
		sh.code = Toon.code(LIFT_SHADER, spec)
		_lift_sh[key] = sh
	return _lift_sh[key]


## The off-road trucks (assets/cars/offroad/) get their near-black texels lifted (above).
static func is_offroad(n: Node) -> bool:
	return n != null and n.scene_file_path.contains("/cars/offroad/")


static func _lifted(sm: StandardMaterial3D, wheel: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _lift_shader(not wheel)
	m.resource_name = sm.resource_name
	m.set_shader_parameter("albedo_tex", sm.albedo_texture)
	m.set_shader_parameter("albedo_mul", sm.albedo_color)
	m.set_shader_parameter("lift", LIFT)
	m.set_shader_parameter("has_rough", sm.roughness_texture != null)
	if sm.roughness_texture:
		m.set_shader_parameter("rough_tex", sm.roughness_texture)
	m.set_shader_parameter("rough", sm.roughness)
	m.set_shader_parameter("metal", sm.metallic)
	m.set_shader_parameter("coat", sm.clearcoat if sm.clearcoat_enabled else 0.0)
	m.set_shader_parameter("coat_rough", sm.clearcoat_roughness)
	m.set_shader_parameter("rim", sm.rim if sm.rim_enabled else 0.0)
	m.set_shader_parameter("rim_tint", sm.rim_tint)
	return m


## Walk a car model, replace each surface's material. Returns the lights materials.
static func apply(n: Node, lights: Array = [], lift := -1) -> Array:
	if lift < 0:
		lift = 1 if is_offroad(n) else 0
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var wheel := String(mi.name).begins_with("Wheel")
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if not (m is StandardMaterial3D):
				continue
			var sm := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
			var nm := String(m.resource_name).to_lower()
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if nm.contains("vinyl"):
				sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				sm.alpha_scissor_threshold = 0.5
			if nm.contains("window") or nm.contains("glass"):
				sm.albedo_color = sm.albedo_color * GLASS_TINT
				sm.roughness = 0.05
				sm.roughness_texture = null
				sm.metallic = 0.0
				sm.metallic_specular = 1.0
				sm.clearcoat_enabled = true
				sm.clearcoat = 1.0
				sm.clearcoat_roughness = 0.02
				sm.rim_enabled = true
				sm.rim = 0.6
				sm.rim_tint = 0.0
			elif nm.contains("light"):
				sm.emission_enabled = true
				sm.emission_energy_multiplier = 0.6
				sm.roughness = 0.2
				lights.append(sm)
			elif wheel:
				sm.roughness = WHEEL_ROUGH
				sm.metallic = minf(sm.metallic, 0.8)
			else:
				sm.roughness = BODY_ROUGH if sm.roughness_texture else 0.2
				if sm.metallic_texture == null:
					sm.metallic = 0.15
				sm.metallic_specular = 0.6
				sm.clearcoat_enabled = true
				sm.clearcoat = COAT
				sm.clearcoat_roughness = COAT_ROUGH
				sm.rim_enabled = true
				sm.rim = RIM
				sm.rim_tint = RIM_TINT
			Toon.std(sm, not nm.contains("light") and not wheel)
			var out: Material = sm
			if lift == 1 and sm.albedo_texture != null and not nm.contains("light") and not nm.contains("window") \
					and not nm.contains("glass") and not nm.contains("vinyl"):
				out = _lifted(sm, wheel)
			if not nm.contains("light") and not nm.contains("glass"):
				Toon.add_outline(out)
			mi.set_surface_override_material(i, out)
	for c in n.get_children():
		apply(c, lights, lift)
	return lights


# ------------------------------------------------------------------ respray
# Each car's main body colour was found offline (tools: paint_keys.py) as a colour in its texture
# atlas. A respray swaps texels near that colour for the new paint, keeping their light and shade,
# and sets the finish on those texels only; trim, glass and lights keep their own look.

const PALETTE := [
	["Factory", ""], ["Race red", "d81e2a"], ["Signal orange", "f26a1b"], ["Solar yellow", "f2c230"],
	["Acid green", "7ed321"], ["Racing green", "125c3a"], ["Teal", "138a8a"], ["Sky blue", "3d8bfd"],
	["Midnight blue", "1b2a5e"], ["Royal purple", "5b2a86"], ["Hot pink", "e8467c"], ["Pearl white", "f2f2f0"],
	["Silver", "b8bcc2"], ["Gunmetal", "4a4f57"], ["Gloss black", "141518"],
]
const FINISHES := [["gloss", "Gloss"], ["metal", "Metallic"], ["matte", "Matte"]]

const SHADER := """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metal_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_metal = false;
uniform vec4 albedo_mul : source_color = vec4(1.0);
uniform bool has_rough = false;
uniform bool key_sat = true;   // coloured body: match the hue family; else a lightness band of greys
uniform float key_hue = 0.0;
uniform float key_v = 0.5;
uniform float v0 = -1.0;      // a band of shades (v0..v1) of one tint (key_c), for white, grey and tinted bodies
uniform float v1 = 1.0;
uniform vec2 key_c = vec2(0.0);
uniform vec3 paint_hsv = vec3(0.0, 0.0, 0.5);
uniform float base_metal = 0.15;
uniform float p_rough = 0.42;
uniform float p_rough_abs = -1.0;
uniform float p_metal = 0.15;
uniform float p_coat = 0.7;
uniform float p_coat_rough = 0.06;
uniform bool lift_on = false;      // the off-road trucks' near-black texels (build 166)
uniform vec3 lift : source_color = vec3(0.24, 0.23, 0.215);
vec3 rgb2hsv(vec3 c){
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-6)), d / (q.x + 1e-6), q.x);
}
vec3 hsv2rgb(vec3 c){
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
void fragment(){
	vec3 lin = texture(albedo_tex, UV).rgb * albedo_mul.rgb;
	float lk = 0.0;
	if (lift_on) {
		float l = max(max(lin.r, lin.g), lin.b);
		lk = 1.0 - smoothstep(0.012, 0.03, l);
		lin = max(lin, lift * clamp(0.62 + l * 30.0, 0.0, 1.0));
	}
	vec3 srgb = pow(max(lin, vec3(0.0)), vec3(1.0 / 2.2));
	vec3 h = rgb2hsv(srgb);
	float m;
	if (key_sat) {
		float hd = abs(fract(h.x - key_hue + 0.5) - 0.5);
		m = (1.0 - smoothstep(0.035, 0.07, hd)) * smoothstep(0.16, 0.28, h.y) * smoothstep(0.04, 0.1, h.z);
	} else if (v0 >= 0.0) {
		vec2 ch = h.y * vec2(cos(6.2831853 * h.x), sin(6.2831853 * h.x));
		float out_v = max(v0 - h.z, h.z - v1);
		m = (1.0 - smoothstep(0.07, 0.12, length(ch - key_c))) * (1.0 - smoothstep(0.0, 0.04, out_v));
	} else {
		m = (1.0 - smoothstep(0.1, 0.18, h.y)) * (1.0 - smoothstep(0.09, 0.15, abs(h.z - key_v)));
	}
	// new colour keeps the texel's light and shade relative to the paint's own lightness
	float v = clamp(paint_hsv.z * h.z / max(key_v, 0.03), 0.0, 1.0);
	vec3 painted = pow(hsv2rgb(vec3(paint_hsv.x, paint_hsv.y, v)), vec3(2.2));
	ALBEDO = mix(lin, painted, m);
	float r = has_rough ? texture(rough_tex, UV).g : 0.5;
	float base_r = has_rough ? r * 0.42 : 0.2;
	float pr = p_rough_abs >= 0.0 ? p_rough_abs : (has_rough ? r * p_rough : 0.2 * p_rough / 0.42);
	ROUGHNESS = mix(base_r, pr, m);
	float bm = has_metal ? base_metal * texture(metal_tex, UV).b : base_metal;
	METALLIC = mix(bm, p_metal, m);
	SPECULAR = 0.6;
	ROUGHNESS = mix(ROUGHNESS, 0.88, lk);
	METALLIC = mix(METALLIC, 0.0, lk);
	CLEARCOAT = mix(0.7, p_coat, m) * (1.0 - lk);
	CLEARCOAT_ROUGHNESS = mix(0.06, p_coat_rough, m);
	RIM = 0.5;
	RIM_TINT = 0.3;
	if (lift_on) {
		float down = clamp(-(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, 0.0, 1.0);
		EMISSION = ALBEDO * (vec3(0.95, 0.85, 0.72) * (0.35 + 0.65 * down) * (0.4 + 0.6 * lk) + 0.45 * lk);
	}
}"""

static var _keys := {}
static var _shader: Shader
static var _shader_toon := false


static func keys() -> Dictionary:
	if _keys.is_empty() and FileAccess.file_exists("res://data/paint_keys.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/paint_keys.json"))
		if d is Dictionary:
			_keys = d
	return _keys


static func can_paint(car_id: String) -> bool:
	return keys().has(car_id)


static func colour_name(hex: String) -> String:
	for p in PALETTE:
		if p[1] == hex:
			return p[0]
	return "Custom"


## Respray a car model. paint = {"c": "rrggbb" or "" for the factory colour, "f": gloss/metal/matte}.
static func repaint(n: Node, car_id: String, paint: Dictionary) -> void:
	var k: Dictionary = keys().get(car_id, {})
	var hex := str(paint.get("c", ""))
	var fin := str(paint.get("f", "gloss"))
	if k.is_empty() or (hex == "" and fin == "gloss"):
		return
	_repaint(n, k, hex, fin, car_id.begins_with("Off_"))


static func _repaint(n: Node, k: Dictionary, hex: String, fin: String, off := false) -> void:
	if n is MeshInstance3D and String(n.name).begins_with("Body"):
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var orig := mi.mesh.surface_get_material(i)
			if orig == null or String(orig.resource_name) != str(k.mat):
				continue
			var cur := mi.get_surface_override_material(i)
			var sm: StandardMaterial3D = cur as StandardMaterial3D if cur is StandardMaterial3D else orig as StandardMaterial3D
			if sm == null:
				continue
			if _shader == null or _shader_toon != Toon.on:
				_shader = Shader.new()
				_shader.code = Toon.code(SHADER)
				_shader_toon = Toon.on
			var m := ShaderMaterial.new()
			m.shader = _shader
			Toon.add_outline(m)
			var key: Array = k.key
			var key_c := Color(key[0], key[1], key[2])
			m.set_shader_parameter("albedo_tex", sm.albedo_texture)
			m.set_shader_parameter("albedo_mul", sm.albedo_color)
			m.set_shader_parameter("lift_on", off)
			m.set_shader_parameter("lift", LIFT)
			m.set_shader_parameter("has_rough", sm.roughness_texture != null)
			if sm.roughness_texture:
				m.set_shader_parameter("rough_tex", sm.roughness_texture)
			m.set_shader_parameter("key_sat", bool(k.get("sat", true)))
			m.set_shader_parameter("key_hue", float(k.get("hue", key_c.h)))
			m.set_shader_parameter("key_v", float(k.get("v", key_c.v)))
			m.set_shader_parameter("v0", float(k.get("v0", -1.0)))
			m.set_shader_parameter("v1", float(k.get("v1", 1.0)))
			m.set_shader_parameter("key_c", Vector2(float(k.get("cx", 0.0)), float(k.get("cy", 0.0))))
			var pc := Color(hex) if hex != "" else key_c
			m.set_shader_parameter("paint_hsv", Vector3(pc.h, pc.s, pc.v))
			m.set_shader_parameter("base_metal", 0.15 if sm.metallic_texture == null else sm.metallic)
			m.set_shader_parameter("has_metal", sm.metallic_texture != null)
			if sm.metallic_texture:
				m.set_shader_parameter("metal_tex", sm.metallic_texture)
			match fin:
				"metal":
					m.set_shader_parameter("p_rough", 0.5)
					m.set_shader_parameter("p_metal", 0.5)
					m.set_shader_parameter("p_coat", 0.9)
					m.set_shader_parameter("p_coat_rough", 0.04)
				"matte":
					m.set_shader_parameter("p_rough_abs", 0.78)
					m.set_shader_parameter("p_metal", 0.0)
					m.set_shader_parameter("p_coat", 0.0)
					m.set_shader_parameter("p_coat_rough", 0.6)
			mi.set_surface_override_material(i, m)
	for c in n.get_children():
		_repaint(c, k, hex, fin, off)
