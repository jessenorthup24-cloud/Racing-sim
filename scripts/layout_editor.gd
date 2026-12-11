extends CanvasLayer
## Button layout (build 16): drag the on-screen driving buttons where they suit your hands and
## set each one's size. Saved as settings.touch_layout (centre as a share of the screen, size
## factor); Reset goes back to the standard layout. Opened from Settings, in the menus or paused.

const UI = preload("res://scripts/ui.gd")
const Hud = preload("res://scripts/hud.gd")

var game
var root: Control
var pads := {}       # name -> Control
var lay := {}        # name -> {x, y, s}
var sel := ""
var sel_l: Label
var size_s: HSlider
var _k := 1.0
var _quiet := false


static func open(tree: SceneTree, g) -> Node:
	var e := new()
	e.game = g
	tree.root.add_child(e)
	return e


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_k = [0.86, 1.0, 1.16][int(game.setting("touch_size"))]
	lay = (game.setting("touch_layout") as Dictionary).duplicate(true)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.07, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bg)
	# a faint road and horizon, so the buttons are placed over something like the race view
	var scene := Control.new()
	scene.set_anchors_preset(Control.PRESET_FULL_RECT)
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.draw.connect(func():
		var vs := scene.size
		var hz := vs.y * 0.42
		scene.draw_line(Vector2(0, hz), Vector2(vs.x, hz), Color(1, 1, 1, 0.08), 2.0)
		scene.draw_colored_polygon(PackedVector2Array([Vector2(vs.x * 0.47, hz), Vector2(vs.x * 0.53, hz), Vector2(vs.x * 0.9, vs.y), Vector2(vs.x * 0.1, vs.y)]), Color(1, 1, 1, 0.04)))
	root.add_child(scene)
	_build_pads()
	_build_panel()


func _build_pads() -> void:
	for n in pads:
		pads[n].queue_free()
	pads.clear()
	var vs := root.get_viewport_rect().size
	var rects: Dictionary = Hud.pad_rects(game, vs, Hud.pads_in_use(game), false)
	for n in rects:
		var r: Rect2 = rects[n]
		if lay.has(n):
			var e: Dictionary = lay[n]
			var sz: Vector2 = _base(n) * float(e.s)
			r = Rect2(Vector2(float(e.x) * vs.x, float(e.y) * vs.y) - sz * 0.5, sz)
		var c := Control.new()
		c.position = r.position
		c.size = r.size
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		var nm: String = n
		c.draw.connect(func():
			Hud.draw_pad(c, nm, nm == sel)
			if nm == sel:
				c.draw_style_box(UI.sb(Color(0, 0, 0, 0), UI.ACCENT, 22, 3), Rect2(Vector2.ZERO, c.size)))
		c.gui_input.connect(func(ev): _pad_input(nm, ev))
		root.add_child(c)
		pads[n] = c
	# the panel stays on top of the buttons
	var p := root.get_node_or_null("Panel")
	if p:
		root.move_child(p, -1)


## The button's size at factor 1: its standard size under the Touch size setting.
func _base(n: String) -> Vector2:
	return (Hud.PAD_DEFAULTS[n][0] as Rect2).size * _k


func _pad_input(n: String, ev: InputEvent) -> void:
	var c: Control = pads[n]
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
		_select(n)
	elif ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		if sel != n:
			_select(n)
		var vs := root.get_viewport_rect().size
		c.position = (c.position + ev.relative).clamp(Vector2.ZERO, vs - c.size)
		_store(n)


func _store(n: String) -> void:
	var c: Control = pads[n]
	var vs := root.get_viewport_rect().size
	var mid := c.position + c.size * 0.5
	lay[n] = {"x": mid.x / vs.x, "y": mid.y / vs.y, "s": c.size.x / _base(n).x}


func _select(n: String) -> void:
	sel = n
	for k in pads:
		pads[k].queue_redraw()
	sel_l.text = Hud.PAD_NAMES.get(n, n)
	_quiet = true
	size_s.editable = true
	size_s.value = pads[n].size.x / _base(n).x
	_quiet = false


func _resize(s: float) -> void:
	if _quiet or sel == "":
		return
	var c: Control = pads[sel]
	var vs := root.get_viewport_rect().size
	var mid := c.position + c.size * 0.5
	c.size = _base(sel) * s
	c.position = (mid - c.size * 0.5).clamp(Vector2.ZERO, vs - c.size)
	c.queue_redraw()
	_store(sel)


func _build_panel() -> void:
	var p := UI.panel(Vector4(22, 14, 22, 14), Color(0.09, 0.095, 0.12, 0.97), 18)
	p.name = "Panel"
	p.set_anchors_preset(Control.PRESET_CENTER_TOP)
	p.position = Vector2(-330, 18)
	p.custom_minimum_size = Vector2(660, 0)
	root.add_child(p)
	var v := UI.vbox(8)
	p.add_child(v)
	v.add_child(UI.label("Button layout", 26, UI.TEXT, UI.display(700)))
	var hint := UI.label("Drag a button to move it. Tap one to pick it, then set its size.", 14, UI.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(hint)
	var h := UI.hbox(12)
	sel_l = UI.label("Pick a button", 16, UI.TEXT, UI.body(600))
	sel_l.custom_minimum_size = Vector2(120, 0)
	h.add_child(sel_l)
	size_s = HSlider.new()
	size_s.min_value = 0.6
	size_s.max_value = 1.6
	size_s.step = 0.02
	size_s.value = 1.0
	size_s.editable = false
	size_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_s.custom_minimum_size = Vector2(200, 32)
	size_s.value_changed.connect(_resize)
	h.add_child(size_s)
	v.add_child(h)
	var row := UI.hbox(10)
	row.add_child(UI.button("Reset", reset, false, 110, 44))
	row.add_child(UI.spacer(0, 0, true))
	row.add_child(UI.button("Cancel", close, false, 110, 44))
	row.add_child(UI.button("Save", save, true, 130, 44))
	v.add_child(row)


## Back to the standard layout (saved when you press Save).
func reset() -> void:
	lay = {}
	sel = ""
	sel_l.text = "Pick a button"
	size_s.editable = false
	_build_pads()


func save() -> void:
	game.set_setting("touch_layout", lay.duplicate(true))
	get_tree().call_group("hud", "reload_settings")
	close()


func close() -> void:
	queue_free()


func _input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
