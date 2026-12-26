# Contributing

Thank you for wanting to help. By taking part you agree to the [code of conduct](CODE_OF_CONDUCT.md).

## Reporting a problem

1. In the game, choose **Settings › Interface › Save a problem report**.
2. [Open an issue](https://github.com/YogeshSathasivam/farther/issues/new/choose), say what you were doing and what
   happened, and attach the file.
3. For steering wheels, also attach the report saved by **Settings › Wheel › Open the wheel test**.

Reports from real hardware are the most useful thing you can send: the game has so far been measured on a
single Mac, and force feedback has only been tested with a simulated wheel.

Security problems go somewhere else: see [SECURITY.md](SECURITY.md).

## Changing the game

[Development](docs/development.md) explains how to build and test, and [Architecture](docs/architecture.md) how the
game fits together. For anything large, open an issue first so we can agree on the approach.

1. Branch from `main`.
2. Make the change in small commits. Say what changed in plain words, starting with a verb: "Add wipers to the truck".
3. Run `tools/test_all.sh quick`. It must end with `ALL TESTS PASSED`.
4. If players will notice, add a line under "Unreleased" in [CHANGELOG.md](CHANGELOG.md).
5. Open a pull request into `main`. GitHub builds and tests it; merging it publishes a new release. Add before and after pictures if it looks different, and `tools/bench.sh` figures from
   before and after if it could change the frame rate.

Never commit build output, downloads or anything under `.godot/`, `build/`, `dist/` or `assets/_downloads/`.
Do commit the `.import` and `.uid` files Godot writes beside new files.

## Art

Your own work or CC0 only, listed in [docs/art.md](docs/art.md#where-the-originals-come-from). Nothing from other games, and no real vehicle
brands. [Art](docs/art.md) explains how each kind is made.

## Style

- GDScript with static types and tabs. C++ and Python follow the code around them.
- Each script starts with a `##` comment saying what it is for.
- Words the player reads are plain and short.
