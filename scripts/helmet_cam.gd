extends CanvasLayer
## The helmet cam (update 114, Jesse: like a helmet cam, the helmet's edge round the corners of the
## screen and the cabin softly blurred, to keep the eyes on the road).
## This layer sits over the 3D view, under the HUD. First the cabin (update 121): the cockpit's
## meshes are drawn by a small camera of their own (camera_rig.gd) into a low-res picture, which is
## laid here softened, so only the inside of the car is out of focus and the road, the world
## through the glass and the mirror's picture stay crystal clear. Then the helmet's opening: a
## slim padded edge in the corners and a rubber seal. Nothing here reads the screen.

const HELMET := """
shader_type canvas_item;
render_mode unshaded;
uniform float aspect = 2.0;
uniform float night = 0.0;
uniform vec2 shift = vec2(0.0);     // the helmet trails the head a touch

void fragment() {
	vec2 uv = SCREEN_UV;
	// the opening: a rounded oblong a little bigger than the screen, so the helmet shows in the
	// corners and the edges stay clear (update 121: lighter, Jesse found 114's heavy)
	vec2 c = (uv - 0.5 - shift) * 2.0;
	c.x *= aspect;
	vec2 r = vec2(aspect * 1.1, 1.22);
	float f = pow(abs(c.x / r.x), 3.0) + pow(abs(c.y / r.y), 3.0);
	float inside = smoothstep(0.985, 1.0, f);   // 1 on the helmet itself
	float seal = smoothstep(0.955, 0.985, f) * (1.0 - smoothstep(1.0, 1.03, f));
	float depth = clamp((f - 1.0) * 2.0, 0.0, 1.0);
	float dim = mix(1.0, 0.5, night);
	vec3 liner = mix(vec3(0.12, 0.12, 0.13), vec3(0.04, 0.04, 0.045), depth);
	float a = atan(c.y, c.x);
	float stitch = (1.0 - smoothstep(0.0, 0.008, abs(f - 1.12))) * step(0.5, fract(a * 45.0));
	liner += vec3(0.05) * stitch;
	vec3 rubber = vec3(0.18, 0.18, 0.19);
	vec3 col = mix(rubber, liner, inside) * dim;
	// a faint shade on the scene just inside the opening
	float shade = smoothstep(0.8, 0.985, f) * 0.28;
	float alpha = max(max(inside, seal * 0.9), shade);
	vec3 outc = mix(vec3(0.0), col, max(inside, seal * 0.9) / max(alpha, 0.001));
	COLOR = vec4(outc, alpha);
}
"""

const CABIN := """
shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
uniform sampler2D cabin : filter_linear, repeat_disable;
uniform vec2 px = vec2(0.002);      // one texel of the cabin picture
uniform float spread = 2.0;

void fragment() {
	// the cabin picture has a see-through background, so its filtered colour comes premultiplied:
	// blend it as such, with no dark fringe where the cabin meets the glass
	// five bilinear taps: the middle and four diagonals, a soft spread of about four texels
	vec2 o = px * spread;
	vec4 c = texture(cabin, UV) * 0.2;
	c += (texture(cabin, UV + vec2(o.x, o.y)) + texture(cabin, UV + vec2(-o.x, o.y))
		+ texture(cabin, UV + vec2(o.x, -o.y)) + texture(cabin, UV - o)) * 0.2;
	// (the mirror's cut-out can leave the colour below zero or above its alpha: keep it a proper
	// premultiplied colour)
	c.a = clamp(c.a, 0.0, 1.0);
	c.rgb = clamp(c.rgb, vec3(0.0), vec3(c.a));
	COLOR = c;
}
"""

var rect: ColorRect
var mat: ShaderMaterial
var cabin_rect: ColorRect = null
var cabin_mat: ShaderMaterial = null


func _init() -> void:
	layer = 0
	mat = ShaderMaterial.new()
	mat.shader = _shader(HELMET)
	rect = ColorRect.new()
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)


static func _shader(code: String) -> Shader:
	var sh := Shader.new()
	sh.code = code
	return sh


## Lay the cabin camera's picture under the helmet, softened.
func set_cabin(tex: Texture2D, spread: float) -> void:
	if cabin_rect == null:
		cabin_mat = ShaderMaterial.new()
		cabin_mat.shader = _shader(CABIN)
		cabin_rect = ColorRect.new()
		cabin_rect.material = cabin_mat
		cabin_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cabin_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(cabin_rect)
		move_child(cabin_rect, 0)
	cabin_mat.set_shader_parameter("cabin", tex)
	cabin_mat.set_shader_parameter("spread", spread)


func cabin_size(size: Vector2i) -> void:
	if cabin_mat:
		cabin_mat.set_shader_parameter("px", Vector2(1.0 / maxf(size.x, 1.0), 1.0 / maxf(size.y, 1.0)))


func place(cam: Camera3D, night: bool, shift: Vector2) -> void:
	var vs := cam.get_viewport().get_visible_rect().size
	mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	mat.set_shader_parameter("night", 1.0 if night else 0.0)
	mat.set_shader_parameter("shift", shift)
