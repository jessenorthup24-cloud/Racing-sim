# Apex GT — street circuit racing simulator (Godot 4.4, Android)

Mobile racing sim built in Godot 4.4.1 (Mobile renderer, Jolt physics), landscape, touch controls.

## What's in it
- **342 cars** from the Lowpoly Vehicle Mega Pack (road cars and race cars; the formula cars were
  removed in build 6 and owners refunded from `data/retired.json`), each with its own
  physical spec: mass, power and torque curve, gearbox, drivetrain (FWD/RWD/AWD), differential,
  weight distribution, CoG height, tyre grip and stiffness, brakes and bias, spring rates, anti-roll
  bars and aero. Rated with a PI number into classes D, C, B, A, S, R.
- **6 street circuits** traced from real layouts (Monaco, Marina Bay, Baku, Las Vegas, Jeddah,
  Albert Park; data: bacinger/f1-circuits, MIT), each also run in reverse = 12 layouts, built at
  runtime with walls, catch fencing, city blocks, trees, lamps, grandstands, a start gantry with
  working lights, water and per-track lighting.
- **Physics** (`scripts/car.gd`), **AI** (`scripts/ai_driver.gd`), **career** (`scripts/game.gd`).
- **Weather**: wet races (grip x0.8, slippery kerbs, rain, spray, wet tarmac) on chosen events,
  some dailies and as a Quick race option. **Slipstream** between all cars (`race_fx.gd`).
- **Progression**: race bonuses (clean race, fastest lap, places gained), driver XP and levels
  with cash rewards, 34 career goals, time-trial ghosts per circuit and class (`ghost.gd`).
- **Rewind** (`rewind.gd`): the last 10 s of every car, the clock and the race state are kept;
  three rewinds of 5 s per race, each taking 15% off that race's credits. Not in time trials.
- **Replays and photo mode** (`replay.gd`): every car recorded at 20 Hz; TV, chase and orbit
  cameras, speed, scrubbing, any car; photo mode hides the interface.
- **Paint** (`car_paint.gd`, `data/paint_keys.json` from `tools/paint_keys.py`): each car's body
  colour family is found from its model; a respray shader recolours those texels with 15 colours
  and gloss, metallic or matte finishes.
- **Tyres and pit stops**: Endurance events (and races of 5+ laps) wear tyres (up to 18% grip
  lost); a pit stop at the line (pit lane limit, ~4 s stop, cars pass through each other) fits
  new ones. AI pick their own stop lap.
- **Controllers**: stick and triggers drive; menus navigate with focus rings, B goes back.
  Touch controls have size, opacity and left-handed options.
- **Saves** (`game.gd`): written to `save.tmp.json`, read back, then swapped in with the previous
  save kept as `save.bak.json`; loading falls back to the temp copy, then the backup, and keeps
  an unreadable file as `save.damaged.json`. Every field is type- and range-checked on load.
  Saved on every purchase/result and whenever the app goes to the background. Settings can copy
  the whole save as a backup code (gzip + base64 + checksum) and restore it; Android auto backup
  is on in the export.

## Layout
- `scenes/` boot, menu, race. `boot.gd` loads an OTA pack, then creates the Game/Sfx/Ota nodes.
- `scripts/` game code. `data/cars.json` (rated roster), `data/tracks/*.json` (circuits).
- `assets/` cars (glTF, wheels named Wheel_FL/FR/RL/RR, car faces -Z), thumbs, props, sfx, fonts.
- `tools/` pipeline: `gen_tracks.py`, `gen_cars.py`, `rate_cars.gd`, `thumbs.gd`, physics tests.
  `wheel_axes.py <repo>` fits each wheel mesh's true axle and hub (the pack poses many front
  wheels pre-steered) into `cars.json` `axles`; rerun it after `gen_cars.py`.
  `wheel_anim.gd` renders side-on frames of a spinning wheel (`CAR=<id>`).

## Build (headless Linux)
1. Godot 4.4.1 + export templates.
2. Editor settings need an Android SDK path; a stub with `platform-tools/adb` and
   `build-tools/35.0.0/apksigner` is enough because the export is unsigned.
3. `godot --headless --path . --import` then
   `godot --headless --path . --export-release Android build/ApexGT-unsigned.apk`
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
runs an AI-only race and prints the classification. Add `APEX_WEATHER=wet`, `APEX_MODE=tt`,
or `APEX_RESULTS=1` (with a display) to render the real results screen to /tmp/results.png.
`tools/test_career.gd` checks every event type's payout and bookkeeping, `tools/ui_crawl.gd` presses
every control on every menu page, `tools/test_champ_ui.gd` (with `APEX_UI_TEST=1`) retires from a
real championship round, and `APEX_UI_TEST=1` in a test race drives the in-race controls.
`python3 tools/career_sim.py` models a whole career (time and money per class).
`godot --headless --path . -s tools/test_save.gd` runs the save/load tests (round trip,
interrupted writes, damaged and old files) and restores any existing save afterwards.
