# How Farther is built

The game is a Godot 4.8 project. GDScript runs the game; a C++ library does the work that has to be fast.

```mermaid
flowchart TD
    main["main.gd: menus and loading"] --> session["drive_session.gd: one drive"]
    session --> world["world/: land, roads, towns, sky"]
    session --> vehicle["vehicle/: the player's car"]
    session --> traffic["traffic/: other cars"]
    session --> acts["activities/: routes, trials, map data"]
    session --> people["people/: people and animals"]
    acts --> career["career/: jobs, money, licences"]
    session --> audio["audio/: everything you hear"]
    session --> hud["ui/: driving display"]
    world --> gen["C++ WorldGen"]
    vehicle --> sim["C++ VehicleSim"]
    vehicle --> controls["core/controls.gd"]
    controls --> wheel["C++ WheelDevice"]
    audio --> synth["C++ SynthStream, SoundForge"]
```

## Folders

| Folder | What is in it |
|---|---|
| `game/core/` | Settings, input, force feedback, graphics options, command-line options, the problem report |
| `game/world/` | Terrain, roads, plants, towns, tunnels, landmarks, sky and weather |
| `game/vehicle/` | Vehicle data, the physics body, models, cameras, instruments, autodrive |
| `game/traffic/` | Other road users |
| `game/activities/` | Route guidance, trials, laps, place names, the album |
| `game/career/` | Jobs of every trade, money, licences, fuel, parking |
| `game/people/` | People, animals, passengers and their voices |
| `game/update/` | Finding and installing new versions |
| `game/audio/` | What the car and the country sound like, and the music player |
| `game/ui/` | Menus, garage, map, driving display, photo mode |
| `game/shaders/`, `game/render/` | Shaders and motion blur |
| `game/track/` | A flat proving ground for testing cars |
| `native/src/` | The C++ library: `world/`, `vehicle/`, `wheel/`, `audio/` |
| `native/thirdparty/` | godot-cpp and SDL, as git submodules |
| `assets/` | Everything the game loads, ready to use |
| `tests/` | Automated tests. `tests/probes/` prints figures for tuning by hand |
| `tools/` | Building, testing and packaging. `tools/art/` makes the art |

`Settings` and `Controls` are the only two autoloads. Everything else is created by `main.gd` or by the drive.

## Ideas worth knowing before you change something

**The world is a pure function of its number.** `WorldGen` works out height, roads, places and plants from the
seed and the position alone. Nothing may depend on the order places are visited in. `determinism_test` checks it.

**The scene's origin moves with the player.** Coordinates stay small, so nothing shakes far from the start.
Anything that keeps a position in the scene for longer than a moment must add itself to `World.shifted`, or work
in world coordinates (`origin_x`, `origin_z`).

**Slow work goes through `JobQueue`.** Terrain, roads and towns are worked out on background threads and handed
over on the main thread within a time budget for each frame. Doing it directly shows up as stutter.

**A vehicle is rays and a solver.** `vehicle.gd` casts a ray for each wheel at 120 steps a second and passes
the contacts to `VehicleSim`, which returns one force and one turning force. Jolt handles collisions. All vehicle
data, in real units, is in `vehicle_specs.gd`; physics, cameras, force feedback and sound all read it from there.

**Traffic is not simulated the same way.** Those cars follow their lane until something hits them, then become
loose bodies until they recover.

**Sound is made, not played.** Engine, tyres, wind and rain are generated on the sound card's own thread, so a
slow frame cannot make them crackle. Short sounds are worked out once at the start. There are no recordings.

**A wheel can be simulated.** `sim_wheel.gd` behaves like a Logitech G29, which is how force feedback is tested
without one. The forces are capped, and drop to zero on pause, when the game loses focus and after a crash.
