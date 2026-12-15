# ATR Motorsport — street circuit racing simulator (Godot 4.4, Android)

ATR stands for All Things Racing. The game was called Apex GT up to build 109 (and APEXLINE before that).

Mobile racing sim built in Godot 4.4.1 (Mobile renderer, Jolt physics), landscape, touch controls.

## What's in it
- **298 cars** from the Lowpoly Vehicle Mega Pack (road cars and race cars; the formula cars were
  removed in build 6 and owners refunded from `data/retired.json`; 27 look-alikes that shared a
  body with another car were folded into one car per body in build 12, listed in
  `data/merged.json`, and owned ones become their twin with paint and upgrades), each with its own
  physical spec: mass, power and torque curve, gearbox, drivetrain (FWD/RWD/AWD), differential,
  weight distribution, CoG height, tyre grip and stiffness, brakes and bias, spring rates, anti-roll
  bars and aero. Rated with a PI number into classes D, C, B, A, S, R. A class's career events take only cars rated in that class (its PI range, both ends), and the rivals are drawn from it too (build 22).
- **6 street circuits** traced from real layouts (Monaco, Marina Bay, Baku, Las Vegas, Jeddah,
  Albert Park; data: bacinger/f1-circuits, MIT), each also run in reverse = 12 layouts, built at
  runtime with walls, catch fencing, city blocks, trees, lamps, grandstands, a start gantry with
  working lights, water and per-track lighting.
- **Physics** (`scripts/car.gd`), **AI** (`scripts/ai_driver.gd`), **career** (`scripts/game.gd`).
- **Handling** (build 12, arcade-leaning): 8% more grip on every car (`Perf.ARCADE_GRIP`), a
  combined-slip curve squarer than a friction circle so braking and turning work together, ABS
  that leaves room for steering, grip that falls off gently past the limit, anti-dive so hard
  braking keeps the rear tyres loaded, and an always-on recovery aid that eases a spin once the
  car is clearly sideways. Each car keeps its own grip, power, weight and balance.
  `tools/test_handling.gd` drives brake-and-turn, lift-off and flick tests on a flat plane.
  `tools/audit_handling.gd` measures every car type (or `CARS=id,id`) for 0-100, quarter mile,
  braking, a full-lock circle, a half-lock step at 120 km/h, a flick, a slalom and wall hits;
  `TESTS=` picks tests and `TRACE=1` prints per-wheel traces.
- **Racing line** (`tools/min_curv.py`, build 12): minimum curvature inside the track edges, so
  every bend is taken wide on entry, tight at the apex and wide on exit. The drawn line, its
  braking colours and the AI all use it.
- **Racecraft** (build 12): each AI driver has a line of its own that wanders a little, pulls out
  of the slipstream, dives up the inside into braking zones and races side by side giving room;
  the car ahead makes one defensive move per corner (covering the inside, or moving across on a
  straight before the car behind is alongside). Nobody moves over on a car that is already alongside,
  hairpins are taken single file, and a driver who runs out of grip lifts instead of sliding wide.
  No catch-up speed. The AI level setting also scales aggression.
- **Track variants** (`scripts/variants.gd`): each circuit in 18 preset versions, both directions
  at day, evening and night, each in the dry, rain or fog = 108 track selections in Quick race.
  A circuit's own time in the dry is open from the start; a podium with opponents (or a
  time-trial medal) on a variant opens the next ones: other times of day from the base, rain,
  fog and reverse from each dry time, reverse from each rain or fog. Records and ghosts are kept
  per variant. Career events run at set conditions (build 12): club classes at each circuit's own
  time in the dry, then evening, night, rain and fog as the classes go up; championship rounds
  vary; dailies roll their own. Racing a variant in the career opens it in Quick race. At night every circuit
  has its street lamps and floodlights lit, with pools of real light following the camera.
- **Weather**: wet races (grip x0.8, slippery kerbs, rain, spray, wet tarmac) and fog (grip as
  dry, short sight lines) on chosen events, some dailies and every variant. **Slipstream** between
  all cars (`race_fx.gd`).
- **Progression**: race bonuses (clean race, fastest lap, places gained), driver XP and levels
  with cash rewards, 34 career goals, time-trial ghosts per circuit and class (`ghost.gd`).
- **Rewind** (`rewind.gd`): the last 10 s of every car, the clock and the race state are kept;
  three rewinds of 5 s per race, each taking 15% off that race's credits. Not in time trials.
- **Replays and photo mode** (`replay.gd`): every car recorded at 20 Hz; TV, chase and orbit
  cameras, speed, scrubbing, any car; photo mode hides the interface.
- **Paint** (`car_paint.gd`, `data/paint_keys.json` from `tools/paint_keys.py`): each car's body
  colour family is found from its model; a respray shader recolours those texels with 15 colours
  and gloss, metallic or matte finishes.
- **Decals** (build 13, `car_decals.gd`, `assets/decals`, `data/decals.json`): 102 stickers
  (words, flames, icons) in the garage Decals tab. Each is a Decal projected on the body only
  (render layer 11), placed on both sides, left, right, roof, hood, front or rear, with position,
  size and rotation; up to 8 per car (the mobile renderer's per-mesh limit). Saved per owned car.
  Build 15: the roof and hood are found per model from the body's height profile (so a sticker
  sits on the roof panel or the bonnet, not across the windscreen). Build 16: a sticker on both
  sides is always a mirrored pair, same spot and tilt as seen from each side, the left picture
  flipped so flames run the same way; words and badges keep reading the right way round.
- **Ride height** (build 13): a tuning slider, -50 to +50 mm. Moves the suspension mounts (and the
  body in the showroom); lower drops the centre of gravity and adds downforce on cars with aero,
  but leaves less travel; higher does the reverse.
- **Tuning presets** (build 15, `Perf.PRESETS`): Stock, Agile, Stable, Drift and Top speed on the
  Tuning tab, each set from the car's own stock values; moving a slider makes it a custom tune.
  The anti-roll bars now move the grip balance between the axles (a stiffer front pushes, a
  stiffer rear rotates) so tunes are felt. `tools/test_presets.gd` measures each preset on a
  flat plane (bend, power slide, 0-100, 0-160, 400 m, top speed).
  Since build 126 each car has its own preset setups in `data/presets.json`, from
  `tools/tune_presets.py`; rerun it when cars or the car physics change. (A Rally preset from
  build 131 went with rally in build 136.)
- **Test drive** (build 15): a button in the garage drives the current car, as tuned, alone on
  any circuit with no laps to count. No money, damage, records, ghosts or stats change, and the
  pause menu switches presets and restarts on the spot.
- **Toon look** (build 14, `toon.gd`, `style_fx.gd`; Settings > Toon look, on by default): cel
  shading (toon diffuse and highlights) on cars and the world, an ink outline pass on car bodies,
  a colour grade per time of day (3D lookup table: day, dusk, night, rain, fog) and a banded sky
  with flat two-tone clouds. Also bright sparks with a star flash on hard hits, and taillight
  trails after dark (one mesh for the field, faded near the camera; Medium and High).
  The ink outline is skipped past 60 m, and on Low only your own car has it.
  Off gives the build 13 look. Speed lines at the screen edges from about 140 km/h have their
  own switch (Settings > Speed lines).
- **Asphalt** (build 14, `Shaders.ROAD`): stone-chip grain with small bumps that catch the light,
  faded with distance so it does not shimmer, a darker polished racing line, and in the wet a
  glassy film and puddles; after dark the wet road also mirrors the lamp-lit city in streaks.
- **Speed on phones** (build 16): the shaders' value noise is read from one baked texture
  (`data/fx/noise.bin`, made by `tools/make_noise.py`) instead of computed with sin() per pixel;
  the road's grain is read only near the camera and its rain layers only in the wet. In a race
  the 3D resolution drops (to 55% at most) when the GPU cannot keep the frame rate and comes back
  when it can. Settings > Show frame rate puts FPS, GPU time and the resolution on screen.
- **Clouds and skyline** (build 25): soft heaped clouds lit from the sun's side with darker
  undersides and bright edges toward the sun, fading into the haze at the horizon, with thin high
  streaks on clear days; worked out at half the screen's size so they cost next to nothing. A
  different sky on each circuit. The distant city is a few districts on their own street grids,
  tallest in the middle, with set-backs, crowns and masts, drawn out to the far plane. Glass
  reflects the sky, window grids blend smoothly with distance instead of shimmering, each lit
  window has its own warmth, and the per-window randomness reads a texture rather than a sin()
  hash, which speckled on some GPUs.
- **Drift campaign** (build 26): a Drift page with five tiers, D to S, of four timed solo runs.
  A slide counts above 12 degrees and 30 km/h with all wheels on the road; points come from the
  angle (full at 35 degrees) and the speed, and a chain of slides with no break of 1.5 s builds a
  multiplier (+0.5 every 2 s held, +0.5 for each switch of side, x5 at most). A hit, a spin or a
  reset loses the chain. Bronze, silver and gold targets per run come from
  `data/drift_targets.json`, worked out by `tools/calib_drift.gd` from each circuit's bends and a
  typical car of the class. Each run takes a car of exactly its class, like the career. A tier
  opens with medals in three runs of the one before. The best run is kept as a ghost
  (`user://ghosts/<event>.ghost`, timed from the green light) that drives with you on later runs
  and in the replay. Scoring and readout: `scripts/drift_mode.gd`.
- **Polish pass 1: handling** (build 27): the counter-steer help only steps in when the rear
  tyres slide more than the fronts, the yaw rate runs well past what the steering asks for, or
  the car is past 7.5 degrees sideways (it used to read a fast sweeper as a slide and pulse the
  steering), and it ignores a wheel in the air. ABS can cut a locking wheel almost to nothing and
  comes back fast below the tyre's peak, so tall and short cars no longer lock the rears and turn
  sideways under hard braking. On tall road cars the rear anti-roll bar counts for less, so they
  stop lifting the inside rear wheel and slowly spinning in long bends; tuned bars still move the
  balance the same way.
- **Polish pass 2: opponents and race flow** (build 28): opponents only counter-steer when the
  car really slides or rotates faster than the steering asks (they used to read normal body slip
  in a fast bend as a slide, give away lock and run wide into the wall), and brake harder to
  their target speed so they make the Riviera chicane instead of stacking up in it. The results
  table keeps cars still running in their order on the road. Car sounds no longer start, stop or
  create players for every bump: far cars pause their players and stop processing them, shots
  reuse three players per car, and volumes only change when they move by a quarter dB. That
  churn could trip a timing fault in Godot's audio mixer (seen at Lakeside Park, mostly when
  tests run races faster than real time). `tools/probe_line.gd` prints the racing line, walls
  and AI speed profile for a stretch of track; `APEX_SEED`, `APEX_HITLOG`, `APEX_AITRACE=a,b`,
  `APEX_AIPEAK` and `APEX_AIBRK` help when tuning the AI in test races.
- **Polish pass 3: career, series, quick race and championships** (build 29): the results
  screen of a championship round says where you stand ("Round 2 of 4 done. You're P3, up from
  P5") and has a Standings view with each driver's points from the round and in total (shown
  first after the last round). Level points are split by most wins, then most seconds and so
  on, then the better finish in the latest round (they used to fall to alphabetical order);
  each season keeps every driver's finishes in `fin`, and retiring counts as a finish behind
  the field with no points. `Game.champ_table()` gives the standings, the career card shows
  your place, and `tools/test_champ.gd` runs a four-round season. Quick race remembers the
  circuit, conditions, laps, opponents and AI level in the settings (`quick_race`), so they
  survive closing the app. Series cards name the class of the next round and whether a car
  in the garage fits it. `APEX_MODE=champ APEX_EVENT=<id>` runs a championship round in a test
  race, `APEX_ENDAT=<s>` shows the results early and `APEX_STANDINGS=1` opens on the
  standings (for screenshots on a slow renderer).
- **Polish pass 4: game modes** (build 30): the event's goal stays on the HUD under position
  and lap (`Race.goal_status()`), green while it is met: top N in a comeback, top N with no
  contact in a clean race (red once contact is made), beat the rival in a duel, a podium in a
  series round, a win in a career race or daily sprint, the round in a championship, and the
  next medal time in a hot lap. Lap ghosts now save the lap's time at every 10 m (`trace`),
  so hot laps and practice show the live delta against the ghost from the first lap ("Ghost"
  replaces "Best" until a lap is set), and against whichever is faster after that.
  `APEX_GOAL=<n>` sets the goal of a test race.
- **Polish pass 5: menus** (build 31): Home has an Up next card (a championship under way for
  the car you drive, or the next unfinished career event in its class) that opens the event
  in one tap. Dealer cards sit on a dark backing so the showroom spotlight behind the strip no
  longer washes them out. The tilt sensitivity and invert rows only show with tilt steering.
- **Polish pass 6: frame rate and sound** (build 32): the start lights and the observation wheel
  cabins were 4,096-triangle spheres, and the wheel's 28 cabins cast shadows; they are now shared
  160-triangle balls with no shadow (`track_builder.gd _ball`), about a quarter fewer triangles
  per frame at the start and on Marina and Neon. Trees and street props stop drawing past 900 m.
  A hard limiter on the main output keeps peaks under full scale, and road cars give a soft clunk
  on each upshift (your car only). `tools/probe_draw.gd` lists what a race draws, by group
  (`APEX_DRAWPROBE=1`).
- **Drag campaign** (build 33): a Drag page with five classes (D to S), four runs each from an
  eighth mile to a half mile, and the class's best driver in the last run; three wins open the
  next class. Runs are head to head on Mesa Dragway (`data/tracks/dragway.json`, from
  `tools/gen_dragway.py`) with a side-on camera. Hold the needle in the green for the launch,
  then press Shift (pad, E/Space/Enter, or RB/A on a controller) while the revs are in the green
  band; each launch and shift is graded. Every rival is built to a set PI inside the class, and
  its PI, power and weight show on the run's card before you line up (`scripts/drag_mode.gd`,
  `game.gd drag_*`). The first win pays in full and a repeat win pays a fifth.
  The start rev gauge is now a round dial with a needle in every race, and the black blobs that
  could show over a low sun are gone (sky shader). `tools/test_drag.gd` covers the campaign.
- **Updates you can see** (build 34): the game no longer downloads updates on its own. When the
  manifest has a newer build, a card in the menu says so with the notes and size; Download shows
  progress, the pack is checked against the manifest's `size` and `sha256`, and Restart now saves
  and restarts into it (`scripts/ota.gd`, `menu.gd _update_card`). Settings has an Updates row
  with Check for updates. `tools/test_ota.gd` runs the flow against a local server
  (`APEX_OTA_BASE`). The drag shift meter is the same needle dial as the start gauge
  (`hud.gd draw_dial`), and the showroom has a studio wall with light strips, a lit turntable
  and a gloss floor.
- **Cockpit view** (build 106): a fifth camera, Cockpit, sits between Close and Hood in the camera button's cycle (and in Settings). Every car gets a detailed interior shaped to its own body: hypercars, supercars and GTs get stitched leather in a colour picked to suit the paint, carbon, brushed metal, alcantara, a quilted seat panel, a digital cluster, shift lights on the wheel, paddles and a glowing ambient strip at night; race cars get a roll cage, carbon buckets with harnesses, a switch panel, a quick-release wheel with its own data screen and a fire pull; trucks, classics, EVs, small cars and sports cars each get their own dash, dials, wheel and seats. The wheel turns with your steering, the driver's hands stay on the rim (from Jesse's driving animation), the gauges, gear and shift light are live, the mirror shows the cars behind, rain beads on the windscreen and the wipers sweep it, heavy damage cracks the glass, and the head leans a little with the g forces. In the cockpit the screen's rev dial steps aside, since the car's own dials show it.
- **Cockpit polish** (build 107): the wheel and the driver's arms now turn the same way you steer, and the rear-view mirror shows the real cars behind you (live, drawn only while someone is behind, less often on Low graphics). The cockpit view is narrower (56°, opening to 60° at speed) and looks a little down, so the dash and wheel fill the bottom of the screen. Interiors were reworked from real cars: bigger dials set in the wheel's upper opening, wood fascia with chrome beading and separate chrome dials in classics, a dark leather and alcantara dash in exotics, slimmer pillars and roof trim, a demister slot and speaker grille, framed vents. Cars whose cockpit sat in the wrong place (rounded hatch roofs, long glass noses, very low roofs, body pieces poking into the cabin) now fit, and the damage and assist notices move up under the lap timer in the cockpit.
- **Cockpit polish, third pass** (build 108): steering wheels now look like real ones. Modern wheels have an airbag pad, two lower spokes in a V and switch panels on the side spokes; classic wood wheels have drilled alloy spokes and a small horn boss, so the dials show above the hub. A-pillars and B-pillars are broad, flat trims instead of round bars, and race cars have a strap window net (no shimmering mesh) with the head pad moved back out of the view.
- **Cockpit view and hands** (build 109): the cockpit view is tighter (48°, opening to 51° at speed) so the road through the windscreen is bigger, with the dials still in view. The driver's hands now roll with the rim as the wheel turns, so they stay wrapped round it instead of sticking up off it.
- **Helmet cam** (build 114): the cockpit view now looks out through a helmet. A padded helmet opening with a rubber seal frames the screen edges, and the cabin close to your eyes (dash, pillars, door cards) is softly out of focus so the road through the windscreen stays sharp. The soft focus is the camera's own half-size depth-of-field, so it costs about nothing; Low graphics keeps the helmet edge and skips it. Fixed: a black line across the lower windscreen (the parked wipers, now shown only while wiping, and a thin demister strip, removed) and a dark wedge by the left door mirror (the body's door top reaching into the cabin, now cut away).
- **Luxury garage showroom** (build 132): the main menu now opens inside Jesse's luxury garage (his nightline_luxury_garage model, finished state only: no dirt lot, scaffolding, frame, gardens or build animation) instead of pitch black. The car turns on a low round black plinth in the middle of the marble hall, with the six floor lights round it and a warm light strip at its foot; the camera sits a little lower than before and looks down the hall past the car, so the gold-trimmed bays, wall lights and ceiling strips run away behind it. The hall is lit cheaply for phones (no shadows from it, its own glowing strips and a few unshadowed lamps that touch only the hall: two on Low, four on Medium, six on High), its pale stone is toned down so the car stays the brightest thing on screen, and a soft dark band across the top keeps the header and the top row of buttons readable. Inspect stays inside the hall. `APEX_MENU_SHOTS=view:x/y/z/tx/ty/tz/fov` saves the showroom from any point with the menus hidden. Model: `assets/garage/garage.glb` (cut down from the original with a short script; the original is kept in the project files).
- **Rally: no black shape behind the car, a co-driver you can hear** (build 133): the solid black shape under and behind the car on the rally stage was the car's own shadow, not the dust. The forest's morning sun stood 24 degrees up and the dusk sun 5, both in front of the chase camera for most of the stage, so the car threw a shadow metres long back toward the camera, and the toon shading drew it nearly black on the pale gravel. On a gravel stage the sun now stands at least 42 degrees up by day and 18 at dusk, and shadows there are a shade (70%) rather than ink. Gravel skid marks were part of the same dark patch: they are now laid only in a real slide, by the rear tyres, narrower and only a little darker than the road. The co-driver follows the sound effects slider 3 dB above the engines (it was a fixed level the engine drowned), and the engines dip 5 dB and the music dips while he talks, as they do under Dee on the radio.
- **Rally: no more earth banks along the stage** (build 134): the raised earth bank that ran along both sides of the whole of Pinewood Pass (up to 1.5 m high with a slope behind it, built in update 112 to stop cars in place of barriers) is gone; Jesse: "super big unnatural barrier bumps ... You dont ever see this on real rally tracks". Past the verge and its shallow ditch the forest floor now carries on nearly level, with small lumps and hollows, into the hillside the road is cut through, so the trees, ferns, stumps and rocks stand right at the roadside. A car that runs wide drops into the ditch and goes on into the trees, which are solid; the only invisible wall is still the one 50 m out.
- **Pinewood Pass rebuilt as a real stage** (build 135): Jesse: "it doesnt feel like a rally game. Even the track doesnt sell to me as a rally track". The road is 6 m wide (was 8.5, a forest park road), 2.8 km long (was 4.4), and twisty: a bend about every 105 m (was 170), most running straight into the next so the co-driver calls them together ("Left 4 into Right 3"), 35 calls in all (was 26). Same sections in the same order (the Esses, Crest Run, three hairpins down Hairpin Hill, the creek bridge, Valley Flicks, the Big Jump, Sawmill Squares, Long Left), with crests that hide the next bend and a crest that throws you straight into a left 4. Records, ghosts and best stage times from the old stage are cleared once (medals are kept). `tools/gen_routes.py pinewood` rebuilds it.
- **Touch-friendly tuning, a Save button, wheels without scrolling** (build 139): Jesse: "The sliders make it difficult to tune, especially when having to scroll down ... you accidentally press the slider to a different spot", "we need a save button on all of the tabs so we know for sure that the customization stuck", and "you have to scroll all the way back up to hit Fit". Each tuning setting (and each sticker setting) is now one line showing its value; tap it to open a slider with - and + buttons either side, tap again to close it, and only one is open at a time. An open slider moves only when you drag its knob, so a thumb landing on it while scrolling changes nothing. Every garage tab but Info has a bar at the bottom that stays put: "Unsaved changes" with Discard and Save, or "All changes saved". Tune, paint, neon, flames, wheels and stickers show on the car straight away and a test drive uses them, but they're kept only when you tap Save; leaving the garage or switching car with unsaved changes asks Save, Discard or Keep editing, and closing the game without saving keeps the car as it was. On Wheels, tapping a rim you own (or the factory wheels) puts it on at once, and a rim you don't own shows its "Buy and fit" button in that bottom bar. The tune slots' button is now "Store" so it isn't mixed up with Save.
- **Horizon tilt for tilt steering** (build 138): with Tilt steering, the view now turns back against the phone as you tilt it, so the road's horizon stays level with the real world instead of tipping with the screen. It works in every driving camera, the cockpit included (the drag side shots stay still), follows the phone only while you're steering, and eases back level when the race ends. Settings (main menu and pause menu) has a new tilt row, Level horizon: Off, Half or Full (Full by default). Also in the polish pass: the Cockpit camera choice is now kept after closing the game (a save kept putting it back to Bumper).
- **Brighter garage hall, your cars parked in the bays** (build 137): Jesse: "the background garage could use better lighting. Maybe you can put some of the players owned cars in the parking slots". The hall behind the turntable is a step brighter (ceiling strips, walls, floor and the turntable lamps), each parking bay has a soft pool of light under it, and the light cans round the turntable are brushed metal instead of near-black. Your other owned cars now stand in the bays, most recently bought first: up to 4 on Low graphics, 8 on Medium, 14 on High. The car on the turntable never shows twice, and the bays update when you buy, sell or switch cars. Also in the polish pass: an upgrade that doesn't change the car's PI now says "PI stays 305" rather than "PI 305 → 305".
- **Rally taken out** (build 136): Jesse: "Just scratch the rally stuff", then "Lets pull it out entirely". The Rally tile is gone from the Race screen with its page, its 20 stages on Pinewood Pass, the co-driver and the Rally tuning preset. On the first launch of this build a save loses its rally medals and stage times and its Pinewood Pass records, ghosts and conditions; money a medal paid stays. A car left on the Rally preset goes back to Stock (a saved tune slot on it too). The gravel-road support in the car and track code is still there, unused, in case a dirt road is wanted again.
- **Rally tuning preset** (build 131): a sixth preset beside Stock, Agile, Stable, Drift and Top speed, worked out for each of the 298 cars on gravel with the stage suspension: a gravel bend, a slow bend with full throttle out, a pendulum flick, hard braking, a bend held over rough ground, and stage pace (100 km/h) down four lines over rough ground with swells, potholes and two crests. Each car keeps the ride height, bar, diff, brake bias, steering lock and gearing mix that makes it pull harder out of loose bends and get thrown about less by the bumps than stock, without spinning, wandering off the line, settling slower after a flick or braking longer, and no car leaves its class. Two more rough lines, kept out of the search, check the result. The Tuning tab and the test drive pause menu say what it changes on that car and what it does. Tool: tools/tune_rally.py (writes preset "5" into data/presets.json).
- **Hoon-again drift challenge** (build 130): a limited event with a legendary prize. From Dec 14 to the end of Dec 28 (Arizona time; the same dates for every player, not counted from install), every drift point counts toward 1,000,000: drift event and daily drift run scores, and the drift part of every banked style chain in races, rally stages and time trials (test drives and Stunt Park count nothing). At the total, the ATR Hoon-again (Jesse's model, class A 625, legendary, RWD drift build) goes into the garage. It's never in the dealer, rivals or prize pools, and it can't be sold. Home shows the event card with a progress bar and countdown above the dailies, the Drift page has a strip, and View opens the event page with the car on the turntable. The card stays for three days after the end. Results notes show the points each run added. Events live in `GameS.SPECIAL_EVENTS` (car, target, UTC start and end); prize cars sit in `data/cars.json` with an `event` field and are kept out of `game.cars`. `tools/test_special.gd` checks the dates, scoring, award and no-sell; `APEX_SPNOW=<unix time>` fixes the event clock and `APEX_SPPTS=<points>` sets the progress for menu shots.
- **Rally: crash out, rewind, dust** (build 128): rally stages no longer have invisible walls. The invisible sheet along the top of the banks is gone, and the only wall left is a boundary about 50 m out from the road, so a car that runs wide can tumble down the slope and into the woods. Instead, every tree trunk and every rock near the road is solid exactly where it is drawn (a rock used to have a round collider that stuck out past one side of it, which drove like an invisible wall). Reset still works anywhere off the road. Rewinds work in rally like in circuit races (each one costs 15% of the pay, as there), and the co-driver's calls roll back with the car. The tyres throw up more dust, and a slow haze hangs in the air behind the car for a few seconds (less in the wet). The chime on a wreck is gone; crash sounds stay, and the chime still marks a cut corner.
- **Tuning presets for each car** (build 126): Agile, Stable, Drift and Top speed are now worked out for every one of the 298 cars, by driving each car headless through bends, lifts, flicks, power slides, drifts and long straights and keeping the setup that does the job best on that car. Agile turns a median 10% further in bends with less of the old loss of traction out of slow corners; Stable slides less on every car and pulls harder out of slow corners; Drift scores a median 38% more drift points than stock (the old preset: 34%); Top speed never loses top speed any more (the old 0.88 final drive cost three cars a little) and gains a median 6 km/h. No preset moves a car out of its class. The Tuning tab shows what each preset changes on this car and what it does ("Turns 53% further in bends"), and the test drive pause menu shows the same. Saved tunes still on a preset pick up the new setup. A few grippy race cars already turn in at their grip limit, and their Agile note says so. Tools: tools/preset_eval.gd, tools/tune_presets.py (writes data/presets.json), tools/preset_report.py.
- **Rally stages in the forest** (build 125): Pinewood Pass now runs through the middle of the woods. Trees from the Quaternius Ultimate Nature Pack stand right at the top of the earth banks, some leaning over the road, with ferns, bushes, mossy rocks, stumps and fallen logs among them and a dark needle-and-moss floor underneath; the banks and verges rise and fall unevenly, the forest has thickets and clearings, and fences only stand where the ground really drops away. Rally stages no longer draw a racing line: the co-driver's calls are the guide.
- **Rally stage, rough road** (build 122): Pinewood Pass's road is no longer flat. It has a crown down the middle, off-camber sections that lean the wrong way, banked corners, berms of loose gravel on the outside of bends, crests that make the car go light, dips, potholes and ruts, with ditches and a loose verge at the edges. Hollows show darker and crests paler, and puddles gather in the hollows in rain. All the bumps come from the road itself, so the softer, longer-travel rally suspension soaks them up and the body pitches and rolls over them; the made-up shake on gravel is gone. Boulders sit at the inside of tight bends to cut close to or clip, and a car that hits one bounces off rather than getting stuck on it. The rally rivals now lift for crests in bends and take the rough road into account, so their times stay fair.
- **Third polish pass** (build 124): rally stages start and finish in the forest, without the circuit grandstands and pit garages that stood there; the rally list no longer says "Pinewood Pass Reverse, reversed"; a lost drag race shows both times under the banner, and the line under every banner has an outline so it reads over bright sky; every engine, tyre and road sound pitch is checked before it reaches the audio mixer (a bad value is dropped), and crash and crowd sounds stop before their sound is swapped, against the rare audio crash late in a race.
- **Helmet cam, second pass** (build 121): only the inside of the car is soft now. The road, the track, everything through the glass and the rear-view mirror's picture stay crystal clear (114's depth-of-field blurred the whole view on phones). The cabin is drawn by a small camera of its own at half size and laid over the view softened; it follows the race's resolution scale, and Low graphics skips it. The helmet's edge is slimmer and shows mostly in the corners. The view now turns like a head: a little into the corner as the car turns, and toward where the car is going when it slides, eased so it helps when drifting.
- **Live rear-view mirror and hands at full lock** (build 129): the cockpit mirror now shows the real world behind (road, trees, buildings and cars) on every track, rally included, instead of a painted grey road. It draws every few frames with a shadowless sun and no sky effects of its own to keep the frame rate. At full lock each hand follows the rim as far as the wrist and arm allow, then lets the rim slide under it, so both hands stay gripped.
- **Race screen pictures** (build 115): each mode tile on the Race screen has its own picture across the top, a frame from the game itself (a hypercar at night on the strip for Career, a GT3 pack for Series, a launch at the dragway for Drag, a classic coupe smoking its tyres for Drift, a sunny street circuit for Quick race; build 118 adds a hatchback kicking up dust on Pinewood Pass for Rally, re-shot in the new forest in build 127), graded as one set with a light wash of the tile's colour. The tiles are a little taller so the name, line and progress keep their room. Pictures live in `assets/ui/modes/<mode id>.jpg` (600x260, imported lossy); a mode with no picture gets a band of its colour.
- **Rally** (build 116): a new discipline on the Race screen. Rally stages are one car at a time against the clock on gravel. The first stage is Pinewood Pass in Kettle Forest, 4.4 km of loose gravel through pines with five jumps, crests, a timber bridge over a creek, two split times and a lodge at the finish; it also runs in reverse. Gravel has its own handling (less grip, the tail steps out and gathers back, a slide is the quick way round a hairpin), every car gets a softer, taller rally setup on gravel, the tyres crunch over stones instead of squealing, dust trails off the rear tyres and the car leaves brown ruts. A co-driver reads the stage ahead: a card at the top of the screen shows the next bend (direction, 6 flat out down to 1 and hairpins, square, long, tightens, opens), the distance to it and what follows, and a spoken co-driver calls it out ("Left 4, into right 3", "100, jump"). Splits show your place on the stage so far. Twenty rally events in five tiers (D Gravel school to S Pinewood legends) mix day, dusk, night, rain and fog; the stage times you race are worked out from your own car, so any car of the class can win, with bronze for the top 6, silver for the top 3 and gold for the stage win, and three medals open the next tier.
- **Rally stage rework** (build 119): Pinewood Pass is now a real forest stage. The road is cut into hill country: it climbs about 45 m to a ridge, drops down switchbacks into a creek gorge, crosses the timber bridge and climbs out again, with banks and rock cuttings on the uphill side, a timber fence where the ground falls away, and hills and valleys all round. The forest is thick (pines with birches in the hollows and the odd dead snag) right out to the far hills, spectators gather behind red and white tape at the jumps, the hairpins and the split points with tents and flags, and black and yellow chevron boards mark the tight bends. The light is a lower, warmer morning sun with a little haze. Gravel now feels like gravel: less grip, slides that start easier and carry on longer, and a bumpy, rutted surface you feel through the suspension, the camera and the phone's vibration (on the Haptics setting). The reset button works with a thumb on the throttle, puts the car back upright on the road at the last good spot (never on a jump), stays up all through a stage, and a car on its roof or stranded off the road is put back by itself after a few seconds.
- **Stunt Park** (build 117): a free drive lot packed with things to jump and climb, in whatever car you're driving, with nothing at stake (no money, damage, records or stats). Open it with the Stunt Park button in the Garage (any tab) or at the top of the Test drive list. In the lot: the **Mega Ramp**, a long climb to a deck 30 m up, a steep roll-in, a kicker and a 20 m gap onto a long landing (about 2 s of air and 55 m in a slow car); **Only Up**, a spiral of floating platforms round a striped tower, 18 steps and 54 m up, joined by wide ramps, narrow ramps, split lanes with a hole between them, steep ramps, beams and jumps over gaps, with a flag every four steps; three jump lanes (small, medium and big kickers, each landing rising from the ground so a short jump lands on a slope, not a wall), a row of table tops, and a raised plaza with a second tier and a drop-off jump. The readout at the top left shows your best air time and distance and how far up the climb you've been, with three shortcuts: Mega ramp (onto the deck, lined up with the roll-in), Climb (back to the last flag you touched) and Start. Reset is always there: on the climb it puts you on your last flag, anywhere else upright where you are. Each jump over 0.8 s shows its air time, distance and height. The whole park is one mesh and one collision shape (about 16,000 triangles, one draw call), so it costs a phone little.
- **ATR Motorsport** (build 110): the game is renamed ATR Motorsport (All Things Racing), with Jesse's new logo and key art. The launch splash, title screen and race loading screen use the night city street circuit art (cut to a phone's 19.5:9 shape so the logo stays in view), the menu header, saved photos and the start gantry (two logos either side of the lights) carry the new logo, photos and videos go to Pictures and Movies, ATR Motorsport, and Settings reads "ATR Motorsport (All Things Racing)". The app's name and icon on the phone come from the APK: APK 0.3.0 (build 110) has them; the over-the-air pack can't change them. Backup codes keep their old APEXGT1 tag so codes copied before the rename still restore. Car makes such as Apex Formula keep their names.
- **Steering wheel and vibration** (build 111): Settings > Steering has a third choice, Wheel: a steering wheel on the screen's lower left (lower right with Left-handed) that you turn with your thumb like a real one. Turning it a third of the way round (120°) is full lock, Wheel sensitivity makes that more or less, it springs back to straight ahead when you let go, and an arc round its edge shows how far it's turned. Nitrous sits beside it, and Button layout can move and resize it. Vibration is now Off, Light, Medium or Strong: a hard jolt for a crash, a bump for trading paint with another car, a knock for hitting a wall, a quick rattle over the kerbs and along a barrier, and a light buzz while the car slides or drifts. The APK already has the vibration permission, so it works from this update.
- **Launch revs, engine shake and a launch zone for every car** (build 113): revving on the line now plays the engine's on-throttle sound (before, the line's throttle never reached the sound, so the revs played the thin overrun loop), runs louder on the grid and louder still in drag runs, snaps up quicker on light high-revving engines, bounces off the limiter with a crackle and the odd pop, and a launch with real revs barks (anti-lag on turbo cars) with the engine kept up front for the first seconds. Your own engine plays through its own mix with more low mids and a compressor, so it carries on a phone speaker. Car bodies now shake on their mounts: a rock and bob at idle (a lumpy lope on muscle cars and trucks, a tight buzz on race cars), a twist about the car's length as it revs (a rocking fore and aft on front-wheel drive cars) that kicks over on a stab of the throttle and settles back, and a fine tremble near the redline, fading as the car gets going; electric cars stay still, and the cockpit view takes most of it back out. Every car has its own green launch zone, worked out from how hard first gear pulls against the grip of its driven tyres, where its engine makes power, how flat its torque is, a turbo's spool and its drivetrain (298 cars, 27 different zones from 41% to 68% of the redline; a big muscle car launches low, a turbo AWD car high). A perfect launch on a car with far more pull than grip now slips the clutch to match the grip, and electric cars no longer hold launch revs. With vibration on, the phone rumbles softly as you rev, knocks off the limiter and gives a shove at the green. `tools/test_launch.gd` covers 7 cars and the zones, `tools/test_shake.gd` the shake (`Perf.launch_zone`, `car.gd _engine_shake`, `car_audio.gd _line`, `haptics.gd line`).
- **Rain races stay smooth** (build 112): races could drop to about 20 fps and stay there, worst in the rain, until a trip to the app switcher (which pauses the race) brought it back for a while. The cause was frame timing, not the rain itself: the game allowed one physics step more per frame than 30 fps needs, so on a phone near its limit one slow frame made the next frame run that extra step, miss the screen refresh, ask for the extra step again, and stick at 20 fps. Rain adds just enough work on the phone to tip it over more often. Now a frame never runs more physics than 30 fps needs (a slow frame slows the game by a hair for that frame and the next is on time again), and wheel spray only runs for cars within 70 m of the camera, where you can see it. The rain itself looks the same. On a test run set to a phone's speed (3 laps of Old City, 8 cars), frames averaged 46 ms before and 33.8 ms after in the rain, and the same in the dry; race results are unchanged.
- **Second polish pass** (build 105): Home always fits the screen. On a short phone screen, or with the Repair button showing, the column tightens its spacing step by step until the daily challenges card fits above the bottom edge, and a long car name ends with an ellipsis. The showroom lamp no longer peeks through as a white mark beside the stat bars. In photo mode the wheel blur discs are now fitted to each wheel as it is drawn (the rim and tyre are measured from the wheel model itself, so swapped rims, flipped models and front wheels all line up), sit on the wheel's outer face, and fade in smoothly with speed from walking pace to about 90 km/h.
- **Grudges and your nemesis** (build 104): rivals now remember you from race to race. Every named driver keeps a grudge against you that grows when you knock them (more if you hit them from behind), pass them, or beat them to the line, and slowly fades a little after each race. The driver with the biggest grudge becomes your nemesis: they brake later, defend every time you try to pass, dive up the inside and push harder when they're near you. The loading screen shows "Your nemesis is racing" and anyone else who's after you, your nemesis wears a red NEMESIS tag over their car and shows in red in the results, and drivers holding a grudge get a gold edge on their tag. Your nemesis and the next driver after you are put on the grid of career, series, championship, quick and daily races. When someone becomes your nemesis mid-race, the camera cuts to them for about three and a half seconds while your car drives itself (a pause would break the race's flow and the cut keeps the field moving), with their name and why ("You've hit them once and passed them twice") and Dee saying "Watch your back, you have a new rival." Dee also tells you when your nemesis is on the grid, right behind you or just ahead (9 new lines, Kokoro Emma voice). Rivals learn from you too: your fastest clean lap on each layout and class is kept, and drivers with a grudge (and your nemesis most) move their braking points toward yours wherever you're faster, but never past what their own car can grip, so they never get secret extra pace. A cut is shown at most once a race, never in the last 450 m, in the pits or while paused, and rewinding ends it. Not in time trials, practice, drift or drag.
- **Upgrades keep a car in its own class** (build 103): a car's class is the one its stock PI puts it in, and parts never take it out. Each class's PI range is spread over the raw ratings its cars reach, from the bottom of the class to its quickest car with every part fitted (`Perf.RAW_SPAN`, `Perf.rate`, `Perf.rating`; rebuild with `tools/rate_classes.gd`), so a stock car sits low in its range, a fully upgraded one near the top, and the better car stays ahead either way (Halden Spectre D 148 to 238, Strada Sirocco D 297 to 387). Physics are unchanged. `data/cars.json` keeps the raw stock PI as `pi_raw`; rivals, series grids, drag rivals and the daily drag range follow the class ratings, and series rounds now use classes each body type has cars in. `tools/test_career.gd` checks that every fully upgraded car stays in its class, saves load in class and rivals fit parts to keep up.
- **Out-in-out racing lines and no invisible walls** (build 102): every circuit and route has a new racing line. It is built for lap time first (the AI's own speed plan, for a slow road car and a fast aero car), so slow bends get the widest arc the road allows, then each bend is pushed to the outside edge at turn-in, the inside kerb at the apex and the outside edge again on exit wherever that costs no time (`tools/min_curv.py`, needs osqp). Bends that don't run wide, apex, wide went from 345 of 382 to 128 (the rest are chicanes, S bends and fast kinks where going wide is slower), and the AI laps 1 to 5% quicker on 47 of 48 test runs. The drawn line, brake cues, AI and the RACE LINE score all follow it. The invisible wall on the inside of the Old City castle hairpin is gone: on tight hairpins on a slope the kerb and runoff folded over and stood up to 0.6 m proud of the road, out of sight. The kerb and runoff now stop short of the fold (`track_data.gd _fit_inside_walls`), and where two legs run side by side (Corniche, Old City) each barrier stops halfway across the gap. `tools/probe_walls.gd` and `tools/probe_bumps.gd` sweep every layout for anything solid on the road or runoff.
- **Cleaner menus and look behind** (build 101): the side menu is down to Home, Race, Garage, Dealer, Goals and Settings. Race opens a full screen of five mode tiles (Career, Series, Drag, Drift, Quick race), each with a line on what it is and how far you've got; every mode page has a Back button to it. Daily challenges are gold: Home has a Daily Challenges card with a live "Ends in" countdown and the money left to win today, Goals opens on a big countdown and the total up for grabs, each daily shows its prize large, and a gold badge on Goals counts the ones still open. The garage is its own full screen like the dealer: your cars in a strip along the bottom (plus a dealer shortcut), tabs along the top, Back returns where you came from. The rear view mirror is replaced by a look-behind button: hold it (or M, or D-pad down) to look back, or tap for a quick glance; it always comes back on its own and works while you hold the gas. The mirror's second camera, and its frame rate cost, are gone. Smaller tidy-ups: the stats line left Home (still on the profile), the drift and drag intros are shorter, and the garage shows the make above the model so long names fit.
- **Polish pass** (build 100): a full audit of every mode, screen and tool, with these fixes. Lap and race times no longer show "0:60.000" when a time rounds up to the next minute, the lap delta no longer shows "-0.00", and the results gap can't read "+60.000". Class R daily drags no longer freeze for a few seconds while working out the rival's time. Drag rivals in the same tier no longer share a name. Daily events change at the phone's own midnight instead of Arizona's. The career class tabs count only the 8 tier events, so a finished class no longer reads 8/9. The Bay Tunnel Express skyway cables now follow the curved deck instead of crossing the lanes. The drag, goals and OTA tests are brought up to date (quarter mile boss check, 12 songs, build number from APEX_OTA_BUILD).
- **Strongest stat tags** (build 99): each car now shows its strongest stat for its class instead of Circuit/Drag/All-round: Top speed, Acceleration, Traction or Handling, or Balanced when nothing stands out. Each stat is compared with cars of the same PI. Shown in the garage, dealer (with a "Strongest" filter), inspect, race cards and Info.
- **Fairer car tags** (build 98): tags now compare each car's quarter mile with a typical car of the same PI in its class; 0.3 s or more quicker is Drag, 0.3 s or more slower is Circuit. The quickest straight-line cars at the top of a class (like the Valkor Ridge) now read Drag instead of All-round. 58 Drag, 63 Circuit, 177 All-round.
- **Car tags and a refund** (build 97): every car carries a tag for what it is best at, Circuit, Drag or All-round, worked out within its class from its quarter mile time against its PI. The tag shows in the dealer (with a "Best at" filter), the garage, the Info tab and on the cars that fit a race. A one-time refund pays back what the Raiden Aero GT-R's upgrades cost, with the parts left on.
- **Drag pace and polish, part 3** (build 96): PI rates a car round a lap, where grip, brakes and aero count, so a grippy car near the top of its class could rate higher than a drag rival and still lose by half a second. Drag rivals are now picked by their time down the strip, every drag card shows both cars' times on paper next to PI, and the garage shows what each upgrade does to the quarter mile and the car's quarter mile time on the Info tab. Barriers, fences, pavements and kerbs more than 1.2 km away stop drawing, so route starts make 15 to 31% fewer draw calls.
- **Polish, part 2** (build 95): distant ground on every track and route now uses simpler versions of itself, only where the difference is under a pixel on screen, so the start of a route draws 11 to 24% fewer triangles (circuits 8 to 18%) for a steadier 30 fps. The Wheels tab in the garage no longer makes the panel jump wider than the other tabs.
- **Polish, part 1** (build 94): route cards in Quick race no longer run past their edge. On a route, the race screen shows your class record for that route and its conditions where the empty best lap used to be. Results on a route drop the repeated best time, show gaps over a minute as minutes and seconds, and trim long car names neatly instead of cutting them off mid-word.
- **Grand Tour** (build 93): the point to point finale. Once you've raced all six routes (in any mode, Quick race included), a gold card at the top of Career opens a six round championship over every route back to back: Cape Light Run, Citadel Descent reversed, Bay Tunnel Express in the wet at night, Ridgeline Lakes reversed in fog, Dune Coast Dash at dusk and Strip to Summit at night to finish. The field takes your car's class when you start it and stays in that class, and the title pays four times that class's base purse. Until then the card shows which routes are still to race. Some days the Daily Sprint is a route run instead of two laps, Dee has new calls for the first and last rounds, and two new goals: race all six routes, and win the Grand Tour.
- **Blocky cars retired** (build 92): the 17 extra-blocky, low-detail cars that didn't match the rest of the fleet (about 300 to 500 triangles each, against roughly 1,000 and up for every other car) are out of the game: Brigham Ranger, Brigham Maverick Sport, Norrland Mirage S, Strada Pioneer LX, Halden Comet LX, Rodworks Bandit Sport, Ridgeline Lancer, Moreau Ronin, Strada Aero GTi, Ashby Dune GT, Ashby Inferno LX, Stallion Corvus 6.4, Stallion Akira GT500, Aurelia Strata GT, Aurelia Monarch, Strada Ridge TCR and Moreau Falco S1600. 298 cars remain. If you owned one, its price and its upgrades are paid back the next time the game starts, and so is any rim from one of them you'd bought; the rim shop drops their 9 rims (296 left).
- **Sponsors** (build 91): Jesse's made-up sponsors are up on every circuit, route and the drag strip. Runs of strip banners (Hyperion Racing Fuels, Aerox, CrunchForce, Kinetic, Zenith, Neo-Volt, Titan, Vortex, Redline) hang on the catch fence, most of them on the run into a corner, and big billboards (Papa-Bot 5000, Auto-Knot, Cog-Netic, Cranked!) stand on posts behind the fence at the end of the straights, turned toward the cars coming at them. They glow after dark.
- **Dune Coast Dash** (build 90): the sixth point to point race, Dune Coast Dash (6.0 km at dusk: down a palm lined seafront boulevard with the sea on your left, through the marina chicane past moored yachts, across a 1.2 km causeway bridge over the lagoon, through the sharp Dune Gate turn, then a winding road up and over the sand dunes to 23 m, and a long fast drop to a sandstone beach fort at the finish). Wide 12.5 m road. Two checkpoints. In Quick race under Point to point, as a hot run and as a class A career event. Also fixed: on the reversed point to point routes the towns were built at the wrong end of the route; they now stand in the same place whichever way you drive.
- **Rims kept** (build 89): rims bought in build 88 were dropped the next time the game started, because loading a save only kept the fields it knew about. Loading now keeps the rims bought for each car and the one fitted (a test in tools/test_save.gd covers it).
- **Ridgeline Lakes and rims** (build 88): the fifth point to point race, Ridgeline Lakes (5.0 km on a bright day: out of a lake village of terraced cottages, along the lake shore past sailing boats, over the narrow stone Mill Bridge, across four crests where the car goes light, up five switchbacks through a pine wood with a tight hairpin in the middle, then a fast run along the open ridge to the lodge, 58 m above the start). Narrow 10 m road. Two checkpoints. In Quick race under Point to point, as a hot run and as a class D career event. Also new: a Wheels tab in the garage with every distinct rim in the game (305, one from each car's own wheels), sorted cheapest first with a rarity filter. Tap a rim to see it on your car; buying it fits it, sized to your car's own wheels so handling doesn't change, and rims you've bought for a car swap back and forth for free.
- **Bay Tunnel Express** (build 87): the fourth point to point race, Bay Tunnel Express (5.6 km at night in Marina Bay: out of the lit financial district, down into an underwater tunnel 18 m below the bay, up onto a long skyway bridge 22 m over the water between two cable towers, then through a container port of stacked boxes and gantry cranes to a fast quay finish beside moored container ships). Two checkpoints. In Quick race under Point to point (normal and reversed, all variants), as a hot run, and as a class S career event that doesn't count toward finishing the class.
- **Strip to Summit** (build 86): the third point to point race, Strip to Summit (6.1 km at night in Vegas Ridge: a long neon strip lined with lit billboards, a run of tight downtown blocks, a sweeping flyover 18 m up over the convention district, then out on the dark desert highway past red rock mesas and up a three hairpin switchback to the lookout at the top, 38 m above the start). Two checkpoints. In Quick race under Point to point (normal and reversed, all variants), as a hot run, and as a class R career event that doesn't count toward finishing the class.
- **Tunnel, underglow, video and mirror fixes** (build 85): Cape Light Run's tunnel is now under a rocky hill with a dressed stone arch at each mouth; the big dome that sat across the road outside the tunnel is gone, and so is the grey slab the camera saw just inside it (the hill was drawing inside the tunnel). Neon underglow no longer lights the tyres and wheels. Video export on Android now hands each frame to the encoder through a small file that the phone reads straight into the encoder's buffer (the phone's direct copy delivered 0 bytes). The rear view mirror button sits just left of the speedometer.
- **Citadel Descent** (build 84): the second point to point race, Citadel Descent (4.6 km at dusk in Castel Alto, from the castle gate on the hill down past the ramparts, through a tight hairpin under the clock tower, the market lanes under striped awnings, a house bridge and the lower town gate, then out along the boulevard to the harbour). It drops about 64 m from start to finish, with two checkpoints. In Quick race under Point to point (normal and reversed, all variants), as a hot run, and as a class C career event that doesn't count toward finishing the class.
- **Point to point, controller, mirror and fixes** (build 83): the first point to point race, Cape Light Run (5.2 km, harbour to lighthouse along the sea cliffs, with a rock tunnel and two checkpoints), in Quick race under its own heading (normal and reversed, all variants), as a hot run alone, and as a class B career event that doesn't count toward finishing the class. The minimap shows the route so far and the HUD counts down the distance to go. Nitrous: two uses a race, the bottle refills by itself over 45 s after each use (circuits too); drag runs get one. Neon underglow is now light thrown on the road (a soft pool, no more quad clipping through the ground). Paint covers every panel on white, beige and two tone cars (59 cars had panels the paint missed). Controller support: a connected pad hides the on screen controls until it's disconnected; D-pad up nitrous, D-pad down rear view mirror. Rear view mirror button in the top bar (M on a keyboard): a small mirror at the top of the screen, drawn 10 times a second only while it's on. Name tags are smaller and more see through, and show in drag races. The results screen keeps its buttons on screen: a long winnings list scrolls in a window of six lines, and the panel shrinks to fit a short screen. Dee's knock lines rewritten and her win, podium and finish lines given more spark, all voiced. Video export: an empty frame from the screen copy is caught, redrawn from the last good one, and after three in a row the exporter copies the screen picture itself; the finished message says how many frames were redrawn.
- **Nitrous, neon and launch feel** (build 82): N2O button (also N, Shift or a stick click): a bottle at the green and a fresh one each lap gives 3.5 s of a little more power and push, worth about 0.3 s on a drag run; rivals open theirs on straights, the drag rival after it hooks up. Not in hot laps, practice or drift events. Flames out of the back in a colour you pick, and neon underglow in nine colours, both free on the Paint page and shown in the showroom. A perfect start keeps the revs where you held them and pulls the car away instead of dropping to idle. Rain: braking points come earlier and the tail slides in corners, but straights stay planted, with a little more spray haze. The style points box is smaller, closer to the car, with thinner, fainter lines. The rev needle no longer stutters while traction control works the wheelspin (drag runs most of all).
- **Garage and radio polish** (build 81): the garage keeps one width on every tab (Tuning and Stickers used to widen over the car): presets fit on one row, saved tunes are one row each, and long notes wrap. Test drive shows only on Upgrades and Tuning. The dealer no longer shows a stray red bar from the hidden side menu. Dee's radio voice is 2 dB louder and the engines and tyres dip 4 dB while she talks (the music already dipped), so she carries over the field on a phone speaker.
- **Steadier 30 fps** (build 80): the rival drivers cost about a third of what they did each frame (they find the cars around them from the track position each car already keeps), the car physics allocate nothing per step, and rewind keeps 10 snapshots a second instead of 20. Things that used to stutter the first time they appeared are now prepared under the loading screen: the win confetti, the race messages and HUD readouts, Dee's radio card (now built once and reused) and every start, race, crash and gear sound. Dents and scrapes from a pile-up are spread over frames (one a frame across the field, yours at once), and dynamic resolution waits longer before sharpening again after a step up had to be undone, so the picture stops going sharp and soft.
- **Style points pay** (build 79): style points now pay credits on the results, as a "Style points" line, scaled to the event prize (30,000 points kept pay one prize, up to 30% of it). Cutting a corner (-400), touching another car (-120 and more the harder) and knocking your own car into a wall (-150 and more) take points off; each shows as a red tag under the counter with what caused it, and the results show points earned, lost (with the count of each) and kept.
- **Replay videos** (build 78): the replay bar has a Video button that makes a video of the next 30 seconds from where the replay is, in whichever camera you picked (TV, chase, orbit or a free camera you placed), and saves it to the gallery under Movies, Apex GT. Videos are 1280x720 at an even 30 fps with no sound; each frame is drawn at its exact time however slow the phone is, so making one takes longer than 30 seconds. A tap stops it.
- **Always 30** (build 77): frame rate is no longer a setting. The game always runs at a locked, evenly paced 30, and any old saved 60 is dropped from the save so it can't come back.
- **Free camera, real replays** (build 76): photo mode is now a free camera that stays wherever you put it: the pad moves it, Up and Down raise and lower it, dragging turns it and two fingers zoom (Find car brings your car back into view). Replays get the same camera as a fourth view, Free, and replay photo mode uses it. The focus blur no longer paints over tyre smoke, sparks, light trails and headlight beams, which is why they went missing or looked cut off in photos. Replays now record tyre smoke and barrier sparks and play them back as they happened, at the replay's speed, and the brake light trails stay on the lamps in every replay camera.
- **Steady 30 fps** (build 75): the game now runs at an evenly paced 30 frames a second by default. Every frame gets the same 33 ms and the same four physics steps, so motion stays smooth instead of now and then doubling up. With twice the time per frame the 3D aims sharper: Low draws up to 900 lines, Medium up to 1080 (full size on a 1080p screen) and High up to 1440, and the frame watch only lowers that if the phone falls behind. Settings > Frame rate offers 30 steady or 60. Saves move to 30 once; a later pick of 60 sticks. The frame rate readout now also shows the pacing spread and the 3D height in lines.
- **Score counter** (build 74): in races, drifting, overtaking and riding the racing line earn style points. While you score, a thin line runs from your car to a small box that counts up and fills toward the next multiplier step; mixing skills and overtakes raise the multiplier. The chain banks (green) after a couple of seconds with nothing scored, and is lost (red) on a real hit, a long trip off the road, a reset or a rewind. The results show your style points and best chain. They are for show and don't pay credits. Also removes the build 73 FSR upscale, which only works in the Forward+ renderer; the game runs the Mobile one.
- **Sharper road** (build 73): the road keeps its texture into the distance instead of blurring out past the first few metres. The asphalt now has grit, aggregate and tyre-polished streaks that are drawn with anisotropic filtering, so they hold their detail at a low angle without shimmering. 
- **Pause and results polish** (build 72): the race HUD (controls, gauges, map) steps aside while the pause menu or the results are up. The pause menu sits on its own panel and shows the circuit, conditions, your position, lap and best lap; in a test drive the tuning presets get a matching panel. On the results, each car's name is in its rarity's colour, and a driver who never finished a lap shows "No full lap" instead of a blank time.
- **Helicopter rotors and night searchlight** (build 71): the TV helicopter's main and tail rotors now spin cleanly about their hubs. Both rotor parts in the model were tipped 25 degrees, so they used to swing round like a wobbly plate; they're levelled now. At night the helicopter carries a searchlight under its nose that sweeps the road around it and holds on your car for a few seconds when you're close, with a soft beam you can see in the air. It's one light with no shadow, so it costs little on High.
- **Car rarities** (build 70): every car is now Common, Uncommon, Rare, Epic or Legendary (grey, green, blue, purple, gold). Rarity is how special a car is among the cars of its own class, so it never repeats the class letter: within each class the cars are ranked by dealer price, and the top 6% are Legendary, the next 12% Epic, 20% Rare, 27% Uncommon and the rest Common, so every class from D to R has all five (19 Legendary, 39 Epic, 60 Rare, 86 Uncommon, 111 Common). Every car card takes its rarity's colour, with a tinted card, border and glow: the dealer strip, the garage strip, the fitting-car cards on events, the Series pictures and the first-car choice. The dealer, garage, Info tab and Inspect show the rarity by name, and the dealer can sort Rarest first and filter by rarity. Set by tools/rarity.py into data/cars.json.
- **Photo mode from the pause menu** (build 69): Photo mode is now a button in the pause menu during any race. The race stays frozen at the moment you paused, the HUD goes away, and you drag to move round the car, pinch to zoom, and use < and > to point the camera at any car on track. Focus blur (Off, Soft, Strong), wheel spin blur and the Apex GT stamp work as in the replay photo mode, Save photo puts it in Pictures, Apex GT, a tap hides the controls for a clean frame, and Back returns to the pause menu. On a controller: B back, X save, Y focus blur, bumpers switch car, right stick orbits.
- **EDM and hip hop soundtrack** (build 68): the soundtrack is now EDM and hip hop only, with 12 original tracks instead of 6. New: Apex Drop (big room house), Overtake (drum and bass), Golden Hour (future bass), Redline (dubstep), Sunset Cruise (west coast g-funk) and Pit Lane (hard trap). Harbour Lights was the one synthwave track, so it's been remade as progressive house under the same name. Night Shift (trap), Riviera Rush (house), Boulevard (boom bap), Neon Drift (drift phonk) and Corniche (UK drill) stay. All 12 show in Settings > Songs to switch on or off, and Next song in the pause menu still skips.
- **Polish: menus and showroom** (build 67): Home's daily card counts all four daily challenges (it said 4 of 3), menu panels are a touch more solid so the spotlight stands no longer show through them, the showroom fixtures are turned so none sits right in front of the car, the Settings switches line up with their labels, and the credits name the Kokoro voices.
- **Cars facing the right way** (build 66): 10 of the 315 car models were built back to front, so they looked like they were driving in reverse (your Raiden Aero GT-R among them). Each one is now turned round in the model itself, with its wheels, head and tail lights, hood and bumper cameras and length measurements following, so it faces forward in races, drift, drag, the garage, the dealer and replays. The cars: Raiden Aero GT-R, Hoshi Outlaw GT-R, Brigham Sabre R/T, Lindqvist Zephyr Sport, Valkor Ridge GT, Toro Nero Furia V10, Raiden Equinox GT3 R, Valkor Mirage GT3, Toro Nero Canyon GT3 and Valkor Nebula GT3 Evo.
- **Track life** (build 65): a TV helicopter (the civil one from your aircraft pack) flies over the road ahead of you, keeping pace, banking through the turns and swapping sides now and then, with its rotor sound overhead and a blinking red beacon. On night variants fireworks go off over the city every so often, their bang arriving a moment after the flash depending on how far away they are, and a volley goes up over the line when you finish. No marshals, as you asked.
- **Sound around you** (build 64): rivals close to you are louder, so a car alongside fills the speakers, and every rival's engine and tyres bend in pitch as it closes on you or drops back, so a pass sounds like one. Up to two more rivals that are sliding or locking up within earshot are heard too, not just the nearest three (four on High), so you hear the squeal of a lockup ahead. The crowd you drive past is a quiet murmur most laps, swells into a roar on the last lap where the sidewalks are packed, and erupts at the flag.
- **The crowd reacts** (build 63): when you pass someone or have a big moment near the sidewalk, the spectators close by jump into a cheer, a few phone camera flashes go off among them and you hear the cheer from where they stand. Around the start/finish line some spectators wave flags (some chequered), lazily during the race, harder on the last lap and wildly when you take the flag. The cheers were made for the game from dozens of synthetic voices layered over claps and a crowd roar. It's all drawn in a few batches, so it costs very little frame rate.
- **Dee on the radio** (build 62): Dee, your crew chief from the career story, now talks to you during races in a British voice. She calls the start, places gained and lost, a car closing on you or one you're closing on (with a word for M. Varga when that car is Varga), a rival locking up ahead, knocks, half distance, the last lap, a best lap, worn tyres and your finish. Her line shows on a small radio card at the left, the music dips under her voice, and she keeps quiet for a while after each call so she never chatters. The 29 lines were recorded ahead of time (Kokoro text-to-speech, Emma voice, with a radio filter), so nothing runs on the phone. Settings > Dee on the radio turns her off. She doesn't talk in time trials, practice, drift or drag.
- **Rivals with personality** (build 61): every rival has three traits that only change how they drive. Late brakers go deeper into braking zones when they're racing someone, which sometimes wins the place and sometimes locks the wheels (smoke and skid marks) and runs them wide. Stubborn ones defend harder: they cover more of the inside, leave less room and give way later. Temper sets how long a knock stays with them. Drivers next to each other on the grid are each other's nemesis and race each other harder, anyone who hits them becomes a grudge for about a minute, and a driver closing on someone it wants to beat pushes a little harder on clear road. Each driver's pace also wanders a little over a race. M. Varga brakes late, defends hard and is after you. Across six test races rivals swapped places about six times as often as before, with 65 late dives and 13 lockups, and no spins or cars put back on the road.
- **Photo mode blur** (build 60): in a replay's photo mode, moving cars' wheels get a see-through spin blur that grows with speed, and a Focus blur button (Soft, the default, Strong or Off) keeps the car you're watching sharp and softens everything around it, more the further from the car. The blur is done on screen around the car's outline, because the phone renderer's depth buffer and built-in depth of field weren't reliable. Both only run while photo mode is open.
- **Cornering grip** (build 59): while a car is gripping (not sliding, drifting or on the handbrake) its tyres hold more sideways, the rear a little more than the front, fading out as a slide starts. Across all 315 cars a held bend now uses about 95 to 97% of the car's grip instead of about 89%, and cars that spun when you lifted mid-bend mostly stay straight (32 cars down to 6). Drifts, handbrake turns and the Drift preset behave as before; tall, narrow cars get less of it so they don't tip. Full steering asks for the matching angle, and your front wheels follow the input a little quicker. The racing line's speeds and yellow and red braking cues now leave a little margin under what your car can hold, instead of asking for the very limit. Tools: tools/corner_audit.gd, tools/calib_balance.gd.
- **Photo saves on Android** (build 58): Save photo in replay photo mode hands the picture to the phone's media store, so it lands in the gallery under Pictures, Apex GT, instead of writing straight to a folder Android keeps games out of. Every saved photo carries the Apex GT logo in the bottom-right corner.
- **Rivals recover on their own** (build 57): a rival knocked round handles it like a driver: while still rolling backwards it swings its nose round; from a stop it does a three-point turn using the road's width, stops before changing direction, waits for cars coming up behind and never backs into a car. The quick reset from build 56 is gone; a car is only put back on the road if it is flipped or still facing the wrong way after 20 seconds, and a car nose-in to a wall gets three tries at backing out first.
- **Drag launch tap** (build 57): a tap left over from revving for the launch no longer counts as an early shift in the first moment after the green (a press with the needle in the shift band still shifts).
- **Smoother load-in** (build 57): under the loading screen the game draws a few frames with every effect showing and the camera looking round the circuit, so the phone builds its shaders before the race appears.
- **Rivals turn round after a spin** (build 56): a rival knocked round now swings its nose back toward the race in a couple of seconds (or goes back on the road after three) instead of rolling backwards down the track.
- **Your cars as picture cards** (build 55): wherever an event suggests one of your cars that fits (career events and championships, Series rounds, drift and drag runs), each shows as a picture card with its name, class and PI; tap to switch. Tall dialogs now move up to stay on screen.
- **Tilt calibration** (build 54): Settings, Calibrate tilt (shown with Tilt steering, also in the pause menu): set straight, turn to where you want full lock, then try it on a live wheel and bar. Sets Tilt sensitivity and, if the phone reports the other way round, Invert tilt.
- **Save photo** (build 53): photo mode in the replay has a Save photo button (gamepad A) that saves the shot, without the button or hint, to Pictures/Apex GT so the phone gallery finds it. If the phone refuses, it says so.
- **Championship title moment** (build 52): the last round of a championship opens a season card before the results: a trophy in gold, silver or bronze, CHAMPION / RUNNER-UP / THIRD OVERALL, points, wins and the margin, your finish in every round, the season bonus and your title count, with gold confetti for a title.
- **High quality, lighter** (build 51): High uses a 2048 shadow map (was 4096) with a tighter near cascade, so shadows stay as sharp; full-detail spectators to 26 m and slightly wider spacing. When the frame rate falls short, the 3D size drops only to 85% before spectators, prop shadows and shadow reach are trimmed, then the size goes on down.
- **The rival on track** (build 50): from the amateur class up, the story's rival M. Varga races in every career field as its quickest, most aggressive driver, and results say whether you finished ahead.
- **Progress and feel** (build 49): Career class tabs show events done (e.g. D 3/8); Garage, Info and the dealer describe how each car drives (planted, balanced, tail-happy, nose heavy, big downforce).
- **Career story** (build 48): one short chapter per career class on the Career page (Dee's harbour garage, the rival M. Varga, the climb from club nights to the legends), with its closing line on the tier complete banner.
- **Favourite songs** (build 47): Settings, Songs switches each of the six songs on or off; the soundtrack only plays the ones left on.
- **Saved tunes** (build 46): three tune slots per car in Garage, Tuning (Save and Load), also in the test drive pause menu to compare two tunes back to back.
- **AI level per event** (build 45): each career, Series and quick race event remembers its own AI level (Easy to Pro), picked on the event card; pay follows it. A championship keeps the level it started on.
- **Polish 4: next song** (build 44): the pause menu shows the song playing and a Next song button.
- **Polish 3: daily drift and drag** (build 43): a fourth daily challenge that takes turns, a Daily Drift run (silver or
  better) one day and a Daily Drag race the next, from the campaign tier matching your car's class; it leaves the
  campaign medals, wins and ghosts alone.
- **Polish 2: race and results** (build 42): with manual gears an amber band near the red on the dial shows when to change
  up, and the gear badge flashes while the needle is in it; finishing the last career event of a class puts
  "Club tier complete" (and what opens next) on the results card.
- **Polish 1: menus and goals** (build 41): a game map in docs/GAME_MAP.md; nine new goals for drift medals, drag wins
  and finished Series (counted from what is already done, paid on the Goals page); the Goals page is headed Goals;
  the header shows XP to the next level; the side menu lights nothing on the profile page; brighter Home stats.
- **Speed Demon badge** (build 40): the Speed Demon word badge is back in the emblem picker (Jesse), 83 emblems in all.
- **Winnings tally and driver profile** (build 39): the results card counts each line of pay
  (prize, clean race, fastest lap, places gained, bonuses, level and goal cash) into a total, then
  pours the total into your credits. A driver profile (tap your emblem at the top of the menu) sets
  your name and emblem: 36 picture emblems and 46 word badges (47 from build 40) cut from Jesse's sheets, with
  look-alikes and repeated words left out. Emblems show in race results, standings, drag results
  and on name tags over nearby rivals during a race. Drag runs no longer log a negative distance.
- **Win show and one speedometer** (build 38): finishing first (a circuit win or a drag win) fires
  three confetti cannons on each side of the road just past the line, in pairs one after another,
  each followed by a burst in the sky, with a big YOU WIN! banner before the results. The speed
  readout is one needle dial at the bottom centre for the whole race: before the start it shows
  the launch zone, then speed and gear.
- **Weightier drifts** (build 37): the drift assist comes in over a moment and turns the car
  with a capped yaw torque, so the tail swings round with momentum instead of snapping. Braking,
  lifting off or flicking the wheel just before the entry loads the nose and makes it come round
  quicker. The assist only catches an over-rotating tail as far as the player counter-steers or
  lifts, full lock with full throttle asks for more angle than the car holds, and past about 54
  degrees without opposite lock it lets go and the car spins. A held drift no longer gains speed.
  `tools/test_drift_feel.gd` checks a handbrake yank overdoes it while a controlled entry holds;
  drift event targets were recalibrated a little lower (`tools/calib_drift.gd`).
- **Black showroom and drag cuts** (build 36): the showroom is a pitch black stage with six
  small floor lights round the car, each a spot aimed in at it with a soft spill on the floor
  (the floor is on its own layer so the grazing spots skip it; `menu.gd _fixtures`). In drag runs
  the one big button is Throttle before the green and Shift after it, swiping no longer moves the
  camera, and the camera cuts from the launch view to a low rear, a low front wheel and a high
  side shot in a new order each run (`drag_mode.gd _direct`, `camera_rig.gd _shot`;
  `APEX_DRAGSHOT=<name>` holds one shot for testing).
- **Series pictures and a clearer menu** (build 35): each Series card shows a typical car of its
  type and, when one of yours fits the next round, your car beside it. A round now names your car
  of that type whose upgrades took it out of the class, and opens it in the Garage
  (`game.gd series_cars_near`, `body_example`); the dealer shows an owned car's PI as built. The
  nav rail is larger, and the menu pads itself clear of a camera cutout using the display's safe
  area (`menu.gd _apply_safe_area`; `APEX_SAFE_TEST=<px>` fakes one on desktop).
- **Series, a full-screen dealer and Inspect** (build 24): every car has a body type (hatchback,
  sedan, SUV, pickup truck, coupe, muscle, GT, supercar, exotic, touring car, prototype). Eleven
  series of six rounds each, one per type; each round takes a car of that type within one class,
  stepping up through the classes the type covers, against rivals of the same type upgraded into
  that class. A podium opens the next round, and a podium in all six pays a one-time bonus. The
  dealer takes the whole screen with the car in the middle, filters by type and class, sorts by
  price, PI or name, and the cars sit on a strip along the bottom that swipes sideways. Inspect
  (Home, Garage, Dealer) hides the menus: drag to turn round the car, pinch, the wheel or the
  triggers to zoom.
- **Steadier frame rate** (build 23): High draws two shadow cascades instead of four, 2x MSAA,
  fewer and nearer spectators in bigger draw groups, and lighter rain. The 3D is drawn at no more
  than 720 / 900 / 1080 rows for Low / Medium / High, whatever the phone's screen. Rivals' driving
  logic runs at 60 Hz (half of them each physics step); physics catch-up per frame is capped to
  what the frame rate needs. The frame watch (`race.gd _dyn_res`) checks every 2 s: short of the
  target and the graphics chip is the slow part, it shrinks the 3D (to 50%); the processor is
  the slow part (or the 3D is already smallest), it steps the track's detail down
  (`track_builder.set_detail`: spectators nearer, shorter shadows, then no glow), and back up
  after 6 calm seconds. The FPS readout shows FPS, CPU ms, GPU ms, 3D size and any detail step.
- **Tyre smoke** (build 16): a few toon puffs across the rear axle in four lumpy cloud shapes
  (a 2x2 sheet), shaded underneath, swelling and drifting back, more of them the harder the slide,
  faded right next to the camera and only for cars within 70 m.
- **Handbrake** (build 16): an on-screen button above the brake, Space on a keyboard, A on a
  controller. It locks the rear wheels; the slide aids stand back while it is held.
- **Drift assist** (build 19, player's car only, `car.gd` `_drift_update()`): a handbrake turn,
  or a power slide past 15 degrees (9 with the Drift preset) with the stability aid off, switches
  it on until the car runs straight again. The slide angle then follows the controls (more
  throttle or lock into the bend swings the tail out further, up to about 45 degrees; lifting or
  opposite lock brings it back), a push along the travel keeps most of the speed, a pull toward
  the inside carries the car round the bend, and opposite lock straightens it with no snap the
  other way. Traction control lets the wheels spin while it is on.
- **Rev-up start** (build 19): while the start lights count down, the throttle revs the engine
  (brakes held) and a gauge under the lights shows the needle and a green band (`launch_zone()`,
  55 to 73% of the redline, 60 to 78% on race cars). At the green, revs in the band give a strong
  getaway, near it a good one, too few bog the engine and too many spin the wheels. The AI start
  as before.
- **Hood and bumper cameras** (build 19): placed per car from its body by `tools/bake_cams.gd`
  into `data/cams.json` (hood: just above the bonnet at the foot of the windscreen; bumper: just
  ahead of the nose), so neither sits inside the bodywork.
- **Button layout** (build 16, `layout_editor.gd`): Settings > Button layout > Edit. Drag each
  on-screen button, set its size, Reset to the standard layout. Saved as
  `settings.touch_layout` (centre as a share of the screen, size factor).
- **Spectators** (build 17, `crowd.gd`): people line the sidewalks behind the barriers on every
  circuit, in groups, thicker on the start straight and round the sharpest bends, idling, clapping
  or cheering, each on one of 12 colour sheets. 24 low-poly characters baked by
  `tools/bake_crowd.gd` into `assets/crowd/<name>.res` (about 1,400 triangles) and `<name>_far.res`
  (about 350, flat faces), the three moves into one texture of bone matrices
  (`data/fx/crowd_bones.bin`, 15 frames a second) that the vertex shader plays, and the sheets
  into `assets/crowd/palettes.png`. Drawn by MultiMesh per character type per 40 m of sidewalk,
  no shadows; the full model up close, the light one further out, none past the view distance.
  Quality sets how many (about 1,000 a lap on Low, 1,900 Medium, 2,900 High) and how far they show
  (80 / 115 / 150 m).
- **Damage and repairs** (build 18): how hard a hit counts depends on the speed lost in it and
  its angle (`car.gd` `severity()`). Bumps under about 9 km/h of speed change do nothing, scrapes
  and taps do a little, and only hard hits on the nose or tail and fast wrecks do a lot. Front
  hits hurt the engine and aero, rear hits the aero, hard hits the suspension. Barrier scrapes and
  hits leave scraped paint on that side of the car (`car_decals.gd` `scuffs()`, one decal per
  side from `assets/fx/scuff.png`, stronger as it builds up), shown until the car is repaired;
  solid hits also dent the body. A repair costs at most 12% of the car's price, and light
  damage far less.
- **Music** (build 20, 12 tracks since build 68, `scripts/music.gd`, `assets/music/*.ogg`): original
  EDM and hip hop made for the game, about two minutes each: Night Shift (trap, 140 BPM), Riviera
  Rush (Euro house, 126), Boulevard (boom bap, 92), Neon Drift (drift phonk, 130), Corniche (UK
  drill, 142), Harbour Lights (progressive house, 124), Apex Drop (big room, 128), Overtake (drum
  and bass, 174), Golden Hour (future bass, 150), Redline (dubstep, 140), Sunset Cruise (g-funk,
  94) and Pit Lane (hard trap, 150). They are shuffled and crossfaded, a new one starts with each
  race and in the menus, a card under the minimap names it, and pausing turns it down. Settings
  has a Music volume slider (0 turns it off). `Game` creates the `Music` node so it can change
  over the air. `APEX_NOMUSIC=1` keeps tests silent.
  **License:** every note, beat and sound is written and synthesised by `tools/music/tracks.py`
  and `tools/music/synth.py` (numpy/scipy, rendered with ffmpeg's Vorbis encoder); no samples,
  loops or outside recordings are used, so the tracks belong to this project like its code.
  Rebuild them with `python3 tools/music/tracks.py [name ...]`.
- **Tyres and pit stops**: Endurance events (and races of 5+ laps) wear tyres (up to 18% grip
  lost); a pit stop at the line (pit lane limit, ~4 s stop, cars pass through each other) fits
  new ones. AI pick their own stop lap.
- **Controllers**: stick and triggers drive; menus navigate with focus rings, B goes back.
  Touch controls have size, opacity and left-handed options. Settings are also in the in-race
  pause menu (`settings_panel.gd`, shared with the main menu); changes apply on going back, apart
  from AI level and damage, which stay as the race started.
- **Lamps** (`car_lights.gd`, `data/lights/<id>.bin` from `tools/gen_lights.gd`): every car has
  headlights (brighter at night), tail lights that flare under braking, and reversing lights where
  the model has them. Lamp faces come from the car's lights material, else from lamp-coloured
  faces at the ends of its atlas, else a fitted pair on the nose or tail. The headlight beams on
  the road start at the head lamps (build 18; they used to float about half a metre above them). `tools/lamp_shot.gd`
  renders them at night for a visual check.
- **Steering**: the front wheels show the steering input (Ackermann, less lock at speed), not
  only the angle the physics settles on, so they turn visibly on every car.
- **Saves** (`game.gd`): written to `save.tmp.json`, read back, then swapped in with the previous
  save kept as `save.bak.json`; loading falls back to the temp copy, then the backup, and keeps
  an unreadable file as `save.damaged.json`. Every field is type- and range-checked on load.
  Saved on every purchase/result and whenever the app goes to the background. Settings can copy
  the whole save as a backup code (gzip + base64 + checksum) and restore it; Android auto backup
  is on in the export.

## Layout
- `scenes/` boot, menu, race. `boot.gd` loads an OTA pack, then creates the Game/Sfx/Ota nodes (Game adds Music).
- `scripts/` game code. `data/cars.json` (rated roster), `data/tracks/*.json` (circuits).
- `assets/` cars (glTF, wheels named Wheel_FL/FR/RL/RR, car faces -Z), thumbs, props, sfx, fonts.
- `tools/` pipeline: `gen_tracks.py`, `gen_cars.py`, `rate_cars.gd`, `thumbs.gd`, physics tests.
  `gen_tracks.py` pushes apart road sections closer than two road widths plus verges (Monaco,
  Baku and Jeddah needed it in build 10; lap records on those layouts were reset once, see
  `LAYOUTS` in `game.gd`). `audit_tracks.gd` + `audit_tracks.py` build every layout and probe
  the road surface for any wall, prop or scenery over it:
  `godot --headless --path . -s tools/audit_tracks.gd && python3 tools/audit_tracks.py`
  (exits 1 if anything is on the road; `TRACKS=riviera,...` limits it).
  `python3 tools/audit_tracks.py --fence` checks that no tree, bush or plant reaches inside the
  barriers and catch fence at any height (build 21: crowns used to lean over the fence; run the
  dump with `AUDIT_TIME=day` so the daytime bushes are included).
  `wheel_axes.py <repo>` fits each wheel mesh's true axle and hub (the pack poses many front
  wheels pre-steered) into `cars.json` `axles`; rerun it after `gen_cars.py`.
  `wheel_anim.gd` renders side-on frames of a spinning wheel (`CAR=<id>`).

## Build (headless Linux)
1. Godot 4.4.1 + export templates.
2. Editor settings need an Android SDK path; a stub with `platform-tools/adb` and
   `build-tools/35.0.0/apksigner` is enough because the export is unsigned.
3. `godot --headless --path . --import` then
   `godot --headless --path . --export-release Android build/ATRMotorsport-unsigned.apk`
4. Sign the APK (uber-apk-signer). The signing key is not stored in this repo.

## Over-the-air updates
The app reads `https://raw.githubusercontent.com/jessenorthup24-cloud/racing-sim-updates/main/manifest.json`
on launch: `{"build": N, "pck": "<raw url of packs/build-N.pck>", "notes": "...", "min_apk": A}`.
Updates are patch packs holding only the files changed since the installed APK (build A):
1. Check out the source commit of APK build A (listed in the updates repo README) and export
   the base: `godot --headless --path . --export-pack Android base.pck`
2. On the new code, bump `data/build.json` to N, then
   `godot --headless --path . --export-patch Android build-N.pck --patches base.pck`
3. Commit `packs/build-N.pck` and the new `manifest.json` to racing-sim-updates (plain git push;
   no GitHub release needed).
The app downloads the pack in the background and applies it on the next launch. `boot.gd`,
engine, permission or plugin changes need a new APK (new build A). Set `APEX_OTA_TEST=<manifest
url>` to run the check from an editor or headless build.

## Testing
`APEX_SCENE=res://scenes/race.tscn APEX_TEST=1 APEX_TRACK=riviera APEX_LAPS=2 APEX_FIELD=7 godot --headless --path . --fixed-fps 60`
runs an AI-only race and prints the classification. Add `APEX_WEATHER=wet` (or `fog`),
`APEX_TIME=day|dusk|night`, `APEX_MODE=tt`,
or `APEX_RESULTS=1` (with a display) to render the real results screen to /tmp/results.png.
`tools/test_career.gd` checks every event type's payout and bookkeeping, `tools/test_champ.gd` checks championship scoring and tie-breaks, `tools/ui_crawl.gd` presses
every control on every menu page, `tools/test_champ_ui.gd` (with `APEX_UI_TEST=1`) retires from a
real championship round, and `APEX_UI_TEST=1` in a test race drives the in-race controls.
`tools/test_scroll.gd` swipes the dealer strip sideways and the quick race and career lists up, and checks the dealer filters and Inspect. `tools/test_series.gd` checks the series rules. `tools/test_drift_mode.gd` checks the drift events, tiers, pay, scoring and ghost; `APEX_DRIFT=<event id>` (with `APEX_TEST=1`) runs a drift event, and `APEX_DRIFTBOT=1` has a simple test driver slide through the bends. `APEX_MENU_SHOTS=dealer,car:<id>`
captures the showroom swap part way through. `python3 tools/career_sim.py` models a whole career (time and money per class).
`tools/test_decals.gd` checks sticker data and that stickers land on the car models;
`tools/shot_decals.gd` (with a display and `--rendering-driver vulkan`) renders a car with stickers
(`SCUFF=1` shows scraped paint instead); `tools/test_damage.gd` checks the damage curve and the
repair cap;
`tools/shot_fx.gd` renders the tyre smoke, sparks and impact flash. `tools/test_handbrake.gd`
(with `--fixed-fps 60`) checks that the handbrake swings the tail out (`HB_ASSIST=1` with the
drift assist on). `tools/test_drift.gd` holds a handbrake drift for 3 s and straightens out
(angle held, speed kept, no spin or snap; `DRIFT_POLICY=neutral` with hands off the wheel), and
`tools/test_launch.gd` checks the rev gauge's needle and the four kinds of start. In a test race
`APEX_CAMS=2,3` takes each screenshot from the next camera, and `APEX_LIGHTSHOT=1` saves the start
lights and rev gauge to /tmp/lights.png. `tools/test_crowd.gd` builds
every layout at each Quality and checks the spectators stand behind the barriers. `APEX_MENU_SHOTS=layout`
captures the button layout editor; `APEX_FPSLOG=1` in a test race prints frame times every 3 s and, at the end, `WALLMS` (average wall time per frame for each tenth of the race) and `GPUMS`; `APEX_BURN=<ms>` adds that much work to each physics step and `APEX_VSYNC=16.667` holds each frame to a 60 Hz refresh, which together stand in for a phone (run without `--fixed-fps`); `APEX_HICCUP=<s>` adds one 200 ms frame at that race time, `APEX_MAXSTEPS=<n>` allows n more physics steps per frame than 30 fps needs (1 was the old setting), and `APEX_NORAIN=1`/`APEX_NOSPRAY=1` drop the falling rain or the wheel spray; `APEX_TOONOFF=1` and `APEX_NODYN=1` turn off the toon look and
the self-adjusting resolution for benchmarks. `APEX_SHOTS=start:end:step` in a
test race (with a display and Vulkan) saves screenshots to /tmp/shots; `APEX_PAUSESHOT=1` saves the
pause menu to /tmp/pause.png and quits. Stunt Park (build 117): `APEX_TRACK=stuntpark APEX_MODE=test APEX_FIELD=0` opens it in a test race; `APEX_STUNT=mega` drives the Mega Ramp by script and logs the jump, `APEX_STUNT=climb` drives every Only Up step from the platform before it and reports which it made (`APEX_STUNT_LOG=1` prints each step), `APEX_STUNT=jumps` runs the jump lanes, table tops and plaza drop, and `APEX_STUNT=view` (with `APEX_SHOTS=0.6:11:1.5`, a display and Vulkan) takes the overview shots. `tools/gen_stuntpark.py` makes the lot's perimeter road (data/tracks/stuntpark.json); everything inside it is built by scripts/stunt_park.gd. `APEX_MENU_SHOTS=testdrive` captures the test drive picker. `APEX_MENU_SHOTS=race,rally,rallyrun:rally_D_1` captures the Race screen, the Rally page and a rally event card. `APEX_FLIPT=<seconds>[,tap|auto]` in a test race flips your car onto its roof at that time and logs the reset (`tap` presses the reset button with a second finger while the first holds the throttle, `auto` waits for the automatic reset). `APEX_NOTES=1` in a test race on a rally stage prints the co-driver's pace notes, and `APEX_VOICE=1` lets the co-driver speak while the autopilot drives. `python3 tools/gen_routes.py pinewood` rebuilds the Pinewood Pass stage files and `python3 tools/render_codriver.py` the co-driver's words (Kokoro, voice bm_george). `APEX_PAUSESHOT=tile` in a test race (with a display and Vulkan; `APEX_PAUSEAT` sets the moment) saves clean photo mode frames of the car at `APEX_TILECAR` (place in the car list, you by default) from each view in `APEX_TILECAM` (`yaw,dist,height,aim,fov`, several split by `;`, yaw 0 behind the car) to `APEX_TILEOUT_<n>.png`; that's how the Race screen pictures were made.
`godot --headless --path . -s tools/test_haptics.gd` checks which vibration each race event gives and how the level scales it. `APEX_CONTROLS=wheel` (with `APEX_UI_TEST=1`) turns the steering wheel in the in-race UI test, and `APEX_WHEELSHOT=<degrees>` holds it turned for screenshots.
`godot --headless --path . -s tools/test_save.gd` runs the save/load tests (round trip,
interrupted writes, damaged and old files) and restores any existing save afterwards.
Grudges and the nemesis (build 104): in a test race `APEX_GRUDGE=2=0.35,4=0.6` gives the rivals at
those grid places a grudge, `APEX_NEMTEST=20` makes the nearest rival your nemesis at 20 s (the cut
and Dee's line), `APEX_LEARNTEST=0.7` has every rival learn that share from a full-grip lap,
`APEX_NOLEARN=1` turns learning off and `APEX_LEARNREC=1` records the autopilot's clean laps.
Polish pass 2 (build 105): `tools/wheel_blur_shot.gd` (with a display and Vulkan) renders the photo mode
wheel blur on `APEX_CARS=Car_078,Car_188:Car_045` (id, or id:rim donor) at `APEX_KMH` to /tmp/wblur;
menu shots take `APEX_CAR=id` to show a car and `APEX_DAMAGE=0.14` to damage it (Repair button on Home).
Cockpit (build 106): `tools/bake_cockpit.gd` measures every car's cabin into data/cockpit.json (rerun it when cars change),
`python3 tools/cockpit_tex.py` writes the trim textures in assets/cockpit, and `tools/cockpit_shot.gd` (with a display and
Vulkan) renders the eye, cabin, wheel and outside views to /tmp/cpshot for `APEX_CARS` (`APEX_NIGHT=1`, `APEX_RAIN=1`,
`APEX_STEER=-1..1`, `APEX_DMG=0..1`). In a test race `APEX_CAMS=4` takes the shots from the cockpit.
