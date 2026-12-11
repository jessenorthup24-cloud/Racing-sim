extends RefCounted
## Stickers on a car (build 13). Each one is a Decal projected onto the body only (its meshes carry
## an extra render layer the decal is limited to, so tyres, the road and other cars stay clean).
## A sticker in the save: {"t": decal id, "side": one of SIDES, "x": -1..1, "y": -1..1,
## "s": width in metres, "r": rotation in degrees}. "both" puts a mirror pair on the two sides.

const LAYER := 1 << 10
const MAX := 8
const MAX_NODES := 8      # the mobile renderer draws up to 8 decals on one mesh; "both" uses 2
const SIDES := [["both", "Both sides"], ["left", "Left"], ["right", "Right"], ["top", "Top"], ["front", "Front"], ["rear", "Rear"]]
const SIZE_MIN := 0.2
const SIZE_MAX := 2.0

static var _list: Array = []
static var _by_id: Dictionary = {}
static var _tex: Dictionary = {}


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
		if not (side in sides):
			side = "both"
		var need := 2 if side == "both" else 1
		if nodes + need > MAX_NODES:
			continue
		nodes += need
		out.append({"t": str(e.t), "side": side,
			"x": clampf(float(e.get("x", 0.0)), -1.0, 1.0), "y": clampf(float(e.get("y", 0.0)), -1.0, 1.0),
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
	for i in decals.size():
		var e: Dictionary = decals[i]
		var tex := texture(str(e.t))
		if tex == null:
			continue
		var sides: Array = ["left", "right"] if e.side == "both" else [e.side]
		for side in sides:
			var d := _decal(box, e, side, tex)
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
			_place(d, root.get_meta("box"), e, str(d.get_meta("side")))
			found += 1
	return found == (2 if e.side == "both" else 1)


static func _decal(box: AABB, e: Dictionary, side: String, tex: Texture2D) -> Decal:
	var d := Decal.new()
	d.texture_albedo = tex
	d.cull_mask = LAYER
	d.normal_fade = 0.35
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.albedo_mix = 1.0
	_place(d, box, e, side)
	return d


static func _place(d: Decal, box: AABB, e: Dictionary, side: String) -> void:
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
		"top":
			n = Vector3.UP
			xr = Vector3.RIGHT            # reads left to right from behind the car
			pos = Vector3(c.x + up * hs.x * 0.8, box.end.y, c.z - along * hs.z * 0.85)
			depth = box.size.y * 1.1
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
	b = Basis(n, deg_to_rad(-float(e.r))) * b
	d.size = Vector3(w, depth, h)
	d.transform = Transform3D(b, pos)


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


static func _tag_layers(model: Node) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Wheel"):
			continue
		(mi as MeshInstance3D).layers |= LAYER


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
