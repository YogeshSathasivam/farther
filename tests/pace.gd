extends RefCounted
## The limits in the tests, in milliseconds, are for the Mac that the game is made on. GitHub's machines are shared with
## others and draw nothing on a graphics chip: there every limit on the clock is this many times as long, and nothing
## else about a test is different.


static func of_machine() -> float:
	return 4.0 if OS.get_environment("GITHUB_ACTIONS") == "true" else 1.0
