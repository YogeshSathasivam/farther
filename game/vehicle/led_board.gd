class_name LedBoard
extends RefCounted
## Words written in little lamps, for route displays and fare meters. Each board is a small picture,
## one pixel to a lamp, made only when its words change, so a street full of buses costs nothing.

const AMBER := Color(1.0, 0.52, 0.05)
const RED := Color(1.0, 0.08, 0.03)
const WHITE := Color(1.0, 0.96, 0.88)
const SHADER := preload("res://game/shaders/led_board.gdshader")

## Letters five lamps wide and seven tall: a byte for each column, the top row in the lowest bit.
const FONT := {
	" ": "0000000000", "!": "00005F0000", "&": "3649552250", "'": "0005030000", "(": "001C224100", ")": "0041221C00", "+": "08083E0808", ",": "0050300000",
	"-": "0808080808", ".": "0060600000", "/": "2010080402", ":": "0036360000", "0": "3E5149453E", "1": "00427F4000", "2": "4261514946", "3": "2141454B31",
	"4": "1814127F10", "5": "2745454539", "6": "3C4A494930", "7": "0171090503", "8": "3649494936", "9": "064949291E", "?": "0201510906", ">": "0041221408", "<": "0814224100",
	"A": "7E1111117E", "B": "7F49494936", "C": "3E41414122", "D": "7F4141221C", "E": "7F49494941", "F": "7F09090901", "G": "3E4149497A", "H": "7F0808087F",
	"I": "00417F4100", "J": "2040413F01", "K": "7F08142241", "L": "7F40404040", "M": "7F020C027F", "N": "7F0408107F", "O": "3E4141413E", "P": "7F09090906",
	"Q": "3E4151215E", "R": "7F09192946", "S": "4649494931", "T": "01017F0101", "U": "3F4040403F", "V": "1F2040201F", "W": "3F4038403F", "X": "6314081463",
	"Y": "0708700807", "Z": "6151494543", "£": "487E494942", "$": "242A7F2A12", "€": "143E555541", "*": "082A1C2A08",
}
const PLAIN := {"À": "A", "Á": "A", "Â": "A", "Ã": "A", "Ä": "A", "Å": "A", "Æ": "A", "Ç": "C", "È": "E", "É": "E", "Ê": "E", "Ë": "E", "Ì": "I", "Í": "I", "Î": "I", "Ï": "I", "Ñ": "N", "Ò": "O", "Ó": "O", "Ô": "O", "Õ": "O", "Ö": "O", "Ø": "O", "Ù": "U", "Ú": "U", "Û": "U", "Ü": "U", "Ý": "Y", "’": "'"}

static var _made := {}


static func width_of(text: String, scale: int = 1) -> int:
	return maxi(text.length() * 6 - 1, 0) * scale


static func _write(img: Image, at: Vector2i, text: String, colour: Color, scale: int) -> void:
	var x := at.x
	for ch: String in text.to_upper():
		var bits: String = FONT.get(ch, FONT.get(PLAIN.get(ch, " "), FONT[" "]))
		for c in 5:
			var column := bits.substr(c * 2, 2).hex_to_int()
			for r in 7:
				if column >> r & 1:
					for i in scale:
						for j in scale:
							var p := Vector2i(x + c * scale + i, at.y + r * scale + j)
							if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
								img.set_pixelv(p, colour)
		x += 6 * scale


## A route number at the left and where it goes beside it, as big as the board allows.
static func route(size: Vector2i, number: String, place: String, colour: Color = AMBER) -> Material:
	var key := "%s|%s|%s|%s" % [size, number, place, colour.to_html(false)]
	if _made.has(key):
		return _made[key]
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	var big := maxi(size.y / 8, 1)
	var left := 1
	if number != "":
		if place == "":
			left = maxi((size.x - width_of(number, big)) / 2, 0)
		_write(img, Vector2i(left, (size.y - 7 * big + 1) / 2), number, colour, big)
		left += width_of(number, big) + 5 * big
	var room := size.x - left - 1
	var scale := big
	while scale > 1 and width_of(place, scale) > room:
		scale -= 1
	var lines: Array[String] = [place]
	if scale == 1 and width_of(place) > room and place.contains(" ") and size.y >= 15:
		var words := place.split(" ")
		lines = [" ".join(words.slice(0, (words.size() + 1) / 2)), " ".join(words.slice((words.size() + 1) / 2))]
	var tall := lines.size() * 8 * scale - scale
	for i in lines.size():
		_write(img, Vector2i(left + maxi((room - width_of(lines[i], scale)) / 2, 0), (size.y - tall + 1) / 2 + i * 8 * scale), lines[i], colour, scale)
	return _keep(key, img)


## Figures pushed to the right, as on a meter, with a small word at the left.
static func meter(size: Vector2i, word: String, figures: String, colour: Color = RED) -> Material:
	var key := "m%s|%s|%s|%s" % [size, word, figures, colour.to_html(false)]
	if _made.has(key):
		return _made[key]
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	_write(img, Vector2i(1, (size.y - 7) / 2), word, WHITE.darkened(0.3), 1)
	_write(img, Vector2i(size.x - width_of(figures) - 1, (size.y - 7) / 2), figures, colour, 1)
	return _keep(key, img)


static func _keep(key: String, img: Image) -> Material:
	if _made.size() > 160: # words long gone from every bus
		_made.clear()
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("dots", ImageTexture.create_from_image(img))
	_made[key] = m
	return m
