extends Node3D
## Time trial ghost: records the player's lap 20 times a second and replays the best one as a
## see-through car. One ghost per circuit and class, kept in user://ghosts.

const RATE := 20.0
const DIR := "user://ghosts"

var track_id := ""
var cls_id := ""
var rec := PackedFloat32Array()     # x, y, z, qx, qy, qz, qw per sample
var play := PackedFloat32Array()
var play_time := 0.0
var play_car := ""
var play_score := 0                 # drift ghosts: the score of the run shown
var play_trace := PackedFloat32Array()   # lap ghosts: time into the lap at every 10 m (build 30)
var key := ""                       # drift ghosts: one per event, user://ghosts/<key>.ghost
var model: Node3D
var _mat: StandardMaterial3D


func setup(t_id: String, c_id: String) -> void:
	track_id = t_id
	cls_id = c_id
	_mat = StandardMaterial3D.new()
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = Color(0.55, 0.85, 1.0, 0.28)
	_mat.cull_mode = BaseMaterial3D.CULL_BACK
	_load()


func path() -> String:
	if key != "":
		return "%s/%s.ghost" % [DIR, key]
	return "%s/%s_%s.ghost" % [DIR, track_id, cls_id]


## A drift event's ghost (build 26): the whole run, timed from the green light, and the best
## score kept rather than the best time.
func setup_key(k: String) -> void:
	key = k
	setup("", "")


func _load() -> void:
	if not FileAccess.file_exists(path()):
		return
	var f := FileAccess.open(path(), FileAccess.READ)
	if f == null:
		return
	var d = f.get_var()
	f.close()
	if d is Dictionary and d.get("data") is PackedFloat32Array and float(d.get("time", 0.0)) > 0.0:
		play = d.data
		play_time = float(d.time)
		play_car = str(d.get("car", ""))
		play_score = int(d.get("score", 0))
		play_trace = d.trace if d.get("trace") is PackedFloat32Array else PackedFloat32Array()
		var game0 = get_node_or_null("/root/Game")
		if game0 and game0.has_method("live_id"):
			play_car = game0.live_id(play_car)
		_make_model()


func _make_model() -> void:
	if model:
		model.queue_free()
		model = null
	var game = get_node_or_null("/root/Game")
	if game == null or not game.by_id.has(play_car):
		return
	var scn: PackedScene = load("res://assets/cars/" + game.by_id[play_car].file)
	model = scn.instantiate()
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = _mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.visible = false


## Start a new lap recording.
func begin() -> void:
	rec = PackedFloat32Array()


func record(t: float, xf: Transform3D) -> void:
	if t < float(rec.size() / 7) / RATE:
		return
	var q := xf.basis.get_rotation_quaternion()
	rec.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])


## A lap just ended: keep it if it beats the ghost. Returns true when it did.
func lap_done(lap_time: float, car_id: String, trace := PackedFloat32Array()) -> bool:
	if rec.size() < 7 * 20 or lap_time <= 0.0:
		return false
	if play_time > 0.0 and lap_time >= play_time:
		return false
	play = rec
	play_time = lap_time
	play_trace = trace
	var swap := play_car != car_id
	play_car = car_id
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp := path() + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f:
		f.store_var({"time": play_time, "car": play_car, "data": play, "trace": play_trace})
		f.close()
		DirAccess.rename_absolute(tmp, path())
	if swap or model == null:
		_make_model()
	return true


## A drift run ended: keep it if it beats the saved run. The ghost on show stays the one raced
## against, so the replay of this run still has it; the new one shows from the next run.
func run_done(score: int, car_id: String, length: float) -> bool:
	if rec.size() < 7 * 20 or score <= 0:
		return false
	if play_score > 0 and score <= play_score:
		return false
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp := path() + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_var({"time": maxf(length, 0.1), "score": score, "car": car_id, "data": rec})
	f.close()
	DirAccess.rename_absolute(tmp, path())
	return true


## Place the ghost where it was this far into its lap.
func show_at(t: float) -> void:
	if model == null or play.size() < 14:
		return
	var f := t * RATE
	var i := int(floor(f))
	var n := play.size() / 7
	if t < 0.0 or i >= n - 1:
		model.visible = false
		return
	var a := i * 7
	var b := a + 7
	var k := f - i
	var pa := Vector3(play[a], play[a + 1], play[a + 2])
	var pb := Vector3(play[b], play[b + 1], play[b + 2])
	var qa := Quaternion(play[a + 3], play[a + 4], play[a + 5], play[a + 6])
	var qb := Quaternion(play[b + 3], play[b + 4], play[b + 5], play[b + 6])
	model.global_transform = Transform3D(Basis(qa.slerp(qb, k)), pa.lerp(pb, k))
	model.visible = true
