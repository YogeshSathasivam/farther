class_name MusicPlayer
extends Node
## Plays the player's own music files (mp3, ogg, wav) from a folder. While the
## menus are open and none of that is playing, quiet generated chords play instead.

signal now_playing(title: String)

var tracks: PackedStringArray = []
var index := -1
var _player := AudioStreamPlayer.new()
var _order: Array = []
var _bed := AudioStreamPlayer.new()
var _bed_level := 0.0

const BED_LOUD := 0.42


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DriveAudio.ensure_buses()
	_player.bus = "Music"
	add_child(_player)
	_player.finished.connect(next)
	_bed.bus = "Music"
	add_child(_bed)
	DirAccess.make_dir_recursive_absolute(default_folder())
	Controls.action.connect(func(name: String) -> void:
		if name == "music":
			toggle()
		elif name == "music_next":
			next())


func _process(dt: float) -> void:
	var wanted := 1.0 if in_menus() and not is_playing() and Settings.v("audio/menu_music") else 0.0
	if wanted == 0.0 and _bed_level == 0.0:
		return
	# In slowly, out a little quicker when a drive begins.
	_bed_level = move_toward(_bed_level, wanted, dt * (0.3 if wanted > 0.0 else 0.8))
	if _bed_level <= 0.0:
		_bed.stop()
		return
	if not _bed.playing:
		if _bed.stream == null:
			_bed.stream = SoundBank.find("ambience") # takes a second or two to make, on another thread
			if _bed.stream == null:
				_bed_level = 0.0
				return
		_bed.play()
	_bed.volume_db = linear_to_db(maxf(_bed_level * _bed_level * BED_LOUD, 0.0001))


## True while there is no drive on screen or behind the menu.
func in_menus() -> bool:
	var main := get_parent()
	return main != null and "session" in main and main.session == null


static func default_folder() -> String:
	return ProjectSettings.globalize_path("user://music")


static func folder() -> String:
	var custom := String(Settings.v("audio/music_folder")).strip_edges()
	return custom if custom != "" and DirAccess.dir_exists_absolute(custom) else default_folder()


func scan() -> void:
	tracks = []
	_scan_dir(folder(), 0)
	tracks.sort()
	_order = range(tracks.size())
	if Settings.v("audio/music_shuffle"):
		_order.shuffle()


func _scan_dir(path: String, depth: int) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file in dir.get_files():
		if file.get_extension().to_lower() in ["mp3", "ogg", "wav"] and not file.begins_with("."):
			tracks.append(path.path_join(file))
	if depth < 2:
		for sub in dir.get_directories():
			if not sub.begins_with("."):
				_scan_dir(path.path_join(sub), depth + 1)


func is_playing() -> bool:
	return _player.playing and not _player.stream_paused


func toggle() -> void:
	if _player.playing:
		_player.stream_paused = not _player.stream_paused
		now_playing.emit("Music paused" if _player.stream_paused else title())
	else:
		next()


func stop() -> void:
	_player.stop()


func title() -> String:
	if index < 0 or index >= _order.size():
		return ""
	return tracks[_order[index]].get_file().get_basename().replace("_", " ")


func next() -> void:
	if tracks.is_empty() or index + 1 >= _order.size():
		scan()
		index = -1
	if tracks.is_empty():
		now_playing.emit("No music found. Put mp3, ogg or wav files in: " + folder())
		return
	# Skip files that will not load, but never loop for ever on a folder of bad ones.
	for attempt in tracks.size():
		index = (index + 1) % _order.size()
		var stream := _load(tracks[_order[index]])
		if stream != null:
			_player.stream = stream
			_player.stream_paused = false
			_player.play()
			now_playing.emit("Playing: " + title())
			return
	now_playing.emit("None of the music files could be played")


func _load(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"mp3":
			var bytes := FileAccess.get_file_as_bytes(path)
			if bytes.is_empty():
				return null
			var mp3 := AudioStreamMP3.new()
			mp3.data = bytes
			return mp3
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null
