class_name UiKit
extends RefCounted
## The look of the game's screens: colours, typefaces, the shared theme, sounds and
## the small drawing helpers every screen uses. The signature is a horizon: a thin line
## with a low sun on it that travels to whatever is chosen.

const ACCENT := Color(1.0, 0.545, 0.16)
const ACCENT_HI := Color(1.0, 0.79, 0.42)
const TEXT := Color(0.965, 0.955, 0.93)
const DIM := Color(0.965, 0.955, 0.93, 0.66)
const FAINT := Color(0.965, 0.955, 0.93, 0.34)
const INK := Color(0.022, 0.027, 0.035)
const PANEL := Color(0.022, 0.027, 0.035, 0.82)
const PLATE := Color(0.955, 0.945, 0.915) # what is chosen turns into this, with INK on it
const GOOD := Color(0.35, 0.85, 0.45)
const BAD := Color(0.95, 0.35, 0.3)
const CLASS_COLOURS := {"S": Color(0.93, 0.2, 0.32), "A": Color(1.0, 0.47, 0.13), "B": Color(0.98, 0.74, 0.16), "C": Color(0.28, 0.74, 0.52), "D": Color(0.3, 0.62, 0.92)}

static var _theme: Theme
static var _theme_scale := 0.0
static var _fonts := {}
static var _sound: Variant = null
static var _sound_looked := false


## A text size after the player's text scale.
static func fs(size: int) -> int:
	return int(round(size * float(Settings.v("ui/text_scale"))))


## A length that grows with the text, for rows and boxes that hold words.
static func px(size: float) -> float:
	return size * (0.55 + 0.45 * float(Settings.v("ui/text_scale")))


# --- Whose game it is ---

const MAKER := "Built by Yogesh  ·  yogeshdesign.com"
const MAKER_PAGE := "https://yogeshdesign.com"


# --- Typefaces ---

## wide: titles. bold and medium: labels in capitals. num: slanted figures. body and strong: sentences.
static func font(kind: String = "body") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var ts := TextServerManager.get_primary_interface()
	var out := FontVariation.new()
	var inter: Font = load("res://assets/ui/fonts/inter.woff2")
	match kind:
		"wide":
			out.base_font = load("res://assets/ui/fonts/farther_wide.ttf")
			out.fallbacks = [inter]
		"bold":
			out.base_font = load("res://assets/ui/fonts/farther_bold.ttf")
			out.spacing_glyph = 1
			out.fallbacks = [inter]
		"medium":
			out.base_font = load("res://assets/ui/fonts/farther_medium.ttf")
			out.spacing_glyph = 1
			out.fallbacks = [inter]
		"num":
			out.base_font = load("res://assets/ui/fonts/farther_bold.ttf")
			out.variation_transform = Transform2D(Vector2(1.0, 0.17), Vector2(0.0, 1.0), Vector2.ZERO)
			out.fallbacks = [inter]
		"num_wide":
			out.base_font = load("res://assets/ui/fonts/farther_wide.ttf")
			out.variation_transform = Transform2D(Vector2(1.0, 0.17), Vector2(0.0, 1.0), Vector2.ZERO)
			out.fallbacks = [inter]
		"strong":
			out.base_font = inter
			out.variation_opentype = {ts.name_to_tag("wght"): 620}
		_:
			out.base_font = inter
			out.variation_opentype = {ts.name_to_tag("wght"): 470}
	_fonts[kind] = out
	return out


static func text_width(kind: String, text: String, size: int) -> float:
	return font(kind).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## The words, or as many of them as there is room for, with three dots behind.
static func fitted(kind: String, text: String, size: int, room: float) -> String:
	if text_width(kind, text, size) <= room:
		return text
	while text.length() > 1 and text_width(kind, text + "…", size) > room:
		text = text.left(-1).strip_edges(false, true)
	return text + "…"


# --- Sounds ---

## Menu sounds: "move", "select", "back" or "start". Silent when the sound script is not there.
static func sound(what: String) -> void:
	if not _sound_looked:
		_sound_looked = true
		if ResourceLoader.exists("res://game/audio/ui_sound.gd"):
			_sound = load("res://game/audio/ui_sound.gd")
	if _sound != null and DisplayServer.get_name() != "headless":
		_sound.call("play", what)


# --- Theme for ordinary controls ---

static func _flat(colour: Color, radius: int = 0, margin: int = 9) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin + 9
	sb.content_margin_right = margin + 9
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


static func theme() -> Theme:
	var want := float(Settings.v("ui/text_scale"))
	if _theme != null and is_equal_approx(_theme_scale, want):
		return _theme
	_theme_scale = want
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = fs(17)
	t.set_color("font_color", "Label", TEXT)
	t.set_font("font", "Button", font("bold"))
	t.set_font_size("font_size", "Button", fs(17))
	var normal := _flat(Color(1, 1, 1, 0.075))
	normal.border_color = Color(1, 1, 1, 0.16)
	normal.border_width_bottom = 1
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", _flat(Color(1, 1, 1, 0.17)))
	t.set_stylebox("pressed", "Button", _flat(ACCENT))
	t.set_stylebox("disabled", "Button", _flat(Color(1, 1, 1, 0.03)))
	# Drawn over the button, so it is a frame rather than a plate; UiButton does the full change.
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = PLATE
	focus.set_border_width_all(3)
	focus.set_expand_margin_all(2)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.3))
	t.set_stylebox("panel", "PanelContainer", _flat(PANEL, 0, 20))
	t.set_stylebox("normal", "LineEdit", _flat(Color(1, 1, 1, 0.08), 0, 8))
	t.set_stylebox("focus", "LineEdit", focus)
	t.set_font("font", "LineEdit", font("bold"))
	t.set_font_size("font_size", "LineEdit", fs(19))
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.5))
	var rail := _flat(Color(1, 1, 1, 0.07), 0, 0)
	rail.content_margin_left = 3
	rail.content_margin_right = 3
	t.set_stylebox("scroll", "VScrollBar", rail)
	for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var g := _flat(Color(1, 1, 1, 0.4) if state == "grabber" else ACCENT, 0, 0)
		t.set_stylebox(state, "VScrollBar", g)
	t.set_stylebox("panel", "TooltipPanel", _flat(INK, 0, 6))
	_theme = t
	return t


# --- Small builders ---

static func title(text: String, size: int = 34) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font("wide"))
	l.add_theme_font_size_override("font_size", fs(size))
	return l


## A short label in capitals.
static func caps(text: String, size: int = 15, colour: Color = DIM, kind: String = "bold") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(kind))
	l.add_theme_font_size_override("font_size", fs(size))
	l.add_theme_color_override("font_color", colour)
	return l


static func label(text: String, dim: bool = false, size: int = 17) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs(size))
	if dim:
		l.add_theme_color_override("font_color", DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, on_press: Callable, min_width: float = 0.0) -> UiButton:
	var b := UiButton.new()
	b.text = text
	b.pressed.connect(func() -> void: sound("select"))
	b.pressed.connect(on_press)
	if min_width > 0.0:
		b.custom_minimum_size.x = min_width
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


static func panel(content: Control, min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	p.add_child(content)
	return p


static func vbox(gap: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func hbox(gap: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


static func gap(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A screen-sized child that takes no clicks.
static func fill(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A gradient over the whole screen, to put words on. from and to are 0..1 across the screen.
static func shade(a: Color, b: Color, from: Vector2, to: Vector2) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill_from = from
	t.fill_to = to
	var r := TextureRect.new()
	r.texture = t
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fill(r)
	return r


## The name of the game as large as fits a box, in its own shape.
static func logo_size(box: Vector2) -> Vector2:
	var s := (load("res://assets/ui/logo.svg") as Texture2D).get_size()
	return s * minf(box.x / s.x, box.y / s.y)


## The back of a page: a soft, darkened picture that stands still. amount is how dark.
static func frost(amount: float = 0.72) -> Still:
	var r := Still.new()
	r.amount = amount
	fill(r)
	return r


static func clock_text(hours: float) -> String:
	var minutes := int(round(fposmod(hours, 24.0) * 60.0)) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60]


# --- Drawing ---

## Text with its top left corner at pos.
static func write(ci: CanvasItem, kind: String, pos: Vector2, text: String, size: int, colour: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	var f := font(kind)
	ci.draw_string(f, pos + Vector2(0.0, f.get_ascent(size)), text, align, width, size, colour)


## Capitals centred on a height, for labels inside rows and buttons.
static func write_mid(ci: CanvasItem, kind: String, x: float, mid_y: float, text: String, size: int, colour: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	# Capitals stand 0.7 of the size in the game's face and 0.727 in the other.
	var cap := 0.35 if kind in ["wide", "bold", "medium", "num", "num_wide"] else 0.363
	ci.draw_string(font(kind), Vector2(x, mid_y + size * cap), text, align, width, size, colour)


## A figure with its unit: the number slanted, the unit small beside it in ordinary letters.
## Returns how wide it is; with dry, it is only measured.
static func write_units(ci: CanvasItem, x: float, mid_y: float, text: String, size: int, colour: Color, dry: bool = false) -> float:
	var cut := text.rfind(" ")
	var number := text if cut < 0 else text.left(cut)
	var unit := "" if cut < 0 else text.substr(cut + 1)
	var w := text_width("num", number, size)
	var small := int(size * 0.6)
	if not dry:
		write_mid(ci, "num", x, mid_y, number, size, colour)
		if unit != "":
			# On the same line as the foot of the number.
			ci.draw_string(font("strong"), Vector2(x + w + size * 0.24, mid_y + size * 0.35), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(colour, colour.a * 0.85))
	return w if unit == "" else w + size * 0.24 + text_width("strong", unit, small)


## The class badge: a letter on its colour and the rating on ink.
static func draw_badge(ci: CanvasItem, at: Vector2, letter: String, rating: int, size: float) -> float:
	var c: Color = CLASS_COLOURS.get(letter, ACCENT)
	var w1 := size * 1.1
	var w2 := size * 1.9
	ci.draw_rect(Rect2(at, Vector2(w1, size)), c)
	ci.draw_rect(Rect2(at + Vector2(w1, 0), Vector2(w2, size)), PLATE)
	write_mid(ci, "wide", at.x, at.y + size * 0.5, letter, int(size * 0.72), INK, HORIZONTAL_ALIGNMENT_CENTER, w1)
	write_mid(ci, "bold", at.x + w1, at.y + size * 0.5, str(rating), int(size * 0.7), INK, HORIZONTAL_ALIGNMENT_CENTER, w2)
	return w1 + w2


## Arrow heads left and right of a value.
static func draw_chevron(ci: CanvasItem, at: Vector2, way: float, size: float, colour: Color) -> void:
	ci.draw_polyline(PackedVector2Array([at + Vector2(-way * size * 0.32, -size * 0.6), at + Vector2(way * size * 0.32, 0.0), at + Vector2(-way * size * 0.32, size * 0.6)]), colour, maxf(size * 0.24, 2.0), true)
