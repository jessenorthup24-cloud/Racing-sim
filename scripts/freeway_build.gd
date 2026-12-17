extends RefCounted
## Freeway Loop (build 151): everything on the freeway the track builder doesn't make. The track
## builder still makes the light, sky, fog and the ground heightmap; this makes the road and all
## that stands along it, from data/tracks/freeway.json's "fw" block (tools/gen_freeway.py).
##
##   - two carriageways of four lanes on either side of a concrete median barrier, with real
##     markings: yellow inside edge line, 3 m dashes every 12 m between lanes, solid white
##     outside edge, wide dotted lines along the auxiliary lanes at the interchanges, painted
##     chevron gores where the ramps leave and join, rumble strips in both shoulders, raised
##     reflectors on the lane lines that light up in the headlights after dark, tyre-polished
##     tracks in each lane and an oil stripe down the middle of it;
##   - banking on the bends, and a road that rolls gently between the interchanges;
##   - outside: a concrete barrier with reflectors on top, or a tall sound wall where houses
##     back onto the freeway, with desert landscaping beyond;
##   - four interchanges, each two U-turn flyovers on piers that climb from the gore, swing round
##     and cross back over the whole freeway, with crash cushions at the exit noses;
##   - streets, a railway and a footbridge crossing over on bridges with protective fences;
##   - overhead sign bridges with green guide signs (exit tabs, EXIT ONLY panels, arrows), gore
##     signs, speed limits, distance signs and mile markers;
##   - twin-arm lamps along the median with light cones after dark;
##   - a city round it (downtown towers, suburbs with tiled roofs, industrial sheds), cacti,
##     palms and rocks, a plain beyond and two ranges of mountains on the horizon.
## Every material is shared; long pieces are cut in 128 m chunks so the far ones drop out.

const Toon = preload("res://scripts/toon.gd")
const Shaders = preload("res://scripts/shaders.gd")
const UI = preload("res://scripts/ui.gd")

const CHUNK := 96
const ROAD_FAR := 2600.0
const NEAR_FAR := 1100.0

var b            # the track builder
var track
var fw: Dictionary
var n := 0
var step := 2.0
var bank := PackedFloat32Array()
var side_a: Array = []
var side_b: Array = []
var lane_c: Array = []
var edge := 17.8
var half := 20.8
var med := 0.35
var in_sh := 3.0
var q := 2
var night := false
var mats := {}
var road_body: StaticBody3D
var wall_body: StaticBody3D
var rng := RandomNumberGenerator.new()
## spatial hash of everything a building or a tree must keep off: [point, radius]
var _keep := {}
const KEEP_CELL := 40.0
## the ramps and street bridges as [points, half width] for the traffic and the keep-off grid
var ramp_roads: Array = []
var lamp_heads := PackedVector3Array()
var sign_count := 0


# ---------------------------------------------------------------- shaders
const FW_ROAD := """
shader_type spatial;
render_mode cull_back;
uniform vec3 base_col : source_color = vec3(0.16, 0.162, 0.168);
uniform vec3 white_col : source_color = vec3(0.93, 0.93, 0.89);
uniform vec3 yellow_col : source_color = vec3(0.96, 0.74, 0.14);
// 0: a carriageway (UV.x metres from the centreline; COLOR: aux, gore end / 64, ramp lane right / 64)
// 1: a ramp (UV.x metres from its left edge; COLOR.r left shoulder / 8, COLOR.g lane / 8)
// 2: a street (UV.x metres from its left edge; COLOR.r width / 32)
uniform float mode = 0.0;
uniform float night = 0.0;
uniform float satin = 0.0;
uniform float wet = 0.0;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D fx_speck : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;
varying vec4 vc;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; vc = COLOR; }
float band(float x, float c, float hw) {
	float aa = fwidth(x) * 0.8 + 0.002;
	return 1.0 - smoothstep(hw - aa, hw + aa, abs(x - c));
}
float dash(float y, float period, float on) {
	float f = fract(y / period);
	float aa = fwidth(y / period) * 1.2 + 0.001;
	return smoothstep(0.0, aa, f) * (1.0 - smoothstep(on - aa, on, f));
}
void fragment() {
	float x = UV.x;
	float y = UV.y;
	float n1 = noise(wpos.xz * 0.21) * 0.55 + noise(wpos.xz * 1.6) * 0.3 + noise(wpos.xz * 9.0) * 0.15;
	vec3 c = base_col * (0.84 + 0.3 * n1);
	float s1 = texture(fx_speck, wpos.xz * 0.0244).g;
	float s3 = texture(fx_speck, wpos.xz * 0.0105 + 0.61).b;
	float s2 = texture(fx_speck, wpos.xz * 0.0068 + 0.37).b;
	c *= 1.0 + (s1 - 0.5) * 0.22 + (s3 - 0.5) * 0.26 + (s2 - 0.5) * 0.1;
	float white = 0.0;
	float yellow = 0.0;
	float rpm_w = 0.0;
	float rpm_y = 0.0;
	float travel = 1.0;   // in a travelled lane (the shoulders are paler, coarser)
	float tracks = 0.0;
	float oil = 0.0;
	float rumble = 0.0;
	float far_fade = 1.0 - smoothstep(0.08, 0.3, fwidth(y));
	if (mode < 0.5) {
		float aux = vc.r;
		float gl = vc.g * 64.0;
		float gr = vc.b * 64.0;
		yellow = band(x, 3.0, 0.075);
		for (int k = 1; k < 4; k++) {
			float lc = 3.0 + 3.7 * float(k);
			white += band(x, lc, 0.065) * dash(y, 12.0, 0.25);
			// raised reflectors in the gaps between dashes
			rpm_w += band(x, lc, 0.06) * dash(y + 4.5, 24.0, 0.0045) * far_fade;
		}
		rpm_y = band(x, 3.15, 0.06) * dash(y + 2.0, 24.0, 0.0045) * far_fade;
		// lane 4's right-hand line: wide dots along an aux lane, else the solid edge line
		float l4 = aux > 0.5 ? band(x, 17.8, 0.1) * dash(y, 3.6, 0.25) : band(x, 17.8, 0.075);
		white += l4;
		if (gl > 18.1) {
			// a gore: chevrons between the lane edge and the ramp lane's left line
			float inside = step(17.95, x) * step(x, gl - 0.1);
			float stripe = band(fract((y + (x - 17.8) * 1.4) / 7.0) * 7.0, 3.5, 0.32);
			white += inside * stripe;
			white += band(x, gl, 0.1);
		}
		if (gr > 18.5) {
			white += band(x, gr, 0.075);
		}
		float outer = max(gr, 17.8);
		travel = step(3.0, x) * step(x, outer);
		// rumble strips just outside both edge lines
		rumble = step(outer + 0.35, x) * step(x, outer + 0.75) + step(2.2, x) * step(x, 2.6);
		for (int k = 0; k < 5; k++) {
			float lc = 4.85 + 3.7 * float(k);
			float has = k < 4 ? 1.0 : step(0.5, aux);
			tracks += has * (band(x, lc - 0.88, 0.22) + band(x, lc + 0.88, 0.22));
			oil += has * band(x, lc, 0.28);
		}
	} else if (mode < 1.5) {
		float shl = vc.r * 8.0;
		float lane = vc.g * 8.0;
		yellow = band(x, shl + 0.08, 0.075);
		white = band(x, shl + lane - 0.08, 0.075);
		travel = step(shl, x) * step(x, shl + lane);
		rumble = step(shl + lane + 0.3, x) * step(x, shl + lane + 0.7) + step(shl - 0.6, x) * step(x, shl - 0.2);
		float lc = shl + lane * 0.5;
		tracks = band(x, lc - 0.88, 0.22) + band(x, lc + 0.88, 0.22);
		oil = band(x, lc, 0.28);
		rpm_y = band(x, shl + 0.08, 0.06) * dash(y, 24.0, 0.0045) * far_fade;
	} else {
		float w = vc.r * 32.0;
		float mid = w * 0.5;
		yellow = band(x, mid - 0.16, 0.06) + band(x, mid + 0.16, 0.06);
		white = band(x, 1.0, 0.07) + band(x, w - 1.0, 0.07);
		white += (band(x, mid - 3.7, 0.06) + band(x, mid + 3.7, 0.06)) * dash(y, 12.0, 0.25);
		travel = step(1.0, x) * step(x, w - 1.0);
		tracks = band(x, mid - 1.85 - 0.88, 0.22) + band(x, mid - 1.85 + 0.88, 0.22) + band(x, mid + 1.85 - 0.88, 0.22) + band(x, mid + 1.85 + 0.88, 0.22);
		// gutters: concrete
		float gut = 1.0 - step(0.6, x) * step(x, w - 0.6);
		c = mix(c, vec3(0.52, 0.5, 0.47) * (0.85 + 0.3 * n1), gut);
	}
	// shoulders: paler, coarser chip seal
	c = mix(c * 1.16 * (0.9 + 0.2 * s1), c, travel);
	// tyre-polished tracks and the oil drip line down the middle of each lane
	float blot = smoothstep(0.35, 0.8, texture(fx_speck, vec2(x * 0.11, y * 0.006)).g);
	c *= 1.0 - 0.1 * clamp(tracks, 0.0, 1.0) * travel;
	c *= 1.0 - (0.08 + 0.12 * blot) * clamp(oil, 0.0, 1.0) * travel;
	// repairs and cracks
	float patch_m = smoothstep(0.7, 0.72, noise(wpos.xz * 0.045 + 5.1)) * smoothstep(0.55, 0.6, noise(wpos.xz * 0.2 + 1.3));
	c = mix(c, c * 0.72, patch_m * 0.7);
	float crack = 1.0 - smoothstep(0.0, 0.012, abs(noise(wpos.xz * 0.35 + 9.0) - 0.5));
	c *= 1.0 - crack * 0.35 * smoothstep(0.55, 0.75, noise(wpos.xz * 0.07));
	// rumble grooves (milled across the shoulder)
	float groove = step(0.5, fract(y / 0.32));
	c *= 1.0 - rumble * groove * 0.2 * far_fade;
	// paint, a little worn where tyres cross it
	float wear = 0.82 + 0.18 * smoothstep(0.3, 0.7, texture(fx_speck, wpos.xz * 0.15).r);
	vec3 paint = mix(white_col, yellow_col, clamp(yellow, 0.0, 1.0));
	float pm = clamp(white + yellow, 0.0, 1.0) * wear;
	c = mix(c, paint * (0.9 + 0.1 * n1), pm);
	// raised markers: white on the lane lines, amber on the yellow line
	float rpm = clamp(rpm_w + rpm_y, 0.0, 1.0);
	vec3 rcol = mix(vec3(0.95), vec3(1.0, 0.62, 0.1), clamp(rpm_y, 0.0, 1.0));
	c = mix(c, rcol * 0.8, rpm);
	c *= mix(1.0, 0.55, wet);
	ALBEDO = c;
	ROUGHNESS = clamp(0.86 - 0.1 * n1 - 0.08 * tracks * travel - satin * 0.3 - pm * 0.15 - wet * 0.6, 0.08, 1.0);
	SPECULAR = 0.5 + 0.2 * wet;
	// after dark the glass beads in the paint and the reflectors throw the headlights back
	float facing = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 0.6);
	EMISSION = (paint * pm * 0.05 + rcol * rpm * 2.4) * night * (1.0 - facing * 0.5);
}
"""

## Concrete barriers, parapets, piers and decks. UV.y: metres along; UV.x: 0 at the foot .. 1 at
## the top of the barrier face (bigger for walls and piers).
const FW_CONCRETE := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 col : source_color = vec3(0.66, 0.65, 0.62);
uniform vec3 band_col : source_color = vec3(0.72, 0.38, 0.24);
uniform float band_on = 0.0;
uniform float joints = 6.0;
uniform float night = 0.0;
uniform float markers = 0.0;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float y = UV.y;
	float h = UV.x;
	float n = noise(wpos.xz * 0.6 + wpos.y * 0.8) * 0.6 + noise(wpos.xz * 4.0 + wpos.y * 3.0) * 0.4;
	vec3 c = col * (0.86 + 0.22 * n);
	// rain streaks down the face, grime at the foot, black tyre scuffs low down
	float streak = noise(vec2(y * 1.7, wpos.y * 0.05)) ;
	c *= 1.0 - 0.12 * smoothstep(0.55, 0.85, streak) * h;
	c *= mix(0.62, 1.0, smoothstep(0.0, 0.28, h));
	float scuff = smoothstep(0.62, 0.78, noise(vec2(y * 0.35, 3.0))) * (1.0 - smoothstep(0.1, 0.38, h));
	c = mix(c, vec3(0.08), scuff * 0.55 * step(h, 1.0));
	// joints every few metres
	float jf = fract(y / joints);
	float j = 1.0 - smoothstep(0.0, 0.01 * 6.0 / joints, min(jf, 1.0 - jf));
	c *= 1.0 - 0.3 * j;
	// a painted band (the flyover parapets)
	float bd = band_on * step(0.55, h) * step(h, 0.82);
	c = mix(c, band_col * (0.9 + 0.15 * n), bd);
	// reflectors on top of the barrier every 24 m
	float mk = markers * step(0.93, h) * step(h, 1.0) * step(fract(y / 24.0), 0.008);
	c = mix(c, vec3(1.0, 0.7, 0.2), mk);
	ALBEDO = c;
	ROUGHNESS = 0.88;
	EMISSION = c * night * 0.03 + vec3(1.0, 0.6, 0.15) * mk * night * 3.0;
}
"""

## Sound walls: block courses, pilasters, a Southwest band near the top. UV.y: metres along; UV.x: metres up.
const FW_SOUNDWALL := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 col : source_color = vec3(0.78, 0.68, 0.54);
uniform vec3 accent : source_color = vec3(0.68, 0.36, 0.24);
uniform vec3 accent2 : source_color = vec3(0.28, 0.55, 0.55);
uniform float night = 0.0;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
float hash(float p) { return fract(sin(p * 91.7) * 43758.5453); }
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float y = UV.y;
	float h = UV.x;
	float panel = floor(y / 7.2);
	vec3 c = col * (0.94 + 0.1 * hash(panel));
	float n = noise(wpos.xz * 2.5 + wpos.y * 2.0);
	c *= 0.9 + 0.16 * n;
	// split-face blocks
	float course = floor(h / 0.2);
	float bx = fract((y + mod(course, 2.0) * 0.2) / 0.4);
	float by = fract(h / 0.2);
	float mortar = (1.0 - smoothstep(0.0, 0.05, min(bx, 1.0 - bx))) + (1.0 - smoothstep(0.0, 0.08, min(by, 1.0 - by)));
	c *= 1.0 - 0.16 * clamp(mortar, 0.0, 1.0) * (1.0 - smoothstep(0.02, 0.08, fwidth(y)));
	// pilasters every panel
	float pf = fract(y / 7.2);
	float pil = step(pf, 0.07);
	c = mix(c, col * 1.08, pil);
	// the band: stepped diamonds in terracotta with a turquoise line
	float bz = step(2.9, h) * step(h, 3.5);
	float dx = abs(fract(y / 1.8) - 0.5) * 1.8;
	float dy = abs(h - 3.2);
	float dia = step(dx + dy * 1.6, 0.42);
	float stepd = step(abs(dx + dy * 1.6 - 0.6), 0.06);
	vec3 bandc = mix(col * 0.92, accent, dia);
	bandc = mix(bandc, accent2, stepd);
	c = mix(c, bandc, bz * (1.0 - pil));
	c = mix(c, col * 0.7, step(3.62, h) * step(h, 3.72));
	c *= mix(0.6, 1.0, smoothstep(0.0, 0.5, h));
	ALBEDO = c;
	ROUGHNESS = 0.92;
	EMISSION = c * night * 0.035;
}
"""

## Guide signs: green with a white border, retroreflective. UV: 0..1 over the face; UV2: its size in metres.
const FW_SIGN := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 col : source_color = vec3(0.0, 0.4, 0.22);
uniform vec3 border : source_color = vec3(0.95, 0.95, 0.92);
uniform float night = 0.0;
varying vec2 sz;
void vertex() { sz = UV2; }
void fragment() {
	vec2 m = UV * sz;
	float e = min(min(m.x, sz.x - m.x), min(m.y, sz.y - m.y));
	float b = step(0.07, e) * (1.0 - step(0.13, e));
	vec3 c = mix(col, border, b);
	ALBEDO = c;
	ROUGHNESS = 0.45;
	float facing = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * night * (0.08 + 0.5 * facing);
}
"""

## The two mountain ranges: rock and scrub by slope, haze by distance, no engine fog.
const FW_MOUNTAIN := """
shader_type spatial;
render_mode fog_disabled, cull_disabled;
uniform vec3 rock : source_color = vec3(0.56, 0.4, 0.3);
uniform vec3 scrub : source_color = vec3(0.42, 0.4, 0.28);
uniform vec3 haze : source_color = vec3(0.74, 0.84, 0.94);
uniform float haze_k = 0.00006;
uniform float night = 0.0;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying float dist;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	dist = length(wpos.xz - CAMERA_POSITION_WORLD.xz);
}
void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float n = noise(wpos.xz * 0.004) * 0.6 + noise(wpos.xz * 0.03) * 0.4;
	vec3 c = mix(scrub, rock, smoothstep(0.55, 0.85, 1.0 - wn.y + (n - 0.5) * 0.3));
	c *= 0.75 + 0.45 * n;
	// ridges catch the light, gullies stay dark
	c *= mix(0.7, 1.05, smoothstep(0.3, 0.7, noise(wpos.xz * 0.012 + 3.0)));
	float k = 1.0 - exp(-dist * haze_k);
	ALBEDO = mix(c, haze, k * 0.85);
	ROUGHNESS = 1.0;
	EMISSION = haze * k * mix(0.25, 0.05, night);
}
"""

const FW_ATTEN := """
shader_type spatial;
render_mode cull_disabled;
void fragment() {
	float s = step(0.5, fract((UV.x + UV.y) * 2.5));
	ALBEDO = mix(vec3(0.98, 0.78, 0.05), vec3(0.06), s);
	ROUGHNESS = 0.5;
}
"""


# ---------------------------------------------------------------- mesh accumulator
class Acc:
	var v := PackedVector3Array()
	var nm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c := PackedColorArray()
	var ix := PackedInt32Array()
	var has_uv2 := false
	var has_c := false

	## A strip between two lines of points (same count), across from a to b.
	func strip(a: PackedVector3Array, bb: PackedVector3Array, na: PackedVector3Array, nb: PackedVector3Array,
			ua: float, ub: float, vs: PackedFloat32Array, ca := PackedColorArray(), cb := PackedColorArray(),
			u2a := PackedVector2Array(), u2b := PackedVector2Array()) -> void:
		var base := v.size()
		var cnt := a.size()
		for k in cnt:
			v.append(a[k])
			v.append(bb[k])
			nm.append(na[k])
			nm.append(nb[k])
			uv.append(Vector2(ua, vs[k]))
			uv.append(Vector2(ub, vs[k]))
			if not ca.is_empty():
				has_c = true
				c.append(ca[k])
				c.append(cb[k])
			if not u2a.is_empty():
				has_uv2 = true
				uv2.append(u2a[k])
				uv2.append(u2b[k])
		for k in cnt - 1:
			var i0 := base + k * 2
			ix.append_array([i0, i0 + 2, i0 + 1, i0 + 1, i0 + 2, i0 + 3])

	func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nrm: Vector3, uvs: Array, size := Vector2.ZERO) -> void:
		var base := v.size()
		for k in 4:
			v.append([p0, p1, p2, p3][k])
			nm.append(nrm)
			uv.append(uvs[k])
			if size != Vector2.ZERO:
				has_uv2 = true
				uv2.append(size)
		ix.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	## An axis-aligned box in a frame (x across, y up, z along): centre, half sizes.
	func box(xf: Transform3D, hs: Vector3, uscale := 1.0) -> void:
		var faces := [
			[Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)], [Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
			[Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 1, 0)], [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
			[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)], [Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
		]
		for f in faces:
			var nn: Vector3 = f[0]
			var t1: Vector3 = f[1]
			var t2: Vector3 = f[2]
			var cc := nn * hs
			var e1 := t1 * hs
			var e2 := t2 * hs
			var wn := (xf.basis * nn).normalized()
			var a0 := xf * (cc - e1 - e2)
			var a1 := xf * (cc + e1 - e2)
			var a2 := xf * (cc + e1 + e2)
			var a3 := xf * (cc - e1 + e2)
			var lw := (e1 * 2.0).length() * uscale
			var lh := (e2 * 2.0).length() * uscale
			quad(a0, a1, a2, a3, wn, [Vector2(0, 0), Vector2(0, lw), Vector2(lh, lw), Vector2(lh, 0)])

	func empty() -> bool:
		return ix.is_empty()

	func arrays() -> Array:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nm
		arr[Mesh.ARRAY_TEX_UV] = uv
		if has_uv2:
			arr[Mesh.ARRAY_TEX_UV2] = uv2
		if has_c:
			arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = ix
		return arr


## Pieces of the same stuff along one stretch share a mesh (one draw): key = what, which chunk.
var _accs := {}
func _acc(what: String, k: int) -> Acc:
	var key := "%s|%d" % [what, int(_i(k) / CHUNK)]
	if not _accs.has(key):
		_accs[key] = Acc.new()
	return _accs[key]


func _flush_accs() -> void:
	for key in _accs:
		var what: String = key.get_slice("|", 0)
		var acc: Acc = _accs[key]
		match what:
			"concrete":
				_commit(acc, mats.concrete, wall_body, true, NEAR_FAR + 400.0, "Barrier")
			"wall":
				_commit(acc, mats.wall, wall_body, true, NEAR_FAR + 300.0, "SoundWall")
			"verge":
				_commit(acc, b.mats.ground, null, false, NEAR_FAR, "Verge")
	_accs.clear()


func _commit(acc: Acc, mat: Material, body: StaticBody3D = null, shadows := false, far := 0.0, nm := "") -> MeshInstance3D:
	if acc.empty():
		return null
	var arr := acc.arrays()
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	if nm != "":
		mi.name = nm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (shadows and q >= 1) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if far > 0.0:
		mi.visibility_range_end = far
		mi.visibility_range_end_margin = far * 0.05
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	b.add_child(mi)
	if body:
		# the collision shape from the mesh itself, built natively (a loop here over a million
		# indices was most of the build time)
		var cs := CollisionShape3D.new()
		var sh := am.create_trimesh_shape()
		sh.backface_collision = true
		cs.shape = sh
		body.add_child(cs)
	return mi


# ---------------------------------------------------------------- setup
func build(builder) -> void:
	b = builder
	track = b.track
	fw = track.fw
	n = track.n
	step = track.step
	q = b.quality
	night = b.night
	rng.seed = 151
	bank = PackedFloat32Array(fw.bank)
	side_a = fw.side_a
	side_b = fw.side_b
	lane_c = fw.lane_c
	edge = float(fw.edge)
	half = float(fw.half)
	med = float(fw.med)
	in_sh = float(fw.in_sh)
	_materials()
	road_body = b._static_body(0)
	road_body.name = "FreewayRoad"
	wall_body = b._static_body(0)
	wall_body.name = "FreewayWalls"
	var tm := [Time.get_ticks_msec()]
	var parts := []
	var lap := func(nm: String):
		var now := Time.get_ticks_msec()
		parts.append("%s %d" % [nm, now - int(tm[0])])
		tm[0] = now
	_index_keepoff()
	lap.call("keep")
	_carriageways()
	lap.call("road")
	_median()
	_outer()
	_flush_accs()
	lap.call("barriers")
	for ic in fw.ics:
		_interchange(ic)
	lap.call("ramps")
	for br in fw.bridges:
		_bridge(br)
	lap.call("bridges")
	_signs()
	lap.call("signs")
	_lamps()
	_landscape()
	lap.call("landscape")
	_city()
	_city_lights()
	lap.call("city")
	_far()
	lap.call("far")
	print("FREEWAY built (ms) %s, %d signs" % [", ".join(parts), sign_count])


func _shader(code: String, params: Dictionary = {}, cel := true) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = Toon.code(code, cel) if cel else code
	var m := ShaderMaterial.new()
	m.shader = sh
	Shaders.bind_noise(m, code)
	if code.contains("fx_noise"):
		m.set_shader_parameter("fx_noise", Shaders.noise_tex())
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _materials() -> void:
	var nf := 1.0 if night else 0.0
	var satin := 1.0 if night else (0.5 if b.dusk else 0.0)
	mats.road = _shader(Toon.code(FW_ROAD, false), {"night": nf, "satin": satin, "mode": 0.0}, false)
	mats.ramp = _shader(Toon.code(FW_ROAD, false), {"night": nf, "satin": satin, "mode": 1.0}, false)
	mats.street = _shader(Toon.code(FW_ROAD, false), {"night": nf, "satin": satin, "mode": 2.0, "base_col": Color(0.2, 0.2, 0.205)}, false)
	mats.concrete = _shader(FW_CONCRETE, {"night": nf, "markers": 1.0})
	mats.parapet = _shader(FW_CONCRETE, {"night": nf, "band_on": 1.0, "markers": 1.0})
	mats.deck = _shader(FW_CONCRETE, {"night": nf, "joints": 30.0, "col": Color(0.6, 0.59, 0.56)})
	mats.wall = _shader(FW_SOUNDWALL, {"night": nf})
	mats.sign = _shader(FW_SIGN, {"night": nf})
	mats.sign_white = _shader(FW_SIGN, {"night": nf, "col": Color(0.95, 0.95, 0.93), "border": Color(0.05, 0.05, 0.05)})
	mats.sign_yellow = _shader(FW_SIGN, {"night": nf, "col": Color(0.98, 0.78, 0.1), "border": Color(0.05, 0.05, 0.05)})
	mats.sign_black = _shader(FW_SIGN, {"night": nf, "col": Color(0.04, 0.04, 0.04), "border": Color(0.04, 0.04, 0.04)})
	mats.atten = _shader(FW_ATTEN)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.6)
	steel.metallic = 0.6
	steel.roughness = 0.45
	Toon.std(steel, false)
	mats.steel = steel
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.2, 0.22, 0.24)
	dark.metallic = 0.4
	dark.roughness = 0.55
	Toon.std(dark, false)
	mats.dark = dark
	var girder := StandardMaterial3D.new()
	girder.albedo_color = Color(0.22, 0.32, 0.36)
	girder.metallic = 0.5
	girder.roughness = 0.5
	Toon.std(girder, false)
	mats.girder = girder
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.94, 0.94, 0.92)
	white.roughness = 0.5
	white.emission_enabled = night
	white.emission = Color(0.94, 0.94, 0.92)
	white.emission_energy_multiplier = 0.35
	mats.white = white
	for nm in ["city_warm", "city_cool"]:
		var cm := StandardMaterial3D.new()
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cm.albedo_color = Color(1.0, 0.72, 0.38) * 3.2 if nm == "city_warm" else Color(0.75, 0.88, 1.0) * 2.6
		mats[nm] = cm
	var ballast := StandardMaterial3D.new()
	ballast.albedo_color = Color(0.42, 0.38, 0.34)
	ballast.roughness = 1.0
	Toon.std(ballast, false)
	mats.ballast = ballast


# ---------------------------------------------------------------- geometry helpers
func _i(k: int) -> int:
	return ((k % n) + n) % n


## The road surface at centreline sample i, w metres to the right, h above it.
func at(i: int, w: float, h := 0.0) -> Vector3:
	var j := _i(i)
	return track.pts[j] + track.right[j] * w + Vector3(0, -bank[j] * w + h, 0)


func _up(i: int) -> Vector3:
	var j := _i(i)
	return (Vector3.UP + track.right[j] * bank[j]).normalized()


func side_row(side: float, i: int) -> Array:
	return side_a[_i(i)] if side > 0.0 else side_b[_i(i)]


func outer_w(side: float, i: int) -> float:
	return float(side_row(side, i)[3])


## Offset of a world point from the freeway: [nearest sample, signed metres to the right].
func off(p: Vector3) -> Array:
	var i: int = track.nearest(p, 4)
	return [i, (p - track.pts[i]).dot(track.right[i])]


func _keep_add(p: Vector3, r: float) -> void:
	var k := Vector2i(floori(p.x / KEEP_CELL), floori(p.z / KEEP_CELL))
	if not _keep.has(k):
		_keep[k] = []
	_keep[k].append(Vector4(p.x, p.z, r, 0))


## True when nothing kept clear is within `r` of p.
func free_at(p: Vector3, r: float) -> bool:
	var k := Vector2i(floori(p.x / KEEP_CELL), floori(p.z / KEEP_CELL))
	var reach := int(ceil((r + 40.0) / KEEP_CELL))
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var kk := Vector2i(k.x + dx, k.y + dz)
			if not _keep.has(kk):
				continue
			for e: Vector4 in _keep[kk]:
				var d := Vector2(p.x - e.x, p.z - e.y).length()
				if d < e.z + r:
					return false
	return true


func _index_keepoff() -> void:
	for i in range(0, n, 6):
		_keep_add(track.pts[i], half + 9.0)
	for ic in fw.ics:
		for key in ["east", "west"]:
			for k in range(0, (ic[key] as Array).size(), 4):
				var r: Array = ic[key][k]
				_keep_add(Vector3(r[0], r[1], r[2]), 9.0)
	for br in fw.bridges:
		var c: Vector3 = track.pts[int(br.i)]
		var ax := _bridge_axis(br)
		var L := float(br.len) * 0.5 + 260.0
		var t := -L
		while t <= L:
			_keep_add(c + ax * t, float(br.w) * 0.5 + 5.0)
			t += 12.0


# ---------------------------------------------------------------- carriageways
func _carriageways() -> void:
	var c0 := 0
	while c0 < n:
		var c1 := mini(c0 + CHUNK, n)
		var acc := Acc.new()
		for side in [1.0, -1.0]:
			var A := PackedVector3Array()
			var B := PackedVector3Array()
			var NA := PackedVector3Array()
			var vs := PackedFloat32Array()
			var ca := PackedColorArray()
			var cb := PackedColorArray()
			var ua := med
			for k in range(c0, c1 + 1):
				var i := _i(k)
				var row := side_row(side, i)
				var ow := float(row[3])
				var col := Color(float(row[0]), float(row[1]) / 64.0, float(row[2]) / 64.0, 1.0)
				# a ramp's own road takes over at the gore: step the edge in where the width jumps
				if k > c0:
					var pw := outer_w(side, k - 1)
					if absf(ow - pw) > 1.5:
						var nw := minf(ow, pw)
						var nrow := row if ow < pw else side_row(side, k - 1)
						var ncol := Color(float(nrow[0]), float(nrow[1]) / 64.0, float(nrow[2]) / 64.0, 1.0)
						var kk := k - 1 if ow < pw else k
						# a duplicate row at the narrow width closes the wide part square
						A.append(at(kk, side * med))
						B.append(at(kk, side * nw))
						NA.append(_up(kk))
						vs.append(kk * step)
						ca.append(ncol)
						cb.append(ncol)
				A.append(at(k, side * med))
				B.append(at(k, side * ow))
				NA.append(_up(k))
				vs.append(k * step)
				ca.append(col)
				cb.append(col)
			# the strip's lateral UV: metres from the centreline (both ends of a row share the colour)
			var acc_s := Acc.new()
			if side > 0.0:
				_strip_lat(acc, A, B, NA, vs, ca, side)
			else:
				_strip_lat(acc, B, A, NA, vs, ca, side)
		_commit(acc, mats.road, road_body, false, ROAD_FAR, "Freeway")
		c0 = c1


## A carriageway strip whose UV.x is each vertex's distance from the centreline.
func _strip_lat(acc: Acc, left: PackedVector3Array, right: PackedVector3Array, nrm: PackedVector3Array, vs: PackedFloat32Array, cols: PackedColorArray, side: float) -> void:
	var base := acc.v.size()
	var cnt := left.size()
	for k in cnt:
		for p: Vector3 in [left[k], right[k]]:
			acc.v.append(p)
			acc.nm.append(nrm[k])
			var lat := absf(off_fast(p, vs[k]))
			acc.uv.append(Vector2(lat, vs[k]))
			acc.c.append(cols[k])
	acc.has_c = true
	for k in cnt - 1:
		var i0 := base + k * 2
		acc.ix.append_array([i0, i0 + 2, i0 + 1, i0 + 1, i0 + 2, i0 + 3])


## Lateral distance of p from the centreline sample at distance s (no search).
func off_fast(p: Vector3, s: float) -> float:
	var i := _i(int(round(s / step)))
	return (p - track.pts[i]).dot(track.right[i])


# ---------------------------------------------------------------- barriers
## F-shape barrier face, from the road outward: [out, up] (32 in tall, 6 in top)
const F_FACE := [Vector2(0.0, 0.0), Vector2(0.0, 0.075), Vector2(0.1, 0.33), Vector2(0.23, 0.81)]


## Extrude a profile ([out, up] in metres; out is along `outdir`) along a line of base points.
## uv.x runs 0..1 over the profile's length scaled by `uh`; uv.y metres along.
func _extrude(acc: Acc, base: PackedVector3Array, outdir: PackedVector3Array, ups: PackedVector3Array, vs: PackedFloat32Array, prof: Array, uh := 0.81) -> void:
	var total := 0.0
	var lens := [0.0]
	for k in range(1, prof.size()):
		total += (prof[k] as Vector2).distance_to(prof[k - 1])
		lens.append(total)
	for s in range(prof.size() - 1):
		var p0: Vector2 = prof[s]
		var p1: Vector2 = prof[s + 1]
		var A := PackedVector3Array()
		var B := PackedVector3Array()
		var NA := PackedVector3Array()
		var d := p1 - p0
		for k in base.size():
			var o: Vector3 = outdir[k]
			var u: Vector3 = ups[k]
			A.append(base[k] + o * p0.x + u * p0.y)
			B.append(base[k] + o * p1.x + u * p1.y)
			# normal: the profile segment's outward side, turned toward the road (-out) for faces
			var nn := (u * -d.x + o * d.y).normalized()
			NA.append(nn)
		acc.strip(A, B, NA, NA, float(lens[s]) / uh, float(lens[s + 1]) / uh, vs)


func _median() -> void:
	var prof := []
	for p in F_FACE:
		prof.append(Vector2(-0.305 + p.x, p.y))
	var back := []
	for k in range(F_FACE.size() - 1, -1, -1):
		back.append(Vector2(0.305 - F_FACE[k].x, F_FACE[k].y))
	prof.append_array(back)
	var c0 := 0
	while c0 < n:
		var c1 := mini(c0 + CHUNK, n)
		var acc := Acc.new()
		var base := PackedVector3Array()
		var outd := PackedVector3Array()
		var ups := PackedVector3Array()
		var vs := PackedFloat32Array()
		# every 4 m is plenty for a barrier on bends of 800 m and more
		var ks := range(c0, c1 + 1, 2)
		if ks[ks.size() - 1] != c1:
			ks.append(c1)
		for k in ks:
			base.append(at(k, 0.0, -0.02))
			outd.append(track.right[_i(k)])
			ups.append(Vector3.UP)
			vs.append(k * step)
		_extrude(_acc("concrete", c0), base, outd, ups, vs, prof, 2.0 * 0.81)
		c0 = c1


## Whether the outside of a side at sample i has a sound wall (homes close by, away from the interchanges).
var _wall_kind := {}
func _sound_wall(side: float, i: int) -> bool:
	var key := int(side) * 100000 + int(i / 40)
	if _wall_kind.has(key):
		return _wall_kind[key]
	var on := false
	var p := at(i, side * 140.0)
	for d in fw.districts:
		if str(d.kind) == "suburb" and Vector2(p.x - float(d.x), p.z - float(d.z)).length() < float(d.r) + 120.0:
			on = true
	for ic in fw.ics:
		var dd: int = absi((i - int(ic.i) + n / 2) % n - n / 2)
		if dd * step < 820.0:
			on = false
	for br in fw.bridges:
		var dd: int = absi((i - int(br.i) + n / 2) % n - n / 2)
		if dd * step < 40.0:
			on = false
	_wall_kind[key] = on
	return on


func _outer() -> void:
	for side in [1.0, -1.0]:
		# runs of the outside barrier, broken where a ramp's own barrier takes over
		var runs: Array = []
		var cur: Array = []
		for k in n + 1:
			if k > 0 and absf(outer_w(side, k) - outer_w(side, k - 1)) > 1.5:
				runs.append(cur)
				cur = []
			cur.append(k)
		runs.append(cur)
		# the first and last runs meet across the loop's start
		if runs.size() > 1:
			var last: Array = runs.pop_back()
			last.append_array(runs[0])
			runs[0] = last
		for run: Array in runs:
			# where a ramp's road takes over, the narrow run reaches back one sample (at its own
			# width) to meet the cap across the gore nose, so no slot opens between the two
			var wov := {}
			var k0: int = run[0]
			var k1: int = run[run.size() - 1]
			var nose0 := absf(outer_w(side, k0) - outer_w(side, k0 - 1)) > 1.5 and outer_w(side, k0 - 1) > outer_w(side, k0)
			var nose1 := absf(outer_w(side, k1 + 1) - outer_w(side, k1)) > 1.5 and outer_w(side, k1 + 1) > outer_w(side, k1)
			if nose0:
				wov[k0 - 1] = outer_w(side, k0)
				run.push_front(k0 - 1)
			if nose1:
				wov[k1 + 1] = outer_w(side, k1)
				run.append(k1 + 1)
			var c := 0
			while c < run.size() - 1:
				var c1 := mini(c + CHUNK, run.size() - 1)
				# every other sample (4 m), keeping the run's ends exact
				var part: Array = []
				for m in range(c, c1 + 1, 2):
					part.append(run[m])
				if part[part.size() - 1] != run[c1]:
					part.append(run[c1])
				_barrier_chunk(side, part, wov)
				c = c1
			# the gore noses: a barrier across from this run to the ramp's own parapet, with a
			# crash cushion in front where traffic meets it head on (the exit nose)
			if nose0:
				_gore_cap(k0 - 1, side, 1.0 if side > 0.0 else 0.0)
			if nose1:
				_gore_cap(k1 + 1, side, -1.0 if side < 0.0 else 0.0)


## A barrier across the gore at sample k (the last wide sample), from the outer barrier line to
## the ramp's left parapet; `dir` +1/-1 puts a cushion in front facing traffic, 0 none.
func _gore_cap(k: int, side: float, dir: float) -> void:
	var i := _i(k)
	var r: Vector3 = track.right[i] * side
	var f: Vector3 = track.fwd[i]
	var w0 := float(fw.half) + 0.3
	var w1 := float(side_row(side, k)[1]) - 0.4
	var p0 := at(k, side * w0)
	var p1 := at(k, side * w1)
	var mid := (p0 + p1) * 0.5
	var hw := (w1 - w0) * 0.5 + 0.2
	var acc := _acc("concrete", k)
	var bs := Basis(r, Vector3.UP, r.cross(Vector3.UP))
	acc.box(Transform3D(bs, mid + Vector3(0, 0.36, 0)), Vector3(hw, 0.42, 0.3), 1.0)
	if dir != 0.0:
		var ca := Acc.new()
		var fd := f * dir
		var xf := Transform3D(bs, mid - fd * 2.5 + Vector3(0, 0.45, 0))
		ca.box(xf, Vector3(minf(hw, 1.1), 0.45, 2.2), 0.5)
		_commit(ca, mats.atten, wall_body, true, 500.0, "Cushion")


func _barrier_chunk(side: float, ks: Array, wov := {}) -> void:
	var acc := _acc("concrete", int(ks[0]))
	var wacc := _acc("wall", int(ks[0]))
	var verge := _acc("verge", int(ks[0]))
	var base := PackedVector3Array()
	var outd := PackedVector3Array()
	var ups := PackedVector3Array()
	var vs := PackedFloat32Array()
	var tall := false
	var walls := []
	for k: int in ks:
		var w := float(wov.get(k, outer_w(side, k))) + 0.3
		base.append(at(k, side * w, -0.02))
		outd.append(track.right[_i(k)] * side)
		ups.append(Vector3.UP)
		vs.append(k * step)
		walls.append(_sound_wall(side, k))
	var prof := F_FACE.duplicate()
	prof.append(Vector2(0.38, 0.81))
	prof.append(Vector2(0.38, -0.6))
	_extrude(acc, base, outd, ups, vs, prof, 0.81)
	# the sound wall on top, in runs
	var k := 0
	while k < ks.size():
		if not walls[k]:
			k += 1
			continue
		var j := k
		while j < ks.size() - 1 and walls[j + 1]:
			j += 1
		if j > k:
			var bs := PackedVector3Array()
			var od := PackedVector3Array()
			var up := PackedVector3Array()
			var v2 := PackedFloat32Array()
			for m in range(k, j + 1):
				bs.append(base[m] + outd[m] * 0.14 + Vector3(0, 0.81, 0))
				od.append(outd[m])
				up.append(Vector3.UP)
				v2.append(vs[m])
			# road face, cap, back face: UV.x in metres up the wall (from the barrier top)
			_extrude(wacc, bs, od, up, v2, [Vector2(0.0, 0.0), Vector2(0.0, 3.4), Vector2(0.05, 3.55), Vector2(0.27, 3.55), Vector2(0.27, 3.4), Vector2(0.24, 0.0), Vector2(0.24, -1.4)], 1.0)
		k = j + 1
	# the verge behind: out and down to the ground
	var A := PackedVector3Array()
	var B := PackedVector3Array()
	var NA := PackedVector3Array()
	for m in base.size():
		var p0: Vector3 = base[m] + outd[m] * 0.38
		var p1: Vector3 = p0 + outd[m] * 10.0
		p1.y = minf(b.ground_h(p1), p0.y - 0.1)
		p0.y -= 0.1
		A.append(p0)
		B.append(p1)
		NA.append(Vector3.UP)
	if side > 0.0:
		verge.strip(A, B, NA, NA, 0.0, 1.0, vs)
	else:
		verge.strip(B, A, NA, NA, 1.0, 0.0, vs)


# ---------------------------------------------------------------- interchanges
func _interchange(ic: Dictionary) -> void:
	var xsw := float(fw.x_switch)
	for key in ["east", "west"]:
		var rows: Array = ic[key]
		# the ramp's own road: from the gore on, round, and back to the other gore
		var k0 := 0
		while k0 < rows.size() and float(rows[k0][7]) >= 0.0 and float(rows[k0][7]) < xsw:
			k0 += 1
		var k1 := rows.size() - 1
		while k1 > 0 and float(rows[k1][7]) >= 0.0 and float(rows[k1][7]) < xsw:
			k1 -= 1
		# overlap the carriageway's wide part by two rows (4 m), so the surface and the
		# barriers run on without a slot where one ends and the other begins
		k0 = maxi(k0 - 2, 0)
		k1 = mini(k1 + 2, rows.size() - 1)
		var pts := PackedVector3Array()
		var rights := PackedVector3Array()
		var info: Array = []
		for k in range(k0, k1 + 1):
			var r: Array = rows[k]
			pts.append(Vector3(r[0], r[1], r[2]))
			info.append(r)
		for k in pts.size():
			var a: Vector3 = pts[maxi(k - 1, 0)]
			var c: Vector3 = pts[mini(k + 1, pts.size() - 1)]
			var f := Vector3(c.x - a.x, 0, c.z - a.z).normalized()
			rights.append(f.cross(Vector3.UP).normalized())
		ramp_roads.append({"pts": pts, "half": 5.0})
		_ramp(pts, rights, info, str(ic.name), int(ic.num))


func _ramp(pts: PackedVector3Array, rights: PackedVector3Array, info: Array, name: String, num: int) -> void:
	var cnt := pts.size()
	var c0 := 0
	var s_acc := 0.0
	var vs_all := PackedFloat32Array()
	for k in cnt:
		if k > 0:
			s_acc += pts[k].distance_to(pts[k - 1])
		vs_all.append(s_acc)
	# geometry per row: left and right road edges (bank: right side up on the turn)
	var L := PackedVector3Array()
	var R := PackedVector3Array()
	var NN := PackedVector3Array()
	var hg := PackedFloat32Array()
	for k in cnt:
		var r: Array = info[k]
		var lane := float(r[3])
		var shl := float(r[4])
		var shr := float(r[5])
		var bk := float(r[6])
		var lw := lane * 0.5 + shl
		var rw := lane * 0.5 + shr
		var p: Vector3 = pts[k] + Vector3(0, 0.012, 0)
		L.append(p - rights[k] * lw + Vector3(0, -bk * lw, 0))
		R.append(p + rights[k] * rw + Vector3(0, bk * rw, 0))
		NN.append((Vector3.UP - rights[k] * bk).normalized())
		hg.append(pts[k].y - b.ground_h(pts[k]))
	while c0 < cnt - 1:
		var c1 := mini(c0 + CHUNK, cnt - 1)
		var road := Acc.new()
		var par := Acc.new()
		var deck := Acc.new()
		var verge := Acc.new()
		var A := PackedVector3Array()
		var B := PackedVector3Array()
		var NA := PackedVector3Array()
		var vs := PackedFloat32Array()
		var ca := PackedColorArray()
		for k in range(c0, c1 + 1):
			A.append(L[k])
			B.append(R[k])
			NA.append(NN[k])
			vs.append(vs_all[k])
			var r: Array = info[k]
			ca.append(Color(float(r[4]) / 8.0, float(r[3]) / 8.0, 0, 1))
		# UV.x metres across from the left edge
		var base := road.v.size()
		for m in A.size():
			road.v.append(A[m])
			road.v.append(B[m])
			road.nm.append(NA[m])
			road.nm.append(NA[m])
			road.uv.append(Vector2(0.0, vs[m]))
			road.uv.append(Vector2(A[m].distance_to(B[m]), vs[m]))
			road.c.append(ca[m])
			road.c.append(ca[m])
		road.has_c = true
		for m in A.size() - 1:
			var i0 := base + m * 2
			road.ix.append_array([i0, i0 + 2, i0 + 1, i0 + 1, i0 + 2, i0 + 3])
		_commit(road, mats.ramp, road_body, false, ROAD_FAR, "Ramp")
		# parapets both sides (face toward the road), the deck under, the verges where it's low
		for sd in [-1.0, 1.0]:
			var bs := PackedVector3Array()
			var od := PackedVector3Array()
			var up := PackedVector3Array()
			var v2 := PackedFloat32Array()
			for k in range(c0, c1 + 1):
				var e: Vector3 = R[k] if sd > 0.0 else L[k]
				bs.append(e + rights[k] * sd * 0.25 - Vector3(0, 0.02, 0))
				od.append(rights[k] * sd)
				up.append(Vector3.UP)
				v2.append(vs_all[k])
			var prof := F_FACE.duplicate()
			prof.append(Vector2(0.38, 0.81))
			prof.append(Vector2(0.38, -0.25))
			_extrude(par, bs, od, up, v2, prof, 0.81)
			# deck fascia and verge
			var DA := PackedVector3Array()
			var DB := PackedVector3Array()
			var DN := PackedVector3Array()
			for k in range(c0, c1 + 1):
				var e: Vector3 = (R[k] if sd > 0.0 else L[k]) + rights[k] * sd * 0.63
				DA.append(e - Vector3(0, 0.25, 0))
				DB.append(e - Vector3(0, 1.55, 0))
				DN.append(rights[k] * sd)
			deck.strip(DA, DB, DN, DN, 0.0, 1.6, v2)
			# an earth slope only where the ramp is low (on embankment); up high it is a bridge
			var k := c0
			while k <= c1:
				if hg[k] > 2.4:
					k += 1
					continue
				var GA := PackedVector3Array()
				var GB := PackedVector3Array()
				var GN := PackedVector3Array()
				var gv := PackedFloat32Array()
				while k <= c1 and hg[k] <= 2.4:
					var e: Vector3 = (R[k] if sd > 0.0 else L[k]) + rights[k] * sd * 0.63
					var g: Vector3 = e + rights[k] * sd * clampf(hg[k] * 2.4, 1.2, 6.0)
					g.y = minf(b.ground_h(g), e.y - 0.3)
					GA.append(e - Vector3(0, 0.25, 0))
					GB.append(g)
					GN.append(Vector3.UP)
					gv.append(vs_all[k])
					k += 1
				if GA.size() > 1:
					if sd > 0.0:
						verge.strip(GA, GB, GN, GN, 0.0, 1.0, gv)
					else:
						verge.strip(GB, GA, GN, GN, 1.0, 0.0, gv)
		# deck soffit
		var SA := PackedVector3Array()
		var SB := PackedVector3Array()
		var SN := PackedVector3Array()
		var v3 := PackedFloat32Array()
		for k in range(c0, c1 + 1):
			SA.append(L[k] - rights[k] * 0.63 - Vector3(0, 1.55, 0))
			SB.append(R[k] + rights[k] * 0.63 - Vector3(0, 1.55, 0))
			SN.append(Vector3.DOWN)
			v3.append(vs_all[k])
		deck.strip(SB, SA, SN, SN, 0.0, 1.0, v3)
		_commit(par, mats.parapet, wall_body, true, NEAR_FAR, "Parapet")
		_commit(deck, mats.deck, null, true, NEAR_FAR + 400.0, "Deck")
		_commit(verge, b.mats.ground, null, false, NEAR_FAR, "RampVerge")
		c0 = c1
	# piers, about every 32 m where the deck is up (never on a carriageway)
	var piers := Acc.new()
	# abutments: a wall across the end of the embankment where the bridge begins
	for k in range(1, cnt):
		if (hg[k] > 2.4) != (hg[k - 1] > 2.4):
			var p0: Vector3 = pts[k]
			var gy0: float = b.ground_h(p0)
			var top0 := p0.y - 0.2
			var f0 := rights[k].cross(Vector3.UP)
			var wd := L[k].distance_to(R[k]) * 0.5 + 0.9
			var xf0 := Transform3D(Basis(rights[k], Vector3.UP, f0), Vector3((L[k].x + R[k].x) * 0.5, (gy0 + top0) * 0.5 - 0.3, (L[k].z + R[k].z) * 0.5))
			piers.box(xf0, Vector3(wd, (top0 - gy0) * 0.5 + 0.3, 1.2), 0.4)
	var next_s := 16.0
	for k in cnt:
		if vs_all[k] < next_s:
			continue
		next_s = vs_all[k] + 32.0
		if hg[k] < 2.6:
			continue
		var p: Vector3 = pts[k]
		var o := off(p)
		var w := absf(float(o[1]))
		if w > 0.45 and w < half + 4.0:
			next_s = vs_all[k] + 4.0
			continue
		var gy: float = b.ground_h(p)
		var top := p.y - 1.55
		var f := rights[k].cross(Vector3.UP)
		var xf := Transform3D(Basis(rights[k], Vector3.UP, f), Vector3(p.x, (gy + top) * 0.5, p.z))
		var thin := 0.4 if w <= 0.45 else 0.8
		piers.box(xf, Vector3(thin, (top - gy) * 0.5 + 0.2, 0.75), 0.4)
		# a hammerhead cap
		piers.box(Transform3D(xf.basis, Vector3(p.x, top - 0.6, p.z)), Vector3(3.2, 0.6, 0.9), 0.4)
	_commit(piers, mats.deck, wall_body, true, NEAR_FAR + 400.0, "Piers")


# ---------------------------------------------------------------- bridges over the freeway
func _bridge_axis(br: Dictionary) -> Vector3:
	var r: Vector3 = track.right[int(br.i)]
	return r.rotated(Vector3.UP, deg_to_rad(float(br.skew)))


func _bridge(br: Dictionary) -> void:
	var i := int(br.i)
	var c: Vector3 = track.pts[i]
	var ax := _bridge_axis(br)
	var f := ax.cross(Vector3.UP).normalized()
	var L := float(br.len) * 0.5
	var top := float(br.h)
	var w := float(br.w)
	var kind := str(br.kind)
	var span := 31.0
	var pts := PackedVector3Array()
	var vs := PackedFloat32Array()
	var t := -L - (220.0 if kind == "street" else 0.0)
	var t_end := L + (220.0 if kind == "street" else 0.0)
	while t <= t_end + 0.01:
		var p: Vector3 = c + ax * t
		var gy: float = b.ground_h(p)
		var y := top
		var at_ := absf(t)
		if at_ > span:
			var k := clampf((at_ - span) / (L - span), 0.0, 1.0)
			y = lerpf(top, maxf(gy + 0.08, -0.35), k * k * (3.0 - 2.0 * k))
		if at_ > L:
			y = maxf(gy + 0.08, -0.35)
		pts.append(Vector3(p.x, y, p.z))
		vs.append(t)
		t += 4.0
	var road := Acc.new()
	var A := PackedVector3Array()
	var B := PackedVector3Array()
	var NA := PackedVector3Array()
	var ca := PackedColorArray()
	for p in pts:
		A.append(p - f * w * 0.5)
		B.append(p + f * w * 0.5)
		NA.append(Vector3.UP)
		ca.append(Color(w / 32.0, 0, 0, 1))
	if kind == "street":
		var base := road.v.size()
		for m in A.size():
			road.v.append(A[m])
			road.v.append(B[m])
			road.nm.append(Vector3.UP)
			road.nm.append(Vector3.UP)
			road.uv.append(Vector2(0.0, vs[m]))
			road.uv.append(Vector2(w, vs[m]))
			road.c.append(ca[m])
			road.c.append(ca[m])
		road.has_c = true
		for m in A.size() - 1:
			var i0 := base + m * 2
			road.ix.append_array([i0, i0 + 2, i0 + 1, i0 + 1, i0 + 2, i0 + 3])
		_commit(road, mats.street, road_body, false, NEAR_FAR + 600.0, "Street")
		ramp_roads.append({"pts": pts, "half": w * 0.5, "street": true, "w": w})
	else:
		road.strip(A, B, NA, NA, 0.0, 1.0, vs)
		_commit(road, mats.ballast if kind == "rail" else mats.deck, road_body, false, NEAR_FAR, "BridgeTop")
	# the structure: deck slab where it is up, parapets, fence, piers at the median and beyond the shoulders
	var deck := Acc.new()
	var par := Acc.new()
	var steel := Acc.new()
	var verge := Acc.new()
	for sd in [-1.0, 1.0]:
		var DA := PackedVector3Array()
		var DB := PackedVector3Array()
		var DN := PackedVector3Array()
		var PB := PackedVector3Array()
		var PO := PackedVector3Array()
		var PU := PackedVector3Array()
		var pv := PackedFloat32Array()
		var GA := PackedVector3Array()
		var GB := PackedVector3Array()
		var GN := PackedVector3Array()
		var gv := PackedFloat32Array()
		for m in pts.size():
			var e: Vector3 = pts[m] + f * sd * w * 0.5
			if absf(vs[m]) <= L:
				PB.append(e)
				PO.append(f * sd)
				PU.append(Vector3.UP)
				pv.append(vs[m])
			if absf(vs[m]) <= span + 1.0:
				DA.append(e + f * sd * 0.3 - Vector3(0, 0.05, 0))
				DB.append(e + f * sd * 0.3 - Vector3(0, 1.7, 0))
				DN.append(f * sd)
			elif absf(vs[m]) <= L + 4.0:
				# approach: a retaining wall down to the ground
				GA.append(e + f * sd * 0.3)
				var g: Vector3 = e + f * sd * 0.3
				g.y = b.ground_h(g) - 0.5
				GB.append(g)
				GN.append(f * sd)
				gv.append(vs[m])
		if DA.size() > 1:
			var dv := PackedFloat32Array()
			for m in pts.size():
				if absf(vs[m]) <= span + 1.0:
					dv.append(vs[m])
			deck.strip(DA, DB, DN, DN, 0.0, 1.7, dv)
		if GA.size() > 1:
			# two runs (either side of the bridge): split where the gap jumps
			var ra := PackedVector3Array()
			var rb := PackedVector3Array()
			var rn := PackedVector3Array()
			var rv := PackedFloat32Array()
			for m in GA.size():
				if m > 0 and absf(gv[m] - gv[m - 1]) > 5.0:
					if ra.size() > 1:
						deck.strip(ra, rb, rn, rn, 0.0, 2.0, rv)
					ra = PackedVector3Array()
					rb = PackedVector3Array()
					rn = PackedVector3Array()
					rv = PackedFloat32Array()
				ra.append(GA[m])
				rb.append(GB[m])
				rn.append(GN[m])
				rv.append(gv[m])
			if ra.size() > 1:
				deck.strip(ra, rb, rn, rn, 0.0, 2.0, rv)
		if PB.size() > 1:
			var prof := [Vector2(0.0, 0.0), Vector2(0.0, 1.05), Vector2(0.3, 1.05), Vector2(0.3, -0.05)]
			for m in PB.size():
				PB[m] = PB[m] - f * sd * 0.3
			_extrude(par, PB, PO, PU, pv, prof, 1.05)
			# the protective fence over the freeway: posts and a mesh panel curving in at the top
			var FA := PackedVector3Array()
			var FB := PackedVector3Array()
			var FN := PackedVector3Array()
			var fv := PackedFloat32Array()
			for m in PB.size():
				if absf(pv[m]) > span + 4.0:
					continue
				FA.append(PB[m] + f * sd * 0.15 + Vector3(0, 1.05, 0))
				FB.append(PB[m] + f * sd * -0.35 + Vector3(0, 2.9, 0))
				FN.append(-f * sd)
				fv.append(pv[m])
			if FA.size() > 1 and kind != "rail":
				var fence := Acc.new()
				fence.strip(FA, FB, FN, FN, 0.0, 1.0, fv)
				_commit(fence, b.mats.fence, null, false, 600.0, "BridgeFence")
	# soffit
	var SA := PackedVector3Array()
	var SB := PackedVector3Array()
	var SN := PackedVector3Array()
	var sv := PackedFloat32Array()
	for m in pts.size():
		if absf(vs[m]) <= span + 1.0:
			SA.append(pts[m] - f * (w * 0.5 + 0.3) - Vector3(0, 1.7, 0))
			SB.append(pts[m] + f * (w * 0.5 + 0.3) - Vector3(0, 1.7, 0))
			SN.append(Vector3.DOWN)
			sv.append(vs[m])
	if SA.size() > 1:
		deck.strip(SB, SA, SN, SN, 0.0, 1.0, sv)
	# piers: in the median and just outside each outer barrier, across the deck
	for tp in [0.0, -(half + 3.2), half + 3.2]:
		var p: Vector3 = c + ax * (tp / maxf(absf(ax.dot(track.right[i])), 0.3))
		var gy: float = b.ground_h(p) if absf(tp) > 1.0 else track.pts[i].y
		var topy := top - 1.7
		var xf := Transform3D(Basis(f, Vector3.UP, -ax), Vector3(p.x, (gy + topy) * 0.5, p.z))
		if absf(tp) < 1.0:
			# a slim column inside the median barrier line
			deck.box(xf, Vector3(0.35, (topy - gy) * 0.5, 0.35), 0.4)
		else:
			for off_k in [-w * 0.3, 0.0, w * 0.3]:
				var px := Transform3D(xf.basis, xf.origin + f * off_k)
				deck.box(px, Vector3(0.45, (topy - gy) * 0.5, 0.45), 0.4)
		deck.box(Transform3D(xf.basis, Vector3(p.x, topy - 0.35, p.z)), Vector3(w * 0.5 + 0.2, 0.35, 0.6), 0.4)
	if kind == "rail":
		# two rails and steel girders painted green-blue on the sides
		for sx in [-0.72, 0.72]:
			var ra := PackedVector3Array()
			var rb := PackedVector3Array()
			var rn := PackedVector3Array()
			for p in pts:
				ra.append(p + f * sx + Vector3(0, 0.18, 0))
				rb.append(p + f * (sx + 0.08) + Vector3(0, 0.18, 0))
				rn.append(Vector3.UP)
			steel.strip(ra, rb, rn, rn, 0.0, 1.0, vs)
		for sd in [-1.0, 1.0]:
			var ga := PackedVector3Array()
			var gb := PackedVector3Array()
			var gn := PackedVector3Array()
			var gv2 := PackedFloat32Array()
			for m in pts.size():
				if absf(vs[m]) <= span + 1.0:
					ga.append(pts[m] + f * sd * (w * 0.5 + 0.35) + Vector3(0, 0.9, 0))
					gb.append(pts[m] + f * sd * (w * 0.5 + 0.35) - Vector3(0, 1.9, 0))
					gn.append(f * sd)
					gv2.append(vs[m])
			if ga.size() > 1:
				var gacc := Acc.new()
				gacc.strip(ga, gb, gn, gn, 0.0, 1.0, gv2)
				_commit(gacc, mats.girder, null, true, NEAR_FAR, "Girder")
		_commit(steel, mats.steel, null, false, 400.0, "Rails")
	if kind == "walk":
		# stair towers at both ends
		for sd in [-1.0, 1.0]:
			var p: Vector3 = c + ax * sd * (L - 4.0)
			var gy: float = b.ground_h(p)
			var xf := Transform3D(Basis(f, Vector3.UP, -ax), Vector3(p.x, (gy + top) * 0.5 + 1.0, p.z))
			deck.box(xf, Vector3(3.2, (top - gy) * 0.5 + 1.0, 3.2), 0.4)
	_commit(deck, mats.deck, wall_body, true, NEAR_FAR + 600.0, "Bridge")
	_commit(par, mats.concrete, wall_body, true, NEAR_FAR + 300.0, "BridgeParapet")
	# a street name on the bridge's face, for the traffic under it
	if kind == "street":
		var nm: String = ["Indian School Rd", "Camelback Rd", "McDowell Rd", "Thomas Rd", "Baseline Rd", "Elliot Rd", "Warner Rd", "Ray Rd", "Chandler Blvd", "Broadway Rd", "University Dr", "Southern Ave"][int(br.i) % 12]
		nm = ["Saguaro St", "Mesquite Ave", "Desert Bloom Rd", "Juniper Ln", "Quail Run Rd", "Agave Ave", "Sage Rd", "Ironwood Dr", "Canyon Rd", "Butte Ave", "Pinnacle Rd", "Arroyo Dr"][int(br.i) % 12]
		for sd in [-1.0, 1.0]:
			var face: Vector3 = -f * sd
			var p: Vector3 = c + f * sd * (w * 0.5 + 0.45) - Vector3(0, 0.9, 0)
			p.y = top - 0.9
			_sign_panel(p, face, Vector2(4.4, 0.75), mats.sign, [[nm, 0.42, Vector2.ZERO]])


# ---------------------------------------------------------------- signs
func _label(text: String, pos: Vector3, face: Vector3, size_m: float, col := Color(0.97, 0.97, 0.95), font_w := 600) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.display(font_w)
	l.font_size = 96
	l.pixel_size = size_m / 96.0
	l.modulate = col
	l.outline_size = 0
	l.double_sided = false
	l.shaded = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.visibility_range_end = 300.0
	var z := face.normalized()
	l.transform = Transform3D(Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z), pos + z * 0.06)
	b.add_child(l)
	return l


## A sign panel: centre p, facing `face`, size (w, h); lines: [text, letter height, offset (x, y) from centre]
func _sign_panel(p: Vector3, face: Vector3, size: Vector2, mat: Material, lines: Array, col := Color(0.97, 0.97, 0.95)) -> void:
	var acc := Acc.new()
	var z := face.normalized()
	var x := Vector3.UP.cross(z).normalized()
	var hw := x * size.x * 0.5
	var hh := Vector3.UP * size.y * 0.5
	acc.quad(p - hw - hh, p + hw - hh, p + hw + hh, p - hw + hh, z, [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)], size)
	acc.quad(p + hw - hh - z * 0.05, p - hw - hh - z * 0.05, p - hw + hh - z * 0.05, p + hw + hh - z * 0.05, -z, [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)], size)
	_commit(acc, mat, null, true, 420.0, "Sign")
	for ln in lines:
		var o: Vector2 = ln[2]
		_label(str(ln[0]), p + x * o.x + Vector3.UP * o.y, z, float(ln[1]), col)
	sign_count += 1


## An arrow painted on a sign: pointing `dir` in the sign's plane (x right, y up), length len.
func _arrow(p: Vector3, face: Vector3, dir: Vector2, len: float, mat: Material) -> void:
	var acc := Acc.new()
	var z := face.normalized()
	var x := Vector3.UP.cross(z).normalized()
	var d := (x * dir.x + Vector3.UP * dir.y).normalized()
	var sdir := d.cross(z).normalized()
	var o := p + z * 0.07
	var shaft := len * 0.62
	var hw := len * 0.08
	var a0 := o - d * len * 0.5
	var a1 := a0 + d * shaft
	acc.quad(a0 - sdir * hw, a0 + sdir * hw, a1 + sdir * hw, a1 - sdir * hw, z, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], Vector2(10, 10))
	var tip := o + d * len * 0.5
	acc.quad(a1 - sdir * hw * 2.6, a1 + sdir * hw * 2.6, tip, tip, z, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], Vector2(10, 10))
	_commit(acc, mats.white if mat == null else mat, null, false, 380.0, "Arrow")


## An overhead sign bridge over one carriageway at sample i (side +1 A, -1 B): posts at the median and
## beyond the shoulder, a box truss, and the panels hung on its face toward the traffic.
func _gantry(k: int, side: float, panels: Array) -> void:
	var i := _i(k)
	var face: Vector3 = -track.fwd[i] * side
	var acc := Acc.new()
	var r: Vector3 = track.right[i] * side
	var p_in := at(k, side * 0.0)
	var ow := outer_w(side, k) + 1.6
	var p_out := at(k, side * ow)
	var yb := 7.2
	for pp in [p_in, p_out]:
		var gy: float = pp.y
		var xf := Transform3D(Basis(r, Vector3.UP, -face), pp + Vector3(0, yb * 0.5 + 0.4, 0))
		acc.box(xf, Vector3(0.22, yb * 0.5 + 0.4, 0.22))
	var mid := (p_in + p_out) * 0.5
	var span := p_in.distance_to(p_out)
	for dy in [yb - 0.1, yb + 0.9]:
		acc.box(Transform3D(Basis(r, Vector3.UP, -face), mid + Vector3(0, dy, 0) + face * 0.25), Vector3(span * 0.5, 0.09, 0.09))
		acc.box(Transform3D(Basis(r, Vector3.UP, -face), mid + Vector3(0, dy, 0) - face * 0.45), Vector3(span * 0.5, 0.09, 0.09))
	# a catwalk under the signs
	acc.box(Transform3D(Basis(r, Vector3.UP, -face), mid + Vector3(0, yb - 1.85, 0) + face * 0.75), Vector3(span * 0.48, 0.04, 0.45))
	_commit(acc, mats.steel, wall_body, true, 700.0, "Gantry")
	for pn in panels:
		# [w offset from the centreline, size, lines, kind]
		var c := at(k, side * float(pn[0]), yb + 0.5) + face * 0.4
		var sz: Vector2 = pn[1]
		c.y += sz.y * 0.5 - 0.8
		var mat: Material = mats.sign
		var tcol := Color(0.97, 0.97, 0.95)
		_sign_panel(c, face, sz, mat, pn[2], tcol)
		for ex in pn[3]:
			# extras: ["tab", text] exit number tab on top; ["only"] the black-on-yellow EXIT ONLY strip;
			# ["down", x] a down arrow; ["upright", x, y] an up-right arrow
			match str(ex[0]):
				"tab":
					var tp := c + Vector3.UP * (sz.y * 0.5 + 0.38) + Vector3.UP.cross(face).normalized() * (-sz.x * 0.5 + 1.0) * -1.0
					_sign_panel(tp, face, Vector2(2.3, 0.75), mats.sign, [[str(ex[1]), 0.42, Vector2.ZERO]])
				"only":
					var op := c - Vector3.UP * (sz.y * 0.5 + 0.42)
					_sign_panel(op, face, Vector2(sz.x, 0.8), mats.sign_yellow, [["EXIT ONLY", 0.5, Vector2.ZERO]], Color(0.05, 0.05, 0.05))
				"down":
					var xx := Vector3.UP.cross(face).normalized() * -1.0
					_arrow(c + xx * float(ex[1]) - Vector3.UP * (sz.y * 0.5 - 0.62), face, Vector2(0, -1), 0.9, null)
				"upright":
					var xx := Vector3.UP.cross(face).normalized() * -1.0
					_arrow(c + xx * float(ex[1]) + Vector3.UP * float(ex[2]), face, Vector2(0.7, 0.7), 1.1, null)


## A sign on posts beside the road at sample k, w out from the centreline.
func _post_sign(k: int, side: float, w: float, size: Vector2, h: float, mat: Material, lines: Array, col := Color(0.97, 0.97, 0.95)) -> Vector3:
	var i := _i(k)
	var face: Vector3 = -track.fwd[i] * side
	var p := at(k, side * w)
	var gy: float = p.y
	var acc := Acc.new()
	var x := Vector3.UP.cross(face).normalized()
	var posts := [Vector3.ZERO] if size.x < 1.4 else [-x * size.x * 0.3, x * size.x * 0.3]
	for o in posts:
		acc.box(Transform3D(Basis(x, Vector3.UP, face), p + o + Vector3(0, (h + size.y * 0.5) * 0.5, 0) - face * 0.08), Vector3(0.05, (h + size.y * 0.5) * 0.5, 0.05))
	_commit(acc, mats.steel, null, false, 380.0, "SignPost")
	var c := p + Vector3(0, h + size.y * 0.5, 0)
	_sign_panel(c, face, size, mat, lines, col)
	return c


func _signs() -> void:
	var g := float(fw.gore)
	var xsw := float(fw.x_switch)
	var ics: Array = fw.ics
	for k in ics.size():
		var ic: Dictionary = ics[k]
		var c := int(ic.i)
		var num := int(ic.num)
		var nm := str(ic.name)
		var city := str(ic.city)
		for side in [1.0, -1.0]:
			# side A exits at +G (its +u end), side B at -G
			var dir := 1 if side > 0.0 else -1
			var gore_k := c + dir * int(round(g / step))
			var nose_k := c + dir * int(round((g + xsw) / step))
			# the next exit along, for the pull-through panel and the distance sign
			var nxt: Dictionary = ics[(k + (1 if side > 0.0 else ics.size() - 1)) % ics.size()]
			# half a mile out: the advance guide sign over lanes 3 and 4
			var adv := gore_k - dir * int(round(800.0 / step))
			_gantry(adv, side, [[13.0, Vector2(7.6, 3.0), [[nm, 0.62, Vector2(0, 0.55)], [city, 0.5, Vector2(0, -0.2)], ["1/2 MILE", 0.42, Vector2(0, -0.95)]], [["tab", "EXIT %d" % num]]]])
			# over the aux lane: EXIT ONLY; over the through lanes: the loop and the next city
			var only := gore_k - dir * int(round(150.0 / step))
			_gantry(only, side, [
				[8.0, Vector2(7.0, 2.7), [["LOOP 7", 0.5, Vector2(0, 0.75)], [str(nxt.city), 0.62, Vector2(0, -0.05)]], [["down", -1.85], ["down", 1.85]]],
				[19.6, Vector2(5.2, 2.7), [[nm, 0.56, Vector2(0, 0.55)], [city, 0.44, Vector2(0, -0.2)]], [["tab", "EXIT %d" % num], ["only"]]],
			])
			# at the nose: EXIT n with an up-right arrow
			var ep := _post_sign(nose_k + dir * 2, side, outer_w(side, nose_k) + 3.4, Vector2(2.4, 1.35), 2.1, mats.sign, [["EXIT", 0.42, Vector2(-0.35, 0.28)], [str(num), 0.6, Vector2(-0.35, -0.25)]])
			_arrow(ep + Vector3.UP.cross(-track.fwd[_i(nose_k)] * side).normalized() * -0.7, -track.fwd[_i(nose_k)] * side, Vector2(0.7, 0.7), 0.8, null)
			# after the entrance: the speed limit and the distance to the next exits
			var ent := c - dir * int(round(g / step))
			var after := c + dir * int(round((g + 420.0) / step))
			_post_sign(after, side, half + 2.6, Vector2(1.2, 1.5), 1.8, mats.sign_white, [["SPEED", 0.24, Vector2(0, 0.5)], ["LIMIT", 0.24, Vector2(0, 0.22)], ["65", 0.62, Vector2(0, -0.3)]], Color(0.04, 0.04, 0.04))
			var nxt2: Dictionary = ics[(k + (2 if side > 0.0 else ics.size() - 2)) % ics.size()]
			var d1 := float(absi((int(nxt.i) - c) * dir + n) % n) * step / 1609.0
			var d2 := float(absi((int(nxt2.i) - c) * dir + n) % n) * step / 1609.0
			_post_sign(after + dir * int(round(200.0 / step)), side, half + 2.8, Vector2(5.2, 1.9), 1.7, mats.sign,
				[[str(nxt.name), 0.4, Vector2(-0.45, 0.42)], ["%d" % maxi(1, int(round(d1))), 0.42, Vector2(2.0, 0.42)],
				 [str(nxt2.city), 0.4, Vector2(-0.45, -0.32)], ["%d" % maxi(1, int(round(d2))), 0.42, Vector2(2.0, -0.32)]])
	# mile markers on both sides
	var mile := 1609.34
	var s := mile
	var m := 1
	while s < track.length - 200.0:
		var k := int(s / step)
		for side in [1.0, -1.0]:
			var mk := m if side > 0.0 else int((track.length - s) / mile) + 1
			var kk := k if side > 0.0 else k
			_post_sign(kk, side, half + 1.4, Vector2(0.4, 1.0), 0.7, mats.sign, [["MILE", 0.12, Vector2(0, 0.25)], [str(mk), 0.26, Vector2(0, -0.12)]])
		s += mile
		m += 1


# ---------------------------------------------------------------- lamps
func _lamps() -> void:
	var s := 18.0
	var pole_m: ArrayMesh = b.box_mesh()
	while s < track.length:
		var k := int(s / step)
		s += 64.0
		var near_bridge := false
		for br in fw.bridges:
			if absi((k - int(br.i) + n / 2) % n - n / 2) * step < 26.0:
				near_bridge = true
		if near_bridge:
			continue
		var base := at(k, 0.0, 0.81)
		var r: Vector3 = track.right[_i(k)]
		var f: Vector3 = track.fwd[_i(k)]
		var bs := Basis(r, Vector3.UP, f)
		b._queue("fwpole", pole_m, Transform3D(b._sb(bs, Vector3(0.24, 11.6, 0.24)), base), Color(), true, mats.steel)
		for sd in [-1.0, 1.0]:
			var arm_c: Vector3 = base + r * sd * 1.6 + Vector3(0, 11.35, 0)
			b._queue("fwpole", pole_m, Transform3D(b._sb(Basis(r, Vector3.UP, f), Vector3(3.2, 0.12, 0.12)), arm_c), Color(), false, mats.steel)
			var head: Vector3 = base + r * sd * 3.1 + Vector3(0, 11.25, 0)
			b._queue("fwpole", pole_m, Transform3D(b._sb(bs, Vector3(0.9, 0.22, 0.42)), head), Color(), false, mats.dark)
			b._queue("glow", pole_m, Transform3D(b._sb(bs, Vector3(0.7, 0.06, 0.3)), head - Vector3(0, 0.04, 0)), Color(), false, b.mats.glow)
			lamp_heads.append(head - Vector3(0, 0.1, 0))
			b.light_points.append(head - Vector3(0, 0.5, 0))
	if q >= 1 and (night or b.dusk):
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.5
		cm.height = 1.0
		cm.radial_segments = 14
		cm.rings = 1
		cm.cap_top = false
		cm.cap_bottom = false
		var sh := Shader.new()
		sh.code = b.CONE_SHADER
		var cmat := ShaderMaterial.new()
		cmat.shader = sh
		cmat.set_shader_parameter("strength", 0.075 if night else 0.04)
		cm.material = cmat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = cm
		mm.instance_count = lamp_heads.size()
		for k in lamp_heads.size():
			mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3(9.5, 11.0, 9.5)), lamp_heads[k] - Vector3(0, 5.5, 0)))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FreewayCones"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(mmi)


# ---------------------------------------------------------------- landscape, city, far
func _landscape() -> void:
	var desert := ["Cactus_1", "Cactus_2", "Cactus_3", "Cactus_4", "CactusFlowers_2", "Bush_1", "Bush_2", "Rock_1", "Rock_2", "Rock_3", "Plant_1", "Plant_2"]
	var big := ["Cactus_1", "Cactus_3", "CommonTree_Dead_3", "CommonTree_4"]
	var dens := 1.0 if q >= 2 else (0.6 if q == 1 else 0.3)
	for side in [1.0, -1.0]:
		var s := rng.randf_range(0.0, 10.0)
		while s < track.length:
			s += rng.randf_range(7.0, 16.0) / dens
			var k := int(s / step)
			var w := outer_w(side, k) + rng.randf_range(5.0, 70.0)
			var p := at(k, side * w)
			p.y = b.ground_h(p)
			if _sound_wall(side, k) and w < 40.0:
				continue
			if not free_at(p, 1.5):
				continue
			var nm: String = desert[rng.randi() % desert.size()] if rng.randf() < 0.85 else big[rng.randi() % big.size()]
			var sc := rng.randf_range(1.6, 2.8) if nm.begins_with("Cactus") else rng.randf_range(1.2, 2.2)
			if nm.begins_with("Rock"):
				sc = rng.randf_range(0.8, 2.2)
			b.place(nm, p, Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)), sc, q >= 2 and w < 30.0)
	# palms along the ramps and round the interchanges
	for rd in ramp_roads:
		if rd.get("street", false):
			continue
		var pts: PackedVector3Array = rd.pts
		var k := 0
		while k < pts.size() - 2:
			k += rng.randi_range(9, 14)
			if k >= pts.size() - 1:
				break
			var f := (pts[k + 1] - pts[k - 1])
			f.y = 0.0
			var r := f.normalized().cross(Vector3.UP)
			for sd in [-1.0, 1.0]:
				var p: Vector3 = pts[k] + r * sd * rng.randf_range(10.0, 16.0)
				p.y = b.ground_h(p)
				if p.y < pts[k].y - 3.0 or not free_at(p, 2.0):
					continue
				var nm: String = ["PalmTree_1", "PalmTree_3", "PalmTree_4"][rng.randi() % 3]
				b.place(nm, p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(2.8, 3.6), q >= 2)


func _city() -> void:
	var bm: ArrayMesh = b.box_mesh()
	var rm: ArrayMesh = b.roof_mesh()
	var dens := 1.0 if q >= 2 else (0.7 if q == 1 else 0.45)
	var stucco := [Color(0.9, 0.82, 0.68), Color(0.86, 0.76, 0.6), Color(0.94, 0.9, 0.82), Color(0.82, 0.66, 0.52), Color(0.9, 0.78, 0.66), Color(0.78, 0.72, 0.62)]
	var towers := [Color(0.62, 0.68, 0.74), Color(0.42, 0.5, 0.58), Color(0.78, 0.72, 0.62), Color(0.55, 0.6, 0.62), Color(0.86, 0.82, 0.74)]
	for d in fw.districts:
		var cx := float(d.x)
		var cz := float(d.z)
		var rad := float(d.r)
		var kind := str(d.kind)
		var grid := Basis.from_euler(Vector3(0, rng.randf_range(-0.3, 0.3), 0))
		var cell: float = {"downtown": 46.0, "suburb": 26.0, "industry": 80.0}[kind]
		var cnt := int(rad / cell)
		for gx in range(-cnt, cnt + 1):
			for gz in range(-cnt, cnt + 1):
				# streets: every fourth row and column stays empty
				if (gx % 4 == 0 or gz % 5 == 0) and kind != "industry":
					continue
				var o := Vector3(gx * cell, 0, gz * cell)
				var dist := o.length()
				if dist > rad:
					continue
				var keep_p := 0.85 if kind == "downtown" else (0.55 * dens if kind == "suburb" else 0.6 * dens)
				keep_p *= 1.0 - 0.6 * pow(dist / rad, 2.0)
				if rng.randf() > keep_p:
					continue
				var p: Vector3 = Vector3(cx, 0, cz) + grid * (o + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3)))
				var foot: float = {"downtown": rng.randf_range(24, 40), "suburb": rng.randf_range(11, 16), "industry": rng.randf_range(40, 70)}[kind]
				if not free_at(p, foot * 0.75 + 70.0):
					continue
				var gy: float = b.ground_h(p) - 0.3
				var depth: float = foot * rng.randf_range(0.7, 1.2)
				match kind:
					"downtown":
						var mid := clampf(1.0 - dist / rad, 0.0, 1.0)
						var h := lerpf(24.0, 190.0, pow(mid, 1.7)) * rng.randf_range(0.55, 1.15)
						var col: Color = towers[rng.randi() % towers.size()]
						col.a = rng.randf_range(0.75, 1.0) if h > 50.0 else rng.randf_range(0.3, 0.7)
						b._queue("fwsky", bm, Transform3D(b._sb(grid, Vector3(foot, h, depth)), p + Vector3(0, gy, 0)), col, true, b.mats.building)
						if h > 70.0:
							var top := gy + h
							var sw: float = foot
							var sd := depth
							for t in rng.randi_range(1, 2):
								sw *= rng.randf_range(0.6, 0.82)
								sd *= rng.randf_range(0.6, 0.82)
								var th := h * rng.randf_range(0.1, 0.2)
								b._queue("fwsky", bm, Transform3D(b._sb(grid, Vector3(sw, th, sd)), p + Vector3(0, top, 0)), col, true, b.mats.building)
								top += th
							if rng.randf() < 0.4:
								b._queue("fwsky", bm, Transform3D(b._sb(grid, Vector3(0.8, h * 0.18, 0.8)), p + Vector3(0, top, 0)), Color(0.6, 0.62, 0.66, 0.1), false, b.mats.building)
					"suburb":
						var h := rng.randf_range(3.6, 6.8) * (1.6 if rng.randf() < 0.18 else 1.0)
						var col: Color = stucco[rng.randi() % stucco.size()] * rng.randf_range(0.92, 1.04)
						col.a = rng.randf_range(0.0, 0.25)
						var g2 := grid * Basis.from_euler(Vector3(0, (rng.randi() % 2) * PI * 0.5, 0))
						b._queue("bld", bm, Transform3D(b._sb(g2, Vector3(foot, h, depth)), p + Vector3(0, gy, 0)), col, q >= 2, b.mats.building)
						if rng.randf() < 0.75:
							b._queue("roof", rm, Transform3D(b._sb(g2, Vector3(foot * 1.06, rng.randf_range(1.8, 2.8), depth * 1.06)), p + Vector3(0, gy + h, 0)), Color(), q >= 2, b.mats.roof)
						if rng.randf() < 0.22 * dens:
							var tp := p + grid * Vector3(foot * 0.8, 0, depth * 0.6)
							tp.y = gy + 0.3
							b.place(["PalmTree_1", "PalmTree_3", "CommonTree_4"][rng.randi() % 3], tp, Vector3(0, 0, 1), rng.randf_range(2.2, 3.2), false)
					"industry":
						var h := rng.randf_range(8.0, 15.0)
						var col := Color(0.82, 0.82, 0.8) * rng.randf_range(0.85, 1.05)
						col.a = rng.randf_range(0.0, 0.15)
						b._queue("bld", bm, Transform3D(b._sb(grid, Vector3(foot, h, depth)), p + Vector3(0, gy, 0)), col, q >= 2, b.mats.building)


## After dark: the districts' street lights, a grid of warm points across the valley.
func _city_lights() -> void:
	if not (night or b.dusk):
		return
	var bm: ArrayMesh = b.box_mesh()
	for d in fw.districts:
		var cx := float(d.x)
		var cz := float(d.z)
		var rad := float(d.r)
		var cell := 52.0
		var cnt := int(rad / cell)
		for gx in range(-cnt, cnt + 1):
			for gz in range(-cnt, cnt + 1):
				if rng.randf() < 0.35:
					continue
				var o := Vector3(gx * cell + rng.randf_range(-4, 4), 0, gz * cell + rng.randf_range(-4, 4))
				if o.length() > rad:
					continue
				var p := Vector3(cx, 0, cz) + o
				if not free_at(p, 40.0):
					continue
				p.y = b.ground_h(p) + 8.0
				var warm := rng.randf() < 0.75
				# big enough to read as a point of light from across the valley
				b._queue("fwglow", bm, Transform3D(Basis().scaled(Vector3(4.2, 1.4, 4.2)), p), Color(), false, mats.city_warm if warm else mats.city_cool)


## A flat plain out to the mountains, and two ranges: a near one of rocky buttes and a far blue one.
func _far() -> void:
	var cx := float(fw.centre[0])
	var cz := float(fw.centre[1])
	# the plain beyond the terrain: a frame round the heightmap (its edge is flat at -0.6), never
	# under it, so it can't cover the road where the road dips below it
	var g: Dictionary = b.track_json_ground()
	var gx0 := float(g.x0) + 150.0
	var gz0 := float(g.z0) + 150.0
	var gx1 := float(g.x0) + (int(g.w) - 1) * float(g.res) - 150.0
	var gz1 := float(g.z0) + (int(g.h) - 1) * float(g.res) - 150.0
	var R := 30000.0
	var y := -0.75
	var o := [Vector3(cx - R, y, cz - R), Vector3(cx + R, y, cz - R), Vector3(cx + R, y, cz + R), Vector3(cx - R, y, cz + R)]
	var ins := [Vector3(gx0, y, gz0), Vector3(gx1, y, gz0), Vector3(gx1, y, gz1), Vector3(gx0, y, gz1)]
	var pacc := Acc.new()
	for k in 4:
		var k1 := (k + 1) % 4
		pacc.quad(o[k], o[k1], ins[k1], ins[k], Vector3.UP, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
		pacc.quad(ins[k], ins[k1], o[k1], o[k], Vector3.UP, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var plain := _commit(pacc, b.mats.ground, null, false, 0.0, "Plain")
	plain.material_override = null
	var hz: Color = b.theme.sky_hor
	var hzc := hz.lerp(Color(b.theme.fog), 0.4)
	if night:
		hzc = Color(0.08, 0.09, 0.15)
	var near_m := _shader(FW_MOUNTAIN, {"haze": hzc, "haze_k": 0.00009, "night": 1.0 if night else 0.0})
	var far_m := _shader(FW_MOUNTAIN, {"haze": hzc, "haze_k": 0.00006, "night": 1.0 if night else 0.0, "rock": Color(0.5, 0.42, 0.42), "scrub": Color(0.4, 0.38, 0.36)})
	_range(Vector2(cx, cz), 7600.0, 10800.0, 520.0, 3, near_m, 21)
	_range(Vector2(cx, cz), 15000.0, 21000.0, 1500.0, 2, far_m, 57)


func _range(c: Vector2, r0: float, r1: float, peak: float, lumps: int, mat: Material, seed_v: int) -> void:
	var rr := RandomNumberGenerator.new()
	rr.seed = seed_v
	var segs := 360
	var rings := 14
	# peaks: a few big masses round the ring, with ridged detail
	var centres := []
	for k in 9 * lumps:
		centres.append([rr.randf() * TAU, rr.randf_range(0.25, 1.0) * peak, rr.randf_range(0.04, 0.16), rr.randf_range(0.3, 0.7)])
	var acc := Acc.new()
	var rows := []
	for j in rings + 1:
		var row := PackedVector3Array()
		var t := float(j) / rings
		var rad := lerpf(r0, r1, t)
		for s in segs + 1:
			var a := TAU * float(s) / segs
			var h := 0.0
			for cc in centres:
				var da := absf(wrapf(a - float(cc[0]), -PI, PI))
				var across := 1.0 - absf(t - float(cc[3])) * 2.2
				h = maxf(h, float(cc[1]) * maxf(0.0, 1.0 - da / float(cc[2])) * clampf(across, 0.0, 1.0))
			var ridged := 1.0 - absf(sin(a * 37.0 + t * 5.0) * 0.5 + sin(a * 91.0 - t * 3.0) * 0.3)
			h *= 0.75 + 0.35 * ridged
			h += 30.0 * sin(t * PI) * (0.6 + 0.4 * sin(a * 13.0))
			h *= sin(t * PI) ** 0.35
			row.append(Vector3(c.x + cos(a) * rad, h - 1.0, c.y + sin(a) * rad))
		rows.append(row)
	for j in rings:
		var A: PackedVector3Array = rows[j]
		var B: PackedVector3Array = rows[j + 1]
		var NA := PackedVector3Array()
		var NB := PackedVector3Array()
		var vs := PackedFloat32Array()
		for s in segs + 1:
			var s1 := mini(s + 1, segs)
			var s0 := maxi(s - 1, 0)
			var ta: Vector3 = A[s1] - A[s0]
			var tb: Vector3 = B[s] - A[s]
			NA.append(tb.cross(ta).normalized() if tb.cross(ta).y > 0.0 else ta.cross(tb).normalized())
			var tc: Vector3 = B[s1] - B[s0]
			NB.append(tb.cross(tc).normalized() if tb.cross(tc).y > 0.0 else tc.cross(tb).normalized())
			vs.append(float(s))
		acc.strip(A, B, NA, NB, 0.0, 1.0, vs)
	var mi := _commit(acc, mat, null, false, 0.0, "Mountains")
	if mi:
		mi.extra_cull_margin = 2000.0
