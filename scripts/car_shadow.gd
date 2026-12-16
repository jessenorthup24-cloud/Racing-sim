extends RefCounted
## Contact shadow (build 143, Jesse's graphics brief: "cars currently look like they are hovering").
## A soft dark patch on the ground under every car, drawn as one flat quad that multiplies what is
## under it: no shadow map, no light, one draw per car, and every car shares the same mesh and the
## same material so they batch. It sits at the height the wheels touch the ground (worked out from
## the suspension each frame) and fades out while the car is in the air, so a jump lifts the car
## off its shadow. It goes under the underglow pool and the sun's own shadow, and deepens both.

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
instance uniform float fade = 1.0;
uniform float strength = 0.68;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	// a rounded rectangle, darkest under the middle of the car, soft past the body's edge
	vec2 q = abs(p) - vec2(0.5, 0.66);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float a = 1.0 - smoothstep(-0.3, 0.38, d);
	a = a * a * (3.0 - 2.0 * a);
	ALBEDO = vec3(1.0 - strength * a * fade);
}
"""

static var _mat: ShaderMaterial
static var _meshes := {}   # rounded size -> PlaneMesh, shared by cars of the same footprint


static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.render_priority = -10   # under the underglow pool, skid marks and smoke
	return _mat


## A shadow for a car `width` by `length` metres (the body), lying flat.
static func make(width: float, length: float) -> MeshInstance3D:
	var size := Vector2(snappedf(width * 1.32, 0.1), snappedf(length * 1.14, 0.1))
	var mesh: PlaneMesh = _meshes.get(size)
	if mesh == null:
		mesh = PlaneMesh.new()
		mesh.size = size
		mesh.material = material()
		_meshes[size] = mesh
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadow"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mi


# ------------------------------------------------------------------ headlight pools
## The headlights' pool on the road after dark (build 143): a warm cone painted ahead of the car,
## added to what is under it. A real spot light per car is far too dear on a phone (each one is
## another light for every surface it touches); this is one quad per car, shared mesh and
## material, no light at all. The player's car keeps its real spot light on High, for the walls.

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.9, 0.74, 1.0);
uniform float strength = 0.2;
void fragment() {
	// UV.y 0 at the bumper .. 1 far ahead; UV.x across
	float along = 1.0 - UV.y;
	float half_w = mix(0.14, 0.5, along);
	float across = abs(UV.x - 0.5) / half_w;
	float side = 1.0 - smoothstep(0.55, 1.0, across);
	float fall = smoothstep(0.02, 0.18, along) * (1.0 - smoothstep(0.3, 1.0, along));
	// two lamps: a little brighter down each side of the middle near the car
	float lamps = 1.0 + 0.35 * (1.0 - smoothstep(0.0, 0.3, along)) * smoothstep(0.0, 0.35, across);
	ALBEDO = col.rgb * strength * side * fall * lamps;
}
"""

static var _beam_mat: ShaderMaterial
static var _beam_mesh: PlaneMesh
static var beam_strength := 0.2   # (build 144) set by the race: half at dusk, when the sky still lights the road


static func set_beam_strength(k: float) -> void:
	beam_strength = k
	if _beam_mat:
		_beam_mat.set_shader_parameter("strength", k)


static func beam(width: float) -> MeshInstance3D:
	if _beam_mat == null:
		var sh := Shader.new()
		sh.code = BEAM_SHADER
		_beam_mat = ShaderMaterial.new()
		_beam_mat.shader = sh
		_beam_mat.set_shader_parameter("strength", beam_strength)
		_beam_mat.render_priority = -8
		_beam_mesh = PlaneMesh.new()
		_beam_mesh.size = Vector2(5.2, 16.0)
		_beam_mesh.material = _beam_mat
	var mi := MeshInstance3D.new()
	mi.name = "HeadlightPool"
	mi.mesh = _beam_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.scale = Vector3(clampf(width / 1.85, 0.85, 1.25), 1.0, 1.0)
	return mi
