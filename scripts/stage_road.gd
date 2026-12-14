extends RefCounted
## The shape of a gravel stage's road surface (Dec 14; Jesse on build 119: "the car vibrates as if
## suspension just isnt a thing", "the dirt terrain just doesnt look natural. Its perfectly flat
## with no wedge style turns or track pivots or rocks etc. The fun of rally is the risk.").
##
## Instead of shaking the wheels with made-up bumps, the road itself is uneven, in the mesh the
## tyres actually run on:
##  - a crown down the middle that sheds to loose edges, with a ridge of thrown stones at each edge
##  - bends banked into the turn ("wedge" corners) and a berm thrown up on the outside to lean on,
##    with now and then an off-camber one that falls away from the turn instead
##  - a cross slope on the straights that tips one way, then the other
##  - long, low swells and dips (rough stretches and smoother ones) that work the suspension
##    and unsettle the car at speed, twisting it a little side to side
##  - potholes and scoured patches, more in the rough stretches
## It all fades out on the jumps' run-ups and landings, on the bridge and round the start and
## finish, where the car must sit level. The heights are offsets from the flat road the track
## data describes; a sample's lateral x runs from -half (left) to +half (right).

const COLS := [-1.0, -0.86, -0.62, -0.32, 0.0, 0.32, 0.62, 0.86, 1.0]   # across the road, by half width
const SUB := 2                                                            # rows per track sample (1 m)

var track
var cb := PackedFloat32Array()      # curvature, smoothed (1/m, > 0 turns right)
var calm := PackedFloat32Array()    # 0 where the road must stay flat, 1 where it may be rough
var dip := 0.0                      # set by height(): how deep a hollow this point sits in, 0..1
var crest := 0.0                    # and how high on a swell
var holes := {}                     # sample -> [[s, x, radius, depth], ...] for nearby potholes
var ph := []                        # wave phases


func _init(t) -> void:
	track = t
	var n: int = t.n
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(t.id).trim_suffix("_r") + "roadsurface")
	for k in 10:
		ph.append(rng.randf() * TAU)
	cb.resize(n)
	for i in n:
		var a := 0.0
		for k in range(-6, 7):
			a += t.curv[t.idx(i + k)]
		cb[i] = a / 13.0
	# where it must stay level
	calm.resize(n)
	calm.fill(1.0)
	var keep := []
	for j in t.jumps:
		keep.append([int(j[0]) - int(32.0 / t.step), int(j[0]) + int(26.0 / t.step)])
	for m in t.marks:
		if str(m.get("type", "")) == "bridge":
			var a: int = int(m.s0_i)
			var b: int = a + t.idx(int(m.s1_i) - a)
			keep.append([a - 6, b + 6])
	for i in n:
		var rs: float = t.route_s(i)
		var c := 1.0
		if t.p2p:
			c = minf(c, clampf((rs - 25.0) / 50.0, 0.0, 1.0))
			c = minf(c, clampf((t.finish_s - 15.0 - rs) / 40.0, 0.0, 1.0))
		for kp in keep:
			var a: int = kp[0]
			var b: int = kp[1]
			var d := 0
			var ii: int = i
			# distance in samples outside [a, b] (wrapping)
			var da: int = t.idx(a - ii)
			var db: int = t.idx(ii - b)
			if t.idx(ii - a) <= t.idx(b - a):
				d = 0
			else:
				d = mini(da, db)
			c = minf(c, clampf(float(d) * t.step / 20.0, 0.0, 1.0))
		calm[i] = c
	# potholes: a few every hundred metres, more where the road is rough
	var s := 0.0
	var L: float = n * t.step
	while s < L:
		s += rng.randf_range(6.0, 22.0)
		var i: int = t.idx(int(s / t.step))
		if calm[i] < 0.9 or rng.randf() > 0.25 + 0.6 * _rough(s):
			continue
		var h: float = t.half[i]
		var hole := [s, rng.randf_range(-h * 0.82, h * 0.82), rng.randf_range(1.0, 1.8), rng.randf_range(0.04, 0.09)]
		for k in range(-2, 3):
			var key: int = t.idx(i + k)
			if not holes.has(key):
				holes[key] = []
			holes[key].append(hole)


func _n(s: float, l: float, p: float) -> float:
	return 0.5 + 0.5 * sin(s / l + p)


## How rough this stretch is, 0..1: long rough stretches with calmer ones between.
func _rough(s: float) -> float:
	var v: float = _n(s, 61.0, ph[0]) * 0.65 + _n(s, 23.0, ph[1]) * 0.35
	return smoothstep(0.38, 0.78, v)


## Height of the road surface above the flat road at sample position fi (fractional sample) and
## lateral offset x.
func height(fi: float, x: float) -> float:
	var i0: int = int(floor(fi))
	var t := fi - i0
	var i: int = track.idx(i0 if t < 0.5 else i0 + 1)
	var s: float = fi * track.step
	var h: float = track.half[i]
	var u := clampf(x / h, -1.0, 1.0)
	var c: float = lerpf(cb[track.idx(i0)], cb[track.idx(i0 + 1)], t)
	var cm: float = lerpf(calm[track.idx(i0)], calm[track.idx(i0 + 1)], t)
	# crown, and the loose stones heaped along each edge
	var y: float = (0.06 + 0.06 * _n(s, 37.0, ph[2])) * (1.0 - u * u)
	y += 0.07 * smoothstep(0.8, 1.0, absf(u))
	# banked bends, now and then an off-camber one
	var camber := 1.0
	var oc: float = _n(s, 97.0, ph[3]) * 0.7 + _n(s, 41.0, ph[4]) * 0.3
	if oc < 0.3:
		camber = lerpf(-0.45, 1.0, smoothstep(0.18, 0.3, oc))
	var bank: float = clampf(c * 2.4, -0.13, 0.13) * camber
	var tilt: float = 0.035 * (_n(s, 53.0, ph[5]) * 2.0 - 1.0)   # the straights' cross slope
	y += (tilt - bank) * x * cm + (-bank * x) * (1.0 - cm) * 0.5
	# a berm on the outside of the bend
	var out_u: float = -signf(c) * u
	y += clampf(absf(c) * 22.0, 0.0, 1.0) * 0.26 * smoothstep(0.62, 1.0, out_u) * maxf(camber, 0.2)
	# swells and dips, with a twist across the road
	var r: float = _rough(s)
	# a little calmer through the tight bends, where the car is already on the edge of grip
	var amp: float = (0.035 + 0.11 * r) * cm * lerpf(1.0, 0.45, clampf(absf(c) * 60.0, 0.0, 1.0))
	var sw: float = amp * (0.6 * sin(s / 3.7 + ph[6]) + 0.4 * sin(s / 1.85 + ph[7])) + amp * 0.35 * u * sin(s / 2.6 + ph[8])
	y += sw
	var pit := 0.0
	# potholes
	if holes.has(i) and cm > 0.0:
		for hole in holes[i]:
			var ds: float = s - float(hole[0])
			var dx: float = x - float(hole[1])
			var rr: float = hole[2]
			var q: float = (ds * ds + dx * dx) / (rr * rr)
			if q < 1.0:
				var f := 1.0 - q
				pit += float(hole[3]) * f * f * cm
	y -= pit
	# for the road's paint: hollows hold damp, packed dirt, crests dry out pale
	dip = clampf((pit - minf(sw, 0.0)) / 0.12, 0.0, 1.0)
	crest = clampf(maxf(sw, 0.0) / 0.12, 0.0, 1.0)
	return y


## A point on the road surface: sample position fi, lateral x.
func point(fi: float, x: float) -> Vector3:
	var i0: int = int(floor(fi))
	var t := fi - i0
	var a: int = track.idx(i0)
	var b: int = track.idx(i0 + 1)
	var p: Vector3 = track.pts[a].lerp(track.pts[b], t)
	var r: Vector3 = track.right[a].lerp(track.right[b], t).normalized()
	return p + r * x + Vector3(0, height(fi, x), 0)
