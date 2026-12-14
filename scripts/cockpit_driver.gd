extends Node3D
## The driver in the cockpit (update 106): Jesse's driving pose on one of the low-poly people
## (assets/driver/driver.fbx, Mixamo bones), sat in the seat with the head hidden (the camera is
## the eyes) and the hands held on the steering wheel's rim by a two-bone reach in each arm, so
## they turn with the wheel. Race drivers wear a suit and gloves, exotic drivers driving gloves.

const SCENE := "res://assets/driver/driver.fbx"
const ARM_L := [8, 9, 10]      # upper arm, forearm, hand
const ARM_R := [24, 25, 26]
const HEAD := 5
const HIPS := 0

var cp = null                  # the cockpit
var sk: Skeleton3D
var mesh: MeshInstance3D
var _rest := {}                # bone -> its posed local transform from the animation
var _h0 := []                  # the hands' turn on a straight wheel (update 109)
var _shoulder := []            # (update 129) each shoulder, in the cockpit's space
var _hold := []                # (update 129) how far from it each hand may hold the rim
var _len := {}                 # arm -> [upper, lower] lengths
var _mat: ShaderMaterial

const SHADER := """shader_type spatial;
render_mode diffuse_toon, specular_toon;
uniform sampler2D pal : source_color, filter_linear_mipmap;
uniform float cell = 0.0;
uniform vec4 glove : source_color = vec4(0.1, 0.1, 0.1, 1.0);
uniform float gloves = 0.0;
uniform vec4 suit : source_color = vec4(0.8, 0.1, 0.1, 1.0);
uniform vec4 suit2 : source_color = vec4(0.1, 0.1, 0.12, 1.0);
uniform float suited = 0.0;
varying vec4 mask;
void vertex() {
	mask = COLOR;
	float cx = mod(cell, 2.0);
	float cy = floor(cell * 0.5);
	UV = vec2(UV.x + cx * 0.5, (cy * 80.0 + UV.y * 512.0) / 480.0);
}
void fragment() {
	vec3 c = texture(pal, UV).rgb;
	float lum = dot(c, vec3(0.3, 0.55, 0.15));
	// a race suit over everything but the head and hands: two colours, the arms in the second
	vec3 s = mix(suit.rgb, suit2.rgb, smoothstep(0.4, 0.8, mask.g)) * (0.7 + 0.6 * lum);
	c = mix(c, s, suited * (1.0 - mask.b) * (1.0 - mask.r));
	// gloves on the hands, with a lighter cuff
	c = mix(c, glove.rgb * (0.75 + 0.5 * lum), gloves * mask.r);
	ALBEDO = c;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
"""


static func make(cockpit) -> Node3D:
	var ps = load(SCENE)
	if not (ps is PackedScene):
		return null
	var d = new()
	d.name = "Driver"
	d.cp = cockpit
	cockpit.add_child(d)
	if not d._setup(ps):
		d.queue_free()
		return null
	return d


func _setup(ps: PackedScene) -> bool:
	var s: Node3D = ps.instantiate()
	add_child(s)
	var sks := s.find_children("*", "Skeleton3D", true, false)
	var mis := s.find_children("*", "MeshInstance3D", true, false)
	if sks.is_empty() or mis.is_empty():
		return false
	sk = sks[0]
	mesh = mis[0]
	# the pose: the first frame of the driving animation, then the player stops (the arms are ours)
	var aps := s.find_children("*", "AnimationPlayer", true, false)
	if not aps.is_empty():
		var ap: AnimationPlayer = aps[0]
		var names := ap.get_animation_list()
		var an := "mixamo_com" if names.has("mixamo_com") else (names[0] if names.size() > 0 else "")
		if an != "":
			ap.play(an)
			ap.seek(0.6, true)
			ap.pause()
			ap.active = false
	for b in sk.get_bone_count():
		_rest[b] = sk.get_bone_pose(b)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_masks()
	_dress()
	_place()
	for arm in [ARM_L, ARM_R]:
		var g0 := _gp(arm[0])
		var g1 := _gp(arm[1])
		var g2 := _gp(arm[2])
		_len[arm[0]] = [g0.origin.distance_to(g1.origin), g1.origin.distance_to(g2.origin)]
	# the head goes: the camera sits where the eyes are
	sk.set_bone_pose_scale(HEAD, Vector3.ONE * 0.001)
	_rest[HEAD] = sk.get_bone_pose(HEAD)
	tick(0.0, 0.0)
	return true


## Bone masks in the vertex colours: r hands, g arms, b head and neck.
func _masks() -> void:
	var src: Mesh = mesh.mesh
	var out := ArrayMesh.new()
	var hands := {}
	for b in range(10, 23):
		hands[b] = true
	for b in range(26, 39):
		hands[b] = true
	var arms := {8: 1.0, 9: 1.0, 24: 1.0, 25: 1.0, 7: 0.5, 23: 0.5}
	var head := {4: 1.0, 5: 1.0, 6: 1.0}
	for si in src.get_surface_count():
		var arr := src.surface_get_arrays(si)
		var bones = arr[Mesh.ARRAY_BONES]
		var wts = arr[Mesh.ARRAY_WEIGHTS]
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if bones == null or wts == null:
			return
		var per: int = (bones as PackedInt32Array).size() / maxi(n, 1)
		var cols := PackedColorArray()
		cols.resize(n)
		for i in n:
			var r := 0.0
			var g := 0.0
			var b := 0.0
			for k in per:
				var bi: int = bones[i * per + k]
				var w: float = wts[i * per + k]
				if hands.has(bi):
					r += w
				g += w * float(arms.get(bi, 0.0))
				b += w * float(head.get(bi, 0.0))
			cols[i] = Color(r, g, b)
		arr[Mesh.ARRAY_COLOR] = cols
		var fmt: int = src.surface_get_format(si) | Mesh.ARRAY_FORMAT_COLOR
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, fmt & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	mesh.mesh = out


func _dress() -> void:
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("pal", load("res://assets/crowd/palettes.png"))
	var st: Dictionary = cp.st
	var h := absi(hash(str(cp.car.car_id)))
	_mat.set_shader_parameter("cell", float(h % 12))
	match str(st.kind):
		"race":
			_mat.set_shader_parameter("suited", 1.0)
			_mat.set_shader_parameter("suit", st.accent)
			_mat.set_shader_parameter("suit2", Color(0.06, 0.06, 0.07) if Color(st.accent).v > 0.3 else Color(0.85, 0.85, 0.85))
			_mat.set_shader_parameter("gloves", 1.0)
			_mat.set_shader_parameter("glove", Color(0.06, 0.06, 0.07))
		"lux", "classic_lux":
			_mat.set_shader_parameter("gloves", 1.0)
			_mat.set_shader_parameter("glove", Color(0.42, 0.22, 0.1) if h % 2 == 0 else Color(0.08, 0.07, 0.07))
		"sport":
			_mat.set_shader_parameter("gloves", 1.0 if int(st.trim) >= 3 else 0.0)
			_mat.set_shader_parameter("glove", Color(0.08, 0.08, 0.09))
	mesh.material_override = _mat


## Hips on the seat, facing forward, sized to the cabin.
func _place() -> void:
	var hips := _gp(HIPS).origin
	var head := _gp(HEAD).origin
	# the eyes sit about 8 cm over the head bone's pivot and a little ahead of it
	var tall := head.y + 0.08 - hips.y
	var want: float = cp.eye.y - cp._seat.y
	var s := clampf(want / maxf(tall, 0.3), 0.85, 1.25)
	var sx := sk.get_parent() as Node3D
	# the character faces +z; the car faces -z
	transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * s), Vector3.ZERO)
	var eye_now := global_to_cockpit(Vector3(0, head.y + 0.08, head.z + 0.06))
	var off: Vector3 = cp.eye - eye_now
	transform.origin = off


## A point in the skeleton's space -> the cockpit's (the car model's) space.
func global_to_cockpit(p: Vector3) -> Vector3:
	return _sk_xf() * p


func _sk_xf() -> Transform3D:
	var t := Transform3D()
	var n: Node = sk
	while n != cp and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## A bone's transform in the skeleton's space, from the local poses (no lazy update needed).
func _gp(b: int) -> Transform3D:
	var t := sk.get_bone_pose(b)
	var p := sk.get_bone_parent(b)
	while p >= 0:
		t = sk.get_bone_pose(p) * t
		p = sk.get_bone_parent(p)
	return t


## Each frame: put the hands on the rim where it has turned to.
## (update 129, Jesse: a hand came off the wheel at full lock) past about half lock the far grip
## turns out of the arm's reach, and the hand stopped short, in the air over the hub. Now each hand
## goes with the rim as far as the arm reaches and the wrist turns, then lets the rim slide through
## it and holds on where it can, as a driver does at full lock: it never leaves the rim.
func tick(_delta: float, ang: float) -> void:
	if sk == null or cp == null:
		return
	var inv := _sk_xf().affine_inverse()
	var wz: Vector3 = inv.basis * (cp.wheel_xf.basis.z)
	var arms := [ARM_L, ARM_R]
	if _h0.is_empty():
		_h0 = _straight_hands(inv)
	var held := []
	# the character's left arm takes the car's left grip (the character turned round: its left is the car's left)
	for i in 2:
		var arm: Array = arms[i]
		for b in arm:
			sk.set_bone_pose(b, _rest[b])
		var a := _grip_angle(i, ang)
		held.append(a - (PI if i == 0 else 0.0))
		_reach(arm, inv * cp.rim_point(a, ang), i == 0)
	# (update 109, Jesse: the hands should turn with the wheel) roll each hand round the column
	# by as far round the rim as it holds it, from how it holds a straight wheel
	var axis := wz.normalized()
	for i in 2:
		var hb: int = arms[i][2]
		var want := Basis(axis, held[i]) * (_h0[i] as Basis)
		var pg := _gp(sk.get_bone_parent(hb))
		sk.set_bone_pose_rotation(hb, (pg.basis.orthonormalized().inverse() * want).get_rotation_quaternion())


## Where round the rim hand i holds it with the wheel turned by ang: with the rim, but no further
## round from its place on a straight wheel than the wrist turns (1.9 rad) and no further from the
## shoulder than on a straight wheel (or than the arm reaches, when that is further).
func _grip_angle(i: int, ang: float) -> float:
	var base := PI if i == 0 else 0.0
	if absf(ang) < 0.001:
		return base
	var t0 := maxf(0.0, 1.0 - 1.9 / absf(ang))
	var sh: Vector3 = _shoulder[i]
	var lim: float = _hold[i]
	for k in 21:
		var t := lerpf(t0, 1.0, k / 20.0)
		var a := base + ang * (1.0 - t)
		if (cp.rim_point(a, ang) - sh).length() <= lim:
			return a
	return base


## The hands' turn (skeleton space) on a straight wheel, kept once: the wheel never moves in the car.
func _straight_hands(inv: Transform3D) -> Array:
	var grips: Array = cp.grip_points(0.0)
	var arms := [ARM_L, ARM_R]
	var out := []
	for i in 2:
		var arm: Array = arms[i]
		for b in arm:
			sk.set_bone_pose(b, _rest[b])
		_reach(arm, inv * (grips[i] as Vector3), i == 0)
		out.append(_gp(arm[2]).basis.orthonormalized())
		# the shoulder (in the cockpit's space) and how far from it a hand may hold the rim
		var shp: Vector3 = _sk_xf() * _gp(arm[0]).origin
		_shoulder.append(shp)
		var ln: Array = _len[arm[0]]
		_hold.append(maxf(float(ln[0]) + float(ln[1]), ((grips[i] as Vector3) - shp).length()) + 0.012)
	return out


func _reach(arm: Array, target: Vector3, left: bool) -> void:
	var a: float = _len[arm[0]][0]
	var b: float = _len[arm[0]][1]
	var g0 := _gp(arm[0])
	var g1 := _gp(arm[1])
	var g2 := _gp(arm[2])
	var s := g0.origin
	var to := target - s
	var d := clampf(to.length(), absf(a - b) + 0.01, a + b - 0.002)
	var dir := to.normalized()
	# the elbow drops down and out
	var out := Vector3(1 if left else -1, 0, 0)
	var pole := (Vector3.DOWN * 0.8 + out * 0.6).normalized()
	pole = (pole - dir * pole.dot(dir)).normalized()
	var ca := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var elbow := s + dir * a * ca + pole * a * sqrt(1.0 - ca * ca)
	# upper arm: turn it so the forearm's root lands on the elbow
	_aim(arm[0], g0, g1.origin - g0.origin, elbow - s)
	g1 = _gp(arm[1])
	g2 = _gp(arm[2])
	var hand := s + dir * d
	_aim(arm[1], g1, g2.origin - g1.origin, hand - g1.origin)


## Turn bone b (global pose g) so its direction `from` points along `to`.
func _aim(b: int, g: Transform3D, from: Vector3, to: Vector3) -> void:
	if from.length() < 1e-5 or to.length() < 1e-5:
		return
	var q := Quaternion(from.normalized(), to.normalized())
	var ng := Transform3D(Basis(q) * g.basis, g.origin)
	var p := sk.get_bone_parent(b)
	var pg := _gp(p) if p >= 0 else Transform3D()
	var local := pg.affine_inverse() * ng
	sk.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
