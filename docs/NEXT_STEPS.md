# Next steps

Open work to pick up in a new session. Check data/build.json and the racing-sim-updates
manifest for the next free build number before shipping, since several threads ship.
Next free build after 138 is 139. Builds 133 to 138 are shipped and merged into main (OTA packs need no signing key:
export the 0.2.0 base pack from 72828f0 with --export-pack, then --export-patch against it).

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
