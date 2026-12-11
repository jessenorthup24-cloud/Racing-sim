extends SceneTree
## Swipe scrolling in the menus: a finger that lands on a car card in the dealer and moves up
## scrolls the list and does not pick the car; a plain tap still picks it. Also swipes the
## quick race page and the garage. Restores the save afterwards.
const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
var stash := {}
var fails := 0


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func check(name: String, ok: bool, info = "") -> void:
	print(("PASS  " if ok else "FAIL  ") + name + ("" if str(info) == "" else "   [" + str(info) + "]"))
	if not ok:
		fails += 1


func _frames(n := 3) -> void:
	for i in n:
		await process_frame


func _mouse(pos: Vector2, pressed = null) -> void:
	var ev: InputEvent
	if pressed == null:
		ev = InputEventMouseMotion.new()
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
	# events arrive in window pixels; the headless window can be smaller than the stretched UI
	var wpos: Vector2 = root.get_final_transform() * pos
	ev.position = wpos
	ev.global_position = wpos
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await process_frame


func _swipe(from: Vector2, dy: float) -> void:
	await _mouse(from, true)
	for i in 12:
		await _mouse(from + Vector2(0, dy * (i + 1) / 12.0))
	await _mouse(from + Vector2(0, dy), false)
	await _frames(4)


func _list(menu) -> ScrollContainer:
	var best: ScrollContainer = null
	for n in menu.content.find_children("*", "ScrollContainer", true, false):
		if (n as ScrollContainer).is_visible_in_tree():
			best = n
	return best


func _run() -> void:
	for svc in [["Game", "res://scripts/game.gd"], ["Sfx", "res://scripts/sfx.gd"], ["Ota", "res://scripts/ota.gd"]]:
		var n: Node = load(svc[1]).new()
		n.name = svc[0]
		root.add_child(n)
	var g = root.get_node("Game")
	await process_frame
	g.give_car(g.starter_choices()[0])
	g.save.starter = true
	g.set_meta("title_done", true)
	var menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(30)
	menu._go("dealer")
	await _frames(30)
	var sc := _list(menu)
	check("dealer has a list to scroll", sc != null and sc.get_v_scroll_bar().max_value > sc.size.y + 50, sc.get_v_scroll_bar().max_value if sc else "")
	var sel0: String = menu.dealer_sel
	var card: Control = null
	for b in sc.find_children("*", "Button", true, false):
		if b.custom_minimum_size == Vector2(158, 128) and b.is_visible_in_tree():
			card = b
			break
	var at := card.get_global_rect().get_center() + Vector2(0, 0)
	# a card further down the list than the first
	for b in sc.find_children("*", "Button", true, false):
		if b.custom_minimum_size == Vector2(158, 128) and b.get_global_rect().get_center().y > at.y + 100 and b.get_global_rect().get_center().y < sc.get_global_rect().end.y - 20:
			at = b.get_global_rect().get_center()
			break
	await _swipe(at, -260.0)
	sc = _list(menu)
	check("swipe up on a card scrolls the dealer", sc.scroll_vertical > 150, sc.scroll_vertical)
	check("the swipe did not pick a car", menu.dealer_sel == sel0, [sel0, menu.dealer_sel])
	await _frames(60)
	var s1 := sc.scroll_vertical
	await _swipe(sc.get_global_rect().get_center(), 200.0)
	check("swipe down scrolls back", sc.scroll_vertical < s1, [s1, sc.scroll_vertical])
	# a tap still picks
	var tap_card: Button = null
	for b in sc.find_children("*", "Button", true, false):
		if b.custom_minimum_size == Vector2(158, 128) and sc.get_global_rect().encloses(b.get_global_rect()):
			tap_card = b
	var tp := tap_card.get_global_rect().get_center()
	await _mouse(tp, true)
	await _mouse(tp, false)
	await _frames(10)
	check("a tap on a card picks it", menu.dealer_sel != sel0, menu.dealer_sel)
	for pg in ["quick", "career", "garage"]:
		menu._go(pg)
		await _frames(30)
		var l := _list(menu)
		if l == null or l.get_v_scroll_bar().max_value <= l.size.y + 20:
			print("SKIP  %s fits without scrolling" % pg)
			continue
		await _swipe(l.get_global_rect().get_center() + Vector2(0, 120), -240.0)
		check("swipe scrolls " + pg, l.scroll_vertical > 100, l.scroll_vertical)
	# build 15: the mirror buttons and the tuning presets in the garage
	var cid: String = g.current()
	g.set_decals(cid, [{"t": "swoosh_00", "side": "both", "x": 0.0, "y": 0.0, "s": 1.0, "r": 0.0, "m": true}])
	menu.garage_tab = "decals"
	menu.decal_sel = 0
	menu._go("garage")
	await _frames(20)
	var same: Button = null
	for b in menu.find_children("*", "Button", true, false):
		if b.text == "Same way" and b.is_visible_in_tree():
			same = b
	check("mirror buttons show for a sticker on both sides", same != null, "")
	if same:
		same.pressed.emit()
		await _frames(20)
		check("Same way turns the mirror off", g.decals(cid)[0].m == false, g.decals(cid))
	menu.garage_tab = "tuning"
	menu._go("garage")
	await _frames(20)
	var drift: Button = null
	for b in menu.find_children("*", "Button", true, false):
		if b.text == "Drift" and b.is_visible_in_tree():
			drift = b
	check("presets show on the tuning tab", drift != null, "")
	if drift:
		drift.pressed.emit()
		await _frames(20)
		var tn: Dictionary = g.entry(cid).tune
		check("Drift preset sets the tune", int(tn.get("preset", -1)) == 3 and absf(tn.get("arb_r", 0.0) - 0.85) < 0.001 and absf(tn.get("diff", 0.0) - 1.0) < 0.001, tn)
		check("the tune changes the grip balance", g.spec(cid).grip_r < 0.97 and g.spec(cid).grip_f > 1.03, [g.spec(cid).grip_f, g.spec(cid).grip_r])
		var sl: HSlider = null
		for c in menu.find_children("*", "HSlider", true, false):
			if c.is_visible_in_tree():
				sl = c
				break
		sl.value = sl.value + sl.step * 3
		await _frames(5)
		check("moving a slider makes it a custom tune", not g.entry(cid).tune.has("preset"), g.entry(cid).tune)
	print("SCROLL TESTS ", "OK" if fails == 0 else "%d FAILED" % fails)
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
