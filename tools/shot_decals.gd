extends SceneTree
## Renders a car with stickers from a few angles to /tmp/decals_*.png (needs a display and the
## Vulkan driver: decals do not draw in the Compatibility renderer).
## SCUFF=1 shows the damage scuffs instead (build 18).
## CAR=<id> RIDE=<metres> godot --path . -s tools/shot_decals.gd

const CarPaint = preload("res://scripts/car_paint.gd")
const CarDecals = preload("res://scripts/car_decals.gd")

var cam: Camera3D
var frame := 0
var views := []
var vi := 0
var model: Node3D


func _initialize() -> void:
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var want := OS.get_environment("CAR")
	var base: Dictionary = cars[0]
	for c in cars:
		if want == "" and c.id == "RaceCar_002" or c.id == want:
			base = c
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.37, 0.42)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.85)
	env.environment.ambient_light_energy = 0.7
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var floor_m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor_m.mesh = pm
	root.add_child(floor_m)
	model = (load("res://assets/cars/" + base.file) as PackedScene).instantiate()
	root.add_child(model)
	CarPaint.apply(model)
	var ride := float(OS.get_environment("RIDE")) if OS.get_environment("RIDE") != "" else 0.0
	CarDecals.ride_visual(model, ride)
	if OS.get_environment("SCUFF") != "":
		# build 18 scrapes: every side, from light to heavy
		CarDecals.scuffs(model, {"front": {"lvl": 0.8, "x": 0.2, "y": -0.2}, "right": {"lvl": 1.0, "x": 0.3, "y": -0.3},
			"left": {"lvl": 0.35, "x": -0.4, "y": -0.2}, "rear": {"lvl": 0.5, "x": -0.2, "y": 0.0}})
	else: CarDecals.apply(model, [
		{"t": "swoosh_00", "side": "both", "x": 0.0, "y": -0.2, "s": 1.3, "r": 0.0, "m": true},
		{"t": "words_00", "side": "roof", "x": 0.0, "y": 0.0, "s": 0.8, "r": 0.0},
		{"t": "iconsa_03", "side": "hood", "x": 0.0, "y": 0.0, "s": 0.7, "r": 0.0},
		{"t": "words_14", "side": "rear", "x": 0.0, "y": 0.2, "s": 0.8, "r": 0.0},
		{"t": "iconsb_02", "side": "front", "x": 0.0, "y": 0.0, "s": 0.4, "r": 0.0},
	])
	cam = Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	views = [["right", Vector3(6.5, 1.6, 0)], ["left", Vector3(-6.5, 1.6, 0)], ["top", Vector3(0.01, 7.5, 2.0)],
		["rear", Vector3(1.5, 1.6, 6.5)], ["front", Vector3(-1.5, 1.4, -6.5)], ["threeq", Vector3(4.5, 2.2, -4.5)]]
	_place()


func _place() -> void:
	cam.look_at_from_position(views[vi][1], Vector3(0, 0.6, 0))


func _process(_d: float) -> bool:
	frame += 1
	if frame > 12 and frame % 8 == 0:
		var img := get_root().get_texture().get_image()
		img.save_png("/tmp/decals_%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			print("SHOTS DONE")
			return true
		_place()
	return false
