extends RefCounted
## Neon underglow and the nitrous flame colours (build 82, Jesse's asks). Both are free looks set
## on the Paint page. The underglow is one flat quad under the car with an additive soft-edged
## glow, so it costs one draw and no light; the flames live in nos_fx.gd.

const GLOW := [["", "Off"], ["00e5ff", "Cyan"], ["2f6bff", "Electric blue"], ["8a3dff", "Purple"], ["ff2bd6", "Pink"],
	["ff2338", "Red"], ["ff7a00", "Orange"], ["ffe600", "Yellow"], ["2bff6a", "Green"], ["ffffff", "White"]]
const FLAME := [["3d7bff", "Blue"], ["9b4dff", "Purple"], ["ff3dc8", "Pink"], ["ff3a1f", "Red"], ["ff9a1f", "Orange"],
	["3dff7a", "Green"], ["2de2ff", "Cyan"], ["f2f4ff", "White"]]
const FLAME_DEFAULT := "3d7bff"
const NODE := "Underglow"

static var _shader: Shader = null


static func valid_glow(hx: String) -> bool:
	for g in GLOW:
		if g[0] == hx:
			return true
	return false


static func valid_flame(hx: String) -> bool:
	for g in FLAME:
		if g[0] == hx:
			return true
	return false


static func colour_name(list: Array, hx: String) -> String:
	for g in list:
		if g[0] == hx:
			return g[1]
	return ""


static func _glow_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(0.0, 0.9, 1.0, 1.0);
uniform float power = 1.0;
void fragment() {
	// a soft rounded rectangle: full under the car, fading out past its edges
	vec2 p = abs(UV - 0.5) * 2.0;
	vec2 q = max(p - vec2(0.55, 0.74), 0.0) / vec2(0.45, 0.26);
	float a = 1.0 - smoothstep(0.0, 1.0, length(q));
	a *= a;
	ALBEDO = col.rgb * a * power;
}
"""
	return _shader


## Put the underglow under a car model (or take it off with hx ""). `dims` is the car's spec.dims.
static func apply(model: Node3D, dims: Dictionary, hx: String) -> void:
	if model == null:
		return
	var old := model.get_node_or_null(NODE)
	if hx == "" or not valid_glow(hx):
		if old:
			old.queue_free()
		return
	var mi: MeshInstance3D = old
	if mi == null:
		mi = MeshInstance3D.new()
		mi.name = NODE
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := PlaneMesh.new()
		var w: float = float(dims.get("width", 1.9))
		var l: float = float(dims.get("length", 4.4))
		pm.size = Vector2(w * 1.28, l * 1.06)
		mi.mesh = pm
		var m := ShaderMaterial.new()
		m.shader = _glow_shader()
		mi.material_override = m
		# centred under the body (front and rear are measured from the axle line, front positive)
		mi.position = Vector3(0.0, 0.05, -(float(dims.get("front", 2.2)) + float(dims.get("rear", -2.2))) * 0.5)
		model.add_child(mi)
	var mat: ShaderMaterial = mi.material_override
	mat.set_shader_parameter("col", Color(hx))
	mat.set_shader_parameter("power", 0.95 if hx != "ffffff" else 0.6)
