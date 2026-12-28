extends "res://scripts/main.gd"
## Entry point for the combined desktop and phone game.
## Desktop: exactly the game's own main.gd and screens. Phone: the same content and rules in screens
## laid out for a small touchscreen (res://mobile/). The choice is made when the game opens and each
## time the menu is shown, never in the middle of an activity.

const PhoneUI = preload("res://mobile/phone_ui.gd")
const PhoneSim = preload("res://mobile/phone_sim_screen.gd")
const PhoneLearn = preload("res://mobile/phone_learn_screen.gd")
const PhonePractice = preload("res://mobile/phone_practice_screen.gd")
const PhoneEmergency = preload("res://mobile/phone_emergency_screen.gd")
const PhoneFeedback = preload("res://mobile/phone_feedback_screen.gd")

const LAYOUT_FILE := "user://layout.txt"
const PHONE_SIDE := 600.0   # a touchscreen whose shorter side is under this is a phone; larger ones are tablets
# Screens smaller than this shrink the phone layout slightly rather than cut it off.
const MIN_PORTRAIT := Vector2(360, 570)
const MIN_LANDSCAPE := Vector2(640, 342)
const STRIP_H := 24.0

var phone := false
var choice := "auto"        # "auto", "phone" or "desktop", from the switch on the menu
var on_menu := false
var strip: PanelContainer

func _ready() -> void:
	var f := FileAccess.open(LAYOUT_FILE, FileAccess.READ)
	if f != null:
		var saved := f.get_as_text().strip_edges()
		if saved == "phone" or saved == "desktop":
			choice = saved
	get_window().size_changed.connect(_on_window_resized)
	get_tree().node_added.connect(_on_node_added)
	_choose_layout()
	super()

# ------------------------------------------------------------------ which layout

func _device_scale() -> float:
	return maxf(DisplayServer.screen_get_scale(), 1.0)

func _looks_like_phone() -> bool:
	var s := Vector2(get_window().size) / _device_scale()
	if DisplayServer.is_touchscreen_available():
		return minf(s.x, s.y) < PHONE_SIDE
	return s.x < PHONE_SIDE   # a narrow browser window on a computer

func _choose_layout() -> void:
	phone = _looks_like_phone() if choice == "auto" else choice == "phone"
	var w := get_window()
	if phone:
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		w.content_scale_size = Vector2i.ZERO
	else:
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		w.content_scale_size = Vector2i(1280, 720)
	_fit_window()

func _fit_window() -> void:
	var w := get_window()
	var k := 1.0
	if phone:
		# Draw text and buttons at their real size instead of shrinking a 1280 x 720 page to fit.
		var need := MIN_LANDSCAPE if w.size.x > w.size.y else MIN_PORTRAIT
		k = minf(_device_scale(), minf(w.size.x / need.x, w.size.y / need.y))
	if k > 0.0 and absf(w.content_scale_factor - k) > 0.001:
		w.content_scale_factor = k

func _on_window_resized() -> void:
	if on_menu and choice == "auto" and _looks_like_phone() != phone:
		show_menu()
	else:
		_fit_window()

func _switch_layout() -> void:
	choice = "desktop" if phone else "phone"
	var f := FileAccess.open(LAYOUT_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(choice)
	show_menu()

# ------------------------------------------------------------------ screens

func _on_node_added(n: Node) -> void:
	if phone and is_ancestor_of(n):
		PhoneUI.adapt(n)

func _show(screen: Control) -> void:
	on_menu = false
	super(screen)
	if strip != null:
		strip.queue_free()
		strip = null
	if not phone:
		return
	screen.offset_top = STRIP_H
	strip = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI.WARN
	strip.add_theme_stylebox_override("panel", sb)
	var l := UI.label("MOBILE-FRIENDLY TEST COPY", 14, Color(0.12, 0.09, 0.02))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	strip.add_child(l)
	add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_bottom = STRIP_H

func show_menu() -> void:
	_choose_layout()
	super()
	on_menu = true
	if phone:
		PhoneUI.margins(current, 14)
		for l in current.find_children("*", "Label", true, false):
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v: VBoxContainer = current.get_child(0).get_child(0)
	var sw := UI.button("Switch to the desktop version" if phone else "Switch to the mobile version", 16)
	sw.pressed.connect(_switch_layout)
	v.add_child(sw)
	v.add_child(UI.label("Mobile-friendly test copy, not the live game. Feedback given here stays on this device and is not sent.", 14, UI.MUTED))

func _show_disclaimer() -> void:
	super()
	if phone:
		PhoneUI.margins(current, 14)

func _show_feedback(which: String) -> void:
	if not phone:
		super(which)
		return
	var s = PhoneFeedback.new()
	s.setup(which)
	s.finished.connect(show_menu)
	_show(s)

func _open(s, data) -> void:
	s.setup(data)
	s.back_requested.connect(show_menu)
	_show(s)

func _show_learn() -> void:
	if phone:
		_open(PhoneLearn.new(), steps_data)
	else:
		super()

func _show_practice() -> void:
	if phone:
		_open(PhonePractice.new(), steps_data)
	else:
		super()

func _show_emergency() -> void:
	if phone:
		_open(PhoneEmergency.new(), emergency_data)
	else:
		super()

func _show_sim() -> void:
	if not phone:
		super()
		return
	var s = PhoneSim.new()
	s.setup(sim_data, technique)
	s.back_requested.connect(show_menu)
	_show(s)
