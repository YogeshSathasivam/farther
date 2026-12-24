# Open-world driving game: design and build plan

> **Kept as history.** This is the plan written before the game was built, and it is not kept up to date. For how
> things are now, start with the [documentation](../README.md).

A free, installable 3D driving game for **Windows and macOS**, released publicly on GitHub and built in **Godot 4.8**. It has the calm, beautiful, endless driving of [Slow Roads](https://slowroads.io/), with a deeper simulation underneath: real force feedback, weather that changes the driving, and freedom to leave the road.

Status: plan only. Nothing has been installed or built yet.

**Version 2 changes:** Slow Roads is now the minimum quality bar. The game is for the public, with minimum requirements. All car models are made by us. There are three control levels. The full game is built in one continuous run.

**Version 3 changes:** very realistic graphics, as close to Forza as we can get, is now a milestone. Slow Roads stays as the minimum.

**Version 4 changes:** the build no longer needs the G29 plugged in. It uses a simulated wheel, and an early Windows test build is made for a real G29 test.

## 1. Quality bar: Slow Roads is the minimum, Forza is the goal

- **Minimum (must pass):** match or beat Slow Roads. The game is not finished below this.
- **Milestone (aim for):** very realistic graphics, as close to Forza Horizon as we can get.

### The minimum: Slow Roads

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

### The milestone: close to Forza

Forza is made by large teams with scanned cars and an engine built for it, so an exact match is not realistic. What we can do is copy the things that make it look real, and measure how close we get.

| Area | What we build |
|---|---|
| Car body | High-detail smooth bodies, about 150,000 triangles or more for the player's car, with real panel gaps, rubber seals, badges, grilles and bolts |
| Car paint | Base colour, metallic flakes and clear coat, with slight "orange peel", dust, rain drops and dirt |
| Glass and lights | Tinted glass with thickness, real reflector and lens shapes inside the lamps, glowing LED strips |
| Interior | Stitched leather, fabric, plastics, screens and working dials that hold up in cockpit view |
| Reflections | Live reflections of the surroundings on the player's car, plus screen-space reflections on wet roads |
| Light | Physically correct sun and sky brightness, camera-like exposure, bounced light, contact shadows, soft area lights |
| Road | Scanned asphalt up to 4K, cracks, patches, tar lines, worn paint, tyre marks and puddles that follow the surface |
| Landscape | Scanned rocks and ground, dense layered plants, light passing through leaves, long views with haze |
| Weather | Volumetric clouds and fog, rain on glass, spray lit by headlights, wet surfaces that dry over time |
| Camera | Motion blur, depth of field, subtle lens effects, HDR screens. All can be switched off |

**Known limit:** Godot 4.8's ray tracing is experimental and does not work on Mac. The look must therefore succeed without it. Ray-traced reflections on Windows are a possible later extra, not part of this build.

**Graphics presets:** Low, Medium, High, Ultra and Cinematic. The Forza goal is judged on Ultra while driving, and on Cinematic for photo mode. Cinematic may run below 60 fps.

**How it is judged:** ten fixed test scenes, including car close-up, cockpit, wet road at night, forest at sunrise, mountain and city. I compare each with public Forza Horizon images of similar scenes, for reference only and never as assets, and score five things from 1 to 5: car, light, road, landscape and weather.

- **Reached:** an average of 4 or more, with nothing below 3
- I improve the lowest score first, for at least three full rounds
- You get the images and scores, including the weak ones. Your eye makes the final call
- If it falls short, the game still ships as long as the Slow Roads minimum passes, and the report says what is missing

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
| Disk | 5 GB | 5 GB, on an SSD |
| Controls | Keyboard | Steering wheel with force feedback |

- **These are design targets.** I can only measure on this M3 Pro. The others stay marked "provisional" until players confirm them.
- **Integrated PC graphics** may run on a Very Low preset, but are not promised.
- **Ultra and Cinematic** need more than the recommended machine. Requirements will be set once measured.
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
| G29 | First real test | Switch on **PS3**. Untested until a wheel is connected to a Mac |
| Other wheels | Any DirectInput force feedback wheel should work, untested | G27, G25, Driving Force GT and Pro are in the driver, untested. Other brands: steering may work, no force feedback |

*Correction to version 1:* I had listed direct USB commands as the Windows fallback. SDL's source notes that Windows can't send the short messages these wheels use, so Windows relies on the maker's driver.

Safety, important for a public release: forces start low, are capped and rate-limited, and drop to zero on pause, focus loss, crash recovery or disconnect.

### Building without the wheel

The G29 is not available on this Mac during the build, so every control level is built and tested like this:

| Case | How it is tested during the build |
|---|---|
| Keyboard | Played and tuned directly. This is the main way the driving is tuned |
| Wheel and pedals | A simulated G29 sends steering and pedal signals, including noise, dead zones and sudden unplugging |
| Wheel with H-shifter | The simulated wheel also sends clutch and gear signals, including stalls and missed gears |
| Force feedback | Forces are recorded and checked: they build in a corner, go light when grip is lost, stay under the cap and stop on pause. On Mac, the commands are also compared with the known G29 format |
| Switching devices | Keyboard, gamepad and simulated wheel are swapped while driving |

**Wheel test screen:** a page in settings shows every input live and has a button for each force, starting gently. It can save a report to send back to me.

**Real G29 test on Windows:**

1. Install Logitech G HUB and check that it sees the wheel
2. Set the wheel's switch to PS3. If it isn't detected, try PS4
3. Copy over the Windows test build and open the wheel test screen
4. Check steering, all three pedals, paddles and every gear, then each force, gentlest first
5. Drive on the test track, then send me the saved report and what felt wrong

Force feedback is labelled **experimental** in the game and README until this passes. G29 on **Mac** stays experimental until it is tested on a Mac as well, because it uses a different route.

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

**The hardest part of the Forza goal:** without scans or bought models, cars are where the gap will show most. The sports coupe is taken to full quality first, inside and out, and then sets the standard for the other five. Each car is a replaceable file, so contributors can improve them.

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
2. Vehicle physics and all three control levels, using the simulated wheel. **A Windows wheel test build is made here**, so the G29 can be tested while the rest is being built
3. Terrain, road network, streaming
4. Lighting, sky, weather, vegetation, surfaces
5. Six vehicles with interiors
6. Traffic and towns
7. Adaptive settings, activities, sound, menus
8. Performance presets and side-by-side comparison with Slow Roads (the minimum)
9. **Graphics milestone:** close to Forza, at least three rounds of scoring and improving
10. Automated tests, long test drives, fixes
11. Windows and Mac packages, README, release files

Realistic materials, light and car detail are built in from steps 3 to 5, not added at the end. Step 9 is for pushing them further.

If one part gets stuck, I continue with the rest and return to it. Nothing is dropped silently: the final report lists every feature here as **done**, **partly done** or **not working**.

### Git: small, frequent commits

- Everything is tracked in a local git repository on the `main` branch, starting with this plan
- I commit each time a piece works, such as "keyboard steering" or "rain on road", not once per numbered step. Each of the eleven steps above will have several commits
- The project should open and run at every commit. Unfinished work is labelled `WIP` in the message
- Each numbered step ends with a tag (`step-01` to `step-11`), so you can return to any point
- Messages say what changed in plain words, since the history will be public
- Downloads, build output, caches and secrets are never committed. Each file stays under GitHub's 100 MB limit
- Large Poly Haven originals are fetched by a script instead of being stored in git, which keeps the repository small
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
- [ ] All three control levels pass their tests with the simulated wheel
- [ ] Windows and Mac packages are produced, each under GitHub's 2 GB limit per download

**Milestone, reported separately:**

- [ ] Close to Forza: average score of 4 or more across the ten test scenes, with nothing below 3
- [ ] Ultra runs at 30 fps or more on this Mac at 1080p

### What I can't finish alone

| Needs you | Why |
|---|---|
| Driving with the G29 and shifter, on Windows and later on Mac | I can test the signals, not how it feels. Expect a tuning round after your test |
| Running it on a Windows PC | I can build it here but not play it. GitHub's Windows machines can run tests, but not judge graphics or wheels |
| Publishing | I prepare everything, then ask before creating the public repository or release. I recommend waiting for the G29 test on Windows first |

## 12. Risks

| Risk | Plan |
|---|---|
| One run means you see the result late | I send screenshots as major parts come together. You can interrupt at any time |
| Real G29 problems are found late, because the build uses a simulated wheel | The Windows test build comes early. All wheel code is kept in one place, so fixes don't affect the rest of the game |
| G29 force feedback on Mac is untested | Labelled experimental. Direct USB commands are the Mac fallback |
| Godot also opens the wheel, which may conflict | Our extension takes over all wheel input |
| The Forza look is not fully reached | Slow Roads is the guaranteed minimum. Scores show what is missing, and car files can be upgraded later |
| Realistic graphics slow the game down | Costly effects are limited to Ultra and Cinematic. High must hold 60 fps on this Mac |
| Endless roads look repetitive | Automatic checks on slope and curves, plus varied landmarks |

## 13. What gets installed on this Mac

- Godot 4.8 (63 MB) and its export templates (1.3 GB), from the official GitHub release
- Blender 5.3, SCons, MinGW-w64, makensis and create-dmg, through Homebrew
- SDL 3.4 source and Godot's C++ bindings, from their official repositories
- Poly Haven CC0 textures, models and skies, up to 4 GB
