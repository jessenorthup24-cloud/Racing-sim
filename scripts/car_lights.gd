extends MeshInstance3D
## A car's working lamps: headlights, tail lights that flare under braking, and reversing lights.
## The lamp faces were found offline (tools/gen_lights.gd -> data/lights/<car id>.bin); this lays
## a glowing skin over them on the model, so it rolls and pitches with the body.

const HEAD := 0
const TAIL := 1
const REV := 2

var mats: Array = [null, null, null]
var has_lamp := [false, false, false]
var tail_pts := []  # centres of the left and right tail lamps, in this node's space (light trails)
var head_pts := []  # centres of the left and right headlamps, in this node's space (beams)
var night := false
var _brake := -1.0
var _rev := -1.0
var _flare_ms := -100000   # when the brake last went on hard: the lamps spike, then settle (build 143)
var flares: MeshInstance3D = null   # lamp glints after dark (build 144)

## Lamp glints (build 144, "another graphics polish pass"): after dark each head and tail lamp
## gets a camera-facing sparkle, a hot core, a soft halo and a thin horizontal streak, the way a
## lamp looks through a lens. They show only when the lamp faces the camera, so headlights flare
## at you in the mirror view and tail lights flare ahead, and the tail glints swell with the brake.
## All of a car's glints are one small mesh drawn in one call with one shared material; the quads
## turn to the camera in the vertex shader.
const FLARE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;
instance uniform float brake = 0.0;
uniform float strength = 1.0;
varying vec3 col;
varying float face;
varying float kind;
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 to_cam = normalize(-c);
	face = clamp(dot(n, to_cam), 0.0, 1.0);
	kind = UV2.y;
	float sz = UV2.x * (0.7 + length(c) * 0.012);
	c += to_cam * 0.3;
	c.x += UV.x * sz * 3.2;
	c.y += UV.y * sz;
	VERTEX = c;
	col = COLOR.rgb;
}
void fragment() {
	vec2 p = vec2(UV.x * 3.2, UV.y);
	float r2 = dot(p, p);
	float core = exp(-r2 * 16.0);
	float halo = exp(-r2 * 2.6) * 0.28;
	float streak = exp(-abs(p.y) * 18.0) * exp(-abs(p.x) * 1.1) * 0.45;
	float k = mix(1.0, 0.5 + brake * 1.5, kind);
	ALBEDO = col * (core * 1.6 + halo + streak) * pow(face, 1.6) * k * strength;
}
"""
static var _flare_mat: ShaderMaterial


## The lamps for car `id`, or null when the car has no lamp data.
static func make(id: String):
	var path := "res://data/lights/%s.bin" % id
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var node = load("res://scripts/car_lights.gd").new()
	var am := ArrayMesh.new()
	var cols := [Color(1.0, 0.97, 0.88), Color(1.0, 0.06, 0.04), Color(0.95, 0.97, 1.0)]
	for k in 3:
		var nv := f.get_32()
		if nv == 0:
			continue
		var fl := f.get_buffer(nv * 12).to_float32_array()
		var v := PackedVector3Array()
		v.resize(nv)
		for i in nv:
			v[i] = Vector3(fl[i * 3], fl[i * 3 + 1], fl[i * 3 + 2])
		if k == TAIL or k == HEAD:
			var sums := [Vector3.ZERO, Vector3.ZERO]
			var cnt := [0, 0]
			for p in v:
				var sd := 0 if p.x < 0.0 else 1
				sums[sd] += p
				cnt[sd] += 1
			for sd in 2:
				if cnt[sd] > 0:
					(node.tail_pts if k == TAIL else node.head_pts).append(sums[sd] / cnt[sd])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.25
		m.albedo_color = cols[k] * 0.6
		m.emission_enabled = true
		m.emission = cols[k]
		m.emission_energy_multiplier = 0.0
		am.surface_set_material(am.get_surface_count() - 1, m)
		node.mats[k] = m
		node.has_lamp[k] = true
	f.close()
	if am.get_surface_count() == 0:
		node.free()
		return null
	node.mesh = am
	node.name = "Lamps"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_night(false)
	node.update(0.0, false)
	return node


## The headlamp centres in the space of `top` (an ancestor of this node, such as the car).
func head_points(top: Node) -> Array:
	var t := Transform3D()
	var p: Node = self
	while p != null and p != top:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	var out := []
	for h in head_pts:
		out.append(t * h)
	return out


## The glint mesh for a car, in this node's space; `fwd` is the car's nose direction here.
func _make_flares(fwd: Vector3) -> void:
	if _flare_mat == null:
		var sh := Shader.new()
		sh.code = FLARE_SHADER
		_flare_mat = ShaderMaterial.new()
		_flare_mat.shader = sh
		_flare_mat.render_priority = 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	for pair in [[head_pts, fwd, Color(1.0, 0.93, 0.8), 0.32, 0.0], [tail_pts, -fwd, Color(1.0, 0.12, 0.06), 0.24, 1.0]]:
		for pt in pair[0]:
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				st.set_normal(pair[1])
				st.set_color(pair[2])
				st.set_uv(corner)
				st.set_uv2(Vector2(pair[3], pair[4]))
				st.add_vertex(pt)
			for i in [0, 1, 2, 0, 2, 3]:
				st.add_index(n + i)
			n += 4
	if n == 0:
		return
	flares = MeshInstance3D.new()
	flares.name = "LampFlares"
	flares.mesh = st.commit()
	flares.material_override = _flare_mat
	flares.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flares.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# the quads open out in the shader: keep them from being culled by their flat bounds
	flares.extra_cull_margin = 2.0
	add_child(flares)


func set_night(on: bool) -> void:
	night = on
	if on and flares == null and (head_pts.size() + tail_pts.size()) > 0:
		# the car's nose in this node's space: the parent chain up to the car body
		var t := Transform3D()
		var p: Node = self
		while p != null and not (p is RigidBody3D):
			if p is Node3D:
				t = (p as Node3D).transform * t
			p = p.get_parent()
		_make_flares((t.basis.inverse() * Vector3(0, 0, -1)).normalized())
	if flares:
		flares.visible = on
	_brake = -1.0
	_rev = -1.0
	if mats[HEAD]:
		_apply(HEAD, 1.0, 3.2 if on else 1.4)


## brake: 0..1 pedal, reversing: whether the car is going backwards in reverse gear.
func brake_level() -> float:
	return maxf(_brake, 0.0)


func update(brake: float, reversing: bool) -> void:
	var b := clampf(brake, 0.0, 1.0)
	var now := Time.get_ticks_msec()
	# the brake-light flare (build 143, Jesse's graphics brief): stabbing the brake spikes the
	# lamps well past their held brightness for a moment, so the glow flashes before it settles
	if b > 0.35 and _brake <= 0.35:
		_flare_ms = now
	var flare := exp(-float(now - _flare_ms) / 180.0) if b > 0.2 else 0.0
	if mats[TAIL] and (absf(b - _brake) > 0.02 or flare > 0.02):
		_brake = b
		var run := 1.4 if night else 0.7
		_apply(TAIL, 0.75 + b * 0.25, run + b * (5.0 if night else 4.0) + flare * (6.0 if night else 5.0))
		if flares:
			flares.set_instance_shader_parameter("brake", b + flare)
	var r := 1.0 if reversing else 0.0
	if mats[REV] and r != _rev:
		_rev = r
		_apply(REV, 0.45 + r * 0.55, r * (3.5 if night else 2.5))


func _apply(k: int, bright: float, energy: float) -> void:
	var m: StandardMaterial3D = mats[k]
	var base: Color = m.emission
	m.albedo_color = Color(base.r * bright, base.g * bright, base.b * bright)
	m.emission_energy_multiplier = energy
