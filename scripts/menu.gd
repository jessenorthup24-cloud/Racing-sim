extends Node3D
## Main menu: a lit showroom with the selected car on a turntable, and the career, quick race,
## garage (upgrades, tuning, repairs), dealer, daily challenges and settings pages over it.

const UI = preload("res://scripts/ui.gd")
const Perf = preload("res://scripts/perf.gd")
const Shaders = preload("res://scripts/shaders.gd")
const CarPaint = preload("res://scripts/car_paint.gd")
const CarDecals = preload("res://scripts/car_decals.gd")
const CarGlow = preload("res://scripts/car_glow.gd")
const CarRims = preload("res://scripts/car_rims.gd")
const GameS = preload("res://scripts/game.gd")
const Emblems := preload("res://scripts/emblems.gd")
const DriverStyle = preload("res://scripts/driver_style.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")
const Variants = preload("res://scripts/variants.gd")
const Trophies = preload("res://scripts/trophies.gd")
const TrophyCard = preload("res://scripts/trophy_card.gd")

var game
var ui: Control
var content: Control
var page := "home"
const Hub = preload("res://scripts/hub.gd")
const Characters = preload("res://scripts/characters.gd")
var hub                     # the walkable garage (build 145); page "home" is walking in it
var _stage := Transform3D() # where the showroom stage stands: the hall's plinth, or the shop's bay
var _hub_hud: Control
var nav_buttons := {}
var money_l: Label
var toast_box: Control
var modal: Control
var turntable: Node3D
var show_id := ""
var cam: Camera3D
var _spin := 0.0
var dealer_cls := "D"
var career_cls := "D"
var garage_tab := "upgrades"
var rim_filter := -1        # rim shop: -1 every rarity, else only that rarity
var rim_pick := ""          # rim shop: the rim on show, "" when it's the car's fitted one
var _refresh := false
var _page_sc: ScrollContainer
var dealer_sel := ""
var drift_tier := 0        # the class tier open on the Drift page
var drag_tier := 0         # the class tier open on the Drag page
var series_sel := ""       # the series open on the Series page ("" lists them all)
var dealer_body := "all"   # dealer filter by body type ("all" or a GameS.BODIES id)
var dealer_sort := 0       # 0 price low-high, 1 price high-low, 2 PI, 3 name, 4 rarest
var dealer_rarity := -1    # dealer filter by rarity (update 70): -1 all, 0 Common to 4 Legendary
var dealer_use := OS.get_environment("APEX_DEALER_USE")       # dealer filter by strongest stat (update 99): "" all, "speed", "accel", "traction", "handling", "balanced"
var _dealer_from := "home" # the page the dealer was opened from (its Back button)
var _garage_from := "home" # the page the garage was opened from (its Back button)
## Menu cleanup (update 101, Jesse): one Race button opens a screen with every way to race, and
## the race modes sit behind it; the Race screen, the garage and the dealer take the whole screen.
const MODES := ["career", "series", "drag", "drift", "quick"]
const FULL := ["dealer", "race", "garage"]
const STANDALONE := ["cards", "daily", "settings", "profile"]   # panel pages opened from the hub
var _cam_goal := 0.0        # where the showroom camera is heading (see _set_full)
var _clock_t := 0.0         # the daily countdowns tick once a second
var _daily_date := ""       # the day the daily set on screen belongs to
var goals_badge: Label      # the open dailies, counted on the Goals button
var left_shade: TextureRect
var _full := false         # the dealer's full-screen layout is up
var _cam_center := 0.0     # 0: car to the right of the panels; 1: car in the middle
var _inspect := false      # Inspect: the menus hidden, drag to turn round the car, pinch to zoom
var _orb_yaw := 0.0
var _orb_pitch := 0.24
var _orb_dist := 12.0
var _touches := {}
var _insp_layer: CanvasLayer
var q_track := "riviera"
var q_var := "riviera"   # the chosen track variant on q_track
var q_laps := 3
var q_opp := 9
var q_diff := 1
var level_l: Label
var level_bar: Control
var nav_rail: VBoxContainer
var nav_marker: ColorRect
var header: HBoxContainer
var _money_shown := 0
var _level_shown := 0.0
var _first_page := true
var _cam_len := 0.0
var _spin_vel := 0.22
var _dragging := false
var header_logo: TextureRect
var profile_chip: Button   # build 39: your emblem and name, opens the driver profile
var _emb_words := false
var show_inst: Node3D
var _title_start := Callable()
var _titled := false
var _after_title: Array[Callable] = []
var cards_filter := 0        # trophy album (build 142): 0 all, 1 collected, 2 still to earn
var _cards_armed := false    # set once the menu is up: page changes check for new trophy cards
var _revealing := false      # a card unlock is on screen


func _ready() -> void:
	game = get_node("/root/Game")
	add_child(preload("res://scripts/touch_scroll.gd").new())
	if game.music:
		game.music.play("menu")
	_showroom()
	_build_ui()
	hub = Hub.new()
	hub.name = "Hub"
	add_child(hub)
	hub.setup(self)
	hub.use_station.connect(_hub_use)
	_build_hub_hud()
	_apply_safe_area()
	_opening()
	game.money_changed.connect(func(_v): _refresh_money())
	_park_cars()
	game.garage_changed.connect(_park_cars)
	game.pad_mode_changed.connect(func(on):
		if on:
			_pad_focus()
		else:
			var f := get_viewport().gui_get_focus_owner()
			if f:
				f.release_focus())
	var ota := get_node_or_null("/root/Ota")
	if ota:
		ota.state_changed.connect(func(_s): _update_card())
		ota.progress.connect(_upd_progress)
		ota.check()
		_update_card.call_deferred()
	_load_quick_picks()
	if str(game.save.character) == "":
		# build 145: who walks the garage comes first, then the first car
		_character_modal(true)
	elif not game.save.starter or game.save.owned.is_empty():
		_starter_modal()
	else:
		# back where the race was started from (career event list, quick race, goals),
		# with the same class tab and quick race choices
		var pd: Dictionary = game.pending
		if game.return_page == "career" and pd.has("cls"):
			career_cls = str(pd.cls)
		elif game.return_page == "series" and pd.has("series"):
			series_sel = str(pd.series)
		elif game.return_page == "drift" and pd.has("drift"):
			drift_tier = int(game.drift_event(str(pd.drift)).get("tier", 0))
		elif game.return_page == "drag" and pd.has("drag"):
			drag_tier = int(game.drag_event(str(pd.drag)).get("tier", 0))
		elif game.return_page == "quick" and pd.has("track"):
			q_track = str(pd.track).trim_suffix("_r")
			q_var = str(pd.get("variant", pd.track))
			q_laps = clampi(int(pd.get("laps", 3)), 1, 5)
			q_opp = int(pd.field.size()) if pd.get("field") is Array else 9
			_load_quick_picks()
		elif game.return_page == "garage":
			garage_tab = "tuning"
		if game.edit_pending() and game.return_page != "garage":
			game.return_page = "garage"   # unsaved garage edits (build 139): back to their Save bar
		_go(game.return_page)
		game.return_page = "home"
	if int(game.refund.total) > 0 and not game.get_meta("refund_note", false):
		game.set_meta("refund_note", true)
		_later(func(): _toast("Retired cars have left the game. Refunded $%s for %s." % [GameS.fmt_money(int(game.refund.total)), ", ".join(game.refund.names)], 7.0))
	if game.gift_note != "" and not game.get_meta("gift_note", false):
		game.set_meta("gift_note", true)
		_later(func(): _toast(game.gift_note, 7.0))
	if not game.get_meta("merge_note", false) and (not game.merge_note.moved.is_empty() or not game.merge_note.refunded.is_empty()):
		game.set_meta("merge_note", true)
		var parts: Array = []
		if not game.merge_note.moved.is_empty():
			parts.append("Look-alike cars were merged: " + ", ".join(game.merge_note.moved) + ", with your paint and upgrades.")
		if not game.merge_note.refunded.is_empty():
			parts.append("You already owned the twin of %s, so it was refunded ($%s)." % [", ".join(game.merge_note.refunded), GameS.fmt_money(int(game.merge_note.total))])
		var wait := 7.5 if int(game.refund.total) > 0 else 0.0
		_later(func():
			if wait > 0.0:
				get_tree().create_timer(wait).timeout.connect(func(): _toast(" ".join(parts), 8.0))
			else:
				_toast(" ".join(parts), 8.0))
	if game.load_source == "backup" and not game.get_meta("load_note", false):
		game.set_meta("load_note", true)
		_later(func(): _toast("Your last save could not be read, so the previous copy was restored.", 6.0))
	# trophy cards (build 142): cards earned in the race just run (or waiting from before) are
	# revealed once the menu has settled
	_later(func(): get_tree().create_timer(0.9).timeout.connect(func():
		_cards_armed = true
		_check_cards()))
	if OS.get_environment("APEX_MENU_SHOTS") != "":
		_menu_shots.call_deferred(OS.get_environment("APEX_MENU_SHOTS").split(","))
	if OS.get_environment("APEX_HUB_TEST") != "":
		_hub_test.call_deferred()


## Headless check of the hub (build 145): from the hall's doors the player walks to every desk,
## board, locker and doorway in turn, and each must open what it stands for.
func _hub_test() -> void:
	for i in 10:
		await get_tree().process_frame
	if str(game.save.character) == "":
		game.save.character = str(Characters.ids()[0])
		_close_modal()
		hub.preview(false)
	if not game.save.starter or game.save.owned.is_empty():
		game.give_car(game.starter_choices()[0])
		game.save.starter = true
		_close_modal()
	_go("home")
	Engine.time_scale = 4.0
	var ok := 0
	var bad := 0
	var order := ["dealer", "cards", "race", "daily", "locker", "car", "car_tune", "to_customs", "toolbox", "office", "to_hall"]
	for sid in order:
		var st: Dictionary = {}
		for s in hub._all_stations():
			if s.id == sid or ((sid == "car" or sid == "car_tune") and str(s.id) == "plinth"):
				st = s.duplicate()
		if sid == "car_tune" and not st.is_empty():
			st.action = "tune:" + str(st.action).get_slice(":", 1)
		if st.is_empty():
			print("HUB TEST: %s MISSING" % sid)
			bad += 1
			continue
		var t0 := Time.get_ticks_msec()
		hub._go_station(st)
		var done := false
		for f in 2400:
			await get_tree().process_frame
			var act: String = st.action
			if act.begins_with("car:") or act == "locker":
				done = modal != null
			elif act.begins_with("race:"):
				# build 155: over at the race board, not at the stand
				done = page == "race" and hub.space == "hall" and hub.player.global_position.distance_to(hub._hw(0, -33.0)) < 1.0
			elif act.begins_with("tune:"):
				# build 155: through the doors to Lo-Fi Customs' tuning bench
				done = page == "garage" and hub.space == "customs" and hub.player.global_position.distance_to(hub._cw(-4.2, -5.4, hub.floor_y("customs"))) < 1.0
			elif act.begins_with("drive:"):
				done = game.current() == act.substr(6)
			elif act == "customs" or act == "hall":
				done = hub.space == act and not hub._busy
			else:
				done = page == act
			if done:
				break
		var secs := (Time.get_ticks_msec() - t0) * 0.004
		if done:
			ok += 1
			print("HUB TEST: %s OK (%.1fs walk)" % [sid, secs])
		else:
			bad += 1
			print("HUB TEST: %s FAILED at %s page=%s pos=%s" % [sid, hub.space, page, hub.player.global_position])
		if modal:
			_close_modal()
			hub.preview(false)
		if page != "home":
			_go("home")
		if hub.space != "hall":
			hub.spawn("hall")
			hub_space_changed("hall")
		for f in 10:
			await get_tree().process_frame
	# the stick (here the up arrow) walks straight ahead, and stays on the floor
	_go("home")
	hub.spawn("hall")
	for f in 5:
		await get_tree().process_frame
	var p0: Vector3 = hub.player.global_position
	Input.action_press("ui_up", 1.0)
	for f in 90:
		await get_tree().process_frame
	Input.action_release("ui_up")
	var moved: float = hub.player.global_position.distance_to(p0)
	var on_mesh: Vector3 = NavigationServer3D.map_get_closest_point(hub.get_world_3d().navigation_map, hub.player.global_position)
	if moved > 2.0 and Vector2(on_mesh.x, on_mesh.z).distance_to(Vector2(hub.player.global_position.x, hub.player.global_position.z)) < 0.05:
		ok += 1
		print("HUB TEST: stick walk OK (%.1f m)" % moved)
	else:
		bad += 1
		print("HUB TEST: stick walk FAILED (%.2f m)" % moved)
	# a finger on the virtual stick (lower left), pushed up, walks; let go, the player stops
	hub.spawn("hall")
	for f in 5:
		await get_tree().process_frame
	var vsz := get_viewport().get_visible_rect().size
	var j0 := Vector2(200, vsz.y - 200)
	var te := InputEventScreenTouch.new()
	te.index = 0
	te.position = j0
	te.pressed = true
	get_viewport().push_input(te, true)
	await get_tree().process_frame
	var de := InputEventScreenDrag.new()
	de.index = 0
	de.position = j0 + Vector2(0, -90)
	de.relative = Vector2(0, -90)
	get_viewport().push_input(de, true)
	var jp0: Vector3 = hub.player.global_position
	for f in 90:
		await get_tree().process_frame
	te = InputEventScreenTouch.new()
	te.index = 0
	te.position = j0 + Vector2(0, -90)
	te.pressed = false
	get_viewport().push_input(te, true)
	var jmoved: float = hub.player.global_position.distance_to(jp0)
	if jmoved > 2.0 and hub._joy_idx == -1:
		ok += 1
		print("HUB TEST: virtual stick OK (%.1f m)" % jmoved)
	else:
		bad += 1
		print("HUB TEST: virtual stick FAILED (%.2f m, idx %d)" % [jmoved, hub._joy_idx])
	# standing at the trophy desk, the card shows its name and a touch on its button opens it
	for st in hub.stations:
		if st.id == "cards":
			hub.spawn("hall", st.stand, -st.face)
	for f in 10:
		await get_tree().process_frame
	if hub._use_ui.visible and not hub._use_btns.is_empty():
		# the card's first button (build 154)
		var bc: Control = hub._use_btns[0][0]
		var be := InputEventScreenTouch.new()
		be.index = 1
		be.position = bc.global_position + bc.size * 0.5
		be.pressed = true
		get_viewport().push_input(be, true)
	for f in 300:
		await get_tree().process_frame
		if page == "cards":
			break
	if page == "cards" and str(hub._use_l.text).contains("TROPHY"):
		ok += 1
		print("HUB TEST: gold button OK (%s)" % hub._use_l.text)
	else:
		bad += 1
		print("HUB TEST: gold button FAILED page=%s label=%s" % [page, hub._use_l.text])
	_go("home")
	for f in 5:
		await get_tree().process_frame
	# the character picker at the locker: the camera stays out in the room, in front of the player
	for st in hub.stations:
		if st.id == "locker":
			hub.spawn("hall", st.stand, -st.face)
	for f in 5:
		await get_tree().process_frame
	hub.interact()
	for f in 400:
		await get_tree().process_frame
		if modal != null:
			break
	for f in 120:
		await get_tree().process_frame
	var lk_at: Vector3 = hub._hw(-6.2, 24.0, 1.0)
	var cam_d: float = Vector2(hub.cam.global_position.x, hub.cam.global_position.z).distance_to(Vector2(lk_at.x, lk_at.z))
	var facing: float = Vector3(sin(hub._heading), 0, cos(hub._heading)).dot(hub._hdir(1, 0))
	if modal != null and cam_d > 3.0 and facing > 0.8:
		ok += 1
		print("HUB TEST: locker preview OK (camera %.1f m from the locker)" % cam_d)
	else:
		bad += 1
		print("HUB TEST: locker preview FAILED modal=%s cam_d=%.2f facing=%.2f" % [modal != null, cam_d, facing])
	_close_modal()
	hub.preview(false)
	_go("home")
	# every desk, board and door: standing on its spot puts the gold button on it
	var zbad: Array = []
	for st in hub.stations:
		if hub.space != st.space:
			hub.spawn(st.space)
			hub_space_changed(st.space)
		hub.spawn(st.space, st.stand, st.face)
		await get_tree().process_frame
		await get_tree().process_frame
		if hub._near.get("id", "") != st.id or not hub._use_ui.visible:
			zbad.append("%s->%s" % [st.id, hub._near.get("id", "none")])
	hub.spawn("hall")
	hub_space_changed("hall")
	if zbad.is_empty():
		ok += 1
		print("HUB TEST: every station's button OK (%d)" % hub.stations.size())
	else:
		bad += 1
		print("HUB TEST: station buttons FAILED %s" % str(zbad))
	# standing on the dealer's spot, A opens it
	for st in hub.stations:
		if st.id == "dealer":
			hub.spawn("hall", st.stand, st.face)
	for f in 5:
		await get_tree().process_frame
	var ev := InputEventAction.new()
	ev.action = "ui_accept"
	ev.pressed = true
	Input.parse_input_event(ev)
	for f in 240:
		await get_tree().process_frame
		if page == "dealer":
			break
	if page == "dealer":
		ok += 1
		print("HUB TEST: A at the desk OK")
	else:
		bad += 1
		print("HUB TEST: A at the desk FAILED near=%s" % hub._near.get("id", ""))
	_go("home")
	print("HUB TEST: turns on the spot during the walks: %d" % hub.turns_played)
	# a walk back the way you came starts with a turn on the spot, and ends facing the new way
	hub.spawn("hall", hub._hw(0, 20), hub._hdir(0, -1))
	await get_tree().process_frame
	var t0n: int = hub.turns_played
	hub.walk_to(hub._hw(0, 26), "")
	var turned := false
	for f in 400:
		await get_tree().process_frame
		turned = turned or hub._turning != ""
		if hub._path.is_empty() and hub._turning == "" and hub._speed < 0.01 and f > 20:
			break
	var dist_left: float = Vector2(hub.player.global_position.x, hub.player.global_position.z).distance_to(Vector2(hub._hw(0, 26).x, hub._hw(0, 26).z))
	if turned and hub.turns_played > t0n and dist_left < 0.3:
		ok += 1
		print("HUB TEST: turn then walk OK (%s)" % hub._g)
	else:
		bad += 1
		print("HUB TEST: turn then walk FAILED turned=%s left=%.2f" % [turned, dist_left])
	# a short step to the side is a sidestep, still facing ahead
	hub.spawn("hall", hub._hw(0, 20), hub._hdir(0, -1))
	await get_tree().process_frame
	var h0: float = hub._heading
	hub.walk_to(hub._hw(-1.5, 20), "")
	var strafed := false
	for f in 300:
		await get_tree().process_frame
		strafed = strafed or absf(hub._lat) > 0.5
		if hub._strafe_to == Vector3.INF and f > 5:
			break
	var off: float = Vector2(hub.player.global_position.x, hub.player.global_position.z).distance_to(Vector2(hub._hw(-1.5, 20).x, hub._hw(-1.5, 20).z))
	if strafed and absf(wrapf(hub._heading - h0, -PI, PI)) < 0.05 and off < 0.2:
		ok += 1
		print("HUB TEST: sidestep OK")
	else:
		bad += 1
		print("HUB TEST: sidestep FAILED strafed=%s off=%.2f turn=%.2f" % [strafed, off, wrapf(hub._heading - h0, -PI, PI)])
	# the jump plays
	hub.jump()
	await get_tree().process_frame
	await get_tree().process_frame
	if bool(hub._anim.get("parameters/jump/active")):
		ok += 1
		print("HUB TEST: jump OK")
	else:
		bad += 1
		print("HUB TEST: jump FAILED")
	# both rigs: a woman too
	hub.set_character("SM_Character_Women_Coat")
	hub.spawn("hall", hub._hw(0, 20), hub._hdir(0, -1))
	await get_tree().process_frame
	hub.walk_to(hub._hw(0.4, 27), "")
	var fturn := false
	for f in 400:
		await get_tree().process_frame
		fturn = fturn or hub._turning != ""
		if hub._path.is_empty() and hub._turning == "" and f > 20:
			break
	if fturn and hub._g == "f":
		ok += 1
		print("HUB TEST: woman turns and walks OK")
	else:
		bad += 1
		print("HUB TEST: woman FAILED")
	hub.set_character(str(game.save.character))
	Engine.time_scale = 1.0
	print("HUB TEST DONE ok=%d bad=%d" % [ok, bad])
	if OS.get_environment("APEX_HUB_TEST") == "race":
		# and out of the hub into a race: the menu (hub and all) must leave cleanly
		game.start_quick("riviera", 1, 3, 1)
		return
	get_tree().quit()


func _menu_shots(pages: PackedStringArray) -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/menu")
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/menu/00_start.png")
	if str(game.save.character) == "":
		# shots and tests skip the character pick (build 145): APEX_CHARACTER or the first
		var chosen := OS.get_environment("APEX_CHARACTER")
		game.save.character = chosen if not Characters.info(chosen).is_empty() else str(Characters.ids()[0])
		hub.set_character(str(game.save.character))
		_close_modal()
		hub.preview(false)
		if not game.save.starter:
			_starter_modal()
		for i in 4:
			await get_tree().process_frame
	if OS.get_environment("APEX_NEMESIS") != "":
		# shots: a nemesis mid-feud, "name" or "name:wins"
		var nb := OS.get_environment("APEX_NEMESIS").split(":")
		game.save.rivals[nb[0]] = {"g": 0.7, "hits": 3, "passes": 2, "beaten": 1, "lost": 1, "races": 5}
		game.save.nemesis = nb[0]
		game.save.feud = game.new_feud(nb[0], "B")
		game.save.feud.wins = int(nb[1]) if nb.size() > 1 else 1
		game.save.feud.losses = 1
		game.save.feud.bounty = int(game.save.feud.base * 1.25)
	if modal and not game.save.starter:
		game.give_car(game.starter_choices()[0])
		game.save.starter = true
		_close_modal()
	game.add_money(600000)
	if OS.get_environment("APEX_PAINT") != "":
		var pp := OS.get_environment("APEX_PAINT").split(":")
		game.set_paint(game.current(), pp[0], pp[1] if pp.size() > 1 else "gloss")
		show_id = ""
	if OS.get_environment("APEX_DECALS") != "":
		var dj = JSON.parse_string(OS.get_environment("APEX_DECALS"))
		game.set_decals(game.current(), dj if dj is Array else [])
		show_id = ""
	if OS.get_environment("APEX_GLOW") != "":
		game.set_glow(game.current(), OS.get_environment("APEX_GLOW"))
		show_id = ""
	if OS.get_environment("APEX_RIM") != "":
		game.fit_rim(game.current(), OS.get_environment("APEX_RIM"))
		show_id = ""
	if OS.get_environment("APEX_SET") != "":
		# shots and tests: settings as key=value pairs, e.g. "controls=tilt,camera=4" (build 138)
		for kv in OS.get_environment("APEX_SET").split(","):
			var k := kv.get_slice("=", 0)
			var raw := kv.get_slice("=", 1)
			var j := JSON.new()
			game.save.settings[k] = j.data if j.parse(raw) == OK else raw
	if OS.get_environment("APEX_OWN") != "":
		# shots and tests: own these cars too (the parked ones in the garage hall, build 137)
		var keep: String = game.current()
		for oid in OS.get_environment("APEX_OWN").split(","):
			if game.by_id.has(oid) and not game.owned(oid):
				game.give_car(oid)
		if keep != "":
			game.set_current(keep)
	if OS.get_environment("APEX_CAR") != "":
		if not game.save.owned.has(OS.get_environment("APEX_CAR")):
			game.give_car(OS.get_environment("APEX_CAR"))
		game.set_current(OS.get_environment("APEX_CAR"))
		show_id = ""
	if OS.get_environment("APEX_LOOK_ID") != "":
		# shots (build 155): dress one owned car, parked or not: APEX_LOOK=paint hex,glow hex,rim id,ride,
		# camber; stickers from APEX_DECALS
		var lid := OS.get_environment("APEX_LOOK_ID")
		var lk := OS.get_environment("APEX_LOOK").split(",")
		if game.owned(lid) and lk.size() >= 5:
			game.set_paint(lid, lk[0], "gloss")
			game.set_glow(lid, lk[1])
			game.fit_rim(lid, lk[2])
			game.set_tune(lid, "ride", float(lk[3]))
			game.set_tune(lid, "camber_f", float(lk[4]))
			game.set_tune(lid, "camber_r", float(lk[4]))
			var dj = JSON.parse_string(OS.get_environment("APEX_DECALS"))
			game.set_decals(lid, dj if dj is Array else [])
			if _parked.has(lid) and _parked[lid] != null:
				_parked[lid].queue_free()
				_parked.erase(lid)
			_park_cars()
			show_id = ""
			show_car(game.current())
	if OS.get_environment("APEX_SPPTS") != "":
		# menu shots of the special event part way (with APEX_SPNOW for the clock)
		var sev: Dictionary = game.special_shown()
		if not sev.is_empty():
			game.special_state(sev.id).pts = int(OS.get_environment("APEX_SPPTS"))
			game.special_state(sev.id).won = int(OS.get_environment("APEX_SPPTS")) >= int(sev.target)
	if OS.get_environment("APEX_DAMAGE") != "":
		# menu shots of a damaged car (Home shows Damage and Repair)
		game.entry(game.current())["damage"] = {"body": float(OS.get_environment("APEX_DAMAGE"))}
	if OS.get_environment("APEX_RIDE") != "":
		game.set_tune(game.current(), "ride", float(OS.get_environment("APEX_RIDE")))
		show_id = ""
	# trophy cards (build 142): APEX_CARDS=tc01,tc19 collects those, APEX_CARDS_NEW=tc40 also
	# leaves them to be revealed by a "reveal" shot; other shots keep the reveal away
	game.set_meta("no_reveal", true)
	for env_k in ["APEX_CARDS", "APEX_CARDS_NEW"]:
		if OS.get_environment(env_k) != "":
			for cid in OS.get_environment(env_k).split(","):
				if Trophies.def(cid).is_empty():
					continue
				if not cid in game.save.trophies:
					game.save.trophies.append(cid)
				if env_k == "APEX_CARDS_NEW" and not cid in game.save.trophy_new:
					game.save.trophy_new.append(cid)
	var n := 1
	for p in pages:
		var parts := p.split(":")
		if parts[0] == "lockeruse":
			# walk-up use of the locker, as a player does it: the picker as it opens there
			_go("home")
			for st in hub.stations:
				if st.id == "locker":
					hub.spawn("hall", st.stand, -st.face)
			for i in 5:
				await get_tree().process_frame
			hub.interact()
			for i in 3000:
				await get_tree().process_frame
				if modal != null:
					break
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_lockeruse.png" % n)
			n += 1
			_close_modal()
			hub.preview(false)
			continue
		if parts[0] == "hubpark":
			# hubpark: walk up to the parked car that has stickers (build 155) and look at it
			_go("home")
			for i in 240:
				await get_tree().process_frame
				var ready := true
				for pid in _parked:
					if _parked[pid] == null:
						ready = false
				if ready:
					break
			var target: Node3D = null
			var want_id := OS.get_environment("APEX_LOOK_ID")
			for pid in _parked:
				if (pid == want_id or (want_id == "" and not game.decals(pid).is_empty())) and _parked[pid] != null:
					target = _parked[pid]
			if target:
				var c := target.global_position
				var to_mid := Vector3(-c.x, 0, -c.z * 0.0)
				to_mid = to_mid.normalized() if to_mid.length() > 0.1 else Vector3.RIGHT
				var at := c + to_mid * (float(parts[2]) if parts.size() > 2 else 4.2) + Vector3(0, 0, float(parts[3]) if parts.size() > 3 else 2.2)
				at.y = hub.floor_y("hall")
				var face := (c - at)
				face.y = 0.0
				hub.spawn("hall", at, face.normalized())
				hub._yaw = hub._heading + PI + deg_to_rad(float(parts[1]) if parts.size() > 1 else 25.0)
				hub._pitch = 0.32
				hub._place_cam(1.0)
			for i in 30:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_hubpark.png" % n)
			print("HUBSHOT hubpark draws %d fps %d" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), Engine.get_frames_per_second()])
			n += 1
			continue
		if parts[0] == "hubuse":
			# hubuse:<race|tune>: by the car on the stand, press its card's button; frames as it
			# goes, the page it opens, and the hall after Back (build 155)
			_go("home")
			if hub.space != "hall":
				hub.spawn("hall")
				hub_space_changed("hall")
			hub.spawn("hall", hub._hw(0, 6.4), hub._hdir(0, -1))
			for i in 30:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s_0card.png" % [n, parts[1]])
			hub.interact(parts[1] + ":" + game.current())
			var k := 1
			for t in [0.4, 0.75, 1.05]:
				await get_tree().create_timer(t - ([0.0, 0.4, 0.75][k - 1])).timeout
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s_%d.png" % [n, parts[1], k])
				k += 1
			for i in 600:
				await get_tree().process_frame
				if page != "home":
					break
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s_8page.png" % [n, parts[1]])
			_go("home")
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s_9back.png" % [n, parts[1]])
			print("HUBUSE %s space=%s pos=%s" % [parts[1], hub.space, hub.player.global_position])
			n += 1
			continue
		if parts[0] == "hubdoor":
			# hubdoor: the shop's doors back to the hall (build 156): facing them, swinging open,
			# into the hall, and back in through them
			_go("home")
			hub.spawn("customs", hub._cw(0, 3.6), Vector3(0, 0, 1))
			hub_space_changed("customs")
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_door_0shop.png" % n)
			hub._travel("hall")
			await get_tree().create_timer(0.3).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_door_1open.png" % n)
			await get_tree().create_timer(1.6).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_door_2hall.png" % n)
			hub._travel("customs")
			await get_tree().create_timer(1.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_door_3in.png" % n)
			await get_tree().create_timer(1.2).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_door_4shut.png" % n)
			print("HUBDOOR space=%s pos=%s" % [hub.space, hub.player.global_position])
			n += 1
			continue
		if parts[0] == "hubmove":
			# hubmove:<turn|strafe|run|jump>: a frame in the middle of the move, from the side
			_go("home")
			hub.spawn("hall", hub._hw(0, 18), hub._hdir(0, -1))
			for i in 5:
				await get_tree().process_frame
			var kind := parts[1]
			match kind:
				"turn":
					hub.walk_to(hub._hw(0, 24), "")
				"strafe":
					hub.walk_to(hub._hw(-2.0, 18), "")
				"run":
					hub.walk_to(hub._hw(-4.5, -14.0), "")
				"jump":
					hub.jump()
			for i in 2000:
				await get_tree().process_frame
				var ready := false
				match kind:
					"turn":
						ready = hub._turning != "" and hub._turn_t > 0.45
					"strafe":
						ready = absf(hub._lat) > 1.1
					"run":
						ready = hub._speed > 3.0 and absf(hub._yaw_rate) > 0.25
					"jump":
						var jl: float = hub._anim.get_animation("jump").length
						ready = hub._jump_t < jl - 0.75
				if ready:
					break
			hub._yaw = hub._heading + PI * 0.5   # side on
			hub._pitch = 0.18
			hub._dist = 3.6
			hub._place_cam(1.0)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_move_%s.png" % [n, kind])
			n += 1
			continue
		if parts[0] == "hub" or parts[0] == "charsel":
			# the walking garage (build 145): hub:<hall|customs>:<x>:<z>:<facing deg>[:<cam yaw deg>:<pitch>:<dist>]
			# in the place's own frame; charsel[:<id>] the character picker
			_go("home")
			if parts[0] == "charsel":
				_character_modal(false)
				if parts.size() > 1:
					hub.set_character(parts[1])
			else:
				var sp := parts[1]
				if hub.space != sp:
					hub.spawn(sp)
					hub_space_changed(sp)
				var at: Vector3 = hub._hw(float(parts[2]), float(parts[3])) if sp == "hall" else hub._cw(float(parts[2]), float(parts[3]))
				var face_a := deg_to_rad(float(parts[4])) if parts.size() > 4 else 0.0
				var face: Vector3 = (hub._hdir(sin(face_a), cos(face_a)) if sp == "hall" else Vector3(sin(face_a), 0, cos(face_a)))
				hub.spawn(sp, at, face)
				if parts.size() > 5:
					hub._yaw = hub._heading + PI + deg_to_rad(float(parts[5]))
					hub._pitch = float(parts[6]) if parts.size() > 6 else hub._pitch
					hub._dist = float(parts[7]) if parts.size() > 7 else hub._dist
					hub._place_cam(1.0)
			for i in 30:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s.png" % [n, p.replace(":", "_")])
			print("HUBSHOT %s draws %d objects %d prims %d vram MB %d" % [p, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])
			if OS.get_environment("APEX_HUB_BOARDS") != "":
				for k in hub._boards:
					hub._boards[k].get_texture().get_image().save_png("/tmp/menu/board_%s.png" % k)
				hub.player.get_node("Blob").visible = false
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_noblob.png" % n)
			n += 1
			if parts[0] == "charsel":
				_close_modal()
				hub.preview(false)
			continue
		if parts[0] == "cardview":
			_go("cards")
			_card_modal(Trophies.def(parts[1]))
			for i in 20:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_cardview_%s.png" % [n, parts[1]])
			n += 1
			_close_modal()
			continue
		if parts[0] == "reveal":
			# the unlock: frames through the slide, the flip and the confetti, then collect
			game.remove_meta("no_reveal")
			_check_cards()
			var t0 := Time.get_ticks_msec()
			var ats := [250, 700, 1250, 1500, 1750, 2300, 3200]
			if OS.get_environment("APEX_REVEAL_AT") != "":
				ats = Array(OS.get_environment("APEX_REVEAL_AT").split(",")).map(func(x): return int(x))
			for at in ats:
				while Time.get_ticks_msec() - t0 < at:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_reveal_%04d.png" % [n, at])
			for rv in get_tree().root.find_children("*", "Control", true, false):
				if rv.has_method("_collect"):
					rv._collect()
			for i in 20:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_reveal_collect.png" % n)
			n += 1
			continue
		if parts[0] == "tap":
			var bt := _find_button(ui, parts[1])
			if bt == null:
				bt = _find_button(get_tree().root, parts[1])   # overlays like tilt calibration
			if bt:
				var c := bt.get_global_rect().get_center()
				for pressed in [true, false]:
					var ev := InputEventMouseButton.new()
					ev.button_index = MOUSE_BUTTON_LEFT
					ev.pressed = pressed
					ev.position = c
					ev.global_position = c
					Input.parse_input_event(ev)
					await get_tree().process_frame
				var mv := InputEventMouseMotion.new()
				mv.position = c
				mv.global_position = c
				Input.parse_input_event(mv)
			for i in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_tap_%s.png" % [n, parts[1]])
			n += 1
			continue
		if parts[0] == "car":
			# the showroom swap, caught part way through and settled
			show_car(parts[1])
			var done_f := 0
			for k in [6, 14, 24, 50]:
				while done_f < k:
					await get_tree().process_frame
					done_f += 1
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_car_%s_f%02d.png" % [n, parts[1], k])
			n += 1
			continue
		if parts[0] == "view":
			# the showroom from any point, menus hidden (build 132): view:x/y/z/tx/ty/tz/fov
			var vp := parts[1].split("/")
			ui.visible = false
			cam.h_offset = 0.0
			cam.v_offset = 0.0
			cam.position = Vector3(float(vp[0]), float(vp[1]), float(vp[2]))
			cam.look_at(Vector3(float(vp[3]), float(vp[4]), float(vp[5])), Vector3.UP)
			var fov0 := cam.fov
			cam.fov = float(vp[6]) if vp.size() > 6 else fov0
			for i in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_view.png" % n)
			cam.fov = fov0
			ui.visible = true
			_place_cam()
			n += 1
			continue
		if parts[0] == "gtour":
			# the Grand Tour's event card (update 93)
			_go("career")
			_event_modal(game.grand_tour_event())
			for i in 20:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_gtour.png" % n)
			n += 1
			continue
		if parts[0] == "dragrun":
			# a drag run's card: you and the rival, PI against PI
			_go("drag")
			_drag_modal(game.drag_event(parts[1]))
			for i in 15:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_dragrun.png" % n)
			n += 1
			_close_modal()
			continue
		if parts[0] == "testdrive":
			_go("garage")
			_test_drive_pick()
			for i in 15:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_testdrive.png" % n)
			n += 1
			_close_modal()
			continue
		if parts[0] == "layout":
			# the button layout editor, with the handbrake picked, moved and made bigger
			var ed = SettingsPanel.LayoutEditor.open(get_tree(), game)
			for i in 10:
				await get_tree().process_frame
			ed._select("hand")
			ed.pads["hand"].position += Vector2(-60, -120)
			ed._store("hand")
			ed.size_s.value = 1.3
			for i in 8:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_layout.png" % n)
			n += 1
			if parts.size() > 1 and parts[1] == "save":
				ed.save()
			else:
				ed.close()
			continue
		if parts[0] == "srnd":
			var se: Dictionary = {}
			for x in game.series_events(parts[1]):
				if int(x.round_i) == int(parts[2]):
					se = x
			_series_modal(se)
			for i in 15:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_srnd.png" % n)
			n += 1
			_close_modal()
			continue
		if parts[0] == "event":
			_event_modal(game.event(parts[1]))
			for i in 15:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_event_%s.png" % [n, parts[1]])
			n += 1
			_close_modal()
			continue
		if parts[0] == "fold":
			# (build 139) open a folding row on the page in view ("fold:tune_arb_r"), and with a
			# value ("fold:tune_arb_r:0.8") set that tune key too, so the Save bar shows unsaved
			_fold_open = parts[1]
			if parts.size() > 2 and parts[1].begins_with("tune_"):
				game.set_tune(game.current(), parts[1].trim_prefix("tune_"), float(parts[2]))
			_go(page)
			for i in 6:
				await get_tree().process_frame
			for r in _fold_rows:
				if r[0] == parts[1] and is_instance_valid(_page_sc):
					_page_sc.ensure_control_visible(r[1])
			for i in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_fold.png" % n)
			n += 1
			continue
		if parts[0] == "scroll":
			# scroll the page's list to the bottom (or a pixel offset) and take a picture
			for sc in content.find_children("*", "ScrollContainer", true, false):
				var sbar := (sc as ScrollContainer).get_v_scroll_bar()
				(sc as ScrollContainer).scroll_vertical = int(parts[1]) if parts.size() > 1 else int(sbar.max_value)
			for i in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_scroll.png" % n)
			n += 1
			continue
		if parts.size() > 1:
			match parts[0]:
				"career":
					career_cls = parts[1]
				"dealer":
					dealer_cls = parts[1]
				"garage":
					garage_tab = parts[1]
		_go(parts[0])
		for i in 25:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/menu/%02d_%s.png" % [n, p.replace(":", "_")])
		n += 1
	get_tree().quit()


# ------------------------------------------------------------------ 3D showroom
func _showroom() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.53, 0.6)
	env.ambient_light_energy = 0.22
	# Filmic stays here (build 143): under the strong overhead key ACES washed bright paint toward
	# white, and the showroom is about the paint
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_hdr_threshold = 1.2
	# build 132 (Jesse): the stage stands in the middle of his luxury garage now, so the old black
	# fog that swallowed everything past the lights is only a light haze down the far end of the hall
	env.fog_enabled = true
	env.fog_light_color = Color(0.035, 0.03, 0.028)
	env.fog_density = 0.012
	# a studio "sky" that only the paint sees: soft boxes overhead and a light strip at the horizon
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = Shaders.STUDIO_SKY
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# the dark floor pools band in 8-bit; a dither in the tonemap smooths them (menu only)
	get_viewport().use_debanding = true
	tree_exiting.connect(func(): get_viewport().use_debanding = false)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# the stage (build 36, Jesse: the rings looked weird; pitch black with little lights round
	# the car pointing in at it). A black floor with a soft pool under the car, and six small
	# floor fixtures in a ring, each a real spot light aimed at the car with a faint beam.
	# Six fixture spots + the overhead key stay inside the Mobile renderer's 8 spots per mesh.
	# Build 132 (Jesse: "you are in this luxury garage when you boot up the game"): the black
	# floor is now a low round display plinth in the middle of his garage, fixtures and all.
	_garage_room()
	_bay_pools()
	var floor := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = PLINTH_R
	pm.bottom_radius = PLINTH_R + 0.04
	pm.height = PLINTH_H
	pm.radial_segments = 96
	pm.rings = 1
	floor.mesh = pm
	floor.position.y = -PLINTH_H * 0.5
	var fm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
uniform float n = 6.0;
uniform float rad = 4.6;
uniform float off = 0.672;
varying vec3 wp;
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){ float d = length(wp.xz);
vec3 c = vec3(0.05,0.052,0.06) * exp(-d * d * 0.07);
// a small warm spill on the floor in front of each fixture
float a = atan(wp.z, wp.x) - off;
float seg = 6.28318 / n;
float k = floor(a / seg + 0.5);
float aa = off + k * seg;
vec2 f = vec2(cos(aa), sin(aa)) * rad;
vec2 dir = -normalize(f);
vec2 q = wp.xz - f;
float along = dot(q, dir);
float across = abs(q.x * dir.y - q.y * dir.x);
float w = 0.12 + max(along, 0.0) * 0.22;
float spill_k = smoothstep(0.1, 0.35, along) * exp(-along * 1.25) * exp(-across * across / (w * w));
vec3 spill = vec3(1.0,0.9,0.75) * spill_k * 0.3;
EMISSION = spill;
ALBEDO = c + vec3(0.012, 0.012, 0.014); ROUGHNESS = 0.32; METALLIC = 0.0; SPECULAR = 0.16 * exp(-d * d * 0.06) + 0.04; }"""
	fm.shader = sh
	floor.material_override = fm
	floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor.layers = 2   # the fixtures skip the floor: their grazing cones drew ink-blot shapes
	add_child(floor)
	_fixtures()
	turntable = Node3D.new()
	add_child(turntable)
	# overhead key, the only light that casts, so the car sits on its own shadow
	var key := SpotLight3D.new()
	key.position = Vector3(0.0, 8.0, 1.5)
	key.look_at_from_position(key.position, Vector3(0, 0.3, 0), Vector3.UP)
	key.spot_range = 14.0
	key.spot_angle = 30.0
	key.spot_angle_attenuation = 1.8
	key.light_energy = 6.0
	key.light_specular = 0.6
	key.shadow_enabled = true
	key.light_color = Color(1.0, 0.97, 0.92)
	add_child(key)
	cam = Camera3D.new()
	cam.fov = 34.0
	add_child(cam)
	cam.make_current()
	_frame_cam(5.0, true)


const PLINTH_R := 5.4     # the display plinth the car and its six fixtures stand on (build 132)
const PLINTH_H := 0.12
const GARAGE_LAYER := 8   # the garage hall: only its own lamps and the key light reach it
const PARKED_LAYER := 1 << 11   # the cars in the bays (build 155): the hall's lamps reach them too
## how high the showroom camera sits, per metre back from the car. 0.25 until build 132; lower
## now so the view runs level down the garage hall and its far end shows above the car
const CAM_RISE := 0.15

## Jesse's luxury garage (build 132, his nightline_luxury_garage.glb, cut to its finished state:
## no dirt lot, scaffolding, frame or gardens outside, no build animation). A 32 x 78 m hall,
## marble floor, gold trim, 25 parking bays along the walls and warm light strips. The plinth
## sits on the middle of the hall's floor; the camera looks down the hall past the car.
## Lit cheaply for phones: no shadows from it, a few unshadowed lamps that touch only the hall,
## and its own glowing strips. Low graphics keeps two lamps, Medium four, High six.
const FLOOR_SHADER := """shader_type spatial;
uniform vec4 tint : source_color = vec4(0.6, 0.58, 0.55, 1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_tex = false;
uniform sampler2D fx_noise : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = tint.rgb * (has_tex ? texture(albedo_tex, UV).rgb : vec3(1.0));
	// 1.2 m slabs, each a shade off its neighbours, with a fine dark seam
	vec2 g = wp.xz / 1.2;
	vec2 f = fract(g);
	vec2 fw = max(fwidth(g), vec2(0.0005)) * 1.5;
	float seam = 1.0 - smoothstep(0.0, 0.006 + fw.x, min(f.x, 1.0 - f.x)) * smoothstep(0.0, 0.006 + fw.y, min(f.y, 1.0 - f.y));
	float slab = texture(fx_noise, (floor(g) + 0.5) / 64.0).g;
	float n = texture(fx_noise, wp.xz * 0.35).r;
	float n2 = texture(fx_noise, wp.xz * 2.1 + 5.0).b;
	c *= 0.92 + 0.12 * slab;
	c = mix(c, c * 0.35, seam * 0.8);
	ALBEDO = c;
	ROUGHNESS = clamp(0.14 + 0.16 * n + 0.08 * n2 + 0.3 * seam, 0.05, 0.6);
	SPECULAR = 0.55;
}
"""


func _garage_room() -> void:
	# the hall is turned so the showroom camera (behind the car's front quarter, see _place_cam)
	# looks straight down its length: the bays, gold trim and ceiling strips run away to the far
	# wall behind the car, and there is room behind the camera for Inspect to swing round
	var pivot := Node3D.new()
	pivot.rotation.y = atan2(-0.62, 0.78)
	add_child(pivot)
	_hall_pivot = pivot
	var hall: Node3D = load("res://assets/garage/garage.glb").instantiate()
	# the marble's top is 0.2 m up in the model; sink it so the plinth stands proud of it
	hall.position.y = -0.2 - PLINTH_H
	pivot.add_child(hall)
	for n in hall.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.layers = GARAGE_LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m == null:
				continue
			m = m.duplicate()
			# night in the hall: the pale stone and plaster are toned down so the car stays the
			# brightest thing on screen and the warm strips glow against them (build 137, Jesse:
			# "could use better lighting": a step brighter all round, still evening)
			match m.resource_name:
				"emission":
					m.emission_energy_multiplier = 4.2
				"marble":
					# build 143 (Jesse's graphics brief): laid in slabs with fine seams, and the
					# polish varies across each slab, so the strips and spots smear across it in
					# streaks instead of one even sheen
					var fl := ShaderMaterial.new()
					fl.shader = Shader.new()
					fl.shader.code = FLOOR_SHADER
					fl.set_shader_parameter("tint", Color(0.6, 0.58, 0.55))
					fl.set_shader_parameter("albedo_tex", m.albedo_texture)
					fl.set_shader_parameter("has_tex", m.albedo_texture != null)
					fl.set_shader_parameter("fx_noise", Shaders.noise_tex())
					mi.set_surface_override_material(i, fl)
					continue
				"ivory", "cream", "stone":
					m.albedo_color = m.albedo_color * Color(0.62, 0.61, 0.6)
				"oak", "wood", "frame":
					m.albedo_color = m.albedo_color * Color(0.75, 0.73, 0.7)
				"glass":
					m.albedo_color = Color(0.03, 0.06, 0.1)
					m.roughness = 0.12
					m.metallic = 0.3
				"door", "charcoal":
					m.roughness = minf(m.roughness, 0.4)
			mi.set_surface_override_material(i, m)
	var q: int = game.quality() if game else 1
	# the hall's reflection (build 143): drawn once when the menu opens, so the floor and the
	# car's paint and glass show the warm strips, the lamps and the bays; nothing is redrawn after
	# (as on the tracks: on an app still on the default 64-probe atlas, High only)
	if q >= 2 or (q >= 1 and int(ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count", 64)) <= 8):
		var rp := ReflectionProbe.new()
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.size = Vector3(44, 14, 60)
		rp.origin_offset = Vector3(0, 1.0, 0)
		rp.box_projection = true
		rp.interior = true
		rp.enable_shadows = false
		rp.max_distance = 60.0
		rp.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		rp.intensity = 0.45
		rp.position = Vector3(0, 2.0, -8.0)
		pivot.add_child(rp)
	# in the hall's own frame: -z runs away from the camera down the hall
	var lamps := [Vector3(0, 6.6, -8.0), Vector3(0, 6.6, -26.0), Vector3(-9.0, 5.8, -16.0), Vector3(9.0, 5.8, -16.0), Vector3(-9.0, 5.8, 4.0), Vector3(9.0, 5.8, 4.0)]
	var count: int = [2, 4, 6][q]
	for i in count:
		var o := OmniLight3D.new()
		o.position = lamps[i]
		o.omni_range = 20.0
		o.omni_attenuation = 1.1
		o.light_energy = 3.8 if count == 2 else 2.9
		o.light_specular = 0.5
		o.light_color = Color(1.0, 0.86, 0.68)
		o.light_cull_mask = GARAGE_LAYER | PARKED_LAYER
		o.shadow_enabled = false
		pivot.add_child(o)
	# a warm strip of light round the foot of the plinth
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = PLINTH_R + 0.03
	tm.outer_radius = PLINTH_R + 0.07
	tm.rings = 96
	tm.ring_segments = 6
	rim.mesh = tm
	rim.position.y = -PLINTH_H + 0.02
	var rm := ShaderMaterial.new()
	rm.shader = Shader.new()
	rm.shader.code = Shaders.LIGHTSTRIP
	rm.set_shader_parameter("col", Color(1.0, 0.72, 0.38))
	rm.set_shader_parameter("energy", 2.4)
	rim.material_override = rm
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.layers = GARAGE_LAYER
	add_child(rim)


## The garage's 25 parking bays (build 137, Jesse: "the background garage could use better
## lighting. Maybe you can put some of the players owned cars in the parking slots"), read off
## garage.glb's bay pads: [x, z, the pad's long axis in degrees from +x toward +z] in the hall's
## own frame (before the pivot turns it). West bays run 155 degrees, east bays 25.
const BAYS_W := [-33.3, -27.75, -22.2, -16.65, -11.1, -5.55, 0.0, 5.55, 11.1, 16.65, 22.2, 27.75, 33.3]
const BAYS_E := [-30.52, -24.98, -19.42, -13.87, -8.32, -2.78, 2.77, 8.32, 13.88, 19.42, 24.98, 30.52]
const BAY_X := 10.65
const BAY_Y := 0.22 - 0.2 - PLINTH_H   # the pad's top: 0.22 m up in the model, which sits 0.2 + PLINTH_H down
## Parked cars by graphics setting: Low, Medium, High. Each is a whole car model in view.
const PARK_MAX := [4, 8, 14]
var _hall_pivot: Node3D
var _parked := {}          # car id -> the parked model (or null while it loads)
var _bays: Array = []      # [x, z, deg] in the order they fill: the ones in view first
var _park_order: Array = []   # the parked car ids, bay by bay


## Bays in the order they fill: down the hall in front of the camera (-z), nearest first from the
## ones that show whole on screen (the two closest sit half off the screen's edges), then those two,
## then the ones behind the camera.
func _bay_order() -> Array:
	var all := []
	for z in BAYS_W:
		all.append([-BAY_X, float(z), 155.0])
	for z in BAYS_E:
		all.append([BAY_X, float(z), 25.0])
	var ahead := all.filter(func(b): return b[1] < -7.0)
	var edge := all.filter(func(b): return b[1] < -1.5 and b[1] >= -7.0)
	var behind := all.filter(func(b): return b[1] >= -1.5)
	ahead.sort_custom(func(a, b): return a[1] > b[1])
	edge.sort_custom(func(a, b): return a[1] < b[1])
	behind.sort_custom(func(a, b): return a[1] < b[1])
	return ahead + edge + behind


## A soft pool of light on every bay, as if a downlight hung over each one: drawn, not lit (one
## multimesh of additive quads), so it costs nothing on the phone and needs none of the eight lights
## the Mobile renderer allows a mesh.
func _bay_pools() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var quad := PlaneMesh.new()
	quad.size = Vector2(7.2, 3.6)
	mm.mesh = quad
	var bays := _bay_order()
	mm.instance_count = bays.size()
	for i in bays.size():
		var b: Array = bays[i]
		var t := Transform3D(Basis(Vector3.UP, -deg_to_rad(float(b[2]))), Vector3(b[0], BAY_Y + 0.012, b[1]))
		mm.set_instance_transform(i, t)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec3 col = vec3(1.0, 0.78, 0.52);
uniform float energy = 0.3;
void fragment(){
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q * vec2(1.0, 1.05));
	float k = 1.0 - smoothstep(0.15, 1.0, r);
	ALBEDO = col * energy * k * k;
}"""
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = GARAGE_LAYER
	_hall_pivot.add_child(mi)


## Park the owned cars that aren't on the plinth in the bays, the ones in view first, as many as
## the graphics setting allows. Called when the garage changes; models load in the background one
## at a time so opening the menu doesn't hitch.
func _park_cars() -> void:
	if _hall_pivot == null or game == null:
		return
	if _bays.is_empty():
		_bays = _bay_order()
	var want: Array = game.save.owned.keys().filter(func(id): return game.by_id.has(id) and str(id) != game.current())
	# the latest bought first, so a new car shows up near the front
	want.reverse()
	want = want.slice(0, PARK_MAX[clampi(game.quality(), 0, 2)])
	_park_order = want
	for id in _parked.keys():
		if not id in want:
			if is_instance_valid(_parked[id]):
				_parked[id].queue_free()
			_parked.erase(id)
	for i in want.size():
		var id: String = want[i]
		if _parked.has(id):
			_place_parked(id, i)
			continue
		_parked[id] = null
		_load_parked(id)


func _place_parked(id: String, i: int) -> void:
	var n = _parked.get(id)
	if n == null or not is_instance_valid(n) or i >= _bays.size():
		return
	var b: Array = _bays[i]
	var a := deg_to_rad(float(b[2]))
	# the pad's long axis points into the wall; the car backs in and faces the aisle
	var fwd := -Vector2(cos(a), sin(a))
	n.position = Vector3(b[0], BAY_Y, b[1]) - Vector3(fwd.x, 0.0, fwd.y) * 0.35
	n.rotation = Vector3(0.0, atan2(-fwd.x, -fwd.y), 0.0)
	n.visible = id != show_id


func _load_parked(id: String) -> void:
	var path := "res://assets/cars/" + str(game.base(id).file)
	ResourceLoader.load_threaded_request(path)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
		if not is_inside_tree() or not _parked.has(id):
			return
	var scn = ResourceLoader.load_threaded_get(path)
	if not (scn is PackedScene) or not _parked.has(id) or _parked[id] != null:
		return
	var inst: Node3D = (scn as PackedScene).instantiate()
	_fix_mats(inst)
	if game.rim(id) != "":
		CarRims.apply_static(inst, game.base(id), game.base(game.rim(id)))
	CarPaint.repaint(inst, id, game.paint(id))
	CarDecals.ride_visual(inst, game.ride(id))
	for mi in inst.find_children("*", "GeometryInstance3D", true, false):
		# lit by the hall's lamps, not the plinth's fixtures; no shadows. Its own layer (build 155),
		# so its underglow lands on the bay floor and not on the paint.
		(mi as GeometryInstance3D).layers = PARKED_LAYER
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# build 155 (Jesse: "these cars need to be displayed how they are customized... decals, rims,
	# stance, camber"): the stickers and the neon too, as on the stand and in a race
	CarDecals.apply(inst, game.decals(id))
	_parked_glow(inst, id)
	_camber_vis(inst, id)
	_hall_pivot.add_child(inst)
	_parked[id] = inst
	_place_parked(id, _park_order.find(id))


## A parked car's underglow, cast on the bay floor (the hall's own layer) rather than the
## showroom's, and kept off the car itself (its meshes are on PARKED_LAYER).
func _parked_glow(inst: Node3D, id: String) -> void:
	var hx: String = game.glow(id)
	if hx == "":
		return
	CarGlow.apply(inst, game.base(id).dims, hx)
	var dc := inst.get_node_or_null(CarGlow.NODE) as Decal
	if dc:
		dc.cull_mask = GARAGE_LAYER
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).layers = ((mi as MeshInstance3D).layers & ~(1 | CarGlow.CAR_LAYER)) | PARKED_LAYER


func _fixtures() -> void:
	const N := 6
	const RAD := 4.6
	var housing := CylinderMesh.new()
	housing.top_radius = 0.15
	housing.bottom_radius = 0.17
	housing.height = 0.34
	housing.radial_segments = 16
	housing.rings = 1
	var hm := StandardMaterial3D.new()
	# brushed aluminium (build 137: the near-black cans read as dark blobs in front of the car)
	hm.albedo_color = Color(0.5, 0.5, 0.52)
	hm.metallic = 0.35
	hm.roughness = 0.45
	var lens := CylinderMesh.new()
	lens.top_radius = 0.125
	lens.bottom_radius = 0.125
	lens.height = 0.02
	lens.radial_segments = 16
	lens.rings = 1
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(3.2, 3.0, 2.7)
	var stand := CylinderMesh.new()
	stand.top_radius = 0.03
	stand.bottom_radius = 0.2
	stand.height = 0.12
	stand.radial_segments = 16
	stand.rings = 1
	for i in N:
		# turned so the camera looks in between two fixtures rather than over one
		var ang := 0.672 + float(i) * TAU / N
		var pos := Vector3(cos(ang) * RAD, 0.0, sin(ang) * RAD)
		var base := MeshInstance3D.new()
		base.mesh = stand
		base.material_override = hm
		base.layers = 1 | GARAGE_LAYER   # the hall's lamps catch the fixtures too
		base.position = pos + Vector3(0, 0.06, 0)
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(base)
		# the can, tilted up at the car on its little yoke
		var head := Node3D.new()
		add_child(head)
		head.look_at_from_position(pos + Vector3(0, 0.3, 0), Vector3(0, 0.45, 0), Vector3.UP)
		var can := MeshInstance3D.new()
		can.mesh = housing
		can.material_override = hm
		can.layers = 1 | GARAGE_LAYER
		can.rotation.x = -PI * 0.5
		can.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.add_child(can)
		var glass := MeshInstance3D.new()
		glass.mesh = lens
		glass.material_override = lm
		glass.rotation.x = -PI * 0.5
		glass.position.z = -0.17
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.add_child(glass)
		var sp := SpotLight3D.new()
		sp.position.z = -0.18
		sp.spot_range = 9.0
		sp.spot_angle = 26.0
		sp.spot_angle_attenuation = 1.4
		sp.light_energy = 3.2
		sp.light_specular = 0.8
		sp.light_cull_mask = 1 | 4   # the stage and the car (a car with underglow sits on layer 3)
		sp.light_color = Color(1.0, 0.95, 0.88) if i % 2 == 0 else Color(0.9, 0.95, 1.0)
		head.add_child(sp)


func _frame_cam(length: float, instant := false) -> void:
	var to := 6.4 + length * 1.75
	if instant or _cam_len <= 0.0:
		_cam_len = length
		_place_cam()
		return
	var tw := create_tween()
	tw.tween_method(func(x: float):
		_cam_len = x
		_place_cam(), _cam_len, length, 0.6).set_trans(UI.TRANS).set_ease(Tween.EASE_IN_OUT)


func _place_cam() -> void:
	var d := 6.4 + _cam_len * 1.75
	if _inspect:
		# orbit round the car's middle
		var tgt := Vector3(0, 0.55, 0)
		# stay inside the garage hall (build 132): under its ceiling and clear of the side walls
		var dist := minf(_orb_dist, minf(6.4 / maxf(sin(_orb_pitch), 0.01), 14.0 / maxf(cos(_orb_pitch), 0.01)))
		if _stage != Transform3D():
			dist = minf(dist, 4.2)   # the shop is smaller than the hall
		cam.position = _stage * (tgt + Vector3(sin(_orb_yaw) * cos(_orb_pitch), sin(_orb_pitch), cos(_orb_yaw) * cos(_orb_pitch)) * dist)
		cam.look_at(_stage * tgt, Vector3.UP)
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		return
	# build 156 (Jesse: "Show the board instead"): the Race page looks at the race board on the
	# hall's back wall, not the car on the stand
	if page == "race" and hub != null and menu_board_cam():
		return
	if _stage != Transform3D():
		d = minf(d, 8.5)
	cam.position = _stage * Vector3(-d * 0.62, d * CAM_RISE, d * 0.78)
	cam.look_at(_stage * Vector3(0, 0.5, 0), Vector3.UP)
	# push the car toward the right of the screen, the panels live on the left; the dealer
	# puts it in the middle, a little up from the car strip along the bottom
	cam.h_offset = -(_cam_len * 0.62 + 1.6) * (1.0 - _cam_center)
	cam.v_offset = -0.035 * d * _cam_center


## The showroom camera on the race board, framed above the Race page's mode cards.
func menu_board_cam() -> bool:
	if not hub.has_method("board_view"):
		return false
	var v: Array = hub.board_view()
	if v.is_empty():
		return false
	cam.global_position = v[0]
	cam.look_at(v[1], Vector3.UP)
	cam.h_offset = 0.0
	cam.v_offset = 0.0
	return true


func show_car(id: String) -> void:
	if id == show_id or id == "":
		return
	show_id = id
	for pid in _parked:
		if _parked[pid] != null and is_instance_valid(_parked[pid]):
			_parked[pid].visible = pid != id
	# the swap is a slide across the showroom floor: the car on show glides out to one side as the
	# next glides in from the other and settles, all while the turntable keeps turning
	var side := _slide_dir()
	for c in turntable.get_children():
		if c.has_meta("leaving"):
			continue
		c.set_meta("leaving", true)
		var from: Vector3 = c.position
		var out := c.create_tween()
		out.tween_method(func(k: float):
			if is_instance_valid(c):
				c.position = from.lerp(turntable.to_local(turntable.global_position - side * 11.0), k), 0.0, 1.0, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		out.tween_callback(c.queue_free)
	var base: Dictionary = game.base(id)
	var scn: PackedScene = load("res://assets/cars/" + base.file)
	var inst := scn.instantiate()
	turntable.add_child(inst)
	_fix_mats(inst)
	if game.owned(id):
		if game.rim(id) != "":
			CarRims.apply_static(inst, base, game.base(game.rim(id)))
		inst.set_meta("rim", game.rim(id))
		CarPaint.repaint(inst, id, game.paint(id))
		CarDecals.ride_visual(inst, game.ride(id))
		CarDecals.apply(inst, game.decals(id))
		CarGlow.apply(inst, base.dims, game.glow(id))
	_camber_vis(inst, id)
	show_inst = inst
	_frame_cam(base.dims.length)
	inst.position = turntable.to_local(turntable.global_position + side * 11.0)
	var tw := inst.create_tween()
	tw.tween_method(func(k: float):
		if is_instance_valid(inst):
			inst.position = turntable.to_local(turntable.global_position + side * 11.0 * (1.0 - k)), 0.0, 1.0, 0.55).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT).set_delay(0.1)
	tw.tween_callback(func():
		if is_instance_valid(inst):
			inst.position = Vector3.ZERO)


## Your nemesis on the Goals screen (build 149, Jesse: "not sure what exactly the point is or how
## to beat the nemesis"): who, why, the feud's score and bounty, and what to do; with no nemesis,
## how one comes about and who's holding a grudge.
func _nemesis_card() -> Control:
	var nem: String = game.nemesis()
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.sb(Color(0.16, 0.04, 0.04, 0.92) if nem != "" else Color(1, 1, 1, 0.04), Color(UI.BAD, 0.7) if nem != "" else Color(1, 1, 1, 0.1), 18, 2 if nem != "" else 1, Vector4(20, 14, 20, 16)))
	var cv := UI.vbox(8)
	pc.add_child(cv)
	cv.add_child(UI.label("NEMESIS", 14, UI.BAD, UI.display(700)))
	if nem == "":
		var t := UI.label("No one's after you. Bump, pass or beat the same driver enough and they'll hold a grudge; the biggest grudge becomes your nemesis, and settling it on the track pays a bounty.", 14, UI.MUTED)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(t)
		var gl: Array = game.grudges()
		if not gl.is_empty():
			var names := []
			for gk in gl.slice(0, 3):
				names.append(str(gk[0]))
			cv.add_child(UI.label("Holding a grudge: " + ", ".join(names), 14, UI.GOLD, UI.body(600)))
		return pc
	var fd: Dictionary = game.feud()
	var top := UI.hbox(12)
	cv.add_child(top)
	var em := TextureRect.new()
	em.texture = Emblems.tex(Emblems.for_name(nem))
	em.custom_minimum_size = Vector2(54, 54)
	em.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	em.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	top.add_child(em)
	var nv := UI.vbox(0)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.add_child(UI.label(nem, 30, UI.TEXT, UI.display(700)))
	var e: Dictionary = game.save.rivals.get(nem, {})
	var why := []
	if int(e.get("hits", 0)) > 0:
		why.append("hit %d×" % int(e.hits))
	if int(e.get("passes", 0)) > 0:
		why.append("passed %d×" % int(e.passes))
	if int(e.get("beaten", 0)) > 0:
		why.append("beaten %d×" % int(e.beaten))
	nv.add_child(UI.label(("You've " + ", ".join(why)) if not why.is_empty() else "They want revenge", 13, UI.MUTED))
	# how to spot them on track (build 149: every driver races in their own style)
	var stl: Dictionary = DriverStyle.style(nem)
	var gname := ""
	for gl in CarGlow.GLOW:
		if gl[0] == str(stl.glow) and gl[0] != "":
			gname = "  ·  " + str(gl[1]).to_lower() + " neon"
	nv.add_child(UI.label(DriverStyle.kind_name(stl) + gname, 13, Color(1.0, 0.6, 0.55), UI.body(600)))
	top.add_child(nv)
	var bv := UI.vbox(0)
	bv.add_child(UI.caps("Bounty", 11, UI.GOLD))
	bv.add_child(UI.label("$" + GameS.fmt_money(int(fd.get("bounty", 0))), 26, UI.GOLD, UI.display(700)))
	top.add_child(bv)
	# the score: one pip a win, FEUD_WINS to settle it
	var pr := UI.hbox(8)
	for i in game.FEUD_WINS:
		var pip := PanelContainer.new()
		var won: bool = i < int(fd.get("wins", 0))
		pip.add_theme_stylebox_override("panel", UI.sb(UI.GOOD if won else Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.2), 8, 1, Vector4(14, 6, 14, 6)))
		pip.add_child(UI.label("✓" if won else str(i + 1), 15, UI.TEXT if not won else Color(0.05, 0.1, 0.05), UI.display(700), HORIZONTAL_ALIGNMENT_CENTER))
		pip.custom_minimum_size = Vector2(56, 34)
		pr.add_child(pip)
	pr.add_child(UI.spacer(6, 0))
	pr.add_child(UI.label("%d won  ·  %d lost" % [int(fd.get("wins", 0)), int(fd.get("losses", 0))], 14, UI.MUTED, UI.body(600)))
	cv.add_child(pr)
	var how := UI.label("Finish ahead of %s %d times to settle it. They join every race you enter with a field and race you hard; each time they finish ahead, their bounty grows." % [nem, game.FEUD_WINS], 14, UI.TEXT)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(how)
	return pc


## The tuned camber on a car shown in the garage or the hall (build 149), stock on one not owned.
func _camber_vis(inst: Node3D, id: String) -> void:
	if inst == null or not is_instance_valid(inst) or id == "":
		return
	var base: Dictionary = game.base(id)
	var cs := Perf.camber_stock(base)
	var tn: Dictionary = game.entry(id).get("tune", {}) if game.owned(id) else {}
	CarDecals.camber_visual(inst, base, float(tn.get("camber_f", cs.x)), float(tn.get("camber_r", cs.y)))


## Flat direction to the camera's right: the way the next car comes in from.
func _slide_dir() -> Vector3:
	var r: Vector3 = cam.global_basis.x if cam else Vector3.RIGHT
	r.y = 0.0
	return r.normalized() if r.length() > 0.01 else Vector3.RIGHT


func _fix_mats(n: Node) -> void:
	CarPaint.apply(n)


func _process(delta: float) -> void:
	_safe_t -= delta
	if _safe_t <= 0.0:
		_safe_t = 1.0
		_apply_safe_area()
	_clock_t -= delta
	if _clock_t <= 0.0:
		_clock_t = 1.0
		_tick_clocks()
	if _inspect:
		_inspect_pad(delta)
		return
	if hub and hub.space == "customs":
		return   # the car stands still in the service bay
	# slow turntable; a swipe across the showroom spins it and it eases back to the slow turn
	var rs := 0.0
	for j in (Input.get_connected_joypads() if page != "home" else []):
		var ax := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		if absf(ax) > 0.2:
			rs = ax
	if rs != 0.0:
		_spin_vel = lerpf(_spin_vel, rs * 2.5, 1.0 - exp(-delta * 6.0))
	_spin_vel = lerpf(_spin_vel, 0.22, 1.0 - exp(-delta * (0.8 if not _dragging and rs == 0.0 else 0.0)))
	_spin += delta * _spin_vel
	turntable.rotation.y = _spin


func _unhandled_input(event: InputEvent) -> void:
	if _inspect:
		_inspect_input(event)
		return
	# controller: B goes back, the shoulder buttons step through the pages
	if _titled:
		if (event is InputEventJoypadButton or event is InputEventKey) and event.pressed and _title_start.is_valid():
			_title_start.call()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if modal:
			_close_modal()
			_pad_focus.call_deferred()
		elif page == "dealer":
			UI._click()
			_go(_dealer_from)
		elif page == "garage":
			UI._click()
			_go(_garage_from)
		elif page == "series" and series_sel != "":
			UI._click()
			series_sel = ""
			_go("series")
		elif page in MODES:
			# a race mode steps back to the Race screen it was picked from (update 101)
			UI._click()
			_go("race")
		elif page != "home":
			UI._click()
			_go("home")
		else:
			# in the hub, Back is the pause: the settings
			UI._click()
			_go("settings")
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.pressed and modal == null:
		var order := ["home", "race", "garage", "dealer", "daily", "settings"]
		var k := order.find(_nav_key(page))
		if event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			UI._click()
			_go(order[(k + 1) % order.size()])
		elif event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			UI._click()
			_go(order[(k - 1 + order.size()) % order.size()])
	if modal:
		return
	if page == "home" and hub and hub.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		var vs := get_viewport().get_visible_rect().size
		if page == "race" and hub:
			_dragging = false   # the Race page looks at the board, no car to turn (build 156)
		elif page == "dealer" or page == "race":
			_dragging = event.pressed and event.position.y > 190 and event.position.y < vs.y - 300
		elif page == "garage":
			_dragging = event.pressed and event.position.x > vs.x * 0.47 and event.position.y > 130 and event.position.y < vs.y - 150
		else:
			_dragging = event.pressed and event.position.x > vs.x * 0.45
	elif event is InputEventScreenDrag and _dragging:
		_spin += event.relative.x * 0.006
		_spin_vel = clampf(event.velocity.x * 0.004, -6.0, 6.0)


# ------------------------------------------------------------------ frame
const NAV_W := 214   # the nav rail's width; pages start after it

## Keeps the menu clear of a camera cutout or rounded corner (build 35, Jesse: the S24's
## punch hole sat on the Garage button). Reads the display's safe area, scales it to the UI
## and pads that side; checked again now and then, as turning the phone moves the hole.
var _safe := Vector2(-1, -1)
var _safe_t := 0.0

func _apply_safe_area() -> void:
	if ui == null:
		return
	var l := 0.0
	var r := 0.0
	if OS.has_feature("mobile") or OS.get_environment("APEX_SAFE_TEST") != "":
		var scr := Vector2(DisplayServer.screen_get_size())
		var sa := Rect2(DisplayServer.get_display_safe_area())
		var t := OS.get_environment("APEX_SAFE_TEST")
		if t != "":
			scr = Vector2(get_viewport().get_visible_rect().size)
			sa = Rect2(float(t), 0, scr.x - float(t), scr.y)
		if scr.x > 0 and sa.size.x > 0:
			var k: float = get_viewport().get_visible_rect().size.x / scr.x
			l = maxf(0.0, sa.position.x) * k
			r = maxf(0.0, scr.x - sa.end.x) * k
		# a little more than the hole itself, so a thumb doesn't land on its edge
		if l > 0.0:
			l += 10.0
		if r > 0.0:
			r += 10.0
	var v := Vector2(l, r)
	if v.is_equal_approx(_safe):
		return
	_safe = v
	ui.offset_left = l
	ui.offset_right = -r


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.theme = UI.theme()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	# left gradient so text reads over the showroom
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.026, 0.032, 0.05, 0.96))
	g.set_color(1, Color(0.026, 0.032, 0.05, 0.0))
	# polish pass 2: hold it darker under the panels, so a showroom lamp behind the left column
	# no longer peeks out between the stat bars and buttons as a stray white mark
	g.add_point(0.78, Color(0.026, 0.032, 0.05, 0.94))
	g.add_point(0.86, Color(0.026, 0.032, 0.05, 0.66))
	g.add_point(0.94, Color(0.026, 0.032, 0.05, 0.2))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 900   # by offset: a set size fights the stretched anchors (build 150)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)
	left_shade = shade
	# build 132: the garage hall behind the menus is lit, so the header, the money and the top
	# row of buttons get a soft dark band of their own across the top of the screen
	var top := TextureRect.new()
	var tg := Gradient.new()
	tg.set_color(0, Color(0.026, 0.032, 0.05, 0.86))
	tg.set_color(1, Color(0.026, 0.032, 0.05, 0.0))
	tg.add_point(0.55, Color(0.026, 0.032, 0.05, 0.6))
	var tgt := GradientTexture2D.new()
	tgt.gradient = tg
	tgt.fill_from = Vector2(0, 0)
	tgt.fill_to = Vector2(0, 1)
	top.texture = tgt
	top.stretch_mode = TextureRect.STRETCH_SCALE
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 170
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(top)
	ui.move_child(top, shade.get_index())
	# nav rail: plain words, a red marker slides to the page you are on
	var rail := UI.vbox(1)
	rail.position = Vector2(22, 86)
	ui.add_child(rail)
	nav_rail = rail
	# update 101 (Jesse): the race modes moved behind one Race button, so the rail is six words
	for item in [["home", "Garage"], ["race", "Race"], ["garage", "Workshop"], ["dealer", "Dealer"], ["daily", "Goals"], ["cards", "Trophies"], ["settings", "Settings"]]:
		var b := Button.new()
		b.text = item[1]
		# bigger words and taller rows, easier to hit on a phone (build 35, Jesse)
		b.custom_minimum_size = Vector2(NAV_W - 30, 55)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_override("font", UI.display(600))
		b.add_theme_font_size_override("font_size", 27)
		var pid: String = item[0]
		b.pressed.connect(func():
			UI._click()
			_go(pid))
		rail.add_child(b)
		nav_buttons[pid] = b
		if pid == "daily":
			# a gold count of today's open challenges, so they're seen from every page
			goals_badge = UI.label("", 14, UI.CTA_TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
			goals_badge.add_theme_stylebox_override("normal", UI.sb(UI.GOLD, Color(0, 0, 0, 0), 11, 0, Vector4(7, 1, 7, 1)))
			goals_badge.custom_minimum_size = Vector2(24, 22)
			goals_badge.position = Vector2(104, 16)
			goals_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(goals_badge)
	nav_marker = ColorRect.new()
	nav_marker.color = UI.ACCENT
	nav_marker.size = Vector2(4, 28)
	nav_marker.position = Vector2(12, 86 + 13)
	nav_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(nav_marker)
	# top bar: the name on the left; level and credits on the right, as plain figures
	var logo := TextureRect.new()
	logo.texture = load("res://assets/ui/atr_logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logo.size = Vector2(188, 62)
	logo.position = Vector2(18, 14)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(logo)
	header_logo = logo
	header = UI.hbox(30)
	header.anchor_left = 1.0
	header.anchor_right = 1.0
	header.offset_left = -30
	header.offset_right = -30
	header.offset_top = 22
	header.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	header.alignment = BoxContainer.ALIGNMENT_END
	ui.add_child(header)
	var lv := UI.vbox(5)
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	level_l = UI.label("Level %d" % game.level(), 15, UI.TEXT, UI.body(600))
	lv.add_child(level_l)
	level_bar = Control.new()
	level_bar.custom_minimum_size = Vector2(96, 3)
	level_bar.draw.connect(func():
		level_bar.draw_rect(Rect2(Vector2.ZERO, level_bar.size), Color(1, 1, 1, 0.12))
		level_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(level_bar.size.x * _level_shown, level_bar.size.y)), UI.ACCENT))
	lv.add_child(level_bar)
	# polish pass (update 41): how far to the next level, not just a thin line
	var lvn: int = game.level()
	var to_go := maxi(GameS.xp_for_level(lvn + 1) - int(game.save.xp), 0)
	lv.add_child(UI.label("%s XP to level %d" % [GameS.fmt_money(to_go), lvn + 1], 11, UI.MUTED, UI.body(500)))
	profile_chip = Button.new()
	profile_chip.flat = true
	profile_chip.custom_minimum_size = Vector2(0, 50)
	profile_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	profile_chip.pressed.connect(func():
		UI._click()
		_go("profile"))
	header.add_child(profile_chip)
	_fill_chip()
	header.add_child(lv)
	money_l = UI.money(game.money(), 30)
	_money_shown = game.money()
	header.add_child(money_l)
	# page container
	content = Control.new()
	content.position = Vector2(NAV_W, 92)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = NAV_W
	content.offset_top = 88
	content.offset_right = -24
	content.offset_bottom = -20
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(content)
	toast_box = UI.vbox(8)
	toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_box.position = Vector2(-260, 18)
	toast_box.custom_minimum_size = Vector2(520, 0)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(toast_box)


# ------------------------------------------------------------------ the hub (build 145)
## The few controls over the walking garage: the pause (the settings) in the top corner.
func _build_hub_hud() -> void:
	_hub_hud = Control.new()
	_hub_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hub_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_hub_hud)
	ui.move_child(_hub_hud, content.get_index())
	var pause := Button.new()
	pause.text = "II   Pause"
	pause.add_theme_font_override("font", UI.display(700))
	pause.add_theme_font_size_override("font_size", 22)
	pause.custom_minimum_size = Vector2(150, 54)
	pause.focus_mode = Control.FOCUS_NONE   # A and the arrows belong to walking
	pause.position = Vector2(22, 20)
	UI.paint(pause, true, Color(0.05, 0.06, 0.09, 0.72), 27, Vector4(18, 8, 20, 8), UI.TEXT, Color(0, 0, 0, 0), Color(0, 0, 0, 0), UI.TEXT, Color(1, 1, 1, 0.18))
	pause.pressed.connect(func():
		UI._click()
		_go("settings"))
	_hub_hud.add_child(pause)
	_hub_hud.visible = false


## Walking (the hub) or a page: the hub's camera and player, or the showroom camera.
func _hub_on(on: bool) -> void:
	if hub == null:
		return
	if _hub_hud:
		_hub_hud.visible = on
	if on == hub.active:
		return
	hub.set_active(on)
	if on:
		_pad_focus.call_deferred()
		var cur: String = game.current()
		if cur != "" and show_id != cur:
			show_car(cur)
	else:
		cam.make_current()
		_place_cam()


## A desk, board, locker or car the player walked up to.
func _hub_use(action: String) -> void:
	if modal or page != "home":
		return
	if action.begins_with("car:"):
		_hub_car_modal(action.substr(4))
		return
	# build 154: the card's buttons by a car: put it on the stand, tune it, or race it
	for pre in ["drive:", "tune:", "race:"]:
		if action.begins_with(pre):
			var id := action.substr(pre.length())
			UI._click()
			if game.owned(id) and id != game.current():
				game.set_current(id)
				show_car(id)
				if pre == "drive:":
					_toast("%s is on the stand" % game.base(id).name)
			if pre == "tune:":
				_go("garage")
			elif pre == "race:":
				_go("race")
			return
	UI._click()
	match action:
		"locker":
			_character_modal(false)
		_:
			_go(action)


## Race or Tune by a car (build 155): that car goes on the stand, then the hub takes the player
## to the race board or the shop.
func hub_pick(id: String) -> void:
	if game.owned(id) and id != game.current():
		UI._click()
		game.set_current(id)
		show_car(id)
	else:
		UI._click()


## Through the doors to Lo-Fi Customs and back: the showroom stage (the car, and where the page
## camera looks from) moves to the shop's service bay with the player.
func hub_space_changed(to: String) -> void:
	if to == "customs":
		var bay: Vector3 = hub.bay_xf().origin
		_stage = Transform3D(Basis(Vector3.UP, atan2(0.78, -0.62)), bay)
		turntable.global_transform = Transform3D(Basis(Vector3.UP, PI + 0.35), bay)   # nose to the doors
	else:
		_stage = Transform3D()
		turntable.global_transform = Transform3D(Basis(Vector3.UP, _spin), Vector3.ZERO)
	var cur: String = game.current()
	if cur != "" and show_id != cur:
		show_car(cur)


## Tapped a car in the hall: drive it, or take it to the workshop.
func _hub_car_modal(id: String) -> void:
	var b: Dictionary = game.base(id)
	var cur: bool = id == game.current()
	var v := _modal(460)
	v.add_child(UI.heading(str(b.name), 34))
	v.add_child(UI.label("Your car right now" if cur else "Parked in your garage", 16, UI.MUTED, UI.body(600)))
	if not cur:
		v.add_child(UI.button("Drive this car", func():
			game.set_current(id)
			_close_modal()
			show_car(id)
			_toast("%s is on the stand" % b.name), true, 0, 52))
	v.add_child(UI.button("Tune & upgrade", func():
		if not cur:
			game.set_current(id)
		_close_modal()
		_go("garage"), cur, 0, 48))
	v.add_child(UI.button("Close", _close_modal, false, 0, 44))


var _ch_filter := "all"
var _ch_list: Array = []
var _ch_idx := 0


## Pick who walks the garage: on the first start, and at the locker. The character stands in front
## of the camera; the arrows step through the outfits.
func _character_modal(first: bool) -> void:
	_close_modal()
	page = "home"
	_set_full(true, 1.0)
	_hub_on(true)
	if _hub_hud:
		_hub_hud.visible = false
	var was: String = str(game.save.character)
	hub.preview(true, first)
	modal = Control.new()
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(modal)
	var p := UI.panel(Vector4(30, 20, 30, 22), Color(0.07, 0.08, 0.11, 0.9), 22)
	p.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	p.custom_minimum_size = Vector2(760, 0)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_left = -380
	p.offset_right = 380
	p.offset_bottom = -18
	modal.add_child(p)
	var v := UI.vbox(10)
	p.add_child(v)
	var top := UI.hbox(14)
	v.add_child(top)
	var ttl := UI.label("Choose your driver" if first else "Change character", 30, UI.TEXT, UI.display(700))
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(ttl)
	var chips := {}
	for f in [["all", "All"], ["m", "Men"], ["f", "Women"]]:
		var key: String = f[0]
		var cb := Button.new()
		cb.text = f[1]
		cb.custom_minimum_size = Vector2(92, 42)
		cb.add_theme_font_override("font", UI.display(600))
		cb.add_theme_font_size_override("font_size", 18)
		top.add_child(cb)
		chips[key] = cb
	var row := UI.hbox(16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var prev := UI.button("‹", func(): pass, false, 76, 64)
	row.add_child(prev)
	var mid := UI.vbox(2)
	mid.custom_minimum_size = Vector2(300, 0)
	row.add_child(mid)
	var nm := UI.label("", 34, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER)
	mid.add_child(nm)
	var cnt := UI.label("", 15, UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER)
	mid.add_child(cnt)
	var nxt := UI.button("›", func(): pass, false, 76, 64)
	row.add_child(nxt)
	var choose := UI.button("Choose", func(): pass, true, 190, 60)
	row.add_child(choose)
	var show := func():
		var id: String = _ch_list[_ch_idx]
		nm.text = Characters.display_name(id)
		cnt.text = "%s  ·  %d of %d" % ["Man" if Characters.gender(id) == "m" else "Woman", _ch_idx + 1, _ch_list.size()]
		hub.set_character(id)
	var refilter := func(f: String, keep: String):
		_ch_filter = f
		_ch_list = Characters.ids().filter(func(i): return f == "all" or Characters.gender(i) == f)
		_ch_idx = maxi(_ch_list.find(keep), 0)
		for k in chips:
			UI.paint(chips[k], k == f, UI.CTA, 21, Vector4(12, 6, 12, 6), UI.CTA_TEXT, Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.14), UI.MUTED)
		show.call()
	for k in chips:
		var key: String = k
		(chips[k] as Button).pressed.connect(func():
			UI._click()
			refilter.call(key, _ch_list[_ch_idx] if not _ch_list.is_empty() else ""))
	prev.pressed.connect(func():
		_ch_idx = (_ch_idx - 1 + _ch_list.size()) % _ch_list.size()
		show.call())
	nxt.pressed.connect(func():
		_ch_idx = (_ch_idx + 1) % _ch_list.size()
		show.call())
	choose.pressed.connect(func():
		game.save.character = _ch_list[_ch_idx]
		game.save_game()
		_close_modal()
		hub.preview(false)
		hub.jump()   # a little hop for the new look
		if first and (not game.save.starter or game.save.owned.is_empty()):
			_starter_modal()
		else:
			_go("home"))
	if not first:
		var cancel := UI.button("Keep current", func():
			hub.set_character(was)
			_close_modal()
			hub.preview(false)
			_go("home"), false, 0, 42)
		v.add_child(cancel)
	refilter.call("all", was if was != "" else str(Characters.ids()[0]))
	UI.fade_in(modal, 0.25)


## Cold start: the key art with "Tap to start". Returning from a race skips it.
func _title() -> bool:
	if game.has_meta("title_done") or OS.get_environment("APEX_MENU_SHOTS") != "" and OS.get_environment("APEX_TITLE") == "":
		return false
	if DisplayServer.get_name() == "headless":
		return false
	game.set_meta("title_done", true)
	_titled = true
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	layer.add_child(root)
	var art := TextureRect.new()
	art.texture = load("res://assets/ui/atr_keyart.png")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(art)
	# a soft shade along the bottom so the prompt reads over the road
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.04, 0.09, 0.0))
	g.set_color(1, Color(0.03, 0.04, 0.09, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -120
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	var tap := UI.label("Tap to start", 20, UI.TEXT, UI.display(600), HORIZONTAL_ALIGNMENT_CENTER)
	tap.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	tap.offset_left = -200
	tap.offset_right = 200
	tap.offset_top = -46
	tap.offset_bottom = -18
	tap.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	tap.add_theme_constant_override("shadow_offset_y", 2)
	tap.modulate.a = 0.0
	root.add_child(tap)
	var ver := UI.label("v%s" % GameS.VERSION, 13, Color(1, 1, 1, 0.55))
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -120
	ver.offset_right = -22
	ver.offset_top = -38
	ver.offset_bottom = -16
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(ver)
	# picks up seamlessly from the launch splash with a slow push-in; then the prompt breathes
	art.pivot_offset = get_viewport().get_visible_rect().size * Vector2(0.5, 0.42)
	var tw := art.create_tween()
	tw.tween_property(art, "scale", Vector2(1.04, 1.04), 8.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var pulse := tap.create_tween()
	pulse.tween_interval(0.7)
	pulse.tween_property(tap, "modulate:a", 1.0, 0.5)
	pulse.tween_callback(func():
		var loop := tap.create_tween().set_loops()
		loop.tween_property(tap, "modulate:a", 0.45, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		loop.tween_property(tap, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT))
	ui.visible = false
	var done := [false]
	var start := func():
		if done[0]:
			return
		done[0] = true
		UI._click()
		ui.visible = true
		_titled = false
		_opening(true)
		if modal == null:
			_first_page = true
			_go(page)
		for cb in _after_title:
			cb.call()
		_after_title.clear()
		var out := root.create_tween()
		out.tween_property(root, "modulate:a", 0.0, 0.45).set_trans(UI.TRANS).set_ease(UI.EASE)
		out.tween_callback(layer.queue_free)
	root.gui_input.connect(func(ev: InputEvent):
		if (ev is InputEventMouseButton or ev is InputEventScreenTouch) and not ev.pressed:
			start.call())
	_title_start = start
	if OS.get_environment("APEX_TITLE") != "":
		_title_shot.call_deferred()
	return true


func _title_shot() -> void:
	for i in 10:
		await get_tree().process_frame
	await get_tree().create_timer(2.6).timeout
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("/tmp/menu")
	get_viewport().get_texture().get_image().save_png("/tmp/menu/title.png")
	if _title_start.is_valid():
		_title_start.call()
	await get_tree().create_timer(1.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/menu/title_after.png")
	get_tree().quit()


func _later(cb: Callable) -> void:
	if _titled:
		_after_title.append(cb)
	else:
		cb.call()


## Credits count to their new value instead of jumping.
func _opening(after_title := false) -> void:
	if not after_title and _title():
		return
	if not after_title:
		var veil := ColorRect.new()
		veil.color = Color(0.028, 0.035, 0.055)
		veil.set_anchors_preset(Control.PRESET_FULL_RECT)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(veil)
		ui.move_child(veil, 0)
		var tw := veil.create_tween()
		tw.tween_property(veil, "modulate:a", 0.0, 0.6).set_trans(UI.TRANS).set_ease(UI.EASE)
		tw.tween_callback(veil.queue_free)
	UI.fade_in(header_logo, 0.4, 0.05)
	UI.stagger(nav_rail, 0.035, 0.3, 0.1)
	UI.fade_in(header, 0.4, 0.2)
	UI.fade_in(nav_marker, 0.4, 0.35)


func _refresh_money() -> void:
	var to = game.money()
	if to == _money_shown:
		money_l.text = "$" + GameS.fmt_money(to)
		return
	UI.count_to(money_l, float(_money_shown), float(to), func(x: float): return "$" + GameS.fmt_money(int(round(x))), 0.7)
	_money_shown = to


## The update card (build 34): says when an update is out, downloads it when the player
## taps Download, shows how far along it is, and restarts into it on Restart now.
var upd_card: PanelContainer
var _upd_bar: Control
var _upd_line: Label
var _upd_frac := 0.0

func _update_card() -> void:
	var ota := get_node_or_null("/root/Ota")
	if page == "settings":
		_go.call_deferred("settings")
	if is_instance_valid(upd_card):
		upd_card.queue_free()
	upd_card = null
	if ota == null or ota.dismissed or not ota.state in ["available", "downloading", "ready", "failed"]:
		return
	if ota.state == "failed" and ota.available_build == 0:
		return
	var p := UI.panel(Vector4(20, 16, 20, 16), Color(0.1, 0.114, 0.153, 0.97), 16)
	p.add_theme_stylebox_override("panel", UI.sb(Color(0.1, 0.114, 0.153, 0.97), Color(UI.GOOD, 0.5), 16, 2, Vector4(20, 16, 20, 16)))
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_right = -24
	p.offset_bottom = -92   # above the Inspect button
	p.offset_left = -24 - 430
	p.custom_minimum_size = Vector2(430, 0)
	var v := UI.vbox(8)
	p.add_child(v)
	var b: int = ota.available_build
	var title := ""
	var body := ""
	match ota.state:
		"available":
			title = "Update %d is out" % b
			body = ota.notes
		"downloading":
			title = "Downloading update %d" % b
			body = "You can keep playing while it downloads."
		"ready":
			title = "Update %d is ready" % b
			body = "Restart ATR Motorsport to start using it. Your progress is saved first."
		"failed":
			title = "Update %d didn't download" % b
			body = ota.last_status
	v.add_child(UI.label(title, 22, UI.TEXT, UI.display(700)))
	if body != "":
		var bl := UI.label(body, 14, UI.MUTED)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD
		bl.max_lines_visible = 4
		v.add_child(bl)
	if ota.state == "downloading":
		_upd_bar = Control.new()
		_upd_bar.custom_minimum_size = Vector2(0, 10)
		_upd_bar.draw.connect(func():
			var r := Rect2(Vector2.ZERO, _upd_bar.size)
			_upd_bar.draw_rect(r, Color(1, 1, 1, 0.1))
			_upd_bar.draw_rect(Rect2(r.position, Vector2(r.size.x * _upd_frac, r.size.y)), UI.GOOD))
		v.add_child(_upd_bar)
		_upd_line = UI.label("Starting…", 13, UI.MUTED)
		v.add_child(_upd_line)
	else:
		_upd_bar = null
		_upd_line = null
		var h := UI.hbox(10)
		h.alignment = BoxContainer.ALIGNMENT_END
		h.add_child(UI.button("Later", func():
			ota.dismissed = true
			_update_card(), false, 120, 46))
		match ota.state:
			"available":
				var mb := ""
				if ota.size_bytes > 0:
					mb = "  (%.0f MB)" % (ota.size_bytes / 1048576.0)
				h.add_child(UI.button("Download" + mb, func(): ota.download(), true, 0, 46))
			"ready":
				h.add_child(UI.button("Restart now", func(): ota.restart(), true, 0, 46))
			"failed":
				h.add_child(UI.button("Try again", func(): ota.download(), true, 0, 46))
		v.add_child(h)
	p.visible = not page in FULL and not _inspect
	ui.add_child(p)
	UI.fade_in(p, 0.25)
	upd_card = p


func _upd_progress(done: int, total: int) -> void:
	_upd_frac = clampf(float(done) / float(total), 0.0, 1.0) if total > 0 else 0.0
	if is_instance_valid(_upd_bar):
		_upd_bar.queue_redraw()
	if is_instance_valid(_upd_line):
		if total > 0:
			_upd_line.text = "%.1f of %.1f MB  ·  %d%%" % [done / 1048576.0, total / 1048576.0, int(_upd_frac * 100.0)]
		else:
			_upd_line.text = "%.1f MB" % (done / 1048576.0)


func _toast(text: String, t := 2.6) -> void:
	var p := UI.panel(Vector4(20, 12, 20, 12), Color(0.12, 0.137, 0.18, 0.97), 14)
	var tl := UI.label(text, 16, UI.TEXT, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD
	p.add_child(tl)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_child(p)
	UI.fade_in(p, 0.25)
	get_tree().create_timer(t).timeout.connect(func():
		if is_instance_valid(p):
			var tw := p.create_tween()
			tw.tween_property(p, "modulate:a", 0.0, 0.3)
			tw.tween_callback(p.queue_free))


func _move_marker(p: String) -> void:
	if nav_marker == null:
		return
	# a page with no side menu entry (the driver profile) lights none of them (update 41)
	# and the full-screen dealer, which hides the side menu, keeps the marker hidden too (build 81:
	# it showed as a stray red bar on the dealer's info card)
	p = _nav_key(p)
	nav_marker.visible = nav_buttons.has(p) and not _full
	if not nav_marker.visible:
		return
	var b: Button = nav_buttons[p]
	var y: float = nav_rail.position.y + b.position.y + (b.size.y - nav_marker.size.y) * 0.5
	var tw := nav_marker.create_tween()
	tw.tween_property(nav_marker, "position:y", y, 0.28).set_trans(UI.TRANS).set_ease(UI.EASE)
	# the level line fills to where the driver is
	var lp: float = game.level_progress()
	if absf(lp - _level_shown) > 0.001:
		var tl := level_bar.create_tween()
		tl.tween_method(func(x: float):
			_level_shown = x
			level_bar.queue_redraw(), _level_shown, lp, 0.6).set_trans(UI.TRANS).set_ease(UI.EASE)


## Page entrance: glide in from a little to the right. The very first page waits for the
## opening sequence.
func _enter(c: Control) -> void:
	# a refresh of the page already on screen (a garage tab, a sticker, an upgrade) swaps the
	# contents in place: no slide, and the list stays scrolled where it was
	if _refresh:
		return
	UI.slide_in(c, Vector2(22, 0), 0.34, 0.25 if _first_page else 0.0)
	_first_page = false


func _clear() -> void:
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()


func _go(p: String) -> void:
	# leaving the garage with unsaved edits asks first (build 139)
	if page == "garage" and p != "garage":
		if game.edit_pending():
			_ask_save(func(): _go(p))
			return
		game.edit_end()
	if _inspect:
		_end_inspect()
	var ota := get_node_or_null("/root/Ota")
	if ota:
		ota.check()
	if p == "dealer" and page != "dealer":
		_dealer_from = page if page != "" else "home"
	if p == "garage" and page != "garage":
		_garage_from = page if page not in ["", "dealer"] else "home"
	# the garage keeps its car to the right of its panel; the dealer and Race screen centre it
	# build 147 (Jesse: "this menu needs to be broken up ... no way to back out"): the hub is the
	# menu now, so no page shows the side menu; each desk's screen stands alone with its own Back
	_set_full(true, 0.3 if p == "garage" else (1.0 if (p in FULL or p == "home") else 0.0))
	content.offset_left = 24
	content.offset_top = 20 if (p in FULL or p == "home") else 92
	if is_instance_valid(upd_card):
		upd_card.visible = not p in FULL
	_refresh = p == page and content.get_child_count() > 0
	var keep := 0
	if _refresh and is_instance_valid(_page_sc):
		keep = _page_sc.scroll_vertical
	page = p
	_hub_on(p == "home")
	if p != "home" and cam:
		if hub and hub.has_method("race_lit"):
			hub.race_lit(p == "race")
		_place_cam()   # the Race page's board view on and off (build 156)
	for k in nav_buttons:
		var b: Button = nav_buttons[k]
		UI.paint(b, k == _nav_key(p), Color(0, 0, 0, 0), 10, Vector4(14, 8, 14, 8), UI.TEXT, Color(0, 0, 0, 0), Color(0, 0, 0, 0), UI.MUTED)
	_goals_badge()
	_move_marker.call_deferred(p)
	_pad_focus.call_deferred()
	_clear()
	match p:
		"home":
			pass   # the hub: walking round the garage (build 145)
		"race":
			_page_race()
		"career":
			_page_career()
		"series":
			_page_series()
		"drift":
			_page_drift()
		"special":
			_page_special()
		"drag":
			_page_drag()
		"quick":
			_page_quick()
		"garage":
			_page_garage()
		"dealer":
			_page_dealer()
		"daily":
			_page_daily()
		"cards":
			_page_cards()
		"settings":
			_page_settings()
		"profile":
			_page_profile()
	if _refresh and keep > 0 and is_instance_valid(_page_sc):
		_keep_scroll(_page_sc, keep)
	_refresh = false
	if _cards_armed:
		_check_cards.call_deferred()


## The side menu entry a page belongs to: the race modes all light Race (update 101).
func _nav_key(p: String) -> String:
	return "race" if p in MODES else p


func _goals_badge() -> void:
	if goals_badge == null:
		return
	var n := 0
	for d in game.dailies():
		if not d.done:
			n += 1
	goals_badge.text = str(n)
	goals_badge.visible = n > 0


# ------------------------------------------------------------------ daily countdown (update 101)
## Seconds until the daily set turns over at the phone's midnight.
func _daily_left() -> int:
	var now := Time.get_time_dict_from_system()
	return maxi(1, 86400 - (int(now.hour) * 3600 + int(now.minute) * 60 + int(now.second)))


## "5h 12m" (or "12m 30s" in the last hour); long: "05:12:30".
func _fmt_left(s: int, long := false) -> String:
	if long:
		return "%02d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
	if s >= 3600:
		return "%dh %02dm" % [s / 3600, (s / 60) % 60]
	return "%dm %02ds" % [s / 60, s % 60]


## A label that counts down to the next daily set. fmt holds one %s for the time left.
func _clock_label(fmt: String, size: int, color: Color, font: Font, long := false) -> Label:
	var l := UI.label(fmt % _fmt_left(_daily_left(), long), size, color, font)
	l.set_meta("fmt", fmt)
	l.set_meta("long", long)
	l.add_to_group("daily_clock")
	return l


func _tick_clocks() -> void:
	_tick_event_clocks()
	var s := _daily_left()
	for n in get_tree().get_nodes_in_group("daily_clock"):
		var l := n as Label
		if l and is_instance_valid(l):
			l.text = str(l.get_meta("fmt")) % _fmt_left(s, bool(l.get_meta("long")))
	# past midnight the new set replaces the old one on screen
	var d: String = game.today()
	if _daily_date == "":
		_daily_date = d
	elif d != _daily_date:
		_daily_date = d
		_goals_badge()
		if page in ["home", "daily"] and modal == null:
			_go(page)


## The day's challenges as one total: what's still to win, and how many are left.
func _daily_open() -> Array:
	var total := 0
	var left := 0
	for d in game.dailies():
		if not d.done:
			total += int(d.reward)
			left += 1
	return [total, left]


func _keep_scroll(sc: ScrollContainer, y: int) -> void:
	# the new list has its size only after layout
	await get_tree().process_frame
	if is_instance_valid(sc):
		sc.scroll_vertical = y


func _page_panel(w := 520.0) -> VBoxContainer:
	var p := UI.panel(Vector4(28, 24, 28, 24), UI.PANEL, 22)
	p.custom_minimum_size = Vector2(w, 0)
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	p.offset_right = w
	var alone := page in STANDALONE
	if alone:
		# a screen of its own from a desk in the hub: in the middle, with Back to the garage
		p.anchor_left = 0.5
		p.anchor_right = 0.5
		p.offset_left = -w * 0.5
		p.offset_right = w * 0.5
	content.add_child(p)
	_enter(p)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	_page_sc = sc
	var v := UI.vbox(14)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	if alone:
		var back := UI.button("‹  Back to garage" if page != "settings" else "‹  Resume", func():
			UI._click()
			_go("home"), false, 0, 46)
		back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		back.add_theme_font_size_override("font_size", 20)
		v.add_child(back)
	return v


# ------------------------------------------------------------------ driver profile (build 39)
func _fill_chip() -> void:
	for ch in profile_chip.get_children():
		ch.queue_free()
	var h := UI.hbox(10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.add_child(Emblems.icon(game.driver_emblem(), 46))
	var n := UI.label(game.driver_name() if game.driver_name() != "You" else "Set up profile", 17, UI.TEXT, UI.body(600))
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(n)
	profile_chip.add_child(h)
	profile_chip.custom_minimum_size.x = 46 + 10 + UI.body(600).get_string_size(n.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 6


func _page_profile() -> void:
	var v := _page_panel(860)
	var top := UI.hbox(22)
	var big := Emblems.icon(game.driver_emblem(), 132)
	top.add_child(big)
	var tv := UI.vbox(4)
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tv.add_child(UI.caps("Driver profile", 13))
	var nm := UI.heading(game.driver_name() if game.driver_name() != "You" else "No name yet", 46)
	tv.add_child(nm)
	var et := UI.label(Emblems.title(game.driver_emblem()), 16, UI.GOLD, UI.body(600))
	tv.add_child(et)
	var st: Dictionary = game.save.stats
	tv.add_child(UI.label("Level %d  ·  %d races  ·  %d wins  ·  %d podiums  ·  $%s earned" % [game.level(), int(st.races), int(st.wins), int(st.podiums), GameS.fmt_money(int(st.earned))], 15, UI.MUTED, UI.body(600)))
	top.add_child(tv)
	v.add_child(top)
	v.add_child(UI.rule())
	v.add_child(UI.caps("Driver name", 12))
	var nh := UI.hbox(12)
	var le := LineEdit.new()
	le.text = str(game.save.profile.get("name", ""))
	le.placeholder_text = "Type your name"
	le.max_length = GameS.PROFILE_NAME_MAX
	le.custom_minimum_size = Vector2(0, 54)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.add_theme_font_size_override("font_size", 22)
	le.add_theme_font_override("font", UI.body(600))
	nh.add_child(le)
	var save_name := func(_t = ""):
		game.set_profile(le.text, game.driver_emblem())
		le.release_focus()
		nm.text = game.driver_name() if game.driver_name() != "You" else "No name yet"
		_fill_chip()
		_toast("Name saved")
	le.text_submitted.connect(save_name)
	nh.add_child(UI.button("Save name", save_name, true, 180))
	v.add_child(nh)
	v.add_child(UI.label("Shown in race results and over your car to the other drivers.", 14, UI.MUTED))
	var tabs := UI.hbox(10)
	tabs.add_child(UI.caps("Emblem", 12))
	tabs.add_child(UI.spacer(10, 0))
	v.add_child(tabs)
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var btns := {}
	var paint := func():
		for id in btns:
			var on: bool = id == game.driver_emblem()
			var b: Button = btns[id]
			b.add_theme_stylebox_override("normal", UI.sb(Color(1, 1, 1, 0.1) if on else Color(1, 1, 1, 0.03), UI.ACCENT if on else Color(1, 1, 1, 0.06), 14, 3 if on else 1, Vector4(4, 4, 4, 4)))
			b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
			b.add_theme_stylebox_override("pressed", b.get_theme_stylebox("normal"))
			b.add_theme_stylebox_override("focus", b.get_theme_stylebox("normal"))
	var tab_b := {}
	var fill := func(words: bool):
		_emb_words = words
		for k in tab_b:
			UI.paint(tab_b[k], k == words, Color(0, 0, 0, 0), 10, Vector4(14, 6, 14, 6), UI.TEXT, Color(0, 0, 0, 0), Color(0, 0, 0, 0), UI.MUTED)
		for ch in grid.get_children():
			ch.queue_free()
		btns.clear()
		for e in (Emblems.WORDS if words else Emblems.PICS):
			var id: String = e[0]
			var b := Button.new()
			b.custom_minimum_size = Vector2(88, 88)
			b.tooltip_text = str(e[1])
			var ic := Emblems.icon(id, 80)
			ic.set_anchors_preset(Control.PRESET_FULL_RECT)
			ic.offset_left = 4
			ic.offset_top = 4
			ic.offset_right = -4
			ic.offset_bottom = -4
			b.add_child(ic)
			b.pressed.connect(func():
				UI._click()
				game.set_profile(str(game.save.profile.get("name", "")), id)
				big.texture = Emblems.tex(id)
				et.text = Emblems.title(id)
				_fill_chip()
				paint.call())
			grid.add_child(b)
			btns[id] = b
		paint.call()
	for t in [[false, "Pictures"], [true, "Word badges"]]:
		var w: bool = t[0]
		var tb := Button.new()
		tb.text = t[1]
		tb.add_theme_font_override("font", UI.display(600))
		tb.add_theme_font_size_override("font_size", 20)
		tb.pressed.connect(func():
			UI._click()
			fill.call(w))
		tabs.add_child(tb)
		tab_b[w] = tb
	fill.call(Emblems.is_words(game.driver_emblem()))


# ------------------------------------------------------------------ home
func _page_home() -> void:
	var id: String = game.current()
	show_car(id)
	# polish pass 2 (Jesse: the daily card was cut off): Home measures itself and closes up its
	# gaps, then shrinks the name, until the daily card fits above the bottom edge
	var room: float = get_viewport().get_visible_rect().size.y - content.global_position.y - HOME_TOP - 14.0
	var v: VBoxContainer = null
	for tight in 3:
		if v:
			content.remove_child(v)
			v.free()
		v = _home_column(id, tight)
		if v.get_combined_minimum_size().y <= room:
			break
	UI.fade_in(v)
	_inspect_btn()


const HOME_TOP := 14.0


## Home's left column; tight 0 is the roomy layout, 1 closes the gaps, 2 also shrinks the name.
func _home_column(id: String, tight: int) -> VBoxContainer:
	var v := UI.vbox([10, 8, 5][tight])
	v.position = Vector2(8, HOME_TOP)
	v.custom_minimum_size = Vector2(560, 0)
	content.add_child(v)
	var b: Dictionary = game.base(id)
	v.add_child(UI.label(b.make, 17, UI.MUTED, UI.body(600)))
	var nm: String = b.name.trim_prefix(b.make + " ")
	var head := UI.heading(nm, [64, 64, 50][tight])
	# a long model name would run under the car: keep it on the left
	head.custom_minimum_size.x = 560
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.clip_text = true
	v.add_child(head)
	var row := UI.hbox(14)
	row.add_child(UI.class_badge(game.cls(id), game.pi(id), 20))
	row.add_child(UI.label("%d hp      %s      %s" % [int(game.spec(id).power_kw * 1.341), b.drive, _type_name(b.type)], 17, UI.MUTED))
	v.add_child(row)
	var dmg: float = game.damage_level(id)
	if dmg > 0.01:
		var rh := UI.hbox(12)
		rh.add_child(UI.label("Damage %d%%" % int(dmg * 100), 16, UI.BAD, UI.body(600)))
		rh.add_child(UI.button("Repair  $" + GameS.fmt_money(game.repair_cost(id)), func():
			if game.repair(id):
				_toast("Repaired")
				_go("home")
			else:
				_toast("Not enough credits"), false, 0, [42, 40, 38][tight]))
		v.add_child(rh)
	v.add_child(UI.spacer(0, [18, 10, 4][tight]))
	var stats := Perf.stats(game.spec(id))
	var sg := GridContainer.new()
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 28)
	sg.add_theme_constant_override("v_separation", [14, 12, 8][tight])
	for k in [["Speed", "speed"], ["Acceleration", "accel"], ["Handling", "handling"], ["Braking", "braking"]]:
		sg.add_child(UI.stat_bar(k[0], stats[k[1]], -1.0, 240))
	v.add_child(sg)
	v.add_child(UI.spacer(0, [26, 16, 8][tight]))
	var bh := UI.hbox(12)
	# update 101 (Jesse): one Race button opens every way to race; the garage sits beside it
	var bth: float = [62, 58, 52][tight]
	bh.add_child(UI.button("Race", func(): _go("race"), true, 230, bth))
	bh.add_child(UI.button("Workshop", func(): _go("garage"), false, 200, bth))
	v.add_child(bh)
	# up next: a championship under way, or the next career event for this car (polish pass 5)
	var nx := _up_next(id)
	if not nx.is_empty():
		if tight == 0:
			v.add_child(UI.spacer(0, 8))
		var np := UI.panel(Vector4(20, [14, 10, 8][tight], 16, [14, 10, 8][tight]), UI.PANEL, 16)
		var nh := UI.hbox(12)
		var nv := UI.vbox(2)
		nv.add_child(UI.caps("Up next", 11, UI.ACCENT))
		nv.add_child(UI.label(nx.title, 17, UI.TEXT, UI.body(600)))
		nv.add_child(UI.label(nx.sub, 15, UI.MUTED))
		nh.add_child(nv)
		nh.add_child(UI.spacer(0, 0, true))
		var ne: Dictionary = nx.e
		var gb := UI.button(nx.button, func():
			career_cls = str(ne.cls)
			_go("career")
			_event_modal(ne), true, 130, 44)
		gb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nh.add_child(gb)
		np.add_child(nh)
		np.custom_minimum_size = Vector2(470, 0)
		v.add_child(np)
	# the limited drift event (Dec 14) sits just above the dailies while it's on
	var sev: Dictionary = game.special_shown()
	if not sev.is_empty():
		if tight == 0:
			v.add_child(UI.spacer(0, 8))
		v.add_child(_special_card(sev, tight))
	if tight == 0:
		v.add_child(UI.spacer(0, 8))
	v.add_child(_daily_card(tight > 0))
	return v


const DAILY_BG := Color(0.13, 0.112, 0.06, 0.96)   # the dailies' dark gold panel (update 101)

## The gold call to action for a gold-trimmed card: dark words on gold.
func _gold_button(text: String, cb: Callable, w := 120.0, h := 46.0) -> Button:
	var b := UI.button(text, cb, true, w, h)
	b.add_theme_stylebox_override("normal", UI.sb(UI.GOLD, Color(0, 0, 0, 0), 12))
	b.add_theme_stylebox_override("hover", UI.sb(UI.GOLD.lightened(0.15), Color(0, 0, 0, 0), 12))
	b.add_theme_stylebox_override("pressed", UI.sb(UI.GOLD.darkened(0.12), Color(0, 0, 0, 0), 12))
	b.add_theme_stylebox_override("hover_pressed", b.get_theme_stylebox("pressed"))
	return b


## Home's daily challenges card (update 101, Jesse: they should feel exclusive): gold trim, the
## money still to win today and a live countdown to the new set.
func _daily_card(tight := false) -> Control:
	var o := _daily_open()
	var total: int = o[0]
	var left: int = o[1]
	var dp := PanelContainer.new()
	dp.add_theme_stylebox_override("panel", UI.sb(DAILY_BG, Color(UI.GOLD, 0.6), 16, 2, Vector4(20, 8 if tight else 12, 16, 8 if tight else 12)))
	dp.custom_minimum_size = Vector2(470, 0)
	var dh := UI.hbox(12)
	var dv := UI.vbox(1)
	var top := UI.hbox(12)
	top.add_child(UI.label("DAILY CHALLENGES", 13, UI.GOLD, UI.display(700)))
	top.add_child(_clock_label("Ends in %s", 13, Color(UI.GOLD, 0.8), UI.body(600)))
	dv.add_child(top)
	if left > 0:
		var mh := UI.hbox(8)
		mh.add_child(UI.money(total, 26, UI.GOLD))
		var up := UI.label("left to win today", 15, UI.TEXT, UI.body(600))
		up.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mh.add_child(up)
		dv.add_child(mh)
		dv.add_child(UI.label("%d of %d open  ·  1.5× career pay or more" % [left, game.dailies().size()], 14, UI.MUTED))
	else:
		dv.add_child(UI.label("All done today", 22, UI.TEXT, UI.display(700)))
		dv.add_child(_clock_label("A new set opens in %s", 14, UI.MUTED, null))
	dh.add_child(dv)
	dh.add_child(UI.spacer(0, 0, true))
	var go: Button
	if left > 0:
		go = _gold_button("Play", func(): _go("daily"), 110, 46)
	else:
		go = UI.button("View", func(): _go("daily"), false, 110, 46)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dh.add_child(go)
	dp.add_child(dh)
	return dp


# ------------------------------------------------------------------ special event (Dec 14)
## Jesse (Dec 14): a two-week drift event whose prize is a legendary car. Home carries a card for
## it, the Drift page a strip, and its own page shows the car on the turntable with the progress.
const EVENT_COL := Color("ffa31f")          # legendary orange
const EVENT_BG := Color(0.14, 0.085, 0.03, 0.96)


func _event_left(ev: Dictionary) -> int:
	return maxi(int(game.special_end(ev) - game.now_unix()), 0)


## Days and hours while there are days left, then the daily clock's own format.
func _fmt_days(s: int) -> String:
	if s >= 86400:
		return "%dd %02dh" % [s / 86400, (s / 3600) % 24]
	return _fmt_left(s)


## A label that counts down to an event's end. fmt holds one %s for the time left.
func _event_clock(ev: Dictionary, fmt: String, size: int, color: Color, font: Font) -> Label:
	var l := UI.label(fmt % _fmt_days(_event_left(ev)), size, color, font)
	l.set_meta("fmt", fmt)
	l.set_meta("eid", str(ev.id))
	l.add_to_group("event_clock")
	return l


func _tick_event_clocks() -> void:
	for n in get_tree().get_nodes_in_group("event_clock"):
		var l := n as Label
		if l and is_instance_valid(l):
			var ev: Dictionary = game.special_event(str(l.get_meta("eid")))
			if not ev.is_empty():
				l.text = str(l.get_meta("fmt")) % _fmt_days(_event_left(ev))


## A thin bar from 0 to 1 in the event colour.
func _event_bar(k: float, w: float, h := 8.0) -> Control:
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(w, h)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func():
		var r := Rect2(Vector2.ZERO, bar.size)
		bar.draw_rect(r, Color(1, 1, 1, 0.1))
		var f := clampf(k, 0.0, 1.0)
		if f > 0.0:
			bar.draw_rect(Rect2(0, 0, maxf(r.size.x * f, h * 0.5), r.size.y), EVENT_COL))
	return bar


## "123,456 of 1,000,000 drift points", or the win.
func _event_line(ev: Dictionary) -> String:
	var st: Dictionary = game.special_state(ev.id)
	if bool(st.won):
		return "Won: the %s is in your garage" % game.base(ev.car).name
	return "%s of %s drift points" % [GameS.fmt_money(int(st.pts)), GameS.fmt_money(int(ev.target))]


## Home's card for the event: the prize, the progress bar and the time left.
func _special_card(ev: Dictionary, tight := 0) -> Control:
	var st: Dictionary = game.special_state(ev.id)
	var won := bool(st.won)
	var live: bool = game.special_live(ev)
	var pad: float = [12, 9, 7][tight]
	var ep := PanelContainer.new()
	ep.add_theme_stylebox_override("panel", UI.sb(EVENT_BG, Color(EVENT_COL, 0.7), 16, 2, Vector4(20, pad, 16, pad)))
	ep.custom_minimum_size = Vector2(470, 0)
	var eh := UI.hbox(12)
	var ev_v := UI.vbox([3, 2, 1][tight])
	ev_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := UI.hbox(12)
	top.add_child(UI.label("LIMITED EVENT", 13, EVENT_COL, UI.display(700)))
	if live:
		top.add_child(_event_clock(ev, "Ends in %s", 13, Color(EVENT_COL, 0.8), UI.body(600)))
	elif not won:
		top.add_child(UI.label("Ended " + str(ev.ends_text), 13, Color(EVENT_COL, 0.8), UI.body(600)))
	ev_v.add_child(top)
	var cname: String = game.base(ev.car).name
	ev_v.add_child(UI.label(("The %s is yours" if won else "Win the %s") % cname, [20, 19, 18][tight], UI.TEXT, UI.display(700)))
	if not won:
		ev_v.add_child(_event_bar(float(st.pts) / float(ev.target), 260, 6))
	ev_v.add_child(UI.label(_event_line(ev) if not won else "Legendary  ·  only from this event", 14, UI.MUTED))
	eh.add_child(ev_v)
	var go: Button
	if won and game.current() != str(ev.car):
		go = UI.button("Drive", func():
			game.set_current(str(ev.car))
			_go("home"), false, 110, 46)
	else:
		go = UI.button("View", func(): _go("special"), false, 110, 46)
		go.add_theme_stylebox_override("normal", UI.sb(EVENT_COL, Color(0, 0, 0, 0), 12))
		go.add_theme_stylebox_override("hover", UI.sb(EVENT_COL.lightened(0.15), Color(0, 0, 0, 0), 12))
		go.add_theme_stylebox_override("pressed", UI.sb(EVENT_COL.darkened(0.12), Color(0, 0, 0, 0), 12))
		go.add_theme_stylebox_override("hover_pressed", go.get_theme_stylebox("pressed"))
		go.add_theme_color_override("font_color", UI.BG)
		go.add_theme_color_override("font_hover_color", UI.BG)
		go.add_theme_color_override("font_pressed_color", UI.BG)
		go.add_theme_color_override("font_focus_color", UI.BG)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	eh.add_child(go)
	ep.add_child(eh)
	return ep


## The event's own page: the prize on the turntable, what it is, the progress and what counts.
func _page_special() -> void:
	var ev: Dictionary = game.special_shown()
	if ev.is_empty():
		_go("home")
		return
	var cid := str(ev.car)
	show_car(cid)
	var st: Dictionary = game.special_state(ev.id)
	var won := bool(st.won)
	var live: bool = game.special_live(ev)
	var v := _page_panel(600)
	v.add_theme_constant_override("separation", 10)
	var hd := UI.hbox(16)
	hd.add_child(UI.button("‹  Back", func(): _go("home"), false, 100, 44))
	var t := UI.heading("Limited event", 36)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hd.add_child(t)
	v.add_child(hd)
	var b: Dictionary = game.base(cid)
	var nh := UI.hbox(10)
	nh.add_child(UI.label(b.make, 17, UI.MUTED, UI.body(600)))
	nh.add_child(UI.rarity_tag(int(b.get("rarity", 4))))
	v.add_child(nh)
	v.add_child(UI.heading(str(b.name).trim_prefix(b.make + " "), 44))
	var row := UI.hbox(14)
	row.add_child(UI.class_badge(game.cls(cid), game.pi(cid), 20))
	row.add_child(UI.label("%d hp      %s      Drift build" % [int(game.spec(cid).power_kw * 1.341), b.drive], 17, UI.MUTED))
	v.add_child(row)
	var stats := Perf.stats(game.spec(cid))
	var sg := GridContainer.new()
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 28)
	sg.add_theme_constant_override("v_separation", 8)
	for k in [["Speed", "speed"], ["Acceleration", "accel"], ["Handling", "handling"], ["Braking", "braking"]]:
		sg.add_child(UI.stat_bar(k[0], stats[k[1]], -1.0, 240))
	v.add_child(sg)
	# the progress panel
	var pp := PanelContainer.new()
	pp.add_theme_stylebox_override("panel", UI.sb(EVENT_BG, Color(EVENT_COL, 0.7), 16, 2, Vector4(20, 14, 20, 14)))
	var pv := UI.vbox(6)
	var top := UI.hbox(12)
	top.add_child(UI.label(str(ev.title).to_upper(), 13, EVENT_COL, UI.display(700)))
	top.add_child(UI.spacer(0, 0, true))
	if live:
		top.add_child(_event_clock(ev, "Ends in %s", 13, Color(EVENT_COL, 0.85), UI.body(600)))
	elif not won:
		top.add_child(UI.label("Ended " + str(ev.ends_text), 13, Color(EVENT_COL, 0.85), UI.body(600)))
	pv.add_child(top)
	if won:
		pv.add_child(UI.label("Won. It's in your garage.", 24, UI.TEXT, UI.display(700)))
	else:
		var mh := UI.hbox(8)
		mh.add_child(UI.label(GameS.fmt_money(int(st.pts)), 28, EVENT_COL, UI.display(700)))
		var of := UI.label("of %s drift points" % GameS.fmt_money(int(ev.target)), 16, UI.TEXT, UI.body(600))
		of.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mh.add_child(of)
		pv.add_child(mh)
		pv.add_child(_event_bar(float(st.pts) / float(ev.target), 500, 10))
		if live:
			pv.add_child(UI.label("%s to go, until the end of %s" % [GameS.fmt_money(int(ev.target) - int(st.pts)), ev.ends_text], 14, UI.MUTED))
		else:
			pv.add_child(UI.label("This event has ended. The car was only on offer here.", 14, UI.MUTED))
	pp.add_child(pv)
	v.add_child(pp)
	var how := UI.label("Every drift counts: drift events, the daily drift run, and the drift part of your style chains in races and time trials. Only from this event: never in the dealer, and it can't be sold.", 15, UI.MUTED)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(how)
	var bh := UI.hbox(12)
	if won:
		if game.current() != cid:
			bh.add_child(UI.button("Drive it", func():
				game.set_current(cid)
				_go("home"), true, 200, 52))
		bh.add_child(UI.button("Workshop", func(): _go("garage"), false, 160, 52))
	elif live:
		bh.add_child(UI.button("Drift events", func(): _go("drift"), true, 220, 52))
		bh.add_child(UI.button("Race", func(): _go("race"), false, 160, 52))
	v.add_child(bh)


## The Drift page's strip for a running event.
func _special_strip(ev: Dictionary) -> Control:
	var st: Dictionary = game.special_state(ev.id)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(EVENT_BG, Color(EVENT_COL, 0.6), 14, 2, Vector4(16, 10, 12, 10)))
	var h := UI.hbox(12)
	var tv := UI.vbox(3)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := UI.hbox(10)
	top.add_child(UI.label("LIMITED EVENT", 12, EVENT_COL, UI.display(700)))
	top.add_child(_event_clock(ev, "Ends in %s", 12, Color(EVENT_COL, 0.8), UI.body(600)))
	tv.add_child(top)
	tv.add_child(UI.label("Every drift here counts toward the %s" % game.base(ev.car).name, 15, UI.TEXT, UI.body(600)))
	tv.add_child(_event_bar(float(st.pts) / float(ev.target), 300, 6))
	tv.add_child(UI.label(_event_line(ev), 13, UI.MUTED))
	h.add_child(tv)
	var go := UI.button("View", func(): _go("special"), false, 96, 44)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(go)
	p.add_child(h)
	return p

# ------------------------------------------------------------------ race screen (update 101)
## Jesse: "just have a Race button that opens a new menu screen" with every mode on it. Full
## screen like the dealer: the car in the middle, one tall card for each way to race.
const MODE_TILES := [
	["career", "Career", "Class by class events, duels and championships.", Color("ee2a35")],
	["series", "Series", "Six-round cups for one kind of car.", Color("4c9aff")],
	["drag", "Drag", "Quarter-mile duels at Mesa Dragway.", Color("f2994a")],
	["drift", "Drift", "Timed slide runs, scored for medals.", Color("b06cff")],
	["quick", "Quick race", "Any track, any time, your rules.", Color("3ddc84")],
	["freeway", "Freeway", "Cut through traffic on an 11-mile loop. Clean driving pays.", Color("f2c94c")],
	["offroad", "Off-Road", "Free roam: snow, granite, mud and red canyons.", Color("2fd3a0")],
]


func _page_race() -> void:
	show_car(game.current())
	var top := UI.vbox(10)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_right = -330   # the money and level sit top right
	content.add_child(top)
	_enter(top)
	var r1 := UI.hbox(16)
	r1.add_child(UI.button("‹  Back", func(): _go("home"), false, 110, 46))
	r1.add_child(UI.heading("Race", 40))
	var cur: String = game.current()
	var ch := UI.hbox(8)
	ch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(UI.caps(game.base(cur).name, 13))
	ch.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 14))
	r1.add_child(ch)
	top.add_child(r1)
	var row := UI.hbox(12)
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -TILE_H
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	content.add_child(row)
	_enter(row)
	for m in MODE_TILES:
		row.add_child(_mode_tile(m))
	if not _refresh:
		UI.stagger(row, 0.05, 0.26, 0.05)


## How far along a mode is, in one line.
func _mode_progress(id: String) -> String:
	match id:
		"career":
			var n := 0
			var won := 0
			for e in game.events():
				if e.get("extra", false):
					continue
				n += 1
				if bool(game.career_state(e.id).get("done", false)):
					won += 1
			return "%d of %d events done" % [won, n]
		"series":
			return "%d of %d series complete" % [(game.save.series_done as Array).size(), GameS.SERIES.size()]
		"drag":
			var w := 0
			for ti in GameS.DRAG_TIERS.size():
				w += int(game.drag_wins(ti))
			return "%d of %d rivals beaten" % [w, game.drag_events().size()]
		"drift":
			var md := 0
			for ti in GameS.DRIFT_TIERS.size():
				md += (game.drift_medals(ti) as Array).filter(func(x): return int(x) > 0).size()
			return "%d of %d medals won" % [md, game.drift_events().size()]
		"freeway":
			var fb: Dictionary = game.save.get("freeway", {})
			if int(fb.get("drives", 0)) == 0:
				return "New: free drive in traffic"
			return "Best %s  ·  %s driven" % [GameS.fmt_money(int(fb.get("best", 0))), game.dist_text(float(fb.get("km", 0.0)) * 1000.0, 0)]
		"offroad":
			if str(game.base(game.current()).get("type", "")) == "crawler":
				return "12 places to find"
			return "Best in an off-roader"
		"quick":
			if game.tracks.has(q_var):
				return "Last: " + str(game.tracks[q_var].name)
			if game.tracks.has(q_track):
				return "Last: " + str(game.tracks[q_track].name)
	return ""


## Each tile's picture (build 113, Jesse: a picture with each name "for more appeal"): a frame
## from the game itself at assets/ui/modes/<id>.jpg, shown across the top of the tile with its
## top corners rounded and its foot fading into the card. A mode with no picture keeps a plain
## band of its colour, so a new mode's tile still lines up.
const TILE_H := 284
const TILE_PIC_H := 112
const TILE_PIC_SHADER := """
shader_type canvas_item;
uniform sampler2D pic : filter_linear, repeat_disable;
uniform vec2 size = vec2(280.0, 112.0);
uniform vec2 pic_size = vec2(600.0, 260.0);
uniform float radius = 17.0;
uniform float focus_x = 0.5;
uniform vec4 tint : source_color = vec4(0.0);
uniform float has_pic = 1.0;
void fragment() {
	vec2 shown = size / (pic_size * max(size.x / pic_size.x, size.y / pic_size.y));
	vec2 off = vec2((1.0 - shown.x) * focus_x, (1.0 - shown.y) * 0.5);
	vec3 band = tint.rgb * (0.1 + 0.32 * (1.0 - UV.y) * (0.55 + 0.45 * UV.x));
	vec3 c = mix(band, texture(pic, off + UV * shown).rgb, has_pic);
	vec2 p = UV * size;
	vec2 q = vec2(min(p.x, size.x - p.x), p.y);
	float a = 1.0;
	if (q.x < radius && q.y < radius) {
		a = 1.0 - smoothstep(radius - 1.0, radius + 0.5, length(vec2(radius) - q));
	}
	a *= 1.0 - smoothstep(0.62, 1.0, UV.y);
	COLOR = vec4(c, a);
}
"""
static var _tile_shader: Shader


func _tile_pic(id: String, col: Color) -> ColorRect:
	if _tile_shader == null:
		_tile_shader = Shader.new()
		_tile_shader.code = TILE_PIC_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _tile_shader
	var path := "res://assets/ui/modes/%s.jpg" % id
	if ResourceLoader.exists(path):
		var t: Texture2D = load(path)
		mat.set_shader_parameter("pic", t)
		mat.set_shader_parameter("pic_size", t.get_size())
	else:
		mat.set_shader_parameter("has_pic", 0.0)
	mat.set_shader_parameter("tint", col)
	var r := ColorRect.new()
	r.material = mat
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_TOP_WIDE)
	r.offset_left = 1
	r.offset_top = 1
	r.offset_right = -1
	r.offset_bottom = 1 + TILE_PIC_H
	r.resized.connect(func(): mat.set_shader_parameter("size", r.size))
	return r


func _mode_tile(m: Array) -> Control:
	var id: String = m[0]
	var col: Color = m[3]
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, TILE_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.add_theme_stylebox_override("focus", UI.focus_box())
	b.add_theme_stylebox_override("normal", UI.sb(Color(0.086, 0.1, 0.137, 0.95), Color(col, 0.35), 18, 1, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", UI.sb(Color(0.12, 0.135, 0.18, 0.97), Color(col, 0.7), 18, 2, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", UI.sb(Color(0.15, 0.165, 0.21, 0.98), col, 18, 2, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover_pressed", b.get_theme_stylebox("pressed"))
	b.set_meta("mode", id)
	b.add_child(_tile_pic(id, col))
	var stripe := ColorRect.new()
	stripe.color = col
	stripe.position = Vector2(18, TILE_PIC_H - 2)
	stripe.size = Vector2(44, 4)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(stripe)
	var v := UI.vbox(6)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	# seven tiles since build 160: a little less margin and type so the text fits
	v.offset_left = 18
	v.offset_top = TILE_PIC_H + 12
	v.offset_right = -12
	v.offset_bottom = -20
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var nm := UI.heading(m[1], 28)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nm)
	var d := UI.label(m[2], 14, UI.MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(d)
	var sp := UI.spacer(0, 0, true)
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sp)
	var pr := UI.label(_mode_progress(id), 14, col.lightened(0.3), UI.body(600))
	pr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(pr)
	b.pressed.connect(func():
		UI._click()
		if id == "freeway":
			_freeway_pick()
		elif id == "offroad":
			game.start_offroad()
		else:
			_go(id))
	UI.press_fx(b)
	return b


## Freeway Loop (build 151): the time of day, your bests, and off you go.
func _freeway_pick() -> void:
	var mv := _modal(560)
	mv.add_child(UI.heading("Freeway Loop", 34))
	var ml := UI.label("%s in traffic on an 11-mile (17 km) desert loop with four interchanges. Points for clean driving at speed, more for near misses, threading gaps and slipstreaming trucks; a crash loses the chain. End the drive from the pause menu to collect." % game.base(game.current()).name, 15, UI.MUTED)
	ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ml.custom_minimum_size = Vector2(496, 0)
	mv.add_child(ml)
	var fb: Dictionary = game.save.get("freeway", {})
	if int(fb.get("drives", 0)) > 0:
		mv.add_child(UI.label("Best score %s  ·  best chain %s  ·  longest clean run %s" % [GameS.fmt_money(int(fb.get("best", 0))), GameS.fmt_money(int(fb.get("best_chain", 0))), game.dist_text(float(fb.get("best_streak", 0.0)))], 15, UI.GOLD, UI.body(600)))
	var h := UI.hbox(10)
	for t in [["day", "Day"], ["dusk", "Evening"], ["night", "Night"]]:
		var tid: String = t[0]
		h.add_child(UI.button(t[1], func():
			_close_modal()
			game.start_freeway(tid), tid == "day", 158, 56))
	mv.add_child(h)
	mv.add_child(UI.button("Close", _close_modal, false, 496, 48))


## A race mode's title with its way back to the Race screen (update 101).
func _mode_head(title: String) -> HBoxContainer:
	var h := UI.hbox(16)
	h.add_child(UI.button("‹  Back", func(): _go("race"), false, 100, 44))
	var t := UI.heading(title, 40)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(t)
	return h


## What to race next with this car: {e, title, sub, button}, or {} when nothing fits.
func _up_next(id: String) -> Dictionary:
	for eid in game.save.champ:
		var e: Dictionary = game.event(str(eid))
		if e.is_empty() or not game.class_ok(id, e.cls):
			continue
		var cs: Dictionary = game.save.champ[eid]
		var place: int = game._champ_place(game.champ_table(cs))
		return {"e": e, "title": e.name, "sub": "Round %d of %d, you're P%d" % [int(cs.round) + 1, e.tracks.size(), place], "button": "Continue"}
	var cid: String = game.cls(id).id
	for e in game.events():
		if e.cls == cid and not game.career_state(e.id).get("done", false):
			var t: Dictionary = game.tracks.get(str(e.tracks[0]), {})
			var where: String = t.get("name", "") if e.tracks.size() == 1 else "%d circuits" % e.tracks.size()
			var pay := int(e.reward * GameS.DIFFS[game.event_diff(e.id)].pay * (1.5 if e.type != "champ" else 1.0))
			return {"e": e, "title": e.name, "sub": "%s  ·  up to $%s" % [where, GameS.fmt_money(pay)], "button": "Go"}
	return {}


## "eligible", "too fast for this class" or "too slow for this class".
func _fit_word(id: String, cls_id: String) -> String:
	if game.class_ok(id, cls_id):
		return "eligible"
	return "too fast for this class" if game.pi(id) > int(Perf.CLASSES[Perf.class_index(cls_id)].max) else "too slow for this class"


func _type_name(t: String) -> String:
	var names := {"hatch": "Hatchback", "hatch_tiny": "City car", "sedan": "Saloon", "sedan_classic": "Classic saloon", "suv": "SUV", "truck": "Pickup",
		"truck_classic": "Classic pickup", "ev_truck": "Electric pickup", "ev": "Electric", "jdm_classic": "Classic coupe", "jdm": "Sports coupe",
		"sports_classic": "Classic sports", "sports": "Sports car", "muscle_classic": "Classic muscle", "muscle": "Muscle car", "gt_classic": "Classic GT",
		"gt": "Grand tourer", "super_classic": "Classic supercar", "super": "Supercar", "hyper": "Hypercar", "hotrod": "Hot rod", "track_toy": "Track car",
		"touring": "Touring racer", "stock": "Stock car", "trophy_truck": "Trophy truck", "crawler": "Crawler", "gt3": "GT3 racer", "gt1": "GT1 racer", "proto": "Prototype",
}
	return names.get(t, t)


# ------------------------------------------------------------------ career
func _class_tabs(sel: String, cb: Callable, with_all := false, extra := {}) -> HBoxContainer:
	var h := UI.hbox(6)
	var ids := []
	if with_all:
		ids.append("All")
	for c in Perf.CLASSES:
		ids.append(c.id)
	for id in ids:
		var b := Button.new()
		b.text = id + (("  " + str(extra[id])) if extra.has(id) else "")
		b.custom_minimum_size = Vector2(52 if id != "All" else 64, 44)
		var col: Color = UI.TEXT if id == "All" else Perf.CLASSES[Perf.class_index(id)].color
		UI.paint(b, id == sel, col, 10, Vector4(10, 6, 10, 6), UI.BG, Color(0, 0, 0, 0), Color(col, 0.35), Color(col, 0.85))
		var cid: String = id
		b.pressed.connect(func():
			UI._click()
			cb.call(cid))
		h.add_child(b)
	return h


func _page_career() -> void:
	show_car(game.current())
	var v := _page_panel(700)
	v.add_child(_mode_head("Career"))
	v.add_child(UI.label("Each class has its own events. Your car's PI must fit the class. Win to earn credits, then buy and upgrade faster cars.", 15, UI.MUTED))
	v.get_child(v.get_child_count() - 1).autowrap_mode = TextServer.AUTOWRAP_WORD
	# done counts on the tabs (build 49): progress per class at a glance
	var counts := {}
	for e in game.events():
		if e.get("extra", false):
			continue   # the class's route run is a bonus: the tier is done without it, so the count is too
		var k: String = e.cls
		if not counts.has(k):
			counts[k] = [0, 0]
		counts[k][1] += 1
		if bool(game.career_state(e.id).get("done", false)):
			counts[k][0] += 1
	var extra := {}
	for k in counts:
		extra[k] = "%d/%d" % [counts[k][0], counts[k][1]]
	v.add_child(_class_tabs(career_cls, func(c):
		career_cls = c
		_go("career"), false, extra))
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, career_cls)
	var info := UI.hbox(10)
	info.add_child(UI.label("Your car:", 14, UI.MUTED))
	info.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 15))
	info.add_child(UI.label(_fit_word(cur, career_cls), 14, UI.GOOD if ok else UI.BAD, UI.body(600)))
	v.add_child(info)
	v.add_child(_story_card(career_cls))
	v.add_child(_grand_tour_card())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for e in game.events():
		if e.cls != career_cls:
			continue
		grid.add_child(_event_card(e))


## The Grand Tour (update 93): one card above every class's events. Locked, it lists the routes
## still to race; open, it opens the event like any other card.
func _grand_tour_card() -> Control:
	var e: Dictionary = game.grand_tour_event()
	var open: bool = game.grand_tour_open() or game.save.champ.has(e.id)
	var st: Dictionary = game.career_state(e.id)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(UI.GOLD, 0.07 if open else 0.035), Color(UI.GOLD, 0.45 if open else 0.18), 16, 1, Vector4(18, 14, 18, 14)))
	var v := UI.vbox(3)
	p.add_child(v)
	var top := UI.hbox(8)
	top.add_child(UI.caps("Finale  ·  6 routes", 12, UI.GOLD))
	top.add_child(UI.spacer(0, 0, true))
	if game.save.champ.has(e.id):
		var cs: Dictionary = game.save.champ[e.id]
		top.add_child(UI.caps("Class %s  ·  Round %d/6  ·  P%d" % [e.cls, int(cs.round) + 1, game._champ_place(game.champ_table(cs))], 11, UI.GOLD))
	elif st.get("done", false):
		top.add_child(UI.caps("Won", 11, UI.GOOD))
	elif not open:
		top.add_child(UI.caps("Locked", 11, UI.MUTED))
	v.add_child(top)
	v.add_child(UI.label("Grand Tour", 24, UI.TEXT if open else UI.MUTED, UI.display(700)))
	if open:
		var sub := "Every route back to back. The field matches your car's class."
		if game.save.champ.has(e.id):
			sub = "Class %s field. Continue with a class %s car." % [e.cls, e.cls]
		var bh := UI.hbox(10)
		var sl := UI.label(sub, 14, UI.MUTED)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bh.add_child(sl)
		bh.add_child(UI.money(e.reward, 20, UI.GOLD))
		v.add_child(bh)
	else:
		var raced: Array = game.routes_raced()
		var left := []
		for rid in GameS.ROUTE_IDS:
			if not rid in raced:
				left.append(game.tracks[rid].name)
		var ll := UI.label("Race all six point to point routes to open it: %d of 6 done. Still to race: %s." % [raced.size(), ", ".join(left)], 14, UI.MUTED)
		ll.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(ll)
		v.add_child(UI.label("Any mode counts, Quick race included.", 13, Color(UI.MUTED, 0.8)))
	if open:
		var btn := Button.new()
		btn.flat = true
		btn.set_anchors_preset(Control.PRESET_FULL_RECT)
		btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 16))
		btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.GOLD, 16))
		btn.pressed.connect(func():
			UI._click()
			_event_modal(game.grand_tour_event()))
		p.add_child(btn)
	return p


## The class's chapter of the career story (build 48). A chapter opens once the class before it
## is done; until then it only says what opens it.
func _story_card(c: String) -> Control:
	var ch: Dictionary = game.story_chapter(c)
	if ch.is_empty():
		return Control.new()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.035), Color(UI.GOLD, 0.25), 12, 1, Vector4(16, 10, 16, 12)))
	var b := UI.vbox(4)
	p.add_child(b)
	var top := UI.hbox(8)
	top.add_child(UI.caps("Chapter %d  ·  %s" % [ch.n, ch.title] if ch.open else "Chapter %d" % ch.n, 12, UI.GOLD))
	if ch.done:
		top.add_child(UI.caps("Done", 12, UI.GOOD))
	b.add_child(top)
	var txt := UI.label(str(ch.intro) if ch.open else "Finish the %s tier to open this chapter." % ch.prev, 15, Color(UI.TEXT, 0.86) if ch.open else UI.MUTED)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_child(txt)
	if ch.done:
		var cl := UI.label(str(ch.close), 14, UI.MUTED)
		cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_child(cl)
	return p


# ------------------------------------------------------------------ series (build 22)
func _class_chip(cls_id: String, filled: bool, size := 13) -> Control:
	var col: Color = Perf.CLASSES[Perf.class_index(cls_id)].color
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.sb(col if filled else Color(col, 0.12), Color(col, 0.7), 7, 1, Vector4(8, 1, 8, 1)))
	pc.add_child(UI.label(cls_id, size, UI.BG if filled else col, UI.display(700), HORIZONTAL_ALIGNMENT_CENTER))
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pc


func _page_series() -> void:
	show_car(game.current())
	if series_sel != "" and game.series_def(series_sel).is_empty():
		series_sel = ""
	if series_sel != "":
		_series_detail(series_sel)
		return
	var v := _page_panel(760)
	v.add_child(_mode_head("Series"))
	var l := UI.label("Six races for one kind of car, each for its own class. A podium opens the next round, and all six on the podium pays a bonus.", 15, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for sr in GameS.SERIES:
		grid.add_child(_series_card(sr))


func _series_card(sr: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045), Color(0, 0, 0, 0), 16, 0, Vector4(18, 14, 18, 14)))
	p.custom_minimum_size = Vector2(342, 128)
	var v := UI.vbox(6)
	p.add_child(v)
	# picture strip (build 35, Jesse): a typical car of this type, and yours that fits next
	var evs0: Array = game.series_events(sr.id)
	var nxt0: Dictionary = {}
	for e in evs0:
		if int(game.career_state(e.id).get("best", 99)) > 3:
			nxt0 = e
			break
	if nxt0.is_empty() and not evs0.is_empty():
		nxt0 = evs0[evs0.size() - 1]
	var yours: String = ""
	if not nxt0.is_empty():
		var f0: Array = game.series_cars_owned(nxt0)
		if not f0.is_empty():
			yours = f0[0]
	var pic := Control.new()
	pic.custom_minimum_size = Vector2(0, 104)
	pic.clip_contents = true
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stage := Panel.new()
	stage.add_theme_stylebox_override("panel", UI.sb(Color(0.03, 0.035, 0.05, 0.9), Color(0, 0, 0, 0), 12))
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.add_child(stage)
	var ex: String = game.body_example(sr.body)
	# each car's part of the strip glows in its rarity's colour (update 70)
	for gi in [[ex, 0.0, 0.6 if yours != "" else 1.0], [yours, 0.6, 1.0]]:
		if str(gi[0]) == "":
			continue
		var gl := UI.rarity_glow(game.rarity(str(gi[0])), 1.2)
		gl.anchor_left = gi[1]
		gl.anchor_right = gi[2]
		pic.add_child(gl)
		var line := ColorRect.new()
		line.color = Color(UI.rarity(game.rarity(str(gi[0]))).color, 0.9)
		line.anchor_left = gi[1]
		line.anchor_right = gi[2]
		line.anchor_top = 1.0
		line.anchor_bottom = 1.0
		line.offset_top = -3
		line.offset_left = 2 if gi[1] == 0.0 else 1
		line.offset_right = -1 if gi[2] < 1.0 else -2
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(line)
	if ex != "":
		var et := TextureRect.new()
		et.texture = _thumb(ex)
		et.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		et.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		et.anchor_right = 0.6 if yours != "" else 1.0
		et.anchor_bottom = 1.0
		# the thumbnails have a lot of air round the car: draw them larger, clipped to the strip
		et.offset_left = -30
		et.offset_right = 30
		et.offset_top = -34
		et.offset_bottom = 12
		et.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(et)
	if yours != "":
		var yt := TextureRect.new()
		yt.texture = _thumb(yours)
		yt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		yt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		yt.anchor_left = 0.6
		yt.anchor_right = 1.0
		yt.anchor_bottom = 1.0
		yt.offset_left = -18
		yt.offset_top = -6
		yt.offset_right = 12
		yt.offset_bottom = 22
		yt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(yt)
		var yl := UI.caps("Yours", 10, UI.GOOD)
		yl.anchor_left = 0.6
		yl.offset_left = 6
		yl.offset_top = 6
		yl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(yl)
	v.add_child(pic)
	var top := UI.hbox(8)
	top.add_child(UI.caps(game.body_name(sr.body), 12))
	top.add_child(UI.spacer(0, 0, true))
	var prog: int = game.series_progress(sr.id)
	if sr.id in game.save.series_done:
		top.add_child(UI.caps("Complete", 11, UI.GOOD))
	elif prog > 0:
		top.add_child(UI.caps("%d of 6" % prog, 11, UI.GOLD))
	v.add_child(top)
	var nl := UI.label(sr.name, 22, UI.TEXT, UI.display(700))
	nl.clip_text = true
	v.add_child(nl)
	var ch := UI.hbox(5)
	var evs: Array = game.series_events(sr.id)
	for e in evs:
		ch.add_child(_class_chip(e.cls, int(game.career_state(e.id).get("best", 99)) <= 3, 12))
	ch.add_child(UI.spacer(0, 0, true))
	ch.add_child(UI.money(game.series_bonus(sr.id), 17, UI.GOLD))
	v.add_child(ch)
	# what the next round needs, and whether a car in the garage fits it (polish pass 3)
	if not sr.id in game.save.series_done:
		var nxt: Dictionary = {}
		for e in evs:
			if int(game.career_state(e.id).get("best", 99)) > 3:
				nxt = e
				break
		if not nxt.is_empty():
			var fits: Array = game.series_cars_owned(nxt)
			var t := "Round %d: %s class. " % [int(nxt.round_i) + 1, nxt.cls]
			var near: Array = game.series_cars_near(nxt) if fits.is_empty() else []
			if not fits.is_empty():
				t += "Your %s fits." % game.base(fits[0]).name.trim_prefix(game.base(fits[0]).make + " ")
			elif not near.is_empty():
				t += "Your %s is %s %d with its upgrades." % [game.base(near[0]).name.trim_prefix(game.base(near[0]).make + " "), game.cls(near[0]).id, game.pi(near[0])]
			else:
				t += "No car of yours fits yet."
			var hl := UI.label(t, 13, UI.GOOD if not fits.is_empty() else (UI.GOLD if not near.is_empty() else UI.MUTED))
			hl.autowrap_mode = TextServer.AUTOWRAP_WORD
			v.add_child(hl)
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 16))
	btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.ACCENT, 16))
	var sid: String = sr.id
	btn.pressed.connect(func():
		UI._click()
		series_sel = sid
		_go("series"))
	p.add_child(btn)
	return p


func _series_detail(sid: String) -> void:
	var sr: Dictionary = game.series_def(sid)
	var v := _page_panel(760)
	var hh := UI.hbox(10)
	hh.add_child(UI.button("All series", func():
		series_sel = ""
		_go("series"), false, 140, 42))
	hh.add_child(UI.spacer(0, 0, true))
	hh.add_child(UI.label("Bonus for all six on the podium", 13, UI.MUTED))
	hh.add_child(UI.money(game.series_bonus(sid), 20, UI.GOLD))
	v.add_child(hh)
	v.add_child(UI.heading(sr.name, 38))
	var bn: String = game.body_name(sr.body).to_lower()
	var l := UI.label("Every round needs a %s of that round's class. Upgrades raise a car's PI within its own class, so each class needs its own car from the dealer." % bn, 15, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	for e in game.series_events(sid):
		v.add_child(_series_row(e))


func _series_row(e: Dictionary) -> Control:
	var open: bool = game.series_open(e)
	var st: Dictionary = game.career_state(e.id)
	var best: int = int(st.get("best", 99))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045 if open else 0.02), Color(0, 0, 0, 0), 14, 0, Vector4(16, 12, 16, 12)))
	var h := UI.hbox(14)
	p.add_child(h)
	h.add_child(UI.label("R%d" % (int(e.round_i) + 1), 20, UI.TEXT if open else UI.FAINT, UI.display(700)))
	h.add_child(_class_chip(e.cls, best <= 3, 15))
	var tv := UI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tr: Dictionary = game.tracks[e.tracks[0]]
	tv.add_child(UI.label(tr.name, 18, UI.TEXT if open else UI.MUTED, UI.body(600)))
	tv.add_child(UI.label("%d laps  ·  %s" % [e.laps, Variants.conditions(game.event_variant(e))], 13, UI.MUTED))
	h.add_child(tv)
	if best <= 3:
		h.add_child(UI.label("Best P%d" % best, 14, [UI.GOLD, UI.SILVER, UI.BRONZE][best - 1], UI.body(600)))
	elif best < 99:
		h.add_child(UI.label("Best P%d" % best, 14, UI.MUTED))
	elif not open:
		h.add_child(UI.caps("Podium in R%d to open" % int(e.round_i), 11, UI.FAINT))
	h.add_child(UI.money(e.reward, 18, UI.GOLD if open else UI.FAINT))
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 14))
	btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.ACCENT, 14))
	btn.disabled = not open
	btn.pressed.connect(func():
		UI._click()
		_series_modal(e))
	p.add_child(btn)
	return p


func _series_modal(e: Dictionary) -> void:
	var v := _modal(600)
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	var bn: String = game.body_name(e.body)
	v.add_child(UI.caps("Round %d  ·  %s  ·  %s class, up to PI %d" % [int(e.round_i) + 1, bn, e.cls, c.max], 13))
	var tr: Dictionary = game.tracks[e.tracks[0]]
	v.add_child(UI.heading(tr.name, 38))
	v.add_child(UI.label("%.1f km  ·  %d laps  ·  %s  ·  %d drivers in %ss" % [tr.length / 1000.0, e.laps, Variants.conditions(game.event_variant(e)), e.field, bn.to_lower()], 15, UI.MUTED))
	var row := UI.hbox(10)
	row.add_child(UI.label("Reward up to", 14, UI.MUTED))
	var first: bool = not game.career_state(e.id).get("done", false)
	var sdi: int = game.event_diff(e.id)
	var srl := UI.money(int(e.reward * GameS.DIFFS[sdi].pay * (1.5 if first else 1.0)), 24, UI.GOLD)
	row.add_child(srl)
	var sonl := UI.label("on %s" % GameS.DIFFS[sdi].name, 14, UI.MUTED)
	row.add_child(sonl)
	v.add_child(row)
	_ai_level_row(v, e, srl, sonl, e.reward * (1.5 if first else 1.0))
	var cur: String = game.current()
	var ok: bool = game.series_eligible(cur, e)
	var mine: Array = game.series_cars_owned(e)
	v.add_child(UI.spacer(0, 4))
	if ok:
		var ih := UI.hbox(10)
		ih.add_child(UI.label("Racing the %s" % game.base(cur).name, 15, UI.TEXT, UI.body(600)))
		ih.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 15))
		v.add_child(ih)
	elif game.body(cur) != e.body:
		v.add_child(UI.label("Your %s is a %s. This round needs a %s." % [game.base(cur).name, game.body_name(game.body(cur)).to_lower(), bn.to_lower()], 15, UI.BAD))
	else:
		v.add_child(UI.label("Your %s is class %s. This round needs a class %s %s." % [game.base(cur).name, game.cls(cur).id, e.cls, bn.to_lower()], 15, UI.BAD))
	# the player's other cars that fit, to switch to with a tap
	var others: Array = mine.filter(func(id): return id != cur)
	if not others.is_empty():
		v.add_child(UI.caps("Your cars that fit", 12))
		v.add_child(_fit_strip(others, func(oid: String):
			game.set_current(oid)
			show_car(oid)
			_close_modal()
			_series_modal(e)))
	# cars of this type that its class would take stock, but upgrades have moved out of it
	# (build 35, Jesse: the dealer showed his car as owned but the round didn't offer it)
	var near: Array = game.series_cars_near(e)
	if not near.is_empty():
		var nid: String = near[0]
		var nn: String = game.base(nid).name
		var why := "over" if game.pi(nid) > int(c.max) else "under"
		var nl := UI.label("Your %s is a %s, but its upgrades put it at %s %d, %s this class. Take parts off in the Workshop to bring it to PI %d or less." % [nn, bn.to_lower(), game.cls(nid).id, game.pi(nid), why, int(c.max)] if why == "over" else "Your %s is a %s at %s %d, under this class. Upgrade it in the Garage to at least PI %d." % [nn, bn.to_lower(), game.cls(nid).id, game.pi(nid), int(c.min)], 14, UI.GOLD)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(nl)
		v.add_child(_fit_strip(near, func(gid: String):
			game.set_current(gid)
			show_car(gid)
			_close_modal()
			garage_tab = "upgrades"
			_go("garage")))
	var dmg: float = game.damage_level(cur)
	if ok and dmg > 0.3:
		v.add_child(UI.label("Your car is %d%% damaged. Repair it in the garage for full performance." % int(dmg * 100), 15, UI.BAD))
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_END
	bh.add_child(UI.button("Close", _close_modal, false, 120))
	if not ok or mine.size() <= 1:
		bh.add_child(UI.button("Find one in the dealer", func():
			_close_modal()
			dealer_body = e.body
			dealer_cls = e.cls
			dealer_sel = ""
			_go("dealer"), not ok and others.is_empty(), 0))
	if ok:
		bh.add_child(UI.button("Start", func(): game.start_series(e), true, 180))
	v.add_child(bh)


# ------------------------------------------------------------------ drift (build 26)
func _page_drift() -> void:
	show_car(game.current())
	var v := _page_panel(760)
	v.add_child(_mode_head("Drift"))
	var l := UI.label("Timed runs on your own. More angle and speed score more, linked slides build a multiplier, and a wall hit loses the chain. Beat the targets for medals; your best run comes back as a ghost.", 15, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	var sev: Dictionary = game.special_shown()
	if not sev.is_empty() and game.special_live(sev):
		v.add_child(_special_strip(sev))
	# one tab per tier, its class letter and the medals won in it
	var tabs := UI.hbox(8)
	for ti in GameS.DRIFT_TIERS.size():
		var tier: Dictionary = GameS.DRIFT_TIERS[ti]
		var open: bool = game.drift_tier_open(ti)
		var col: Color = Perf.CLASSES[Perf.class_index(tier.cls)].color
		var b := Button.new()
		b.custom_minimum_size = Vector2(118, 52)
		var meds: Array = game.drift_medals(ti)
		var won := meds.filter(func(m): return m > 0).size()
		b.text = ("%s  %d/4" % [tier.cls, won]) if open else ("%s  locked" % tier.cls)
		UI.paint(b, ti == drift_tier, col if open else UI.FAINT, 10, Vector4(10, 6, 10, 6), UI.BG, Color(0, 0, 0, 0), Color(col, 0.35) if open else Color(1, 1, 1, 0.08), Color(col, 0.85) if open else UI.FAINT)
		var t_i := ti
		b.pressed.connect(func():
			UI._click()
			drift_tier = t_i
			_go("drift"))
		tabs.add_child(b)
	v.add_child(tabs)
	var tier: Dictionary = GameS.DRIFT_TIERS[drift_tier]
	var hh := UI.hbox(10)
	hh.add_child(UI.label(tier.name, 22, UI.TEXT, UI.display(700)))
	hh.add_child(UI.spacer(0, 0, true))
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, tier.cls)
	hh.add_child(UI.label("Your car:", 14, UI.MUTED))
	hh.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 15))
	hh.add_child(UI.label(_fit_word(cur, tier.cls), 14, UI.GOOD if ok else UI.BAD, UI.body(600)))
	v.add_child(hh)
	if not game.drift_tier_open(drift_tier):
		var prev: String = GameS.DRIFT_TIERS[drift_tier - 1].cls
		v.add_child(UI.label("Win a medal in three of the %s runs to open these." % prev, 15, UI.GOLD))
	for e in game.drift_events():
		if int(e.tier) == drift_tier:
			v.add_child(_drift_row(e))


func _medal_chip(m: int, size := 12) -> Control:
	var names := ["", "Bronze", "Silver", "Gold"]
	var cols := [UI.FAINT, UI.BRONZE, UI.SILVER, UI.GOLD]
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.sb(Color(cols[m], 0.16), Color(cols[m], 0.7), 7, 1, Vector4(8, 1, 8, 1)))
	pc.add_child(UI.label(names[m] if m > 0 else "No medal", size, cols[m] if m > 0 else UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER))
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pc


func _drift_row(e: Dictionary) -> Control:
	var open: bool = game.drift_tier_open(int(e.tier))
	var st: Dictionary = game.drift_state(e.id)
	var m := int(st.get("medal", 0))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045 if open else 0.02), Color(0, 0, 0, 0), 14, 0, Vector4(16, 12, 16, 12)))
	var h := UI.hbox(14)
	p.add_child(h)
	var tv := UI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UI.label(e.name, 19, UI.TEXT if open else UI.MUTED, UI.body(600)))
	var tr: Dictionary = game.tracks[e.track]
	tv.add_child(UI.label("%s  ·  %s  ·  %d s" % [tr.name, Variants.conditions(Variants.make(e.track, e.time, e.weather)), e.secs], 13, UI.MUTED))
	h.add_child(tv)
	var bv := UI.vbox(2)
	bv.add_child(_medal_chip(m))
	if int(st.get("best", 0)) > 0:
		bv.add_child(UI.label("Best " + GameS.fmt_money(int(st.best)), 13, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER))
	h.add_child(bv)
	var next_i := mini(m, 2)
	var nv := UI.vbox(0)
	nv.custom_minimum_size = Vector2(110, 0)
	nv.add_child(UI.caps(["Bronze", "Silver", "Gold"][next_i] if m < 3 else "Gold", 11, [UI.BRONZE, UI.SILVER, UI.GOLD][next_i]))
	nv.add_child(UI.label(GameS.fmt_money(int(e.targets[next_i])), 18, UI.TEXT if open else UI.FAINT, UI.display(600)))
	h.add_child(nv)
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 14))
	btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.ACCENT, 14))
	btn.disabled = not open
	btn.pressed.connect(func():
		UI._click()
		_drift_modal(e))
	p.add_child(btn)
	return p


func _drift_modal(e: Dictionary) -> void:
	var v := _modal(620)
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	v.add_child(UI.caps("Drift  ·  %s class, up to PI %d" % [e.cls, c.max], 13))
	v.add_child(UI.heading(e.name, 38))
	var tr: Dictionary = game.tracks[e.track]
	v.add_child(UI.label("%s  ·  %s  ·  %d seconds" % [tr.name, Variants.conditions(Variants.make(e.track, e.time, e.weather)), e.secs], 15, UI.MUTED))
	var st: Dictionary = game.drift_state(e.id)
	var m := int(st.get("medal", 0))
	var row := UI.hbox(22)
	var names := ["Bronze", "Silver", "Gold"]
	var cols := [UI.BRONZE, UI.SILVER, UI.GOLD]
	for k in 3:
		var tv := UI.vbox(0)
		tv.add_child(UI.caps(names[k], 12, cols[k]))
		tv.add_child(UI.label(GameS.fmt_money(int(e.targets[k])), 22, UI.TEXT if m <= k else UI.MUTED, UI.display(600)))
		row.add_child(tv)
	row.add_child(UI.spacer(0, 0, true))
	var rv := UI.vbox(0)
	rv.add_child(UI.caps("Gold pays", 12))
	var mult: float = GameS.DIFFS[int(game.setting("difficulty"))].pay
	rv.add_child(UI.money(int(e.reward * GameS.DRIFT_PAY[3] * mult), 22, UI.GOLD))
	row.add_child(rv)
	v.add_child(row)
	if int(st.get("best", 0)) > 0:
		v.add_child(UI.label("Your best is %s. Its ghost drives with you." % GameS.fmt_money(int(st.best)), 15, UI.GOOD, UI.body(600)))
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, e.cls)
	var mine: Array = game.cars_in_class(e.cls)
	v.add_child(UI.spacer(0, 4))
	if ok:
		var ih := UI.hbox(10)
		ih.add_child(UI.label("Driving the %s" % game.base(cur).name, 15, UI.TEXT, UI.body(600)))
		ih.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 15))
		v.add_child(ih)
	else:
		v.add_child(UI.label("Your %s is PI %d, %s. This run needs a class %s car." % [game.base(cur).name, game.pi(cur), _fit_word(cur, e.cls), e.cls], 15, UI.BAD))
	var others: Array = mine.filter(func(id): return id != cur)
	if not others.is_empty():
		v.add_child(UI.caps("Your cars that fit", 12))
		v.add_child(_fit_strip(others, func(oid: String):
			game.set_current(oid)
			show_car(oid)
			_close_modal()
			_drift_modal(e)))
	var tip := UI.label("Tip: the Drift preset in the Workshop, Tuning makes long slides easier to hold.", 14, UI.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(tip)
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_END
	bh.add_child(UI.button("Close", _close_modal, false, 120))
	if not ok and others.is_empty():
		bh.add_child(UI.button("Find one in the dealer", func():
			_close_modal()
			dealer_body = "all"
			dealer_cls = e.cls
			dealer_sel = ""
			_go("dealer"), true, 0))
	if ok:
		bh.add_child(UI.button("Start", func(): game.start_drift(e), true, 180))
	v.add_child(bh)


# ------------------------------------------------------------------ drag (build 33)
func _page_drag() -> void:
	show_car(game.current())
	var v := _page_panel(760)
	v.add_child(_mode_head("Drag"))
	var l := UI.label("Launch with the needle in the green, then Shift while the revs are in the green band. Each rival's time is on its card, and PI rates a lap, not a quarter mile. Win three runs in a class to open the next.", 15, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	var tabs := UI.hbox(8)
	for ti in GameS.DRAG_TIERS.size():
		var tier: Dictionary = GameS.DRAG_TIERS[ti]
		var open: bool = game.drag_tier_open(ti)
		var col: Color = Perf.CLASSES[Perf.class_index(tier.cls)].color
		var b := Button.new()
		b.custom_minimum_size = Vector2(118, 52)
		b.text = ("%s  %d/4" % [tier.cls, game.drag_wins(ti)]) if open else ("%s  locked" % tier.cls)
		UI.paint(b, ti == drag_tier, col if open else UI.FAINT, 10, Vector4(10, 6, 10, 6), UI.BG, Color(0, 0, 0, 0), Color(col, 0.35) if open else Color(1, 1, 1, 0.08), Color(col, 0.85) if open else UI.FAINT)
		var t_i := ti
		b.pressed.connect(func():
			UI._click()
			drag_tier = t_i
			_go("drag"))
		tabs.add_child(b)
	v.add_child(tabs)
	var tier: Dictionary = GameS.DRAG_TIERS[drag_tier]
	var hh := UI.hbox(10)
	hh.add_child(UI.label(tier.name, 22, UI.TEXT, UI.display(700)))
	hh.add_child(UI.spacer(0, 0, true))
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, tier.cls)
	hh.add_child(UI.label("Your car:", 14, UI.MUTED))
	hh.add_child(UI.class_badge(game.cls(cur), game.pi(cur), 15))
	hh.add_child(UI.label(_fit_word(cur, tier.cls), 14, UI.GOOD if ok else UI.BAD, UI.body(600)))
	v.add_child(hh)
	if not game.drag_tier_open(drag_tier):
		var prev: String = GameS.DRAG_TIERS[drag_tier - 1].cls
		v.add_child(UI.label("Win three of the %s runs to open these." % prev, 15, UI.GOLD))
	for e in game.drag_events():
		if int(e.tier) == drag_tier:
			v.add_child(_drag_row(e))


var _drag_rivals := {}

## The rival for an event with the car now chosen, worked out once per car.
func _drag_rival(e: Dictionary) -> Dictionary:
	var k: String = str(e.id) + "|" + str(game.current())
	if not _drag_rivals.has(k):
		_drag_rivals[k] = game.drag_rival(e, game.current())
	return _drag_rivals[k]


func _drag_row(e: Dictionary) -> Control:
	var open: bool = game.drag_tier_open(int(e.tier))
	var st: Dictionary = game.drag_state(e.id)
	var rv := _drag_rival(e)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045 if open else 0.02), Color(0, 0, 0, 0), 14, 0, Vector4(16, 12, 16, 12)))
	var h := UI.hbox(14)
	p.add_child(h)
	var tv := UI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UI.label(e.name, 19, UI.TEXT if open else UI.MUTED, UI.body(600)))
	tv.add_child(UI.label("%s  ·  %s  ·  %s" % [GameS.drag_dist_name(e.dist), Variants.conditions(Variants.make("dragway", e.time, "dry")), rv.name], 13, UI.GOLD if e.boss else UI.MUTED))
	h.add_child(tv)
	var rvv := UI.vbox(0)
	rvv.custom_minimum_size = Vector2(130, 0)
	rvv.add_child(UI.caps("Rival", 11))
	var rb := UI.class_badge(Perf.pi_class(int(rv.pi)), int(rv.pi), 14)
	rb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rvv.add_child(rb)
	rvv.add_child(UI.label("About %.1f s" % float(rv.get("et", 0.0)), 13, UI.MUTED))
	h.add_child(rvv)
	var bv := UI.vbox(2)
	bv.custom_minimum_size = Vector2(96, 0)
	var won := bool(st.get("won", false))
	bv.add_child(UI.label("Won" if won else ("Lost" if int(st.get("runs", 0)) > 0 else "Not run"), 14, UI.GOOD if won else UI.MUTED, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER))
	if float(st.get("best", 0.0)) > 0.0:
		bv.add_child(UI.label("Best %.3f s" % float(st.best), 13, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_CENTER))
	h.add_child(bv)
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 14))
	btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.ACCENT, 14))
	btn.disabled = not open
	btn.pressed.connect(func():
		UI._click()
		_drag_modal(e))
	p.add_child(btn)
	return p


func _drag_modal(e: Dictionary) -> void:
	var v := _modal(620)
	var c: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	v.add_child(UI.caps("Drag  ·  %s class, up to PI %d" % [e.cls, c.max], 13))
	v.add_child(UI.heading(e.name, 38))
	v.add_child(UI.label("Mesa Dragway  ·  %s  ·  %s" % [GameS.drag_dist_name(e.dist), Variants.conditions(Variants.make("dragway", e.time, "dry"))], 15, UI.MUTED))
	var rv := _drag_rival(e)
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, e.cls)
	# you and the rival side by side, PI against PI
	var row := UI.hbox(22)
	var my: Dictionary = game.spec(cur)
	var my_et: float = game.drag_time(cur, e.dist).x
	for who in [["You", game.base(cur).name, game.pi(cur), UI.ACCENT, int(round(float(my.power_kw))), int(round(float(my.mass))), my_et], [str(rv.name), game.base(str(rv.id)).name, int(rv.pi), UI.TEXT, int(rv.kw), int(rv.kg), float(rv.get("et", 0.0))]]:
		var tv := UI.vbox(2)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(UI.caps(who[0], 12, who[3]))
		tv.add_child(UI.label(who[1], 17, UI.TEXT, UI.body(600)))
		var wb := UI.class_badge(Perf.pi_class(int(who[2])), int(who[2]), 15)
		wb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		tv.add_child(wb)
		tv.add_child(UI.label("%d kW  ·  %d kg" % [who[4], who[5]], 14, UI.MUTED))
		tv.add_child(UI.label("About %.2f s" % who[6], 15, UI.TEXT, UI.body(600)))
		row.add_child(tv)
	var pv := UI.vbox(0)
	pv.add_child(UI.caps("First win pays", 12))
	var mult: float = GameS.DIFFS[int(game.setting("difficulty"))].pay
	pv.add_child(UI.money(int(e.reward * mult), 22, UI.GOLD))
	row.add_child(pv)
	v.add_child(row)
	if ok:
		# the times on paper, not PI: PI rates a lap, where grip and brakes count (update 96)
		var d: float = my_et - float(rv.get("et", my_et))
		var gt := ""
		var gc: Color = UI.GOLD
		if d <= -0.05:
			gt = "On paper you're %.2f s quicker. A clean launch and shifts should do it." % -d
			gc = UI.GOOD
		elif d >= 0.05:
			gt = "On paper the rival is %.2f s quicker, so this one needs more power or less weight." % d
			gc = UI.BAD
		else:
			gt = "Level on paper. The launch and the shifts will decide it."
		var gl := UI.label(gt, 15, gc, UI.body(600))
		gl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(gl)
	var st: Dictionary = game.drag_state(e.id)
	if float(st.get("best", 0.0)) > 0.0:
		v.add_child(UI.label("Your best here is %.3f s." % float(st.best), 15, UI.GOOD, UI.body(600)))
	var mine: Array = game.cars_in_class(e.cls)
	if not ok:
		v.add_child(UI.label("Your %s is PI %d, %s. This run needs a class %s car." % [game.base(cur).name, game.pi(cur), _fit_word(cur, e.cls), e.cls], 15, UI.BAD))
	var others: Array = mine.filter(func(id): return id != cur)
	if not others.is_empty():
		v.add_child(UI.caps("Your cars that fit", 12))
		v.add_child(_fit_strip(others, func(oid: String):
			game.set_current(oid)
			show_car(oid)
			_close_modal()
			_drag_modal(e)))
	var tip := UI.label("On the strip, power and weight count for more than grip. Cars whose strongest stat is Acceleration or Traction do best here, and engine, weight and gearbox upgrades help most.", 14, UI.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(tip)
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_END
	bh.add_child(UI.button("Close", _close_modal, false, 120))
	if not ok and others.is_empty():
		bh.add_child(UI.button("Find one in the dealer", func():
			_close_modal()
			dealer_body = "all"
			dealer_cls = e.cls
			dealer_sel = ""
			_go("dealer"), true, 0))
	if ok:
		bh.add_child(UI.button("Start", func(): game.start_drag(e), true, 180))
	v.add_child(bh)


func _event_card(e: Dictionary) -> Control:
	var st: Dictionary = game.career_state(e.id)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045), Color(0, 0, 0, 0), 16, 0, Vector4(18, 16, 18, 16)))
	p.custom_minimum_size = Vector2(312, 150)
	var v := UI.vbox(4)
	p.add_child(v)
	var top := UI.hbox(8)
	var tname: String = "Endurance" if e.get("tyres", false) else {"race": "Race", "champ": "Championship", "tt": "Time trial", "duel": "Duel", "overtake": "Comeback", "clean": "Clean race"}[e.type]
	top.add_child(UI.caps(tname, 12))
	top.add_child(UI.spacer(0, 0, true))
	if st.get("done", false):
		top.add_child(UI.caps("Complete", 11, UI.GOOD))
	elif e.type == "champ" and game.save.champ.has(e.id):
		var csx: Dictionary = game.save.champ[e.id]
		top.add_child(UI.caps("Round %d/%d  ·  P%d" % [csx.round + 1, e.tracks.size(), game._champ_place(game.champ_table(csx))], 11, UI.GOLD))
	v.add_child(top)
	var nl := UI.label(e.name, 22, UI.TEXT, UI.display(700))
	nl.clip_text = true
	v.add_child(nl)
	var tr: Dictionary = game.tracks[e.tracks[0]]
	var where: String = tr.name if e.tracks.size() == 1 else "%d circuits" % e.tracks.size()
	var wx := ""
	if e.tracks.size() == 1:
		wx = "  ·  " + Variants.conditions(game.event_variant(e))
	v.add_child(UI.label("%s, %d laps%s" % [where, e.laps, wx], 14, UI.MUTED))
	var bot := UI.hbox()
	bot.add_child(UI.money(e.reward, 20, UI.GOLD))
	bot.add_child(UI.spacer(0, 0, true))
	var best: int = st.get("best", 99)
	if best < 99 and e.type != "tt":
		bot.add_child(UI.label("Best P%d" % best, 14, UI.MUTED))
	if e.type == "tt" and st.get("medal", 0) > 0:
		bot.add_child(UI.label(["", "Bronze", "Silver", "Gold"][st.medal], 14, [UI.MUTED, UI.BRONZE, UI.SILVER, UI.GOLD][st.medal], UI.body(600)))
	v.add_child(UI.spacer(0, 0, true))
	v.add_child(bot)
	var btn := Button.new()
	btn.flat = true
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", UI.sb(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 16))
	btn.add_theme_stylebox_override("pressed", UI.sb(Color(1, 1, 1, 0.07), UI.ACCENT, 16))
	btn.pressed.connect(func():
		UI._click()
		_event_modal(e))
	p.add_child(btn)
	return p


## The AI level for this one event (update 45). A championship under way keeps the level it
## started on, so the card just says which.
func _ai_level_row(v: Control, e: Dictionary, pay_l: Label, on_l: Label, base_pay: float) -> void:
	var di: int = game.event_diff(e.id)
	if game.save.champ.has(e.id):
		v.add_child(UI.label("AI level: %s for this whole championship." % GameS.DIFFS[di].name, 14, UI.MUTED))
		return
	var names := []
	for d in GameS.DIFFS:
		names.append(d.name)
	var id: String = e.id
	v.add_child(_choice_row("AI level", names, di, func(i):
		game.set_event_diff(id, i)
		pay_l.text = "$" + GameS.fmt_money(int(base_pay * GameS.DIFFS[i].pay))
		on_l.text = "on %s" % GameS.DIFFS[i].name))


func _event_modal(e: Dictionary) -> void:
	var v := _modal(560)
	var ec: Dictionary = Perf.CLASSES[Perf.class_index(e.cls)]
	if e.get("grand", false) and not game.save.champ.has(e.id):
		v.add_child(UI.caps("Field matches your car: class %s, PI %d to %d" % [e.cls, int(ec.min), int(ec.max)], 13))
	else:
		v.add_child(UI.caps("%s class only, PI %d to %d" % [e.cls, int(ec.min), int(ec.max)], 13))
	v.add_child(UI.heading(e.name, 40))
	var l := UI.label(game.event_desc(e), 16, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(l)
	for i in e.tracks.size():
		var t: Dictionary = game.tracks[e.tracks[i]]
		var h := UI.hbox(10)
		if e.tracks.size() > 1:
			h.add_child(UI.label("R%d" % (i + 1), 15, UI.MUTED, UI.display(700)))
		h.add_child(UI.label(t.name, 17, UI.TEXT, UI.body(600)))
		h.add_child(UI.label("%.1f km  ·  %s" % [t.length / 1000.0, Variants.conditions(game.event_variant(e, i))], 14, UI.MUTED))
		v.add_child(h)
	if e.type == "champ" and game.save.champ.has(e.id):
		var cs: Dictionary = game.save.champ[e.id]
		var table: Array = game.champ_table(cs)
		var t := "After round %d of %d:   " % [int(cs.round), e.tracks.size()]
		for i in mini(4, table.size()):
			t += "%d. %s %d   " % [i + 1, table[i].name, table[i].points]
		var me: int = game._champ_place(table)
		if me > 4 and me <= table.size():
			t += "...  %d. You %d" % [me, table[me - 1].points]
		var sl := UI.label(t, 14, UI.GOLD)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(sl)
	var cur: String = game.current()
	var ok: bool = game.class_ok(cur, e.cls)
	var dmg: float = game.damage_level(cur)
	v.add_child(UI.spacer(0, 6))
	var row := UI.hbox(10)
	row.add_child(UI.label("Reward up to", 14, UI.MUTED))
	var first: bool = e.type != "champ" and not game.career_state(e.id).get("done", false)
	var di: int = game.event_diff(e.id)
	var rl := UI.money(int(e.reward * GameS.DIFFS[di].pay * (1.5 if first else 1.0)), 24, UI.GOLD)
	row.add_child(rl)
	var onl := UI.label("on %s" % GameS.DIFFS[di].name, 14, UI.MUTED)
	row.add_child(onl)
	v.add_child(row)
	_ai_level_row(v, e, rl, onl, e.reward * (1.5 if first else 1.0))
	var fits: Array = game.cars_in_class(e.cls)
	if not ok:
		var why := "over" if game.pi(cur) > int(ec.max) else "under"
		var lb := UI.label("Your %s is %s %d, %s this class. Only %s class cars can enter." % [game.base(cur).name, game.cls(cur).id, game.pi(cur), why, e.cls], 15, UI.BAD)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD
		v.add_child(lb)
		if not fits.is_empty():
			v.add_child(UI.label("Switch to one of yours that fits:", 14, UI.MUTED))
			var eid: String = e.id
			v.add_child(_fit_strip(fits, func(id: String):
				game.set_current(id)
				show_car(id)
				_close_modal()
				_go("career")
				_event_modal(game.event(eid))))
	elif dmg > 0.3:
		v.add_child(UI.label("Your car is %d%% damaged. Repair it in the garage for full performance." % int(dmg * 100), 15, UI.BAD))
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_END
	bh.add_child(UI.button("Close", _close_modal, false, 130))
	if ok:
		var label: String = "Continue championship" if e.type == "champ" and game.save.champ.has(e.id) else "Start"
		bh.add_child(UI.button(label, func(): game.start_event(e), true, 220))
	else:
		var cls_id: String = e.cls
		bh.add_child(UI.button("Find one in the dealer", func():
			_close_modal()
			dealer_cls = cls_id
			dealer_sel = ""
			_go("dealer"), fits.is_empty(), 0))
	v.add_child(bh)


func _modal(w := 520.0) -> VBoxContainer:
	_close_modal()
	modal = ColorRect.new()
	(modal as ColorRect).color = Color(0.028, 0.035, 0.055, 0.66)
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(modal)
	var p := UI.panel(Vector4(32, 28, 32, 28), Color(0.11, 0.118, 0.143, 0.98), 22)
	p.custom_minimum_size = Vector2(w, 0)
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.position = Vector2(-w * 0.5, -240)
	modal.add_child(p)
	var v := UI.vbox(14)
	p.add_child(v)
	UI.fade_in(modal, 0.18)
	_pop_in.call_deferred(p)
	_pad_focus.call_deferred()
	return v


## A dialog rises a few pixels and settles as it appears.
func _pop_in(p: Control) -> void:
	if not is_instance_valid(p):
		return
	p.pivot_offset = p.size * 0.5
	p.scale = Vector2.ONE * 0.96
	UI.fade_in(p, 0.22)
	var tw := p.create_tween()
	p.set_meta("pop", tw)
	tw.tween_property(p, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(UI.EASE)
	_keep_on_screen(p)


## A tall dialog (car picture cards, update 55) moves up to stay on screen: its top sits where it
## always did unless the bottom would go past the edge. Rechecked whenever its size settles.
func _keep_on_screen(p: Control) -> void:
	var base_y: float = p.position.y
	var busy := {"on": false}
	# the dialog is held by a weak ref: it can be freed (closed) before a deferred or timed fix
	# runs, and a lambda that captured a freed node logs an engine error when called
	var pw: WeakRef = weakref(p)
	var fix := func():
		var dp: Control = pw.get_ref()
		if dp == null or busy.on:
			return
		busy.on = true
		# wrapped text measures tall before it has a width; once settled, shrink to the content
		var h: float = dp.get_combined_minimum_size().y
		if dp.size.y > h + 0.5:
			dp.size = Vector2(dp.size.x, h)
		var par := dp.get_parent_control()
		var vh: float = par.size.y if par else get_viewport().get_visible_rect().size.y
		var y := base_y   # position is in the parent's coordinates (top of the dialog)
		if y + h > vh - 14.0:
			y = maxf(vh - 14.0 - h, 10.0)
		dp.position.y = y
		dp.pivot_offset = dp.size * 0.5
		busy.on = false
	p.resized.connect(func(): fix.call_deferred())
	p.minimum_size_changed.connect(func(): fix.call_deferred())
	fix.call()
	var tw := p.create_tween()
	tw.tween_interval(0.25)
	tw.tween_callback(fix)


func _close_modal() -> void:
	if modal:
		var m := modal
		modal = null
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in m.find_children("*", "BaseButton", true, false):
			(c as BaseButton).disabled = true
		var tw := m.create_tween()
		tw.tween_property(m, "modulate:a", 0.0, 0.14)
		tw.tween_callback(m.queue_free)


# ------------------------------------------------------------------ quick race
## Controller: put focus on something sensible on the page or dialog in front.
func _pad_focus() -> void:
	if not game.pad_mode:
		return
	if page == "home" and modal == null:
		var fo := get_viewport().gui_get_focus_owner()
		if fo:
			fo.release_focus()   # walking the hub: the stick moves the player, not the focus
		return
	var where: Node = modal if modal else content
	for sc in where.find_children("*", "ScrollContainer", true, false):
		(sc as ScrollContainer).follow_focus = true
	var f := get_viewport().gui_get_focus_owner()
	if f and f.is_visible_in_tree() and where.is_ancestor_of(f):
		return
	var first := UI.first_focus(where)
	if first:
		first.grab_focus()
	elif nav_buttons.has(page):
		nav_buttons[page].grab_focus()


## The quick race picks from last time: circuit and conditions, laps, opponents, difficulty.
func _load_quick_picks() -> void:
	var qr = game.setting("quick_race")
	if not (qr is Dictionary):
		return
	var vid := str(qr.get("v", ""))
	if Variants.valid(vid) and game.tracks.has(Variants.parse(vid).base):
		q_track = Variants.parse(vid).base
		q_var = vid
	q_laps = clampi(int(qr.get("laps", q_laps)), 1, 5)
	var o := int(qr.get("opp", q_opp))
	if o in [0, 3, 5, 7, 9, 11]:
		q_opp = o
	q_diff = clampi(int(qr.get("diff", q_diff)), 0, GameS.DIFFS.size() - 1)


func _page_quick() -> void:
	show_car(game.current())
	var v := _page_panel(640)
	v.add_child(_mode_head("Quick race"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var route_grid := GridContainer.new()
	route_grid.columns = 2
	route_grid.add_theme_constant_override("h_separation", 10)
	route_grid.add_theme_constant_override("v_separation", 10)
	for tid in GameS.TRACK_IDS + GameS.ROUTE_IDS:
		var t: Dictionary = game.tracks[tid]
		var is_route: bool = tid in GameS.ROUTE_IDS
		var sel: bool = tid == q_track
		var b := Button.new()
		b.custom_minimum_size = Vector2(285, 76)
		b.text = ""
		UI.paint(b, sel, Color(1, 1, 1, 0.08), 14, Vector4(18, 10, 18, 10), UI.TEXT, Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), UI.MUTED, UI.ACCENT)
		var bv := UI.vbox(0)
		bv.position = Vector2(16, 10)
		bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bv.add_child(UI.label(t.name, 20, UI.TEXT, UI.display(700)))
		# polish (update 94): route cards ran past their edge with "start to finish" in them; the
		# section heading already says point to point
		var sub := UI.label("%s, %.1f km  ·  %d of 18 open" % [t.city, t.length / 1000.0, game.variants_open(tid)], 13, UI.MUTED)
		sub.clip_text = true
		sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sub.custom_minimum_size = Vector2(255, 0)
		bv.add_child(sub)
		b.add_child(bv)
		var id: String = tid
		b.pressed.connect(func():
			UI._click()
			if q_track != id:
				q_track = id
				q_var = id
			_go("quick"))
		(route_grid if is_route else grid).add_child(b)
	# point to point routes (update 83): one run from a start line to a finish, with checkpoints
	v.add_child(UI.caps("Point to point", 14))
	v.add_child(route_grid)
	var t: Dictionary = game.tracks[q_track]
	var on_route: bool = game.is_route(q_track)
	var insp := UI.label(("An original route: " + t.inspired + ", %d checkpoints." % int(t.get("cps", 0))) if on_route else ("Layout based on the " + t.inspired + "."), 13, UI.MUTED)
	v.add_child(insp)
	_variant_picker(v)
	var lap_hint := UI.label("", 13, UI.MUTED)
	var set_hint := func():
		var pl: int = game.route_laps(q_track) if on_route else q_laps
		var pay := int(GameS.CLASS_PAY[game.cls(game.current()).id] * 0.7 * (0.55 + 0.15 * pl) * GameS.DIFFS[q_diff].pay)
		if q_opp == 0 and on_route:
			lap_hint.text = "A hot run: alone, start to finish, for a time."
		else:
			lap_hint.text = "Win pays $%s%s" % [GameS.fmt_money(pay), ". Five laps: tyres wear, so plan a pit stop." if q_laps >= 5 and q_opp > 0 and not on_route else "."]
	if not on_route:
		v.add_child(_choice_row("Laps", ["1", "2", "3", "4", "5"], q_laps - 1, func(i):
			q_laps = i + 1
			set_hint.call()))
	v.add_child(_choice_row("Opponents", ["0", "3", "5", "7", "9", "11"], [0, 3, 5, 7, 9, 11].find(q_opp), func(i):
		q_opp = [0, 3, 5, 7, 9, 11][i]
		set_hint.call()))
	var dn := []
	for d in GameS.DIFFS:
		dn.append(d.name)
	v.add_child(_choice_row("AI", dn, q_diff, func(i):
		q_diff = i
		set_hint.call()))
	set_hint.call()
	var bh := UI.hbox()
	bh.alignment = BoxContainer.ALIGNMENT_END
	lap_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lap_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lap_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	bh.add_child(lap_hint)
	bh.add_child(UI.button("Race", func(): game.start_quick(q_var, q_laps, q_opp, q_diff), true, 220, 60))
	v.add_child(bh)


## The circuit's 18 variants: a block per time of day (its own first), and in each the three
## weathers, the normal way round and reversed. Locked ones say what opens them.
func _variant_picker(v: VBoxContainer) -> void:
	if not Variants.valid(q_var) or Variants.parse(q_var).base != q_track or not game.variant_unlocked(q_var):
		q_var = q_track
	var all: Array = Variants.all_for(q_track)
	var picked := UI.label("", 15, UI.TEXT, UI.body(600))
	var buttons := {}
	var refresh := func():
		for vid in buttons:
			var open: bool = game.variant_unlocked(vid)
			UI.paint(buttons[vid], vid == q_var, Color(1, 1, 1, 0.1), 12, Vector4(12, 6, 12, 6), UI.TEXT,
				Color(1, 1, 1, 0.04 if open else 0.015), Color(0, 0, 0, 0), UI.MUTED, UI.ACCENT)
		var pv := Variants.parse(q_var)
		picked.text = "%s%s" % [Variants.conditions(q_var), ", reversed" if pv.rev else ""]
	var head := UI.hbox()
	head.add_child(UI.caps("Conditions", 14))
	head.add_child(UI.spacer(0, 0, true))
	head.add_child(picked)
	v.add_child(head)
	var times := []
	for vid in all:
		var tm: String = Variants.parse(vid).time
		if not tm in times:
			times.append(tm)
	for tm in times:
		var own: bool = tm == Variants.NATIVE.get(q_track, "day")
		v.add_child(UI.label(Variants.TIME_NAMES[tm] + (("  (the route's own)" if game.is_route(q_track) else "  (the circuit's own)") if own else ""), 13, UI.MUTED, UI.body(600)))
		var g := GridContainer.new()
		g.columns = 3
		g.add_theme_constant_override("h_separation", 8)
		g.add_theme_constant_override("v_separation", 8)
		v.add_child(g)
		for rev in [false, true]:
			for w in Variants.WEATHERS:
				var vid := Variants.make(q_track + ("_r" if rev else ""), tm, w)
				var open: bool = game.variant_unlocked(vid)
				var b := Button.new()
				b.custom_minimum_size = Vector2(186, 58)
				var bv := UI.vbox(0)
				bv.position = Vector2(12, 7)
				bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var nm := str(Variants.WEATHER_NAMES[w]) + (", reverse" if rev else "")
				bv.add_child(UI.label(nm, 16, UI.TEXT if open else UI.MUTED, UI.body(600)))
				var sub := ""
				if not open:
					sub = "Podium " + _unlock_hint(vid)
				elif vid in game.save.variants:
					sub = "Podium done"
				else:
					sub = "Open"
				bv.add_child(UI.label(sub, 12, UI.ACCENT if open and sub == "Open" else UI.MUTED))
				b.add_child(bv)
				var id: String = vid
				b.pressed.connect(func():
					UI._click()
					if not game.variant_unlocked(id):
						_toast("Get a podium %s to open this one." % _unlock_hint(id), 3.0)
						return
					q_var = id
					refresh.call())
				buttons[vid] = b
				g.add_child(b)
	refresh.call()
	v.add_child(UI.label("Finish on the podium with opponents on track to open the next conditions on this " + ("route." if game.is_route(q_track) else "circuit."), 12, UI.MUTED))


## Where the podium that opens a variant has to come: "in the dry", "the normal way", "at Day".
func _unlock_hint(vid: String) -> String:
	var par := Variants.parent(vid)
	var a := Variants.parse(vid)
	var b := Variants.parse(par)
	if a.rev:
		return "the normal way"
	if a.weather != b.weather:
		return "in the dry"
	return {"day": "by day", "dusk": "in the evening", "night": "at night"}[b.time]


func _choice_row(name: String, opts: Array, sel: int, cb: Callable) -> Control:
	return SettingsPanel.choice_row(name, opts, sel, cb)


# ------------------------------------------------------------------ garage
## The garage (update 101, Jesse: "open its own menu similar to dealer so it's easy to navigate"):
## the whole screen, like the dealer. Back and the title on top with the tabs under them, the
## tab's settings in a panel on the left, the car on the right and your cars in a strip along the
## bottom to switch between.
const GARAGE_STRIP_H := 124
const GARAGE_TABS := [["upgrades", "Upgrades"], ["tuning", "Tuning"], ["paint", "Paint"], ["wheels", "Wheels"], ["decals", "Decals"], ["info", "Info"]]

func _page_garage() -> void:
	var id: String = game.current()
	game.edit_begin(id)
	show_car(id)
	var b: Dictionary = game.base(id)
	# bottom: every car you own, as cards like the dealer's (first in the tree, so the panel's list
	# is the page's main scroll)
	var ssc := ScrollContainer.new()
	ssc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ssc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	ssc.offset_top = -GARAGE_STRIP_H
	ssc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ssc.follow_focus = true
	content.add_child(ssc)
	_enter(ssc)
	var strip := UI.hbox(8)
	ssc.add_child(strip)
	var owned: Array = game.save.owned.keys()
	owned.sort_custom(func(a, c): return game.pi(a) < game.pi(c))
	var pick: Control = null
	for oid in owned:
		var card := _garage_card(oid, oid == id)
		strip.add_child(card)
		if oid == id:
			pick = card
	# the way to more cars, at the end of the strip
	var more := Button.new()
	more.custom_minimum_size = Vector2(150, 112)
	UI.paint(more, false, UI.CTA, 14, Vector4(12, 8, 12, 8), UI.CTA_TEXT, Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.14), UI.TEXT)
	more.text = "More cars\nat the dealer"
	more.pressed.connect(func():
		UI._click()
		_go("dealer"))
	strip.add_child(more)
	if pick:
		(func():
			await get_tree().process_frame
			if is_instance_valid(ssc) and is_instance_valid(pick):
				ssc.scroll_horizontal = int(maxf(0.0, pick.position.x - (ssc.size.x - pick.size.x) * 0.5))).call()
	# top: back, title and count; then the tabs, test drive and inspect
	var top := UI.vbox(10)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	content.add_child(top)
	_enter(top)
	var r1 := UI.hbox(16)
	r1.add_child(UI.button("‹  Back", func(): _go(_garage_from if _garage_from != "garage" else "home"), false, 110, 46))
	r1.add_child(UI.heading("Workshop", 40))
	var cnt := UI.caps("%d car%s" % [owned.size(), "" if owned.size() == 1 else "s"], 13)
	cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r1.add_child(cnt)
	top.add_child(r1)
	var r2 := UI.hbox(6)
	if garage_tab != "wheels":
		rim_pick = ""
	_rim_show(id, rim_pick if rim_pick != "" else game.rim(id))
	for t in GARAGE_TABS:
		var tb := Button.new()
		tb.text = t[1]
		tb.custom_minimum_size = Vector2(104, 44)
		var on: bool = garage_tab == t[0]
		UI.paint(tb, on, UI.CTA, 10, Vector4(18, 8, 18, 8), UI.CTA_TEXT, Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.1), UI.TEXT)
		var key: String = t[0]
		tb.pressed.connect(func():
			UI._click()
			garage_tab = key
			_go("garage"))
		r2.add_child(tb)
	r2.add_child(UI.spacer(0, 0, true))
	# test drive (build 15): feel the car as tuned on a circuit, with nothing at stake
	# (build 81: only on the tabs that change how it drives; paint, stickers and info don't)
	if garage_tab in ["upgrades", "tuning"]:
		r2.add_child(UI.button("Test drive", _test_drive_pick, false, 150, 44))
	# Stunt Park (build 117): the ramps, jumps and Only Up climb, in this car, from any tab
	r2.add_child(UI.button("Stunt Park", func(): game.start_stunt(), false, 140, 44))
	# Off-Road Playground (build 160): the wild map, in this car
	r2.add_child(UI.button("Off-Road", func(): game.start_offroad(), false, 130, 44))
	r2.add_child(UI.button("Inspect", _start_inspect, false, 120, 44))
	top.add_child(r2)
	# left: the open tab's settings
	var p := UI.panel(Vector4(24, 18, 24, 18), UI.PANEL, 20)
	p.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	p.offset_top = 118
	p.offset_bottom = -(GARAGE_STRIP_H + 10)
	p.offset_right = 560
	p.custom_minimum_size = Vector2(560, 0)
	content.add_child(p)
	_enter(p)
	# (build 139) the tab scrolls above a Save bar that stays put at the panel's foot
	var pv := UI.vbox(10)
	p.add_child(pv)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(sc)
	_page_sc = sc
	_fold_rows = []
	_bar_extra = null
	if garage_tab != "info":
		pv.add_child(_save_bar(id))
	var v := UI.vbox(14)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	# make on its own line so the model's name fits beside the badges
	var nv := UI.vbox(0)
	v.add_child(nv)
	nv.add_child(UI.label(b.make, 15, UI.MUTED, UI.body(600)))
	var nh := UI.hbox(12)
	var model: String = b.name.trim_prefix(b.make + " ")
	var nm := UI.heading(model, 30 if model.length() <= 14 else 24)
	nm.clip_text = true
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nh.add_child(nm)
	nh.add_child(UI.class_badge(game.cls(id), game.pi(id), 18))
	nh.add_child(UI.rarity_tag(game.rarity(id), 13))
	nh.add_child(UI.use_tag(game.car_tag(id), 13))
	nv.add_child(nh)
	var dmg: float = game.damage_level(id)
	if dmg > 0.01:
		var rh := UI.hbox(10)
		rh.add_child(UI.label("Damage %d%%" % int(dmg * 100), 16, UI.BAD, UI.body(600)))
		rh.add_child(UI.spacer(0, 0, true))
		rh.add_child(UI.button("Repair  $" + GameS.fmt_money(game.repair_cost(id)), func():
			if game.repair(id):
				get_node("/root/Sfx").ui("car", "air_pump", -6.0)
				_toast("Repaired")
				_go("garage")
			else:
				_toast("Not enough credits"), true, 0, 44))
		v.add_child(rh)
	match garage_tab:
		"upgrades":
			_upgrades(v, id)
		"tuning":
			_tuning(v, id)
		"paint":
			_paint(v, id)
		"wheels":
			_rims(v, id)
		"decals":
			_decals(v, id)
		"info":
			_info(v, id)


## Rims (update 89): every distinct wheel in the lineup, for any car. Tap one to see it on the car;
## buying it fits it, and once bought for this car it can be swapped back and forth for free.
func _rims(v: VBoxContainer, id: String) -> void:
	var fitted: String = game.rim(id)
	var shown := [rim_pick if rim_pick != "" else fitted]
	var name_l := UI.label("", 18, UI.TEXT, UI.body(600))
	name_l.clip_text = true
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var note := UI.label("", 14, UI.MUTED)
	# (build 139) Buy and fit sits in the Save bar at the foot of the panel, not up here, so a rim
	# picked far down the list is bought without scrolling back; owned rims fit on a tap
	var act: Button = _bar_extra if _bar_extra != null else UI.button("", func(): pass, true, 190, 46)
	var top := UI.hbox(10)
	top.add_child(name_l)
	v.add_child(top)
	v.add_child(note)
	var names := ["All"]
	for r in 5:
		names.append(UI.rarity(r).name)
	var rr := _choice_row("Rarity", names, rim_filter + 1, func(k: int):
		rim_filter = k - 1
		_go("garage"))
	# polish (update 94+): the full-width label made this row wider than the garage panel, so the
	# panel grew and jumped sideways on the Wheels tab
	(rr.get_child(0) as Control).custom_minimum_size.x = 60
	v.add_child(rr)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var atlas: Texture2D = load("res://assets/ui/rims_atlas.png")
	var cards := []
	var refresh := func():
		var r: String = shown[0]
		var own := r == "" or r == id
		name_l.text = "Factory wheels" if own else "%s rims" % game.base(r).name
		var have: bool = game.has_rim(id, r)
		if r == game.rim(id) or (own and game.rim(id) == ""):
			note.text = "Fitted to this car."
			act.visible = false
		elif have:
			note.text = "Bought for this car, so swapping back is free."
			act.text = "Fit"
			act.visible = true
			act.disabled = false
		else:
			note.text = "Preview. Buy it below to fit it. Sized to its own wheels, so handling doesn't change."
			act.text = "Buy and fit  $" + GameS.fmt_money(CarRims.price(r))
			act.visible = true
			act.disabled = game.money() < CarRims.price(r)
		for c in cards:
			c[0].queue_redraw()
			c[0].text = _rim_tag(id, c[1])
	act.pressed.connect(func():
		var r: String = shown[0]
		var was_have: bool = game.has_rim(id, r)
		if game.fit_rim(id, r):
			get_node("/root/Sfx").ui("car", "air_pump", -6.0)
			if not was_have:
				_toast("Bought. Tap Save to keep it fitted.")
				_refresh_money()
			rim_pick = ""
			_rim_show(id, game.rim(id))
			refresh.call()
		else:
			_toast("Not enough credits"))
	var list: Array = [{"car": "", "price": 0}]
	var idx := {}
	var all: Array = CarRims.all()
	for i in all.size():
		idx[str(all[i].car)] = i
		if str(all[i].car) == id:
			continue
		if rim_filter >= 0 and game.rarity(str(all[i].car)) != rim_filter:
			continue
		list.append(all[i])
	for r in list:
		var rid: String = str(r.car)
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 98)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 13)
		b.text = _rim_tag(id, rid)
		var tex_id: String = rid if rid != "" else (id if idx.has(id) else "")
		if tex_id != "" and atlas:
			var at := AtlasTexture.new()
			at.atlas = atlas
			var n: int = idx[tex_id]
			at.region = Rect2((n % 16) * 96, (n / 16) * 96, 96, 96)
			b.icon = at
		UI.rarity_paint(b, game.rarity(rid) if rid != "" else game.rarity(id), false, 10)
		b.draw.connect(func():
			if shown[0] == rid or (rid == "" and shown[0] == id):
				b.draw_rect(Rect2(Vector2(1, 1), b.size - Vector2(2, 2)), UI.TEXT, false, 2.0))
		b.pressed.connect(func():
			UI._click()
			shown[0] = rid
			if game.has_rim(id, rid):
				# factory or already bought: on at once (free); the Save bar keeps it
				game.fit_rim(id, rid)
				rim_pick = ""
				_rim_show(id, game.rim(id))
			else:
				rim_pick = rid
				_rim_show(id, rid)
			refresh.call())
		cards.append([b, rid])
		grid.add_child(b)
	refresh.call()
	v.add_child(UI.label("%d rims, one from every car in the game. Rims are only for looks." % (all.size()), 14, UI.MUTED))


func _rim_tag(id: String, rid: String) -> String:
	if rid == "" or rid == id:
		return "Factory"
	if game.rim(id) == rid:
		return "Fitted"
	if game.has_rim(id, rid):
		return "Owned"
	return "$" + GameS.fmt_money(CarRims.price(rid))


## Put a rim on the car on show (the factory wheels for "").
func _rim_show(id: String, rid: String) -> void:
	if show_inst == null or not is_instance_valid(show_inst) or show_id != id:
		return
	if str(show_inst.get_meta("rim", "")) == rid:
		return
	show_inst.set_meta("rim", rid)
	var base: Dictionary = game.base(id)
	CarRims.apply_static(show_inst, base, game.base(rid) if rid != "" and rid != id else {})
	_camber_vis(show_inst, id)
	CarGlow.apply(show_inst, base.dims, game.glow(id))


# ------------------------------------------------------------------ save bar (build 139)
## Jesse: "we need a save button on all of the tabs so we know for sure that the customization
## stuck". Changes show on the car at once but are kept only on Save (game.edit_*); Discard puts
## the car back as last saved. On Wheels the bar also carries Buy and fit, so a rim picked far
## down the list is bought without scrolling back up.
var _bar_extra: Button = null


func _save_bar(id: String) -> Control:
	var bar := UI.vbox(8)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.08)
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(line)
	var h := UI.hbox(10)
	bar.add_child(h)
	var st := UI.label("", 15, UI.GOOD, UI.body(600))
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	st.clip_text = true
	h.add_child(st)
	_bar_extra = UI.button("", func(): pass, true, 0, 50)
	_bar_extra.visible = false
	_bar_extra.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_bar_extra)
	var disc := UI.button("Discard", func():
		UI._click()
		game.edit_discard()
		rim_pick = ""
		_relook(id)
		_toast("Changes discarded")
		_go("garage"), false, 120, 50)
	h.add_child(disc)
	var sv := UI.button("Save", func(): pass, true, 140, 50)
	h.add_child(sv)
	var extra := _bar_extra
	var refresh := func():
		if not is_instance_valid(st):
			return
		var pend: bool = game.edit_pending()
		st.visible = not extra.visible
		st.text = "Unsaved changes" if pend else ("Parts are saved when bought" if garage_tab == "upgrades" else "All changes saved")
		st.add_theme_color_override("font_color", UI.GOLD if pend else UI.GOOD)
		disc.visible = pend
		sv.disabled = not pend
		sv.text = "Save" if pend else "Saved"
	sv.pressed.connect(func():
		UI._click()
		game.edit_commit()
		get_node("/root/Sfx").ui("car", "air_pump", -10.0)
		_toast("Saved to the %s" % game.base(id).name)
		refresh.call())
	var t := Timer.new()
	t.wait_time = 0.15
	t.autostart = true
	t.timeout.connect(refresh)
	bar.add_child(t)
	refresh.call()
	return bar


## Leaving the garage (or switching car) with unsaved changes: save, discard or stay.
func _ask_save(then: Callable) -> void:
	var eid: String = game.edit_id
	var mv := _modal(520)
	mv.add_child(UI.heading("Save your changes?", 34))
	var l := UI.label("You changed the %s. Save keeps the changes; Discard puts it back as it was." % game.base(eid).name, 16, UI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(456, 0)
	mv.add_child(l)
	var bh := UI.hbox(10)
	bh.alignment = BoxContainer.ALIGNMENT_END
	bh.add_child(UI.button("Keep editing", _close_modal, false, 160))
	bh.add_child(UI.button("Discard", func():
		game.edit_discard()
		rim_pick = ""
		_relook(eid)
		_close_modal()
		then.call(), false, 120))
	bh.add_child(UI.button("Save", func():
		game.edit_commit()
		_toast("Saved to the %s" % game.base(eid).name)
		_close_modal()
		then.call(), true, 130))
	mv.add_child(bh)


## The car on show back to its saved looks (after a discard).
func _relook(id: String) -> void:
	if show_inst == null or not is_instance_valid(show_inst) or show_id != id:
		return
	CarPaint.apply(show_inst)
	CarPaint.repaint(show_inst, id, game.paint(id))
	CarDecals.apply(show_inst, game.decals(id))
	CarDecals.ride_visual(show_inst, game.ride(id))
	show_inst.set_meta("rim", "-")
	_rim_show(id, game.rim(id))


# ------------------------------------------------------------------ fold rows (build 139)
## Jesse: "when having to scroll down on the sliders, you accidentally press the slider to a
## different spot". A row is one line (name and value) until tapped; open it shows a slider with
## - and + steps either side, and tapping the line again closes it. One row is open at a time, and
## the slider moves only when dragged by its knob, never on a tap or swipe across its track.
var _fold_open := ""     # the open row's key, kept while the page rebuilds
var _fold_rows: Array = []   # [key, body, paint_head] on the page now


func _fold_row(key: String, title: String, lo: float, hi: float, step: float, val: float, fmt: Callable, hint: String, on_change: Callable, bstep := 0.0) -> Control:
	var box := UI.vbox(6)
	var head := Button.new()
	head.custom_minimum_size = Vector2(0, 58)
	head.focus_mode = Control.FOCUS_ALL
	var row := UI.hbox(10)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 16
	row.offset_right = -44
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tl := UI.label(title, 16, UI.TEXT, UI.body(600))
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl.clip_text = true
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tl)
	var vl := UI.label(str(fmt.call(val)), 18, UI.TEXT, UI.display(600))
	vl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(vl)
	head.add_child(row)
	box.add_child(head)
	var body := UI.vbox(6)
	var sh := UI.hbox(8)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.scrollable = false
	s.custom_minimum_size = Vector2(0, 52)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bs := bstep if bstep > 0.0 else step
	var minus := UI.button("-", func():
		UI._click()
		s.value = clampf(s.value - bs, lo, hi), false, 64, 52)
	var plus := UI.button("+", func():
		UI._click()
		s.value = clampf(s.value + bs, lo, hi), false, 64, 52)
	for b in [minus, plus]:
		b.add_theme_font_size_override("font_size", 26)
	sh.add_child(minus)
	sh.add_child(s)
	sh.add_child(plus)
	body.add_child(sh)
	# a press away from the knob does nothing, so a thumb landing on the track while scrolling
	# can't throw the value across
	s.gui_input.connect(func(ev: InputEvent):
		var press: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or (ev is InputEventScreenTouch and ev.pressed)
		if press:
			var gw := 32.0
			var gi = s.get_theme_icon("grabber")
			if gi:
				gw = float(gi.get_width())
			var k := (s.value - lo) / maxf(hi - lo, 0.0001)
			var gx := gw * 0.5 + k * (s.size.x - gw)
			if absf(ev.position.x - gx) > maxf(gw, 44.0):
				s.accept_event())
	if hint != "":
		var hl := UI.label(hint, 13, UI.MUTED)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hl.custom_minimum_size = Vector2(300, 0)
		body.add_child(hl)
	body.add_child(UI.spacer(0, 4))
	box.add_child(body)
	s.value_changed.connect(func(x):
		vl.text = str(fmt.call(x))
		on_change.call(x))
	var paint_head := func(open: bool):
		UI.paint(head, open, Color(1, 1, 1, 0.1), 12, Vector4(0, 0, 0, 0), UI.TEXT, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.07), UI.TEXT)
		head.set_meta("open", open)
		head.queue_redraw()
	head.draw.connect(func():
		# a chevron at the right: down when closed, up when open
		var c := Vector2(head.size.x - 24, head.size.y * 0.5)
		var d := -1.0 if head.get_meta("open", false) else 1.0
		head.draw_polyline(PackedVector2Array([c + Vector2(-7, -3.5 * d), c + Vector2(0, 3.5 * d), c + Vector2(7, -3.5 * d)]), UI.MUTED, 2.0, true))
	var open := _fold_open == key
	body.visible = open
	paint_head.call(open)
	_fold_rows.append([key, body, paint_head])
	head.pressed.connect(func():
		UI._click()
		var now := not body.visible
		_fold_open = key if now else ""
		for r in _fold_rows:
			var o: bool = now and r[0] == key
			if is_instance_valid(r[1]):
				r[1].visible = o
				r[2].call(o)
		if now and is_instance_valid(_page_sc):
			(func():
				await get_tree().process_frame
				if is_instance_valid(_page_sc) and is_instance_valid(body):
					_page_sc.ensure_control_visible(body)).call())
	return box


## Pick a circuit for the test drive. Day, dry, the normal way round, no opponents.
func _test_drive_pick() -> void:
	var mv := _modal(560)
	mv.add_child(UI.heading("Test drive", 34))
	var ml := UI.label("Drive the %s alone, as long as you like. No money, damage, records or stats change. Switch presets from the pause menu." % game.base(game.current()).name, 15, UI.MUTED)
	ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ml.custom_minimum_size = Vector2(496, 0)
	mv.add_child(ml)
	# Stunt Park (build 117) heads the list: a lot of ramps and jumps rather than a circuit
	var sp := UI.button("Stunt Park  ·  ramps, jumps and the Only Up climb", func():
		_close_modal()
		game.start_stunt(), true, 496, 56)
	mv.add_child(sp)
	# Off-Road Playground (build 160): the wild map, right under it
	mv.add_child(UI.button("Off-Road Playground  ·  forests, rivers, mesas and dunes", func():
		_close_modal()
		game.start_offroad(), false, 496, 56))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	for tid in GameS.TRACK_IDS:
		var b := Button.new()
		b.text = game.tracks[tid].name
		b.custom_minimum_size = Vector2(243, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t_id: String = tid
		b.pressed.connect(func():
			UI._click()
			_close_modal()
			game.start_test(t_id))
		g.add_child(b)
	mv.add_child(g)
	var ch := UI.hbox(10)
	ch.alignment = BoxContainer.ALIGNMENT_END
	ch.add_child(UI.button("Cancel", _close_modal, false, 140, 44))
	mv.add_child(ch)


func _thumb_button(id: String, selected: bool, cb: Callable) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(140, 84)
	UI.rarity_paint(b, game.rarity(id), selected, 12)
	b.add_child(UI.rarity_glow(game.rarity(id)))
	var tr := TextureRect.new()
	tr.texture = _thumb(id)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	var badge := UI.label(game.cls(id).id + " " + str(game.pi(id)), 12, game.cls(id).color, UI.display(700))
	badge.position = Vector2(8, 4)
	b.add_child(badge)
	b.pressed.connect(func():
		UI._click()
		cb.call())
	return b


## One of your cars in the garage strip (update 101), drawn like a dealer card: its rarity, its
## picture, its name and class, and which one you're driving.
func _garage_card(id: String, sel: bool) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(150, 112)
	var rar: int = game.rarity(id)
	UI.rarity_paint(b, rar, sel, 14)
	b.add_child(UI.rarity_glow(rar))
	var tr := TextureRect.new()
	tr.texture = _thumb(id)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = Vector2(6, 8)
	tr.size = Vector2(138, 64)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	var base: Dictionary = game.base(id)
	var nm := UI.label(str(base.name).trim_prefix(str(base.make) + " "), 13, UI.TEXT, UI.body(600))
	nm.position = Vector2(10, 70)
	nm.size = Vector2(132, 18)
	nm.clip_text = true
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(nm)
	var c: Dictionary = game.cls(id)
	var pl := UI.label("%s %d" % [c.id, game.pi(id)], 13, c.color, UI.display(700))
	pl.position = Vector2(10, 88)
	pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pl)
	if sel:
		var dl := UI.label("DRIVING", 11, UI.GOOD, UI.display(700), HORIZONTAL_ALIGNMENT_RIGHT)
		dl.position = Vector2(70, 90)
		dl.size = Vector2(70, 16)
		dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(dl)
	b.set_meta("car", id)
	b.pressed.connect(func():
		UI._click()
		if game.current() != id:
			if game.edit_pending():
				_ask_save(func():
					game.set_current(id)
					_go("garage"))
				return
			game.set_current(id)
		_go("garage"))
	return b


## One of your cars that fits an event, as a picture card to switch to with a tap (update 55,
## Jesse: the career card offered the car as plain text). The car's picture, its name, and its
## class and PI, all in one button.
func _fit_card(id: String, cb: Callable) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(196, 128)
	b.clip_contents = true
	UI.rarity_paint(b, game.rarity(id), false, 12)
	b.add_child(UI.rarity_glow(game.rarity(id)))
	var tr := TextureRect.new()
	tr.texture = _thumb(id)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	# the thumbnails have air round the car: draw larger, above the name row
	tr.offset_left = -16
	tr.offset_right = 16
	tr.offset_top = -18
	tr.offset_bottom = -26
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	var badge := UI.class_badge(game.cls(id), game.pi(id), 13)
	badge.position = Vector2(8, 6)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(badge)
	var ut := UI.use_tag(game.car_tag(id), 10)
	ut.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	ut.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ut.offset_right = -8
	ut.offset_top = 7
	b.add_child(ut)
	var bs: Dictionary = game.base(id)
	var nl := UI.label(str(bs.name).trim_prefix(str(bs.get("make", "")) + " "), 14, UI.TEXT, UI.body(600))
	nl.clip_text = true
	nl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nl.offset_left = 10
	nl.offset_right = -10
	nl.offset_top = -28
	nl.offset_bottom = -6
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(nl)
	b.tooltip_text = "Drive the " + str(bs.name)
	b.pressed.connect(func():
		UI._click()
		cb.call())
	return b


## A row of fit cards that scrolls sideways when there are more than fit the panel.
func _fit_strip(ids: Array, cb: Callable) -> Control:
	var strip := ScrollContainer.new()
	strip.custom_minimum_size = Vector2(0, 136)
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var sh := UI.hbox(10)
	strip.add_child(sh)
	for fid in ids:
		var id: String = fid
		sh.add_child(_fit_card(id, func(): cb.call(id)))
	return strip


func _thumb(id: String) -> Texture2D:
	var p := "res://assets/thumbs/%s.png" % id
	return load(p) if ResourceLoader.exists(p) else null


func _upgrades(v: VBoxContainer, id: String) -> void:
	var price: int = game.price(id)
	var cur_pi: int = game.pi(id)
	var cls_now: Dictionary = game.cls(id)
	var q_now: float = game.drag_time(id, 402.34).x
	for cat in Perf.UPGRADES:
		var u: Dictionary = Perf.UPGRADES[cat]
		var lv: int = game.upgrade_level(id, cat)
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 14, 0, Vector4(16, 12, 14, 12)))
		var h := UI.hbox(12)
		row.add_child(h)
		var lvv := UI.vbox(2)
		lvv.custom_minimum_size = Vector2(150, 0)
		lvv.add_child(UI.label(u.name, 19, UI.TEXT, UI.display(700)))
		var pips := Control.new()
		pips.custom_minimum_size = Vector2(120, 6)
		pips.draw.connect(func():
			for k in 3:
				pips.draw_rect(Rect2(k * 40, 0, 34, 3), UI.ACCENT if k < lv else Color(1, 1, 1, 0.12)))
		lvv.add_child(pips)
		lvv.add_child(UI.label(u.levels[lv], 13, UI.MUTED))
		h.add_child(lvv)
		h.add_child(UI.spacer(0, 0, true))
		if lv < 3:
			var cost := Perf.upgrade_cost(price, cat, lv + 1)
			var up: Dictionary = game.entry(id).get("upgrades", {}).duplicate()
			up[cat] = lv + 1
			var new_pi: int = game.pi_with(id, up)
			var nc := Perf.pi_class(new_pi)
			var info := UI.vbox(0)
			info.add_child(UI.label(u.levels[lv + 1], 14, UI.TEXT, UI.body(600), HORIZONTAL_ALIGNMENT_RIGHT))
			# build 137: a part that doesn't move the rating says so, rather than "PI 305 → 305"
			var pil := UI.label(("PI stays %d" % cur_pi) if new_pi == cur_pi else "PI %d → %d%s" % [cur_pi, new_pi, (", class " + nc.id) if nc.id != cls_now.id else ""], 12, UI.GOLD if nc.id != cls_now.id else UI.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT)
			info.add_child(pil)
			# what it does down a drag strip (update 96): PI is lap pace, so grip parts raise it
			# without making the car any quicker in a straight line
			var dq: float = game.drag_time_with(id, up, 402.34).x - q_now
			var qtxt := "Quarter mile: no change" if absf(dq) < 0.02 else ("Quarter mile %+.2f s" % dq)
			info.add_child(UI.label(qtxt, 12, UI.GOOD if dq <= -0.02 else (UI.BAD if dq >= 0.02 else UI.MUTED), null, HORIZONTAL_ALIGNMENT_RIGHT))
			h.add_child(info)
			var c = cat
			var bb := UI.button("$" + GameS.fmt_money(cost), func():
				if game.upgrade(id, c):
					get_node("/root/Sfx").ui("others", "impact_wrench_01", -6.0)
					_toast("%s upgraded" % u.name)
					_go("garage")
				else:
					_toast("Not enough credits"), false, 120, 46)
			bb.disabled = game.money() < cost
			h.add_child(bb)
		else:
			h.add_child(UI.caps("Maxed", 12, UI.GOOD))
		if lv > 0:
			var c2 = cat
			var rb := UI.button("−", func():
				game.downgrade(id, c2)
				_go("garage"), false, 46, 46)
			rb.tooltip_text = "Fit the previous part (no refund)"
			h.add_child(rb)
		v.add_child(row)
	v.add_child(UI.label("Removing a part is free but gives no refund. Parts never take a car out of its class.", 12, UI.MUTED))


## Respray: a swatch grid and the finish. Free, and shown on the car straight away.
func _paint(v: VBoxContainer, id: String) -> void:
	if not CarPaint.can_paint(id):
		v.add_child(UI.label("This car keeps its factory livery.", 16, UI.MUTED))
		_neon(v, id)
		return
	var cur: Dictionary = game.paint(id)
	var name_l := UI.label(CarPaint.colour_name(str(cur.c)), 18, UI.TEXT, UI.body(600))
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var swatches := []
	var key: Array = CarPaint.keys()[id].key
	for p in CarPaint.PALETTE:
		var hex: String = p[1]
		var col := Color(hex) if hex != "" else Color(key[0], key[1], key[2])
		var b := Button.new()
		b.custom_minimum_size = Vector2(52, 52)
		b.tooltip_text = p[0]
		b.focus_mode = Control.FOCUS_ALL
		var sel := [str(cur.c) == hex]
		b.draw.connect(func():
			var r := Rect2(Vector2(6, 6), b.size - Vector2(12, 12))
			b.draw_rect(r, col)
			b.draw_rect(r, Color(1, 1, 1, 0.18), false, 1.0)
			if hex == "":
				# factory: a small diagonal mark
				b.draw_line(r.position + Vector2(r.size.x - 12, r.size.y - 4), r.position + Vector2(r.size.x - 4, r.size.y - 12), Color(1, 1, 1, 0.8), 2.0)
			if sel[0]:
				b.draw_rect(Rect2(Vector2(1, 1), b.size - Vector2(2, 2)), UI.TEXT, false, 2.0)
			elif b.has_focus():
				b.draw_rect(Rect2(Vector2(1, 1), b.size - Vector2(2, 2)), UI.ACCENT, false, 2.0))
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		swatches.append([b, sel])
		b.pressed.connect(func():
			UI._click()
			for sw in swatches:
				sw[1][0] = false
				sw[0].queue_redraw()
			sel[0] = true
			b.queue_redraw()
			var f: String = game.paint(id).f
			game.set_paint(id, hex, f)
			name_l.text = p[0]
			_respray(id))
		b.focus_entered.connect(b.queue_redraw)
		b.focus_exited.connect(b.queue_redraw)
		grid.add_child(b)
	var top := UI.hbox(10)
	top.add_child(UI.label("Colour", 16, UI.MUTED, UI.body(500)))
	top.add_child(name_l)
	v.add_child(top)
	v.add_child(grid)
	v.add_child(UI.spacer(0, 4))
	var fi := 0
	for i in CarPaint.FINISHES.size():
		if CarPaint.FINISHES[i][0] == str(cur.f):
			fi = i
	var names := []
	for f in CarPaint.FINISHES:
		names.append(f[1])
	v.add_child(_choice_row("Finish", names, fi, func(k: int):
		game.set_paint(id, str(game.paint(id).c), CarPaint.FINISHES[k][0])
		_respray(id)))
	v.add_child(UI.label("Resprays are free and you can change back any time.", 14, UI.MUTED))
	_neon(v, id)


## Neon underglow and the nitrous flame colour (build 82): free looks, shown on the car at once.
func _neon(v: VBoxContainer, id: String) -> void:
	v.add_child(UI.spacer(0, 6))
	var gl := UI.label(CarGlow.colour_name(CarGlow.GLOW, game.glow(id)), 18, UI.TEXT, UI.body(600))
	var gt := UI.hbox(10)
	gt.add_child(UI.label("Neon underglow", 16, UI.MUTED, UI.body(500)))
	gt.add_child(gl)
	v.add_child(gt)
	v.add_child(_swatches(CarGlow.GLOW, game.glow(id), func(hx: String, nm: String):
		game.set_glow(id, hx)
		gl.text = nm
		if show_inst and is_instance_valid(show_inst) and show_id == id:
			CarGlow.apply(show_inst, game.base(id).dims, hx)))
	v.add_child(UI.spacer(0, 4))
	var fl := UI.label(CarGlow.colour_name(CarGlow.FLAME, game.flame(id)), 18, UI.TEXT, UI.body(600))
	var ft := UI.hbox(10)
	ft.add_child(UI.label("Nitrous flame", 16, UI.MUTED, UI.body(500)))
	ft.add_child(fl)
	v.add_child(ft)
	v.add_child(_swatches(CarGlow.FLAME, game.flame(id), func(hx: String, nm: String):
		game.set_flame(id, hx)
		fl.text = nm
		_flame_preview(id)))
	var nl := UI.label("Tap N2O in a race for a short boost. You get a bottle at the start and a new one each lap.", 14, UI.MUTED)
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nl.custom_minimum_size = Vector2(300, 0)
	v.add_child(nl)


## A row of colour swatches; `list` holds [hex, name] pairs, "" drawn as Off.
func _swatches(list: Array, cur: String, pick: Callable) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var all := []
	for p in list:
		var hex: String = p[0]
		var b := Button.new()
		b.custom_minimum_size = Vector2(52, 52)
		b.tooltip_text = p[1]
		b.focus_mode = Control.FOCUS_ALL
		var sel := [cur == hex]
		b.draw.connect(func():
			var r := Rect2(Vector2(6, 6), b.size - Vector2(12, 12))
			if hex == "":
				b.draw_rect(r, Color(0.08, 0.08, 0.1))
				b.draw_line(r.position + Vector2(6, r.size.y - 6), r.position + Vector2(r.size.x - 6, 6), Color(1, 1, 1, 0.55), 2.0)
			else:
				var col := Color(hex)
				b.draw_rect(r, Color(col, 0.28))
				b.draw_rect(r.grow(-7), col)
			b.draw_rect(r, Color(1, 1, 1, 0.18), false, 1.0)
			if sel[0]:
				b.draw_rect(Rect2(Vector2(1, 1), b.size - Vector2(2, 2)), UI.TEXT, false, 2.0)
			elif b.has_focus():
				b.draw_rect(Rect2(Vector2(1, 1), b.size - Vector2(2, 2)), UI.ACCENT, false, 2.0))
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		all.append([b, sel])
		var nm: String = p[1]
		b.pressed.connect(func():
			UI._click()
			for sw in all:
				sw[1][0] = false
				sw[0].queue_redraw()
			sel[0] = true
			b.queue_redraw()
			pick.call(hex, nm))
		b.focus_entered.connect(b.queue_redraw)
		b.focus_exited.connect(b.queue_redraw)
		grid.add_child(b)
	return grid


## The flames out of the back of the car on show, for a moment, in its colour.
func _flame_preview(id: String) -> void:
	if show_inst == null or not is_instance_valid(show_inst) or show_id != id:
		return
	var fx = show_inst.get_node_or_null("NosFx")
	if fx == null:
		var b: Dictionary = game.base(id)
		fx = preload("res://scripts/nos_fx.gd").new()
		fx.name = "NosFx"
		fx.build(b.dims, str(b.get("type", "")) in ["suv", "truck", "truck_classic", "trophy_truck", "ev_truck", "van", "crawler"])
		show_inst.add_child(fx)
	fx.set_colour(game.flame(id))
	fx.preview(1.6)


# ------------------------------------------------------------------ decals (build 13)
var decal_sel := -1        # which sticker on the car is being placed
var decal_pick := false    # choosing a new sticker
var decal_group := "words"
const DECAL_GROUPS := [["words", "Words"], ["swoosh", "Flames"], ["icons", "Icons"]]


func _decal_count(arr: Array) -> int:
	var n := 0
	for e in arr:
		n += 2 if e.side == "both" else 1
	return n


func _decals(v: VBoxContainer, id: String) -> void:
	var arr: Array = game.decals(id).duplicate(true)
	if decal_pick:
		_decal_picker(v, id, arr)
		return
	var used := _decal_count(arr)
	var top := UI.hbox(10)
	top.add_child(UI.label("Stickers", 16, UI.MUTED, UI.body(500)))
	top.add_child(UI.label("%d of %d" % [used, CarDecals.MAX_NODES], 16, UI.TEXT, UI.body(600)))
	top.add_child(UI.spacer(0, 0, true))
	var add := UI.button("Add sticker", func():
		decal_pick = true
		_go("garage"), true, 170, 44)
	add.disabled = used >= CarDecals.MAX_NODES
	top.add_child(add)
	v.add_child(top)
	if arr.is_empty():
		var dl := UI.label("Put up to %d stickers on your car: words, flames and icons, placed and sized where you like." % CarDecals.MAX_NODES, 15, UI.MUTED)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size = Vector2(300, 0)
		v.add_child(dl)
		return
	if decal_sel >= arr.size():
		decal_sel = arr.size() - 1
	if decal_sel < 0:
		decal_sel = 0
	var strip := HFlowContainer.new()
	strip.add_theme_constant_override("h_separation", 8)
	strip.add_theme_constant_override("v_separation", 8)
	for i in arr.size():
		var k := i
		strip.add_child(_decal_button(str(arr[i].t), i == decal_sel, func():
			decal_sel = k
			_go("garage")))
	v.add_child(strip)
	_decal_editor(v, id, arr)


func _decal_button(did: String, selected: bool, cb: Callable, w := 92.0, h := 70.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_ALL
	UI.paint(b, selected, Color(1, 1, 1, 0.08), 12, Vector4(0, 0, 0, 0), UI.TEXT, Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), UI.MUTED, UI.ACCENT)
	var tr := TextureRect.new()
	tr.texture = CarDecals.texture(did)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.offset_left = 6
	tr.offset_top = 6
	tr.offset_right = -6
	tr.offset_bottom = -6
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	b.pressed.connect(func():
		UI._click()
		cb.call())
	return b


func _decal_picker(v: VBoxContainer, id: String, arr: Array) -> void:
	var top := UI.hbox(10)
	top.add_child(UI.label("Pick a sticker", 18, UI.TEXT, UI.body(600)))
	top.add_child(UI.spacer(0, 0, true))
	top.add_child(UI.button("Cancel", func():
		decal_pick = false
		_go("garage"), false, 120, 40))
	v.add_child(top)
	var gi := 0
	var names := []
	for i in DECAL_GROUPS.size():
		names.append(DECAL_GROUPS[i][1])
		if DECAL_GROUPS[i][0] == decal_group:
			gi = i
	v.add_child(_choice_row("Style", names, gi, func(k: int):
		decal_group = DECAL_GROUPS[k][0]
		_go("garage")))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for e in CarDecals.list():
		if str(e.g) != decal_group:
			continue
		var did := str(e.id)
		grid.add_child(_decal_button(did, false, func():
			var ne := CarDecals.default_entry(did)
			if _decal_count(arr) + 2 > CarDecals.MAX_NODES:
				ne.side = "right"
			arr.append(ne)
			game.set_decals(id, arr)
			decal_sel = arr.size() - 1
			decal_pick = false
			_restick(id)
			_go("garage"), 94, 74))
	v.add_child(grid)


func _decal_editor(v: VBoxContainer, id: String, arr: Array) -> void:
	var e: Dictionary = arr[decal_sel]
	# side: a 4 x 2 block of choices
	var sides := GridContainer.new()
	sides.columns = 4
	sides.add_theme_constant_override("h_separation", 6)
	sides.add_theme_constant_override("v_separation", 6)
	var side_btns := []
	var others := _decal_count(arr) - (2 if e.side == "both" else 1)
	for sd in CarDecals.SIDES:
		var b := Button.new()
		b.text = sd[1]
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.paint(b, e.side == sd[0], UI.CTA, 9, Vector4(12, 4, 12, 4), UI.CTA_TEXT)
		var key: String = sd[0]
		b.disabled = key == "both" and others + 2 > CarDecals.MAX_NODES
		b.pressed.connect(func():
			UI._click()
			arr[decal_sel].side = key
			game.set_decals(id, arr)
			_restick(id)
			_go("garage"))
		side_btns.append(b)
		sides.add_child(b)
	var sh := UI.hbox(12)
	var sl := UI.label("Side", 16, UI.MUTED, UI.body(500))
	sl.custom_minimum_size = Vector2(90, 0)
	sh.add_child(sl)
	sides.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(sides)
	v.add_child(sh)
	var top_side: bool = e.side in ["roof", "hood"]
	var rows := [
		["x", "Rear to front" if e.side in ["both", "left", "right", "roof", "hood"] else "Left to right", -1.0, 1.0, 0.02],
		["y", "Left to right" if top_side else "Low to high", -1.0, 1.0, 0.02],
		["s", "Size", CarDecals.SIZE_MIN, CarDecals.SIZE_MAX, 0.02],
		["r", "Rotation", -180.0, 180.0, 1.0],
	]
	# (build 139) folding rows like the tuning tab; rotation steps 5 degrees on - and +
	for r in rows:
		var key: String = r[0]
		var show := func(x: float) -> String:
			match key:
				"s":
					return "%d cm" % int(round(x * 100.0))
				"r":
					return "%d°" % int(round(x))
			return "%+d" % int(round(x * 100.0))
		v.add_child(_fold_row("decal_" + key, r[1], r[2], r[3], r[4], float(e[key]), show, "", func(x):
			arr[decal_sel][key] = x
			game.set_decals(id, arr)
			# move the sticker in place while the finger drags; rebuild only if that cannot be done
			if show_inst == null or not is_instance_valid(show_inst) or show_id != id or not CarDecals.move(show_inst, game.decals(id), decal_sel):
				_restick(id), 5.0 if key == "r" else 0.0))
	var bh := UI.hbox(10)
	bh.add_child(UI.button("Centre", func():
		arr[decal_sel].x = 0.0
		arr[decal_sel].y = 0.0
		arr[decal_sel].r = 0.0
		game.set_decals(id, arr)
		_restick(id)
		_go("garage"), false, 130, 44))
	bh.add_child(UI.spacer(0, 0, true))
	bh.add_child(UI.button("Remove sticker", func():
		arr.remove_at(decal_sel)
		decal_sel = mini(decal_sel, arr.size() - 1)
		game.set_decals(id, arr)
		_restick(id)
		_go("garage"), false, 190, 44))
	v.add_child(bh)
	v.add_child(UI.label("Stickers are free, and they stay with the car.", 14, UI.MUTED))


func _restick(id: String) -> void:
	if show_inst == null or not is_instance_valid(show_inst) or show_id != id:
		return
	CarDecals.apply(show_inst, game.decals(id))


func _respray(id: String) -> void:
	if show_inst == null or not is_instance_valid(show_inst) or show_id != id:
		return
	CarPaint.apply(show_inst)
	CarPaint.repaint(show_inst, id, game.paint(id))
	# a quick sheen across the car so the change reads
	var tw := show_inst.create_tween()
	tw.tween_property(show_inst, "scale", Vector3.ONE * 1.02, 0.12).set_trans(Tween.TRANS_SINE)
	tw.tween_property(show_inst, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_SINE)


func _tuning(v: VBoxContainer, id: String) -> void:
	var sp: Dictionary = game.spec(id, false)
	var tune: Dictionary = game.entry(id).get("tune", {})
	var rows := [
		["final", "Final drive", 0.85, 1.15, tune.get("final", 1.0), "Shorter: harder acceleration. Taller: higher top speed.", func(x): return "%.2f" % (sp.final_drive * x / tune.get("final", 1.0) if tune.get("final", 1.0) != 0 else 0.0)],
		["bias", "Brake bias (front)", 0.5, 0.78, tune.get("bias", game.base(id).brake_bias), "More rear bias rotates the car under braking.", func(x): return "%d%%" % int(x * 100)],
		["arb_f", "Front anti-roll bar", 0.0, 1.0, tune.get("arb_f", game.base(id).arb_f), "Stiffer front: more understeer, sharper response.", func(x): return "%d%%" % int(x * 100)],
		["arb_r", "Rear anti-roll bar", 0.0, 1.0, tune.get("arb_r", game.base(id).arb_r), "Stiffer rear: more rotation, less stable.", func(x): return "%d%%" % int(x * 100)],
		# camber (build 140): degrees, from the car's own stock (Perf.camber_stock)
		["camber_f", "Front camber", Perf.CAMBER_MIN, Perf.CAMBER_MAX, tune.get("camber_f", Perf.camber_stock(game.base(id)).x), "More negative: the front holds more in bends (best near -2.5°) and turns in sharper, but brakes a little worse.", func(x): return "%.1f°" % x],
		["camber_r", "Rear camber", Perf.CAMBER_MIN, Perf.CAMBER_MAX, tune.get("camber_r", Perf.camber_stock(game.base(id)).y), "More negative: the rear holds more in bends, steadier. Closer to 0: more traction out of slow bends and an easier slide.", func(x): return "%.1f°" % x],
		["diff", "Differential lock", 0.0, 1.0, tune.get("diff", game.base(id).lsd if game.base(id).diff == "lsd" else 0.0), "More lock: better traction, more push in slow bends.", func(x): return "%d%%" % int(x * 100)],
		["steer", "Steering lock", 18.0, 40.0, tune.get("steer", game.base(id).steer_lock), "Maximum wheel angle.", func(x): return "%d°" % int(x)],
		["ride", "Ride height", -0.05, 0.05, tune.get("ride", 0.0), "Lower: less body roll and, with wings, more downforce, but it can bottom out over kerbs. Higher: more travel for kerbs and bumps.", func(x): return "Stock" if absf(x) < 0.001 else "%+d mm" % int(round(x * 1000.0))],
	]
	# presets (build 15): one tap sets every slider from the car's own stock values
	var cur := int(tune.get("preset", -1.0)) if tune.has("preset") else (0 if tune.is_empty() or tune.keys() == ["ride"] else -1)
	v.add_child(UI.caps("Presets", 12))
	var pg := GridContainer.new()
	pg.columns = 5   # five presets in a row (build 136: the Rally preset is gone)
	pg.add_theme_constant_override("h_separation", 8)
	pg.add_theme_constant_override("v_separation", 8)
	for i in Perf.PRESETS.size():
		var pb := Button.new()
		pb.text = Perf.PRESETS[i].name
		pb.custom_minimum_size = Vector2(0, 42)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.add_theme_font_size_override("font_size", 15)
		pb.clip_text = true
		UI.paint(pb, i == cur, UI.CTA, 9, Vector4(4, 4, 4, 4), UI.CTA_TEXT, Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.1), UI.TEXT)
		var pi_ := i
		pb.pressed.connect(func():
			UI._click()
			game.save.owned[id].tune = Perf.preset_tune(game.base(id), pi_, game.ride(id))
			game.save_game()
			if show_inst != null and is_instance_valid(show_inst) and show_id == id:
				CarDecals.ride_visual(show_inst, game.ride(id))
				_camber_vis(show_inst, id)
			_go("garage"))
		pg.add_child(pb)
	v.add_child(pg)
	var pdesc := UI.label(Perf.PRESETS[cur].desc if cur >= 0 else "Custom tune. Pick a preset to start again from one.", 14, UI.MUTED)
	pdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pdesc.custom_minimum_size = Vector2(400, 0)
	v.add_child(pdesc)
	# what the preset changes on this car and what that does (build 125: each car has its own)
	var pnote := UI.label(Perf.preset_note(id, cur) if cur > 0 else "", 13, UI.TEXT)
	pnote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pnote.custom_minimum_size = Vector2(400, 0)
	pnote.visible = pnote.text != ""
	v.add_child(pnote)
	v.add_child(UI.spacer(0, 6))
	_tune_slots(v, id)
	v.add_child(UI.spacer(0, 6))
	if game.base(id).cl_a > 0.05 or game.upgrade_level(id, "aero") > 0:
		rows.insert(2, ["aero", "Downforce", 0.5, 1.5, tune.get("aero", 1.0), "More grip in fast bends, less top speed.", func(x): return "%d%%" % int(x * 100)])
	# (build 139) each setting folds: one line until tapped, then a slider with - and + steps
	for r in rows:
		var key: String = r[0]
		var fmt: Callable = r[6]
		var show_fmt := func(x): return fmt.call(x) if key != "final" else "x%.2f" % x
		v.add_child(_fold_row("tune_" + key, r[1], r[2], r[3], (r[3] - r[2]) / 40.0, r[4], show_fmt, r[5], func(x):
			game.set_tune(id, key, x)
			if game.save.owned[id].tune.has("preset") or pdesc.text != "Custom tune. Pick a preset to start again from one.":
				game.save.owned[id].tune.erase("preset")
				pdesc.text = "Custom tune. Pick a preset to start again from one."
				pnote.visible = false
				for pb in pg.get_children():
					UI.paint(pb, false, UI.CTA, 9, Vector4(4, 4, 4, 4), UI.CTA_TEXT, Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.1), UI.TEXT)
			if key == "ride" and show_inst != null and is_instance_valid(show_inst) and show_id == id:
				CarDecals.ride_visual(show_inst, x)
			if key.begins_with("camber") and show_inst != null and show_id == id:
				_camber_vis(show_inst, id)))
	v.add_child(UI.button("Reset tuning", func():
		game.save.owned[id].tune = {}
		game.save_game()
		if show_inst != null and is_instance_valid(show_inst) and show_id == id:
			CarDecals.ride_visual(show_inst, 0.0)
			_camber_vis(show_inst, id)
		_go("garage"), false, 180, 44))


## Saved tunes (build 46): three slots per car. Store keeps the tune on the sliders now; Load puts a
## stored one back (build 139: "Store", so it isn't mistaken for the Save bar). The slot that matches the car's current tune shows as in use.
func _tune_slots(v: VBoxContainer, id: String) -> void:
	v.add_child(UI.caps("Saved tunes", 12))
	var cur: Dictionary = game.entry(id).get("tune", {})
	var slots: Array = game.tune_slots(id)
	var col := UI.vbox(6)
	for i in slots.size():
		var t: Dictionary = slots[i]
		var in_use := not t.is_empty() and JSON.stringify(t.tune) == JSON.stringify(cur)
		# one row a slot (build 81): the three side by side made the garage widen over the car
		var p := UI.panel(Vector4(14, 8, 10, 8), Color(1, 1, 1, 0.08 if in_use else 0.04), 12)
		var h := UI.hbox(10)
		var tag := UI.caps("Slot %d" % (i + 1), 11)
		tag.custom_minimum_size = Vector2(52, 0)
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(tag)
		var nm := UI.label("Empty" if t.is_empty() else str(t.name), 16, UI.MUTED if t.is_empty() else UI.TEXT, UI.body(600))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nm.clip_text = true
		h.add_child(nm)
		if in_use:
			var iu := UI.caps("In use", 11, UI.GOLD)
			iu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(iu)
		var slot := i
		var lb := UI.button("Load", func():
			if game.load_tune_slot(id, slot):
				if show_inst != null and is_instance_valid(show_inst) and show_id == id:
					CarDecals.ride_visual(show_inst, game.ride(id))
					_camber_vis(show_inst, id)
				_toast("Loaded the tune from slot %d." % (slot + 1))
				_go("garage"), false, 84, 38)
		lb.disabled = t.is_empty() or in_use
		h.add_child(lb)
		var sb := UI.button("Store", func():
			game.save_tune_slot(id, slot)
			_toast("Stored this tune in slot %d." % (slot + 1))
			_go("garage"), false, 84, 38)
		sb.disabled = in_use
		h.add_child(sb)
		p.add_child(h)
		col.add_child(p)
	v.add_child(col)


## A plain note on a car's handling, so tail-happy and planted cars are known before driving them.
func _feel(sp: Dictionary, b: Dictionary) -> String:
	var pw: float = float(sp.power_kw) * 1000.0 / maxf(float(sp.mass), 1.0)
	var t := ""
	match str(b.drive):
		"FWD":
			t = "Planted and easy to place. It pushes wide if you add throttle too early in slow bends."
		"AWD":
			t = "Grippy and stable, and drives hard out of bends. A little slow to turn in, and hard to hold in a long slide."
		_:
			if pw > 300.0 or (pw > 200.0 and str(sp.diff) != "lsd"):
				t = "Tail-happy. Lots of power to the rear wheels, so squeeze the throttle out of slow bends."
			elif pw > 150.0:
				t = "Balanced. It turns in well, and the rear steps out if you lift or floor it mid-bend."
			else:
				t = "Light and forgiving. Not enough power to spin it easily, so carry speed through the bends."
	if float(sp.weight_front) > 0.6:
		t += " Nose heavy, so brake in a straight line before you turn."
	if float(sp.cl_a) > 2.0:
		t += " Big downforce: the faster the bend, the more grip it has."
	return t


func _info(v: VBoxContainer, id: String) -> void:
	var sp: Dictionary = game.spec(id)
	var b: Dictionary = game.base(id)
	var st := Perf.stats(sp)
	var e: Dictionary = game.entry(id)
	var lines := [
		["Type", _type_name(b.type)],
		["Rarity", "%s, among the %s class" % [str(UI.rarity(game.rarity(id)).name), str(b.get("cls", game.cls(id).id))]],
		["Strongest", "%s: %s" % [str(UI.USE_TAGS[game.car_tag(id)].name), str(UI.USE_TAGS[game.car_tag(id)].desc)]],
		["Power", "%d hp  (%d kW)" % [int(sp.power_kw * 1.341), int(sp.power_kw)]],
		["Weight", "%d kg, %d%% on the front" % [int(sp.mass), int(sp.weight_front * 100)]],
		["Drive", "%s, %s diff" % [b.drive, "limited-slip" if sp.diff == "lsd" else "open"]],
		["Gearbox", ("%d-speed" % sp.gears.size()) if not b.electric else "Single speed, electric"],
		["Top speed", "%d mph (%d km/h)" % [int(st.top_kmh / 1.609), int(st.top_kmh)]],
		["Quarter mile", "about %.1f s, %s at the line" % [game.drag_time(id, 402.34).x, game.speed_text(game.drag_time(id, 402.34).y)]],
		["Downforce", "none" if sp.cl_a < 0.05 else "%.1f m² (%s)" % [sp.cl_a, "race aero" if sp.cl_a > 2.0 else "road aero"]],
		["Races", "%d, %d won" % [int(e.get("races", 0)), int(e.get("wins", 0))]],
		["Value", "$" + GameS.fmt_money(game.resale(id))],
	]
	# how it drives (build 49), from its layout, power to weight and aero as it is now
	v.add_child(UI.caps("How it drives", 12))
	var fl := UI.label(_feel(sp, b), 15, Color(UI.TEXT, 0.88))
	fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fl.custom_minimum_size = Vector2(420, 0)
	v.add_child(fl)
	v.add_child(UI.rule())
	for l in lines:
		var h := UI.hbox()
		var k := UI.caps(l[0], 12)
		k.custom_minimum_size = Vector2(130, 0)
		h.add_child(k)
		h.add_child(UI.label(l[1], 16, UI.TEXT, UI.body(500)))
		v.add_child(h)
		v.add_child(UI.rule())
	if game.is_prize(id):
		v.add_child(UI.label("Won in a limited event. It can't be sold.", 14, UI.MUTED))
	elif game.save.owned.size() > 1:
		v.add_child(UI.button("Sell for $" + GameS.fmt_money(game.resale(id)), func():
			var mv := _modal(460)
			mv.add_child(UI.heading("Sell this car?", 34))
			mv.add_child(UI.label("%s for $%s. Upgrades are sold with it." % [b.name, GameS.fmt_money(game.resale(id))], 16, UI.MUTED))
			var bh := UI.hbox(10)
			bh.alignment = BoxContainer.ALIGNMENT_END
			bh.add_child(UI.button("Keep", _close_modal, false, 120))
			bh.add_child(UI.button("Sell", func():
				game.sell(id)
				_close_modal()
				get_node("/root/Sfx").ui("car", "keys_jingle_01", -6.0)
				_go("garage"), true, 140))
			mv.add_child(bh), false, 240, 46))


# ------------------------------------------------------------------ dealer
## The dealer has the whole screen (build 24): the car in the middle, filters along the top,
## the cars on a strip along the bottom that swipes sideways.
func _set_full(on: bool, center := 1.0) -> void:
	var goal := center if on else 0.0
	if content == null or (on == _full and is_equal_approx(goal, _cam_goal)):
		return
	_cam_goal = goal
	if on == _full:
		var tc := create_tween()
		tc.tween_method(func(x: float):
			_cam_center = x
			_place_cam(), _cam_center, goal, 0.45).set_trans(UI.TRANS).set_ease(Tween.EASE_IN_OUT)
		return
	_full = on
	for n in [nav_rail, nav_marker, left_shade, header_logo]:
		if n:
			n.visible = not on
	content.offset_left = 24 if on else NAV_W
	content.offset_top = 20 if on else 88
	content.offset_bottom = -16 if on else -20
	var tw := create_tween()
	tw.tween_method(func(x: float):
		_cam_center = x
		_place_cam(), _cam_center, goal, 0.45).set_trans(UI.TRANS).set_ease(Tween.EASE_IN_OUT)


func _dealer_list() -> Array:
	var list: Array = game.cars.filter(func(c):
		if dealer_cls != "All" and Perf.pi_class(int(c.pi)).id != dealer_cls:
			return false
		if dealer_rarity >= 0 and int(c.get("rarity", 0)) != dealer_rarity:
			return false
		if dealer_use != "" and game.car_tag(c.id) != dealer_use:
			return false
		return dealer_body == "all" or game.body(c.id) == dealer_body)
	match dealer_sort:
		0: list.sort_custom(func(x, y): return int(x.price) < int(y.price))
		1: list.sort_custom(func(x, y): return int(x.price) > int(y.price))
		2: list.sort_custom(func(x, y): return int(x.pi) > int(y.pi))
		3: list.sort_custom(func(x, y): return String(x.name) < String(y.name))
		4: list.sort_custom(func(x, y):
			if int(x.get("rarity", 0)) != int(y.get("rarity", 0)):
				return int(x.get("rarity", 0)) > int(y.get("rarity", 0))
			return int(x.price) > int(y.price))
	return list


const DEALER_SORTS := ["Price: low to high", "Price: high to low", "Fastest first", "Name", "Rarest first"]


func _page_dealer() -> void:
	var top := UI.vbox(10)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_right = -330   # the money and level sit top right
	content.add_child(top)
	_enter(top)
	# back, title, count
	var r1 := UI.hbox(16)
	var back := UI.button("‹  Back", func(): _go(_dealer_from if _dealer_from != "dealer" else "home"), false, 110, 46)
	r1.add_child(back)
	r1.add_child(UI.heading("Dealer", 40))
	var list := _dealer_list()
	var cnt := UI.caps("%d of %d cars" % [list.size(), game.cars.size()], 13)
	cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r1.add_child(cnt)
	top.add_child(r1)
	# body type chips, counted in the class picked
	var bsc := ScrollContainer.new()
	bsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bsc.custom_minimum_size = Vector2(0, 46)
	var bh := UI.hbox(6)
	bsc.add_child(bh)
	var in_cls: Array = game.cars.filter(func(c): return (dealer_cls == "All" or Perf.pi_class(int(c.pi)).id == dealer_cls) and (dealer_rarity < 0 or int(c.get("rarity", 0)) == dealer_rarity) and (dealer_use == "" or game.car_tag(c.id) == dealer_use))
	var opts := [["all", "All types", in_cls.size()]]
	for bd in GameS.BODIES:
		var n := 0
		for c in in_cls:
			if game.body(c.id) == bd[0]:
				n += 1
		opts.append([bd[0], bd[1], n])
	for o in opts:
		var cb := Button.new()
		cb.text = "%s  %d" % [o[1], o[2]]
		cb.custom_minimum_size = Vector2(0, 42)
		UI.paint(cb, dealer_body == o[0], UI.TEXT, 10, Vector4(14, 6, 14, 6), UI.BG, Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.12), UI.TEXT)
		cb.visible = o[2] > 0 or dealer_body == o[0]   # types with none in this class step aside
		var bid: String = o[0]
		cb.pressed.connect(func():
			UI._click()
			dealer_body = bid
			dealer_sel = ""
			_go("dealer"))
		bh.add_child(cb)
	top.add_child(bsc)
	# class tabs and sort
	var r3 := UI.hbox(12)
	r3.add_child(_class_tabs(dealer_cls, func(c):
		dealer_cls = c
		dealer_sel = ""
		_go("dealer"), true))
	r3.add_child(UI.button("Sort: " + DEALER_SORTS[dealer_sort], func():
		dealer_sort = (dealer_sort + 1) % DEALER_SORTS.size()
		_go("dealer"), false, 230, 44))
	# rarity filter (update 70): cycles All, Common ... Legendary, in the rarity's own colour
	var rb := UI.button("Rarity: " + ("All" if dealer_rarity < 0 else str(UI.rarity(dealer_rarity).name)), func():
		dealer_rarity = dealer_rarity + 1 if dealer_rarity < UI.RARITIES.size() - 1 else -1
		dealer_sel = ""
		_go("dealer"), false, 200, 44)
	if dealer_rarity >= 0:
		UI.rarity_paint(rb, dealer_rarity, true, 10)
		for fc in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			rb.add_theme_color_override(fc, UI.rarity(dealer_rarity).color.lightened(0.35))
	r3.add_child(rb)
	# strongest stat (update 99): cycles All, Top speed, Acceleration, Traction, Handling, Balanced
	var uses := ["", "speed", "accel", "traction", "handling", "balanced"]
	var ub := UI.button("Strongest: " + ("All" if dealer_use == "" else str(UI.USE_TAGS[dealer_use].name)), func():
		dealer_use = uses[(uses.find(dealer_use) + 1) % uses.size()]
		dealer_sel = ""
		_go("dealer"), false, 200, 44)
	if dealer_use != "":
		for fc in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			ub.add_theme_color_override(fc, UI.USE_TAGS[dealer_use].color)
	r3.add_child(ub)
	top.add_child(r3)

	# bottom: the car picked, then the strip
	var bot := UI.vbox(10)
	bot.set_anchors_preset(Control.PRESET_FULL_RECT)
	bot.alignment = BoxContainer.ALIGNMENT_END
	bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(bot)
	_enter(bot)
	if list.is_empty():
		dealer_sel = ""
		var none := UI.panel(Vector4(18, 14, 18, 14), UI.PANEL, 16)
		var what := "No cars of that type" if dealer_body != "all" else "No cars"
		if dealer_rarity >= 0:
			what = "No %s cars%s" % [str(UI.rarity(dealer_rarity).name), " of that type" if dealer_body != "all" else ""]
		if dealer_use != "":
			what += " strongest in %s" % str(UI.USE_TAGS[dealer_use].name).to_lower()
		none.add_child(UI.label(what + (" in class %s." % dealer_cls if dealer_cls != "All" else "."), 17, UI.MUTED))
		bot.add_child(none)
		show_car(game.current())
		return
	var ids: Array = list.map(func(c): return c.id)
	if dealer_sel == "" or not ids.has(dealer_sel):
		dealer_sel = list[0].id
	show_car(dealer_sel)
	var sel: Dictionary = game.base(dealer_sel)
	var ip := UI.panel(Vector4(20, 12, 16, 12), UI.PANEL, 16)
	var ih := UI.hbox(14)
	var iv := UI.vbox(2)
	var nr := UI.hbox(12)
	nr.add_child(UI.label(sel.name, 26, UI.TEXT, UI.display(700)))
	var sid: String = dealer_sel
	var pi_now: int = game.pi(sid) if game.owned(sid) else int(sel.pi)
	nr.add_child(UI.class_badge(Perf.pi_class(pi_now), pi_now, 16))
	nr.add_child(UI.rarity_tag(game.rarity(sid), 14))
	nr.add_child(UI.use_tag(game.car_tag(sid), 14))
	iv.add_child(nr)
	var stx := Perf.stats(Perf.build(sel))
	iv.add_child(UI.label("%s      %d hp      %d kg      %s      %d mph" % [game.body_name(game.body(sid)), int(sel.power_kw * 1.341), int(sel.mass), sel.drive, int(stx.top_kmh / 1.609)], 14, UI.MUTED))
	# how it drives (build 49), so the feel is known before buying
	var feel_l := UI.label(_feel(game.spec(sid) if game.owned(sid) else Perf.build(sel), sel), 14, Color(UI.TEXT, 0.82))
	feel_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_l.custom_minimum_size = Vector2(840, 0)
	iv.add_child(feel_l)
	ih.add_child(iv)
	ih.add_child(UI.spacer(0, 0, true))
	ih.add_child(UI.button("Inspect", _start_inspect, false, 130, 50))
	if game.owned(sid):
		if game.current() == sid:
			var yc := UI.caps("Your car", 13, UI.GOOD)
			yc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			ih.add_child(yc)
		else:
			ih.add_child(UI.button("Drive it", func():
				game.set_current(sid)
				_toast("You're driving the " + sel.name)
				_go("dealer"), true, 150, 50))
	else:
		var buy := UI.button("Buy  $" + GameS.fmt_money(game.price(sid)), func():
			var mv := _modal(480)
			mv.add_child(UI.heading("Buy " + sel.name + "?", 32))
			mv.add_child(UI.label("$%s. You'll have $%s left." % [GameS.fmt_money(game.price(sid)), GameS.fmt_money(game.money() - game.price(sid))], 16, UI.MUTED))
			var mb := UI.hbox(10)
			mb.alignment = BoxContainer.ALIGNMENT_END
			mb.add_child(UI.button("Cancel", _close_modal, false, 130))
			mb.add_child(UI.button("Buy", func():
				if game.buy(sid):
					_close_modal()
					get_node("/root/Sfx").ui("car", "keys_jingle_01", -4.0)
					_toast("%s is in your garage" % sel.name)
					_go("dealer")
				else:
					_toast("Not enough credits"), true, 140))
			mv.add_child(mb), true, 0, 50)
		buy.disabled = game.money() < game.price(sid)
		ih.add_child(buy)
	ip.add_child(ih)
	bot.add_child(ip)
	var sc := ScrollContainer.new()
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(0, 136)
	sc.follow_focus = true
	var strip := UI.hbox(8)
	sc.add_child(strip)
	bot.add_child(sc)
	var pick: Control = null
	for c in list:
		var card := _dealer_card(c)
		strip.add_child(card)
		if c.id == dealer_sel:
			pick = card
	if pick:
		(func():
			await get_tree().process_frame
			if is_instance_valid(sc) and is_instance_valid(pick):
				sc.scroll_horizontal = int(maxf(0.0, pick.position.x - (sc.size.x - pick.size.x) * 0.5))).call()


func _dealer_card(c: Dictionary) -> Control:
	var sel: bool = c.id == dealer_sel
	var b := Button.new()
	b.custom_minimum_size = Vector2(158, 128)
	# the card takes its rarity's colour (update 70, Jesse); it is dark enough that the showroom
	# spotlight behind the strip no longer washes it out (polish pass 5)
	var rar := int(c.get("rarity", 0))
	UI.rarity_paint(b, rar, sel, 14)
	b.add_child(UI.rarity_glow(rar))
	var rl := UI.label(str(UI.rarity(rar).name).to_upper(), 10, UI.rarity(rar).color.lightened(0.2), UI.display(700))
	rl.position = Vector2(10, 5)
	rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := TextureRect.new()
	tr.texture = _thumb(c.id)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = Vector2(4, 6)
	tr.size = Vector2(150, 76)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	b.add_child(rl)
	var ut: Dictionary = UI.USE_TAGS[game.car_tag(c.id)]
	var ul := UI.label(str(ut.name).to_upper(), 10, ut.color, UI.display(700), HORIZONTAL_ALIGNMENT_RIGHT)
	ul.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	ul.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ul.offset_right = -9
	ul.offset_top = 5
	ul.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(ul)
	var nm := UI.label(c.name.trim_prefix(c.make + " "), 13, UI.TEXT, UI.body(600))
	nm.position = Vector2(10, 80)
	nm.size = Vector2(140, 18)
	nm.clip_text = true
	b.add_child(nm)
	var pr := UI.label(("$" + GameS.fmt_money(int(c.price))) if not game.owned(c.id) else "OWNED", 13, UI.GOLD if not game.owned(c.id) else UI.GOOD, UI.display(600))
	pr.position = Vector2(10, 100)
	b.add_child(pr)
	var shown_pi: int = game.pi(c.id) if game.owned(c.id) else int(c.pi)
	var pi_t := str(shown_pi) if Perf.pi_class(shown_pi).id == Perf.pi_class(int(c.pi)).id else "%s %d" % [Perf.pi_class(shown_pi).id, shown_pi]
	var pi_l := UI.label(pi_t, 13, Perf.pi_class(shown_pi).color, UI.display(700), HORIZONTAL_ALIGNMENT_RIGHT)
	pi_l.position = Vector2(88, 100)
	pi_l.size = Vector2(60, 18)
	b.add_child(pi_l)
	var id: String = c.id
	b.set_meta("car", id)
	b.pressed.connect(func():
		UI._click()
		dealer_sel = id
		_go("dealer"))
	return b


# ------------------------------------------------------------------ inspect (build 24)
## Inspect: the menus step aside and the camera orbits the car on show. Drag to turn round it,
## pinch (or the mouse wheel, or the triggers) to zoom, Done or B to go back.
func _inspect_btn() -> void:
	var b := UI.button("Inspect", _start_inspect, false, 140, 50)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = -140
	b.offset_top = -50
	b.offset_right = 0
	b.offset_bottom = 0
	content.add_child(b)
	UI.fade_in(b, 0.3, 0.2)


func _start_inspect() -> void:
	if _inspect or show_inst == null:
		return
	UI._click()
	if modal:
		_close_modal()
	_inspect = true
	_touches.clear()
	_spin_vel = 0.0
	var d := 6.4 + _cam_len * 1.75
	_orb_yaw = atan2(-0.62, 0.78) - turntable.rotation.y
	_orb_pitch = atan2(CAM_RISE, Vector2(0.62, 0.78).length())
	_orb_dist = d * Vector3(0.62, CAM_RISE, 0.78).length()
	# turn the car, not the camera: undo the turntable angle so the view starts where it was
	turntable.rotation.y = 0.0
	_place_cam()
	ui.visible = false
	_insp_layer = CanvasLayer.new()
	_insp_layer.layer = 5
	add_child(_insp_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_insp_layer.add_child(root)
	var done := UI.button("Done", _end_inspect, true, 130, 50)
	done.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	done.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	done.offset_left = -154
	done.offset_right = -24
	done.offset_top = 22
	done.offset_bottom = 72
	root.add_child(done)
	var nmh := UI.hbox(12)
	nmh.position = Vector2(28, 30)
	nmh.add_child(UI.label(game.base(show_id).name, 22, UI.TEXT, UI.display(700)))
	nmh.add_child(UI.rarity_tag(game.rarity(show_id), 14))
	nmh.add_child(UI.use_tag(game.car_tag(show_id), 14))
	nmh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(nmh)
	var hint := UI.label("Drag to turn  ·  pinch to zoom", 15, UI.MUTED, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_left = -300
	hint.offset_right = 300
	hint.offset_top = -52
	hint.offset_bottom = -22
	root.add_child(hint)
	UI.fade_in(root, 0.3)
	done.grab_focus.call_deferred()


func _end_inspect() -> void:
	if not _inspect:
		return
	UI._click()
	_inspect = false
	_touches.clear()
	if is_instance_valid(_insp_layer):
		_insp_layer.queue_free()
	_insp_layer = null
	# carry the angle the player left it at back onto the turntable
	_spin = atan2(-0.62, 0.78) - _orb_yaw
	turntable.rotation.y = _spin
	ui.visible = true
	_place_cam()
	_pad_focus.call_deferred()


func _orbit(dx: float, dy: float) -> void:
	_orb_yaw -= dx
	_orb_pitch = clampf(_orb_pitch + dy, 0.03, 1.2)
	_place_cam()


func _zoom(f: float) -> void:
	var lo := _cam_len * 0.5 + 1.0
	var hi := (6.4 + _cam_len * 1.75) * 1.25
	_orb_dist = clampf(_orb_dist * f, lo, hi)
	_place_cam()


func _inspect_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_end_inspect()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag:
		if _touches.size() >= 2 and _touches.has(event.index):
			var other := Vector2.ZERO
			for k in _touches:
				if k != event.index:
					other = _touches[k]
					break
			var before: float = (_touches[event.index] as Vector2).distance_to(other)
			var after: float = event.position.distance_to(other)
			if before > 8.0 and after > 8.0:
				_zoom(before / after)
		else:
			# move from where this finger was last seen (relative can be empty on some devices)
			var rel: Vector2 = event.position - _touches[event.index] if _touches.has(event.index) else event.relative
			_orbit(rel.x * 0.008, rel.y * 0.005)
		_touches[event.index] = event.position
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(event.factor, 0.01))


func _inspect_pad(delta: float) -> void:
	for j in Input.get_connected_joypads():
		var ax := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X)
		var ay := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if absf(ax) < 0.2:
			ax = Input.get_joy_axis(j, JOY_AXIS_LEFT_X) if absf(Input.get_joy_axis(j, JOY_AXIS_LEFT_X)) > 0.2 else 0.0
		if absf(ay) < 0.2:
			ay = 0.0
		if ax != 0.0 or ay != 0.0:
			_orbit(ax * delta * 2.2, ay * delta * 1.2)
		var z := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		if absf(z) > 0.1:
			_zoom(1.0 - z * delta * 1.2)


# ------------------------------------------------------------------ daily
func _page_daily() -> void:
	show_car(game.current())
	var v := _page_panel(560)
	v.add_child(UI.heading("Goals", 40))
	# goals reached outside a race (or added by an update for things already done) pay out here
	var got: Array = game.claim_goals()
	if not got.is_empty():
		game.save_game()
		_refresh_money()
		var sfx := get_node_or_null("/root/Sfx")
		if sfx:
			sfx.ui("racing", "cash_in", -6.0)
		for i in got.size():
			var gg: Array = got[i]
			get_tree().create_timer(0.4 + i * 0.5).timeout.connect(func(): _toast("Goal reached: %s  +$%s" % [gg[0], GameS.fmt_money(int(gg[1]))], 3.2))
	v.add_child(_nemesis_card())
	# update 101 (Jesse): the dailies feel exclusive. A gold panel with a live countdown to the new
	# set and the money still to win, and each challenge's bigger pay up front
	var o := _daily_open()
	var hero := PanelContainer.new()
	hero.add_theme_stylebox_override("panel", UI.sb(DAILY_BG, Color(UI.GOLD, 0.65), 18, 2, Vector4(20, 16, 20, 16)))
	var hv := UI.vbox(10)
	hero.add_child(hv)
	var hh := UI.hbox(12)
	var tv := UI.vbox(0)
	tv.add_child(UI.label("DAILY CHALLENGES", 14, UI.GOLD, UI.display(700)))
	tv.add_child(_clock_label("%s", 40, UI.TEXT, UI.display(700), true))
	tv.add_child(UI.label("left before a new set", 13, UI.MUTED))
	hh.add_child(tv)
	hh.add_child(UI.spacer(0, 0, true))
	var mv := UI.vbox(0)
	mv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if int(o[1]) > 0:
		mv.add_child(UI.label("Up for grabs", 13, UI.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT))
		var ml := UI.money(int(o[0]), 34, UI.GOLD)
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		mv.add_child(ml)
		mv.add_child(UI.label("%d of %d open" % [int(o[1]), game.dailies().size()], 13, UI.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT))
	else:
		mv.add_child(UI.label("All done today", 22, UI.GOOD, UI.display(700), HORIZONTAL_ALIGNMENT_RIGHT))
	hh.add_child(mv)
	hv.add_child(hh)
	var note := UI.label("Bonus pay: each one pays 1.5× or more what the same event pays in career. Run them in your current car; they're gone at midnight.", 14, Color(UI.TEXT, 0.8))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hv.add_child(note)
	v.add_child(hero)
	for d in game.dailies():
		var p := PanelContainer.new()
		if d.done:
			p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.025), Color(0, 0, 0, 0), 14, 0, Vector4(18, 12, 18, 12)))
		else:
			p.add_theme_stylebox_override("panel", UI.sb(Color(1, 1, 1, 0.045), Color(UI.GOLD, 0.3), 14, 1, Vector4(18, 14, 18, 14)))
		var h := UI.hbox(12)
		var dv := UI.vbox(2)
		dv.add_child(UI.label(d.name, 22, UI.MUTED if d.done else UI.TEXT, UI.display(700)))
		dv.add_child(UI.label(game.tracks[d.track].name + "  ·  " + Variants.conditions(d.variant), 14, UI.MUTED))
		var dl := UI.label(d.desc, 14, UI.MUTED)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD
		dl.custom_minimum_size = Vector2(290, 0)
		dv.add_child(dl)
		h.add_child(dv)
		h.add_child(UI.spacer(0, 0, true))
		var rv := UI.vbox(4)
		if d.done:
			var cl := UI.label("Claimed", 15, UI.GOOD, UI.body(600), HORIZONTAL_ALIGNMENT_RIGHT)
			rv.add_child(cl)
			var ml := UI.money(d.reward, 20, UI.MUTED)
			ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			rv.add_child(ml)
		else:
			var ml := UI.money(d.reward, 28, UI.GOLD)
			ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			rv.add_child(ml)
			var dd: Dictionary = d
			rv.add_child(_gold_button("Start", func(): game.start_daily(dd), 120, 46))
		h.add_child(rv)
		p.add_child(h)
		v.add_child(p)
	# career goals: what is next, then what is done
	v.add_child(UI.spacer(0, 10))
	v.add_child(UI.label("Career goals", 24, UI.TEXT, UI.display(600)))
	var done: Array = game.save.goals_claimed
	v.add_child(UI.label("%d of %d complete" % [done.size(), GameS.GOALS.size()], 15, UI.MUTED))
	var open := []
	var closed := []
	for g in GameS.GOALS:
		(closed if g[0] in done else open).append(g)
	open.sort_custom(func(a, b): return float(game.goal_value(a[3])) / a[4] > float(game.goal_value(b[3])) / b[4])
	for g in open + closed:
		var is_done: bool = g[0] in done
		var gp := UI.panel(Vector4(16, 10, 16, 10), Color(1, 1, 1, 0.025 if is_done else 0.045), 12)
		var gh := UI.hbox(12)
		var gv := UI.vbox(2)
		gv.add_child(UI.label(g[1], 18, UI.MUTED if is_done else UI.TEXT, UI.display(700)))
		var cur: int = mini(game.goal_value(g[3]), int(g[4]))
		gv.add_child(UI.label("%s      %s of %s" % [g[2], GameS.fmt_money(cur), GameS.fmt_money(int(g[4]))], 13, UI.MUTED))
		gh.add_child(gv)
		gh.add_child(UI.spacer(0, 0, true))
		if is_done:
			gh.add_child(UI.caps("Done", 12, UI.GOOD))
		else:
			gh.add_child(UI.money(int(g[5]), 18, UI.GOLD))
		gp.add_child(gh)
		v.add_child(gp)


# ------------------------------------------------------------------ trophy cards (build 142)
## Collect any trophy reached outside a race (cars bought, upgrades fitted) and reveal every card
## not yet shown: the slide-up, flip and confetti, one card after another.
func _check_cards() -> void:
	if _revealing or _titled or not is_inside_tree():
		return
	if not Trophies.claim(game).is_empty():
		game.save_game()
		_refresh_money()
	var nw: Array = game.save.get("trophy_new", [])
	if nw.is_empty():
		return
	if game.has_meta("no_reveal"):   # test hook
		return
	_revealing = true
	_close_modal()
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var rv := TrophyCard.Reveal.new()
	layer.add_child(rv)
	if nav_buttons.has("cards"):
		var b: Button = nav_buttons["cards"]
		rv.fly_to = b.get_global_rect().get_center()
	rv.start(game, nw, func(id: String):
		game.save.trophy_new.erase(id)
		game.save_game()
		if nav_buttons.has("cards"):
			var nb: Button = nav_buttons["cards"]
			nb.pivot_offset = nb.size * 0.5
			var pt := nb.create_tween()
			pt.tween_property(nb, "scale", Vector2.ONE * 1.14, 0.1)
			pt.tween_property(nb, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if page == "cards":
			_go("cards"), func():
		_revealing = false
		layer.queue_free()
		_pad_focus())


func _page_cards() -> void:
	var w: float = clampf(content.size.x if content.size.x > 600.0 else 1040.0, 640.0, 1120.0)
	var v := _page_panel(w)
	var got: Array = game.save.trophies
	var all: Array = Trophies.defs()
	var hh := UI.hbox(16)
	var lv := UI.vbox(2)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_child(UI.heading("Trophy Cards", 40))
	var sub := UI.label("Every trophy pays out and puts a classic car card in your album. Tap a card to look closer.", 14, UI.MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(sub)
	hh.add_child(lv)
	var rv := UI.vbox(4)
	rv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cnt := UI.label("%d / %d" % [got.size(), all.size()], 34, UI.TEXT, UI.display(700), HORIZONTAL_ALIGNMENT_RIGHT)
	rv.add_child(cnt)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(200, 6)
	var k := float(got.size()) / maxf(float(all.size()), 1.0)
	bar.draw.connect(func():
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.1))
		bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * k, bar.size.y)), UI.GOLD))
	rv.add_child(bar)
	rv.add_child(UI.label("$%s earned from cards" % GameS.fmt_money(Trophies.earned(game)), 13, UI.GOLD, UI.body(600), HORIZONTAL_ALIGNMENT_RIGHT))
	hh.add_child(rv)
	v.add_child(hh)
	var tabs := UI.hbox(8)
	for i in 3:
		var b := Button.new()
		b.text = ["All", "Collected", "To earn"][i]
		b.custom_minimum_size = Vector2(110, 40)
		UI.paint(b, i == cards_filter)
		var fi := i
		b.pressed.connect(func():
			UI._click()
			cards_filter = fi
			_go("cards"))
		tabs.add_child(b)
	v.add_child(tabs)
	var k_card := 0.5
	var cell := TrophyCard.SIZE * k_card
	var grid := GridContainer.new()
	grid.columns = maxi(int((w - 56.0 + 12.0) / (cell.x + 12.0)), 3)
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	var shown := 0
	for c in all:
		var have: bool = str(c.id) in got
		if (cards_filter == 1 and not have) or (cards_filter == 2 and have):
			continue
		shown += 1
		var b := Button.new()
		b.flat = true
		b.custom_minimum_size = cell
		b.focus_mode = Control.FOCUS_ALL
		var face: Control
		if have:
			face = TrophyCard.front(c)
		else:
			face = TrophyCard.back(c, {"value": Trophies.value(game, str(c.key)), "prog": Trophies.progress(game, c)})
			face.modulate = Color(1, 1, 1, 0.85)
		var hold := TrophyCard.scaled(face, k_card)
		hold.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(hold)
		UI.press_fx(b, 0.95)
		var cc: Dictionary = c
		b.pressed.connect(func():
			UI._click()
			_card_modal(cc))
		grid.add_child(b)
	if shown == 0:
		v.add_child(UI.label("All 50 collected. Nothing left to earn." if cards_filter == 2 else "No cards yet. Race to earn your first.", 16, UI.MUTED))
	UI.stagger(grid, 0.012, 0.22)


## One card up close: tap it to turn it over (a locked card shows what it takes).
func _card_modal(c: Dictionary) -> void:
	_close_modal()
	var have := Trophies.has(game, str(c.id))
	modal = ColorRect.new()
	(modal as ColorRect).color = Color(0.015, 0.018, 0.03, 0.86)
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(modal)
	var vs: Vector2 = ui.size
	var kk := clampf((vs.y - 120.0) / TrophyCard.SIZE.y, 0.8, 1.3)
	var hold := Control.new()
	hold.size = TrophyCard.SIZE
	hold.pivot_offset = TrophyCard.SIZE * 0.5
	hold.scale = Vector2(kk, kk)
	hold.position = Vector2(vs.x * 0.5, vs.y * 0.5 - 24) - TrophyCard.SIZE * 0.5
	modal.add_child(hold)
	var lock := {} if have else {"value": Trophies.value(game, str(c.key)), "prog": Trophies.progress(game, c)}
	var fr: Control = TrophyCard.front(c, true) if have else null
	var bk: Control = TrophyCard.back(c, lock)
	hold.add_child(bk)
	if fr:
		hold.add_child(fr)
		bk.visible = false
	var hint := UI.label("Tap the card to turn it over" if have else "Still to earn", 13, UI.MUTED, UI.body(500), HORIZONTAL_ALIGNMENT_CENTER)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -40
	hint.offset_bottom = -18
	modal.add_child(hint)
	var close := UI.button("Close", _close_modal, false, 140, 46)
	close.position = Vector2(vs.x - 170, vs.y - 70)
	modal.add_child(close)
	var flipping := [false]
	modal.gui_input.connect(func(ev: InputEvent):
		var tap: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT)
		if not tap or modal == null:
			return
		var r := Rect2(hold.position + TrophyCard.SIZE * 0.5 * (Vector2.ONE - hold.scale), TrophyCard.SIZE * hold.scale)
		if not r.has_point((ev as InputEventMouseButton).position):
			_close_modal()
			return
		if fr == null or flipping[0]:
			return
		flipping[0] = true
		var sfx := get_node_or_null("/root/Sfx")
		if sfx:
			sfx.ui("racing", "checkpoint", -10.0)
		var tw := hold.create_tween()
		tw.tween_property(hold, "scale:x", 0.0, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			fr.visible = not fr.visible
			bk.visible = not fr.visible)
		tw.tween_property(hold, "scale:x", kk, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): flipping[0] = false))
	UI.fade_in(modal, 0.18)
	hold.modulate.a = 0.0
	var tw2 := hold.create_tween()
	tw2.tween_property(hold, "modulate:a", 1.0, 0.2)
	tw2.parallel().tween_property(hold, "position:y", hold.position.y, 0.3).from(hold.position.y + 30).set_trans(UI.TRANS).set_ease(UI.EASE)
	if game.pad_mode:
		close.grab_focus.call_deferred()


# ------------------------------------------------------------------ settings
func _page_settings() -> void:
	show_car(game.current())
	var v := _page_panel(600)
	v.add_child(UI.heading("Settings", 40))
	SettingsPanel.add_rows(v, game)
	v.add_child(UI.spacer(0, 4))
	v.add_child(UI.label("Your progress", 24, UI.TEXT, UI.display(600)))
	var bl := UI.label("Progress is saved on this phone and in your Android backup. For a copy you control, copy a backup code and keep it in a note or an email to yourself; paste it back here to restore, on this phone or a new one.", 13, UI.MUTED)
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(bl)
	var bh0 := UI.hbox(10)
	bh0.add_child(UI.button("Copy backup code", func():
		DisplayServer.clipboard_set(game.backup_code())
		_toast("Backup code copied. Paste it somewhere safe.", 3.5), false, 0, 46))
	bh0.add_child(UI.button("Restore from code", _restore_modal, false, 0, 46))
	v.add_child(bh0)
	v.add_child(UI.rule())
	var ota := get_node_or_null("/root/Ota")
	var build: int = ota.running_build() if ota else 1
	v.add_child(UI.label("Updates", 24, UI.TEXT, UI.display(600)))
	var urow := UI.hbox(14)
	var ul := UI.label("ATR Motorsport (All Things Racing) %s, build %d. %s" % [GameS.VERSION, build, ota.last_status if ota else ""], 14, UI.MUTED)
	ul.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ul.autowrap_mode = TextServer.AUTOWRAP_WORD
	urow.add_child(ul)
	if ota:
		match ota.state:
			"available":
				urow.add_child(UI.button("Download update %d" % ota.available_build, func():
					ota.dismissed = false
					ota.download(), true, 0, 46))
			"downloading":
				var bd := UI.button("Downloading…", func(): pass, false, 0, 46)
				bd.disabled = true
				urow.add_child(bd)
			"ready":
				urow.add_child(UI.button("Restart now", func(): ota.restart(), true, 0, 46))
			"checking":
				var bc := UI.button("Checking…", func(): pass, false, 0, 46)
				bc.disabled = true
				urow.add_child(bc)
			_:
				urow.add_child(UI.button("Check for updates", func():
					ota.dismissed = false
					ota.check(true), false, 0, 46))
	v.add_child(urow)
	var cred := UI.label("Circuit layouts from bacinger/f1-circuits (MIT). Cars: Lowpoly Vehicle Mega Pack. Props: Kenney Racing Kit (CC0), Quaternius Ultimate Nature (CC0). Sound: Vehicle SFX by heyheythere. Voices: Kokoro (Apache 2.0). Fonts: Barlow Condensed and Inter (OFL).", 12, UI.MUTED)
	cred.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(cred)
	v.add_child(UI.button("Reset progress", func():
		var mv := _modal(460)
		mv.add_child(UI.heading("Reset everything?", 34))
		mv.add_child(UI.label("Cars, credits and career progress will be erased.", 16, UI.MUTED))
		var bh := UI.hbox(10)
		bh.alignment = BoxContainer.ALIGNMENT_END
		bh.add_child(UI.button("Cancel", _close_modal, false, 130))
		bh.add_child(UI.button("Erase", func():
			var keep: Dictionary = game.save.settings.duplicate()
			game.save = game.default_save()
			game.save.settings = keep
			game.save_game()
			_close_modal()
			_refresh_money()
			_starter_modal(), true, 140))
		mv.add_child(bh), false, 220, 46))


func _restore_modal() -> void:
	var r: Dictionary = game.read_backup(DisplayServer.clipboard_get())
	var mv := _modal(500)
	if not r.ok:
		mv.add_child(UI.heading("Nothing to restore", 32))
		var l := UI.label("Copy your backup code first, then tap Restore from code. %s" % r.why, 16, UI.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		mv.add_child(l)
		var bh := UI.hbox(10)
		bh.alignment = BoxContainer.ALIGNMENT_END
		bh.add_child(UI.button("Close", _close_modal, true, 130))
		mv.add_child(bh)
		return
	var d: Dictionary = r.data
	var cars_n: int = (d.owned as Dictionary).size() if d.owned is Dictionary else 0
	var races_n := int(d.get("stats", {}).get("races", 0)) if d.get("stats") is Dictionary else 0
	mv.add_child(UI.heading("Restore this backup?", 32))
	var l2 := UI.label("$%s, %d car%s, %d race%s run. This replaces your progress on this phone; settings stay as they are." % [
		GameS.fmt_money(int(d.money)), cars_n, "" if cars_n == 1 else "s", races_n, "" if races_n == 1 else "s"], 16, UI.MUTED)
	l2.autowrap_mode = TextServer.AUTOWRAP_WORD
	mv.add_child(l2)
	var bh2 := UI.hbox(10)
	bh2.alignment = BoxContainer.ALIGNMENT_END
	bh2.add_child(UI.button("Cancel", _close_modal, false, 130))
	bh2.add_child(UI.button("Restore", func():
		game.restore_backup(d)
		_close_modal()
		game.return_page = "settings"
		game.go_scene("res://scenes/menu.tscn"), true, 150))
	mv.add_child(bh2)


func _find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text and (n as Button).is_visible_in_tree():
		return n
	for c in n.get_children():
		var r := _find_button(c, text)
		if r:
			return r
	return null


func _toggle_row(name: String, key: String, hint: String) -> Control:
	return SettingsPanel.toggle_row(game, name, key, hint)


func _slider_row(name: String, lo: float, hi: float, val: float, cb: Callable) -> Control:
	return SettingsPanel.slider_row(name, lo, hi, val, cb)


# ------------------------------------------------------------------ first launch
func _starter_modal() -> void:
	var choices: Array = game.starter_choices()
	_close_modal()
	modal = ColorRect.new()
	(modal as ColorRect).color = Color(0.02, 0.022, 0.03, 0.82)
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(modal)
	_pad_focus.call_deferred()
	var v := UI.vbox(16)
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.position = Vector2(-500, -250)
	v.custom_minimum_size = Vector2(1000, 0)
	modal.add_child(v)
	v.add_child(UI.heading("Choose your first car", 50))
	v.add_child(UI.label("Start in the D class. Win races to earn credits, upgrade, and work your way up to GT and prototype racers.", 16, UI.MUTED))
	var h := UI.hbox(16)
	v.add_child(h)
	for id in choices:
		var b: Dictionary = game.base(id)
		var p := UI.panel(Vector4(16, 14, 16, 16), Color(0.07, 0.075, 0.09, 0.96))
		var ps := UI.rarity_box(game.rarity(id), false, 18)
		ps.content_margin_left = 16
		ps.content_margin_top = 14
		ps.content_margin_right = 16
		ps.content_margin_bottom = 16
		p.add_theme_stylebox_override("panel", ps)
		p.custom_minimum_size = Vector2(320, 0)
		var pv := UI.vbox(6)
		p.add_child(pv)
		var tr := TextureRect.new()
		tr.texture = _thumb(id)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(288, 150)
		pv.add_child(tr)
		var th := UI.hbox(8)
		th.add_child(UI.caps(_type_name(b.type), 12))
		th.add_child(UI.spacer(0, 0, true))
		th.add_child(UI.use_tag(game.car_tag(id), 11))
		th.add_child(UI.rarity_tag(game.rarity(id), 11))
		pv.add_child(th)
		pv.add_child(UI.label(b.name, 22, UI.TEXT, UI.display(700)))
		pv.add_child(UI.label("%d hp      %d kg      %s" % [int(b.power_kw * 1.341), int(b.mass), b.drive], 14, UI.MUTED))
		var cid: String = id
		pv.add_child(UI.button("Choose", func():
			game.give_car(cid)
			game.save.starter = true
			game.save_game()
			_close_modal()
			get_node("/root/Sfx").ui("car", "keys_jingle_01", -4.0)
			_go("home"), true, 0, 50))
		h.add_child(p)
	UI.fade_in(modal, 0.25)
