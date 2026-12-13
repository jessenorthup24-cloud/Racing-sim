# Next steps

Open work to pick up in a new session. Each section says where the work stands and what is left.
Main is at build 112; the next free build number is 113 (check data/build.json and the
racing-sim-updates manifest first, since other work may have shipped since).

## Cockpit helmet cam (branch `claude/helmet-cam`, not shipped)

Asked for: a helmet-cam feel in the cockpit view (a helmet outline around the screen edges,
everything but the windscreen and road slightly blurred), plus fixes for a black line on the
lower windscreen and a broken-looking left door mirror.

Done on the branch (commit a1a1bb5, on top of build 112, runs clean in a night race):
- `scripts/helmet_cam.gd`: a full-screen overlay (CanvasLayer 0, under the HUD) that draws a
  padded helmet opening with a rubber seal and a dark liner. No screen read, so it is cheap.
  `camera_rig.gd` creates it the first time the cockpit view is used and shows it only then.
- Soft focus: the camera's near depth-of-field (CameraAttributesPractical, blur near 1.3 m,
  transition 1.1, amount 0.06 Medium / 0.08 High), so the cabin is soft and the road sharp.
  Skipped on Low graphics. On the test box it cost about the same as no blur (GPU ~6.5 ms);
  a screen-texture blur cost 22-26 ms and was dropped. `APEX_NOBLUR=1` turns it off for tests.
  Side effect: the rear-view mirror is softly blurred too.
- Black line on the lower windscreen: the parked wipers. They now show only while wiping.
  A thin black demister strip on the dash top was removed too (it read as a second line).
- Left mirror: the body's door top was poking into the cabin as a dark wedge. `_cut()` in
  `cockpit.gd` now cuts those triangles and keeps the door mirrors whole (`_door_mirror()`).

Left to do:
1. Check fps on a real phone in the cockpit view, Medium and High. If it drops, lower
   `dof_blur_amount` or turn the blur off on Medium.
2. Run the all-cars cockpit build (a scratch copy of tools/cockpit_shot.gd over every car,
   expect 298 COCKPIT lines and no errors), then the usual tests: tools/test_*.gd,
   tools/ui_crawl.gd (alone, it shares the save file) and APEX_UI_TEST.
   On the branch so far: save, career, series, champ, drag, goals, damage tests and ui_crawl passed
   (before the merge with builds 110-112).
3. Known small leftovers: Car_236 shows a thin sliver at the front of the door top; Car_230
   shows its own body interior through the windscreen (older issue).
4. Ship: merge the branch into main, set data/build.json, add a README bullet after the build
   109 cockpit bullet and a GAME_MAP update-log entry, export the patch pack and publish it to
   racing-sim-updates (packs/build-N.pck, manifest.json, README row), then check the manifest.

Shots: before/after night shots and a 4-car sheet are in the project files under
apex-gt/cockpit-helmet/.
