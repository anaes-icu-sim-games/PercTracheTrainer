extends "res://scripts/practice_screen.gd"
## Sequence practice on a phone: same questions and scoring, phone margins and scrolling.

const PhoneUI = preload("res://mobile/phone_ui.gd")

func setup(data: Dictionary) -> void:
	super(data)
	PhoneUI.margins(self, 10)

func _scroll() -> ScrollContainer:
	return body.get_parent() as ScrollContainer

func _top_bar(title: String) -> void:
	body.add_child(PhoneUI.top_bar("< Menu", func(): back_requested.emit(), title.replace("   |   ", ": ")))

func _show_question() -> void:
	super()
	_scroll().set_deferred("scroll_vertical", 0)

func _on_answer(text: String, btn: Button) -> void:
	if answered:
		return
	super(text, btn)
	PhoneUI.scroll_to(_scroll(), feedback_box)

func _show_debrief() -> void:
	super()
	_scroll().set_deferred("scroll_vertical", 0)
