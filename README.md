# Farther

[![Build and test](https://github.com/YogeshSathasivam/farther/actions/workflows/build.yml/badge.svg)](https://github.com/YogeshSathasivam/farther/actions/workflows/build.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
[![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478cbf.svg)](https://godotengine.org/)

An endless open-world driving game for Windows and Mac. Pick a vehicle, pick a place and drive: the world
is generated as you go, so the road never runs out. Free, open source, no accounts and no internet needed.

![A forest road](docs/screenshots/forest.jpg)

| | | |
|---|---|---|
| ![Coast at dusk](docs/screenshots/coast_dusk.jpg) | ![A city in the rain at night](docs/screenshots/city_rain_night.jpg) | ![Desert](docs/screenshots/desert.jpg) |
| ![Snow](docs/screenshots/snow.jpg) | ![A town](docs/screenshots/town.jpg) | ![The map](docs/screenshots/map.jpg) |
| ![A race circuit](docs/screenshots/circuit.jpg) | ![From the driver's seat](docs/screenshots/cockpit.jpg) | ![The garage](docs/screenshots/garage.jpg) |

**Documentation:** [Playing](docs/playing.md) · [Performance](docs/performance.md) · [Architecture](docs/architecture.md) · [Development](docs/development.md) · [Art](docs/art.md) · [Changelog](CHANGELOG.md)

## What is in it

- **An endless world.** Hills, forest, mountains, desert, coast and farmland, joined by a road network of
  main roads, back roads and gravel tracks, with tunnels through the mountains and villages, towns and cities
  along the way. Every world comes from a number: the same number always gives the same world, so you can share one.
- **Places to find.** Airfields with a runway to stretch out on, quarries, and race circuits that time your
  laps and remember your best in each vehicle. They are marked on the map, which can guide you to them.
- **Eight vehicles.** Hatchback, sports coupe, supercar, muscle car, electric sedan, family SUV, 4x4 pickup and
  box truck. Each has its own engine and sound, gearbox, tyres and handling, and a full interior with working
  dials, mirrors, wipers and indicators. In the garage you can change the paint and its finish, roof
  colour, wheels, brake calipers, rear wing, window tint, ride height, number plate and cabin trim.
- **Driving that reacts.** Tyre grip depends on load, surface and weather. Rain, snow, fog, time of day and
  seasons all change how the car behaves, what you can see and how other drivers act.
- **Traffic you can tune.** Five presets from empty roads to chaos, and sliders for how busy, how fast, how
  lawful and how bold. Traffic lights, queues, overtaking, breakdowns and roadworks. Cones, signs, fences and
  marker posts give way when you hit them, and grass and bushes flatten.
- **Things to do.** Free roaming, routes to any place on the map, deliveries, time trials, a photo mode, and
  an autodrive for when you just want to watch the scenery.
- **Three ways to drive.** A keyboard (or gamepad) with a handful of keys; a steering wheel and pedals; or a
  wheel with an H-shifter and clutch. The game shows only the options that apply to what is plugged in.


## Get the game

| | Download |
|---|---|
| Windows 10 or 11 | [Installer](https://github.com/YogeshSathasivam/farther/releases/download/v1.0.0/Farther-1.0.0-windows-x64-setup.exe) or [zip](https://github.com/YogeshSathasivam/farther/releases/download/v1.0.0/Farther-1.0.0-windows-x64.zip) |
| Mac, Apple silicon or Intel | [Disk image](https://github.com/YogeshSathasivam/farther/releases/download/v1.0.0/Farther-1.0.0-macos-universal.dmg) |

Checksums and older versions are on the [Releases](https://github.com/YogeshSathasivam/farther/releases) page. You can also
[build it from source](#build-from-source).

<details>
<summary>Installing, and the warnings you will see</summary>

The game is not signed with paid certificates, so both systems warn you the first time.

- **Windows:** run the `-setup.exe`, or unpack the `.zip`. If you see "Windows protected your PC", choose
  **More info**, then **Run anyway**.
- **Mac:** open the `.dmg` and drag Farther to Applications. Right-click it and choose **Open**. On macOS 15 and
  later you may need **System Settings › Privacy & Security › Open Anyway** instead.

</details>

The very first start prepares the graphics for your computer, which can take a couple of minutes. After that the
game opens in a few seconds. The first drive then picks a picture quality, which you can change under
**Settings › Graphics**.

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


These are provisional: the game has only been measured on one MacBook Pro with an M3 Pro, where High runs at about
60 frames a second at 1080p in the heaviest scenery. See [Performance](docs/performance.md).

## Controls

Drive with **W A S D** or the arrows, **Space** for the handbrake, **C** for the camera, **F** for autodrive, **M** for the map
and **Esc** for the menu. Gamepads work too. [All the controls](docs/playing.md#controls), and
[how to set up a steering wheel](docs/playing.md#steering-wheels).

## Build from source

You need [Godot 4.8](https://godotengine.org/download), Python 3, SCons, CMake and a C++ compiler.

```bash
git clone --recursive https://github.com/YogeshSathasivam/farther.git
cd farther
tools/build_native.sh macos
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

[Development](docs/development.md) covers Windows, tests, command-line options and making the downloads.

## Known limits

- **Force feedback is experimental.** It has only been tested against a simulated wheel. Start with a low strength.
- **Nobody has played the Windows version yet.** It passes the automated tests on Windows, but those draw
  nothing on screen. The same goes for Intel Macs.
- **Quitting during the very first loading screen** can leave the Mac version frozen, and you have to force it to
  quit. Quitting at any other time is fine.
- Trees and walls do not break; fences, signs, marker posts, bushes and cones do. Bodywork takes no damage.
- Every model is made by the project's own scripts, with no scanned or bought cars, so do not expect the detail
  of a big-studio racing game.

## Contributing

Reports from real steering wheels and Windows PCs are the most useful thing you can send. See
[CONTRIBUTING.md](CONTRIBUTING.md). In the game, **Settings › Interface › Save a problem report** writes a file to
attach to an [issue](https://github.com/YogeshSathasivam/farther/issues/new/choose).

## Licence and credits

Code is under the [MIT licence](LICENSE). The game's own art and sounds are CC0. Textures and rock models come from
[Poly Haven](https://polyhaven.com/) (CC0). The full list is in [CREDITS.md](CREDITS.md).

Inspired by [Slow Roads](https://slowroads.io/). Farther shares the idea and none of its code or assets.
