extends RefCounted
## Shared look: fonts, colours, theme and small widget builders for the menus and HUD.

const BG := Color("0b0c0f")
const PANEL := Color(0.075, 0.082, 0.1, 0.94)
const PANEL2 := Color("1a1d24")
const LINE := Color("2b2f38")
const TEXT := Color("f3f3f1")
const MUTED := Color("8d939e")
const ACCENT := Color("ff5a36")
const GOOD := Color("3ddc97")
const BAD := Color("ff4d5e")
const GOLD := Color("e8c468")
const SILVER := Color("c9ced6")
const BRONZE := Color("cd8a57")

static var _fonts := {}
static var _theme: Theme


static func font(name: String) -> FontFile:
	if _fonts.has(name):
		return _fonts[name]
	var f: FontFile = load("res://assets/fonts/%s.woff2" % name)
	_fonts[name] = f
	return f


static func display(weight := 700) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = font("barlow-condensed-latin-%d-normal" % weight)
	fv.spacing_glyph = 1
	return fv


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


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body(500)
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", MUTED * Color(1, 1, 1, 0.6))
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_font("font", "Button", display(600))
	t.set_font_size("font_size", "Button", 22)
	t.set_stylebox("normal", "Button", sb(PANEL2, LINE))
	t.set_stylebox("hover", "Button", sb(PANEL2.lightened(0.05), Color("454b57")))
	t.set_stylebox("pressed", "Button", sb(ACCENT.darkened(0.25), ACCENT))
	t.set_stylebox("disabled", "Button", sb(PANEL2.darkened(0.2), LINE))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("panel", "Panel", sb(PANEL, LINE, 18))
	t.set_stylebox("panel", "PanelContainer", sb(PANEL, LINE, 18, 1, Vector4(22, 18, 22, 18)))
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	# sliders
	var groove := sb(Color("2a2e37"), Color(0, 0, 0, 0), 4, 0, Vector4(0, 3, 0, 3))
	t.set_stylebox("slider", "HSlider", groove)
	var fill := sb(ACCENT, Color(0, 0, 0, 0), 4, 0, Vector4(0, 3, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var g := Image.create(28, 28, false, Image.FORMAT_RGBA8)
	g.fill(Color(0, 0, 0, 0))
	for y in 28:
		for x in 28:
			var d := Vector2(x - 13.5, y - 13.5).length()
			if d < 12.5:
				g.set_pixel(x, y, Color.WHITE if d < 11.0 else Color(1, 1, 1, 12.5 - d))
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
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		t.set_stylebox(st, "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", sb(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 3, 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("grabber", "VScrollBar", sb(Color(1, 1, 1, 0.18), Color(0, 0, 0, 0), 3, 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("scroll", "HScrollBar", sb(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 3, 0, Vector4(0, 2, 0, 2)))
	t.set_stylebox("grabber", "HScrollBar", sb(Color(1, 1, 1, 0.18), Color(0, 0, 0, 0), 3, 0, Vector4(0, 2, 0, 2)))
	_theme = t
	return t


## Style every state of a button so a selection shows even while a finger still "hovers" it
## (touch screens leave the last tapped button in the hover state).
static func paint(b: Button, selected: bool, sel_bg: Color = ACCENT, radius := 10, pad := Vector4(12, 6, 12, 6), sel_font: Color = Color.WHITE,
		off_bg: Color = Color(1, 1, 1, 0.04), off_border: Color = LINE, off_font: Color = MUTED, sel_border: Color = Color(0, 0, 0, 0)) -> void:
	var states := ["normal", "hover", "pressed", "hover_pressed", "disabled"]
	var fonts := ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if selected:
		var on := sb(sel_bg, sel_border, radius, 2 if sel_border.a > 0.0 else 0, pad)
		for st in states:
			b.add_theme_stylebox_override(st, on)
		for fc in fonts:
			b.add_theme_color_override(fc, sel_font)
	else:
		b.add_theme_stylebox_override("normal", sb(off_bg, off_border, radius, 1, pad))
		b.add_theme_stylebox_override("hover", sb(off_bg.lightened(0.04) if off_bg.a > 0.0 else Color(1, 1, 1, 0.05), off_border.lightened(0.2), radius, 1, pad))
		b.add_theme_stylebox_override("pressed", sb(sel_bg.darkened(0.25), sel_bg, radius, 1, pad))
		b.add_theme_stylebox_override("hover_pressed", sb(sel_bg.darkened(0.25), sel_bg, radius, 1, pad))
		b.add_theme_stylebox_override("disabled", sb(off_bg, off_border, radius, 1, pad))
		b.add_theme_color_override("font_color", off_font)
		b.add_theme_color_override("font_hover_color", TEXT)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_focus_color", off_font)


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


static func caps(text: String, size := 14, color := MUTED) -> Label:
	var l := label(text.to_upper(), size, color, body(600))
	return l


static func button(text: String, cb: Callable, primary := false, min_w := 0.0, h := 54.0) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.custom_minimum_size = Vector2(min_w, h)
	if primary:
		b.add_theme_stylebox_override("normal", sb(ACCENT, Color(0, 0, 0, 0)))
		b.add_theme_stylebox_override("hover", sb(ACCENT.lightened(0.08), Color(0, 0, 0, 0)))
		b.add_theme_stylebox_override("pressed", sb(ACCENT.darkened(0.2), Color(0, 0, 0, 0)))
		b.add_theme_color_override("font_color", Color.WHITE)
	b.pressed.connect(func():
		_click()
		cb.call())
	return b


static func _click() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var a := tree.root.get_node_or_null("Sfx")
	if a:
		a.ui("cabin", "button_press", -10.0)


static func panel(pad := Vector4(22, 18, 22, 18), bg := PANEL, radius := 18) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(bg, LINE, radius, 1, pad))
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
	bar.custom_minimum_size = Vector2(w, 6)
	bar.draw.connect(func():
		var r := Rect2(Vector2.ZERO, bar.size)
		bar.draw_rect(r, Color(1, 1, 1, 0.08))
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


static func money(n: int, size := 22, color := TEXT) -> Label:
	return label("$" + preload("res://scripts/game.gd").fmt_money(n), size, color, display(600))


static func fade_in(c: CanvasItem, t := 0.22) -> void:
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", 1.0, t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
