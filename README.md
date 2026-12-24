# Farther

An endless open-world driving game for Windows and Mac. Pick a vehicle, pick a place and drive: the world
is generated as you go, so the road never runs out. Free, open source, no accounts and no internet needed.

Built with [Godot 4.8](https://godotengine.org/).

![A forest road](docs/screenshots/forest.jpg)

| | | |
|---|---|---|
| ![Coast at dusk](docs/screenshots/coast_dusk.jpg) | ![A city in the rain at night](docs/screenshots/city_rain_night.jpg) | ![Desert](docs/screenshots/desert.jpg) |
| ![Snow](docs/screenshots/snow.jpg) | ![A town](docs/screenshots/town.jpg) | ![The map](docs/screenshots/map.jpg) |

## What is in it

- **An endless world.** Hills, forest, mountains, desert, coast and farmland, joined by a road network of
  main roads, back roads and gravel tracks, with villages, towns and cities along the way. Every world comes
  from a number: the same number always gives the same world, so you can share one.
- **Six vehicles.** Hatchback, sports coupe, supercar, electric sedan, 4x4 pickup and box truck. Each has its
  own engine, gearbox, tyres and handling, a cockpit view, and paint and set-up you can change.
- **Driving that reacts.** Tyre grip depends on load, surface and weather. Rain, snow, fog, time of day and
  seasons all change how the car behaves, what you can see and how other drivers act.
- **Traffic you can tune.** Five presets from empty roads to chaos, and sliders for how busy, how fast, how
  lawful and how bold. Traffic lights, queues, overtaking, breakdowns and roadworks with knock-over cones.
- **Things to do.** Free roaming, routes to any place on the map, deliveries, time trials, a photo mode, and
  an autodrive for when you just want to watch the scenery.
- **Three ways to drive.** A keyboard (or gamepad) with a handful of keys; a steering wheel and pedals; or a
  wheel with an H-shifter and clutch. The game shows only the options that apply to what is plugged in.

## Download and install

Get the latest files from the **Releases** page.

**Windows** (`Farther-…-windows-x64-setup.exe`, or the `.zip` if you prefer no installer)

The game is not signed with a paid certificate, so Windows may show "Windows protected your PC".
Choose **More info**, then **Run anyway**.

**Mac** (`Farther-…-macos-arm64.dmg`, Apple Silicon only)

Open the disk image and drag Farther to Applications. The game is not notarised by Apple, so the first time
right-click it and choose **Open**. On macOS 15 and later you may need **System Settings › Privacy &
Security › Open Anyway** instead.

The first drive measures your computer for a few seconds and picks a picture quality. You can change it at
any time under **Settings › Graphics**.

## Requirements

| | Minimum | Recommended |
|---|---|---|
| Target | 1080p, Low, 30 fps or more | 1080p, High, 60 fps |
| Windows | Windows 10, 64-bit | Windows 11 |
| Mac | Apple M1, macOS 14 | M3 Pro or better |
| Processor (PC) | 4 cores, such as Core i5-6600K or Ryzen 5 1600 | 6 cores, such as Core i5-12400 or Ryzen 5 5600 |
| Graphics (PC) | GTX 1050 Ti or RX 570, 4 GB, Vulkan | RTX 3060 or RX 6600 |
| Memory | 8 GB | 16 GB |
| Disk | 1 GB | 1 GB, on an SSD |

**These are provisional.** The game has only been measured on one machine, a MacBook Pro with an M3 Pro.
The PC figures are estimates until players confirm them. Intel Macs are not supported.

Measured on the M3 Pro, drawing 1920×1080 pixels, in frames per second:

| Preset | Forest (heaviest) | Farmland | City |
|---|---|---|---|
| Low | 100 | 115 | 130 |
| Medium | 69 | 83 | 98 |
| High | 53 | 66 | 79 |
| Ultra | 29 | 40 | 48 |

With "Keep the frame rate up" on (the default), the game lowers the sharpness a little in heavy places to stay
at your target.

## Controls

| Key | Action | Key | Action |
|---|---|---|---|
| W A S D or arrows | Drive | Space | Handbrake |
| E / Q | Gear up / down | C | Camera |
| F | Autodrive on or off | O | Autodrive mode |
| M | Map | Tab | Things to do |
| P | Photo mode | R | Back on the road |
| L / H | Lights / horn | Z X B | Look left, right, back |
| T / Y | Time of day / weather | N / . | Music on or off / next track |
| V | Next vehicle | G | Low range (4x4) |
| F1 | Hide the display | Esc | Pause and settings |

Every key can be changed under **Settings › Controls**. Gamepads work too.

### Steering wheels

Plug the wheel in before you start the game. For Logitech wheels on Windows, install G HUB, leave the wheel
at 900° and switch its centring spring off. Then open **Settings › Wheel › Open the wheel test** and follow
the guided set-up: it finds the pedals and shifter, checks which way the forces push, and saves a report.

> **Force feedback is experimental.** It has been built and tested against a simulated wheel only, not yet a
> real one. Start with a low strength and keep your hands clear while the wheel tests itself. Forces are
> capped and drop to zero on pause, crash recovery or when the game loses focus. Reports from real wheels are
> very welcome: attach the file the wheel test saves.

A wheel with an H-shifter and clutch turns on manual gears, clutch bite, stalling (optional) and low range
for the 4x4 the first time you select a gear with it.

## Not there yet

Being straight about what version 1.0 does not do:

- **Nobody has driven it with a real wheel yet**, and the Windows version has been built but not yet played
  on a Windows PC. Both are expected to need a round of fixes.
- Wipers and indicators are modelled on the cars but do not work, and there is no rain on the glass.
- You can change a vehicle's paint, assists, gearbox and steering, but not its wheels, plate or ride height.
- Signs and roadworks cones can be knocked over; fences and trees cannot, and grass does not flatten.
- There are no tunnels, and no special landmarks such as airfields, quarries or race circuits.
- The picture is a long way ahead of a browser game but well short of a big-studio racing game, cars most
  of all: every model is generated by the project's own scripts, with no scanned or bought assets.

## If something goes wrong

**Settings › Interface › Save a problem report** writes a text file with your system details, changed
settings and the end of the game's log. Attach it when you open an issue. Nothing is ever sent anywhere by
the game itself.

## Build it yourself

You need [Godot 4.8](https://godotengine.org/download), Python 3 with [SCons](https://scons.org/),
[CMake](https://cmake.org/) and a C++ compiler (Xcode's tools on a Mac; MinGW-w64 for the Windows library).

```bash
git clone --recursive <this repository>
cd farther
tools/build_native.sh macos      # or: tools/build_native.sh windows  (cross-built with MinGW-w64)
```

Then open the folder in Godot and press Play, or run it from a terminal:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

The art the game loads is stored in the repository, so nothing else needs fetching. To rebuild it from the
Poly Haven originals, run `tools/fetch_assets.py` and then `tools/build_assets.py` (needs Blender).

| Task | Command |
|---|---|
| Run every automated test | `tools/test_all.sh` (add `quick` for a shorter run) |
| Measure frame rates | `tools/bench.sh "low medium high ultra" "1 5 7"` |
| Make the downloads | `tools/package.sh` (needs Godot's export templates; `makensis` for the Windows installer) |

Where things live: `game/` is the game (GDScript and shaders), `native/src/` is the C++ library (vehicle
physics, world generation, engine sound, steering wheels), `tools/` builds art and packages, `tests/` holds
the automated tests. `PLAN.md` is the original design.

## Licence and credits

Code is under the [MIT licence](LICENSE). The game's own art and sounds are CC0. Textures and rock models
come from [Poly Haven](https://polyhaven.com/) (CC0). The full list is in [CREDITS.md](CREDITS.md).

Inspired by [Slow Roads](https://slowroads.io/). Farther shares the idea and none of its code or assets.
