extends RefCounted
## Trophy cards (build 142): how a card looks, front and back, and the unlock moment in the menu.
##
## A card is drawn at SIZE and scaled for the album and the reveal. The front is a collectible
## trading card with no car name on it (Jesse, build 142: safe from trademarks): the rarity's
## colour for the frame, a plain description of the vehicle and the card number, the year and
## country, the picture in a rounded window with the rarity and the cash it paid, the trophy that
## earned it and a fact about the engineering or racing era. Epic and Legendary cards get a moving foil
## shine when shown large. The back is the ATR card back with a frame in the rarity's colour (in
## the reveal it hints at what's coming before the flip); a locked card shows its back with the
## trophy, how far along it is and what it pays.
##
## Reveal: the screen dims, the card slides up face down with light rays behind it, flips over
## with a flash and a burst of confetti, and the reward shows underneath. Tap (or Collect) and it
## flies to the Trophies button; the next card follows.

const UI = preload("res://scripts/ui.gd")
const GameS = preload("res://scripts/game.gd")

const SIZE := Vector2(300, 450)
const ART := Vector2(272, 178)   # the picture window (tools/gen_trophies.py crops to this shape)

const ROUND_SHADER := """
shader_type canvas_item;
uniform vec2 size = vec2(272.0, 178.0);
uniform float radius = 10.0;
void fragment() {
	vec2 p = UV * size;
	vec2 q = abs(p - size * 0.5) - (size * 0.5 - vec2(radius));
	float d = length(max(q, 0.0)) - radius;
	COLOR = texture(TEXTURE, UV);
	COLOR.a *= clamp(0.5 - d, 0.0, 1.0);
}
"""

const SHINE_SHADER := """
shader_type canvas_item;
render_mode blend_add;
uniform float strength = 0.22;
uniform vec2 size = vec2(300.0, 450.0);
uniform float radius = 18.0;
void fragment() {
	vec2 uv = UV;
	float t = fract(TIME * 0.28);
	float d = uv.x * 0.75 + uv.y * 0.65 - (t * 2.8 - 0.7);
	float band = exp(-d * d * 70.0);
	vec3 rainbow = 0.5 + 0.5 * cos(6.28318 * (uv.x * 0.9 + uv.y * 0.6 + TIME * 0.12 + vec3(0.0, 0.33, 0.67)));
	vec2 p = uv * size;
	vec2 q = abs(p - size * 0.5) - (size * 0.5 - vec2(radius));
	float m = clamp(0.5 - (length(max(q, 0.0)) - radius), 0.0, 1.0);
	COLOR = vec4((rainbow * band * strength + rainbow * 0.03) * m, 1.0);
}
"""

const RAYS_SHADER := """
shader_type canvas_item;
render_mode blend_add;
uniform vec4 col : source_color = vec4(1.0, 0.8, 0.3, 1.0);
void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p);
	float a = atan(p.y, p.x);
	float rays = pow(0.5 + 0.5 * sin(a * 12.0 + TIME * 0.6), 5.0);
	float fall = smoothstep(0.5, 0.06, r);
	float glow = smoothstep(0.42, 0.0, r);
	COLOR = vec4(col.rgb * (rays * 0.55 * fall + glow * 0.5) * col.a, 1.0);
}
"""

static var _round_mat: ShaderMaterial
static var _shine_shader: Shader
static var _back_tex: ImageTexture


static func color(c: Dictionary) -> Color:
	return UI.rarity(int(c.get("rarity", 0))).color


static func _round() -> ShaderMaterial:
	if _round_mat == null:
		var sh := Shader.new()
		sh.code = ROUND_SHADER
		_round_mat = ShaderMaterial.new()
		_round_mat.shader = sh
	return _round_mat


static func _box(bg: Color, border: Color, pad := Vector4(10, 7, 10, 7), radius := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(bg, border, radius, 1, pad))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func _wrap(text: String, size: int, col: Color, f: Font = null) -> Label:
	var l := UI.label(text, size, col, f)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## The card's face. `shine` adds the moving foil on Epic and Legendary cards (large cards only:
## it's a shader running every frame).
static func front(c: Dictionary, shine := false) -> Control:
	var col := color(c)
	var rar := int(c.get("rarity", 0))
	var root := Control.new()
	root.custom_minimum_size = SIZE
	root.size = SIZE
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	var bg := UI.BG.lerp(col, 0.14 + 0.03 * rar)
	var sbx := UI.sb(bg, col, 18, 4, Vector4(12, 10, 12, 8))
	sbx.border_color = col.lightened(0.1)
	sbx.shadow_color = Color(0, 0, 0, 0.45)
	sbx.shadow_size = 10
	sbx.shadow_offset = Vector2(0, 5)
	card.add_theme_stylebox_override("panel", sbx)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(card)
	var v := UI.vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	# name and number
	var h := UI.hbox(6)
	var nl := UI.label(str(c.title), 21, UI.TEXT, UI.display(700))
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.clip_text = true
	h.add_child(nl)
	var num := UI.label("#%02d" % int(c.n), 15, col.lightened(0.25), UI.display(700))
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(num)
	v.add_child(h)
	v.add_child(UI.label("%s  •  %s" % [c.year, c.origin], 13, Color(UI.TEXT, 0.66), UI.body(600)))
	# the picture, with the rarity and the reward on its lower edge
	var art := Control.new()
	art.custom_minimum_size = ART
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := TextureRect.new()
	tr.texture = load(str(c.art))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.material = _round()
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(tr)
	var edge := Panel.new()
	var esb := UI.sb(Color(0, 0, 0, 0), col.lightened(0.2), 10, 2, Vector4.ZERO)
	esb.draw_center = false
	edge.add_theme_stylebox_override("panel", esb)
	edge.set_anchors_preset(Control.PRESET_FULL_RECT)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(edge)
	var tag := UI.rarity_tag(rar, 11)
	tag.position = Vector2(8, ART.y - 26)
	art.add_child(tag)
	var pay := _box(UI.GOLD, Color(0, 0, 0, 0), Vector4(8, 1, 8, 1), 6)
	pay.add_child(UI.label("$" + GameS.fmt_money(int(c.reward)), 12, UI.CTA_TEXT, UI.display(700)))
	pay.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	pay.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pay.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pay.offset_right = -8
	pay.offset_bottom = -8
	art.add_child(pay)
	v.add_child(art)
	# the trophy
	var tb := _box(Color(0, 0, 0, 0.3), Color(UI.GOLD, 0.22))
	var tv := UI.vbox(1)
	tv.add_child(UI.label("TROPHY", 10, UI.GOLD, UI.display(700)))
	tv.add_child(_wrap(str(c.text), 13, UI.TEXT, UI.body(600)))
	tb.add_child(tv)
	v.add_child(tb)
	# the Easter egg
	var fb := _box(Color(0, 0, 0, 0.22), Color(col, 0.25))
	fb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var fv := UI.vbox(2)
	fv.add_child(UI.label("DID YOU KNOW?", 10, col.lightened(0.3), UI.display(700)))
	fv.add_child(_wrap(str(c.fact), 12, Color(UI.TEXT, 0.86), UI.body(500)))
	fb.add_child(fv)
	v.add_child(fb)
	# footer
	var fh := UI.hbox(6)
	fh.add_child(UI.label("ATR MOTORSPORT  ·  TROPHY SERIES 1", 9, Color(UI.TEXT, 0.4), UI.display(600)))
	fh.add_child(UI.spacer(0, 0, true))
	fh.add_child(UI.label("%02d / 50" % int(c.n), 9, Color(UI.TEXT, 0.4), UI.display(600)))
	v.add_child(fh)
	if shine and rar >= 3:
		var sh := ColorRect.new()
		if _shine_shader == null:
			_shine_shader = Shader.new()
			_shine_shader.code = SHINE_SHADER
		var m := ShaderMaterial.new()
		m.shader = _shine_shader
		m.set_shader_parameter("strength", 0.2 if rar == 3 else 0.3)
		sh.material = m
		sh.set_anchors_preset(Control.PRESET_FULL_RECT)
		sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(sh)
	return root


## The diagonal weave on the card back, made once.
static func _weave() -> ImageTexture:
	if _back_tex == null:
		var w := 150
		var hh := 225
		var img := Image.create(w, hh, false, Image.FORMAT_RGBA8)
		for y in hh:
			for x in w:
				var band := ((x + y) / 5) % 2
				var cross := ((x - y + 1000) / 5) % 2
				var k := 0.05 + 0.035 * band + 0.02 * cross
				var dx := (float(x) / w - 0.5) * 2.0
				var dy := (float(y) / hh - 0.5) * 2.0
				k *= clampf(1.15 - 0.45 * (dx * dx + dy * dy), 0.3, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, k))
		_back_tex = ImageTexture.create_from_image(img)
	return _back_tex


## The card back. With `lock` ({"value", "target", "prog"}) it is a card still to be earned: a
## question mark, the trophy, how far along and the reward. Without it, the plain back (reveal).
static func back(c: Dictionary, lock := {}) -> Control:
	var col := color(c)
	var root := Control.new()
	root.custom_minimum_size = SIZE
	root.size = SIZE
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := Panel.new()
	var sbx := UI.sb(Color("0d1019"), col if lock.is_empty() else Color(col, 0.55), 18, 4, Vector4.ZERO)
	sbx.shadow_color = Color(0, 0, 0, 0.45)
	sbx.shadow_size = 10
	sbx.shadow_offset = Vector2(0, 5)
	card.add_theme_stylebox_override("panel", sbx)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(card)
	var wv := TextureRect.new()
	wv.texture = _weave()
	wv.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wv.stretch_mode = TextureRect.STRETCH_SCALE
	wv.position = Vector2(12, 12)
	wv.size = SIZE - Vector2(24, 24)
	wv.modulate = col.lerp(Color.WHITE, 0.35)
	wv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wv)
	var inner := Panel.new()
	var isb := UI.sb(Color(0, 0, 0, 0), Color(col, 0.45), 12, 2, Vector4.ZERO)
	isb.draw_center = false
	inner.add_theme_stylebox_override("panel", isb)
	inner.position = Vector2(12, 12)
	inner.size = SIZE - Vector2(24, 24)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(inner)
	var v := UI.vbox(8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.position = Vector2(26, 26)
	v.size = SIZE - Vector2(52, 52)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(v)
	if lock.is_empty():
		var logo := TextureRect.new()
		logo.texture = load("res://assets/ui/atr_logo.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 86)
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(logo)
		v.add_child(UI.label("TROPHY CARD", 22, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER))
		v.add_child(UI.label("SERIES 1", 12, col.lightened(0.3), UI.display(700), HORIZONTAL_ALIGNMENT_CENTER))
		return root
	var top := UI.hbox(6)
	top.add_child(UI.label("#%02d" % int(c.n), 16, Color(UI.TEXT, 0.55), UI.display(700)))
	top.add_child(UI.spacer(0, 0, true))
	top.add_child(UI.rarity_tag(int(c.rarity), 11))
	v.add_child(top)
	var q := UI.label("?", 120, Color(col, 0.85), UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	q.custom_minimum_size = Vector2(0, 130)
	v.add_child(q)
	v.add_child(UI.label("TROPHY", 11, UI.GOLD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER))
	var t := _wrap(str(c.text), 17, UI.TEXT, UI.body(600))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 8)
	var prog := float(lock.get("prog", 0.0))
	bar.draw.connect(func():
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.1))
		if prog > 0.0:
			bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * prog, bar.size.y)), col))
	v.add_child(bar)
	v.add_child(UI.label("%s of %s" % [GameS.fmt_money(mini(int(lock.get("value", 0)), int(c.target))), GameS.fmt_money(int(c.target))], 13, UI.MUTED, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER))
	var pay := UI.label("Pays $" + GameS.fmt_money(int(c.reward)), 20, UI.GOLD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(pay)
	return root


## A card at a size: a holder that takes up the scaled space in a container.
static func scaled(card: Control, k: float) -> Control:
	var hold := Control.new()
	hold.custom_minimum_size = SIZE * k
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.scale = Vector2(k, k)
	hold.add_child(card)
	return hold


# ------------------------------------------------------------------ confetti
class Confetti extends Control:
	var bits: Array = []
	var t := 0.0
	const LIFE := 4.5

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	## Pieces fired from `at`, spread around `dir` (radians) by `spread`.
	func burst(at: Vector2, dir: float, spread: float, n: int, speed: Vector2, colors: Array) -> void:
		for i in n:
			var a := dir + randf_range(-spread, spread)
			bits.append({"p": at, "v": Vector2(cos(a), sin(a)) * randf_range(speed.x, speed.y),
				"r": randf() * TAU, "s": randf_range(-9.0, 9.0), "z": Vector2(randf_range(7, 13), randf_range(4, 7)),
				"c": colors[randi() % colors.size()], "f": randf_range(5.0, 11.0), "ph": randf() * TAU})

	func _process(delta: float) -> void:
		t += delta
		for b in bits:
			var v: Vector2 = b.v
			v *= maxf(0.0, 1.0 - 1.7 * delta)
			v.y += 760.0 * delta
			v.x += sin(t * 5.0 + float(b.ph)) * 40.0 * delta
			b.v = v
			b.p = (b.p as Vector2) + v * delta
			b.r = float(b.r) + float(b.s) * delta
		queue_redraw()
		if t > LIFE:
			queue_free()

	func _draw() -> void:
		var fade := clampf((LIFE - t) / 1.2, 0.0, 1.0)
		for b in bits:
			var sz: Vector2 = b.z
			var flip := absf(cos(t * float(b.f) + float(b.ph)))
			draw_set_transform(b.p, b.r, Vector2(1.0, maxf(flip, 0.15)))
			var c: Color = b.c
			c.a *= fade
			draw_rect(Rect2(-sz * 0.5, sz), c.darkened(0.25 * (1.0 - flip)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ------------------------------------------------------------------ the unlock moment
class Reveal extends Control:
	const K := 1.2   # card scale on screen
	var queue: Array = []
	var game
	var on_each: Callable   # called with the card id once it's collected
	var on_done: Callable
	var fly_to := Vector2(-1, -1)   # where a collected card flies (the Trophies button)
	var dim: ColorRect
	var rays: ColorRect
	var holder: Control
	var face_back: Control
	var face_front: Control
	var title_l: Label
	var pay_l: Label
	var hint_l: Label
	var collect_b: Button
	var all_b: Button   # with more cards waiting (an old save earns several at once): skip to the album
	var _ready_to_collect := false
	var _busy := false
	var TrophyCardS: GDScript   # this file, for its card builders

	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		TrophyCardS = load("res://scripts/trophy_card.gd")

	func start(g, ids: Array, each: Callable, done: Callable) -> void:
		game = g
		queue = ids.duplicate()
		on_each = each
		on_done = done
		dim = ColorRect.new()
		dim.color = Color(0.01, 0.012, 0.02, 0.88)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dim.modulate.a = 0.0
		add_child(dim)
		dim.create_tween().tween_property(dim, "modulate:a", 1.0, 0.35)
		gui_input.connect(_on_input)
		_next.call_deferred()

	func _sfx(bank: String, n: String, db := -6.0) -> void:
		var s := get_node_or_null("/root/Sfx")
		if s:
			s.ui(bank, n, db)

	func _buzz(ms: int) -> void:
		if game and bool(game.setting("haptics")) and OS.get_name() == "Android":
			Input.vibrate_handheld(ms)

	func _next() -> void:
		if queue.is_empty():
			var tw := create_tween()
			tw.tween_property(dim, "modulate:a", 0.0, 0.3)
			tw.tween_callback(func():
				if on_done.is_valid():
					on_done.call()
				queue_free())
			return
		var id: String = queue.pop_front()
		var c: Dictionary = preload("res://scripts/trophies.gd").def(id)
		if c.is_empty():
			_next()
			return
		set_meta("card", id)
		var col: Color = UI.rarity(int(c.rarity)).color
		var vs := size if size.x > 0 else get_viewport_rect().size
		var center := Vector2(vs.x * 0.5, vs.y * 0.47)
		# light rays behind the card, in the rarity's colour
		rays = ColorRect.new()
		var sh := Shader.new()
		sh.code = RAYS_SHADER
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("col", Color(col.lerp(UI.GOLD, 0.35), 0.9))
		rays.material = m
		rays.size = Vector2(980, 980)
		rays.position = center - rays.size * 0.5
		rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rays.modulate.a = 0.0
		add_child(rays)
		title_l = UI.label("TROPHY UNLOCKED", 18, UI.GOLD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
		title_l.set_anchors_preset(Control.PRESET_TOP_WIDE)
		title_l.offset_top = 14
		title_l.modulate.a = 0.0
		add_child(title_l)
		# the card: a holder that turns about its middle, both faces inside it
		holder = Control.new()
		holder.size = TrophyCardS.SIZE
		holder.pivot_offset = TrophyCardS.SIZE * 0.5
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face_back = TrophyCardS.back(c)
		face_front = TrophyCardS.front(c, true)
		face_front.visible = false
		holder.add_child(face_back)
		holder.add_child(face_front)
		add_child(holder)
		var rest: Vector2 = center - TrophyCardS.SIZE * 0.5
		holder.position = Vector2(rest.x, vs.y + 40)
		holder.scale = Vector2(K, K) * 0.9
		holder.rotation = deg_to_rad(-7)
		pay_l = UI.label("+$" + GameS.fmt_money(int(c.reward)), 34, UI.GOLD, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
		pay_l.set_anchors_preset(Control.PRESET_TOP_WIDE)
		pay_l.offset_top = center.y + TrophyCardS.SIZE.y * K * 0.5 + 6
		pay_l.modulate.a = 0.0
		add_child(pay_l)
		hint_l = UI.label("Tap to add it to your collection", 14, UI.MUTED, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
		hint_l.set_anchors_preset(Control.PRESET_TOP_WIDE)
		hint_l.offset_top = pay_l.offset_top + 44
		hint_l.modulate.a = 0.0
		add_child(hint_l)
		collect_b = UI.button("Collect" if queue.is_empty() else "Next card (%d more)" % queue.size(), _collect, true, 220, 48)
		collect_b.position = Vector2(vs.x - 260, vs.y - 74)
		collect_b.modulate.a = 0.0
		collect_b.disabled = true
		add_child(collect_b)
		all_b = null
		if queue.size() >= 2:
			all_b = UI.button("Collect all (%d)" % (queue.size() + 1), _collect_all, false, 200, 48)
			all_b.position = Vector2(vs.x - 480, vs.y - 74)
			all_b.modulate.a = 0.0
			all_b.disabled = true
			add_child(all_b)
		_busy = true
		_ready_to_collect = false
		_sfx("racing", "boost_pickup", -8.0)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(title_l, "modulate:a", 1.0, 0.4)
		tw.tween_property(rays, "modulate:a", 0.55, 0.6)
		tw.tween_property(holder, "position:y", rest.y, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(holder, "rotation", 0.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(holder, "scale", Vector2(K, K), 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.chain().tween_interval(0.35)
		# a little lift before the turn
		tw.chain().tween_property(holder, "scale", Vector2(K, K) * 1.06, 0.16).set_trans(Tween.TRANS_SINE)
		tw.chain().tween_callback(func(): _sfx("racing", "checkpoint", -6.0))
		tw.chain().tween_property(holder, "scale", Vector2(0.0, K * 1.1), 0.17).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(func(): _flip(c, center))
		tw.chain().tween_property(holder, "scale", Vector2(K, K) * 1.08, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(holder, "scale", Vector2(K, K), 0.25).set_trans(Tween.TRANS_SINE)
		tw.chain().tween_callback(func():
			_busy = false
			_ready_to_collect = true
			collect_b.disabled = false
			if all_b:
				all_b.disabled = false
			if game and game.pad_mode:
				collect_b.grab_focus())
		var tw2 := create_tween()
		tw2.tween_interval(2.4)
		tw2.tween_property(pay_l, "modulate:a", 1.0, 0.3)
		tw2.parallel().tween_property(pay_l, "scale", Vector2.ONE, 0.3).from(Vector2(1.3, 1.3))
		tw2.tween_property(hint_l, "modulate:a", 1.0, 0.3)
		tw2.parallel().tween_property(collect_b, "modulate:a", 1.0, 0.3)
		if all_b:
			tw2.parallel().tween_property(all_b, "modulate:a", 1.0, 0.3)

	func _flip(c: Dictionary, center: Vector2) -> void:
		face_back.visible = false
		face_front.visible = true
		var col: Color = UI.rarity(int(c.rarity)).color
		# a flash over the card
		var fl := ColorRect.new()
		fl.color = Color(1, 1, 1, 0.85)
		fl.size = TrophyCardS.SIZE
		fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(fl)
		var ft := fl.create_tween()
		ft.tween_property(fl, "modulate:a", 0.0, 0.45)
		ft.tween_callback(fl.queue_free)
		rays.create_tween().tween_property(rays, "modulate:a", 1.0, 0.3)
		pay_l.pivot_offset = Vector2(pay_l.size.x * 0.5, 20)
		# confetti from the middle and from both lower corners
		var cf := Confetti.new()
		add_child(cf)
		move_child(cf, holder.get_index())
		var cols := [col, col.lightened(0.35), UI.GOLD, Color.WHITE, UI.ACCENT, Color("3fb0ff"), Color("3ddc84")]
		var vs := size if size.x > 0 else get_viewport_rect().size
		cf.burst(center, -PI * 0.5, PI * 0.9, 120, Vector2(320, 900), cols)
		cf.burst(Vector2(0, vs.y), -PI * 0.3, 0.3, 60, Vector2(700, 1250), cols)
		cf.burst(Vector2(vs.x, vs.y), -PI * 0.7, 0.3, 60, Vector2(700, 1250), cols)
		var front_cf := Confetti.new()   # a few in front of the card too
		add_child(front_cf)
		front_cf.burst(center, -PI * 0.5, PI * 0.8, 35, Vector2(300, 800), cols)
		_sfx("racing", "new_record", -4.0)
		_sfx("racing", "firework_crackle", -10.0)
		_buzz(70)

	func _on_input(event: InputEvent) -> void:
		var tap: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed)
		if tap and _ready_to_collect:
			accept_event()
			_collect()

	func _collect_all() -> void:
		if not _ready_to_collect:
			return
		for id in queue:
			if on_each.is_valid():
				on_each.call(id)
		queue.clear()
		_collect()

	func _collect() -> void:
		if not _ready_to_collect:
			return
		_ready_to_collect = false
		collect_b.disabled = true
		if all_b:
			all_b.disabled = true
		var id := str(get_meta("card", ""))
		_sfx("racing", "cash_in", -6.0)
		var tw := create_tween()
		tw.set_parallel(true)
		var to := fly_to
		if to.x < 0:
			to = Vector2(holder.position.x + TrophyCardS.SIZE.x * 0.5, -TrophyCardS.SIZE.y)
		tw.tween_property(holder, "position", to - TrophyCardS.SIZE * 0.5, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_property(holder, "scale", Vector2(0.12, 0.12), 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_property(holder, "rotation", deg_to_rad(-12), 0.45)
		tw.tween_property(holder, "modulate:a", 0.0, 0.2).set_delay(0.3)
		var parts := [rays, title_l, pay_l, hint_l, collect_b]
		if all_b:
			parts.append(all_b)
		for n in parts:
			tw.tween_property(n, "modulate:a", 0.0, 0.25)
		tw.chain().tween_callback(func():
			for n in parts + [holder]:
				if is_instance_valid(n):
					n.queue_free()
			if on_each.is_valid():
				on_each.call(id)
			_next())

