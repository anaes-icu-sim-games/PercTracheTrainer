extends Control
## Anterior neck view. The learner clicks to palpate landmarks and mark the skin site.
## Coordinates in millimetres: x = left/right of midline, y = along the neck, 0 = lower border of the cricoid.

signal clicked(mm: Vector2)

const Y_MIN := -68.0
const Y_MAX := 92.0

var model = null  # SimModel instance (left untyped so its methods can be called)
var patient: Dictionary = {}
var revealed: Dictionary = {}
var show_us := false
var marks: Array = []
var s := 3.0
var cx := 0.0
var oy := 0.0

func _ready() -> void:
	custom_minimum_size = Vector2(420, 520)

func set_state(m, p: Dictionary) -> void:
	model = m
	patient = p
	revealed = {}
	show_us = false
	marks = []
	queue_redraw()

func _layout() -> void:
	s = (size.y - 20.0) / (Y_MAX - Y_MIN)
	cx = size.x * 0.5
	oy = 10.0 - Y_MIN * s

func to_px(mm: Vector2) -> Vector2:
	return Vector2(cx + mm.x * s, oy + mm.y * s)

func to_mm(px: Vector2) -> Vector2:
	return Vector2((px.x - cx) / s, (px.y - oy) / s)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_layout()
		clicked.emit(to_mm(event.position))

func _poly(points_mm: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points_mm:
		out.append(to_px(p))
	return out

func _ellipse(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		out.append(to_px(Vector2(c.x + rx * cos(a), c.y + ry * sin(a))))
	return out

func _text(pos_mm: Vector2, t: String, size_px: int, col: Color) -> void:
	draw_string(ThemeDB.fallback_font, to_px(pos_mm), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)

func _draw() -> void:
	if model == null:
		return
	_layout()
	var sy := float(patient["sternal_y"])
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.12, 0.15))
	var skin := Color(0.86, 0.69, 0.58)
	var skin_dark := Color(0.76, 0.58, 0.48)
	draw_colored_polygon(_poly([Vector2(-46, Y_MIN), Vector2(46, Y_MIN), Vector2(50, sy - 30), Vector2(78, sy - 6), Vector2(78, Y_MAX), Vector2(-78, Y_MAX), Vector2(-78, sy - 6), Vector2(-50, sy - 30)]), skin)
	_text(Vector2(-12, Y_MIN + 6), "Chin", 14, Color(0.4, 0.3, 0.25))

	# Always visible surface anatomy
	draw_line(to_px(Vector2(-12, sy - 2)), to_px(Vector2(-30, -25)), skin_dark, 5.0)
	draw_line(to_px(Vector2(12, sy - 2)), to_px(Vector2(30, -25)), skin_dark, 5.0)
	draw_line(to_px(Vector2(-6, sy + 4)), to_px(Vector2(-70, sy - 6)), skin_dark, 6.0)
	draw_line(to_px(Vector2(6, sy + 4)), to_px(Vector2(70, sy - 6)), skin_dark, 6.0)
	draw_circle(to_px(Vector2(0, sy)), 5.0, Color(0.55, 0.38, 0.32))
	draw_line(to_px(Vector2(0, Y_MIN + 8)), to_px(Vector2(0, Y_MAX - 4)), Color(0, 0, 0, 0.12), 1.0)

	# Palpated structures (appear after the learner finds them)
	var white := Color(0.97, 0.95, 0.88, 0.95)
	var outline := Color(0.35, 0.28, 0.2)
	if revealed.has("thyroid_notch"):
		draw_polyline(_poly([Vector2(-14, -50), Vector2(0, -55), Vector2(14, -50), Vector2(12, -26), Vector2(0, -24), Vector2(-12, -26), Vector2(-14, -50)]), outline, 2.0)
		_text(Vector2(18, -50), "thyroid cartilage", 13, outline)
	if revealed.has("cricothyroid"):
		draw_rect(Rect2(to_px(Vector2(-8, -24)), Vector2(16 * s, 10 * s)), Color(0.80, 0.55, 0.45, 0.8))
		_text(Vector2(18, -20), "cricothyroid membrane", 13, outline)
	if revealed.has("cricoid"):
		draw_rect(Rect2(to_px(Vector2(-11, -14)), Vector2(22 * s, 14 * s)), white)
		draw_rect(Rect2(to_px(Vector2(-11, -14)), Vector2(22 * s, 14 * s)), outline, false, 2.0)
		_text(Vector2(14, -6), "cricoid", 13, outline)
		# Rings can be felt below the cricoid but are not numbered
		for k in range(1, model.n_rings() + 1):
			if model.ring_start(k) > Y_MAX:
				break
			draw_rect(Rect2(to_px(Vector2(-10.5, model.ring_start(k))), Vector2(21 * s, model.f("ring_thick") * s)), Color(0.97, 0.95, 0.88, 0.25))

	# Ultrasound overlay
	if show_us:
		draw_rect(Rect2(to_px(Vector2(-40, -20)), Vector2(80 * s, (Y_MAX + 20 - 12) * s)), Color(0.05, 0.10, 0.18, 0.55))
		draw_colored_polygon(_ellipse(Vector2(-22, 14), 9.0, 18.0), Color(0.60, 0.40, 0.45, 0.9))
		draw_colored_polygon(_ellipse(Vector2(22, 14), 9.0, 18.0), Color(0.60, 0.40, 0.45, 0.9))
		_text(Vector2(-39, 36), "thyroid lobe", 12, Color(0.9, 0.8, 0.85))
		draw_circle(to_px(Vector2(-32, 12)), 5.0 * s * 0.6, Color(0.2, 0.3, 0.85, 0.9))
		draw_circle(to_px(Vector2(32, 12)), 5.0 * s * 0.6, Color(0.2, 0.3, 0.85, 0.9))
		for k in range(1, model.n_rings() + 1):
			if model.ring_start(k) > Y_MAX - 4:
				break
			var y0: float = model.ring_start(k)
			draw_rect(Rect2(to_px(Vector2(-10.5, y0)), Vector2(21 * s, model.f("ring_thick") * s)), Color(0.95, 0.93, 0.75, 0.95))
			_text(Vector2(12, y0 + 3.2), "ring %d" % k, 12, Color(0.95, 0.95, 0.8))
		for h in model.hazards():
			var c: Array = h["color"]
			var col := Color(c[0], c[1], c[2], c[3])
			draw_rect(Rect2(to_px(Vector2(float(h["x0"]), float(h["v0"]))), Vector2((float(h["x1"]) - float(h["x0"])) * s, (float(h["v1"]) - float(h["v0"])) * s)), col)
			_text(Vector2(float(h["x0"]) + 1, float(h["v0"]) - 1), str(h["label"]), 12, Color(1, 1, 1))
		_text(Vector2(-39, -16), "ULTRASOUND VIEW", 12, Color(0.6, 0.85, 1.0))

	# Marks
	for m in marks:
		var p: Vector2 = to_px(m["pos"])
		var col: Color = m["color"]
		draw_line(p + Vector2(-8, -8), p + Vector2(8, 8), col, 3.0)
		draw_line(p + Vector2(-8, 8), p + Vector2(8, -8), col, 3.0)
		if m.has("label"):
			draw_string(ThemeDB.fallback_font, p + Vector2(12, 4), str(m["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
