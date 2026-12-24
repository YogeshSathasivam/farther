"""What the people wear: for each garment, which part of its texture takes which of a person's colours.

Zones are boxes in the texture (left, top, right, bottom, from the top left corner, 0 to 1); the first that holds a
face's middle wins. Slots: top, bottom, shoes, outer (coat, jacket or suit), accent, keep (its own colours).
"""

SLOTS = ["keep", "top", "bottom", "shoes", "outer", "accent", "hair", "skin", "iris"]
SLOT_ID = {n: i for i, n in enumerate(SLOTS)}

# name: size of its place on a page (1 a whole page, 2 a quarter, 4 a sixteenth), zones, slot of the rest, extras.
# blank: boxes of texture painted over with the cloth around them (printed emblems).
GARMENTS = {
    "male_casualsuit01": dict(size=1, zones=[(0.36, 0.0, 0.71, 1.0, "bottom"), (0.0, 0.0, 0.31, 0.3, "shoes"), (0.72, 0.0, 0.9, 0.2, "shoes")], rest="top"),
    "male_casualsuit03": dict(size=1, zones=[(0.145, 0.0, 0.435, 0.6, "bottom"), (0.05, 0.0, 0.16, 0.25, "bottom"), (0.476, 0.0, 0.84, 0.575, "bottom"), (0.45, 0.0, 0.84, 0.25, "bottom")], rest="top", but=[(0.79, 0.19, 1.0, 0.56, "top")]),
    "male_casualsuit04": dict(size=1, zones=[(0.0, 0.405, 1.0, 1.0, "bottom")], rest="top", blank=[(0.495, 0.095, 0.625, 0.225)], flat_top=True),
    "male_casualsuit05": dict(size=1, zones=[(0.0, 0.555, 0.6, 1.0, "bottom"), (0.0, 0.1, 0.17, 0.22, "top"), (0.565, 0.0, 0.7, 0.3, "top"), (0.83, 0.25, 1.0, 0.56, "top"), (0.6, 0.55, 0.8, 0.63, "top")], rest="outer"),
    "male_casualsuit06": dict(size=1, zones=[(0.0, 0.43, 0.76, 1.0, "bottom")], rest="top", blank=[(0.5, 0.13, 0.62, 0.19), (0.23, 0.1, 0.29, 0.15)], flat_top=True),
    "male_elegantsuit01": dict(size=1, zones=[(0.325, 0.0, 0.5, 0.47, "keep"), (0.89, 0.38, 0.93, 0.46, "keep")], rest="outer"),
    "male_worksuit01": dict(size=1, zones=[(0.32, 0.0, 0.68, 0.34, "top"), (0.2, 0.79, 0.24, 0.89, "keep")], rest="bottom"),
    "toigo_male_suit_3": dict(size=1, zones=[(0.57, 0.18, 0.92, 0.53, "keep"), (0.84, 0.0, 1.0, 0.27, "accent"), (0.58, 0.0, 0.76, 0.11, "keep")], rest="outer"),
    "toigo_male_double-breasted_suit": dict(size=1, zones=[(0.43, 0.05, 0.77, 0.2, "keep"), (0.46, 0.17, 0.57, 0.31, "accent"), (0.8, 0.03, 0.97, 0.2, "keep"), (0.57, 0.26, 0.83, 0.31, "keep")], rest="outer"),
    "female_casualsuit01": dict(size=1, zones=[(0.0, 0.42, 0.76, 1.0, "bottom")], rest="top", blank=[(0.70, 0.13, 0.87, 0.36)], flat_top=True),
    "female_elegantsuit01": dict(size=1, zones=[(0.0, 0.0, 0.785, 0.56, "bottom")], rest="top"),
    "toigo_female_suit": dict(size=1, zones=[(0.63, 0.0, 1.0, 0.3, "keep"), (0.78, 0.28, 1.0, 1.0, "keep")], rest="outer"),
    "toigo_female_suit_2": dict(size=1, zones=[(0.57, 0.18, 0.92, 0.51, "keep"), (0.84, 0.0, 1.0, 0.27, "accent"), (0.58, 0.0, 0.76, 0.11, "keep")], rest="outer"),
    "female_sportsuit01": dict(size=1, zones=[(0.0, 0.43, 0.76, 1.0, "bottom")], rest="top"),
    "toigo_fisherman_sweater": dict(size=1, zones=[], rest="top"),
    "toigo_wool_pants": dict(size=2, zones=[], rest="bottom"),
    "cortu_cargo_pants": dict(size=2, zones=[], rest="bottom"),
    "namuhekam_male_polo_shirt": dict(size=2, zones=[], rest="top"),
    "toigo_basic_tucked_t-shirt": dict(size=2, zones=[], rest="top"),
    "toigo_long_full_skirt": dict(size=2, zones=[], rest="bottom"),
    "toigo_shift_dress": dict(size=2, zones=[], rest="top"),
    "toigo_camisole_dress_with_full_skirt": dict(size=1, zones=[], rest="top"),
    "wdg_mycenaean_tunic": dict(size=2, zones=[], rest="top"),
    "toigo_halter_dress_knee_length": dict(size=2, zones=[], rest="top"),
    "shoes01": dict(size=4, zones=[(0.82, 0.0, 1.0, 0.27, "keep")], rest="shoes"),
    "shoes03": dict(size=4, zones=[], rest="shoes"),
    "shoes04": dict(size=4, zones=[(0.82, 0.0, 1.0, 0.27, "keep")], rest="shoes"),
    "shoes05": dict(size=4, zones=[], rest="keep"),
    "shoes06": dict(size=4, zones=[], rest="keep"),
    "toigo_ankle_boots_male": dict(size=4, zones=[], rest="shoes"),
    "toigo_ankle_boots_female": dict(size=4, zones=[], rest="shoes"),
    "toigo_ballet_flats": dict(size=4, zones=[], rest="shoes"),
    "toigo_mj_cloth_shoes": dict(size=4, zones=[], rest="shoes"),
    "fedora01": dict(size=4, zones=[], rest="accent"),
    "jujube_newsboy_cap": dict(size=4, zones=[], rest="accent"),
    "toigo_maga_hat": dict(size=4, zones=[], rest="accent", plain=True),  # only its shape: a plain peaked cap
    "aethelraed_unraed_cloche_hat": dict(size=4, zones=[], rest="accent", plain=True),
    "spamrakuen_tbm_glasses_frames_01": dict(size=4, zones=[], rest="keep"),
    "kwnet_at_optical_glasses": dict(size=4, zones=[], rest="keep"),
}

HAIR = ["short01", "short02", "short03", "short04", "bob01", "bob02", "long01", "ponytail01", "afro01", "braid01",
        "rehmanpolanski_hair_bun_brown", "culturalibre_hair_02", "o4saken_long01", "toigo_blunt_bob"]
BROWS = ["eyebrow001", "eyebrow004", "eyebrow006", "eyebrow009"]
LASHES = ["eyelashes01", "eyelashes02"]
SKINS = ["young_caucasian_male", "young_caucasian_male2", "middleage_caucasian_male", "old_caucasian_male",
         "young_caucasian_female", "young_caucasian_female2", "middleage_caucasian_female", "old_caucasian_female",
         "young_african_male", "middleage_african_male", "old_african_male", "young_african_female", "middleage_african_female",
         "young_asian_male", "middleage_asian_male", "old_asian_male", "young_asian_female", "old_asian_female",
         "cutoff3d_indian_female_skin", "onlytheghosts_middle_aged_eurasian_female"]

# Where the head sits in the originals' skin texture. It gets a page of its own.
HEAD_BOX = (0.625, 0.165, 1.0, 0.865)


def places():
    """Every garment's page and box on it: {name: (page, x, y, size)}, in page units."""
    out, page = {}, 0
    names = sorted(GARMENTS)
    for n in names:
        if GARMENTS[n]["size"] == 1:
            out[n] = (page, 0.0, 0.0, 1.0)
            page += 1
    for size in (2, 4):
        cell = 0
        for n in names:
            if GARMENTS[n]["size"] == size:
                k = cell % (size * size)
                out[n] = (page, (k % size) / size, (k // size) / size, 1.0 / size)
                cell += 1
                if cell % (size * size) == 0:
                    page += 1
        if cell % (size * size):
            page += 1
    return out, page


def slot_of(name, u, v):
    """The slot of a face whose middle is at u, v (v from the top)."""
    g = GARMENTS[name]
    for x0, y0, x1, y1, s in g.get("but", []) + g["zones"]:
        if x0 <= u <= x1 and y0 <= v <= y1:
            return s
    return g["rest"]
