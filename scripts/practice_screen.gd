extends MarginContainer
## Sequence practice: at each point choose the correct next action.
## No timer and no speed score. Errors on safety-critical steps are reported separately.

signal back_requested

const UI = preload("res://scripts/ui.gd")

var steps: Array = []
var phases := {}
var patient := ""
var idx := 0
var results: Array = []
var answered := false
var body: VBoxContainer
var option_buttons: Array = []
var feedback_box: VBoxContainer

func setup(data: Dictionary) -> void:
	steps = data["steps"]
	for p in data["phases"]:
		phases[p["id"]] = p["name"]
	patient = str(data["meta"]["patient"])
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		add_theme_constant_override(side, 32)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	body = UI.vbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	_show_question()

func _top_bar(title: String) -> void:
	var top := UI.hbox()
	var back := UI.button("< Menu")
	back.pressed.connect(func(): back_requested.emit())
	top.add_child(back)
	top.add_child(UI.label(title, 20, UI.ACCENT, false))
	body.add_child(top)

func _show_question() -> void:
	UI.clear_children(body)
	answered = false
	option_buttons = []
	var s: Dictionary = steps[idx]
	_top_bar("Sequence practice   |   Question %d of %d" % [idx + 1, steps.size()])
	body.add_child(UI.label(str(phases[s["phase"]]), 16, UI.MUTED))
	var pc := UI.panel()
	pc.add_child(UI.label("Patient: " + patient, 16, UI.MUTED))
	body.add_child(pc)
	if idx > 0:
		body.add_child(UI.label("Done so far: " + str(steps[idx - 1]["title"]), 16, UI.MUTED))
	body.add_child(UI.label("What do you do next?", 28))

	var opts: Array = [s["action"]]
	opts.append_array(s["distractors"])
	opts.shuffle()
	for o in opts:
		var b := UI.wrapped_button(str(o), 20)
		b.pressed.connect(_on_answer.bind(str(o), b))
		body.add_child(b)
		option_buttons.append(b)
	feedback_box = UI.vbox(10)
	body.add_child(feedback_box)

func _on_answer(text: String, btn: Button) -> void:
	if answered:
		return
	answered = true
	var s: Dictionary = steps[idx]
	var correct: bool = (text == str(s["action"]))
	results.append({"step": s, "chosen": text, "correct": correct})
	for b in option_buttons:
		b.disabled = true
		if b.text == str(s["action"]):
			b.modulate = UI.GOOD
		elif b == btn:
			b.modulate = UI.BAD

	var fp := UI.panel()
	var fv := UI.vbox(8)
	fp.add_child(fv)
	if correct:
		fv.add_child(UI.label("Correct", 22, UI.GOOD))
	else:
		fv.add_child(UI.label("Not quite. The correct action is highlighted in green.", 22, UI.BAD))
		if s.get("safety_critical", false):
			fv.add_child(UI.label("This is a safety-critical step. In real life this error could cause serious harm.", 18, UI.WARN))
	fv.add_child(UI.label(str(s["why"]), 18))
	fv.add_child(UI.label("Source: " + str(s["source"]), 14, UI.MUTED))
	if s.has("note"):
		fv.add_child(UI.label("Sources differ: " + str(s["note"]), 14, UI.WARN))
	var is_last := idx >= steps.size() - 1
	var nb := UI.button("Finish" if is_last else "Next step", 20)
	nb.pressed.connect(_next)
	fv.add_child(nb)
	feedback_box.add_child(fp)

func _next() -> void:
	idx += 1
	if idx >= steps.size():
		_show_debrief()
	else:
		_show_question()

func _show_debrief() -> void:
	UI.clear_children(body)
	_top_bar("Debrief")
	var total := results.size()
	var correct := 0
	var safety_errors: Array = []
	var other_errors: Array = []
	for r in results:
		if r["correct"]:
			correct += 1
		elif r["step"].get("safety_critical", false):
			safety_errors.append(r)
		else:
			other_errors.append(r)
	body.add_child(UI.label("%d of %d steps correct" % [correct, total], 32, UI.ACCENT))
	var sc_total := 0
	for st in steps:
		if st.get("safety_critical", false):
			sc_total += 1
	var sc_col := UI.GOOD if safety_errors.is_empty() else UI.BAD
	body.add_child(UI.label("Safety-critical errors: %d of %d safety-critical steps" % [safety_errors.size(), sc_total], 22, sc_col))

	if safety_errors.is_empty() and other_errors.is_empty():
		body.add_child(UI.label("No errors. Well done.", 22, UI.GOOD))
	if not safety_errors.is_empty():
		body.add_child(UI.label("Safety-critical errors to review", 24, UI.BAD))
		for r in safety_errors:
			body.add_child(_error_card(r))
	if not other_errors.is_empty():
		body.add_child(UI.label("Other errors to review", 24, UI.WARN))
		for r in other_errors:
			body.add_child(_error_card(r))

	var wrong_ids: Array = []
	for r in results:
		if not r["correct"]:
			wrong_ids.append(str(r["step"].get("id", r["step"]["title"])))
	Session.record("activity", {
		"mode": "sequence",
		"correct": correct, "total": total,
		"safety_errors": safety_errors.size(),
		"wrong_steps": wrong_ids,
	})
	var row := UI.hbox()
	var again := UI.button("Try again", 20)
	again.pressed.connect(_restart)
	row.add_child(again)
	var menu := UI.button("Menu", 20)
	menu.pressed.connect(func(): back_requested.emit())
	row.add_child(menu)
	body.add_child(row)

func _error_card(r: Dictionary) -> Control:
	var p := UI.panel()
	var v := UI.vbox(6)
	p.add_child(v)
	var s: Dictionary = r["step"]
	v.add_child(UI.label(str(s["title"]), 20, UI.ACCENT))
	v.add_child(UI.label("You chose: " + str(r["chosen"]), 16, UI.BAD))
	v.add_child(UI.label("Correct: " + str(s["action"]), 16, UI.GOOD))
	v.add_child(UI.label(str(s["why"]), 16))
	return p

func _restart() -> void:
	idx = 0
	results = []
	_show_question()
