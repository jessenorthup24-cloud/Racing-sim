extends Node3D
const Cockpit = preload("res://scripts/cockpit.gd")
## Builds a whole street circuit at runtime from its track data: road, curbs, runoff, walls with
## catch fencing, city blocks, trees, lamps, grandstands, start gantry, water, sky and lighting.

const Sponsors = preload("res://scripts/sponsors.gd")
const FreewayBuild = preload("res://scripts/freeway_build.gd")
const Shaders = preload("res://scripts/shaders.gd")
const Toon = preload("res://scripts/toon.gd")
const Crowd = preload("res://scripts/crowd.gd")
const StageDressing = preload("res://scripts/stage_dressing.gd")
const StageRoad = preload("res://scripts/stage_road.gd")

const THEMES := {
	"riviera": {
		"sun": Vector2(52, 140), "sun_col": Color(1.0, 0.95, 0.86), "sun_e": 1.3, "night": false,
		"sky_top": Color(0.16, 0.42, 0.82), "sky_hor": Color(0.74, 0.86, 0.96), "sky_bot": Color(0.4, 0.45, 0.5), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.62, "fog": Color(0.75, 0.84, 0.93), "fog_d": 0.0011, "exposure": 1.0,
		"ground_a": Color(0.55, 0.52, 0.47), "ground_b": Color(0.45, 0.43, 0.4), "urban": 1.0,
		"bld": [Color(0.93, 0.86, 0.72), Color(0.95, 0.78, 0.62), Color(0.98, 0.93, 0.8), Color(0.86, 0.62, 0.48), Color(0.93, 0.89, 0.85), Color(0.98, 0.84, 0.55)],
		"bld_h": Vector2(9, 27), "style": Vector2(0.0, 0.3), "tower": 0.06, "tower_h": Vector2(40, 75), "roofs": true, "roof_col": Color(0.66, 0.32, 0.2),
		"trees": ["PalmTree_1", "PalmTree_3", "PalmTree_4", "CommonTree_2"], "tree_gap": 20.0, "tree_s": 2.6,
		"band1": Color(0.08, 0.2, 0.6), "band2": Color(0.96, 0.96, 0.96), "rows": 3, "lamp": true, "neon": 0.0, "park": 0.1,
	},
	"marina": {
		"sun": Vector2(38, 60), "sun_col": Color(0.6, 0.68, 0.95), "sun_e": 0.42, "night": true,
		"sky_top": Color(0.01, 0.02, 0.06), "sky_hor": Color(0.1, 0.1, 0.2), "sky_bot": Color(0.05, 0.05, 0.08), "stars": 0.8, "glow": Color(0.35, 0.22, 0.18),
		"amb": 1.25, "amb_col": Color(0.42, 0.45, 0.58), "fog": Color(0.12, 0.12, 0.2), "fog_d": 0.0016, "exposure": 1.15,
		"ground_a": Color(0.32, 0.32, 0.33), "ground_b": Color(0.26, 0.27, 0.28), "urban": 1.0,
		"bld": [Color(0.55, 0.6, 0.66), Color(0.38, 0.42, 0.48), Color(0.7, 0.72, 0.75), Color(0.3, 0.33, 0.38), Color(0.8, 0.78, 0.74)],
		"bld_h": Vector2(18, 70), "style": Vector2(0.4, 1.0), "tower": 0.3, "tower_h": Vector2(90, 180), "roofs": false,
		"trees": ["CommonTree_1", "CommonTree_3", "PalmTree_3"], "tree_gap": 24.0, "tree_s": 2.6,
		"band1": Color(0.75, 0.08, 0.12), "band2": Color(0.96, 0.96, 0.96), "rows": 3, "lamp": true, "neon": 0.15, "park": 0.1, "flood": true,
	},
	"oldcity": {
		"sun": Vector2(11, 255), "sun_col": Color(1.0, 0.68, 0.4), "sun_e": 1.35, "night": false,
		"sky_top": Color(0.2, 0.32, 0.6), "sky_hor": Color(0.98, 0.7, 0.45), "sky_bot": Color(0.45, 0.35, 0.3), "stars": 0.0, "glow": Color(0.25, 0.1, 0.0),
		"amb": 0.5, "fog": Color(0.95, 0.72, 0.52), "fog_d": 0.0013, "exposure": 1.0,
		"ground_a": Color(0.62, 0.55, 0.43), "ground_b": Color(0.52, 0.46, 0.36), "urban": 1.0,
		"bld": [Color(0.86, 0.75, 0.56), Color(0.8, 0.68, 0.5), Color(0.9, 0.82, 0.66), Color(0.74, 0.62, 0.46), Color(0.94, 0.9, 0.8)],
		"bld_h": Vector2(8, 22), "style": Vector2(0.0, 0.45), "tower": 0.05, "tower_h": Vector2(40, 70), "roofs": false,
		"trees": ["CommonTree_3", "CommonTree_5", "PalmTree_4"], "tree_gap": 30.0, "tree_s": 2.6,
		"band1": Color(0.05, 0.45, 0.3), "band2": Color(0.96, 0.96, 0.96), "rows": 2, "lamp": true, "neon": 0.0, "park": 0.05,
	},
	"neon": {
		"sun": Vector2(42, 200), "sun_col": Color(0.65, 0.6, 0.95), "sun_e": 0.38, "night": true,
		"sky_top": Color(0.02, 0.01, 0.06), "sky_hor": Color(0.25, 0.08, 0.3), "sky_bot": Color(0.06, 0.04, 0.08), "stars": 0.5, "glow": Color(0.5, 0.12, 0.45),
		"amb": 1.3, "amb_col": Color(0.5, 0.42, 0.62), "fog": Color(0.2, 0.08, 0.25), "fog_d": 0.0014, "exposure": 1.15,
		"ground_a": Color(0.6, 0.5, 0.4), "ground_b": Color(0.5, 0.42, 0.33), "urban": 0.5,
		"bld": [Color(0.85, 0.82, 0.75), Color(0.62, 0.55, 0.5), Color(0.92, 0.85, 0.65), Color(0.4, 0.38, 0.42), Color(0.75, 0.7, 0.8)],
		"bld_h": Vector2(14, 60), "style": Vector2(0.35, 1.0), "tower": 0.35, "tower_h": Vector2(80, 160), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_3"], "tree_gap": 16.0, "tree_s": 2.9,
		"band1": Color(0.55, 0.05, 0.6), "band2": Color(0.98, 0.85, 0.2), "rows": 2, "lamp": true, "neon": 1.0, "park": 0.0, "flood": true, "lot": Vector2(26, 70),
	},
	"corniche": {
		"sun": Vector2(4, 285), "sun_col": Color(1.0, 0.55, 0.45), "sun_e": 0.9, "night": false, "dusk": true,
		"sky_top": Color(0.12, 0.14, 0.38), "sky_hor": Color(0.95, 0.52, 0.42), "sky_bot": Color(0.3, 0.22, 0.25), "stars": 0.1, "glow": Color(0.35, 0.12, 0.08),
		"amb": 0.75, "fog": Color(0.75, 0.48, 0.45), "fog_d": 0.0012, "exposure": 1.1,
		"ground_a": Color(0.76, 0.66, 0.5), "ground_b": Color(0.68, 0.58, 0.43), "urban": 0.0,
		"bld": [Color(0.95, 0.94, 0.9), Color(0.88, 0.84, 0.76), Color(0.82, 0.76, 0.66), Color(0.6, 0.66, 0.7)],
		"bld_h": Vector2(8, 34), "style": Vector2(0.2, 0.8), "tower": 0.12, "tower_h": Vector2(60, 120), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_3", "PalmTree_4"], "tree_gap": 14.0, "tree_s": 2.8,
		"band1": Color(0.05, 0.4, 0.25), "band2": Color(0.96, 0.96, 0.96), "rows": 1, "lamp": true, "neon": 0.0, "park": 0.25, "sparse": 0.45,
	},
	"lakeside": {
		"sun": Vector2(58, 30), "sun_col": Color(1.0, 0.97, 0.92), "sun_e": 1.25, "night": false,
		"sky_top": Color(0.2, 0.46, 0.85), "sky_hor": Color(0.78, 0.88, 0.97), "sky_bot": Color(0.4, 0.45, 0.4), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.6, "fog": Color(0.78, 0.86, 0.94), "fog_d": 0.001, "exposure": 1.0,
		"ground_a": Color(0.36, 0.52, 0.22), "ground_b": Color(0.27, 0.42, 0.17), "urban": 0.0,
		"bld": [Color(0.9, 0.88, 0.84), Color(0.7, 0.72, 0.75), Color(0.85, 0.8, 0.7)],
		"bld_h": Vector2(6, 12), "style": Vector2(0.3, 0.6), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": false,
		"trees": ["CommonTree_1", "CommonTree_2", "CommonTree_4", "BirchTree_1", "Willow_1", "PineTree_2"], "tree_gap": 9.0, "tree_s": 3.0,
		"band1": Color(0.1, 0.3, 0.7), "band2": Color(0.96, 0.96, 0.96), "rows": 0, "lamp": false, "neon": 0.0, "park": 1.0, "skyline": true,
	},
	# Cape Light Run (update 83): the harbour town's pastel houses thinning out along the cliffs
	"cape": {
		"sun": Vector2(48, 120), "sun_col": Color(1.0, 0.95, 0.86), "sun_e": 1.3, "night": false,
		"sky_top": Color(0.14, 0.42, 0.84), "sky_hor": Color(0.76, 0.88, 0.97), "sky_bot": Color(0.4, 0.45, 0.5), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.62, "fog": Color(0.76, 0.85, 0.94), "fog_d": 0.0009, "exposure": 1.0,
		"ground_a": Color(0.6, 0.58, 0.42), "ground_b": Color(0.5, 0.5, 0.34), "urban": 0.35,
		"bld": [Color(0.96, 0.9, 0.78), Color(0.95, 0.8, 0.66), Color(0.98, 0.95, 0.86), Color(0.88, 0.68, 0.55), Color(0.86, 0.9, 0.92), Color(0.98, 0.86, 0.6)],
		"bld_h": Vector2(7, 18), "style": Vector2(0.0, 0.3), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": true, "roof_col": Color(0.68, 0.34, 0.22),
		"trees": ["PalmTree_1", "PalmTree_3", "CommonTree_2", "CommonTree_5"], "tree_gap": 22.0, "tree_s": 2.6,
		"band1": Color(0.08, 0.3, 0.62), "band2": Color(0.96, 0.96, 0.96), "rows": 2, "lamp": true, "neon": 0.0, "park": 0.15,
		"sparse": 0.2, "town": Vector2(-300, 1400), "rock": Color(0.62, 0.56, 0.44),
	},
	# Citadel Descent (update 84): honey stone town walls in the low evening sun, terracotta roofs
	"citadel": {
		"sun": Vector2(9, 250), "sun_col": Color(1.0, 0.64, 0.42), "sun_e": 1.05, "night": false, "dusk": true,
		"sky_top": Color(0.14, 0.18, 0.42), "sky_hor": Color(0.98, 0.6, 0.42), "sky_bot": Color(0.38, 0.28, 0.25), "stars": 0.05, "glow": Color(0.32, 0.12, 0.04),
		"amb": 0.72, "fog": Color(0.88, 0.58, 0.45), "fog_d": 0.0011, "exposure": 1.08,
		"ground_a": Color(0.6, 0.53, 0.42), "ground_b": Color(0.5, 0.45, 0.35), "urban": 1.0,
		"bld": [Color(0.88, 0.76, 0.56), Color(0.82, 0.69, 0.5), Color(0.92, 0.84, 0.68), Color(0.76, 0.62, 0.46), Color(0.95, 0.9, 0.8), Color(0.86, 0.66, 0.5)],
		"bld_h": Vector2(9, 20), "style": Vector2(0.0, 0.35), "tower": 0.04, "tower_h": Vector2(28, 40), "roofs": true, "roof_col": Color(0.7, 0.33, 0.2),
		"trees": ["CommonTree_3", "CommonTree_5", "PalmTree_4"], "tree_gap": 34.0, "tree_s": 2.5,
		"band1": Color(0.55, 0.42, 0.28), "band2": Color(0.92, 0.86, 0.72), "rows": 2, "lamp": true, "neon": 0.0, "park": 0.05,
		"setback": 4.0, "lot": Vector2(10, 22), "stone": Color(0.78, 0.68, 0.5),
	},
	# Strip to Summit (update 85): the neon strip at night, a flyover, then dark desert up to a lookout
	"summit": {
		"sun": Vector2(38, 210), "sun_col": Color(0.62, 0.6, 0.92), "sun_e": 0.36, "night": true,
		"sky_top": Color(0.02, 0.02, 0.07), "sky_hor": Color(0.3, 0.1, 0.32), "sky_bot": Color(0.06, 0.04, 0.08), "stars": 0.8, "glow": Color(0.45, 0.12, 0.42),
		"amb": 1.05, "amb_col": Color(0.5, 0.44, 0.62), "fog": Color(0.18, 0.08, 0.22), "fog_d": 0.0010, "exposure": 1.0,
		"ground_a": Color(0.62, 0.5, 0.38), "ground_b": Color(0.52, 0.42, 0.31), "urban": 0.45,
		"bld": [Color(0.85, 0.82, 0.75), Color(0.62, 0.55, 0.5), Color(0.92, 0.85, 0.65), Color(0.4, 0.38, 0.42), Color(0.75, 0.7, 0.8)],
		"bld_h": Vector2(14, 55), "style": Vector2(0.35, 1.0), "tower": 0.3, "tower_h": Vector2(70, 140), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_3"], "tree_gap": 26.0, "tree_s": 2.9,
		"band1": Color(0.55, 0.05, 0.6), "band2": Color(0.98, 0.85, 0.2), "rows": 2, "lamp": true, "neon": 1.0, "park": 0.0, "lot": Vector2(26, 64),
		"town": Vector2(-300, 2620), "town_out": 1.0, "stone": Color(0.55, 0.55, 0.58),
	},
	# Bay Tunnel Express (update 87): glass towers at night, the bay, then the container port
	"bay": {
		"sun": Vector2(38, 60), "sun_col": Color(0.6, 0.68, 0.95), "sun_e": 0.42, "night": true,
		"sky_top": Color(0.01, 0.02, 0.06), "sky_hor": Color(0.1, 0.1, 0.2), "sky_bot": Color(0.05, 0.05, 0.08), "stars": 0.8, "glow": Color(0.35, 0.22, 0.18),
		"amb": 1.2, "amb_col": Color(0.42, 0.45, 0.58), "fog": Color(0.12, 0.12, 0.2), "fog_d": 0.0012, "exposure": 1.1,
		"ground_a": Color(0.32, 0.32, 0.33), "ground_b": Color(0.26, 0.27, 0.28), "urban": 1.0,
		"bld": [Color(0.55, 0.6, 0.66), Color(0.38, 0.42, 0.48), Color(0.7, 0.72, 0.75), Color(0.3, 0.33, 0.38), Color(0.8, 0.78, 0.74)],
		"bld_h": Vector2(18, 70), "style": Vector2(0.4, 1.0), "tower": 0.35, "tower_h": Vector2(90, 180), "roofs": false,
		"trees": ["CommonTree_1", "CommonTree_3", "PalmTree_3"], "tree_gap": 30.0, "tree_s": 2.6,
		"band1": Color(0.75, 0.08, 0.12), "band2": Color(0.96, 0.96, 0.96), "rows": 3, "lamp": true, "neon": 0.15, "park": 0.0,
		"town": Vector2(-300, 1000), "town_out": 1.0, "skyline": true, "cover": false, "stone": Color(0.62, 0.62, 0.64),
	},
	# Ridgeline Lakes (update 88): a bright day in the lake country, a small village, then woods up to the ridge
	"ridge": {
		"sun": Vector2(55, 140), "sun_col": Color(1.0, 0.97, 0.9), "sun_e": 1.25, "night": false,
		"sky_top": Color(0.18, 0.44, 0.86), "sky_hor": Color(0.78, 0.88, 0.97), "sky_bot": Color(0.4, 0.45, 0.4), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.62, "fog": Color(0.78, 0.86, 0.94), "fog_d": 0.0009, "exposure": 1.0,
		"ground_a": Color(0.36, 0.52, 0.22), "ground_b": Color(0.27, 0.42, 0.17), "urban": 0.0,
		"bld": [Color(0.95, 0.93, 0.86), Color(0.88, 0.82, 0.7), Color(0.78, 0.84, 0.86), Color(0.92, 0.86, 0.76)],
		"bld_h": Vector2(5, 8), "style": Vector2(0.0, 0.15), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": true, "roof_p": 1.0, "roof_col": Color(0.58, 0.27, 0.21),
		"trees": ["CommonTree_1", "CommonTree_2", "BirchTree_1", "BirchTree_2", "Willow_1", "PineTree_2"], "tree_gap": 11.0, "tree_s": 2.8,
		"band1": Color(0.1, 0.35, 0.2), "band2": Color(0.96, 0.96, 0.96), "rows": 1, "lamp": false, "neon": 0.0, "park": 0.6,
		"setback": 5.0, "lot": Vector2(9, 14), "town": Vector2(-300, 620), "town_out": 1.0, "stone": Color(0.66, 0.64, 0.6),
	},
	# Pinewood Pass (rally, update 112): a gravel road through a pine and birch forest on a bright morning
	"forest": {
		"sun": Vector2(24, 115), "sun_col": Color(1.0, 0.88, 0.7), "sun_e": 1.25, "night": false,
		"sky_top": Color(0.2, 0.43, 0.78), "sky_hor": Color(0.86, 0.87, 0.86), "sky_bot": Color(0.36, 0.42, 0.34), "stars": 0.0, "glow": Color(0.12, 0.08, 0.02),
		"amb": 0.62, "fog": Color(0.7, 0.77, 0.8), "fog_d": 0.0013, "exposure": 1.02,
		"ground_a": Color(0.27, 0.37, 0.16), "ground_b": Color(0.2, 0.3, 0.12), "urban": 0.0,
		"bld": [Color(0.6, 0.42, 0.28)], "bld_h": Vector2(4, 6), "style": Vector2(0.0, 0.1), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": false,
		"trees": ["PineTree_1", "PineTree_2", "PineTree_3", "PineTree_2", "BirchTree_1", "BirchTree_2"], "tree_gap": 24.0, "tree_s": 3.4,
		"band1": Color(0.85, 0.2, 0.12), "band2": Color(0.96, 0.96, 0.96), "rows": 0, "lamp": false, "neon": 0.0, "park": 0.0,
		"stone": Color(0.6, 0.58, 0.54),
	},
	# Dune Coast Dash (update 89): a warm evening on the coast, palm seafront, the lagoon, then sand dunes
	"dunes": {
		"sun": Vector2(6, 290), "sun_col": Color(1.0, 0.6, 0.42), "sun_e": 0.95, "night": false, "dusk": true,
		"sky_top": Color(0.14, 0.16, 0.42), "sky_hor": Color(0.98, 0.58, 0.4), "sky_bot": Color(0.32, 0.24, 0.24), "stars": 0.08, "glow": Color(0.36, 0.14, 0.06),
		"amb": 0.76, "fog": Color(0.82, 0.55, 0.45), "fog_d": 0.0010, "exposure": 1.08,
		"ground_a": Color(0.86, 0.72, 0.5), "ground_b": Color(0.78, 0.64, 0.43), "urban": 0.2,
		"bld": [Color(0.96, 0.94, 0.88), Color(0.92, 0.86, 0.74), Color(0.86, 0.8, 0.7), Color(0.74, 0.8, 0.84)],
		"bld_h": Vector2(10, 30), "style": Vector2(0.2, 0.7), "tower": 0.12, "tower_h": Vector2(50, 90), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_3", "PalmTree_4"], "tree_gap": 13.0, "tree_s": 2.9,
		"band1": Color(0.85, 0.5, 0.12), "band2": Color(0.96, 0.96, 0.96), "rows": 1, "lamp": true, "neon": 0.0, "park": 0.2,
		"town": Vector2(-300, 1950), "town_out": 1.0, "sea_open": true, "stone": Color(0.82, 0.7, 0.52), "skyline": true,
	},
	# the drag strip (build 33): open desert at the edge of town, a city skyline far off
	"dragway": {
		"sun": Vector2(9, 250), "sun_col": Color(1.0, 0.7, 0.48), "sun_e": 1.1, "night": false, "dusk": true,
		"sky_top": Color(0.16, 0.22, 0.48), "sky_hor": Color(0.98, 0.66, 0.44), "sky_bot": Color(0.42, 0.3, 0.26), "stars": 0.05, "glow": Color(0.3, 0.12, 0.05),
		"amb": 0.7, "fog": Color(0.86, 0.6, 0.45), "fog_d": 0.0009, "exposure": 1.05,
		"ground_a": Color(0.78, 0.62, 0.44), "ground_b": Color(0.7, 0.54, 0.38), "urban": 0.0,
		"bld": [Color(0.86, 0.84, 0.8), Color(0.72, 0.7, 0.68), Color(0.9, 0.78, 0.6), Color(0.55, 0.58, 0.62)],
		"bld_h": Vector2(6, 12), "style": Vector2(0.1, 0.4), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_4"], "tree_gap": 40.0, "tree_s": 2.8,
		"band1": Color(0.9, 0.45, 0.05), "band2": Color(0.12, 0.12, 0.14), "rows": 2, "lamp": true, "neon": 0.0, "park": 0.0,
		"sparse": 0.85, "skyline": true, "flood": true,
	},
	# Stunt Park (build 117): a walled test lot out on the flats for ramps, jumps and the climb.
	# "open_in": no barrier, buildings, trees, crowd or boards on the inside of the perimeter
	# road, so the whole infield is open; scripts/stunt_park.gd builds what stands in it.
	"stuntpark": {
		"sun": Vector2(48, 215), "sun_col": Color(1.0, 0.95, 0.86), "sun_e": 1.3, "night": false,
		"sky_top": Color(0.15, 0.4, 0.82), "sky_hor": Color(0.76, 0.86, 0.96), "sky_bot": Color(0.42, 0.4, 0.38), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.64, "fog": Color(0.8, 0.84, 0.9), "fog_d": 0.0007, "exposure": 1.0,
		"ground_a": Color(0.8, 0.66, 0.47), "ground_b": Color(0.72, 0.58, 0.4), "urban": 0.0,
		"bld": [Color(0.86, 0.84, 0.8), Color(0.72, 0.7, 0.68), Color(0.9, 0.78, 0.6), Color(0.55, 0.58, 0.62)],
		"bld_h": Vector2(6, 12), "style": Vector2(0.1, 0.4), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": false,
		"trees": ["PalmTree_1", "PalmTree_4"], "tree_gap": 40.0, "tree_s": 2.8,
		"band1": Color(0.95, 0.42, 0.05), "band2": Color(0.96, 0.96, 0.96), "rows": 1, "lamp": false, "neon": 0.0, "park": 0.0,
		"sparse": 0.92, "skyline": true, "open_in": true,
	},
	# Freeway Loop (build 151): a desert metro freeway under a big sky. freeway_build.gd makes
	# the road, barriers, ramps, bridges, signs, lamps and the city; the haze is thin so the
	# towers and the mountains carry across the valley
	"freeway": {
		"sun": Vector2(46, 205), "sun_col": Color(1.0, 0.94, 0.84), "sun_e": 1.32, "night": false,
		"sky_top": Color(0.12, 0.38, 0.8), "sky_hor": Color(0.78, 0.86, 0.94), "sky_bot": Color(0.5, 0.45, 0.4), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.64, "fog": Color(0.82, 0.84, 0.88), "fog_d": 0.00042, "exposure": 1.0,
		"ground_a": Color(0.74, 0.62, 0.46), "ground_b": Color(0.64, 0.53, 0.39), "urban": 0.0,
		"bld": [Color(0.9, 0.82, 0.68), Color(0.86, 0.76, 0.6), Color(0.94, 0.9, 0.82)],
		"bld_h": Vector2(6, 12), "style": Vector2(0.0, 0.3), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": true, "roof_col": Color(0.7, 0.36, 0.22),
		"trees": ["PalmTree_1", "PalmTree_4"], "tree_gap": 40.0, "tree_s": 2.8,
		"band1": Color(0.95, 0.42, 0.05), "band2": Color(0.96, 0.96, 0.96), "rows": 0, "lamp": false, "neon": 0.0, "park": 0.0,
		"freeway": true,
	},
	# Off-Road Playground (build 160): wild country under a high clear sky. offroad_park.gd makes
	# the ground, water and plants, so the builder only lights it
	"offroad": {
		"sun": Vector2(50, 222), "sun_col": Color(1.0, 0.95, 0.86), "sun_e": 1.3, "night": false,
		"sky_top": Color(0.14, 0.4, 0.82), "sky_hor": Color(0.78, 0.87, 0.95), "sky_bot": Color(0.45, 0.43, 0.4), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.66, "fog": Color(0.86, 0.83, 0.77), "fog_d": 0.0011, "exposure": 1.0,   # (build 171) warmer, thicker haze: the far hills fade out instead of popping
		"ground_a": Color(0.4, 0.55, 0.24), "ground_b": Color(0.34, 0.48, 0.2), "urban": 0.0,
		"bld": [Color(0.86, 0.84, 0.8)], "bld_h": Vector2(6, 12), "style": Vector2(0.0, 0.3), "tower": 0.0, "tower_h": Vector2(30, 40), "roofs": false,
		"trees": ["PineTree_2"], "tree_gap": 40.0, "tree_s": 3.0,
		"band1": Color(0.95, 0.42, 0.05), "band2": Color(0.96, 0.96, 0.96), "rows": 0, "lamp": false, "neon": 0.0, "park": 0.0,
		"offroad": true,
	},
}

## Light for a time of day other than the circuit's own (the sun keeps the circuit's bearing).
const TIME_LIGHT := {
	"day": {"sun_el": 52.0, "sun_col": Color(1.0, 0.95, 0.86), "sun_e": 1.3, "night": false, "dusk": false,
		"sky_top": Color(0.16, 0.42, 0.82), "sky_hor": Color(0.74, 0.86, 0.96), "sky_bot": Color(0.4, 0.45, 0.5), "stars": 0.0, "glow": Color(0, 0, 0),
		"amb": 0.62, "fog": Color(0.75, 0.84, 0.93), "fog_d": 0.0011, "exposure": 1.0},
	"dusk": {"sun_el": 5.0, "sun_col": Color(1.0, 0.55, 0.45), "sun_e": 0.9, "night": false, "dusk": true,
		"sky_top": Color(0.12, 0.14, 0.38), "sky_hor": Color(0.95, 0.52, 0.42), "sky_bot": Color(0.3, 0.22, 0.25), "stars": 0.1, "glow": Color(0.35, 0.12, 0.08),
		"amb": 0.75, "fog": Color(0.75, 0.48, 0.45), "fog_d": 0.0012, "exposure": 1.1},
	"night": {"sun_el": 40.0, "sun_col": Color(0.6, 0.68, 0.95), "sun_e": 0.42, "night": true, "dusk": false,
		"sky_top": Color(0.01, 0.02, 0.06), "sky_hor": Color(0.1, 0.1, 0.2), "sky_bot": Color(0.05, 0.05, 0.08), "stars": 0.8, "glow": Color(0.35, 0.22, 0.18),
		"amb": 1.25, "amb_col": Color(0.42, 0.45, 0.58), "fog": Color(0.12, 0.12, 0.2), "fog_d": 0.0016, "exposure": 1.15},
}

var track
var freeway = null     # Freeway Loop's builder (freeway_build.gd), which the traffic reads
var theme: Dictionary
var time := ""          # day, dusk or night
var dusk := false
var fog := false
## Where the street lamps and floodlights shine from, for the race's moving pools of light.
var light_points := PackedVector3Array()
var _cone_heads := PackedVector3Array()
var cone_mat: ShaderMaterial = null   # street lamp heads, for the light cones (build 143)
var sky_mat: ShaderMaterial
var wet := false
var quality := 2
var night := false
var rng := RandomNumberGenerator.new()
var mats := {}
var env: Environment
var sun: DirectionalLight3D
var start_lamps: Array = []
var _props := {}
var _road_body: StaticBody3D
var _curb_body: StaticBody3D
var _wall_body: StaticBody3D
var _verge_body: StaticBody3D   # a gravel stage's grass verge (surface 2)
var _mm_groups := {}  # key -> [mesh, transforms, customs, shadows]
var keep_groups := false  # tools/audit_tracks.gd: keep the instance lists after the build
var kept_groups := {}
var _prop_shadows: Array = []   # prop groups that cast shadows (High), for set_detail
var detail := 0                   # 0 = as Quality set it; each step up draws less (set_detail)
var kept_crowd := PackedVector3Array()  # tools/test_crowd.gd: where each spectator stands
const CHUNK := 64
var crowd_count := 0
var forest_count := 0                # a rally stage's forest (stage_dressing.gd)
var edge_trees := 0                  # its edge forest (the nature pack's trees by the road)
var kept_edge: Array = []            # (tests) the edge forest's batches: [name, count]
var edge_rocks := 0
var solid_trunks := 0                # stage trees and rocks made solid (Dec 14: no walls on stages)
var solid_rocks := 0
var stage_road = null                # a rally stage's uneven surface (stage_road.gd)
var stage_spots: Array = []          # a rally stage's spectator points (jumps, hairpins, timing)
var crowd_spots := PackedVector3Array()  # update 63: where each spectator stands (crowd_fx reactions)
var crowd_mat: ShaderMaterial            # the spectators' shared material (its burst uniform)
var _spots := PackedVector3Array()  # where props stand, so spectators keep clear of them


func build(t, q: int = 2, at_time := "") -> void:
	track = t
	quality = q
	theme = THEMES.get(track.theme, THEMES.riviera).duplicate()
	var own := "night" if theme.night else ("dusk" if theme.get("dusk", false) else "day")
	time = at_time if at_time in TIME_LIGHT else own
	if time != own:
		# another time of day: the city stays, the light changes
		var l: Dictionary = TIME_LIGHT[time]
		for k in l:
			if k != "sun_el":
				theme[k] = l[k]
		if not l.has("amb_col"):
			theme.erase("amb_col")
		theme.sun = Vector2(l.sun_el, theme.sun.y)
	night = theme.night
	dusk = theme.get("dusk", false)
	if track.gravel and not night:
		# a gravel stage (build 133): the sun higher in the sky than on the circuits. At the
		# forest's 24 degree morning sun and the 5 degree dusk the chase camera looks into the sun
		# for most of the stage, and the car's shadow ran metres back toward it as a solid black
		# shape on the pale gravel.
		theme.sun = Vector2(maxf(float(theme.sun.x), 18.0 if dusk else 42.0), theme.sun.y)
	if night:
		# after dark every circuit has its street lamps lit and floodlights up
		theme.lamp = true
		theme.flood = true
	rng.seed = hash(track.id)
	_materials()
	_environment()
	# a gravel stage (rally, update 112): the road is surface 4 (loose stones), the verge grass
	_road_body = _static_body(4 if track.gravel else 0)
	_road_body.name = "RoadBody"
	_curb_body = _static_body(1)
	_curb_body.name = "KerbBody"
	_wall_body = _static_body(0)
	_wall_body.name = "WallBody"
	if track.gravel:
		_verge_body = _static_body(2)
		_verge_body.name = "VergeBody"
	if theme.get("offroad", false):
		# Off-Road Playground (build 160): offroad_park.gd builds all of it
		_flush_multimeshes()
		return
	if theme.get("freeway", false):
		# Freeway Loop (build 151): its own road, structures and scenery
		_ground()
		freeway = FreewayBuild.new()
		freeway.build(self)
		_flush_multimeshes()
		_reflections()
		return
	_road()
	_curbs()
	if track.gravel:
		_banks()
	else:
		_walls()
	_ground()
	_start_area()
	if track.p2p:
		_route_ends()
	_tunnels()
	if theme.get("open_in", false):
		# Stunt Park: only the outside of the perimeter road gets scenery (stunt_park.gd builds the rest)
		_buildings()
	else:
		_buildings()
		_trees_and_lamps()
		_landmarks()
		if track.gravel:
			stage_spots = StageDressing.dress(self).spots
		else:
			Sponsors.place(self)
		crowd_count = Crowd.populate(self)
	_flush_multimeshes()
	_edge_ranges()
	_reflections()


## Light cones under the street lamps after dark (build 143, "I want to really be wowed"): a soft
## shaft of warm light from each lamp head to the road, as if the night air held a little haze.
## Every cone on the track is one MultiMesh, one draw call, no lights: an open cone added onto
## what is behind it, brightest down its middle and fading at its edges, toward the ground, and
## with distance. Thicker in fog. Medium and High.
const CONE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
uniform vec4 col : source_color = vec4(1.0, 0.84, 0.6, 1.0);
uniform float strength = 0.1;
varying float h;
varying float dist;
void vertex() {
	h = VERTEX.y + 0.5;
	dist = length((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD);
}
void fragment() {
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.6);
	float fall = mix(0.2, 1.0, h * h);
	float far = 1.0 - smoothstep(70.0, 150.0, dist);
	float near = smoothstep(1.5, 7.0, dist);
	ALBEDO = col.rgb * strength * edge * fall * far * near;
}
"""


func _lamp_cones() -> void:
	if quality < 1 or not (night or dusk) or _cone_heads.is_empty():
		return
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.5
	cm.height = 1.0
	cm.radial_segments = 14
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	var sh := Shader.new()
	sh.code = CONE_SHADER
	cone_mat = ShaderMaterial.new()
	cone_mat.shader = sh
	cone_mat.set_shader_parameter("strength", 0.1 if night else 0.05)
	cm.material = cone_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cm
	mm.instance_count = _cone_heads.size()
	for k in _cone_heads.size():
		var head: Vector3 = _cone_heads[k]
		mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3(6.2, 7.2, 6.2)), head - Vector3(0, 3.6, 0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "LampCones"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mmi)


## A reflection of the city for the cars' paint and glass after dark (build 143): one probe the
## size of the whole circuit, drawn once while the race loads (UPDATE_ONCE: no cube map is drawn
## again during the race) from above the start line. By day the sky already gives the paint its
## reflection; at dusk and night the lit buildings, lamps and neon now show in the bodywork.
## Medium and High; Low keeps the sky alone.
func _reflections() -> void:
	if quality < 1 or not (night or dusk) or track.pts.size() < 2:
		return
	# the reflection atlas is set when the app starts (project.godot: 4 x 256). An update pack
	# can't change it, and an app installed before build 143 has the default 64 x 256, which
	# takes about 150 MB of VRAM: there, the probe is for High only.
	if int(ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count", 64)) > 8 and quality < 2:
		return
	var rp := ReflectionProbe.new()
	rp.name = "CityReflection"
	rp.update_mode = ReflectionProbe.UPDATE_ONCE
	rp.size = Vector3(4000, 600, 4000)
	rp.origin_offset = Vector3.ZERO
	rp.box_projection = false
	rp.interior = false
	rp.enable_shadows = false
	rp.max_distance = 600.0
	rp.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	rp.intensity = 0.9 if night else 0.7
	rp.mesh_lod_threshold = 8.0
	add_child(rp)
	rp.position = (track.pts[0] as Vector3) + Vector3(0, 6.0, 0)


## Polish part 3: the barrier, fence, pavement, runoff, kerb and retaining wall pieces stop
## drawing past 1.2 km. On a long route they were every second draw call at the start, most
## of them a few pixels across on the far side of the bay; the road itself still shows all the way.
func _edge_ranges() -> void:
	var far := [mats.wall, mats.tecpro, mats.fence, mats.sidewalk, mats.runoff, mats.retain, mats.curb]
	for c in get_children():
		if c is MeshInstance3D and c.mesh and c.visibility_range_end == 0.0 and c.mesh.surface_get_material(0) in far:
			c.visibility_range_end = 1200.0


# ------------------------------------------------------------------ materials & environment
func _shader_mat(code: String, params: Dictionary = {}) -> ShaderMaterial:
	var sh := Shader.new()
	# the toon look: cel-shaded light on the world too; the road keeps a soft sheen
	sh.code = Toon.code(code, code != Shaders.ROAD)
	var m := ShaderMaterial.new()
	m.shader = sh
	Shaders.bind_noise(m, code)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func _materials() -> void:
	var nf := 1.0 if night else 0.0
	mats.road = _shader_mat(Shaders.ROAD, {"base_col": Color(0.17, 0.175, 0.18) if not night else Color(0.2, 0.2, 0.21),
		"satin": 1.0 if night else (0.5 if dusk else 0.0)})
	mats.runoff = _shader_mat(Shaders.ROAD, {"base_col": Color(0.24, 0.24, 0.24), "line_col": Color(0.24, 0.24, 0.24)})
	if track.gravel:
		mats.road = _shader_mat(Shaders.GRAVEL)
		# the verge a rougher, darker forest grass, and the bank the same forest floor as the woods
		# behind it (Dec 14: the bright lawn made the stage look like a park road)
		mats.runoff = _shader_mat(Shaders.VERGE, {"col_a": Color(theme.ground_a).darkened(0.18), "col_b": Color(0.42, 0.35, 0.24)})
		mats.bank = _shader_mat(Shaders.GROUND, {"col_a": Color(theme.ground_a).darkened(0.1), "col_b": Color(0.36, 0.31, 0.2), "urban": 0.0, "wild": 1.0})
	mats.curb = _shader_mat(Shaders.CURB)
	mats.sidewalk = _shader_mat(Shaders.SIDEWALK, {"col": Color(0.62, 0.6, 0.57)})
	mats.wall = _shader_mat(Shaders.WALL, {"band1": theme.band1, "band2": theme.band2, "night": nf})
	mats.tecpro = _shader_mat(Shaders.WALL, {"tecpro": 1.0, "night": nf})
	mats.fence = _shader_mat(Shaders.FENCE)
	mats.ground = _shader_mat(Shaders.GROUND, {"col_a": theme.ground_a, "col_b": theme.ground_b, "urban": theme.urban, "wild": 1.0 if track.gravel else 0.0})
	mats.building = _shader_mat(Shaders.BUILDING, {"night": 1.0 if night else (0.35 if dusk else 0.0), "neon": theme.neon,
		"sky_a": theme.sky_hor, "sky_b": theme.sky_top})
	mats.roof = _shader_mat(Shaders.ROOF, {"col": theme.get("roof_col", Color(0.5, 0.3, 0.2))})
	mats.water = _shader_mat(Shaders.WATER, {"night": nf, "sky_tint": Color(theme.sky_hor), "city_col": Color(1.0, 0.72, 0.38) if not theme.has("amb_col") else Color(theme.amb_col).lerp(Color(1.0, 0.5, 0.9), 0.4)})
	mats.glow = _shader_mat(Shaders.LIGHTSTRIP, {"col": Color(1.0, 0.88, 0.66), "energy": 4.0 if night else (2.2 if dusk else 1.2)})
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.13, 0.15)
	dark.roughness = 0.6
	dark.metallic = 0.4
	mats.dark = dark
	var retain := StandardMaterial3D.new()
	retain.albedo_color = Color(0.62, 0.6, 0.56)
	retain.roughness = 0.95
	retain.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.retain = retain
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.9)
	white.roughness = 0.7
	mats.white = white
	for m in [dark, retain, white]:
		Toon.std(m, false)
	var check := _shader_mat("""shader_type spatial;
void fragment(){ vec2 g = floor(UV * vec2(40.0, 2.0)); float c = mod(g.x + g.y, 2.0); ALBEDO = vec3(mix(0.05, 0.92, c)); ROUGHNESS = 0.7; }""")
	mats.check = check


func _environment() -> void:
	env = Environment.new()
	var sky := Sky.new()
	sky_mat = _shader_mat(Shaders.SKY, {"top": theme.sky_top, "horizon": theme.sky_hor, "bottom": theme.sky_bot,
		"sun_col": theme.sun_col, "stars": theme.stars, "glow": theme.glow, "sun_size": 0.012 if night else 0.02})
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# the light (build 143, Jesse's graphics brief): the ambient was as bright as the key light, and
	# brighter after dark than by day, so shade never went dark and night tracks washed out. Now
	# the ambient is a fraction of the sun: shade is deep and moody (midnight blue at night, warm
	# at dusk), the one shadowed key light is stronger, and ACES tone mapping rolls the highlights
	# off so lamps and neon glow without blowing out. The theme values are kept as the art set them
	# and scaled here, so every track and variant follows one rule.
	var mood := "night" if night else ("dusk" if dusk else "day")
	if night:
		# a cool, deep fill in the theme's own tint (neon tracks keep their violet), well below the old 1.25
		var nc: Color = theme.get("amb_col", Color(0.35, 0.42, 0.62))
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = nc.lerp(Color(0.16, 0.24, 0.52), 0.45)
		env.ambient_light_energy = float(theme.amb) * 0.5
	elif dusk:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(theme.sky_hor).lerp(Color(0.62, 0.48, 0.52), 0.55)
		env.ambient_light_energy = float(theme.amb) * 0.62
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = float(theme.amb) * 0.52
	env.ambient_light_sky_contribution = 1.0 if not (night or dusk) else 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# ACES sits darker and richer than Filmic for the same light: lift the exposure to match the
	# mid tones, so the extra contrast goes into the shade and the highlights, not the whole frame
	env.tonemap_exposure = float(theme.exposure) * {"day": 1.0, "dusk": 1.08, "night": 1.06}[mood]
	env.tonemap_white = 6.0
	# glow: only what is brighter than white (lamps, brake lights, neon, the low sun) blooms; two
	# mid-size levels on High, one on Medium, none on Low. No bloom on the whole frame.
	env.glow_enabled = quality >= 1
	env.glow_normalized = true
	for lv in 7:
		env.set_glow_level(lv, 0.0)
	env.set_glow_level(2, 1.0)
	if quality >= 2:
		env.set_glow_level(4, 0.6)
	env.glow_intensity = {"day": 0.45, "dusk": 0.7, "night": 1.0}[mood]
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0 if night else 1.15
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if not night else Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	# depth fog in the horizon's own colour, so the far city sinks into the sky behind it and the
	# circuit in front stands out
	env.fog_light_color = Color(theme.fog).lerp(Color(theme.sky_hor), 0.45)
	# (build 144) clear days read crisper: thinner haze and less of the sky's colour in it, a
	# little more colour and contrast; dusk and night keep their atmosphere
	env.fog_density = float(theme.fog_d) * (0.7 if mood == "day" else 1.0)
	env.fog_sky_affect = 0.25
	env.fog_aerial_perspective = 0.2 if mood == "day" else 0.35
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12 if mood == "day" else 1.04
	env.adjustment_contrast = 1.12 if mood == "day" else 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	var s: Vector2 = theme.sun
	sun.rotation_degrees = Vector3(-s.x, s.y, 0)
	sun.light_color = theme.sun_col
	# the key light carries more of the scene now the fill is lower (build 143)
	sun.light_energy = float(theme.sun_e) * (1.18 if not night else 1.45)
	sun.shadow_enabled = quality >= 1
	if track.gravel:
		# shade, not ink: on a bright gravel road a full toon shadow reads as a hole in the road
		sun.shadow_opacity = 0.7
	# high: two sharp cascades out to 120 m on a 4k map (build 23: four cascades drew every
	# shadow caster four times, too much for a phone); medium: two cascades, 90 m on a 2k map
	# update 51: High shares Medium's 2k map, with the near cascade pulled in to 17 m so shadows
	# around the cars stay as sharp as before, and the far one out to 110 m
	if quality >= 2:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 110.0
		sun.directional_shadow_split_1 = 0.155
		sun.directional_shadow_blend_splits = true
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 90.0
		sun.directional_shadow_split_1 = 0.22
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_blur = 1.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 0.8
	sun.light_angular_distance = 0.5
	# (update 129) on a layer of its own, which the cockpit's mirror camera leaves out: the mirror
	# lights the world behind with a shadowless copy instead of drawing these shadows a second time
	sun.layers = Cockpit.SUN_LAYER
	add_child(sun)


## Fog: thick low cloud over the circuit, soft light and the far end of every straight gone grey.
## Grip is as in the dry; what changes is how far ahead you can see.
func set_fog() -> void:
	fog = true
	var mist := Color(0.72, 0.75, 0.78)
	if dusk:
		mist = Color(0.7, 0.58, 0.55)
	elif night:
		mist = Color(0.1, 0.11, 0.14)
	sky_mat.set_shader_parameter("top", Color(theme.sky_top).lerp(mist * 0.9, 0.85))
	sky_mat.set_shader_parameter("horizon", Color(theme.sky_hor).lerp(mist, 0.9))
	sky_mat.set_shader_parameter("bottom", Color(theme.sky_bot).lerp(mist * 0.8, 0.8))
	mats.building.set_shader_parameter("sky_a", mist)
	mats.building.set_shader_parameter("sky_b", mist * 0.9)
	sky_mat.set_shader_parameter("sun_col", Color(theme.sun_col) * 0.25)
	sky_mat.set_shader_parameter("stars", 0.0)
	sun.light_energy = float(theme.sun_e) * (0.55 if not night else 0.8) * 1.25
	sun.shadow_blur = 3.0
	sun.shadow_opacity = 0.55
	env.fog_light_color = mist
	env.fog_light_energy = 1.0
	env.fog_density = 0.0085 if not night else 0.007
	env.fog_sky_affect = 1.0
	env.fog_aerial_perspective = 0.0
	env.adjustment_saturation = 0.85
	env.adjustment_contrast = 1.0
	if cone_mat:
		cone_mat.set_shader_parameter("strength", 0.22 if night else 0.12)
	if wet:
		env.fog_density *= 0.85


## Rain: wet tarmac with puddles, an overcast sky, low soft sun and thicker spray-grey air.
func set_wet() -> void:
	wet = true
	mats.road.set_shader_parameter("wet", 1.0)
	mats.runoff.set_shader_parameter("wet", 0.8)
	if mats.has("curb"):
		mats.curb.set_shader_parameter("wet", 1.0)
	if night or dusk:
		# the wet road reflects the street lamps and the city glow
		var sheen := Color(0.95, 0.8, 0.62).lerp(Color(theme.glow), 0.3) * (0.7 if night else 0.35)
		mats.road.set_shader_parameter("sheen_col", sheen)
		mats.runoff.set_shader_parameter("sheen_col", sheen * 0.6)
	var grey := Color(0.46, 0.5, 0.55) if not night else Color(0.06, 0.07, 0.09)
	sky_mat.set_shader_parameter("top", Color(theme.sky_top).lerp(grey * 0.8, 0.8))
	sky_mat.set_shader_parameter("horizon", Color(theme.sky_hor).lerp(grey * 1.15, 0.8))
	sky_mat.set_shader_parameter("bottom", Color(theme.sky_bot).lerp(grey * 0.7, 0.7))
	mats.building.set_shader_parameter("sky_a", Color(theme.sky_hor).lerp(grey * 1.15, 0.8))
	mats.building.set_shader_parameter("sky_b", Color(theme.sky_top).lerp(grey * 0.8, 0.8))
	sky_mat.set_shader_parameter("sun_col", Color(theme.sun_col) * 0.12)
	sky_mat.set_shader_parameter("glow", Color(theme.glow) * 0.4)
	sky_mat.set_shader_parameter("stars", 0.0)
	sun.light_energy = float(theme.sun_e) * (0.38 if not night else 0.7) * 1.25
	sun.shadow_blur = 2.6
	sun.shadow_opacity = 0.7
	# (build 82, Jesse: slightly lower visibility in the rain; was 2.4x)
	env.fog_density = float(theme.fog_d) * 3.2
	env.fog_light_color = grey * (1.2 if not night else 1.6)
	env.adjustment_saturation = 0.9
	env.adjustment_contrast = 1.02
	if not (night or dusk):
		# overcast: the sky fills more of the light than on a clear day (scaled like _environment)
		env.ambient_light_energy = float(theme.amb) * 0.85


func _static_body(surface: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	b.set_meta("surface", surface)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.35 if surface != 0 else 0.6
	pm.bounce = 0.1
	b.physics_material_override = pm
	add_child(b)
	return b


func _add_mesh(arrays: Array, mat: Material, shadows: bool = false, body: StaticBody3D = null) -> MeshInstance3D:
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if body:
		var cs := CollisionShape3D.new()
		var sh := ConcavePolygonShape3D.new()
		var faces := PackedVector3Array()
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		faces.resize(idx.size())
		for k in idx.size():
			faces[k] = v[idx[k]]
		sh.set_faces(faces)
		sh.backface_collision = true
		cs.shape = sh
		body.add_child(cs)
	return mi


## Ribbon between two rows of points. rows: Array of PackedVector3Array (same length), uvs per row.
func _ribbon(rows: Array, u: PackedFloat32Array, vcoord: PackedFloat32Array, uv2: PackedVector2Array = PackedVector2Array(), flip: bool = false, cols: Array = []) -> Array:
	var nr := rows.size()
	var nc: int = rows[0].size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()
	for c in nc:
		for r in nr:
			verts.append(rows[r][c])
			uvs.append(Vector2(u[r], vcoord[c]))
			if not uv2.is_empty():
				uv2s.append(uv2[c])
	# normals from neighbours
	norms.resize(verts.size())
	for c in nc:
		for r in nr:
			var p: Vector3 = rows[r][c]
			var a: Vector3 = rows[mini(r + 1, nr - 1)][c] - rows[maxi(r - 1, 0)][c]
			var b: Vector3 = rows[r][mini(c + 1, nc - 1)] - rows[r][maxi(c - 1, 0)]
			var nn := a.cross(b).normalized()
			if flip:
				nn = -nn
			norms[c * nr + r] = nn if nn.length() > 0.5 else Vector3.UP
	for c in nc - 1:
		for r in nr - 1:
			var i0 := c * nr + r
			var i1 := i0 + 1
			var i2 := i0 + nr
			var i3 := i2 + 1
			if flip:
				idx.append_array([i0, i1, i2, i1, i3, i2])
			else:
				idx.append_array([i0, i2, i1, i1, i2, i3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if not uv2s.is_empty():
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
	if not cols.is_empty():
		# vertex colours per row, laid out like the vertices
		var vc := PackedColorArray()
		vc.resize(verts.size())
		for c in nc:
			for r in nr:
				vc[c * nr + r] = cols[r][c]
		arr[Mesh.ARRAY_COLOR] = vc
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


## Basis with its own axes scaled (columns), unlike Basis.scaled which scales world axes.
static func _sb(b: Basis, sc: Vector3) -> Basis:
	return Basis(b.x * sc.x, b.y * sc.y, b.z * sc.z)


func _up(i: int) -> Vector3:
	return track.right[track.idx(i)].cross(track.fwd[track.idx(i)]).normalized()


## Where the built road starts and ends, in metres along the data (a route's run-up is negative).
func _s0() -> float:
	return track.b0 * track.step


func _s1() -> float:
	return track.b1 * track.step


# ------------------------------------------------------------------ road, runoff, curbs
func _road() -> void:
	if track.gravel:
		_stage_road()
		return
	var n: int = track.b1
	var c0: int = track.b0
	while c0 < n:
		var c1 := mini(c0 + CHUNK, n)
		var cnt := c1 - c0 + 1
		var L := PackedVector3Array()
		var R := PackedVector3Array()
		var OL := PackedVector3Array()
		var OR_ := PackedVector3Array()
		var v := PackedFloat32Array()
		var uv2 := PackedVector2Array()
		for k in cnt:
			var i: int = track.idx(c0 + k)
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var h: float = track.half[i]
			L.append(p - r * h)
			R.append(p + r * h)
			OL.append(p - r * track.wall_l[i] + Vector3(0, -0.01, 0))
			OR_.append(p + r * track.wall_r[i] + Vector3(0, -0.01, 0))
			v.append((c0 + k) * track.step)
			uv2.append(Vector2((h + track.line[i]) / (2.0 * h), 2.0 * h))
		_add_mesh(_ribbon([L, R], PackedFloat32Array([0.0, 1.0]), v, uv2), mats.road, false, _road_body)
		var vb: StaticBody3D = _verge_body if _verge_body else _road_body
		var ul := PackedFloat32Array([1.0, 0.0]) if track.gravel else PackedFloat32Array([0.0, 1.0])
		_add_mesh(_ribbon([OL, L], ul, v), mats.runoff, false, vb)
		_add_mesh(_ribbon([R, OR_], PackedFloat32Array([0.0, 1.0]), v), mats.runoff, false, vb)
		c0 = c1


## A gravel stage's road (Dec 14): the surface is uneven in the mesh the tyres run on (crown,
## banked and off-camber bends, berms, swells, potholes; stage_road.gd), one row a metre and nine
## across, and the verge beside it drops into a ditch on the inside of the bends.
func _stage_road() -> void:
	stage_road = StageRoad.new(track)
	var sr = stage_road
	var cols: Array = StageRoad.COLS
	var sub: int = StageRoad.SUB
	var n: int = track.b1
	var c0: int = track.b0
	while c0 < n:
		var c1 := mini(c0 + CHUNK, n)
		var rows := []
		var shade := []
		for q in cols.size():
			rows.append(PackedVector3Array())
			shade.append(PackedColorArray())
		var OL := PackedVector3Array()
		var DL := PackedVector3Array()
		var DR := PackedVector3Array()
		var OR_ := PackedVector3Array()
		var v := PackedFloat32Array()
		var uv2 := PackedVector2Array()
		for k in (c1 - c0) * sub + 1:
			var fi := float(c0) + float(k) / sub
			var i: int = track.idx(int(round(fi)))
			var h: float = track.half[i]
			for q in cols.size():
				rows[q].append(sr.point(fi, float(cols[q]) * h))
				shade[q].append(Color(1.0 - sr.dip, 1.0 - sr.crest, 1.0))
			var p: Vector3 = sr.point(fi, 0.0) - Vector3(0, sr.height(fi, 0.0), 0)
			var r: Vector3 = track.right[i]
			var c: float = sr.cb[i]
			# the ditch: deeper on the inside of a bend (curv > 0 turns right, the inside is right)
			var dl := 0.1 + 0.28 * clampf(-c * 25.0, 0.0, 1.0)
			var dr := 0.1 + 0.28 * clampf(c * 25.0, 0.0, 1.0)
			var wl: float = track.wall_l[i]
			var wr: float = track.wall_r[i]
			DL.append(p - r * lerpf(h, wl, 0.45) + Vector3(0, -dl * sr.calm[i], 0))
			DR.append(p + r * lerpf(h, wr, 0.45) + Vector3(0, -dr * sr.calm[i], 0))
			OL.append(p - r * wl + Vector3(0, -0.01, 0))
			OR_.append(p + r * wr + Vector3(0, -0.01, 0))
			v.append(fi * track.step)
			uv2.append(Vector2((h + track.line[i]) / (2.0 * h), 2.0 * h))
		var us := PackedFloat32Array()
		for q in cols.size():
			us.append((float(cols[q]) + 1.0) * 0.5)
		var mi := _add_mesh(_ribbon(rows, us, v, uv2, false, shade), mats.road, false, _road_body)
		mi.name = "StageRoad"
		_add_mesh(_ribbon([OL, DL, rows[0]], PackedFloat32Array([1.0, 0.5, 0.0]), v), mats.runoff, false, _verge_body)
		_add_mesh(_ribbon([rows[cols.size() - 1], DR, OR_], PackedFloat32Array([0.0, 0.5, 1.0]), v), mats.runoff, false, _verge_body)
		c0 = c1


func _curbs() -> void:
	for cb in track.curbs:
		var a: int = cb[0]
		var cnt: int = cb[1]
		var side: float = cb[2]
		var rows := [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
		var v := PackedFloat32Array()
		for k in cnt + 1:
			var i: int = track.idx(a + k)
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i] * side
			var h: float = track.half[i]
			var ramp := clampf(minf(k, cnt - k) / 3.0, 0.0, 1.0)
			# update 102: on the inside of the tightest hairpins the kerb narrows so it can't fold
			# back on itself (a folded kerb stood up to 14 cm proud at the Old City castle)
			var o2 := minf(h + 1.25, track.edge_cap(i, side))
			var o1 := clampf(o2 - 0.9, h - 0.3, h + 0.35)
			rows[0].append(p + r * (h - 0.35) + Vector3(0, 0.004, 0))
			rows[1].append(p + r * o1 + Vector3(0, 0.035 * ramp + 0.004, 0))
			rows[2].append(p + r * maxf(o2, o1 + 0.05) + Vector3(0, 0.02 * ramp + 0.004, 0))
			v.append((a + k) * track.step)
		var rr := rows if side > 0 else [rows[2], rows[1], rows[0]]
		_add_mesh(_ribbon(rr, PackedFloat32Array([0.0, 0.5, 1.0]), v), mats.curb, false, _curb_body)


# ------------------------------------------------------------------ rally roadside (update 112, 134)
## A gravel stage has no barriers. Build 134 (Jesse: "these super big unnatural barrier bumps ...
## makes it look and feel generic. You dont ever see this on real rally tracks"): the earth bank
## that rose up to 1.5 m along both sides of the whole stage is gone. Past the verge and its
## ditch the forest floor simply carries on, a little lumpy and nearly level, into the hillside
## the road was cut through (a cutting rising on one side, the ground falling away on the
## other). A car that runs wide drops into the ditch and goes on into the trees: the trees and
## rocks are solid (StageDressing._solid_props) and the only wall is _stage_boundary, 50 m out.
## The roadside is solid grass (surface 2).
var _bank_body: StaticBody3D
const ROADSIDE_FAR := 6.0   # metres past the verge where the roadside meets the hillside mesh

## The near roadside at sample i on one side: x is how far past the verge it runs before it
## turns toward the hillside, y its height there above the road's centre line (a few cm of lumps
## and hollows wandering along the road, never a ridge). Narrower on the inside of tight bends,
## where it must not fold back on itself. (The name is kept from the old bank: StageDressing
## places the trees from it.)
func bank_shape(i: int, side: float) -> Vector2:
	var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
	var room := maxf(track.edge_cap(i, side) - w, 0.6)
	var s: float = float(i) * track.step
	var wob := 0.5 + 0.3 * sin(s * 0.041 + side * 1.7) + 0.2 * sin(s * 0.137 + side * 4.1)
	var lump := 0.5 + 0.5 * sin(s * 0.29 + side * 2.3)
	var face := minf(lerpf(1.2, 2.0, wob), room * 0.5)
	var y := lerpf(-0.12, 0.08, lump) * lerpf(0.6, 1.0, wob) - 0.04
	return Vector2(face, y)


## How far out the roadside runs at sample i before the hillside mesh takes over, and the
## height it ends at (tucked a little under the hillside so no seam shows).
func _roadside_far(i: int, side: float) -> Vector2:
	var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
	var room := maxf(track.edge_cap(i, side) - w, 0.6)
	var far := minf(ROADSIDE_FAR, room * 0.8)
	var p: Vector3 = track.pts[i]
	var r: Vector3 = track.right[i] * side
	return Vector2(far, ground_h(p + r * (w + far)) - p.y - 0.25)


## Height above the road's centre line of the ground beside a gravel stage, off metres to one side
## of sample i: the verge and its ditch, the roadside, then the hillside.
func stage_side_y(i: int, side: float, off: float) -> float:
	var p: Vector3 = track.pts[i]
	var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
	var h: float = track.half[i]
	if off <= w:
		var e: float = stage_road.height(float(i), side * h) if stage_road else 0.0
		return p.y + lerpf(e, -0.12, clampf((off - h) / maxf(w - h, 0.1), 0.0, 1.0))
	var bs := bank_shape(i, side)
	var fr := _roadside_far(i, side)
	var o := off - w
	if o <= bs.x:
		return p.y + lerpf(-0.02, bs.y, smoothstep(0.0, 1.0, o / bs.x))
	if o <= fr.x:
		return p.y + lerpf(bs.y, fr.y, (o - bs.x) / maxf(fr.x - bs.x, 0.1))
	var r: Vector3 = track.right[i] * side
	return ground_h(p + r * off)


func _banks() -> void:
	_bank_body = _static_body(2)
	_bank_body.name = "RoadsideBody"
	var n: int = track.b1
	for side in [-1.0, 1.0]:
		var c0: int = track.b0
		while c0 < n:
			var c1 := mini(c0 + CHUNK, n)
			var cnt := c1 - c0 + 1
			var r0 := PackedVector3Array()
			var r1 := PackedVector3Array()
			var r2 := PackedVector3Array()
			var v := PackedFloat32Array()
			for k in cnt:
				var i: int = track.idx(c0 + k)
				var p: Vector3 = track.pts[i]
				var r: Vector3 = track.right[i] * side
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var bs := bank_shape(i, side)
				var fr := _roadside_far(i, side)
				r0.append(p + r * w + Vector3(0, -0.02, 0))
				r1.append(p + r * (w + bs.x) + Vector3(0, bs.y, 0))
				r2.append(p + r * (w + maxf(fr.x, bs.x + 0.1)) + Vector3(0, fr.y, 0))
				v.append((c0 + k) * track.step)
			var flip = side < 0
			_add_mesh(_ribbon([r0, r1, r2], PackedFloat32Array([0.0, 0.3, 1.0]), v, PackedVector2Array(), flip), mats.bank, false, _bank_body)
			c0 = c1
	_stage_boundary()


const STAGE_BOUND := 50.0
## The one invisible wall on a stage: a tall sheet 50 m out from the bank on each side, only
## where that line is 50 m from every stretch of road (between two switchbacks there is none,
## and a car can tumble from one down onto the other). It stands from below the hillside to well
## above it, so a car rolling down the slope is caught.
func _stage_boundary() -> void:
	var n: int = track.b1
	for side in [-1.0, 1.0]:
		var run_b := PackedVector3Array()
		var run_t := PackedVector3Array()
		var ks: Array = range(track.b0, n + 1, 3)
		ks.append(-1)   # closes the last run
		for k in ks:
			var ok := false
			var q := Vector3.ZERO
			if k >= 0:
				var i: int = track.idx(k)
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var off: float = w + bank_shape(i, side).x + 0.9 + STAGE_BOUND
				q = track.pts[i] + track.right[i] * side * off
				var j: int = track.nearest(q, 6)
				var d: float = Vector2(track.pts[j].x - q.x, track.pts[j].z - q.z).length() - track.half[j]
				ok = d > STAGE_BOUND - 4.0
				if ok:
					q.y = ground_h(q)
			if ok:
				run_b.append(q + Vector3(0, -8.0, 0))
				run_t.append(q + Vector3(0, 14.0, 0))
				continue
			if run_b.size() >= 2:
				var faces := PackedVector3Array()
				for m in run_b.size() - 1:
					faces.append_array([run_b[m], run_t[m], run_t[m + 1], run_b[m], run_t[m + 1], run_b[m + 1]])
				var sh := ConcavePolygonShape3D.new()
				sh.set_faces(faces)
				sh.backface_collision = true
				var cs := CollisionShape3D.new()
				cs.shape = sh
				_wall_body.add_child(cs)
			run_b = PackedVector3Array()
			run_t = PackedVector3Array()


# ------------------------------------------------------------------ walls
func _walls() -> void:
	var n: int = track.b1
	for side in [-1.0, 1.0]:
		if theme.get("open_in", false) and side == inner_side():
			continue
		var verge := _room(side, 5.0)
		var c0: int = track.b0
		while c0 < n:
			var c1 := mini(c0 + CHUNK, n)
			var cnt := c1 - c0 + 1
			var bot := PackedVector3Array()
			var top := PackedVector3Array()
			var cap := PackedVector3Array()
			var ftop := PackedVector3Array()
			var back := PackedVector3Array()
			var sw_in := PackedVector3Array()
			var sw_out := PackedVector3Array()
			var foot := PackedVector3Array()
			var sw_foot := PackedVector3Array()
			var drop := 0.0
			var v := PackedFloat32Array()
			var tec := 0.0
			for k in cnt:
				var i: int = track.idx(c0 + k)
				var p: Vector3 = track.pts[i]
				var r: Vector3 = track.right[i] * side
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var c: float = track.curv[i] * side  # < 0: this side is the outside of the bend
				if -c > 1.0 / 70.0:
					tec += 1.0
				bot.append(p + r * w + Vector3(0, -0.05, 0))
				top.append(p + r * (w + 0.12) + Vector3(0, 1.05, 0))
				cap.append(p + r * (w + 0.45) + Vector3(0, 1.05, 0))
				ftop.append(p + r * (w + 0.3) + Vector3(0, 3.6, 0))
				back.append(p + r * (w + 0.55) + Vector3(0, -0.05, 0))
				sw_in.append(p + r * (w + 0.5) + Vector3(0, 0.12, 0))
				var vw: float = maxf(verge[i], 0.6)
				sw_out.append(p + r * (w + vw) + Vector3(0, 0.12, 0))
				var gw := ground_h(p + r * w)
				var gs := ground_h(p + r * (w + vw))
				foot.append(Vector3(bot[k].x, minf(bot[k].y, gw - 0.4), bot[k].z))
				sw_foot.append(Vector3(sw_out[k].x, minf(sw_out[k].y, gs - 0.4), sw_out[k].z))
				drop = maxf(drop, bot[k].y - gw)
				v.append((c0 + k) * track.step)
			var mat: Material = mats.tecpro if tec > cnt * 0.4 else mats.wall
			var flip = side < 0
			_add_mesh(_ribbon([bot, top, cap, back], PackedFloat32Array([0.0, 1.0, 1.0, 0.0]), v, PackedVector2Array(), flip), mat, true)
			var cap_mid := PackedVector3Array()
			for k in cnt:
				cap_mid.append((top[k] + cap[k]) * 0.5)
			_add_mesh(_ribbon([cap_mid, ftop], PackedFloat32Array([0.0, 1.0]), v, PackedVector2Array(), flip), mats.fence, false)
			_add_mesh(_ribbon([sw_in, sw_out], PackedFloat32Array([0.0, 1.0]), v, PackedVector2Array(), flip), mats.sidewalk, false)
			if drop > 0.3:
				# retaining walls where the road runs above the surrounding ground
				_add_mesh(_ribbon([foot, bot], PackedFloat32Array([0.0, 1.0]), v, PackedVector2Array(), flip), mats.retain, true)
				_add_mesh(_ribbon([sw_foot, sw_out], PackedFloat32Array([0.0, 1.0]), v, PackedVector2Array(), not flip), mats.retain, true)
			# collision: a tall vertical sheet on the barrier line
			var cb := PackedVector3Array()
			var ct := PackedVector3Array()
			for k in cnt:
				cb.append(bot[k] + Vector3(0, -0.6, 0))
				ct.append(bot[k] + Vector3(0, 2.4, 0))
			var arr := _ribbon([cb, ct], PackedFloat32Array([0.0, 1.0]), v)
			var cs := CollisionShape3D.new()
			var sh := ConcavePolygonShape3D.new()
			var faces := PackedVector3Array()
			var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for q in arr[Mesh.ARRAY_INDEX]:
				faces.append(vv[q])
			sh.set_faces(faces)
			sh.backface_collision = true
			cs.shape = sh
			_wall_body.add_child(cs)
			c0 = c1


# ------------------------------------------------------------------ ground & water
func _ground() -> void:
	var g: Dictionary = track_json_ground()
	var w: int = g.w
	var h: int = g.h
	var res: float = g.res
	var x0: float = g.x0
	var z0: float = g.z0
	var data: Array = g.data
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(w * h)
	norms.resize(w * h)
	for j in h:
		for i in w:
			verts[j * w + i] = Vector3(x0 + i * res, data[j * w + i], z0 + j * res)
	for j in h:
		for i in w:
			var hl: float = data[j * w + maxi(i - 1, 0)]
			var hr: float = data[j * w + mini(i + 1, w - 1)]
			var hd: float = data[maxi(j - 1, 0) * w + i]
			var hu: float = data[mini(j + 1, h - 1) * w + i]
			norms[j * w + i] = Vector3(hl - hr, 2.0 * res, hd - hu).normalized()
	# in tiles (update 83), so the long routes' ground is skipped where it is out of view; a
	# circuit's ground is small enough to stay one piece
	# (polish part 2: circuits are tiled too, so their far ground can use the coarse versions)
	var tile := 64
	var tj := 0
	while tj < h - 1:
		var ti := 0
		var j1 := mini(tj + tile, h - 1)
		while ti < w - 1:
			var i1 := mini(ti + tile, w - 1)
			var tv := PackedVector3Array()
			var tn := PackedVector3Array()
			var tx := PackedInt32Array()
			var cw := i1 - ti + 1
			for j in range(tj, j1 + 1):
				for i in range(ti, i1 + 1):
					tv.append(verts[j * w + i])
					tn.append(norms[j * w + i])
			for j in j1 - tj:
				for i in i1 - ti:
					var a := j * cw + i
					tx.append_array([a, a + 1, a + cw, a + 1, a + cw + 1, a + cw])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = tv
			arr[Mesh.ARRAY_NORMAL] = tn
			arr[Mesh.ARRAY_INDEX] = tx
			var mi := _add_mesh(arr, mats.ground, false)
			mi.name = "Ground"
			if true:
				# polish part 2: coarser versions of each route tile for the distance, so a far
				# hillside costs a quarter or a sixteenth of the triangles. Each is used only where
				# its height error is under a pixel on screen.
				var am := ArrayMesh.new()
				am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], _ground_lods(tv, cw, j1 - tj + 1))
				am.surface_set_material(0, mats.ground)
				mi.mesh = am
			ti = i1
		tj = j1

	# safety collider below everything (if a car ever clears a wall)
	var body := _static_body(2)
	body.name = "GroundBody"
	var cs := CollisionShape3D.new()
	var hm := HeightMapShape3D.new()
	hm.map_width = w
	hm.map_depth = h
	var fd := PackedFloat32Array(data)
	hm.map_data = fd
	cs.shape = hm
	cs.position = Vector3(x0 + (w - 1) * res * 0.5, 0, z0 + (h - 1) * res * 0.5)
	cs.scale = Vector3(res, 1, res)
	body.add_child(cs)
	if track.water != null:
		var wm := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(w * res + 2000, h * res + 2000)
		pm.subdivide_depth = 0
		pm.subdivide_width = 0
		wm.mesh = pm
		wm.material_override = mats.water
		wm.position = Vector3(x0 + w * res * 0.5, -0.7, z0 + h * res * 0.5)
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(wm)


var _ground_cache := {}
## Coarse index lists for one ground tile (every 2nd and 4th vertex), keyed by the largest
## height error each one makes, which is how the renderer picks when to switch.
func _ground_lods(tv: PackedVector3Array, cw: int, ch: int) -> Dictionary:
	var out := {}
	var last := 0.0
	for st: int in [2, 4]:
		if (cw - 1) % st != 0 or (ch - 1) % st != 0:
			break
		var err := 0.0
		for j in ch:
			for i in cw:
				if i % st == 0 and j % st == 0:
					continue
				var i0 := (i / st) * st
				var j0 := (j / st) * st
				var i1 := mini(i0 + st, cw - 1)
				var j1 := mini(j0 + st, ch - 1)
				var fx := float(i - i0) / st
				var fz := float(j - j0) / st
				var a := lerpf(tv[j0 * cw + i0].y, tv[j0 * cw + i1].y, fx)
				var b := lerpf(tv[j1 * cw + i0].y, tv[j1 * cw + i1].y, fx)
				err = maxf(err, absf(tv[j * cw + i].y - lerpf(a, b, fz)))
		var ix := PackedInt32Array()
		for j in range(0, ch - 1, st):
			for i in range(0, cw - 1, st):
				var a := j * cw + i
				var r := st * cw
				ix.append_array([a, a + st, a + r, a + st, a + r + st, a + r])
		last = maxf(maxf(err, 0.3), last + 0.01)
		out[last] = ix
	return out


func track_json_ground() -> Dictionary:
	if _ground_cache.is_empty():
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%s.json" % track.id))
		_ground_cache = d.ground
	return _ground_cache


func ground_h(p: Vector3) -> float:
	var g := track_json_ground()
	var fx: float = (p.x - g.x0) / g.res
	var fz: float = (p.z - g.z0) / g.res
	var i := clampi(int(fx), 0, g.w - 2)
	var j := clampi(int(fz), 0, g.h - 2)
	var tx := clampf(fx - i, 0.0, 1.0)
	var tz := clampf(fz - j, 0.0, 1.0)
	var d: Array = g.data
	var w: int = g.w
	var a: float = lerpf(d[j * w + i], d[j * w + i + 1], tx)
	var b: float = lerpf(d[(j + 1) * w + i], d[(j + 1) * w + i + 1], tx)
	return lerpf(a, b, tz)


func is_water(p: Vector3) -> bool:
	return track.water != null and ground_h(p) < -1.0


# ------------------------------------------------------------------ props
func _prop(name: String) -> Dictionary:
	if _props.has(name):
		return _props[name]
	var path := "res://assets/props/kenney/%s.glb" % name
	if not ResourceLoader.exists(path):
		path = "res://assets/props/nature/%s.fbx" % name
	var scn: PackedScene = load(path)
	var inst := scn.instantiate()
	var mi: MeshInstance3D = _find_mesh(inst)
	var info := {}
	if mi:
		var aabb := mi.get_aabb()
		info = {"mesh": _toon_mesh(mi.mesh), "aabb": aabb, "base": Vector3(aabb.position.x + aabb.size.x * 0.5, aabb.position.y, aabb.position.z + aabb.size.z * 0.5), "xf": mi.transform}
	inst.free()
	_props[name] = info
	return info


## A prop's mesh with cel-shaded materials (the original is shared with other scenes).
func _toon_mesh(mesh: Mesh) -> Mesh:
	if not Toon.on or not (mesh is ArrayMesh):
		return mesh
	var m := mesh.duplicate() as ArrayMesh
	for i in m.get_surface_count():
		var mat := m.surface_get_material(i)
		if mat is BaseMaterial3D:
			var t := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
			Toon.std(t, false)
			m.surface_set_material(i, t)
	return m


func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var m := _find_mesh(c)
		if m:
			return m
	return null


## Horizontal reach (metres from the trunk) of prop `name` at scale s, counting only the parts
## below 5 m, where a car could run into them; a crown higher up may hang over the road.
var _reach_cache := {}
func _prop_radius(name: String, s: float, any_height := false) -> float:
	if not _reach_cache.has(name):
		var info := _prop(name)
		var pts := PackedVector2Array()  # (distance from the base, height above it)
		if not info.is_empty():
			var mesh: Mesh = info.mesh
			var xf: Transform3D = info.xf
			var off: Vector3 = xf.basis * info.base
			for si in mesh.get_surface_count():
				for v in mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
					var q: Vector3 = xf.basis * v - off
					pts.append(Vector2(Vector2(q.x, q.z).length(), q.y))
		_reach_cache[name] = pts
	var r := 0.0
	for p in _reach_cache[name]:
		if any_height or p.y * s < 5.0:
			r = maxf(r, p.x * s)
	return r


## True when a plant of crown radius `reach` at pos stays wholly behind the barriers and catch
## fence of every stretch of road nearby, at any height (build 21: crowns used to lean over the
## fence and branches poked through it onto the kerbs).
func _behind_fence(pos: Vector3, reach: float) -> bool:
	var need := reach + 0.4
	var cells := int(ceil((need + 30.0) / track._cell))
	var k: Vector2i = track._key(pos)
	for dx in range(-cells, cells + 1):
		for dz in range(-cells, cells + 1):
			var kk := Vector2i(k.x + dx, k.y + dz)
			if not track._grid.has(kk):
				continue
			for j in track._grid[kk]:
				var rel: Vector3 = pos - track.pts[j]
				rel.y = 0.0
				var lat: float = rel.dot(track.right[j])
				var w: float = track.wall_r[j] if lat > 0.0 else track.wall_l[j]
				if rel.length() < w + need:
					return false
	return true


## Queue an instance of prop `name` standing at `pos`, facing `facing` (the prop's +Z), scaled by s.
func place(name: String, pos: Vector3, facing: Vector3, s: float, shadows: bool = true) -> void:
	var info := _prop(name)
	if info.is_empty():
		return
	var z := Vector3(facing.x, 0, facing.z).normalized()
	if z.length() < 0.5:
		z = Vector3.FORWARD
	var x := Vector3.UP.cross(z).normalized()
	var b := _sb(Basis(x, Vector3.UP, z), Vector3(s, s, s))
	var mxf: Transform3D = info.xf
	var off: Vector3 = mxf.basis * info.base
	var xf := Transform3D(b, pos) * Transform3D(mxf.basis, -off)
	_spots.append(pos)
	_queue(name, info.mesh, xf, Color(0, 0, 0, 0), shadows)


func _queue(key: String, mesh: Mesh, xf: Transform3D, custom: Color, shadows: bool, mat: Material = null) -> void:
	var cell := Vector2i(floori(xf.origin.x / 300.0), floori(xf.origin.z / 300.0))
	var k := "%s|%d|%d" % [key, cell.x, cell.y]
	if not _mm_groups.has(k):
		_mm_groups[k] = {"mesh": mesh, "xf": [], "c": [], "shadows": shadows, "mat": mat}
	_mm_groups[k].xf.append(xf)
	_mm_groups[k].c.append(custom)


func _flush_multimeshes() -> void:
	for k in _mm_groups:
		var g: Dictionary = _mm_groups[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = g.mesh
		mm.instance_count = g.xf.size()
		for i in g.xf.size():
			mm.set_instance_transform(i, g.xf[i])
			mm.set_instance_custom_data(i, g.c[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if g.mat:
			mmi.material_override = g.mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (g.shadows and quality >= 2) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g.shadows and quality >= 2:
			_prop_shadows.append(mmi)
		# the distant skyline stays drawn out to the far plane
		# trees and other props stop past 900 m, where they are a few pixels tall (build 32)
		mmi.visibility_range_end = 2400.0 if k.begins_with("sky|") else (1400.0 if k.split("|")[0] in ["bld", "roof", "pole", "glow"] else 900.0)
		if k.begins_with("fwsky|") or k.begins_with("fwglow|"):
			mmi.visibility_range_end = 0.0   # Freeway Loop's city and its lights across the valley
		mmi.set_meta("key", k)
		add_child(mmi)
	if keep_groups:
		kept_groups = _mm_groups.duplicate()
	_mm_groups.clear()


var _box_mesh: ArrayMesh
func box_mesh() -> ArrayMesh:
	if _box_mesh:
		return _box_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := [
		[Vector3(0, 0, 1), [Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5), Vector3(0.5, 1, 0.5), Vector3(-0.5, 1, 0.5)]],
		[Vector3(0, 0, -1), [Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, -0.5), Vector3(-0.5, 1, -0.5), Vector3(0.5, 1, -0.5)]],
		[Vector3(1, 0, 0), [Vector3(0.5, 0, 0.5), Vector3(0.5, 0, -0.5), Vector3(0.5, 1, -0.5), Vector3(0.5, 1, 0.5)]],
		[Vector3(-1, 0, 0), [Vector3(-0.5, 0, -0.5), Vector3(-0.5, 0, 0.5), Vector3(-0.5, 1, 0.5), Vector3(-0.5, 1, -0.5)]],
		[Vector3(0, 1, 0), [Vector3(-0.5, 1, 0.5), Vector3(0.5, 1, 0.5), Vector3(0.5, 1, -0.5), Vector3(-0.5, 1, -0.5)]],
	]
	for f in faces:
		var q: Array = f[1]
		for t in [[0, 1, 2], [0, 2, 3]]:
			for ii in [t[0], t[2], t[1]]:
				st.set_normal(f[0])
				st.set_uv(Vector2(q[ii].x + 0.5, q[ii].y))
				st.add_vertex(q[ii])
	_box_mesh = st.commit()
	return _box_mesh


var _roof_mesh: ArrayMesh
func roof_mesh() -> ArrayMesh:
	if _roof_mesh:
		return _roof_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(-0.5, 0, 0.5)
	var b := Vector3(0.5, 0, 0.5)
	var c := Vector3(0.5, 0, -0.5)
	var d := Vector3(-0.5, 0, -0.5)
	var r1 := Vector3(-0.5, 1, 0)
	var r2 := Vector3(0.5, 1, 0)
	var tris := [[a, b, r2], [a, r2, r1], [c, d, r1], [c, r1, r2], [b, c, r2], [d, a, r1]]
	for t in tris:
		var nrm: Vector3 = (t[2] - t[0]).cross(t[1] - t[0]).normalized()
		for p in [t[0], t[2], t[1]]:
			st.set_normal(-nrm)
			st.set_uv(Vector2(p.x + 0.5, p.y))
			st.add_vertex(p)
	_roof_mesh = st.commit()
	return _roof_mesh


func _box(pos: Vector3, size: Vector3, yaw_dir: Vector3, mat: Material, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	var z := Vector3(yaw_dir.x, 0, yaw_dir.z).normalized()
	if z.length() < 0.5:
		z = Vector3.BACK
	mi.transform = Transform3D(Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z), pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


# ------------------------------------------------------------------ start area
func _start_area() -> void:
	var i0 := 0
	var p: Vector3 = track.pts[i0]
	var r: Vector3 = track.right[i0]
	var f: Vector3 = track.fwd[i0]
	var hw: float = track.half[i0]
	# chequered start/finish stripe
	var line := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(hw * 2.0, 1.6)
	line.mesh = pm
	line.material_override = mats.check
	line.transform = Transform3D(Basis(r, Vector3.UP, -f), p + Vector3(0, 0.02, 0))
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(line)
	# grid boxes
	for k in 16:
		var gp: Transform3D = track.grid_pose(k)
		var bar := MeshInstance3D.new()
		var bm := PlaneMesh.new()
		bm.size = Vector2(2.6, 0.22)
		bar.mesh = bm
		bar.material_override = mats.white
		var gb := gp.basis
		bar.transform = Transform3D(Basis(gb.x, Vector3.UP, gb.z), gp.origin - gb.z * 2.8 + Vector3(0, -0.37, 0))
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bar)
	# gantry with five pairs of start lights
	var wl: float = track.wall_l[i0]
	var wr: float = track.wall_r[i0]
	var y0 := p.y
	var post_h := 7.2
	_spots.append(p - r * (wl + 0.8))
	_spots.append(p + r * (wr + 0.8))
	_box(p - r * (wl + 0.8) + Vector3(0, post_h * 0.5 - 0.2, 0), Vector3(0.7, post_h, 0.7), f, mats.dark)
	_box(p + r * (wr + 0.8) + Vector3(0, post_h * 0.5 - 0.2, 0), Vector3(0.7, post_h, 0.7), f, mats.dark)
	var span := wl + wr + 1.6
	var mid := p + r * (wr - wl) * 0.5 + Vector3(0, post_h - 0.6, 0)
	var beam := _box(mid, Vector3(span, 1.4, 0.8), r.cross(Vector3.UP), mats.dark)
	beam.transform.basis = Basis(r, Vector3.UP, r.cross(Vector3.UP).normalized())
	# the ATR Motorsport logo on the beam either side of the lights (build 110; was the words APEX GT)
	var logo_tex: Texture2D = load("res://assets/ui/atr_logo.png")
	var logo_w := minf(3.6, span * 0.5 - 2.6)
	if logo_tex and logo_w > 1.2:
		for side in [-1.0, 1.0]:
			var label := Sprite3D.new()
			label.texture = logo_tex
			label.pixel_size = logo_w / float(logo_tex.get_width())
			label.shaded = false
			label.double_sided = false
			label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			label.modulate = Color(0.95, 0.95, 0.95)
			label.transform = Transform3D(Basis(r, Vector3.UP, -f), mid + r * side * (2.3 + logo_w * 0.5) - f * 0.42)
			add_child(label)
	start_lamps.clear()
	for k in 5:
		var lamp_mat := StandardMaterial3D.new()
		lamp_mat.albedo_color = Color(0.15, 0.02, 0.02)
		lamp_mat.emission_enabled = true
		lamp_mat.emission = Color(1.0, 0.08, 0.05)
		lamp_mat.emission_energy_multiplier = 0.0
		for row in 2:
			var s := MeshInstance3D.new()
			s.mesh = _ball(0.22)
			s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			s.material_override = lamp_mat
			s.position = mid + r * ((k - 2) * 0.9) - f * 0.5 + Vector3(0, -0.3 - row * 0.5, 0)
			add_child(s)
		start_lamps.append(lamp_mat)
	# a gravel stage starts in the forest: no circuit grandstands or pit garages (polish 3);
	# StageDressing puts the tents and the crowd along the stage instead
	if track.gravel:
		return
	# grandstands along the start straight, both sides, and pit garages on the left
	for side in [-1.0, 1.0]:
		var count := 5
		for k in count:
			var back := -60.0 + k * 22.0
			var ii: int = track.idx(int(back / track.step))
			var pp: Vector3 = track.pts[ii]
			var rr: Vector3 = track.right[ii] * side
			var w: float = track.wall_r[ii] if side > 0 else track.wall_l[ii]
			if side < 0:
				place("pitsGarage", pp + rr * (w + 11.0), -rr, 10.0)
			else:
				place("grandStandCovered", pp + rr * (w + 10.0), -rr, 14.0)
	# grandstands at the sharpest bends (outside)
	var bends := []
	for i in track.n:
		var c: float = absf(track.curv[i])
		if c > 1.0 / 30.0:
			bends.append([c, i])
	bends.sort()
	bends.reverse()
	var used := []
	for bnd in bends:
		if used.size() >= 4:
			break
		var i: int = bnd[1]
		var ok := true
		for u in used:
			if absi(u - i) < 120:
				ok = false
		if not ok or i < 60 or i > track.n - 60 or not track.live(i) or (track.p2p and (i > track.b1 - 60 or track.idx(i - track.finish_i) < 40)):
			continue
		used.append(i)
		var side := -1.0 if track.curv[i] > 0.0 else 1.0
		for k in [-8, 0, 8]:
			var ii: int = track.idx(i + k)
			var rr: Vector3 = track.right[ii] * side
			var w: float = track.wall_r[ii] if side > 0 else track.wall_l[ii]
			var pos: Vector3 = track.pts[ii] + rr * (w + 12.0)
			if _clear(pos, 9.0) and not is_water(pos):
				place("grandStandCovered", Vector3(pos.x, track.pts[ii].y, pos.z), -rr, 12.0)


## Point to point (update 83): the finish arch and checkered line, the checkpoint arches, the
## grandstands at the finish, and closed road barriers across both ends of the built road.
func _route_ends() -> void:
	var fi: int = track.finish_i
	var p: Vector3 = track.pts[fi]
	var r: Vector3 = track.right[fi]
	var f: Vector3 = track.fwd[fi]
	var line := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(track.half[fi] * 2.0, 2.4)
	line.mesh = pm
	line.material_override = mats.check
	line.transform = Transform3D(Basis(r, Vector3.UP, -f), p + Vector3(0, 0.02, 0))
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(line)
	_arch(fi, "FINISH", Color(1.0, 0.82, 0.2))
	for c in track.cps:
		_arch(int(c), "CHECKPOINT", Color(0.35, 0.8, 1.0))
	for side in [-1.0, 1.0]:
		if track.gravel:
			break   # a forest stage finish has spectators and tents, not circuit grandstands
		for k in 3:
			var ii: int = track.idx(fi + int((-24.0 + k * 22.0) / track.step))
			var rr: Vector3 = track.right[ii] * side
			var w: float = track.wall_r[ii] if side > 0 else track.wall_l[ii]
			var pos: Vector3 = track.pts[ii] + rr * (w + 10.0)
			if _clear(pos, 6.0) and not is_water(pos):
				place("grandStandCovered", Vector3(pos.x, track.pts[ii].y, pos.z), -rr, 14.0)
	_road_closed(track.b0, 1.0)
	_road_closed(track.b1 - 1, -1.0)


## A gantry over the road at sample i with a lit sign.
func _arch(i: int, text: String, col: Color) -> void:
	i = track.idx(i)
	var p: Vector3 = track.pts[i]
	var r: Vector3 = track.right[i]
	var f: Vector3 = track.fwd[i]
	var wl: float = track.wall_l[i]
	var wr: float = track.wall_r[i]
	var post_h := 7.0
	_spots.append(p - r * (wl + 0.8))
	_spots.append(p + r * (wr + 0.8))
	_box(p - r * (wl + 0.8) + Vector3(0, post_h * 0.5 - 0.2, 0), Vector3(0.6, post_h, 0.6), f, mats.dark)
	_box(p + r * (wr + 0.8) + Vector3(0, post_h * 0.5 - 0.2, 0), Vector3(0.6, post_h, 0.6), f, mats.dark)
	var span := wl + wr + 1.6
	var mid := p + r * (wr - wl) * 0.5 + Vector3(0, post_h - 0.6, 0)
	var beam := _box(mid, Vector3(span, 1.3, 0.7), r.cross(Vector3.UP), mats.dark)
	beam.transform.basis = Basis(r, Vector3.UP, r.cross(Vector3.UP).normalized())
	var strip := _box(mid + Vector3(0, -0.72, 0), Vector3(span, 0.12, 0.74), r.cross(Vector3.UP), _emissive(col, 3.0), false)
	strip.transform.basis = Basis(r, Vector3.UP, r.cross(Vector3.UP).normalized())
	for back in [false, true]:
		var label := Label3D.new()
		label.text = text
		label.font_size = 150
		label.pixel_size = 0.006
		label.outline_size = 0
		label.modulate = col.lerp(Color.WHITE, 0.35)
		var dirv := f if back else -f
		label.transform = Transform3D(Basis(r * (-1.0 if back else 1.0), Vector3.UP, dirv), mid + dirv * 0.38 + Vector3(0, 0.1, 0))
		add_child(label)


## Closed road at sample i: a solid barrier across the whole road with chevron boards. dir is the
## way the road runs on from the barrier (+1: the barrier faces forwards, at the run-up's start).
func _road_closed(i: int, dir: float) -> void:
	i = track.idx(i)
	var p: Vector3 = track.pts[i]
	var r: Vector3 = track.right[i]
	var f: Vector3 = track.fwd[i] * dir
	var w: float = track.wall_l[i] + track.wall_r[i] + 1.4
	var mid: Vector3 = p + r * (track.wall_r[i] - track.wall_l[i]) * 0.5
	var bmat: Material = mats.tecpro
	var wall := _box(mid + Vector3(0, 0.55, 0) - f * 0.5, Vector3(w, 1.3, 1.0), f, bmat)
	wall.transform.basis = Basis(r, Vector3.UP, r.cross(Vector3.UP).normalized() * dir)
	var board := _box(mid + Vector3(0, 2.0, 0) - f * 0.6, Vector3(minf(w, 14.0), 1.4, 0.2), f, _shader_mat("""shader_type spatial;
render_mode unshaded;
void fragment(){ float c = step(0.5, fract(UV.x * 8.0 + abs(UV.y - 0.5) * 2.0)); ALBEDO = mix(vec3(0.95,0.95,0.92), vec3(0.85,0.08,0.06), c); }"""), false)
	board.transform.basis = Basis(r * minf(w, 14.0), Vector3.UP * 1.4, r.cross(Vector3.UP).normalized() * dir * 0.2)
	(board.mesh as BoxMesh).size = Vector3.ONE
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, 4.0, 1.6)
	cs.shape = bs
	cs.transform = Transform3D(Basis(r, Vector3.UP, r.cross(Vector3.UP).normalized()), mid + Vector3(0, 1.4, 0) - f * 0.6)
	_wall_body.add_child(cs)
	_spots.append(mid)


## Props on or near the sidewalks, bucketed in 4 m cells for the crowd to step round.
func crowd_blockers() -> Dictionary:
	var d := {}
	for p in _spots:
		var k := Vector2i(floori(p.x / 4.0), floori(p.z / 4.0))
		if not d.has(k):
			d[k] = []
		d[k].append(p)
	return d


func set_start_lights(count: int, green := false) -> void:
	for k in start_lamps.size():
		var m: StandardMaterial3D = start_lamps[k]
		if green:
			m.emission = Color(0.1, 1.0, 0.3)
			m.emission_energy_multiplier = 0.0
		else:
			m.emission = Color(1.0, 0.08, 0.05)
			m.emission_energy_multiplier = 6.0 if k < count else 0.0
			m.albedo_color = Color(0.6, 0.05, 0.05) if k < count else Color(0.15, 0.02, 0.02)


## True when a footprint of radius rad at pos stays clear of every part of the circuit.
func _clear(pos: Vector3, rad: float) -> bool:
	var i: int = track.nearest(pos, 4)
	var d := Vector2(track.pts[i].x - pos.x, track.pts[i].z - pos.z).length()
	var wall := maxf(track.wall_l[i], track.wall_r[i])
	return d > wall + 4.5 + rad


## True when a circle of radius `rad` around pos stays off every stretch of road (any part of the
## lap, not just the nearest one), with half a metre to spare.
func _off_road(pos: Vector3, rad: float) -> bool:
	var i: int = track.nearest(pos, 4)
	for k in range(-30, 31, 3):
		var j: int = track.idx(i + k)
		var d := Vector2(track.pts[j].x - pos.x, track.pts[j].z - pos.z).length()
		if d < track.half[j] + 0.5 + rad:
			return false
	return true


## Lateral offsets for roadside strips (verge, retaining walls) on one side, cut back wherever the
## full width would reach across another stretch of road or past the centre of a tight bend.
var _room_cache := {}
func _room(side: float, want: float) -> PackedFloat32Array:
	var key := "%d|%.2f" % [int(side), want]
	if _room_cache.has(key):
		return _room_cache[key]
	var n: int = track.n
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var r: Vector3 = track.right[i] * side
		var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
		var c: float = track.curv[i] * side  # > 0: this side is the inside of the bend
		var lim := want
		if c > 0.0:
			lim = minf(lim, maxf(0.75 / c - w, 0.6))
		var off := lim
		while off > 0.6:
			var p: Vector3 = track.pts[i] + r * (w + off)
			if _strip_clear(p, i):
				break
			off -= 0.5
		out[i] = maxf(off, 0.6)
	# no single sample may stick out past its neighbours: take the local minimum, then ease it
	var m := PackedFloat32Array()
	m.resize(n)
	for i in n:
		var v := out[i]
		for k in range(-4, 5):
			v = minf(v, out[track.idx(i + k)])
		m[i] = v
	for i in n:
		var a := 0.0
		for k in range(-2, 3):
			a += m[track.idx(i + k)]
		out[i] = minf(a / 5.0, out[i])
	_room_cache[key] = out
	return out


func _strip_clear(p: Vector3, own: int) -> bool:
	var j: int = track.nearest(p, 4)
	for k in range(-20, 21, 2):
		var q: int = track.idx(j + k)
		var gap := absi(q - own)
		gap = mini(gap, track.n - gap)
		if gap < 8:
			continue
		var d := Vector2(track.pts[q].x - p.x, track.pts[q].z - p.z).length()
		if d < maxf(track.wall_l[q], track.wall_r[q]) + 0.6:
			return false
	return true


# ------------------------------------------------------------------ tunnel
func _tunnels() -> void:
	for tn in track.tunnels:
		var a: int = tn[0]
		var cnt: int = tn[1]
		var L := PackedVector3Array()
		var R := PackedVector3Array()
		var WL := PackedVector3Array()
		var WR := PackedVector3Array()
		var BL := PackedVector3Array()
		var BR := PackedVector3Array()
		var v := PackedFloat32Array()
		var strip_rows := [PackedVector3Array(), PackedVector3Array()]
		for k in cnt + 1:
			var i: int = track.idx(a + k)
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var h := 6.8
			L.append(p - r * (track.wall_l[i] + 0.6) + Vector3(0, h, 0))
			R.append(p + r * (track.wall_r[i] + 0.6) + Vector3(0, h, 0))
			WL.append(p - r * (track.wall_l[i] + 0.6) + Vector3(0, -0.2, 0))
			WR.append(p + r * (track.wall_r[i] + 0.6) + Vector3(0, -0.2, 0))
			BL.append(p - r * (track.wall_l[i] + 0.6) + Vector3(0, h + 1.2, 0))
			BR.append(p + r * (track.wall_r[i] + 0.6) + Vector3(0, h + 1.2, 0))
			strip_rows[0].append(p - r * 0.25 + Vector3(0, h - 0.05, 0))
			strip_rows[1].append(p + r * 0.25 + Vector3(0, h - 0.05, 0))
			v.append(k * track.step)
		var concrete := StandardMaterial3D.new()
		concrete.albedo_color = Color(0.5, 0.49, 0.47)
		concrete.roughness = 0.9
		concrete.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add_mesh(_ribbon([L, R], PackedFloat32Array([0.0, 1.0]), v), concrete, true)
		_add_mesh(_ribbon([BL, BR], PackedFloat32Array([0.0, 1.0]), v), concrete, true)
		_add_mesh(_ribbon([WL, L], PackedFloat32Array([0.0, 1.0]), v), concrete, true)
		_add_mesh(_ribbon([WR, R], PackedFloat32Array([0.0, 1.0]), v), concrete, true)
		_add_mesh(_ribbon(strip_rows, PackedFloat32Array([0.0, 1.0]), v, PackedVector2Array(), true), mats.glow, false)
		var mid_i: int = track.idx(a + cnt / 2)
		var mp: Vector3 = track.pts[mid_i]
		if theme.has("rock"):
			_headland(a, cnt)
			continue
		if not theme.get("cover", true):   # a tunnel under the water: nothing on top
			continue
		# a hotel block sits on top of the tunnel, as in the real one
		var col := Color(0.95, 0.92, 0.86, 0.5)
		var xf := Transform3D(_sb(Basis(track.right[mid_i], Vector3.UP, -track.fwd[mid_i]), Vector3(60, 22, cnt * track.step * 0.8)), mp + Vector3(0, 8.0, 0))
		_queue("bld", box_mesh(), xf, col, true, mats.building)


func _in_tunnel(i: int) -> bool:
	for tn in track.tunnels:
		var d: int = track.idx(i - tn[0])
		if d <= tn[1] + 10 or d >= track.n - 10:
			return true
	return false


# ------------------------------------------------------------------ buildings
## Which side of the road faces the middle of the layout (+1 right, -1 left): for an open infield.
func inner_side() -> float:
	var c := Vector3.ZERO
	for p in track.pts:
		c += p
	c /= float(maxi(track.pts.size(), 1))
	var votes := 0.0
	for i in range(0, track.n, 7):
		votes += signf(track.right[i].dot(c - track.pts[i]))
	return 1.0 if votes >= 0.0 else -1.0


func _buildings() -> void:
	var rows: int = theme.rows
	if quality == 0:
		rows = mini(rows, 1)
	var palette: Array = theme.bld
	var hr: Vector2 = theme.bld_h
	var sr: Vector2 = theme.style
	var lot: Vector2 = theme.get("lot", Vector2(12, 30))
	var sparse: float = theme.get("sparse", 0.0)
	for side in [-1.0, 1.0]:
		if theme.get("open_in", false) and side == inner_side():
			continue
		for row in rows:
			var s := rng.randf_range(0, 20) + _s0()
			while s < _s1():
				var i: int = track.at_dist(s)
				var w := rng.randf_range(lot.x, lot.y)
				s += w + rng.randf_range(0.5, 6.0)
				if _in_tunnel(i) or (row == 0 and i < 40) or (row == 0 and i > track.n - 70):
					continue
				if rng.randf() < sparse:
					continue
				if theme.has("town") and track.p2p:
					var rs: float = track.route_s(i)
					if track.reversed:
						rs = track.finish_s - rs   # the town sits at the same place on the map either way
					var tw: Vector2 = theme.town
					if (rs < tw.x or rs > tw.y) and rng.randf() < float(theme.get("town_out", 0.85)):
						continue
				var depth := rng.randf_range(12, 26) if row < 2 else rng.randf_range(18, 40)
				var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var setback := wall + float(theme.get("setback", 6.0)) + row * 34.0 + depth * 0.5
				var rdir: Vector3 = track.right[i] * side
				var pos: Vector3 = track.pts[i] + rdir * setback
				var along: Vector3 = track.fwd[i] * (w * 0.5)
				if not _clear(pos, depth * 0.5 - 1.0) or not _clear(pos + along, 0.5) or not _clear(pos - along, 0.5) or is_water(pos):
					continue
				# a seafront: keep the sea side open (no thin strip of buildings between road and water)
				if theme.get("sea_open", false) and is_water(track.pts[i] + rdir * 48.0):
					continue
				var tall = rng.randf() < theme.tower and row > 0
				var hgt := rng.randf_range(theme.tower_h.x, theme.tower_h.y) if tall else rng.randf_range(hr.x, hr.y)
				hgt *= 1.0 + row * 0.25
				var gy := ground_h(pos) - 0.3
				var col: Color = palette[rng.randi() % palette.size()]
				col = col * rng.randf_range(0.9, 1.05)
				col.a = rng.randf_range(sr.x, sr.y) if not tall else rng.randf_range(0.7, 1.0)
				var b := Basis(rdir.cross(Vector3.UP).normalized(), Vector3.UP, -rdir)
				var xf := Transform3D(_sb(b, Vector3(w * 0.94, hgt, depth)), Vector3(pos.x, gy, pos.z))
				_queue("bld", box_mesh(), xf, col, true, mats.building)
				if theme.roofs and not tall and rng.randf() < float(theme.get("roof_p", 0.55)):
					var rxf := Transform3D(_sb(b, Vector3(w * 0.96, rng.randf_range(2.5, 4.0), depth * 1.02)), Vector3(pos.x, gy + hgt, pos.z))
					_queue("roof", roof_mesh(), rxf, Color(), true, mats.roof)
				elif not tall and rng.randf() < 0.35:
					# rooftop plant room
					var pxf := Transform3D(_sb(b, Vector3(w * 0.35, 2.6, depth * 0.35)), Vector3(pos.x, gy + hgt, pos.z) + rdir * depth * 0.1)
					var pc := col * 0.85
					pc.a = 0.2
					_queue("bld", box_mesh(), pxf, pc, false, mats.building)
				if tall and rng.randf() < 0.6:
					# set-back crown on towers
					var cxf := Transform3D(_sb(b, Vector3(w * 0.6, hgt * 0.18, depth * 0.6)), Vector3(pos.x, gy + hgt, pos.z))
					_queue("bld", box_mesh(), cxf, col, true, mats.building)
	if theme.get("skyline", false) or theme.rows >= 2:
		_skyline()


func _skyline() -> void:
	# distant city on the horizon (build 25): a few districts, each on its own street grid, the
	# tallest towers in the middle of a district and lower blocks round them, with set-backs,
	# crowns and the odd mast so the outline reads as a city rather than a row of boxes
	var c: Vector2 = track.bounds.get_center()
	var rad: float = track.bounds.size.length() * 0.5 + 260.0
	var palette: Array = theme.bld
	var big: float = 1.4 if theme.rows >= 3 else 1.0
	var districts := rng.randi_range(5, 7)
	var a0 := rng.randf() * TAU
	for k in districts:
		var a := a0 + TAU * (float(k) + rng.randf_range(-0.2, 0.2)) / districts
		var dd := rad + rng.randf_range(80, 320)
		var centre := Vector3(c.x + cos(a) * dd, 0, c.y + sin(a) * dd)
		var grid := Basis.from_euler(Vector3(0, rng.randf() * TAU, 0))
		var size := rng.randf_range(160, 300)
		var peak := rng.randf_range(90, 170) * big
		var n := rng.randi_range(24, 38)
		for j in n:
			var off := Vector3(rng.randfn(0, 0.42) * size, 0, rng.randfn(0, 0.42) * size).limit_length(size)
			var pos := centre + grid * off
			if is_water(pos):
				continue
			var mid := clampf(1.0 - off.length() / size, 0.0, 1.0)
			var h := lerpf(20.0, peak, pow(mid, 1.6)) * rng.randf_range(0.6, 1.15)
			var w := rng.randf_range(18, 40)
			var dp := rng.randf_range(18, 40)
			var col: Color = palette[rng.randi() % palette.size()] * 0.85
			var tall := h > 70.0
			col.a = rng.randf_range(0.7, 1.0) if tall else rng.randf_range(0.2, 0.66)
			var gy := ground_h(pos) - 0.5
			_queue("sky", box_mesh(), Transform3D(_sb(grid, Vector3(w, h, dp)), pos + Vector3(0, gy, 0)), col, false, mats.building)
			var top := gy + h
			if tall:
				# one or two set-backs, then a crown or a mast
				var sw := w
				var sd := dp
				for t in rng.randi_range(1, 2):
					sw *= rng.randf_range(0.6, 0.8)
					sd *= rng.randf_range(0.6, 0.8)
					var th := h * rng.randf_range(0.12, 0.25)
					_queue("sky", box_mesh(), Transform3D(_sb(grid, Vector3(sw, th, sd)), pos + Vector3(0, top, 0)), col, false, mats.building)
					top += th
				var r := rng.randf()
				if r < 0.35:
					var mc := Color(0.6, 0.62, 0.66, 0.1)
					_queue("sky", box_mesh(), Transform3D(_sb(grid, Vector3(0.9, h * 0.22, 0.9)), pos + Vector3(0, top, 0)), mc, false, mats.building)
				elif r < 0.7:
					var cc := col * 0.8
					cc.a = 0.1
					_queue("sky", box_mesh(), Transform3D(_sb(grid, Vector3(sw * 0.5, 4.0, sd * 0.5)), pos + Vector3(0, top, 0)), cc, false, mats.building)
			elif rng.randf() < 0.5:
				# plant room on the roof
				var pc := col * 0.85
				pc.a = 0.1
				_queue("sky", box_mesh(), Transform3D(_sb(grid, Vector3(w * 0.35, 3.0, dp * 0.35)), pos + Vector3(0, top, 0) + grid.x * w * 0.15), pc, false, mats.building)
	# low blocks all round between the districts, so no stretch of horizon is empty
	for k in 70:
		var a := rng.randf() * TAU
		var pos := Vector3(c.x + cos(a) * (rad + rng.randf_range(40, 420)), 0, c.y + sin(a) * (rad + rng.randf_range(40, 420)))
		if is_water(pos):
			continue
		var col: Color = palette[rng.randi() % palette.size()]
		col.a = rng.randf_range(0.0, 0.6)
		var xf := Transform3D(_sb(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)), Vector3(rng.randf_range(24, 60), rng.randf_range(12, 36), rng.randf_range(24, 60))), pos + Vector3(0, ground_h(pos) - 0.5, 0))
		_queue("sky", box_mesh(), xf, col, false, mats.building)


# ------------------------------------------------------------------ trees, lamps, floodlights
func _trees_and_lamps() -> void:
	var trees: Array = theme.trees
	var gap: float = theme.tree_gap
	var ts: float = theme.tree_s
	var lamp_glow := []
	for side in [-1.0, 1.0]:
		var s := rng.randf_range(0, gap) + _s0()
		while s < _s1():
			var i: int = track.at_dist(s)
			# (build 21: the crown check lets more spots through, so space them out to keep the count)
			s += gap * 1.4 * rng.randf_range(0.7, 1.3)
			if _in_tunnel(i) or i < 25:
				continue
			var rdir: Vector3 = track.right[i] * side
			var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var tname: String = trees[rng.randi() % trees.size()]
			var tsc := ts * rng.randf_range(0.85, 1.2)
			var face := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
			# set the trunk back far enough that the whole crown stays behind the fence
			var reach := _prop_radius(tname, tsc, true)
			var off := wall + reach + rng.randf_range(0.6, 2.2)
			var pos: Vector3 = track.pts[i] + rdir * off
			if not _clear(pos, -2.0) or is_water(pos) or not _behind_fence(pos, reach):
				continue
			pos.y = ground_h(pos) if track.gravel else track.pts[i].y + 0.1
			place(tname, pos, face, tsc)
	# street lamps on both sides
	if theme.lamp:
		for side in [-1.0, 1.0]:
			var s := (10.0 if side > 0 else 25.0) + _s0()
			while s < _s1():
				var i: int = track.at_dist(s)
				s += 32.0
				if _in_tunnel(i):
					continue
				var rdir: Vector3 = track.right[i] * side
				var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var pos: Vector3 = track.pts[i] + rdir * (wall + 1.6)
				pos.y = track.pts[i].y + 0.12
				# the post must stand clear of every other stretch of road (the arm reaches back over its own)
				if not _strip_clear(pos, i) or not _strip_clear(pos - rdir * 1.4, i):
					continue
				place("lightPostModern", pos, -rdir, 10.0, false)
				lamp_glow.append(Transform3D(_sb(Basis(), Vector3(0.5, 0.18, 1.1)), pos - rdir * 1.4 + Vector3(0, 7.45, 0)))
				_cone_heads.append(pos - rdir * 1.4 + Vector3(0, 7.3, 0))
	if theme.get("flood", false):
		var s := _s0()
		while s < _s1():
			var i: int = track.at_dist(s)
			s += 70.0
			var side := 1.0 if (int(s / 70.0) % 2 == 0) else -1.0
			var rdir: Vector3 = track.right[i] * side
			var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var pos: Vector3 = track.pts[i] + rdir * (wall + 2.6)
			if _in_tunnel(i) or not _strip_clear(pos, i):
				continue
			var pole := Transform3D(_sb(Basis(), Vector3(0.35, 16.0, 0.35)), pos)
			_spots.append(pos)
			_queue("pole", box_mesh(), pole, Color(0.2, 0.2, 0.22, 0.0), false, mats.dark)
			lamp_glow.append(Transform3D(_sb(Basis(rdir.cross(Vector3.UP).normalized(), Vector3.UP, -rdir), Vector3(3.2, 1.2, 0.4)), pos + Vector3(0, 15.4, 0) - rdir * 0.3))
	for xf in lamp_glow:
		_queue("glow", box_mesh(), xf, Color(), false, mats.glow)
		light_points.append(xf.origin - Vector3(0, 0.4, 0))
	_lamp_cones()
	# parkland scatter (lakeside, a little everywhere)
	var park: float = theme.park
	if park > 0.0:
		var b: Rect2 = track.bounds.grow(220)
		var count := int(720 * park) if quality >= 1 else int(280 * park)
		for k in count:
			var pos := Vector3(rng.randf_range(b.position.x, b.end.x), 0, rng.randf_range(b.position.y, b.end.y))
			var tname: String = trees[rng.randi() % trees.size()]
			var tsc := ts * rng.randf_range(0.8, 1.3)
			if not _clear(pos, 1.5) or is_water(pos) or not _behind_fence(pos, _prop_radius(tname, tsc, true)):
				continue
			pos.y = ground_h(pos)
			place(tname, pos, Vector3(rng.randf_range(-1, 1), 0, 1), tsc)
	# bushes and flower beds along the sidewalks in day themes
	if not night:
		var s := 5.0 + _s0()
		while s < _s1():
			var i: int = track.at_dist(s)
			s += rng.randf_range(16, 30) * 1.5
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var rdir: Vector3 = track.right[i] * side
			var wall: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var bname: String = ["Bush_1", "Bush_2", "Flowers", "Plant_3"][rng.randi() % 4]
			var breach := _prop_radius(bname, 1.6, true)
			var pos: Vector3 = track.pts[i] + rdir * (wall + maxf(2.2, breach + 0.5))
			pos.y = ground_h(pos) if track.gravel else track.pts[i].y + 0.12
			if _in_tunnel(i) or not _behind_fence(pos, breach) or not _strip_clear(pos, i):
				continue
			place(bname, pos, rdir, 1.6, false)


# ------------------------------------------------------------------ landmarks
func _free_spot(near: Vector3, min_clear: float, tries: int = 60) -> Vector3:
	for k in tries:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0, 300)
		var p := near + Vector3(cos(a) * d, 0, sin(a) * d)
		if _clear(p, min_clear) and not is_water(p):
			p.y = ground_h(p)
			return p
	return Vector3.INF


func _emissive(col: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col * 0.4
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = e
	return m


func _landmarks() -> void:
	var c: Vector2 = track.bounds.get_center()
	var center := Vector3(c.x, 0, c.y)
	for m in track.marks:
		_route_mark(m)
	match track.theme:
		"marina":
			# three hotel towers joined by a sky park, by the bay
			var p := _free_spot(center + Vector3(260, 0, 120), 40.0)
			if p != Vector3.INF:
				var mat: Material = mats.building
				for k in 3:
					var xf := Transform3D(_sb(Basis(), Vector3(22, 150, 34)), p + Vector3((k - 1) * 40.0, 0, 0))
					_queue("bld", box_mesh(), xf, Color(0.78, 0.82, 0.86, 0.95), true, mat)
				var deck := _box(p + Vector3(0, 152, 0), Vector3(140, 4, 30), Vector3.BACK, mats.dark)
				deck.material_override = _emissive(Color(0.9, 0.85, 0.7), 1.5)
			# observation wheel
			var w := _free_spot(center + Vector3(-200, 0, -200), 50.0)
			if w != Vector3.INF:
				_wheel(w, 70.0, Color(0.4, 0.7, 1.0))
		"neon":
			var p := _free_spot(center, 60.0)
			if p != Vector3.INF:
				var sphere := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 55.0
				sm.height = 110.0
				sm.radial_segments = 48
				sm.rings = 24
				sphere.mesh = sm
				sphere.material_override = _shader_mat("""shader_type spatial;
render_mode unshaded;
void fragment(){ vec2 g = UV * vec2(90.0, 45.0); vec2 f = abs(fract(g) - 0.5);
float dotm = step(f.x, 0.32) * step(f.y, 0.32);
vec3 c = 0.5 + 0.5 * cos(6.2831 * (UV.x * 2.0 + UV.y + TIME * 0.05 + vec3(0.0, 0.33, 0.67)));
ALBEDO = c * dotm * 2.2 + vec3(0.02); }""")
				sphere.position = p + Vector3(0, 50, 0)
				add_child(sphere)
			var w := _free_spot(center + Vector3(150, 0, 250), 55.0)
			if w != Vector3.INF:
				_wheel(w, 80.0, Color(1.0, 0.3, 0.8))
		"oldcity":
			# three flame-shaped towers on the hill
			var p := _free_spot(center + Vector3(-350, 0, -250), 40.0)
			if p != Vector3.INF:
				for k in 3:
					var h := 120.0 + k * 22.0
					var tower := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 2.0
					cm.bottom_radius = 16.0
					cm.height = h
					cm.radial_segments = 6
					tower.mesh = cm
					tower.material_override = _shader_mat("""shader_type spatial;
void fragment(){ float f = UV.y; vec3 glass = mix(vec3(0.95,0.55,0.2), vec3(0.2,0.3,0.45), f);
float grid = step(0.85, fract(UV.y * 40.0)) * 0.4; ALBEDO = glass * (1.0 - grid); METALLIC = 0.5; ROUGHNESS = 0.2; }""")
					tower.position = p + Vector3((k - 1) * 36.0, h * 0.5, k * 10.0)
					add_child(tower)
		"lakeside":
			for k in 22:
				var a := rng.randf_range(-0.6, 0.6) - PI * 0.5
				var d = track.bounds.size.length() * 0.5 + rng.randf_range(350, 650)
				var pos := center + Vector3(cos(a) * d, 0, sin(a) * d)
				var h := rng.randf_range(60, 230)
				var xf := Transform3D(_sb(Basis(), Vector3(rng.randf_range(25, 45), h, rng.randf_range(25, 45))), pos)
				_queue("bld", box_mesh(), xf, Color(0.75, 0.8, 0.86, rng.randf_range(0.7, 1.0)), false, mats.building)
		"riviera":
			# moored yachts along the harbour side
			var made := 0
			for k in 400:
				if made >= 18:
					break
				var i = rng.randi() % track.n
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var p: Vector3 = track.pts[i] + track.right[i] * side * (track.wall_r[i] + rng.randf_range(30, 60))
				if not is_water(p):
					continue
				_yacht(Vector3(p.x, -0.7, p.z), track.fwd[i], rng.randf_range(18, 40))
				made += 1
		"corniche":
			# tall harbour fountain jet out at sea
			var p := center + Vector3(-500, 0, 0)
			var jet := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 5.0
			cm.bottom_radius = 1.5
			cm.height = 180.0
			jet.mesh = cm
			var jm := StandardMaterial3D.new()
			jm.albedo_color = Color(1, 1, 1, 0.45)
			jm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			jm.emission_enabled = true
			jm.emission = Color(1.0, 0.8, 0.7)
			jm.emission_energy_multiplier = 0.6
			jet.material_override = jm
			jet.position = p + Vector3(0, 90, 0)
			jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(jet)


## One landmark of a point to point route (update 83), from the route's data.
func _route_mark(m: Dictionary) -> void:
	match str(m.type):
		"lighthouse":
			var i: int = track.idx(int(m.s_i))
			var side: float = float(m.side)
			var pos: Vector3 = track.pts[i] + track.right[i] * side * (track.wall_r[i] if side > 0 else track.wall_l[i]) + track.right[i] * side * float(m.off)
			pos.y = ground_h(pos)
			var white := StandardMaterial3D.new()
			white.albedo_color = Color(0.96, 0.95, 0.92)
			var red := StandardMaterial3D.new()
			red.albedo_color = Color(0.78, 0.12, 0.1)
			# tower in three bands, a gallery, the lamp room and its cap
			var h := 0.0
			for k in 3:
				var seg := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.height = 9.0
				cm.bottom_radius = 4.2 - k * 0.6
				cm.top_radius = 3.6 - k * 0.6
				cm.radial_segments = 16
				seg.mesh = cm
				seg.material_override = white if k != 1 else red
				seg.position = pos + Vector3(0, h + 4.5, 0)
				add_child(seg)
				h += 9.0
			_box(pos + Vector3(0, h + 0.3, 0), Vector3(6.0, 0.6, 6.0), Vector3.BACK, mats.dark)
			var lamp := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.height = 3.2
			lm.top_radius = 1.8
			lm.bottom_radius = 1.8
			lm.radial_segments = 12
			lamp.mesh = lm
			lamp.material_override = _emissive(Color(1.0, 0.92, 0.6), 4.0 if night or dusk else 1.2)
			lamp.position = pos + Vector3(0, h + 2.2, 0)
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(lamp)
			var cap := MeshInstance3D.new()
			var cc := CylinderMesh.new()
			cc.height = 2.4
			cc.top_radius = 0.2
			cc.bottom_radius = 2.4
			cc.radial_segments = 12
			cap.mesh = cc
			cap.material_override = red
			cap.position = pos + Vector3(0, h + 5.0, 0)
			add_child(cap)
			# keeper's cottage
			_queue("bld", box_mesh(), Transform3D(_sb(Basis(), Vector3(12, 6, 9)), pos + Vector3(10, 0, 4)), Color(0.96, 0.95, 0.9, 0.1), true, mats.building)
			_queue("roof", roof_mesh(), Transform3D(_sb(Basis(), Vector3(12.4, 3, 9.4)), pos + Vector3(10, 6, 4)), Color(), true, mats.roof)
			if night or dusk:
				light_points.append(pos + Vector3(0, h + 2.2, 0))
		"yachts":
			var made := 0
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			for k in 200:
				if made >= 12:
					break
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var side: float = float(m.side)
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var p: Vector3 = track.pts[i] + track.right[i] * side * (w + rng.randf_range(34, 70))
				if not is_water(p):
					continue
				_yacht(Vector3(p.x, -0.7, p.z), track.fwd[i], rng.randf_range(16, 34) * float(m.get("size", 1.0)))
				made += 1
		"bridge":
			# stone piers under the road where it crosses the cove
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var stone := StandardMaterial3D.new()
			stone.albedo_color = Color(0.7, 0.66, 0.58)
			stone.roughness = 1.0
			var k := 0
			while k <= cnt:
				var i: int = track.idx(a + k)
				var p: Vector3 = track.pts[i]
				var low := minf(ground_h(p), -1.0)
				var hgt := p.y - low
				if hgt > 2.0:
					var pb := Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i])
					_queue("pier", box_mesh(), Transform3D(_sb(pb, Vector3((track.half[i] + 1.5) * 2.0, hgt, 3.0)), Vector3(p.x, low - 0.4, p.z)), Color(), false, stone)
				k += 12
		"dunes":
			# sand hills either side of the dune road, a few dry bushes, set back so they never block the road
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var sand := StandardMaterial3D.new()
			sand.albedo_color = Color(0.88, 0.74, 0.52)
			sand.roughness = 1.0
			var sph := SphereMesh.new()
			sph.radial_segments = 16
			sph.rings = 8
			var made := 0
			for k in 260:
				if made >= 90:
					break
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var sd := 1.0 if rng.randf() < 0.5 else -1.0
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				var rad := rng.randf_range(14, 34)
				var p: Vector3 = track.pts[i] + track.right[i] * sd * (w + 6.0 + rad + rng.randf_range(0, 60))
				if not _clear(p, rad * 0.9) or is_water(p):
					continue
				var hgt := rng.randf_range(5, 13)
				var yb := Basis(Vector3.UP, rng.randf() * TAU)
				_queue("dune", sph, Transform3D(_sb(yb, Vector3(rad * 2.0, hgt * 2.0, rad * 1.4)), Vector3(p.x, ground_h(p) - hgt * 0.25, p.z)), Color(), true, sand)
				made += 1
			for k in 120:
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var sd := 1.0 if rng.randf() < 0.5 else -1.0
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				var p: Vector3 = track.pts[i] + track.right[i] * sd * (w + rng.randf_range(3, 40))
				if not _clear(p, 1.5) or is_water(p):
					continue
				p.y = ground_h(p)
				place("Bush_%d" % (1 + k % 2), p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(1.2, 2.0))
		"fort":
			# the old beach fort past the finish: square sandstone walls, a corner tower at each corner,
			# battlements along the top and a gate arch facing the road, lamps lit for the evening
			var i: int = track.idx(int(m.s_i))
			var side: float = float(m.side)
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var c: Vector3 = track.pts[i] + r * side * (w + 40.0)
			c.y = ground_h(c)
			var fb := Basis(r, Vector3.UP, -f)
			var stone := _stone_mat()
			var half := 28.0
			var wall_h := 11.0
			for k in 4:
				var ax: Vector3 = f if k < 2 else r
				var off: Vector3 = (r if k < 2 else f) * (half if k % 2 == 0 else -half)
				var sz := Vector3(1, 1, 1)
				sz = Vector3(2.6, wall_h, half * 2.0) if k < 2 else Vector3(half * 2.0, wall_h, 2.6)
				if k == 1 and side > 0 or k == 0 and side < 0:
					# the side facing the road gets the gate: two wall halves and an arch
					var g := 6.0
					var seg := half - g * 0.5
					for sgn in [-1.0, 1.0]:
						_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(2.6, wall_h, seg)), c + off + ax * sgn * (g * 0.5 + seg * 0.5) + Vector3(0, wall_h * 0.5, 0)), Color(), true, stone)
					_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(3.0, 3.0, g + 1.0)), c + off + Vector3(0, wall_h - 1.5, 0)), Color(), true, stone)
				else:
					_queue("stone", box_mesh(), Transform3D(_sb(fb, sz), c + off + Vector3(0, wall_h * 0.5, 0)), Color(), true, stone)
				# battlements
				var nb := 9
				for j in nb:
					var t := -half + (j + 0.5) * (half * 2.0 / nb)
					_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(2.8, 1.6, 2.4) if k < 2 else Vector3(2.4, 1.6, 2.8)), c + off + ax * t + Vector3(0, wall_h + 0.8, 0)), Color(), false, stone)
			for sx in [-1.0, 1.0]:
				for sz2 in [-1.0, 1.0]:
					var tp: Vector3 = c + r * sx * half + f * sz2 * half
					_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(8.0, 16.0, 8.0)), tp + Vector3(0, 8.0, 0)), Color(), true, stone)
					_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(9.4, 1.4, 9.4)), tp + Vector3(0, 16.7, 0)), Color(), false, stone)
					_box(tp + Vector3(0, 18.2, 0), Vector3(0.6, 0.6, 0.6), f, _emissive(Color(1.0, 0.72, 0.4), 3.0), false)
					light_points.append(tp + Vector3(0, 18.2, 0))
			# the flag over the keep
			_queue("stone", box_mesh(), Transform3D(_sb(fb, Vector3(0.3, 12.0, 0.3)), c + Vector3(0, 6.0, 0)), Color(), false, stone)
			_box(c + Vector3(0, 11.2, 0) + f * 1.4, Vector3(0.1, 1.6, 2.6), f, _emissive(Color(0.85, 0.15, 0.1), 0.3), false)
		"pines":
			# a pine wood on both sides of the switchbacks, with a few boulders
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var names := ["PineTree_1", "PineTree_2", "PineTree_3"]
			# (Dec 13 rework: stage_dressing.gd now grows the forest; these few are the big hero pines)
			for k in 160:
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var p: Vector3 = track.pts[i] + track.right[i] * side * (w + rng.randf_range(4, 50))
				if not _clear(p, 2.0) or is_water(p):
					continue
				p.y = ground_h(p)
				if k % 9 == 0:
					place("Rock_%d" % (1 + k % 3), p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(1.5, 3.0))
				else:
					place(names[k % 3], p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(3.0, 4.4))
		"lodge":
			# the lodge past the finish: timber walls, a dark pitched roof, a stone chimney and warm windows
			var i: int = track.idx(int(m.s_i))
			var side: float = float(m.side)
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
			var c: Vector3 = track.pts[i] + r * side * (w + 22.0)
			c.y = ground_h(c)
			var lb := Basis(r, Vector3.UP, -f)
			var wood := StandardMaterial3D.new()
			wood.albedo_color = Color(0.5, 0.33, 0.2)
			wood.roughness = 1.0
			var roof := StandardMaterial3D.new()
			roof.albedo_color = Color(0.22, 0.2, 0.2)
			roof.roughness = 1.0
			var stone := _stone_mat()
			_queue("stone", box_mesh(), Transform3D(_sb(lb, Vector3(16.0, 1.6, 30.0)), c + Vector3(0, 0.3, 0)), Color(), true, stone)
			_queue("lodge", box_mesh(), Transform3D(_sb(lb, Vector3(14.0, 7.0, 28.0)), c + Vector3(0, 4.6, 0)), Color(), true, wood)
			var pm := PrismMesh.new()
			pm.size = Vector3(1, 1, 1)
			_queue("lodgeroof", pm, Transform3D(_sb(Basis(r, Vector3.UP, f), Vector3(17.0, 6.0, 31.0)), c + Vector3(0, 11.1, 0)), Color(), true, roof)
			_queue("stone", box_mesh(), Transform3D(_sb(lb, Vector3(2.4, 15.0, 2.4)), c + f * 10.0 + Vector3(0, 8.0, 0)), Color(), true, stone)
			var glow := _emissive(Color(1.0, 0.78, 0.45), 1.6)
			for k in 5:
				var wp: Vector3 = c + f * (-10.0 + k * 5.0) - r * side * 7.05 + Vector3(0, 4.8, 0)
				_box(wp, Vector3(2.2, 2.0, 0.15), r * side, glow, false)
			# a flag pole on the lawn at the line
			var fp: Vector3 = track.pts[i] + r * side * (w + 6.0)
			fp.y = ground_h(fp)
			_queue("stone", box_mesh(), Transform3D(_sb(lb, Vector3(0.25, 10.0, 0.25)), fp + Vector3(0, 5.0, 0)), Color(), false, stone)
			_box(fp + Vector3(0, 9.0, 0) + f * 1.2, Vector3(0.1, 1.4, 2.2), f, _emissive(Color(0.1, 0.4, 0.25), 0.2), false)
		"olives":
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			for k in 90:
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var w: float = track.wall_r[i] if side > 0 else track.wall_l[i]
				var p: Vector3 = track.pts[i] + track.right[i] * side * (w + rng.randf_range(10, 80))
				if not _clear(p, 2.0) or is_water(p):
					continue
				p.y = ground_h(p)
				place("CommonTree_5", p, Vector3(rng.randf_range(-1, 1), 0, 1), rng.randf_range(1.6, 2.1))

		"billboards":
			# lit billboards on poles along the strip, a few colours shared so they batch
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var cols := [Color(1.0, 0.2, 0.6), Color(0.2, 0.85, 1.0), Color(1.0, 0.82, 0.2), Color(0.55, 0.3, 1.0), Color(0.3, 1.0, 0.5)]
			var k := 10
			while k <= cnt:
				var i: int = track.idx(a + k)
				var sd := 1.0 if (k / 10) % 2 == 0 else -1.0
				k += 10 + rng.randi() % 8
				if _in_tunnel(i):
					continue
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				var pos: Vector3 = track.pts[i] + track.right[i] * sd * (w + 4.0)
				if not _clear(pos, 1.5):
					continue
				pos.y = ground_h(pos)
				var zf: Vector3 = (track.fwd[i] * 0.7 - track.right[i] * sd * 0.7).normalized()
				var bb := Basis(Vector3.UP.cross(zf).normalized(), Vector3.UP, zf)
				var ci: int = rng.randi() % cols.size()
				_queue("stone", box_mesh(), Transform3D(_sb(bb, Vector3(0.6, 9.0, 0.6)), pos), Color(), false, _stone_mat())
				_queue("bb%d" % ci, box_mesh(), Transform3D(_sb(bb, Vector3(9.0, 4.0, 0.4)), pos + Vector3(0, 9.0, 0)), Color(), false, _sign_mat(cols[ci]))
				_spots.append(pos)
		"mesas":
			# flat topped red rock hills out in the desert, well back from the road
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var rock := StandardMaterial3D.new()
			rock.albedo_color = Color(0.62, 0.36, 0.24)
			rock.roughness = 1.0
			var made := 0
			for _t in 80:
				if made >= 14:
					break
				var i: int = track.idx(a + rng.randi() % maxi(cnt, 1))
				var sd := 1.0 if rng.randf() < 0.5 else -1.0
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				var pos: Vector3 = track.pts[i] + track.right[i] * sd * (w + rng.randf_range(120, 380))
				var sz := Vector3(rng.randf_range(60, 150), rng.randf_range(25, 60), rng.randf_range(50, 120))
				if not _clear(pos, maxf(sz.x, sz.z) * 0.6):
					continue
				var yb := Basis(Vector3.UP, rng.randf() * TAU)
				var gy := ground_h(pos) - 2.0
				_queue("mesa", box_mesh(), Transform3D(_sb(yb, sz), Vector3(pos.x, gy, pos.z)), Color(), false, rock)
				_queue("mesa", box_mesh(), Transform3D(_sb(yb, Vector3(sz.x * 1.25, sz.y * 0.3, sz.z * 1.25)), Vector3(pos.x, gy, pos.z)), Color(), false, rock)
				made += 1
		"lookout":
			# a viewing platform past the finish: low stone wall, a few lamps over the drop
			var i: int = track.idx(int(m.s_i))
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var xb := Basis(r, Vector3.UP, -f)
			var stone := _stone_mat()
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(40.0, 1.2, 1.0)), p + f * 16.0 - Vector3(0, 0.2, 0)), Color(), false, stone)
			for sd in [-1.0, 1.0]:
				var lp: Vector3 = p + f * 15.0 + r * sd * 14.0
				_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(0.3, 4.5, 0.3)), lp), Color(), false, stone)
				_box(lp + Vector3(0, 4.6, 0), Vector3(0.6, 0.5, 0.6), f, _emissive(Color(1.0, 0.85, 0.6), 3.0), false)
				light_points.append(lp + Vector3(0, 4.6, 0))
		"pylons":
			# the skyway's cable stayed towers: an A frame each side of the road, cables fanning to the deck
			var i: int = track.idx(int(m.s_i))
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var xb := Basis(r, Vector3.UP, -f)
			var stone := _stone_mat()
			var top := 58.0
			for sd in [-1.0, 1.0]:
				var w: float = (track.wall_r[i] if sd > 0 else track.wall_l[i]) + 2.0
				var base: Vector3 = p + r * sd * w
				var low := minf(ground_h(base), -1.0)
				_queue("pylon", box_mesh(), Transform3D(_sb(xb, Vector3(2.4, top + p.y - low, 3.4)), Vector3(base.x, low, base.z)), Color(), true, stone)
				for k in 6:
					for dirn in [-1.0, 1.0]:
						var a: Vector3 = base + Vector3(0, top - k * 3.0, 0) + Vector3(0, p.y - base.y, 0)
						# anchored at the deck edge where the road really is that far along (the deck curves,
						# so a straight line along the tower's heading ran the far cables across the lanes)
						var j: int = track.idx(i + int(round(dirn * (24.0 + k * 22.0) / float(track.step))))
						var wj: float = (track.wall_r[j] if sd > 0 else track.wall_l[j]) + 1.0
						var b: Vector3 = track.pts[j] + track.right[j] * sd * wj + Vector3(0, 1.2, 0)
						var mid: Vector3 = (a + b) * 0.5
						var dir: Vector3 = (a - b).normalized()
						var xa: Vector3 = dir.cross(Vector3.UP).normalized()
						var cb := Basis(xa, dir, xa.cross(dir).normalized())
						_queue("cable", box_mesh(), Transform3D(_sb(cb, Vector3(0.18, (a - b).length(), 0.18)), b), Color(), false, mats.dark)
			_queue("pylon", box_mesh(), Transform3D(_sb(xb, Vector3(track.wall_l[i] + track.wall_r[i] + 6.4, 2.4, 3.0)), p + r * (track.wall_r[i] - track.wall_l[i]) * 0.5 + Vector3(0, top - 6.0, 0)), Color(), true, stone)
			if night or dusk:
				for sd in [-1.0, 1.0]:
					var w2: float = (track.wall_r[i] if sd > 0 else track.wall_l[i]) + 2.0
					var lp: Vector3 = p + r * sd * w2 + Vector3(0, top + 0.6, 0)
					_box(lp, Vector3(0.8, 0.8, 0.8), f, _emissive(Color(1.0, 0.2, 0.15), 4.0), false)
		"containers":
			# stacks of shipping containers in rows beside the yard lanes, one batch per colour
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var cols := [Color(0.72, 0.16, 0.12), Color(0.12, 0.32, 0.62), Color(0.85, 0.55, 0.12), Color(0.15, 0.5, 0.32), Color(0.62, 0.62, 0.6), Color(0.45, 0.22, 0.5)]
			var k := 0
			while k <= cnt:
				var i: int = track.idx(a + k)
				k += 7
				for sd in [-1.0, 1.0]:
					var w: float = (track.wall_r[i] if sd > 0 else track.wall_l[i]) + 3.0
					for row in 2:
						var pos: Vector3 = track.pts[i] + track.right[i] * sd * (w + 1.4 + row * 3.0)
						if not _clear(pos, 1.6) or is_water(pos):
							continue
						var gy := ground_h(pos)
						var hb := Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i])
						var levels := 1 + rng.randi() % 4
						for lv in levels:
							var ci: int = rng.randi() % cols.size()
							_queue("box%d" % ci, box_mesh(), Transform3D(_sb(hb, Vector3(2.5, 2.6, 12.0)), Vector3(pos.x, gy + lv * 2.62, pos.z)), Color(), lv == 0, _awning_mat(cols[ci]))
		"cranes":
			# gantry cranes straddling the road, with the boom out over the yard
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var crane := _awning_mat(Color(0.9, 0.62, 0.1))
			for t in 3:
				var i: int = track.idx(a + int(cnt * (0.2 + t * 0.3)))
				var p: Vector3 = track.pts[i]
				var r: Vector3 = track.right[i]
				var f: Vector3 = track.fwd[i]
				var xb := Basis(r, Vector3.UP, -f)
				var span: float = track.wall_l[i] + track.wall_r[i] + 10.0
				var mid: Vector3 = p + r * (track.wall_r[i] - track.wall_l[i]) * 0.5
				for sd in [-1.0, 1.0]:
					for fz in [-6.0, 6.0]:
						var leg: Vector3 = mid + r * sd * span * 0.5 + f * fz
						_queue("crane", box_mesh(), Transform3D(_sb(xb, Vector3(1.2, 30.0, 1.2)), Vector3(leg.x, ground_h(leg) - 0.3, leg.z)), Color(), true, crane)
					_queue("crane", box_mesh(), Transform3D(_sb(xb, Vector3(1.0, 1.0, 13.0)), mid + r * sd * span * 0.5 + Vector3(0, 14.0, 0)), Color(), false, crane)
				_queue("crane", box_mesh(), Transform3D(_sb(xb, Vector3(span + 46.0, 2.2, 2.6)), mid + r * 14.0 + Vector3(0, 30.0, 0)), Color(), true, crane)
				_queue("crane", box_mesh(), Transform3D(_sb(xb, Vector3(5.0, 4.0, 5.0)), mid + r * 6.0 + Vector3(0, 26.0, 0)), Color(), false, crane)
				if night or dusk:
					var lp: Vector3 = mid + Vector3(0, 32.5, 0)
					_box(lp, Vector3(0.7, 0.7, 0.7), f, _emissive(Color(1.0, 0.25, 0.15), 4.0), false)
					light_points.append(mid + Vector3(0, 29.0, 0))
		"ships":
			# container ships moored along the quay: a dark hull, stacked boxes, a white bridge house
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var hull := _awning_mat(Color(0.12, 0.14, 0.18))
			var house := _awning_mat(Color(0.92, 0.92, 0.9))
			var k := 30
			while k < cnt:
				var i: int = track.idx(a + k)
				k += 95
				var sd: float = float(m.side)
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				var c: Vector3 = track.pts[i] + track.right[i] * sd * (w + 22.0)
				if not is_water(c):
					continue
				var hb := Basis(track.right[i], Vector3.UP, -track.fwd[i])
				var ln := rng.randf_range(120.0, 160.0)
				_queue("hull", box_mesh(), Transform3D(_sb(hb, Vector3(26.0, 14.0, ln)), Vector3(c.x, -6.0, c.z)), Color(), true, hull)
				_queue("house", box_mesh(), Transform3D(_sb(hb, Vector3(22.0, 14.0, 12.0)), Vector3(c.x, 8.0, c.z) - track.fwd[i] * (ln * 0.38)), Color(), true, house)
				var cols := [Color(0.72, 0.16, 0.12), Color(0.12, 0.32, 0.62), Color(0.85, 0.55, 0.12), Color(0.15, 0.5, 0.32)]
				for z in range(-4, 4):
					var ci: int = rng.randi() % cols.size()
					_queue("box%d" % ci, box_mesh(), Transform3D(_sb(hb, Vector3(20.0, rng.randf_range(2.6, 10.4), 12.0)), Vector3(c.x, 8.0, c.z) + track.fwd[i] * (z * 13.0 + 6.0)), Color(), false, _awning_mat(cols[ci]))
		"ramparts":
			# the old town wall beside the road: stone blocks with battlements on top
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var sides: Array = [-1.0, 1.0] if int(m.side) == 0 else [float(m.side)]
			var stone := _stone_mat()
			var k := 0
			while k <= cnt:
				var i: int = track.idx(a + k)
				for sd in sides:
					var sdf: float = sd
					var w: float = track.wall_r[i] if sdf > 0 else track.wall_l[i]
					var rdir: Vector3 = track.right[i] * sdf
					var pos: Vector3 = track.pts[i] + rdir * (w + 2.2)
					pos.y = minf(ground_h(pos), track.pts[i].y) - 0.5
					_queue("stone", box_mesh(), Transform3D(_sb(Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i]), Vector3(2.6, 8.0, 6.6)), pos), Color(), true, stone)
					if (k / 3) % 2 == 0:
						_queue("stone", box_mesh(), Transform3D(_sb(Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i]), Vector3(2.6, 1.4, 3.0)), pos + Vector3(0, 8.0, 0)), Color(), true, stone)
					_spots.append(pos)
				k += 3
		"gate":
			# a stone town gate the road runs through: two towers and a battlemented span
			var i: int = track.idx(int(m.s_i))
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var stone := _stone_mat()
			var wl: float = track.wall_l[i]
			var wr: float = track.wall_r[i]
			var xb := Basis(r, Vector3.UP, -f)
			for sd in [-1.0, 1.0]:
				var w: float = wr if sd > 0 else wl
				var tp: Vector3 = p + r * sd * (w + 3.0)
				_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(5.0, 15.0, 7.0)), tp - Vector3(0, 1.0, 0)), Color(), true, stone)
				for cx in [-1.6, 1.6]:
					_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(1.4, 1.6, 7.0)), tp + r * cx + Vector3(0, 14.0, 0)), Color(), true, stone)
				_spots.append(tp)
			var span := wl + wr + 6.0
			var mid: Vector3 = p + r * (wr - wl) * 0.5
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(span, 4.2, 6.0)), mid + Vector3(0, 8.2, 0)), Color(), true, stone)
			for k in int(span / 3.2):
				var cx: float = -span * 0.5 + 1.6 + k * 3.2
				if k % 2 == 0:
					_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(1.6, 1.4, 6.0)), mid + r * cx + Vector3(0, 12.4, 0)), Color(), true, stone)
			# lanterns under the arch
			if night or dusk:
				for sd in [-1.0, 1.0]:
					var lp: Vector3 = mid + r * sd * (span * 0.5 - 4.0) + Vector3(0, 7.4, 0)
					_box(lp, Vector3(0.5, 0.7, 0.5), f, _emissive(Color(1.0, 0.78, 0.45), 3.0), false)
					light_points.append(lp)
		"clocktower":
			# the tall clock tower the hairpin goes round, in the middle of the square
			var i: int = track.idx(int(m.s_i))
			var side: float = float(m.side)
			var pos: Vector3 = track.pts[i] + track.right[i] * side * float(m.off)
			pos.y = ground_h(pos) - 0.3
			var stone := _stone_mat()
			var xb := Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK)
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(9.0, 3.0, 9.0)), pos), Color(), true, stone)
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(6.4, 34.0, 6.4)), pos), Color(), true, stone)
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(7.4, 1.0, 7.4)), pos + Vector3(0, 34.0, 0)), Color(), true, stone)
			var roof := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.1
			cm.bottom_radius = 5.0
			cm.height = 9.0
			cm.radial_segments = 4
			roof.mesh = cm
			roof.material_override = mats.roof
			roof.rotation.y = PI * 0.25
			roof.position = pos + Vector3(0, 39.5, 0)
			add_child(roof)
			var face_mat := _emissive(Color(1.0, 0.97, 0.9), 3.0 if (night or dusk) else 1.0)
			var hand_mat: Material = mats.dark
			for d in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
				var fp: Vector3 = pos + Vector3(0, 28.0, 0) + d * 3.32
				var face := MeshInstance3D.new()
				var fm := CylinderMesh.new()
				fm.top_radius = 2.2
				fm.bottom_radius = 2.2
				fm.height = 0.2
				fm.radial_segments = 20
				face.mesh = fm
				face.material_override = face_mat
				face.transform = Transform3D(Basis(d.cross(Vector3.UP).normalized(), d, Vector3.UP.cross(d.cross(Vector3.UP).normalized())).orthonormalized(), fp)
				face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(face)
				_box(fp + d * 0.15 + Vector3(0, 0.75, 0), Vector3(0.25, 1.6, 0.1), d, hand_mat, false)
				var mh := _box(fp + d * 0.18 + d.cross(Vector3.UP) * 0.5, Vector3(1.1, 0.22, 0.1), d, hand_mat, false)
				mh.rotate_object_local(Vector3.FORWARD, 0.3)
			_spots.append(pos)
			if night or dusk:
				light_points.append(pos + Vector3(0, 28.0, 0))
		"awnings":
			# striped market awnings over the shop fronts on both sides
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var cols := [Color(0.75, 0.18, 0.15), Color(0.15, 0.42, 0.62), Color(0.9, 0.72, 0.2), Color(0.2, 0.52, 0.3)]
			var k := 2
			while k <= cnt:
				var i: int = track.idx(a + k)
				for sd in [-1.0, 1.0]:
					if rng.randf() < 0.25:
						continue
					var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
					var rdir: Vector3 = track.right[i] * sd
					var pos: Vector3 = track.pts[i] + rdir * (w + 2.6) + Vector3(0, 3.0, 0)
					var ci: int = rng.randi() % cols.size()
					var zf: Vector3 = (track.fwd[i].cross(Vector3.UP) * -sd).normalized()
					var bb := Basis(Vector3.UP.cross(zf).normalized(), Vector3.UP, zf) * Basis(Vector3.RIGHT, 0.32)
					_queue("awn%d" % ci, box_mesh(), Transform3D(_sb(bb, Vector3(6.0, 0.18, 3.2)), pos), Color(), false, _awning_mat(cols[ci]))
					# a stall under it
					_queue("stone", box_mesh(), Transform3D(_sb(Basis(track.fwd[i].cross(Vector3.UP).normalized(), Vector3.UP, track.fwd[i]), Vector3(1.4, 1.0, 4.0)), pos + rdir * 0.6 - Vector3(0, 3.0 - (ground_h(pos) - track.pts[i].y), 0)), Color(), false, _stone_mat())
				k += 6
		"housebridge":
			# a house built across the street on an arch, the road ducks under it
			var i: int = track.idx(int(m.s_i))
			var p: Vector3 = track.pts[i]
			var r: Vector3 = track.right[i]
			var f: Vector3 = track.fwd[i]
			var span: float = track.wall_l[i] + track.wall_r[i] + 18.0
			var mid: Vector3 = p + r * (track.wall_r[i] - track.wall_l[i]) * 0.5
			var xb := Basis(r, Vector3.UP, -f)
			_queue("bld", box_mesh(), Transform3D(_sb(xb, Vector3(span, 7.5, 9.0)), mid + Vector3(0, 7.0, 0)), Color(0.9, 0.8, 0.62, 0.2), true, mats.building)
			_queue("roof", roof_mesh(), Transform3D(_sb(xb, Vector3(span + 0.4, 2.6, 9.4)), mid + Vector3(0, 14.5, 0)), Color(), true, mats.roof)
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(span, 0.9, 9.2)), mid + Vector3(0, 6.3, 0)), Color(), false, _stone_mat())
			for sd in [-1.0, 1.0]:
				var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
				_queue("bld", box_mesh(), Transform3D(_sb(xb, Vector3(8.0, 15.0, 12.0)), p + r * sd * (w + 5.5) - Vector3(0, 0.5, 0)), Color(0.86, 0.74, 0.55, 0.15), true, mats.building)
				_spots.append(p + r * sd * (w + 5.5))
		"boulevard":
			# plane trees in a row along both sides of the boulevard down to the sea
			var a: int = int(m.s0_i)
			var cnt: int = track.idx(int(m.s1_i) - a)
			var k := 0
			while k <= cnt:
				var i: int = track.idx(a + k)
				for sd in [-1.0, 1.0]:
					var w: float = track.wall_r[i] if sd > 0 else track.wall_l[i]
					var pos: Vector3 = track.pts[i] + track.right[i] * sd * (w + 3.5)
					if is_water(pos):
						continue
					pos.y = ground_h(pos)
					place("CommonTree_3", pos, track.fwd[i], 2.2)
				k += 7


## A rocky headland over a point to point tunnel (fix, Jesse Dec 12: one big stretched dome
## ran past both ends and sat across the road outside the tunnel). Now a row of rock mounds
## that each stay inside the tunnel's length, and a cut rock face with a stone arch at each
## mouth.
func _headland(a: int, cnt: int) -> void:
	var rm := StandardMaterial3D.new()
	rm.albedo_color = theme.rock
	rm.roughness = 1.0
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 20
	sm.rings = 10
	var tl: float = cnt * track.step
	# Nothing may enclose the tunnel itself (a mound round the road drew as a grey slab from
	# inside): rock banks either side of the walls and a cap that sits above the roof.
	for f in [0.06, 0.18, 0.34, 0.5, 0.66, 0.82, 0.94]:
		var i: int = track.idx(a + int(cnt * f))
		var p: Vector3 = track.pts[i]
		var reach: float = minf(f, 1.0 - f) * tl * 0.8
		var wide := minf(30.0, reach * 1.2 + 10.0)
		var tall := 22.0 + 14.0 * (1.0 - absf(f - 0.5) * 2.0)
		var hb := Basis(track.right[i], Vector3.UP, -track.fwd[i])
		for sd in [-1.0, 1.0]:
			var w: float = (track.wall_r[i] if sd > 0 else track.wall_l[i]) + 1.5
			var bank := MeshInstance3D.new()
			bank.mesh = sm
			bank.material_override = rm
			bank.transform = Transform3D(_sb(hb, Vector3(wide, tall, reach)), p + track.right[i] * sd * (w + wide) + Vector3(0, -2.0, 0))
			add_child(bank)
		var span: float = track.wall_l[i] + track.wall_r[i] + 3.0
		var cap_h := tall * 0.45
		var cap := MeshInstance3D.new()
		cap.mesh = sm
		cap.material_override = rm
		cap.transform = Transform3D(_sb(hb, Vector3(span * 0.5 + wide * 0.9, cap_h, reach)), p + track.right[i] * (track.wall_r[i] - track.wall_l[i]) * 0.5 + Vector3(0, 8.4 + cap_h, 0))
		add_child(cap)
	var rk := SphereMesh.new()   # a faceted boulder
	rk.radius = 1.0
	rk.height = 2.0
	rk.radial_segments = 7
	rk.rings = 4
	var stone := _stone_mat()
	for end in [0, cnt]:
		var i: int = track.idx(a + end)
		var p: Vector3 = track.pts[i]
		var r: Vector3 = track.right[i]
		var fw: Vector3 = track.fwd[i] * (1.0 if end == 0 else -1.0)   # into the tunnel
		var xb := Basis(r, Vector3.UP, -fw)
		var wl: float = track.wall_l[i] + 0.6
		var wr: float = track.wall_r[i] + 0.6
		var cx: Vector3 = p + r * (wr - wl) * 0.5
		var span := wl + wr
		# the portal: a dressed stone face with a deep arch band round the opening
		for sd in [-1.0, 1.0]:
			var w: float = wr if sd > 0 else wl
			_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(3.2, 10.5, 2.4)), p + r * sd * (w + 1.9) + fw * 0.6 - Vector3(0, 0.5, 0)), Color(), true, stone)
		_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(span + 6.4, 3.4, 2.4)), cx + fw * 0.6 + Vector3(0, 6.9, 0)), Color(), true, stone)
		_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(span + 7.4, 0.7, 2.8)), cx + fw * 0.6 + Vector3(0, 10.3, 0)), Color(), true, stone)
		_queue("stone", box_mesh(), Transform3D(_sb(xb, Vector3(2.0, 2.6, 2.6)), cx + fw * 0.4 + Vector3(0, 6.4, 0)), Color(), true, stone)
		# rough rock heaped round the portal and up over it, set back from the road
		var rr := RandomNumberGenerator.new()
		rr.seed = a * 31 + end
		for k in 14:
			var sd := -1.0 if k % 2 == 0 else 1.0
			var w: float = wr if sd > 0 else wl
			var rad := rr.randf_range(6.0, 13.0) if k < 8 else rr.randf_range(6.0, 10.0)
			var off: Vector3
			if k < 8:   # flanks, stepping out and down
				var lat := w + 3.0 + rad * 1.5 + float(k / 2) * 7.0
				off = r * sd * lat + Vector3(0, rr.randf_range(-2.0, 5.0) - float(k / 2) * 2.0, 0)
			else:       # over the top
				off = r * sd * rr.randf_range(0.0, span * 0.5 + 3.0) + Vector3(0, 10.0 + rad * 0.75, 0)
			var c: Vector3 = cx + off + fw * (rad * 0.8 + 1.5)
			var bb := Basis(Vector3.UP, rr.randf() * TAU) * Basis(Vector3.RIGHT, rr.randf_range(-0.3, 0.3))
			var hill := MeshInstance3D.new()
			hill.mesh = rk
			hill.material_override = rm
			var vy := rr.randf_range(0.7, 1.0) if k < 8 else rr.randf_range(0.7, 0.9)
			hill.transform = Transform3D(_sb(bb, Vector3(rad * rr.randf_range(1.0, 1.5), rad * vy, rad)), c)
			add_child(hill)


var _stone: StandardMaterial3D
func _stone_mat() -> StandardMaterial3D:
	if _stone == null:
		_stone = StandardMaterial3D.new()
		_stone.albedo_color = theme.get("stone", Color(0.76, 0.68, 0.54))
		_stone.roughness = 1.0
	return _stone


var _signs := {}
func _sign_mat(col: Color) -> StandardMaterial3D:
	if not _signs.has(col):
		_signs[col] = _emissive(col, 2.4 if (night or dusk) else 0.9)
	return _signs[col]


var _awnings := {}
func _awning_mat(col: Color) -> StandardMaterial3D:
	if not _awnings.has(col):
		var mm := StandardMaterial3D.new()
		mm.albedo_color = col
		mm.roughness = 0.9
		mm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_awnings[col] = mm
	return _awnings[col]


var _balls := {}
## A small round shape that is cheap to draw (build 32): the start lights and the observation
## wheel cabins were full 4,096-triangle spheres, and the wheel's 28 cast shadows. These have
## 160 triangles and are shared, so the same size is one mesh.
func _ball(radius: float, half_height: float = -1.0) -> SphereMesh:
	var hh := radius if half_height < 0.0 else half_height
	var key := "%.2f|%.2f" % [radius, hh]
	if not _balls.has(key):
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = hh * 2.0
		sm.radial_segments = 16
		sm.rings = 6
		_balls[key] = sm
	return _balls[key]


func _wheel(p: Vector3, radius: float, col: Color) -> void:
	var root := Node3D.new()
	root.position = p + Vector3(0, radius + 8, 0)
	add_child(root)
	var torus := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 1.2
	tm.outer_radius = radius
	tm.rings = 48
	tm.ring_segments = 8
	torus.mesh = tm
	torus.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	torus.rotation_degrees = Vector3(90, 0, 0)
	torus.material_override = _emissive(col, 3.0 if night else 0.8)
	root.add_child(torus)
	for k in 28:
		var a := k * TAU / 28.0
		var cab := MeshInstance3D.new()
		cab.mesh = _ball(2.0, 1.6)
		cab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cab.material_override = mats.white
		cab.position = Vector3(cos(a) * radius, sin(a) * radius, 0)
		root.add_child(cab)
	for leg in [-1.0, 1.0]:
		var l := _box(p + Vector3(leg * radius * 0.35, (radius + 8) * 0.5, 0), Vector3(1.5, radius + 10, 1.5), Vector3.BACK, mats.dark, false)
		l.rotation_degrees.z = leg * 18.0


func _yacht(p: Vector3, dir: Vector3, length: float) -> void:
	var b := Basis(Vector3.UP.cross(dir).normalized(), Vector3.UP, dir.normalized())
	var hull := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(length * 0.22, 2.4, length)
	hull.mesh = pm
	hull.material_override = mats.white
	hull.transform = Transform3D(b * Basis(Vector3.RIGHT, PI), p + Vector3(0, 0.9, 0))
	add_child(hull)
	var cabin := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(length * 0.16, 2.2, length * 0.45)
	cabin.mesh = bm
	cabin.material_override = mats.white
	cabin.transform = Transform3D(b, p + Vector3(0, 2.6, 0) - dir.normalized() * length * 0.08)
	add_child(cabin)
	var glass := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(length * 0.165, 0.7, length * 0.3)
	glass.mesh = gm
	glass.material_override = mats.dark
	glass.transform = Transform3D(b, p + Vector3(0, 3.0, 0) - dir.normalized() * length * 0.05)
	add_child(glass)


## The toon look's colour grade and sky (build 14), set once the weather is known.
func apply_look() -> void:
	var mood := "fog" if fog else ("night" if night else ("dusk" if dusk else ("rain" if wet else "day")))
	if Toon.on:
		Toon.grade(env, mood)
		sky_mat.set_shader_parameter("toon", 1.0)
	var cov: float = {"day": 0.75, "dusk": 0.7, "night": 0.45, "rain": 0.95, "fog": 0.0}[mood]
	var lit := Color(1.0, 1.0, 1.0)
	var dark := Color(0.68, 0.76, 0.9)
	match mood:
		"dusk":
			lit = Color(1.0, 0.74, 0.52)
			dark = Color(0.42, 0.34, 0.52)
		"night":
			lit = Color(0.16, 0.18, 0.27)
			dark = Color(0.05, 0.06, 0.1)
			if wet:
				cov = 0.8
		"rain":
			lit = Color(0.62, 0.66, 0.72)
			dark = Color(0.4, 0.43, 0.5)
	if wet and mood == "dusk":
		cov = 0.85
		lit = lit.lerp(Color(0.55, 0.52, 0.55), 0.5)
		dark = dark.lerp(Color(0.3, 0.3, 0.36), 0.5)
	sky_mat.set_shader_parameter("clouds", cov)
	sky_mat.set_shader_parameter("cloud_lit", lit)
	sky_mat.set_shader_parameter("cloud_dark", dark)
	# high streaks, and a different sky on each circuit (build 25)
	var wisp: float = {"day": 0.6, "dusk": 0.7, "night": 0.2, "rain": 0.0, "fog": 0.0}[mood]
	sky_mat.set_shader_parameter("wisps", 0.0 if wet else wisp)
	sky_mat.set_shader_parameter("seed", float(absi(hash(str(track.theme))) % 1000) / 37.0)


## Draw less while a race runs, when the phone can't keep up (race.gd's frame watch), and
## more again when it can. 0 is what Quality asks for. 1: spectators drawn to two thirds the
## distance. 2: shadows reach 60% as far and props stop casting them. 3: no glow, and shadows
## only from close by.
func set_detail(n: int) -> void:
	n = clampi(n, 0, 3)
	if n == detail:
		return
	detail = n
	for c in get_children():
		if c is MultiMeshInstance3D and str(c.name).begins_with("Crowd"):
			if not c.has_meta("range"):
				c.set_meta("range", Vector2(c.visibility_range_begin, c.visibility_range_end))
			var r: Vector2 = c.get_meta("range")
			var k := 0.66 if n >= 1 else 1.0
			c.visibility_range_begin = r.x * k
			c.visibility_range_end = r.y * k
	for m in _prop_shadows:
		if is_instance_valid(m):
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if n >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if sun:
		if not sun.has_meta("dist"):
			sun.set_meta("dist", sun.directional_shadow_max_distance)
		sun.directional_shadow_max_distance = float(sun.get_meta("dist")) * [1.0, 1.0, 0.6, 0.4][n]
	if env:
		if not env.has_meta("glow"):
			env.set_meta("glow", env.glow_enabled)
		env.glow_enabled = bool(env.get_meta("glow")) and n < 3
