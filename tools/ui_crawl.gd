extends SceneTree
## Presses every button, toggle and slider on every menu page and in every modal it opens,
## printing ACTION lines so errors in the log can be traced to the control that caused them.
## Races are not loaded (Game reports RACE_START instead). Restores the save afterwards.

const FILES := ["user://save.json", "user://save.bak.json", "user://save.tmp.json"]
const PAGES := ["home", "race", "career", "series", "drift", "drag", "quick", "garage", "dealer", "daily", "cards", "settings"]
var stash := {}
var menu
var game
var presses := 0
var starts := 0


func _init() -> void:
	for p in FILES:
		if FileAccess.file_exists(p):
			stash[p] = FileAccess.get_file_as_string(p)
		DirAccess.remove_absolute(p)
	_run.call_deferred()


func _frames(n := 2) -> void:
	for i in n:
		await process_frame


func _controls(n: Node, out: Array) -> void:
	if n is CanvasItem and not n.is_visible_in_tree():
		return
	if n is BaseButton and not n.disabled:
		out.append(n)
	elif n is Range and n is Slider and n.editable:
		out.append(n)
	for c in n.get_children():
		_controls(c, out)


func _label(c: Control) -> String:
	if c is Button and c.text != "":
		return c.text
	for ch in c.find_children("*", "Label", true, false):
		if ch.text != "":
			return "[" + ch.text + "]"
	return c.get_class()


func _press(c: Control) -> void:
	presses += 1
	if c is Slider:
		c.value = c.min_value
		c.value = c.max_value
		return
	if c is BaseButton and c.toggle_mode:
		c.button_pressed = not c.button_pressed
	c.pressed.emit()


func _page_controls() -> Array:
	var out := []
	var root: Node = menu.modal if menu.modal and is_instance_valid(menu.modal) else menu.content
	_controls(root, out)
	return out


func _open(page: String) -> void:
	menu._close_modal()
	await _frames(1)
	menu._go(page)
	await _frames(2)


func _run() -> void:
	for svc in [["Game", "res://scripts/game.gd"], ["Sfx", "res://scripts/sfx.gd"], ["Ota", "res://scripts/ota.gd"]]:
		var n: Node = load(svc[1]).new()
		n.name = svc[0]
		root.add_child(n)
	game = root.get_node("Game")
	game.set_meta("test_no_race", true)
	await _frames(2)
	menu = (load("res://scenes/menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await _frames(3)
	# first launch: the character (build 145), then the starter car
	for step in ["character modal: choose", "starter modal: choose first car"]:
		print("ACTION " + step)
		var sc := _page_controls()
		for c in sc:
			if c is Button and c.text.to_upper() == "CHOOSE":
				_press(c)
				break
		await _frames(3)
	print("STATE character=%s" % game.save.character)
	# the hub's own dialogs: the character picker at the locker and a tapped car
	for dlg in ["locker", "car"]:
		menu._go("home")
		await _frames(2)
		if dlg == "locker":
			menu._character_modal(false)
		else:
			menu._hub_car_modal(game.current())
		await _frames(2)
		for c in _page_controls():
			if not is_instance_valid(c) or not c.is_visible_in_tree() or (c is BaseButton and c.disabled):
				continue
			var lab := _label(c)
			if lab.to_upper() in ["CHOOSE", "KEEP CURRENT", "CLOSE", "TUNE & UPGRADE", "DRIVE THIS CAR"]:
				continue
			print("ACTION hub %s: %s" % [dlg, lab])
			_press(c)
			await _frames(1)
		menu._close_modal()
		menu.hub.preview(false)
		await _frames(2)
	print("STATE owned=%d current=%s money=%d" % [game.save.owned.size(), game.current(), game.money()])
	game.add_money(3000000)
	# every page, and the sub-states that change what a page shows
	var states := []
	for page in PAGES:
		states.append([page, {}])
	for c in ["C", "B", "A", "S", "R"]:
		states.append(["career", {"career_cls": c}])
		states.append(["dealer", {"dealer_cls": c}])
	for t in ["upgrades", "tuning", "paint", "wheels", "decals", "info"]:
		states.append(["garage", {"garage_tab": t}])
	states.append(["dealer", {"dealer_cls": "All", "dealer_body": "all", "dealer_sort": 2}])
	states.append(["dealer", {"dealer_cls": "All", "dealer_body": "pickup", "dealer_sort": 1}])
	states.append(["dealer", {"dealer_cls": "R", "dealer_body": "hatch", "dealer_sort": 0}])
	for sid in ["coupe", "hatch", "gt", "exotic"]:
		states.append(["series", {"series_sel": sid}])
	for ti in [1, 2, 4]:
		states.append(["drift", {"drift_tier": ti}])
	for ti in [0, 1, 4]:
		states.append(["drag", {"drag_tier": ti}])
	for st in states:
		var page: String = st[0]
		var pre: Dictionary = st[1]
		# a second car, some damage and a part-upgraded car make every garage control appear
		if page == "garage":
			if game.save.owned.size() < 2:
				game.buy(game.cars[60].id)
			game.save.owned[game.current()].damage = {"body": 0.3, "engine": 0.1}
			game.add_money(2000000)
		for k in pre:
			menu.set(k, pre[k])
		await _open(page)
		var n := _page_controls().size()
		print("PAGE %s %s controls=%d" % [page, pre, n])
		for i in mini(n, 60):
			for k in pre:
				menu.set(k, pre[k])
			await _open(page)
			var cs := _page_controls()
			if i >= cs.size():
				break
			var label := _label(cs[i])
			if label.to_upper().contains("RESET PROGRESS") or label.to_upper().contains("RESTORE"):
				continue
			print("ACTION %s%s #%d %s" % [page, pre, i, label])
			_press(cs[i])
			await _frames(2)
			if game.has_meta("last_race"):
				starts += 1
				game.remove_meta("last_race")
			# a modal opened: try each of its controls in turn
			if menu.modal and is_instance_valid(menu.modal):
				var m := _page_controls().size()
				for j in mini(m, 20):
					for k in pre:
						menu.set(k, pre[k])
					await _open(page)
					var cs2 := _page_controls()
					if i >= cs2.size():
						break
					_press(cs2[i])
					await _frames(2)
					if not (menu.modal and is_instance_valid(menu.modal)):
						break
					var ms := _page_controls()
					if j >= ms.size():
						break
					print("ACTION %s #%d %s > modal #%d %s" % [page, i, label, j, _label(ms[j])])
					_press(ms[j])
					await _frames(2)
					if game.has_meta("last_race"):
						starts += 1
						game.remove_meta("last_race")
	# reset progress last, then the starter choice again
	await _open("settings")
	for c in _page_controls():
		if c is Button and c.text.to_upper().contains("RESET PROGRESS"):
			print("ACTION settings reset progress")
			_press(c)
			await _frames(2)
			for b in _page_controls():
				if b is Button and b.text.to_upper() == "ERASE":
					_press(b)
			break
	await _frames(3)
	print("STATE after reset owned=%d money=%d starter_modal=%s" % [game.save.owned.size(), game.money(), menu.modal != null and is_instance_valid(menu.modal)])
	print("CRAWL DONE presses=%d race_starts=%d" % [presses, starts])
	for p in FILES:
		DirAccess.remove_absolute(p)
	for p in stash:
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(stash[p])
		w.close()
	quit()
