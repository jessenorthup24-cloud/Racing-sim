extends RefCounted
## Driver emblems (build 39): 36 picture badges from Jesse's first two sheets (6 by 6 atlas)
## and 47 word badges from his third (8 by 6 atlas). The player picks one for their driver
## profile; rivals get one from their name.

const ATLAS := "res://assets/ui/emblems.png"
const ATLAS_WORDS := "res://assets/ui/emblems_words.png"
const TILE := 200
const COLS := 6
const COLS_WORDS := 8
const WORDS := [["w_king_of_drift", "King of Drift"], ["w_slidewayz_king", "Slidewayz King"], ["w_corner_king", "Corner King"], ["w_drift_legend", "Drift Legend"], ["w_race_boss", "Race Boss"], ["w_street_king", "Street King"], ["w_track_dominator", "Track Dominator"], ["w_drift_master", "Drift Master"], ["w_racing_god", "Racing God"], ["w_corner_beast", "Corner Beast"], ["w_slide_king", "Slide King"], ["w_drift_royalty", "Drift Royalty"], ["w_race_harder", "Race Harder"], ["w_gas_king", "Gas King"], ["w_burnout_king", "Burnout King"], ["w_speed_freak", "Speed Freak"], ["w_legend", "Legend"], ["w_race_hero", "Race Hero"], ["w_speed_god", "Speed God"], ["w_the_slide_master", "The Slide Master"], ["w_drift_squad", "Drift Squad"], ["w_racing_legend", "Racing Legend"], ["w_king_of_speed", "King of Speed"], ["w_slide_boss", "Slide Boss"], ["w_drift_daddy", "Drift Daddy"], ["w_race_freak", "Race Freak"], ["w_corner_god", "Corner God"], ["w_speed_king", "Speed King"], ["w_drift_pro", "Drift Pro"], ["w_race_beast", "Race Beast"], ["w_slide_legend", "Slide Legend"], ["w_corner_boss", "Corner Boss"], ["w_drift_king", "Drift King"], ["w_race_monster", "Race Monster"], ["w_speed_lord", "Speed Lord"], ["w_the_racing_king", "The Racing King"], ["w_slide_fury", "Slide Fury"], ["w_drift_fanatic", "Drift Fanatic"], ["w_race_master", "Race Master"], ["w_speed_slayer", "Speed Slayer"], ["w_drift_prince", "Drift Prince"], ["w_race_dreams", "Race Dreams"], ["w_slidewayz", "Slidewayz"], ["w_boost_king", "Boost King"], ["w_drift_gang", "Drift Gang"], ["w_speed_junkie", "Speed Junkie"], ["w_speed_demon", "Speed Demon"]]
const PICS := [["piston_skull", "Piston Skull"], ["laurel_crown", "Laurel Crown"], ["turbo", "Turbo"], ["checkered_star", "Checkered Star"], ["neon_crown", "Neon Crown"], ["flame_skull", "Flame Skull"], ["wolf", "Wolf"], ["redline", "Redline"], ["wrench_gear", "Wrench and Gear"], ["sunset_palm", "Sunset Palm"], ["alien", "Alien"], ["gas_mask", "Gas Mask"], ["star_wings", "Star Wings"], ["shark", "Shark"], ["hot_dice", "Hot Dice"], ["eagle", "Eagle"], ["commando", "Commando"], ["glitch_skull", "Glitch Skull"], ["trophy", "Trophy"], ["spray_can", "Spray Can"], ["lightning", "Lightning"], ["oni", "Oni"], ["bandit", "Bandit"], ["neon_dragon", "Neon Dragon"], ["blue_flame_skull", "Blue Flame Skull"], ["panther", "Panther"], ["crossed_pistons", "Crossed Pistons"], ["diamond", "Diamond"], ["helmet", "Helmet"], ["skull_king", "Skull King"], ["masks", "Masks"], ["winged_wheel", "Winged Wheel"], ["reaper", "Reaper"], ["eight_ball", "Eight Ball"], ["iron_cross", "Iron Cross"], ["biohazard", "Biohazard"],]

static var LIST: Array = PICS + WORDS
static var _tex: Texture2D
static var _tex_w: Texture2D
static var _cache := {}


static func atlas(words := false) -> Texture2D:
	if words:
		if _tex_w == null:
			_tex_w = load(ATLAS_WORDS)
		return _tex_w
	if _tex == null:
		_tex = load(ATLAS)
	return _tex


static func is_words(id: String) -> bool:
	return id.begins_with("w_")


static func index(id: String) -> int:
	for i in LIST.size():
		if LIST[i][0] == id:
			return i
	return 0


static func valid(id: String) -> bool:
	for e in LIST:
		if e[0] == id:
			return true
	return false


static func title(id: String) -> String:
	return str(LIST[index(id)][1])


static func region(id: String) -> Rect2:
	var i := index(id)
	if i >= PICS.size():
		i -= PICS.size()
		return Rect2((i % COLS_WORDS) * TILE, (i / COLS_WORDS) * TILE, TILE, TILE)
	return Rect2((i % COLS) * TILE, (i / COLS) * TILE, TILE, TILE)


static func tex(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var a := AtlasTexture.new()
	a.atlas = atlas(is_words(id))
	a.region = region(id)
	_cache[id] = a
	return a


## A rival's emblem: fixed for a name, never the same as the one passed in avoid.
static func for_name(driver: String, avoid := "") -> String:
	var h := absi(hash(driver))
	var id: String = LIST[h % LIST.size()][0]
	if id == avoid:
		id = LIST[(h + 7) % LIST.size()][0]
	return id


## A square emblem image for UI, size in pixels.
static func icon(id: String, size := 48.0) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex(id)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size, size)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t
