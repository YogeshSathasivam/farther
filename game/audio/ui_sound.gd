class_name UiSound
extends RefCounted
## The sounds of the menus. Works with or without a drive running, and does
## nothing at all when there is no window or no sound:
##   UiSound.play("move" | "select" | "back" | "start")

const AGAIN_MS := 40 # the same sound never starts twice within this time

static var _players: Dictionary = {} # sound -> AudioStreamPlayer
static var _last: Dictionary = {}


static func play(what: String, loud: float = 1.0) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or DisplayServer.get_name() == "headless":
		return
	var sound := "ui_" + what
	if not SoundBank.has(sound):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(sound, -1000)) < AGAIN_MS:
		return
	_last[sound] = now
	var p: AudioStreamPlayer = _players[sound] if is_instance_valid(_players.get(sound)) else null
	if p == null:
		var stream := SoundBank.find(sound)
		if stream == null:
			return # still being made, in the first moments: silence is better than a picture that stands still
		p = AudioStreamPlayer.new()
		p.name = "UiSound_" + what
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		p.max_polyphony = 3
		p.stream = stream
		p.bus = "UI" if AudioServer.get_bus_index("UI") >= 0 else "Master"
		_players[sound] = p
		# The tree may be busy while a screen is being built, so join it when it is free.
		tree.root.add_child.call_deferred(p)
	p.volume_db = linear_to_db(clampf(loud, 0.01, 2.0))
	p.pitch_scale = randf_range(0.985, 1.015) if what == "move" else 1.0
	p.play.call_deferred()
