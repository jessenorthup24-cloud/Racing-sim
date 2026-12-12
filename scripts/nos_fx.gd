extends Node3D
## Nitrous flames out of the back of a car (build 82). Two additive cones with a white-hot root in
## the chosen colour, flickering in length while the bottle burns. Built on first use, idle (no
## processing, hidden) the rest of the time, so cars that never fire cost nothing.

static var _shader: Shader = null

var _cones: Array = []
var _mat: ShaderMaterial
var _on := false
var _k := 0.0      # 0..1, eases in and out
var _len := 0.95
var _hold := 0.0   # showroom preview: seconds left


static func _flame_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col : source_color = vec4(0.24, 0.48, 1.0, 1.0);
uniform float k = 1.0;
void fragment() {
	// UV.y runs from the tip (0) to the root at the exhaust (1)
	float t = UV.y;
	float wob = 0.85 + 0.15 * sin(TIME * 47.0 + UV.x * 18.0);
	float a = pow(t, 1.6) * k * wob;
	vec3 c = mix(col.rgb, vec3(1.0), smoothstep(0.72, 1.0, t) * 0.75);
	ALBEDO = c * a * 1.7;
}
"""
	return _shader


## Flames for a car of these dims (car spec dims), sized for its body type.
func build(dims: Dictionary, tall: bool) -> void:
	var w: float = float(dims.get("width", 1.9))
	var rear: float = float(dims.get("rear", -2.2))
	_mat = ShaderMaterial.new()
	_mat.shader = _flame_shader()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.1
	cm.height = 1.0
	cm.radial_segments = 10
	cm.rings = 1
	cm.cap_bottom = false
	cm.cap_top = false
	for sx in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# the cylinder's axis is y: turned to point straight back (+z behind the car)
		var piv := Node3D.new()
		piv.position = Vector3(sx * w * 0.19, 0.55 if tall else 0.3, -rear + 0.02)
		piv.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		piv.add_child(mi)
		add_child(piv)
		_cones.append(mi)
	visible = false
	set_process(false)


func set_colour(hx: String) -> void:
	if _mat:
		_mat.set_shader_parameter("col", Color(hx))


func set_on(on: bool) -> void:
	if on == _on:
		return
	_on = on
	if on:
		visible = true
		set_process(true)


## A short burst for the showroom when a colour is picked.
func preview(secs := 1.4) -> void:
	_hold = secs
	set_on(true)


func _process(delta: float) -> void:
	if _hold > 0.0:
		_hold -= delta
		if _hold <= 0.0:
			_on = false
	_k = move_toward(_k, 1.0 if _on else 0.0, delta * (6.0 if _on else 4.0))
	if _k <= 0.0 and not _on:
		visible = false
		set_process(false)
		return
	_mat.set_shader_parameter("k", _k)
	for mi in _cones:
		var l := _len * _k * randf_range(0.78, 1.15)
		var piv: Node3D = mi.get_parent()
		# cylinder centred on its pivot: push it back half its length so the root sits at the pipe
		mi.position = Vector3(0.0, l * 0.5, 0.0)
		mi.scale = Vector3(randf_range(0.9, 1.1), l, randf_range(0.9, 1.1))
		piv.visible = true
