# Credits

Farther is built on free and open work by other people. Thank you.

## What is under which licence

| What | Licence |
|---|---|
| The game's code: `game/`, `native/src/`, `tests/` and `tools/` | [MIT](LICENSE) |
| The game's own art: vehicle, building, tree and sign models, generated sounds and shaders | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Textures, rock models and pictures of furniture from Poly Haven | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Bodies, faces, hair and clothes from MakeHuman | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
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
- **Building kit:** red_brick, medieval_red_brick, yellow_brick, painted_brick, brick_wall_11, white_stucco, white_stucco_02, seaworn_sandstone_brick, stone_wall, rock_wall_11, white_sandstone_blocks_02, concrete_wall_009, concrete_slab_wall, concrete_tiles_02, box_profile_metal_sheet, corrugated_iron, weathered_plank_siding, brown_planks_05, white_planks_clean, brown_planks_03, painted_metal_shutter, roof_slates_03, clay_roof_tiles_02, roof_09, roof_slates_02, thatch_roof_angled, bitumen, concrete_pavement_02, cobblestone_floor_08, brick_pavement_03, clean_asphalt, concrete_floor_worn_001, leafy_grass, granite_tile, marble_01, wood_cabinet_worn_long, gravel_floor_02
- **Furniture seen through the windows** (only pictures of it are in the game): sofa_02, sofa_03, ArmChair_01, CoffeeTable_01, modern_coffee_table_01, wooden_bookshelf_worn, steel_frame_shelves_01, steel_frame_shelves_03, dining_table, dining_chair_02, GreenChair_01, SchoolChair_01, SchoolDesk_01, potted_plant_01, potted_plant_02, potted_plant_04, desk_lamp_arm_01, BarberShopChair_01, CashRegister_01, bar_chair_round_01, side_table_01, painted_wooden_cabinet, vintage_cabinet_01, modern_arm_chair_01, mid_century_lounge_chair, wooden_display_shelves_01, metal_tool_chest, drill_press_01, round_wooden_table_01, cardboard_box_01, carrot_cake, croissant, ceramic_vase_01, electric_stove, calathea_orbifolia_01, anthurium_botany_01, ClassicNightstand_01, Ottoman_01, modern_wooden_cabinet, Chandelier_02
- **Rocks:** boulder_01, rock_07, rock_09, rock_moss_set_01, namaqualand_boulder_02, stone_01

## People from MakeHuman

The people are put together from models and textures of the [MakeHuman community](http://www.makehumancommunity.org/),
fetched by `tools/art/people/fetch.py`. Each item below says in its own files that it is
[CC0](https://creativecommons.org/publicdomain/zero/1.0/). `tools/art/people/licences.py` checks this for every file
that is opened, and the build stops if one says anything else.

**The MakeHuman team** (Data Collection AB, Joel Palmius, Jonas Hauquier; shapes first made by Manuel Bastioni):

- **Body:** base.obj, default_weights.mhw, and the shapes in targets/macrodetails, targets/breast, targets/head and targets/expression/units
- **Eyes, brows and lashes:** low-poly, brownlight_eye, eyebrow001, eyebrow004, eyebrow006, eyebrow009, eyelashes01, eyelashes02
- **Skins:** young_caucasian_male, young_caucasian_male2, middleage_caucasian_male, old_caucasian_male, young_caucasian_female, young_caucasian_female2, middleage_caucasian_female, old_caucasian_female, young_african_male, middleage_african_male, old_african_male, young_african_female, middleage_african_female, young_asian_male, middleage_asian_male, old_asian_male, young_asian_female, old_asian_female
- **Hair:** short01, short02, short03, short04, bob01, bob02, long01, ponytail01, afro01, braid01
- **Clothes:** male_casualsuit01, male_casualsuit03, male_casualsuit04, male_casualsuit05, male_casualsuit06, male_elegantsuit01, male_worksuit01, female_casualsuit01, female_elegantsuit01, female_sportsuit01, fedora01, shoes01, shoes03, shoes04, shoes05, shoes06

**MRT (Margaret Toigo):**

- **Hair:** toigo_blunt_bob, toigo_curled_under_bob, toigo_curled_under_bob_with_bangs, toigo_inverted_bob
- **Clothes:** toigo_male_suit_3, toigo_male_double-breasted_suit, toigo_female_suit, toigo_female_suit_2, toigo_fisherman_sweater, toigo_basic_tucked_t-shirt, toigo_wool_pants, toigo_long_full_skirt, toigo_shift_dress, toigo_camisole_dress_with_full_skirt, toigo_halter_dress_knee_length
- **Shoes:** toigo_ankle_boots_male, toigo_ankle_boots_female, toigo_ballet_flats, toigo_mj_cloth_shoes

**Others:** namuhekam_male_polo_shirt by Namuhekam, aethelraed_unraed_cloche_hat by AEthelraed_Unraed,
spamrakuen_tbm_glasses_frames_01 by spamrakuen.

Coats, rain clothes, high-visibility vests, beanies, hoods, scarves, bags, umbrellas, every movement and all the
animals are our own.

## Lettering

- **Inter** by The Inter Project Authors, for sentences in the menus: [SIL Open Font License 1.1](assets/ui/fonts/inter_LICENSE.txt).
- **Farther Wide, Bold and Medium**, for titles, labels and figures: drawn for this game by
  `tools/art/make_fonts.py`, CC0.
- **The logo and the icon**: drawn for this game by `tools/art/make_logo.py` and `tools/art/make_icon.py`, CC0.

## Made for this game

Everything else is made by the project itself and released as CC0: the vehicles, buildings, trees, animals, signs
and street furniture (built by scripts in `tools/` and code in `game/`), every sound (generated when the
game starts), the sky, weather and all shaders.

## Inspiration

[Slow Roads](https://slowroads.io/) showed how good an endless, relaxed drive can be. Farther shares the
idea and none of its code, models, sounds or name.
