"""Everyone who can be seen in the streets: body, face, hair and clothes. Colours are chosen in the game.

look: see mh.body. wear: garments, inside to outside. tags: when and where they turn up.
"""


def look(gender, age, race, **more):
    d = {"gender": gender, "age": age, "race": race if isinstance(race, dict) else {race: 1.0}, "proportions": 0.75}
    d.update(more)
    return d


C, A, F = "caucasian", "asian", "african"

CAST = {
    "m_denim": dict(look=look(0.97, 31, C, muscle=0.6, weight=0.5, height=0.55, extra={"head/head-oval": 0.4, "nose/nose-scale-vert-incr": 0.25}),
                    skin="young_caucasian_male", hair="short02", brow="eyebrow001", wear=["male_casualsuit01", "shoes04"], tags=["everyday"]),
    "m_puffer": dict(look=look(1.0, 45, C, muscle=0.5, weight=0.66, height=0.5, extra={"head/head-square": 0.5, "nose/nose-hump-incr": 0.4}),
                     skin="middleage_caucasian_male", hair="short04", brow="eyebrow006", wear=["male_casualsuit05", "shoes04"], tags=["winter"]),
    "m_tee": dict(look=look(0.95, 24, F, muscle=0.62, weight=0.45, height=0.52, extra={"head/head-oval": 0.5}),
                  skin="young_african_male", hair="afro01", brow="eyebrow001", wear=["male_casualsuit04", "shoes05"], tags=["summer"]),
    "f_tee": dict(look=look(0.03, 27, {C: 0.6, A: 0.4}, muscle=0.45, weight=0.42, height=0.55, cup=0.4),
                  skin="young_caucasian_female", hair="ponytail01", brow="eyebrow009", wear=["female_casualsuit01", "shoes06"], tags=["summer"]),
    "f_office": dict(look=look(0.0, 38, A, muscle=0.45, weight=0.48, height=0.5, cup=0.4),
                     skin="young_asian_female", hair="bob02", brow="eyebrow009", wear=["toigo_female_suit_2", "toigo_ballet_flats"], tags=["business"]),
    "m_old": dict(look=look(1.0, 76, C, muscle=0.35, weight=0.55, height=0.42),
                  skin="old_caucasian_male", hair="short04", brow="eyebrow006", wear=["toigo_fisherman_sweater", "toigo_wool_pants", "shoes01"], tags=["everyday", "elder"]),
}
