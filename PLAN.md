# Open-world driving game: design and build plan

A free, installable 3D driving game for **Windows and macOS**, released publicly on GitHub and built in **Godot 4.8**. It has the calm, beautiful, endless driving of [Slow Roads](https://slowroads.io/), with a deeper simulation underneath: real force feedback, weather that changes the driving, and freedom to leave the road.

Status: plan only. Nothing has been installed or built yet.

**Version 2 changes:** Slow Roads is now the minimum quality bar. The game is for the public, with minimum requirements. All car models are made by us. There are three control levels. The full game is built in one continuous run.

## 1. Quality bar: Slow Roads is the minimum

I ran Slow Roads (web version 2.4.2) and read about its Steam version. We must match or beat it on every row.

| | Slow Roads today | Our game |
|---|---|---|
| Landscape | Rolling hills, dense grass, varied trees, fences, clear blue sky | At least as dense and varied, with real-world scanned textures and moving vegetation |
| Light | Clean daylight with soft shadows | Physically based sky, full day and night cycle, volumetric fog |
| Weather | Sun, cloud, snow. Rain is on its roadmap | Rain, storms, snow, fog and wind, all affecting grip |
| Road | One endless road that never branches | A connected network with junctions, towns and highways |
| Off-road | Trail roads. The web version's physics assumes you stay on the road | Drive anywhere, with physics for each surface |
| Cars | Smooth, simple bodies with opaque windows | Panel gaps, clear glass, modelled interior, working lights and dashboard |
| Wheel | Supported, but no force feedback yet | Force feedback from the tyres |
| Traffic | Density, speed, lanes | Those plus behaviour, vehicle mix, events and presets |
| Autodrive | Yes | Yes: full, steering only, or speed only |
| Start-up | Quick, straight into driving | Same: driving within seconds, menus out of the way |

**How it is checked:** I take matching screenshots of both games (same kind of scene, time of day and camera) and compare them side by side. A scene that looks worse than Slow Roads is not finished.

### Can we use Slow Roads' own assets?

**No.** Its site states a [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/) licence. "ND" means changed versions may not be shared, so tweaking its models and releasing them would break the licence. The name is also a registered trademark. "Slow Roads source" copies on GitHub don't change this.

We can take inspiration from its style and ideas, but every asset and line of code will be ours or freely licensed.

## 2. Minimum requirements

| | Minimum | Recommended |
|---|---|---|
| Target | 1080p, Low, 30 fps or more | 1080p, High, 60 fps |
| Windows | Windows 10 64-bit | Windows 11 |
| Mac | Apple M1, macOS 14 | M3 Pro or better |
| Processor (PC) | 4 cores, such as Core i5-6600K or Ryzen 5 1600 | 6 cores, such as Core i5-12400 or Ryzen 5 5600 |
| Graphics (PC) | GTX 1050 Ti or RX 570, 4 GB, Vulkan | RTX 3060 or RX 6600 |
| Memory | 8 GB | 16 GB |
| Disk | 3 GB | 3 GB, on an SSD |
| Controls | Keyboard | Steering wheel with force feedback |

- **These are design targets.** I can only measure on this M3 Pro. The others stay marked "provisional" until players confirm them.
- **Integrated PC graphics** may run on a Very Low preset, but are not promised.
- **Intel Macs are not supported.** It keeps the Mac version focused on Metal and MetalFX.
- On first launch the game runs a short test and picks a preset. Resolution then scales automatically to hold the frame rate.

## 3. Controls: three levels

The game detects what is connected and shows only the options that apply. You can switch at any time without restarting.

### Level 1: Keyboard, minimal

| Key | Action |
|---|---|
| W A S D or arrows | Drive |
| Space | Handbrake |
| F | Autodrive |
| C | Camera |
| R | Reset car |
| L, H | Lights, horn |
| M, Esc | Map, menu |

Gears, clutch, wipers and indicators are automatic. Keys are only on or off, so steering ramps smoothly, reduces with speed and helps catch slides. Gamepads work at this level too.

### Level 2: Steering wheel and pedals

Adds force feedback, 180–900° rotation, pedal curves, paddle gears, indicators, wipers, look left and right, a calibration screen, full button remapping and adjustable assists. Rev lights work on Mac; on Windows they depend on Logitech's software.

### Level 3: Wheel with H-shifter

Adds six gears plus reverse, a real clutch with bite point, stalling (optional), missed-shift grinding, heel-and-toe, engine braking, and low range for the 4x4. It can't be assumed that the wheel reports a fitted shifter, so this turns on the first time you select a gear with it, or from settings.

### Force feedback

Calculated from the front tyres: weight builds in a corner, then goes light just before grip is lost. On top come kerbs, gravel, potholes, ABS pulses, collisions and parking weight.

| | Windows | macOS |
|---|---|---|
| Route | SDL3 through DirectInput. The wheel maker's driver is needed (G HUB for Logitech) | SDL3's built-in Logitech driver. No extra software |
| G29 | Main tested wheel | Main tested wheel, switch on **PS3** |
| Other wheels | Any DirectInput force feedback wheel should work, untested | G27, G25, Driving Force GT and Pro are in the driver, untested. Other brands: steering may work, no force feedback |

*Correction to version 1:* I had listed direct USB commands as the Windows fallback. SDL's source notes that Windows can't send the short messages these wheels use, so Windows relies on the maker's driver.

Safety, important for a public release: forces start low, are capped and rate-limited, and drop to zero on pause, focus loss, crash recovery or disconnect.

## 4. Technology

| Area | Choice |
|---|---|
| Engine | Godot 4.8, Forward+ renderer. Metal on Mac; Vulkan on Windows, with Direct3D 12 as an alternative |
| Vehicle physics | Our own C++ solver. Jolt handles collisions |
| World generation | Our own C++ streaming generator |
| Wheel and force feedback | SDL 3.4 inside the same native extension |
| Game logic, interface | GDScript |
| Ground, plants, rocks | Poly Haven (CC0, free to ship) plus our own procedural plants |
| Vehicles, buildings, road furniture | Made by us in Blender with scripts |

## 5. Vehicles

Six original designs, with no real brands. All are available from the start.

| Vehicle | Drive | Character |
|---|---|---|
| Hatchback | FWD | Light and forgiving |
| Sports coupe | RWD | Balanced, will drift |
| Supercar | AWD | Very fast, high downforce |
| Electric sedan | AWD | Instant torque, silent, heavy |
| 4x4 pickup | 4WD, low range | Soft, tall, goes anywhere |
| Box truck | RWD | Slow, long braking, cargo changes handling |

- **Models**: smooth bodies with panel gaps, layered paint, clear glass, lit lamps, detailed wheels, cockpit with working dashboard and mirrors, and simpler versions for distance and traffic
- **Customise**: paint, wheels, plate, tyres, ride height, engine and handling setup
- **Physics**: tyre grip with load, temperature and wear; suspension; engine, clutch, gearbox and differentials; aerodynamics; ABS, traction and stability control

**Limit to know about:** cars built by script can beat Slow Roads' simple bodies, but will not look like a scanned Forza car. Each car is a replaceable file, so contributors can improve them.

## 6. Endless world

Generated from a **seed**. The same seed gives the same world on every computer, so players can share a code and visit the same place.

- Built in tiles on background threads, with less detail further away
- Quietly re-centred on the car every couple of kilometres, so it stays precise at any distance
- All terrain is solid and drivable

**Roads:** large cells each hold a town or landmark. Neighbouring cells agree where roads cross their border, so they always join. Routes avoid steep ground, are smoothed into natural curves with banking, and terrain is shaped to fit. Bridges and tunnels are added where needed. Road style can be set from gentle to twisty.

**Areas:** rolling hills, forest, farmland, mountain and snow, desert, coast, towns and city. Hills, forest and coast get the most polish, since they are the direct comparison with Slow Roads.

**Landmarks:** viewpoints, dams, airfields, quarries, circuits and abandoned places.

## 7. Everything adapts

**To the vehicle:** steering rotation, force strength, keyboard steering speed, assists, camera, dashboard and gearbox. Every value can be overridden and saved per vehicle.

**To the conditions:**

| Condition | Driving | World | Traffic |
|---|---|---|---|
| Rain | Less grip, aquaplaning, lighter steering | Wet reflections, puddles, spray, wipers | Slower, bigger gaps, headlights |
| Snow and ice | Very low grip | Snow builds up, tyre tracks | Much slower and fewer |
| Fog | None | Low visibility | Slower, fog lights |
| Night | Cooler tyres | Street, window and vehicle lights | Fewer |
| Gravel, sand, mud | Sliding, drag, sinking | Dust, ruts, dirt on the car | Stays on roads |
| Wind | Pushes tall vehicles | Trees and grass move | None |

The car leaves skid marks, tracks and dust, flattens grass, and breaks fences and signs.

## 8. Traffic

Cars keep gaps, change lanes, obey lights and give way.

**Options:** density, speed, aggression, lawfulness, vehicle mix, horn and light reactions, left or right side, rush hours, parked cars, collisions, breakdowns and roadworks.

**Presets:** Empty, Relaxed, Realistic, Rush hour, Chaos.

## 9. Activities, sound, interface

- **Free drive** is the core. Optional: GPS routes, deliveries, time trials, drift zones, trails, discoveries, trip statistics and photo mode
- **Sound**: engine generated from revs and load, plus tyres, wind, rain and surfaces, and playback of your own music files
- **Interface**: minimal while driving, hidden when not needed. Metric or imperial, colour-blind-safe, scalable text, reduced camera shake

## 10. Public release on GitHub

| Item | Plan |
|---|---|
| Windows | Installer (`.exe`) and a portable zip |
| macOS | `.dmg` for Apple Silicon |
| Repository | Source, README with screenshots, controls, requirements, build guide, contribution guide, issue templates |
| Licence | MIT for our code, CC0 for our art, plus a credits file for third-party work |
| Privacy | No accounts, tracking or internet needed |
| Problem reports | A button saves a log and system details for the player to attach |
| Automation | GitHub builds both versions and runs automated tests on Windows and Mac machines |

**First-launch warnings.** Without paid certificates, both systems will warn players:

- **macOS**: players must approve the app once in System Settings, under Privacy & Security. Removing this needs a paid Apple Developer account.
- **Windows**: SmartScreen may say "unknown publisher". Removing this needs a code-signing certificate.

The README will explain both. You can add certificates later without changing the game.

**Name:** it needs its own name, not close to "Slow Roads". Working title: **Farther**. I have not checked it for trademarks.

## 11. Build: the full game in one continuous run

Once you say go, I build everything in this plan without stopping for approval between parts. The order below is internal, so problems surface early.

1. Project, native extension, test track, force feedback code
2. Vehicle physics and all three control levels
3. Terrain, road network, streaming
4. Lighting, sky, weather, vegetation, surfaces
5. Six vehicles with interiors
6. Traffic and towns
7. Adaptive settings, activities, sound, menus
8. Performance presets and side-by-side comparison with Slow Roads
9. Automated tests, long test drives, fixes
10. Windows and Mac packages, README, release files

If one part gets stuck, I continue with the rest and return to it. Nothing is dropped silently: the final report lists every feature here as **done**, **partly done** or **not working**.

### Git: small, frequent commits

- Everything is tracked in a local git repository on the `main` branch, starting with this plan
- I commit each time a piece works, such as "keyboard steering" or "rain on road", not once per numbered step. Each of the ten steps above will have several commits
- The project should open and run at every commit. Unfinished work is labelled `WIP` in the message
- Each numbered step ends with a tag (`step-01` to `step-10`), so you can return to any point
- Messages say what changed in plain words, since the history will be public
- Downloads, build output, caches and secrets are never committed. Each file stays under GitHub's 100 MB limit
- Commits stay on this Mac. Nothing is pushed to GitHub until you approve it

### Finished means

- [ ] Every feature in sections 3 to 9 works in the packaged app, not only in the editor
- [ ] Hills, forest and coast match or beat Slow Roads in side-by-side screenshots
- [ ] 60 fps at 1080p High on this Mac, and the Low preset is measured
- [ ] A 500 km automated drive has no gaps, falls or crashes, and memory stays steady
- [ ] The same seed gives the same world on repeated runs
- [ ] Physics tests pass: acceleration, braking and cornering, in dry, wet and snow
- [ ] Traffic runs for a simulated hour without gridlock on Realistic
- [ ] The game is fully playable with only a keyboard
- [ ] Windows and Mac packages are produced

### What I can't finish alone

| Needs you | Why |
|---|---|
| Driving with the G29 and shifter | I can test the signals, not how it feels. Expect a tuning round after the build |
| Running it on a Windows PC | I can build it here but not play it. GitHub's Windows machines can run tests, but not judge graphics or wheels |
| Publishing | I prepare everything, then ask before creating the public repository or release |

## 12. Risks

| Risk | Plan |
|---|---|
| One run means you see the result late | I send screenshots as major parts come together. You can interrupt at any time |
| G29 force feedback on Mac is untested here | Plug it in before I start, so I can test it first. Direct USB commands are the Mac fallback |
| Godot also opens the wheel, which may conflict | Our extension takes over all wheel input |
| Script-built cars look too simple | Extra effort on bodies and paint, checked against Slow Roads |
| Only 15 GB of disk is free | Art kept under 2 GB. Please free about 10 GB more if you can |
| Endless roads look repetitive | Automatic checks on slope and curves, plus varied landmarks |

## 13. What gets installed on this Mac

- Godot 4.8 (63 MB) and its export templates (1.3 GB), from the official GitHub release
- Blender 5.3, SCons, MinGW-w64, makensis and create-dmg, through Homebrew
- SDL 3.4 source and Godot's C++ bindings, from their official repositories
- Poly Haven CC0 textures and models, up to 2 GB
