# Working on Farther

## What you need

| | For |
|---|---|
| [Godot 4.8](https://godotengine.org/download), standard build | Running the game |
| Python 3, [SCons](https://scons.org/), [CMake](https://cmake.org/) | Building the native library |
| Xcode command line tools | The Mac library |
| MinGW-w64 | The Windows library, built from a Mac or Linux |
| Godot export templates, and `makensis` for the Windows installer | Making the downloads |

On a Mac: `brew install scons cmake mingw-w64 makensis`.

## Build and run

```bash
git clone --recursive https://github.com/YogeshSathasivam/farther.git
cd farther
tools/build_native.sh macos      # or: windows
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

If you cloned without `--recursive`, run `git submodule update --init --recursive`. The first build compiles SDL and
Godot's bindings and takes several minutes. If Godot is somewhere else, set `GODOT=/path/to/godot` for the scripts.

## Test

```bash
tools/test_all.sh quick     # shorter drives, before a pull request
tools/test_all.sh           # everything, before a release
```

The tests drive the game without a window: long drives on autodrive, traffic, every menu, all eight vehicles on dry,
wet and snowy roads, the simulated wheel, tunnels and landmarks. Five run side by side; `JOBS=3` uses less of the
computer. A script error anywhere counts as a failure. Each test says at the top of its file how to run it alone.

## Command-line options

Options for the game go after `--`:

```bash
tools/godot_run.sh 60 --windowed --resolution 1600x900 -- --scene=world --start=1 --vehicle=coupe --drive=auto --quit=20
```

| Option | Does |
|---|---|
| `--scene=world` or `track` | Goes straight into a drive |
| `--start=0` to `11` | Kind of place ([list](performance.md#measuring-it-yourself)) |
| `--vehicle=coupe` | `hatchback`, `coupe`, `muscle`, `supercar`, `sedan_ev`, `suv`, `pickup` or `truck` |
| `--time=18.5` `--weather=rain` `--season=autumn` | Conditions |
| `--set=graphics/preset=ultra,…` | Any setting, for this run only |
| `--drive=auto` | Autodrive from the start |
| `--menu=garage` | Opens a screen; the list is in `game/main.gd` |
| `--shots=5 --label=name` | Saves a picture to `tests/output/` after 5 seconds |
| `--bench=6` `--spikes=25` `--gaps=250` | [Measuring](performance.md#measuring-it-yourself) |
| `--quit=20` | Leaves after 20 seconds |

The rest are described at the top of `game/core/director.gd`.

## Make the downloads

```bash
tools/build_native.sh macos && tools/build_native.sh windows
tools/package.sh            # or: tools/package.sh macos, tools/package.sh windows
```

The files go to `dist/`. The version comes from `config/version` in `project.godot`.

## Releasing

1. Update the version in `project.godot`, `export_presets.cfg` and `tools/packaging/READ-ME-FIRST.txt`, and
   move the "Unreleased" notes in `CHANGELOG.md` under it.
2. Run `tools/test_all.sh`.
3. Push a tag such as `v1.0.0`. GitHub builds both versions, tests them and puts them in a **draft** release.
4. Try the draft's downloads, then publish it by hand.
