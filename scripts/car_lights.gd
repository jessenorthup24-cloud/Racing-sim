extends MeshInstance3D
## A car's working lamps: headlights, tail lights that flare under braking, and reversing lights.
## The lamp faces were found offline (tools/gen_lights.gd -> data/lights/<car id>.bin); this lays
## a glowing skin over them on the model, so it rolls and pitches with the body.

const HEAD := 0
const TAIL := 1
const REV := 2

var mats: Array = [null, null, null]
var has_lamp := [false, false, false]
var tail_pts := []  # centres of the left and right tail lamps, in this node's space (light trails)
var head_pts := []  # centres of the left and right headlamps, in this node's space (beams)
var night := false
var _brake := -1.0
var _rev := -1.0
var _flare_ms := -100000   # when the brake last went on hard: the lamps spike, then settle (build 143)


## The lamps for car `id`, or null when the car has no lamp data.
static func make(id: String):
	var path := "res://data/lights/%s.bin" % id
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var node = load("res://scripts/car_lights.gd").new()
	var am := ArrayMesh.new()
	var cols := [Color(1.0, 0.97, 0.88), Color(1.0, 0.06, 0.04), Color(0.95, 0.97, 1.0)]
	for k in 3:
		var nv := f.get_32()
		if nv == 0:
			continue
		var fl := f.get_buffer(nv * 12).to_float32_array()
		var v := PackedVector3Array()
		v.resize(nv)
		for i in nv:
			v[i] = Vector3(fl[i * 3], fl[i * 3 + 1], fl[i * 3 + 2])
		if k == TAIL or k == HEAD:
			var sums := [Vector3.ZERO, Vector3.ZERO]
			var cnt := [0, 0]
			for p in v:
				var sd := 0 if p.x < 0.0 else 1
				sums[sd] += p
				cnt[sd] += 1
			for sd in 2:
				if cnt[sd] > 0:
					(node.tail_pts if k == TAIL else node.head_pts).append(sums[sd] / cnt[sd])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m := StandardMaterial3D.new()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.25
		m.albedo_color = cols[k] * 0.6
		m.emission_enabled = true
		m.emission = cols[k]
		m.emission_energy_multiplier = 0.0
		am.surface_set_material(am.get_surface_count() - 1, m)
		node.mats[k] = m
		node.has_lamp[k] = true
	f.close()
	if am.get_surface_count() == 0:
		node.free()
		return null
	node.mesh = am
	node.name = "Lamps"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_night(false)
	node.update(0.0, false)
	return node


## The headlamp centres in the space of `top` (an ancestor of this node, such as the car).
func head_points(top: Node) -> Array:
	var t := Transform3D()
	var p: Node = self
	while p != null and p != top:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	var out := []
	for h in head_pts:
		out.append(t * h)
	return out


func set_night(on: bool) -> void:
	night = on
	_brake = -1.0
	_rev = -1.0
	if mats[HEAD]:
		_apply(HEAD, 1.0, 3.2 if on else 1.4)


## brake: 0..1 pedal, reversing: whether the car is going backwards in reverse gear.
func brake_level() -> float:
	return maxf(_brake, 0.0)


func update(brake: float, reversing: bool) -> void:
	var b := clampf(brake, 0.0, 1.0)
	var now := Time.get_ticks_msec()
	# the brake-light flare (build 143, Jesse's graphics brief): stabbing the brake spikes the
	# lamps well past their held brightness for a moment, so the glow flashes before it settles
	if b > 0.35 and _brake <= 0.35:
		_flare_ms = now
	var flare := exp(-float(now - _flare_ms) / 180.0) if b > 0.2 else 0.0
	if mats[TAIL] and (absf(b - _brake) > 0.02 or flare > 0.02):
		_brake = b
		var run := 1.4 if night else 0.7
		_apply(TAIL, 0.75 + b * 0.25, run + b * (5.0 if night else 4.0) + flare * (6.0 if night else 5.0))
	var r := 1.0 if reversing else 0.0
	if mats[REV] and r != _rev:
		_rev = r
		_apply(REV, 0.45 + r * 0.55, r * (3.5 if night else 2.5))


func _apply(k: int, bright: float, energy: float) -> void:
	var m: StandardMaterial3D = mats[k]
	var base: Color = m.emission
	m.albedo_color = Color(base.r * bright, base.g * bright, base.b * bright)
	m.emission_energy_multiplier = energy
