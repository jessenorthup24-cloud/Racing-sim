# Next steps

Open work to pick up in a new session. Check data/build.json and the racing-sim-updates
manifest for the next free build number before shipping, since several threads ship.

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
