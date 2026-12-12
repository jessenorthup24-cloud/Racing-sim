extends RefCounted
## Neon underglow and the nitrous flame colours (build 82, Jesse's asks). Both are free looks set
## on the Paint page. The underglow is a decal that throws a soft pool of coloured light on the
## road under the car, with no real light; the flames live in nos_fx.gd.

const GLOW := [["", "Off"], ["00e5ff", "Cyan"], ["2f6bff", "Electric blue"], ["8a3dff", "Purple"], ["ff2bd6", "Pink"],
	["ff2338", "Red"], ["ff7a00", "Orange"], ["ffe600", "Yellow"], ["2bff6a", "Green"], ["ffffff", "White"]]
const FLAME := [["3d7bff", "Blue"], ["9b4dff", "Purple"], ["ff3dc8", "Pink"], ["ff3a1f", "Red"], ["ff9a1f", "Orange"],
	["3dff7a", "Green"], ["2de2ff", "Cyan"], ["f2f4ff", "White"]]
const FLAME_DEFAULT := "3d7bff"
const NODE := "Underglow"
const CAR_LAYER := 4   # render layer 3: a glowing car's meshes, kept out of its own glow

static var _tex := {}   # colour hex -> its pool texture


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


## The pool of light on the road: bright under the middle of the car, fading softly out past
## its edges. The colour is baked in: the mobile renderer doesn't tint a decal's light by its modulate.
static func _pool_texture(hx: String) -> Texture2D:
	if not _tex.has(hx):
		var col := Color(hx)
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var u := absf((x + 0.5) / n * 2.0 - 1.0)
				var v := absf((y + 0.5) / n * 2.0 - 1.0)
				# a rounded rectangle core with a long soft falloff, no hard rim
				var d := Vector2(maxf(u - 0.35, 0.0) / 0.65, maxf(v - 0.5, 0.0) / 0.5).length()
				var a := clampf(1.0 - d, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
				a *= a
				img.set_pixel(x, y, Color(col.r * a, col.g * a, col.b * a, 1.0))
		img.generate_mipmaps()
		_tex[hx] = ImageTexture.create_from_image(img)
	return _tex[hx]


## Put the underglow under a car model (or take it off with hx ""). `dims` is the car's spec.dims.
## Fix (Jesse, Dec 12): it was a flat sheet fixed to the body, so it dipped through the road when
## the car pitched and rolled and showed as a hard shape. Now it's a decal that projects the light
## onto whatever is under the car (road, curbs, the showroom floor) as a soft pool. Still no real
## light, so it costs next to nothing.
static func apply(model: Node3D, dims: Dictionary, hx: String) -> void:
	if model == null:
		return
	var old := model.get_node_or_null(NODE)
	if old != null and not (old is Decal):
		old.free()
		old = null
	if hx == "" or not valid_glow(hx):
		if old:
			old.queue_free()
		return
	var dc: Decal = old
	if dc == null:
		dc = Decal.new()
		dc.name = NODE
		var w: float = float(dims.get("width", 1.9))
		var l: float = float(dims.get("length", 4.4))
		# reaches from a little above the road to well below it, so it lands on the road over
		# crests and dips and when the body leans; fades out before it climbs onto the bodywork
		dc.size = Vector3(w * 2.1, 1.1, l * 1.45)
		dc.position = Vector3(0.0, 0.05, -(float(dims.get("front", 2.2)) + float(dims.get("rear", -2.2))) * 0.5)
		dc.upper_fade = 0.9
		dc.lower_fade = 0.5
		dc.cull_mask = 1 | 2   # the road (and the showroom floor), not the cars' own paint layer
		dc.distance_fade_enabled = true
		dc.distance_fade_begin = 70.0
		dc.distance_fade_length = 25.0
		model.add_child(dc)
	# the car itself moves to its own render layer so the light lands on the road, not the paint.
	# In a race the wheels hang off the car body, not the model (Jesse, Dec 12: the glow lit the
	# tyres), so the whole car is moved.
	var root: Node = model.get_parent() if model.get_parent() is PhysicsBody3D else model
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		g.layers = (g.layers & ~1) | CAR_LAYER
	dc.texture_emission = _pool_texture(hx)
	dc.emission_energy = 0.75 if hx != "ffffff" else 0.45
