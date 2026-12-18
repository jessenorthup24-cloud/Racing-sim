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
	wn = normalize(mix(wn, vec3(0.0, 1.0, 0.0), pud));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = mix(mix(mix(0.95, 0.7, lie), 0.45, wet), mix(0.34, 0.6, pfar), pud);
	// (QA pass) driving toward the sun, the flat puddles and rut water lit up as cream-white
	// patches (the sun's glint off a mirror-flat sheet, blown out): standing water and wet mud
	// keep only a sheen (a little rougher, much weaker)
	SPECULAR = mix(mix(0.5, 0.3, wet), mix(0.16, 0.05, pfar), pud);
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
	src = src.replace("float pud = smoothstep(0.7, 0.85, wet) * smoothstep(0.6, 0.66, pn);", "float pud = max(smoothstep(0.7, 0.85, wet) * smoothstep(0.6, 0.66, pn), smoothstep(0.55, 0.9, rutw) * smoothstep(0.25, 0.45, pn));")
	src = src.replace("float wet = n0.y * 0.5 + 0.5;", "float wet = max(n0.y * 0.5 + 0.5, 0.72);")
	# the water in the ruts is shallow and churned: a dull brown sheen, no bright sky or sun glint in it
	src = src.replace("vec3(0.11, 0.12, 0.13), pf * 0.5), pud * 0.92);", "vec3(0.07, 0.065, 0.055), pf * 0.5), pud * 0.85);")
	src = src.replace("mix(0.34, 0.6, pfar), pud);", "mix(0.45, 0.6, pfar), pud);")
	return src


## The plants and rocks: vertex colours, and each instance dropped outside its distance band so
## a cell can hold the near, mid and far versions without drawing a tree twice.
const PROP := """
shader_type spatial;
uniform vec3 cam = vec3(0.0);
uniform float near_cut = 0.0;
uniform float far_cut = 100.0;
uniform float sway = 0.0;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o.xz, cam.xz);
	if (d < near_cut || d >= far_cut) {
		VERTEX = vec3(0.0);
	} else if (sway > 0.0) {
		float s = sin(TIME * 1.1 + o.x * 0.11 + o.z * 0.07) * sway * VERTEX.y * VERTEX.y * 0.0016;
		VERTEX.x += s;
		VERTEX.z += s * 0.6;
	}
}
void fragment() {
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
	ROUGHNESS = 0.95;
}
"""

const WATER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_disabled;
uniform vec3 deep : source_color = vec3(0.07, 0.13, 0.1);
uniform vec3 shallow : source_color = vec3(0.25, 0.24, 0.16);   // (QA pass) was 0.36, 0.33, 0.22: the fords read cream
uniform vec3 sky_tint : source_color = vec3(0.7, 0.82, 0.95);
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec2 info;
float noise(vec2 p) { return texture(fx_noise, p * 0.03125).r; }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	info = UV;
}
void fragment() {
	float depth = info.x;
	float flow = info.y;
	float t = TIME * (0.3 + flow * 1.6);
	vec2 p = wpos.xz * 0.14;
	float n1 = noise(p + vec2(t, t * 0.6));
	float n2 = noise(p * 2.3 - vec2(t * 0.8, t));
	float n3 = noise(p * 6.1 + vec2(-t * 1.7, t * 1.3));
	vec3 wn = normalize(vec3((n1 - 0.5) * 0.35 + (n2 - 0.5) * 0.2 + (n3 - 0.5) * (0.12 + flow * 0.2), 1.0, (n2 - 0.5) * 0.35 + (n3 - 0.5) * 0.12));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 body = mix(shallow, deep, smoothstep(0.1, 2.6, depth));
	body *= 0.85 + 0.3 * n1;
	// foam where it laps the shore, and white water where the river runs fast
	// (build 162) a thin line of scum at the shore, not a white sheet over every shallow pool
	// (QA pass 165) the water's 4 m grid stretches that line into a wide stepped cream band along every
	// creek bank (it read as a road's edge lines), so it is only a faint hint now
	float foam = step(0.0, depth) * (1.0 - smoothstep(0.0, 0.06, depth)) * smoothstep(0.6, 0.75, n2 + n3 * 0.3) * 0.08;
	// (QA pass) froth on the moving water: fewer, smaller and fainter patches (they covered the
	// ford in pale blobs)
	foam = max(foam, flow * smoothstep(0.86, 0.98, n3 + n1 * 0.2) * 0.18);   // (QA pass 165) the canyon creek read as a road with lane marks
	// (build 162) only a hint of the sky: a strong mirror on a see-through surface read as milky
	// white from the driver's height
	// (QA pass) far off, the ripples fade into the noise's small mips and the surface turns into a
	// flat mirror at a grazing angle: the shallow swamp pools read as pale grey-white sheets. Out
	// there it goes darker and duller (body toward the deep colour, almost no sky, no sun glint)
	float far = smoothstep(35.0, 220.0, length(VERTEX));
	body = mix(body, deep * 1.15, 0.8 * far);
	// (QA pass 165) the sky tint sits in the albedo, so the sun lights it too: in a shallow creek seen
	// at a low angle it outweighed the dark body and the creek read as a pale grey road. Shallow water
	// takes only a little of it
	vec3 c = mix(body, sky_tint * 0.55, clamp(fres * 0.3, 0.0, 0.22) * (1.0 - 0.8 * far) * mix(0.2, 1.0, smoothstep(0.3, 1.6, depth)));
	foam *= 1.0 - 0.6 * far;
	ALBEDO = mix(c, mix(vec3(0.5, 0.46, 0.38), vec3(0.66, 0.64, 0.56), flow), foam);
	// (QA pass) a softer, weaker sun glint: looking toward the sun the sharp one washed the whole
	// ford out into a pale cream sheet
	ROUGHNESS = mix(mix(0.34, 0.6, foam), 0.55, far);
	// (QA pass 165) shallow running water (creeks, fords) mirrors the bright sky at a low angle
	// through the engine's own fresnel and read as a pale grey road: rougher where it is shallow
	ROUGHNESS = max(ROUGHNESS, mix(0.82, 0.34, smoothstep(0.25, 1.4, depth)));
	// (QA pass 165) the engine's own sky reflection at a grazing angle scales with SPECULAR, and on a
	// shallow creek it painted the surface the pale grey of the sky: shallow water reflects almost none
	SPECULAR = mix(0.06 + fres * 0.05, 0.03, far) * mix(0.05, 1.0, smoothstep(0.4, 1.6, depth));
	// (build 162) see-through at the edges and in the shallows, so the stones on the bed show and
	// a ford reads as a low muddy river; the deep pools still read dark
	// (QA pass) a touch more body in the shallows (0.38 was mostly the pale bed showing through)
	ALPHA = clamp(mix(0.66, 0.93, smoothstep(0.04, 1.5, depth)) + fres * 0.2 + foam + far * 0.3, 0.0, 1.0);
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
var _snow: GPUParticles3D
var _dust: GPUParticles3D
var _colour_img: Image       # the ground's colour map, for the dust's tint
var _dust_t := 0.0
var _fall_mist: CPUParticles3D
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
		winch_toggle()   # test hook: hook the winch at this time
		print("DRIVE winch at t %.1f: %s" % [_drive_t, "hooked" if _winch_on else "nothing"])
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
	"hoodoos": "Hoodoo Plateau", "shallows": "Red Shallows"}
const PLACE_ORDER := ["camp", "ford", "creek", "falls", "lake", "granite", "ice", "bowl", "ridge", "mudwood", "logging", "bog",
	"butte", "slot", "pond", "mesa", "hoodoos", "shallows"]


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
	for k in meta.places:
		var pl: Dictionary = meta.places[k]
		var p := Vector3(pl.p[0], pl.p[1], pl.p[2])
		places[k] = _pose(p, Vector3(pl.f[0], 0, pl.f[1]))
	_alley()
	_hoodoos()
	_poles()
	_snowfall_make()
	_ruts()
	_flags_build()
	_winch_build()
	var at := OS.get_environment("APEX_OFFROAD")
	start_xf = places.get(at, places.camp)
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
	for r in meta.ruts:
		var rows := int(r[0])
		var cols := int(r[1])
		var off := int(r[2])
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
		body.add_child(cs3)


# ------------------------------------------------------------------------------------- the water
func _water() -> void:
	var raw := _bin("water").to_float32_array()
	var mat: ShaderMaterial = race.builder._shader_mat(WATER, {})
	for ch in meta.water_chunks:
		var off: int = int(ch[2])
		var cnt: int = int(ch[3])
		var vs := PackedVector3Array()
		var uv := PackedVector2Array()
		vs.resize(cnt)
		uv.resize(cnt)
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for k in cnt:
			var b := (off + k) * 5
			var v := Vector3(raw[b], raw[b + 1], raw[b + 2])
			vs[k] = v
			uv[k] = Vector2(raw[b + 3], raw[b + 4])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vs
		arr[Mesh.ARRAY_TEX_UV] = uv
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


## (QA pass) the falls' mist runs on the CPU: it only runs while the camera is near enough to see it
func _fall_mist_step(cam_p: Vector3) -> void:
	if _fall_mist == null:
		return
	var near := cam_p.distance_squared_to(_fall_mist.global_position) < 420.0 * 420.0
	if near != _fall_mist.emitting:
		_fall_mist.emitting = near
		_fall_mist.visible = near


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
	var cover_d := 70.0 if _q >= 2 else (52.0 if _q == 1 else 36.0)
	var rock_hi := hi_d * 1.4
	var rock_lo := 480.0 if _q >= 1 else 320.0
	var mats := {
		"hi_tree": _prop_mat(0.0, hi_d, 1.0), "lo_tree": _prop_mat(hi_d, lo_d, 0.0), "far": _prop_mat(lo_d, far_d, 0.0),
		"hi_rock": _prop_mat(0.0, rock_hi, 0.0), "lo_rock": _prop_mat(rock_hi, rock_lo, 0.0), "far_rock": _prop_mat(rock_lo, far_d, 0.0),
		"cover": _prop_mat(0.0, cover_d * COVER_SPLIT, 0.5), "cover_lo": _prop_mat(cover_d * COVER_SPLIT, cover_d, 0.0),
	}
	var reach := {"far": far_d, "lo_rock": rock_lo, "far_rock": far_d}
	var begin := {"far": lo_d, "lo_rock": rock_hi, "far_rock": rock_lo}
	var types: Array = meta.types
	var cell: Dictionary = meta.band_cell
	# further out: fixed cells, simplified rocks and far shapes
	for part in meta.mm:
		var band: String = part[0]
		var t: int = int(part[1])
		var name: String = types[t][0]
		var rocky: bool = types[t][1] == "rock"
		var mesh: Mesh = _prop_mesh(name, "far" if (band == "far" and not rocky) else "lo")
		var mat_k := ("far_rock" if rocky else "far") if band == "far" else "lo_rock"
		var cnt: int = int(part[5])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = cnt
		mm.buffer = raw.slice(int(part[4]) * 12, (int(part[4]) + cnt) * 12)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mats[mat_k]
		var cs: float = float(cell[band])
		# the cell's own reach, from its middle, so whole cells beyond their band aren't drawn at all
		mi.visibility_range_end = reach[mat_k] + cs * 0.75
		mi.visibility_range_begin = maxf(float(begin[mat_k]) - cs * 0.75, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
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
				sets.append(sh)
			sets.append(_near_mm(_prop_mesh(name, "lo"), mats.lo_tree, hi_d, lo_d, false))
		elif kind == "rock":
			sets.append(_near_mm(_prop_mesh(name, "hi"), mats.hi_rock, 0.0, rock_hi, _q >= 1))
		else:
			sets.append(_near_mm(_prop_mesh(name, "hi"), mats.cover, 0.0, cover_d * COVER_SPLIT, false))
			sets.append(_near_mm(_prop_mesh(name, "lo"), mats.cover_lo, cover_d * COVER_SPLIT, cover_d, false))
		_near_sets[t] = sets
	_near_reach = maxf(lo_d, rock_hi)


## (QA pass) where the small plants switch to their simplified mesh, as a share of their reach
## (was 0.45: a 1,200-triangle clover patch at 30 m is a few pixels from the chase camera)
const COVER_SPLIT := 0.38
var _near := {}           # 32 m cell -> [kind, offset, count, ...]
var _near_sets := {}      # kind -> [[MultiMeshInstance3D, from, to], ...]
var _near_raw := PackedFloat32Array()
var _near_at := Vector3(INF, 0.0, INF)
var _near_reach := 200.0
var _mesh_cache := {}
var _col_shapes := {}


func _prop_mesh(name: String, band: String) -> Mesh:
	var key := band + ":" + name
	if _mesh_cache.has(key):
		return _mesh_cache[key]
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


## Refill the close-up plants and rocks around `p`: only the 32 m cells that touch each band
## (with room for 12 m of travel before the next refill) go to the GPU.
func _near_refill(p: Vector3) -> void:
	var t0 := Time.get_ticks_usec()
	_near_at = p
	var cs: float = float(meta.near_cell)
	var c0 := Vector2i(int(floor((p.x - X0) / cs)), int(floor((p.z - X0) / cs)))
	var nr := int(ceil((_near_reach + cs) / cs))
	var margin := cs * 0.71 + 12.0
	var bufs := {}
	var here := Vector2(p.x, p.z)
	for dz in range(-nr, nr + 1):
		for dx in range(-nr, nr + 1):
			var key := c0 + Vector2i(dx, dz)
			if not _near.has(key):
				continue
			var d := here.distance_to(Vector2(X0 + (key.x + 0.5) * cs, X0 + (key.y + 0.5) * cs))
			if d - margin > _near_reach:
				continue
			var arr: PackedInt32Array = _near[key]
			for i in range(0, arr.size(), 3):
				for e in _near_sets[arr[i]]:
					if d + margin >= e[1] and d - margin <= e[2]:
						var mi: MultiMeshInstance3D = e[0]
						if not bufs.has(mi):
							bufs[mi] = PackedFloat32Array()
						bufs[mi].append_array(_near_raw.slice(arr[i + 1] * 12, (arr[i + 1] + arr[i + 2]) * 12))
	var n := 0
	for sets in _near_sets.values():
		for e in sets:
			var mi: MultiMeshInstance3D = e[0]
			var buf: PackedFloat32Array = bufs.get(mi, PackedFloat32Array())
			mi.multimesh.instance_count = buf.size() / 12
			if buf.size() > 0:
				mi.multimesh.buffer = buf
			mi.visible = buf.size() > 0
			n += buf.size() / 12
	if _tour:
		print("OFFROAD near refill: %d instances, %.1f ms" % [n, (Time.get_ticks_usec() - t0) / 1000.0])


func _process(_delta: float) -> void:
	if player and _shadow == null:
		_ground_shadow()
	if _shadow:
		_shadow.modulate.a = 0.62 * clampf(player._shadow_fade, 0.0, 1.0)
	var cam := get_viewport().get_camera_3d()
	if cam:
		var p := cam.global_position
		for m in _prop_mats:
			m.set_shader_parameter("cam", p)
		if Vector2(p.x - _near_at.x, p.z - _near_at.z).length() > 10.0:
			_near_refill(p)
		_fall_mist_step(p)
		_snowfall_step(p)
	if _map:
		_map.queue_redraw()
	if _area_l and player:
		var pp: Vector3 = player.global_position
		_alt_l.text = "%d m up" % int(round(pp.y))
		var a := _area_at(pp.x, pp.z)
		if a != _area:
			_area = a
			_area_l.text = str(meta.areas.names[a])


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
		else:
			var sq := snappedf(s, 0.2)
			var sk := "r%s|%.1f" % [name, sq]
			if not shapes.has(sk):
				if not hull.has(name):
					# a simplified hull, worked out once per kind of rock and scaled after
					var lo: ArrayMesh = load("res://assets/props/offroad/%s_lo.res" % name)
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
		elif s >= 1.2:
			_anchor_add(p + Vector3.UP * 0.6 * s)
		# straight to the physics server, before the body is in the world (each shape added to a
		# body already in the world rebuilds it)
		PhysicsServer3D.body_add_shape(body.get_rid(), shape.get_rid(), xf)
	for sb in bodies.values():
		add_child(sb)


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
	_mud = _fx_emitter(36 if not lo else 16, 0.7, [Color(0.2, 0.15, 0.1, 0.0), Color(0.22, 0.16, 0.1, 0.95), Color(0.2, 0.15, 0.1, 0.0)], 0.12, 0.3, 0.6, 22.0, 9.8)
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
	for k in range(2, c.wheels.size()):
		var w = c.wheels[k]
		if w.contact and (w.surface == 5 or w.surface == 6):
			on_mud = true
			spin = maxf(spin, absf(w.omega * w.radius))
		elif w.contact and w.surface == 7:
			on_snow = true
			spin = maxf(spin, absf(w.omega * w.radius))
	if on_snow and not wet and spin > 1.5:
		var rp2 := cp + b * Vector3(0, -0.2, rear_z + 0.3)
		var dirs: Vector3 = b.z * (1.0 if c.wheels[2].omega >= 0.0 else -1.0)
		_aim(_snow, rp2, dirs * 0.7 + Vector3.UP * 0.9, half_w * 1.1, spin * 0.15, clampf(spin * 0.35, 1.5, 6.0), clampf(spin / 9.0, 0.2, 1.0))
	elif _snow.emitting:
		_snow.emitting = false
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
	if on_mud and not wet and spin > 1.5:
		var rp := cp + b * Vector3(0, -0.15, rear_z + 0.35)
		var dirv: Vector3 = b.z * (1.0 if c.wheels[2].omega >= 0.0 else -1.0)
		_aim(_mud, rp, dirv * 0.9 + Vector3.UP * 0.8, half_w, spin * 0.25, clampf(spin * 0.6, 2.0, 9.0), clampf(spin / 10.0, 0.15, 1.0))
	elif _mud.emitting:
		_mud.emitting = false


func _tracks_make() -> void:
	# one draw for every track on the map: flat strips laid on the ground behind each tyre on
	# grass, sand, gravel and mud; the oldest is reused when the ring is full
	_tracks = MultiMesh.new()
	_tracks.transform_format = MultiMesh.TRANSFORM_3D
	_tracks.use_colors = true
	_tracks.instance_count = 1800 if _q >= 1 else 800
	_tracks.visible_instance_count = 0
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	_tracks.mesh = pm
	var img := Image.create(16, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 16:
			# soft edges across the tyre, and tread blocks along it
			var e := 1.0 - pow(absf(x - 7.5) / 8.0, 3.0)
			var blk := 0.62 + 0.38 * float(((y / 3) + (1 if x < 8 else 0)) % 2)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(e * blk, 0.0, 1.0)))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 1.0
	m.metallic_specular = 0.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _tracks
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1100, -200, -1100), Vector3(2200, 800, 2200))
	add_child(mi)


func _tracks_step() -> void:
	var c = player
	if c.speed_abs < 0.6:
		return
	for k in c.wheels.size():
		var w = c.wheels[k]
		var soft: bool = w.contact and w.surface >= 2 and w.surface != 1
		if not soft or _in_water:
			_track_last.erase(k)
			continue
		var at: Vector3 = w.hit + w.normal * 0.035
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
		var dirv := (at - from) / d
		var up: Vector3 = w.normal
		var sx := up.cross(dirv).normalized()
		var zz := sx.cross(up).normalized()
		var b := Basis(sx * w.width * 1.05, up, zz * (d + 0.04))
		var col := Color(0.07, 0.055, 0.04, 0.72) if (w.surface == 5 or w.surface == 6) else (Color(0.08, 0.1, 0.045, 0.4) if w.surface == 2 else Color(0.14, 0.11, 0.08, 0.38))
		if w.surface == 7:
			col = Color(0.16, 0.2, 0.28, 0.5)   # packed snow: a cool blue-grey groove
		_tracks.set_instance_transform(_track_k, Transform3D(b, (at + from) * 0.5))
		_tracks.set_instance_color(_track_k, col)
		_track_k = (_track_k + 1) % _tracks.instance_count
		_tracks.visible_instance_count = maxi(_tracks.visible_instance_count, _track_k if _track_k > 0 else _tracks.instance_count)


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
	_winch_step(delta)
	_flags_step(delta)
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
	_tracks_step()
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
	_grid.columns = 3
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


func _anchor_add(p: Vector3) -> void:
	var key := Vector2i(int(floor(p.x / 32.0)), int(floor(p.z / 32.0)))
	if not _anchors.has(key):
		_anchors[key] = []
	_anchors[key].append(p)


func _winch_point() -> Vector3:
	var front: float = float(player.spec.dims.front)
	return player.global_transform * Vector3(0.0, 0.75, -front + 0.15)


func _winch_find() -> Vector3:
	var h := _winch_point()
	var f: Vector3 = -player.global_transform.basis.z
	f = Vector3(f.x, 0.0, f.z).normalized()
	var cands := []
	var ck := Vector2i(int(floor(h.x / 32.0)), int(floor(h.z / 32.0)))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			for a in _anchors.get(ck + Vector2i(di, dj), []):
				var d: Vector3 = a - h
				var dist := d.length()
				if dist < 3.5 or dist > WINCH_REACH:
					continue
				var flat := Vector3(d.x, 0.0, d.z).normalized()
				var c := flat.dot(f)
				if c < 0.5:   # ahead of the truck, give or take 60 degrees
					continue
				# (QA pass) the straighter the pull the better: a rock off to one side dragged the
				# truck sideways off its line when a tree further on stood straight ahead
				cands.append([dist * (2.0 - 1.4 * c), a])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	# (QA pass, build 165) the line has to reach it: nothing solid (a ridge, a boulder, the bank) in
	# between, or the cable would run through the hill to a tree on the far side
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = [player.get_rid()]
	for e in cands.slice(0, 8):
		var a: Vector3 = e[1]
		q.from = h
		q.to = a
		var hit := space.intersect_ray(q)
		# a hit near the anchor is the tree or rock itself (a big rock's face is a few metres out)
		if hit.is_empty() or hit.position.distance_to(a) < 4.5:
			return a
	return Vector3.INF


func winch_toggle() -> void:
	if player == null or race.phase != "racing":
		return
	if _winch_on:
		_winch_release()
		return
	var a := _winch_find()
	if a == Vector3.INF:
		if race.hud:
			race.hud.show_message("Nothing to hook", "Face a tree or a big rock in clear view, within 30 m", 2.0)
		return
	_winch_on = true
	_winch_at = a
	_winch_len = (a - _winch_point()).length() + 0.3
	_cable.visible = true
	_hook.visible = true
	get_node("/root/Sfx").ui("others", "impact_wrench_01", -10.0, 0.8)
	_winch_style()


func _winch_release() -> void:
	_winch_on = false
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
	if dir.dot(-player.global_transform.basis.z) < -0.1:
		# (QA pass) the anchor has fallen behind the bumper (the truck drove past it): a front winch
		# can't pull from there, so the line comes off instead of dragging the truck round backwards
		_winch_release()
		if race.hud:
			race.hud.show_message("Line slipped", "The anchor is behind you", 1.6)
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
			var lean := Vector3(rng.randf_range(-0.03, 0.03), 1.0, rng.randf_range(-0.03, 0.03)).normalized()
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
