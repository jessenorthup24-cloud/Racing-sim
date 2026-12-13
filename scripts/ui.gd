extends RefCounted
## Shared look: fonts, colours, theme and small widget builders for the menus and HUD.

# ATR Motorsport: night-navy glass over the showroom, barrier-white text and main actions,
# and the logo's racing red used only for selection, progress and focus.
const BG := Color("131722")
const PANEL := Color(0.086, 0.1, 0.137, 0.95)
const PANEL2 := Color("1f2431")
const LINE := Color(1, 1, 1, 0.09)
const TEXT := Color("f2f4f7")
const MUTED := Color("8b929d")
const FAINT := Color("5d636d")
const ACCENT := Color("ee2a35")
const CTA := Color("f2f4f7")
const CTA_TEXT := Color("131722")
const GOOD := Color("3ddc84")
const BAD := Color("ff6b4a")
const GOLD := Color("f2c94c")
const SILVER := Color("c9ced6")
const BRONZE := Color("cd8a57")
const EASE := Tween.EASE_OUT
const TRANS := Tween.TRANS_CUBIC

static var _fonts := {}
static var _focus_sb: StyleBoxFlat
static var pad_mode := false
static var _theme: Theme


static func font(name: String) -> FontFile:
	if _fonts.has(name):
		return _fonts[name]
	var f: FontFile = load("res://assets/fonts/%s.woff2" % name)
	_fonts[name] = f
	return f


static var _display := {}


## One shared font per weight, so a page rebuilt many times reuses it rather than making more.
static func display(weight := 700) -> FontVariation:
	if not _display.has(weight):
		var fv := FontVariation.new()
		fv.base_font = font("barlow-condensed-latin-%d-normal" % weight)
		fv.spacing_glyph = 1
		_display[weight] = fv
	return _display[weight]


static func body(weight := 500) -> FontFile:
	return font("inter-latin-%d-normal" % weight)


static func sb(bg: Color, border: Color = Color(0, 0, 0, 0), radius := 12, bw := 1, pad := Vector4(18, 10, 18, 10)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw if border.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	s.anti_aliasing = true
	s.corner_detail = 8
	return s


## The focus ring: drawn only while a controller is in use (touch hides it again).
static func focus_box() -> StyleBoxFlat:
	if _focus_sb == null:
		_focus_sb = StyleBoxFlat.new()
		_focus_sb.draw_center = false
		_focus_sb.set_border_width_all(2)
		_focus_sb.set_corner_radius_all(12)
		_focus_sb.set_expand_margin_all(3)
		_focus_sb.border_color = Color(ACCENT, 1.0 if pad_mode else 0.0)
		_focus_sb.anti_aliasing = true
	return _focus_sb


static func set_pad_mode(on: bool) -> void:
	pad_mode = on
	focus_box().border_color = Color(ACCENT, 1.0 if on else 0.0)


## First focusable control under a node (for controller navigation).
static func first_focus(n: Node) -> Control:
	if n.is_queued_for_deletion():
		return null
	if n is Control and (n as Control).focus_mode == Control.FOCUS_ALL and (n as Control).is_visible_in_tree() and not (n is BaseButton and (n as BaseButton).disabled):
		return n
	for c in n.get_children():
		var r := first_focus(c)
		if r:
			return r
	return null


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body(500)
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", TEXT)
	t.set_color("font_hover_pressed_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", FAINT)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_font("font", "Button", display(600))
	t.set_font_size("font_size", "Button", 21)
	# secondary actions: a hairline outline that fills a little when touched
	t.set_stylebox("normal", "Button", sb(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.16), 12))
	t.set_stylebox("hover", "Button", sb(Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.22), 12))
	t.set_stylebox("pressed", "Button", sb(Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.3), 12))
	t.set_stylebox("hover_pressed", "Button", sb(Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.3), 12))
	t.set_stylebox("disabled", "Button", sb(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.06), 12))
	t.set_stylebox("focus", "Button", focus_box())
	t.set_stylebox("focus", "CheckButton", focus_box())
	t.set_stylebox("focus", "HSlider", focus_box())
	t.set_stylebox("panel", "Panel", sb(PANEL, Color(0, 0, 0, 0), 22))
	t.set_stylebox("panel", "PanelContainer", sb(PANEL, Color(0, 0, 0, 0), 22, 0, Vector4(24, 20, 24, 20)))
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	# sliders
	var groove := sb(Color(1, 1, 1, 0.1), Color(0, 0, 0, 0), 2, 0, Vector4(0, 2, 0, 2))
	t.set_stylebox("slider", "HSlider", groove)
	var fill := sb(ACCENT, Color(0, 0, 0, 0), 2, 0, Vector4(0, 2, 0, 2))
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var g := Image.create(28, 28, false, Image.FORMAT_RGBA8)
	g.fill(Color(0, 0, 0, 0))
	for y in 28:
		for x in 28:
			var d := Vector2(x - 13.5, y - 13.5).length()
			if d < 10.5:
				g.set_pixel(x, y, Color.WHITE if d < 9.0 else Color(1, 1, 1, 10.5 - d))
	var gt := ImageTexture.create_from_image(g)
	t.set_icon("grabber", "HSlider", gt)
	t.set_icon("grabber_highlight", "HSlider", gt)
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	var on_t := _switch_tex(true)
	var off_t := _switch_tex(false)
	for ic in ["checked", "checked_mirrored"]:
		t.set_icon(ic, "CheckButton", on_t)
	for ic in ["unchecked", "unchecked_mirrored"]:
		t.set_icon(ic, "CheckButton", off_t)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(st, "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", sb(Color(1, 1, 1, 0.0), Color(0, 0, 0, 0), 3, 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("grabber", "VScrollBar", sb(Color(1, 1, 1, 0.16), Color(0, 0, 0, 0), 3, 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("grabber_highlight", "VScrollBar", sb(Color(1, 1, 1, 0.28), Color(0, 0, 0, 0), 3, 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("scroll", "HScrollBar", sb(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 3, 0, Vector4(0, 2, 0, 2)))
	t.set_stylebox("grabber", "HScrollBar", sb(Color(1, 1, 1, 0.18), Color(0, 0, 0, 0), 3, 0, Vector4(0, 2, 0, 2)))
	_theme = t
	return t


## Style every state of a button so a selection shows even while a finger still "hovers" it
## (touch screens leave the last tapped button in the hover state).
static func paint(b: Button, selected: bool, sel_bg: Color = CTA, radius := 10, pad := Vector4(12, 6, 12, 6), sel_font: Color = CTA_TEXT,
		off_bg: Color = Color(1, 1, 1, 0.0), off_border: Color = Color(0, 0, 0, 0), off_font: Color = MUTED, sel_border: Color = Color(0, 0, 0, 0)) -> void:
	var states := ["normal", "hover", "pressed", "hover_pressed", "disabled"]
	var fonts := ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]
	b.add_theme_stylebox_override("focus", focus_box())
	if selected:
		var on := sb(sel_bg, sel_border, radius, 2 if sel_border.a > 0.0 else 0, pad)
		for st in states:
			b.add_theme_stylebox_override(st, on)
		for fc in fonts:
			b.add_theme_color_override(fc, sel_font)
	else:
		var bw := 1 if off_border.a > 0.0 else 0
		b.add_theme_stylebox_override("normal", sb(off_bg, off_border, radius, bw, pad))
		b.add_theme_stylebox_override("hover", sb(Color(1, 1, 1, maxf(off_bg.a, 0.0) + 0.04), off_border, radius, bw, pad))
		b.add_theme_stylebox_override("pressed", sb(Color(1, 1, 1, maxf(off_bg.a, 0.0) + 0.1), off_border, radius, bw, pad))
		b.add_theme_stylebox_override("hover_pressed", sb(Color(1, 1, 1, maxf(off_bg.a, 0.0) + 0.1), off_border, radius, bw, pad))
		b.add_theme_stylebox_override("disabled", sb(off_bg, off_border, radius, bw, pad))
		b.add_theme_color_override("font_color", off_font)
		b.add_theme_color_override("font_hover_color", TEXT)
		b.add_theme_color_override("font_pressed_color", TEXT)
		b.add_theme_color_override("font_hover_pressed_color", TEXT)
		b.add_theme_color_override("font_focus_color", off_font)
	press_fx(b)


## A touch squeezes the control slightly and lets it spring back: the response a finger expects.
static func press_fx(c: Control, amount := 0.965) -> void:
	if c.has_meta("press_fx") or not (c is BaseButton):
		return
	c.set_meta("press_fx", true)
	var b := c as BaseButton
	b.button_down.connect(func():
		c.pivot_offset = c.size * 0.5
		var tw := c.create_tween()
		tw.tween_property(c, "scale", Vector2.ONE * amount, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT))
	b.button_up.connect(func():
		c.pivot_offset = c.size * 0.5
		var tw := c.create_tween()
		tw.tween_property(c, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))


static func _switch_tex(on: bool) -> ImageTexture:
	var w := 56
	var h := 32
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var track_col := ACCENT if on else Color("3a3f4a")
	var r := h * 0.5
	var knob := Vector2(w - r, r) if on else Vector2(r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			# capsule distance
			var cx := clampf(p.x, r, w - r)
			var d := p.distance_to(Vector2(cx, r))
			var a := clampf(r - d, 0.0, 1.0)
			var col := Color(track_col, a)
			var dk := p.distance_to(knob)
			var ka := clampf(r - 3.0 - dk, 0.0, 1.0)
			col = col.lerp(Color(1, 1, 1, 1), ka)
			col.a = maxf(a, ka)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func label(text: String, size := 18, color := TEXT, f: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if f:
		l.add_theme_font_override("font", f)
	l.horizontal_alignment = align
	return l


static func heading(text: String, size := 40) -> Label:
	return label(text.to_upper(), size, TEXT, display(700))


## Small secondary label: sentence case, quiet.
static func caps(text: String, size := 14, color := MUTED) -> Label:
	return label(text, size + 1, color, body(500))


## Primary: solid barrier white. Secondary: the outlined theme button.
static func button(text: String, cb: Callable, primary := false, min_w := 0.0, h := 54.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, h)
	if primary:
		b.add_theme_stylebox_override("normal", sb(CTA, Color(0, 0, 0, 0), 12))
		b.add_theme_stylebox_override("hover", sb(Color("ffffff"), Color(0, 0, 0, 0), 12))
		b.add_theme_stylebox_override("pressed", sb(Color("d9dce1"), Color(0, 0, 0, 0), 12))
		b.add_theme_stylebox_override("hover_pressed", sb(Color("d9dce1"), Color(0, 0, 0, 0), 12))
		for fc in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(fc, CTA_TEXT)
	b.pressed.connect(func():
		_click()
		cb.call())
	press_fx(b)
	return b


static func _click() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var a := tree.root.get_node_or_null("Sfx")
	if a:
		a.ui("cabin", "button_press", -10.0)


static func panel(pad := Vector4(22, 18, 22, 18), bg := PANEL, radius := 18) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(bg, Color(0, 0, 0, 0), radius, 0, pad))
	return p


static func hbox(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func spacer(w := 0.0, h := 0.0, expand := false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func rule(color := LINE) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1)
	return r


## Labelled horizontal bar 0..1 with an optional preview value (upgrade gain shown in accent).
static func stat_bar(name: String, value: float, preview := -1.0, w := 260.0) -> Control:
	var v := vbox(4)
	var top := hbox()
	top.add_child(caps(name, 12))
	v.add_child(top)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(w, 4)
	bar.draw.connect(func():
		var r := Rect2(Vector2.ZERO, bar.size)
		bar.draw_rect(r, Color(1, 1, 1, 0.1))
		if preview > value:
			bar.draw_rect(Rect2(0, 0, r.size.x * clampf(preview, 0, 1), r.size.y), ACCENT)
		bar.draw_rect(Rect2(0, 0, r.size.x * clampf(value, 0, 1), r.size.y), TEXT))
	v.add_child(bar)
	return v


static func class_badge(cls: Dictionary, pi_v: int, size := 18) -> Control:
	var p := PanelContainer.new()
	var s := sb(Color(0, 0, 0, 0), cls.color, 6, 2, Vector4(0, 0, 0, 0))
	p.add_theme_stylebox_override("panel", s)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	var a := PanelContainer.new()
	a.add_theme_stylebox_override("panel", sb(cls.color, Color(0, 0, 0, 0), 4, 0, Vector4(8, 0, 8, 0)))
	var al := label(cls.id, size, BG, display(700), HORIZONTAL_ALIGNMENT_CENTER)
	a.add_child(al)
	h.add_child(a)
	var bl := label(str(pi_v), size, TEXT, display(600), HORIZONTAL_ALIGNMENT_CENTER)
	bl.custom_minimum_size = Vector2(size * 2.4, 0)
	h.add_child(bl)
	p.add_child(h)
	return p


## Car rarity (update 70, Jesse): how special a car is among the cars of its class, so it never
## repeats the class letter. Every car card takes its rarity's colour: a tinted card, a border,
## a glow under the car and the word itself.
const RARITIES := [
	{"name": "Common", "color": Color("a3abb6")},
	{"name": "Uncommon", "color": Color("43c95f")},
	{"name": "Rare", "color": Color("3f8cff")},
	{"name": "Epic", "color": Color("b15cff")},
	{"name": "Legendary", "color": Color("ffa31f")},
]


static func rarity(r: int) -> Dictionary:
	return RARITIES[clampi(r, 0, RARITIES.size() - 1)]


## The card's own colour: dark, tinted towards the rarity, with a rarity border that is brighter
## and thicker on the car picked.
static func rarity_box(r: int, selected := false, radius := 12) -> StyleBoxFlat:
	var col: Color = rarity(r).color
	var bg := BG.lerp(col, 0.16 + 0.04 * r)
	bg.a = 0.94
	if selected:
		bg = BG.lerp(col, 0.3)
		bg.a = 0.97
	var border := col.lightened(0.25) if selected else Color(col, 0.75)
	return sb(bg, border, radius, 3 if selected else 2, Vector4(0, 0, 0, 0))


static func rarity_paint(b: Button, r: int, selected := false, radius := 12) -> void:
	var on := rarity_box(r, selected, radius)
	var hov := rarity_box(r, true, radius)
	b.add_theme_stylebox_override("focus", focus_box())
	b.add_theme_stylebox_override("normal", on)
	b.add_theme_stylebox_override("disabled", on)
	b.add_theme_stylebox_override("hover", hov if not selected else on)
	b.add_theme_stylebox_override("pressed", hov)
	b.add_theme_stylebox_override("hover_pressed", hov)
	press_fx(b)


## A glow of the rarity's colour rising from the bottom of a card, behind the car picture.
static func rarity_glow(r: int, strength := 1.0) -> TextureRect:
	var col: Color = rarity(r).color
	var g := Gradient.new()
	g.set_color(0, Color(col, 0.0))
	g.set_color(1, Color(col, (0.22 + 0.07 * r) * strength))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 1.0)
	gt.width = 4
	gt.height = 64
	var tr := TextureRect.new()
	tr.texture = gt
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.offset_left = 2
	tr.offset_right = -2
	tr.offset_bottom = -2
	tr.offset_top = 2
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## The rarity as a word on a filled pill, for name rows.
static func rarity_tag(r: int, size := 13) -> Control:
	var col: Color = rarity(r).color
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(col, Color(0, 0, 0, 0), 6, 0, Vector4(8, 1, 8, 1)))
	p.add_child(label(str(rarity(r).name).to_upper(), size, BG, display(700), HORIZONTAL_ALIGNMENT_CENTER))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


const USE_TAGS := {
	"speed": {"name": "Top speed", "color": Color("ff6b5a"), "desc": "top speed is its best stat for its class, so it shines on long straights and in the half mile"},
	"accel": {"name": "Acceleration", "color": Color("ffb14a"), "desc": "pulling power once rolling is its best stat for its class, so it shines in drag races and out of slow bends"},
	"traction": {"name": "Traction", "color": Color("6fe08a"), "desc": "getting the power down off the line is its best stat for its class, so it launches and exits bends well"},
	"handling": {"name": "Handling", "color": Color("6fb7ff"), "desc": "grip in bends is its best stat for its class, so it shines on circuits and twisty routes"},
	"balanced": {"name": "Balanced", "color": Color("b9c0cc"), "desc": "no stat stands out for its class, so it is about even in a straight line and in bends"},
}

## A car's strongest stat for its class (update 99), as an outlined pill beside its rarity.
static func use_tag(kind: String, size := 13) -> Control:
	var t: Dictionary = USE_TAGS.get(kind, USE_TAGS.handling)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(Color(t.color, 0.12), t.color, 6, 1, Vector4(8, 0, 8, 0)))
	p.add_child(label(str(t.name).to_upper(), size, t.color, display(700), HORIZONTAL_ALIGNMENT_CENTER))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func money(n: int, size := 22, color := TEXT) -> Label:
	return label("$" + preload("res://scripts/game.gd").fmt_money(n), size, color, display(600))


static func fade_in(c: CanvasItem, t := 0.22, delay := 0.0) -> void:
	c.modulate.a = 0.0
	var tw := c.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(c, "modulate:a", 1.0, t).set_trans(TRANS).set_ease(EASE)


## Fade in while gliding a short way into place. For controls that are not laid out by a
## container (a container would overwrite the position).
static func slide_in(c: Control, from := Vector2(18, 0), t := 0.32, delay := 0.0) -> void:
	var to := c.position
	c.position = to + from
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "position", to, t).set_trans(TRANS).set_ease(EASE).set_delay(delay)
	tw.tween_property(c, "modulate:a", 1.0, t * 0.8).set_trans(TRANS).set_ease(EASE).set_delay(delay)


## Reveal the children of a container one after another (fade only, the container owns layout).
static func stagger(box: Node, step := 0.04, t := 0.26, delay := 0.0) -> void:
	var i := 0
	for c in box.get_children():
		if c is CanvasItem:
			fade_in(c, t, delay + i * step)
			i += 1


## Count a money or number label from one value to another.
static func count_to(l: Label, from: float, to: float, fmt: Callable, t := 0.6) -> void:
	var tw := l.create_tween()
	tw.tween_method(func(x: float): l.text = fmt.call(x), from, to, t).set_trans(Tween.TRANS_QUART).set_ease(EASE)
