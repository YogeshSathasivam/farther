# Credits

Farther is built on free and open work by other people. Thank you.

## What is under which licence

| What | Licence |
|---|---|
| The game's code: `game/`, `native/src/`, `tests/` and `tools/` | [MIT](LICENSE) |
| The game's own art: vehicle, building, tree and sign models, generated sounds and shaders | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Textures and rock models from Poly Haven | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Third-party software and the Inter typeface | Their own, listed below |

## Engine and libraries

| What | Used for | Licence |
|---|---|---|
| [Godot Engine](https://godotengine.org/) 4.8 | The game engine | MIT |
| [Jolt Physics](https://github.com/jrouwe/JoltPhysics) (built into Godot) | Collisions and rigid bodies | MIT |
| [godot-cpp](https://github.com/godotengine/godot-cpp) | Bindings for the native library | MIT |
| [SDL 3](https://www.libsdl.org/) | Steering wheels and force feedback | zlib |

Godot includes further third-party parts of its own. Their notices are listed in the engine's
[COPYRIGHT.txt](https://github.com/godotengine/godot/blob/master/COPYRIGHT.txt).

## Textures and models from Poly Haven

All of these are [CC0](https://polyhaven.com/license). They are fetched and prepared by `tools/art/fetch_assets.py`
and `tools/art/build_assets.py`.

- **Ground:** leafy_grass, withered_grass, brown_mud_leaves_01, rock_face_03, aerial_beach_01, snow_02, dirt, rocky_trail
- **Roads:** asphalt_04, asphalt_02
- **Bark:** pine_bark, bark_brown_02, bark_willow
- **Leaves and twigs:** fir_tree_01, pine_tree_01, island_tree_02, jacaranda_tree, shrub_02, searsia_lucida
- **Buildings:** red_brick_03, white_plaster_02, yellow_plaster, concrete_wall_008, roof_tiles_14, grey_roof_tiles_02, corrugated_iron, concrete_pavement, weathered_brown_planks, stone_wall_04
- **Rocks:** boulder_01, rock_07, rock_09, rock_moss_set_01, namaqualand_boulder_02, stone_01

## Lettering

- **Inter** by The Inter Project Authors, for sentences in the menus: [SIL Open Font License 1.1](assets/ui/fonts/inter_LICENSE.txt).
- **Farther Wide, Bold and Medium**, for titles, labels and figures, and the logo: drawn for this game by
  `tools/art/make_fonts.py`, CC0.

## Made for this game

Everything else is made by the project itself and released as CC0: the vehicles, buildings, trees, signs
and street furniture (built by scripts in `tools/` and code in `game/`), every sound (generated when the
game starts), the sky, weather and all shaders.

## Inspiration

[Slow Roads](https://slowroads.io/) showed how good an endless, relaxed drive can be. Farther shares the
idea and none of its code, models, sounds or name.
