extends RefCounted
## What a cockpit is made of (update 106): the trim for each kind of car, its materials and
## colours, and the shaders for the glass, the gauges, the screens, the shift lights and the
## mirror. Materials are cel-shaded like the cars (toon.gd) and built once per cockpit.

const Toon = preload("res://scripts/toon.gd")

## Trim kinds by the car data's type. Race cars of any type use "race".
const KIND := {
	"hatch": "eco", "hatch_tiny": "eco", "sedan": "eco", "ev": "ev", "ev_truck": "ev",
	"suv": "truck", "truck": "truck", "trophy_truck": "race",
	"sedan_classic": "classic", "muscle_classic": "classic", "sports_classic": "classic", "jdm_classic": "classic",
	"truck_classic": "classic", "hotrod": "classic", "gt_classic": "classic_lux", "super_classic": "classic_lux",
	"sports": "sport", "jdm": "sport", "muscle": "sport", "track_toy": "sport",
	"super": "lux", "hyper": "lux", "gt": "lux",
}

## Interior colour schemes: [main leather, second leather, stitching, ambient light]
const LUX_SCHEMES := [
	["black", Color(0.05, 0.05, 0.055), Color(0.62, 0.07, 0.06), Color(0.85, 0.1, 0.08), Color(1.0, 0.18, 0.1)],
	["rosso", Color(0.48, 0.05, 0.04), Color(0.05, 0.05, 0.055), Color(0.06, 0.06, 0.06), Color(1.0, 0.25, 0.12)],
	["cognac", Color(0.42, 0.2, 0.08), Color(0.06, 0.05, 0.05), Color(0.92, 0.82, 0.62), Color(1.0, 0.62, 0.25)],
	["ice", Color(0.78, 0.76, 0.72), Color(0.06, 0.06, 0.07), Color(0.1, 0.1, 0.1), Color(0.35, 0.75, 1.0)],
	["navy", Color(0.06, 0.09, 0.2), Color(0.66, 0.6, 0.5), Color(0.95, 0.5, 0.1), Color(0.3, 0.55, 1.0)],
	["giallo", Color(0.05, 0.05, 0.055), Color(0.85, 0.62, 0.05), Color(0.95, 0.75, 0.08), Color(1.0, 0.75, 0.2)],
]


## The look of one car's cockpit: kind, trim level 0..4, colours and which extras it has.
static func style(spec: Dictionary, paint: Color) -> Dictionary:
	var t := str(spec.get("type", ""))
	var kind: String = "race" if bool(spec.get("race", false)) else str(KIND.get(t, "eco"))
	var rar := int(spec.get("rarity", 0))
	var h := absi(hash(str(spec.get("id", ""))))
	var s := {"kind": kind, "trim": rar, "type": t, "paint": paint}
	# stitching and accents pick up the paint when it is a real colour
	var accent := paint if paint.s > 0.35 and paint.v > 0.25 else Color(0.85, 0.1, 0.08)
	s.accent = accent
	match kind:
		"lux":
			var sc: Array = LUX_SCHEMES[h % LUX_SCHEMES.size()]
			s.scheme = sc[0]
			s.leather = sc[1]
			s.leather2 = sc[2]
			s.stitch = sc[3] if sc[0] != "black" else accent.lightened(0.1)
			s.glow = sc[4] if sc[0] != "black" else accent.lightened(0.25)
			s.carbon = true
			s.alcantara = true
			s.digital = true
			s.quilt = t == "hyper" or rar >= 3
			s.shift_leds = true
			s.paddles = true
			s.wheel = "flat"
		"sport":
			s.leather = Color(0.05, 0.05, 0.055)
			s.leather2 = Color(0.12, 0.12, 0.13)
			s.stitch = accent
			s.glow = accent.lightened(0.2)
			s.carbon = rar >= 2
			s.alcantara = rar >= 1
			s.digital = rar >= 3
			s.quilt = false
			s.shift_leds = rar >= 3
			s.paddles = rar >= 2
			s.wheel = "flat" if rar >= 3 else "sport"
		"classic", "classic_lux":
			var tan := h % 3 != 0
			s.leather = Color(0.36, 0.16, 0.07) if tan else Color(0.07, 0.06, 0.06)
			if kind == "classic_lux" and h % 4 == 0:
				s.leather = Color(0.52, 0.06, 0.05)
			s.leather2 = Color(0.07, 0.06, 0.06)
			s.stitch = Color(0.85, 0.78, 0.6)
			s.glow = Color(1.0, 0.62, 0.3)
			s.wood = true
			s.chrome = true
			s.quilt = kind == "classic_lux"
			s.wheel = "wood"
		"truck":
			s.leather = Color(0.13, 0.12, 0.11) if rar < 2 else Color(0.32, 0.2, 0.12)
			s.leather2 = Color(0.07, 0.07, 0.075)
			s.stitch = Color(0.6, 0.55, 0.45)
			s.glow = Color(0.95, 0.55, 0.2)
			s.wheel = "truck"
		"ev":
			s.leather = Color(0.86, 0.85, 0.82)
			s.leather2 = Color(0.08, 0.08, 0.09)
			s.stitch = Color(0.5, 0.5, 0.5)
			s.glow = Color(0.3, 0.75, 1.0)
			s.wheel = "ev"
		"race":
			s.leather = Color(0.07, 0.07, 0.08)
			s.leather2 = Color(0.18, 0.18, 0.2)
			s.stitch = accent
			s.glow = accent
			s.carbon = true
			s.alcantara = true
			s.shift_leds = true
			s.paddles = true
			s.cage = true
			s.wheel = "race" if t != "trophy_truck" else "rally"
		_:
			# everyday cars: cloth, soft plastic, a little brightwork higher up the range
			s.leather = Color(0.12, 0.12, 0.13)
			s.leather2 = Color(0.2, 0.2, 0.21)
			s.stitch = Color(0.45, 0.45, 0.47)
			s.glow = Color(0.3, 0.7, 1.0)
			s.cloth = rar < 2
			s.wheel = "eco"
	return s


# ------------------------------------------------------------------ materials
static var _tex := {}


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load("res://assets/cockpit/%s.png" % name)
	return _tex[name]


static func _std(c: Color, rough := 0.7, metal := 0.0, t: Texture2D = null, tile := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if t:
		m.albedo_texture = t
		m.uv1_scale = Vector3(tile, tile, 1.0)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	Toon.std(m, false)
	return m


## Every material key the builder uses -> its Material, for this style. UVs are in metres.
static func materials(s: Dictionary) -> Dictionary:
	var m := {}
	var lth: Color = s.leather
	var lth2: Color = s.leather2
	m["leather"] = _std(lth, 0.55, 0.0, tex("leather"), 9.0)
	m["leather2"] = _std(lth2, 0.55, 0.0, tex("leather"), 9.0)
	m["plastic"] = _std(Color(0.075, 0.075, 0.08), 0.85, 0.0, tex("leather"), 14.0)
	m["plastic_lt"] = _std(Color(0.2, 0.2, 0.21), 0.85, 0.0, tex("leather"), 14.0)
	m["black"] = _std(Color(0.025, 0.025, 0.03), 0.4)
	m["piano"] = _std(Color(0.01, 0.01, 0.012), 0.08, 0.2)
	(m["piano"] as StandardMaterial3D).clearcoat_enabled = true
	m["carbon"] = _std(Color(0.42, 0.42, 0.46), 0.18, 0.35, tex("carbon"), 22.0)
	(m["carbon"] as StandardMaterial3D).clearcoat_enabled = true
	(m["carbon"] as StandardMaterial3D).clearcoat = 0.9
	m["alcantara"] = _std(lth2.darkened(0.15) if s.kind != "lux" else Color(0.1, 0.1, 0.105), 1.0, 0.0, tex("alcantara"), 7.0)
	m["alu"] = _std(Color(0.78, 0.79, 0.82), 0.3, 0.9, tex("brushed"), 6.0)
	m["chrome"] = _std(Color(0.92, 0.93, 0.95), 0.05, 1.0)
	m["rubber"] = _std(Color(0.03, 0.03, 0.035), 0.95)
	m["carpet"] = _std(Color(0.05, 0.05, 0.055) if s.kind != "ev" else Color(0.18, 0.18, 0.19), 1.0, 0.0, tex("alcantara"), 4.0)
	m["headliner"] = _std(Color(0.1, 0.1, 0.105) if s.kind in ["lux", "race", "sport"] else Color(0.6, 0.58, 0.55), 1.0, 0.0, tex("alcantara"), 5.0)
	m["cloth"] = _std(Color(0.16, 0.16, 0.18), 1.0, 0.0, tex("cloth"), 16.0)
	m["wood"] = _std(Color(1, 1, 1), 0.15, 0.0, tex("wood"), 3.0)
	(m["wood"] as StandardMaterial3D).clearcoat_enabled = true
	m["paint"] = _std(s.paint, 0.25, 0.3)
	(m["paint"] as StandardMaterial3D).clearcoat_enabled = true
	m["plate"] = _std(Color(0.62, 0.63, 0.66), 0.35, 0.85, tex("plate"), 6.0)
	m["stitch"] = _std(s.stitch, 0.6)
	m["red"] = _std(Color(0.8, 0.05, 0.04), 0.3)
	m["yellow"] = _std(Color(0.95, 0.72, 0.05), 0.4)
	m["belt"] = _std(s.accent.darkened(0.2) if s.kind == "race" else Color(0.05, 0.05, 0.06), 0.9)
	m["grille"] = _std(Color(0.32, 0.33, 0.35), 0.4, 0.8, tex("grille"), 18.0)
	(m["grille"] as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	# quilted leather: the quilt map darkens the seams and lights the stitches in the stitch colour
	var q := ShaderMaterial.new()
	q.shader = _shader("quilt", QUILT)
	q.set_shader_parameter("quilt", tex("quilt"))
	q.set_shader_parameter("grain", tex("leather"))
	q.set_shader_parameter("base", lth)
	q.set_shader_parameter("stitch", s.stitch)
	m["quilt"] = q
	# glowing things: the lights strip at night, switch lamps, lit buttons
	var g := StandardMaterial3D.new()
	g.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	g.albedo_color = Color(s.glow).darkened(0.55)
	m["glow"] = g
	var w := StandardMaterial3D.new()
	w.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w.albedo_color = Color(0.85, 0.87, 0.9)
	m["lit"] = w
	return m


static var _shaders := {}


static func _shader(name: String, code: String) -> Shader:
	var key := name + (":toon" if Toon.on else "")
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = Toon.code(code)
		_shaders[key] = sh
	return _shaders[key]


static func shader_mat(name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	match name:
		"glass":
			m.shader = _shader(name, GLASS)
		"cluster":
			m.shader = _shader(name, CLUSTER)
			m.set_shader_parameter("glyphs", tex("glyphs"))
		"screen":
			m.shader = _shader(name, SCREEN)
			m.set_shader_parameter("glyphs", tex("glyphs"))
		"leds":
			m.shader = _shader(name, LEDS)
		"mirror":
			m.shader = _shader(name, MIRROR)
	return m


const QUILT := """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D quilt : filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 base : source_color;
uniform vec4 stitch : source_color;
void fragment() {
	vec4 q = texture(quilt, UV * 3.2);
	float g = texture(grain, UV * 9.0).r;
	vec3 c = base.rgb * (0.45 + 0.6 * q.r) * (0.85 + 0.15 * g);
	c = mix(c, stitch.rgb, q.g * 0.9);
	ALBEDO = c;
	ROUGHNESS = 0.55 - q.r * 0.15;
	SPECULAR = 0.35;
}
"""

## The windscreen: faintly tinted, a dash reflection low down, a sun band, rain drops that run and
## a wiper that clears them, and cracks once the car is badly hurt.
const GLASS := """shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
uniform float rain = 0.0;          // 0..1
uniform float wipe_a = 0.0;        // wiper angle, radians from flat (driver's wiper)
uniform float wipe_b = 0.0;        // passenger wiper
uniform float crack = 0.0;         // 0..1
uniform float night = 0.0;
uniform float speed = 0.0;         // m/s
uniform vec4 tint : source_color = vec4(0.55, 0.65, 0.72, 1.0);
uniform vec2 pivot_a = vec2(0.28, 0.0);  // wiper pivots in uv (x across, y up the screen)
uniform vec2 pivot_b = vec2(0.72, 0.0);
uniform float wiper_len = 0.55;
uniform float aspect = 2.6;        // screen width over height, for round drops
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 h22(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453); }
// how long ago (0..1) a wiper swept this point; 0 = just now
float swept(vec2 uv, vec2 piv, float ang) {
	vec2 d = (uv - piv) * vec2(aspect, 1.0);
	float r = length(d);
	if (r > wiper_len || d.y < -0.02) return 1.0;
	float a = atan(d.y, d.x);
	float k = abs(a - ang);
	return clamp(k / 1.2, 0.0, 1.0);
}
void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y);   // y up the glass
	float a = 0.05;
	vec3 c = tint.rgb;
	// a soft sheen across the top and the dash's reflection low down
	a += 0.06 * smoothstep(0.55, 1.0, uv.y) * (1.0 - night);
	a += 0.05 * (1.0 - smoothstep(0.0, 0.2, uv.y));
	float band = smoothstep(0.08, 0.0, abs(uv.x * 0.7 + uv.y * 0.5 - 0.62));
	a += band * 0.05 * (1.0 - night);
	if (rain > 0.001) {
		float wa = min(swept(uv, pivot_a, wipe_a), swept(uv, pivot_b, wipe_b));
		float drops = 0.0;
		for (int l = 0; l < 2; l++) {
			float sc = l == 0 ? 26.0 : 48.0;
			vec2 g = vec2(uv.x * aspect, uv.y) * sc;
			// drops are pushed up the glass at speed
			g.y -= TIME * (0.4 + speed * 0.06) * (l == 0 ? 1.0 : 1.6);
			vec2 id = floor(g);
			vec2 f = fract(g) - 0.5;
			vec2 o = (h22(id + float(l) * 7.1) - 0.5) * 0.6;
			float life = fract(h21(id) + TIME * 0.35);
			float r = (l == 0 ? 0.22 : 0.16) * (0.5 + h21(id + 3.3));
			float d = length(f - o);
			float on = step(h21(id + 9.1), rain * 0.85);
			drops += on * smoothstep(r, r * 0.55, d) * smoothstep(0.0, 0.2, life);
		}
		drops *= smoothstep(0.0, 0.5, wa);
		c = mix(c, vec3(0.85, 0.9, 0.95), drops * 0.6);
		a += drops * 0.35 + rain * 0.04 * wa;
	}
	if (crack > 0.01) {
		vec2 p = (uv - vec2(0.72, 0.38)) * vec2(aspect, 1.0);
		float ang = atan(p.y, p.x);
		float r = length(p);
		float spoke = abs(fract(ang * 1.9 + h21(vec2(floor(ang * 1.9))) * 0.3) - 0.5);
		float web = abs(fract(r * 9.0 + h21(vec2(floor(ang * 3.0))) ) - 0.5);
		float m = (smoothstep(0.03, 0.0, spoke) + smoothstep(0.02, 0.0, web) * step(spoke, 0.25)) * smoothstep(0.9 * crack, 0.0, r);
		c = mix(c, vec3(0.95), clamp(m, 0.0, 1.0));
		a += clamp(m, 0.0, 1.0) * 0.6;
	}
	// unshaded, so at night the glass dims with the scene instead of laying a grey veil over it
	ALBEDO = c * mix(1.0, 0.22, night);
	ALPHA = clamp(a, 0.0, 0.9);
}
"""

## A row of shift lights: green, then yellow, then red, then all flash blue at the shift point.
const LEDS := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float rpm = 0.0;      // share of the rev range shown: 0 below the first light
uniform float flash = 0.0;
uniform int n = 10;
void fragment() {
	float x = UV.x * float(n);
	float i = floor(x);
	vec2 f = vec2(fract(x) - 0.5, (UV.y - 0.5) * 0.9);
	float dot_ = smoothstep(0.36, 0.28, length(f));
	float t = (i + 0.5) / float(n);
	vec3 col = t < 0.4 ? vec3(0.1, 1.0, 0.25) : (t < 0.75 ? vec3(1.0, 0.72, 0.05) : vec3(1.0, 0.08, 0.06));
	float on = step(t, rpm);
	if (flash > 0.5) { col = vec3(0.25, 0.45, 1.0); on = step(0.5, fract(TIME * 8.0)); }
	vec3 off = vec3(0.04, 0.04, 0.045) + col * 0.06;
	ALBEDO = mix(vec3(0.015), mix(off, col * 1.6, on), dot_);
}
"""

## The instrument cluster, drawn in the shader so the needles and numbers cost one quad.
## kind: 0 twin dials, 1 classic chrome dials, 2 digital (exotic), 3 race display, 4 truck, 5 EV strip
const CLUSTER := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D glyphs : source_color, filter_linear_mipmap;
uniform int kind = 0;
uniform float rpm = 0.0;        // rpm / 1000
uniform float redline = 7.0;    // rpm / 1000
uniform float speed = 0.0;      // in the player's units
uniform float smax = 160.0;     // dial top
uniform int gear = 1;           // -1 R, 0 N
uniform float shift = 0.0;      // 0..1 how near the shift point
uniform float night = 0.0;
uniform float units = 0.0;      // 0 mph, 1 km/h
uniform float wear = 0.0;
uniform float nos = 0.0;        // 0..1 bottle
uniform float abs_on = 0.0;
uniform float tc_on = 0.0;
uniform vec4 accent : source_color = vec4(1.0, 0.1, 0.06, 1.0);
uniform float aspect = 2.6;
// one glyph from the atlas: "0123456789NRDP-.KMHx/:LAPSE"
float glyph(vec2 p, int ch) {
	if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) return 0.0;
	float cx = float(ch % 16);
	float cy = float(ch / 16);
	vec2 uv = vec2((cx + p.x) / 16.0, (cy + 1.0 - p.y) / 2.0);
	return texture(glyphs, uv).a;
}
// a number right-aligned ending at x1 (in glyph widths of height h)
float number(vec2 p, vec2 at, float h, float v, int digits) {
	float o = 0.0;
	float w = h * 0.75;
	int n = int(floor(v + 0.5));
	for (int i = 0; i < 4; i++) {
		if (i >= digits) break;
		int d = n % 10;
		vec2 q = (p - at - vec2(-w * float(i + 1), 0.0)) / vec2(w, h);
		o = max(o, glyph(q, d));
		n = n / 10;
		if (n == 0) break;
	}
	return o;
}
int gear_ch(int g) { return g < 0 ? 11 : (g == 0 ? 10 : clamp(g, 0, 9)); }
// a round dial centred at c, radius r: ticks, numbers, a red zone and a needle at share t
vec4 dial(vec2 p, vec2 c, float r, float t, float red_from, float marks, float labels_every, float label_scale, vec3 ink, vec3 face, bool chrome) {
	vec2 d = p - c;
	float l = length(d);
	if (l > r * 1.08) return vec4(0.0);
	vec3 col = face;
	float a = atan(d.y, d.x);
	// the dial runs from 225 degrees round clockwise to -45
	float a0 = 1.25 * PI;
	float span = 1.5 * PI;
	float at = (a0 - a);
	at = mod(at + 2.0 * PI, 2.0 * PI);
	float s = at / span;
	float on_arc = step(s, 1.0);
	if (chrome) col = mix(col, vec3(0.85), smoothstep(r * 0.97, r * 1.0, l) * smoothstep(r * 1.08, r * 1.04, l));
	// ticks
	float m = s * marks;
	float tick = smoothstep(0.08, 0.0, abs(fract(m + 0.5) - 0.5) * r * 6.0 / marks * 9.0);
	float maj = step(abs(fract(m / labels_every + 0.5 / labels_every) - 0.5 / labels_every * 1.0), 0.5 / labels_every);
	float ring = step(r * (maj > 0.5 ? 0.78 : 0.86), l) * step(l, r * 0.95);
	col = mix(col, ink, tick * ring * on_arc);
	// red zone
	float rz = step(red_from, s) * on_arc * step(r * 0.88, l) * step(l, r * 0.95);
	col = mix(col, vec3(0.9, 0.06, 0.05), rz);
	// numbers at the major marks
	for (int i = 0; i <= 12; i++) {
		float v = float(i) * labels_every;
		if (v > marks + 0.01) break;
		float sa = a0 - v / marks * span;
		vec2 np = c + vec2(cos(sa), sin(sa)) * r * 0.62;
		float h = r * 0.2;
		float val = float(i) * label_scale;
		int dg = val >= 100.0 ? 3 : (val >= 10.0 ? 2 : 1);
		float w = h * 0.75 * float(dg);
		float g = number(p, np + vec2(w * 0.5, -h * 0.5), h, val, dg);
		col = mix(col, ink, g);
	}
	// the needle
	float na = a0 - clamp(t, 0.0, 1.04) * span;
	vec2 nd = vec2(cos(na), sin(na));
	float along = dot(d, nd);
	float off = abs(d.x * nd.y - d.y * nd.x);
	float needle = step(-r * 0.12, along) * step(along, r * 0.9) * smoothstep(r * 0.035, r * 0.015, off);
	col = mix(col, vec3(1.0, 0.25, 0.1), needle);
	col = mix(col, vec3(0.08), smoothstep(r * 0.1, r * 0.08, l));
	return vec4(col, 1.0);
}
void fragment() {
	vec2 p = vec2(UV.x * aspect, 1.0 - UV.y);   // x 0..aspect, y 0..1 up
	vec3 col = vec3(0.012, 0.012, 0.016);
	vec3 ink = mix(vec3(0.92), vec3(1.0, 0.85, 0.6), night * 0.6);
	float glow = mix(1.0, 1.35, night);
	float rt = rpm / max(redline * 1.12, 1.0);
	if (kind == 0 || kind == 1 || kind == 4) {
		bool chrome = kind == 1;
		vec3 face = kind == 1 ? vec3(0.03, 0.03, 0.03) : vec3(0.02, 0.02, 0.025);
		float r = 0.46;
		float marks = ceil(redline * 1.12);
		vec4 t = dial(p, vec2(aspect * 0.29, 0.5), r, rpm / marks, redline / marks, marks, 1.0, 1.0, ink, face, chrome);
		if (t.a > 0.0) col = t.rgb;
		float sm = smax / (units > 0.5 ? 20.0 : 10.0);
		vec4 s = dial(p, vec2(aspect * 0.71, 0.5), r, speed / smax, 2.0, sm, 2.0, units > 0.5 ? 20.0 : 10.0, ink, face, chrome);
		if (s.a > 0.0) col = s.rgb;
		// gear and the speed in figures between the dials
		vec2 gc = vec2(aspect * 0.5, 0.36);
		float g = glyph((p - gc + vec2(0.07, 0.0)) / vec2(0.14, 0.2), gear_ch(gear));
		col = mix(col, ink, g);
		float sp = number(p, vec2(aspect * 0.5 + 0.11, 0.6), 0.13, speed, 3);
		col = mix(col, ink * 0.8, sp);
		// warning lamps
		col = mix(col, vec3(1.0, 0.6, 0.05), step(length(p - vec2(aspect * 0.44, 0.12)), 0.035) * abs_on);
		col = mix(col, vec3(1.0, 0.6, 0.05), step(length(p - vec2(aspect * 0.56, 0.12)), 0.035) * tc_on);
	} else if (kind == 2 || kind == 5) {
		// digital: a sweeping rev arc round a big gear figure, speed under it, bars at the sides
		vec2 c = vec2(aspect * 0.5, 0.42);
		vec2 d = p - c;
		float l = length(d);
		float a = atan(d.y, d.x);
		float s = clamp((1.15 * PI - a) / (1.3 * PI), -1.0, 2.0);
		if (a < -0.5 * PI) s = clamp((1.15 * PI - (a + 2.0 * PI)) / (1.3 * PI), -1.0, 2.0);
		float band = step(0.36, l) * step(l, 0.46) * step(0.0, s) * step(s, 1.0);
		float seg = step(0.18, abs(fract(s * 40.0) - 0.5) * 2.0);
		vec3 lit = s > redline / (redline * 1.12) ? vec3(1.0, 0.08, 0.06) : (s > 0.7 ? accent.rgb : ink);
		float on = step(s, rt);
		col = mix(col, mix(vec3(0.06, 0.06, 0.07), lit * glow, on), band * seg);
		col = mix(col, ink * 0.3, step(0.47, l) * step(l, 0.475) * step(0.0, s) * step(s, 1.0));
		float g = glyph((p - c + vec2(0.13, 0.12)) / vec2(0.26, 0.36), gear_ch(gear));
		col = mix(col, shift > 0.95 ? vec3(0.3, 0.55, 1.0) : ink, g);
		float sp = number(p, c + vec2(0.16, -0.34), 0.12, speed, 3);
		col = mix(col, ink, sp);
		// units under the speed
		float un = units > 0.5 ? max(max(glyph((p - c - vec2(-0.08, -0.43)) / vec2(0.06, 0.08), 16), glyph((p - c - vec2(-0.02, -0.43)) / vec2(0.06, 0.08), 17)), glyph((p - c - vec2(0.04, -0.43)) / vec2(0.06, 0.08), 18)) :
			max(max(glyph((p - c - vec2(-0.08, -0.43)) / vec2(0.06, 0.08), 17), glyph((p - c - vec2(-0.02, -0.43)) / vec2(0.06, 0.08), 13)), glyph((p - c - vec2(0.04, -0.43)) / vec2(0.06, 0.08), 18));
		col = mix(col, ink * 0.5, un);
		// side panels: tyre wear and nitrous bars
		float lb = step(abs(p.x - 0.25), 0.05) * step(0.15, p.y) * step(p.y, 0.15 + 0.7 * (1.0 - wear));
		col = mix(col, mix(vec3(0.2, 0.9, 0.35), vec3(1.0, 0.3, 0.1), wear) * glow, lb);
		float rb = step(abs(p.x - (aspect - 0.25)), 0.05) * step(0.15, p.y) * step(p.y, 0.15 + 0.7 * nos);
		col = mix(col, vec3(0.25, 0.5, 1.0) * glow, rb);
		col = mix(col, ink * 0.18, (step(abs(p.x - 0.25), 0.06) - step(abs(p.x - 0.25), 0.05)) * step(0.14, p.y) * step(p.y, 0.86));
		col = mix(col, ink * 0.18, (step(abs(p.x - (aspect - 0.25)), 0.06) - step(abs(p.x - (aspect - 0.25)), 0.05)) * step(0.14, p.y) * step(p.y, 0.86));
		if (kind == 5) col *= vec3(0.85, 0.95, 1.1);
	} else {
		// race display: gear in a box, speed, a rev bar, tyre squares, nitrous
		float bar = step(0.78, p.y) * step(p.y, 0.95) * step(0.08, p.x) * step(p.x, aspect - 0.08);
		float bs = (p.x - 0.08) / (aspect - 0.16);
		vec3 bc = bs > 0.88 ? vec3(1.0, 0.1, 0.06) : (bs > 0.7 ? vec3(1.0, 0.75, 0.05) : vec3(0.2, 1.0, 0.3));
		col = mix(col, mix(vec3(0.05), bc * glow, step(bs, rt)), bar * step(0.15, abs(fract(bs * 30.0) - 0.5) * 2.0));
		vec2 gc = vec2(aspect * 0.5, 0.36);
		float box = step(abs(p.x - gc.x), 0.2) * step(abs(p.y - gc.y), 0.3) - step(abs(p.x - gc.x), 0.18) * step(abs(p.y - gc.y), 0.28);
		col = mix(col, accent.rgb, box);
		float g = glyph((p - gc + vec2(0.13, 0.2)) / vec2(0.26, 0.4), gear_ch(gear));
		col = mix(col, shift > 0.95 ? vec3(0.3, 0.55, 1.0) : vec3(1.0), g);
		float sp = number(p, vec2(aspect * 0.5 - 0.3, 0.25), 0.22, speed, 3);
		col = mix(col, vec3(1.0), sp);
		// tyre wear squares, two by two on the right
		for (int i = 0; i < 4; i++) {
			vec2 tc = vec2(aspect * 0.5 + 0.42 + float(i % 2) * 0.16, 0.48 - float(i / 2) * 0.24);
			float sq = step(abs(p.x - tc.x), 0.06) * step(abs(p.y - tc.y), 0.09);
			col = mix(col, mix(vec3(0.15, 0.85, 0.3), vec3(1.0, 0.25, 0.1), wear) * glow, sq);
		}
		float nb = step(0.08, p.x) * step(p.x, 0.08 + 0.4 * nos) * step(0.06, p.y) * step(p.y, 0.12);
		col = mix(col, vec3(0.25, 0.5, 1.0), nb);
	}
	// the glass over it catches a little light
	col += vec3(0.04) * smoothstep(0.7, 1.0, UV.y) * (1.0 - night);
	ALBEDO = col;
}
"""

## The centre screen: a map that scrolls with the car (luxury, EV), or a radio (older cars).
const SCREEN := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D glyphs : source_color, filter_linear_mipmap;
uniform int kind = 0;           // 0 map, 1 radio, 2 race switch labels (unused), 3 media
uniform vec2 pos = vec2(0.0);   // car position (m) for the map
uniform float heading = 0.0;
uniform float night = 0.0;
uniform vec4 accent : source_color = vec4(0.3, 0.75, 1.0, 1.0);
uniform float aspect = 1.6;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float glyph(vec2 p, int ch) {
	if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) return 0.0;
	vec2 uv = vec2((float(ch % 16) + p.x) / 16.0, (float(ch / 16) + 1.0 - p.y) / 2.0);
	return texture(glyphs, uv).a;
}
void fragment() {
	vec2 p = vec2(UV.x * aspect, 1.0 - UV.y);
	vec3 col = vec3(0.02, 0.025, 0.035);
	if (kind == 0) {
		// a map: blocks and streets round the car, turning with it
		vec2 q = (p - vec2(aspect * 0.5, 0.35)) * 260.0;
		float c = cos(heading), s = sin(heading);
		q = vec2(c * q.x - s * q.y, s * q.x + c * q.y) + pos;
		vec2 cell = floor(q / 60.0);
		vec2 f = abs(fract(q / 60.0) - 0.5);
		float street = smoothstep(0.08, 0.05, min(f.x, f.y));
		float park = step(0.82, h21(cell));
		vec3 land = mix(vec3(0.07, 0.08, 0.1), vec3(0.06, 0.16, 0.09), park);
		col = mix(land, vec3(0.32, 0.34, 0.38), street);
		// the route ahead and the car's arrow
		float route = smoothstep(0.012, 0.004, abs(p.x - aspect * 0.5)) * step(0.35, p.y);
		col = mix(col, accent.rgb, route);
		vec2 a = p - vec2(aspect * 0.5, 0.35);
		float arrow = step(abs(a.x) * 2.2 + max(-a.y, 0.0) * 0.6, 0.05 - abs(a.y) * 0.3) * step(-0.05, a.y);
		col = mix(col, vec3(1.0), arrow);
		col = mix(col, vec3(0.03), step(0.86, p.y));
		col = mix(col, vec3(0.8), glyph((p - vec2(0.08, 0.88)) / vec2(0.07, 0.1), 10) * step(0.86, p.y));
	} else {
		// a radio: frequency in big figures and level bars
		col = vec3(0.02, 0.03, 0.025);
		vec3 ink = mix(accent.rgb, vec3(1.0, 0.7, 0.3), 0.3);
		int digs[5] = int[](1, 0, 1, 15, 5);
		for (int i = 0; i < 5; i++) {
			col = mix(col, ink, glyph((p - vec2(aspect * 0.5 - 0.55 + float(i) * 0.2, 0.42)) / vec2(0.2, 0.32), digs[i]));
		}
		for (int b = 0; b < 12; b++) {
			float h = 0.1 + 0.25 * abs(sin(TIME * (2.0 + float(b) * 0.7) + float(b)));
			float bx = 0.15 + float(b) * (aspect - 0.3) / 12.0;
			col = mix(col, ink * 0.7, step(abs(p.x - bx), 0.03) * step(0.08, p.y) * step(p.y, 0.08 + h));
		}
	}
	ALBEDO = col * mix(1.0, 1.2, night);
}
"""

## The rear view mirror: sky over a road running away, and the cars behind as dark shapes where
## they really are (a picture of the view costs too much frame rate on a phone).
const MIRROR := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float night = 0.0;
uniform vec4 sky : source_color = vec4(0.62, 0.72, 0.85, 1.0);
uniform vec4 ground : source_color = vec4(0.25, 0.26, 0.28, 1.0);
uniform vec4 cars[4];           // x across (-1..1), size (0..1), colour hue, 1 when shown
uniform float speed = 0.0;
uniform float aspect = 3.2;
void fragment() {
	vec2 p = vec2((UV.x - 0.5) * aspect, 1.0 - UV.y);
	float horizon = 0.52;
	vec3 col = mix(ground.rgb, sky.rgb, step(horizon, p.y));
	col = mix(col, sky.rgb * 1.15, smoothstep(horizon, 1.0, p.y) * 0.4);
	// the road and its lines running away to the vanishing point
	float w = (horizon - p.y) * 1.6;
	float road = step(p.y, horizon) * step(abs(p.x), w);
	col = mix(col, vec3(0.16, 0.165, 0.18), road);
	float dash = step(0.5, fract(1.0 / max(horizon - p.y, 0.02) * 0.6 - TIME * speed * 0.08));
	col = mix(col, vec3(0.85), road * step(abs(p.x), w * 0.02) * dash);
	// at night the street behind goes dark first, so the cars' lamps stand out in it
	col = mix(col, col * vec3(0.03, 0.035, 0.06), night);
	for (int i = 0; i < 4; i++) {
		vec4 c = cars[i];
		if (c.w < 0.5) continue;
		float s = c.y;
		vec2 at = vec2(c.x * aspect * 0.5, horizon - s * 0.08);
		vec2 d = (p - at) / vec2(s * 0.9, s * 0.42);
		float body = step(abs(d.x), 1.0) * step(-1.0, d.y) * step(d.y, 0.25);
		float cab = step(abs(d.x), 0.62) * step(0.25, d.y) * step(d.y, 0.9);
		float shape = max(body, cab);
		vec3 cc = 0.5 + 0.5 * cos(6.2831 * (c.z + vec3(0.0, 0.33, 0.67)));
		cc *= mix(0.55, 0.16, night);
		vec3 lamps = mix(vec3(1.0), vec3(1.0, 0.95, 0.7), 0.5);
		float hl = step(0.55, abs(d.x)) * step(abs(d.x), 0.85) * step(-0.35, d.y) * step(d.y, 0.0);
		col = mix(col, cc, shape);
		col = mix(col, lamps, hl * (0.3 + 0.7 * night));
	}
	ALBEDO = col;
}
"""
