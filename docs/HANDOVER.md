# ATR Motorsport: handover

Start here in a new session, then read docs/NEXT_STEPS.md (open work) and docs/GAME_MAP.md
(every mode and system, with a numbered change log at the end). README.md lists every build.
The point to point routes were planned in docs/POINT_TO_POINT_PLAN.md.

## Where things live

- Game source: github.com/jessenorthup24-cloud/Racing-sim. Builds 142 to 160 live on branch
  claude/graphics; main is still at build 141 (builds 133 to 141 were merged on 2026-12-15).
  Work on claude/graphics (or a session branch off it) and merge into main only when Jesse says.
  Check data/build.json on claude/graphics against the manifest's build before starting.
- Update packs: github.com/jessenorthup24-cloud/racing-sim-updates. The phone reads
  `manifest.json` there and downloads `packs/build-N.pck`; a card in the menu offers Download and
  Restart now.
- Godot 4.4.1 stable with the 4.4.1 Android export templates. Mobile renderer, Jolt physics at
  120 Hz, landscape 1280x720.
- Several sessions have shipped updates. Before shipping, check data/build.json and the
  manifest for the next free build number.

## Shipping

- Updates go out as OTA patch packs (`godot --export-patch Android ... --patches <base pack>`),
  with the base pack exported from the commit of the APK the pack patches. The racing-sim-updates
  README lists each APK and its source commit.
- The signing key is not in the repo (keystore fields in export_presets.cfg are empty). APK 0.3.0
  (ATR Motorsport) is signed with the key Jesse asked for on 2026-12-13, kept in the project
  files at .signing/atr-release.p12 (password in .signing/atr-release.pass). Don't make another
  key, and don't change scripts/boot.gd (the OTA loader inside the APK) without a new APK that
  Jesse installs.
- The 0.2.0 base pack is cached at /mnt/project-files/atr/base-0.2.0.pck (exported from 72828f0;
  the clone is shallow, so `git fetch --depth 1 origin <sha>` before exporting it again).
- Check the pack loads on the base pack ("OTA pack loaded: build N") before pushing the manifest:
  copy it to user://ota/game.pck with game.json {"build": N} and run `godot --headless
  --main-pack base.pck`. After pushing, check the manifest and the pack's sha256 from a fresh
  git clone of racing-sim-updates (raw URLs are cached).
- Size limit: GitHub refuses any file over 100 MiB, and every pack holds all files changed since
  the 0.2.0 base, so packs only grow (build 160 is 96.8 MiB). The next big build will not fit:
  host the pack as a GitHub release asset (2 GB limit) or ship a new APK whose base pack holds
  today's files. Big data should be stored compressed (the off-road map bins are deflated by
  tools/pack_offroad_bins.py; baked meshes are saved with ResourceSaver.FLAG_COMPRESS).
- Add a README bullet and a GAME_MAP item for every build.

## Testing

- `godot --headless --path . -s tools/test_save.gd`, plus test_series, test_career, test_champ,
  test_drag, test_drift_mode and the other tools/test_*.gd.
- Menu crawl: `APEX_NOMUSIC=1 godot --headless --path . -s tools/ui_crawl.gd` must end
  "CRAWL DONE" with no SCRIPT ERROR.
- Headless race: `APEX_NOMUSIC=1 APEX_SCENE=res://scenes/race.tscn APEX_TEST=1 APEX_TRACK=riviera
  APEX_CAR=Car_155 APEX_LAPS=1 godot --headless --path . --fixed-fps 60`. APEX_DRAG=drag_B_2 runs a
  drag event, APEX_MODE=tt a time trial.
- Screenshots: xvfb with `--rendering-driver vulkan --rendering-method mobile --resolution
  1280x720` and APEX_MENU_SHOTS="garage,dealer,tap:Info" (writes /tmp/menu) or APEX_SHOTS.
- Tests write to the dev save in ~/.local/share/godot/app_userdata/; keep a copy and put it back.
- Shot hooks: APEX_OWN=Car_067,Car_158 gives cars (they park in the garage bays), APEX_SET=
  controls=tilt,camera=4 sets settings for menu shots, APEX_CAMS=0,4 switches race camera per shot,
  APEX_CONTROLS=tilt with APEX_TILT_DEG=20 fakes the phone's tilt in a race (horizon tilt).
- Run the test scripts one at a time: they share user://save.json.
- Freeway: APEX_MODE=freeway APEX_TRACK=freeway with APEX_FWBOT, APEX_COPS=chase (GAME_MAP 107).
- Off-Road Playground: APEX_MODE=test APEX_TRACK=offroad APEX_CAR=Off_Trailhound with
  APEX_OFFROAD=<place> (start place), APEX_OFFROAD_DRIVE="x,z;x,z" (autopilot, logs "DRIVE t"),
  APEX_OFFROAD_TOUR=4 (rendered: visits all 12 places, logs triangle counts, saves
  /tmp/shots/or_<place>.png; about 8 minutes under xvfb). APEX_OFFROAD_LOW=1 / APEX_OFFROAD_LOCK=1
  start in 4LO / with the diffs locked, APEX_OFFROAD_DROP="t:h:v" drops the car from h metres at v m/s
  (APEX_DROP_TRACE=1 logs it), APEX_OFFROAD_SHOTS="t1,t2" saves /tmp/shots/drive_NNN.png during a drive.
  tools/test_crawl.gd drives a crawler up
  a ramp or over rocks. Under xvfb the fps is meaningless (software Vulkan); compare draws/prims.
- Race board shot: APEX_MENU_SHOTS=race.
- Performance: APEX_PERFLOG=<secs> prints PERF (fps, process, physics, nodes, draws), PERFSTEP (ms per physics step by script and "server") and PERFRND (render CPU/GPU, objects, draw calls, shadow pass); APEX_PERFCLS=1 adds node class counts. Use APEX_FIELD=0 on Freeway (otherwise 7 AI cars spawn). APEX_FWWRONG=1 drives the freeway bot against traffic, APEX_COPS=hold restarts chases, APEX_FWWRECK=<sec> forces wrecks, APEX_PACETEST=<sec> forces one screen reset. Rendered runs use the saved quality (APEX_SET only works from the menu); APEX_TIME=night.

## Data made by tools (rerun after changing cars or scripts/perf.gd)

- data/cars.json: tools/gen_cars.py; rarity: tools/rarity.py.
- data/car_tags.json (strongest stat tags): tools/gen_car_tags.gd.
- data/drag_rivals.json (drag rivals matched by quarter mile time): tools/gen_drag_rivals.gd.
- data/drift_targets.json: tools/calib_drift.gd.
- Routes: tools/gen_routes.py. Circuits: tools/gen_tracks.py. Music: tools/music.
- Freeway Loop: tools/gen_freeway.py -> data/tracks/freeway.json.
- Off-road crawlers: tools/offroad_export.py (Blender, from Jesse's Trucks Buses.blend, and his
  Cars.blend with the `cars` argument, build 161) and
  tools/offroad_cars.py (cars.json entries).
- Off-Road Playground: tools/gen_offroad.py -> data/offroad (runs pack_offroad_bins.py at the
  end); plants and rocks: tools/bake_offroad_props.gd -> assets/props/offroad.
- Playground flags: tools/gen_offroad_flags.py -> data/offroad/flags.json.

## Asset licences

- Quaternius Ultimate Nature Pack: CC0, free to use.
- Stylized Nature Pack Free: its licence says not to resell or share the files themselves. Only
  meshes baked from it (assets/props/offroad/*.res) go in the repo, never its own FBX or
  textures. The packs Jesse sent are not in the repo; unpack them outside it to re-bake.

## Jesse's rules for the game

- He plays on a Samsung Galaxy S24 Ultra. A steady 30 fps comes first; the game is locked at 30
  with no 60 option.
- Handling stays Forza Horizon-like: grippy and readable, brake and turn.
- No F1 or open-wheel cars. No fortune-telling, seances or other occult content.
- Original modes and content, not copies of other games.
- Repairs cost at most 12% of the car's value.
- No forced or scripted AI rules; rivals recover on their own. No marshals.
- Music is EDM and hip hop only. Dee's radio voice is Kokoro Emma.
- Nitrous is a small 3 to 4 second boost, not game breaking: two uses per race refilling over
  time, one use in drag races, no checkpoint refills.
- A controller on Android hides the touch controls until it disconnects.
- He likes small updates shipped one at a time, each reported in plain words.

## Notes from updates 96 to 99

- PI rates lap pace. Two cars with the same PI can be a second apart over a quarter mile, so drag
  rivals are matched by quarter mile time (Perf.drag_et) and cards show both times.
- Car tags show each car's strongest stat for its class against cars of the same PI: Top speed,
  Acceleration, Traction, Handling, or Balanced. They describe the stock car.
- Drift scores barely depend on the car (the drift assist evens them out), so there is no Drift
  tag. Ask Jesse before changing drift scoring.
