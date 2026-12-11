extends RefCounted
## Shader sources for the procedural circuits.

static var _noise: ImageTexture


## The shared noise texture (build 16, data/fx/noise.bin from tools/make_noise.py): smooth value
## noise in red and alpha, a random value per texel in green and blue. Reading it replaces the
## sin()-based noise the shaders used to compute per pixel, which phones pay dearly for.
static func noise_tex() -> ImageTexture:
	if _noise == null:
		var f := FileAccess.open("res://data/fx/noise.bin", FileAccess.READ)
		var img := Image.create_from_data(512, 512, false, Image.FORMAT_RGBA8, f.get_buffer(512 * 512 * 4))
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	return _noise


## Hand a material the noise texture if its shader reads it.
static func bind_noise(m: ShaderMaterial, code: String) -> void:
	if code.contains("fx_noise"):
		m.set_shader_parameter("fx_noise", noise_tex())
	if code.contains("fx_grain"):
		m.set_shader_parameter("fx_grain", noise_tex())

const ROAD := """
shader_type spatial;
render_mode cull_back;
uniform vec3 base_col : source_color = vec3(0.17, 0.175, 0.18);
uniform vec3 line_col : source_color = vec3(0.9, 0.9, 0.88);
uniform float wet = 0.0;
uniform vec3 sheen_col : source_color = vec3(0.0);
uniform sampler2D fx_grain : filter_nearest, repeat_enable;
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// value noise read from the shared baked texture (build 16): one lookup instead of four sin()
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float u = UV.x;
	float w = UV2.y;
	float n1 = noise(wpos.xz * 0.25) * 0.5 + noise(wpos.xz * 1.7) * 0.3 + noise(wpos.xz * 11.0) * 0.2;
	vec3 c = base_col * (0.82 + 0.34 * n1);
	// asphalt grain (build 14): stone chips in the binder, light and dark, ~2 cm across.
	// Faded out with distance so the far road does not shimmer.
	vec2 gp = wpos.xz * 48.0;
	float fw = length(fwidth(gp));
	float near = 1.0 - smoothstep(0.35, 1.1, fw);
	float g1 = 0.5;
	float g2 = 0.5;
	float chip = 0.0;
	float pit = 0.0;
	if (near > 0.0) {
		// only the near road reads the chips; further away they have faded out anyway
		g1 = texture(fx_grain, (floor(gp) + 0.5) * 0.001953125).g;
		g2 = texture(fx_grain, (floor(gp * 0.53 + 17.0) + 0.5) * 0.001953125).b;
		chip = smoothstep(0.86, 0.95, g1);
		pit = smoothstep(0.9, 0.98, g2);
	}
	c *= 1.0 + near * (chip * 0.32 - pit * 0.3 + (noise(gp * 0.5) - 0.5) * 0.18);
	// patches of repaired tarmac
	float patch = smoothstep(0.72, 0.74, noise(wpos.xz * 0.06 + 3.1));
	c = mix(c, c * 0.78, patch * 0.6);
	// rubbered-in racing line: darker and polished smooth by the tyres
	float d = abs(u - UV2.x) * w;
	float line = 1.0 - smoothstep(0.5, 1.7, d);
	c *= mix(1.0, 0.68, line);
	// white edge lines 0.2 m in from each edge
	float e = min(u, 1.0 - u) * w;
	float el = smoothstep(0.12, 0.16, e) * (1.0 - smoothstep(0.42, 0.46, e));
	c = mix(c, line_col * (0.9 + 0.1 * n1), el);
	// rain: darker tarmac, a glassy film and standing water in the dips
	float puddle = 0.0;
	if (wet > 0.0) {
		puddle = smoothstep(0.58, 0.68, noise(wpos.xz * 0.11 + 7.3)) * smoothstep(0.3, 0.6, noise(wpos.xz * 0.5 + 1.7)) * wet;
	}
	c *= mix(1.0, 0.55, wet);
	c = mix(c, c * 0.7, puddle);
	ALBEDO = c;
	// the sheen: the stone chips catch the light, the rubbered line has a dull polish
	float dry_r = 0.8 - 0.1 * n1 - 0.22 * line - 0.35 * chip * near;
	ROUGHNESS = mix(dry_r, mix(0.2 + 0.1 * n1, 0.05, puddle), wet);
	SPECULAR = mix(0.5 + 0.2 * line, 0.7, wet);
	// tiny bumps from the chips so headlights and lamps glint off the surface
	vec3 bump = vec3((g1 - 0.5) * chip, (g2 - 0.5) * chip, 0.0) * near * (1.0 - wet * 0.7) * 0.8;
	NORMAL_MAP = vec3(0.5 + bump.x * 0.5, 0.5 + bump.y * 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.0 - puddle;
	// after dark the wet film mirrors the lit city: a streaky glow that grows toward the horizon
	if (wet > 0.0 && sheen_col.r > 0.0) {
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
		float streak = smoothstep(0.3, 0.75, noise(vec2(wpos.x * 0.6, wpos.z * 0.6)));
		EMISSION = sheen_col * fres * (wet * 0.3 * streak + puddle * 1.2);
	}
}
"""

const CURB := """
shader_type spatial;
uniform vec3 a : source_color = vec3(0.78, 0.08, 0.06);
uniform vec3 b : source_color = vec3(0.92, 0.92, 0.9);
uniform float wet = 0.0;
void fragment() {
	float s = step(0.5, fract(UV.y / 2.4));
	vec3 c = mix(a, b, s);
	c *= 0.9 + 0.1 * smoothstep(0.0, 0.2, UV.x);
	ALBEDO = c * mix(1.0, 0.8, wet);
	ROUGHNESS = mix(0.6, 0.12, wet);
}
"""

const SIDEWALK := """
shader_type spatial;
uniform vec3 col : source_color = vec3(0.55, 0.54, 0.52);
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = wpos.xz / 1.5;
	vec2 f = fract(g);
	float joint = 1.0 - step(0.04, f.x) * step(0.04, f.y);
	float tile = hash(floor(g));
	vec3 c = col * (0.9 + 0.15 * tile);
	c = mix(c, col * 0.55, joint * 0.6);
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
"""

const WALL := """
shader_type spatial;
uniform vec3 concrete : source_color = vec3(0.72, 0.72, 0.7);
uniform vec3 band1 : source_color = vec3(0.1, 0.25, 0.75);
uniform vec3 band2 : source_color = vec3(0.95, 0.95, 0.95);
uniform float tecpro = 0.0;
uniform float night = 0.0;
float hash(float p) { return fract(sin(p * 12.9898) * 43758.5453); }
void fragment() {
	// uv.y: metres along, uv.x: 0 bottom .. 1 top of the barrier
	vec2 uv = vec2(UV.y, UV.x);
	float seg = floor(uv.x / 24.0);
	float h = hash(seg);
	vec3 c = concrete;
	vec3 ad = mix(band1, vec3(0.85, 0.1, 0.1), step(0.5, h));
	ad = mix(ad, vec3(0.08, 0.08, 0.1), step(0.8, h));
	float in_band = step(0.32, uv.y) * step(uv.y, 0.86);
	float stripe = step(0.5, fract(uv.x / 3.0 + h));
	vec3 band = mix(ad, band2, stripe * step(0.6, hash(seg + 7.0)));
	c = mix(c, band, in_band);
	// tecpro blocks: alternating red, white, blue blocks
	float blk = mod(floor(uv.x / 1.5), 3.0);
	vec3 tp = blk < 1.0 ? vec3(0.8, 0.1, 0.08) : (blk < 2.0 ? vec3(0.92) : vec3(0.1, 0.22, 0.7));
	tp *= 0.85 + 0.15 * step(0.05, fract(uv.x / 1.5));
	c = mix(c, tp, tecpro);
	c *= 0.82 + 0.18 * uv.y;
	ALBEDO = c;
	ROUGHNESS = 0.8;
	EMISSION = c * night * 0.06;
}
"""

const FENCE := """
shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform vec3 col : source_color = vec3(0.6, 0.62, 0.64);
void fragment() {
	vec2 uv = vec2(UV.y, UV.x);
	float post = step(0.95, fract(uv.x / 3.0));
	float rail = step(0.96, uv.y) + step(uv.y, 0.03) + step(abs(uv.y - 0.5), 0.012);
	vec2 f = abs(fract(vec2(uv.x / 0.15, uv.y * 25.0)) - 0.5);
	float wire = step(0.38, max(f.x, f.y));
	float solid = clamp(post + rail, 0.0, 1.0);
	float d = length(VERTEX);
	ALPHA = max(solid, wire * 0.3 * clamp(25.0 / d, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.5;
	METALLIC = 0.5;
}
"""

const GROUND := """
shader_type spatial;
uniform vec3 col_a : source_color = vec3(0.32, 0.42, 0.2);
uniform vec3 col_b : source_color = vec3(0.24, 0.33, 0.15);
uniform float urban = 0.0;
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// value noise read from the shared baked texture (build 16): one lookup instead of four sin()
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = noise(wpos.xz * 0.05) * 0.6 + noise(wpos.xz * 0.4) * 0.3 + noise(wpos.xz * 3.0) * 0.1;
	vec3 c = mix(col_a, col_b, n);
	vec2 g = fract(wpos.xz / 4.0);
	float joint = 1.0 - step(0.03, g.x) * step(0.03, g.y);
	c = mix(c, c * 0.7, joint * urban);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
"""

const BUILDING := """
shader_type spatial;
uniform float night = 0.0;
uniform vec3 glass : source_color = vec3(0.16, 0.22, 0.28);
uniform vec3 lit : source_color = vec3(1.0, 0.82, 0.55);
uniform float neon = 0.0;
varying vec3 lp;
varying vec3 sc;
varying vec4 cust;
varying vec3 ln;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() {
	lp = VERTEX;
	sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	cust = INSTANCE_CUSTOM;
	ln = NORMAL;
}
void fragment() {
	vec3 base = cust.rgb;
	float style = cust.a;            // 0..0.33 residential, ..0.66 office, ..1 glass tower
	bool roof = ln.y > 0.6;
	vec3 an = abs(ln);
	float hx = an.x > an.z ? (lp.z + 0.5) * sc.z : (lp.x + 0.5) * sc.x;
	float hy = lp.y * sc.y;
	float floor_h = mix(3.3, 3.8, step(0.66, style));
	float bay = mix(3.2, 2.2, step(0.66, style));
	vec2 g = vec2(hx / bay, hy / floor_h);
	vec2 f = fract(g);
	float wx = mix(0.32, 0.06, step(0.66, style));
	float wy = mix(0.30, 0.08, step(0.66, style));
	float win = step(wx, f.x) * step(f.x, 1.0 - wx) * step(wy, f.y) * step(f.y, 1.0 - wy * 0.6);
	float ground = 1.0 - step(4.2, hy);
	float edge = step(0.6, hx) * step(hx, (an.x > an.z ? sc.z : sc.x) - 0.6);
	win *= edge * (1.0 - ground) * step(hy, sc.y - 1.2);
	vec3 c = base;
	// cornice lines on residential blocks
	c *= 1.0 - 0.18 * step(0.9, fract(hy / floor_h)) * step(style, 0.33);
	vec3 wcol = glass * (0.8 + 0.4 * hash(floor(g) + cust.xy * 31.0));
	c = mix(c, wcol, win);
	c = mix(c, vec3(0.08, 0.09, 0.1), ground * edge * 0.75);
	if (roof) { c = base * 0.55; win = 0.0; }
	ALBEDO = c;
	ROUGHNESS = mix(0.88, 0.12, win);
	METALLIC = 0.35 * win;
	float on = step(0.45, hash(floor(g) * 1.37 + cust.xy * 17.0));
	vec3 e = lit * win * on * night * 1.6;
	e += lit * ground * edge * night * 0.9;
	// neon trims near the roofline
	float trim = step(sc.y - 2.0, hy) * step(hy, sc.y - 1.2) * neon;
	vec3 ncol = 0.5 + 0.5 * cos(6.2831 * (cust.r * 3.0 + vec3(0.0, 0.33, 0.67)));
	e += ncol * trim * 3.0;
	EMISSION = e;
}
"""

const ROOF := """
shader_type spatial;
uniform vec3 col : source_color = vec3(0.62, 0.3, 0.2);
void fragment() {
	float tiles = step(0.15, fract(UV.y * 12.0));
	ALBEDO = col * (0.8 + 0.2 * tiles);
	ROUGHNESS = 0.8;
}
"""

const WATER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 deep : source_color = vec3(0.02, 0.16, 0.24);
uniform vec3 shallow : source_color = vec3(0.05, 0.32, 0.38);
uniform float night = 0.0;
varying vec3 wpos;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// value noise read from the shared baked texture (build 16): one lookup instead of four sin()
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz * 0.12;
	float t = TIME * 0.35;
	float n1 = noise(p + vec2(t, t * 0.6));
	float n2 = noise(p * 2.3 - vec2(t * 0.8, t));
	vec3 nrm = normalize(vec3((n1 - 0.5) * 0.35 + (n2 - 0.5) * 0.2, 1.0, (n2 - 0.5) * 0.35));
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep, shallow, n1 * 0.4) * (1.0 - night * 0.6);
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.7 + fres * 0.3;
}
"""

const SKY := """
shader_type sky;
uniform vec3 top : source_color = vec3(0.18, 0.42, 0.78);
uniform vec3 horizon : source_color = vec3(0.72, 0.84, 0.95);
uniform vec3 bottom : source_color = vec3(0.35, 0.38, 0.4);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.02;
uniform float stars = 0.0;
uniform vec3 glow : source_color = vec3(0.0);
// the toon sky (build 14): the gradient in soft-edged bands and flat two-tone clouds
uniform float toon = 0.0;
uniform float clouds = 0.0;
uniform vec3 cloud_lit : source_color = vec3(1.0);
uniform vec3 cloud_dark : source_color = vec3(0.7, 0.76, 0.88);
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float n2(vec2 p) { return texture(fx_noise, p * 0.03125).a; }
float fbm(vec2 p) { return n2(p) * 0.55 + n2(p * 2.1 + 5.2) * 0.3 + n2(p * 4.3 + 1.7) * 0.15; }
void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	float hh = pow(clamp(h, 0.0, 1.0), 0.55);
	float bands = hh * 5.0;
	hh = mix(hh, (floor(bands) + smoothstep(0.8, 1.0, fract(bands))) / 5.0, toon);
	vec3 c = mix(horizon, top, hh);
	c = mix(c, bottom, clamp(-h * 6.0, 0.0, 1.0));
	c += glow * exp(-abs(h) * 14.0);
	vec3 sd = LIGHT0_DIRECTION;
	float sdot = dot(d, sd);
	c += sun_col * smoothstep(1.0 - sun_size, 1.0 - sun_size * 0.6, sdot) * 6.0;
	c += sun_col * pow(max(sdot, 0.0), 120.0) * 0.6 + sun_col * pow(max(sdot, 0.0), 8.0) * 0.12;
	if (stars > 0.0 && h > 0.0) {
		vec3 q = floor(d * 380.0);
		float s = step(0.9975, hash(q));
		c += vec3(s) * stars * smoothstep(0.0, 0.3, h);
	}
	if (clouds > 0.0 && h > 0.0) {
		vec2 uv = d.xz / (h + 0.12) * 0.7;
		float dn = fbm(uv);
		float t = 1.0 - clouds * 0.5;
		float m = smoothstep(t, t + 0.015, dn) * smoothstep(0.02, 0.14, h);
		// the side facing the sun is lit, the rest in flat shade
		vec2 toward = normalize(LIGHT0_DIRECTION.xz + vec2(0.0001));
		float lit = 1.0 - smoothstep(t + 0.03, t + 0.045, fbm(uv + toward * 0.09));
		vec3 cc = mix(cloud_dark, cloud_lit, lit);
		c = mix(c, cc, m);
	}
	COLOR = c;
}
"""

## Showroom reflections: a dark studio with soft boxes overhead and a light strip at eye level.
const STUDIO_SKY := """
shader_type sky;
void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 c = vec3(0.03, 0.033, 0.04) + vec3(0.05) * clamp(h, 0.0, 1.0);
	// long soft boxes above the car
	float a = atan(d.x, d.z);
	float boxes = smoothstep(0.62, 0.66, h) * (1.0 - smoothstep(0.93, 0.95, h));
	boxes *= smoothstep(0.3, 0.2, abs(sin(a * 1.0)));
	c += vec3(1.6, 1.62, 1.7) * boxes;
	// horizon strip
	c += vec3(0.9, 0.92, 1.0) * (smoothstep(0.03, 0.0, abs(h - 0.12)) * 0.9);
	// warm accent from one side
	c += vec3(0.6, 0.45, 1.0) * 0.4 * smoothstep(0.85, 1.0, dot(d, normalize(vec3(-1.0, 0.25, 0.3))));
	// floor bounce
	c = mix(c, vec3(0.05, 0.05, 0.06), clamp(-h * 8.0, 0.0, 1.0));
	COLOR = c;
}
"""

const LIGHTSTRIP := """
shader_type spatial;
render_mode unshaded;
uniform vec3 col : source_color = vec3(1.0, 0.9, 0.7);
uniform float energy = 3.0;
void fragment() { ALBEDO = col * energy; }
"""
