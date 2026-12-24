# Making the art

Everything the game loads is already in `assets/`, so you only need this to change it. All of it is made by
scripts in `tools/art/`, either from nothing or from [CC0 originals](../CREDITS.md).

| To change | Edit | Then run |
|---|---|---|
| A vehicle's shape | `tools/art/vehicles/designs.py` | `tools/art/build_vehicles.sh coupe` |
| Wheels, cabins or shared parts | `wheels.py`, `interior.py` and `parts.py` beside it | `tools/art/build_vehicles.sh` |
| Ground, roads, leaves, walls | `tools/art/build_assets.py` | `fetch_assets.py`, then `build_assets.py [terrain] [road] [foliage] [buildings]` |
| Rocks | `tools/art/process_rocks.py` | `Blender -b --factory-startup --python tools/art/process_rocks.py` |
| Far-away trees | (follows the tree builder) | `tools/godot_run.sh 120 --windowed res://tools/art/bake_impostors.tscn` |
| Cloud noise | `tools/art/build_clouds.py` | `python3 tools/art/build_clouds.py` |
| Lettering and the icon | `make_fonts.py`, `make_icon.py` | the same file |
| Menu photographs | `tools/art/make_ui_pictures.sh` | the same file, with a place name for just one |

The Python scripts need Pillow and numpy. Vehicles use the Python that comes with
[Blender](https://www.blender.org/). `fetch_assets.py` downloads up to 4 GB into `assets/_downloads/`, which git ignores.

## Vehicles

Vehicle sizes come from the physics, not the other way round. After changing `game/vehicle/vehicle_specs.gd`, update the
builder's copy with `tools/godot_run.sh 60 --headless -s tools/art/dump_specs.gd`.

To look at a model without putting it in the game, build it to another folder and take studio pictures of it:

```bash
tools/art/build_vehicles.sh coupe --out=/tmp/cars
tools/art/look.sh /tmp/cars coupe front34,side
```

Every surface has a name in the model file, and `game/vehicle/vehicle_materials.gd` gives each name its material.

## Rules

- Your own work or CC0 only, and listed in `CREDITS.md`.
- No real makes, badges or recognisable copies of real cars.
- Keep single files well under 50 MB.
