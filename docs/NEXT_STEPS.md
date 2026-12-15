# Next steps

Open work to pick up in a new session. Check data/build.json and the racing-sim-updates
manifest for the next free build number before shipping, since several threads ship.
Next free build after 135 is 136. Builds 133 to 135 are shipped (OTA packs need no signing key:
export the 0.2.0 base pack from 72828f0 with --export-pack, then --export-patch against it).

## 1. Rally overhaul (top priority, Jesse 2026-12-14)

Jesse after build 132: "Im just not sold on the rally races", "it doesnt feel like a rally game.
Even the track doesnt sell to me as a rally track". Rally is one stage (Pinewood Pass, forward and
reverse) driven alone against rival times. What reads wrong in the stage shots
(/mnt/project-files/atr/rally/after3/ in the project files):

- Done in build 134: the earth banks along both sides of the stage are gone (Jesse: "super big
  unnatural barrier bumps"); the forest floor runs from the verge ditch into the hillside.
- Done in build 135: Pinewood Pass rebuilt 6 m wide, 2.8 km, a bend every 105 m, most linked.
  Still to judge on the phone: is 6 m too narrow for touch steering (gen_routes width), and does
  it want two or three short stages instead of one (a multi-stage rally was offered).
  Medal times: targets still come from the AI ideal (RALLY_BASE 1.025). The headless autopilot
  ends at 1.80x gold on the new stage against 1.66x on the old one, so the medals may be a little
  harder; raise RALLY_BASE in race.gd if Jesse finds gold out of reach.
- Done in build 133: the "solid black shape" behind the car was the car's own long sun shadow
  (low sun ahead of the chase camera) plus over-dark gravel skid marks, not the dust. Check on
  the phone that it is gone at day and dusk.
- Gravel feel on screen: stones spraying from the wheels, visible ruts, gravel rattling under the
  car in the audio.
- Co-driver: the voice already exists (assets/voice/codriver, Kokoro bm_george). Build 133 made
  it louder (sfx setting + 3 dB) with the engines and music dipping under it. Still to check on
  the phone: audible in real play, calls far enough ahead at speed (rally_mode._process ahead =
  speed * 2.8 + 40 m), then lean on it over the text card.
- Later ideas offered to Jesse, not yet picked: a multi-stage rally with damage carried between
  stages and a service stop, split times against rivals at checkpoints (rally_mode.gd already has
  splits), more stages (snow, tarmac, night with only headlights), damage that changes handling.

## 2. Dedicated rally cars, rally only (Jesse 2026-12-14)

Jesse: "remove the rally preset in tuning and actually add dedicated rally cars that handle more
like rally cars. These will be exclusive to rally mode. Other cars will not be allowed."

- Remove the Rally tuning preset from build 131 (Perf.PRESETS[5], preset "5" in
  data/presets.json, the 3-wide preset grid in menu._tuning, tools/tune_rally.py). Check saves
  that have preset 5 selected fall back to Stock cleanly. The Hoon-again event car also got a
  Rally preset; remove that too.
- Add a set of rally cars (rally liveries, mud, roof scoop, light pods, race numbers) that handle
  like rally cars on gravel: soft long-travel suspension, high ride, loose but catchable slides,
  handbrake turns. Decide classes so each rally tier D..S has cars. Ask Jesse which models to use
  if he has any; otherwise use existing models restyled.
- Rally events accept only rally cars, and rally cars can't enter other modes. The rally rivals
  (rally_rivals, RALLY_DRIVERS) drive rally cars. The player needs a way to get one (dealer
  section or a starter rally car), so rally isn't locked out.
- Revisit race._rally_setup (the suspension softening every car gets on gravel) once rally cars
  carry their own setup.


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
