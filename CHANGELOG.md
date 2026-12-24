# Changelog

Changes that matter to someone playing or building the game. The layout follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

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

[Unreleased]: https://github.com/YogeshSathasivam/farther/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/YogeshSathasivam/farther/releases/tag/v1.0.0
