extends CanvasLayer
## The helmet cam (update 110, Jesse: like a helmet cam, the helmet's edge round the corners of the
## screen and everything but the windscreen softly blurred, to keep the eyes on the road).
## This layer draws the helmet's opening over the 3D view, under the HUD: a padded liner round the
## corners, a rubber seal along its edge and a little shade inside it. The soft focus on the cabin
## is the camera's own near depth-of-field blur (camera_rig.gd), so nothing here reads the screen.

const CODE := """
shader_type canvas_item;
render_mode unshaded;
uniform float aspect = 2.0;
uniform float night = 0.0;
uniform vec2 shift = vec2(0.0);     // the helmet trails the head a touch

void fragment() {
	vec2 uv = SCREEN_UV;
	// the opening: a rounded oblong about the size of the screen, so the liner fills the corners
	// and thins to a sliver along the edges
	vec2 c = (uv - 0.5 - shift) * 2.0;
	c.x *= aspect;
	vec2 r = vec2(aspect * 1.0, 1.1);
	float f = pow(abs(c.x / r.x), 3.0) + pow(abs(c.y / r.y), 3.0);
	f += smoothstep(0.75, 1.0, -c.y) * 0.08;    // a fuller brow over the top
	float inside = smoothstep(0.97, 1.0, f);    // 1 on the helmet itself
	float seal = smoothstep(0.93, 0.97, f) * (1.0 - smoothstep(1.0, 1.05, f));
	float depth = clamp((f - 1.0) * 1.8, 0.0, 1.0);
	float dim = mix(1.0, 0.5, night);
	// the liner: dark padding, lit a little near the opening and toward the top
	vec3 liner = mix(vec3(0.11, 0.11, 0.12), vec3(0.03, 0.03, 0.035), depth);
	liner += vec3(0.035) * smoothstep(0.0, 1.0, 0.5 - c.y * 0.5) * (1.0 - depth);
	// quilted padding: a faint stitched seam following the opening
	float a = atan(c.y, c.x);
	float stitch = (1.0 - smoothstep(0.0, 0.01, abs(f - 1.22))) * step(0.5, fract(a * 45.0));
	liner += vec3(0.05) * stitch;
	// the rubber seal round the visor's edge
	vec3 rubber = vec3(0.17, 0.17, 0.18);
	vec3 col = mix(rubber, liner, inside) * dim;
	// shade on the scene just inside the opening
	float shade = smoothstep(0.55, 0.95, f) * 0.5;
	float alpha = max(max(inside, seal), shade);
	vec3 outc = mix(vec3(0.0), col, max(inside, seal) / max(alpha, 0.001));
	COLOR = vec4(outc, alpha);
}
"""

var rect: ColorRect
var mat: ShaderMaterial


func _init() -> void:
	layer = 0
	var sh := Shader.new()
	sh.code = CODE
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect = ColorRect.new()
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)


func place(cam: Camera3D, night: bool, shift: Vector2) -> void:
	var vs := cam.get_viewport().get_visible_rect().size
	mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	mat.set_shader_parameter("night", 1.0 if night else 0.0)
	mat.set_shader_parameter("shift", shift)
