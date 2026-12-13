extends SceneTree
## Looks for invisible walls: builds each track and sweeps a car-sized box (0.35 to 1.15 m above
## the road) across the whole road and runoff at every sample, printing anything it touches.
## Nothing should be there: the barrier sheets stand on the wall line and the kerbs are flat.
## TRACK=id (or all), INSET=m kept from the barrier line (default 0.8), LOW/HIGH the box's
## bottom and top above the road (0.35 and 1.15; a low car's body clears the road by about 0.12).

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
	var inset := float(OS.get_environment("INSET")) if OS.get_environment("INSET") != "" else 0.8
	var y0 := float(OS.get_environment("LOW")) if OS.get_environment("LOW") != "" else 0.35
	var y1 := float(OS.get_environment("HIGH")) if OS.get_environment("HIGH") != "" else 1.15
	var total := 0
	for id in _tracks:
		var t = load("res://scripts/track_data.gd").load_track(id)
		var b = load("res://scripts/track_builder.gd").new()
		root.add_child(b)
		b.build(t, 0)
		await physics_frame
		await physics_frame
		var space := root.get_world_3d().direct_space_state
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, y1 - y0, t.step + 0.2)
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = box
		q.collision_mask = 1
		var hits := {}
		var count := 0
		for k in range(t.b0, t.b1):
			# a route's ends are closed by a barrier across the road on purpose
			if t.p2p and (k < t.b0 + 3 or k > t.b1 - 4):
				continue
			var i: int = t.idx(k)
			var p: Vector3 = t.pts[i]
			var r: Vector3 = t.right[i]
			var up: Vector3 = r.cross(t.fwd[i]).normalized()
			var lo: float = -t.wall_l[i] + inset
			var hi: float = t.wall_r[i] - inset
			var la := lo
			while la <= hi:
				var c: Vector3 = p + r * la + up * (y0 + y1) * 0.5
				q.transform = Transform3D(Basis(r, up, t.fwd[i]), c)
				var res := space.intersect_shape(q, 4)
				for h in res:
					var on_road: bool = absf(la) <= t.half[i]
					var key := "%s:%d" % [str(h.collider.get_instance_id()), h.shape]
					var cs = h.collider.shape_owner_get_owner(h.collider.shape_find_owner(h.shape))
					var what := "%s/%s" % [h.collider.name, cs.name if cs else "?"]
					if not hits.has(key) or (on_road and not hits[key].on_road):
						hits[key] = {"i": i, "la": la, "what": what, "on_road": on_road, "n": 0}
					hits[key].n += 1
					count += 1
				la += 0.6
		print("%-12s %d samples, %d contacts" % [id, t.b1 - t.b0, count])
		for key in hits:
			var h: Dictionary = hits[key]
			print("   %s at sample %d, %+.1f m (half %.1f, walls %.1f/%.1f) %s, %d contacts" % [h.what, h.i, h.la, t.half[h.i], t.wall_l[h.i], t.wall_r[h.i], "ON ROAD" if h.on_road else "runoff", h.n])
		total += count
		b.queue_free()
		await process_frame
	print("TOTAL contacts ", total)
	quit()
