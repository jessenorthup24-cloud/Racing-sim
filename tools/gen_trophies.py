#!/usr/bin/env python3
"""Trophy cards (build 142): the 50 collectible car cards.

Writes data/trophies.json from the table below:

    python3 tools/gen_trophies.py

No names: a card carries no car name, real or made up. Its headline is a plain description of
the kind of vehicle (nobody owns "V12 Supercar"), under it the year and the country, and its
"Did you know?" fact is about the engineering, the driving feel or the racing era, never a
maker's backstory, a name's origin, a person, a film or show, or a trademarked event name.
The pictures are assets/trophies/tc01.jpg .. tc50.jpg in this order (560x366, the card
window's 272:178 shape), already made from Jesse's renders.

Each card is earned by a trophy: a stat (see scripts/trophies.gd value()) reaching a number.
Rarity is 0 Common to 4 Legendary (ui.gd RARITIES).
"""
import json
import os

# number order is by year. [headline, year, country, rarity, reward, trophy text, stat key,
#  target, fact]
CARDS = [
    ["Brass-Era Tourer", "1915", "USA", 0, 2500,
     "Start your first race", "races", 1,
     "Built on a moving assembly line, its chassis took about 90 minutes instead of 12 hours. The two-speed gearbox is worked with foot pedals."],
    ["Military 4x4", "1941", "USA", 2, 25000,
     "Race all six point to point routes", "routes", 6,
     "A 60 hp four, selectable four-wheel drive and a low range made it nearly unstoppable off road, in a body just over 1,000 kg."],
    ["Air-Cooled Economy Car", "1948", "France", 1, 11000,
     "Finish a race of 3 laps or more with no contact and no damage", "nodamage", 1,
     "Its soft, long-travel suspension is linked front to rear, so it can cross a ploughed field without breaking a basket of eggs."],
    ["Fiberglass Roadster", "1953", "USA", 1, 9000,
     "Drive 300 km", "km", 300,
     "One of the first production cars with a fiberglass body. In its first year every one had a six-cylinder and a two-speed automatic."],
    ["Upswing-Door Coupe", "1954", "Germany", 3, 60000,
     "Win a race in class A", "win_A", 1,
     "Its tube-frame chassis runs so high along the sides that the doors had to open upward. It was one of the first cars with direct fuel injection."],
    ["Half-Ton Pickup", "1956", "USA", 0, 4000,
     "Drive 100 km", "km", 100,
     "1956 was the only year this body had a wraparound windshield, and it offered seat belts and a deep-dish safety steering wheel."],
    ["V8 Hardtop", "1957", "USA", 1, 10000,
     "Win a night race", "night_wins", 1,
     "With optional mechanical fuel injection, its 283 cubic inch V8 made 283 horsepower: one horsepower per cubic inch."],
    ["Rear-Engine City Car", "1960s", "Italy", 0, 5000,
     "Win a race on Riviera", "riviera_wins", 1,
     "An air-cooled two-cylinder in the tail made about 13 horsepower at launch, and the fabric roof rolled back almost to the rear window."],
    ["Small Front-Drive Car", "1960", "UK", 1, 12000,
     "Gain 5 places in one race", "big_gain", 5,
     "The engine sits sideways with the gearbox in its sump, sharing its oil, leaving about 80% of the floor for people. Rubber cones replace springs."],
    ["Air-Cooled Saloon", "1960s", "Germany", 0, 5000,
     "Start 21 races", "races", 21,
     "Its rear-mounted, air-cooled flat-four needs no radiator or antifreeze, and its flat floor pan ended up under countless dune buggies."],
    ["Short-Wheelbase 4x4", "1960", "Japan", 2, 30000,
     "Drive 1,000 km", "km", 1000,
     "A short wheelbase, solid axles front and rear and a low-range transfer case made it a legend on rough tracks for over two decades."],
    ["Straight-Six GT", "1961", "UK", 2, 28000,
     "Win a race in fog", "fog_wins", 1,
     "A 3.8 litre straight-six on three carburettors, disc brakes all round, and rear discs mounted inboard to cut unsprung weight."],
    ["V8 Roadster", "1962", "UK / USA", 3, 55000,
     "Win 10 different drag runs", "drag_wins", 10,
     "A light British roadster chassis with an American small-block V8 squeezed in: about 270 hp in a car of roughly 1,000 kg."],
    ["Mid-Size Muscle Car", "1964", "USA", 1, 8000,
     "Win a drag run", "drag_wins", 1,
     "It put a full-size car's big V8 into a mid-size body, starting the muscle car era. The hot version breathed through three two-barrel carburettors."],
    ["Flat-Six Coupe", "1964", "Germany", 2, 35000,
     "Win 10 races in the same car", "same_car_wins", 10,
     "Its air-cooled flat-six hangs out behind the rear axle: huge traction out of corners, but lifting off mid-turn can swing the tail round."],
    ["Pony Car", "1965", "USA", 1, 10000,
     "Win 5 races", "wins", 5,
     "Built on the parts of a humble compact saloon to keep the price low, it created a whole new class of affordable sporty coupes."],
    ["Compact Family Saloon", "1966", "Japan", 0, 6000,
     "Start 50 races", "races", 50,
     "Its 1.1 litre four and floor-mounted four-speed gave a small family car a surprisingly sporty feel for its day."],
    ["Endurance Racer", "1966", "UK / USA", 3, 70000,
     "Win a race of 5 laps or more", "long_wins", 1,
     "It stands just 40 inches tall, and it won the world's most famous 24-hour race four years running, 1966 to 1969."],
    ["V12 Supercar", "1966", "Italy", 4, 150000,
     "Start last on the grid and win", "back_wins", 1,
     "Its transverse V12 sits sideways right behind the seats to keep the wheelbase ultra-short and the handling razor-sharp."],
    ["Muscle Coupe", "1967", "USA", 1, 14000,
     "Make 25 overtakes", "overtakes", 25,
     "Its unit body carries the engine on a bolt-on front subframe, and buyers could pick anything from a six-cylinder to a big-block V8."],
    ["Winged Stock Car", "1969", "USA", 3, 80000,
     "Reach 200 mph (322 km/h)", "top_kmh", 322,
     "In 1970 one became the first stock car to top 200 mph on a closed course. The tall wing sits up in clean air above the roof's wake."],
    ["Sports Coupe", "1969", "Japan", 1, 10000,
     "Win a race in class C", "win_C", 1,
     "A long bonnet, a straight-six and independent suspension at every corner gave it European sports car poise for far less money."],
    ["Clean-Burn Hatchback", "1973", "Japan", 1, 9000,
     "Finish 5 races without contact", "clean", 5,
     "A rich mix lit in a small pre-chamber ignites a lean one in the cylinder, so it passed strict 1975 US emissions rules with no catalytic converter."],
    ["Rally Special", "1973", "Italy", 3, 75000,
     "Win 3 races in a row", "best_streak", 3,
     "Built from scratch only to win rallies, with a very short wheelbase and a mid-mounted V6, it took three world rally titles in a row, 1974 to 1976."],
    ["Wedge Supercar", "1974", "Italy", 3, 65000,
     "Bank a 5,000 point style chain", "best_chain", 5000,
     "Its V12 is mounted back to front with the gearbox between the seats. Rear vision was so poor drivers reversed sitting on the sill, door up."],
    ["Safety Saloon", "1974", "Sweden", 2, 35000,
     "Finish 30 races without contact", "clean", 30,
     "Long crumple zones and energy-absorbing bumpers made it a benchmark for crash safety, and it stayed in production for 19 years."],
    ["Front-Drive Hatchback", "1978", "Japan", 0, 6000,
     "Complete 3 daily challenges", "dailies", 3,
     "A transverse four-cylinder driving the front wheels packed a roomy cabin into a car only about 4.1 metres long."],
    ["Hot Hatch", "1979", "Germany", 1, 10000,
     "Set the fastest lap in a race", "fastest", 1,
     "Fuel injection gave its 1.6 litre about 110 hp in a car of around 800 kg: the recipe every hot hatch since has followed."],
    ["Turbo AWD Rally Coupe", "1980", "Germany", 2, 30000,
     "Win 5 races in the rain", "wet_wins", 5,
     "It brought a turbo and permanent all-wheel drive together in rallying and changed the sport for good; every top rally car soon followed."],
    ["Stainless-Steel Coupe", "1981", "N. Ireland", 1, 8800,
     "Use a rewind in a race", "rewinds", 1,
     "Unpainted brushed stainless steel panels hang on a fiberglass shell, and US rules of the day capped its speedometer at 85 mph."],
    ["Rear-Drive Hatch", "1983", "Japan", 1, 8600,
     "Earn a medal in a drift event", "drift_medals", 1,
     "One of the last rear-drive cars in its class, with a free-revving twin-cam four and a light body, it became a favourite for learning to drift."],
    ["Compact Pickup", "1984", "Japan", 1, 12000,
     "Finish a race with your car over half wrecked", "wrecked", 1,
     "A ladder frame, simple leaf springs and an understressed engine earned it a reputation for being almost impossible to kill."],
    ["Homologation Saloon", "1986", "Germany", 2, 40000,
     "Win a championship", "titles", 1,
     "Built to go touring car racing, it got a high-revving four and boxy flared arches; only its bonnet, roof and sunroof are shared with the everyday car."],
    ["AWD Supercar", "1986", "Germany", 3, 60000,
     "Own 10 cars", "owned", 10,
     "Computer-controlled all-wheel drive, sequential twin turbos and adjustable ride height, and one won a desert rally raid outright in 1986."],
    ["Twin-Turbo Supercar", "1987", "Italy", 3, 90000,
     "Win a race in class S", "win_S", 1,
     "A twin-turbo V8 in a body of carbon fibre and aramid, with no carpets and no power steering. Early cars had pull cords instead of door handles."],
    ["Twin-Turbo AWD Coupe", "1989", "Japan", 3, 65000,
     "Win 25 races", "wins", 25,
     "Its all-wheel drive sends power forward only when the rear tyres slip, and in touring car racing it won all 29 races it entered."],
    ["Lightweight Roadster", "1990", "Japan", 2, 25000,
     "Win a race with ABS and traction control off", "noassist_wins", 1,
     "Tuned so car and driver feel like one: 50:50 weight balance, a short-throw gearbox and a kerb weight under a tonne."],
    ["Aluminium Sports Car", "1990", "Japan", 2, 30000,
     "Earn a gold medal in a time trial", "golds", 1,
     "The first mass-produced car with an all-aluminium body and chassis; its mid-mounted V6 revs to 8,000 rpm on titanium connecting rods."],
    ["Rotary Sports Coupe", "1992", "Japan", 2, 32000,
     "Earn gold in a drift event", "drift_golds", 1,
     "No pistons, just two spinning triangular rotors and sequential turbos. A rotary-engined car won the most famous 24-hour race in 1991, the only one ever."],
    ["Centre-Seat Hypercar", "1992", "UK", 4, 200000,
     "Win the Grand Tour", "grand_tours", 1,
     "The driver sits in the middle, the V12 bay is lined with gold leaf to reflect heat, and it was the fastest production car in the world for years."],
    ["Twin-Turbo GT", "1993", "Japan", 3, 70000,
     "Fit every upgrade at full level on one car", "maxed", 1,
     "Its iron-block straight-six with sequential twin turbos is legendary with tuners for holding huge power on the factory internals."],
    ["Turbo AWD Rally Saloon", "1994", "Japan", 2, 20000,
     "Win a race in the rain", "wet_wins", 1,
     "A turbocharged flat-four sits low in the nose, and symmetrical all-wheel drive made it a weapon on gravel and snow."],
    ["Petrol-Electric Hybrid", "1998", "Japan", 1, 10000,
     "Win a race without using nitrous", "nonos_wins", 1,
     "A planetary gear set blends its petrol engine and electric motors into one seamless, stepless gearbox. It was the first mass-produced hybrid."],
    ["Two-Seat Microcar", "1998", "France", 0, 5000,
     "Win a race in class D", "win_D", 1,
     "About 2.5 metres long, it can park nose-in to the kerb, and a rigid steel safety cell wraps the cabin like a roll cage."],
    ["Rally-Bred Saloon", "1999", "Japan", 2, 30000,
     "Finish on the podium 10 times", "podiums", 10,
     "Active yaw control shuffles torque across the rear axle to pull it into corners. Its line won four straight world rally drivers' titles, 1996 to 1999."],
    ["Turbo Drift Coupe", "1999", "Japan", 3, 60000,
     "Earn 5 gold medals in drift events", "drift_golds", 5,
     "A turbo four, rear drive and a helical limited-slip diff made it a drift favourite, yet it was only ever sold new in Japan, Australia and New Zealand."],
    ["High-Revving Roadster", "1999", "Japan", 2, 28000,
     "Win a race with manual gears", "manual_wins", 1,
     "Its 2.0 litre four revs to 9,000 rpm and made about 120 hp per litre, a record for a non-turbo production engine."],
    ["Quad-Turbo Hypercar", "2005", "France", 4, 250000,
     "Earn $1,000,000 in total", "earned", 1000000,
     "Four turbos and ten radiators serve its 16-cylinder engine, and flat out it would drain the 100 litre fuel tank in about 12 minutes."],
    ["Electric Saloon", "2012", "USA", 2, 25000,
     "Fire nitrous 25 times", "nos", 25,
     "The battery lies flat under the floor for a very low centre of gravity, and with no engine up front there's a second boot under the bonnet."],
    ["Speed-Record Hypercar", "2015", "Sweden", 4, 220000,
     "Reach 350 km/h", "top_kmh", 350,
     "In 2017 it averaged 447 km/h over two runs on a closed Nevada highway, a production car speed record at the time."],
]


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out = []
    for i, c in enumerate(CARDS):
        title, year, origin, rar, reward, text, key, n, fact = c
        assert len(title) <= 22, (title, len(title))
        assert len(fact) <= 170, (title, len(fact))
        cid = "tc%02d" % (i + 1)
        assert os.path.exists(os.path.join(root, "assets", "trophies", cid + ".jpg")), cid
        out.append({"id": cid, "n": i + 1, "title": title, "year": year, "origin": origin,
                    "rarity": rar, "reward": reward, "text": text, "key": key, "target": n, "fact": fact,
                    "art": "res://assets/trophies/%s.jpg" % cid})
    assert len(out) == 50, len(out)
    with open(os.path.join(root, "data", "trophies.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("wrote %d cards" % len(out))


if __name__ == "__main__":
    main()
