extends "res://scripts/sim_screen.gd"
## The whole procedure simulator, laid out for a phone.
## The rules, scoring, patient model and wording of results all come from the game's own
## sim_screen.gd and sim_model.gd. This file only changes the layout and how you touch it:
## the picture and the controls share the screen, and the background text is behind a button.

const PhoneUI = preload("res://mobile/phone_ui.gd")
const TouchView = preload("res://mobile/touch_view3d.gd")
const TouchSlider = preload("res://mobile/touch_slider.gd")

const GAP := 6
const BTN_H := 48
const PANEL_W := 372.0          # controls column when the phone is sideways

const TOUCH_HELP := "One finger on the picture rotates it. Two fingers zoom and move it. Tap the bronchoscope picture to make it bigger."
const MARK_HELP := "\n\nThe blue cross appears where you touch. Touch again or slide to move it, or use the Left, Right, Up and Down buttons to move it 1 mm at a time. Pinch with two fingers to zoom in. Then confirm."
const NEEDLE_HELP := "Set the needle angles with the needle at the skin, then advance it. Head-to-feet angle: 0 deg is perpendicular to the skin; a positive angle means the needle tip points towards the feet (caudally). Side angle: keep it at 0 to stay in the midline. Aspirate for air and watch the needle enter the lumen on the bronchoscope.\n\nWork through 1 Tilt, 2 Side and 3 Advance. Angles can only be changed with the needle at the skin. Slide anywhere on the bar, or hold a button to keep moving.\n\n"

# One short task per tab, so the task box stays one line high and the picture keeps the space.
const PAGE_TASKS := ["Set the head-to-feet angle.", "Keep the needle in the midline.", "Advance the needle into the trachea."]

var body: BoxContainer
var col_a: VBoxContainer
var col_b: VBoxContainer
var top_bar: HBoxContainer
var view_wrap: Control
var status_panel: PanelContainer
var help_sheet: PanelContainer
var about_btn: Button
var tabs: Array = []
var controls_scroll: ScrollContainer
var more_label: Label
var show_picture := true
var pages: Array = []
var landscape := false        # the picture and the controls sit side by side
var mark_before := {}
var grabber: ImageTexture

func setup(d: Dictionary, technique: Dictionary = {}) -> void:
	grabber = _make_grabber()
	super(d, technique)
	PhoneUI.margins(self, 8)
	resized.connect(_arrange)

static func _make_grabber() -> ImageTexture:
	# Drawn at three times the size so it stays sharp on a dense phone screen.
	var n := 102
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in range(n):
		for x in range(n):
			var r := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length()
			img.set_pixel(x, y, Color(1, 1, 1, clampf(n * 0.5 - r, 0.0, 1.0)))
	var t := ImageTexture.create_from_image(img)
	t.set_size_override(Vector2i(34, 34))
	return t

## Only shown when data/sim.json has more than one patient.
func _show_patient_select() -> void:
	super()
	for l in root.find_children("*", "Label", true, false):
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL

# ------------------------------------------------------------------ layout

func _build_layout() -> void:
	_reset_root()
	tabs = []
	pages = []
	body = BoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", GAP)
	root.add_child(body)
	col_a = UI.vbox(GAP)
	col_b = UI.vbox(GAP)
	col_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_a.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(col_a)
	body.add_child(col_b)

	top_bar = UI.hbox(GAP)
	var single: bool = data["patients"].size() == 1
	var back := UI.button("< Menu" if single else "< Patients", 15)
	back.pressed.connect(func(): back_requested.emit() if single else _show_patient_select())
	top_bar.add_child(back)
	side_title = UI.label("", 16, UI.ACCENT)
	side_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	side_title.size_flags_vertical = Control.SIZE_FILL
	top_bar.add_child(side_title)
	about_btn = PhoneUI.about_button(func(): help_sheet.visible = true)
	top_bar.add_child(about_btn)

	task_panel = PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.22, 0.18, 0.06)
	tsb.border_color = UI.WARN
	tsb.set_border_width_all(2)
	tsb.set_corner_radius_all(8)
	tsb.content_margin_left = 10
	tsb.content_margin_right = 10
	tsb.content_margin_top = 5
	tsb.content_margin_bottom = 6
	task_panel.add_theme_stylebox_override("panel", tsb)
	var tv := UI.vbox(0)
	var th := UI.hbox(8)
	th.add_child(UI.label("YOUR TASK", 13, UI.WARN, false))
	task_step = UI.label("", 13, UI.MUTED)
	task_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	th.add_child(task_step)
	tv.add_child(th)
	task_label = UI.label("", 17, Color(1.0, 0.97, 0.85))
	tv.add_child(task_label)
	task_panel.add_child(tv)

	view_wrap = Control.new()
	view_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_wrap.custom_minimum_size = Vector2(0, 120)
	# The 2D views are never shown here but still hold the marks and needle state.
	neck = NeckView.new()
	neck.set_state(model, patient)
	view_wrap.add_child(neck)
	sag = SagittalView.new()
	sag.model = model
	sag.patient = patient
	view_wrap.add_child(sag)
	cut_cb = CheckButton.new()
	cut_cb.button_pressed = true
	cut_cb.visible = false
	view_wrap.add_child(cut_cb)
	view3d = TouchView.new()
	view3d.setup(model, patient, data["landmarks"], neck, sag)
	view3d.clicked.connect(_on_neck_click)
	view3d.touch_began.connect(_remember_mark)
	view3d.pinch_began.connect(_restore_mark)
	view_wrap.add_child(view3d)
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	status_panel = PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.05, 0.07, 0.10, 0.86)
	ssb.set_corner_radius_all(6)
	ssb.content_margin_left = 10
	ssb.content_margin_right = 10
	ssb.content_margin_top = 5
	ssb.content_margin_bottom = 5
	status_panel.add_theme_stylebox_override("panel", ssb)
	status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status = UI.label("", 15, UI.MUTED)
	status_panel.add_child(status)
	view_wrap.add_child(status_panel)
	status_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	status_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN

	controls_scroll = ScrollContainer.new()
	controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls = UI.vbox(GAP)
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.minimum_size_changed.connect(_fit_controls, CONNECT_DEFERRED)
	controls_scroll.add_child(controls)
	controls_scroll.get_v_scroll_bar().value_changed.connect(func(_v): _show_more())
	more_label = UI.label("More below: slide up", 13, UI.ACTION_EDGE)
	more_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# The background text covers the screen when opened, so it takes no space from the picture.
	var sh := PhoneUI.sheet()
	help_sheet = sh[0]
	add_child(help_sheet)
	sh[1].add_child(UI.label("About this step", 20, UI.ACCENT))
	var hp := UI.vbox(4)
	sh[1].add_child(hp)
	instruction = UI.label("", 17, UI.TEXT)
	hp.add_child(instruction)

	# Only used by the results screen.
	log_title = UI.label("", 18, UI.ACCENT)
	log_box = UI.vbox(8)
	_arrange()

func _reset_root() -> void:
	for n in [help_sheet, log_title, log_box]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	super()

func _arrange() -> void:
	if body == null or not is_instance_valid(body):
		return
	# With no picture there is nothing to put beside the controls, so they get the full width.
	landscape = size.x > size.y and show_picture
	body.vertical = not landscape
	for n in [top_bar, task_panel, view_wrap, controls_scroll, more_label]:
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
	view_wrap.visible = show_picture
	for n in [top_bar] if landscape else [top_bar, task_panel]:
		col_a.add_child(n)
	col_a.add_child(view_wrap)
	if landscape:
		col_b.add_child(task_panel)
	col_b.add_child(controls_scroll)
	col_b.add_child(more_label)
	col_b.custom_minimum_size = Vector2(minf(PANEL_W, size.x * 0.5) if landscape else 0.0, 0)
	col_a.size_flags_vertical = Control.SIZE_EXPAND_FILL if show_picture else Control.SIZE_FILL
	col_b.size_flags_vertical = Control.SIZE_FILL if show_picture else Control.SIZE_EXPAND_FILL
	var fill := landscape or not show_picture
	controls_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL if fill else Control.SIZE_FILL
	task_label.add_theme_font_size_override("font_size", 15 if landscape or size.y < 620.0 else 17)
	for n in controls.find_children("*", "Control", true, false):
		if n.has_meta("touch_button"):
			n.custom_minimum_size.y = _btn_h()
		elif n.has_meta("touch_slider"):
			n.custom_minimum_size.y = _btn_h() - 6.0
	_fit_controls.call_deferred()

## Upright, the controls take the height they need but always leave a usable picture; anything
## that does not fit scrolls.
func _fit_controls() -> void:
	if body == null or not is_instance_valid(body) or not is_inside_tree():
		return
	var need := controls.get_combined_minimum_size().y
	if landscape or not show_picture:
		controls_scroll.custom_minimum_size.y = 0
	else:
		var picture := clampf(size.y * 0.24, 140.0, 260.0)
		var room := size.y - 16.0 - top_bar.get_combined_minimum_size().y - task_panel.get_combined_minimum_size().y - picture - 3.0 * GAP
		# If it does not all fit, "More below" needs a line of its own.
		controls_scroll.custom_minimum_size.y = need if need <= room else room - GAP - 18.0
	_show_more.call_deferred()

func _show_more() -> void:
	if body == null or not is_instance_valid(body):
		return
	var hidden := controls.get_combined_minimum_size().y - controls_scroll.size.y
	# Faded, not removed, at the end of the list: removing it would move the buttons.
	if show_picture and not landscape:
		hidden = controls.get_combined_minimum_size().y - controls_scroll.custom_minimum_size.y
	more_label.visible = hidden > 4.0
	more_label.modulate.a = 1.0 if controls_scroll.scroll_vertical < hidden - 8.0 else 0.0

# ------------------------------------------------------------------ wording for a touchscreen

const TOUCH_WORDS := [
	["\n\nUse the blue MOVE THE ETT box to advance or withdraw the tube.", ""],
	["(the coloured box below, or press C)", "(the coloured box)"],
	["(the blue boxes below, or W / S)", "(slide the bar, or hold a button)"],
	["steer the handle (A / D)", "steer the handle"],
	["  (C)", ""],
	["Click", "Touch"],
	["click", "touch"],
]

func _touch_text(t: String) -> String:
	var keys := t.find("Keys: ")
	if keys >= 0:
		t = t.substr(0, keys).strip_edges()
	for w in TOUCH_WORDS:
		t = t.replace(w[0], w[1])
	return t

func _set_stage(name_text: String, instr: String, task: String = "", step: String = "") -> void:
	super(name_text, _touch_text(instr), task, step)
	about_btn.visible = instr != ""
	help_sheet.visible = false
	status_panel.visible = false
	controls_scroll.scroll_vertical = 0
	var want := stage != "signout" and stage != "debrief"
	if want != show_picture:
		show_picture = want
		_arrange()

func _set_task(task: String, step: String = "") -> void:
	super(_touch_text(task), step)
	_fit_controls.call_deferred()

func _set_status(t: String, col: Color = Color(0.65, 0.70, 0.75)) -> void:
	super(_touch_text(t), col)
	status_panel.visible = t != ""

func _touch_button(text: String, cb: Callable, primary: bool = true, size_px: int = 15) -> Button:
	var b := UI.action_button(text, size_px)
	if not primary:
		UI.style_button(b)
	# A finger leaves no hover behind, so a pressed button must not stay lit afterwards.
	b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
	for st in ["normal", "pressed", "hover_pressed", "disabled"]:
		var sb := b.get_theme_stylebox(st) as StyleBoxFlat
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
	b.custom_minimum_size = Vector2(0, _btn_h())
	b.set_meta("touch_button", true)
	b.focus_mode = Control.FOCUS_NONE
	if cb.is_valid():
		b.pressed.connect(cb)
	return b

func _add_button(text: String, cb: Callable) -> Button:
	var b := _touch_button(_touch_text(text), cb, true, 16)
	controls.add_child(b)
	return b

## A button that keeps repeating while it is held down.
func _hold_button(text: String, step: Callable) -> Button:
	var b := _touch_button(text, Callable())
	b.set_meta("hold", true)
	var t := Timer.new()
	b.add_child(t)
	b.button_down.connect(func():
		step.call()
		t.start(0.45))
	t.timeout.connect(func():
		step.call()
		t.start(0.12))
	b.button_up.connect(t.stop)
	return b

func _btn_h() -> float:
	return 40.0 if landscape else float(BTN_H)

func _row(buttons: Array) -> HBoxContainer:
	var r := UI.hbox(GAP)
	for b in buttons:
		r.add_child(b)
	return r

# ------------------------------------------------------------------ marking the neck

## A finger is less exact than a mouse, so each structure is marked first and only counted when
## confirmed. The scoring is the game's own.
func _go_landmarks() -> void:
	super()
	instruction.text += MARK_HELP
	_site_controls("Confirm", _confirm_landmark, 0)

func _confirm_landmark() -> void:
	var at := site
	site_set = false
	super._on_neck_click(at)
	for m in neck.marks:
		if str(m.get("label", "")) == "your click":
			m["label"] = "your mark"
	if stage == "landmarks":
		confirm_site_btn.disabled = true

func _go_pulse() -> void:
	# The cross used for the landmarks is not a needle site.
	site = Vector2(0.0, 11.0)
	site_set = false
	super()

func _feel_pulse() -> void:
	super()
	_set_status(instruction.text, UI.TEXT)

func _go_site() -> void:
	super()
	instruction.text += MARK_HELP
	UI.clear_children(controls)
	_site_controls("Confirm site", _confirm_site, 1)
	_set_status("Touch the neck where you want the needle.")

func _site_controls(confirm_text: String, on_confirm: Callable, kind: int) -> void:
	controls.add_child(_row([
		_hold_button("Left", _nudge.bind(Vector2(-1, 0))),
		_hold_button("Right", _nudge.bind(Vector2(1, 0))),
		_hold_button("Up", _nudge.bind(Vector2(0, -1))),
		_hold_button("Down", _nudge.bind(Vector2(0, 1)))]))
	confirm_site_btn = _touch_button(confirm_text, on_confirm, true, 17)
	confirm_site_btn.disabled = not site_set
	if kind == 0:
		controls.add_child(confirm_site_btn)
	elif kind == 1:
		controls.add_child(_row([_touch_button("Show clue", _show_clue, false), confirm_site_btn]))
	else:
		controls.add_child(_row([_touch_button("Keep the old site", _keep_site, false), confirm_site_btn]))

func _show_clue() -> void:
	if not clue_used:
		clue_used = true
		_log("info", "Used the clue for the needle site.")
	_set_status("Clue: between the 2nd and 3rd, or 3rd and 4th, tracheal rings, in the midline.", Color(0.75, 0.9, 1.0))

func _nudge(d: Vector2) -> void:
	if not site_set:
		_set_status("Touch the neck first to place the mark.", UI.WARN)
		return
	_on_neck_click(site + d)

func _on_neck_click(mm: Vector2) -> void:
	if stage == "landmarks":
		site = mm
		site_set = true
		neck.marks = [{"pos": mm, "color": Color(0.2, 0.4, 1.0), "label": ""}]
		neck.queue_redraw()
		_set_status("Marked. Touch to move it, or confirm.")
		_refresh_site_buttons()
		return
	super(mm)
	if stage == "site" or stage == "resite":
		_set_status("Site marked. Touch to move it, or confirm.")

## Zooming starts with one finger landing first. Put the mark back where it was, so a pinch never moves it.
func _remember_mark() -> void:
	mark_before = {"site": site, "set": site_set, "marks": neck.marks, "text": status.text, "color": status.get_theme_color("font_color")}

func _restore_mark() -> void:
	if not stage in ["landmarks", "site", "resite"] or mark_before.is_empty():
		return
	site = mark_before["site"]
	site_set = mark_before["set"]
	neck.marks = mark_before["marks"]
	_set_status(mark_before["text"], mark_before["color"])
	_refresh_site_buttons()

# ------------------------------------------------------------------ the needle

func _go_needle() -> void:
	stage = "needle"
	_show_view("sag")
	_set_stage("5. Needle puncture", NEEDLE_HELP + TOUCH_HELP, PAGE_TASKS[0])
	depth = 0.0
	max_depth_attempt = 0.0
	aspirated = false
	tabs = []
	pages = []

	var tab_row := UI.hbox(GAP)
	controls.add_child(tab_row)
	var names := ["1 Tilt", "2 Side", "3 Advance"]
	for i in range(3):
		var t := _touch_button(names[i], _show_page.bind(i), false, 16)
		tab_row.add_child(t)
		tabs.append(t)

	angle_label = UI.label("", 16)
	angle_slider = _slider(float(params["angle_min"]), float(params["angle_max"]), 1.0, angle, _on_angle)
	_page(angle_label, angle_slider, "Tip towards the head", "Tip towards the feet", 5.0, [
		_touch_button("Move the site", _go_resite, false),
		_touch_button("Next: side angle", _show_page.bind(1), false)])

	lat_label = UI.label("", 16)
	var lm := float(params.get("lateral_max", 30))
	lat_slider = _slider(-lm, lm, 1.0, lat, _on_lat)
	_page(lat_label, lat_slider, "Tilt to patient's right", "Tilt to patient's left", 2.0, [
		_touch_button("Move the site", _go_resite, false),
		_touch_button("Next: advance", _show_page.bind(2), false)])

	depth_label = UI.label("", 16)
	depth_slider = _slider(0.0, float(params["needle_max"]), 0.5, 0.0, _on_depth)
	_page(depth_label, depth_slider, "Withdraw 2 mm", "Advance 2 mm", 2.0, [
		_touch_button("Aspirate", _on_aspirate),
		_touch_button("Withdraw to the skin", _on_withdraw),
		_touch_button("Needle out, sheath in", _on_accept_needle)])
	_show_page(0)
	_update_needle(false)

func _slider(lo: float, hi: float, step: float, v: float, cb: Callable) -> HSlider:
	var sl := TouchSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = v
	_touch_slider(sl)
	sl.value_changed.connect(cb)
	return sl

func _touch_slider(sl: HSlider) -> void:
	UI.style_slider(sl)
	sl.custom_minimum_size = Vector2(0, _btn_h() - 6)
	sl.set_meta("touch_slider", true)
	sl.focus_mode = Control.FOCUS_NONE
	for g in ["grabber", "grabber_highlight", "grabber_disabled"]:
		sl.add_theme_icon_override(g, grabber)
	sl.connect("blocked", func(): _step_slider(sl, 0.0))

## The value, the bar and its two buttons. "slim" puts the buttons at each end of the bar, for
## steps with more to show underneath.
func _slider_panel(value_label: Label, sl: HSlider, minus: Button, plus: Button, slim: bool = false) -> PanelContainer:
	var p := UI.panel(Color(0.11, 0.19, 0.29))
	var sb := p.get_theme_stylebox("panel") as StyleBoxFlat
	sb.border_color = UI.ACTION_EDGE
	sb.set_border_width_all(2)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 7
	var v := UI.vbox(2)
	p.add_child(v)
	v.add_child(value_label)
	if slim:
		value_label.add_theme_font_size_override("font_size", 14)
		for b in [minus, plus]:
			b.size_flags_horizontal = Control.SIZE_FILL
			b.custom_minimum_size.x = 96
		v.add_child(_row([minus, sl, plus]))
	else:
		v.add_child(sl)
		v.add_child(_row([minus, plus]))
	return p

func _page(value_label: Label, sl: HSlider, minus_text: String, plus_text: String, step: float, actions: Array) -> void:
	var page := UI.vbox(GAP)
	page.add_child(_slider_panel(value_label, sl,
		_hold_button(minus_text, func(): _step_slider(sl, -step)),
		_hold_button(plus_text, func(): _step_slider(sl, step))))
	var act := _row(actions)
	act.custom_minimum_size = Vector2(0, 52)   # room for two lines, so the layout does not jump between tabs
	page.add_child(act)
	controls.add_child(page)
	pages.append(page)

const SLIM_WORDS := {"Withdraw 0.5 cm": "Withdraw", "Advance 0.5 cm": "Advance", "Withdraw 5 mm": "Withdraw", "Advance 5 mm": "Advance",
	"Withdraw 2 mm": "Withdraw", "Advance 2 mm": "Advance", "Handle towards the feet": "To feet", "Handle towards the head": "To head"}

## The movement controls of the ETT, wire and dilator steps come through here from sim_screen.gd.
func _control_box(_title: String, value_label: Label, sl: HSlider, minus_text: String, plus_text: String, step: float, _keys: String) -> void:
	sl.set_script(TouchSlider)
	_touch_slider(sl)
	minus_text = SLIM_WORDS.get(minus_text, minus_text)
	plus_text = SLIM_WORDS.get(plus_text, plus_text)
	controls.add_child(_slider_panel(value_label, sl,
		_hold_button(minus_text, func(): _step_slider(sl, -step)),
		_hold_button(plus_text, func(): _step_slider(sl, step)), true))

func _show_page(i: int) -> void:
	_set_task(PAGE_TASKS[i], "%d of 3" % (i + 1))
	for k in range(pages.size()):
		pages[k].visible = k == i
		var sb := tabs[k].get_theme_stylebox("normal") as StyleBoxFlat
		sb.bg_color = UI.ACTION if k == i else UI.BUTTON_BG
		sb.border_color = UI.ACTION_EDGE if k == i else UI.BUTTON_EDGE

func _go_resite() -> void:
	super()
	instruction.text += MARK_HELP
	UI.clear_children(controls)
	_site_controls("Confirm new site", _confirm_resite, 2)
	_set_status("The needle is out. Touch the neck to move the mark.")

func _keep_site() -> void:
	site = resite_from
	_go_needle()

# ------------------------------------------------------------------ airway, wire and dilator

func _go_prep() -> void:
	super()
	# The cuff state and its button share one line, so the picture keeps the space.
	var old := ett_cuff_btn.get_parent()
	old.remove_child(ett_cuff_state)
	old.remove_child(ett_cuff_btn)
	var row := _row([ett_cuff_state, ett_cuff_btn])
	old.add_child(row)
	ett_cuff_state.add_theme_font_size_override("font_size", 15)
	ett_cuff_state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ett_cuff_btn.add_theme_font_size_override("font_size", 16)
	ett_cuff_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ett_cuff_btn.custom_minimum_size = Vector2(150, _btn_h())
	ett_cuff_btn.focus_mode = Control.FOCUS_NONE
	var sb := ett_cuff_panel.get_theme_stylebox("panel") as StyleBoxFlat
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	_steady(ett_info, 3)
	controls.move_child(ett_info, 1)   # above the bar, so it is in sight while the tube moves

func _toggle_ett_cuff() -> void:
	super()
	# The coloured box says the same, and a message here would cover the cords.
	_set_status("")

func _refresh_ett() -> void:
	super()
	# The coloured cuff box right above already says that the cuff is down.
	ett_info.text = ett_info.text.get_slice("\n", 0)

func _refresh_cuff_panel() -> void:
	super()
	if ett_cuff_btn != null and is_instance_valid(ett_cuff_btn):
		ett_cuff_btn.text = _touch_text(ett_cuff_btn.text)

## Keeps room for the longest message, so buttons do not move under a finger when it changes.
func _steady(l: Label, lines: int) -> void:
	l.add_theme_font_size_override("font_size", 14)
	l.custom_minimum_size.y = lines * 20.0

func _go_wire() -> void:
	super()
	_steady(wire_info, 2)
	controls.move_child(wire_info, 0)

func _go_incision_before_dilate() -> void:
	super()
	_set_status("The skin has not been incised yet." if incision == "deferred" else "The stab incision is too small for the dilator.", UI.WARN)

func _go_dilate(incision_checked: bool = false) -> void:
	super(incision_checked)
	if stage == "dilate":
		_steady(dil_info, 2)
		controls.move_child(dil_info, 0)

## The stoma size stays above the bars; what the tip is doing goes on the picture, where it is
## always in sight.
func _update_dil() -> void:
	super()
	var lines := dil_info.text.split("\n")
	dil_info.text = lines[0]
	# One message at a time, so the picture stays visible: a warning first, then that the target
	# mark has been seen, then where the tip is.
	var col := dil_info.get_theme_color("font_color")
	var warned: bool = col == UI.WARN or col == UI.BAD
	_set_status("" if lines.size() < 2 else lines[lines.size() - 1 if warned else 1], col)
	dil_info.add_theme_color_override("font_color", UI.TEXT)

# ------------------------------------------------------------------ results

func _go_debrief() -> void:
	super()
	var buttons: Array = []
	for c in controls.get_children():
		if c is Button:
			controls.remove_child(c)
			buttons.append(c)
	about_btn.visible = false
	task_panel.visible = false
	controls.add_child(UI.label("What happened", 18, UI.ACCENT))
	# Severity is written as well as coloured, so it does not depend on seeing the colour.
	var words := {"good": "Good: ", "warn": "Review: ", "bad": "Serious: ", "info": ""}
	for e in events:
		controls.add_child(UI.label(str(words.get(str(e["sev"]), "")) + str(e["text"]), 16, _sev_color(str(e["sev"]))))
	var total := UI.label(status.text, 18, status.get_theme_color("font_color"))
	controls.add_child(total)
	controls.move_child(total, 0)
	buttons.reverse()
	col_b.add_child(_row(buttons))
