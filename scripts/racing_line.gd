extends Node3D
## Driving line drawn on the road: chevrons along the racing line, green where the car can keep
## its speed, turning yellow then red where it needs to brake for what is coming. The colour is
## worked out per pixel from the player's current speed, the distance to each point and the
## speed the car can carry there, so the braking zone moves with how fast you arrive.

const AI = preload("res://scripts/ai_driver.gd")
const CHUNK := 120
const WIDTH := 1.25
const LIFT := 0.06

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float player_s = 0.0;
uniform float player_v = 0.0;
uniform float track_len = 1000.0;
uniform float grip = 8.0;        // braking the car can do, m/s^2 (at low speed)
uniform float aero = 0.0;        // extra braking per (m/s)^2 from downforce
uniform float only_braking = 0.0;
uniform float ahead = 190.0;
uniform float night = 0.0;
varying float vs;
varying float vt;
void vertex() {
	vs = UV.y;
	vt = UV2.x;
}
void fragment() {
	float d = mod(vs - player_s + track_len, track_len);
	if (d > track_len - 10.0) { d -= track_len; }
	float fade = smoothstep(-1.0, 4.0, d) * (1.0 - smoothstep(ahead * 0.55, ahead, d));
	float v = player_v;
	float cap = grip + aero * v * v;
	// share of the car's braking needed to be down to this point's speed on arrival
	float need = max(v * v - vt * vt, 0.0) / (2.0 * max(d, 2.0) * cap);
	float warn = smoothstep(0.28, 0.5, need);
	float stop = smoothstep(0.62, 0.82, need);
	vec3 c = mix(vec3(0.16, 0.86, 0.42), vec3(1.0, 0.76, 0.12), warn);
	c = mix(c, vec3(1.0, 0.18, 0.12), stop);
	fade *= mix(1.0, warn, only_braking);
	// chevrons pointing up the road
	float x = abs(UV.x * 2.0 - 1.0);
	float p = fract(vs / 2.4 + x * 0.24);
	float chev = smoothstep(0.0, 0.06, p) * (1.0 - smoothstep(0.42, 0.5, p));
	float edge = 1.0 - smoothstep(0.82, 1.0, x);
	ALBEDO = c * mix(1.0, 0.75, night);
	ALPHA = fade * edge * mix(0.32, 0.92, chev);
}
"""

var mat: ShaderMaterial
var track
var profile := PackedFloat32Array()


func build(t, car, mode: String, night: bool) -> void:
	track = t
	var ai = AI.new()
	ai.car = car
	ai.track = t
	# the speeds the line asks for, and so where it turns yellow and red, leave the player a little
	# margin under what the car can just hold (update 59, Jesse kept running wide following it)
	ai.skill = 0.6
	ai.build_profile()
	profile = ai.profile
	mat = ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SHADER
	var sp: Dictionary = car.spec
	mat.set_shader_parameter("track_len", t.length)
	mat.set_shader_parameter("grip", sp.tire_mu * AI.Perf.ARCADE_GRIP * 9.81 * 0.9)
	mat.set_shader_parameter("aero", sp.tire_mu * AI.Perf.ARCADE_GRIP * 0.5 * 1.225 * sp.cl_a / sp.mass * 0.9)
	mat.set_shader_parameter("only_braking", 1.0 if mode == "braking" else 0.0)
	mat.set_shader_parameter("night", 1.0 if night else 0.0)
	var n: int = t.b1
	var c0: int = t.b0
	while c0 < n:
		var c1 := mini(c0 + CHUNK, n)
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var nrm := PackedVector3Array()
		var idx := PackedInt32Array()
		for k in c1 - c0 + 1:
			var i: int = t.idx(c0 + k)
			var f: Vector3 = t.fwd[i]
			var r: Vector3 = t.right[i]
			var up := r.cross(f).normalized()
			var p: Vector3 = t.line_point(i) + up * LIFT
			var s = float(c0 + k) * t.step
			verts.append(p - r * WIDTH * 0.5)
			verts.append(p + r * WIDTH * 0.5)
			nrm.append(up)
			nrm.append(up)
			uvs.append(Vector2(0.0, s))
			uvs.append(Vector2(1.0, s))
			var vt: float = profile[i]
			uv2s.append(Vector2(vt, 0.0))
			uv2s.append(Vector2(vt, 0.0))
			if k > 0:
				var a := (k - 1) * 2
				idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = nrm
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
		arr[Mesh.ARRAY_INDEX] = idx
		var am := ArrayMesh.new()
		# no vertex compression: distances along the lap need full float precision
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, 0)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		c0 = c1


func update(s: float, v: float) -> void:
	if mat:
		mat.set_shader_parameter("player_s", s)
		mat.set_shader_parameter("player_v", maxf(v, 0.0))
