"""Draws the shop signs and the posters of the building kit, with made-up names only.

Called by tools/art/build_assets.py signs. Writes
  assets/buildings/kit_signs.jpg    4 x 32 signs of 1024 x 128
  assets/buildings/kit_adverts.jpg  4 x 4 pictures: 0-7 wide billboards, 8-13 tall posters, 14 a map, 15 a timetable
Signs 0-63 are shops, four for each kind of inside (see build_interiors.py); the rest are places with a job.
native/src/world/kit_*.cpp refers to both by number, and game/world/places.gd (SIGNS) gives the places on the map
the names that stand here: tests/signs_test.gd compares them.
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1024, 128

# text, small text, background, letters, font ("wide", "bold", "medium", "inter", "thin")
SHOPS = [
    # 0 cafe
    ("The Copper Kettle", "coffee & cakes", "#20352c", "#e8c98a", "bold"), ("MILL LANE COFFEE", "", "#f0e8d8", "#3a2a1e", "wide"),
    ("Hazel & Rye", "bakery", "#6a2a22", "#f4e4c8", "bold"), ("Little Finch", "coffee house", "#dfe6e0", "#2a4a44", "medium"),
    # 1 clothes
    ("ORRIVANE & TESK", "", "#17181a", "#f0eee8", "wide"), ("Juniper", "clothing", "#e8e0d4", "#4a3a34", "medium"),
    ("TARRENWOLD", "outfitters", "#23384e", "#f2f2ee", "wide"), ("Pell Street Tailors", "since the first stitch", "#3a1c22", "#e0c088", "bold"),
    # 2 books
    ("The Paper Lantern", "books", "#22364a", "#f0dca8", "bold"), ("PAGE & QUILL", "", "#4a2020", "#f0e4cc", "wide"),
    ("Second Chapter", "books bought and sold", "#e6dcc6", "#38302a", "medium"), ("Harbour Books", "", "#1f4a4a", "#f2ead8", "bold"),
    # 3 grocer
    ("Bramble & Son", "fruit and vegetables", "#2c5a34", "#f6f0dc", "bold"), ("GREEN BARROW", "", "#e8ecd8", "#2a5a2c", "wide"),
    ("Orchard Row", "greengrocer", "#7a3424", "#f4e8d0", "bold"), ("The Corner Larder", "", "#33402c", "#e8d8a4", "medium"),
    # 4 barber
    ("SHARP & STEADY", "barbers", "#141414", "#e8e4dc", "wide"), ("Tolly's", "hair", "#c8d8d8", "#24383c", "bold"),
    ("The Razor Room", "", "#2a2430", "#d8c0a0", "medium"), ("COMB OVER", "cuts & shaves", "#7a1f24", "#f4ece0", "wide"),
    # 5 phones and electrical
    ("COBBLEWATT", "electrical", "#1b4a86", "#ffffff", "wide"), ("Pixel & Plug", "phones · repairs", "#f2f2f2", "#d0402a", "inter"),
    ("OHMERLEY", "", "#101418", "#58d0c0", "wide"), ("Handset Hospital", "screens fixed today", "#e8e8e4", "#1f5a8a", "inter"),
    # 6 chemist
    ("Fennel & Marsh", "chemist", "#1f5a48", "#f0f4ee", "bold"), ("WELLSPRING PHARMACY", "", "#f0f4f2", "#1f7a50", "inter"),
    ("Aldous Chemist", "prescriptions", "#e4ecf0", "#1f4a6a", "bold"), ("YARROWMERE", "pharmacy", "#166a44", "#ffffff", "wide"),
    # 7 restaurant
    ("Saffron Yard", "kitchen", "#7a2f16", "#f8dca0", "bold"), ("LA PIOPPA", "pasta · wine", "#2f4a2c", "#f4ecd8", "wide"),
    ("The Salted Plum", "eating house", "#2a2030", "#e8c8b0", "medium"), ("EMBER & OAK", "wood fire grill", "#1a1614", "#e88a3a", "wide"),
    # 8 bar
    ("The Lame Heron", "ales & lodging", "#1f3528", "#e6c878", "bold"), ("THE TIN WHISTLE", "", "#5a1c1c", "#f0dcb0", "wide"),
    ("The Wandering Ox", "", "#22304a", "#ecd49a", "bold"), ("COPPER MOON", "bar", "#16181c", "#e09a5a", "wide"),
    # 9 flowers
    ("Petal & Stem", "florist", "#e8dce0", "#5a2a44", "medium"), ("WILD THYME", "flowers", "#33483a", "#f2ecd8", "wide"),
    ("Rosalind's", "flowers", "#8a4a5a", "#fbeee8", "bold"), ("The Potting Bench", "", "#dfe4d4", "#3a5034", "medium"),
    # 10 home
    ("Ash & Alder", "furniture", "#e4ded2", "#3a342c", "medium"), ("THE LAMP ROOM", "", "#26282c", "#f4d890", "wide"),
    ("Fold & Feather", "for the home", "#46606a", "#f2efe6", "bold"), ("OAKHOLLOW", "interiors", "#f0ece2", "#5a4630", "wide"),
    # 11 bicycles and tools
    ("Pedalby's", "cycles · repairs", "#d8a024", "#1c1c1c", "bold"), ("SPOKE & CHAIN", "", "#1c2a34", "#f0c040", "wide"),
    ("Tolliver Hardware", "keys cut while you wait", "#1f3f66", "#f6f2e4", "bold"), ("Nuts, Bolts & Nails", "", "#8a2a20", "#f8f0dc", "medium"),
    # 12 market
    ("FAIRSTOCK", "food market", "#c8381f", "#ffffff", "wide"), ("Marrow's", "open early · open late", "#1f7a3c", "#ffffff", "inter"),
    ("DAILY BASKET", "", "#f4f4f0", "#1f6a9a", "wide"), ("Tamsin Foods", "", "#e07a1a", "#ffffff", "inter"),
    # 13 news
    ("Kestrel News", "papers · sweets", "#b8322a", "#ffffff", "bold"), ("THE MORNING POST BOX", "", "#1f3a5a", "#f4ecd4", "wide"),
    ("Penny & Print", "newsagent", "#f0d040", "#222222", "bold"), ("City Kiosk", "", "#26443a", "#f0e8d0", "medium"),
    # 14 halls
    ("LARKFIELD HOUSE", "", "#24282c", "#d8d8d4", "wide"), ("Number Forty", "", "#e0dcd2", "#2c2c2c", "medium"),
    ("THE EXCHANGE", "", "#1c2a3a", "#d8c48a", "wide"), ("Quayside Court", "", "#34403c", "#e8e4d4", "bold"),
    # 15 showroom
    ("HOLLIS MOTORS", "new & used", "#1a1c20", "#f0f0ee", "wide"), ("Brae Kitchens", "", "#e8e8e4", "#2a4a5a", "inter"),
    ("TIDEWAY BOATS", "", "#1f4a6a", "#ffffff", "wide"), ("Granger & Daughters", "pianos", "#2a1a16", "#e4c890", "bold"),
]
PLACES = [
    ("Willowmead School", "", "#1f3f6a", "#ffffff", "inter"), ("St Brannoc's School", "", "#5a1f2a", "#f6ead0", "bold"),
    ("HILLCREST ACADEMY", "", "#20483a", "#ffffff", "wide"), ("Eastfold School", "", "#e8e8e2", "#24446a", "inter"),
    ("Larkfield Hospital", "main entrance", "#1a56a8", "#ffffff", "inter"), ("Marrowdale Hospital", "main entrance", "#1a56a8", "#ffffff", "inter"),
    ("St Orla's Hospital", "main entrance", "#1a56a8", "#ffffff", "inter"), ("Fernhill Hospital", "main entrance", "#1a56a8", "#ffffff", "inter"),
    ("CENTRAL STATION", "", "#1f3a30", "#f2ead4", "wide"), ("Mill Road Station", "", "#1f3a5a", "#ffffff", "bold"),
    ("OLD TOWN STATION", "", "#4a1f1c", "#f4e8cc", "wide"), ("Riverside Station", "", "#22403a", "#f2ead4", "bold"),
    ("TOWN HALL", "", "#d8d0be", "#3a342a", "wide"), ("CITY HALL", "", "#d8d0be", "#3a342a", "wide"),
    ("COUNCIL HOUSE", "", "#d8d0be", "#3a342a", "wide"), ("GUILDHALL", "", "#d8d0be", "#3a342a", "wide"),
    ("KESTREL PARK", "", "#1f3f7a", "#ffffff", "wide"), ("THE MEADOW GROUND", "", "#7a1f2a", "#ffffff", "wide"),
    ("NORTHBANK STADIUM", "", "#1f5a3a", "#ffffff", "wide"), ("ROWAN FIELD", "", "#20242a", "#f0c040", "wide"),
    ("ALDERSON CASTINGS", "", "#e4ddcc", "#2a2622", "wide"), ("Pike & Mercer Ltd", "engineers", "#24443a", "#f0e8d0", "bold"),
    ("HALLOWAY WORKS", "", "#5a2a20", "#f0e4c8", "wide"), ("Brindle Mill", "", "#dcd4c0", "#403428", "bold"),
    ("TAMBER LOGISTICS", "", "#b8321f", "#ffffff", "wide"), ("Velmor Haulage", "", "#1f5a8a", "#ffffff", "inter"),
    ("BRINDLOW CARGO", "", "#f0f0ec", "#1f3f5a", "wide"), ("Eskerby Freight", "", "#1f6a5a", "#ffffff", "inter"),
    ("FLINT", "", "#c8321e", "#ffffff", "wide"), ("GREENWAY", "", "#1f6a3c", "#ffffff", "wide"),
    ("BLUEFINCH", "", "#1f4a9a", "#ffffff", "wide"), ("AMBERGO", "", "#e08a18", "#1c1c1c", "wide"),
    ("Hollin Moor Services", "", "#1f4f8a", "#ffffff", "inter"), ("Three Counties Services", "", "#1f4f8a", "#ffffff", "inter"),
    ("Westering Services", "", "#1f4f8a", "#ffffff", "inter"), ("Long Reach Services", "", "#1f4f8a", "#ffffff", "inter"),
    ("TOWNLINE BUSES", "", "#1f5a9a", "#ffffff", "wide"), ("Quilloway Buses", "", "#a82a24", "#ffffff", "bold"),
    ("LOWER DALE BUSES", "", "#1f6a4a", "#ffffff", "wide"), ("Crossfields Coaches", "", "#e8e4d8", "#5a2a5a", "bold"),
    ("THE GRAND LARCH", "hotel", "#201c1a", "#e8c878", "wide"), ("Hotel Belvane", "", "#1f2c44", "#f0dca8", "bold"),
    ("THE HARROW", "hotel", "#3a1f22", "#f0d8a8", "wide"), ("Pinefold Inn", "rooms", "#f0ebe0", "#2f4a3c", "medium"),
    ("MERIDEN TRUST", "", "#1c2024", "#d8dce0", "wide"), ("Oxley Partners", "", "#e0dfda", "#28323c", "medium"),
    ("STRAND & HOLT", "", "#23303a", "#e4dcc8", "wide"), ("Fairhaven Mutual", "", "#1f4a44", "#f0ece0", "bold"),
    ("CAR PARK", "", "#1a4f9c", "#ffffff", "inter"), ("Market Street Car Park", "", "#1a4f9c", "#ffffff", "inter"),
    ("PARK & WALK", "", "#1a4f9c", "#ffffff", "inter"), ("Old Mill Car Park", "", "#1a4f9c", "#ffffff", "inter"),
    ("TAXIS", "", "#141414", "#f4c430", "wide"), ("PARKING", "", "#1a4f9c", "#ffffff", "wide"),
    ("AMBULANCE · EMERGENCY", "", "#b8281e", "#ffffff", "inter"), ("ENTRANCE", "", "#24282c", "#ffffff", "wide"),
    ("BUS", "", "#1b4f9c", "#ffffff", "wide"), ("DELIVERIES", "", "#e0a818", "#141414", "wide"),
    ("CHARGING", "rapid · all plugs", "#1f8a5a", "#ffffff", "inter"), ("OPEN", "", "#141414", "#ff8a4a", "wide"),
    None, None, None, None,
]
PRICES = [("Unleaded", "1.489"), ("Diesel", "1.559"), ("Super", "1.629"), ("Charging", "0.62")]


def fonts(root):
    base = os.path.join(root, "assets/ui/fonts")

    def font(kind, size):
        if kind in ("inter", "thin"):
            f = ImageFont.truetype(os.path.join(base, "inter.woff2"), size)
            f.set_variation_by_axes([28, 700 if kind == "inter" else 400])
            return f
        return ImageFont.truetype(os.path.join(base, "farther_%s.ttf" % kind), size)
    return font


def fit(font, kind, text, width, height):
    size = height
    while size > 12:
        f = font(kind, size)
        if f.getlength(text) <= width:
            return f
        size -= 2
    return font(kind, 12)


def shade(c, k):
    v = [int(c[i:i + 2], 16) for i in (1, 3, 5)]
    return tuple(max(0, min(255, int(x * k))) for x in v)


def sign(font, spec, number):
    text, small, ground, ink, kind = spec
    k = 3
    img = Image.new("RGB", (W * k, H * k), ground)
    d = ImageDraw.Draw(img)
    rng = random.Random(number)
    if rng.random() < 0.4 and number < 64:
        d.rectangle([5 * k, 5 * k, W * k - 5 * k, H * k - 5 * k], outline=ink, width=2 * k)
    big = fit(font, kind, text, W * k * (0.62 if small else 0.86), int(H * k * 0.66))
    total = big.getlength(text)
    gap = 36 * k
    small_f = None
    if small:
        small_f = fit(font, "medium" if kind != "inter" else "thin", small, W * k * 0.27, int(H * k * 0.3))
        total += gap + small_f.getlength(small)
    x = (W * k - total) / 2
    y = H * k / 2
    # Raised letters: a soft shadow under them.
    shadow = Image.new("L", img.size, 0)
    ImageDraw.Draw(shadow).text((x + 2 * k, y + 3 * k), text, font=big, fill=130, anchor="lm")
    img.paste(shade(ground, 0.45), mask=shadow.filter(ImageFilter.GaussianBlur(2 * k)))
    d = ImageDraw.Draw(img)
    d.text((x, y), text, font=big, fill=ink, anchor="lm")
    if small:
        d.text((x + total, y + H * k * 0.06), small, font=small_f, fill=ink, anchor="rm")
    return img.resize((W, H), Image.LANCZOS)


def price(font, name, value):
    img = Image.new("RGB", (W, H), "#0c0e10")
    d = ImageDraw.Draw(img)
    d.text((26, H / 2), name, font=font("inter", 84), fill="#f0f0ec", anchor="lm")
    d.text((W - 26, H / 2), value, font=font("bold", 116), fill="#ffb020", anchor="rm")
    return img


def hill(d, w, h, y, rough, colour, seed):
    rng = random.Random(seed)
    a = [rng.uniform(0, 6.28) for _ in range(4)]
    pts = [(0, h)]
    for x in range(0, w + 8, 8):
        t = x / w * 6.28
        pts.append((x, y + rough * (math.sin(t + a[0]) + 0.5 * math.sin(t * 2.3 + a[1]) + 0.25 * math.sin(t * 5.1 + a[2]))))
    pts.append((w, h))
    d.polygon(pts, fill=colour)


def gradient(w, h, top, bottom):
    img = Image.new("RGB", (1, h))
    a, b = shade(top, 1), shade(bottom, 1)
    for y in range(h):
        t = y / (h - 1)
        img.putpixel((0, y), tuple(int(p + (q - p) * t) for p, q in zip(a, b)))
    return img.resize((w, h))


def adverts(font):
    out = []
    w, h = 2048, 1024

    def text(d, xy, s, kind, size, fill, anchor="lm"):
        d.text(xy, s, font=font(kind, size), fill=fill, anchor=anchor)
    # 0 a drink
    img = gradient(w, h, "#f8b43a", "#e2571f"); d = ImageDraw.Draw(img)
    d.ellipse([1250, -200, 2250, 800], fill="#fbd67a")
    d.rounded_rectangle([1480, 170, 1800, 930], 60, fill="#c8321e"); d.rounded_rectangle([1560, 60, 1720, 220], 20, fill="#f4ead0")
    d.rectangle([1480, 420, 1800, 680], fill="#f8f0dc"); text(d, (1640, 550), "zest", "wide", 92, "#c8321e", "mm")
    text(d, (110, 380), "Sunny side up.", "bold", 165, "#ffffff"); text(d, (110, 600), "ZEST orange fizz", "medium", 100, "#5a1c0c"); out.append(img)
    # 1 the mountains by train
    img = gradient(w, h, "#7ac0d8", "#f8dcb0"); d = ImageDraw.Draw(img)
    hill(d, w, h, 560, 130, "#7a98b0", 4); hill(d, w, h, 700, 90, "#46708a", 5); hill(d, w, h, 850, 60, "#1f4a4a", 6)
    d.ellipse([1500, 160, 1700, 360], fill="#fff4d0"); d.rounded_rectangle([900, 820, 1900, 910], 36, fill="#c83a24")
    for k in range(9):
        d.rectangle([950 + k * 104, 838, 1026 + k * 104, 872], fill="#f8ecd0")
    text(d, (110, 250), "Go the long way.", "bold", 160, "#143a4a"); text(d, (110, 420), "NORTHERN SCENIC RAILWAY", "wide", 64, "#143a4a"); out.append(img)
    # 2 an electric car
    img = gradient(w, h, "#141a24", "#30485a"); d = ImageDraw.Draw(img)
    d.rectangle([0, 800, w, h], fill="#10151c")
    d.polygon([(760, 780), (820, 640), (1080, 600), (1260, 470), (1600, 470), (1800, 610), (1930, 650), (1950, 780)], fill="#d8e2e8")
    d.polygon([(1120, 600), (1280, 500), (1420, 500), (1420, 600)], fill="#1a2430"); d.polygon([(1450, 500), (1580, 500), (1720, 600), (1450, 600)], fill="#1a2430")
    for x in (980, 1700):
        d.ellipse([x - 110, 680, x + 110, 900], fill="#0a0c10"); d.ellipse([x - 62, 728, x + 62, 852], fill="#8a98a4")
    text(d, (110, 220), "QUIETLY QUICK", "wide", 130, "#ffffff"); text(d, (110, 380), "The new Aster. All electric.", "medium", 80, "#9ad8e8"); out.append(img)
    # 3 bread
    img = gradient(w, h, "#f2e4c8", "#e4c890"); d = ImageDraw.Draw(img)
    d.ellipse([1150, 260, 2000, 960], fill="#9a5a26"); d.ellipse([1190, 280, 1960, 860], fill="#c88240")
    for k in range(4):
        d.arc([1240 + k * 150, 300, 1480 + k * 150, 820], 150, 260, fill="#f0d0a0", width=34)
    text(d, (110, 380), "Baked at five.", "bold", 145, "#4a2a14"); text(d, (110, 560), "HAZEL & RYE", "wide", 84, "#8a4a20"); out.append(img)
    # 4 the sea
    img = gradient(w, h, "#f4d8b8", "#f8f0dc"); d = ImageDraw.Draw(img)
    d.rectangle([0, 560, w, h], fill="#2a8a9a"); hill(d, w, h, 880, 30, "#f0dca4", 9)
    d.polygon([(1400, 760), (1760, 760), (1700, 830), (1460, 830)], fill="#ffffff"); d.polygon([(1580, 740), (1580, 300), (1800, 740)], fill="#e8583a"); d.polygon([(1560, 740), (1560, 380), (1400, 740)], fill="#ffffff")
    text(d, (110, 260), "Seven beaches. One bay.", "bold", 150, "#1f4a5a"); text(d, (110, 420), "VISIT TERN BAY", "wide", 84, "#e8583a"); out.append(img)
    # 5 radio
    img = Image.new("RGB", (w, h), "#5a2a7a"); d = ImageDraw.Draw(img)
    for k in range(7):
        r = 120 + k * 110
        d.arc([1980 - r, 512 - r, 1980 + r, 512 + r], 110, 250, fill="#f0b030" if k % 2 else "#f05a6a", width=40)
    text(d, (110, 400), "Turn it up.", "bold", 180, "#ffffff"); text(d, (110, 630), "LARK 101 FM", "wide", 96, "#f0b030"); out.append(img)
    # 6 a sale of furniture
    img = Image.new("RGB", (w, h), "#dce4dc"); d = ImageDraw.Draw(img)
    d.rounded_rectangle([1080, 420, 1960, 760], 70, fill="#2f6a5a"); d.rounded_rectangle([1010, 520, 1180, 820], 60, fill="#275a4c"); d.rounded_rectangle([1860, 520, 2030, 820], 60, fill="#275a4c")
    d.rounded_rectangle([1150, 610, 1890, 800], 40, fill="#38806c"); d.rectangle([1100, 820, 1130, 900], fill="#6a4a2a"); d.rectangle([1910, 820, 1940, 900], fill="#6a4a2a")
    text(d, (110, 330), "Sit down.", "bold", 210, "#1f3a34"); text(d, (110, 530), "ASH & ALDER furniture", "medium", 74, "#1f3a34"); text(d, (110, 740), "sale ends Sunday", "bold", 88, "#c84a2a"); out.append(img)
    # 7 a play
    img = gradient(w, h, "#101828", "#3a2a4a"); d = ImageDraw.Draw(img)
    d.ellipse([1380, 120, 1860, 600], fill="#f4e8c0"); hill(d, w, h, 800, 70, "#0a0e18", 12)
    d.rectangle([1590, 520, 1660, 800], fill="#0a0e18"); d.polygon([(1550, 530), (1700, 530), (1625, 420)], fill="#0a0e18")
    text(d, (110, 330), "The Lighthouse", "bold", 135, "#f4e8c0"); text(d, (110, 500), "Keeper's Daughter", "bold", 135, "#f4e8c0"); text(d, (110, 700), "PLAYHOUSE · ALL WINTER", "wide", 70, "#c8a0d0"); out.append(img)
    # Tall posters
    tw, th = 1024, 1536
    tall = [
        ("#1f5a5a", "#f0e0b0", "Jazz on\nthe Quay", "Saturday nights"), ("#e8d8c0", "#8a2a24", "Winter\nMarket", "crafts · hot food"),
        ("#d84a2a", "#ffffff", "RUN THE\nCITY", "ten miles, one river"), ("#22283a", "#8ad0e8", "Night\nBus", "every ten minutes"),
        ("#e8b830", "#202020", "Learn\nto cook", "evening classes"), ("#3a5a34", "#f0ecd8", "Plant a\ntree", "Rowan Woods Trust"),
    ]
    for k, (ground, ink, head, foot) in enumerate(tall):
        img = gradient(tw, th, ground, "#%02x%02x%02x" % shade(ground, 0.7)); d = ImageDraw.Draw(img)
        rng = random.Random(k + 40)
        for j in range(7):
            x, y, r = rng.uniform(0, tw), rng.uniform(760, 1300), rng.uniform(60, 260)
            c = shade(ground, rng.uniform(0.75, 1.5))
            [d.ellipse, d.rectangle][k % 2]([x - r, y - r, x + r, y + r], fill=c)
        d.multiline_text((70, 90), head, font=font("bold", 200), fill=ink, spacing=20)
        d.text((74, th - 130), foot, font=font("medium", 76), fill=ink, anchor="lm"); out.append(img)
    # 14 a map of the town, 15 a timetable
    img = Image.new("RGB", (tw, th), "#e8ead8"); d = ImageDraw.Draw(img)
    rng = random.Random(3)
    for k in range(12):
        x = 40 + k * 84 + rng.uniform(-14, 14); d.line([x, 160, x + rng.uniform(-70, 70), th - 60], fill="#ffffff", width=16 if k % 3 else 30)
        y = 180 + k * 112 + rng.uniform(-14, 14); d.line([40, y, tw - 40, y + rng.uniform(-70, 70)], fill="#ffffff", width=16 if k % 3 else 30)
    d.line([0, 1100, 400, 960, 700, 1120, tw, 1000], fill="#8ac0d8", width=80); d.ellipse([440, 640, 520, 720], fill="#d0402a")
    d.rectangle([0, 0, tw, 130], fill="#1b4f9c"); d.text((40, 66), "You are here", font=font("inter", 74), fill="#ffffff", anchor="lm"); out.append(img)
    img = Image.new("RGB", (tw, th), "#f6f6f2"); d = ImageDraw.Draw(img)
    d.rectangle([0, 0, tw, 190], fill="#1b4f9c"); d.text((40, 95), "Bus times", font=font("inter", 110), fill="#ffffff", anchor="lm")
    f = font("thin", 40)
    for r in range(26):
        y = 240 + r * 48
        if r % 2:
            d.rectangle([20, y - 23, tw - 20, y + 23], fill="#e4e8ee")
        for c in range(7):
            d.text((60 + c * 134, y), "%02d:%02d" % (6 + r * 17 // 26, (r * 13 + c * 9) % 60), font=f, fill="#24282c", anchor="lm")
    out.append(img)
    return [i.resize((1024, 512), Image.LANCZOS) for i in out]


def build(root, write_import, template, template_2d):
    font = fonts(root)
    sheet = Image.new("RGB", (W * 4, H * 32))
    specs = SHOPS + PLACES
    assert len(specs) == 128, len(specs)
    for i, spec in enumerate(specs):
        img = price(font, *PRICES[i - 124]) if spec is None else sign(font, spec, i)
        sheet.paste(img, (i % 4 * W, i // 4 * H))
    rel = "assets/buildings/kit_signs.jpg"
    sheet.save(os.path.join(root, rel), quality=88, subsampling=0)
    write_import(rel, template, cols=4, rows=32, pack=0)
    print("  ", rel, os.path.getsize(os.path.join(root, rel)) // 1000, "kB")
    sheet = Image.new("RGB", (4096, 2048))
    for i, img in enumerate(adverts(font)):
        sheet.paste(img, (i % 4 * 1024, i // 4 * 512))
    rel = "assets/buildings/kit_adverts.jpg"
    sheet.save(os.path.join(root, rel), quality=86)
    write_import(rel, template, cols=4, rows=4, pack=0)
    print("  ", rel, os.path.getsize(os.path.join(root, rel)) // 1000, "kB")
