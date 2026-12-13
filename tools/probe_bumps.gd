extends SceneTree
## Looks for steps in the driving surface: builds each track and casts rays down over the road,
## kerbs and runoff at every sample, printing where the surface hit stands more than LIMIT
## (default 0.04 m) above the road's own height level with it. Such a step catches a low car's body box,
## which feels like an invisible wall. TRACK=id (or all).

var _tracks: Array = []


func _init() -> void:
	var id := OS.get_environment("TRACK")
	if id == "" or id == "all":
		for f in DirAccess.get_files_at("res://data/tracks"):
			if f.ends_with(".json") and f != "dragway.json":
				_tracks.append(f.get_basename())
		_tracks.sort()
	else:
		_tracks = id.split(",")
	_run.call_deferred()


func _run() -> void:
	var limit := float(OS.get_environment("LIMIT")) if OS.get_environment("LIMIT") != "" else 0.04
	var total := 0
	for id in _tracks:
		var t = load("res://scripts/track_data.gd").load_track(id)
		var b = load("res://scripts/track_builder.gd").new()
		root.add_child(b)
		b.build(t, 0)
		await physics_frame
		await physics_frame
		var space := root.get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.new()
		q.collision_mask = 1
		var worst := {}
		var count := 0
		for k in range(t.b0, t.b1):
			var i: int = t.idx(k)
			var p: Vector3 = t.pts[i]
			var r: Vector3 = t.right[i]
			var f: Vector3 = t.fwd[i]
			for sub in 2:
				var c0: Vector3 = p + f * (sub * t.step * 0.5)
				var la: float = -t.wall_l[i] + 0.3
				while la <= t.wall_r[i] - 0.3:
					var c: Vector3 = c0 + r * la
					q.from = c + Vector3.UP * 1.5
					q.to = c - Vector3.UP * 1.0
					var h := space.intersect_ray(q)
					if h:
						var dz: float = h.position.y - _road_y(t, i, h.position)
						# kerbs stand 3.5 cm proud by design
						if dz > limit:
							count += 1
							var zone := "road" if absf(la) <= t.half[i] - 0.35 else ("kerb" if absf(la) <= t.half[i] + 1.25 else "runoff")
							var key := "%d" % (k / 8)
							if not worst.has(key) or dz > worst[key].dz:
								worst[key] = {"i": i, "la": la, "dz": dz, "zone": zone, "what": h.collider.name}
					la += 0.4
		print("%-12s %d raised points" % [id, count])
		for key in worst:
			var w: Dictionary = worst[key]
			print("   sample %5d %+5.1f m (half %.1f) %-6s %.2f m up  %s" % [w.i, w.la, t.half[w.i], w.zone, w.dz, w.what])
		total += count
		b.queue_free()
		await process_frame
	print("TOTAL raised points ", total)
	quit()


## The road's height level with q: the centreline height where q's own cross-section meets it
## (on the inside of a climbing hairpin a straight step forward is further round the bend).
func _road_y(t, i: int, q: Vector3) -> float:
	var best := 1e9
	var bj := i
	for k in range(-14, 15):
		var j: int = t.idx(i + k)
		var d := Vector2(q.x - t.pts[j].x, q.z - t.pts[j].z).length_squared()
		if d < best:
			best = d
			bj = j
	var f: Vector3 = t.fwd[bj]
	var fh := Vector2(f.x, f.z).normalized()
	var a: float = Vector2(q.x - t.pts[bj].x, q.z - t.pts[bj].z).dot(fh) / t.step
	var o: int = t.idx(bj + (1 if a >= 0.0 else -1))
	return lerpf(t.pts[bj].y, t.pts[o].y, absf(a))
