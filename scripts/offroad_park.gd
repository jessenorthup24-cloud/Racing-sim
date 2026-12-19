extends Node3D
const Prof := preload("res://scripts/prof.gd")
## Off-Road Playground (build 160): a 2 km square of wild country for the crawlers, with no clock
## and no goal. Jesse (Dec 17): "an ultra offroad crawler map with different biomes,
## lakes/waterfalls, desert rocks, hills, dunes, etc. Theres no objective, just an ultra fun and
## ultra detailed offroad playground".
##
## tools/gen_offroad.py makes everything this reads (data/offroad/, assets/offroad/): the ground's
## heights, surfaces and colours, the water, the waterfall, the places and areas, and the plants
## and rocks as ready-made MultiMesh buffers. The plants and rocks are pieces of the two nature
## packs Jesse sent (Quaternius Ultimate Nature Pack and the Stylized Nature Pack), baked to light
## vertex-coloured meshes in assets/props/offroad/.
##
## It sits in race.gd's free-drive slot like Stunt Park: build(), start_xf, step(), reset_pose()
## and build_hud(). data/tracks/offroad.json is only a shell (a loop round the camp) for the parts
## of the race scene that want a track.
##
## For the phone: the ground is 64 tiles of 256 m drawn from one shared grid per detail level
## (the heights are read in the vertex shader), 2 m apart close by and 16 m far off; plants and
## rocks are drawn per cell, full detail close up, simplified further out and as a shape of a few
## dozen triangles far off, each instance dropped by the shader outside its own distance band.

const UI = preload("res://scripts/ui.gd")
const Toon := preload("res://scripts/toon.gd")
const Shaders := preload("res://scripts/shaders.gd")
const RaceFx := preload("res://scripts/race_fx.gd")

const TERRAIN := """
shader_type spatial;
uniform sampler2D hmap : filter_nearest, repeat_disable;
uniform sampler2D cmap : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D nmap : filter_linear_mipmap, repeat_disable;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
uniform vec2 origin = vec2(-1024.0);
uniform float span = 2048.0;
uniform float res = 2.0;
uniform float last = 1024.0;
uniform float skirt = 3.0;
// (build 171, Jesse: "fix the major pop in") each terrain tile eases its shape into the next coarser
// level's as the camera nears the distance where that level takes over (lod_b.x, from the tile's
// middle lod_c), so the swap changes nothing on screen; lod_b.y is this level's step in samples
instance uniform vec3 lod_c = vec3(0.0);
instance uniform vec2 lod_b = vec2(0.0, 1.0);
varying vec3 wpos;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
vec3 nrm(vec2 uv) {
	vec3 n = textureLod(nmap, uv, 0.0).rgb * 2.0 - 1.0;
	return normalize(vec3(n.x, sqrt(max(1.0 - n.x * n.x - n.z * n.z, 0.0)), n.z));
}
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	ivec2 t = clamp(ivec2(round((w.xz - origin) / res)), ivec2(0), ivec2(int(last)));
	float h = texelFetch(hmap, t, 0).r;
	if (lod_b.x > 0.0) {
		float k = smoothstep(lod_b.x * 0.72, lod_b.x * 0.96, distance(INV_VIEW_MATRIX[3].xyz, lod_c));
		if (k > 0.0) {
			int s = int(lod_b.y);
			ivec2 q = (t / s) % 2;
			ivec2 dv = ivec2(q.x * s, q.y * s);
			if (q.x + q.y > 0) {
				ivec2 lim = ivec2(int(last));
				float hc = 0.5 * (texelFetch(hmap, clamp(t - dv, ivec2(0), lim), 0).r + texelFetch(hmap, clamp(t + dv, ivec2(0), lim), 0).r);
				h = mix(h, hc, k);
			}
		}
	}
	VERTEX.y = h - VERTEX.y * skirt;
	wpos = vec3(w.x, VERTEX.y, w.z);
	UV = (w.xz - origin) / span;
	NORMAL = nrm(UV);
}
void fragment() {
	vec3 n0 = texture(nmap, UV).rgb * 2.0 - 1.0;
	vec3 wn = normalize(vec3(n0.x, sqrt(max(1.0 - n0.x * n0.x - n0.z * n0.z, 0.0)), n0.z));
	// (build 161) cliffs: the colour map is painted from above, so on a steep face one texel runs
	// down the whole wall as a streak. There it is read blurred, and the grain comes from the
	// face's own side (x-y or z-y plane) in place of the top, so walls show strata and cracks
	float steep = smoothstep(0.18, 0.5, 1.0 - wn.y);
	vec4 c = texture(cmap, UV, steep * 3.5);
	float kind = c.a;
	// (QA pass) the face's plane eased from one to the other (a hard switch cut the grain into
	// blocks wherever the slope turned, very plain on the dune faces)
	vec2 side = mix(wpos.xy, wpos.zy, smoothstep(-0.12, 0.12, abs(wn.x) - abs(wn.z)));
	vec2 q = mix(wpos.xz, side * vec2(1.0, 1.6), steep);
	float n1 = noise(q * 0.9);
	float n2 = noise(q * 3.7);
	float n3 = noise(wpos.xz * 0.12);
	vec3 col = c.rgb * (0.9 + 0.2 * n3);
	// (build 171, polish round 1) the grass country less saturated and a touch darker: it rendered as a
	// bright lime lawn next to the earthy, moody look Jesse wants
	float g0 = 1.0 - smoothstep(0.1, 0.2, kind);
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(1.08, 1.0, 0.8), 0.3 * g0) * (1.0 - 0.1 * g0);
	// (build 173, polish round 3) the desert's sand and red rock rendered as a hot, flat orange: pull
	// them toward a dustier red-brown, as in the mesa pictures
	float wrm = smoothstep(0.42, 0.5, kind) * (1.0 - smoothstep(0.95, 1.0, kind)) * smoothstep(0.12, 0.3, col.r - col.b);
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(1.18, 0.98, 0.82), 0.32 * wrm) * (1.0 - 0.08 * wrm);
	// close-up detail by the kind of ground: blades in the grass, clods in the dirt, ripples in
	// the sand, bands in the rock
	float grass = 1.0 - smoothstep(0.1, 0.2, kind);
	col *= mix(1.0, 0.8 + 0.4 * n2, grass * (1.0 - steep));
	float dirt = smoothstep(0.15, 0.3, kind) * (1.0 - smoothstep(0.38, 0.46, kind));
	col *= mix(1.0, 0.84 + 0.32 * n1 * n2 * 1.6, dirt);
	float sand = smoothstep(0.42, 0.48, kind) * (1.0 - smoothstep(0.62, 0.7, kind));
	float rip = sin(wpos.x * 1.7 + wpos.z * 0.9 + n1 * 5.0) * 0.5 + 0.5;
	col *= mix(1.0, 0.93 + 0.12 * rip * (0.6 + 0.4 * n2), sand * (1.0 - steep));
	float rock = smoothstep(0.68, 0.74, kind) * (1.0 - smoothstep(0.93, 0.98, kind));
	float band = sin(wpos.y * 2.3 + n1 * 4.0) * 0.5 + 0.5;
	// (QA pass) sand slopes stay soft: no rock strata or cracks down a dune's face
	float steep_r = steep * (1.0 - 0.85 * sand);
	col *= mix(1.0, (0.8 + 0.34 * n2) * (0.88 + 0.14 * band), max(rock, steep_r));
	// cracks: dark seams down the faces
	float crack = smoothstep(0.62, 0.7, n1) * steep_r;
	col *= 1.0 - 0.35 * crack;
	// snow lies on the flats and drifts, not on the faces: rock shows through where it's steep
	float snow = smoothstep(0.95, 1.0, kind);
	float lie = snow * (1.0 - smoothstep(0.25, 0.55, 1.0 - wn.y + (n1 - 0.5) * 0.3));
	vec3 rockcol = vec3(0.36, 0.35, 0.37) * (0.8 + 0.4 * n2) * (0.9 + 0.12 * band);
	col = mix(col, rockcol, snow * (1.0 - lie));
	// the snow itself: a cool blue-white kept well under white, so the sun models it and the
	// bloom leaves it alone; wind-crust patches and soft hollows give it something to read
	vec3 snowcol = vec3(0.3, 0.34, 0.41) * (0.86 + 0.2 * n2) * (0.92 + 0.12 * n3);
	snowcol = mix(snowcol, vec3(0.22, 0.27, 0.36), smoothstep(0.5, 0.75, n1) * 0.6);
	col = mix(col, snowcol, lie);
	// (build 162) wet ground: the mud and the damp banks by the water (the map's green channel)
	// read darker and glossier, churned into clods, with standing puddles in the low spots
	float wet = n0.y * 0.5 + 0.5;
	wet *= (1.0 - snow) * (1.0 - steep);
	col *= mix(1.0, 0.78 + 0.36 * n2 * (0.7 + 0.6 * n1), wet);
	col *= 1.0 - 0.3 * wet;
	// (build 169, Jesse: "the mud isnt mud") real mud: a dark, wet brown churned into clods and
	// tyre-thrown lumps, with a slick film shining between them
	float mudk = smoothstep(0.55, 0.8, wet);
	float n4 = noise(wpos.xz * 7.3 + n1 * 1.5);
	float clod = smoothstep(0.35, 0.78, n2 * 0.55 + n4 * 0.6);
	vec3 mudcol = mix(vec3(0.032, 0.023, 0.016), vec3(0.085, 0.062, 0.042), clod) * (0.85 + 0.3 * n3);
	col = mix(col, mudcol, mudk * 0.94);
	float film = mudk * smoothstep(0.5, 0.15, clod);
	// the slick between the clods is darker still (wet), its shine kept low so it never reads pale
	col *= 1.0 - 0.3 * film;
	float pn = noise(wpos.xz * 0.31) * 0.65 + noise(wpos.xz * 1.3) * 0.35;
	float pud = smoothstep(0.7, 0.85, wet) * smoothstep(0.6, 0.66, pn);
	// standing water: dark muddy brown, a dull grey sky in it at a low angle, never a white mirror
	float pf = pow(1.0 - clamp(dot(normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz), VIEW), 0.0, 1.0), 4.0);
	// (QA pass) far off a puddle's sky sheen and glint turned into pale white flecks round the swamp
	float pfar = smoothstep(40.0, 200.0, length(VERTEX));
	pf *= 1.0 - 0.8 * pfar;
	// (QA pass) much darker: this is lit like any ground, so the old colour (and the grey "sky" mixed
	// into it) came out as pale cream patches in full sun, and showed through the fords' water
	col = mix(col, mix(vec3(0.04, 0.035, 0.026), vec3(0.11, 0.12, 0.13), pf * 0.5), pud * 0.92);
	// a little relief in the light close up, more on the faces
	wn = normalize(wn + vec3(n2 - 0.5, 0.0, n1 - 0.5) * (0.18 + 0.22 * steep));
	wn = normalize(wn + vec3(n4 - 0.5, 0.0, n2 - 0.5) * 0.55 * mudk * (1.0 - film));
	wn = normalize(mix(wn, vec3(0.0, 1.0, 0.0), pud));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = mix(mix(mix(mix(0.95, 0.7, lie), 0.45, wet), mix(0.6, 0.3, film), mudk * (1.0 - pfar)), mix(0.34, 0.6, pfar), pud);
	// (QA pass) driving toward the sun, the flat puddles and rut water lit up as cream-white
	// patches (the sun's glint off a mirror-flat sheet, blown out): standing water and wet mud
	// keep only a sheen (a little rougher, much weaker)
	SPECULAR = mix(mix(mix(0.5, 0.3, wet), 0.32, film * (1.0 - pfar)), mix(0.16, 0.05, pfar), pud);
}
"""

## (build 163) the ruts: the same ground shader on a finer mesh laid over the terrain, its own height
## and normal, and in the vertex colour how far down a rut it is (water stands in the rut bottoms)
static func _rut_shader() -> String:
	var src := TERRAIN
	var v0 := src.find("void vertex() {")
	var v1 := src.find("void fragment() {")
	src = src.substr(0, v0) + """varying float rutw;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	UV = (wpos.xz - origin) / span;
	wnrm = NORMAL;
	rutw = COLOR.r;
}
""" + src.substr(v1)
	src = src.replace("vec3 wn = normalize(vec3(n0.x, sqrt(max(1.0 - n0.x * n0.x - n0.z * n0.z, 0.0)), n0.z));", "vec3 wn = normalize(wnrm);")
	# (build 174, Jesse: "glossy puddles sitting inside the ruts") water lies along most of a rut's bottom
	src = src.replace("float pud = smoothstep(0.7, 0.85, wet) * smoothstep(0.6, 0.66, pn);", "float pud = max(smoothstep(0.7, 0.85, wet) * smoothstep(0.6, 0.66, pn), smoothstep(0.5, 0.8, rutw) * smoothstep(0.12, 0.32, pn));")
	src = src.replace("float wet = n0.y * 0.5 + 0.5;", "float wet = max(n0.y * 0.5 + 0.5, 0.72);")
	# the water in the ruts is shallow and churned: a dull brown sheen, no bright sky or sun glint in it
	src = src.replace("vec3(0.11, 0.12, 0.13), pf * 0.5), pud * 0.92);", "vec3(0.07, 0.065, 0.055), pf * 0.5), pud * 0.85);")
	# (build 174) and it is glossy: dark and smooth against the matte ground, a sheen of sky in it
	src = src.replace("mix(0.34, 0.6, pfar), pud);", "mix(0.14, 0.6, pfar), pud);")
	src = src.replace("mix(0.16, 0.05, pfar), pud);", "mix(0.12, 0.05, pfar), pud);")
	return src


## The plants and rocks: vertex colours, and each instance dropped outside its distance band so
## a cell can hold the near, mid and far versions without drawing a tree twice.
const PROP := """
shader_type spatial;
uniform vec3 cam = vec3(0.0);
uniform float near_cut = 0.0;
uniform float far_cut = 100.0;
uniform float sway = 0.0;
uniform float trample = 0.0;
uniform float grow = 0.0;
uniform float desat = 0.0;   // (build 171) the pack's blue-grey rocks pulled toward a warm stone grey   // (build 171) eases the instance in from nothing over the band's last share
uniform vec4 trail[12];
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o.xz, cam.xz);
	if (d < near_cut || d >= far_cut) {
		VERTEX = vec3(0.0);
	} else {
		if (grow > 0.0) {
			VERTEX *= smoothstep(far_cut, far_cut - far_cut * grow, d);
		}
		if (sway > 0.0) {
			float s = sin(TIME * 1.1 + o.x * 0.11 + o.z * 0.07) * sway * VERTEX.y * VERTEX.y * 0.0016;
			VERTEX.x += s;
			VERTEX.z += s * 0.6;
		}
		// (build 169) flattened where the truck has just been: each trail point is where it went
		// (xz) and how freshly (w, 1 now down to 0 sprung back); the plant lies down away from it
		if (trample > 0.0 && d < 40.0) {
			float k = 0.0;
			vec2 away = vec2(0.0);
			for (int i = 0; i < 12; i++) {
				vec2 dv = o.xz - trail[i].xz;
				float f = smoothstep(2.3, 0.9, length(dv)) * trail[i].w;
				if (f > k) {
					k = f;
					away = dv;
				}
			}
			if (k > 0.0) {
				float hy = VERTEX.y;
				VERTEX.y *= 1.0 - 0.82 * k;
				vec2 dir = length(away) > 0.01 ? normalize(away) : vec2(0.0, 1.0);
				mat3 im = inverse(mat3(MODEL_MATRIX));
				VERTEX += im * vec3(dir.x, 0.0, dir.y) * hy * 0.7 * k * length(MODEL_MATRIX[1].xyz);
			}
		}
	}
}
void fragment() {
	vec3 c = COLOR.rgb;
	c = mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))) * vec3(1.06, 1.0, 0.9), desat * smoothstep(-0.03, 0.08, c.b - c.r));
	// (build 171, polish round 1) the pack's lime greens toned toward an olive, earthier green
	c = mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))) * vec3(1.0, 1.04, 0.8), 0.28 * smoothstep(0.0, 0.12, c.g - max(c.r, c.b)));
	// (build 173) and the desert rocks' hot orange toward a dusty red-brown
	c = mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))) * vec3(1.18, 0.98, 0.82), 0.3 * smoothstep(0.2, 0.4, c.r - c.b));
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	ROUGHNESS = 0.95;
}
"""

const WATER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_disabled;
uniform vec3 deep : source_color = vec3(0.05, 0.11, 0.09);
uniform vec3 shallow : source_color = vec3(0.30, 0.30, 0.21);   // (QA pass) was 0.36, 0.33, 0.22: the fords read cream
uniform vec3 sky_tint : source_color = vec3(0.7, 0.82, 0.95);
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec2 info;
varying vec2 run;
varying float foam_v;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	info = UV;
	run = UV2;
	foam_v = COLOR.r;
}
void fragment() {
	float depth = info.x;
	float flow = info.y;
	// (build 174) the ripples scroll the way the water runs (still water drifts a little)
	vec2 dir = length(run) > 0.2 ? normalize(run) : vec2(0.8, 0.5);
	float sp = 0.3 + flow * 1.6;
	vec2 p = wpos.xz * 0.14;
	vec2 side = vec2(-dir.y, dir.x);
	// (build 175 QA) the scroll restarts every 4 s in two staggered phases cross-faded, so the offset
	// never grows: scrolled by dir * TIME the noise sheared into zig-zag chevrons wherever the way the
	// water runs bends (the slot creek's mouth within seconds, every creek after minutes of play)
	float ph0 = fract(TIME * 0.25);
	float ph1 = fract(TIME * 0.25 + 0.5);
	float wph = abs(ph0 - 0.5) * 2.0;
	vec2 dr0 = dir * ph0 * 4.0 * sp;
	vec2 dr1 = dir * ph1 * 4.0 * sp;
	float n1 = mix(noise(p - dr0), noise(p - dr1 + vec2(13.7, 7.1)), wph);
	float n2 = mix(noise(p * 2.3 - dr0 * 1.6 + side * 0.3), noise(p * 2.3 - dr1 * 1.6 + side * 0.3 + vec2(5.3, 11.9)), wph);
	float n3 = mix(noise(p * 6.1 - dr0 * 3.1), noise(p * 6.1 - dr1 * 3.1 + vec2(9.2, 3.8)), wph);
	vec3 wn = normalize(vec3((n1 - 0.5) * 0.35 + (n2 - 0.5) * 0.2 + (n3 - 0.5) * (0.12 + flow * 0.2), 1.0, (n2 - 0.5) * 0.35 + (n3 - 0.5) * 0.12));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	// (build 174) light in the shallows, dark down the deep run: the tint turns over in the first metre
	vec3 body = mix(shallow, deep, smoothstep(0.05, 1.1, depth));
	body *= 0.85 + 0.3 * n1;
	// a faint hint of scum at the edge of still water
	float foam = step(0.0, depth) * (1.0 - smoothstep(0.0, 0.06, depth)) * smoothstep(0.6, 0.75, n2 + n3 * 0.3) * 0.08 * (1.0 - flow);
	// (build 174) white water: round the rocks standing in a creek and where it runs thin over the bed
	// and the shore (worked out on the map), torn into streaks that run with the water
	float streak = smoothstep(0.5, 0.8, n2 * 0.55 + n3 * 0.6 + foam_v * 0.2);
	foam = max(foam, foam_v * streak * 0.55);
	foam = max(foam, flow * smoothstep(0.86, 0.98, n3 + n1 * 0.2) * 0.18);
	float far = smoothstep(35.0, 220.0, length(VERTEX));
	body = mix(body, deep * 1.15, 0.8 * far);
	vec3 c = mix(body, sky_tint * 0.55, clamp(fres * 0.3, 0.0, 0.22) * (1.0 - 0.8 * far) * mix(0.2, 1.0, smoothstep(0.3, 1.6, depth)));
	foam *= 1.0 - 0.6 * far;
	ALBEDO = mix(c, mix(vec3(0.5, 0.46, 0.38), vec3(0.7, 0.72, 0.68), flow), foam);
	ROUGHNESS = mix(mix(0.34, 0.7, foam), 0.55, far);
	ROUGHNESS = max(ROUGHNESS, mix(0.82, 0.34, smoothstep(0.25, 1.4, depth)) * (1.0 - foam * 0.3));
	SPECULAR = mix(0.06 + fres * 0.05, 0.03, far) * mix(0.05, 1.0, smoothstep(0.4, 1.6, depth));
	// (build 174, Jesse: "semi-transparent") the bed shows through the shallows; the deep run and
	// the pools still read dark
	ALPHA = clamp(mix(0.5, 0.93, smoothstep(0.04, 1.2, depth)) + fres * 0.2 + foam + far * 0.3, 0.0, 1.0);
}
"""

const FALL := """
shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void fragment() {
	float t = TIME;
	float s1 = noise(vec2(UV.x * 9.0, UV.y * 1.5 - t * 2.4));
	float s2 = noise(vec2(UV.x * 23.0 + 4.0, UV.y * 3.0 - t * 3.6));
	float streak = smoothstep(0.35, 0.8, s1 * 0.6 + s2 * 0.5);
	float edge = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x);
	vec3 c = mix(vec3(0.55, 0.72, 0.78), vec3(0.97, 0.99, 1.0), streak);
	ALBEDO = c;
	ALPHA = edge * (0.55 + 0.4 * streak) * (0.75 + 0.25 * smoothstep(0.0, 0.2, UV.y));
}
"""

## (build 169) white water at the foot of the falls: churn in the middle where the water lands,
## broken rings of foam drifting out over the pool and fading
const FOAM := """
shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never, shadows_disabled;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void fragment() {
	vec2 c = UV - vec2(0.5);
	float r = length(c) * 2.0;
	float a = atan(c.y, c.x);
	float t = TIME;
	float churn = noise(c * 26.0 + vec2(t * 0.9, -t * 1.3)) * 0.6 + noise(c * 61.0 - vec2(t * 2.1, t * 1.7)) * 0.5;
	float ring = noise(vec2(a * 5.0, r * 9.0 - t * 0.8));
	float rings = smoothstep(0.45, 0.75, ring * 0.7 + churn * 0.45) * smoothstep(1.0, 0.45, r);
	float core = smoothstep(0.55, 0.0, r) * smoothstep(0.25, 0.7, churn);
	ALBEDO = vec3(0.93, 0.97, 1.0);
	ALPHA = clamp(core * 0.95 + rings * 0.55, 0.0, 0.92);
}
"""

var race
var track
var player
var start_xf := Transform3D()
var intro_title := "Off-Road Playground"
var intro_sub := "No clock, no rules: go and explore"

var meta: Dictionary
var N := 1025
var RES := 2.0
var X0 := -1024.0
var heights := PackedFloat32Array()
var surf := PackedByteArray()
var level := PackedFloat32Array()
var WN := 513
var places := {}          # name -> Transform3D
var _prop_mats: Array = []
var _terrain_mat: ShaderMaterial
const GROUND_LAYER := 1 << 12   # render layer 13: the ground, for the player's shadow decal
var _shadow: Decal
var _colour_tex: Texture2D
var _q := 2

var _last_dry := Transform3D()
var _dry_t := 0.0
var _deep_t := 0.0
var _area := -1
var _area_t := 0.0
var _splash: GPUParticles3D
var _bow: GPUParticles3D
var _mist: GPUParticles3D
var _mud: GPUParticles3D
var _mud_fine: GPUParticles3D
var _mud_front: GPUParticles3D
var _plough: GPUParticles3D
var _snow: GPUParticles3D
var _dust: GPUParticles3D
var _colour_img: Image       # the ground's colour map, for the dust's tint
var _dust_t := 0.0
var _fall_mist: CPUParticles3D
var _fall_splash: CPUParticles3D
var _tracks: MultiMesh       # (build 162) tyre tracks pressed into soft ground, a ring of strips
var _track_k := 0
var _track_last := {}        # wheel index -> where its last strip ended
var _in_water := false

var _tour := OS.get_environment("APEX_OFFROAD_TOUR") != ""   # test hook: a stop at each place
var _tour_k := -1
var _tour_order: Array = PLACE_ORDER + ["alley"]
var _tour_t := 12.0
var _drive := _parse_drive(OS.get_environment("APEX_OFFROAD_DRIVE"))   # test hook: "x,z;x,z;..."
var _drive_k := 0
var _drive_log := 0.0
var _drive_t := 0.0


static func _parse_drive(txt: String) -> Array:
	var out := []
	for w in txt.split(";", false):
		var xz := w.split(",")
		out.append(Vector2(float(xz[0]), float(xz[1])))
	return out


## The map's binary data, deflated for shipping (build 160, tools/pack_offroad_bins.py)
static func _bin(name: String) -> PackedByteArray:
	var raw := FileAccess.get_file_as_bytes("res://data/offroad/%s.bin" % name)
	var out := raw.decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	if out.is_empty() and not raw.is_empty():
		push_error("offroad: could not unpack %s.bin" % name)
	return out


## Test hook: drive through the waypoints with a plain steer-at-it autopilot and log the run.
var _drop := {}


## Test hook (build 162): APEX_OFFROAD_DROP="t:h:v,..." lifts the truck h metres at time t with v m/s
## forward and a little nose-down pitch, then logs how hard it lands: the fastest spin after the
## wheels touch, how high it bounces back off the ground and whether it ends upright.
func _drop_test(delta: float) -> void:
	var env := OS.get_environment("APEX_OFFROAD_DROP")
	if env == "":
		return
	for e in env.split(",", false):
		var f := e.split(":")
		var t := float(f[0])
		if _drive_t - delta < t and _drive_t >= t:
			var b: Basis = player.global_transform.basis
			player.global_position += Vector3.UP * float(f[1])
			player.linear_velocity = -b.z * (float(f[2]) if f.size() > 2 else 0.0)
			player.angular_velocity = b.x * -0.35
			_drop = {"t": _drive_t, "h": float(f[1]), "touch": -1.0, "w": 0.0, "low": 1e9, "bounce": 0.0, "v": player.linear_velocity.length()}
	if _drop.is_empty():
		return
	var dt: float = _drive_t - float(_drop.t)
	var y: float = player.global_position.y - height_at(player.global_position.x, player.global_position.z)
	if float(_drop.touch) < 0.0 and dt > 0.15 and player.grounded >= 1:
		_drop.touch = dt
		_drop.low = y
	if float(_drop.touch) >= 0.0:
		_drop.w = maxf(float(_drop.w), player.angular_velocity.length())
		_drop.low = minf(float(_drop.low), y)
		_drop.bounce = maxf(float(_drop.bounce), y - float(_drop.low))
	if OS.get_environment("APEX_DROP_TRACE") != "" and dt < 2.5 and Engine.get_physics_frames() % 3 == 0:
		var cs := ""
		for w in player.wheels:
			cs += " %.2f/%d" % [w.comp, int(w.fz)]
		print("DTR %.2f y %.2f vy %.2f%s" % [dt, y, player.linear_velocity.y, cs])
	if dt > 4.0:
		print("DROP h %.1f v %.1f touch %.2fs max spin %.2f rad/s bounce %.2f m upright %.2f grounded %d" % [_drop.h, _drop.v, _drop.touch, _drop.w, _drop.bounce, player.global_transform.basis.y.y, player.grounded])
		_drop = {}


func _drive_step(delta: float) -> void:
	_drive_t += delta
	if _drive_t <= delta and OS.get_environment("APEX_OFFROAD_LOW") != "":
		player.low_range = true   # test hook: start in low range
	if _drive_t <= delta and OS.get_environment("APEX_OFFROAD_LOCK") != "":
		player.diff_lock = true   # test hook: start with the diffs locked
	if _drive_t <= delta:
		_winch_style()
	var wt := float(OS.get_environment("APEX_OFFROAD_WINCH")) if OS.get_environment("APEX_OFFROAD_WINCH") != "" else -1.0
	if wt > 0.0 and _drive_t - delta < wt and _drive_t >= wt:
		winch_toggle()   # test hook: open the anchor picker at this time
		print("DRIVE winch pick at t %.1f: %d anchors, picked %d" % [_drive_t, _pick.size(), _pick_k])
		for e in _pick:
			print("  anchor bearing %.0f deg  %.1f m  at %s" % [rad_to_deg(e[0]), e[2], e[1]])
	if wt > 0.0 and _drive_t - delta < wt + 1.5 and _drive_t >= wt + 1.5 and _pick_on:
		# ...then step round APEX_OFFROAD_WINCHSTEP anchors and hook that one
		if OS.get_environment("APEX_OFFROAD_WINCHREAR") != "":
			# the anchor most nearly straight behind
			var bk := 0
			for i in _pick.size():
				if absf(float(_pick[i][0]) - PI) < absf(float(_pick[bk][0]) - PI):
					bk = i
			_pick_k = bk
		_pick_cycle(int(OS.get_environment("APEX_OFFROAD_WINCHSTEP")))
		var a: Vector3 = _pick[_pick_k][1]
		_pick_hook()
		print("DRIVE winch hooked %s at %s, rear %s" % [_winch_on, a, _winch_rear])
	_drop_test(delta)
	for st in OS.get_environment("APEX_OFFROAD_SHOTS").split(",", false):
		if _drive_t - delta < float(st) and _drive_t >= float(st):
			DirAccess.make_dir_recursive_absolute(Prof.shot_dir())
			get_viewport().get_texture().get_image().save_png(Prof.shot_dir() + "/drive_%03d.png" % int(float(st)))
	var p: Vector3 = player.global_position
	if _drive_k >= _drive.size():
		player.in_throttle = 0.0
		player.in_brake = 1.0
		return
	var tgt: Vector2 = _drive[_drive_k]
	var local: Vector3 = player.global_transform.basis.inverse() * (Vector3(tgt.x, p.y, tgt.y) - p)
	var steer := clampf(local.x / maxf(absf(local.z), 4.0) * 2.0, -1.0, 1.0)
	player.in_steer = steer
	var v: float = player.linear_velocity.length()
	player.in_throttle = 0.0 if v > 11.0 else (0.45 if v > 7.0 else (0.85 if v > 4.0 else 1.0))
	player.in_brake = 0.0
	if Vector2(p.x, p.z).distance_to(tgt) < 12.0:
		print("DRIVE reached %d at t %.1f (%.0f, %.1f, %.0f)" % [_drive_k, _drive_t, p.x, p.y, p.z])
		_drive_k += 1
	_drive_log += delta
	if _drive_log >= 2.0:
		_drive_log = 0.0
		var lv := water_at(p.x, p.z)
		print("DRIVE t %.0f pos (%.0f, %.1f, %.0f) ground %.1f v %.1f km/h up %.2f water %s steer %.2f gear %d" % [_drive_t, p.x, p.y, p.z, height_at(p.x, p.z), v * 3.6, player.global_transform.basis.y.y, ("%.2f deep" % (lv - height_at(p.x, p.z))) if lv > -999.0 else "-", steer, player.gear])
		if OS.get_environment("WLOG") != "":
			for w in player.wheels:
				print("     %s surf %d fz %d kap %.2f om %.1f drive %d fx %d contact %s" % [w.name, w.surface, w.fz, w.kappa, w.omega, w.drive_t, w.fx, w.contact])
			print("     rpm %d thr_eff %.2f tc %.2f" % [player.rpm, player.throttle_eff, player.tc_cut])
var _panel: PanelContainer
var _area_l: Label
var _alt_l: Label
var _grid: GridContainer
var _map: Control

# (build 167) the new map's places, in the order the HUD's buttons and the tour go
const PLACE_NAMES := {"camp": "Camp", "bowl": "Snow Bowl", "ridge": "Snow Ridge", "ice": "Ice River", "lake": "Granite Lake",
	"granite": "Granite Heights", "falls": "Granite Falls", "creek": "Creek Road", "mudwood": "Mudwood", "logging": "Logging Track",
	"bog": "Mud Bog", "ford": "Red Ford", "butte": "Spire Butte", "slot": "Slot Canyon", "pond": "Reed Pond", "mesa": "Mesa Steps",
	"hoodoos": "Hoodoo Plateau", "shallows": "Red Shallows", "slickrock": "Slickrock Desert", "redwall": "Redwall Canyon",
	"bridge": "Log Bridge", "berm": "Berm Climb", "garden": "Rock Garden", "pit": "Mud Pit"}
# (build 178) the junction obstacles go beside the places they lie between
const PLACE_ORDER := ["camp", "bridge", "berm", "ford", "creek", "falls", "lake", "granite", "ice", "bowl", "ridge", "mudwood",
	"logging", "bog", "pit", "butte", "slot", "pond", "garden", "redwall", "slickrock", "mesa", "hoodoos", "shallows"]


## The terrain's surface for the car: one heightmap body holds sand, rock, mud and grass, so the
## wheel asks for the surface where it touches (car.gd, build 160).
class Ground extends StaticBody3D:
	var surf: PackedByteArray
	var n := 1025
	var res := 2.0
	var x0 := -1024.0

	func surface_at(p: Vector3) -> int:
		var i := clampi(int(round((p.x - x0) / res)), 0, n - 1)
		var j := clampi(int(round((p.z - x0) / res)), 0, n - 1)
		return surf[j * n + i]


func build(r) -> void:
	race = r
	process_priority = 101   # (build 179 perf) after the camera has moved, so the close-up refill sees this frame's view
	track = r.track
	_q = int(r.game.setting("quality")) if r.get("game") != null else 2
	meta = JSON.parse_string(FileAccess.get_file_as_string("res://data/offroad/map.json"))
	N = int(meta.n)
	RES = float(meta.res)
	X0 = float(meta.x0)
	WN = int(meta.water_n)
	heights = _bin("height").to_float32_array()
	surf = _bin("surf")
	level = _bin("level").to_float32_array()
	var t0 := Time.get_ticks_msec()
	_terrain()
	var t1 := Time.get_ticks_msec()
	_collision()
	var t2 := Time.get_ticks_msec()
	_water()
	_waterfall()
	var t3 := Time.get_ticks_msec()
	_props()
	var t4 := Time.get_ticks_msec()
	_colliders()
	var t5 := Time.get_ticks_msec()
	_signs()
	_splash_fx()
	_tracks_make()
	_rings_make()
	for k in meta.places:
		var pl: Dictionary = meta.places[k]
		var p := Vector3(pl.p[0], pl.p[1], pl.p[2])
		places[k] = _pose(p, Vector3(pl.f[0], 0, pl.f[1]))
	_alley()
	_hoodoos()
	_slabs()
	_poles()
	_bridges()
	_snowfall_make()
	_ruts()
	_flags_build()
	_winch_build()
	var at := OS.get_environment("APEX_OFFROAD")
	start_xf = places.get(at, places.camp)
	var at_xz := OS.get_environment("APEX_OFFROAD_AT").split(",", false)
	if at_xz.size() >= 4:
		# test hook: start anywhere, nose along (fx, fz)
		var px := float(at_xz[0])
		var pz := float(at_xz[1])
		start_xf = _pose(Vector3(px, maxf(height_at(px, pz), water_at(px, pz)), pz), Vector3(float(at_xz[2]), 0.0, float(at_xz[3])))
	_last_dry = start_xf
	print("OFFROAD built: terrain %d ms, collision %d ms, water %d ms, props %d ms, colliders %d ms" % [t1 - t0, t2 - t1, t3 - t2, t4 - t3, t5 - t4])


## A car on the ground at p, nose along f.
func _pose(p: Vector3, f: Vector3, lift := 0.6) -> Transform3D:
	f = Vector3(f.x, 0, f.z).normalized()
	var rgt := f.cross(Vector3.UP).normalized()
	return Transform3D(Basis(rgt, Vector3.UP, -f), Vector3(p.x, height_at(p.x, p.z), p.z) + Vector3.UP * lift)


## The ground's height at x, z (between the 2 m samples).
func height_at(x: float, z: float) -> float:
	var fx := clampf((x - X0) / RES, 0.0, N - 1.001)
	var fz := clampf((z - X0) / RES, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(heights[j * N + i], heights[j * N + i + 1], tx)
	var b := lerpf(heights[(j + 1) * N + i], heights[(j + 1) * N + i + 1], tx)
	return lerpf(a, b, tz)


## The water's level at x, z, or -1000 where there's none (4 m grid).
func water_at(x: float, z: float) -> float:
	var i := clampi(int(round((x - X0) / 4.0)), 0, WN - 1)
	var j := clampi(int(round((z - X0) / 4.0)), 0, WN - 1)
	return level[j * WN + i]


func _tex(path: String) -> Texture2D:
	# mipmaps made here: the imported texture has none, and the far ground shimmered without them
	var img: Image = (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------------------------ the ground
## One grid per detail level, 256 m square, samples `step` apart (in 2 m units), with a skirt
## round the edge (y = 1, pushed down by the shader) that hides the cracks between levels.
func _grid_mesh(step: int) -> ArrayMesh:
	var cells := 128 / step
	var m := cells + 1
	var vs := PackedVector3Array()
	var ix := PackedInt32Array()
	for j in m:
		for i in m:
			vs.append(Vector3(i * step * RES, 0.0, j * step * RES))
	for j in cells:
		for i in cells:
			var a := j * m + i
			ix.append_array([a, a + 1, a + m + 1, a, a + m + 1, a + m])
	# the skirt: each edge vertex again, one row down
	var ring := []
	for i in m:
		ring.append(i)
	for j in range(1, m):
		ring.append(j * m + cells)
	for i in range(cells - 1, -1, -1):
		ring.append(cells * m + i)
	for j in range(cells - 1, 0, -1):
		ring.append(j * m)
	var base := vs.size()
	for k in ring.size():
		var v: Vector3 = vs[ring[k]]
		vs.append(Vector3(v.x, 1.0, v.z))
	for k in ring.size():
		var k2 := (k + 1) % ring.size()
		var a: int = ring[k]
		var b: int = ring[k2]
		ix.append_array([a, base + k, b, b, base + k, base + k2])
		ix.append_array([a, b, base + k, b, base + k2, base + k])   # both faces: the skirt is seen from either side
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_INDEX] = ix
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _terrain() -> void:
	var img := Image.create_from_data(N, N, false, Image.FORMAT_RF, heights.to_byte_array())
	var htex := ImageTexture.create_from_image(img)
	_colour_tex = _tex("res://assets/offroad/colour.png")
	_terrain_mat = race.builder._shader_mat(TERRAIN, {"hmap": htex, "cmap": _colour_tex, "nmap": _tex("res://assets/offroad/normal.png"),
		"origin": Vector2(X0, X0), "span": (N - 1) * RES, "res": RES, "last": float(N - 1)})
	# detail levels: 2, 4, 8 and 16 m between samples; how far each reaches from the tile's middle
	var steps := [1, 2, 4, 8]
	var reach := [300.0, 620.0, 1250.0, 0.0] if _q >= 2 else ([240.0, 520.0, 1100.0, 0.0] if _q == 1 else [190.0, 420.0, 900.0, 0.0])
	var meshes := []
	for s in steps:
		meshes.append(_grid_mesh(s))
	var tn := int(meta.tiles.n)
	var size := float(meta.tiles.size)
	for tj in tn:
		for ti in tn:
			var mm: Array = meta.tiles.minmax[tj * tn + ti]
			var aabb := AABB(Vector3(0, float(mm[0]) - 20.0, 0), Vector3(size, float(mm[1]) - float(mm[0]) + 22.0, size))
			for k in steps.size():
				var mi := MeshInstance3D.new()
				mi.mesh = meshes[k]
				mi.material_override = _terrain_mat
				mi.custom_aabb = aabb
				mi.position = Vector3(X0 + ti * size, 0.0, X0 + tj * size)
				mi.visibility_range_begin = 0.0 if k == 0 else reach[k - 1]
				mi.visibility_range_end = reach[k]
				# (build 171) the shader eases this level into the next one's shape before the swap
				mi.set_instance_shader_parameter("lod_c", mi.position + aabb.get_center())
				mi.set_instance_shader_parameter("lod_b", Vector2(float(reach[k]), float(steps[k])))
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.layers = 1 | GROUND_LAYER
				add_child(mi)


func _collision() -> void:
	var body := Ground.new()
	body.name = "OffroadGround"
	body.surf = surf
	body.n = N
	body.res = RES
	body.x0 = X0
	body.set_meta("surface", 2)
	var hs := HeightMapShape3D.new()
	hs.map_width = N
	hs.map_depth = N
	hs.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3(RES, 1.0, RES)
	cs.position = Vector3(X0 + (N - 1) * RES * 0.5, 0.0, X0 + (N - 1) * RES * 0.5)
	body.add_child(cs)
	add_child(body)


## (build 163) the deep ruts: each run a grid of rows (1 m apart, along the road) by columns (0.5 m
## across) from ruts.bin [x, y, z, nx, ny, nz, wet], drawn with the ground shader and solid to the
## wheels as deep mud (surface 6)
func _ruts() -> void:
	if not meta.has("ruts"):
		return
	var raw := _bin("ruts").to_float32_array()
	var mat: ShaderMaterial = race.builder._shader_mat(_rut_shader(), {"hmap": _terrain_mat.get_shader_parameter("hmap"), "cmap": _colour_tex,
		"nmap": _terrain_mat.get_shader_parameter("nmap"), "origin": Vector2(X0, X0), "span": (N - 1) * RES, "res": RES, "last": float(N - 1)})
	if _terrain_mat.get_shader_parameter("fx_noise") != null:
		mat.set_shader_parameter("fx_noise", _terrain_mat.get_shader_parameter("fx_noise"))
	var body := StaticBody3D.new()
	body.name = "Ruts"
	body.set_meta("surface", 6)
	add_child(body)
	# (build 169) the narrow snow trails' ruts: packed snow (7), not mud
	var snow_body := StaticBody3D.new()
	snow_body.name = "SnowRuts"
	snow_body.set_meta("surface", 7)
	add_child(snow_body)
	for r in meta.ruts:
		var rows := int(r[0])
		var cols := int(r[1])
		var off := int(r[2])
		var snowy: bool = r.size() > 3 and int(r[3]) == 1
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		var cs := PackedColorArray()
		vs.resize(rows * cols)
		ns.resize(rows * cols)
		cs.resize(rows * cols)
		for k in rows * cols:
			var b := (off + k) * 7
			vs[k] = Vector3(raw[b], raw[b + 1], raw[b + 2])
			ns[k] = Vector3(raw[b + 3], raw[b + 4], raw[b + 5])
			cs[k] = Color(raw[b + 6], 0.0, 0.0)
		var ix := PackedInt32Array()
		var faces := PackedVector3Array()
		for j in rows - 1:
			for i in cols - 1:
				var a := j * cols + i
				# wound so the top faces up (columns run left to right across the road)
				ix.append_array([a, a + cols, a + 1, a + 1, a + cols, a + cols + 1])
				faces.append_array([vs[a], vs[a + cols], vs[a + 1], vs[a + 1], vs[a + cols], vs[a + cols + 1]])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vs
		arr[Mesh.ARRAY_NORMAL] = ns
		arr[Mesh.ARRAY_COLOR] = cs
		arr[Mesh.ARRAY_INDEX] = ix
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 300.0 if _q >= 1 else 220.0
		mi.layers = 1 | GROUND_LAYER
		add_child(mi)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape.backface_collision = true
		var cs3 := CollisionShape3D.new()
		cs3.shape = shape
		(snow_body if snowy else body).add_child(cs3)


# ------------------------------------------------------------------------------------- the water
func _water() -> void:
	var raw := _bin("water").to_float32_array()
	var mat: ShaderMaterial = race.builder._shader_mat(WATER, {})
	for ch in meta.water_chunks:
		var off: int = int(ch[2])
		var cnt: int = int(ch[3])
		var vs := PackedVector3Array()
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var cs := PackedColorArray()
		vs.resize(cnt)
		uv.resize(cnt)
		uv2.resize(cnt)
		cs.resize(cnt)
		# (build 174) eight floats a corner: position, depth, running, foam, which way it runs
		for k in cnt:
			var b := (off + k) * 8
			vs[k] = Vector3(raw[b], raw[b + 1], raw[b + 2])
			uv[k] = Vector2(raw[b + 3], raw[b + 4])
			cs[k] = Color(raw[b + 5], 0.0, 0.0)
			uv2[k] = Vector2(raw[b + 6], raw[b + 7])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vs
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_COLOR] = cs
		var nn := PackedVector3Array()
		nn.resize(cnt)
		nn.fill(Vector3.UP)
		arr[Mesh.ARRAY_NORMAL] = nn
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 1600.0
		add_child(mi)


## The falls: a sheet of water from the lip of the shelf down the cliff into the pool, mist where
## it lands and a pale ring of churned water.
func _waterfall() -> void:
	var f: Dictionary = meta.fall
	var top := Vector3(f.top[0], f.top[1], f.top[2])
	var d := Vector3(f.dir[0], 0.0, f.dir[1]).normalized()
	var side := d.cross(Vector3.UP).normalized()
	var w: float = float(f.width)
	var bottom: float = float(f.bottom_y)
	var vs := PackedVector3Array()
	var uv := PackedVector2Array()
	var rows := 16
	var prev := []
	for k in rows + 1:
		var t := float(k) / rows
		var y := lerpf(top.y + 0.3, bottom - 0.2, t)
		# the water leaves the lip and falls clear of the face, out over the pool
		var out := 1.0 + sqrt(t) * 7.0
		var c := top + d * out
		c.y = y
		# keep it in front of the cliff: never inside the ground
		var gh := height_at(c.x, c.z)
		var push := 0
		while gh > y - 0.4 and push < 20:
			c += d * 0.5
			gh = height_at(c.x, c.z)
			push += 1
		var ww := w * (1.0 + t * 0.35)
		var a := c - side * ww * 0.5
		var b := c + side * ww * 0.5
		if k > 0:
			vs.append_array([prev[0], prev[1], b, prev[0], b, a])
			uv.append_array([Vector2(0, prev[2]), Vector2(1, prev[2]), Vector2(1, t), Vector2(0, prev[2]), Vector2(1, t), Vector2(0, t)])
		prev = [a, b, t]
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_TEX_UV] = uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sh := Shader.new()
	sh.code = FALL
	var mat := ShaderMaterial.new()
	mat.shader = sh
	Shaders.bind_noise(mat, FALL)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# mist and spray where it lands
	var land: Vector3 = prev[0].lerp(prev[1], 0.5)
	land.y = bottom
	var mist := CPUParticles3D.new()
	mist.amount = 36 if _q >= 1 else 16
	mist.lifetime = 2.6
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	mist.emission_sphere_radius = 4.0
	mist.direction = Vector3.UP
	mist.spread = 60.0
	mist.initial_velocity_min = 1.5
	mist.initial_velocity_max = 4.0
	mist.gravity = Vector3(0, -0.6, 0)
	mist.scale_amount_min = 3.0
	mist.scale_amount_max = 6.0
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pm.albedo_color = Color(0.94, 0.97, 1.0, 0.22)
	pm.vertex_color_use_as_albedo = true
	# (QA pass) soft round puffs: with no texture each one was a flat pale square at the foot of the falls
	pm.albedo_texture = RaceFx.dot_texture()
	pm.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	pm.distance_fade_min_distance = 1.0
	pm.distance_fade_max_distance = 4.0
	q.material = pm
	mist.mesh = q
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	grad.add_point(0.25, Color(1, 1, 1, 1.0))
	mist.color_ramp = grad
	mist.position = land + Vector3.UP * 0.6
	add_child(mist)
	_fall_mist = mist
	# (build 169, Jesse: "the waterfall goes into nothing") the falls now drop into a plunge pool:
	# churned white water where it lands, rings of foam drifting out over the pool, and spray
	# thrown up and out of the white water
	var wy := water_at(land.x, land.z)
	if wy < bottom - 3.0 or wy > bottom + 3.0:
		wy = bottom
	var foam := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(22.0, 22.0)
	pl.subdivide_width = 0
	pl.subdivide_depth = 0
	foam.mesh = pl
	var fsh := Shader.new()
	fsh.code = FOAM
	var fmat := ShaderMaterial.new()
	fmat.shader = fsh
	Shaders.bind_noise(fmat, FOAM)
	foam.material_override = fmat
	foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foam.position = Vector3(land.x, wy + 0.04, land.z) + d * 2.0
	add_child(foam)
	var spl := CPUParticles3D.new()
	spl.amount = 40 if _q >= 1 else 18
	spl.lifetime = 1.1
	spl.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	spl.emission_box_extents = Vector3(w * 0.55, 0.2, 1.2)
	spl.direction = Vector3(0, 1, 0)
	spl.spread = 38.0
	spl.initial_velocity_min = 3.0
	spl.initial_velocity_max = 6.5
	spl.gravity = Vector3(0, -9.0, 0)
	spl.scale_amount_min = 0.5
	spl.scale_amount_max = 1.3
	var sq := QuadMesh.new()
	sq.size = Vector2(0.9, 0.9)
	var spm := pm.duplicate() as StandardMaterial3D
	spm.albedo_color = Color(1.0, 1.0, 1.0, 0.55)
	sq.material = spm
	spl.mesh = sq
	var sgrad := Gradient.new()
	sgrad.set_color(0, Color(1, 1, 1, 0.9))
	sgrad.set_color(1, Color(1, 1, 1, 0.0))
	spl.color_ramp = sgrad
	var scale_c := Curve.new()
	scale_c.add_point(Vector2(0, 0.6))
	scale_c.add_point(Vector2(1, 1.6))
	spl.scale_amount_curve = scale_c
	spl.transform = Transform3D(Basis.looking_at(d, Vector3.UP).rotated(Vector3.UP, PI), Vector3(land.x, wy + 0.2, land.z))
	add_child(spl)
	_fall_splash = spl


## (QA pass) the falls' mist runs on the CPU: it only runs while the camera is near enough to see it
func _fall_mist_step(cam_p: Vector3) -> void:
	if _fall_mist == null:
		return
	var near := cam_p.distance_squared_to(_fall_mist.global_position) < 420.0 * 420.0
	if near != _fall_mist.emitting:
		_fall_mist.emitting = near
		_fall_mist.visible = near
		if _fall_splash:
			_fall_splash.emitting = near
			_fall_splash.visible = near


# ------------------------------------------------------------------------------ plants and rocks
func _prop_mat(near_cut: float, far_cut: float, sway: float) -> ShaderMaterial:
	var m: ShaderMaterial = race.builder._shader_mat(PROP, {"near_cut": near_cut, "far_cut": far_cut, "sway": sway})
	_prop_mats.append(m)
	return m


## A far-off stand-in for a tree or cactus: a trunk and a two-cone crown in the piece's own
## colours, a few dozen triangles.
func _far_mesh(src: ArrayMesh, name: String) -> ArrayMesh:
	var ab := src.get_aabb()
	var h := ab.size.y
	var r := maxf(ab.size.x, ab.size.z) * 0.42
	var arr := src.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	# trunk colour from the lowest part; crown colour from what differs from it (the leaves),
	# so branches don't turn a far tree brown
	var bot := Color(0, 0, 0)
	var nb := 0
	for k in vs.size():
		if vs[k].y < h * 0.12:
			bot += cs[k]
			nb += 1
	bot = bot / maxf(nb, 1)
	var top := Color(0, 0, 0)
	var nt := 0
	var any_top := Color(0, 0, 0)
	var na := 0
	for k in vs.size():
		if vs[k].y > h * 0.3:
			any_top += cs[k]
			na += 1
			var c: Color = cs[k]
			if absf(c.r - bot.r) + absf(c.g - bot.g) + absf(c.b - bot.b) > 0.18:
				top += c
				nt += 1
	top = top / nt if nt > na / 8 else any_top / maxf(na, 1)
	top.a = 1.0
	bot.a = 1.0
	var pine := name.begins_with("Pine")
	var cactus := name.begins_with("Cactus")
	var y0 := 0.0 if cactus else h * (0.12 if pine else 0.3)
	# crown outline from its base up: (height share, radius share)
	var prof := [Vector2(0, 0), Vector2(0.25, 0.85), Vector2(0.6, 1.0), Vector2(0.88, 0.6), Vector2(1, 0)]
	if pine:
		prof = [Vector2(0, 0), Vector2(0.06, 0.95), Vector2(1, 0)]
	elif cactus:
		r *= 0.45
		prof = [Vector2(0, 1), Vector2(0.9, 1), Vector2(1, 0)]
	var out_v := PackedVector3Array()
	var out_c := PackedColorArray()
	var out_n := PackedVector3Array()
	var sides := 6
	var tr := maxf(r * 0.08, 0.15)
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0), 0, sin(a0))
		var p1 := Vector3(cos(a1), 0, sin(a1))
		if y0 > 0.0:
			for v in [p0 * tr, p1 * tr, p1 * tr + Vector3.UP * y0, p0 * tr, p1 * tr + Vector3.UP * y0, p0 * tr + Vector3.UP * y0]:
				out_v.append(v)
				out_c.append(bot)
				out_n.append(Vector3(v.x, 0, v.z).normalized())
		for i in prof.size() - 1:
			var ya: float = lerpf(y0, h, prof[i].x)
			var yb: float = lerpf(y0, h, prof[i + 1].x)
			var ra: float = r * prof[i].y
			var rb: float = r * prof[i + 1].y
			var qa0 := p0 * ra + Vector3.UP * ya
			var qa1 := p1 * ra + Vector3.UP * ya
			var qb0 := p0 * rb + Vector3.UP * yb
			var qb1 := p1 * rb + Vector3.UP * yb
			var slope := Vector2(rb - ra, yb - ya)
			var shade := lerpf(0.78, 1.0, prof[i].x)
			for v in [qa0, qa1, qb1, qa0, qb1, qb0]:
				var radial := Vector3(v.x, 0, v.z).normalized()
				out_v.append(v)
				out_c.append(top * shade)
				out_n.append((radial * slope.y - Vector3.UP * slope.x).normalized())
	var a2 := []
	a2.resize(Mesh.ARRAY_MAX)
	a2[Mesh.ARRAY_VERTEX] = out_v
	a2[Mesh.ARRAY_NORMAL] = out_n
	a2[Mesh.ARRAY_COLOR] = out_c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
	return m


func _props() -> void:
	var raw := _bin("mm").to_float32_array()
	# distance bands (m) per quality: full detail, simplified, far shapes; low plants
	# (QA pass) full-detail trees to 85 m on High (was 95): past 85 m the simplified tree is a
	# few dozen pixels tall and reads the same, and the busiest views (falls, shelf) drew ~15%
	# fewer tree triangles
	var hi_d := 85.0 if _q >= 2 else (75.0 if _q == 1 else 55.0)
	var lo_d := 170.0 if _q >= 2 else (135.0 if _q == 1 else 100.0)
	var far_d := 1150.0 if _q >= 2 else (900.0 if _q == 1 else 650.0)
	var cover_d := 58.0 if _q >= 2 else (46.0 if _q == 1 else 32.0)   # (build 171) shorter now the ground is thicker with grass and litter
	var rock_hi := hi_d * 1.4
	var sun: DirectionalLight3D = race.builder.get("sun") if race.get("builder") != null else null
	var shadow_d := sun.directional_shadow_max_distance if sun != null else 110.0
	var rock_lo := 480.0 if _q >= 1 else 320.0
	var mats := {
		"hi_tree": _prop_mat(0.0, hi_d, 1.0), "lo_tree": _prop_mat(hi_d, lo_d, 0.0), "far": _prop_mat(lo_d, far_d, 0.0),
		"hi_rock": _prop_mat(0.0, rock_hi, 0.0), "lo_rock": _prop_mat(rock_hi, rock_lo, 0.0), "far_rock": _prop_mat(rock_lo, far_d, 0.0),
		"cover": _prop_mat(0.0, cover_d * COVER_SPLIT, 0.5), "cover_lo": _prop_mat(cover_d * COVER_SPLIT, cover_d, 0.0),
	}
	# (build 171, pop-in) the last band of each kind grows in from nothing instead of appearing whole
	mats["cover_lo"].set_shader_parameter("grow", 0.3)
	for k in ["hi_rock", "lo_rock", "far_rock"]:
		mats[k].set_shader_parameter("desat", 0.55)
	mats["far"].set_shader_parameter("grow", 0.1)
	mats["far_rock"].set_shader_parameter("grow", 0.1)
	# (build 169) the low plants bend flat under the truck and spring back after it
	for k in ["cover", "cover_lo"]:
		mats[k].set_shader_parameter("trample", 1.0)
		_trample_mats.append(mats[k])
	var types: Array = meta.types
	# close up: one MultiMesh per kind and band, refilled from the 32 m grid as the camera moves
	_near_raw = raw
	var nb := _bin("near").to_int32_array()
	for k in nb.size() / 5:
		var key := Vector2i(nb[k * 5], nb[k * 5 + 1])
		if not _near.has(key):
			_near[key] = PackedInt32Array()
		_near[key].append_array(PackedInt32Array([nb[k * 5 + 2], nb[k * 5 + 3], nb[k * 5 + 4]]))
		var t := nb[k * 5 + 2]
		if _near_sets.has(t):
			continue
		var name: String = types[t][0]
		var kind: String = types[t][1]
		var sets := []
		if kind == "trunk":
			sets.append(_near_mm(_prop_mesh(name, "hi"), mats.hi_tree, 0.0, hi_d, false))
			# its shadow from the far shape: a few dozen triangles instead of thousands
			if _q >= 1:
				var sh: Array = _near_mm(_prop_mesh(name, "far"), mats.hi_tree, 0.0, hi_d, true)
				sh[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				sh.append(NEAR_SHADOW)
				sets.append(sh)
			sets.append(_near_mm(_prop_mesh(name, "lo"), mats.lo_tree, hi_d, lo_d, false))
		elif kind == "rock" or kind == "log" or kind == "stump":
			var rd := rock_hi if kind == "rock" else hi_d
			sets.append(_near_mm(_prop_mesh(name, "hi"), mats.hi_rock, 0.0, rd, false))
			# (build 179 perf) the shadow from the simplified mesh, only as far as the sun draws
			# shadows: the full mesh drew in every shadow cascade, out past the shadows' own reach
			if _q >= 1:
				var rs: Array = _near_mm(_prop_mesh(name, "lo"), mats.hi_rock, 0.0, minf(rd, shadow_d), true)
				rs[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				rs.append(NEAR_SHADOW)
				sets.append(rs)
		else:
			sets.append(_near_mm(_prop_mesh(name, "hi"), mats.cover, 0.0, cover_d * COVER_SPLIT, false))
			sets.append(_near_mm(_prop_mesh(name, "lo"), mats.cover_lo, cover_d * COVER_SPLIT, cover_d, false))
		_near_sets[t] = sets
	_near_reach = maxf(lo_d, rock_hi)
	var pv := PausedView.new()
	pv.park = self
	pv.process_mode = Node.PROCESS_MODE_ALWAYS
	pv.process_priority = 101
	add_child(pv)
	_grids = [{"cells": _near, "cs": float(meta.near_cell), "sets": _near_sets, "reach": _near_reach, "slack": NEAR_SLACK, "step": 10.0}]
	# further out (build 179 perf): the simplified rocks and the far shapes come from the same
	# 32 m groups, gathered into coarser cells (64 m for the rocks, 128 m for the far trees) and
	# refilled the same way, one MultiMesh per kind and band. They were fixed MultiMeshes per kind
	# and 256 m (rocks) or 512 m (trees) cell: some 100 to 150 draws in a busy view, and every
	# cell that held the camera drew all its pieces, the near ones squeezed to nothing.
	var bands := {}
	for part in meta.mm:
		bands["%s:%d" % [part[0], int(part[1])]] = true
	var mid_sets := {}
	var far_sets := {}
	for t in types.size():
		var name: String = types[t][0]
		var rocky: bool = types[t][1] == "rock"
		if bands.has("lo:%d" % t):
			mid_sets[t] = [_near_mm(_prop_mesh(name, "lo"), mats.lo_rock, rock_hi, rock_lo, false)]
		if bands.has("far:%d" % t):
			var e: Array = _near_mm(_prop_mesh(name, "lo" if rocky else "far"), mats.far_rock if rocky else mats.far,
				rock_lo if rocky else lo_d, far_d, false)
			far_sets[t] = [e]
	var far_reach := far_d if not far_sets.is_empty() else 0.0
	# the rocks that go no further than the simplified band ease out at its end instead of
	# vanishing (all of them now: none has a far shape)
	var rock_far := false
	for t in far_sets:
		rock_far = rock_far or types[t][1] == "rock"
	if not rock_far:
		mats.lo_rock.set_shader_parameter("grow", 0.12)
	_grids.append({"cells": _gather(64.0, mid_sets), "cs": 64.0, "sets": mid_sets, "reach": rock_lo, "slack": 22.0, "step": 20.0})
	_grids.append({"cells": _gather(128.0, far_sets), "cs": 128.0, "sets": far_sets, "reach": far_reach, "slack": 40.0, "step": 36.0})
	for g in _grids:
		g["at"] = Vector3(INF, 0.0, INF)
		g["fwd"] = Vector2.ZERO
		g["half"] = 0.0


## (build 179 perf) the 32 m groups of the kinds in `sets`, gathered into cells of `cs` metres.
func _gather(cs: float, sets: Dictionary) -> Dictionary:
	var out := {}
	var near_cs: float = float(meta.near_cell)
	for key in _near:
		var arr: PackedInt32Array = _near[key]
		var big := Vector2i(int(floor(key.x * near_cs / cs)), int(floor(key.y * near_cs / cs)))
		for i in range(0, arr.size(), 3):
			if sets.has(arr[i]):
				if not out.has(big):
					out[big] = PackedInt32Array()
				out[big].append_array(PackedInt32Array([arr[i], arr[i + 1], arr[i + 2]]))
	return out


## (QA pass) where the small plants switch to their simplified mesh, as a share of their reach
## (was 0.45: a 1,200-triangle clover patch at 30 m is a few pixels from the chase camera)
const COVER_SPLIT := 0.38
var _near := {}           # 32 m cell -> [kind, offset, count, ...]
var _near_sets := {}      # kind -> [[MultiMeshInstance3D, from, to], ...]
var _near_raw := PackedFloat32Array()
var _near_reach := 200.0
var _mesh_cache := {}
var _col_shapes := {}


func _prop_mesh(name: String, band: String) -> Mesh:
	var key := band + ":" + name
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	name = name.trim_prefix("~")   # (build 171) loose litter: the same mesh, drawn close up only
	var dir := "res://assets/props/stage/" if name.begins_with("clump_") else "res://assets/props/offroad/"
	var m: Mesh
	if band == "hi":
		m = load(dir + name + ".res")
	elif band == "far":
		m = _far_mesh(load(dir + name + "_lo.res"), name)
	else:
		m = load(dir + name + "_lo.res")
	_mesh_cache[key] = m
	return m


func _near_mm(mesh: Mesh, mat: Material, from: float, to: float, shadow: bool) -> Array:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return [mi, from, to]


## Refill the close-up plants and rocks around the camera: only the cells that touch each band
## (with room for some travel before the next refill) go to the GPU.
## (build 179 perf) and only the cells the camera can see: each set is one MultiMesh, drawn
## whole wherever any of it is on screen (and in every shadow cascade), so a full ring round the
## camera sent everything behind it to the GPU too. The cells kept are those within the camera's
## view over the ground (from its field of view, the screen's shape and its pitch), widened by
## each cell's own angular size with the travel slack and by YAW_STEP + 3 degrees of turn before
## the next refill. The sets that only cast shadows keep a wider wedge (+14 degrees) and the whole
## ring within 34 m, for the shadows of things beside and behind the camera that fall into view.
## With the cockpit live (its mirror looks back) or the camera looking steeply down, the whole
## ring is kept as before. A cell's distance is now to its nearest and farthest corner rather
## than its middle less a margin. APEX_CONE_CHECK=1 counts any piece left out that was in view.
const NEAR_VIEW := 1
const NEAR_SHADOW := 2
const YAW_STEP := 12.0    # degrees of camera turn before the next refill
const NEAR_SLACK := 12.0  # metres of travel before the next refill
## each grid: cells (key -> [kind, offset, count, ...]), cs (cell size), sets (kind -> [[mi, from,
## to, mode], ...]), reach, slack (travel before the next refill), step, and at, fwd (the camera's
## heading over the ground, zero for the whole ring) and half (the view's half-width, degrees)
## at its last refill
var _grids := []


## The camera's heading over the ground and the half-width (degrees) of what it sees there,
## or a zero heading when the whole ring is needed.
func _near_view(cam: Camera3D) -> Array:
	var f := -cam.global_basis.z
	var fh := Vector2(f.x, f.z)
	if fh.length() < 0.2 or (cam.has_method("in_cockpit") and cam.in_cockpit()):
		return [Vector2.ZERO, 0.0]
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	var tv := tan(deg_to_rad(cam.fov) * 0.5)
	var th := tv * aspect
	if cam.keep_aspect == Camera3D.KEEP_WIDTH:
		th = tv
		tv = th / maxf(aspect, 0.01)
	# pitched down (or up), the near corners of the view reach wider than its middle
	var pitch := absf(asin(clampf(f.y, -1.0, 1.0)))
	var den := cos(pitch) - tv * sin(pitch)
	if den < 0.25:
		return [Vector2.ZERO, 0.0]
	return [fh.normalized(), rad_to_deg(atan(th / den))]


func _grid_refill(g: Dictionary, p: Vector3, view: Array) -> void:
	var t0 := Time.get_ticks_usec()
	g.at = p
	g.fwd = view[0]
	g.half = view[1]
	var fwd: Vector2 = view[0]
	var cone: bool = fwd != Vector2.ZERO
	var cells: Dictionary = g.cells
	var sets: Dictionary = g.sets
	var slack: float = g.slack
	var cs: float = g.cs
	var hc := cs * 0.5
	var c0 := Vector2i(int(floor((p.x - X0) / cs)), int(floor((p.z - X0) / cs)))
	var nr := int(ceil((float(g.reach) + slack + cs) / cs))
	var reach: float = g.reach + slack
	var cell_r := hc * 1.415 + slack
	# per mode (view, shadow): the ring kept whole, and the wedge's half-width in degrees
	var ring := [0.0, 0.0, 34.0]
	var wedge := [0.0, float(view[1]) + YAW_STEP + 3.0, float(view[1]) + YAW_STEP + 14.0]
	var bufs := {}
	var here := Vector2(p.x, p.z)
	for dz in range(-nr, nr + 1):
		for dx in range(-nr, nr + 1):
			var key := c0 + Vector2i(dx, dz)
			if not cells.has(key):
				continue
			var v := Vector2(X0 + (key.x + 0.5) * cs, X0 + (key.y + 0.5) * cs) - here
			var ex := maxf(absf(v.x) - hc, 0.0)
			var ez := maxf(absf(v.y) - hc, 0.0)
			var dmin := sqrt(ex * ex + ez * ez)
			if dmin > reach:
				continue
			var dmax := Vector2(absf(v.x) + hc, absf(v.y) + hc).length()
			# how far off the heading the cell lies, less its own angular size (degrees)
			var off := 0.0
			if cone:
				var d := v.length()
				off = rad_to_deg(acos(clampf(v.dot(fwd) / maxf(d, 0.001), -1.0, 1.0)) - asin(minf(cell_r / maxf(d, 0.001), 1.0)))
			var arr: PackedInt32Array = cells[key]
			for i in range(0, arr.size(), 3):
				for e in sets[arr[i]]:
					if dmin - slack > e[2] or dmax + slack < e[1]:
						continue
					if cone:
						var mode: int = e[3] if e.size() > 3 else NEAR_VIEW
						if dmin > ring[mode] and off > wedge[mode]:
							continue
					var mi: MultiMeshInstance3D = e[0]
					if not bufs.has(mi):
						bufs[mi] = PackedFloat32Array()
					bufs[mi].append_array(_near_raw.slice(arr[i + 1] * 12, (arr[i + 1] + arr[i + 2]) * 12))
	var n := 0
	for es in sets.values():
		for e in es:
			var mi: MultiMeshInstance3D = e[0]
			var buf: PackedFloat32Array = bufs.get(mi, PackedFloat32Array())
			mi.multimesh.instance_count = buf.size() / 12
			if buf.size() > 0:
				mi.multimesh.buffer = buf
			mi.visible = buf.size() > 0
			n += buf.size() / 12
	if _tour:
		print("OFFROAD refill %d m grid: %d instances, %.1f ms" % [int(cs), n, (Time.get_ticks_usec() - t0) / 1000.0])


func _process(_delta: float) -> void:
	if player and _shadow == null:
		_ground_shadow()
	if _shadow:
		_shadow.modulate.a = 0.62 * clampf(player._shadow_fade, 0.0, 1.0)
	var cam := _view_step()
	if cam:
		var p := cam.global_position
		_fall_mist_step(p)
		_snowfall_step(p)
	_trample_step()
	if _map:
		_map.queue_redraw()
	if _area_l and player:
		var pp: Vector3 = player.global_position
		_alt_l.text = "%d m up" % int(round(pp.y))
		var a := _area_at(pp.x, pp.z)
		if a != _area:
			_area = a
			_area_l.text = str(meta.areas.names[a])


## The plants' and rocks' distance bands and the refills follow the camera. (build 179 perf) The
## refills keep only what is in view, so while the game is paused (photo mode's free camera turns
## and moves with nothing else running) a helper that keeps going then refills the whole ring
## round the spot the camera was at, as before: the bands stay put round the car being pictured.
var _cam_p := Vector3.ZERO


func _view_step(paused := false) -> Camera3D:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var p := cam.global_position
	var view := [Vector2.ZERO, 0.0]
	var done := false   # one refill a frame, unless one is needed now
	if paused:
		p = _cam_p
	else:
		_cam_p = p
		for m in _prop_mats:
			m.set_shader_parameter("cam", p)
		view = _near_view(cam)
	var fw: Vector2 = view[0]
	for g in _grids:
		var gf: Vector2 = g.fwd
		var turn := 0.0
		if (fw == Vector2.ZERO) != (gf == Vector2.ZERO):
			turn = 180.0
		elif fw != Vector2.ZERO:
			turn = maxf(absf(rad_to_deg(fw.angle_to(gf))) - YAW_STEP, float(view[1]) - float(g.half) - 3.0) + YAW_STEP
		var at: Vector3 = g.at
		var moved := Vector2(p.x - at.x, p.z - at.z).length()
		if turn > YAW_STEP or moved > float(g.step):
			# a refill can wait a frame while what was kept still covers the view
			if done and turn < YAW_STEP + 2.5 and moved < float(g.slack) - 1.0:
				continue
			_grid_refill(g, p, view)
			done = true
	if _cone_check and not paused:
		_cone_miss(cam)
	return cam


## Test hook (build 179 perf, APEX_CONE_CHECK=1): each frame, count the pieces the refills left
## out for being off to the side that are in fact in view and in their band now.
var _cone_check := OS.get_environment("APEX_CONE_CHECK") != ""
var _cone_frames := 0
var _cone_misses := 0


func _cone_miss(cam: Camera3D) -> void:
	_cone_frames += 1
	var here := Vector2(cam.global_position.x, cam.global_position.z)
	var miss := 0
	var gi := 0
	for g in _grids:
		gi += 1
		var fwd: Vector2 = g.fwd
		if fwd == Vector2.ZERO:
			continue
		var at: Vector3 = g.at
		var cs: float = g.cs
		var hc := cs * 0.5
		var slack: float = g.slack
		var cell_r := hc * 1.415 + slack
		var wedge := [0.0, float(g.half) + YAW_STEP + 3.0, float(g.half) + YAW_STEP + 14.0]
		var ring := [0.0, 0.0, 34.0]
		for key in g.cells:
			var v := Vector2(X0 + (key.x + 0.5) * cs, X0 + (key.y + 0.5) * cs) - Vector2(at.x, at.z)
			var ex := maxf(absf(v.x) - hc, 0.0)
			var ez := maxf(absf(v.y) - hc, 0.0)
			var dmin := sqrt(ex * ex + ez * ez)
			if dmin > float(g.reach) + slack:
				continue
			var dmax := Vector2(absf(v.x) + hc, absf(v.y) + hc).length()
			var d := v.length()
			var off := rad_to_deg(acos(clampf(v.dot(fwd) / maxf(d, 0.001), -1.0, 1.0)) - asin(minf(cell_r / maxf(d, 0.001), 1.0)))
			var arr: PackedInt32Array = g.cells[key]
			for i in range(0, arr.size(), 3):
				for e in g.sets[arr[i]]:
					if dmin - slack > e[2] or dmax + slack < e[1]:
						continue
					var mode: int = e[3] if e.size() > 3 else NEAR_VIEW
					if not (dmin > ring[mode] and off > wedge[mode]):
						continue
					if mode != NEAR_VIEW:
						continue
					for k in range(arr[i + 1], arr[i + 1] + arr[i + 2]):
						var o := Vector3(_near_raw[k * 12 + 3], _near_raw[k * 12 + 7], _near_raw[k * 12 + 11])
						var dd := here.distance_to(Vector2(o.x, o.z))
						if dd < e[1] or dd >= e[2]:
							continue
						for q in [Vector3.ZERO, Vector3(2, 1, 0), Vector3(-2, 1, 0), Vector3(0, 1, 2), Vector3(0, 1, -2), Vector3(0, 4, 0)]:
							if cam.is_position_in_frustum(o + q):
								miss += 1
								if _cone_misses < 20:
									print("CONE miss grid %d kind %d at %.0f m, %.0f deg off, cam yaw moved %.1f" % [gi, arr[i], dd, off, rad_to_deg(fwd.angle_to(Vector2(-cam.global_basis.z.x, -cam.global_basis.z.z).normalized()))])
								_cone_misses += 1
								break
	if _cone_frames % 30 == 0:
		print("CONE check: %d frames, %d misses" % [_cone_frames, _cone_misses])


class PausedView extends Node:
	var park

	func _process(_delta: float) -> void:
		if get_tree().paused and is_instance_valid(park):
			park._view_step(true)


## The player's contact shadow out here (build 161): the flat quad every car carries is cut by
## bumps and ruts into a hard-edged patch, so in the playground it gives way to a decal that
## lies over the ground's shape, on the ground only (its own layer), tilting with the car.
func _ground_shadow() -> void:
	var cs: MeshInstance3D = player.contact_shadow
	if cs == null:
		return
	var sz: Vector2 = (cs.mesh as PlaneMesh).size
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for j in 64:
		for i in 64:
			var p := Vector2((i + 0.5) / 32.0 - 1.0, (j + 0.5) / 32.0 - 1.0)
			var qd := Vector2(absf(p.x) - 0.5, absf(p.y) - 0.66)
			var d := Vector2(maxf(qd.x, 0.0), maxf(qd.y, 0.0)).length() + minf(maxf(qd.x, qd.y), 0.0)
			var a := 1.0 - smoothstep(-0.3, 0.38, d)
			img.set_pixel(i, j, Color(0, 0, 0, a * a * (3.0 - 2.0 * a)))
	_shadow = Decal.new()
	_shadow.name = "GroundShadow"
	_shadow.texture_albedo = ImageTexture.create_from_image(img)
	_shadow.size = Vector3(sz.x, 3.0, sz.y)
	_shadow.cull_mask = GROUND_LAYER
	_shadow.upper_fade = 0.15
	_shadow.lower_fade = 0.4
	_shadow.distance_fade_enabled = true
	_shadow.distance_fade_begin = 60.0
	_shadow.distance_fade_length = 20.0
	cs.add_sibling(_shadow)
	_shadow.position = cs.position
	cs.visible = false


## Trunks and rocks the car hits: one body per 256 m square, shapes shared between like pieces.
func _colliders() -> void:
	var raw := _bin("props").to_float32_array()
	var types: Array = meta.types
	var bodies := {}
	var shapes := _col_shapes   # kept: the physics server only holds their ids
	var hull := {}
	for k in raw.size() / 6:
		var b := k * 6
		var t := int(raw[b])
		var name: String = types[t][0]
		var kind: String = types[t][1]
		var p := Vector3(raw[b + 1], raw[b + 2], raw[b + 3])
		var yaw := raw[b + 4]
		var s := raw[b + 5]
		if kind == "brush":
			# (build 169) brush has no physics shape: the park pushes back on the truck driving
			# through it and the plants flatten under it (_brush_step)
			_brush_add(p, (0.95 if name.begins_with("clump_") else 0.8) * s)
			continue
		var key := Vector2i(int(floor((p.x - X0) / 256.0)), int(floor((p.z - X0) / 256.0)))
		if not bodies.has(key):
			var sb := StaticBody3D.new()
			sb.set_meta("surface", 0)
			bodies[key] = sb
		var body: StaticBody3D = bodies[key]
		var shape: Shape3D
		var xf := Transform3D(Basis(Vector3.UP, yaw), p)
		if kind == "trunk":
			var r := _trunk_r(name) * s
			var h := 4.0 * s
			var sk := "t%.2f|%.1f" % [snappedf(r, 0.05), snappedf(h, 0.5)]
			if not shapes.has(sk):
				var cy := CylinderShape3D.new()
				cy.radius = snappedf(r, 0.05)
				cy.height = snappedf(h, 0.5)
				shapes[sk] = cy
			shape = shapes[sk]
			xf.origin += Vector3.UP * (h * 0.5 - 0.3)
		elif kind == "log":
			# (build 169) a fallen log: a round body lying along its length, solid to climb over
			var sq := snappedf(s, 0.1)
			var sk := "l%.1f" % sq
			if not shapes.has(sk):
				var cy := CylinderShape3D.new()
				cy.radius = 0.5 * sq
				cy.height = 4.6 * sq
				shapes[sk] = cy
			shape = shapes[sk]
			xf.basis = xf.basis * Basis(Vector3.RIGHT, PI * 0.5)
			xf.origin += Vector3.UP * 0.5 * sq
		else:
			var sq := snappedf(s, 0.2)
			var sk := "r%s|%.1f" % [name, sq]
			if not shapes.has(sk):
				if not hull.has(name):
					# a simplified hull, worked out once per kind of rock (and stump) and scaled after
					var lo: ArrayMesh = _prop_mesh(name, "lo")
					var cvx := lo.create_convex_shape(true, true)
					hull[name] = cvx.points
				var pts := PackedVector3Array()
				for v in hull[name]:
					pts.append(v * sq)
				var cv := ConvexPolygonShape3D.new()
				cv.points = pts
				shapes[sk] = cv
			shape = shapes[sk]
		# winch anchors (build 161): every trunk, and rocks big enough to hold
		if kind == "trunk":
			_anchor_add(p + Vector3.UP * 1.0)
		elif kind == "stump" or kind == "log":
			_anchor_add(p + Vector3.UP * 0.5 * s)
		elif s >= 1.2:
			_anchor_add(p + Vector3.UP * 0.6 * s)
		# straight to the physics server, before the body is in the world (each shape added to a
		# body already in the world rebuilds it)
		PhysicsServer3D.body_add_shape(body.get_rid(), shape.get_rid(), xf)
	for sb in bodies.values():
		add_child(sb)


## (build 169) brush: no physics shape (thousands of them would cost the phone's physics), so the
## park keeps them in 8 m cells and pushes back on the truck where it ploughs through, harder the
## faster it goes, and the plants lie down under it (the trail the prop shader reads)
const BRUSH_CELL := 8.0
var _brush := {}              # Vector2i -> PackedFloat32Array [x, z, r, ...]
var _trample_mats: Array = []
var _trail := PackedVector4Array()
var _trail_t := PackedFloat32Array()
var _trail_last := Vector3.INF
var _brush_n := 0.0           # how much brush the truck is in now (for the sound and the leaves)


func _brush_add(p: Vector3, r: float) -> void:
	var key := Vector2i(int(floor(p.x / BRUSH_CELL)), int(floor(p.z / BRUSH_CELL)))
	if not _brush.has(key):
		_brush[key] = PackedFloat32Array()
	_brush[key].append_array(PackedFloat32Array([p.x, p.z, r]))


func _brush_step(delta: float) -> void:
	var c = player
	var b: Basis = c.global_transform.basis
	var cp: Vector3 = c.global_position
	var fz: float = c.wheels[0].pos.z
	var rz: float = c.wheels[2].pos.z
	var a3: Vector3 = cp + b * Vector3(0, 0, fz - 0.4)
	var b3: Vector3 = cp + b * Vector3(0, 0, rz + 0.3)
	var a := Vector2(a3.x, a3.z)
	var ab := Vector2(b3.x, b3.z) - a
	var half: float = float(c.spec.dims.width) * 0.5
	var key := Vector2i(int(floor(cp.x / BRUSH_CELL)), int(floor(cp.z / BRUSH_CELL)))
	var n := 0.0
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var arr: PackedFloat32Array = _brush.get(key + Vector2i(di, dj), PackedFloat32Array())
			for i in range(0, arr.size(), 3):
				var q := Vector2(arr[i], arr[i + 1])
				var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
				var d := (a + ab * t).distance_to(q)
				var r: float = arr[i + 2] + half
				if d < r:
					n += clampf((r - d) / 0.8, 0.0, 1.0)
	_brush_n = lerpf(_brush_n, minf(n, 4.0), clampf(delta * 8.0, 0.0, 1.0))
	if n > 0.0 and c.grounded > 0:
		var v: Vector3 = c.linear_velocity
		var hv := Vector3(v.x, 0.0, v.z)
		var spd := hv.length()
		if spd > 0.3:
			# a bush grabs at the bumper and the tyres: about a tenth of the truck's weight per
			# bush at walking pace, more pushing hard through, never enough to stop a crawler
			var k := minf(n, 3.0) * (0.09 + 0.012 * minf(spd, 15.0))
			c.apply_central_force(-hv / spd * c.mass * 9.8 * k)


func _trample_step() -> void:
	if player == null or _trample_mats.is_empty():
		return
	var now := Time.get_ticks_msec() * 0.001
	var c = player
	var b: Basis = c.global_transform.basis
	var cp: Vector3 = c.global_position
	if _trail.is_empty():
		_trail.resize(12)
		_trail_t.resize(12)
		_trail_t.fill(-100.0)
	# the last ten places the truck has been, every metre or so; the two newest are its front and
	# rear axles now (held flat while it sits on them)
	if c.grounded > 0 and (_trail_last == Vector3.INF or cp.distance_to(_trail_last) > 1.1):
		_trail_last = cp
		for i in range(11, 2, -1):
			_trail[i] = _trail[i - 1]
			_trail_t[i] = _trail_t[i - 1]
		_trail[2] = Vector4(cp.x, cp.y, cp.z, 1.0)
		_trail_t[2] = now
	for i in range(2, 12):
		_trail[i].w = clampf(1.0 - (now - _trail_t[i]) / 5.0, 0.0, 1.0) * 0.95
	var f: Vector3 = cp + b * Vector3(0, 0, c.wheels[0].pos.z)
	var r: Vector3 = cp + b * Vector3(0, 0, c.wheels[2].pos.z)
	var on := 1.0 if c.grounded > 0 else 0.0
	_trail[0] = Vector4(f.x, f.y, f.z, on)
	_trail[1] = Vector4(r.x, r.y, r.z, on)
	for m in _trample_mats:
		m.set_shader_parameter("trail", _trail)


func _trunk_r(name: String) -> float:
	if name.begins_with("Cactus"):
		return 0.28
	if name.begins_with("Palm"):
		return 0.3
	if name.begins_with("Willow"):
		return 0.45
	if name.contains("Dead"):
		return 0.25
	if name.begins_with("Birch"):
		return 0.25
	return 0.35


# ------------------------------------------------------------------------- signs, splash, places
func _signs() -> void:
	for k in meta.places:
		if k == "camp":
			continue
		var pl: Dictionary = meta.places[k]
		var p := Vector3(pl.p[0], pl.p[1], pl.p[2])
		var f := Vector3(pl.f[0], 0, pl.f[1]).normalized()
		var at := p - f.cross(Vector3.UP) * 5.0
		at.y = height_at(at.x, at.z)
		_post(at, PLACE_NAMES.get(k, k))
	# the camp: a few posts and a sign at the start
	var c: Dictionary = meta.places.camp
	_post(Vector3(c.p[0] + 6.0, height_at(c.p[0] + 6.0, c.p[2] - 4.0), c.p[2] - 4.0), "Off-Road Playground")


func _post(at: Vector3, text: String) -> void:
	var post := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.22, 3.2, 0.22)
	post.mesh = bm
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.29, 0.17)
	Toon.std(wood, false)
	post.material_override = wood
	post.position = at + Vector3.UP * 1.5
	add_child(post)
	var board := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(2.8, 0.75, 0.12)
	board.mesh = bb
	board.material_override = wood
	board.position = at + Vector3.UP * 2.9
	add_child(board)
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.012
	l.outline_size = 10
	l.modulate = Color(1.0, 0.94, 0.8)
	l.outline_modulate = Color(0.12, 0.08, 0.04)
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.visibility_range_end = 180.0
	l.position = at + Vector3.UP * 3.6
	add_child(l)


func _splash_fx() -> void:
	# (build 162) soft spray in place of the old flat squares: round fading puffs that grow as they
	# fly, thrown back and up off the tyres, a low bow wave out the sides at the front, a slow mist
	# over it all, and clods of mud off the tyres on the muddy trails
	var lo := _q < 1
	# (QA pass) a little thinner and greyer: at full strength the spray read as white steam round the truck
	_splash = _fx_emitter(64 if not lo else 28, 0.85, [Color(0.78, 0.79, 0.75, 0.0), Color(0.8, 0.81, 0.77, 0.55), Color(0.72, 0.72, 0.66, 0.0)], 0.3, 0.85, 0.35, 18.0, 9.0)
	_bow = _fx_emitter(44 if not lo else 18, 0.6, [Color(0.82, 0.83, 0.79, 0.0), Color(0.82, 0.83, 0.79, 0.55), Color(0.76, 0.76, 0.72, 0.0)], 0.28, 0.7, 0.25, 30.0, 9.0)
	_mist = _fx_emitter(14 if not lo else 6, 1.6, [Color(0.85, 0.88, 0.9, 0.0), Color(0.85, 0.88, 0.9, 0.16), Color(0.85, 0.88, 0.9, 0.0)], 1.0, 2.6, 0.15, 40.0, 1.2)
	_mud = _fx_emitter(56 if not lo else 24, 0.9, [Color(0.17, 0.12, 0.08, 0.0), Color(0.2, 0.14, 0.09, 1.0), Color(0.2, 0.15, 0.1, 1.0), Color(0.2, 0.15, 0.1, 0.0)], 0.1, 0.34, 0.8, 24.0, 9.8)
	# (build 169) fine brown spatter with the clods, and mud flung off the front tyres
	_mud_fine = _fx_emitter(48 if not lo else 20, 0.6, [Color(0.25, 0.18, 0.12, 0.0), Color(0.26, 0.19, 0.12, 0.85), Color(0.24, 0.18, 0.12, 0.0)], 0.05, 0.12, 1.0, 30.0, 9.8)
	_mud_front = _fx_emitter(28 if not lo else 12, 0.7, [Color(0.17, 0.12, 0.08, 0.0), Color(0.2, 0.14, 0.09, 1.0), Color(0.2, 0.15, 0.1, 0.0)], 0.08, 0.24, 0.8, 26.0, 9.8)
	# the bow of powder the bumper pushes up in deep snow
	_plough = _fx_emitter(36 if not lo else 16, 0.9, [Color(0.82, 0.87, 0.95, 0.0), Color(0.84, 0.89, 0.96, 0.75), Color(0.86, 0.9, 0.96, 0.0)], 0.3, 0.9, 0.35, 40.0, 4.0)
	_cloudy(_plough)
	# (build 163) powder kicked up off the tyres in the snow
	_snow = _fx_emitter(40 if not lo else 16, 1.0, [Color(0.86, 0.9, 0.96, 0.0), Color(0.86, 0.9, 0.96, 0.7), Color(0.86, 0.9, 0.96, 0.0)], 0.3, 1.1, 0.3, 26.0, 3.0)
	# (QA pass) dust off the tyres on dry dirt, gravel and sand: slow lumpy clouds (the tyre-smoke
	# cloud shapes, not round dots) in the ground's own colour that hang behind the truck and settle
	_dust = _fx_emitter(26 if not lo else 12, 1.7, [Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.26), Color(1, 1, 1, 0.0)], 0.9, 1.8, 0.45, 30.0, -0.15)
	_cloudy(_dust)
	# (QA pass) the snow powder as the same lumpy clouds, a shade cooler than the snow: round white
	# dots vanished against the white ground
	_cloudy(_snow)
	(_snow.process_material as ParticleProcessMaterial).color_ramp = RaceFx._ramp([Color(0.78, 0.83, 0.92, 0.0), Color(0.8, 0.85, 0.94, 0.8), Color(0.84, 0.88, 0.95, 0.0)])
	(_dust.process_material as ParticleProcessMaterial).damping_min = 1.6
	(_dust.process_material as ParticleProcessMaterial).damping_max = 2.6
	var cimg := _colour_tex.get_image() if _colour_tex else null
	if cimg:
		if cimg.is_compressed():
			cimg.decompress()
		_colour_img = cimg


func _fx_emitter(amount: int, life: float, cols: Array, s0: float, s1: float, grow0: float, spread: float, grav: float) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = amount
	e.lifetime = life
	e.emitting = false
	e.local_coords = false
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-8, -3, -8), Vector3(16, 10, 16))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.8, 0.05, 0.25)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = spread
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, -grav, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.scale_min = s0
	pm.scale_max = s1
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	var sc := CurveTexture.new()
	var cv := Curve.new()
	cv.add_point(Vector2(0, grow0))
	cv.add_point(Vector2(1, 1.0))
	sc.curve = cv
	pm.scale_curve = sc
	pm.color_ramp = RaceFx._ramp(cols)
	e.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = RaceFx.dot_texture()
	# (QA pass) faded right in front of the lens: a puff thrown back into the chase camera is a
	# smear over the screen, and big see-through quads up close cost a phone the most
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 0.6
	m.distance_fade_max_distance = 2.4
	m.disable_receive_shadows = true
	q.material = m
	e.draw_pass_1 = q
	add_child(e)
	return e


## The tyre-smoke cloud shapes (race.gd) on an emitter in place of round dots, each puff a random one.
func _cloudy(e: GPUParticles3D) -> void:
	if not race.has_method("smoke_texture"):
		return
	var dm: StandardMaterial3D = (e.draw_pass_1 as QuadMesh).material
	dm.albedo_texture = race.smoke_texture()
	dm.particles_anim_h_frames = 2
	dm.particles_anim_v_frames = 2
	dm.particles_anim_loop = false
	var pm: ParticleProcessMaterial = e.process_material
	pm.anim_offset_max = 1.0
	pm.angle_min = -180.0
	pm.angle_max = 180.0


## Point one spray emitter: where (world), which way the drops fly (world), how hard, how much.
func _aim(e: GPUParticles3D, at: Vector3, dir: Vector3, half_w: float, v0: float, v1: float, ratio: float) -> void:
	e.global_transform = Transform3D(Basis(), at)
	var pm: ParticleProcessMaterial = e.process_material
	pm.direction = dir.normalized()
	pm.emission_box_extents.x = half_w
	pm.initial_velocity_min = v0
	pm.initial_velocity_max = v1
	e.amount_ratio = clampf(ratio, 0.05, 1.0)
	if not e.emitting:
		e.emitting = true


func _spray_step(wet: bool, lv: float, depth: float) -> void:
	var c = player
	var b: Basis = c.global_transform.basis
	var fwd: Vector3 = -b.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(0, 0, -1)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var v: Vector3 = c.linear_velocity
	var hv := Vector3(v.x, 0.0, v.z)
	var spd := hv.length()
	var half_w: float = float(c.spec.dims.width) * 0.42
	var rear_z: float = c.wheels[2].pos.z
	var front_z: float = c.wheels[0].pos.z
	var cp: Vector3 = c.global_position
	if wet and spd > 1.2:
		var dep := clampf(depth / 0.9, 0.2, 1.0)
		var rear := cp + b * Vector3(0, 0, rear_z + 0.2)
		rear.y = lv + 0.05
		var back := -hv / maxf(spd, 0.1)
		_aim(_splash, rear, back * 0.8 + Vector3.UP, half_w, spd * 0.25, clampf(spd * 0.55, 2.5, 9.0), dep * clampf(spd / 9.0, 0.15, 1.0))
		var front := cp + b * Vector3(0, 0, front_z - 0.3)
		front.y = lv + 0.02
		# the bow wave goes out both sides, so it gets a wide spread and a sideways-up push
		_aim(_bow, front, hv.normalized() * 0.5 + Vector3.UP * 0.7, half_w * 1.1, spd * 0.18, clampf(spd * 0.4, 1.5, 6.0), clampf((depth - 0.18) / 0.5, 0.0, 1.0) * clampf(spd / 7.0, 0.1, 1.0))
		(_bow.process_material as ParticleProcessMaterial).spread = 70.0
		_aim(_mist, cp + Vector3(0, lv - cp.y + 0.6, 0), Vector3.UP, half_w * 1.3, 0.3, 1.2, clampf((spd - 4.0) / 10.0, 0.0, 1.0) * dep)
	else:
		for e in [_splash, _bow, _mist]:
			if e.emitting:
				e.emitting = false
	# mud thrown off the tyres: from the rear wheels on mud, more the faster they turn
	var on_mud := false
	var on_snow := false
	var spin := 0.0
	var slip := 0.0
	var deep := 0.0
	for k in range(0, c.wheels.size()):
		var w = c.wheels[k]
		if not w.contact:
			continue
		# (build 169) every tyre on the soft stuff throws it, not just the rear ones spinning
		if w.surface == 5 or w.surface == 6:
			on_mud = true
			spin = maxf(spin, absf(w.omega * w.radius))
			slip = maxf(slip, absf(w.omega * w.radius) - spd)
		elif w.surface == 7 or w.surface == 8:
			on_snow = true
			spin = maxf(spin, absf(w.omega * w.radius))
			slip = maxf(slip, absf(w.omega * w.radius) - spd)
			if w.surface == 8:
				deep = maxf(deep, w.sink)
	var throw := clampf(maxf(slip, 0.0) / 6.0 + maxf(spd - 2.0, 0.0) / 12.0, 0.0, 1.0)
	if on_snow and not wet and (spin > 1.5 or spd > 2.5):
		var rp2 := cp + b * Vector3(0, -0.2, rear_z + 0.3)
		var dirs: Vector3 = b.z * (1.0 if c.wheels[2].omega >= 0.0 else -1.0)
		_aim(_snow, rp2, dirs * 0.7 + Vector3.UP * 0.9, half_w * 1.1, spin * 0.15, clampf(spin * 0.35, 1.5, 7.0), clampf(throw + 0.15, 0.2, 1.0))
		# deep powder: the bumper ploughs it up in a bow off the front
		if deep > 0.08 and spd > 1.5:
			var fr := cp + b * Vector3(0, -0.1, front_z - 0.4)
			_aim(_plough, fr, hv.normalized() * 0.4 + Vector3.UP * 0.8, half_w * 1.15, spd * 0.2, clampf(spd * 0.5, 1.5, 6.0), clampf(spd / 8.0, 0.2, 1.0))
			(_plough.process_material as ParticleProcessMaterial).spread = 65.0
		elif _plough.emitting:
			_plough.emitting = false
	else:
		if _snow.emitting:
			_snow.emitting = false
		if _plough.emitting:
			_plough.emitting = false
	# dust: dry dirt, gravel and sand behind the rear tyres, more the faster it goes and the more
	# the tyres spin; it takes the ground's colour so desert dust is red and the dunes' pale
	var on_dry := false
	var dk := 2
	var dspin := 0.0
	for k in range(2, c.wheels.size()):
		var w = c.wheels[k]
		if w.contact and (w.surface == 3 or w.surface == 4):
			on_dry = true
			dk = k
			dspin = maxf(dspin, absf(w.omega * w.radius))
	var kick := maxf(spd - 3.0, 0.0) / 9.0 + maxf(dspin - spd - 1.0, 0.0) / 6.0
	if on_dry and not wet and kick > 0.05:
		var now := Time.get_ticks_msec() * 0.001
		if now >= _dust_t and _colour_img:
			_dust_t = now + 0.4
			var wp: Vector3 = c.wheels[dk].hit
			var u := clampi(int((wp.x - X0) / ((N - 1) * RES) * _colour_img.get_width()), 0, _colour_img.get_width() - 1)
			var vv := clampi(int((wp.z - X0) / ((N - 1) * RES) * _colour_img.get_height()), 0, _colour_img.get_height() - 1)
			var gc := _colour_img.get_pixel(u, vv)
			var tint := Color(gc.r, gc.g, gc.b).lerp(Color(0.86, 0.8, 0.7), 0.35)
			((_dust.draw_pass_1 as QuadMesh).material as StandardMaterial3D).albedo_color = tint
		var dp := cp + b * Vector3(0, -0.25, rear_z + 0.45)
		var away := (-hv / maxf(spd, 0.1)) if spd > 1.0 else b.z
		_aim(_dust, dp, away * 0.6 + Vector3.UP * 0.8, half_w * 1.2, 0.6, clampf(1.4 + spd * 0.2, 1.6, 4.0), clampf(kick, 0.2, 1.0))
	elif _dust.emitting:
		_dust.emitting = false
	if on_mud and not wet and (spin > 1.5 or spd > 2.0):
		var rp := cp + b * Vector3(0, -0.15, rear_z + 0.35)
		var dirv: Vector3 = b.z * (1.0 if c.wheels[2].omega >= 0.0 else -1.0)
		# (build 169) clods off the tyre tops, high and far when they spin, and a spatter of fine
		# drops; the front tyres fling it too, up the wheel arches and the doors
		_aim(_mud, rp, dirv * 0.9 + Vector3.UP * 0.9, half_w, spin * 0.3, clampf(spin * 0.75, 2.5, 11.0), clampf(throw + 0.2, 0.25, 1.0))
		_aim(_mud_fine, rp + Vector3.UP * 0.1, dirv * 0.8 + Vector3.UP * 1.0, half_w * 1.1, spin * 0.25, clampf(spin * 0.6, 2.0, 9.0), clampf(throw, 0.1, 1.0))
		var fp := cp + b * Vector3(0, -0.1, front_z + 0.2)
		_aim(_mud_front, fp, dirv * 0.5 + Vector3.UP * 1.0, half_w * 1.05, spin * 0.2, clampf(spin * 0.5, 1.5, 7.0), clampf(throw * 0.8, 0.05, 1.0))
	else:
		for e in [_mud, _mud_fine, _mud_front]:
			if e.emitting:
				e.emitting = false


## (build 169) tyre tracks are dug in now: each piece is a short groove, its floor darker and
## pressed down a little, with a lip of pushed-up mud, sand or snow along each side, so a pass
## through the bog leaves real ruts (Jesse: "the mud isn't mud", "dug into"). x runs across the
## tyre (scaled to its width), z along it, y is metres up off the ground.
const TRACK_PROFILE := [[-0.95, -0.01, 0.0], [-0.72, 0.07, 0.25], [-0.56, 0.035, 0.55], [-0.42, 0.006, 0.92],
	[0.0, 0.0, 1.0], [0.42, 0.006, 0.92], [0.56, 0.035, 0.55], [0.72, 0.07, 0.25], [0.95, -0.01, 0.0]]
const TRACK_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
varying float groove;
varying float along;
void vertex() {
	groove = UV.x;
	along = UV.y;
}
void fragment() {
	// COLOR: the ground's own colour for the groove (rgb) and how wet it is (a); the lip is the
	// same stuff heaped up, lighter and drier
	// (the colour comes from the ground's colour map, in sRGB: brought to linear like the ground's)
	vec3 c = pow(COLOR.rgb, vec3(2.2)) * mix(1.25, 0.72, groove);
	// tread blocks pressed into the floor
	float tread = step(0.5, fract(along * 3.0 + step(0.0, groove - 0.9) * 0.5));
	c *= 1.0 - 0.12 * tread * smoothstep(0.85, 1.0, groove);
	ALBEDO = c;
	float wet = COLOR.a;
	ROUGHNESS = mix(0.95, 0.5, wet * groove);
	SPECULAR = mix(0.2, 0.3, wet * groove);
	// the piece's ends and sides fade into the ground
	float ends = smoothstep(0.0, 0.12, along) * smoothstep(1.0, 0.88, along);
	ALPHA = smoothstep(0.0, 0.35, groove) * mix(0.7, 1.0, ends);
}
"""


func _track_mesh() -> ArrayMesh:
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	var segs := 2
	for j in segs + 1:
		var z := -0.5 + float(j) / segs
		for k in TRACK_PROFILE.size():
			var pr: Array = TRACK_PROFILE[k]
			vs.append(Vector3(pr[0], pr[1], z))
			# the normal across the profile: the slope of the lip and the groove's walls
			var k0: int = maxi(k - 1, 0)
			var k1: int = mini(k + 1, TRACK_PROFILE.size() - 1)
			var dx: float = (TRACK_PROFILE[k1][0] - TRACK_PROFILE[k0][0]) * 0.6
			var dy: float = TRACK_PROFILE[k1][1] - TRACK_PROFILE[k0][1]
			ns.append(Vector3(-dy, maxf(dx, 0.01), 0.0).normalized())
			uv.append(Vector2(pr[2], float(j) / segs))
	var w := TRACK_PROFILE.size()
	for j in segs:
		for k in w - 1:
			var a := j * w + k
			ix.append_array([a, a + w, a + 1, a + 1, a + w, a + w + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_NORMAL] = ns
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _tracks_make() -> void:
	# one draw for every track on the map: grooves laid in the ground behind each tyre on grass,
	# sand, gravel, mud and snow; the oldest is reused when the ring is full
	_tracks = MultiMesh.new()
	_tracks.transform_format = MultiMesh.TRANSFORM_3D
	_tracks.use_colors = true
	_tracks.instance_count = 2000 if _q >= 1 else 900
	_tracks.visible_instance_count = 0
	_tracks.mesh = _track_mesh()
	var sh := Shader.new()
	sh.code = TRACK_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _tracks
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1100, -200, -1100), Vector3(2200, 800, 2200))
	add_child(mi)


## (build 175, Jesse 20:50Z: "visual wheel-sink offset in deep mud/snow") where a tyre has sunk into mud,
## snow or sand, the stuff it pushed aside stands in a low ring round it at the ground line, so the tyre
## reads as down in the ground and not cut off by it. One small mesh per wheel, one draw for them all.
const RING_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;
varying float rr;
void vertex() {
	rr = UV.x;
	// (175 QA) lit as flat ground (the mesh had no normals, and it shone pale lavender like a halo);
	// the lip is drawn in the colour: dark in the tyre's shadow at the foot, a lighter crest, then
	// fading into the ground
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	float crest = smoothstep(0.5, 0.64, rr) * (1.0 - smoothstep(0.66, 0.95, rr));
	ALBEDO = COLOR.rgb * (0.62 + 0.5 * crest);
	ROUGHNESS = mix(0.95, 0.5, COLOR.a);
	SPECULAR = mix(0.08, 0.3, COLOR.a);
	ALPHA = 1.0 - smoothstep(0.8, 1.0, rr);
}
"""
var _rings: MultiMesh


func _rings_make() -> void:
	var vs := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	var seg := 16
	var radii := [0.5, 0.62, 0.74, 1.0]
	var lift := [0.15, 1.0, 0.75, 0.0]
	for r in radii.size():
		for k in seg:
			var a := TAU * k / seg
			vs.append(Vector3(cos(a) * radii[r], lift[r], sin(a) * radii[r]))
			uv.append(Vector2(radii[r], 0.0))
	for r in radii.size() - 1:
		for k in seg:
			var a0 := r * seg + k
			var a1 := r * seg + (k + 1) % seg
			ix.append_array([a0, a0 + seg, a1, a1, a0 + seg, a1 + seg])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ix
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_rings = MultiMesh.new()
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_colors = true
	_rings.instance_count = 8
	_rings.visible_instance_count = 0
	_rings.mesh = mesh
	var sh := Shader.new()
	sh.code = RING_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _rings
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1100, -200, -1100), Vector3(2200, 800, 2200))
	add_child(mi)


func _rings_step() -> void:
	var c = player
	var n := 0
	var fwd: Vector3 = -c.global_transform.basis.z
	for w in c.wheels:
		if n >= _rings.instance_count:
			break
		var s: int = w.surface
		if not w.contact or _in_water or w.sink < 0.02 or not (s == 3 or (s >= 5 and s <= 8)):
			continue
		var up: Vector3 = w.normal
		var zz := (fwd - up * fwd.dot(up)).normalized()
		var sx := up.cross(zz).normalized()
		# the patch the sunk tyre pushes through: as long as the chord the ground cuts across the tyre
		var half := sqrt(maxf(2.0 * w.radius * w.sink - w.sink * w.sink, 0.0))
		var hgt := clampf(w.sink * 0.8, 0.02, 0.12)
		var b := Basis(sx * (w.width * 0.5 + 0.1) * 1.9, up * hgt, zz * maxf(half * 1.9, w.width))
		var col: Color
		# (175 QA) matched to the terrain shader's own mud and snow (the map's colours aren't what it
		# draws there): the first ones were several times lighter and stood out as pale discs
		if s == 5 or s == 6:
			col = Color(0.085, 0.062, 0.042, 0.45)
		elif s == 7 or s == 8:
			col = Color(0.33, 0.37, 0.44, 0.05)
		else:
			var g := _ground_col(w.hit)
			col = Color(g.r * 0.92, g.g * 0.92, g.b * 0.92, 0.0)
		_rings.set_instance_transform(n, Transform3D(b, w.hit - up * 0.01))
		_rings.set_instance_color(n, col)
		n += 1
	_rings.visible_instance_count = n


## The ground's colour under a point, from the colour map (dust, tracks and the dirt on the truck)
func _ground_col(p: Vector3) -> Color:
	if _colour_img == null:
		return Color(0.4, 0.33, 0.24)
	var u := clampi(int((p.x - X0) / ((N - 1) * RES) * _colour_img.get_width()), 0, _colour_img.get_width() - 1)
	var v := clampi(int((p.z - X0) / ((N - 1) * RES) * _colour_img.get_height()), 0, _colour_img.get_height() - 1)
	var c := _colour_img.get_pixel(u, v)
	return Color(c.r, c.g, c.b)


## How each kind of ground takes a tyre: [groove depth (m), lip height, wetness, colour scale]
const TRACK_KIND := {2: [0.01, 0.015, 0.0, 0.62], 3: [0.05, 0.05, 0.0, 0.9], 4: [0.025, 0.03, 0.0, 0.8],
	5: [0.08, 0.07, 0.8, 0.62], 6: [0.1, 0.09, 1.0, 0.55], 7: [0.06, 0.055, 0.3, 1.0], 8: [0.13, 0.095, 0.15, 0.84],   # (build 176) snow: deeper lips, a packed sheen in the groove
	10: [0.002, 0.006, 0.0, 0.9]}   # (build 175) shelf ice: a faint white scratch


func _tracks_step() -> void:
	var c = player
	if c.speed_abs < 0.6:
		return
	for k in c.wheels.size():
		var w = c.wheels[k]
		var soft: bool = w.contact and TRACK_KIND.has(w.surface)
		if not soft or _in_water:
			_track_last.erase(k)
			continue
		var at: Vector3 = w.hit + w.normal * 0.02
		if not _track_last.has(k):
			_track_last[k] = at
			continue
		var from: Vector3 = _track_last[k]
		var d := at.distance_to(from)
		if d < 0.55:
			continue
		_track_last[k] = at
		if d > 2.5:
			continue
		var tk: Array = TRACK_KIND[w.surface]
		var dirv := (at - from) / d
		var up: Vector3 = w.normal
		var sx := up.cross(dirv).normalized()
		var zz := sx.cross(up).normalized()
		# deeper where the tyre has sunk in or is spinning hard
		var dig: float = minf(1.0 + clampf(w.sink / 0.12, 0.0, 1.2) + clampf((absf(w.kappa) - 0.15) * 2.0, 0.0, 0.8), 2.0)
		var b := Basis(sx * w.width * 0.62, up * (tk[1] / 0.07) * dig, zz * (d + 0.06))
		var gc := _ground_col(at)
		var col := Color(gc.r * tk[3], gc.g * tk[3], gc.b * tk[3], tk[2])
		if w.surface == 5 or w.surface == 6:
			# mud: churned dark and wet whatever the colour map says round it
			col = Color(0.27 * tk[3] / 0.6, 0.2 * tk[3] / 0.6, 0.14 * tk[3] / 0.6, tk[2])
		elif w.surface == 2:
			col = Color(gc.r * 0.55, gc.g * 0.62, gc.b * 0.45, 0.0)   # pressed grass: a darker, flattened green
		elif w.surface == 10:
			col = Color(0.93, 0.96, 1.0, 0.0)   # ice: tyres scuff it white
		elif w.surface >= 7:
			# (build 176, Jesse: "crisp dark tire-track decal strips") snow: a dark blue-grey groove pressed
			# down and shaded by its walls, the pushed-up lips half again as bright; darker still in deep snow
			col = Color(0.8 * tk[3], 0.82 * tk[3], 0.86 * tk[3], 0.0)   # (176 merge) dry: wet shine mirrored the sky navy
		_tracks.set_instance_transform(_track_k, Transform3D(b, (at + from) * 0.5 + up * 0.012))
		_tracks.set_instance_color(_track_k, col)
		_track_k = (_track_k + 1) % _tracks.instance_count
		_tracks.visible_instance_count = maxi(_tracks.visible_instance_count, _track_k if _track_k > 0 else _tracks.instance_count)


## (build 169, Jesse: "snow and mud and dust all get flung up and dug into and cling to vehicles")
## The truck picks up what it drives through: a second, see-through coat drawn over each of its
## meshes, heaviest low down, round the wheel arches and on the tyres, splattered in by noise.
## Mud builds fast in the bog and dries lighter, dust settles on dry ground, snow packs on in the
## snow; a run through deep water washes most of it off. One material for the player's truck.
const DIRT_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
uniform mat4 car_inv;
uniform vec2 span = vec2(-0.2, 1.4);   // the truck's lowest and highest point, in its own frame
uniform float mud = 0.0;
uniform float dust = 0.0;
uniform float snow = 0.0;
uniform vec3 dust_col : source_color = vec3(0.6, 0.5, 0.38);
varying vec3 cp;
varying vec3 cn;
float n3(vec3 p, vec3 w) {
	return texture(fx_noise, p.zy * 0.11).r * w.x + texture(fx_noise, p.xz * 0.11 + 0.37).r * w.y + texture(fx_noise, p.xy * 0.11 + 0.71).r * w.z;
}
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cp = (car_inv * vec4(wp, 1.0)).xyz;
	cn = normalize(mat3(car_inv) * (mat3(MODEL_MATRIX) * NORMAL));
}
void fragment() {
	vec3 w = abs(cn);
	w /= (w.x + w.y + w.z);
	float big = n3(cp * 1.3, w);
	float fine = n3(cp * 4.5, w);
	float splat = big * 0.8 + fine * 0.3;
	// low down first: 1 at the sills and wheels, 0 at the roof
	float low = 1.0 - clamp((cp.y - span.x) / (span.y - span.x), 0.0, 1.0);
	float up_face = clamp(cn.y, 0.0, 1.0);
	// each coat reaches as far up the truck as there is of it: the sills and wheels first, the
	// doors next, the roof last; none at all while the amount is nil
	float need_m = (1.0 - low * 0.95) + (1.0 - splat) * 0.55;
	float need_d = (1.0 - low * 0.6) + (1.0 - splat) * 0.4;
	// snow packs on low and lies on the flat tops too
	float need_s = (1.0 - max(low, up_face * 0.8)) + (1.0 - splat) * 0.5;
	float m_cov = smoothstep(need_m - 0.04, need_m + 0.1, mud * 1.1);
	float d_cov = smoothstep(need_d - 0.04, need_d + 0.2, dust * 1.5) * min(dust * 3.0, 1.0);
	float s_cov = smoothstep(need_s - 0.04, need_s + 0.1, snow * 1.1);
	vec3 mudc = mix(vec3(0.11, 0.08, 0.055), vec3(0.3, 0.24, 0.17), smoothstep(0.4, 0.8, fine) * 0.6);
	vec3 c = dust_col;
	float a = d_cov * 0.75;
	c = mix(c, mudc, m_cov);
	a = max(a, m_cov * 0.97);
	c = mix(c, vec3(0.8, 0.84, 0.9), s_cov);
	a = max(a, s_cov * 0.95);
	ALBEDO = c;
	ALPHA = a;
	ROUGHNESS = mix(0.9, 0.35, m_cov * (1.0 - s_cov) * smoothstep(0.3, 0.9, fine));
	SPECULAR = mix(0.15, 0.45, m_cov * (1.0 - s_cov));
}
"""
var _dirt_mat: ShaderMaterial
var _dirt_meshes: Array = []
var _dirt_on := false
var _dirt_car: Node
var _dirt := Vector3.ZERO     # mud, dust, snow, 0..1


func _dirt_attach() -> void:
	_dirt_car = player
	_dirt_meshes.clear()
	_dirt_on = false
	if _dirt_mat == null:
		var sh := Shader.new()
		sh.code = DIRT_SHADER
		_dirt_mat = ShaderMaterial.new()
		_dirt_mat.shader = sh
		Shaders.bind_noise(_dirt_mat, DIRT_SHADER)
		_dirt_mat.set_shader_parameter("dust_col", Color(0.6, 0.5, 0.38))
	var lo := INF
	var hi := -INF
	var stack: Array = [player]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		var nm := String(mi.name).to_lower()
		if mi.mesh == null or nm.contains("light") or nm.contains("glow") or nm.contains("shadow") or nm.contains("flame") or nm.contains("smoke") or nm.contains("beam"):
			continue
		if mi.material_override != null:
			continue   # the contact shadow, the light flares and the like
		var ab: AABB = player.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		lo = minf(lo, ab.position.y)
		hi = maxf(hi, ab.end.y)
		# the coat is a second draw of each mesh it covers: only the ones big enough to see it on
		if ab.get_longest_axis_size() < 0.35:
			continue
		_dirt_meshes.append(mi)
	if lo < hi:
		_dirt_mat.set_shader_parameter("span", Vector2(lo, hi))
	_dirt = Vector3.ZERO


func _dirt_step(delta: float) -> void:
	if player != _dirt_car:
		_dirt_attach()
	var c = player
	var spd: float = c.speed_abs
	var n := 0
	var on := {}
	var spin := 0.0
	for w in c.wheels:
		if w.contact:
			on[w.surface] = on.get(w.surface, 0) + 1
			spin = maxf(spin, absf(w.omega * w.radius) - spd)
			n += 1
	var moving := clampf(spd / 6.0 + maxf(spin, 0.0) / 4.0, 0.0, 1.5)
	var mud_on: int = on.get(5, 0) + on.get(6, 0)
	var snow_on: int = on.get(7, 0) + on.get(8, 0)
	var dry_on: int = on.get(3, 0) + on.get(4, 0)
	var nw := float(maxi(c.wheels.size(), 1))
	_dirt.x = minf(_dirt.x + delta * 0.06 * moving * mud_on / nw * (1.6 if on.get(6, 0) > 0 else 1.0), 1.0)
	_dirt.y = minf(_dirt.y + delta * 0.05 * moving * dry_on / nw, 0.75)
	_dirt.z = minf(_dirt.z + delta * 0.025 * moving * snow_on / nw * (1.5 if on.get(8, 0) > 0 else 1.0), 1.0)
	if _in_water:
		# a ford washes it off, the faster through the more
		var wash := delta * (0.12 + spd * 0.03)
		_dirt -= Vector3(wash, wash * 1.5, wash * 2.0)
	if snow_on == 0:
		_dirt.z -= delta * 0.004   # snow falls off and melts, slowly
	_dirt = _dirt.clamp(Vector3.ZERO, Vector3.ONE)
	if dry_on > 0 and _colour_img:
		var gc := _ground_col(c.global_position)
		var cv = _dirt_mat.get_shader_parameter("dust_col")
		var cur: Color = cv if cv is Color else Color(0.6, 0.5, 0.38)
		_dirt_mat.set_shader_parameter("dust_col", cur.lerp(gc.lerp(Color(0.85, 0.78, 0.66), 0.3), clampf(delta * 0.3, 0.0, 1.0)))
	_dirt_mat.set_shader_parameter("car_inv", Projection(c.global_transform.affine_inverse()))
	# the coat goes on only once there is some to show, and comes off when it is all washed away
	var want := maxf(_dirt.x, maxf(_dirt.y, _dirt.z)) > 0.02
	if want != _dirt_on:
		_dirt_on = want
		for mi in _dirt_meshes:
			if is_instance_valid(mi):
				mi.material_overlay = _dirt_mat if want else null
	_dirt_mat.set_shader_parameter("mud", _dirt.x)
	_dirt_mat.set_shader_parameter("dust", _dirt.y)
	_dirt_mat.set_shader_parameter("snow", _dirt.z)


func _area_at(x: float, z: float) -> int:
	var g: int = int(meta.areas.grid)
	var i := clampi(int((x - X0) / float(meta.areas.cell)), 0, g - 1)
	var j := clampi(int((z - X0) / float(meta.areas.cell)), 0, g - 1)
	return int(meta.areas.ids[j * g + i])


# ----------------------------------------------------------------------------------- each step
func step(delta: float) -> void:
	if player == null:
		return
	if _tour:
		_tour_t -= delta
		if _tour_t <= 0.0:
			if _tour_k >= 0:
				print("OFFROAD tour %s fps %d draws %d prims %d" % [_tour_order[_tour_k], Engine.get_frames_per_second(),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
				var tally := {}
				for sets in _near_sets.values():
					for e in sets:
						var mi: MultiMeshInstance3D = e[0]
						if not mi.visible:
							continue
						var mesh: ArrayMesh = mi.multimesh.mesh
						var tri: int = mesh.surface_get_array_index_len(0) / 3 if mesh.surface_get_array_index_len(0) > 0 else mesh.surface_get_array_len(0) / 3
						var k := "%s-%d" % [mi.material_override.get_shader_parameter("far_cut"), int(mi.cast_shadow)]
						tally[k] = tally.get(k, 0) + tri * mi.multimesh.instance_count
				print("OFFROAD near tris ", tally)
				if OS.get_environment("APEX_PERF_SPLIT") != "" and _split_k != _tour_k:
					_split_k = _tour_k
					_perf_split(_tour_order[_tour_k])
					_tour_t = 1e9
					return
				DirAccess.make_dir_recursive_absolute(Prof.shot_dir())
				get_viewport().get_texture().get_image().save_png(Prof.shot_dir() + "/or_%s.png" % _tour_order[_tour_k])
			_tour_k += 1
			var only := OS.get_environment("APEX_OFFROAD_ONLY").split(",", false)
			while not only.is_empty() and _tour_k < _tour_order.size() and not _tour_order[_tour_k] in only:
				_tour_k += 1
			if _tour_k >= _tour_order.size():
				_tour = false
				get_tree().quit()   # (build 161) the tour is a test run: done
			else:
				_tour_t = float(OS.get_environment("APEX_OFFROAD_TOUR"))
				player.reset_to(places[_tour_order[_tour_k]])
	if _drive.size() > 0:
		_drive_step(delta)
	_pick_step(delta)
	_winch_step(delta)
	_flags_step(delta)
	_brush_step(delta)
	var p: Vector3 = player.global_position
	var lv := water_at(p.x, p.z)
	var gh := height_at(p.x, p.z)
	var depth := lv - gh if lv > -999.0 else 0.0
	var wet: bool = depth > 0.08 and p.y < lv + 1.6
	var v: Vector3 = player.linear_velocity
	if wet:
		# the water holds the car back, more the deeper it is and the faster it pushes through
		var hv := Vector3(v.x, 0.0, v.z)
		var k := clampf(depth / 1.2, 0.1, 1.0) * (0.55 + hv.length() * 0.05)
		player.apply_central_force(-hv * player.mass * k)
	_spray_step(wet, lv, depth)
	_in_water = wet
	_dirt_step(delta)
	_tracks_step()
	_rings_step()
	# too deep: the engine would drown, so back to the last dry spot
	if wet and depth > 1.7:
		_deep_t += delta
		if _deep_t > 2.2:
			_deep_t = 0.0
			player.reset_to(_last_dry)
			if race.hud:
				race.hud.show_message("Too deep", "Back to dry land", 2.0)
			return
	else:
		_deep_t = 0.0
	# remember where the car last stood dry and upright
	_dry_t += delta
	if _dry_t > 1.0:
		_dry_t = 0.0
		if not wet and player.grounded >= 3 and player.global_transform.basis.y.y > 0.85:
			var f: Vector3 = -player.global_transform.basis.z
			_last_dry = _pose(p, f if Vector2(f.x, f.z).length() > 0.2 else Vector3(0, 0, -1))
	# out past the mountains (a jump off a ridge): back in
	if absf(p.x) > 1010.0 or absf(p.z) > 1010.0 or p.y < -40.0:
		player.reset_to(_last_dry)


func reset_pose(car) -> Transform3D:
	var p: Vector3 = car.global_position
	var lv := water_at(p.x, p.z)
	if lv > -999.0 and lv - height_at(p.x, p.z) > 0.6:
		return _last_dry
	var f: Vector3 = -car.global_transform.basis.z
	f.y = 0.0
	if f.length() < 0.1:
		f = Vector3(0, 0, -1)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 80.0, 1)
	q.exclude = [car.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return _last_dry
	var xf := _pose(hit.position, f)
	xf.origin.y = hit.position.y + 0.6
	return xf


# ------------------------------------------------------------------------------------------ HUD
func build_hud(root: Control) -> void:
	if race.hud and race.hud.get("map") != null:
		race.hud.map.visible = false
	_panel = UI.panel(Vector4(16, 10, 16, 12), Color(0.05, 0.055, 0.07, 0.62), 14)
	_panel.position = Vector2(20, 16)
	root.add_child(_panel)
	var v := UI.vbox(2)
	_panel.add_child(v)
	v.add_child(UI.label("OFF-ROAD PLAYGROUND", 18, UI.TEXT, UI.display(700)))
	_area_l = UI.label("", 16, UI.ACCENT, UI.body(600))
	v.add_child(_area_l)
	_alt_l = UI.label("", 14, UI.MUTED, UI.body(500))
	v.add_child(_alt_l)
	_flag_l = UI.label("", 14, Color(1.0, 0.8, 0.3), UI.body(600))
	v.add_child(_flag_l)
	_flags_label()
	v.add_child(UI.spacer(0, 4))
	var go := _btn("Places", func(): _grid.visible = not _grid.visible)
	v.add_child(go)
	_grid = GridContainer.new()
	_grid.columns = 4   # (build 178) 25 places: four across keeps the list as short as it was
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	_grid.visible = false
	v.add_child(_grid)
	for k in PLACE_ORDER:
		if not places.has(k):
			continue
		var key: String = k
		_grid.add_child(_btn(PLACE_NAMES[k], func():
			_grid.visible = false
			_teleport(places[key])))
	if places.has("alley"):
		_grid.add_child(_btn("Boulder Alley", func():
			_grid.visible = false
			_teleport(places.alley)))
	# winch and low range (build 161): right side, under the map, above the handbrake
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	col.position = Vector2(-146, 268)
	root.add_child(col)
	_winch_b = _btn("WINCH", winch_toggle)
	_low_b = _btn("4HI", low_toggle)
	_lock_b = _btn("DIFF LOCK", lock_toggle)
	for b in [_winch_b, _low_b, _lock_b]:
		b.custom_minimum_size = Vector2(118, 46)
		col.add_child(b)
	_winch_style()
	# (build 169) picking a winch anchor: a bar along the bottom, big enough for a thumb; a tap on an
	# anchor's marker picks and hooks it straight away
	var pb := PanelContainer.new()
	pb.add_theme_stylebox_override("panel", UI.sb(Color(0.05, 0.055, 0.07, 0.78), Color(1, 1, 1, 0.08), 14, 1, Vector4(14, 10, 14, 10)))
	pb.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	pb.position = Vector2(-250, -262)
	pb.custom_minimum_size = Vector2(500, 0)
	pb.visible = false
	root.add_child(pb)
	var pv := UI.vbox(6)
	pb.add_child(pv)
	_pick_l = UI.label("", 17, UI.TEXT, UI.body(600))
	_pick_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_pick_l)
	var hint := UI.label("Tap an arrow, or step through them", 13, UI.MUTED, UI.body(500))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(row)
	for e in [["◀", func(): _pick_cycle(-1)], ["HOOK", _pick_hook], ["▶", func(): _pick_cycle(1)], ["CANCEL", _pick_cancel]]:
		var bt := _btn(e[0], e[1])
		bt.custom_minimum_size = Vector2(92 if e[0].length() > 1 else 76, 52)
		row.add_child(bt)
	_pick_bar = pb
	# a map of the country round the car, top right, in place of the circuit map
	_map = Control.new()
	_map.custom_minimum_size = Vector2(176, 176)
	_map.size = Vector2(176, 176)
	_map.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_map.position = Vector2(-196, 78)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.draw.connect(_draw_map)
	root.add_child(_map)


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(118, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", UI.display(700))
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(func():
		UI._click()
		cb.call())
	return b


func _teleport(xf: Transform3D) -> void:
	if race.phase != "racing" or player == null:
		return
	_winch_release()
	_pick_cancel()
	player.reset_to(xf)
	_last_dry = xf


func _draw_map() -> void:
	if player == null or _colour_tex == null:
		return
	var s := _map.size
	var p: Vector3 = player.global_position
	var span := 2048.0
	var view := 520.0   # metres across
	var px := float(_colour_tex.get_width())
	var src := Rect2(((p.x - view * 0.5) - X0) / span * px, ((p.z - view * 0.5) - X0) / span * px, view / span * px, view / span * px)
	_map.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.45))
	_map.draw_texture_rect_region(_colour_tex, Rect2(Vector2(3, 3), s - Vector2(6, 6)), src, Color(1, 1, 1, 0.92))
	# the places
	for k in meta.places:
		var pl: Dictionary = meta.places[k]
		var q := Vector2((pl.p[0] - p.x) / view + 0.5, (pl.p[2] - p.z) / view + 0.5) * s
		if q.x > 4 and q.y > 4 and q.x < s.x - 4 and q.y < s.y - 4:
			_map.draw_circle(q, 3.5, Color(1.0, 0.85, 0.3))
	# flags still to take: little pennants
	for f in _flags:
		if f.back_at >= 0.0:
			continue
		var q := Vector2((f.p.x - p.x) / view + 0.5, (f.p.z - p.z) / view + 0.5) * s
		if q.x > 6 and q.y > 10 and q.x < s.x - 6 and q.y < s.y - 4:
			_map.draw_line(q, q - Vector2(0, 10), Color(1, 1, 1), 1.5)
			_map.draw_colored_polygon(PackedVector2Array([q - Vector2(0, 10), q + Vector2(7, -7.5), q - Vector2(0, 5)]), Color(1.0, 0.75, 0.1))
	# the car: an arrow pointing where it faces
	var f: Vector3 = -player.global_transform.basis.z
	var a := Vector2(f.x, f.z).normalized() if Vector2(f.x, f.z).length() > 0.01 else Vector2(0, -1)
	var c := s * 0.5
	var r := Vector2(-a.y, a.x)
	_map.draw_colored_polygon(PackedVector2Array([c + a * 9.0, c - a * 6.0 + r * 6.0, c - a * 3.0, c - a * 6.0 - r * 6.0]), UI.ACCENT)
	_map.draw_rect(Rect2(Vector2.ZERO, s), Color(1, 1, 1, 0.25), false, 2.0)


# ------------------------------------------------------------------------ Boulder Alley (build 161)
## Jesse: "I want some real rock crawler action". A crawl course west of the Rock Garden: 90 m of
## boulders that the tyres have to climb, not dodge. Every boulder is a sphere half sunk in the
## ground (a round collider the tyres can roll up, unlike the sharp hulls of the scattered rocks),
## drawn as a lumpy low-poly rock of the same size. Small "baby heads" first, then big steps between
## walls of boulders, then a staircase of three huge half-buried rocks up to a summit flag.
var ALLEY_START := Vector3(404.0, 0.0, 2.0)   # (build 167) from the map's own data when it has it
var ALLEY_DIR := Vector3(-1.0, 0.0, 0.0)
const ALLEY_LEN := 90.0
var _alley_top := Vector3.ZERO


func _rock_mesh(seed: int) -> ArrayMesh:
	# an icosphere, two splits, pushed in and out a little, flat-shaded with a darker foot
	var t := (1.0 + sqrt(5.0)) / 2.0
	var vs: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in vs.size():
		vs[i] = vs[i].normalized()
	var fs := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for _s in 2:
		var mid := {}
		var nf := []
		for f in fs:
			var m := []
			for e in 3:
				var a: int = f[e]
				var b: int = f[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					vs.append(((vs[a] + vs[b]) * 0.5).normalized())
					mid[key] = vs.size() - 1
				m.append(mid[key])
			nf.append([f[0], m[0], m[2]])
			nf.append([f[1], m[1], m[0]])
			nf.append([f[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		fs = nf
	var rng := RandomNumberGenerator.new()
	rng.seed = 7700 + seed
	var squash := Vector3(rng.randf_range(0.9, 1.1), rng.randf_range(0.8, 0.95), rng.randf_range(0.9, 1.1))
	var ph := Vector3(rng.randf() * 9.0, rng.randf() * 9.0, rng.randf() * 9.0)
	for i in vs.size():
		var v: Vector3 = vs[i]
		var bump := 0.035 * sin(v.x * 5.0 + ph.x) * sin(v.y * 4.0 + ph.y) + 0.03 * sin(v.z * 7.0 + ph.z) + rng.randf_range(-0.012, 0.03)
		vs[i] = v * (1.0 + bump) * squash
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := Color(0.6, 0.58, 0.54)   # (build 167) grey granite: the alley sits in the green country now
	for f in fs:
		var a: Vector3 = vs[f[0]]
		var b: Vector3 = vs[f[1]]
		var c: Vector3 = vs[f[2]]
		var n := (b - a).cross(c - a).normalized()
		var y := (a.y + b.y + c.y) / 3.0
		var k := 0.82 + 0.22 * rng.randf() + 0.12 * clampf(y, -1.0, 1.0)
		var col := Color(base.r * k, base.g * k, base.b * k)
		if n.y > 0.6:
			col = col.lerp(Color(0.74, 0.72, 0.66), 0.35)   # sun-bleached tops
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(c)
		st.set_normal(n)
		st.add_vertex(b)
	return st.commit()


func _alley() -> void:
	if meta.has("alley"):
		ALLEY_START = Vector3(meta.alley.start[0], 0.0, meta.alley.start[1])
		ALLEY_DIR = Vector3(meta.alley.dir[0], 0.0, meta.alley.dir[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 161
	var fwd := ALLEY_DIR.normalized()
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var rocks := []   # [centre, radius]
	var add := func(t: float, s: float, r: float, sink: float) -> void:
		var p := ALLEY_START + fwd * t + side * s
		var g := height_at(p.x, p.z)
		rocks.append([Vector3(p.x, g - r * sink, p.z), r])
	# walls of big boulders down both sides
	var t := 4.0
	while t < ALLEY_LEN - 4.0:
		for sd in [-1.0, 1.0]:
			var r := rng.randf_range(1.5, 2.6)
			add.call(t + rng.randf_range(-1.0, 1.0), sd * (6.8 + r * 0.5 + rng.randf_range(-0.4, 0.6)), r, rng.randf_range(0.25, 0.45))
		t += rng.randf_range(3.2, 4.6)
	# baby heads: a field of small rocks, close enough that the wheels ride over them
	t = 8.0
	while t < 30.0:
		var s := -4.8 + rng.randf_range(0.0, 1.4)
		while s < 4.8:
			var r := rng.randf_range(0.38, 0.72)
			add.call(t + rng.randf_range(-0.6, 0.6), s, r, rng.randf_range(0.2, 0.4))
			s += r * 2.0 + rng.randf_range(0.3, 1.3)
		t += rng.randf_range(1.6, 2.4)
	# big steps: boulders to climb over, a line to pick between them. Sunk past half so the faces
	# are about 50 degrees: steep enough to need low range, not a wall
	t = 33.0
	while t < 54.0:
		var n := rng.randi_range(2, 3)
		for i in n:
			var r := rng.randf_range(0.95, 1.6)
			add.call(t + rng.randf_range(-0.8, 0.8), lerpf(-4.0, 4.0, (i + rng.randf_range(0.2, 0.8)) / n), r, rng.randf_range(0.56, 0.64))
		t += rng.randf_range(3.6, 4.6)
	# the staircase: four ledges, each 0.75 m above the last. Big rocks sunk deep and overlapping, so
	# the top of one runs onto the face of the next; every face is about 35 degrees
	var top := 0.0
	var st_r := 4.2
	var g0 := height_at(ALLEY_START.x + fwd.x * 58.0, ALLEY_START.z + fwd.z * 58.0)
	for k in 4:
		top += 0.75
		var tt := 60.0 + k * 3.5
		var p := ALLEY_START + fwd * tt + side * rng.randf_range(-0.4, 0.4)
		rocks.append([Vector3(p.x, g0 + top - st_r, p.z), st_r])
		if k == 0:
			for i in 3:   # small rocks at the foot, a lip to catch the front wheels
				add.call(tt - 3.6 - rng.randf_range(0.0, 0.6), -2.6 + i * 2.6 + rng.randf_range(-0.5, 0.5), rng.randf_range(0.5, 0.7), 0.45)
	# close the sides of the staircase, so the ledges are the way up and not a lap round them
	for k in 6:
		for sd in [-1.0, 1.0]:
			var r := rng.randf_range(1.9, 2.4)
			var p: Vector3 = ALLEY_START + fwd * (57.0 + k * 3.4) + side * sd * (4.6 + r * 0.55)
			rocks.append([Vector3(p.x, height_at(p.x, p.z) - r * 0.2, p.z), r])
	# the top: one more flat-topped rock past the last ledge, where the summit flag stands
	var tp := ALLEY_START + fwd * (60.0 + 4 * 3.5)
	rocks.append([Vector3(tp.x, g0 + top - 4.2, tp.z), 4.2])
	_alley_top = Vector3(tp.x, g0 + top + 0.1, tp.z)
	# the way down: a lower slab behind the top, so it's a step down and not a three metre drop
	var dn := ALLEY_START + fwd * (60.0 + 4 * 3.5 + 4.6)
	rocks.append([Vector3(dn.x, g0 + 1.5 - 5.5, dn.z), 5.5])
	# meshes: four rock shapes, one MultiMesh each
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.vertex_color_is_srgb = true   # the colours are picked as sRGB; read as linear they bleached white
	Toon.std(mat, false)
	var sets := []
	for k in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _rock_mesh(k)
		sets.append([mm, []])
	for i in rocks.size():
		sets[i % 4][1].append(rocks[i])
	for e in sets:
		var mm: MultiMesh = e[0]
		mm.instance_count = e[1].size()
		for i in e[1].size():
			var c: Vector3 = e[1][i][0]
			var r: float = e[1][i][1]
			var yaw := rng.randf() * TAU
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * r * 1.03), c))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 420.0
		mi.layers = 1 | GROUND_LAYER   # the car's shadow lies on them too
		add_child(mi)
	# colliders: spheres, hard rock underfoot
	var body := StaticBody3D.new()
	body.name = "BoulderAlley"
	body.set_meta("surface", 0)
	for rk in rocks:
		var sh := SphereShape3D.new()
		sh.radius = rk[1]
		_col_shapes["alley%d" % _col_shapes.size()] = sh
		PhysicsServer3D.body_add_shape(body.get_rid(), sh.get_rid(), Transform3D(Basis(), rk[0]))
		if float(rk[1]) > 1.4:
			_anchor_add(rk[0] + Vector3.UP * float(rk[1]) * 0.6)
	add_child(body)
	# the way in: a sign and a place to start from
	var gate := ALLEY_START - fwd * 4.0 + side * 6.0
	_post(Vector3(gate.x, height_at(gate.x, gate.z), gate.z), "Boulder Alley")
	var sp := ALLEY_START - fwd * 9.0
	places["alley"] = _pose(Vector3(sp.x, 0.0, sp.z), fwd)
	print("OFFROAD alley: %d rocks" % rocks.size())


# ------------------------------------------------------------------------------ the winch (161)
## Jesse: "add a winch". Tap WINCH (or D-pad left, or H): the line goes from the front bumper to
## the nearest tree trunk or big rock within reach ahead of the truck, and reels in at a walking
## pace, pulling the truck up whatever it is stuck on. Tap again to let go; it lets go by itself
## once the truck is close to the anchor. The pull is capped near the truck's own weight.
const WINCH_REACH := 32.0
const WINCH_SPEED := 1.3     # m/s the line comes in
const WINCH_MAX_G := 1.15    # strongest pull, in the truck's weight
var _anchors := {}           # Vector2i 32 m cell -> [Vector3]
var _winch_on := false
var _winch_at := Vector3.ZERO
var _winch_len := 0.0
var _cable: MeshInstance3D
var _hook: MeshInstance3D
var _winch_b: Button
var _low_b: Button
var _lock_b: Button
var _winch_rear := false
var _pick_on := false
var _pick: Array = []          # [bearing from the nose, anchor, distance], clockwise
var _pick_k := 0
var _pick_t := 0.0
var _pick_marks: Array = []
var _pick_bar: Control
var _pick_l: Label
var _pick_line_mat: StandardMaterial3D


func _anchor_add(p: Vector3) -> void:
	var key := Vector2i(int(floor(p.x / 32.0)), int(floor(p.z / 32.0)))
	if not _anchors.has(key):
		_anchors[key] = []
	_anchors[key].append(p)


## Where the line leaves the truck: the front bumper's winch, or (build 169) the rear recovery
## point when the anchor picked is behind.
func _winch_point() -> Vector3:
	if _winch_rear:
		# dims.rear is the tail's z negated (the nose is at -front, the tail at -rear)
		var back: float = float(player.spec.dims.get("rear", -float(player.spec.dims.front)))
		return player.global_transform * Vector3(0.0, 0.7, -back - 0.15)
	var front: float = float(player.spec.dims.front)
	return player.global_transform * Vector3(0.0, 0.75, -front + 0.15)


## (build 169, Jesse: "the winch needs to be pressed and the player can select to anchor anywhere
## around him") every tree, stump, log, big rock, pole or hoodoo in reach with a clear line to it,
## all the way round the truck, sorted clockwise from straight ahead
func _winch_cands() -> Array:
	var c: Vector3 = player.global_position + Vector3.UP * 0.7
	var f: Vector3 = -player.global_transform.basis.z
	f = Vector3(f.x, 0.0, f.z).normalized()
	var r := Vector3(-f.z, 0.0, f.x)
	var near := []
	var ck := Vector2i(int(floor(c.x / 32.0)), int(floor(c.z / 32.0)))
	for dj in range(-2, 3):
		for di in range(-2, 3):
			for a in _anchors.get(ck + Vector2i(di, dj), []):
				var d: Vector3 = a - c
				var dist := Vector3(d.x, 0.0, d.z).length()
				if dist < 3.5 or dist > WINCH_REACH:
					continue
				near.append([dist, a])
	near.sort_custom(func(x, y): return x[0] < y[0])
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = [player.get_rid()]
	var out := []
	for e in near:
		if out.size() >= 12:
			break
		var a: Vector3 = e[1]
		# two anchors a metre apart are one choice (a clump of stumps, a big rock's twin)
		var dup := false
		for o in out:
			if (o[1] as Vector3).distance_to(a) < 2.5:
				dup = true
				break
		if dup:
			continue
		q.from = c
		q.to = a
		var hit := space.intersect_ray(q)
		# a hit near the anchor is the tree or rock itself (a big rock's face is a few metres out)
		if not hit.is_empty() and hit.position.distance_to(a) > 4.5:
			continue
		var d: Vector3 = a - c
		var ang := atan2(d.dot(r), d.dot(f))
		if ang < 0.0:
			ang += TAU
		out.append([ang, a, e[0]])
	out.sort_custom(func(x, y): return x[0] < y[0])
	return out


func winch_toggle() -> void:
	if player == null or race.phase != "racing":
		return
	if _winch_on:
		_winch_release()
		return
	if _pick_on:
		_pick_hook()
		return
	_pick_start()


func _pick_start() -> void:
	_pick = _winch_cands()
	if _pick.is_empty():
		if race.hud:
			race.hud.show_message("Nothing to hook", "No tree, stump or big rock in clear view within 30 m", 2.0)
		return
	_pick_on = true
	# start on the best straight-ahead pull: the nearest anchor within 40 degrees of the nose,
	# else the nearest one anywhere
	_pick_k = 0
	var best := INF
	for i in _pick.size():
		var ang: float = _pick[i][0]
		var off := minf(ang, TAU - ang)
		var sc: float = _pick[i][2] * (1.0 if off < 0.7 else 2.5) + off * 6.0
		if sc < best:
			best = sc
			_pick_k = i
	_pick_t = 0.0
	_pick_ui(true)
	_pick_show()


func _pick_cycle(step: int) -> void:
	if not _pick_on or _pick.is_empty():
		return
	_pick_k = posmod(_pick_k + step, _pick.size())
	UI._click()
	_pick_show()


func _pick_cancel() -> void:
	_pick_on = false
	_pick_ui(false)
	for m in _pick_marks:
		m.visible = false
	if not _winch_on and _cable:
		_cable.visible = false


func _pick_hook() -> void:
	if not _pick_on or _pick.is_empty():
		return
	var a: Vector3 = _pick[_pick_k][1]
	_pick_cancel()
	_winch_hook(a)


func _winch_hook(a: Vector3) -> void:
	var f: Vector3 = -player.global_transform.basis.z
	_winch_rear = Vector3(a.x - player.global_position.x, 0.0, a.z - player.global_position.z).dot(Vector3(f.x, 0.0, f.z)) < 0.0
	_winch_on = true
	_winch_at = a
	_winch_len = (a - _winch_point()).length() + 0.3
	_cable.material_override = null
	_cable.visible = true
	_hook.visible = true
	get_node("/root/Sfx").ui("others", "impact_wrench_01", -10.0, 0.8)
	_winch_style()
	if race.hud:
		race.hud.show_message("Hooked", "Pulling from the rear" if _winch_rear else "Pulling from the front", 1.2)


## The choice on screen: a marker over each anchor (the picked one bigger, amber, with the line
## drawn to it from the truck), and a bar of buttons to step through them, hook or back out.
func _pick_show() -> void:
	while _pick_marks.size() < 12:
		var m := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.42
		cm.height = 0.9
		cm.radial_segments = 8
		cm.rings = 1
		m.mesh = cm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mat.render_priority = 2
		mat.albedo_color = Color(1, 1, 1, 0.8)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_pick_marks.append(m)
	for i in _pick_marks.size():
		var m: MeshInstance3D = _pick_marks[i]
		if i >= _pick.size():
			m.visible = false
			continue
		var a: Vector3 = _pick[i][1]
		var sel := i == _pick_k
		m.visible = true
		# an arrow pointing down at the anchor, upside down over it
		var sc := 1.6 if sel else 0.85
		m.global_transform = Transform3D(Basis(Vector3.RIGHT, PI).scaled(Vector3(sc, sc, sc)), a + Vector3.UP * (2.6 if sel else 2.1))
		(m.material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.72, 0.12, 0.95) if sel else Color(0.95, 0.97, 1.0, 0.7)
	if _pick_l:
		var e: Array = _pick[_pick_k]
		var ang: float = e[0]
		var where := "ahead"
		if ang > PI * 0.25 and ang < PI * 0.75:
			where = "to the right"
		elif ang >= PI * 0.75 and ang <= PI * 1.25:
			where = "behind"
		elif ang > PI * 1.25 and ang < PI * 1.75:
			where = "to the left"
		_pick_l.text = "Anchor %d of %d: %d m %s" % [_pick_k + 1, _pick.size(), int(round(float(e[2]))), where]


func _pick_step(delta: float) -> void:
	if not _pick_on:
		return
	# the list follows the truck as it moves, keeping the same anchor picked where it can
	_pick_t += delta
	if _pick_t > 0.6:
		_pick_t = 0.0
		var keep: Vector3 = _pick[_pick_k][1]
		_pick = _winch_cands()
		if _pick.is_empty():
			_pick_cancel()
			return
		_pick_k = 0
		for i in _pick.size():
			if (_pick[i][1] as Vector3).distance_to(keep) < 0.5:
				_pick_k = i
		_pick_show()
	# the line as it would run, faint, from the bumper it would use
	var a: Vector3 = _pick[_pick_k][1]
	var f: Vector3 = -player.global_transform.basis.z
	var rear_was := _winch_rear
	_winch_rear = Vector3(a.x - player.global_position.x, 0.0, a.z - player.global_position.z).dot(Vector3(f.x, 0.0, f.z)) < 0.0
	var h := _winch_point()
	_winch_rear = rear_was
	var d := a - h
	var dist := d.length()
	var up := d / maxf(dist, 0.01)
	var x := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	_cable.global_transform = Transform3D(Basis(x, up * dist, x.cross(up)), (h + a) * 0.5)
	_cable.material_override = _pick_line_mat
	_cable.visible = true


func _pick_ui(on: bool) -> void:
	if _pick_bar == null:
		return
	_pick_bar.visible = on
	for b in [_winch_b, _low_b, _lock_b]:
		if b:
			b.visible = not on


func _winch_release() -> void:
	_winch_on = false
	_winch_rear = false
	if _cable:
		_cable.visible = false
		_hook.visible = false
	_winch_style()


func _winch_build() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.16, 0.16, 0.17)
	steel.metallic = 0.6
	steel.roughness = 0.45
	_cable = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	cm.material = steel
	_cable.mesh = cm
	_cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pick_line_mat = StandardMaterial3D.new()
	_pick_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pick_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pick_line_mat.albedo_color = Color(1.0, 0.75, 0.2, 0.55)
	_pick_line_mat.grow = true
	_pick_line_mat.grow_amount = 0.02
	_cable.visible = false
	add_child(_cable)
	_hook = MeshInstance3D.new()
	var strap := TorusMesh.new()
	strap.inner_radius = 0.32
	strap.outer_radius = 0.42
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color(0.95, 0.72, 0.1)
	Toon.std(yellow, false)
	strap.material = yellow
	_hook.mesh = strap
	_hook.visible = false
	add_child(_hook)


func _winch_step(delta: float) -> void:
	if not _winch_on:
		return
	var h := _winch_point()
	var d := _winch_at - h
	var dist := d.length()
	if dist > WINCH_REACH + 8.0 or player.frozen_input:
		_winch_release()   # (QA pass) the truck was reset or moved away: drop the line quietly
		return
	if dist < 3.0:
		_winch_release()
		if race.hud:
			race.hud.show_message("Winched up", "", 1.2)
		return
	_winch_len = maxf(_winch_len - WINCH_SPEED * delta, 2.5)
	var dir := d / dist
	if dir.dot(-player.global_transform.basis.z) * (-1.0 if _winch_rear else 1.0) < -0.1:
		# (QA pass) the anchor has gone round past the bumper the line runs from (the truck drove
		# by it): the line comes off instead of dragging the truck round
		_winch_release()
		if race.hud:
			race.hud.show_message("Line slipped", "The anchor went past the bumper", 1.6)
		return
	if dist > _winch_len:
		var m: float = player.mass
		var along: float = player.linear_velocity.dot(dir)
		var f := clampf((dist - _winch_len) * m * 22.0 - along * m * 2.5, 0.0, m * 9.8 * WINCH_MAX_G)
		player.apply_force(dir * f, h - player.global_position)
		if dist - _winch_len > 4.0:
			# the truck is held fast: the line would part, so let it go
			_winch_release()
			if race.hud:
				race.hud.show_message("Line slipped", "Try another anchor", 1.6)
			return
	# draw the line, bumper to anchor
	var mid := (h + _winch_at) * 0.5
	var up := dir
	var x := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(up)
	_cable.global_transform = Transform3D(Basis(x, up * dist, z), mid)
	_hook.global_transform = Transform3D(Basis(Vector3.UP, 0.0), _winch_at)


## The transfer case (build 162): 2WD, 4HI and 4LO in turn. 2WD drives the rear wheels only;
## 4HI drives all four with the ordinary gears; 4LO adds the crawl ratios, the hill hold and
## freed sway bars.
func low_toggle() -> void:
	if player == null:
		return
	if player.two_wd:
		player.two_wd = false
		player.low_range = false
	elif not player.low_range:
		player.low_range = true
	else:
		player.low_range = false
		player.two_wd = true
	if race.hud:
		var m := _mode_name()
		var sub: String = {"2WD": "Rear wheels only", "4HI": "Four-wheel drive", "4LO": "Crawl speed, first gear, hill hold"}[m]
		race.hud.show_message(m, sub, 1.4)
	_winch_style()


func lock_toggle() -> void:
	if player == null:
		return
	player.diff_lock = not player.diff_lock
	if race.hud:
		race.hud.show_message("Diffs locked" if player.diff_lock else "Diffs open", "Both wheels on each axle turn together" if player.diff_lock else "Each wheel turns on its own", 1.4)
	_winch_style()


func _mode_name() -> String:
	if player == null:
		return "4HI"
	return "2WD" if player.two_wd else ("4LO" if player.low_range else "4HI")


func _winch_style() -> void:
	if _low_b:
		_low_b.text = _mode_name()
	for e in [[_winch_b, _winch_on], [_low_b, player != null and player.low_range], [_lock_b, player != null and player.diff_lock]]:
		var b: Button = e[0]
		if b == null:
			continue
		b.modulate = Color(1.0, 0.82, 0.3) if e[1] else Color(1, 1, 1)


func _unhandled_input(event: InputEvent) -> void:
	if _pick_on and _pick_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_DPAD_LEFT:
			winch_toggle()
		elif event.button_index == JOY_BUTTON_DPAD_RIGHT:
			low_toggle()
		elif event.button_index == JOY_BUTTON_RIGHT_STICK:
			lock_toggle()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_H:
			winch_toggle()
		elif event.physical_keycode == KEY_L:
			low_toggle()
		elif event.physical_keycode == KEY_K:
			lock_toggle()


## While picking an anchor: D-pad (or Q and E) steps round them, A (or H, or the winch button
## again) hooks the picked one, B (or X) backs out; a tap or click on a marker hooks that one.
func _pick_input(event: InputEvent) -> bool:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_DPAD_LEFT:
				_pick_cycle(-1)
			JOY_BUTTON_DPAD_RIGHT:
				_pick_cycle(1)
			JOY_BUTTON_A, JOY_BUTTON_DPAD_UP:
				_pick_hook()
			JOY_BUTTON_B, JOY_BUTTON_DPAD_DOWN:
				_pick_cancel()
			_:
				return false
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_Q:
				_pick_cycle(-1)
			KEY_E:
				_pick_cycle(1)
			KEY_H, KEY_ENTER:
				_pick_hook()
			KEY_X, KEY_BACKSPACE:
				_pick_cancel()
			_:
				return false
		return true
	var tap := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		tap = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tap = event.position
	if tap != Vector2.INF:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return false
		var best := -1
		var bd := 90.0
		for i in _pick.size():
			var p: Vector3 = _pick[i][1] + Vector3.UP * 2.2
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_to(tap)
			if d < bd:
				bd = d
				best = i
		if best >= 0:
			_pick_k = best
			_pick_hook()
			return true
	return false


# ------------------------------------------------------------------------------ the flags (161)
## Jesse: "flags around the map for players to collect in specifically difficult-to-reach places.
## Each flag awards them money. These respawn every session or every 10 minutes." Spots come from
## data/offroad/flags.json (tools/gen_offroad_flags.py: summits and ledges whose easiest way up is
## 21 to 37 degrees) plus the top of Boulder Alley. Each is a pole with a waving pennant and a soft
## light beam above it to spot from afar; drive within 4.5 m to take it. Worth $1,500 to $3,000 by
## how hard it is to get to; back 10 minutes after it is taken, and all back on the next visit.
const FLAG_RESPAWN := 600.0
const FLAG_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.75, 0.1, 1.0);
void vertex() {
	float k = UV.x;
	VERTEX.z += sin(TIME * 5.0 - k * 6.0) * 0.16 * k;
	VERTEX.y += sin(TIME * 3.3 - k * 4.0) * 0.05 * k;
}
void fragment() {
	ALBEDO = col.rgb * (0.85 + 0.15 * UV.y);
}
"""
const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.8, 0.25, 1.0);
void fragment() {
	float up = 1.0 - UV.y;
	float d = length(VERTEX);
	float near = smoothstep(14.0, 45.0, d);
	ALBEDO = col.rgb * 0.5 * (1.0 - up) * near * (0.75 + 0.25 * sin(TIME * 2.0));
}
"""
var _flags: Array = []        # {p, pay, node, back_at}
var _flag_l: Label
var _flag_t := 0.0


func _flags_build() -> void:
	var list: Array = []
	if FileAccess.file_exists("res://data/offroad/flags.json"):
		list = JSON.parse_string(FileAccess.get_file_as_string("res://data/offroad/flags.json"))
	var spots := []
	for f in list:
		var p := Vector3(f.p[0], f.p[1], f.p[2])
		var hard := clampf((float(f.get("slope", 25.0)) - 12.0) / 25.0, 0.0, 1.0)
		spots.append([p, int(round((1500.0 + 1500.0 * hard) / 100.0) * 100), true])
	if _alley_top != Vector3.ZERO:
		spots.append([_alley_top, 3000, false])
	var pole_m := CylinderMesh.new()
	pole_m.top_radius = 0.05
	pole_m.bottom_radius = 0.06
	pole_m.height = 4.2
	pole_m.radial_segments = 8
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.9)
	Toon.std(white, false)
	pole_m.material = white
	var cloth := PlaneMesh.new()
	cloth.size = Vector2(1.6, 1.0)
	cloth.subdivide_width = 8
	cloth.orientation = PlaneMesh.FACE_Z
	var csh := Shader.new()
	csh.code = FLAG_SHADER
	var cm := ShaderMaterial.new()
	cm.shader = csh
	cloth.material = cm
	var beam := CylinderMesh.new()
	beam.top_radius = 0.9
	beam.bottom_radius = 0.35
	beam.height = 46.0
	beam.radial_segments = 10
	beam.cap_top = false
	beam.cap_bottom = false
	var bsh := Shader.new()
	bsh.code = BEAM_SHADER
	var bm := ShaderMaterial.new()
	bm.shader = bsh
	beam.material = bm
	for s in spots:
		var p: Vector3 = s[0]
		# terrain spots sit on the ground; the Boulder Alley summit stands on its own rock
		# (was told apart by its $3,000 pay, which the hardest terrain flag can also round to)
		if s[2]:
			p.y = height_at(p.x, p.z)
		var n := Node3D.new()
		n.position = p
		var pole := MeshInstance3D.new()
		pole.mesh = pole_m
		pole.position = Vector3.UP * 2.1
		n.add_child(pole)
		var c := MeshInstance3D.new()
		c.mesh = cloth
		c.position = Vector3(0.82, 3.55, 0.0)
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(c)
		var b := MeshInstance3D.new()
		b.mesh = beam
		b.position = Vector3.UP * 27.0
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.visibility_range_end = 900.0
		n.add_child(b)
		add_child(n)
		_flags.append({"p": p, "pay": s[1], "node": n, "back_at": -1.0})
	print("OFFROAD flags: %d" % _flags.size())


func _flags_step(delta: float) -> void:
	_flag_t += delta
	var p: Vector3 = player.global_position
	for f in _flags:
		if f.back_at >= 0.0:
			if _flag_t >= f.back_at:
				f.back_at = -1.0
				f.node.visible = true
			continue
		if p.distance_to(f.p + Vector3.UP * 0.8) < 4.5:
			f.back_at = _flag_t + FLAG_RESPAWN
			f.node.visible = false
			print("OFFROAD flag taken at %.0f,%.0f +$%d" % [f.p.x, f.p.z, int(f.pay)])
			var game = race.game if race.get("game") != null else null
			if game:
				game.add_money(int(f.pay))
			get_node("/root/Sfx").ui("racing", "cash_in", -4.0)
			if race.hud:
				race.hud.show_message("Flag  +$" + preload("res://scripts/game.gd").fmt_money(int(f.pay)), "Back in 10 minutes", 2.2, UI.ACCENT)
	_flags_label()


func _flags_label() -> void:
	if _flag_l == null:
		return
	var got := 0
	for f in _flags:
		if f.back_at >= 0.0:
			got += 1
	_flag_l.text = "Flags %d / %d" % [got, _flags.size()]


# --------------------------------------------------------------- hoodoos and poles (build 167)
## Jesse's red plateau picture has hoodoos: columns of soft rock in bands under a hard cap rock.
## The map lists them ([x, y, z, height, radius, variant, yaw]); here each is a short stack of
## flat-shaded rings, cream, orange and red bands, a darker cap. All of a 256 m tile's hoodoos are
## one mesh (each different), so they cost a draw call a tile and nothing per frame.
const HOODOO_PROFILES := [
	[[0.0, 1.25], [0.14, 1.0], [0.34, 0.84], [0.54, 0.95], [0.74, 0.68], [0.88, 0.55]],   # goblin: thick foot, thin neck
	[[0.0, 1.2], [0.16, 1.0], [0.38, 0.94], [0.58, 0.84], [0.76, 0.9], [0.9, 0.78]],      # column
	[[0.0, 1.3], [0.16, 0.88], [0.34, 1.05], [0.52, 0.74], [0.7, 0.92], [0.88, 0.6]],     # stacked lumps
	[[0.0, 1.32], [0.16, 1.04], [0.36, 0.8], [0.56, 0.62], [0.74, 0.47], [0.9, 0.36]],    # spire
]
const HOODOO_CAP := [1.2, 1.0, 1.08, 0.5]
const HOODOO_BANDS := [Color(0.87, 0.71, 0.53), Color(0.83, 0.52, 0.33), Color(0.69, 0.35, 0.21), Color(0.8, 0.6, 0.42), Color(0.74, 0.42, 0.26)]


func _hoodoos() -> void:
	if not meta.has("hoodoos"):
		return
	var tiles := {}   # Vector2i -> [verts, normals, colours]
	var body := StaticBody3D.new()
	body.name = "Hoodoos"
	body.set_meta("surface", 0)
	var rng := RandomNumberGenerator.new()
	var seg := 8
	var n_tri := 0
	for hi in meta.hoodoos.size():
		var hd: Array = meta.hoodoos[hi]
		var base := Vector3(hd[0], hd[1], hd[2])
		var h: float = hd[3]
		var r: float = hd[4]
		var v: int = int(hd[5]) % 4
		var yaw: float = hd[6]
		rng.seed = 16700 + hi
		var key := Vector2i(int(floor((base.x - X0) / 256.0)), int(floor((base.z - X0) / 256.0)))
		if not tiles.has(key):
			tiles[key] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
		var arr: Array = tiles[key]
		# rings: the profile, then the cap rock (a wider slab on top, never thinner than 0.5 m)
		var prof: Array = HOODOO_PROFILES[v].duplicate(true)
		var cap_h := maxf(0.08 * h, 0.5)
		var t_cap := 1.0 - cap_h / h
		prof.append([t_cap - 0.01, prof[-1][1] * 0.95])
		prof.append([t_cap, HOODOO_CAP[v]])
		prof.append([1.0 - cap_h * 0.3 / h, HOODOO_CAP[v] * 0.97])
		var rings := []
		var band_off := rng.randi_range(0, 4)
		for k in prof.size():
			var ring := PackedVector3Array()
			var tt: float = prof[k][0]
			var rr: float = prof[k][1] * r
			for a in seg:
				var ang := yaw + TAU * a / seg + rng.randf_range(-0.12, 0.12)
				var j := 1.0 + rng.randf_range(-0.12, 0.12)
				ring.append(base + Vector3(cos(ang) * rr * j, tt * h, sin(ang) * rr * j))
			rings.append(ring)
		var top_c := base + Vector3(rng.randf_range(-0.1, 0.1) * r, h, rng.randf_range(-0.1, 0.1) * r)
		for k in rings.size() - 1:
			var tt: float = prof[k][0]
			var col: Color
			if k >= prof.size() - 3:
				col = Color(0.5, 0.34, 0.25)    # the cap rock
			else:
				col = HOODOO_BANDS[(k + band_off + int(tt * 9.0)) % HOODOO_BANDS.size()]
			for a in seg:
				var b := (a + 1) % seg
				var p0: Vector3 = rings[k][a]
				var p1: Vector3 = rings[k][b]
				var p2: Vector3 = rings[k + 1][b]
				var p3: Vector3 = rings[k + 1][a]
				var shade := 0.9 + rng.randf() * 0.16
				for tri in [[p0, p2, p1], [p0, p3, p2]]:
					var nrm: Vector3 = (tri[2] - tri[0]).cross(tri[1] - tri[0]).normalized()
					for q in tri:
						arr[0].append(q)
						arr[1].append(nrm)
						arr[2].append(Color(col.r * shade, col.g * shade, col.b * shade))
					n_tri += 1
		var last: PackedVector3Array = rings[-1]
		for a in seg:
			var b := (a + 1) % seg
			var nrm: Vector3 = (top_c - last[a]).cross(last[b] - last[a]).normalized() * -1.0
			if nrm.y < 0.0:
				nrm = -nrm
			for q in [last[a], top_c, last[b]]:
				arr[0].append(q)
				arr[1].append(nrm)
				arr[2].append(Color(0.56, 0.4, 0.29))
			n_tri += 1
		# a column to drive round (or winch from): a cylinder the width of the waist
		var sk := "hd%.1f|%.1f" % [snappedf(r * 0.85, 0.1), snappedf(h, 0.5)]
		if not _col_shapes.has(sk):
			var cy := CylinderShape3D.new()
			cy.radius = snappedf(r * 0.85, 0.1)
			cy.height = snappedf(h, 0.5)
			_col_shapes[sk] = cy
		PhysicsServer3D.body_add_shape(body.get_rid(), _col_shapes[sk].get_rid(), Transform3D(Basis(), base + Vector3.UP * h * 0.5))
		_anchor_add(base + Vector3.UP * minf(1.2, h * 0.3) + Vector3(0.0, 0.0, 0.0))
	add_child(body)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	Toon.std(mat, false)
	for key in tiles:
		var arr: Array = tiles[key]
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = arr[0]
		a[Mesh.ARRAY_NORMAL] = arr[1]
		a[Mesh.ARRAY_COLOR] = arr[2]
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 900.0
		mi.layers = 1 | GROUND_LAYER
		add_child(mi)
	print("OFFROAD hoodoos: %d, %d triangles in %d meshes" % [meta.hoodoos.size(), n_tri, tiles.size()])


# --------------------------------------------------------------- rock ledges (build 170)
## Jesse said yes (16:40Z) to a big rock-climbing desert and a canyon with ledges. The ground is a 2 m
## grid, so a step in it is really a ramp; these are blocks of sandstone with sheer sides a wheel has
## to climb (slabs.bin from tools/gen_offroad.py, rows of [x, top y, z, yaw, half-width, half-length,
## depth, squareness]): Redwall Canyon's three stair climbs and its pour-overs, lone ledges on the
## slickrock and stacked rocks. Each is an irregular prism, a flat top with a rounded lip and straight
## sides bedded in the ground, drawn in banded sandstone and solid to the car as its convex hull. All of
## a 256 m tile's slabs are one mesh, so they cost a draw call a tile.
const SLAB_SHADER := """
shader_type spatial;
render_mode cull_back;
varying vec3 wp;
varying vec3 wn;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	wp = VERTEX;
	wn = NORMAL;
}
void fragment() {
	float up = smoothstep(0.55, 0.85, wn.y);
	float hz = wp.x * 0.61 + wp.z * 0.79;
	float band = fract(wp.y * 2.1 + vn(vec2(hz * 0.4, wp.y * 0.6)) * 0.5);
	vec3 side = mix(vec3(0.71, 0.37, 0.23), vec3(0.84, 0.58, 0.39), smoothstep(0.35, 0.45, band));
	side = mix(side, vec3(0.56, 0.27, 0.16), smoothstep(0.8, 0.9, band));
	side *= 0.88 + 0.24 * vn(vec2(hz * 2.3, wp.y * 7.0));
	side *= 1.0 - 0.3 * smoothstep(0.62, 0.92, vn(vec2(hz * 3.1, wp.y * 0.35)));
	float n2 = vn(wp.xz * 1.3) * 0.6 + vn(wp.xz * 4.7) * 0.4;
	vec3 topc = mix(vec3(0.70, 0.42, 0.27), vec3(0.85, 0.68, 0.50), smoothstep(0.45, 0.85, n2 * 0.6 + COLOR.a * 0.7));
	topc *= 0.88 + 0.18 * n2;
	vec3 col = mix(side, topc, up) * COLOR.rgb;
	ALBEDO = pow(col, vec3(2.2));
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
}
"""


func _slab_tri(arr: Array, a: Vector3, b: Vector3, c: Vector3, out: Vector3, col: Color) -> void:
	var nrm := (c - a).cross(b - a)
	if nrm.dot(out) < 0.0:
		var t := b
		b = c
		c = t
		nrm = -nrm
	nrm = nrm.normalized()
	for q in [a, b, c]:
		arr[0].append(q)
		arr[1].append(nrm)
		arr[2].append(col)


func _slabs() -> void:
	if int(meta.get("slabs", 0)) <= 0:
		return
	var raw := _bin("slabs").to_float32_array()
	var tiles := {}   # Vector2i -> [verts, normals, colours]
	var body := StaticBody3D.new()
	body.name = "RockLedges"
	body.set_meta("surface", 0)
	var rng := RandomNumberGenerator.new()
	var seg := 10
	var n_tri := 0
	var n := raw.size() / 8
	for k in n:
		var b := k * 8
		var c := Vector3(raw[b], raw[b + 1], raw[b + 2])
		var yaw: float = raw[b + 3]
		var rx: float = raw[b + 4]
		var rz: float = raw[b + 5]
		var dep: float = raw[b + 6]
		var pw: float = 2.0 + raw[b + 7] * 4.0
		rng.seed = 17000 + k
		var ca := cos(yaw)
		var sa := sin(yaw)
		var lipw := minf(0.24, minf(rx, rz) * 0.15)
		var top := PackedVector3Array()
		var lip := PackedVector3Array()
		var bot := PackedVector3Array()
		for a in seg:
			var th := TAU * (float(a) + rng.randf_range(-0.2, 0.2)) / float(seg)
			var cth := cos(th)
			var sth := sin(th)
			var r := pow(pow(absf(cth / rx), pw) + pow(absf(sth / rz), pw), -1.0 / pw) * rng.randf_range(0.9, 1.04)
			var w := Vector3(cth * r * ca + sth * r * sa, 0.0, -cth * r * sa + sth * r * ca)
			lip.append(c + w + Vector3(0.0, -0.13, 0.0))
			top.append(c + w * (1.0 - lipw / maxf(r, 0.05)) + Vector3(0.0, rng.randf_range(-0.025, 0.025), 0.0))
			bot.append(c + w * rng.randf_range(1.0, 1.05) + Vector3(0.0, -dep, 0.0))
		var key := Vector2i(int(floor((c.x - X0) / 256.0)), int(floor((c.z - X0) / 256.0)))
		if not tiles.has(key):
			tiles[key] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray()]
		var arr: Array = tiles[key]
		var tint := rng.randf_range(0.9, 1.06)
		var col := Color(tint, tint * rng.randf_range(0.97, 1.02), tint * rng.randf_range(0.95, 1.02), rng.randf())
		for a in seg:
			var a2 := (a + 1) % seg
			_slab_tri(arr, c, top[a], top[a2], Vector3.UP, col)
			var out := (lip[a] + lip[a2]) * 0.5 - c
			out.y = 0.0
			_slab_tri(arr, top[a], lip[a], lip[a2], out + Vector3.UP * 0.6, col)
			_slab_tri(arr, top[a], lip[a2], top[a2], out + Vector3.UP * 0.6, col)
			_slab_tri(arr, lip[a], bot[a], bot[a2], out, col)
			_slab_tri(arr, lip[a], bot[a2], lip[a2], out, col)
			n_tri += 5
		var pts := PackedVector3Array()
		pts.append_array(top)
		pts.append_array(lip)
		pts.append_array(bot)
		var cv := ConvexPolygonShape3D.new()
		cv.points = pts
		_col_shapes["slab%d" % k] = cv
		PhysicsServer3D.body_add_shape(body.get_rid(), cv.get_rid(), Transform3D.IDENTITY)
	add_child(body)
	var sh := Shader.new()
	sh.code = Toon.code(SLAB_SHADER)
	var mat := ShaderMaterial.new()
	mat.shader = sh
	for key in tiles:
		var arr: Array = tiles[key]
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = arr[0]
		a[Mesh.ARRAY_NORMAL] = arr[1]
		a[Mesh.ARRAY_COLOR] = arr[2]
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 700.0
		mi.layers = 1 | GROUND_LAYER
		add_child(mi)
	print("OFFROAD ledges: %d, %d triangles in %d meshes" % [n, n_tri, tiles.size()])


## Telephone poles beside the north road, the creek road and the logging track (Jesse's snowy
## forest and creek road pictures): wooden poles with a cross arm, two wires sagging between.
func _poles() -> void:
	if not meta.has("poles"):
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.36, 0.27, 0.19)
	var ph := 8.6
	# the pole: eight sides, thinner at the top
	for a in 8:
		var a0 := TAU * a / 8.0
		var a1 := TAU * (a + 1) / 8.0
		var q := [Vector3(cos(a0) * 0.15, 0.0, sin(a0) * 0.15), Vector3(cos(a1) * 0.15, 0.0, sin(a1) * 0.15),
			Vector3(cos(a1) * 0.1, ph, sin(a1) * 0.1), Vector3(cos(a0) * 0.1, ph, sin(a0) * 0.1)]
		var k := 0.85 + 0.15 * float(a % 2)
		st.set_color(Color(wood.r * k, wood.g * k, wood.b * k))
		for i in [0, 2, 1, 0, 3, 2]:
			st.add_vertex(q[i])
	# the cross arm (along x) and its brace, and two insulators
	var box := func(c: Vector3, e: Vector3, col: Color) -> void:
		var v := []
		for i in 8:
			v.append(c + Vector3(e.x * (1 if i & 1 else -1), e.y * (1 if i & 2 else -1), e.z * (1 if i & 4 else -1)))
		st.set_color(col)
		for f in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
			for i in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(v[f[i]])
	box.call(Vector3(0.0, ph - 0.45, 0.0), Vector3(1.2, 0.07, 0.07), wood * 0.9)
	for sx in [-1.0, 1.0]:
		box.call(Vector3(sx * 1.0, ph - 0.3, 0.0), Vector3(0.05, 0.09, 0.05), Color(0.55, 0.62, 0.6))
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.9
	Toon.std(mat, false)
	var xfs := []
	var wire := PackedVector3Array()
	var body := StaticBody3D.new()
	body.name = "Poles"
	body.set_meta("surface", 0)
	var cy := CylinderShape3D.new()
	cy.radius = 0.16
	cy.height = ph
	_col_shapes["pole"] = cy
	var rng := RandomNumberGenerator.new()
	rng.seed = 1670
	for line in meta.poles:
		var pts := []
		for p in line:
			pts.append(Vector3(p[0], p[1] - 0.3, p[2]))
		var tops := []
		for i in pts.size():
			var d: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)])
			d.y = 0.0
			d = d.normalized() if d.length() > 0.1 else Vector3(0, 0, 1)
			var side := Vector3(d.z, 0.0, -d.x)   # the arm runs across the line
			var lean := Vector3(rng.randf_range(-0.09, 0.09), 1.0, rng.randf_range(-0.09, 0.09)).normalized()   # (build 174) old poles lean
			var b := Basis(side, lean, side.cross(lean).normalized())
			xfs.append(Transform3D(b, pts[i]))
			tops.append([pts[i] + lean * (ph - 0.22) - side * 1.0, pts[i] + lean * (ph - 0.22) + side * 1.0])
			PhysicsServer3D.body_add_shape(body.get_rid(), cy.get_rid(), Transform3D(Basis(), pts[i] + Vector3.UP * ph * 0.5))
			_anchor_add(pts[i] + Vector3.UP * 1.0)
		for i in tops.size() - 1:
			for w in 2:
				var a: Vector3 = tops[i][w]
				var c: Vector3 = tops[i + 1][w]
				var sag := a.distance_to(c) * 0.028
				var prev := a
				for k in range(1, 11):
					var t := k / 10.0
					var q := a.lerp(c, t) - Vector3.UP * sag * 4.0 * t * (1.0 - t)
					wire.append(prev)
					wire.append(q)
					prev = q
	add_child(body)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 600.0
	add_child(mi)
	if wire.size() > 0:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = wire
		var wm := ArrayMesh.new()
		wm.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, a)
		var wmat := StandardMaterial3D.new()
		wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wmat.albedo_color = Color(0.08, 0.08, 0.08)
		var wi := MeshInstance3D.new()
		wi.mesh = wm
		wi.material_override = wmat
		wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wi.visibility_range_end = 260.0
		add_child(wi)
	print("OFFROAD poles: %d in %d lines" % [xfs.size(), meta.poles.size()])


## (build 178) the Log Bridge's logs (meta.bridge_logs: [x, y, z, yaw, radius, length], y the log's
## middle, its length along (sin yaw, cos yaw)): bark-brown eight-sided logs with pale cut ends, all in
## one mesh, each solid to the car as a lying cylinder. Built here because the woods' only log prop is
## mossy, and a deck of them read as a green floor.
func _bridges() -> void:
	if not meta.has("bridge_logs") or meta.bridge_logs.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "BridgeLogs"
	body.set_meta("surface", 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1780
	var sides := 8
	var tris := 0
	for lg in meta.bridge_logs:
		var c := Vector3(lg[0], lg[1], lg[2])
		var yaw: float = lg[3]
		var r: float = lg[4]
		var ln: float = lg[5]
		var ax := Vector3(sin(yaw), 0.0, cos(yaw))
		var sd := Vector3(cos(yaw), 0.0, -sin(yaw))
		var k := rng.randf_range(0.8, 1.12)
		var bark := Color(0.33 * k, 0.23 * k, 0.15 * k)
		var cut := Color(0.68, 0.53, 0.34) * rng.randf_range(0.88, 1.05)
		var tw := rng.randf_range(0.0, TAU)
		var dirs := []
		for a in sides:
			var th := tw + TAU * a / sides
			dirs.append(sd * cos(th) + Vector3.UP * sin(th))
		var ends := [c - ax * ln * 0.5, c + ax * ln * 0.5]
		for a in sides:
			var b := (a + 1) % sides
			var kk := 0.86 + 0.14 * float(a % 2)
			st.set_color(Color(bark.r * kk, bark.g * kk, bark.b * kk))
			var rr := r * rng.randf_range(0.97, 1.03)
			var q := [ends[0] + dirs[a] * rr, ends[1] + dirs[a] * rr, ends[1] + dirs[b] * rr, ends[0] + dirs[b] * rr]
			var nrm: Vector3 = (dirs[a] + dirs[b]).normalized()
			for i in [0, 1, 2, 0, 2, 3]:
				st.set_normal(nrm)
				st.add_vertex(q[i])
			tris += 2
		# the cut ends: a pale disc with a darker heart
		for e in 2:
			var en: Vector3 = ax * (1.0 if e == 1 else -1.0)
			for a in sides:
				var b := (a + 1) % sides
				for v in [[ends[e], cut * 0.8], [ends[e] + dirs[a] * r, cut], [ends[e] + dirs[b] * r, cut]]:
					st.set_color(v[1])
					st.set_normal(en)
					st.add_vertex(v[0])
				tris += 1
		var sk := "b%.2f|%.1f" % [r, ln]
		if not _col_shapes.has(sk):
			var cy := CylinderShape3D.new()
			cy.radius = r
			cy.height = ln
			_col_shapes[sk] = cy
		var xf := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI * 0.5), c)
		PhysicsServer3D.body_add_shape(body.get_rid(), _col_shapes[sk].get_rid(), xf)
	add_child(body)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.92
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	Toon.std(mat, false)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _q >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 500.0
	add_child(mi)
	print("OFFROAD bridge logs: %d, %d triangles" % [meta.bridge_logs.size(), tris])


## Snow falling in the snow country (Jesse's deep-snow picture), round the camera, only there.
var _snowfall: GPUParticles3D
const SNOW_AREAS := ["Snow Bowl", "Snow Ridge", "Snowline", "Ice River"]


func _snowfall_make() -> void:
	var e := GPUParticles3D.new()
	e.amount = 360 if _q >= 2 else (220 if _q >= 1 else 120)
	e.lifetime = 6.0
	e.preprocess = 6.0
	e.local_coords = false
	e.emitting = false
	e.visibility_aabb = AABB(Vector3(-40, -30, -40), Vector3(80, 50, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(32.0, 2.0, 32.0)
	pm.direction = Vector3(0.25, -1.0, 0.1)
	pm.spread = 12.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 2.4
	pm.gravity = Vector3(0.0, -0.4, 0.0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 3.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	e.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = m
	e.draw_pass_1 = q
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snowfall = e
	add_child(e)


func _snowfall_step(cam_p: Vector3) -> void:
	if _snowfall == null:
		return
	var on: bool = _area >= 0 and str(meta.areas.names[_area]) in SNOW_AREAS
	if on != _snowfall.emitting:
		_snowfall.emitting = on
	if on:
		_snowfall.global_position = cam_p + Vector3.UP * 14.0


## Test hook (build 179 perf, APEX_PERF_SPLIT=1 with the tour): at each stop, hide one group of
## drawn things at a time and print what the frame's draws and triangles drop by.
var _split_busy := false
var _split_k := -1


func _perf_split(place: String) -> void:
	_split_busy = true
	var groups := {}
	var near_mis := {}
	for sets in _near_sets.values():
		for e in sets:
			var mi: MultiMeshInstance3D = e[0]
			near_mis[mi] = true
			var k := "near %s-%d" % [mi.material_override.get_shader_parameter("far_cut"), int(mi.cast_shadow)]
			if not groups.has(k):
				groups[k] = []
			groups[k].append(mi)
	for c in get_children():
		if not c is GeometryInstance3D or near_mis.has(c):
			continue
		var k := "other"
		if c is MeshInstance3D and c.material_override == _terrain_mat:
			k = "terrain"
		elif c is MultiMeshInstance3D:
			k = "cells far_cut %s" % c.material_override.get_shader_parameter("far_cut") if c.material_override is ShaderMaterial else "mm other"
		elif c is GeometryInstance3D:
			var nm := String(c.name).rstrip("0123456789").trim_prefix("@").get_slice("@", 0)
			k = "other %s %s %d" % [c.get_class(), nm, int(c.cast_shadow)]
		if not groups.has(k):
			groups[k] = []
		groups[k].append(c)
	var rs := RenderingServer
	for i in 4:
		await get_tree().process_frame
	var d0 := rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var p0 := rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	print("SPLIT %s total draws %d prims %d" % [place, d0, p0])
	var tests := groups.keys()
	tests.append("~sun shadows")
	tests.append("~park")
	var sun: DirectionalLight3D = race.builder.sun if race.builder.get("sun") != null else null
	for k in tests:
		var was := []
		if k == "~sun shadows":
			if sun == null:
				continue
			sun.shadow_enabled = false
		elif k == "~park":
			visible = false
		else:
			for n in groups[k]:
				was.append(n.visible)
				n.visible = false
		for i in 4:
			await get_tree().process_frame
		var d1 := rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var p1 := rs.get_rendering_info(rs.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		print("SPLIT %s %-28s n %4d  draws -%d prims -%d" % [place, k, 0 if k.begins_with("~") else groups[k].size(), d0 - d1, p0 - p1])
		if k == "~sun shadows":
			sun.shadow_enabled = true
		elif k == "~park":
			visible = true
		else:
			for i in groups[k].size():
				groups[k][i].visible = was[i]
	for i in 4:
		await get_tree().process_frame
	_split_busy = false
	_tour_t = 0.01
