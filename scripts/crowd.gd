extends RefCounted
## Spectators along the sidelines of every circuit (build 17), from Jesse's 24 low-poly people,
## 12 colour sheets and three moves (idle weight shift, clapping, cheering).
##
## Kept cheap for phones:
##  - each person is a small baked mesh (tools/bake_crowd.gd) drawn by MultiMesh, one draw per
##    character type per stretch of sidewalk, with no shadows;
##  - the moves are baked into one shared texture of bone matrices and played in the vertex
##    shader, so the CPU does nothing per frame and every person has their own timing;
##  - people past the Quality's view distance shrink to nothing, and whole stretches switch off
##    beyond it, so only the ones near the camera are drawn;
##  - how many line the track also follows Quality.

const Toon = preload("res://scripts/toon.gd")

const CHARS := [
	"businessman_shirt", "businessman_suit", "businesswoman", "factoryman", "male_beach",
	"male_casual1", "male_casual2", "male_constructor", "male_waiter1", "male_waiter2",
	"man_fitness", "woman_casual1", "woman_casual3", "woman_waiter1", "woman_waiter2",
	"women_beach", "women_casual2", "women_coat", "women_doctor", "women_fitness",
	"women_greengrocer", "women_police", "women_prisoner", "women_teacher",
]
## Rows of each move in the bone texture (see tools/bake_crowd.gd): first row, frame count.
const IDLE := Vector2(0, 142)
const CHEER := Vector2(142, 44)
const CLAP := Vector2(186, 17)
const FPS := 15.0
const PALETTES := 12

## Per Quality (Low, Medium, High): metres between people in a busy stretch, and view distance.
const SPACING := [6.0, 3.6, 3.4]   # High was 3.0 (update 51: 3.4, a little fewer people for the frame rate)
const FAR := [80.0, 115.0, 130.0]
## Up to this far (to the middle of a stretch) people are drawn in full; past it a version with a
## fifth of the triangles takes over.
const NEAR := [16.0, 26.0, 26.0]   # High drew full spectators to 30 m (update 51: 26, as Medium)
const STRETCH := 50.0  # metres of sidewalk per draw group (build 23: 40 made over 1,100 groups on High)
const TYPES_PER_STRETCH := 3

const SHADER := """
shader_type spatial;
render_mode cull_back;
uniform sampler2D bones : filter_nearest, repeat_disable;
uniform sampler2D pal : source_color, filter_linear_mipmap, repeat_disable;
uniform float far = 120.0;
uniform float fps = 15.0;
// update 63: up to four spots where something just happened (xyz, w = how excited, 0..1)
uniform vec4 burst[4];
varying float foot;

vec3 xf(vec4 r0, vec4 r1, vec4 r2, vec4 v) {
	return vec3(dot(r0, v), dot(r1, v), dot(r2, v));
}

void vertex() {
	// INSTANCE_CUSTOM: x first row of the move, y its frames, z start frame, w palette + speed
	vec4 c = INSTANCE_CUSTOM;
	float speed = 0.85 + fract(c.w) * 0.3;
	// people near a burst jump into a cheer, the nearest and keenest first
	vec3 wp = MODEL_MATRIX[3].xyz;
	float ex = 0.0;
	for (int i = 0; i < 4; i++) {
		float dd = distance(wp.xz, burst[i].xz);
		ex = max(ex, burst[i].w * clamp((34.0 - dd) / 12.0, 0.0, 1.0));
	}
	bool up = fract(c.w * 7.31 + c.z * 0.137) < ex * 1.15;
	vec2 mv = up ? vec2(142.0, 44.0) : c.xy;
	int row = int(mv.x + mod(floor(TIME * fps * speed * (up ? 1.25 : 1.0) + c.z), mv.y));
	ivec2 b = ivec2(round(CUSTOM0.xy * 255.0)) * 3;
	float w = CUSTOM0.z;
	vec4 v = vec4(VERTEX, 1.0);
	vec4 a0 = texelFetch(bones, ivec2(b.x, row), 0);
	vec4 a1 = texelFetch(bones, ivec2(b.x + 1, row), 0);
	vec4 a2 = texelFetch(bones, ivec2(b.x + 2, row), 0);
	vec3 p = xf(a0, a1, a2, v);
	vec3 n = xf(a0, a1, a2, vec4(NORMAL, 0.0));
	if (w < 0.99) {
		vec4 b0 = texelFetch(bones, ivec2(b.y, row), 0);
		vec4 b1 = texelFetch(bones, ivec2(b.y + 1, row), 0);
		vec4 b2 = texelFetch(bones, ivec2(b.y + 2, row), 0);
		p = mix(xf(b0, b1, b2, v), p, w);
		n = mix(xf(b0, b1, b2, vec4(NORMAL, 0.0)), n, w);
	}
	// shrink to the feet as they near the view distance (no pop, and nothing drawn past it)
	float d = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	if (up) {
		p.y += 0.13 * ex * max(sin(TIME * 8.5 + c.z * 1.7), 0.0);
	}
	VERTEX = p * clamp((far - d) / 15.0, 0.0, 1.0);
	foot = p.y;
	NORMAL = normalize(n);
	// this person's colour sheet: 2 x 6 cells of the atlas, each the used corner of one sheet
	float cell = floor(c.w);
	float cx = mod(cell, 2.0);
	float cy = floor(cell * 0.5);
	UV = vec2(UV.x + cx * 0.5, (cy * 80.0 + UV.y * 512.0) / 480.0);
}

void fragment() {
	// grounding (build 143, Jesse's graphics brief): shade gathers toward the feet, the way the
	// ground and the people either side block the light, so nobody looks pasted onto the concrete
	ALBEDO = texture(pal, UV).rgb * mix(0.42, 1.0, smoothstep(0.0, 0.95, foot));
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
"""

static var _meshes := []
static var _far_meshes := []
static var _bones: ImageTexture
static var _pal: Texture2D


static func _load() -> void:
	if not _meshes.is_empty():
		return
	for c in CHARS:
		for far in [false, true]:
			var m: ArrayMesh = load("res://assets/crowd/%s%s.res" % [c, "_far" if far else ""])
			# room for raised arms when cheering
			m.custom_aabb = AABB(Vector3(-0.9, -0.05, -0.9), Vector3(1.8, 2.5, 1.8))
			(_far_meshes if far else _meshes).append(m)
	var f := FileAccess.open("res://data/fx/crowd_bones.bin", FileAccess.READ)
	var w := f.get_32()
	var h := f.get_32()
	var size := f.get_32()
	var raw := f.get_buffer(f.get_length() - 12).decompress(size, FileAccess.COMPRESSION_ZSTD)
	_bones = ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBAH, raw))
	_pal = load("res://assets/crowd/palettes.png")


static func material(far: float) -> ShaderMaterial:
	_load()
	var sh := Shader.new()
	sh.code = Toon.code(SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("bones", _bones)
	m.set_shader_parameter("pal", _pal)
	m.set_shader_parameter("far", far)
	m.set_shader_parameter("fps", FPS)
	return m


## A smooth 0..1 "how busy is this bit of sidewalk" along the lap, so people stand in groups.
static func _busy(s: float, ph: Array) -> float:
	var v := 0.5 + 0.3 * sin(s / 37.0 + ph[0]) + 0.25 * sin(s / 13.0 + ph[1]) + 0.2 * sin(s / 71.0 + ph[2])
	return clampf(v, 0.0, 1.0)


## Line the sidewalks of the circuit `b` (a track_builder) with spectators.
static func populate(b) -> int:
	var track = b.track
	var q: int = clampi(b.quality, 0, 2)
	var far: float = FAR[q]
	var gap: float = SPACING[q]
	var mat := material(far)
	b.crowd_mat = mat
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(track.id) + "crowd")
	var ph := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	# busy spots: the start straight, and the outside of the sharpest bends (where the stands are)
	var hot := PackedByteArray()
	hot.resize(track.n)
	for i in track.n:
		if absf(track.curv[i]) > 1.0 / 30.0:
			for k in range(-25, 26):
				hot[track.idx(i + k)] = 1
	var blocked: Dictionary = b.crowd_blockers()
	var groups := {}  # "side|stretch|type" -> [transforms, customs]
	var total := 0
	for side in [-1.0, 1.0]:
		var verge: PackedFloat32Array = b._room(side, 5.0)
		var s: float = rng.randf_range(0.0, gap) + track.b0 * track.step
		while s < track.b1 * track.step:
			var i: int = track.at_dist(s)
			var here: float = s
			s += gap * rng.randf_range(0.6, 1.4)
			if b._in_tunnel(i):
				continue
			var busy := _busy(here, ph)
			if track.p2p:
				# a route (update 83): crowds at the start, the finish and the checkpoints, and
				# thinner along the open road between them
				busy *= 0.55
				if (here > -160.0 and here < 160.0) or absf(here - track.finish_s) < 140.0:
					busy = 1.0
				elif here > track.finish_s + 140.0:
					busy = 0.0
				else:
					for cp in track.cps:
						if absf(here - int(cp) * track.step) < 60.0:
							busy = maxf(busy, 0.8)
				if hot[i]:
					busy = maxf(busy, 0.7)
				if track.gravel:
					# a rally stage (Dec 13 rework): people gather behind the tape at the jumps, the
					# hairpins and the timing points (stage_dressing.gd), and the forest between is empty
					busy = 1.0 if (here > -120.0 and here < 60.0) else 0.0
					for sp in b.stage_spots:
						if (sp.pos as Vector3).distance_to(track.pts[i]) < 30.0:
							busy = 1.0 if side == sp.side else 0.55
			elif here < 160.0 or here > track.length - 120.0:
				busy = 1.0
			elif hot[i]:
				busy = maxf(busy, 0.9)
			if rng.randf() > busy:
				continue
			var vw: float = verge[i]
			if vw < 1.7 and not track.gravel:
				continue
			var r: Vector3 = track.right[i] * side
			var fwd: Vector3 = track.fwd[i]
			var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			# one, sometimes two deep where the sidewalk allows
			var rows := 2 if (vw > 3.2 and busy > 0.75) else 1
			if track.gravel:
				rows = 3 if busy > 0.75 else 1
			for row in rows:
				var off := w + 0.9 + row * 1.0 + rng.randf_range(0.0, 0.45)
				if track.gravel:
					off = w + 4.3 + row * 1.2 + rng.randf_range(0.0, 0.6)
				elif off > w + vw - 0.4:
					break
				var pos: Vector3 = track.pts[i] + r * off + fwd * rng.randf_range(-0.6, 0.6)
				pos.y = track.pts[i].y + 0.12
				if track.gravel:
					# on the bank behind the tape, standing on the hillside itself
					pos.y = b.ground_h(pos) + 0.05
					if pos.y < track.pts[i].y - 2.5 or pos.y > track.pts[i].y + 7.0 or b.is_water(pos) or not b._strip_clear(pos, i):
						continue
				elif not _behind_wall(track, pos, i) or _near(blocked, pos, 1.1) or b.is_water(pos) or not b._strip_clear(pos, i):
					continue
				# facing the road, turned a little this way or that
				var face: Vector3 = (-r).rotated(Vector3.UP, rng.randf_range(-0.45, 0.45))
				var z := Vector3(face.x, 0, face.z).normalized()
				var x := Vector3.UP.cross(z).normalized()
				var sc := rng.randf_range(0.93, 1.05)
				var xf := Transform3D(Basis(x, Vector3.UP, z).scaled(Vector3(sc, sc, sc)), pos)
				var roll := rng.randf()
				var mv: Vector2 = IDLE
				if roll < 0.2 + busy * 0.15:
					mv = CHEER
				elif roll < 0.5 + busy * 0.1:
					mv = CLAP
				var custom := Color(mv.x, mv.y, rng.randf_range(0.0, mv.y), rng.randi_range(0, PALETTES - 1) + rng.randf() * 0.99)
				var stretch := int(here / STRETCH)
				# each stretch draws a handful of the 24 people, a different handful each time
				var types := []
				var srng := RandomNumberGenerator.new()
				srng.seed = hash("%d|%d|%s" % [stretch, int(side), track.id])
				for k in TYPES_PER_STRETCH:
					types.append(srng.randi_range(0, CHARS.size() - 1))
				var t: int = types[rng.randi_range(0, types.size() - 1)]
				var key := "%d|%d|%d" % [int(side), stretch, t]
				if not groups.has(key):
					groups[key] = [[], []]
				groups[key][0].append(xf)
				if b.keep_groups:
					b.kept_crowd.append(pos)
				b.crowd_spots.append(pos)
				groups[key][1].append(custom)
				total += 1
	for key in groups:
		var g: Array = groups[key]
		var t := int(String(key).get_slice("|", 2))
		# instances relative to the group's middle, so the view distance is measured from there
		var centre := Vector3()
		for x in g[0]:
			centre += (x as Transform3D).origin
		centre /= g[0].size()
		for lod in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = _far_meshes[t] if lod == 1 else _meshes[t]
			mm.instance_count = g[0].size()
			for k in g[0].size():
				mm.set_instance_transform(k, (g[0][k] as Transform3D).translated(-centre))
				mm.set_instance_custom_data(k, g[1][k])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = centre
			mmi.material_override = mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			if lod == 0:
				mmi.visibility_range_end = NEAR[q]
			else:
				mmi.visibility_range_begin = NEAR[q]
				mmi.visibility_range_end = far + STRETCH * 0.6
			mmi.name = "Crowd%d" % b.get_child_count()
			b.add_child(mmi)
	return total


## True when pos stands at least 0.7 m behind the barrier of the stretch it is nearest to (on the
## inside of a tight bend the next few samples come closer than the one it was placed from).
static func _behind_wall(track, pos: Vector3, i: int) -> bool:
	var best := 1e9
	var j := i
	for k in range(-14, 15):
		var q: int = track.idx(i + k)
		var d := Vector2(track.pts[q].x - pos.x, track.pts[q].z - pos.z).length_squared()
		if d < best:
			best = d
			j = q
	var lat: float = (pos - track.pts[j]).dot(track.right[j])
	var w: float = track.wall_r[j] if lat > 0.0 else track.wall_l[j]
	return absf(lat) >= w + 0.7


static func _near(blocked: Dictionary, p: Vector3, r: float) -> bool:
	var cx := floori(p.x / 4.0)
	var cz := floori(p.z / 4.0)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for q in blocked.get(Vector2i(cx + dx, cz + dz), []):
				if Vector2(q.x - p.x, q.z - p.z).length() < r:
					return true
	return false
