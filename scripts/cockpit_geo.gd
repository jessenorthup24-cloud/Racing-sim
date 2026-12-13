extends RefCounted
## Geometry for the cockpits (update 106): shapes swept along paths, turned on a lathe, and boxes
## with rounded edges, collected per material so a whole interior draws in a few calls.
## Every shape is placed with a Transform3D in the car model's own space (forward is -z).

var _st := {}          # material key -> SurfaceTool
var _n := {}           # material key -> vertex count
var tris := 0


func _tool(k: String) -> SurfaceTool:
	if not _st.has(k):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[k] = s
		_n[k] = 0
	return _st[k]


func _v(s: SurfaceTool, p: Vector3, n: Vector3, uv: Vector2) -> void:
	s.set_normal(n)
	s.set_uv(uv)
	s.add_vertex(p)


## One triangle, front face toward n (Godot draws clockwise faces as the front).
func tri(k: String, a: Vector3, b: Vector3, c: Vector3, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
	var s := _tool(k)
	var n := (c - a).cross(b - a).normalized()
	_v(s, a, n, ua)
	_v(s, b, n, ub)
	_v(s, c, n, uc)
	tris += 1


## A flat four-sided panel a b c d (in order round its edge, seen from the front: clockwise).
func quad(k: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv := Rect2(0, 0, 1, 1)) -> void:
	var s := _tool(k)
	var n := (c - a).cross(b - a).normalized()
	if n == Vector3.ZERO:
		n = (d - a).cross(c - a).normalized()
	var u0 := uv.position
	var u1 := uv.end
	_v(s, a, n, u0)
	_v(s, b, n, Vector2(u1.x, u0.y))
	_v(s, c, n, u1)
	_v(s, a, n, u0)
	_v(s, c, n, u1)
	_v(s, d, n, Vector2(u0.x, u1.y))
	tris += 2


## Sweep a 2D profile along a path of frames. Each frame's basis.x and basis.y span the profile
## plane, basis.z runs along the path. The profile is listed counter-clockwise (seen with x right,
## y up), so its outward side faces out. uv: u runs round the profile, v along the path, in
## metres times uv_scale. caps closes the ends (a convex profile).
func sweep(k: String, profile: PackedVector2Array, path: Array, closed := true, caps := false, uv_scale := Vector2.ONE, smooth := true) -> void:
	var np := profile.size()
	var nf := path.size()
	if np < 2 or nf < 2:
		return
	if closed and area(profile) < 0.0:
		profile = profile.duplicate()
		profile.reverse()
	var s := _tool(k)
	# profile normals (outward for a CCW loop) and running lengths
	var pn := PackedVector2Array()
	var pu := PackedFloat32Array()
	pn.resize(np)
	pu.resize(np + 1)
	var acc := 0.0
	for i in np:
		var a: Vector2 = profile[(i - 1 + np) % np] if closed or i > 0 else profile[i]
		var b: Vector2 = profile[(i + 1) % np] if closed or i < np - 1 else profile[i]
		var t := (b - a).normalized()
		pn[i] = Vector2(t.y, -t.x)
		pu[i] = acc
		acc += profile[i].distance_to(profile[(i + 1) % np])
	pu[np] = acc
	var pv := PackedFloat32Array()
	pv.resize(nf)
	var al := 0.0
	for j in nf:
		if j > 0:
			al += (path[j] as Transform3D).origin.distance_to((path[j - 1] as Transform3D).origin)
		pv[j] = al
	var ring := []
	var nring := []
	for j in nf:
		var f: Transform3D = path[j]
		var r := PackedVector3Array()
		var rn := PackedVector3Array()
		for i in np:
			r.append(f.origin + f.basis.x * profile[i].x + f.basis.y * profile[i].y)
			rn.append((f.basis.x.normalized() * pn[i].x + f.basis.y.normalized() * pn[i].y).normalized())
		ring.append(r)
		nring.append(rn)
	var segs := np if closed else np - 1
	for j in nf - 1:
		for i in segs:
			var i2 := (i + 1) % np
			var a: Vector3 = ring[j][i]
			var b: Vector3 = ring[j][i2]
			var c: Vector3 = ring[j + 1][i2]
			var d: Vector3 = ring[j + 1][i]
			var ua := Vector2(pu[i] * uv_scale.x, pv[j] * uv_scale.y)
			var ub := Vector2(pu[i + 1] * uv_scale.x, pv[j] * uv_scale.y)
			var uc := Vector2(pu[i + 1] * uv_scale.x, pv[j + 1] * uv_scale.y)
			var ud := Vector2(pu[i] * uv_scale.x, pv[j + 1] * uv_scale.y)
			var na: Vector3 = nring[j][i]
			var nb: Vector3 = nring[j][i2]
			var nc: Vector3 = nring[j + 1][i2]
			var nd: Vector3 = nring[j + 1][i]
			if not smooth:
				var fn := (b - a).cross(d - a).normalized()
				na = fn
				nb = fn
				nc = fn
				nd = fn
			_v(s, a, na, ua)
			_v(s, d, nd, ud)
			_v(s, c, nc, uc)
			_v(s, a, na, ua)
			_v(s, c, nc, uc)
			_v(s, b, nb, ub)
			tris += 2
	if caps and closed:
		for e in [0, nf - 1]:
			var f: Transform3D = path[e]
			var n: Vector3 = -f.basis.z.normalized() if e == 0 else f.basis.z.normalized()
			var cen := Vector3.ZERO
			for p in ring[e]:
				cen += p
			cen /= np
			for i in np:
				var a: Vector3 = ring[e][i]
				var b: Vector3 = ring[e][(i + 1) % np]
				# front faces are clockwise as seen from outside the end
				if e == 0:
					_v(s, cen, n, Vector2(0.5, 0.5))
					_v(s, a, n, Vector2(profile[i].x, profile[i].y) * uv_scale)
					_v(s, b, n, Vector2(profile[(i + 1) % np].x, profile[(i + 1) % np].y) * uv_scale)
				else:
					_v(s, cen, n, Vector2(0.5, 0.5))
					_v(s, b, n, Vector2(profile[(i + 1) % np].x, profile[(i + 1) % np].y) * uv_scale)
					_v(s, a, n, Vector2(profile[i].x, profile[i].y) * uv_scale)
				tris += 1


## Turn a profile of (radius, height) points about the y axis of xf. Lists from the bottom up give
## outward faces. arc limits the turn (radians).
func lathe(k: String, xf: Transform3D, prof: PackedVector2Array, segs := 16, arc := TAU, uv_scale := Vector2.ONE) -> void:
	var path := []
	var p2 := PackedVector2Array()
	for p in prof:
		p2.append(Vector2(p.x, p.y))
	var s := _tool(k)
	var n := p2.size()
	for i in segs:
		var a0 := arc * i / segs
		var a1 := arc * (i + 1) / segs
		for j in n - 1:
			var r0 := p2[j]
			var r1 := p2[j + 1]
			var t := (r1 - r0).normalized()
			var n2 := Vector2(t.y, -t.x)   # outward for a bottom-up list
			var pts := [Vector3(cos(a0) * r0.x, r0.y, sin(a0) * r0.x), Vector3(cos(a1) * r0.x, r0.y, sin(a1) * r0.x),
				Vector3(cos(a1) * r1.x, r1.y, sin(a1) * r1.x), Vector3(cos(a0) * r1.x, r1.y, sin(a0) * r1.x)]
			var ns := [Vector3(cos(a0) * n2.x, n2.y, sin(a0) * n2.x), Vector3(cos(a1) * n2.x, n2.y, sin(a1) * n2.x)]
			var uv := [Vector2(a0 * uv_scale.x, j * uv_scale.y), Vector2(a1 * uv_scale.x, j * uv_scale.y), Vector2(a1 * uv_scale.x, (j + 1) * uv_scale.y), Vector2(a0 * uv_scale.x, (j + 1) * uv_scale.y)]
			var w := []
			for q in 4:
				w.append(xf * (pts[q] as Vector3))
			var wn := [(xf.basis * (ns[0] as Vector3)).normalized(), (xf.basis * (ns[1] as Vector3)).normalized()]
			_v(s, w[0], wn[0], uv[0])
			_v(s, w[1], wn[1], uv[1])
			_v(s, w[2], wn[1], uv[2])
			_v(s, w[0], wn[0], uv[0])
			_v(s, w[2], wn[1], uv[2])
			_v(s, w[3], wn[0], uv[3])
			tris += 2


## A box of size (x, y, z) centred on xf, its edges rounded by r (0: sharp).
func box(k: String, xf: Transform3D, size: Vector3, r := 0.0, uv_scale := Vector2.ONE, segs := 2) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	r = minf(r, minf(hx, hy) * 0.95)
	var prof := rrect(hx, hy, r, segs if r > 0.0 else 0)
	var a := xf * Transform3D(Basis(), Vector3(0, 0, -size.z * 0.5))
	var b := xf * Transform3D(Basis(), Vector3(0, 0, size.z * 0.5))
	sweep(k, prof, [a, b], true, true, uv_scale, r > 0.0)


## Twice the signed area of a 2D loop: positive when it runs counter-clockwise.
static func area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		var q: Vector2 = p[(i + 1) % p.size()]
		a += p[i].x * q.y - q.x * p[i].y
	return a


## A rounded rectangle, counter-clockwise, half sizes hx, hy, corner radius r with segs steps.
static func rrect(hx: float, hy: float, r: float, segs := 2) -> PackedVector2Array:
	var p := PackedVector2Array()
	if r <= 0.0 or segs <= 0:
		return PackedVector2Array([Vector2(hx, -hy), Vector2(hx, hy), Vector2(-hx, hy), Vector2(-hx, -hy)])
	var cs := [Vector2(hx - r, -hy + r), Vector2(hx - r, hy - r), Vector2(-hx + r, hy - r), Vector2(-hx + r, -hy + r)]
	for c in 4:
		var a0 := -PI * 0.5 + c * PI * 0.5
		for i in segs + 1:
			var a := a0 + PI * 0.5 * i / segs
			p.append((cs[c] as Vector2) + Vector2(cos(a), sin(a)) * r)
	return p


static func circle(r: float, segs := 10) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in segs:
		var a := TAU * i / segs
		p.append(Vector2(cos(a), sin(a)) * r)
	return p


## Frames along a polyline of points, the profile's y kept toward up_hint.
static func frames(pts: PackedVector3Array, up_hint := Vector3.UP) -> Array:
	var out := []
	var n := pts.size()
	for i in n:
		var t: Vector3 = (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var x := up_hint.cross(t).normalized()
		if x.length() < 0.5:
			x = Vector3.RIGHT.cross(t).normalized()
		var y := t.cross(x).normalized()
		out.append(Transform3D(Basis(x, y, t), pts[i]))
	return out


## A tube of radius r through the points.
func tube(k: String, pts: PackedVector3Array, r: float, segs := 8, caps := true, up_hint := Vector3.UP, uv_scale := Vector2.ONE) -> void:
	sweep(k, circle(r, segs), frames(pts, up_hint), true, caps, uv_scale)


## Points round a circle of radius R in the plane of xf (x, y), from angle a0 to a1.
static func arc_pts(xf: Transform3D, R: float, a0: float, a1: float, n: int) -> PackedVector3Array:
	var p := PackedVector3Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		p.append(xf * Vector3(cos(a) * R, sin(a) * R, 0))
	return p


## A squircle round a centre (steering wheels with flat sides): |x|^e + |y|^e = 1, scaled.
static func squircle_pts(xf: Transform3D, rx: float, ry: float, e: float, n: int, flat_bottom := 0.0) -> PackedVector3Array:
	var p := PackedVector3Array()
	for i in n:
		var a := TAU * i / n
		var c := cos(a)
		var s := sin(a)
		var x := signf(c) * pow(absf(c), 2.0 / e) * rx
		var y := signf(s) * pow(absf(s), 2.0 / e) * ry
		if flat_bottom > 0.0 and y < -ry * (1.0 - flat_bottom):
			y = -ry * (1.0 - flat_bottom)
		p.append(xf * Vector3(x, y, 0))
	return p


## A disc (a flat circle) facing along xf's -z (toward the viewer of a gauge).
func disc(k: String, xf: Transform3D, r: float, segs := 24, uv_center := Vector2(0.5, 0.5), uv_r := 0.5) -> void:
	var s := _tool(k)
	var n := (xf.basis * Vector3(0, 0, -1)).normalized()
	var c := xf.origin
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := xf * Vector3(cos(a0) * r, sin(a0) * r, 0)
		var p1 := xf * Vector3(cos(a1) * r, sin(a1) * r, 0)
		_v(s, c, n, uv_center)
		_v(s, p0, n, uv_center + Vector2(cos(a0), -sin(a0)) * uv_r)
		_v(s, p1, n, uv_center + Vector2(cos(a1), -sin(a1)) * uv_r)
		tris += 1


## Build the mesh: one surface per material key that has geometry. mats: key -> Material.
func commit(mats: Dictionary, mesh: ArrayMesh = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	for k in _st:
		var s: SurfaceTool = _st[k]
		var arr := s.commit_to_arrays()
		if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m: Material = mats.get(k, null)
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		mesh.surface_set_name(mesh.get_surface_count() - 1, k)
	_st.clear()
	return mesh
