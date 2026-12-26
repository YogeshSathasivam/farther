# Farther 2.5.0: smoother, faster, better

Starts when 2.0.0 is released. Asked for by the owner on 26 December 2026.

**The rule for this version: no new features.** Only faults put right, what is there made faster, and what is there made better. An idea for something new goes on a list for a later version.

**What comes first:** smooth driving. When looks and smoothness pull in different directions, smoothness wins.

## 1. Found by the owner while playing 2.0.0 (26 December)

### 1.1 The garage takes minutes to open

**Seen:** choosing Garage gave a black screen and the Mac's busy pointer. The game did not answer, and the page opened only after a few minutes.

**Known so far:** the screen goes dark first, and then the whole studio and the first vehicle are built in one go, with nothing on the screen and no answer to the player.

**To check:**
- How much of the time goes into preparing the graphics card's programs the first time, on a new installation. That can be the longest part, and would explain why it happens only once.
- How much goes into loading the vehicle, the lights and the floor.
- Whether other work on the Mac made it worse. Automatic tests were running at the time, so measure on a quiet Mac first.

**To do:** prepare the studio and its programs ahead of time, behind the loading screen or in small steps from the menu. Load the vehicle in the background.

**Done when**, on a fresh installation with nothing prepared:
- the garage answers at once, and shows a loading picture that moves if it needs more than half a second
- it is open within 3 seconds the first time, and within 1 second after that
- the busy pointer never appears
- the same holds for the career, the dealer and the drive set-up

### 1.2 The picture freezes on the way to a special place

**Seen:** on the way to a place marked with a purple star, such as the wind farm, the picture stood still while the vehicle went on. It was normal again after the place was passed. After a U-turn the place could be seen without trouble.

**Known so far:** a special place is prepared in the background only when the game learns of it from more than 500 m away. Closer than that, it is built all at once in the middle of the drive. That it worked the second time fits: by then it was already built.

**To check:**
- Whether that is the cause, or the first showing of its materials, or both.
- Every kind of special place, not only the wind farm.
- Coming at full speed, by day, by night and in rain.

**To do:** never build a place in one go while driving. Learn of places earlier, build them in small steps, and prepare their materials during loading.

**Done when:** driving up to each kind of place for the first time, at 130 km/h, on a fresh installation, no picture takes longer than 50 ms, and the place is complete before it can be made out.

## 2. Smooth driving

- **Measure first.** Record how long every picture takes on fixed routes: city, town, forest, coast, motorway, rain at night, and up to each special place. The worst moments count, not only the average.
- **First time and second time.** Measure each route on a fresh installation as well. That is what a new player gets, and what our tests have missed so far.
- **Targets at 1080p on the owner's Mac:** 60 pictures a second everywhere on High, no picture longer than 50 ms while driving, and no more than one in a hundred longer than 20 ms.
- **Less powerful computers:** Low must stay smooth and still look good. Measure on a real one, and on Windows.
- **Work in the background:** find whatever is still built in one go while driving, and split it up.
- **Memory:** an hour's drive must not use more and more of it.
- **Steering and controls:** the same feel at every number of pictures a second, and no delay on keys, wheel or pad.

## 3. Graphics

- Draw less that nobody can see: things behind houses and hills, very small and very distant ones.
- Fewer separate things to draw in city centres.
- Shadows, reflections, rain and wet roads: the same look for less work.
- No visible change of detail, nothing that appears suddenly, no flicker.
- Each quality level must look clearly different and cost what it should.

## 4. Environment

- Changes of time, weather and light without a jolt.
- Grass, trees and fields: denser near the road, cheaper far away.
- Edges between town and country, and between kinds of land, that look natural.
- Water, bridges, tunnels and slopes: no gaps, no holes, no hard edges.

## 5. Where things stand

- Nothing floats, sinks, leans or stands inside something else: houses, trees, signs, lamps, benches, fences, parked cars.
- Nothing stands in a lane, a drive, a junction or a door.
- Signs and lamps where a driver can see them, and where they make sense.
- Special places fit their land, and have a proper way in.
- An automatic check over many parts of the world, and pictures looked at by eye.

## 6. What is there, made better

- **Traffic:** no jam that never clears, sensible behaviour at junctions and around things that stand in the road.
- **Vehicles:** go over the handling of all 13 again, on keys, pad and wheel.
- **Career:** every kind of job played through; unclear words, waits and dead ends put right.
- **Map and directions:** quick to open, smooth to move, right the first time.
- **Menus:** every page opens at once and looks finished.

Anything the owner notes while playing 2.0.0 is added to section 1.

## 7. Order of work

1. Measure on a quiet Mac, on a fresh installation: menus, routes, special places.
2. The garage (1.1) and the special places (1.2).
3. Other freezes, the longest first.
4. Pictures a second and memory.
5. Where things stand, then the environment.
6. Traffic, vehicles, career, map and menus.
7. The whole test again on Mac and Windows, then the owner plays it.

## 8. Ready when

- Both faults in section 1 meet their "Done when".
- The targets in section 2 are met, with the figures from before and after written down.
- Every test of 2.0.0 still passes, and none was removed or made easier.
- The owner has played it and is content.
- There is nothing new in it that was not in 2.0.0.
