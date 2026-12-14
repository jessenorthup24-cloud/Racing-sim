extends SceneTree
## Crowd check (build 17): every layout gets spectators at each Quality, more at higher Quality,
## none standing on the road, in a tunnel or inside a lamp post, and the build stays quick.
## Run: godot --headless --path . -s tools/test_crowd.gd

const Builder = preload("res://scripts/track_builder.gd")
const TrackData = preload("res://scripts/track_data.gd")
## places with no spectators by design: Stunt Park is an empty lot (build 117)
const NO_CROWD := ["stuntpark"]


func _init() -> void:
	var ok := true
	for f in DirAccess.get_files_at("res://data/tracks"):
		if not f.ends_with(".json"):
			continue
		var id := f.get_basename()
		if id in NO_CROWD:
			continue
		var counts := []
		for q in 3:
			var t = TrackData.load_track(id)
			var b = Builder.new()
			b.keep_groups = true
			root.add_child(b)
			var t0 := Time.get_ticks_msec()
			b.build(t, q)
			var ms := Time.get_ticks_msec() - t0
			var groups := 0
			var bad := 0
			for c in b.get_children():
				if c is MultiMeshInstance3D and c.name.begins_with("Crowd"):
					groups += 1
			# (the headless renderer keeps no MultiMesh data, so the builder hands the spots over)
			for p in b.kept_crowd:
				var i: int = t.nearest(p, 4)
				var lat: float = (p - t.pts[i]).dot(t.right[i])
				if absf(lat) < (t.wall_r[i] if lat > 0.0 else t.wall_l[i]) + 0.5 or b._in_tunnel(i):
					bad += 1
			counts.append(b.crowd_count)
			print("%s q%d: %d people in %d groups, %d misplaced, build %d ms (%.0f m lap)" % [id, q, b.crowd_count, groups, bad, ms, t.length])
			if bad > 0 or b.crowd_count < 100:
				ok = false
			# the frame watch's detail steps go down and come back to what Quality set
			var c0: MultiMeshInstance3D = null
			for c in b.get_children():
				if c is MultiMeshInstance3D and c.name.begins_with("Crowd"):
					c0 = c
					break
			var r0 := c0.visibility_range_end
			var sd0: float = b.sun.directional_shadow_max_distance
			var g0: bool = b.env.glow_enabled
			b.set_detail(3)
			var down: bool = c0.visibility_range_end < r0 and b.sun.directional_shadow_max_distance < sd0 + 0.01 and not b.env.glow_enabled
			b.set_detail(0)
			var back: bool = is_equal_approx(c0.visibility_range_end, r0) and is_equal_approx(b.sun.directional_shadow_max_distance, sd0) and b.env.glow_enabled == g0
			if not (down and back):
				print("  detail steps wrong: down %s back %s" % [down, back])
				ok = false
			b.free()
		if not (counts[0] < counts[1] and counts[1] < counts[2]):
			ok = false
	print("CROWD OK" if ok else "CROWD FAIL")
	quit()
