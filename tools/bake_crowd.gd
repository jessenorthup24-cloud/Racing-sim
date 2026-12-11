extends SceneTree
## Bakes the uploaded low-poly spectators (build 17) into the compact form the game draws:
##  - two static meshes per character: <name>.res decimated to ~1,400 triangles and <name>_far.res
##    welded and cut to ~350 flat faces, both with the two strongest bones and the first one's
##    weight packed into CUSTOM0 (RGBA8: bone a, bone b, weight a, 0),
##  - crowd_bones.bin: one shared texture of bone matrices (3 texels a bone, one row per frame) for
##    the three moves: ANIM_5079a88b idle weight shift, ANIM_5068e592 cheering (hands over the
##    head), ANIM_b605e35a clapping. The rows are listed in crowd_info.json and copied into
##    scripts/crowd.gd (IDLE, CHEER, CLAP).
## The palette atlas assets/crowd/palettes.png is the used top-left 512 x 160 of each of the 12
## BlendPoly colour sheets at half size, in 2 x 6 cells of 256 x 80 (made with PIL).
## The game skins the crowd in its own vertex shader from that texture, so thousands of instances
## cost one draw per character type and no per-frame CPU work.
## Run inside the scratch project that holds the uploads in res://src/:
##   godot --headless --path /tmp/crowd/proj -s tools/bake_crowd.gd -- OUTDIR PALETTE_DIR

const FPS := 15.0
const TARGET_TRIS := 900
const FAR_TRIS := 260

var out_dir := "/tmp/crowd/out"
var pal_dir := "/mnt/project-files/uploads/hearth"

func _find(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var r := _find(c, cls)
		if r:
			return r
	return null

## Pose the skeleton straight from the clip's tracks at time t (no player needed in a headless bake).
func _pose(sk: Skeleton3D, a: Animation, t: float) -> void:
	sk.reset_bone_poses()
	for ti in a.get_track_count():
		var bone := sk.find_bone(String(a.track_get_path(ti).get_concatenated_subnames()))
		if bone < 0:
			continue
		match a.track_get_type(ti):
			Animation.TYPE_POSITION_3D:
				sk.set_bone_pose_position(bone, a.position_track_interpolate(ti, t))
			Animation.TYPE_ROTATION_3D:
				sk.set_bone_pose_rotation(bone, a.rotation_track_interpolate(ti, t))
			Animation.TYPE_SCALE_3D:
				sk.set_bone_pose_scale(bone, a.scale_track_interpolate(ti, t))


## Global poses computed by hand (the skeleton's own cache doesn't refresh in a headless script).
func _globals(sk: Skeleton3D) -> Array:
	var g := []
	g.resize(sk.get_bone_count())
	for b in sk.get_bone_count():
		var local := sk.get_bone_pose(b)
		var p := sk.get_bone_parent(b)
		assert(p < b)
		g[b] = (g[p] * local) if p >= 0 else local
	return g


## A far-away version: the body welded into one closed shape, simplified hard, then drawn with
## flat faces, each face's three corners sharing the palette spot of the original face under it,
## so the colours stay right on every one of the 12 sheets.
func _far_mesh(pv: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array, vb: PackedByteArray) -> Array:
	var key_of := {}
	var weld := PackedInt32Array()
	var wp := PackedVector3Array()
	var wsrc := PackedInt32Array()  # an original vertex for each welded one
	for i in pv.size():
		var v := pv[i]
		var k := Vector3i(roundi(v.x * 20000.0), roundi(v.y * 20000.0), roundi(v.z * 20000.0))
		if not key_of.has(k):
			key_of[k] = wp.size()
			wp.append(v)
			wsrc.append(i)
		weld.append(key_of[k])
	var widx := PackedInt32Array()
	for i in idx:
		widx.append(weld[i])
	var wn := PackedVector3Array()
	wn.resize(wp.size())
	for t in range(0, widx.size(), 3):
		var n := (wp[widx[t + 2]] - wp[widx[t]]).cross(wp[widx[t + 1]] - wp[widx[t]])
		for j in 3:
			wn[widx[t + j]] += n
	for i in wn.size():
		wn[i] = wn[i].normalized() if wn[i].length() > 0.0 else Vector3.UP
	var im := ImporterMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = wp
	a[Mesh.ARRAY_NORMAL] = wn
	a[Mesh.ARRAY_INDEX] = widx
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	im.generate_lods(60.0, 60.0, [])
	var best := widx
	for l in im.get_surface_lod_count(0):
		var li: PackedInt32Array = im.get_surface_lod_indices(0, l)
		if li.size() / 3 >= FAR_TRIS and li.size() < best.size():
			best = li
	# original face centres, for picking each new face's colour
	var cen := PackedVector3Array()
	for t in range(0, idx.size(), 3):
		cen.append((pv[idx[t]] + pv[idx[t + 1]] + pv[idx[t + 2]]) / 3.0)
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	var ou := PackedVector2Array()
	var oc := PackedByteArray()
	var oi := PackedInt32Array()
	for t in range(0, best.size(), 3):
		var p0 := wp[best[t]]
		var p1 := wp[best[t + 1]]
		var p2 := wp[best[t + 2]]
		var c := (p0 + p1 + p2) / 3.0
		var fn := (p2 - p0).cross(p1 - p0).normalized()
		var bd := 1e9
		var bt := 0
		for o in cen.size():
			var d := cen[o].distance_squared_to(c)
			if d < bd:
				bd = d
				bt = o
		var o3 := bt * 3
		var fu := (uv[idx[o3]] + uv[idx[o3 + 1]] + uv[idx[o3 + 2]]) / 3.0
		for j in 3:
			var src := wsrc[best[t + j]]
			oi.append(ov.size())
			ov.append(wp[best[t + j]])
			on.append(fn)
			ou.append(fu)
			# bones of the same spot in the near mesh (every split copy carries the same bones)
			oc.append_array(vb.slice(src * 4, src * 4 + 4))
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = ov
	out[Mesh.ARRAY_NORMAL] = on
	out[Mesh.ARRAY_TEX_UV] = ou
	out[Mesh.ARRAY_CUSTOM0] = oc
	out[Mesh.ARRAY_INDEX] = oi
	print("   far tris ", oi.size() / 3)
	return out


func _init():
	var args := OS.get_cmdline_user_args()
	if args.size() >= 1: out_dir = args[0]
	if args.size() >= 2: pal_dir = args[1]
	var chars := []
	for f in DirAccess.get_files_at("res://src"):
		if f.begins_with("SM_Character_") and f.ends_with(".fbx"):
			chars.append(f.get_basename())
	chars.sort()
	# ---- the three moves, applied to one character's skeleton (all 24 share the same rig and binds)
	var clips := {}
	for f in ["ANIM_5079a88b", "ANIM_5068e592", "ANIM_b605e35a"]:
		var s: Node = load("res://src/%s.fbx" % f).instantiate()
		var ap: AnimationPlayer = _find(s, "AnimationPlayer")
		clips[f] = ap.get_animation("mixamo_com").duplicate()
		s.free()
	var ref: Node = load("res://src/%s.fbx" % chars[0]).instantiate()
	root.add_child(ref)
	var sk: Skeleton3D = _find(ref, "Skeleton3D")
	var mi: MeshInstance3D = _find(ref, "MeshInstance3D")
	var skin: Skin = mi.skin
	var nb := sk.get_bone_count()
	var bind := {}  # skeleton bone -> bind pose
	for i in skin.get_bind_count():
		bind[sk.find_bone(skin.get_bind_name(i))] = skin.get_bind_pose(i)
	# hand height above the head per clip tells clapping from cheering
	var head := sk.find_bone("Head")
	var lh := sk.find_bone("LeftHand")
	var rows := []  # each: PackedFloat32Array of nb*12
	var info := {}
	for k in clips:
		var a: Animation = clips[k]
		var n := maxi(int(round(a.length * FPS)), 1)
		var start := rows.size()
		var up := -1e9
		var spread := 0.0
		for f in n:
			_pose(sk, a, f / FPS)
			var gl := _globals(sk)
			var row := PackedFloat32Array()
			for b in nb:
				var m: Transform3D = gl[b] * bind.get(b, Transform3D())
				for r in 3:
					row.append_array([m.basis[0][r], m.basis[1][r], m.basis[2][r], m.origin[r]])
			rows.append(row)
			var hp: Vector3 = gl[lh].origin
			var hd: Vector3 = gl[head].origin
			up = maxf(up, hp.y - hd.y)
			spread = maxf(spread, hp.y)
		info[k] = {"start": start, "frames": n, "hand_over_head": up, "len": a.length}
	print("clips ", info)
	# ---- scale: the reference character standing in its first idle frame should be 1.75 m
	# (computed from skinned vertices below)
	var w := nb * 3
	var img := Image.create(w, rows.size(), false, Image.FORMAT_RGBAF)
	for y in rows.size():
		var row: PackedFloat32Array = rows[y]
		for x in w:
			img.set_pixel(x, y, Color(row[x * 4], row[x * 4 + 1], row[x * 4 + 2], row[x * 4 + 3]))
	# ---- meshes
	var meshes := {}
	var far_meshes := {}
	var hmin := 1e9
	var hmax := -1e9
	var all_tris := 0
	for c in chars:
		var s: Node = load("res://src/%s.fbx" % c).instantiate()
		var cmi: MeshInstance3D = _find(s, "MeshInstance3D")
		var csk: Skeleton3D = _find(s, "Skeleton3D")
		var cskin: Skin = cmi.skin
		var arr: Array = cmi.mesh.surface_get_arrays(0)
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var bo: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var we: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var per := bo.size() / pv.size()
		var bmap := PackedInt32Array()
		for i in cskin.get_bind_count():
			bmap.append(sk.find_bone(cskin.get_bind_name(i)))
		# the two strongest bones of every vertex: (bone a, bone b, weight of a, 0)
		var vb := PackedByteArray()
		for i in pv.size():
			var bb := [[0.0, 0], [0.0, 0]]
			for j in per:
				var wt := we[i * per + j]
				var bi := bmap[bo[i * per + j]]
				if wt > bb[0][0]:
					bb[1] = bb[0]
					bb[0] = [wt, bi]
				elif wt > bb[1][0]:
					bb[1] = [wt, bi]
			var tw: float = bb[0][0] + bb[1][0]
			var w0: float = bb[0][0] / tw if tw > 0.0 else 1.0
			vb.append_array([bb[0][1], bb[1][1], int(round(w0 * 255.0)), 0])
		# decimate
		var im := ImporterMesh.new()
		var a2 := []
		a2.resize(Mesh.ARRAY_MAX)
		a2[Mesh.ARRAY_VERTEX] = pv
		a2[Mesh.ARRAY_NORMAL] = pn
		a2[Mesh.ARRAY_TEX_UV] = uv
		a2[Mesh.ARRAY_INDEX] = idx
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a2)
		im.generate_lods(25.0, 60.0, [])
		var best := idx
		for l in im.get_surface_lod_count(0):
			var li: PackedInt32Array = im.get_surface_lod_indices(0, l)
			if li.size() / 3 >= TARGET_TRIS and li.size() < best.size():
				best = li
		# compact
		var remap := {}
		var nv := PackedVector3Array()
		var nn := PackedVector3Array()
		var nu := PackedVector2Array()
		var cu := PackedByteArray()
		var ni := PackedInt32Array()
		var uvmax := Vector2()
		for i in best:
			if not remap.has(i):
				remap[i] = nv.size()
				nv.append(pv[i])
				nn.append(pn[i])
				nu.append(uv[i])
				uvmax = uvmax.max(uv[i])
				cu.append_array(vb.slice(i * 4, i * 4 + 4))
			ni.append(remap[i])
		# winding: keep as imported
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = nv
		out[Mesh.ARRAY_NORMAL] = nn
		out[Mesh.ARRAY_TEX_UV] = nu
		out[Mesh.ARRAY_CUSTOM0] = cu
		out[Mesh.ARRAY_INDEX] = ni
		meshes[c] = out
		far_meshes[c] = _far_mesh(pv, uv, idx, vb)
		all_tris += ni.size() / 3
		# height in the first idle frame
		var r0: PackedFloat32Array = rows[info["ANIM_5079a88b"].start]
		var lo := 1e9
		var hi := -1e9
		for vi in nv.size():
			var b: int = cu[vi * 4]
			var o := b * 12
			var v := nv[vi]
			var y := r0[o + 4] * v.x + r0[o + 5] * v.y + r0[o + 6] * v.z + r0[o + 7]
			lo = minf(lo, y)
			hi = maxf(hi, y)
		print(c, " verts ", pv.size(), " -> ", nv.size(), " tris ", idx.size() / 3, " -> ", ni.size() / 3, " uvmax ", uvmax, " h ", hi - lo, " foot ", lo)
		hmin = minf(hmin, hi - lo)
		hmax = maxf(hmax, hi - lo)
		s.free()
	print("heights ", hmin, " .. ", hmax, " total tris ", all_tris)
	# scale everything so the tallest stands 1.85 m, feet on 0
	var sc := 1.85 / hmax
	var r0: PackedFloat32Array = rows[info["ANIM_5079a88b"].start]
	for y in rows.size():
		for x in nb * 3:
			var c := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(c.r * sc, c.g * sc, c.b * sc, c.a * sc))
	img.convert(Image.FORMAT_RGBAH)
	var raw := img.get_data()
	var f := FileAccess.open(out_dir + "/crowd_bones.bin", FileAccess.WRITE)
	f.store_32(img.get_width())
	f.store_32(img.get_height())
	f.store_32(raw.size())
	f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
	f.close()
	for c in meshes:
		var m := ArrayMesh.new()
		var flags := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, meshes[c], [], {}, flags)
		ResourceSaver.save(m, out_dir + "/%s.res" % c.trim_prefix("SM_Character_").to_lower(), ResourceSaver.FLAG_COMPRESS)
		var fm := ArrayMesh.new()
		fm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, far_meshes[c], [], {}, flags)
		ResourceSaver.save(fm, out_dir + "/%s_far.res" % c.trim_prefix("SM_Character_").to_lower(), ResourceSaver.FLAG_COMPRESS)
	var j := {}
	for k in info:
		j[k] = info[k]
	j["scale"] = sc
	j["rows"] = rows.size()
	j["chars"] = chars
	var jf := FileAccess.open(out_dir + "/crowd_info.json", FileAccess.WRITE)
	jf.store_string(JSON.stringify(j, "\t"))
	jf.close()
	quit()
