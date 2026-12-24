class_name ProblemReport
extends RefCounted
## Gathers what someone would need to look into a problem: the system, the
## settings that differ from their defaults, and the end of the game's log.
## Nothing is sent anywhere; the player chooses whether to attach the file.


static func text() -> String:
	var lines: PackedStringArray = []
	lines.append("Farther problem report")
	lines.append("Game version: %s" % ProjectSettings.get_setting("application/config/version", "?"))
	lines.append("Engine: Godot %s" % Engine.get_version_info().get("string", "?"))
	lines.append("System: %s %s (%s)" % [OS.get_name(), OS.get_version(), OS.get_distribution_name()])
	lines.append("Processor: %s, %d threads" % [OS.get_processor_name(), OS.get_processor_count()])
	lines.append("Memory: %.1f GB" % (float(OS.get_memory_info().get("physical", 0)) / 1073741824.0))
	lines.append("Graphics: %s (%s), driver %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), " ".join(OS.get_video_adapter_driver_info())])
	lines.append("Renderer: %s" % RenderingServer.get_current_rendering_driver_name())
	var screen := DisplayServer.window_get_current_screen()
	lines.append("Screen: %s at %.0f Hz, window %s" % [DisplayServer.screen_get_size(screen), DisplayServer.screen_get_refresh_rate(screen), DisplayServer.window_get_size()])
	lines.append("Frame rate now: %.0f" % Engine.get_frames_per_second())
	lines.append("Memory in use: %.0f MB" % (float(OS.get_static_memory_usage()) / 1048576.0))
	var tree := Engine.get_main_loop() as SceneTree
	var controls: Node = tree.root.get_node_or_null("Controls") if tree != null else null
	if controls != null:
		lines.append("Steering wheel: %s" % (controls.get("wheel_name") if controls.call("has_wheel") else "none"))
	var pads: PackedStringArray = []
	for id in Input.get_connected_joypads():
		pads.append(Input.get_joy_name(id))
	lines.append("Game controllers: %s" % (", ".join(pads) if not pads.is_empty() else "none"))
	lines.append("")
	lines.append("Settings changed from their defaults:")
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	var changed := 0
	if settings != null:
		var defaults: Dictionary = settings.get("DEFAULTS")
		var keys := defaults.keys()
		keys.sort()
		for key: String in keys:
			if key == "audio/music_folder":
				continue
			var now: Variant = settings.call("base", key)
			if now != defaults[key]:
				lines.append("  %s = %s" % [key, now])
				changed += 1
	if changed == 0:
		lines.append("  none")
	lines.append("")
	lines.append("End of the game's log:")
	var log_text := FileAccess.get_file_as_string("user://logs/godot.log")
	if log_text == "":
		lines.append("  (no log file)")
	else:
		var log_lines := log_text.split("\n")
		for i in range(maxi(0, log_lines.size() - 120), log_lines.size()):
			lines.append("  " + log_lines[i])
	return _without_home("\n".join(lines) + "\n")


## The home folder's name is usually the player's own name; keep it out of the report.
static func _without_home(text: String) -> String:
	var home := OS.get_environment("USERPROFILE") if OS.get_name() == "Windows" else OS.get_environment("HOME")
	if home.length() > 3:
		text = text.replace(home, "~").replace(home.replace("\\", "/"), "~")
	return text


## Writes the report to the Documents folder (or the game's own folder) and
## returns where it went, or "" if it could not be written.
static func save() -> String:
	var body := text()
	var targets: PackedStringArray = []
	var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if docs != "":
		targets.append(docs.path_join("Farther-problem-report.txt"))
	targets.append("user://problem_report.txt")
	for t in targets:
		var f := FileAccess.open(t, FileAccess.WRITE)
		if f != null:
			f.store_string(body)
			f.close()
			return ProjectSettings.globalize_path(t)
	return ""
