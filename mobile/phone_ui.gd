extends RefCounted
## Adjusts controls the game's own screens create so they fit and work on a phone.
## The desktop screens build their buttons and labels in code; adapt() is called for each one as it
## appears, so their wording and logic never have to be copied.

const UI = preload("res://scripts/ui.gd")

static func font_size(s: int) -> int:
	if s >= 28:
		return 24
	if s >= 22:
		return 20
	if s >= 19:
		return 18
	return maxi(s, 14)

static func _in_scroll(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

static func adapt(n: Node) -> void:
	if n is ScrollContainer:
		n.scroll_deadzone = 12
	if n is Label or n is BaseButton:
		if n.has_theme_font_size_override("font_size") and not n.has_meta("phone_font"):
			n.set_meta("phone_font", true)
			n.add_theme_font_size_override("font_size", font_size(n.get_theme_font_size("font_size")))
	if n is Button:
		# A finger leaves no hover behind, so a tapped button must not stay lit.
		if n.has_theme_stylebox_override("hover"):
			n.add_theme_stylebox_override("hover", n.get_theme_stylebox("normal"))
		if n.get_parent() is VBoxContainer:
			n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if n is CheckBox:
		UI.style_tick_box(n, 28)
	# Buttons and panels normally swallow a finger that is trying to scroll past them.
	# Buttons marked "hold" repeat while pressed, so a scroll must not take over from them.
	if (n is Button or n is PanelContainer) and not n.has_meta("hold") and _in_scroll(n):
		n.mouse_filter = Control.MOUSE_FILTER_PASS

static func margins(m: MarginContainer, px: int) -> void:
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, px)

static func top_bar(back_text: String, on_back: Callable, title: String) -> HBoxContainer:
	var top := UI.hbox(8)
	var back := UI.button(back_text, 15)
	back.pressed.connect(on_back)
	top.add_child(back)
	var t := UI.label(title, 17, UI.ACCENT)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.size_flags_vertical = Control.SIZE_FILL
	top.add_child(t)
	return top

static func about_button(on_press: Callable) -> Button:
	var b := UI.button("About\nthis step", 14)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(on_press)
	return b

## A panel that covers the screen until closed. Returns [panel, box to fill].
static func sheet() -> Array:
	var s := UI.panel()
	s.visible = false
	var v := UI.vbox(10)
	s.add_child(v)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	var inner := UI.vbox(8)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(inner)
	var close := UI.action_button("Close", 17)
	close.custom_minimum_size = Vector2(0, 48)
	close.pressed.connect(func(): s.visible = false)
	v.add_child(close)
	return [s, inner]

static func scroll_to(sc: ScrollContainer, target: Control) -> void:
	## Brings the top of target into view once the new text has been laid out.
	for i in range(3):
		await sc.get_tree().process_frame
	if is_instance_valid(sc) and is_instance_valid(target):
		var y := target.global_position.y - sc.global_position.y + sc.scroll_vertical
		sc.scroll_vertical = int(maxf(y - 8.0, 0.0))
