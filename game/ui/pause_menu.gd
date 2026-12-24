class_name PauseMenu
extends Control
## Shown over a drive when the game is paused.

signal resume
signal wheel_test
signal settings
signal to_menu
signal quit

var trip_lines: PackedStringArray = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.025, 0.03, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var col := UiKit.vbox(10)
	centre.add_child(UiKit.panel(col, Vector2(560, 0)))
	col.add_child(UiKit.title("Paused"))
	var first := UiKit.button("Resume", func() -> void: resume.emit())
	col.add_child(first)
	col.add_child(UiKit.button("Settings", func() -> void: settings.emit()))
	col.add_child(UiKit.button("Wheel test", func() -> void: wheel_test.emit()))
	col.add_child(UiKit.button("Back to main menu", func() -> void: to_menu.emit()))
	col.add_child(UiKit.button("Quit", func() -> void: quit.emit()))
	var keys := "%s drive.  %s handbrake.  %s view.  %s back on the road.  %s next vehicle.  %s lights.  %s horn.\n%s autodrive, %s its mode.  %s map.  %s things to do.  %s photo mode.  %s music, %s next song." % [
		"W A S D or arrows", Controls.key_text("handbrake"), Controls.key_text("camera"), Controls.key_text("reset"), Controls.key_text("next_vehicle"), Controls.key_text("lights"), Controls.key_text("horn"),
		Controls.key_text("autodrive"), Controls.key_text("autodrive_mode"), Controls.key_text("map"), Controls.key_text("activities"), Controls.key_text("photo"), Controls.key_text("music"), Controls.key_text("music_next")]
	col.add_child(UiKit.label(keys, true, 14))
	if trip_lines.size() > 0:
		col.add_child(UiKit.label("\n".join(trip_lines.slice(0, 3)), false, 14))
	first.grab_focus.call_deferred()
