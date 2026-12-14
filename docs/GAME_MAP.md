# ATR Motorsport: game map

(Called Apex GT up to update 109.)

A plain-language breakdown of every mode, system and screen in ATR Motorsport (then Apex GT) as of update 103 (December 13, 2026). Each section covers what it is, how it works today, and what still feels rough or missing. The last section is the polish plan that follows from it.

Engine: Godot 4.4 (Mobile renderer, Jolt physics at 120 Hz), landscape 1280x720 layout that stretches to the phone. Updates ship over the air as patch packs on top of the installed app (app build 9).

---

## 1. Driving and handling

**What it is.** Every car is a physics car, tuned to feel like an arcade-leaning sim in the spirit of Forza Horizon: grippy, readable, forgiving when you brake and turn.

**How it works now.**
- Raycast suspension with anti-roll bars, a tyre model that trades grip between braking and cornering, wheel spin, a torque curve per engine, clutch, gearbox, differential, brake bias, downforce and drag.
- A small grip boost (about 8%) over pure sim keeps it friendly.
- Assists: ABS, traction control, stability control, steering assist, automatic or manual gears.
- Controls: on-screen buttons (movable and resizable, left-handed option) or tilt steering with sensitivity and invert.
- Handbrake and a drift assist: once a slide starts, steering and throttle hold the angle. Since update 37 the entry needs weight transfer (lift, brake or flick first) and the car spins if you overdo it past about 54 degrees.
- Rev-up launch: hold the revs in the green zone at the lights for a strong getaway.
- Rewind: roll back 5 seconds, up to 3 times a race, each use takes 15% off that race's pay.

**Rough edges and gaps.**
- Since update 49, Garage, Info and the dealer describe how each car drives (planted, balanced, tail-happy, nose heavy, big downforce).
- Since update 54, Settings has Calibrate tilt: set straight, set full lock, try it on a live wheel. It sets sensitivity and invert for you.
- Manual gears now get an amber shift band on the dial (update 42).

## 2. AI drivers

**What it is.** The other cars on track in circuit races, duels and championships.

**How it works now.**
- Each AI builds a speed plan from its own car's grip, power and downforce, then drives the racing line.
- Traffic behaviour: follows, picks a side to pass, holds its line side by side, defends into braking zones, turns itself round after a spin (rolling J-turn or three-point turn, waiting for traffic); put back on the road only if flipped or truly stuck.
- Skill set by the AI level (Easy, Medium, Hard, Pro). Harder levels pay more (80% to 155%).
- Cars well behind the player get up to 2.5% extra pace so one good lap doesn't settle a race. Nobody ahead is slowed.
- Rivals carry names and emblems (each name always gets the same emblem).

**Rough edges and gaps.**
- Since update 45, each event remembers its own AI level, picked on the event card. A championship keeps the level it started on.
- Since update 50, the story's rival M. Varga races in every career field from the amateur class up, as its quickest driver, and results say whether you beat Varga. Other rivals have pace and aggression only.

## 3. Career

**What it is.** The main ladder, one tier per class: Club (D), Amateur (C), National (B), Pro (A), Elite (S), Legends (R).

**How it works now.**
- 8 events per class, plus a point-to-point route bonus event that doesn't count toward the tier: Street Sprint, Night Race, Championship (4 rounds), Hot Lap (time trial with medals), Duel against the class rival, Comeback (start last, finish top 3), Clean Race (top 5 with no contact), Endurance (5 or 6 laps with tyre wear and pit stops).
- Your car's PI must fit the class. Pay scales by class from $4,000 (D) to $230,000 (R).
- Each event has its own time of day and weather.
- First completion bonus, plus racecraft bonuses (clean race, fastest lap, places gained).

**Rough edges and gaps.**
- Since update 48, each class has a short chapter of a grounded street racing story on the Career page (Dee's harbour garage, the rival M. Varga), and the tier complete banner closes it.
- Since update 49, the class tabs show how many events are done (e.g. D 3/8).

## 4. Series

**What it is.** Six races for one body type, each race a set class, stepping up through the classes that body type covers.

**How it works now.**
- 11 series: Hatchback, Sedan, Pickup Truck, SUV, Muscle, Coupe, Touring Car, Supercar, GT, Exotic, Prototype.
- Picture cards with an example car and your fitting car. Entry lists your owned cars that fit.
- A podium opens the next round. All six on the podium pays a bonus.
- Since update 103 each round is a class the body type has at least two cars in (upgrades no longer lift a car into the next class). A round with only a car or two of the type in its class fills the grid with more of them on different parts.

**Rough edges and gaps.**
- None major (finished Series count toward goals since update 41).

## 5. Quick race

**What it is.** Pick any circuit and conditions and race.

**How it works now.**
- 6 circuits, each with 18 variants (normal or reverse, day, evening or night, dry, rain or fog), 108 in all.
- A podium on a variant unlocks the next. Records are kept per variant.
- Laps (1 to 5, with tyre wear at 5), number of rivals and AI level are set per race.

**Rough edges and gaps.**
- None major.

## 6. Championships

**What it is.** Four-round events inside career (one per class).

**How it works now.**
- Points 25-18-15-12-10-8-6-4-2-1. Standings shown after each round. Title bonus at the end.
- Home's "Up next" card jumps straight back into a championship in progress.

**Rough edges and gaps.**
- Since update 52, the last round opens a season card first: trophy, CHAMPION or your place, points, wins, margin, each round's finish, and confetti for a title.

## 7. Daily challenges

**What it is.** Three fresh events each day, in your current car.

**How it works now.**
- Daily Sprint (win a 2-lap race), Daily Hot Lap (silver or better), Daily Comeback (start last of ten, finish on the podium).
- Pay scales with your car's class. Countdown to the next set.
- Since update 101 they're styled gold: a Home card with a live countdown and the money left to win, a countdown hero on Goals with the total up for grabs, big prizes on each card, and a count badge on the Goals menu item.

- Since update 43, a fourth challenge takes turns: a Daily Drift run one day, a Daily Drag race the next.

**Rough edges and gaps.**
- None major.

## 8. Drift campaign

**What it is.** Timed solo runs scored on angle, speed and linked slides.

**How it works now.**
- 5 tiers (D to S), 4 events each, on circuit layouts with set times and weather.
- Score multiplier for linked slides. A wall touch loses the chain.
- Bronze, silver and gold targets. Best run comes back as a ghost.

**Rough edges and gaps.**
- None major (drift medals count toward goals since update 41).

## 9. Drag campaign

**What it is.** Head-to-head runs on Mesa Dragway.

**How it works now.**
- 5 tiers (D to S), 4 runs each: eighth mile, quarter miles, then a half mile against that class's top driver.
- Needle launch gauge (hold in the green), then a Shift button timed on a needle dial. Camera cuts between three angles.
- Rival PI shown on every card so you can see how close your car is.

**Rough edges and gaps.**
- None major (drag wins count toward goals since update 41).

## 10. Garage, tuning and customization

**What it is.** Where you upgrade, tune and style your cars.

**How it works now.**
- Upgrades: Engine, Weight, Tires, Brakes, Suspension, Aero, Gearbox, each with 3 levels. The card shows the PI change before you buy. Since update 103 parts raise PI inside the car's own class and never take it out.
- Tuning sliders (final drive, brake bias, anti-roll bars, aero, diff, steering lock, ride height) and 5 presets: Stock, Agile, Stable, Drift, Top speed.
- Test drive to feel a setup (nothing is saved).
- Paint: palette plus factory colour, in Gloss, Metallic or Matte.
- Decals: 102 stickers, up to 8 per car, on both sides, left, right, roof, hood, front or rear, with position, size and rotation.
- Info tab with the car's numbers.

**Rough edges and gaps.**
- Since update 46, each car has three saved tune slots (Save and Load), also in the test drive pause menu.
- Removing a part is explained under the upgrade list: free, no refund.

## 11. Dealer and inspect showroom

**What it is.** Buy cars, and look at any car up close.

**How it works now.**
- Full-screen dealer, 315 cars, filter by body type and class, sort by price, PI and more.
- Black showroom with six floor spotlights. Inspect lets you orbit, zoom and pan.

**Rough edges and gaps.**
- Since update 67 the menu panels are more solid (alpha 0.95) so the fittings no longer show through, and the ring is turned so the camera looks between two fixtures.

## 12. Economy, credits, XP and levels

**What it is.** Credits buy cars, upgrades and repairs. XP raises your driver level.

**How it works now.**
- Start with $20,000 and a choice of starter car.
- Pay = event reward x finishing share x AI level multiplier, plus bonuses. Rewinds cut 15% each.
- XP from every race. Each level pays a cash reward that grows with the level.
- 34 career goals with cash rewards (wins, podiums, clean races, overtakes, distance, golds, titles, cars owned, class wins, levels).
- Results card counts each pay line up, then pours the total into your credits (update 39).

**Rough edges and gaps.**
- None major (XP to next level and drift, drag and Series goals added in update 41).

## 13. Classes and PI

**What it is.** A performance index (PI) for every car and the class it puts the car in.

**How it works now.**
- D up to 399, C 400s, B 500s, A 600s, S 700s, R 800 and up. Colour-coded badges everywhere.
- PI comes from a reference lap time calculated from the car's power, weight, grip and aero, so upgrades move it predictably.
- A car's class is the one its stock PI puts it in, for good (update 103). Each class's PI range is spread over the raw ratings its cars reach, from the bottom of the class to its quickest car with every part fitted, so stock cars sit low in the range and fully upgraded ones near the top, and a better car stays ahead stock or upgraded.

**Rough edges and gaps.**
- None major.

## 14. Damage and repairs

**What it is.** Crashes cost performance and money.

**How it works now.**
- Damage mostly from head-on and high-speed hits. Body, engine, aero and suspension each take a share.
- Visible dents and scrapes, carried into later races until repaired.
- Repair cost grows with damage and never exceeds 12% of the car's price. Damage can be turned off.

**Rough edges and gaps.**
- None major.

## 15. Driver profile and emblems

**What it is.** Your driver name and emblem.

**How it works now.**
- 36 picture emblems and 47 word badges. Pick one and a name (up to 16 letters).
- Shown in results, standings, the profile page and on name tags over nearby rivals.

**Rough edges and gaps.**
- None major (side menu highlight fixed in update 41).

## 16. HUD and gauges

**What it is.** The in-race display.

**How it works now.**
- Position, lap, lap times, gap, minimap, single needle speedometer at the bottom, gear, event goal that turns green when met, next medal time on hot laps, name tags over rivals, YOU WIN! with confetti on a win, music toast, optional frame rate readout.

**Rough edges and gaps.**
- None major (manual-gear shift cue added in update 42).

## 17. Cameras

**What it is.** Views in race and replay.

**How it works now.**
- Chase, Close, Hood and Bumper (hood and bumper measured per car). Speed-based field of view and shake. Swipe to look around.
- Drag uses its own locked side view with three cuts.
- Look behind (update 101): hold the button left of the dial, M or D-pad down to look back; a tap looks back for 1.2 s; a hold gives up after 8 s and pause lets go. Replaced the rear view mirror.
- Replay: TV cameras, speeds from quarter to 4x, switch cars, photo mode.

**Rough edges and gaps.**
- Since update 53, photo mode has a Save photo button that saves to Pictures, Apex GT (your gallery). Not yet confirmed on the phone.

## 18. Audio and music

**What it is.** Engine, tyre, crash and crowd sounds, plus 12 original EDM and hip hop tracks (6 until update 68).

**How it works now.**
- Engine sound per car type, tyre squeal, impacts, menu sounds, cash count-up and fireworks sounds.
- Music shuffles: Night Shift, Riviera Rush, Boulevard, Neon Drift, Corniche, Harbour Lights, Apex Drop, Overtake, Golden Hour, Redline, Sunset Cruise, Pit Lane. Ducks under race sounds. Volumes for effects, engine and music.

- Since update 44, the pause menu shows the song playing with a Next song button. Since update 47, Settings, Songs switches each song on or off.

**Rough edges and gaps.**
- Favourite songs: Settings, Songs (update 47).

## 19. Visuals, tracks, variants and weather

**What it is.** Six street circuits and Mesa Dragway, with time of day and weather.

**How it works now.**
- Riviera Harbour, Lakeside Park, Old City Boulevard, Corniche Coast, Marina Lights, Neon Boulevard, plus Mesa Dragway.
- Day, evening and night lighting, rain and fog. Street lamps light the cars at night.
- Toon look option with colour grading, toon smoke and sparks, light trails, speed lines.
- Sideline spectators, background buildings, trees and clouds.

**Rough edges and gaps.**
- None major found in this pass.

## 20. Performance and quality settings

**What it is.** Keeps the frame rate up on the phone (S24 Ultra is the target).

**How it works now.**
- Quality Low, Medium, High. Frame rate target 30 or 60.
- A frame watch every 2 seconds lowers the 3D resolution (down to 50%) or track detail when frames drop, and raises it again slowly.
- No frame runs more physics steps than 30 fps needs (update 112), so one slow frame can't leave the game stuck at 20 fps.

**Rough edges and gaps.**
- High can't hold 30 fps on the S24 Ultra per your last note. Update 51 made High about 15 to 20% lighter (2k shadow map with a tighter near cascade, a few fewer spectators) and changed the frame watch to trim shadows and spectators before dropping sharpness below 85%. Waiting on a frame rate readout from the phone.

## 21. Updates (OTA card)

**What it is.** How new builds reach the phone.

**How it works now.**
- The menu checks for a newer build (and every 15 minutes while open). A card shows Download, a progress bar, then Restart now. Checked by size and fingerprint before it applies.
- Settings has a Check for updates button and the current build.

**Rough edges and gaps.**
- None major.

## 22. Menus

**What it is.** Title splash, main menu and its pages.

**How it works now.**
- Side menu (update 101): Home, Race, Garage, Dealer, Goals, Settings. Header shows profile, level and credits. Respects the camera cutout.
- Race is a full screen of five mode tiles (Career, Series, Drag, Drift, Quick race) with progress on each; mode pages have Back to Race.
- Home shows your car, Race and Garage buttons, an Up next card and a Daily Challenges card with a countdown.
- Garage is a full screen like the dealer: owned cars in a bottom strip, tabs on top.
- Settings has controls, assists, display and sound, backup code, reset, and updates.
- Pause menu in race with settings.

**Rough edges and gaps.**
- None major (Goals heading and Home stats fixed in update 41).

---

## Polish plan

Shipped as small updates, area by area: updates 41, 42, 43 and 44, all live.

1. **Menus and goals:** fix the side menu highlight on the profile page, head the Goals page "Goals", show XP to the next level, larger Home stats, and new goals for drift medals, drag wins and finished series (counting what you've already done).
2. **Race and results:** shift cue on the dial for manual gears, and a "class complete" moment in career.
3. **Daily challenges:** add a daily drift run and a daily drag run in rotation.
4. **Audio:** skip-song button in the pause menu.

Second round, one update each:

5. **AI level per event** (update 45, live): picked on each event card and remembered per event.
6. **Saved tunes** (update 46, live): three slots per car.
7. **Favourite songs** (update 47, live): Settings, Songs.
8. **Career story** (update 48, live): one chapter per class.
9. **Progress and feel** (update 49, live): done counts on Career tabs, a handling note per car.
10. **The rival on track** (update 50, live): M. Varga in career fields from class C.
11. **High quality, lighter** (update 51, live): cheaper shadows and spectators, smarter frame watch order.
12. **Championship title moment** (update 52, live): a season card with a trophy before the results.
13. **Save photo** (update 53, live): photo mode saves to your gallery.
14. **Tilt calibration** (update 54, live): set straight and full lock, then try it.
15. **Your cars as picture cards** (update 55, live): every "your cars that fit" suggestion shows the car, its name, class and PI.
16. **Rivals turn round after a spin** (update 56, live): no more rivals racing backwards.
17. **Rivals recover on their own, drag launch tap, smoother load-in** (update 57, live): three-point turns and waiting for traffic instead of resets; leftover launch taps no longer shift; shaders warmed under the loading screen.
18. **Photo saves to the gallery, with logo** (update 58, live): Android save goes through the phone's media store (Pictures, Apex GT); logo stamped bottom-right. Wheel blur and focus blur are built but switched off (PHOTO_BLUR_READY in replay.gd): the first focus blur softened the car itself and the wheel discs covered the rims.
19. **Cornering grip and racing line margin** (update 59, live): grip-phase sideways boost (CORNER_GRIP 0.10 front, 0.20 rear, fades between 7 and 14 degrees of slide, off in drifts and on the handbrake, scaled down on tall narrow road cars); bends 89% to 95-97% of grip, lift-off spins 32 cars to 6; racing line built at skill 0.6 so its speeds and brake cues leave margin. Steering assist off on buttons only reaches about 70% (full lock over-slips the fronts).
20. **Photo mode wheel blur and focus blur** (update 60, live): see-through spin discs on the wheels (alpha up to 0.55, by speed); FOCUS_BLUR full-screen pass on a camera quad keeps the watched car's projected box sharp and blurs outside it (Soft 5 px, Strong 10 px at 720 high). Depth-based DOF dropped: the Mobile renderer's depth texture read wrong. Not yet checked on a phone.
21. **Rivals with personality** (update 61, live): ai_driver traits late_brake, stubborn, temper; nemesis pairs (adjacent grid, Varga after the player), grudges from car hits (race.gd _count_hit -> on_hit), chase (push +2% on clear road), form (pace wander up to about 1%), late dives into braking zones when racing (late distance converts to extra entry speed) with a lockup roll when it stamps on the brake (ABS off for 0.3 to 0.7 s). Test stats in AIPERS lines; APEX_HITLOG shows the AI state at each car hit, APEX_LOCKDBG prints lockups.
22. **Dee on the radio** (update 62, live): scripts/radio.gd, created by race.gd after the HUD in circuit races with a field. Events from race.gd (green, lap, hit, finish), the rest polled every 0.25 s (position held 1.5 s, gaps by progress/speed, rival lock_t, tyre wear). Per-line cooldowns and a one-item queue keep calls apart. Voice files are assets/voice/dee/<id>_<n>.ogg, pre-rendered from radio.gd's LINES with Kokoro bf_emma plus a band-pass radio filter (re-render with tools/render_dee.py if lines change; needs kokoro-onnx, its model files and ffmpeg); a line with no file just shows its card. Music ducks under the voice. Setting "radio" (default on).
23. **The crowd reacts** (update 63, live): scripts/crowd_fx.gd, made by race.gd in every mode but drift and drag. crowd.gd's shader has a `burst[4]` uniform (xyz, strength); people within about 34 m switch to the cheer move and hop, more of them the stronger it is. crowd_fx keeps the spectator spots (track_builder.crowd_spots, 8 m grid), reacts to the player gaining a place, hits over 0.25 and the finish, fires phone flashes (one MultiMesh of 16 billboards) and plays assets/sfx/crowd/cheer_*.ogg in 3D. Flags: one MultiMesh of pole+cloth near the start line (8/16/22 by Quality), waved in the vertex shader; `wave` rises on the final lap and at the finish. Cheers made by tools/crowd_gen.py (Kokoro voices + noise roar + claps). APEX_CROWDTEST=1 fires a reaction every 2 s for screenshots.
24. **Sound around you** (update 64, live): race.gd wakes the nearest 3 rivals' audio (4 on High) plus up to 2 more with skid > 0.4 within 90 m, every 0.4 s; sets CarAudio.listener_pos/vel every frame and near_boost (up to +5 dB inside 16 m, tyres x1.5). car_audio bends positional cars' pitch by a doppler factor (x2 real, clamped 0.8 to 1.25). crowd_fx plays assets/sfx/crowd/roar_loop.ogg in 2D by spectators within 45 m of the camera: 0.16 most laps, 0.75 on the last lap, 1.0 for 7 s at the flag.
25. **Track life** (update 65, live): scripts/track_life.gd, made by race.gd with crowd_fx (all modes but drift and drag). Helicopter: assets/props/helicopter/helicopter.glb (Aircraft_026 from Jesse's Aircraft.blend, exported by /tmp tools to GLB with nodes body, rotor, tail; turned 90 degrees, x1.5), spring-flown to a point 80 m + 0.6 s ahead of the car the camera follows along the centreline, 18 m up, 5 m to one side; rotor 13 rad/s, tail 30; sound assets/sfx/ambience/helicopter_loop.ogg (tools/rotor_gen.py). Fireworks: night only, a pool of 3 GPUParticles3D bursts (50/90/130 sparks by Quality), 1 to 3 shells every 7 to 15 s 200 to 320 m ahead of the camera, crackle delayed by distance; finish_volley() fires 5 over the line. APEX_FWTEST=1 fires every 1.5 s.

Full polish pass (Dec 12), one update per area:

26. **Cars facing backwards** (update 66, live): 10 models (Car_082/085/127/153/155/203, RaceCar_048/059/062/076) were authored nose at +Z. tools/flip_cars.py bakes a 180 degree Y turn into their vertices, moves and renames the wheels (FL<->RR, FR<->RL), and updates wheels/axles/dims in cars.json and cars_base.json; cams.json re-baked and lamp .bin regenerated for them. Checked by rendering all 315 from both ends (tools/orient_sheet.gd).
27. **Menus and showroom** (update 67, live): Home daily card counts dailies() (was hard-coded 3), UI.PANEL alpha 0.86 to 0.95, showroom fixtures at 0.672 rad + i*60 degrees (floor spill shader off matches), settings toggle rows centred, credits add Kokoro voices.
28. **Soundtrack: EDM and hip hop only** (update 68, live): 12 tracks in tools/music/tracks.py (6 new: apex_drop, overtake, golden_hour, redline, sunset_cruise, pit_lane; harbour_lights synthwave remade as progressive house, same id so Settings toggles carry over). scripts/music.gd TRACKS lists all 12.
29. **Photo mode from the pause menu** (update 69, live): scripts/pause_photo.gd, opened by Photo mode in race.gd _pause_menu(). Tree stays paused; hides race CanvasLayers and the racing line, own Camera3D orbiting any car, PhotoFx focus + wheel blur, save via PhotoFx.save_image (shared with replay). Test hook APEX_PAUSESHOT=photo.
30. **Car rarities** (update 70, live): "rarity" 0-4 in data/cars.json from tools/rarity.py (price rank within class: 6/12/20/27/35%). UI.RARITIES, rarity_box/paint/glow/tag in ui.gd; game.rarity(id). Cards: dealer, garage strip, fit cards, Series strip, starter modal; tags on dealer info, garage header, Info tab, Inspect. Dealer: Rarest first sort, Rarity filter (dealer_rarity).
31. **Helicopter rotors and searchlight** (update 71, live): track_life.gd levels both rotor meshes (ROTOR_TILT -0.4366 rad about x, they were exported tipped 25 degrees) and spins them about their hubs from stored base transforms. Night only: one SpotLight3D (11 degrees, energy 14, no shadow) from under the nose, aimed by _sweep() at the road under and behind the helicopter in loops, locking on the followed car for 5 s of every 16 when within 45 m; additive cone beam (unshaded, fades along its length). Test hook APEX_HELICAM=1 puts a camera beside the helicopter.
32. **Pause and results** (update 72, live): hud.visible false while paused_ui or results_ui is up (restored in _resume). Pause menu in a centred UI.panel with _pause_line() (track, conditions, P of N, lap, best); test-drive presets in their own panel. Results rows carry car_id; car name in rarity colour; "No full lap" when best is 0.
33. **Sharper road** (update 73, live): shaders.gd ROAD reads the noise texture again through fx_speck (filter_linear_mipmap_anisotropic): 8 cm specks, 18 cm grit, 30 cm blotches, long tyre streaks along UV.y; also nudges roughness. project anisotropic_filtering_level 3 (8x) for the next full APK; the OTA pack cannot change it, so phones on the build 9 APK keep 4x. FSR upscale is Forward+ only, so update 74 keeps bilinear on the Mobile renderer (Medium on a 1440-row screen renders at about 62%).
34. **Score counter** (update 74, live): scripts/skill_chain.gd, a Control under hud.root made for every mode but drift and drag. step() from race._physics_process while racing: DRIFT (slide 12-80 deg, >40 km/h, grounded, on road, 220 pts/s at full angle and 100 km/h), RACE LINE (within 1.1 m of track.line, >50 km/h, 45 pts/s at 100 km/h), overtake() from _positions (+300, +1 multiplier step). Multiplier 1 + 0.5 per 1000 raw pts and per skill switch/overtake, max x4. Banks after 2.5 s idle; lost on impact > 0.3, 1.2 s off road, reset, rewind. Drawn: dot at the car's right rear, elbow line, box with fill to next step, "+N" count-up, caption. out.style / out.style_best shown as a "Style points" row in _winnings_box; no money.
35. **Steady 30 fps** (update 75, live): settings.fps default 30 (choices 30/60; 120 dropped, sanitize maps >=60 to 60). One-time move to 30 via settings.fps_v75. apply_settings: Engine.max_fps 30/60, Engine.physics_jitter_fix 0.5 (project had 0.0) so 120 Hz physics runs 4 even steps a frame. render_scale at 30: share Low/Med/High 0.85/1.0/1.0, row caps 900/1080/1440 (60: 0.7/0.85/1.0, 720/900/1080). HUD readout: "pace ±N ms" (half the max-min frame time over 0.5 s) and "N% (Np)". Godot 4.4 has no Android Swappy setting, and project settings can't change by OTA anyway.
36. **Free camera, real replays** (update 76, live): scripts/free_cam.gd, a Control (pad + Up/Down/Zoom drawn, touches read in _input by index; blockers = owner's buttons; tapped signal; joypad sticks/triggers; WASD/QE; ray keeps it 0.25 m above layer 1). pause_photo.gd uses it instead of the orbit (Find car = frame()). replay.gd cam_mode 3 "Free" (CAM_NAMES), photo mode switches to it. PhotoFx focus quad render_priority -128 (was 100: drawn last it replaced every transparent with the blurred opaque copy). Trails.step(cars, cam, delta, chase): race skips it in replay; replay._effects() calls it after _apply with the live camera and delta*speed, and sets smoke/sparks/spray speed_scale to the replay rate (0 when paused). replay N 19: + skid, scrape x y z v; _apply sets skid and scrape_t. race smoke emits in replay while playing. Test hooks: APEX_PAUSEAT (race seconds), APEX_PHOTOYAW, APEX_FORCESMOKE, replay test shot "free".
37. **Always 30** (update 77, live): GameS.FPS = 30 is Engine.max_fps; settings "fps"/"fps_v75" erased in _sanitize; Frame rate row gone from settings_panel; render_scale always uses the 30 fps caps (Low/Med/High share 0.85/1/1, rows 900/1080/1440). tools/test_save checks the old save has no fps key.
38. **Replay video export** (update 78, live): scripts/video_export.gd converts the screen to YUV on the GPU (a 320x1080 SubViewport, 4 bytes per RGBA pixel, NV12 or I420, BT.601 limited, middle 16:9 crop) and feeds Android MediaCodec (video/avc, 10 Mbps, 30 fps, key frame every second) into MediaMuxer, then copies the mp4 to MediaStore Movies/Apex GT. Off Android it writes raw NV12 to user://replay_test.yuv. replay.gd export_video(): Video button, 30 s (CLIP) from the current point, UI hidden, progress in the side margin, tap cancels; max_fps 0 and time_scale paced so each frame is exactly 1/30 s; the chase rig is stepped by hand (4 ticks of 1/120). Test hook APEX_VIDEO=seconds. The phone encoder path is untested off device; a failure shows the step that failed.
39. **Style points pay** (update 79, live): skill_chain.gd penalty(kind, pts) with minus/cuts/contacts/knocks; corner cut = 2+ wheels off road, >30 km/h, outside the road edge on the inside of a bend (fwd change over ±4 samples > 0.12), 3 s cooldown, loses the chain, -400; impact with a car (has impact signal) > 0.03 = -(120+900s); other impact > 0.08 = -(150+1200s); 0.8 s cooldown; red tag drawn under the box. race.gd puts style, style_minus, style_best and counts in the result; game.finish_race pays (kept x basis / STYLE_PER 30000 x diff pay, max 30% of basis; basis = reward, x0.45 in championships) as a "Style points" line; results show Earned/Lost/Kept. Test hook APEX_PENALTY=race seconds.
40. **Performance pass** (update 80, live): ai_driver._gap reads each car's "track_idx" meta (no track_index search); car.gd caches driven wheels, no per-tick arrays in the anti-roll loop, _axle_torque helper; visual damage queue (_queue_vis, max 8 per car, one item per frame across the field via static _vis_frame, player unthrottled); rewind RATE 10. race._warm_up adds a silent fireworks node, message/radio/HUD glyph warm-up (hud.warm_glyphs/end_warm_glyphs), and pre-caches racing sfx plus every one-shot .ogg in crashes/driving/tyres; radio card built once (_build_card) and reused. _dyn_res: _dyn_need calm windows (3, doubles when a step down follows a step up within 15 s, max 30). Profiling wrappers kept out of the build (a copy of scripts/prof.gd lives only on the build machine).
41. **Garage and radio polish** (update 81, live): menu.gd garage stays 560 wide: presets font 15 with clip, _tune_slots one row per slot, tuning hints and sticker help autowrap; Test drive row only on upgrades/tuning; _move_marker keeps nav_marker hidden while _full (dealer). Audio: measured with --write-movie (racing: music about -15 LUFS, engines and effects about -12.5, Dee's lines about -18); CarAudio.duck (static dB added in _setv), radio eases it to ENG_DUCK -4 while she talks; voice at sfx +1 dB (was -1).
42. **Nitrous, neon and launch feel** (update 82, live): car.gd NOS_TIME 3.5 s, NOS_BOOST +15% torque, NOS_PUSH 0.04 g while burning; nos_left/nos_t (rewind props, replay channel 19), fire_nos(), _nos_flames() builds nos_fx.gd (two additive cones, colour nos_hex) on first use. race.gd nitrous (not tt/practice/drift; APEX_NONOS test), bottle at _go and each lap from lap 2, player_nos() from the hud "nos" pad (PAD_DEFAULTS, layout editor) or N/Shift/stick clicks; camera +6 deg FOV while burning; ai_driver._nitrous on straights long enough for the burn; drag rival fires at _rival_nos_at. car_glow.gd: GLOW and FLAME palettes, underglow quad (additive soft rectangle) under the model; game glow()/flame() saved per car; Paint tab _neon() with swatches and showroom flame preview. Launch: launch_hold carries the throttle and _launch_rpm holds the clutch at the launch revs to 14 km/h. Rain: slip_scale 0.8 shrinks the tyre peak slip (ABS/TC/steer assist and the AI's steering peak follow), fog x3.2. rpm_needle (alpha-beta filter) feeds the dials; drag HUD updates once a frame. skill_chain box 128x32 at +92,-52 with 0.9 px lines.
43. **Point to point, controller, mirror and fixes** (update 83, live): tools/gen_routes.py builds data/tracks/cape.json and cape_r.json: a closed loop with a hidden return leg; track_data p2p {pre, end, finish, cps, route}, b0/b1 live span, finish_s, route_s(); track_builder route ends (arches, barriers), cape theme, rock tunnels, tiled ground; race.gd p2p lap logic (laps forced 1, finish at finish_s, checkpoints with radio lines), _to_go for the HUD, AI park() past the line. game.gd ROUTE_IDS, ROUTE_CAREER {"B": "cape"}, B_p2p "extra" event (skipped by career_tier_done), is_route()/route_laps() for pay. menu.gd Quick race "Point to point" cards. Nitrous: car.nos_spare/nos_charge, NOS_REGEN 45 s, 2 uses (drag 1). car_glow.gd underglow is a Decal with a per-colour baked emission texture; car meshes on render layer 3 (value 4) so the decal skips them; showroom spot cull 1|4. car_paint.gd grey/tint keys with v0/v1 and key_c from tools/paint_keys.py (neighbour lightness bins). game.gd real_pads()/_refresh_pads() on joy_connection_changed with a name filter; touch pads hidden while a pad is connected (nos pad kept). mirror.gd: SubViewport 352x96, no MSAA, no omni shadows, LOD 4, far 170 m, every 3rd frame, flipped TextureRect at top centre; hud mirror button, D-pad down, M; setting "mirror". hud _draw_tags smaller and fainter, drag included. race._results_panel winnings scroll past 6 lines, _fit_rise() scales the panel to the screen. radio.gd new hit/win/podium/finish lines; tools/render_dee.py takes line ids. video_export.gd grab() checks Y bytes, rebinds the source, copies the screen after 3 empty frames (APEX_VIDEOCOPY), checks the put size; replay hint shows redrawn frames. Test hooks: APEX_MIRROR, APEX_LONGWIN.
44. **Citadel Descent** (update 84, live): gen_routes.py route "citadel" (width 11, finish 4600, cps 1620/2960, elevation 66 to 2 m, water past 3920); track_builder THEMES "citadel" (dusk, stone, setback 4) with marks ramparts, gate (lanterns), clocktower (lit faces at dusk/night), awnings, housebridge, boulevard; theme "setback" key. game.gd ROUTE_IDS + "citadel", ROUTE_CAREER "C"; variants NATIVE citadel dusk. gen_routes.py also takes deck=[(from, to, ground)] for raised roads (used by the next route).
45. **Tunnel, underglow, video and mirror fixes** (update 85, live): track_builder _headland(): rock banks either side of the tunnel walls and a cap above the roof, each kept inside the tunnel length (a mound round the road drew as a grey slab from inside, and the old dome ran past the mouths), faceted boulders and a stone portal at each mouth; the bridge piers are batched. car_glow.apply moves the whole car body (wheels hang off it in a race) to the car layer. video_export.gd stages each frame in cache/apexgt_frame.yuv and fills the input buffer with FileChannel.read (ByteBuffer.put from a PackedByteArray gave 0 bytes on the S24), put kept as the fallback. hud mirror button is a child of the dial, left of it. Test hook APEX_PROBE (what the camera is inside at each shot). track_builder also holds the Strip to Summit theme and marks (billboards, mesas, lookout) for the next update.
46. **Strip to Summit** (update 86, live): gen_routes.py route "summit" (width 12.5, finish 6100, cps 2420/4600, elevation 0 to 38 m, deck 2600-3560 keeps the ground at 0 under the 18 m flyover); track_builder THEMES "summit" (night, neon, town -300..2620 with "town_out" 1.0 so no buildings in the desert) and marks billboards (lit panels, one batch per colour via _sign_mat), bridge (piers batched), mesas (two stacked rock boxes each, 14 per route), lookout (stone wall and lamps past the finish). game.gd ROUTE_IDS + "summit", ROUTE_CAREER "R"; variants NATIVE summit night. Test: 13 cars all finish 2:58 to 3:21.
47. **Bay Tunnel Express** (update 87, live): gen_routes.py route "bay" (width 12, finish 5600, cps 1900/3560, tunnel 1000-1720 down to -18 m with water both sides above it, skyway 2150-3350 at 22 m with deck ground -6 and water both sides, quay water on the left from 4870). track_builder THEMES "bay" (marina night, town -300..1000, "cover" false so nothing is drawn on top of the tunnel) and marks pylons (two 58 m cable towers), containers (stacks 1 to 4 high), cranes (3 gantries), ships (hull, bridge house, boxes, on water only). game.gd ROUTE_IDS + "bay", ROUTE_CAREER "S"; variants NATIVE bay night. Test: 13 cars all finish 2:38 to 3:09, 0 errors.
48. **Ridgeline Lakes and rims** (update 88, live): gen_routes.py route "ridge" (width 10, finish 5000, cps 1880/4200, lake water left 600-1790, creek under the Mill Bridge 1835-1940 with deck ground -3, four crests 2060-2940, five switchbacks 3000-4200 incl. an 18 m hairpin, climb to 60 m). track_builder THEMES "ridge" (day, village -300..620 with "roof_p" 1.0 so every cottage has a pitched roof) and marks pines (pine wood and boulders 2950-4300), lodge (timber lodge, roof, chimney, lit windows, flag past the finish); yachts take "size". Rims: tools/rim_catalog.py writes data/rims.json (305 distinct front left wheels by shape and texture, priced 2% of the donor car, $600 to $30,000); tools/rim_icons.gd renders assets/ui/rims_atlas.png (96 px, 16 a row). scripts/car_rims.gd swaps Wheel_* meshes for the donor's, turns the donor's fitted axle onto x and scales to the car's own radius and width (physics untouched); car.gd uses those fits to spin them; race.gd passes rim_spec for the player. game.gd rim/rims_owned/has_rim/fit_rim (save: owned[id].rim, owned[id].rims). menu.gd garage tab "wheels" (_rims, _rim_show, _rim_tag), APEX_RIM for menu shots; tools/rim_check.gd renders a car with a rim from both sides.
49. **Rims kept** (update 89, live): game.gd save loading copies owned[id].rims (valid rims only, merged cars mapped, no repeats) and owned[id].rim (only if bought for that car). tools/test_save.gd section 6c.
50. **Dune Coast Dash** (update 90, live): gen_routes.py route "dunes" (width 12.5, finish 6000, cps 2000/3400, sea left -300..1400, lagoon under the causeway 2000-3200 with deck ground -3, Dune Gate 25 m right hander, dune road climbing to 23 m 3400-5300, sea right past the finish). track_builder THEMES "dunes" (dusk, sand ground, palms, seafront town -300..1950 with skyline) and marks dunes (sand mounds and scrub 3300-5400), fort (sandstone beach fort with gate, battlements, four lit corner towers and a flag past the finish). game.gd ROUTE_IDS/ROUTE_CAREER "A", variants.gd NATIVE dusk. Theme key "sea_open" leaves the sea side of a seafront without buildings. Fix: track_data.reversed (from the _r file) and _buildings mirrors the theme "town" range on reversed routes. race.gd test hook APEX_PHOTONOBLUR.
51. **Sponsors** (update 91, live): assets/props/sponsors/sponsors_atlas.jpg (2048, VRAM compressed, mipmaps): 4 billboards 1024x512 in the top half, 9 strips 680x270 below (crops of Jesse's banner images). scripts/sponsors.gd place(builder), called in track_builder.build after _landmarks: fence banner runs (3-7 banners, 4 x 1.6 m, on the road face of the catch fence, likelier before a bend) and up to 10 billboards (10 x 5 m on posts, 3.4 m behind the fence at the end of a straight, outside of the coming bend, clear of other road, water and props). One material, one mesh per 300 m cell; posts and back panels batched.
52. **Blocky cars retired** (update 92, live): 17 cars with under 500 triangles (the next lowest has 962) removed from data/cars.json and data/cars_base.json and listed in data/retired.json (name, price), which the save loader already refunds with upgrades. game.gd save loading also refunds rims whose donor is retired (catalog price, 2% of the car to the nearest $100). data/rims.json drops their 9 rims; assets/ui/rims_atlas.png re-rendered (296). tools/test_save.gd 6d.
53. **Grand Tour** (update 93, live): game.gd GRAND_TOUR / GRAND_TOUR_ROUNDS, grand_tour_event() (class from save.champ.grand_tour.cls, else the current car's; reward CLASS_PAY x4; not in _events, so tier counts are untouched; event("grand_tour") resolves it), routes_raced() from save.routes_raced (filled by any race finished on a route; older saves rebuilt from variants, records and career route runs), grand_tour_open(). A Grand Tour win counts in stats.grand_tours, not titles or title_classes. Goals routes6 and gtour1. dailies(): rng hash(date+"_p2p") makes the sprint a route 40% of days. menu.gd _grand_tour_card() above each class's events. radio.gd tour_start / tour_last on round 1 and 6 (Kokoro voice). tools/test_champ.gd covers it.
54. **Polish part 1** (update 94, live): menu.gd quick race card subtitle without "start to finish", clipped with ellipsis. race.gd hud info "record" (_route_record: save.records[variant|class]) and hud.gd best_l shows "Record m:ss" on routes; results rows skip the Best column on routes, gaps of 60 s and more as +m:ss.mmm, car names ellipsis. Menu shot hook "gtour". AI audit: 24 headless races (12 route, 12 circuit layouts, dry and wet) all finish, no respawns; route wall brushes are traffic and mistake scrapes, left alone.
55. **Polish part 2** (update 95, live): track_builder.gd _ground: every track tiled at 64 cells; each tile mesh gets LOD index lists (every 2nd and 4th vertex) keyed by measured max height error (_ground_lods), so the renderer switches only below a pixel. Start-of-race prims (rendered, t=6 s): cape 698k to 620k, dunes 688k to 571k, summit 572k to 433k, riviera 406k to 372k, neon 329k to 271k; no visible change in shots. menu.gd _rims rarity row label min width 60 so the Wheels tab keeps the garage panel width.
56. **Drag pace + polish part 3** (update 96, live): Perf.drag_et(spec, dist) straight-line sim (launch, perfect shifts at 0.91 redline, one nitrous burn at 1.5 s), fitted to 17 cars run in game (RMS 0.19 s). game.drag_rival reads data/drag_rivals.json (tools/gen_drag_rivals.gd: first pick + backup when the player drives the first car); drag_rival_pick targets an ET at the event spot between DRAG_RANGE slow (median stock car at the class bottom) and fast (top quarter of cars built to the class top), rival shown et includes its reaction. Drag modal: both cars' "About x s", gap text by time; drag rows show rival time; garage upgrade rows "Quarter mile ±x s"; Info "Quarter mile". Jesse's case: maxed Raiden Aero GT-R (PI 577, 233 kW, 1254 kg) lost to a Ventus GT (550, 305 kW, 1498 kg) by 0.58 s; Raiden is 4% quicker on Riviera and Neon laps, so PI is right for circuits. track_builder._edge_ranges: wall/tecpro/fence/sidewalk/runoff/retain/curb chunks visibility_range_end 1200; cape start draws 1091 to 751.
57. **Car tags + Raiden refund** (update 97, live): tools/gen_car_tags.gd writes data/car_tags.json: per stock class, rank by quarter mile (Perf.drag_et) minus rank by PI; 0.2 or more ahead on the strip is "drag", 0.2 or more ahead on PI is "circuit", else "allround" (43 / 50 / 205). game.car_tag(id); UI.USE_TAGS + UI.use_tag pill; shown in garage header, dealer panel and cards, inspect, fit cards, Info "Best at"; dealer "Best at" filter (dealer_use, test env APEX_DEALER_USE). game._one_time_refunds: save.gifts "raiden_upgrades_97" pays the summed upgrade costs on Car_155 once, parts kept, menu toast from gift_note. Rerun gen_car_tags after car or Perf changes.
58. **Tags by time** (update 98, live): gen_car_tags now fits quarter mile against PI per class and tags by the gap in seconds (GAP 0.3): Drag 58, Circuit 63, All-round 177. Rank-based tags missed the top of each class. Drift tag not added: with the drift assist, a handbrake drift held 6 s scored 680 to 900 across 14 class B cars of all drive types (FWD as high as RWD), so car choice barely changes drift score today.
59. **Strongest stat tags** (update 99, live; Jesse: show the car's highest potential like top speed, handling, traction): gen_car_tags measures top speed (aero or top gear at redline), acceleration (quarter mile less 60 ft), traction (60 ft time) and handling (tyre grip plus downforce at 150 km/h); per class each stat is fitted against PI and the tag is the stat furthest above its line in standard deviations; under 0.35 is Balanced. Counts: speed 74, handling 85, accel 48, traction 36, balanced 55. Keys speed/accel/traction/handling/balanced in UI.USE_TAGS; dealer filter "Strongest". Tags are for the stock car.
60. **Polish pass** (update 100, live): game.gd fmt_time rounds to whole ms first (59.9996 read 0:60.000); hud lap delta shows +0.00 above -0.005; race.gd results gap capped below 59.9995. DRAG_RANGE gains R|201/402/804, so class R daily drag no longer computes the range at runtime (about 4 s on PC). Drag rival names picked by (tier*3+k) % names, unique per tier. dailies() day_n from the local date string, not fixed UTC-7. menu.gd career tab counts skip extra (route) events. track_builder pylons: skyway cable anchors follow the deck (idx along the track + wall offset), not a straight line on the tower heading (cables crossed the lanes 1.5 to 3.7 m up; bay audit 21 to 13, bay_r 18 to 13, no cables left). Tests: test_drag boss check is quarter mile 0.2 s quicker than the first rival; test_goals uses TRACKS.size() (12); test_ota expected build from APEX_OTA_BUILD. Checked: every suite, ui_crawl (1345 presses, 33 race starts, no script errors), AI races on all 24 layouts (no respawns, spins or turnarounds), track audit. One citadel_r run aborted with a glibc heap error while two Godot instances raced at once; it did not repeat run alone. Left as is: route scenery at the road edge on hidden or tunnel sections (bay water 0.2 m high, summit stones past the finish or before the start).
61. **Cleaner menus and look behind** (update 101, live): menu.gd nav rail Home/Race/Garage/Dealer/Goals/Settings (_nav_key maps mode pages to Race); FULL pages dealer/race/garage hide the rail (_set_full(on, center)). _page_race: five MODE_TILES with _mode_progress; _mode_head gives every mode page Back to race; ui_cancel and shoulder order follow. Dailies: _daily_card on Home, gold hero and cards on Goals, _clock_label/_tick_clocks update "daily_clock" labels each second and refresh on a new date, _goals_badge counts open dailies. _page_garage full screen: GARAGE_TABS row, Test drive/Inspect, left panel 560 wide, _garage_card strip (current centred) plus a dealer card, Back to _garage_from; make above model. Home stats line removed; drift and drag intros trimmed. camera_rig look_back(down)/looking_back(): BACK_TAP 1.2 s, BACK_MAX 8 s hold, _look_behind() camera ahead of the nose looking back, snap() on return. hud.mirror_b handled as a touch zone in _input (mouse_filter ignore) so it works with a finger on the gas; race._process lights it while looking back; drag hides it. scripts/mirror.gd removed (setting "mirror" left in saves, unused). Test hook APEX_LOOKBACK (tap, hold, stuck hold, pause). ui_crawl starts on race.
62. **Out-in-out racing lines, hairpin kerb fold** (update 102, live): tools/min_curv.py rewritten: OSQP minimum curvature (stride 7 + 12x stride 1) weighted by (vmax/v)^2 from ai_driver.build_profile copied in Python (Car_067 and RaceCar_034, skill 1, 4 rounds, best kept), then per bend (curv smoothed 7, > 1/250, same hand within 24 m merged, > 12 deg) turn-in/apex/exit marks (apex at the curvature centroid, up to 15% later below 45 m radius; turn-in reach from the widest arc that fits, clamped 12 to 130 m, exit 1.2x; no mark between opposite bends closer than 0.6 reach) tried greedily on a +/-150 sample window, keeping the most marks that cost under 0.1 s for both cars together. Inside of hairpins over |curv| 0.04 keeps up to 1 m more margin. Dragway untouched; gen_tracks/gen_routes still call solve(P, half). Checks: out-in-out bends 345/382 failing to 128 (dragway not counted) (entry and exit at least 75% of the usable half width); solo AI laps (seed 1, 2 laps) quicker on 47 of 48 runs, 1 to 5% (lakeside_r class R spun once on an exit at idx 854 with seed 1, not with seeds 2 and 3); full 8 car fields on all 24 layouts: no respawns, one contact spin on dunes. track_data._fit_inside_walls: in_cap from the right vectors' own turn rate (0.88 of the radius, less on grades over a few %, never inside the road) clamps wall_l/wall_r on the inside, and track_builder kerbs use edge_cap(); _split_close_legs stops each barrier halfway across the gap to a parallel leg. Old City castle hairpin (forward 826, reverse 935-940) had runoff 0.16 to 0.28 m and riviera 554 0.62 m proud; tools/probe_bumps.gd (rays, LIMIT 0.06) now finds only ridge 1645/1659 ground at the wall foot (0.2 m, runoff) and kerb steps of 0.07 to 0.08 m. tools/probe_walls.gd sweeps a box 0.35 to 1.15 m above the road: nothing on any road but the route-end barriers. test_champ_ui fails in this container with or without these changes (retire leaves round 0); every other suite passes.
63. **Upgrades stay in class** (update 103, live; Jesse: a maxed D car should top the D range, not leave it): stock raw PI fixes the class (cars.json pi_raw, cls); Perf.RAW_SPAN per class = [class min, best fully upgraded raw PI in class], R unchanged; Perf.rate maps raw PI affinely into the class range, Perf.rating(base, spec) used by game.pi/pi_with/pi_max, fit_upgrades, drag_rival_pick, drag_range. Full upgrades add 102 to 140 raw PI, wider than a class, so 41 of 53 D cars and every C to S car used to leave their class. opponents() window = 110 raw scaled by Perf.class_scale, under-rated rivals fit parts up to the player; series_field spread scaled the same way, thin pools reuse cars; SERIES rounds moved to classes each body type has cars in. DRAG_RANGE and data/drag_rivals.json regenerated (class A fast end now 9.40 s, quicker than S 9.57 s, from maxed A supercars). car_tags.json unchanged. career_sim.py unchanged (13.2 / 14.4 / 16.3 h).
64. **Grudges, nemesis and rivals who learn** (update 104, live; Jesse: Grid Legends style nemesis with Drivatar-like learning, a cut to the new nemesis with Dee's line): game.gd save.rivals {name: {g, hits, passes, beaten, lost, races}} and save.nemesis; _sanitize_rivals drops unknown names and clamps; grudge/grudge_base (GRUDGE_FADE 0.05 a race), pick_nemesis (NEMESIS_AT 0.5, kept while above NEMESIS_DROP 0.25 unless another is NEMESIS_OVER 0.15 higher), grudges(min), with_grudges(field, cls) puts the nemesis and next grudge >= RIVAL_AT 0.3 into the last non-Varga slots (career, champ, series, quick, dailies), apply_rivals(r) after race/quick/duel/overtake/clean/champ adds the race's gains, +0.04 to drivers finishing just behind, -0.08 to those ahead, and writes notes. Learned laps: user://rivals/<variant>_<cls>.lap {time, v: 10 m speed buckets}, kept when faster (keep_learned_lap). scripts/rivals.gd per race: grudge per AI, hunting nemesis (late_brake 0.8, stubborn 0.85, temper 0.7, aggression +0.15, vs_player), hit() 0.04-0.22 with 1.5 s cooldown (x1.4 from behind), passes +0.06 (8 s cooldown, 0.18 cap), learning share (nemesis 0.75, grudge 0.3+0.6g up to 0.6, Varga 0.5), clean lap recording (no contact, no rewind, no cut, no p2p). New nemesis mid-race: CUT 3.4 s, player car on an AI autodriver, camera_rig.focus_on low three-quarter shot, HUD hidden, banner with reason, radio.say_now("nemesis"); only with > 450 m to go, t > 8 s, not paused or in pits; rewind ends it. ai_driver.gd: _lim keeps the grip-limited profile; learn(vp, share) raises braking-zone speeds toward the player's, capped by a full-grip pass at the car's own mu; _fight adds vs_player; hunting skips the defence dice for the player. radio.gd: nemesis, nemesis_grid, nemesis_behind, nemesis_ahead (9 lines rendered). hud.gd: red NEMESIS tag, gold edge for grudges. race.gd: loading "Your nemesis is racing", results name in red. Test hooks APEX_GRUDGE "k=g" (grid order), APEX_NEMTEST=t, APEX_LEARNTEST=share, APEX_NOLEARN, APEX_LEARNREC; test_save section 13.
65. **Polish pass 2** (update 105, live; Jesse: daily challenges cut off on Home, photo mode wheel blur not right): menu.gd _page_home measures the room below the content top and rebuilds _home_column(id, tight) at tight 0/1/2 (separation 10/8/5, heading 64/64/50 clipped at 560 px, stats spacer 18/10/4, grid v-sep 14/12/8, button gap 26/16/8, Race/Garage 62/58/52, Up next padding 14/10/8, Repair 42/40/38, daily card padding 12/8) until it fits; the left shade gradient gains stops at 0.78/0.86/0.94 so the showroom lamp no longer shows as a white mark past the stat bars. photo_fx.gd _wheel_geom(w) measures the drawn wheel in pivot space (all MeshInstance3D under w.mesh): outer radius, outer face, and the rim share from vertices brighter than the tread (95th percentile radius, 0.5-0.86), falling back to w.radius/w.width when the mesh is odd; discs are r_out*2 at x = side*(face+0.006) with rim_r set per wheel (front wheel widths in cars.json are inflated by the steered pose, which put the discs off the wheel). Blur amount smoothstep(2, 25 m/s). Test hooks: tools/wheel_blur_shot.gd (APEX_CARS id[:rim donor], APEX_KMH), menu shots APEX_CAR and APEX_DAMAGE.
66. **Cockpit view** (update 106, live; Jesse: a car interior for a cockpit view, "extremely well done", exotics luxurious; Jesse's Driving.fbx for the driver): camera_rig.gd mode 4 "Cockpit", ORDER [0,1,4,2,3] (next_mode), built once for the player's car (Cockpit.make -> car.model/Cockpit, hidden until live), in_cockpit() = mode 4, current, no intro/focus/look back/side view; while live near 0.03, head sway from lat_g/long_g, swipe look x1.3, rain from race.wet, hud.gd skips the dial after the launch. scripts/cockpit.gd builds the cabin from data/cockpit.json (tools/bake_cockpit.gd: eye, cowl, roof, belt, half widths, floor, glass slope per car) with cockpit_geo.gd (sweep, lathe, tube, squircle) and cockpit_look.gd (kind by body type: eco, ev, truck, classic, classic_lux, sport, lux, race; trim from rarity/price; leather scheme by paint; shaders for glass rain/wipers/cracks, six cluster kinds, map/radio screen, shift LEDs, mirror with the 4 nearest cars behind). set_live crops the body above the belt line inside the cabin (mesh meta cockpit_src; car.gd body_mesh_ref keeps deform on the source). Cabin is one MeshInstance (~25-37 surfaces) with a merged shadows-only caster; the wheel turns vis_steer/steer_lock x 150 deg (race 110). cockpit_driver.gd: assets/driver/driver.fbx posed at 0.6 s, head hidden, palette dress (race suit/gloves in the accent), two-bone IK to grip_points. Tools: cockpit_shot.gd, cockpit_tex.py.
67. **Cockpit polish** (update 107, live; Jesse: mirror not working right, arms and wheel turn the wrong way, "do a full polish pass", use real interiors as reference, no super wide fov): cockpit.gd tick rim angle -turn*wheel_lock (vis_steer > 0 is right = clockwise). Mirror: SubViewport 320x76 + Camera3D (fov 11, cull_mask MIRROR_LAYER 1<<14, plain Environment), other cars' GeometryInstance3D join layer 1<<14 once (meta cp_mirror), rendered UPDATE_ONCE every _mirror_every frames (quality Low/Med/High = 6/3/2) only while a car is within 130 m behind, MIRROR shader samples `view` flipped. camera_rig mode 4 fov 56 + 4 at 300 km/h (nitrous +2.5); eye_xf pitch -9 deg; very low cars lift the eye to cowl + 0.11-0.17 (under roof - 0.085). _cut drops a body triangle if any corner is in the cabin's top half, x range +0.22 above belt + 0.05. Cluster ch = cw/2.15 (race 2.6), cw 0.34*ds (lux 0.36, race 0.22), sightline through wheel_r*0.6; classics: _fascia wood panel cut round the binnacle with chrome beads, cluster kind 1 dark between dials; lux dash leather/alcantara top/carbon trim; EV leather2; slimmer A pillars, header, rails, visors, flush roof console; demister slot and centre grille; slat vents 0.15x0.06 with alu bezel. bake_cockpit.gd: profile holes (bins that caught only the underside) filled, roof = eroded max over +-3 bins, roof front runs over gentle hatch curves, cowl clamped to eye - 1.2 when > 1.4 ahead. hud.gd: damage/assist notices under the lap timer in the cockpit. tools/cockpit_shot.gd boxes behind on the mirror layer, eye fov 56.
68. **Cockpit polish, third pass** (update 108, live; Jesse: "Do another polish pass on the cockpits"): cockpit.gd _wheel: eco/ev/sport spokes [0, PI, -0.36PI, -0.64PI] (V lower spokes); modern wheels (flat, sport, eco, ev, truck) side spokes 0.046 wide with a piano-black switch panel and four lit buttons (not flat), lower spokes 0.022; hub = airbag pad box (R*0.78 x R*0.58, truck 0.9/0.66, depth 0.034) set R*0.1 low with an inner raised panel and badge; wood wheels: alu spokes (was chrome, read black) with 4 drilled holes each, small boss r 0.034 with horn push and badge. _roof: A-pillar profile rrect(0.044, 0.016) turned -sd*0.45 rad toward the cabin and moved 0.035-0.045 out; B-pillar a flat rrect(0.05, 0.022) sweep instead of a tube. _cage: window net = 6 vertical and 5 horizontal rubber straps (was a grille quad, moire on phones); head pad at eye.z + 0.2 (was - 0.1, in the forward view).
69. **Cockpit view and hands** (update 109, live; Jesse: tighten the cockpit fov, hard to see outside the windshield; hands should rotate with the wheel): camera_rig mode 4 fov 48 + 3 at 300 km/h (was 56 + 4); eye_xf pitch -8.5 deg (was -9). cockpit_driver.gd: _h0 = each hand bone's skeleton-space basis after IK on a straight wheel (_straight_hands, once); each tick after IK the hand bone is set to Basis(wheel axis, clamp(ang, -1.9, 1.9)) * _h0, the same turn grip_points gives the grips. tools/cockpit_shot.gd eye fov 48.
70. **Rename to ATR Motorsport** (update 110, live; Jesse: "New name, logo, and art/loading screen", ATR = All Things Racing): assets/ui/atr_keyart.png (his key art, 1672x772, rows 40-812 so the logo clears the top on 19.5:9) replaces apexgt_splash.png in project.godot boot_splash, boot.tscn, menu.gd _title and race.gd _show_loading; assets/ui/atr_logo.png (his logo cut to its alpha box, 640x210, mipmaps on) replaces apexgt_logo_small.png in the menu header (188x62) and photo_fx.stamp_logo; track_builder start gantry: two Sprite3D logos either side of the lamps (width min(3.6, span/2 - 2.6), none under 1.2 m) instead of the Label3D APEX GT. Gallery folders Pictures/ATR Motorsport and Movies/ATR Motorsport, files ATR_<stamp>. game.gd CODE_TAG stays APEXGT1 for old backup codes. New APK 0.3.0 (version code 110, boot.gd BUILD 110): app label ATR Motorsport, new adaptive icon (key art car + ATR mark), same package com.jessenorthup.apexline. OTA packs stay patches against the APK build 9 base with min_apk 9, so they apply to both APKs (boot.gd only loads a pack newer than its own BUILD).
71. **Steering wheel and vibration** (update 111, live; Jesse: "add a virtual steering wheel on the left side as a control option", vibration for kerbs, trading paint and crashes, light vibration for sliding or drifting): settings.controls "wheel" (buttons/tilt/wheel), settings.wheel_sens 0.5..2 (full lock at 120°/sens), settings.haptics_level 1..3 (Light/Medium/Strong, amplitude 0.4/0.7/1.0; haptics false = Off). hud.gd: pad "wheel" (PAD_DEFAULTS 20,-290 270x270, round hit test radius+18; nitrous moves to 304,-128 beside it), _turn_wheel adds the change in the thumb's angle round the centre (ignored inside 13% of the radius), springs back at 9 rad/s in _process when let go, steer_input deadzone 0.03 and pow 1.15, draw_wheel (rim, quarter-to-three grips, twelve o'clock stripe, three spokes, hub, accent arc for the turn). scripts/haptics.gd (race.haptics): hit() crash >= 0.35 (140..322 ms full), car contact "paint", wall "hit"; tick() while racing: kerb rattle every 1.8/v s (0.05..0.12), barrier scrape every 0.06 s, slide/drift (max of skid and drift*1.4 over 0.22) 14..26 ms soft pulses; rumbles wait while a hit buzzes; tap() for touch buttons. APK build 9 already has permissions/vibrate. tools/test_haptics.gd, test_save wheel checks.
72. **Rain races stay smooth** (update 112, live; Jesse: performance struggles a lot in rain, swiping to the app switcher and back fixes it for a moment): game.gd apply_settings max_physics_steps_per_frame = ceil(120/30) = 4 (was + 1 = 5; APEX_MAXSTEPS adds steps for tests). With 5, a phone near budget fell into a stable 20 fps state: a long frame -> 5 steps -> misses the 33.3 ms refresh -> 50 ms delta -> wants 6, capped 5 -> again; the focus-out pause reset it. race_fx.update_car_fx(c, cam): spray emits only within 70 m of the camera, amount_ratio snapped to 0.05 and set only on change. race.gd _dyn_res: physics ticks in the cpu estimate capped at max steps. Test hooks APEX_BURN (ms per physics step), APEX_VSYNC (hold frames to a refresh), APEX_HICCUP, APEX_NORAIN, APEX_NOSPRAY; APEX_FPSLOG prints WALLMS in 10 bins and GPUMS at the end. Old City 3 laps, 8 cars, BURN 4.6 + VSYNC 16.667: wet 46 ms -> 33.8 ms per frame, dry 46 -> 33.8; game logic headless wet = dry (9.2 ms, flat over the race); identical race results.
73. **Launch revs, engine shake, per-car launch zones** (update 113, live; Jesse: "The engine revving in the beginning is kind of weak. Especially on drag races. Cars have no vibration movement. Also, every speedometer for every car has the same green perfect takeoff zone."): car_audio.gd: on the line on = max(throttle_eff, engine_load) (engine_load = _rev_in while prestart; throttle_eff was 0, so the decel loop played); _line(): line_lift 3.5 dB scaled by revs (drag_mode sets 6.0), launch lift line_lift+1.5 fading over 3 s, limiter hit at 0.94 of redline sets car.limiter 0.07 and 55% backfire (0.6 s gap) on barky engines, launch bark backfire / anti_lag_01 on turbo when revs > 0.4. Player engine loops on bus "Engine" (EQ6 +2 dB 100 Hz, +4.5 dB 320 Hz, +2 dB 1 kHz; compressor -18 dB, 3.5:1, +2 dB). car.gd prestart rise rate by sound (race 1.4 .. truck 0.9 span/s, others 1.15), fall 0.8. Perf.launch_zone(spec)/launch_over(spec): over = first-gear pull at 0.6 redline / (tire_mu * mass * g * driven share with transfer); c = 0.63 - 0.08 ln(over) + 0.3 (peak_frac - 0.78) - 0.12 (torque_flat - 0.4) + 0.05 turbo + 0.03 AWD - 0.02 FWD + 0.02 race, clamp 0.42..0.74; width 0.17 + 0.08 (flat - 0.4) - 0.025 ln(over)+, -0.015 race, clamp 0.12..0.22; zone (c - 0.45w, min(c + 0.55w, 0.86)); EV c = 0.52 - 0.06 ln(over), w 0.18. car caches _zone. Perfect launch launch_mul = 1.15 * clamp(1.25/over, 0.6, 1); EV _launch_rpm 0. car._engine_shake(): SHAKE table per sound (idle rock deg, lope, twist deg, buzz deg, Hz), fade by speed (12 m/s) and grounded, twist on a spring (k 140, c 9) driven by load and rpm rate, longitudinal roll (FWD pitch 0.6); model.transform = lean * shake_xf; camera_rig cockpit applies shake_undo(0.7). haptics.line()/launch() from race.gd (lights phase, _go). tools/test_shake.gd (muscle idle 0.6, stab 2.1 deg; race car 0.17/0.64; EV 0; 0.3 us per car), test_launch 7 cars + zone ranges, test_haptics line checks.
74. **Helmet cam** (update 114, live; Jesse: a black line on the lower windshield and the left mirror; make the cockpit a helmet cam, the helmet's outline round the screen and everything but the windshield/road slightly blurred): scripts/helmet_cam.gd, a CanvasLayer (layer 0, under the HUD) with a full-rect canvas_item shader: superellipse opening (power 3, r = (aspect, 1.1), brow drop 0.08), rubber seal band, dark liner with a stitched seam, edge shade, dimmed at night; no screen read. camera_rig.gd makes it on first cockpit use, shows it only while the cockpit is live, sways it with the head (-sway.x, sway.y)*0.6, and sets attributes = CameraAttributesPractical near DOF (distance 1.3, transition 1.1, amount 0.06 Medium / 0.08 High; none on Low or with APEX_NOBLUR). A screen-texture blur cost 22-26 ms GPU on the test box and was dropped; DOF measured about the same as none (~6.5 ms). The rear-view mirror is softened too. cockpit.gd: wiper arms visible only while wiping or off their park angle; dash demister box removed; _cut: whole door mirrors kept (_door_mirror: all three vertices outside hw+0.03, under belt+0.32, cz-0.35..cz+0.55) and triangles with a corner above belt-0.08 inside the doors (|x-cx| < hw-0.04, z0..z1) cut (the body's door top reaching in from the wing showed as a dark wedge by the mirror); glass_pts keeps the windscreen corners.
75. **Race screen pictures** (update 115, live; Jesse: give each Race screen tile a picture "to accompany the name for more appeal"): menu.gd TILE_H 284 (was 216), TILE_PIC_H 112; _tile_pic(id, col) is a ColorRect with TILE_PIC_SHADER (cover-crop of assets/ui/modes/<id>.jpg by size/pic_size, top corners rounded to the card radius, foot fades to transparent over the bottom 38% so the card colour shows through in every button state; no picture = a band of the tile colour). Stripe moved to the picture foot, name 30 px, text below the picture. Pictures from race.gd test hook APEX_PAUSESHOT=tile (photo mode, bare, free cam per APEX_TILECAM view) on lavapipe: career neon night Car_101, series marina dusk RaceCar_054 pack from behind, drag drag_S_2 Car_157 with smoke, drift drift_B_1 Car_249 (driftbot, forced smoke), quick corniche day Car_091; cropped to 600x260, contrast 1.12, saturation 1.08, 8% wash of the tile colour, soft vignette (about 30 KB each, imported lossy 0.85). A future mode tile picks up assets/ui/modes/<id>.jpg by its id. Update 118: rally.jpg from pinewood tt day Car_264, front three-quarter with dust (same grade, wash d9a441); update 120 re-shot it on the reworked stage (52 s); update 123 re-shot it on the rough build 122 road (70 s, car leaning on the rutted crown, dust behind). The AI leaves the road at the tight boulder bends, so no boulder made the frame.
76. **Rally** (update 116, live; Jesse: "I want to add a new discipline - rally races. This is going to require alot. But I love rally and would love a fun rally track."): game.gd RALLY_IDS ["pinewood"] (routes, kept out of ROUTE_IDS so quick race lists them apart), RALLY_TIERS D..S of 4 events [track, time, weather, name] on pinewood/pinewood_r, RALLY_PAY, RALLY_DRIVERS (12 made-up names), save.rally {id: {medal, best, wins}}, rally_events/rally_state/rally_tier_open (3 medals in the tier below)/rally_rivals (8 seeded [name, car] that can reach the class)/start_rally (mode tt, cfg.rally, return page rally)/rally_result (medal step pay like drift). Track: tools/gen_routes.py route pinewood (theme forest, width 8.5, surface gravel, 4400 m, splits 2160/3420, timber bridge over water 2330-2440, five jumps at 955/1350/1635/3060/3950 m) -> data/tracks/pinewood(_r).json. track_data.gd surface/gravel/grip (GRAVEL_GRIP 0.74)/jumps; track_builder.gd forest theme with gravel road, verge and soft banks (_banks), no sponsor boards on gravel; shaders.gd GRAVEL and VERGE. car.gd surface 4 = gravel_grip with GRAVEL_SLIDE 0.95 corner grip falloff and GRAVEL_ROLL rolling drag (launch code untouched); race.gd _rally_setup on gravel (ride +0.05, cog +0.04, travel +0.07, springs x0.82, damping x1.1, downforce x0.85); ai_driver build_profile mu x track.grip. Times: AI ideal profile of your car x RALLY_BASE 1.045 x 1.15/1.085/1.035 for bronze/silver/gold = rival P6/P3/P1, the other rivals spread between (scripts/rally_mode.gd). rally_mode.gd: split(k) HUD message with stage place and gap; pace notes from the flattened centre line (bends > 1/320 m^-1 merged over lulls up to 6 samples, grade by radius <25:1 <38:2 <55:3 <80:4 <125:5 else 6, hairpin r < 20 and > 110 deg, square 70-112 deg r < 32 length < 62, long/tightens/opens), jumps/crests/bridge/finish; top-centre card with arrow and "50 then Left 4"/"into Right 3"; co-driver voice from assets/voice/codriver (26 words, tools/render_codriver.py, Kokoro bm_george 1.3x), silent in autopilot unless APEX_VOICE; dust GPUParticles3D on the player, local to the car, from the outside of the rear tyres, fewer on Low and a third in the wet. car_audio.gd gravel_roll_loop on gravel stages, tyre squeal x(1 - 0.85 on_gravel); skidmarks.gd brown ruts on gravel. menu.gd Rally tile (Race screen; picture from assets/ui/modes/rally.jpg when there is one, else the colour band), _page_rally tiers and rows, _rally_modal. Autopilot D-class Halden Spectre: forward 218.7 s (P6, bronze), reverse 215.8 s (P5); no respawns. Test hooks APEX_NOTES, APEX_VOICE, APEX_MENU_SHOTS rallyrun:<event id>.
77. **Stunt Park** (update 117, live; Jesse: "create a test drive course called "stunt park".... this stunt park should have ramps and platforms. A mega ramp and an "only up" style ramp and platform course"): track "stuntpark" registered in game.gd beside dragway (outside TRACK_IDS, so no lap lists), game.start_stunt() = start_test("stuntpark"); Variants.NATIVE stuntpark day. data/tracks/stuntpark.json (tools/gen_stuntpark.py): rounded-rectangle perimeter road 380 x 640 m, R 60, width 16, flat ground. track_builder THEMES.stuntpark has open_in: build() then skips trees, lamps, landmarks, sponsors and crowd, and _walls/_buildings skip inner_side() (the side facing the centroid by vote), leaving the lot open. scripts/stunt_park.gd (race.stunt, built after builder.build): all geometry batched into one ArrayMesh with vertex colours (Toon.std, cull off) and one StaticBody3D (layer 1, surface 0, friction 0.6) with a ConcavePolygonShape3D (backface collision); helpers _quad, _box, _smooth (Catmull-Rom profile), _strip (driving strip along a profile: solid to the ground or a deck on legs, rails, edge stripes, lip band), _disk (floating platform). Pad fan to the road centre line at y -0.03. Mega ramp: access x -150 from z 40 north to 30 m, deck x -162..-96 z -292..-250 with rails, roll-in/kicker x -112 south (lip 12.3 m at s 103), gap 20 m, landing s 123..226. Only Up: CLIMB_C (100,0,-140), R 52 (+-4 m wobble, seed 113), 45 deg per step from 114 deg, STEPS (ramp, narrow, jump, steep, split, beam) with RISE 3.5/3/2/5/3/2 (54 m), platforms r 7.5, checkpoints 4/8/12/16 r 9 green with gold-on-touch flags, summit r 11 gold; connectors from rim to rim (jump: lip 0.6 m over the next platform, 5 m gap). Jump lanes x -40/-80/-120 kickers at z 150 (lip 14-22 deg), landings rising from the ground to a knuckle; table tops x 0; plaza box (105,2,180) 70x4x60, tier 2 (123,7,190), drop kicker lip 11.2 m at z 205 onto a landing from 6 m. race.gd: player placed at stunt.start_xf, intro goes straight to _go() (no lights), _lap_logic and wrong-way off, can_reset() always while racing, _reset_player -> stunt.reset_pose (last flag near the climb, else ray down and upright, else start), stunt.step each physics step (air time from 4 wheels off at > 6 m/s to 0.12 s on 2+ wheels, shown when > 0.8 s; platform contact for checkpoints/summit with Sfx), stunt.build_hud (top-left panel, Mega ramp/Climb/Start buttons), top_left/timing/map hidden. Loading screen says Free drive. menu.gd: Stunt Park button in the garage row (all tabs) and a primary button atop _test_drive_pick. Test hooks APEX_STUNT=mega|climb|jumps|view (+APEX_STUNT_LOG): slowest test car makes all 18 climb steps, mega 2.2 s / 55 m upright, all lanes land upright.
78. **Rally stage rework, dirt feel, reset** (update 119, live; Jesse: "I would like it to be a real rally track and we need better background detail. It looks lackluster compared to the others and the terrain is boring and flat", "Also I flipped over and the reset button didnt work", "Also the dirt needs to feel like dirt. It should feel more slidey and bumpy then asphalt"): tools/gen_routes.py pinewood: new elev (26 -> 72 m ridge at 1770, switchbacks down to the bridge at 10 m 2330-2440, up to ~51 at 3600, 33 at the finish), side=[(s, cross slope, crown)], terrain=dict(seed 7, hills 46, rim 40, creek (2385, -2.4)); terrain_ground(): near-road IDW height + cross slope fading exp(-(d/110)^2), far = region IDW + waves() hills + rim, blur 2.5 cells, 1.4 m lumps, creek gorge carved along a meandering line through the bridge, road corridor flat to half+9.5 then cut 0.95 / fill 0.8; margin 560 m. scripts/stage_dressing.gd (gravel stages, from track_builder.build): road-distance mask on the ground grid; forest of home-made pines (~49 tris), birches, snags in 160 m batches drawn to NEAR_END [110,160,210] m by quality, far cones (6 tris) of every kind in 480 m batches from near_end-30 to FAR_END [800,1050,1300]; density [0.55,0.8,1.0], thick 7-70 m from the road, patchwork beyond; Rock_* bedded in cuttings (rise > 1.6 m) and 520 boulders/scrub; timber fence posts+rails where the ground drops > 2.2 m at 9 m; chevron boards (shader) on the outside of bends tighter than 1/32 m^-1; spectator points (jumps, bends tighter than 1/22, checkpoints, 60 m apart) with stakes + striped tape 3.2 m off both edges +-28 m, a tent and a flag; log piles at a "sawmill" mark. crowd.gd on gravel: busy only near spots (own side 1.0, other 0.55) and the start, three rows 4.3+ m out on ground_h. track_builder: forest theme sun (24, 115) warmer, fog_d 0.0013, darker ground, tree_gap 24, park 0, "pines" mark 160 hero trees; shaders GROUND uniform wild: needle litter, earth on slopes > 0.12, rock with strata on > 0.3, height tint. Pinewood High: 85k trees, build 2.9 s; draws 230-530 (Old City 300-680), prims 250-400k. Dirt: GRAVEL_GRIP 0.66 (was 0.74), GRAVEL_PEAK 1.45 (slip peak wider on gravel: sy, sx and slope over k_peak*peak_g), corner_k gravel factor (1 - on_gravel), steer assist and ai_driver peak x lerp(1, GRAVEL_PEAK, on_gravel); car._gravel_bump(p) adds washboard, lumps and stones (GRAVEL_BUMP 0.024, GRAVEL_STONE 0.009) to w.comp on surface 4; car.rough from comp rate; camera_rig shake + rough*on_gravel; haptics gravel rumble (on_gravel > 0.4, v > 4, rough > 0.08). RALLY_BASE 1.135 (was 1.045): autopilot Halden Spectre forward 4:06.8 P6, reverse 4:06.7 P6, no respawns. Reset: the HUD reset button is read in hud._input (ScreenTouch, any finger; a Button only heard the first finger, so with a thumb on the throttle the tap never came); race._reset_player sets _reset_req and _do_reset runs on the next physics step (a pose set between steps didn't stick on a car on its roof); _good_idx = last sample upright, moving, on the road and 45 m clear of jumps (_safe_spot); reset to it if within 120 m behind, else idx-3 stepping back to a safe spot, lateral clamped half-1.5, lift 0.6; auto reset after 3 s on the roof (up < 0.25) or, on a stage, 4 s stranded more than 14 m off the road under 4 m/s; can_reset always on a stage (1.2 s cooldown), _stuck_t decays instead of zeroing; Stunt Park keeps its own reset pose. Test hook APEX_FLIPT=<t>[,tap|auto].
79. **Helmet cam, second pass** (update 121, live; Jesse after 114 on his phone: cockpit view unusable, the only blur should be in the car, the road crystal clear; the helmet cam should turn like a head, slightly left into a left turn and right into a right, especially when drifting): 114's near DOF blurred the whole frame on the phone's Mobile renderer (the test box had run Forward+ on llvmpipe; check the cockpit with --rendering-method mobile). Now cockpit.gd CABIN_LAYER (1 << 15): set_soft(true) moves every cockpit GeometryInstance3D to it except Glass, MirrorFace and shadow-only meshes; the mirror's glass is its own mesh (MirrorFace, layer 1) and a MirrorHole quad on the cabin layer (unshaded blend_sub, ALBEDO 1, ALPHA 1, depth_draw_always, render_priority max) clears the cabin picture in front of it. camera_rig.gd _make_cabin (quality > 0, not APEX_NOBLUR): SubViewport CabinView (transparent, no MSAA, positional atlas 0, size = screen * 0.5 * scaling_3d_scale), Camera3D cull_mask CABIN_LAYER, far 4, environment = the world's duplicated with clear background and no glow/fog/SSAO/SSR; main camera cull_mask drops CABIN_LAYER; _cabin_follow copies transform, fov, near and offsets each frame; lights: a CabinSun DirectionalLight3D child of the sun (layers and light_cull_mask CABIN_LAYER, energy * 0.45 for the roof's shade, no shadow: a second sun shadow pass was the costly part) and the cabin lamp gets CABIN_LAYER. helmet_cam.gd: CABIN canvas shader (premultiplied blend, five bilinear taps at 1.5 texels, colour clamped to alpha) under the helmet; helmet opening r = (aspect * 1.1, 1.22), seal 0.955..1.03, shade 0.28 from f 0.8. Head look: head_yaw eases (3.5/s) to clamp(travel * 0.6 + yaw_rate * 0.25, +-0.4) rad, travel = atan2(-lv.x, -lv.z) in the car's frame, faded in from 3 to 9 m/s, applied as a turn about the neck (eye swings round a point 8 cm behind). DOF attributes removed.
80. **Rally rough road** (update 122, live; Jesse after 119: "now the car vibrates as if suspension just isnt a thing. And the dirt terrain just doesnt look natural. Its perfectly flat with no wedge style turns or track pivots or rocks etc. The fun of rally is the risk. Going fast over unpredictable terrain and sliding around corners"): new scripts/stage_road.gd gives gravel routes a height field across the road (9 columns, 1 m rows): crown and edge windrows, off-camber and banked sections from the smoothed curvature, berms on the outside of bends, low-frequency swells (calm near jumps, the bridge, start and finish, gentler in bends), potholes; track_builder._stage_road builds the road, ditch rows and verge ribbons from it and writes per-vertex colour (dip, crest) that the GRAVEL shader darkens and lightens, with rain puddles in hollows. car.gd's made-up gravel comp ripple (_gravel_bump) is gone; rough comes from real spring movement and camera_rig's gravel shake is down to 0.004. race._rally_setup: ride +0.07, cog +0.05, travel +0.11, springs x0.7, damping x1.3. stage_dressing._edge_rocks: boulders (rad 0.6-1.0) on the inside of tight bends, colliders on layer 2 (cars hit them, wheel rays don't climb them). ai_driver: STAGE_BUMPS 0.82 on gravel, CREST_GRIP 0.55 caps speed over jumps in bends; race.RALLY_BASE 1.135 -> 1.025. Autopilot P6 both ways (about 239-241 s, no respawns or spins).
