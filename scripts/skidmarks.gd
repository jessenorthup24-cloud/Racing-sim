extends MultiMeshInstance3D
## Rubber marks laid by sliding tyres, kept in a ring buffer of thin quads.

const MAX := 1600
var _next := 0
var _count := 0
var _last := {}  # [car, wheel index] -> Vector3


func _ready() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.orientation = PlaneMesh.FACE_Y
	mm.mesh = q
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	multimesh = mm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.03, 0.03, 0.55)
	if get_meta("gravel", false):
		m.albedo_color = Color(0.2, 0.14, 0.09, 0.42)   # ruts in the gravel, not rubber (update 112)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = false
	m.roughness = 0.9
	m.render_priority = -1
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func track_car(c) -> void:
	for wi in c.wheels.size():
		var w = c.wheels[wi]
		var key := str(c.get_instance_id()) + ":" + str(wi)
		var sliding: bool = w.contact and c.skid > 0.35 and (absf(w.kappa) > 0.25 or absf(w.alpha) > 0.16)
		if not sliding:
			_last.erase(key)
			continue
		var p: Vector3 = w.hit + w.normal * 0.025
		if not _last.has(key):
			_last[key] = p
			continue
		var a: Vector3 = _last[key]
		var d := p - a
		if d.length() < 0.5:
			continue
		if d.length() > 4.0:
			_last[key] = p
			continue
		var mid := (a + p) * 0.5
		var z := d.normalized()
		var x = w.normal.cross(z).normalized()
		var b := Basis(x * w.width * 0.9, w.normal, z * d.length())
		multimesh.set_instance_transform(_next, Transform3D(b, mid))
		_next = (_next + 1) % MAX
		_count = mini(_count + 1, MAX)
		multimesh.visible_instance_count = _count
		_last[key] = p
