# Apex GT: game map

A plain-language breakdown of every mode, system and screen in Apex GT as of update 40 (December 11, 2026). Each section covers what it is, how it works today, and what still feels rough or missing. The last section is the polish plan that follows from it.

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
- No per-car "feel" note in the garage (which cars are tail-happy or planted is only learned by driving).
- Tilt has no calibration screen beyond re-centering.
- Manual gears have no shift cue on the needle dial (the green zone only shows at the start).

## 2. AI drivers

**What it is.** The other cars on track in circuit races, duels and championships.

**How it works now.**
- Each AI builds a speed plan from its own car's grip, power and downforce, then drives the racing line.
- Traffic behaviour: follows, picks a side to pass, holds its line side by side, defends into braking zones, recovers from spins and respawns if stuck.
- Skill set by the AI level (Easy, Medium, Hard, Pro). Harder levels pay more (80% to 155%).
- Cars well behind the player get up to 2.5% extra pace so one good lap doesn't settle a race. Nobody ahead is slowed.
- Rivals carry names and emblems (each name always gets the same emblem).

**Rough edges and gaps.**
- AI level is one global setting, not per event.
- Rivals have no personality beyond pace and aggression (no grudges, no named rival per class outside duels and drag bosses).

## 3. Career

**What it is.** The main ladder, one tier per class: Club (D), Amateur (C), National (B), Pro (A), Elite (S), Legends (R).

**How it works now.**
- 8 events per class: Street Sprint, Night Race, Championship (4 rounds), Hot Lap (time trial with medals), Duel against the class rival, Comeback (start last, finish top 3), Clean Race (top 5 with no contact), Endurance (5 or 6 laps with tyre wear and pit stops).
- Your car's PI must fit the class. Pay scales by class from $4,000 (D) to $230,000 (R).
- Each event has its own time of day and weather.
- First completion bonus, plus racecraft bonuses (clean race, fastest lap, places gained).

**Rough edges and gaps.**
- No sense of a "season" or story between tiers; finishing a class doesn't celebrate moving up.
- Career page lists events in a grid; it doesn't show at a glance how many are done per class.

## 4. Series

**What it is.** Six races for one body type, each race a set class, stepping up through the classes that body type covers.

**How it works now.**
- 11 series: Hatchback, Sedan, Pickup Truck, SUV, Muscle, Coupe, Touring Car, Supercar, GT, Exotic, Prototype.
- Picture cards with an example car and your fitting car. Entry lists your owned cars that fit.
- A podium opens the next round. All six on the podium pays a bonus.

**Rough edges and gaps.**
- Finished series don't count toward any goal.

## 5. Quick race

**What it is.** Pick any circuit and conditions and race.

**How it works now.**
- 6 circuits, each with 18 variants (normal or reverse, day, evening or night, dry, rain or fog), 108 in all.
- A podium on a variant unlocks the next. Records are kept per variant.

**Rough edges and gaps.**
- Lap count and field size aren't adjustable.

## 6. Championships

**What it is.** Four-round events inside career (one per class).

**How it works now.**
- Points 25-18-15-12-10-8-6-4-2-1. Standings shown after each round. Title bonus at the end.
- Home's "Up next" card jumps straight back into a championship in progress.

**Rough edges and gaps.**
- None major. The standings table is functional rather than celebratory when you take the title.

## 7. Daily challenges

**What it is.** Three fresh events each day, in your current car.

**How it works now.**
- Daily Sprint (win a 2-lap race), Daily Hot Lap (silver or better), Daily Comeback (start last of ten, finish on the podium).
- Pay scales with your car's class. Countdown to the next set.

**Rough edges and gaps.**
- Always the same three types. No daily drift or drag run.

## 8. Drift campaign

**What it is.** Timed solo runs scored on angle, speed and linked slides.

**How it works now.**
- 5 tiers (D to S), 4 events each, on circuit layouts with set times and weather.
- Score multiplier for linked slides. A wall touch loses the chain.
- Bronze, silver and gold targets. Best run comes back as a ghost.

**Rough edges and gaps.**
- Drift medals don't count toward any goal (the gold medal goals only count hot laps).

## 9. Drag campaign

**What it is.** Head-to-head runs on Mesa Dragway.

**How it works now.**
- 5 tiers (D to S), 4 runs each: eighth mile, quarter miles, then a half mile against that class's top driver.
- Needle launch gauge (hold in the green), then a Shift button timed on a needle dial. Camera cuts between three angles.
- Rival PI shown on every card so you can see how close your car is.

**Rough edges and gaps.**
- Drag wins don't count toward any goal.

## 10. Garage, tuning and customization

**What it is.** Where you upgrade, tune and style your cars.

**How it works now.**
- Upgrades: Engine, Weight, Tires, Brakes, Suspension, Aero, Gearbox, each with 3 levels. The card shows the PI change and class before you buy.
- Tuning sliders (final drive, brake bias, anti-roll bars, aero, diff, steering lock, ride height) and 5 presets: Stock, Agile, Stable, Drift, Top speed.
- Test drive to feel a setup (nothing is saved).
- Paint: palette plus factory colour, in Gloss, Metallic or Matte.
- Decals: 102 stickers, up to 8 per car, on both sides, left, right, roof, hood, front or rear, with position, size and rotation.
- Info tab with the car's numbers.

**Rough edges and gaps.**
- No way to save more than one tune per car.
- No downgrade explanation (it refunds nothing, which isn't stated).

## 11. Dealer and inspect showroom

**What it is.** Buy cars, and look at any car up close.

**How it works now.**
- Full-screen dealer, 315 cars, filter by body type and class, sort by price, PI and more.
- Black showroom with six floor spotlights. Inspect lets you orbit, zoom and pan.

**Rough edges and gaps.**
- The floor spotlight fittings poke out beside the menu panels on other pages and look like stray marks.
- With all classes showing, the body type row is wider than the screen.

## 12. Economy, credits, XP and levels

**What it is.** Credits buy cars, upgrades and repairs. XP raises your driver level.

**How it works now.**
- Start with $20,000 and a choice of starter car.
- Pay = event reward x finishing share x AI level multiplier, plus bonuses. Rewinds cut 15% each.
- XP from every race. Each level pays a cash reward that grows with the level.
- 34 career goals with cash rewards (wins, podiums, clean races, overtakes, distance, golds, titles, cars owned, class wins, levels).
- Results card counts each pay line up, then pours the total into your credits (update 39).

**Rough edges and gaps.**
- The header shows "Level N" with a thin bar but not how much XP is left to the next level.
- No goals for drift, drag or series.

## 13. Classes and PI

**What it is.** A performance index (PI) for every car and the class it puts the car in.

**How it works now.**
- D up to 399, C 400s, B 500s, A 600s, S 700s, R 800 and up. Colour-coded badges everywhere.
- PI comes from a reference lap time calculated from the car's power, weight, grip and aero, so upgrades move it predictably.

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
- On the profile page the side menu still highlights the page you came from.

## 16. HUD and gauges

**What it is.** The in-race display.

**How it works now.**
- Position, lap, lap times, gap, minimap, single needle speedometer at the bottom, gear, event goal that turns green when met, next medal time on hot laps, name tags over rivals, YOU WIN! with confetti on a win, music toast, optional frame rate readout.

**Rough edges and gaps.**
- No shift cue for manual gears.

## 17. Cameras

**What it is.** Views in race and replay.

**How it works now.**
- Chase, Close, Hood and Bumper (hood and bumper measured per car). Speed-based field of view and shake. Swipe to look around.
- Drag uses its own locked side view with three cuts.
- Replay: TV cameras, speeds from quarter to 4x, switch cars, photo mode.

**Rough edges and gaps.**
- Photo mode hides the UI and asks you to take a phone screenshot; there's no in-game save button.

## 18. Audio and music

**What it is.** Engine, tyre, crash and crowd sounds, plus 6 original music tracks.

**How it works now.**
- Engine sound per car type, tyre squeal, impacts, menu sounds, cash count-up and fireworks sounds.
- Music shuffles: Night Shift, Riviera Rush, Boulevard, Neon Drift, Corniche, Harbour Lights. Ducks under race sounds. Volumes for effects, engine and music.

**Rough edges and gaps.**
- No way to skip a song or pick favourites.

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

**Rough edges and gaps.**
- High can't hold 30 fps on the S24 Ultra per your last note. Medium is the recommended setting.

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
- Side menu: Home, Career, Series, Drift, Drag, Quick race, Garage, Dealer, Goals, Settings. Header shows profile, level and credits. Respects the camera cutout.
- Home shows your car and stats, Career and Quick race buttons, an Up next card and today's daily challenges.
- Settings has controls, assists, display and sound, backup code, reset, and updates.
- Pause menu in race with settings.

**Rough edges and gaps.**
- The Goals page is headed "Daily challenges" though the menu calls it Goals.
- Home's stats line is small and hard to read.

---

## Polish plan

Shipped as small updates, area by area, with the frame rate checked each time.

1. **Menus and goals:** fix the side menu highlight on the profile page, head the Goals page "Goals", show XP to the next level, hide stray spotlight fittings beside panels, fit the dealer type row, larger Home stats, and new goals for drift medals, drag wins and finished series (counting what you've already done).
2. **Race and results:** shift cue on the dial for manual gears, and a "class complete" moment in career.
3. **Daily challenges:** add a daily drift run and a daily drag run in rotation.
4. **Audio:** skip-song button in the pause menu.
