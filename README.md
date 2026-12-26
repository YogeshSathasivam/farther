# Farther

[![Build and release](https://github.com/YogeshSathasivam/farther/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/YogeshSathasivam/farther/actions/workflows/build.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

An endless open-world driving game for Windows and Mac. Pick a vehicle, pick a place and drive: the world
is made as you go, so the road never runs out. Drive freely, or make a career of it with a taxi, a van, a truck or a bus.
Free, no accounts and no internet needed.

**Designed and built by Yogesh · [yogeshdesign.com](https://yogeshdesign.com)**

![The title screen of Farther](docs/screenshots/title.jpg)

| | | |
|---|---|---|
| ![A road out of the forest](docs/screenshots/forest.jpg) | ![Evening near the coast](docs/screenshots/coast_dusk.jpg) | ![Desert](docs/screenshots/desert.jpg) |
| ![A bus in a town](docs/screenshots/town.jpg) | ![A city street](docs/screenshots/city.jpg) | ![Snow](docs/screenshots/snow.jpg) |
| ![From the driver's seat](docs/screenshots/cockpit.jpg) | ![The garage](docs/screenshots/garage.jpg) | ![The career](docs/screenshots/career.jpg) |

**Documentation:** [Playing](docs/playing.md) · [Performance](docs/performance.md) · [Architecture](docs/architecture.md) · [Development](docs/development.md) · [Art](docs/art.md) · [Changelog](CHANGELOG.md)

## What is in it

- **An endless world.** Hills, forest, mountains, desert, coast and farmland, joined by motorways, main roads,
  back roads and gravel tracks, with bridges, tunnels, roundabouts, villages, towns and cities along the way. Every
  world comes from a number: the same number always gives the same world, so you can share one.
- **A career.** Start with a little money and work your way up: parcels and deliveries, taxi trips, loads for a box
  truck, and bus lines with stops, passengers and a timetable. Earn licences, buy and improve vehicles of your own, and
  stop whenever you like: a job goes on where you left it.
- **Free drive, kept apart from it.** No money and nothing locked. All thirteen vehicles from the first minute.
- **Thirteen vehicles.** From a small classic to a supercar, a taxi, a camper van, a twelve-metre bus and a lorry with
  trailers. Each has its own engine and sound, gearbox, tyres and handling, and a full interior with working dials,
  mirrors, wipers and indicators. The driver's hands turn the wheel with you.
- **People and animals.** People walk, wait, cross and shop, and get on and off your bus or into your taxi. Cows, sheep
  and horses stand in the fields, and deer live in the forests.
- **Driving that reacts.** Tyre grip depends on load, surface and weather. Rain, snow, fog, time of day and
  seasons all change how the car behaves and what you can see. On some nights there are northern lights.
- **Traffic you can tune.** Five presets from empty roads to chaos, and sliders for how busy, how fast, how
  lawful and how bold. Traffic lights, queues, overtaking, breakdowns and roadworks.
- **Places to find.** Airfields, quarries, race circuits that time your laps, and sights to photograph for your album.
- **More to do.** Routes to any place on the map, time trials, parking challenges, a photo mode, and an autodrive for
  when you just want to watch the scenery.
- **Three ways to drive.** A keyboard or gamepad; a steering wheel and pedals; or a wheel with an H-shifter and clutch.


## Get the game

**[Download the newest version](https://github.com/YogeshSathasivam/farther/releases/latest)** and pick the file for your computer:

| | File ending in |
|---|---|
| Windows 10 or 11 | `windows-x64-setup.exe` (installer) or `windows-x64.zip` |
| Mac, Apple silicon or Intel | `macos-universal.dmg` |

You can also [build it from source](#build-from-source).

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
| Disk | 2 GB | 2 GB, on an SSD |


These are provisional: the game has only been measured on one MacBook Pro with an M3 Pro, where High at 1080p by day
runs at 67 frames a second or more in a forest and 72 in a city. See [Performance](docs/performance.md).

## Controls

Drive with **W A S D** or the arrows, **Space** for the handbrake, **C** for the camera, **F** for autodrive, **M** for the map,
**Enter** for whatever a job asks for (doors, loading, filling up) and **Esc** for the menu. Gamepads work too. [All the controls](docs/playing.md#controls), and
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

- **The lorry career is not open yet.** The lorry and its trailers can be driven in free drive.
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

## Who makes it

Farther is designed and built by **Yogesh**. More of my work: [yogeshdesign.com](https://yogeshdesign.com).

The code is under the [MIT licence](LICENSE), and the art and sounds are CC0. The notices that have to come with the game
are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
