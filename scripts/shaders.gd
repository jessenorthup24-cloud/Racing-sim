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
	if code.contains("fx_speck"):
		m.set_shader_parameter("fx_speck", noise_tex())

const ROAD := """
shader_type spatial;
render_mode cull_back;
uniform vec3 base_col : source_color = vec3(0.17, 0.175, 0.18);
uniform vec3 line_col : source_color = vec3(0.9, 0.9, 0.88);
uniform float wet = 0.0;
uniform vec3 sheen_col : source_color = vec3(0.0);
// build 143: after dark the dry tarmac has a satin sheen, so lamps and tail lights streak across it
uniform float satin = 0.0;
uniform sampler2D fx_grain : filter_nearest, repeat_enable;
// the same noise read with anisotropic filtering (update 73, Jesse: the road blurred out past the
// first few metres): the aggregate and the tyre-worn streaks keep their detail into the distance
uniform sampler2D fx_speck : filter_linear_mipmap_anisotropic, repeat_enable;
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
	// (build 143: softer chips; under ACES and the stronger key light the old ones read as salt and pepper)
	c *= 1.0 + near * (chip * 0.18 - pit * 0.16 + (noise(gp * 0.5) - 0.5) * 0.12);
	// mid and far detail (update 73): coarse aggregate in two sizes, and streaks along the road
	// where tyres have polished it; filtered, so they hold their contrast without shimmering
	float s1 = texture(fx_speck, wpos.xz * 0.0244).g;            // about 8 cm specks
	float s3 = texture(fx_speck, wpos.xz * 0.0105 + 0.61).b;     // about 18 cm grit
	float s2 = texture(fx_speck, wpos.xz * 0.0068 + 0.37).b;     // about 30 cm blotches
	float wear = texture(fx_speck, vec2(u * w * 0.06, UV.y * 0.0035)).r;   // long streaks
	float far_d = (s1 - 0.5) * 0.26 * (1.0 - near * 0.5) + (s3 - 0.5) * 0.3 + (s2 - 0.5) * 0.12 + (wear - 0.5) * 0.16;
	c *= 1.0 + far_d;
	// patches of repaired tarmac
	float patch = smoothstep(0.72, 0.74, noise(wpos.xz * 0.06 + 3.1));
	c = mix(c, c * 0.78, patch * 0.6);
	// rubbered-in racing line: darker and polished smooth by the tyres
	float d = abs(u - UV2.x) * w;
	float line = 1.0 - smoothstep(0.5, 1.7, d);
	// (build 143) the rubber goes on in blotches and long dark smears along the line
	float smear = smoothstep(0.35, 0.75, texture(fx_speck, vec2(u * w * 0.11 + 0.2, UV.y * 0.012)).g);
	c *= mix(1.0, 0.62 - 0.12 * smear, line);
	c *= 1.0 - 0.1 * smear * (1.0 - smoothstep(1.2, 3.2, d));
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
	float dry_r = 0.8 - 0.1 * n1 - 0.22 * line - 0.25 * chip * near - far_d * 0.4 - satin * (0.28 + 0.12 * line);
	ROUGHNESS = mix(dry_r, mix(0.2 + 0.1 * n1, 0.05, puddle), wet);
	SPECULAR = mix(0.5 + 0.2 * line, 0.7, wet);
	// tiny bumps from the chips so headlights and lamps glint off the surface
	vec3 bump = vec3((g1 - 0.5) * chip, (g2 - 0.5) * chip, 0.0) * near * (1.0 - wet * 0.7) * 0.45;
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
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float s = step(0.5, fract(UV.y / 2.4));
	vec3 c = mix(a, b, s);
	c *= 0.9 + 0.1 * smoothstep(0.0, 0.2, UV.x);
	// wear (build 143): chipped, grubby paint, and black rubber where wheels ride over the inner
	// edge, patchy along the kerb so no two stretches look the same
	float n = texture(fx_noise, wpos.xz * 0.09).r;
	float n2 = texture(fx_noise, wpos.xz * 0.6 + 3.7).g;
	c *= 0.86 + 0.2 * n2;
	float rub = (1.0 - smoothstep(0.0, 0.55, UV.x)) * smoothstep(0.42, 0.7, n);
	c = mix(c, vec3(0.06), rub * 0.55);
	float chip = smoothstep(0.78, 0.86, n2) * s;
	c = mix(c, vec3(0.3, 0.3, 0.31), chip * 0.6);
	ALBEDO = c * mix(1.0, 0.8, wet);
	ROUGHNESS = mix(0.6 + 0.2 * rub, 0.12, wet);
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
	// grounding (build 143): a band of shade at the foot of the barrier where it meets the road,
	// and road grime splashed up the lower part
	c *= mix(0.5, 1.0, smoothstep(0.0, 0.22, uv.y));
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
uniform float wild = 0.0;
// a rally stage's forest floor (Dec 14): how thick the trees stand, over the ground grid
uniform sampler2D canopy_tex : filter_linear, repeat_disable;
uniform vec4 canopy_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float has_canopy = 0.0;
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
	if (wild > 0.0) {
		// rally hill country (Dec 13 rework): needle litter under the trees, bare earth and rock
		// on the steep cuttings and hillsides, so the slopes read as slopes and not a lawn
		vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float steep = 1.0 - wn.y;
		float litter = smoothstep(0.42, 0.7, noise(wpos.xz * 0.11 + 7.0) * 0.7 + noise(wpos.xz * 0.9) * 0.3);
		c = mix(c, vec3(0.27, 0.24, 0.15) * (0.85 + 0.3 * n), litter * 0.75 * wild);
		if (has_canopy > 0.0) {
			// under the trees: needles, moss and shade; grass only out in the clearings
			float cv = texture(canopy_tex, (wpos.xz - canopy_rect.xy) * canopy_rect.zw).r;
			float moss = smoothstep(0.45, 0.72, noise(wpos.xz * 0.23 + 11.0) * 0.75 + noise(wpos.xz * 1.7) * 0.25);
			vec3 fl = mix(vec3(0.25, 0.19, 0.12), vec3(0.19, 0.25, 0.11), moss) * (0.78 + 0.4 * n);
			c = mix(c, fl, smoothstep(0.2, 0.65, cv) * 0.92);
		}
		float earth = smoothstep(0.12, 0.26, steep + (noise(wpos.xz * 0.7) - 0.5) * 0.12);
		c = mix(c, vec3(0.42, 0.34, 0.23) * (0.8 + 0.4 * n), earth * wild);
		float rock = smoothstep(0.3, 0.46, steep + (noise(wpos.xz * 0.5 + 3.0) - 0.5) * 0.18);
		float strata = 0.85 + 0.15 * sin(wpos.y * 2.3 + noise(wpos.xz * 0.2) * 6.0);
		c = mix(c, vec3(0.5, 0.49, 0.46) * strata * (0.85 + 0.3 * n), rock * wild);
		// height tint: greener down in the creek, drier and paler up on the tops
		c *= mix(vec3(1.0), mix(vec3(0.9, 1.0, 0.92), vec3(1.0, 0.98, 0.9), clamp(wpos.y / 120.0, 0.0, 1.0)), wild);
	}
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
// build 25: the sky the glass reflects, so towers pick up blue by day and orange at dusk
uniform vec3 sky_a : source_color = vec3(0.74, 0.86, 0.96);
uniform vec3 sky_b : source_color = vec3(0.16, 0.42, 0.82);
varying vec3 lp;
varying vec3 sc;
varying vec4 cust;
varying vec3 ln;
// a random value per window, read from the shared noise texture (sin() hashes speckle on some GPUs)
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float rnd(vec2 cell) { return textureLod(fx_noise, (mod(floor(cell), 512.0) + 0.5) / 512.0, 0.0).g; }
// a soft step a pixel wide, so window edges stay crisp up close and do not crawl far away
float aa(float e, float x, float w) { return smoothstep(e - w, e + w, x); }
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
	float wide = an.x > an.z ? sc.z : sc.x;
	float hx = an.x > an.z ? (lp.z + 0.5) * sc.z : (lp.x + 0.5) * sc.x;
	float hy = lp.y * sc.y;
	float tower = step(0.66, style);
	float office = step(0.33, style) * (1.0 - tower);
	float floor_h = mix(3.3, 3.8, tower);
	float bay = mix(mix(3.2, 2.6, office), 2.2, tower);
	vec2 g = vec2(hx / bay, hy / floor_h);
	vec2 f = fract(g);
	vec2 fw = max(fwidth(g), vec2(0.0001));
	float wx = mix(mix(0.3, 0.12, office), 0.05, tower);
	float wy = mix(mix(0.3, 0.2, office), 0.07, tower);
	float win = aa(wx, f.x, fw.x) * (1.0 - aa(1.0 - wx, f.x, fw.x)) * aa(wy, f.y, fw.y) * (1.0 - aa(1.0 - wy * 0.6, f.y, fw.y));
	// far away a window grid is finer than a pixel: show its average instead of a shimmer
	float far = smoothstep(0.1, 0.35, max(fw.x, fw.y));
	float mean_win = (1.0 - 2.0 * wx) * (1.0 - 1.6 * wy);
	win = mix(win, mean_win, far);
	float ground = 1.0 - step(4.2, hy);
	float edge = step(0.6, hx) * step(hx, wide - 0.6);
	float body = edge * (1.0 - ground) * step(hy, sc.y - 1.4);
	win *= body;
	vec3 c = base;
	// cornices on homes, spandrel bands on offices, a darker parapet along every roofline
	c *= 1.0 - 0.18 * step(0.9, fract(hy / floor_h)) * step(style, 0.33);
	c *= 1.0 - 0.12 * office * step(0.82, f.y) * (1.0 - far);
	c *= 1.0 - 0.28 * step(sc.y - 1.0, hy) * step(hy, sc.y - 0.5);
	// a little darker toward the street, a little lighter up top
	c *= mix(0.8, 1.06, smoothstep(0.0, min(sc.y, 60.0), hy));
	// glass: its own tint per pane, and the sky in it at a glancing angle
	float pane = mix(rnd(floor(g) + floor(cust.xy * 97.0)), 0.5, far);
	vec3 wcol = glass * (0.75 + 0.45 * pane);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 skyc = mix(sky_a, sky_b, 0.35 + 0.3 * pane);
	wcol = mix(wcol, skyc * 0.85, (0.25 + 0.55 * fres) * (1.0 - night * 0.85) * mix(0.6, 1.0, tower));
	c = mix(c, wcol, win);
	c = mix(c, vec3(0.08, 0.09, 0.1), ground * edge * 0.75);
	if (roof) { c = base * 0.55; win = 0.0; }
	// after dark the walls drop back so the lit windows carry the skyline (build 143)
	c *= mix(1.0, 0.55, night * (1.0 - win));
	// (build 144) shade gathers at the foot of every building, where the street and its
	// neighbours block the sky
	if (!roof) { c *= mix(0.6, 1.0, smoothstep(0.0, 5.0, hy)); }
	ALBEDO = c;
	ROUGHNESS = mix(0.88, 0.5, win);
	METALLIC = 0.0;
	// (build 143, Jesse's graphics brief: the skyline was a solid yellow grid) about half the
	// windows are dark, whole floors go dark together, and the far facades, where a window is
	// smaller than a pixel, glow at a fraction of a lit window rather than as a lit wall
	float on = step(0.5, rnd(floor(g) + vec2(211.0, 73.0) + floor(cust.yx * 89.0)));
	float dark_floor = step(0.72, rnd(vec2(floor(g.y) * 7.0 + 13.0, floor(cust.x * 131.0 + cust.z * 57.0))));
	on *= 1.0 - dark_floor;
	on = mix(on, 0.3, far);
	// each lit window its own warmth and brightness
	float wt = rnd(floor(g) + vec2(37.0, 401.0) + floor(cust.xy * 61.0));
	wt = mix(wt, 0.5, far);
	vec3 wl = lit * mix(vec3(1.12, 0.95, 0.8), vec3(0.8, 0.92, 1.15), smoothstep(0.55, 0.9, wt)) * mix(0.7, 1.2, wt);
	vec3 e = wl * win * on * night * 1.05 * mix(1.0, 0.7, far);
	e += lit * ground * edge * night * 0.5;
	// neon trims near the roofline
	float trim = step(sc.y - 2.0, hy) * step(hy, sc.y - 1.4) * neon;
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
// build 144: the sky colour the water takes on at a glancing angle, and the city's lights
uniform vec3 sky_tint : source_color = vec3(0.7, 0.82, 0.95);
uniform vec3 city_col : source_color = vec3(1.0, 0.72, 0.38);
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
	// (build 144) a third, finer set of ripples that catches the light in glints
	float n3 = noise(p * 6.1 + vec2(-t * 1.7, t * 1.3));
	vec3 nrm = normalize(vec3((n1 - 0.5) * 0.35 + (n2 - 0.5) * 0.2 + (n3 - 0.5) * 0.12, 1.0, (n2 - 0.5) * 0.35 + (n3 - 0.5) * 0.12));
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 body = mix(deep, shallow, n1 * 0.4) * (1.0 - night * 0.6);
	// at a glancing angle the water is the sky (darkened after dark)
	ALBEDO = mix(body, sky_tint * (1.0 - night * 0.85), clamp(fres * 0.7, 0.0, 0.7));
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.7 + fres * 0.3;
	// after dark, the harbour's lights broken up on the ripples: warm glints that come and go
	float g = smoothstep(0.62, 0.8, n3) * smoothstep(0.45, 0.7, n2);
	EMISSION = city_col * g * night * (0.35 + fres * 1.2);
}
"""

const SKY := """
shader_type sky;
// the clouds are worked out at half the screen's size and blended in (build 25): soft shapes
// need no more, and it keeps the sky cheap
render_mode use_half_res_pass;
uniform vec3 top : source_color = vec3(0.18, 0.42, 0.78);
uniform vec3 horizon : source_color = vec3(0.72, 0.84, 0.95);
uniform vec3 bottom : source_color = vec3(0.35, 0.38, 0.4);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.02;
uniform float stars = 0.0;
uniform vec3 glow : source_color = vec3(0.0);
// the toon sky (build 14): the gradient in soft-edged bands
uniform float toon = 0.0;
// clouds (build 25): puffy heaps lit from the sun's side with a dark underside and a bright rim,
// fading into the haze toward the horizon, and thin high streaks above them
uniform float clouds = 0.0;
uniform float wisps = 0.5;
uniform vec3 cloud_lit : source_color = vec3(1.0);
uniform vec3 cloud_dark : source_color = vec3(0.7, 0.76, 0.88);
uniform float seed = 0.0;
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float n2(vec2 p) { return texture(fx_noise, p * 0.03125).a; }
float shape(vec2 p) {
	return n2(p * 0.5) * 0.5 + n2(p * 1.03 + 2.3) * 0.26 + n2(p * 2.11 + 7.1) * 0.15 + n2(p * 4.37 + 1.3) * 0.09;
}
vec4 cloud_layer(vec3 d, vec3 sd) {
	float h = d.y;
	if (h <= 0.0 || clouds <= 0.0) {
		return vec4(0.0);
	}
	// a flat layer overhead; the +0.2 keeps the shapes from smearing into streaks at the horizon
	vec2 uv = d.xz / (h + 0.2) * 1.9 + vec2(seed * 7.3, seed * 3.1);
	vec2 w = vec2(n2(uv * 0.31 + 3.1), n2(uv * 0.31 + 9.7)) - 0.5;
	vec2 p = uv + w * 1.8;
	float s0 = shape(p);
	float t = 1.0 - clouds * 0.66;
	float dens = smoothstep(t, t + 0.16, s0);
	// ragged edges
	float det = n2(p * 6.3 + 4.0);
	dens = clamp(dens * (1.0 + 0.25 * det) - (1.0 - dens) * det * 0.7, 0.0, 1.0);
	// light: thinner toward the sun means that side catches it
	vec2 tw = normalize(sd.xz + vec2(0.0001)) * 0.45;
	float s1 = n2((p + tw) * 0.5) * 0.5 + n2((p + tw) * 1.03 + 2.3) * 0.26 + n2((p + tw) * 2.11 + 7.1) * 0.15;
	float lit = smoothstep(-0.04, 0.1, (s0 - 0.09 * n2(p * 4.37 + 1.3)) - s1);
	float core = smoothstep(t + 0.08, t + 0.42, s0);
	float tone = clamp(lit * 0.75 + (1.0 - core) * 0.45, 0.0, 1.0);
	// cel steps with soft edges, to sit with the toon look
	float stepped = (floor(tone * 3.0) + smoothstep(0.7, 1.0, fract(tone * 3.0))) / 3.0;
	tone = mix(tone, stepped, toon * 0.8);
	vec3 cc = mix(cloud_dark, cloud_lit, tone);
	// a bright rim where the sun shines through the thin edges
	float sdot = max(dot(d, sd), 0.0);
	cc += sun_col * dens * (1.0 - dens) * 3.0 * (pow(sdot, 6.0) * 0.8 + 0.025);
	// far clouds take the colour of the haze, and fade out right at the horizon
	float far = smoothstep(0.02, 0.35, h);
	cc = mix(mix(horizon, cloud_lit, 0.35), cc, far * 0.75 + 0.25);
	float a = dens * smoothstep(0.0, 0.07, h) * 0.97;
	// thin high streaks
	if (wisps > 0.0) {
		vec2 q = d.xz / (h + 0.06) * 0.42 + vec2(seed * 2.0, 0.0);
		vec2 qr = vec2(q.x * 0.9 + q.y * 0.45, q.y * 0.9 - q.x * 0.45);
		float st = n2(vec2(qr.x * 0.25, qr.y * 2.6)) * 0.7 + n2(vec2(qr.x * 0.6, qr.y * 5.0) + 3.0) * 0.3;
		// broken up by a slow patchy mask so they never run as one long band
		float patch = smoothstep(0.35, 0.75, n2(q * 0.18 + 11.0));
		float wa = smoothstep(0.6, 0.92, st) * patch * wisps * 0.3 * smoothstep(0.08, 0.35, h) * (1.0 - a);
		cc = mix(cc, mix(cloud_lit, horizon, 0.3), wa / max(a + wa, 0.001));
		a = a + wa;
	}
	return vec4(cc, clamp(a, 0.0, 1.0));
}
void sky() {
	if (AT_HALF_RES_PASS) {
		vec4 cl = cloud_layer(EYEDIR, LIGHT0_DIRECTION);
		COLOR = cl.rgb;
		ALPHA = cl.a;
	} else {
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
		// the half-res cloud layer can come back with alpha a touch over 1 once upscaled, which
		// turned the bright sun disc behind a cloud black (build 33): keep it in range
		vec4 cl = HALF_RES_COLOR;
		c = max(mix(c, clamp(cl.rgb, vec3(0.0), vec3(4.0)), clamp(cl.a, 0.0, 1.0)), vec3(0.0));
		COLOR = c;
	}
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


## Rally (update 112): a gravel stage road. Two tracks packed down by the cars, darker and finer,
## follow the racing line (UV2.x, as on tarmac); loose stones gather between them and along the
## edges, which fade into the grass verge. Rain darkens it and pools mud in the ruts.
const GRAVEL := """
shader_type spatial;
render_mode cull_back;
uniform vec3 base_col : source_color = vec3(0.55, 0.46, 0.34);
uniform vec3 track_col : source_color = vec3(0.42, 0.34, 0.25);
uniform vec3 edge_col : source_color = vec3(0.36, 0.4, 0.22);
uniform float wet = 0.0;
uniform vec3 sheen_col : source_color = vec3(0.0);
uniform sampler2D fx_grain : filter_nearest, repeat_enable;
uniform sampler2D fx_speck : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec2 relief;   // (hollow, crest) from the stage road's shape (update 121)
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; relief = vec2(1.0) - COLOR.rg; }
void fragment() {
	float u = UV.x;
	float w = UV2.y;
	float n1 = noise(wpos.xz * 0.21) * 0.5 + noise(wpos.xz * 1.3) * 0.3 + noise(wpos.xz * 7.0) * 0.2;
	// the two wheel tracks either side of the line, wandering a little
	float d = (u - UV2.x) * w + (noise(vec2(UV.y * 0.05, 3.7)) - 0.5) * 0.9;
	float tr = 1.0 - smoothstep(0.28, 0.62, abs(abs(d) - 0.82));
	// loose stones heaped between the tracks and toward the edges
	float e = min(u, 1.0 - u) * w;
	float heap = clamp((1.0 - tr) * 0.7 + (1.0 - smoothstep(0.2, 1.4, e)) * 0.5, 0.0, 1.0);
	vec3 c = mix(base_col, track_col, tr * 0.85) * (0.84 + 0.3 * n1);
	// hollows and potholes: darker packed dirt; the tops of the swells dry and pale
	c = mix(c, track_col * 0.72, relief.x * 0.7);
	c *= 1.0 + relief.y * 0.16;
	// pebbles: light and dark stones a few cm across, faded out with distance
	vec2 gp = wpos.xz * 26.0;
	float fw = length(fwidth(gp));
	float near = 1.0 - smoothstep(0.35, 1.1, fw);
	float st = 0.0;
	float dk = 0.0;
	if (near > 0.0) {
		float g1 = texture(fx_grain, (floor(gp) + 0.5) * 0.001953125).g;
		float g2 = texture(fx_grain, (floor(gp * 0.61 + 9.0) + 0.5) * 0.001953125).b;
		st = smoothstep(0.7, 0.86, g1) * (0.45 + 0.75 * heap);
		dk = smoothstep(0.82, 0.95, g2) * (0.5 + heap);
	}
	c *= 1.0 + near * (st * 0.38 - dk * 0.32);
	float s1 = texture(fx_speck, wpos.xz * 0.031).g;
	float s2 = texture(fx_speck, wpos.xz * 0.009 + 0.37).b;
	c *= 1.0 + (s1 - 0.5) * (0.22 + 0.2 * heap) + (s2 - 0.5) * 0.16;
	// grass and dirt creeping in at the edges
	float g = 1.0 - smoothstep(0.0, 0.55 + noise(wpos.xz * 0.6) * 0.5, e);
	c = mix(c, edge_col * (0.8 + 0.4 * n1), g * 0.85);
	// rain: dark wet stones, muddy water lying in the ruts
	float pud = 0.0;
	if (wet > 0.0) {
		pud = max(tr * smoothstep(0.55, 0.7, noise(wpos.xz * 0.13 + 5.1)), smoothstep(0.35, 0.8, relief.x)) * wet;
	}
	c *= mix(1.0, 0.6, wet);
	c = mix(c, vec3(0.2, 0.16, 0.11), pud * 0.8);
	ALBEDO = c;
	ROUGHNESS = mix(0.92 - 0.1 * tr, mix(0.45, 0.08, pud), wet);
	SPECULAR = mix(0.3, 0.6, wet);
	if (wet > 0.0 && sheen_col.r > 0.0) {
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
		EMISSION = sheen_col * fres * pud * 1.0;
	}
}
"""

## The grass verge of a gravel stage: worn grass and dirt, stones thrown off the road near it.
const VERGE := """
shader_type spatial;
render_mode cull_back;
uniform vec3 col_a : source_color = vec3(0.33, 0.42, 0.2);
uniform vec3 col_b : source_color = vec3(0.42, 0.36, 0.24);
uniform float wet = 0.0;
uniform vec3 sheen_col : source_color = vec3(0.0);
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = noise(wpos.xz * 0.3) * 0.5 + noise(wpos.xz * 2.1) * 0.3 + noise(wpos.xz * 9.0) * 0.2;
	// dirt near the road (UV.x 0 at the road edge on both sides after the builder's ordering)
	float dirt = clamp(1.0 - UV.x * 1.4 + (n - 0.5) * 0.8, 0.0, 1.0);
	vec3 c = mix(col_a * (0.8 + 0.4 * n), col_b * (0.85 + 0.3 * n), dirt);
	c *= mix(1.0, 0.65, wet);
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.55, wet);
}
"""
