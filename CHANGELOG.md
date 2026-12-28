# Changelog

Changes that matter to someone playing or building the game. The layout follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [2.0.0] - 2026-12-28

### Added

- A career: deliveries, taxi, box truck, lorry and bus, with money, licences, a home, and vehicles of your own. Free drive stays apart from it, with nothing locked.
- Five vehicles, making thirteen: a small classic, a camper van, a taxi, a city bus and a lorry with trailers.
- Towns with people in them, new buildings and streets, motorways, bridges and roundabouts.
- Railways across the country, with stations outside the towns, passenger and freight trains that keep a timetable, and level crossings with lights, bells and barriers where the traffic waits.
- Farm animals and deer, northern lights and rainbows, sights to photograph, and an album.
- Hands on the steering wheel, which turns with yours, and a free look all round with the mouse.
- The game looks for new versions when it starts, and can put them in by itself. Settings › Interface turns that off.
- Fuel and charging, parking challenges, and trailers that can be hitched and backed up.

### Changed

- Steering on keys is calm and exact, and the picture no longer shakes in bends.
- A round navigation display, and a new map that is sharp at every size and works with a trackpad.
- A new logo, opening, title, loading screens and menus.
- Autodrive takes roundabouts and junctions as a careful driver does, gets into the right lane in time, and waits for people.
- Every setting of a vehicle can be its own: steering, force, aids, gearbox and view.

### Fixed

- Roadworks no longer bring a road to a halt: autodrive finishes going round the works truck even when it has to stop beside it, whoever has begun to stop for the other side stays stopped, and the works go when their truck is gone.
- Autodrive gives a heavy vehicle enough gas to get away with its wheels turned. A bus that had to stop in a roundabout took itself for stuck and backed out over the kerb.
- Traffic no longer pulls out in front of somebody who is still coming out of the junction before.
- A car that waited for you at a junction without lights no longer pulls out in front of you once it has rolled up to its line.
- A trailer is no longer hitched twice when you hitch it yourself while “Hitch it for me” is at work. The second coupling was never let go, and the old trailer stayed on the lorry.
- A bus on autodrive that has to turn in several goes no longer stays stuck beside a car that cannot make room: after a wait it steers past it.
- A destination that is picked while the way to another is still being worked out is no longer ignored, and a route given up in that moment does not come back.
- A world's number gives the same towns on Windows as on a Mac. The compilers rolled some of the dice in another order, and rounded differently.
- A car that finds its road full really takes another one, and nobody drives through the last car of a queue.
- The bus timetable leaves time for lights, corners and people getting on, and autodrive stops at the marked place in bends too.
- The hint to stop inside the marked place only comes close to it, not while waiting at a light before it.
- A red light only counts in the career when that junction was driven through, not when the sat-nav was on the road beside for a moment.
- A bus on autodrive keeps its nose off the pavement when it pulls in or changes lanes, so it no longer hits signs and lamps, and it never waits for ever at a stop close behind a corner.
- A job's card shows the whole address, on two lines when it is long, and the button hints keep clear of the words beside the round map.
- Autodrive stops for whoever stands or walks in its lane, in bends too, and passes people beside it at walking pace.
- A drive that is asked for in the hills, the forest or at the coast begins there, and at the coast by the sea.
- The place, the time and the weather beside the round map can be read over a bright road.
- A vehicle that has left the road gets back by itself from grass, mud, snow and slopes, instead of standing there with spinning wheels.
- A trailer stands properly behind its lorry after a jump, a tow or the parking help.
- No more steps in the gates of yards, and no street lamp where a lorry swings in.
- The mouse arrow no longer shows while driving, and the view no longer stops part of the way round.
- Grass no longer grows through the floor of the car.
- Vehicles get back onto the road over a kerb.
- Two vehicles that meet in a narrow street get past each other, so no long queue stands behind them.
- No house stands in the corner of a junction any more.
- Trailers in traffic stay on the road, with their shadow, when they come off a bridge.
- Pictures in the album are taken from where the place can be seen, not from behind a tree.
- Long freezes when the garage opened for the first time and on the way to special places.

## [1.0.0] - 2026-12-25

The first public release.

### Added

- Two vehicles, a muscle car and an SUV, making eight. All have new bodies, full interiors, working dials and mirrors.
- A garage: paint, finish, roof colour, wheels, calipers, rear wing, tint, ride height, number plate and trim.
- Race circuits with lap times, airfields, quarries, tunnels, and roadside fences that break.
- Wipers, indicators, rain on the glass, and grass and bushes that flatten.
- A preparation screen for the first start, in place of a blank window.
- A Mac build for both Apple silicon and Intel.

### Changed

- New sky, clouds, light, shadows, foliage, roads and car paint.
- New sound throughout, generated on the sound card's own thread.
- New menus, map, loading screen and driving display, usable with a gamepad alone.
- Retuned physics and cameras for each vehicle.

### Fixed

- Vehicles no longer turn by themselves when a drive starts.
- Much less stutter as the world loads.
- Headlights no longer white out the view on Ultra in fog or rain.
- The game no longer hangs when it is closed while a drive is still loading. This mostly affected computers with
  few processor cores.
- A rare crash in the first seconds of loading a drive, caused by a fault in Godot 4.8 that the game now avoids.
- The menu music is ready sooner, and no longer holds up the other sounds for so long on slower computers.

[Unreleased]: https://github.com/YogeshSathasivam/farther/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/YogeshSathasivam/farther/compare/v1.0.0...v2.0.0
[1.0.0]: https://github.com/YogeshSathasivam/farther/releases/tag/v1.0.0
