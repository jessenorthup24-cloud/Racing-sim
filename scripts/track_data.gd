extends RefCounted
## A circuit's centreline samples, road widths, racing line and the queries cars and the AI need.

var id := ""
var name := ""
var city := ""
var inspired := ""
var theme := ""
var laps := 3
var n := 0
var step := 2.0
var length := 0.0
var pts := PackedVector3Array()
var fwd := PackedVector3Array()
var right := PackedVector3Array()
var half := PackedFloat32Array()
var line := PackedFloat32Array()
var curv := PackedFloat32Array()
var wall_l := PackedFloat32Array()   # wall distance from centre, left side
var wall_r := PackedFloat32Array()
var curbs: Array = []
var tunnels: Array = []
var water = null
var bounds := Rect2()
## Point to point routes (update 83): the data is still a closed loop, but only the road from
## b0 (negative, the run-up behind the start line) to b1 (the end of the run-off) is built. The
## rest is a hidden leg that is never drawn or reached.
var p2p := false
var reversed := false        # a route driven backwards (its _r file)
var b0 := 0
var b1 := 0
var finish_i := 0
var finish_s := 0.0
var cps: Array = []      # checkpoint samples
var marks: Array = []    # route landmarks for the builder
# rally (update 112): a gravel stage. grip is the share of a tarmac road's grip the surface gives,
# which the AI's speed plan and the rally targets use; jumps are [sample, height] for the pace notes
var surface := "tarmac"
var gravel := false
var grip := 1.0
var jumps: Array = []
## Freeway Loop (build 151): the freeway's own data (cross section, banking, interchanges,
## ramps, bridges, districts); empty on every other track
var fw := {}
var _live := PackedByteArray()
# spatial hash of samples for nearest queries
var _cell := 24.0
var _grid := {}


## How much of its tarmac grip a tyre has on the gravel (car.gd uses the same figure).
const GRAVEL_GRIP := 0.66


static func load_track(track_id: String):
	var t = load("res://scripts/track_data.gd").new()
	t._load(track_id)
	return t


func _load(track_id: String) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%s.json" % track_id))
	id = d.id
	name = d.name
	city = d.city
	inspired = d.inspired
	theme = d.theme
	laps = int(d.laps)
	step = d.step
	n = int(d.count)
	length = n * step
	var p: Array = d.pts
	pts.resize(n)
	for i in n:
		pts[i] = Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2])
	half = PackedFloat32Array(d.half)
	line = PackedFloat32Array(d.line)
	curv = PackedFloat32Array(d.curv)
	curbs = d.curbs
	tunnels = d.tunnels
	water = d.water
	b0 = 0
	b1 = n
	if d.has("p2p"):
		var pp: Dictionary = d.p2p
		p2p = true
		b0 = -int(pp.pre)
		b1 = int(pp.end) + 1
		finish_i = int(pp.finish)
		finish_s = finish_i * step
		cps = []
		for c in pp.cps:
			cps.append(int(c))
		marks = d.get("marks", [])
		reversed = bool(d.get("reverse", false))
	fw = d.get("fw", {})
	surface = str(d.get("surface", "tarmac"))
	gravel = surface == "gravel"
	if gravel:
		grip = GRAVEL_GRIP
		jumps = d.get("jumps", [])
	_live.resize(n)
	_live.fill(0 if p2p else 1)
	for k in range(b0, b1):
		_live[(k % n + n) % n] = 1
	var b: Array = d.bounds
	bounds = Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
	fwd.resize(n)
	right.resize(n)
	for i in n:
		var f := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		fwd[i] = f
		right[i] = f.cross(Vector3.UP).normalized()
	# runoff: wider on the outside of bends, tight on the inside, like a street circuit
	var out_l := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	out_l.resize(n)
	out_r.resize(n)
	for i in n:
		var c := curv[i]
		var base := 1.6 if not gravel else 2.6
		var extra := clampf(absf(c) * 260.0, 0.0, 6.5 if not gravel else 3.5)
		# curv > 0: turning right, so the left side is the outside
		out_l[i] = base + (extra if c > 0.0 else 0.0)
		out_r[i] = base + (extra if c < 0.0 else 0.0)
	# carry the escape area past the corner exit
	for pass_i in 2:
		for i in n:
			out_l[i] = maxf(out_l[i], out_l[(i - 1 + n) % n] - 0.06)
			out_r[i] = maxf(out_r[i], out_r[(i - 1 + n) % n] - 0.06)
	wall_l.resize(n)
	wall_r.resize(n)
	for i in n:
		var a := 0.0
		var bb := 0.0
		for k in range(-6, 7):
			a += out_l[(i + k + n) % n]
			bb += out_r[(i + k + n) % n]
		wall_l[i] = half[i] + a / 13.0
		wall_r[i] = half[i] + bb / 13.0
	_fit_inside_walls()
	_build_grid()
	_split_close_legs()


## Update 102: the barrier, its runoff and the kerb are drawn as offsets of the centreline. On
## the inside of a tight bend, anything further out than the bend's radius folds back on itself,
## and where the road climbs or falls the folded runoff and kerb stood up to 0.6 m proud, out of
## sight but solid: Jesse hit one on the inside of the Old City castle hairpin. in_cap[i] is how
## far out from the centre anything may stand on the inside there (88% of the radius the road's
## own sides turn through, less where the road is steep, never inside the road), in_side[i]
## which side that is (+1 right).
var in_cap := PackedFloat32Array()
var in_side := PackedFloat32Array()


func _fit_inside_walls() -> void:
	var kap := PackedFloat32Array()
	kap.resize(n)
	for i in n:
		var a: Vector3 = right[i]
		var b: Vector3 = right[(i + 1) % n]
		# positive when the sides swing clockwise seen from above, the same sense as curv
		kap[i] = atan2(a.cross(b).y, a.dot(b)) / step * -1.0
	var cap := PackedFloat32Array()
	cap.resize(n)
	in_cap.resize(n)
	in_side.resize(n)
	for i in n:
		var km := 0.0
		var sg := 0.0
		for k in range(-3, 4):
			var c := kap[(i + k + n) % n]
			if absf(c) > km:
				km = absf(c)
				sg = signf(c)
		cap[i] = 0.88 / km if km > 1e-5 else 1e9
		in_side[i] = sg
	for i in n:
		var lim := cap[i]
		for k in range(-2, 3):
			lim = minf(lim, cap[(i + k + n) % n])
		# on a climb the inside of a hairpin is a spiral: the tighter it winds, the steeper the
		# runoff and kerb rise across it, so pull it in a little more where the road is steep
		var grade := absf(pts[(i + 2) % n].y - pts[(i - 2 + n) % n].y) / (4.0 * step)
		lim *= clampf(1.0 - 2.5 * grade, 0.6, 1.0)
		lim = maxf(lim, half[i] + 0.1)
		in_cap[i] = lim
		if in_side[i] > 0.0:
			wall_r[i] = minf(wall_r[i], lim)
		elif in_side[i] < 0.0:
			wall_l[i] = minf(wall_l[i], lim)


## Update 102: where two legs of a layout run side by side, each one's barrier used to stand out
## in the other's runoff, and the two runoffs overlapped at different heights (Corniche, Old
## City). Each side's barrier now stops halfway across the gap between the two roads.
func _split_close_legs() -> void:
	for i in n:
		if _live[i] == 0:
			continue
		var p := pts[i]
		var k0 := _key(p)
		var f := Vector2(fwd[i].x, fwd[i].z).normalized()
		var r := Vector2(right[i].x, right[i].z).normalized()
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				var cell = _grid.get(k0 + Vector2i(dx, dz))
				if cell == null:
					continue
				for j in cell:
					var gap_i := absi(j - i)
					if mini(gap_i, n - gap_i) < 30 or absf(pts[j].y - p.y) > 2.5:
						continue
					var rel := Vector2(pts[j].x - p.x, pts[j].z - p.z)
					if absf(rel.dot(f)) > 6.0:
						continue
					var la := rel.dot(r)
					var gap := absf(la) - half[i] - half[j]
					var lim := half[i] + maxf(gap * 0.5, 0.6)
					if la > 0.0:
						wall_r[i] = minf(wall_r[i], lim)
					else:
						wall_l[i] = minf(wall_l[i], lim)


## How far from the centre anything may stand on this side (+1 right, -1 left) of sample i.
func edge_cap(i: int, side: float) -> float:
	i = (i % n + n) % n
	return in_cap[i] if side * in_side[i] > 0.0 else 1e9


func _build_grid() -> void:
	_grid.clear()
	for i in n:
		if _live[i] == 0:
			continue
		var k := _key(pts[i])
		if not _grid.has(k):
			_grid[k] = PackedInt32Array()
		_grid[k].append(i)


func _key(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / _cell), floori(p.z / _cell))


## Nearest centreline sample to p (global search via the spatial hash).
func nearest(p: Vector3, radius_cells: int = 3) -> int:
	var k := _key(p)
	var best := -1
	var bd := INF
	for r in range(0, radius_cells + 1):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var kk := Vector2i(k.x + dx, k.y + dz)
				if _grid.has(kk):
					for i in _grid[kk]:
						var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
						if d < bd:
							bd = d
							best = i
		if best >= 0 and r >= 1:
			break
	if best < 0:
		best = nearest_scan(p)
	return best


func nearest_scan(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for i in n:
		if _live[i] == 0:
			continue
		var d := pts[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best


## Nearest sample searching forward/back from a hint (cheap, for cars that move along the track).
func track_index(p: Vector3, hint: int, window: int = 25) -> int:
	var best := hint
	var bd := INF
	for k in range(-window, window + 1):
		var i := (hint + k + n) % n
		var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
		if d < bd:
			bd = d
			best = i
	return best


## Distance along the lap (metres) of point p near sample i, with sub-sample precision.
func progress(p: Vector3, i: int) -> float:
	var along := (p - pts[i]).dot(fwd[i])
	return fposmod(i * step + along, length)


## True for samples of road that exist (always, on a circuit).
func live(i: int) -> bool:
	return _live[idx(i)] == 1


## Signed distance along a route from the start line (negative on the run-up), or the lap
## distance on a circuit.
func route_s(i: int) -> float:
	i = idx(i)
	if p2p and i >= n + b0:
		return (i - n) * step
	return i * step


func lateral(p: Vector3, i: int) -> float:
	return (p - pts[i]).dot(right[i])


func idx(i: int) -> int:
	return (i % n + n) % n


func at_dist(s: float) -> int:
	return idx(int(floor(s / step)))


func center_at(s: float) -> Vector3:
	var f := fposmod(s, length) / step
	var i := int(floor(f))
	return pts[idx(i)].lerp(pts[idx(i + 1)], f - i)


func line_point(i: int, extra: float = 0.0) -> Vector3:
	i = idx(i)
	return pts[i] + right[i] * (line[i] + extra)


func line_at(s: float, extra: float = 0.0) -> Vector3:
	var f := fposmod(s, length) / step
	var i := int(floor(f))
	var t := f - i
	return line_point(i, extra).lerp(line_point(i + 1, extra), t)


## Transform for a car placed at sample i with a lateral offset, facing along the track.
func pose(i: int, lat: float, lift: float = 0.4) -> Transform3D:
	i = idx(i)
	var f := fwd[i]
	var r := right[i]
	var up := r.cross(f).normalized()
	var b := Basis(r, up, -f)
	return Transform3D(b, pts[i] + r * lat + up * lift)


## Grid slot k (0 = pole): staggered two-by-two behind the start line.
func grid_pose(k: int) -> Transform3D:
	var back := 12.0 + k * 8.5
	var i := idx(-int(round(back / step)))
	var side := -1.0 if k % 2 == 0 else 1.0
	var lat := side * minf(3.2, half[i] - 2.0)
	return pose(i, lat)


## Max cornering curvature magnitude around sample i (for AI and speed profile).
func curv_at(i: int) -> float:
	return curv[idx(i)]
