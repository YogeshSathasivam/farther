class_name UiIcons
extends RefCounted
## One set of line icons, written as vector drawings on a 24 by 24 grid and turned into
## pictures at the size asked for. Draw them with tex() and tint with the colour.

const S := "<path d='%s' fill='none' stroke='#fff' stroke-width='1.8' stroke-linejoin='miter' stroke-linecap='butt'/>"
const F := "<path d='%s' fill='#fff'/>"

const CLOUD := "M7 18.5h10.2a3.9 3.9 0 0 0 .5-7.8A5.6 5.6 0 0 0 7 9.6 4.5 4.5 0 0 0 7 18.5z"
const HIGH_CLOUD := "M7 14.5h10.2a3.7 3.7 0 0 0 .5-7.4A5.4 5.4 0 0 0 7 6a4.3 4.3 0 0 0 0 8.5z"
const FLAKE := "M12 2.5v19M3.8 7.3l16.4 9.4M20.2 7.3L3.8 16.7M9.4 4l2.6 2.6L14.6 4M9.4 20l2.6-2.6 2.6 2.6M3.6 10.6l3.5-1-1-3.5M20.4 13.4l-3.5 1 1 3.5M20.4 10.6l-3.5-1 1-3.5M3.6 13.4l3.5 1-1 3.5"
const SUN := "M12 7.4a4.6 4.6 0 1 0 0 9.2 4.6 4.6 0 0 0 0-9.2zM12 1.8v3M12 19.2v3M1.8 12h3M19.2 12h3M4.8 4.8l2.1 2.1M17.1 17.1l2.1 2.1M19.2 4.8l-2.1 2.1M6.9 17.1l-2.1 2.1"

const ART := {
	"drive": [[S, "M2 9h20M10.6 9L3.5 21M13.4 9l7.1 12"], [F, "M11.5 10.5h1l.3 2.3h-1.6zM11.1 14.3h1.8l.4 2.9h-2.6zM10.5 18.4h3l.4 3h-3.8z"], [F, "M7.8 7.6a4.2 4.2 0 0 1 8.4 0z"]],
	"garage": [[S, "M2.5 21V8.6L12 3.2l9.5 5.4V21M6.5 21v-9.2h11V21M6.5 15h11M6.5 18h11"]],
	"track": [[S, "M5 22V3"], [S, "M5 4h14.5v9.5H5"], [F, "M5 4h3.6v3.2H5zM12.2 4h3.6v3.2h-3.6zM8.6 7.2h3.6v3.1H8.6zM15.8 7.2h3.7v3.1h-3.7zM5 10.3h3.6v3.2H5zM12.2 10.3h3.6v3.2h-3.6z"]],
	"settings": [[S, "M2.5 6h9M16.5 6h5M2.5 12h3M10.5 12h11M2.5 18h11M18.5 18h3"], [S, "M14 3.5v5M8 9.5v5M16 15.5v5"]],
	"wheel": [[S, "M12 2.8a9.2 9.2 0 1 0 0 18.4 9.2 9.2 0 0 0 0-18.4z"], [S, "M3 11.4h6.2l2.8-1.6 2.8 1.6H21M12 21v-5.8M9.2 11.4l.6 3h4.4l.6-3"]],
	"quit": [[S, "M12 2.5v9.5M7 5.4a8.6 8.6 0 1 0 10 0"]],
	"clear": [[S, SUN]],
	"summer": [[S, SUN]],
	"fair": [[S, "M9.4 6.2A4 4 0 0 1 15 4.4M8.2 1.6l.7 1.9M3.7 5.2l1.8.9M14.8 1.2l-.4 1.8M18.9 4.2l-1.5 1.2"], [S, "M7 20h10.2a3.7 3.7 0 0 0 .5-7.4A5.4 5.4 0 0 0 7 11.5 4.3 4.3 0 0 0 7 20z"]],
	"cloudy": [[S, CLOUD]],
	"overcast": [[S, "M6 20h9.4a3.4 3.4 0 0 0 .5-6.8A5 5 0 0 0 6 12.2 3.9 3.9 0 0 0 6 20z"], [S, "M9.5 7.2A4.6 4.6 0 0 1 18.2 8a3.3 3.3 0 0 1 .6 6.5"]],
	"rain": [[S, HIGH_CLOUD], [S, "M8 17l-1.6 4M12.6 17L11 21M17.2 17l-1.6 4"]],
	"storm": [[S, HIGH_CLOUD], [F, "M12.8 12.4l-4 5.4h3l-1.2 4.6 4.8-6h-3.2l2-4z"]],
	"fog": [[S, "M3 7h13M8 11h13M3 15h15M7 19h12"]],
	"snow": [[S, HIGH_CLOUD], [F, "M7 16.6h1.9v1.9H7zM11.2 18.6h1.9v1.9h-1.9zM15.4 16.6h1.9v1.9h-1.9zM7 20.4h1.9v1.9H7zM15.4 20.4h1.9v1.9h-1.9z"]],
	"winter": [[S, FLAKE]],
	"spring": [[S, "M12 21.5v-9M12 13C12 8.6 9 6 4 6c0 4.8 3 7 8 7zM12 10.5c0-3.9 2.6-6.5 7.6-6.5 0 4.4-2.8 6.5-7.6 6.5"]],
	"autumn": [[S, "M4 20.5L13.5 11M6.6 17.6C3.6 11 8 4 20 3.6 20.4 15 13.6 20 6.6 17.6z"]],
	"dynamic": [[S, "M20.5 12a8.5 8.5 0 0 1-15 5.4M3.5 12a8.5 8.5 0 0 1 15-5.4"], [F, "M19.6 2.4v6h-6zM4.4 21.6v-6h6z"]],
	"clock": [[S, "M12 2.8a9.2 9.2 0 1 0 0 18.4 9.2 9.2 0 0 0 0-18.4zM12 6.5V12l3.8 2.4"]],
	"dice": [[S, "M2.5 6.5h4l10 11h4.5M2.5 17.5h4l3-3.3M13.2 9.9l3.3-3.4H21"], [F, "M18.6 2.6l4.2 3.9-4.2 3.9zM18.6 13.6l4.2 3.9-4.2 3.9z"]],
	"airfield": [[F, "M21 15.6v-1.9l-7.4-4.6V4.3a1.6 1.6 0 0 0-3.2 0v4.8L3 13.7v1.9l7.4-2.3v5l-2.2 1.6v1.5l3.8-1.1 3.8 1.1v-1.5l-2.2-1.6v-5z"]],
	"quarry": [[S, "M2.5 19.5L9 8.5l3.6 5.8 2.2-3.2 6.7 8.4zM15.5 3.5l5 5M18 6l-4.4 4.4"]],
	"pin": [[S, "M12 21.5C7.8 16.2 5.6 13 5.6 9.4a6.4 6.4 0 0 1 12.8 0c0 3.6-2.2 6.8-6.4 12.1z"], [F, "M12 7a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z"]],
	"camera": [[S, "M2.5 7h4.2l1.7-2.8h7.2L17.3 7h4.2v12.5h-19z"], [S, "M12 9.2a3.8 3.8 0 1 0 0 7.6 3.8 3.8 0 0 0 0-7.6z"]],
	"box": [[S, "M3 7.5l9-4.5 9 4.5v9.8l-9 4.2-9-4.2zM3 7.5l9 4.3 9-4.3M12 11.8v9.7M7.6 5.2l9 4.4"]],
	"stopwatch": [[S, "M12 5.4a8 8 0 1 0 0 16 8 8 0 0 0 0-16zM12 9v4.6M9.4 2.4h5.2M12 2.4v3M18 6.6l1.6-1.6"]],
	"map": [[S, "M2.8 5.4l6-2.4 6.4 2.8 6-2.4v15.2l-6 2.4-6.4-2.8-6 2.4zM8.8 3v15.2M15.2 5.8V21"]],
	"route": [[S, "M6 20.5h9.5a3.6 3.6 0 0 0 0-7.2h-7a3.6 3.6 0 0 1 0-7.2H14"], [F, "M4.2 18.2a2.3 2.3 0 1 0 0 4.6 2.3 2.3 0 0 0 0-4.6zM18 1.6v9L22.4 6z"]],
	"resume": [[F, "M6 3.4v17.2L20.4 12z"]],
	"home": [[S, "M3 11.5L12 3.6l9 7.9M5.4 9.6v11h13.2v-11M9.8 20.6v-6h4.4v6"]],
	"paint": [[S, "M12 2.8C8.2 7.8 5.6 11 5.6 14.8a6.4 6.4 0 0 0 12.8 0C18.4 11 15.8 7.8 12 2.8z"], [S, "M8.8 15a3.2 3.2 0 0 0 3.2 3.2"]],
	"wheels": [[S, "M12 2.8a9.2 9.2 0 1 0 0 18.4 9.2 9.2 0 0 0 0-18.4zM12 6.6a5.4 5.4 0 1 0 0 10.8 5.4 5.4 0 0 0 0-10.8z"], [S, "M12 6.6v3.6M17.1 10.3l-3.4 1.2M15.2 16.4l-2.1-2.9M8.8 16.4l2.1-2.9M6.9 10.3l3.4 1.2"], [F, "M12 10.4a1.6 1.6 0 1 0 0 3.2 1.6 1.6 0 0 0 0-3.2z"]],
	"body": [[S, "M1.8 16.6v-4l4-1.6L9.4 7H16l3 3.8 3.2 1.4v4.4h-2.4M4.2 16.6H1.8M9.2 16.6h5.6M12.4 7v4M6 11h13"], [S, "M6.7 14.4a2.4 2.4 0 1 0 0 4.8 2.4 2.4 0 0 0 0-4.8zM17.3 14.4a2.4 2.4 0 1 0 0 4.8 2.4 2.4 0 0 0 0-4.8z"]],
	"interior": [[S, "M7.4 2.8l2 9.8M7.4 2.8h4l2.2 9.8M5.4 12.6h12.2l1.6 5H7zM9.4 17.6v3.6M17 17.6v3.6"]],
	"sound": [[S, "M3 9v6h3.8l5.2 4.4V4.6L6.8 9z"], [S, "M15.4 8.4a5 5 0 0 1 0 7.2M18.2 5.4a9 9 0 0 1 0 13.2"]],
	"graphics": [[S, "M2.5 4h19v12.8h-19zM8 21h8M12 16.8V21"], [S, "M5.4 13.8l4-4.6 3 3.2 2.2-2.2 4 3.6"]],
	"interface": [[S, "M4 18.8a9.6 9.6 0 1 1 16 0"], [S, "M12 14.4l4.8-5.2M4.6 14h2.2M17.2 14h2.2M12 5.4v2.2"]],
	"controls": [[S, "M7 7h10a4.8 4.8 0 0 1 4.8 4.8c0 2.8-.4 6.4-2.6 6.4-2 0-2.4-3-4.2-3H9c-1.8 0-2.2 3-4.2 3-2.2 0-2.6-3.6-2.6-6.4A4.8 4.8 0 0 1 7 7z"], [S, "M7.6 9.4v4M5.6 11.4h4"], [F, "M15.6 9.6h1.8v1.8h-1.8zM17.8 11.8h1.8v1.8h-1.8z"]],
	"world": [[S, "M1.8 19.5L8.6 7l4 7.2 2.4-3.8 7.2 9.1zM16.8 3.4a2.2 2.2 0 1 0 0 4.4 2.2 2.2 0 0 0 0-4.4z"]],
	"traffic": [[S, "M4.4 19v-7l2-6h11.2l2 6v7M4.4 12h15.2M4.4 17.4h15.2M4.4 19v2M19.6 19v2"], [F, "M6.4 13.8h2.8v1.8H6.4zM14.8 13.8h2.8v1.8h-2.8z"]],
	"driving": [[S, "M4 18.8a9.6 9.6 0 1 1 16 0M12 14.4l4.8-5.2"], [F, "M12 12.6a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6z"]],
	"handbrake": [[S, "M12 5.4a6.8 6.8 0 1 0 0 13.6 6.8 6.8 0 0 0 0-13.6zM4 5.6a10 10 0 0 0 0 12.8M20 5.6a10 10 0 0 1 0 12.8"], [S, "M10.4 16V8.6h2.4a2.2 2.2 0 0 1 0 4.4h-2.4"]],
	"lights": [[S, "M11.6 5.4c4.2 0 7.4 2.8 7.4 6.6s-3.2 6.6-7.4 6.6c-1.4-2-1.8-4.2-1.8-6.6s.4-4.6 1.8-6.6zM7.4 7H2M6.6 10.4H2M6.6 13.8H2M7.4 17H2"]],
	"wiper": [[S, "M2.6 9.4a14 14 0 0 1 18.8 0l-4.6 7.2a7.4 7.4 0 0 0-9.6 0zM12 19.8L7.2 8.6"]],
	"star": [[F, "M12 2.6l2.9 6.3 6.9.8-5.1 4.7 1.4 6.8L12 17.8l-6.1 3.4 1.4-6.8-5.1-4.7 6.9-.8z"]],
	"flash": [[F, "M13.6 1.8L4.4 13.4h6L9 22.2l9.6-12.4h-6.4z"]],
	"plate": [[S, "M2 7h20v10H2zM5.4 10v4M8.8 10v4M12 10v4M15.2 10h3.4v4"]],
}

static var _made := {}


## The icon as a white picture px points across. Unknown names give a plain square.
static func tex(name: String, px: int = 48) -> Texture2D:
	var key := "%s:%d" % [name, px]
	if _made.has(key):
		return _made[key]
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>"
	for part: Array in ART.get(name, [[S, "M4 4h16v16H4z"]]):
		svg += String(part[0]) % String(part[1])
	svg += "</svg>"
	var img := Image.new()
	img.load_svg_from_string(svg, px / 24.0)
	var t := ImageTexture.create_from_image(img)
	_made[key] = t
	return t


## Draws an icon with its middle at a point. The picture is made at twice the size, so it stays sharp on big screens.
static func draw(ci: CanvasItem, name: String, middle: Vector2, size: float, colour: Color) -> void:
	ci.draw_texture_rect(tex(name, 96 if size <= 48.0 else 192), Rect2(middle - Vector2(size, size) * 0.5, Vector2(size, size)), false, colour)
