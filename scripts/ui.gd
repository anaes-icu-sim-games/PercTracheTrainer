extends RefCounted
## Small helpers for building UI in code.

const BG := Color(0.09, 0.11, 0.14)
const PANEL := Color(0.14, 0.17, 0.21)
const ACCENT := Color(0.30, 0.65, 0.95)
const GOOD := Color(0.35, 0.80, 0.50)
const WARN := Color(0.95, 0.75, 0.30)
const BAD := Color(0.95, 0.40, 0.40)
const TEXT := Color(0.92, 0.94, 0.96)
const MUTED := Color(0.65, 0.70, 0.75)
const ACTION := Color(0.13, 0.40, 0.68)        # filled blue: "press me" actions in the simulator
const ACTION_EDGE := Color(0.55, 0.78, 1.0)
const BUTTON_BG := Color(0.20, 0.24, 0.30)     # every other button: raised grey with an outline
const BUTTON_EDGE := Color(0.45, 0.53, 0.63)

static func _box(bg: Color, edge: Color, width: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

static func style_button(b: Button, primary: bool = false) -> void:
	## One look for everything you can press: a filled or raised box with an
	## outline, a brighter hover state and a pointing-hand cursor.
	var bg := ACTION if primary else BUTTON_BG
	var edge := ACTION_EDGE if primary else BUTTON_EDGE
	b.add_theme_stylebox_override("normal", _box(bg, edge))
	b.add_theme_stylebox_override("hover", _box(bg.lightened(0.18), Color(1, 1, 1)))
	b.add_theme_stylebox_override("pressed", _box(bg.darkened(0.25), edge))
	b.add_theme_stylebox_override("hover_pressed", _box(bg.darkened(0.15), Color(1, 1, 1)))
	b.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), Color(1, 1, 1, 0.8)))
	b.add_theme_stylebox_override("disabled", _box(Color(0.15, 0.16, 0.18), Color(0.28, 0.30, 0.33)))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color(1, 1, 1))
	b.add_theme_color_override("font_disabled_color", Color(0.5, 0.52, 0.55))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

static func action_button(text: String, size: int = 18) -> Button:
	## A simulator action: filled blue, centred, full width.
	var b := wrapped_button(text, size)
	style_button(b, true)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b

static func style_slider(sl: HSlider) -> void:
	## A thick track and a large handle so a slider reads as something to drag.
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.30, 0.34, 0.40)
	track.set_corner_radius_all(6)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var filled := StyleBoxFlat.new()
	filled.bg_color = ACTION_EDGE
	filled.set_corner_radius_all(6)
	filled.content_margin_top = 5
	filled.content_margin_bottom = 5
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", filled)
	sl.add_theme_stylebox_override("grabber_area_highlight", filled)
	sl.custom_minimum_size = Vector2(0, 36)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

static func label(text: String, size: int = 18, color: Color = TEXT, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func button(text: String, size: int = 18) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 44)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	style_button(b)
	return b

static func wrapped_button(text: String, size: int = 18) -> Button:
	## Buttons do not wrap text on their own, so use a Button with autowrap enabled.
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 56)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_button(b)
	return b

static func panel(color: Color = PANEL) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	return p

static func vbox(sep: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func hbox(sep: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

static var _tick_images := {}

static func style_tick_box(cb: CheckBox, px: int = 22) -> void:
	## Godot's own empty tick box is dark grey and disappears on this background.
	for st in ["", "_disabled"]:
		cb.add_theme_icon_override("unchecked" + st, _tick_image(false, px))
		cb.add_theme_icon_override("checked" + st, _tick_image(true, px))
	cb.add_theme_constant_override("h_separation", 10)

static func _tick_image(on: bool, px: int) -> ImageTexture:
	## Drawn larger than it is shown, so it stays sharp on a dense screen.
	var key := "%s%d" % [on, px]
	if not _tick_images.has(key):
		var n := 84
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		img.fill(ACTION_EDGE)
		img.fill_rect(Rect2i(7, 7, n - 14, n - 14), ACTION if on else BG)
		if on:
			for i in range(46):
				# Down to the elbow of the tick, then up to its tip.
				var at := Vector2i(18 + i, 42 + i) if i < 16 else Vector2i(18 + i, 58 - (i - 16))
				img.fill_rect(Rect2i(at, Vector2i(9, 9)), Color.WHITE)
		img.generate_mipmaps()
		var t := ImageTexture.create_from_image(img)
		t.set_size_override(Vector2i(px, px))
		_tick_images[key] = t
	return _tick_images[key]
