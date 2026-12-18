# Next steps

Open work to pick up in a new session. Check data/build.json and the racing-sim-updates
manifest for the next free build number before shipping, since several threads ship.
Next free build after 174 is 175. Overhaul plan (Jesse approved 21:13Z Dec 18): 175 Ice River/Red Ford/Slot water and bed, ice zone, tyre mud ring; 176 Snow Road/Bowl drift banks, packed ice vs deep snow, dark tracks; 177 Mesa/Hoodoo stepped slabs; 178 Playground junction obstacles; 179 global trail narrowing + obstacles, whole-map drive and perf. APK 0.4.0 (version code 161, boot.gd BUILD 161) is the new base, signed with a new key (alias atr-release, keystore and password in the project files folder .signing/, never in the repo or a message). New OTA packs: export the base pack from commit 941380e with --export-pack, then --export-patch against it, and set min_apk 161 in the manifest. That base pack is cached at /mnt/project-files/racing-sim/base-0.4.0.pck (builds 162 to 166 were patched against it). Re-export the APK with build tools present (an Android SDK dir with build-tools/*/apksigner and platform-tools/adb in the editor settings path), then zipalign -p 4 and apksigner sign with that key.

## OTA packs start small again (APK 0.4.0)

Packs up to build 160 were patches against the 0.2.0 base and reached 97 MB, at GitHub's 100 MB file limit. APK 0.4.0 holds everything through build 161, so patches against it start small. Phones still on the old APK need the new one (uninstall first, the signing key changed; the in-game save code carries progress).

## 4LO, desert and canyon (build 170): check on the phone

- 4LO: Jesse found it had no power. Check it pulls from a stop on the touch pedal and climbs the Redwall stairs. LOW_RANGE and CRAWL_SPEED in car.gd are the knobs; the heavy Hauler stalls on the 4th step of a 0.6 m staircase in tools/test_crawl.gd.
- Polish rounds asked for (Jesse 17:37Z Dec 18): five rounds over the whole playground, real features in place of bare hills, and mud that acts like mud (deep, sticky, slowing, gets you stuck). Mud grip with mud tyres is 0.76-0.80 and drag at most about 0.16 g, so it barely slows a truck today.

## Mud, falls pool, winch picker, solid logs (build 169): check on the phone

- How the mud feels: SINK_MUD / SINK_SOFT_MUD / SINK_DEEP_SNOW in car.gd and the bog's _bgd radius in gen_offroad.py are the knobs. The truck's mud coat builds at 0.06 a second in mud (_dirt_step).
- The winch picker bar sits just above the speedometer; check it clears the touch buttons on the phone's wider screen.
- Brush pushes back by speed (_brush_step); if crawling through ferns feels sticky, lower its k.
- The snow trench trails and deep snow are new: a stock crawler in 4LO should get through; deep snow off the trail should be hard going.

## Still open from earlier

- A rare audio crash (seen in 2 of 25 test races around build 105), not yet found.
- Ideas offered to Jesse and not picked yet: a daily streak bonus and a weekly event (also double daily pay and a shorter Settings page, offered with the menus in build 101).

## Freeway fixes (builds 156-157): check on the phone

The Escaped banner now sits on the left under the score, and police damage only marks the paint. All 16 exits are drivable and the barrier has no gaps. The car's collision box is 90% of the body width in every mode (left as is).

## Map rework (build 163): check on the phone

- Frame rate at Falls Shelf, Red Canyon and the Logging Road: about 1.4 million triangles each on the test box, a hair over the old 1.35 million peak. The forest_brush and snow_pines counts in gen_offroad.py are the knobs.
- How the ruts feel: a stock crawler drives the whole logging road in 4HI on the autopilot. Deeper or stickier mud is SINK_MUD / SINK_DRAG in car.gd and dep in rut_run().
- The canyon's red may be too strong at midday.

## Crawler physics, mud and spray (build 162): check on the phone

- Frame rate in Pinewood Hills and by the lake: the new trail brush and reeds raised triangles about 30% there on the test box (camp 0.82 to 1.15 million, lake 0.84 to 1.02 million; still under the old 1.35 million peak at Falls Shelf). The Low and High bands in offroad_park.gd _props and the tyre track count (_tracks_make) are the knobs.
- The swamp water still reads a little pale at a low angle from far off.
- Only the Mesa Sunburst and Krag Yellowjacket have moving axles; the other crawlers' axles are part of the body (their parts didn't split cleanly). The links and shocks don't follow the axles yet.
- The seven Cars.blend crawler thumbnails were not re-baked after the underside paint fix (the underside doesn't show in them).
- Feel of 2WD, 4HI, 4LO and the diff lock on a thumb, and whether traction control should come back in 4LO at a lighter cut.

## Crawling, winch and flags (build 161): check on the phone

Whether Boulder Alley's staircase feels right in low range with a thumb on the throttle (the autopilot gets up it tilted steeply; the ledges are four rocks of radius 4.2 in offroad_park.gd _alley), how strong the winch feels (WINCH_MAX_G), and whether $1,500 to $3,000 a flag is right for the economy. Snowcap Peak still reads pale and hazy on the test box; darker snow albedo barely changed it, so it is likely the glow or sky light at that height rather than the snow colour.

## Off-Road Playground (build 160): check on the phone

Frame rate on the S24 in the forests (Pinewood Hills and Falls Shelf draw the most: about 1.1 to 1.3 million triangles on Medium on the test box, 0.25 to 0.8 million elsewhere), any hitch when the near plants refill (about 1 ms each on the test box, every 10 m driven), the loading time (rock and trunk colliders take about a second to build), and whether the far tree stand-ins read as trees at a distance. The Low and High quality bands in offroad_park.gd _props are the knobs if fps is short.

## Off-road crawlers (build 159): check on the phone

Feel of the six crawlers on the S24 (soft springs, body roll, low gears; car.gd mud_tyres and the locked AWD split), the chase camera height behind the tall trucks, and frame time with a six-wheeler in a full grid. Their map is the Off-Road Playground (build 160).

## Hub stations and dressed bays (build 155): check on the phone

Frame time in the hall with every bay full of cars that have stickers and underglow (each parked car adds its decals and a glow decal). Whether the fade to the race board or the customs bench reads well and is quick enough (hub.gd _shoot_to: 0.22 s out, 0.26 s in, 0.6 s camera ease). The Race page shows the race board behind it (build 158).

## Race board, customs doors, softer neon (build 158): check on the phone

How the underglow looks on the phone at night (soft oval under the car, not too faint), and frame time with glow on. Whether the customs double doors feel right going both ways, and that the board framing on the Race page sits well above the mode cards on his screen shape.

## Freeway Loop (build 151): check on the phone

Frame time on the S24 with traffic (freeway_traffic.gd target_count by quality: 28/42/54; FWPROF in test runs prints traffic and police step cost) by day and
at night (traffic glints and headlight pools add a draw each), and the build time while it loads
(the road and scenery are made at load, about 2 s on a desktop). Feel: traffic speeds (LANE_V,
TRUCK_V), how often they change lanes and exit, near miss reach (NEAR_GAP 1.5 m), the chain
(BANK_GAP 5 s, MULT_STEP 0.25) and the pay (PAY_RATE 0.06 dollars a point in class D). Police chase feel: freeway_police.gd's exports (unit speed by Heat, reaction delay, cooldown times, rewards). Ideas not
done: units following onto the ramps, a freight train on the rail bridge, traffic on the street bridges, rain on the
freeway, a minimap with the exits.

## Builds 149-150: check on the phone

Build 150 is a polish pass (see GAME_MAP 106); on the phone check the Workshop name, the Back buttons, that the hall screens are off behind pages, and frame time with the AI stickers fading.


Whether 2.2x camber reads right (CarDecals.CAMBER_VIS and the 2.2 in car.gd), the AI styles in a
full grid at night (stickers and underglow on 11 cars: frame time on Medium), and the feud's
numbers (FEUD_WINS 3, BOUNTY by class, SETTLE_RACES 15 in game.gd).

## Walkable garage hub (builds 145-147): check on the phone

Build 147: the stick's size and zone, the gold button's place under the right thumb, and
whether the station zones (hub.ZONES) feel right; the side menu is gone (pages only from desks).

Walking speed and the camera's swing on the S24, tap accuracy on small things (the plinth car,
the goals board), and frame time in the hall (props, three live screens, the character) and in
Lo-Fi Customs (six work lamps on High, the bay spot's shadow, the probe). Jesse to judge the
layout: every station's spot is one line in hub._hall_props / _build_customs. Movement weight is all in hub.gd's ACCEL, DECEL, TURN_WALK, TURN_RUN and
TURN_CLIP_SPEED, easy to move either way. Ideas not done: the character sitting in the racing seat at the dealer, a car driving
out of the bay when a race starts, more of the pack's props (arcades and consoles left out:
their screen art leans on real products).

## Graphics passes (builds 143-144) and drift weight: check on the phone

Frame time on the S24 at 30 and at 60 (Settings > Frame rate), night tracks above all (reflection
probe at load, lamp cones, headlight pools). Jesse to judge the new light and the drift weight;
the drift numbers are all in car._drift_update and easy to move either way.

## Trophy cards (build 142): check on the phone

Check the reveal runs smoothly at 30 fps on the S24 (rays shader, foil shader and ~275 confetti
pieces), that the album scrolls well with 50 cards, and that Jesse likes the names, facts and
trophies (all in tools/gen_trophies.py; rerun it, then reimport). Players with an old save get
every card they already qualify for at once, revealed one after another.

## Camber (build 140): check on the phone

Front and rear camber are tuning settings and in the presets (586 of 897 Agile/Stable/Drift presets
set one). Check with Jesse that the camber sliders are felt; the size of the effect is
Perf.CAMBER_LAT (10% sideways grip at -2.5 over 0) and CAMBER_LON (2.5% straight-line grip a
degree). If those change, rerun `python3 tools/tune_presets.py --camber` (about 20 minutes on 4
cores); a full `tools/tune_presets.py` run does not search camber.

## Garage Save bar (build 139): check on the phone

Check the fold rows and the slider-knob-only drag feel right on the S24, and that Save/Discard and
the leave prompt make sense. Edits pending during a test drive stay pending afterwards.

## Horizon tilt (build 138): check on the phone

With Tilt steering the view rolls against the phone (Settings, Level horizon, Full by default).
Check with Jesse that Full feels right at speed and in the cockpit; if it makes anyone queasy,
default to Half (game.gd default_save "tilt_horizon": 1). The roll uses the same smoothed reading
as the steering, so there should be no lag between the phone and the horizon.

## Garage parked cars (build 137): check on the phone

The garage hall now parks the player's other cars in the bays (menu._park_cars, PARK_MAX [4, 8, 14]
for Low/Medium/High). Each is a whole car model drawn behind the turntable: check the menu still
holds 30 fps on the S24 Ultra on High with a full garage, and drop PARK_MAX[2] if not.

## Rally: taken out (Jesse 2026-12-15)

Jesse, while dedicated rally cars were being started: "Just scratch the rally stuff", then "Lets
pull it out entirely". Build 136 removed the mode, its stages, co-driver and the Rally preset (see
GAME_MAP 92). Don't bring rally back unless Jesse asks. The unused gravel-road code (car.gd surface
4, stage_road.gd, stage_dressing.gd, the track_builder stage branches, the stage shaders) can be
deleted if he wants it gone from the code too; it was left in to keep the circuits safe.

## Cockpit helmet cam (second pass shipped in build 121, live mirror and hands in 129)

- Build 129: check mirror cost on a phone (Medium and High). If fps drops, raise _mirror_every or
  lower mirror_cam.far in cockpit.gd. On the test box the mirror once went black at one spot
  (Pinewood default seed, about 30 s, also in build 127); not seen on a phone.

- Not yet checked on a real phone: cockpit fps on Medium and High with the soft cabin on (an
  extra half-size pass of the cabin and one screen pass). If it drops, lower _cabin_scale in
  camera_rig.gd or skip the soft cabin on Medium. Check with --rendering-method mobile.
- Head look strength (camera_rig.gd, hy = travel * 0.6 + yaw rate * 0.25) may want tuning by feel.
- Small leftovers: Car_236 shows a thin sliver at the front of the door top; Car_230 shows its
  own body interior through the windscreen (older issue).

## Performance pass (build 164): check on the phone
- If the frame rate drops again, a screenshot of the overlay now shows "(physics N, drawing N)" and "screen reset xN". Small parts with a big CPU figure mean waiting on the screen; if resets happen and it stays slow, the next suspect is Android's frame pacer (Swappy, project setting display/window/frame_pacing/android/enable_frame_pacing, only changeable in a new APK).
- Not done: pooling or stopping far 3D audio players (79 in a street race with 7 AI), capping wrecks near the player.

## Off-Road Playground QA and polish (build 165): still open
- Only Mesa Sunburst and Yellowjacket have moving axles; the other crawlers need their axles split out in Blender (not available here).
- Blocky patches on the dunes come from colour.png's kind channel at its texel size.
- Shallow creeks now read as muddy water, but still as a flat sheet from the driver's height; more depth cues (darker bed, ripples that hold up at a grazing angle) would help.
- Check the frame rate on the phone at High in the logging road and lake (the busiest views, about 1.9M triangles).
