class_name CareerMenu
extends UiPages
## The career: your haulage firm, its jobs, vehicles and money. The frame only; the career fills in the pages.

signal start(opts: Dictionary)


func _init() -> void:
	heading = "CAREER"
	pages = ["Jobs", "Garages", "Fleet", "Staff", "Money"]
	icons = ["route", "home", "body", "driving", "flag"]
	hint_items = [["accept", "CHOOSE"], ["back", "BACK"]]


func _page(name: String) -> void:
	_heading(name.to_upper())
	_note = "This part of the game is still being built."
