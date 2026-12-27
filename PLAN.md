# Farther 2.0.0: the final plan

Everything below ships together as version **2.0.0**, the release after 1.0.0. It has been built. The tick boxes were not kept up line by
line; what is known to be left over is in 14.4, and what comes next is in [PLAN-2.5.0.md](PLAN-2.5.0.md).

Version 1.0.0 is out, and its fixes (1.0.1 and so on) are made separately, in another chat. Nothing in this plan goes into
them.

## Contents

1. [How the work will be done](#1-how-the-work-will-be-done)
2. [What is wrong today](#2-what-is-wrong-today)
3. [Fixes and polish](#3-fixes-and-polish): mouse, steering, hands, nav, map, loading, speed, landing screen
4. [A realistic, endless world](#4-a-realistic-endless-world): cities, towns, countryside, people, trains, animals, skies
5. [New vehicles](#5-new-vehicles): lorry and trailers, city bus, taxi, camper van, classic car
6. [Career](#6-career): taxi, truck, bus, fuel, parking
7. [Order of work](#7-order-of-work)
8. [Testing, and when it is handed over](#8-testing-and-when-it-is-handed-over)
9. [Limits worth knowing](#9-limits-worth-knowing)
10. [Checklist of everything you asked for](#10-checklist-of-everything-you-asked-for)
11. [Your notes from the first try](#11-your-notes-from-the-first-try-25-december)
12. [Your notes on the pictures](#12-your-notes-on-the-pictures-25-december-evening)

---

## 1. How the work will be done

- **One branch:** `release-2.0`. No other branches will be made for this work.
- **Local commits only**, small and often. Nothing is pushed, tagged or released. You test it, then you push it.
- **`main` publishes.** Anything that reaches `main` on GitHub is built, tested and published as a public release. So
  nothing from this branch goes to `main` until you have tested it and decide to release.
- **Its own folder:** `driving-game-2.0`, next to `driving-game`. The original folder stays on `main` for 1.0.0, so the two
  versions cannot mix. You test 2.0.0 from the new folder.
- **1.0.0 is left alone.** I do not change `main`, the 1.0.0 fix branch, its tags or its release files.
- **1.0.0 fixes are kept.** Whenever fixes reach `main`, I bring them into `release-2.0` and test again. I do this once more
  before handover, so 2.0.0 has everything 1.0.0 has. Everything on
  `main` up to 3023128 is in, including closing cleanly, a rare loading crash, faster menu music and the release process.
- **Taking turns on the computer.** Speed is only measured when the other chat is not running the game or a build, so
  neither gets false results.
- **Several agents at once** for parts that do not depend on each other. Each works in its own copy, and I check and add
  its work to the one branch.
- **No questions along the way.** Where something is open, I decide, and list the decisions that matter at the end.
- **Art:** made by the project's own scripts, or free CC0 material. I will download CC0 textures from Poly Haven and
  ambientCG, and CC0 human base models from MakeHuman, up to about 5 GB in all. Originals stay out of git, and
  everything used is listed in `docs/art.md`. No real brands, badges or copies of real vehicles.

---

## 2. What is wrong today

Measured by running the game with scripted steering, before changing anything.

| You noticed | Cause |
|---|---|
| Mouse arrow in the game | Nothing in the game ever hides it. |
| Mouse look stops part way round | Two causes. The view is limited to half a turn each way, and the arrow itself runs into the edge of the screen. |
| Shake when turning | On keys, the wheel is turned at 1,000 to 1,600° a second, far faster than a person could. Stability control then fights it, switching on and off up to 7.5 times a second. The driver's seat view passes on much more of that jolt than the chase view. |
| Steering wheel does not turn | A real bug. Godot renames the `steering_wheel` part on import because its name ends in "_wheel", so the game never finds it. |
| No hands | The driver is one rigid shape, so it is hidden in the driver's seat view. |
| Rough map | A 448-pixel picture stretched over the screen, with roads painted in, so they look like stair-steps. Names overlap. |
| Jerks, and graphics building | Loading freezes for about 0.7 s, the world can still be settling when you get control, and the first drive changes picture quality while you are driving. |
| Performance | Forest on High averages 61 fps, but the slowest 1% of frames drop to 29. |
| Cities do not feel real | A city is one junction with buildings only along its main roads. There are no side streets, and forest starts right behind the houses. There are no people. |

---

## 3. Fixes and polish

### 3.1 Mouse
- The arrow is hidden, and kept inside the game, whenever you are driving.
- A custom arrow in the game's own style for the menus, pause screen, map and photo mode, with a second shape for things
  you can click. It disappears when you use keys, a gamepad or a wheel, and returns when you move the mouse.
- **Free 360° look.** Move the mouse to look round, as many full turns as you like in either direction, in every view.
  No button has to be held and nothing stops you half way.
- When you stop moving the mouse while driving, the view glides back to the road the short way round. Standing still, it
  stays where you left it. Settings: look freely or only while a button is held, speed, invert, and return on or off.

### 3.2 Steering and driving feel
- The wheel turns at a human speed, with a soft start and stop. It is quicker when parking and finer at high speed, and it
  centres gently when you let go.
- Stability control blends in and out, and normal turns no longer set it off.
- Body roll, pitch and braking feel heavier and settle smoothly.
- The driver's seat view gets a soft head and cabin sway. The chase camera eases round walls and trees instead of jumping.
- Every vehicle gets the calmer steering. Lorry and bus feel heaviest, and sports cars stay quickest. The steering speed
  setting stays for anyone who wants it sharper.
- A physical steering wheel still maps directly to your hands, with no smoothing.

### 3.3 Steering wheel and hands
- The wheel turns in every vehicle, by the right amount for that vehicle.
- Gloved hands and forearms hold it, follow it, and change grip hand over hand on big turns. One hand goes to the gear
  lever for manual changes.
- They are lit and shadowed like the rest of the cabin, and never pass through the wheel or dash.

### 3.4 Nav widget
- A sat-nav style widget: tilted view with the car near the bottom, land and water colours, buildings in towns, and road
  widths that show motorway, main road, street and track.
- Your route is drawn clearly, with the next turn, distance to it, lane advice at big junctions, arrival time, distance
  left and the speed limit.
- During a job it shows the pickup, drop-off or next bus stop, and the time left.
- It turns and zooms smoothly: closer in town and before a turn, wider at speed.
- In the driver's seat, the dash screen becomes the nav, so the same map is not shown twice. A setting keeps both.

### 3.5 Full map
- Roads, streets, railways, rivers and buildings are drawn as sharp lines and shapes at every zoom.
- Land has shaded hills, forest, fields, water, snow and contour lines, and fills in from quick to detailed.
- Smooth zoom from one street out to the whole region, and smooth dragging without an edge.
- Place, road and district names never overlap. The important ones show first.
- Filters for jobs, fuel, parking, depots, stations, places to find and landmarks. Choosing one shows a card with its
  distance, time and a button to set a route.

### 3.6 No visible loading
- The loading screen stays until the land, roads, buildings, trees, traffic, people, mirrors and shadows are ready, every
  camera view has been drawn once, and the frame rate has been steady.
- Picture quality for the first drive is chosen behind the loading screen, never while driving.
- The 0.7 s freeze is split up, so progress keeps moving and shows what is really happening.
- Distant land, trees and buildings fade in instead of popping.
- A short fade covers resetting, changing vehicle or jumping to a place.

### 3.7 Performance
- Per-wheel road checks and other heavy per-step work move from script to C++.
- Fewer separate draws per frame (about 3,000 today), simpler shapes far away, and world building spread over many frames.
- No visible jumps in sharpness or frame rate.

| Target on your M3 Pro, High, 1080p | Average | Slowest 1% |
|---|---|---|
| Forest | 60 fps or more | above 50 |
| City centre with traffic and people | 60 fps or more | above 45 |
| Any frame while driving, after loading | | none over 50 ms |

### 3.8 Logo, landing and loading screens
- **Logo:** I will design several, compare them at large and icon size, and use the best for the title, icon and loading.
- **Landing screen:** your chosen vehicle driving through the real game world at sunrise, with slow film-style cameras.
  The logo has clear space and never runs into the vehicle.
- **Loading screen:** full-screen pictures of the place you are going to, smooth and honest progress, and useful tips.
- **Other menus** keep their look. They get a consistency pass and new pages for career, jobs and vehicles.

---

## 4. A realistic, endless world

The world stays endless and is made as you drive, and the same world number always gives the same world. It will follow
how real places are laid out. It will not copy real cities such as London or Chennai, because an endless offline world
cannot be built from real map data.

### 4.1 Cities, towns and villages
- **Cities:** a real street network with avenues, side streets, blocks and roundabouts. A centre with tall offices and
  shops, older quarters, apartment districts, suburbs with gardens, and an industrial edge with depots.
- **City details:** squares, parks, a railway station, a hospital, a stadium, car parks, bus lanes and stops, billboards,
  roadworks, bins, benches, kiosks and parked cars.
- **Towns:** a high street and market square, side streets, a church, a school, terraces and detached houses.
- **Villages:** a green, a pub or cafe, cottages, farms and lanes, fitted to the hills they stand on.
- Many more building types, with real depth in windows, doors, roofs, balconies and shop fronts, and lit rooms at night.
- Regions have their own building styles, so places differ from each other.

### 4.2 Roads
- Motorways with several lanes, barriers, slip roads, bridges, signs and service areas.
- Main roads, country lanes, mountain hairpins and gravel tracks, with better junctions, markings and direction signs
  naming real places in the world.
- Traffic uses lanes, roundabouts, slip roads and side streets properly.

### 4.3 Countryside
- **Mountains:** worn ridges, cliffs, scree, snow lines and high passes.
- **Forests:** separate pine, broadleaf and mixed woods, with undergrowth, clearings and fallen trees.
- **Water:** rivers that run downhill to lakes and the sea, with bridges and banks.
- **Farmland, desert and coast:** hedges and crops by season, dunes and rock, beaches, cliffs and harbours.

### 4.4 People
- People of varied age, build, skin, hair and clothing on pavements, at crossings, bus stops, squares, shops and stations.
- They walk, wait, talk, sit, use phones and cross properly. They carry umbrellas in rain and wear coats in winter. Streets
  are busy in the day and quiet at night.
- Drivers and traffic give way to them at crossings. If you drive at them, they step or jump clear, and nobody is ever hurt.
- Passengers walk to your taxi or bus, get in, sit down and get out.

### 4.5 Trains and level crossings
- Railway lines across the country with cuttings, bridges and stations.
- Passenger and freight trains that run through the day.
- Level crossings with lights, bells and barriers. Traffic stops and waits.

### 4.6 Wildlife and farm animals
- Cows, sheep and horses in fields, deer near woods at dusk, and birds that take off as you pass.
- Animals always get clear of the car. Nothing is hurt.

### 4.7 Special skies
- Northern lights on clear winter nights, shooting stars, and a rainbow when the sun comes out after rain.

### 4.8 Places to find
- Lighthouses, wind farms, castle ruins, viewpoints and roadside cafes, as well as today's airfields, quarries and circuits.
- An album page for each place you visit, filled with your own photo.

---

## 5. New vehicles

Five new vehicles make thirteen in all. Each has a full interior, working dials, mirrors, lights, its own sound, its own
handling, and driver's hands.

| Vehicle | What is special |
|---|---|
| Articulated lorry | High cab with sleeper, air brakes, many gears, and a hitch for trailers |
| City bus | Opening doors, seats and standing room, route display, and stop bell |
| Taxi | Roof light, fare meter, and room for passengers |
| Camper van | Tall, soft and slow, made for touring |
| Small classic car | Light, simple and lively |

**Trailers:** box, flatbed with loads, tanker and container. They hitch and unhitch, swing, push under braking, lean in
bends, catch the wind and can jackknife. Reversing works as in real life, with an optional steering help for beginners.

---

## 6. Career

### 6.1 How it works
- A **Career** choice beside Free drive. Free drive keeps every vehicle unlocked and has no money.
- One driver profile with money, experience and a rating in each trade: taxi, truck and bus.
- You start with a small car and enough for the first taxi licence. Better pay, longer jobs and new vehicles open up as you
  progress.
- Buy, sell and upgrade vehicles in the garage: engine, brakes, tyres, tank size and comfort.
- Income, fuel, repairs and fines are shown in a simple record. You can never get stuck: with no money left, there is always
  a job with a lent vehicle.
- Autodrive is allowed on jobs, for half the pay. Progress saves by itself.
- Today's deliveries join the career as small van and car jobs.

### 6.2 Taxi
1. Go on duty. Requests appear in the nav widget and on the map, with fare, distance and passenger rating.
2. Accept one, or stop for someone waving at the roadside.
3. The route to the **pickup** shows in both the widget and the map.
4. Stop beside them. They walk over and get in, and the meter starts.
5. The route changes to the **drop-off**. Passengers may ask you to hurry, slow down or take the scenic way.
6. They pay and may tip. Smooth, legal and quick driving earns more and raises your rating.
- Job kinds: short city trips, station and airfield runs, night fares, and long trips between towns.

### 6.3 Truck
1. Choose a load at a depot or from the job list: cargo, weight, trailer, distance, deadline and pay.
2. Back up to the trailer and hitch it.
3. Follow a route that suits a lorry, avoiding narrow lanes.
4. Mind the weight, speed limits, fuel and the condition of the load.
5. Reverse into the marked loading bay, unhitch and get paid.
- Job kinds: normal, fragile, heavy, urgent and long distance. Fragile and heavy loads pay more.

### 6.4 Bus
1. Choose a line at the bus depot. Each has a number, stops and a timetable.
2. Follow the line in the widget and on the map, with the next stop and whether you are early or late.
3. Pull in close to the stop, open the doors, and let people off and on.
4. Close up and leave on time. Passengers react to hard braking and sharp turns.
5. Finish at the last stop for your pay and rating.
- Line kinds: city, suburban, and country lines between villages.

### 6.5 Fuel and charging
- Petrol stations with chargers in towns, on main roads and at motorway services.
- Use depends on the vehicle, load, speed and driving style. The dash and nav warn you and show the nearest station.
- Pull up at a pump, hold a key to fill, and pay. If you run out, help comes for a fee.
- On in career, off in free drive unless you switch it on.

### 6.6 Parking challenges
- Parallel, bay, reverse bay, and loading dock with a trailer.
- Marked in towns, services and depots. Scored on accuracy, time and touches, with bronze, silver and gold.
- Helpful camera and guide lines, which you can switch off for a better score.

---

## 7. Order of work

| Stage | What is built |
|---|---|
| 1 | Rebuild the native library with the 1.0.0 fixes, then baseline tests. Mouse, steering, wheel fix, cameras, performance base |
| 2 | Hands, new vehicles and trailers. Map and nav. Landing, loading and logo |
| 3 | Cities, streets, motorways and countryside, then people, trains, animals, skies and places |
| 4 | Career, taxi, truck, bus, fuel and parking |
| 5 | Everything together: balance, polish and speed |
| 6 | Test, fix and repeat (section 8) |
| 7 | README, player guide, architecture, performance, art and credits, with new screenshots, and a 2.0.0 section in the changelog above 1.0.0 |

If something will not reach the standard, I rework it. Nothing is dropped silently.

---

## 8. Testing, and when it is handed over

After every stage, and again on the finished game:
- The full existing test suite, plus new tests for steering smoothness, the wheel and hands in every vehicle, 360° look,
  mouse hiding, trailers, street networks, traffic, people, trains, map, fuel, parking, and complete taxi, truck and bus jobs.
- Quitting at any moment, including while loading, and no unsafe first runs in background work (two lessons from 1.0.0).
- Long unattended drives in every kind of country, weather and time of day, in all thirteen vehicles.
- Frame timing measured with nothing else running.
- Screenshots of every screen and place, looked at one by one and corrected.
- A fresh code review of the changes.

**It is handed over only when all of these are true:**
- [ ] Every test passes, with no script errors.
- [ ] Every fix that has reached `main` for 1.0.0 is in this branch and still works.
- [ ] The shake measurements show smooth turns in every vehicle and view.
- [ ] The performance targets in 3.7 are met, or I show you the exact figure and the reason.
- [ ] Nothing visibly builds, pops or freezes after the loading screen.
- [ ] A taxi trip, a truck load and a bus line can each be done from start to finish.
- [ ] Every line in section 10 is done and checked.
- [ ] The game shows version 2.0.0. The Mac game is packaged and starts, and the Windows version is built.
- [ ] The documents are up to date and everything is committed on `release-2.0`, with nothing pushed.

With it you get a short list of what to try first, the decisions I made, and anything that is not perfect.

**When you are happy with it, releasing is your step:**
1. Push `release-2.0`. This publishes nothing.
2. Open a pull request into `main`. GitHub builds and tests it for Mac and Windows. This publishes nothing either.
3. Merge it. This publishes 2.0.0 to everyone.

---

## 9. Limits worth knowing

- **Your steering wheel and Windows.** I cannot feel your Logitech G29 or play on a Windows PC, so both still need you.
- **Realism.** The aim is the most realistic look this engine and script-made art can give. It will not match a studio
  with scanned cities, cars and actors.
- **Coming from 1.0.0.** Settings, controls and garage choices carry over. The new roads and cities change every world, so
  best times from 1.0.0 do not.
- **1.0.0 still being fixed.** If its fixes are not finished when 2.0.0 is ready, I say which ones are missing.
- **Older computers.** People, traffic and city detail scale down on Low and Medium to keep the minimum requirements.

**Left out of this release:** scratches and car wash, working cabin controls, ghost races, drive of the day, rally stages,
races against computer drivers, smooth driver score, speed cameras, sharing codes, real time and season, replay and cinema
mode, in-car radio, and online multiplayer. Taxi, truck and bus jobs still score how smoothly you drive.

---

## 10. Checklist of everything you asked for

| | Request | Section |
|---|---|---|
| [ ] | Hide the device mouse arrow in the game | 3.1 |
| [ ] | Custom mouse arrow in the menus | 3.1 |
| [ ] | Free 360° mouse look | 3.1 |
| [ ] | No shake when turning, smooth | 3.2 |
| [ ] | Driver's hands on the wheel | 3.3 |
| [ ] | Steering wheel turns with the car | 3.3 |
| [ ] | Realistic nav widget | 3.4 |
| [ ] | Better, high quality map | 3.5 |
| [ ] | No jitters, jerks or graphics building; hidden by loading | 3.6 |
| [ ] | Better performance | 3.7 |
| [ ] | New logo, landing screen and loading screen | 3.8 |
| [ ] | Other screens made perfect | 3.8 |
| [ ] | Realistic, endless cities, towns, villages, forests and mountains | 4.1 to 4.3 |
| [ ] | Realistic people and lively places | 4.4 |
| [x] | Trains and level crossings (18) | 4.5 |
| [ ] | Wildlife and farm animals (17) | 4.6 |
| [ ] | Special skies (15) | 4.7 |
| [ ] | More places to find, with an album (19) | 4.8 |
| [ ] | Trailers and heavy haulage (1) | 5, 6.3 |
| [ ] | New vehicles: bus, camper van, classic car (6) | 5 |
| [ ] | Career mode (2) | 6.1 |
| [ ] | Taxi with jobs, pickup, drop-off and route in widget and map | 6.2 |
| [x] | Truck simulator with its jobs (26 December: box truck and lorry; whole lorry careers driven by day, at night and with a break in the middle) | 6.3 |
| [x] | Bus with its jobs (26 December: three whole careers driven, by day, at night and with a break; nobody parks in its way, stops keep clear of corners, autodrive takes the right lane before a crossing) | 6.4 |
| [ ] | Fuel and charging stops (3) | 6.5 |
| [ ] | Parking challenges (13) | 6.6 |
| [ ] | Released as 2.0.0, kept apart from the 1.0.0 fixes | 1 |
| [ ] | One branch, frequent local commits, no push | 1 |
| [ ] | Tested and fixed in a loop before handover | 8 |
| [ ] | Documents updated and committed locally | 7 |

## 11. Your notes from the first try (25 December)

You played an early state of 2.0.0 and sent these. They are part of the same release, and each is ticked only when it has
been looked at in the game itself.

| Done | Your note | What will be done |
|---|---|---|
| [ ] | 1. The map widget is too big; make it round | A round, smaller sat-nav. Its size can still be changed in the settings |
| [ ] | 2. A white box at the top left of the loading screen | Found and removed, at every window size and on both systems |
| [ ] | 3. The landing video costs too much; no moving backgrounds elsewhere | A slideshow of high-resolution pictures of the game; still pictures behind settings and every other page. No world is worked out until you drive |
| [ ] | 4. Turning with the keyboard is very hard | Keyboard steering made again: quick at low speed, calm at high speed, easy to hold a lane and to take a town corner, in all 13 vehicles |
| [ ] | 4. The logo and the app icon are not good | A new, creative logo and icon, shown at every size they are used |
| [ ] | 5. The opening screen needs the logo and loading text | Both from the first picture on, saying what is being done, so that it never looks stuck |
| [ ] | 6. Look for updates at every launch | If there is a newer release, a window asks: Install now, Install on quit, Skip. No connection, no waiting, no message |
| [ ] | 7. H-shifters mostly have six gears and reverse | No vehicle with a gear lever needs more than six forward gears and reverse; the lorry's twelve are six in two ranges, changed with a button |
| [ ] | 8. Run well on modest computers | Measured and tuned quality levels down to old laptops with built-in graphics, chosen by the game itself |
| [ ] | 9. Autodrive drove straight over a roundabout | Autodrive and traffic follow every roundabout and junction |
| [ ] | 10. The wheel's rotation should be adjustable | Rotation in degrees for your own wheel and for the car's, by hand or by itself, with a picture that shows both turning |
| [ ] | 11. The career must be flawless, varied, interesting and realistic | More kinds of jobs for each trade, people and firms with names, a reputation that opens better work, and every kind run from offer to pay in tests |

## 12. Your notes on the pictures (25 December, evening)

You looked at 24 pictures of the work in progress. These are required for 2.0.0: without them the version is not complete.
They come before anything new; steady running and driving feel come first of all.

| Done | Your note | What will be done, and how it is checked |
|---|---|---|
| [ ] | 1. Cars look slightly detached from the road, above all in snow and rain | A soft dark contact shadow under the body and at each tyre in every light, also when the sky is grey, the road wet or white; tyres that sit in the snow and press the water aside; body and wheels that visibly work on their springs over bumps, under braking and in bends. Checked with close pictures of all 13 vehicles, the traffic and the trailers on dry, wet and snowy road, by day and night, and by measuring the gap between tyre and drawn road |
| [ ] | 2. Cities are less convincing than nature | More distinct outlines of buildings (stepped towers, gables, corner towers, domes, set-back tops, roofs with chimneys, tanks and masts), so that no two streets have the same skyline, and more at street level: shop fronts with depth, doors, signs, awnings, entrances, bins, bikes, planters, kiosks, stairs. Without losing the frame rate: checked with pictures side by side before and after, and with the cost in milliseconds |
| [ ] | 3. Career and dealer screens need hierarchy, larger vehicles and clear comparisons | A large picture of the vehicle, one main thing on each page, a comparison of the one you look at with the one you own (speed, pull, load, tank, running cost, which jobs it opens), and a moment that rewards you: job paid, licence passed, vehicle bought, level reached |
| [ ] | 4. The gate to release is a whole career journey | For every trade, one test drives it all in one go: accept a job, load or collect passengers, find the way, finish, earn the money, save, quit the game, start it again and go on from there, also when quitting in the middle of the job. Car, taxi, box truck, lorry and bus must each pass, or 2.0.0 is not handed over |
| [ ] | 5. Steady running and driving feel before new features | No new features. 60 pictures a second, smooth steering, working junctions and safe career saves are measured in the last round and shown to you as figures |
| [ ] | 6. Free drive stays apart from the career | Free drive keeps every vehicle, has no money and changes nothing in the career; a test holds it |
| [ ] | 7. The Windows test on GitHub sometimes does not know WheelDevice | Cause proven in a clean copy, one single import that must succeed before tests start side by side, all physics and wheel tests passing, none skipped, the physics unchanged. No release until this is verified |

## 13. Found by the owner while driving (25 December), all needed for 2.0.0

Seen in the version of that morning. Each is ticked off only after it has been tried again in the joined version.

**Tried again on 26 December, late afternoon, all fifteen: none of them is left.** 69 tests (kerbs, map, houses, drives, signs, every vehicle on the keys, traffic, every kind of turn) pass; the picture, the cockpit in tall grass, the lorry, traffic cars, the rear of the car and the title page were looked at. The picture is as sharp at 100 km/h as at rest. What the computer cannot judge is the feel of a real trackpad and of a real steering wheel. Found on the way and put right: autodrive took no notice of people on the road; now it waits for them as the traffic does.

1. **Blurred view.** Everything but the display was soft while driving. The picture must stay sharp on every level: the automatic resolution never falls so far that it shows, and movement is not smeared.
2. **No way back onto the road.** After leaving the road, kerbs and pavements stop the car. Every vehicle must get back up a normal kerb, slowly and at a slant, from grass and from a standstill.
3. **Map by trackpad.** Two fingers move the map wildly, and moving and zooming are not smooth. The map must follow the fingers exactly, glide out softly, and zoom smoothly to the pointer.
4. **Grass inside the car.** In the cockpit view, grass comes through the floor when driving over it.
5. **Vehicles that are hard to control.** Every one of the 13 must be easy to steer, brake and place on the keys, without a wheel.
6. **Houses with gaps.** A slit one can look through between wall and gable (pictures 1, 2).
7. **Drives and parked cars.** Drives end in the air or before the road; parked cars stand in the slab, hang over it or float above the slope (pictures 1, 2, 4).
8. **Lorry models.** Torn rear edge of the cab, dents in doors and sides, plain black driving wheels, headlamps like white patches, and a cab so dark that nothing can be made out (pictures 2, 5, 6, 8).
9. **Cars of the traffic.** Wheels sunk into the road, dented sides, broken gap lines (picture 9).
10. **Red light on the road** beside and behind the car, far too strong by day (pictures 2, 3, 6).
11. **The player's car seems to float** from behind: no tyres to be seen (pictures 3, 4).
12. **Lorries at junctions of small streets.** One stands across the whole street, another fills a narrow lane and mounts the pavement (pictures 5, 7, 8). Traffic also stops or passes far too close to the player (pictures 2, 4).
13. **Speed limit.** The display said 100 beside a sign that says 50 (picture 3).
14. **Black title page.** The photograph behind the menu was missing (picture 10). The version shown must be 2.0.0.
15. **"This vehicle has one range of gears"** came up while driving on; it must only come when the player asks for a range, and never by accident (picture 4).

## 14. Two freezes found by the owner (26 December), needed for 2.0.0

Seen in the version of that day. The owner decided that both are put right before 2.0.0 is released.

### 14.1 The garage takes minutes to open

**Seen:** choosing Garage gave a black screen and the Mac's busy pointer. The game did not answer, and the page opened only after a few minutes.

**Cause:** the garage smoothed edges in another way than driving does. For that, every material of the game had to be prepared for the graphics chip once more, all at once, behind the black screen. Measured on a fresh installation: 71 seconds without a picture. The studio's own floor, sky and lamps and the shapes of the vehicles had not been prepared either.

**Put right:** the garage smooths edges as driving does. Studio, vehicles and their pictures are prepared behind the loading screen, a few pieces at a time. Measured on a fresh installation: 0.1 seconds of darkness, and no picture longer than 0.06 seconds. The very first start takes about 9 seconds longer for it, later ones half a second.

### 14.2 The picture freezes on the way to a special place

**Seen:** on the way to a place marked with a purple star, such as the wind farm, the picture stood still while the vehicle went on. It was normal again after the place was passed. After a U-turn the place could be seen without trouble.

**Cause:** when a place is reached for the first time, a photograph of it is taken for the album. It was taken with other settings than the drive is drawn with, so that everything in sight had to be prepared anew. Measured on a fresh installation: 4.1 seconds. It happens once for each place, which is why the second visit was fine.

**Put right:** the photograph is taken exactly as the drive is drawn, in 0.03 seconds, and written to the disk in the background. Airfields, quarries and circuits are no longer built in one go on the way to them.

### 14.4 Left over from the trains and the long drives

- Traffic at its heaviest: one who overtakes can still clip another for half a second (1 drive in 10), and the busiest town
  tried (seed 12, most roadworks, full density) can still jam for some minutes. (Roadworks were mended on 27 December: 9 of 10 drives of 10 minutes with the most roadworks and
  the heaviest traffic passed, the tenth with one wait of 79 seconds.)
- Autodrive: a lorry brushed something loose at
  (-18608, -19820). A bus needs about a minute, forward and back, at (-8259, 2392).
- One piece of the map takes 270 ms to work out with railways. Checked on 27 December: it is made on a thread and holds up nothing
  (55 seconds of driving with the map on: the longest picture took 41 ms).
- Windows, 27 December: the library, the zip and the installer were built on the owner's Mac, and the owner started the game on a
  real Windows PC for the first time.
- WheelDevice on GitHub's Windows test (no. 7 above), checked in clean copies on 27 December. With the list of native libraries
  empty, the scripts of `main` fail with exactly that error; those of 2.0.0 import once more and pass. The scripts of `main` let
  tests start while an import is still running; those of 2.0.0 make them wait (5 of 5 passed). The unlucky moment itself did not
  come up on the Mac in 5 tries with the old scripts, so the last word is GitHub's own Windows test on the pull request. All
  physics and wheel tests passed in the clean copy, none left out, and the change touches four test scripts only.
- Docking with nothing but the keys, truck and lorry with its trailer: checked on 27 December, 6 of 6 in 78 to 103 seconds. It is
  a test of its own now ("into the bays of real yards with keys alone").
- A city at night in the rain, 1080p, High, on the owner's Mac: 73 pictures a second (dry night 74, day 80; a town by day 69).

### 14.3 Stuck beside the road

Found by the owner on 26 December in free drive: off the road by accident, the engine is heard, the speed stays at 0, and only R helps.
It goes into 2.0.0, not 2.5.0: it can happen to anybody in the first minutes, with every vehicle.

- **Cause:** grass, mud and snow give little grip. On wet grass a truck could not pull away on a slope of 5 degrees: one wheel spins, and
  traction control takes the power away.
- **Done:** whoever gives gas on soft ground and does not get away is helped after about a second. The tyres dig in and the driven axles
  lock, forwards and backwards, up steep banks too, and the help fades once the vehicle rolls. Driving that does not get stuck is unchanged.
- **Done:** if something solid is in the way, the display says to try the other direction, or to press R. R works as before.
- **Checked by:** `tests/offroad_test.tscn`. It leaves the road, or stands beside it, at many places, and drives back with nothing but the keys.
  All 13 vehicles, dry, in rain and in snow: 202 of 206 got back by themselves; the other four stood among trees, by buildings or on a steep bank.

## 15. After 2.0.0

Version 2.5.0 brings no new features: faults put right, more speed, lower requirements. Its plan is in [PLAN-2.5.0.md](PLAN-2.5.0.md).
