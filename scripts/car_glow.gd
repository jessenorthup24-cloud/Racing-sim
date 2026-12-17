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
## Build 156 (Jesse: "Issue with how neons display on the ground"): a rounded oval with a long soft falloff
## that eases to zero at the decal's edge, so no part of the pool reads as a box.
static func _pool_texture(hx: String) -> Texture2D:
	if not _tex.has(hx):
		var col := Color(hx)
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var u := (x + 0.5) / n * 2.0 - 1.0
				var v := (y + 0.5) / n * 2.0 - 1.0
				# a rounded oval, full under the body and easing out to nothing at the edge
				var r := pow(pow(absf(u), 2.4) + pow(absf(v), 2.4), 1.0 / 2.4)
				var a := 1.0 - smoothstep(0.3, 1.0, r)
				a = a * (0.6 + 0.4 * a)
				img.set_pixel(x, y, Color(col.r * a, col.g * a, col.b * a, 1.0))
		img.generate_mipmaps()
		_tex[hx] = ImageTexture.create_from_image(img)
	return _tex[hx]


## The car body's footprint in the model's own frame: [centre, size] from its meshes, so the pool
## sits under the body even where a model's origin or spec dims are off (build 156).
static func _footprint(model: Node3D, dims: Dictionary) -> Array:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.mesh == null or not g.visible:
			continue
		var nm := str(g.name).to_lower()
		if "wheel" in nm or "tyre" in nm or "tire" in nm or "rim" in nm:
			continue
		var xf := Transform3D.IDENTITY
		var nd: Node = g
		while nd != null and nd != model:
			if nd is Node3D:
				xf = (nd as Node3D).transform * xf
			nd = nd.get_parent()
		if nd != model:
			continue
		var b := xf * g.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var w: float = float(dims.get("width", 1.9))
	var l: float = float(dims.get("length", 4.4))
	if first or box.size.x < 0.8 or box.size.z < 1.5:
		return [Vector3(0, 0, -(float(dims.get("front", 2.2)) + float(dims.get("rear", -2.2))) * 0.5), Vector3(w, 1.3, l)]
	return [box.get_center(), Vector3(minf(box.size.x, w * 1.2), box.size.y, minf(box.size.z, l * 1.2))]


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
		var fp := _footprint(model, dims)
		var w: float = fp[1].x
		var l: float = fp[1].z
		# centred under the body (build 156); a little wider and longer than it so the light
		# spills out past the sills, and reaching from just above the road to below it, so it
		# lands on the road over crests and dips and when the body leans
		dc.size = Vector3(w + 1.9, 1.0, l + 1.6)
		dc.position = Vector3(fp[0].x, 0.05, fp[0].z)
		dc.upper_fade = 0.6
		dc.lower_fade = 0.6
		dc.normal_fade = 0.55   # only on ground facing up: not up the kerb faces, walls or barriers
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
	dc.emission_energy = 1.0 if hx != "ffffff" else 0.6
