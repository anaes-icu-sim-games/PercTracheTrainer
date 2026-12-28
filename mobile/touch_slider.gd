extends HSlider
## Slider for fingers. Dragging moves it by how far the finger travels, so touching the track
## never makes the value jump: a stray tap must not advance the needle.

signal blocked   # touched while not editable

var _drag := false
var _start_x := 0.0
var _start_value := 0.0

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not editable:
			blocked.emit()
		_drag = event.pressed and editable
		_start_x = event.position.x
		_start_value = value
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		value = _start_value + (event.position.x - _start_x) * (max_value - min_value) / maxf(size.x, 1.0)
		accept_event()
	elif event is InputEventMouseButton or event is InputEventScreenDrag:
		accept_event()
