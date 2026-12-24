# Contributing

Thank you for wanting to help. A few things make it easier for everyone.

## Reporting a problem

1. In the game, choose **Settings › Interface › Save a problem report**.
2. Open an issue, say what you were doing and what happened, and attach the file.
3. For steering wheels, also attach the report saved by **Settings › Wheel › Open the wheel test**.

Reports from real hardware are the most useful thing you can send: the game has so far been measured on a
single Mac, and force feedback has only been tested with a simulated wheel.

## Changing the game

- Build the native library first: `tools/build_native.sh macos` (or `windows`).
- Run `tools/test_all.sh quick` before you open a pull request. It must end with `ALL TESTS PASSED`.
- If you change how something looks, add a before and after screenshot. `--shots=5 --quit=6 --label=name`
  on the game's command line saves one to `tests/output/`.
- If you change performance, run `tools/bench.sh` before and after and include the numbers.
- Keep commits small, with a message that says what changed in plain words.
- Do not commit build output, downloads, or anything under `.godot/`, `build/`, `dist/` or
  `assets/_downloads/`.

## Art

All art must be your own work or CC0, and listed in `CREDITS.md`. Nothing from other games, and no
real vehicle brands. Each vehicle is a file under `assets/vehicles/` built by `tools/build_vehicles.py`,
so one can be improved or replaced without touching the others.

## Style

GDScript with static types, tabs for indentation. C++ follows the surrounding code. Words the player
reads should be plain and short.
