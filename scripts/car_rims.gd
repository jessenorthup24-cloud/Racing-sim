extends RefCounted
## Rims (update 89): every distinct wheel in the lineup (tools/rim_catalog.py) can be bought for
## any car. A rim is known by its donor car's id. Fitting one swaps each Wheel_* mesh for the
## donor's matching wheel, turns the donor's fitted axle onto the car's x axis (as car.gd does for
## its own wheels) and scales it to this car's own wheel radius and width, so it sits on the hub.

const CarPaint = preload("res://scripts/car_paint.gd")
const KEYS := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]


## The wheels of one car: a six-wheeler (build 159) adds its middle pair, which takes the rear rim.
static func keys_of(own: Dictionary) -> Array:
	return KEYS + ["Wheel_ML", "Wheel_MR"] if own.get("wheels", {}).has("Wheel_ML") else KEYS


static func _donor_key(k: String) -> String:
	return k.replace("Wheel_M", "Wheel_R")

static var _list: Array = []
static var _price := {}
static var _wheels := {}   # donor id -> {key: {"mesh", "mats", "basis"}}, a few at a time


## All rims, cheapest first: [{"car": donor id, "price": credits}]
static func all() -> Array:
	if _list.is_empty():
		var f := FileAccess.open("res://data/rims.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Array:
				_list = d
		for r in _list:
			_price[str(r.car)] = int(r.price)
	return _list


static func valid(rim: String) -> bool:
	all()
	return _price.has(rim)


static func price(rim: String) -> int:
	all()
	return int(_price.get(rim, 0))


## The donor's four wheels with their car paint materials, loaded once and kept for a few donors
static func _donor(donor: Dictionary) -> Dictionary:
	var did := str(donor.id)
	if _wheels.has(did):
		return _wheels[did]
	if _wheels.size() > 24:
		_wheels.clear()
	var out := {}
	var scn: PackedScene = load("res://assets/cars/" + str(donor.file))
	if scn:
		var inst := scn.instantiate()
		CarPaint.apply(inst)
		for k in KEYS:
			var mi := _find(inst, k)
			if mi == null or mi.mesh == null:
				continue
			var mats := []
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(i))
			out[k] = {"mesh": mi.mesh, "mats": mats, "basis": mi.transform.basis}
		inst.free()
	_wheels[did] = out
	return out


static func _find(n: Node, key: String) -> MeshInstance3D:
	for c in n.find_children(key + "*", "MeshInstance3D", true, false):
		var nm := String(c.name)
		if nm == key or nm.begins_with(key + "_") or nm.begins_with(key + "."):
			return c as MeshInstance3D
	return null


## The basis and hub that put the donor's wheel `key` on a car with spec `own`
static func fit(donor: Dictionary, key: String, own: Dictionary, src_basis: Basis, own_key: String = "") -> Array:
	if own_key == "":
		own_key = key
	var ax_d: Array = donor.get("axles", {}).get(key, [])
	var a := Vector3.RIGHT
	var hub := Vector3.ZERO
	if ax_d.size() == 6:
		a = Vector3(ax_d[0], ax_d[1], ax_d[2])
		hub = Vector3(ax_d[3], ax_d[4], ax_d[5])
	a = (src_basis * a).normalized()
	if a.x < 0.0:
		a = -a
	var fix := Basis(Quaternion(a, Vector3.RIGHT)) if a.x < 0.99995 else Basis()
	var dw: Array = donor.wheels[key]
	var ow: Array = own.wheels[own_key]
	var rs: float = float(ow[3]) / maxf(float(dw[3]), 0.05)
	var ws: float = float(ow[4]) / maxf(float(dw[4]), 0.05)
	ws = clampf(ws, rs * 0.7, rs * 1.4)
	return [Basis.from_scale(Vector3(ws, rs, rs)) * fix * src_basis, hub]


## Swap the wheel meshes of `model` (a car with spec `own`) for the donor's. Returns
## {key: [basis, hub]} for car.gd to spin them by; empty when nothing changed.
static func swap(model: Node, own: Dictionary, donor: Dictionary) -> Dictionary:
	var fits := {}
	if donor.is_empty() or str(donor.id) == str(own.id):
		return fits
	var dw := _donor(donor)
	for k in keys_of(own):
		var dk := _donor_key(k)
		if not dw.has(dk):
			continue
		var mi := _find(model, k)
		if mi == null:
			continue
		var w: Dictionary = dw[dk]
		mi.mesh = w.mesh
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, w.mats[i] if i < w.mats.size() else null)
		fits[k] = fit(donor, dk, own, w.basis, k)
	return fits


## For a model shown as it was loaded (the menus): swap and seat each wheel on its own hub.
static func apply_static(model: Node, own: Dictionary, donor: Dictionary) -> void:
	# where each wheel's hub sits now, from the car's own fitted axles
	var centres := {}
	for k in keys_of(own):
		var mi := _find(model, k)
		if mi == null:
			continue
		var t: Transform3D = mi.get_meta("rim_t0", mi.transform)
		mi.set_meta("rim_t0", t)
		var ax: Array = own.get("axles", {}).get(k, [])
		var hub := Vector3(ax[3], ax[4], ax[5]) if ax.size() == 6 else Vector3.ZERO
		centres[k] = [t, t.origin + t.basis * hub]
	if donor.is_empty() or str(donor.id) == str(own.id):
		# back to the factory wheels
		var scn: PackedScene = load("res://assets/cars/" + str(own.file))
		if scn == null:
			return
		var inst := scn.instantiate()
		CarPaint.apply(inst)
		for k in centres:
			var src := _find(inst, k)
			var mi := _find(model, k)
			if src and mi and mi.mesh != src.mesh:
				mi.mesh = src.mesh
				for i in src.mesh.get_surface_count():
					mi.set_surface_override_material(i, src.get_surface_override_material(i))
			if mi:
				mi.transform = centres[k][0]
		inst.free()
		return
	var fits := swap(model, own, donor)
	for k in fits:
		var mi := _find(model, k)
		var b: Basis = fits[k][0]
		var c: Vector3 = centres[k][1]
		mi.transform = Transform3D(b, c - b * Vector3(fits[k][1]))
