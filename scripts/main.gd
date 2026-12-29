extends Control
## Entry point. Loads content, shows the menu and switches between screens.


const UI = preload("res://scripts/ui.gd")
const DataLoader = preload("res://scripts/data_loader.gd")
const LearnScreen = preload("res://scripts/learn_screen.gd")
const PracticeScreen = preload("res://scripts/practice_screen.gd")
const EmergencyScreen = preload("res://scripts/emergency_screen.gd")
const SimScreen = preload("res://scripts/sim_screen.gd")
const FeedbackScreen = preload("res://scripts/feedback_screen.gd")

var steps_data = null
var emergency_data = null
var sim_data = null
var tech_data = null
var technique: Dictionary = {}
var current: Control = null
const TECH_FILE := "user://technique.txt"

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tech_data = DataLoader.load_json("res://data/techniques.json")
	if tech_data != null:
		_select_technique(_saved_technique_id())
	emergency_data = DataLoader.load_json("res://data/emergencies.json")
	sim_data = DataLoader.load_json("res://data/sim.json")
	if steps_data == null or emergency_data == null or sim_data == null or tech_data == null:
		_show(_error_screen())
		return
	# The before-questions show the first time the trainer is opened on a device or browser, with an
	# easy skip for someone who has already answered them elsewhere.
	if Session.enabled() and not Session.pre_done:
		_show_feedback("pre")
	else:
		show_menu()

func _saved_technique_id() -> String:
	var f := FileAccess.open(TECH_FILE, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text().strip_edges()

## Loads the step list for a technique. Unknown or empty ids fall back to the first technique.
func _select_technique(id: String) -> void:
	var list: Array = tech_data["techniques"]
	var chosen: Dictionary = list[0]
	for t in list:
		if str(t["id"]) == id:
			chosen = t
	var sd = DataLoader.load_json(str(chosen["steps_file"]))
	if sd == null:
		return
	technique = chosen
	steps_data = sd
	steps_data["meta"]["technique_short"] = str(chosen["name"])
	Session.technique_id = str(chosen["id"])
	var f := FileAccess.open(TECH_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(str(chosen["id"]))

func _technique_row() -> Control:
	var v := UI.vbox(6)
	v.add_child(UI.label("Technique (applies to every mode):", 18, UI.MUTED))
	var row := HFlowContainer.new()
	var group := ButtonGroup.new()
	var on_style := StyleBoxFlat.new()
	on_style.bg_color = UI.ACCENT
	on_style.set_corner_radius_all(6)
	on_style.content_margin_left = 8
	on_style.content_margin_right = 8
	for t in tech_data["techniques"]:
		var b := Button.new()
		b.text = str(t["name"])
		UI.style_button(b)
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_font_size_override("font_size", 18)
		b.custom_minimum_size = Vector2(0, 40)
		b.add_theme_stylebox_override("pressed", on_style)
		b.add_theme_stylebox_override("hover_pressed", on_style)
		b.add_theme_color_override("font_pressed_color", Color(0.05, 0.08, 0.12))
		b.add_theme_color_override("font_hover_pressed_color", Color(0.05, 0.08, 0.12))
		b.button_pressed = str(t["id"]) == str(technique.get("id", ""))
		var tid := str(t["id"])
		b.pressed.connect(func():
			if tid != str(technique.get("id", "")):
				_select_technique(tid)
				show_menu())
		row.add_child(b)
	v.add_child(row)
	return v

func _show_feedback(which: String) -> void:
	var s = FeedbackScreen.new()
	s.setup(which)
	s.finished.connect(show_menu)
	_show(s)

func _show(screen: Control) -> void:
	if current != null:
		remove_child(current)
		current.queue_free()
	current = screen
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _error_screen() -> Control:
	var m := MarginContainer.new()
	m.add_child(UI.label("Could not load the content files in res://data/. Check the Output panel for the JSON error.", 24, UI.BAD))
	return m

func show_menu() -> void:
	var m := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, 48)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)
	var v := UI.vbox(16)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)

	v.add_child(UI.label("Percutaneous Tracheostomy Trainer", 40, UI.ACCENT))
	v.add_child(UI.label(str(steps_data["meta"]["technique"]), 20, UI.MUTED))
	v.add_child(_technique_row())

	v.add_child(UI.label("Version %s" % str(ProjectSettings.get_setting("application/config/version", "1.0")).trim_suffix(".0"), 16, UI.MUTED))
	v.add_child(UI.label("For education only. Follow local guidance. Full disclaimer below.", 16, UI.TEXT))

	var sim := UI.button("Procedure simulator", 24)
	sim.pressed.connect(func(): _show_sim())
	v.add_child(sim)
	var learn := UI.button("Learn the technique", 24)
	learn.pressed.connect(func(): _show_learn())
	v.add_child(learn)
	var practice := UI.button("Sequence practice: what do you do next?", 24)
	practice.pressed.connect(func(): _show_practice())
	v.add_child(practice)
	var emerg := UI.button("Emergency drills", 24)
	emerg.pressed.connect(func(): _show_emergency())
	v.add_child(emerg)
	if Session.enabled():
		var fb := UI.button("Give feedback on what you tried today (anonymous)", 22)
		fb.pressed.connect(func(): _show_feedback("post"))
		v.add_child(fb)
	if not OS.has_feature("web"):
		var quit := UI.button("Quit", 20)
		quit.pressed.connect(func(): get_tree().quit())
		v.add_child(quit)
	if Session.enabled():
		var row := UI.hbox()
		row.add_child(UI.label("Anonymous code: %s" % Session.code, 14, UI.MUTED, false))
		var newp := UI.button("Different person? Start fresh", 14)
		newp.custom_minimum_size = Vector2(0, 32)
		newp.pressed.connect(func():
			Session.start_new_person()
			_show_feedback("pre"))
		row.add_child(newp)
		v.add_child(row)
	# The disclaimer is the last item on the menu.
	var disc_data := _load_disclaimer()
	var disc := UI.panel(Color(0.16, 0.20, 0.26))
	disc.name = "Disclaimer"
	var dv := UI.vbox(8)
	dv.add_child(UI.label("Disclaimer: " + str(disc_data.get("short", "")), 15, UI.TEXT))
	var disc_btn := UI.button("Read the full disclaimer and references", 16)
	disc_btn.pressed.connect(func(): _show_disclaimer())
	dv.add_child(disc_btn)
	disc.add_child(dv)
	v.add_child(disc)

	_show(m)

func _load_disclaimer() -> Dictionary:
	var f := FileAccess.open("res://data/disclaimer.json", FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}

func _show_disclaimer() -> void:
	var d := _load_disclaimer()
	var m := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, 48)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)
	var v := UI.vbox(12)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	var back := UI.button("Back to menu", 18)
	back.pressed.connect(show_menu)
	v.add_child(back)
	v.add_child(UI.label("Disclaimer and references", 32, UI.ACCENT))
	for sec in d.get("sections", []):
		v.add_child(UI.label(str(sec["heading"]), 20, UI.ACCENT))
		v.add_child(UI.label(str(sec["text"]), 16, UI.TEXT))
	v.add_child(UI.label("References", 20, UI.ACCENT))
	var i := 1
	for r in d.get("references", []):
		v.add_child(UI.label("%d. %s" % [i, str(r)], 15, UI.TEXT))
		i += 1
	v.add_child(UI.label("Credits", 20, UI.ACCENT))
	for c in d.get("credits", []):
		v.add_child(UI.label("- " + str(c), 15, UI.MUTED))
	var back2 := UI.button("Back to menu", 18)
	back2.pressed.connect(show_menu)
	v.add_child(back2)
	_show(m)

func _show_learn() -> void:
	var s = LearnScreen.new()
	s.setup(steps_data)
	s.back_requested.connect(show_menu)
	_show(s)

func _show_practice() -> void:
	var s = PracticeScreen.new()
	s.setup(steps_data)
	s.back_requested.connect(show_menu)
	_show(s)

func _show_emergency() -> void:
	var s = EmergencyScreen.new()
	s.setup(emergency_data)
	s.back_requested.connect(show_menu)
	_show(s)

func _show_sim() -> void:
	var s = SimScreen.new()
	s.setup(sim_data, technique)
	s.back_requested.connect(show_menu)
	_show(s)
