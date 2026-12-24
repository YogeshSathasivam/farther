extends SceneTree
## The problem report must build without errors and must not contain the home folder's path.
##   godot --headless --path . -s tests/report_test.gd


func _init() -> void:
	var body := ProblemReport.text()
	var home := OS.get_environment("USERPROFILE") if OS.get_name() == "Windows" else OS.get_environment("HOME")
	var ok := body.begins_with("Farther problem report") and body.contains("Graphics:") and body.contains("Settings changed")
	var private := home.length() > 3 and body.contains(home)
	print(body.substr(0, 700))
	print("REPORT TEST PASSED" if ok and not private else "REPORT TEST FAILED")
	quit(0 if ok and not private else 1)
