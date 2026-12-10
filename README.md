# APEXLINE — street circuit racing simulator (Godot 4.4, Android)

Mobile racing sim built in Godot 4.4.1 (Mobile renderer, Jolt physics), landscape, touch controls.

## What's in it
- **351 cars** from the Lowpoly Vehicle Mega Pack (road cars and race cars), each with its own
  physical spec: mass, power and torque curve, gearbox, drivetrain (FWD/RWD/AWD), differential,
  weight distribution, CoG height, tyre grip and stiffness, brakes and bias, spring rates, anti-roll
  bars and aero. Rated with a PI number into classes D, C, B, A, S, R.
- **6 street circuits** traced from real layouts (Monaco, Marina Bay, Baku, Las Vegas, Jeddah,
  Albert Park; data: bacinger/f1-circuits, MIT), each also run in reverse = 12 layouts, built at
  runtime with walls, catch fencing, city blocks, trees, lamps, grandstands, a start gantry with
  working lights, water and per-track lighting.
- **Physics** (`scripts/car.gd`), **AI** (`scripts/ai_driver.gd`), **career** (`scripts/game.gd`).

## Layout
- `scenes/` boot, menu, race. `boot.gd` loads an OTA pack, then creates the Game/Sfx/Ota nodes.
- `scripts/` game code. `data/cars.json` (rated roster), `data/tracks/*.json` (circuits).
- `assets/` cars (glTF, wheels named Wheel_FL/FR/RL/RR, car faces -Z), thumbs, props, sfx, fonts.
- `tools/` pipeline: `gen_tracks.py`, `gen_cars.py`, `rate_cars.gd`, `thumbs.gd`, physics tests.

## Build (headless Linux)
1. Godot 4.4.1 + export templates.
2. Editor settings need an Android SDK path; a stub with `platform-tools/adb` and
   `build-tools/35.0.0/apksigner` is enough because the export is unsigned.
3. `godot --headless --path . --import` then
   `godot --headless --path . --export-release Android build/APEXLINE-unsigned.apk`
4. Sign the APK (uber-apk-signer). The signing key is not stored in this repo.

## Over-the-air updates
The app checks `https://github.com/jessenorthup24-cloud/racing-sim-updates/releases/latest/download/manifest.json`
on launch. Manifest: `{"build": N, "pck": "<url of game.pck>", "notes": "...", "min_apk": 1}`.
Updates are patch packs holding only the files changed since the installed APK:
1. Check out the tag of the APK build (`apk-build-2` = APK 0.1.1) and export the base:
   `godot --headless --path . --export-pack Android base.pck`
2. Back on the new code, bump `data/build.json`, then
   `godot --headless --path . --export-patch Android game.pck --patches base.pck`
3. Make a release `build-N` in jessenorthup24-cloud/racing-sim-updates with `game.pck` and
   `manifest.json` (`min_apk` = the APK build the patch was made against).
The app downloads it in the background and applies it on the next launch. `boot.gd` is not
updatable this way; a new APK (new base tag) is needed for engine, permission or boot changes.

## Testing
`APEX_SCENE=res://scenes/race.tscn APEX_TEST=1 APEX_TRACK=riviera APEX_LAPS=2 APEX_FIELD=7 godot --headless --path . --fixed-fps 60`
runs an AI-only race and prints the classification.
