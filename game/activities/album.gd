class_name Album
extends Node
## The places a player has found, each with a page: its name, what it is, the day it was
## first visited and a picture. The player's own picture, taken there in photo mode,
## takes the place of the one made on arrival.

const FOLDER := "user://album"
const NEAR := 75.0 # metres from the middle or the gate that count as a visit
const OWN_PICTURE := 320.0 # how far off a picture may still be of the place
const KINDS := {1: "Airfield", 2: "Quarry", 3: "Race circuit"}

const TAKE := 2 # pictures of an earlier way of taking them are taken again at the next visit

static var current: Album

var world: World
var acts: Activities
var _card: AlbumCard
var _pictures: Dictionary = {} # path -> texture
var _again: Dictionary = {} # pages whose picture is being renewed


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


static func kind_name(kind: int) -> String:
	return String(Sights.KINDS.get(kind, KINDS.get(kind, "Place")))


## Every page, the newest first: {id, seed, name, kind, day, x, z, photo, own}.
func pages() -> Array:
	var out: Array = []
	for id: String in acts.album_ids():
		var page: Dictionary = acts.album_page(id)
		page["id"] = id
		out.append(page)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("at", 0.0)) > float(b.get("at", 0.0)))
	return out


## Called about once a second with where the car is, in the world.
func look(wx: float, wz: float) -> void:
	if world.sights != null:
		for s: Dictionary in (world.sights as Sights).near(wx, wz):
			if float(s["dist"]) > 400.0:
				break
			var gate := Vector2(float(s["gate_x"]) - wx, float(s["gate_z"]) - wz).length()
			if minf(float(s["dist"]), gate) < NEAR:
				visit(int(s["id"]), int(s["kind"]), PlaceNames.spot(acts.world_seed(), int(s["id"]), int(s["kind"])), s)
				return


## Opens a page for a place unless it has one. s is as Landmarks.near gives it. Returns whether it is new.
func visit(number: int, kind: int, title: String, s: Dictionary) -> bool:
	var id := "%d_%d" % [acts.world_seed(), number]
	if acts.album_ids().has(id):
		var old: Dictionary = acts.album_page(id)
		if not bool(old.get("own", false)) and int(old.get("take", 1)) < TAKE and not _again.has(id):
			_again[id] = true
			_arrive(id, old, s, false)
		return false
	var page := {"seed": acts.world_seed(), "name": title, "kind": kind, "at": Time.get_unix_time_from_system(), "day": Time.get_date_string_from_system(), "x": s["x"], "z": s["z"], "photo": "", "own": false, "take": TAKE}
	acts.album_write(id, page, true)
	acts.found_place(title)
	_arrive(id, page, s)
	return true


func _arrive(id: String, page: Dictionary, s: Dictionary, show_it: bool = true) -> void:
	# It may still be on its way when a drive begins beside it.
	for i in 40:
		if world.sights == null or (world.sights as Sights).stands(int(s.get("id", 0))):
			break
		await get_tree().create_timer(0.25).timeout
		if not is_inside_tree():
			return
	var img := await _picture_of(s)
	if not is_inside_tree():
		return
	if img != null:
		page["photo"] = await _keep_aside(id, img)
		if not is_inside_tree():
			return
		# The player may have put a picture of their own there meanwhile.
		if bool(acts.album_page(id).get("own", false)):
			return
		page["take"] = TAKE
		acts.album_write(id, page)
	if not show_it:
		return
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = AlbumCard.new()
	_card.page = page
	_card.picture = picture(page)
	add_child(_card)


## Where to take it from: [from, look at], in the world's own metres.
func _spot_for(s: Dictionary) -> Array:
	var gen := world.gen
	var hubs := (world.sights as Sights).hubs(int(s.get("id", 0)))
	var sun: Vector3 = world.atmosphere.sun_dir if world.atmosphere != null else Vector3.UP
	var from_ms := Time.get_ticks_msec()
	var best: Array = await Slices.on_thread(get_tree(), AlbumView.find.bind(gen, s, hubs, sun))
	if Args.has("warm-log"):
		print("the spot for the album took %d ms on a thread" % (Time.get_ticks_msec() - from_ms))
	if not is_inside_tree() or best.is_empty():
		return AlbumView.by_gate(gen, s, hubs)
	# Trees and hills are out of the way; a house or a sign may still stand there.
	var here := Vector3(world.origin_x, 0.0, world.origin_z)
	for one: Array in best:
		var way: Vector3 = (one[1] as Vector3) - (one[0] as Vector3)
		var room := minf(way.length() - 16.0, 60.0)
		if room <= 1.0 or float(one[2]) < float(best[0][2]) - 0.15:
			continue
		var from := (one[0] as Vector3) - here
		if world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way.normalized() * room)).is_empty():
			return one
	return best[0]


## One look at the place from the best spot round it, drawn once at a small size without the car's instruments.
func _picture_of(s: Dictionary) -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var spot := await _spot_for(s)
	if not is_inside_tree():
		return null
	# The world may have moved under the camera while that was worked out.
	var here := Vector3(world.origin_x, 0.0, world.origin_z)
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	# Drawn exactly as the drive is: any other way of smoothing edges needs everything in sight prepared anew, which
	# stopped the picture for seconds when a place was reached for the first time.
	var drive := get_viewport()
	vp.msaa_3d = drive.msaa_3d
	vp.screen_space_aa = drive.screen_space_aa
	vp.use_taa = drive.use_taa
	vp.use_debanding = drive.use_debanding
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.fov = 58.0
	cam.far = 6000.0
	vp.add_child(cam)
	add_child(vp)
	vp.world_3d = world.get_world_3d()
	cam.global_position = (spot[0] as Vector3) - here
	cam.look_at((spot[1] as Vector3) - here)
	cam.make_current()
	var from_ms := Time.get_ticks_msec()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if Args.has("warm-log"):
		print("the picture for the album took %d ms" % (Time.get_ticks_msec() - from_ms))
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


## The same as _keep, but the file is written on a thread, as the car is still moving.
func _keep_aside(id: String, img: Image) -> String:
	if Settings.sandbox:
		return _keep(id, img)
	var path := "%s/%s.jpg" % [FOLDER, id]
	var ok: bool = await Slices.on_thread(get_tree(), func() -> bool:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
		return img.save_jpg(path, 0.88) == OK)
	_pictures[path] = ImageTexture.create_from_image(img)
	return path if ok else ""


func _keep(id: String, img: Image) -> String:
	if Settings.sandbox:
		_pictures[id] = ImageTexture.create_from_image(img)
		return id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var path := "%s/%s.jpg" % [FOLDER, id]
	_pictures.erase(path)
	return path if img.save_jpg(path, 0.88) == OK else ""


## The picture on a page, or null.
func picture(page: Dictionary) -> Texture2D:
	var path := String(page.get("photo", ""))
	if path == "":
		return null
	if not _pictures.has(path):
		var img := Image.new()
		_pictures[path] = ImageTexture.create_from_image(img) if FileAccess.file_exists(path) and img.load(path) == OK else null
	return _pictures[path]


## Photo mode hands every picture over; one taken at a place that has been found goes into its page.
## Returns the name of the place, or nothing.
func offer(img: Image, wx: float, wz: float) -> String:
	var best := OWN_PICTURE
	var found := {}
	for page: Dictionary in pages():
		var d := Vector2(float(page["x"]) - wx, float(page["z"]) - wz).length()
		if int(page["seed"]) == acts.world_seed() and d < best:
			best = d
			found = page
	if found.is_empty():
		return ""
	var small := img.duplicate() as Image
	small.convert(Image.FORMAT_RGB8)
	var k := 1280.0 / small.get_width()
	if k < 1.0:
		small.resize(1280, int(small.get_height() * k), Image.INTERPOLATE_LANCZOS)
	found["photo"] = _keep(found["id"], small)
	found["own"] = true
	acts.album_write(found["id"], found)
	return found["name"]
