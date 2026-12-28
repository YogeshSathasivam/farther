# Farther 2.5.0: smoother, faster, better

Starts when 2.0.0 is released. Asked for by the owner on 26 December 2026.

**The rule for this version: no new features.** Only faults put right, what is there made faster, and what is there made better. An idea for something new goes on a list for a later version.

**What comes first:** smooth driving. When looks and smoothness pull in different directions, smoothness wins.

## 0. A rare crash, first of all

- **Seen once, on 28 December 2026,** in a test on the Mac that took a lorry job up again from the menu. The engine (Godot 4.8) was reading a vehicle's file on a thread and preparing how its shape is drawn, while other shaders were still being compiled.
- **Not seen again** in 245 trips from the menu into a drive and back, nor when reading files and making materials side by side for minutes. Those trips had no job in hand, which is the next thing to try.
- **To do:** find it with a build of the engine that names its functions, look for a report or a mending in newer versions of the engine, and until then keep the reading of vehicle files apart from the compiling of shaders.
- **Seen on the way:** every trip back to the menu leaves a small picture view in memory. The screen "Putting the car away" (`game/ui/warm_up.gd`, `only_cover`) makes one, never uses it and never frees it.

## 1. Freezes like the two found in 2.0.0

The owner found two freezes on 26 December: the garage took minutes to open, and the picture stood still on the way to a special place. **Both are put right in 2.0.0** ([PLAN.md](PLAN.md), section 14). This version looks for others of the same kind, before a player finds them:

- Open every page and every part of every page for the first time, on a fresh installation.
- Drive up to everything there is for the first time: each kind of town, junction, bridge, tunnel, yard, station, animal, weather and hour.
- Change vehicle, view, quality level and window size while driving. Known already: choosing another way to smooth edges in the settings can stop the picture for a minute, for the reason found in the garage.
- Known already: the first time a new kind of vehicle or house comes into sight on a fresh installation, the picture stops for a quarter to half a second, once for each. Its material has been prepared at the start, but not for the way its shape is made up. Prepare the pairs of both, several at the same time, so that the first start does not get longer.
- Seen while mending the two freezes: tiny dots along the bright highlights of the vehicle in the garage, which the slow way of smoothing used to hide.
- **Done when** none of it stops the picture for longer than 50 ms, and whatever needs more than half a second shows that it is working.

Anything the owner notes while playing 2.0.0 is added here.

## 2. Smooth driving

- **Measure first.** Record how long every picture takes on fixed routes: city, town, forest, coast, motorway, rain at night, and up to each special place. The worst moments count, not only the average.
- **First time and second time.** Measure each route on a fresh installation as well. That is what a new player gets, and what our tests have missed so far.
- **Target on the owner's Mac, 1080p, High: 70 pictures a second or more, everywhere.** That includes city centres, rain and night, not only the open road. Last measured by day on 2.0.0: city 72, forest 67. Measured again on 27 December: city 80 by day, 74 at night, 73 at night in the rain; a town by day 69. In the slowest 1% it is 44 to 55.
- **The game holds itself to 60 today** on a screen with 120 pictures a second, so that each stays on the screen equally long. To show 70 or more, that has to change as well.
- **No stutter:** no picture longer than 50 ms while driving, and no more than one in a hundred longer than 20 ms.
- **Work in the background:** find whatever is still built in one go while driving, and split it up.
- **Memory:** an hour's drive must not use more and more of it.
- **Steering and controls:** the same feel at every number of pictures a second, and no delay on keys, wheel or pad.

## 3. Lower minimum requirements

- Write down what 2.0.0 needs today: processor, graphics card, memory, graphics memory, and room on the disk.
- Bring each of them down: smaller pictures and models where nobody sees the difference, less kept in memory, fewer things worked out at once, a smaller download.
- Low must stay smooth and still look good on a weak computer. Measure on a real one, and on Windows.
- Choose the right quality level by itself on the first start.
- Put the new requirements into the README only after they have been measured.

## 4. Graphics

- Draw less that nobody can see: things behind houses and hills, very small and very distant ones.
- Fewer separate things to draw in city centres.
- Shadows, reflections, rain and wet roads: the same look for less work.
- No visible change of detail, nothing that appears suddenly, no flicker.
- Each quality level must look clearly different and cost what it should.

## 5. Environment

- Changes of time, weather and light without a jolt.
- Grass, trees and fields: denser near the road, cheaper far away.
- Edges between town and country, and between kinds of land, that look natural.
- Water, bridges, tunnels and slopes: no gaps, no holes, no hard edges.

## 6. Where things stand

- Nothing floats, sinks, leans or stands inside something else: houses, trees, signs, lamps, benches, fences, parked cars.
- Nothing stands in a lane, a drive, a junction or a door.
- Signs and lamps where a driver can see them, and where they make sense.
- Special places fit their land, and have a proper way in.
- An automatic check over many parts of the world, and pictures looked at by eye.

## 7. Map

- The full map opens at once, and moves and zooms at 70 pictures a second, by mouse, trackpad and keys.
- The small map costs next to nothing while driving.
- What it draws is worked out once and kept, not every time.
- Names, roads and places appear without popping in, and never cover each other.

## 8. What is there, made better

- **Traffic:** no jam that never clears, sensible behaviour at junctions and around things that stand in the road. Seen once on 26 December: near roadworks, with traffic, two vehicles stood in each other for 4 seconds in the test "traffic, roadworks on most roads"; it did not come back in the six runs after it. Run it with `--verbose`, which names the two.
- **Vehicles:** go over the handling of all 13 again, on keys, pad and wheel.
- **Career:** every kind of job played through; unclear words, waits and dead ends put right.
- **Directions:** right the first time, and quick to find a new way.
- **Menus:** every page opens at once and looks finished.

Anything the owner notes while playing 2.0.0 is added to section 1.
- Tiny gaps in terraces, mostly at low walls: `kit_gaps_test -- --only=terrace --rays=2080` finds 13 rays of 224,640 that get through (flats 2). The normal, shorter test passes.

## 9. Order of work

1. Measure on a quiet Mac, on a fresh installation: menus, routes, special places, map. Write down today's requirements.
2. Other freezes (section 1), the longest first.
3. 70 pictures a second on High, and no stutter.
4. Lower requirements.
5. The map.
6. Where things stand, then the environment.
7. Traffic, vehicles, career, directions and menus.
8. The whole test again on Mac and Windows, then the owner plays it.

## 10. Ready when

- Section 1 meets its "Done when".
- High runs at 70 pictures a second or more on the owner's Mac, without stutter, and the requirements are lower than those of 2.0.0. The figures from before and after are written down.
- Every test of 2.0.0 still passes, and none was removed or made easier.
- The owner has played it and is content.
- There is nothing new in it that was not in 2.0.0.
