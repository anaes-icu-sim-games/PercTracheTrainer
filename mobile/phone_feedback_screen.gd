extends "res://scripts/feedback_screen.gd"
## Feedback questions on a phone: the 1 to 10 scale is two rows of five.

const PhoneUI = preload("res://mobile/phone_ui.gd")

func setup(which: String) -> void:
	super(which)
	PhoneUI.margins(self, 12)

func _choice_row(key: String, labels: Array, values: Array, wrap: bool, default_index: int = -1) -> Control:
	var box := super(key, labels, values, true, default_index)
	if not wrap:
		for b in box.get_children():
			b.custom_minimum_size = Vector2(60, 46)
	return box
