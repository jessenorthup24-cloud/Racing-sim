extends RefCounted
## Stickers on a car (build 13). Each one is a Decal projected onto the body only (its meshes carry
## an extra render layer the decal is limited to, so tyres, the road and other cars stay clean).
## A sticker in the save: {"t": decal id, "side": one of SIDES, "x": -1..1, "y": -1..1,
## "s": width in metres, "r": rotation in degrees}. "both" puts a mirrored pair on the two sides
## (build 16: always): same spot, same tilt as seen from each side, and the left picture is the
## right one's mirror image, so flames and arrows run back on both sides. Words and badges keep
## their picture the right way round so they still read.
## "roof" and "hood" (build 15) find those panels on each model from its shape.

const LAYER := 1 << 10
const MAX := 8
const MAX_NODES := 8      # the mobile renderer draws up to 8 decals on one mesh; "both" uses 2
const SIDES := [["both", "Both sides"], ["left", "Left"], ["right", "Right"], ["roof", "Roof"], ["hood", "Hood"], ["front", "Front"], ["rear", "Rear"]]
const SIZE_MIN := 0.2
const SIZE_MAX := 2.0

static var _list: Array = []
static var _by_id: Dictionary = {}
static var _tex: Dictionary = {}
static var _flip: Dictionary = {}
static var _shape: Dictionary = {}


static func list() -> Array:
	if _list.is_empty():
		var f := FileAccess.open("res://data/decals.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Array:
				_list = d
				for e in _list:
					_by_id[str(e.id)] = e
	return _list


static func has(id: String) -> bool:
	list()
	return _by_id.has(id)


static func aspect(id: String) -> float:
	list()
	return float(_by_id.get(id, {}).get("a", 0.6))


static func texture(id: String) -> Texture2D:
	if not _tex.has(id):
		var p := "res://assets/decals/%s.png" % id
		_tex[id] = load(p) if ResourceLoader.exists(p) else null
	return _tex[id]


## Whether the left one of a pair shows the picture flipped: yes for shapes (flames, stripes,
## icons), no for words and badges, which would read backwards.
static func flips(id: String) -> bool:
	list()
	return not (str(_by_id.get(id, {}).get("g", "icons")) in ["words", "badge", "badges"])


static func default_entry(id: String) -> Dictionary:
	var g := str(_by_id.get(id, {}).get("g", "icons"))
	return {"t": id, "side": "both", "x": 0.0, "y": 0.1 if g != "icons" else 0.0, "s": 1.1 if g == "swoosh" else (0.9 if g == "words" else 0.5), "r": 0.0}


## A save entry made safe: unknown stickers dropped, numbers clamped.
static func clean(arr) -> Array:
	var out := []
	if not (arr is Array):
		return out
	var sides := []
	for s in SIDES:
		sides.append(s[0])
	var nodes := 0
	for e in arr:
		if out.size() >= MAX:
			break
		if not (e is Dictionary) or not has(str(e.get("t", ""))):
			continue
		var side := str(e.get("side", "both"))
		var x := clampf(float(e.get("x", 0.0)), -1.0, 1.0)
		if side == "top":
			# build 13's one top spot: a sticker well forward goes on the hood, the rest on the roof
			side = "hood" if x > 0.35 else "roof"
			x = 0.0
		if not (side in sides):
			side = "both"
		var need := 2 if side == "both" else 1
		if nodes + need > MAX_NODES:
			continue
		nodes += need
		out.append({"t": str(e.t), "side": side,
			"x": x, "y": clampf(float(e.get("y", 0.0)), -1.0, 1.0),
			"s": clampf(float(e.get("s", 0.8)), SIZE_MIN, SIZE_MAX), "r": wrapf(float(e.get("r", 0.0)), -180.0, 180.0)})
	return out


## Put the stickers on a car model (replacing any it has). `model` is the glTF scene root.
static func apply(model: Node3D, decals: Array) -> void:
	if model == null:
		return
	var old := model.get_node_or_null("Decals")
	if old:
		model.remove_child(old)
		old.queue_free()
	if decals.is_empty():
		return
	var box := body_aabb(model)
	if box.size.length() < 0.1:
		return
	# the showroom may have raised or lowered the body for ride height: place stickers on the body
	# as it sits at its normal height, then follow the body
	var lift := 0.0
	for c in model.get_children():
		if c is Node3D and c.has_meta("ride_y"):
			lift = c.position.y - float(c.get_meta("ride_y"))
			break
	box.position.y -= lift
	_tag_layers(model)
	var root := Node3D.new()
	root.name = "Decals"
	model.add_child(root)
	root.position.y = lift
	root.set_meta("box", box)
	root.set_meta("shape", shape(model, box, lift))
	for i in decals.size():
		var e: Dictionary = decals[i]
		var tex := texture(str(e.t))
		if tex == null:
			continue
		var sides: Array = ["left", "right"] if e.side == "both" else [e.side]
		for side in sides:
			var mirrored: bool = side == "left" and e.side == "both" and flips(str(e.t))
			var d := _decal(box, e, side, flipped(str(e.t)) if mirrored else tex, root.get_meta("shape"))
			d.set_meta("ei", i)
			d.set_meta("side", side)
			root.add_child(d)


## Move, resize or turn one sticker that is already on the car (a slider in the garage), without
## rebuilding the rest. Returns false when the car has to be stuck again from scratch.
static func move(model: Node3D, decals: Array, i: int) -> bool:
	var root := model.get_node_or_null("Decals") if model else null
	if root == null or not root.has_meta("box") or i < 0 or i >= decals.size():
		return false
	var e: Dictionary = decals[i]
	var found := 0
	for d in root.get_children():
		if d is Decal and int(d.get_meta("ei", -1)) == i:
			if str(d.get_meta("side")) != e.side and e.side != "both":
				return false
			_place(d, root.get_meta("box"), e, str(d.get_meta("side")), root.get_meta("shape"))
			found += 1
	return found == (2 if e.side == "both" else 1)


## Scrapes on a damaged car (build 18): one scuff decal on each damaged side of the body (front,
## rear, left, right), bigger and stronger the worse that side is. `zones`: side -> {"lvl": 0..1,
## "x": along the side -1..1, "y": up -1..1}. Stickers keep their places first: the mobile renderer
## draws up to MAX_NODES decals on a mesh, so scuffs only take the room that is left.
static var _scuff_tex: Texture2D
static func scuffs(model: Node3D, zones: Dictionary) -> void:
	if model == null:
		return
	var root := model.get_node_or_null("Scuffs")
	if zones.is_empty():
		if root:
			model.remove_child(root)
			root.queue_free()
		return
	if root == null:
		var box := body_aabb(model)
		if box.size.length() < 0.1:
			return
		_tag_layers(model)
		root = Node3D.new()
		root.name = "Scuffs"
		root.set_meta("box", box)
		model.add_child(root)
	if _scuff_tex == null:
		_scuff_tex = load("res://assets/fx/scuff.png")
	var box: AABB = root.get_meta("box")
	var stickers := model.get_node_or_null("Decals")
	var room := MAX_NODES - (stickers.get_child_count() if stickers else 0)
	var order := zones.keys()
	order.sort_custom(func(a, b): return float(zones[a].lvl) > float(zones[b].lvl))
	var keep := order.slice(0, maxi(room, 0))
	for d in root.get_children():
		if not (String(d.name) in keep):
			root.remove_child(d)
			d.queue_free()
	for side in keep:
		var z: Dictionary = zones[side]
		var lvl := clampf(float(z.lvl), 0.0, 1.0)
		var d := root.get_node_or_null(String(side)) as Decal
		if d == null:
			d = Decal.new()
			d.name = String(side)
			d.texture_albedo = _scuff_tex
			d.cull_mask = LAYER
			d.normal_fade = 0.55
			d.upper_fade = 0.0
			d.lower_fade = 0.0
			d.albedo_mix = 1.0
			root.add_child(d)
		var w := 0.7 + 1.6 * lvl
		if side in ["front", "rear"]:
			w = box.size.x * (0.45 + 0.45 * lvl)
		var e := {"t": "", "side": String(side), "x": float(z.get("x", 0.0)), "y": float(z.get("y", 0.0)), "s": w, "r": float(z.get("r", 0.0))}
		_place(d, box, e, String(side), {})
		# the nose and tail slope, so their scuffs take steeper faces too
		d.normal_fade = 0.2 if side in ["front", "rear"] else 0.55
		d.modulate = Color(1, 1, 1, minf(0.3 + 0.7 * lvl * (1.3 if side in ["front", "rear"] else 1.0), 1.0))


## Which side of the body a point (in the model's space) is on, and where along it, for scuffs.
static func scuff_spot(model: Node3D, lp: Vector3) -> Dictionary:
	var root := model.get_node_or_null("Scuffs") if model else null
	var box: AABB = root.get_meta("box") if root else body_aabb(model)
	var c := box.get_center()
	var hs := box.size * 0.5
	if hs.x < 0.05 or hs.z < 0.05:
		return {}
	var rx := (lp.x - c.x) / hs.x
	var rz := (lp.z - c.z) / hs.z
	var up := clampf((lp.y - c.y) / (hs.y * 0.7), -0.8, 0.4)
	if absf(rz) > 0.82 and absf(rz) > absf(rx) * 0.9:
		if rz < 0.0:
			return {"side": "front", "x": clampf((c.x - lp.x) / (hs.x * 0.8), -0.6, 0.6), "y": up}
		return {"side": "rear", "x": clampf((lp.x - c.x) / (hs.x * 0.8), -0.6, 0.6), "y": up}
	return {"side": "right" if rx > 0.0 else "left", "x": clampf((c.z - lp.z) / (hs.z * 0.85), -0.8, 0.8), "y": up}


static func _decal(box: AABB, e: Dictionary, side: String, tex: Texture2D, shp: Dictionary) -> Decal:
	var d := Decal.new()
	d.texture_albedo = tex
	d.cull_mask = LAYER
	d.normal_fade = 0.35
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.albedo_mix = 1.0
	_place(d, box, e, side, shp)
	return d


static func _place(d: Decal, box: AABB, e: Dictionary, side: String, shp: Dictionary) -> void:
	var c := box.get_center()
	var hs := box.size * 0.5
	var w: float = e.s
	var h: float = w * aspect(str(e.t))
	# axes: y is the outward normal (the decal projects along -y), x is the image's right, z its down
	var n := Vector3.ZERO
	var xr := Vector3.ZERO
	var pos := c
	var depth := 0.5
	var along: float = e.x
	var up: float = e.y
	match side:
		"right":
			n = Vector3.RIGHT
			xr = Vector3.FORWARD          # seen from the right, the front of the car is to your right
			pos = Vector3(box.end.x, c.y + up * hs.y * 0.7, c.z - along * hs.z * 0.85)
			depth = box.size.x * 0.55
		"left":
			n = Vector3.LEFT
			xr = Vector3.BACK
			pos = Vector3(box.position.x, c.y + up * hs.y * 0.7, c.z - along * hs.z * 0.85)
			depth = box.size.x * 0.55
		"roof", "hood":
			# the panel's middle and length come from the model's shape; the box reaches from above
			# the car down past the panel, and only faces that look up take the sticker
			var p: Dictionary = shp[side]
			n = Vector3.UP
			xr = Vector3.RIGHT            # reads left to right from behind the car
			pos = Vector3(c.x + up * hs.x * 0.7, box.end.y + 0.05, float(p.z) - along * float(p.len) * 0.5)
			depth = 2.0 * (box.end.y + 0.05 - float(p.y)) + 0.3
		"front":
			n = Vector3.FORWARD
			xr = Vector3.LEFT
			pos = Vector3(c.x - along * hs.x * 0.8, box.position.y + box.size.y * (0.33 + 0.2 * up), box.position.z)
			depth = box.size.z * 0.3
		_:
			n = Vector3.BACK
			xr = Vector3.RIGHT
			pos = Vector3(c.x + along * hs.x * 0.8, box.position.y + box.size.y * (0.4 + 0.25 * up), box.end.z)
			depth = box.size.z * 0.3
	var zd := xr.cross(n)
	var b := Basis(xr, n, zd)
	# the mirror pair keeps the same tilt as seen from each side
	var turn := -float(e.r)
	if side == "left" and e.side == "both":
		turn = -turn                  # a mirror image turns the other way
	b = Basis(n, deg_to_rad(turn)) * b
	d.size = Vector3(w, depth, h)
	d.transform = Transform3D(b, pos)


## The sticker's picture flipped left to right, for the mirrored side of a pair.
static func flipped(id: String) -> Texture2D:
	if not _flip.has(id):
		var t := texture(id)
		var img: Image = t.get_image() if t else null
		if img == null:
			_flip[id] = t
		else:
			img = img.duplicate()
			if img.is_compressed():
				img.decompress()
			img.clear_mipmaps()
			img.flip_x()
			img.generate_mipmaps()
			_flip[id] = ImageTexture.create_from_image(img)
	return _flip[id]


## Where the roof and the hood are on a model, from the height of its body along its length
## (the middle strip, so mirrors and wheel arches do not count): {"roof": {z, len, y}, "hood": ...}.
static func shape(model: Node3D, box: AABB, lift := 0.0) -> Dictionary:
	var key := str(model.scene_file_path)
	if key != "" and _shape.has(key):
		return _shape[key]
	const NB := 32
	var top := PackedFloat32Array()
	top.resize(NB)
	top.fill(-INF)
	var z0 := box.position.z
	var L := maxf(box.size.z, 0.1)
	var cx := box.get_center().x
	var strip := box.size.x * 0.3
	var inv := model.global_transform.affine_inverse() if model.is_inside_tree() else Transform3D()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel") or mi.mesh == null or not (mi as MeshInstance3D).visible:
			continue
		var t: Transform3D = (inv * mi.global_transform) if model.is_inside_tree() else _rel(model, mi)
		var mesh: Mesh = mi.mesh
		for si in mesh.get_surface_count():
			var arrs := mesh.surface_get_arrays(si)
			if arrs.is_empty():
				continue
			var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			for vv in verts:
				var p: Vector3 = t * vv
				p.y -= lift
				if absf(p.x - cx) > strip:
					continue
				var bi := clampi(int((p.z - z0) / L * NB), 0, NB - 1)
				if p.y > top[bi]:
					top[bi] = p.y
	# fill gaps from neighbours
	for i in NB:
		if top[i] == -INF:
			top[i] = box.position.y + box.size.y * 0.5
	var bz := func(i: float) -> float: return z0 + (i + 0.5) / NB * L
	# roof: the highest stretch in the middle of the car (front 12% and back 22% left out, where
	# wings and roof racks would fool it)
	var hi := -INF
	for i in range(int(NB * 0.12), int(NB * 0.78)):
		hi = maxf(hi, top[i])
	var H := maxf(box.size.y, 0.1)
	var r0 := -1
	var r1 := -1
	for i in range(int(NB * 0.12), int(NB * 0.78)):
		if top[i] >= hi - H * 0.05:
			if r0 < 0:
				r0 = i
			r1 = i
	var roof := {"z": (bz.call(r0) + bz.call(r1)) * 0.5, "len": maxf((r1 - r0 + 1) * L / NB, 0.6), "y": hi}
	# hood: from just behind the nose to where the windscreen starts to climb
	var h0 := int(NB * 0.06)
	var samp := []
	for i in range(h0, maxi(h0 + 1, int(NB * 0.22))):
		samp.append(top[i])
	samp.sort()
	var hood_y: float = samp[samp.size() / 2]
	var h1 := r0
	for i in range(h0, r0):
		if top[i] > hood_y + (hi - hood_y) * 0.3:
			h1 = i
			break
	var hood := {"z": (bz.call(h0) + bz.call(maxi(h1 - 1, h0))) * 0.5, "len": maxf((h1 - h0) * L / NB, 0.4), "y": hood_y}
	if h1 - h0 < 2:
		# no real bonnet (a van or a cab-over truck): the front of the top instead
		hood = {"z": z0 + L * 0.18, "len": L * 0.2, "y": top[int(NB * 0.18)]}
	var out := {"roof": roof, "hood": hood}
	if key != "":
		_shape[key] = out
	return out


## Bounds of the body (wheels left out) in the model's own space.
static func body_aabb(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := model.global_transform.affine_inverse() if model.is_inside_tree() else Transform3D()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel") or mi.mesh == null:
			continue
		var t: Transform3D = (inv * mi.global_transform) if model.is_inside_tree() else _rel(model, mi)
		var bb: AABB = t * mi.mesh.get_aabb()
		if first:
			out = bb
			first = false
		else:
			out = out.merge(bb)
	return out


static func _rel(model: Node3D, n: Node3D) -> Transform3D:
	var t := Transform3D()
	var p: Node = n
	while p != null and p != model:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## Only the painted body takes stickers and scuffs. Build 155: the lamps (and their night flares,
## quads that turn to face the camera), the cockpit (cabin, glass, driver) and the nitrous flames
## had the layer too, so a scuff near the nose painted scratches into the air round the headlights
## that swung about as the car turned. Those parts are taken off the layer if they ever had it.
const NOT_PAINT := ["Lamps", "Cockpit", "NosFx", "Decals", "Scuffs"]
static func _tag_layers(model: Node) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if _paint_mesh(model, g):
			g.layers |= LAYER
		else:
			g.layers &= ~LAYER


static func _paint_mesh(model: Node, mi: Node) -> bool:
	if String(mi.name).begins_with("Wheel"):
		return false
	var p: Node = mi
	while p != null and p != model:
		if String(p.name) in NOT_PAINT:
			return false
		p = p.get_parent()
	return true


## Ride height in the showroom: the body moves, the wheels stay on the floor.
static func ride_visual(model: Node3D, ride: float) -> void:
	if model == null:
		return
	for c in model.get_children():
		if c is Node3D and not String(c.name).begins_with("Wheel") and c.name != "Decals":
			if not c.has_meta("ride_y"):
				c.set_meta("ride_y", c.position.y)
			c.position.y = float(c.get_meta("ride_y")) + ride
	var dn := model.get_node_or_null("Decals")
	if dn:
		dn.position.y = ride


## Camber on a model shown as loaded (the garage, the hall, build 149: Jesse, "camber doesnt
## actually seem to visually camber the tires"): each wheel leans about its own hub, tops in, by
## the tuned angle times CAMBER_VIS (a few degrees on a small screen can't be seen; the race car
## uses the same factor). Safe to call again: it takes its last lean off first, unless something
## (a rim swap) has set the wheel afresh since.
const CAMBER_VIS := 2.2


static func camber_visual(model: Node3D, own: Dictionary, cf: float, cr: float) -> void:
	if model == null:
		return
	for k in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var mi: Node3D = null
		for c in model.find_children(k + "*", "MeshInstance3D", true, false):
			var nm := String(c.name)
			if nm == k or nm.begins_with(k + "_") or nm.begins_with(k + "."):
				mi = c
				break
		if mi == null:
			continue
		if mi.has_meta("cam_t") and mi.transform.is_equal_approx(mi.get_meta("cam_t")):
			mi.transform = _lean(mi.get_meta("cam_c"), -float(mi.get_meta("cam_a"))) * mi.transform
		var t := mi.transform
		var ax: Array = own.get("axles", {}).get(k, [])
		var hub := Vector3(ax[3], ax[4], ax[5]) if ax.size() == 6 else Vector3.ZERO
		var c := t.origin + t.basis * hub
		# the car faces -z, its left wheels at -x: a negative angle leans the tops toward the middle
		var a := deg_to_rad((cf if k.begins_with("Wheel_F") else cr) * CAMBER_VIS) * (1.0 if k.ends_with("L") else -1.0)
		mi.transform = _lean(c, a) * t
		mi.set_meta("cam_c", c)
		mi.set_meta("cam_a", a)
		mi.set_meta("cam_t", mi.transform)


static func _lean(c: Vector3, a: float) -> Transform3D:
	var b := Basis(Vector3(0, 0, 1), a)
	return Transform3D(b, c - b * c)
