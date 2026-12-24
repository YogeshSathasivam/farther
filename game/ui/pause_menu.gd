class_name PauseMenu
extends Control
## Shown over a drive when the game is paused.

signal resume
signal wheel_test
signal settings
signal to_menu
signal quit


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
	centre.add_child(UiKit.panel(col, Vector2(380, 0)))
	col.add_child(UiKit.title("Paused"))
	var first := UiKit.button("Resume", func() -> void: resume.emit())
	col.add_child(first)
	col.add_child(UiKit.button("Settings", func() -> void: settings.emit()))
	col.add_child(UiKit.button("Wheel test", func() -> void: wheel_test.emit()))
	col.add_child(UiKit.button("Back to main menu", func() -> void: to_menu.emit()))
	col.add_child(UiKit.button("Quit", func() -> void: quit.emit()))
	col.add_child(UiKit.label("W A S D or arrows to drive.  Space: handbrake.  C: camera.  R: back on the road.\nV: next vehicle.  L: lights.  H: horn.  F: autodrive.  F1: input display.", true, 14))
	first.grab_focus.call_deferred()
