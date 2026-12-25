"""Everyone who can be seen in the streets: body, face, hair and clothes. Colours are chosen in the game.

look: see mh.body. wear: garments, inside to outside. tags: when and where they turn up.
"""


def look(gender, age, race, **more):
    d = {"gender": gender, "age": age, "race": race if isinstance(race, dict) else {race: 1.0}, "proportions": 0.68}
    d.update(more)
    return d


C, A, F = "caucasian", "asian", "african"
INDIAN = {C: 0.55, A: 0.2, F: 0.25}
MIXED = {C: 0.6, A: 0.4}

OVAL = {"head/head-oval": 0.4}
SQUARE = {"head/head-square": 0.5}
ROUND = {"head/head-round": 0.45}


def man(age, race, skin, hair, wear, tags, brow="eyebrow001", extra=None, cap=None, **more):
    d = dict(muscle=0.52, weight=0.52, height=0.5)
    d.update(more)
    return dict(look=look(0.97, age, race, extra=extra or {}, **d), skin=skin, hair=hair, brow=brow, wear=wear, tags=tags, cap=cap)


def woman(age, race, skin, hair, wear, tags, brow="eyebrow009", extra=None, cap=None, **more):
    d = dict(muscle=0.45, weight=0.47, height=0.52, cup=0.42)
    d.update(more)
    return dict(look=look(0.02, age, race, extra=extra or {}, **d), skin=skin, hair=hair, brow=brow, wear=wear, tags=tags, cap=cap)


CAST = {
    # Any mild day
    "m_denim": man(31, C, "young_caucasian_male", "short02", ["male_casualsuit01", "shoes04"], ["everyday"], extra=OVAL, height=0.53),
    "m_jacket": man(45, C, "middleage_caucasian_male", "short04", ["male_casualsuit05", "shoes04"], ["everyday", "cool"], "eyebrow006", SQUARE, weight=0.64),
    "m_shirt": man(38, INDIAN, "young_caucasian_male2", "short02", ["toigo_wool_pants", "namuhekam_male_polo_shirt", "shoes01"], ["everyday", "driver"], extra=OVAL),
    "m_sweater": man(52, F, "middleage_african_male", "afro01", ["toigo_wool_pants", "toigo_fisherman_sweater", "shoes01"], ["everyday", "cool"], weight=0.66),
    "f_sweater": woman(34, C, "young_caucasian_female2", "long01", ["toigo_wool_pants", "toigo_fisherman_sweater", "toigo_ankle_boots_female"], ["everyday", "cool"], extra=OVAL),
    "f_long_skirt": woman(56, C, "middleage_caucasian_female", "toigo_curled_under_bob", ["toigo_basic_tucked_t-shirt", "toigo_long_full_skirt", "toigo_ballet_flats"], ["everyday", "summer"], weight=0.6),
    "f_indian": woman(29, INDIAN, "young_african_female", "braid01", ["female_casualsuit01", "shoes06"], ["everyday", "summer"], extra=OVAL),
    # Warm days
    "m_tee": man(24, F, "young_african_male", "afro01", ["male_casualsuit04", "shoes05"], ["jogger", "summer", "student"], extra=OVAL, weight=0.45, height=0.54),
    "m_polo": man(41, A, "middleage_asian_male", "short02", ["toigo_wool_pants", "namuhekam_male_polo_shirt", "shoes05"], ["summer", "everyday"], extra=ROUND, weight=0.58),
    "m_young": man(20, A, "young_asian_male", "short02", ["male_casualsuit06", "shoes05"], ["summer", "student"], extra=OVAL, weight=0.44),
    "f_tee": woman(27, MIXED, "young_caucasian_female", "ponytail01", ["female_casualsuit01", "shoes06"], ["summer", "student"]),
    "f_dress": woman(25, F, "young_african_female", "braid01", ["toigo_camisole_dress_with_full_skirt", "toigo_ballet_flats"], ["summer"], extra=OVAL),
    "f_shift": woman(43, A, "young_asian_female", "toigo_blunt_bob", ["toigo_shift_dress", "toigo_mj_cloth_shoes"], ["summer", "business"]),
    "f_sport": woman(30, C, "young_caucasian_female2", "ponytail01", ["female_sportsuit01", "shoes06"], ["jogger"], weight=0.42, muscle=0.56),
    # Work
    "m_suit": man(47, C, "middleage_caucasian_male", "short04", ["toigo_male_suit_3", "shoes01"], ["business"], "eyebrow006", OVAL, height=0.54),
    "m_suit_dark": man(35, F, "young_african_male", "short04", ["toigo_male_double-breasted_suit", "shoes01"], ["business", "staff"], extra=SQUARE),
    "f_office": woman(38, A, "young_asian_female", "toigo_blunt_bob", ["toigo_female_suit_2", "toigo_ballet_flats"], ["business", "staff"]),
    "m_worker": man(36, C, "young_caucasian_male", "short04", ["male_casualsuit04", "toigo_ankle_boots_male", "own_vest"], ["worker"], extra=SQUARE, muscle=0.64),
    "f_worker": woman(33, F, "middleage_african_female", "ponytail01", ["female_casualsuit01", "toigo_ankle_boots_female", "own_vest"], ["worker"], muscle=0.55),
    "m_dungarees": man(50, C, "middleage_caucasian_male", "short02", ["male_worksuit01", "shoes01"], ["worker"], "eyebrow006", weight=0.62),
    "m_worker_cold": man(43, C, "young_caucasian_male2", "short02", ["male_casualsuit01", "toigo_ankle_boots_male", "own_short_coat", "own_vest", "own_beanie"], ["worker_cold"], "eyebrow006", SQUARE, muscle=0.6, weight=0.58),
    # Cold days
    "m_coat": man(58, C, "middleage_caucasian_male", "short04", ["male_casualsuit01", "shoes01", "own_long_coat", "own_scarf"], ["winter"], "eyebrow006", SQUARE, weight=0.6),
    "m_beanie": man(26, MIXED, "young_asian_male", "short02", ["male_casualsuit01", "shoes04", "own_short_coat", "own_beanie"], ["winter", "student"], extra=OVAL),
    "f_coat": woman(41, C, "middleage_caucasian_female", "toigo_blunt_bob", ["female_casualsuit01", "toigo_ankle_boots_female", "own_long_coat", "own_scarf"], ["winter"]),
    "f_beanie": woman(24, F, "young_african_female", "braid01", ["female_casualsuit01", "toigo_ankle_boots_female", "own_short_coat", "own_beanie"], ["winter", "student"], extra=OVAL),
    # Rain
    "m_rain": man(33, INDIAN, "young_caucasian_male2", "short02", ["male_casualsuit01", "shoes04", "own_rain_jacket", "own_hood"], ["rain"], extra=OVAL),
    "f_rain": woman(36, C, "young_caucasian_female", "ponytail01", ["female_casualsuit01", "toigo_ankle_boots_female", "own_rain_coat", "own_hood"], ["rain"]),
    # The old
    "m_old": man(76, C, "old_caucasian_male", "short04", ["toigo_wool_pants", "toigo_fisherman_sweater", "shoes01"], ["everyday", "cool", "elder"], "eyebrow006", muscle=0.36, weight=0.55, height=0.44),
    "m_old_summer": man(72, A, "old_asian_male", "short04", ["toigo_wool_pants", "namuhekam_male_polo_shirt", "shoes01"], ["summer", "everyday", "elder"], "eyebrow006", muscle=0.36, height=0.42),
    "f_old": woman(78, C, "old_caucasian_female", "toigo_curled_under_bob", ["toigo_long_full_skirt", "toigo_fisherman_sweater", "shoes01"], ["everyday", "cool", "elder"], weight=0.6, height=0.42),
    "f_old_coat": woman(74, A, "old_asian_female", "toigo_blunt_bob", ["toigo_wool_pants", "shoes01", "own_long_coat", "own_scarf"], ["winter", "elder"], height=0.42),
    # Children, always with somebody
    "c_boy": man(9, C, "young_caucasian_male", "short02", ["male_casualsuit06", "shoes05"], ["summer", "everyday", "child"], muscle=0.5, weight=0.48),
    "c_girl": woman(8, MIXED, "young_caucasian_female", "ponytail01", ["female_casualsuit01", "shoes06"], ["summer", "everyday", "child"], weight=0.48, cup=0.0),
    "c_coat": woman(10, F, "young_african_female", "braid01", ["female_casualsuit01", "shoes06", "own_short_coat", "own_beanie"], ["winter", "rain", "child"], weight=0.48, cup=0.0),
}
