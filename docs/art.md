# Making the art

Everything the game loads is already in `assets/`, so you only need this to change it. All of it is made by
scripts in `tools/art/`, either from nothing or from [CC0 originals](#where-the-originals-come-from).

| To change | Edit | Then run |
|---|---|---|
| A vehicle's shape | `tools/art/vehicles/designs.py` | `tools/art/build_vehicles.sh coupe` |
| Wheels, cabins or shared parts | `wheels.py`, `interior.py` and `parts.py` beside it | `tools/art/build_vehicles.sh` |
| Ground, roads, leaves, walls | `tools/art/build_assets.py` | `fetch_assets.py`, then `build_assets.py [terrain] [road] [foliage] [buildings]` |
| Rocks | `tools/art/process_rocks.py` | `Blender -b --factory-startup --python tools/art/process_rocks.py` |
| Far-away trees | (follows the tree builder) | `tools/godot_run.sh 120 --windowed res://tools/art/bake_impostors.tscn` |
| Cloud noise | `tools/art/build_clouds.py` | `python3 tools/art/build_clouds.py` |
| Lettering, the logo and the icon | `make_fonts.py`, `make_logo.py`, `make_icon.py` | the same file |
| People and animals | `tools/art/people/` | `tools/art/people/build_people.sh` |
| The driver, and the hands on the wheel | `tools/art/vehicles/arms.py` | `tools/art/build_driver.sh` |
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

- Your own work or CC0 only, and listed below.
- No real makes, badges or recognisable copies of real cars.
- Keep single files well under 50 MB.

## Where the originals come from

Vehicles, buildings, trees, animals, signs, sounds, sky and shaders are made for this game from nothing. The rest starts from
CC0 originals. CC0 asks for no credit; this list is here so that the licence of every file can be checked.

**Textures and rocks**, from polyhaven.com, fetched by `tools/art/fetch_assets.py`:

- **Ground:** leafy_grass, withered_grass, brown_mud_leaves_01, rock_face_03, aerial_beach_01, snow_02, dirt, rocky_trail
- **Roads:** asphalt_04, asphalt_02
- **Bark:** pine_bark, bark_brown_02, bark_willow
- **Leaves and twigs:** fir_tree_01, pine_tree_01, island_tree_02, jacaranda_tree, shrub_02, searsia_lucida
- **Buildings:** red_brick_03, white_plaster_02, yellow_plaster, concrete_wall_008, roof_tiles_14, grey_roof_tiles_02, corrugated_iron, concrete_pavement, weathered_brown_planks, stone_wall_04
- **Building kit:** red_brick, medieval_red_brick, yellow_brick, painted_brick, brick_wall_11, white_stucco, white_stucco_02, seaworn_sandstone_brick, stone_wall, rock_wall_11, white_sandstone_blocks_02, concrete_wall_009, concrete_slab_wall, concrete_tiles_02, box_profile_metal_sheet, corrugated_iron, weathered_plank_siding, brown_planks_05, white_planks_clean, brown_planks_03, painted_metal_shutter, roof_slates_03, clay_roof_tiles_02, roof_09, roof_slates_02, thatch_roof_angled, bitumen, concrete_pavement_02, cobblestone_floor_08, brick_pavement_03, clean_asphalt, concrete_floor_worn_001, leafy_grass, granite_tile, marble_01, wood_cabinet_worn_long, gravel_floor_02
- **Furniture seen through the windows** (only pictures of it are in the game): sofa_02, sofa_03, ArmChair_01, CoffeeTable_01, modern_coffee_table_01, wooden_bookshelf_worn, steel_frame_shelves_01, steel_frame_shelves_03, dining_table, dining_chair_02, GreenChair_01, SchoolChair_01, SchoolDesk_01, potted_plant_01, potted_plant_02, potted_plant_04, desk_lamp_arm_01, BarberShopChair_01, CashRegister_01, bar_chair_round_01, side_table_01, painted_wooden_cabinet, vintage_cabinet_01, modern_arm_chair_01, mid_century_lounge_chair, wooden_display_shelves_01, metal_tool_chest, drill_press_01, round_wooden_table_01, cardboard_box_01, carrot_cake, croissant, ceramic_vase_01, electric_stove, calathea_orbifolia_01, anthurium_botany_01, ClassicNightstand_01, Ottoman_01, modern_wooden_cabinet, Chandelier_02
- **Rocks:** boulder_01, rock_07, rock_09, rock_moss_set_01, namaqualand_boulder_02, stone_01

**Bodies, hair and clothes of the people**, from the CC0 packs of makehumancommunity.org, fetched by `tools/art/people/fetch.py`.
`tools/art/people/licences.py` checks what each file says about itself, and the build stops at anything that is not CC0:

- **Body:** base.obj, default_weights.mhw, and the shapes in targets/macrodetails, targets/breast, targets/head and targets/expression/units
- **Eyes, brows and lashes:** low-poly, brownlight_eye, eyebrow001, eyebrow004, eyebrow006, eyebrow009, eyelashes01, eyelashes02
- **Skins:** young_caucasian_male, young_caucasian_male2, middleage_caucasian_male, old_caucasian_male, young_caucasian_female, young_caucasian_female2, middleage_caucasian_female, old_caucasian_female, young_african_male, middleage_african_male, old_african_male, young_african_female, middleage_african_female, young_asian_male, middleage_asian_male, old_asian_male, young_asian_female, old_asian_female
- **Hair:** short01, short02, short03, short04, bob01, bob02, long01, ponytail01, afro01, braid01
- **Clothes:** male_casualsuit01, male_casualsuit03, male_casualsuit04, male_casualsuit05, male_casualsuit06, male_elegantsuit01, male_worksuit01, female_casualsuit01, female_elegantsuit01, female_sportsuit01, fedora01, shoes01, shoes03, shoes04, shoes05, shoes06
- **Hair:** toigo_blunt_bob, toigo_curled_under_bob, toigo_curled_under_bob_with_bangs, toigo_inverted_bob
- **Clothes:** toigo_male_suit_3, toigo_male_double-breasted_suit, toigo_female_suit, toigo_female_suit_2, toigo_fisherman_sweater, toigo_basic_tucked_t-shirt, toigo_wool_pants, toigo_long_full_skirt, toigo_shift_dress, toigo_camisole_dress_with_full_skirt, toigo_halter_dress_knee_length
- **Shoes:** toigo_ankle_boots_male, toigo_ankle_boots_female, toigo_ballet_flats, toigo_mj_cloth_shoes
- **Others:** namuhekam_male_polo_shirt, aethelraed_unraed_cloche_hat, spamrakuen_tbm_glasses_frames_01
