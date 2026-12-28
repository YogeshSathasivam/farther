class_name Still
extends Control
## What stands behind a page: one picture, very soft and darkened, that never moves. In the menus it is made
## from the photograph on show, over a drive from the last picture of the road. Nothing 3D is drawn behind it.

static var picture: Texture2D

var amount := 0.72 # how dark it is


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, UiKit.INK)
	if picture != null:
		UiPictures.cover(self, picture, full)
		draw_rect(full, Color(UiKit.INK, amount))


## Keeps what the window shows at this moment, for the pages over a drive.
static func take(view: Viewport) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var img := view.get_texture().get_image()
	if img == null or img.is_empty():
		return
	img.convert(Image.FORMAT_RGBA8)
	while img.get_width() > 420:
		img.shrink_x2()
	picture = ImageTexture.create_from_image(soften(img))


## A small picture with everything sharp taken out of it. Fit for a thread.
static func soften(img: Image) -> Image:
	var wide := maxf(float(img.get_width()) / maxf(img.get_height(), 1.0), 0.5)
	img.resize(int(54.0 * wide), 54, Image.INTERPOLATE_LANCZOS)
	img.resize(int(270.0 * wide), 270, Image.INTERPOLATE_CUBIC)
	return img
