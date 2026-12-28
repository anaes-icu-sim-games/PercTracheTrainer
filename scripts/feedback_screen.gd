extends MarginContainer
## Pre-session questions ("pre") and end-of-session feedback ("post").
## Questions come from data/feedback.json so they can be edited without code.

signal finished

const UI = preload("res://scripts/ui.gd")

var mode := "pre"
var cfg: Dictionary = {}
var answers := {}
var text_boxes := {}
var parts_tried := {}
var error_label: Label
var body: VBoxContainer

func setup(which: String) -> void:
	mode = which
	cfg = Session.config
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		add_theme_constant_override(side, 32)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	body = UI.vbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	if mode == "pre":
		_build_pre()
	else:
		_build_post()

func _header(title: String) -> void:
	body.add_child(UI.label(title, 32, UI.ACCENT))
	var p := UI.panel(Color(0.12, 0.22, 0.30))
	p.add_child(UI.label(str(cfg["meta"]["notice"]), 16))
	body.add_child(p)
	body.add_child(UI.label("Your anonymous code: " + Session.code, 14, UI.MUTED))

## A row of toggle buttons; stores the chosen value in answers[key].
func _choice_row(key: String, labels: Array, values: Array, wrap: bool, default_index: int = -1) -> Control:
	var group := ButtonGroup.new()
	var on_style := StyleBoxFlat.new()
	on_style.bg_color = UI.ACCENT
	on_style.set_corner_radius_all(6)
	on_style.content_margin_left = 4
	on_style.content_margin_right = 4
	var box: Container
	if wrap:
		box = HFlowContainer.new()
	else:
		box = UI.hbox(6)
	for i in range(labels.size()):
		var b := Button.new()
		b.text = str(labels[i])
		UI.style_button(b)
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_font_size_override("font_size", 16)
		b.custom_minimum_size = Vector2(48, 44)
		b.add_theme_stylebox_override("pressed", on_style)
		b.add_theme_stylebox_override("hover_pressed", on_style)
		b.add_theme_color_override("font_pressed_color", Color(0.05, 0.08, 0.12))
		b.add_theme_color_override("font_hover_pressed_color", Color(0.05, 0.08, 0.12))
		if not wrap:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var val = values[i]
		b.toggled.connect(func(on: bool):
			if on:
				answers[key] = val)
		box.add_child(b)
		if i == default_index:
			b.button_pressed = true
	return box

func _range_values(lo: int, hi: int) -> Array:
	var a: Array = []
	for i in range(lo, hi + 1):
		a.append(i)
	return a

func _question(text: String) -> void:
	body.add_child(UI.label(text, 18))

func _build_pre() -> void:
	var p: Dictionary = cfg["pre"]
	_header("Before you start")
	body.add_child(UI.label(str(p.get("intro", "")), 18))
	var top_skip := UI.button("Skip: I have answered these before", 20)
	top_skip.pressed.connect(_skip)
	body.add_child(top_skip)
	_question(str(p["experience_question"]))
	body.add_child(_choice_row("experience", p["experience_options"], p["experience_options"], true))
	_question(str(p["role_question"]))
	body.add_child(_choice_row("role", p["role_options"], p["role_options"], true, 0))
	_question(str(p["confidence_question"]))
	var nums := _range_values(1, 10)
	body.add_child(_choice_row("confidence", nums, nums, false))
	_footer("Start", "Skip")

func _build_post() -> void:
	var p: Dictionary = cfg["post"]
	_header("Feedback on what you tried today")
	body.add_child(UI.label(str(p.get("intro", "")), 18))
	if p.has("parts_options"):
		_question(str(p["parts_question"]))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 24)
		for opt in p["parts_options"]:
			var cb := CheckBox.new()
			cb.text = str(opt["text"])
			cb.add_theme_font_size_override("font_size", 18)
			UI.style_tick_box(cb)
			var oid := str(opt["id"])
			cb.toggled.connect(func(on: bool):
				if on:
					parts_tried[oid] = true
				else:
					parts_tried.erase(oid))
			row.add_child(cb)
		body.add_child(row)
	if p.has("version_options"):
		_build_version_questions(p)
	_question(str(p["confidence_question"]))
	var nums := _range_values(1, 10)
	body.add_child(_choice_row("confidence", nums, nums, false))
	var scale: Array = p["likert_scale"].duplicate()
	scale.append("Not applicable")
	var vals := _range_values(1, p["likert_scale"].size())
	vals.append(null)
	for item in p["likert_items"]:
		var panel := UI.panel()
		var v := UI.vbox(8)
		panel.add_child(v)
		v.add_child(UI.label(str(item["text"]), 18))
		v.add_child(_choice_row("likert_" + str(item["id"]), scale, vals, true))
		body.add_child(panel)
	var max_len := int(cfg["meta"].get("max_free_text", 600))
	for ft in p["free_text"]:
		_question(str(ft["text"]) + " (optional, up to %d characters)" % max_len)
		var te := TextEdit.new()
		te.custom_minimum_size = Vector2(0, 90)
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.add_theme_font_size_override("font_size", 16)
		body.add_child(te)
		text_boxes[str(ft["id"])] = te
	_footer("Send feedback", "Cancel")

func _option_row(key: String, options: Array) -> Control:
	return _choice_row(key, options.map(func(o): return o["text"]), options.map(func(o): return o["id"]), true)

## Mobile, desktop or both. Only someone who has tried both is asked to compare them.
func _build_version_questions(p: Dictionary) -> void:
	_question(str(p["version_question"]))
	var which := _option_row("version_tried", p["version_options"])
	body.add_child(which)
	var compare := UI.vbox(8)
	compare.add_child(UI.label(str(p["version_compare_question"]), 18))
	compare.add_child(_option_row("version_better", p["version_compare_options"]))
	compare.visible = false
	body.add_child(compare)
	for b in which.get_children():
		b.toggled.connect(func(_on: bool): compare.visible = answers.get("version_tried", "") == "both")

func _footer(ok_text: String, skip_text: String) -> void:
	error_label = UI.label("", 16, UI.BAD)
	body.add_child(error_label)
	var row := UI.hbox()
	var ok := UI.button(ok_text, 22)
	ok.pressed.connect(_submit)
	row.add_child(ok)
	var skip := UI.button(skip_text, 18)
	skip.pressed.connect(_skip)
	row.add_child(skip)
	body.add_child(row)

func _skip() -> void:
	if mode == "pre":
		Session.record("pre", {"skipped": true})
	finished.emit()

func _submit() -> void:
	if mode == "pre":
		# Every question is optional: record whatever was answered.
		Session.record("pre", {
			"skipped": false,
			"experience": answers.get("experience", null),
			"role": answers.get("role", "Prefer not to say"),
			"confidence": answers.get("confidence", null),
		})
		finished.emit()
		return
	var max_len := int(cfg["meta"].get("max_free_text", 600))
	var likert := {}
	for item in cfg["post"]["likert_items"]:
		likert[str(item["id"])] = answers.get("likert_" + str(item["id"]), null)
	var texts := {}
	for k in text_boxes.keys():
		texts[k] = (text_boxes[k] as TextEdit).text.strip_edges().left(max_len)
	Session.record("post", {
		"parts_tried": parts_tried.keys(),
		"version_tried": answers.get("version_tried", null),
		"version_better": answers.get("version_better", null) if answers.get("version_tried", "") == "both" else null,
		"confidence": answers.get("confidence", null),
		"likert": likert,
		"free_text": texts,
	})
	_show_thanks()

func _show_thanks() -> void:
	UI.clear_children(body)
	body.add_child(UI.label("Thank you", 32, UI.GOOD))
	var msg := "Your feedback has been saved anonymously."
	if Session.server_configured():
		msg = "Your feedback has been sent anonymously."
	body.add_child(UI.label(msg, 18))
	var b := UI.button("Back to menu", 22)
	b.pressed.connect(func(): finished.emit())
	body.add_child(b)
