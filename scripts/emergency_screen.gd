extends MarginContainer
## Emergency drills: branching scenarios with a simulated monitor.
## Decisions are graded good / acceptable / poor / dangerous. There is no speed score.

signal back_requested

const UI = preload("res://scripts/ui.gd")
const MonitorScript = preload("res://scripts/monitor.gd")

var meta: Dictionary = {}
var scenarios: Array = []
var scenario: Dictionary = {}
var node_id := ""
var decisions: Array = []
var answered := false
var option_buttons: Array = []

var root: VBoxContainer
var monitor: Control
var content: VBoxContainer
var feedback_box: VBoxContainer

func setup(data: Dictionary) -> void:
	meta = data["meta"]
	scenarios = data["scenarios"]
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		add_theme_constant_override(side, 32)
	_show_list()

func _reset_root() -> void:
	if root != null:
		remove_child(root)
		root.queue_free()
	root = UI.vbox(12)
	add_child(root)

func _top_bar(title: String, back_to_list: bool) -> void:
	var top := UI.hbox()
	var back := UI.button("< Scenarios" if back_to_list else "< Menu")
	if back_to_list:
		back.pressed.connect(_show_list)
	else:
		back.pressed.connect(func(): back_requested.emit())
	top.add_child(back)
	top.add_child(UI.label(title, 20, UI.ACCENT, false))
	root.add_child(top)

func _show_list() -> void:
	_reset_root()
	_top_bar("Emergency drills", false)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var list := UI.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	# Scenarios with a bedhead sign are emergencies with an established tracheostomy or laryngectomy
	for group in [["During insertion", false], ["Tracheostomy and laryngectomy emergencies (FICM/ICS 2020, NTSP)", true]]:
		list.add_child(UI.label(str(group[0]), 24, UI.ACCENT))
		for sc in scenarios:
			if sc.has("sign") != bool(group[1]):
				continue
			var b := UI.wrapped_button("%s\n%s" % [sc["title"], sc["intro"]], 18)
			b.pressed.connect(_start.bind(sc))
			list.add_child(b)

func _start(sc: Dictionary) -> void:
	scenario = sc
	decisions = []
	node_id = str(sc["start"])
	_reset_root()
	_top_bar(str(sc["title"]), true)
	root.add_child(UI.label(str(sc["intro"]), 18, UI.MUTED))
	if sc.has("sign"):
		# Bedhead sign: green = potentially patent upper airway, red = laryngectomy (neck breather only)
		var red := str(sc["sign"]) == "red"
		var sp := UI.panel(Color(0.55, 0.08, 0.08) if red else Color(0.08, 0.38, 0.16))
		sp.add_child(UI.label(str(sc.get("sign_text", "")), 16, Color(1, 1, 1)))
		root.add_child(sp)
	if sc.has("source"):
		root.add_child(UI.label("Source: " + str(sc["source"]), 13, UI.MUTED))
	monitor = MonitorScript.new()
	root.add_child(monitor)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	content = UI.vbox(12)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	_show_node(true)

func _show_node(first: bool) -> void:
	UI.clear_children(content)
	answered = false
	option_buttons = []
	var node: Dictionary = scenario["nodes"][node_id]
	monitor.set_vitals(node["vitals"], first)

	if node.has("end"):
		_show_outcome(node)
		return

	var tp := UI.panel()
	tp.add_child(UI.label(str(node["text"]), 22))
	content.add_child(tp)
	content.add_child(UI.label("What do you do?", 22, UI.MUTED))
	var choices: Array = node["choices"].duplicate()
	choices.shuffle()
	for c in choices:
		var b := UI.wrapped_button(str(c["text"]), 20)
		b.pressed.connect(_on_choice.bind(c, b, node))
		content.add_child(b)
		option_buttons.append(b)
	feedback_box = UI.vbox(10)
	content.add_child(feedback_box)

func _quality_color(q: String) -> Color:
	match q:
		"good":
			return UI.GOOD
		"acceptable":
			return UI.WARN
		_:
			return UI.BAD

func _quality_label(q: String) -> String:
	match q:
		"good":
			return "Good decision"
		"acceptable":
			return "Acceptable, but not ideal"
		"poor":
			return "Poor decision"
		"dangerous":
			return "Dangerous decision"
	return q

func _on_choice(c: Dictionary, btn: Button, node: Dictionary) -> void:
	if answered:
		return
	answered = true
	var q := str(c["quality"])
	for b in option_buttons:
		b.disabled = true
	btn.modulate = _quality_color(q)
	decisions.append({"situation": str(node["text"]), "choice": str(c["text"]), "quality": q, "feedback": str(c["feedback"])})

	var fp := UI.panel()
	var fv := UI.vbox(8)
	fp.add_child(fv)
	fv.add_child(UI.label(_quality_label(q), 22, _quality_color(q)))
	fv.add_child(UI.label(str(c["feedback"]), 18))
	var nb := UI.button("Continue", 20)
	nb.pressed.connect(_advance.bind(str(c["next"])))
	fv.add_child(nb)
	feedback_box.add_child(fp)

func _advance(next_id: String) -> void:
	node_id = next_id
	_show_node(false)

func _show_outcome(node: Dictionary) -> void:
	var success: bool = (str(node["end"]) == "success")
	var col := UI.GOOD if success else UI.BAD
	content.add_child(UI.label("Outcome: " + ("patient stabilised" if success else "adverse event"), 28, col))
	var op := UI.panel()
	var ov := UI.vbox(8)
	op.add_child(ov)
	ov.add_child(UI.label(str(node["text"]), 20))
	ov.add_child(UI.label(str(node["outcome"]), 18, UI.MUTED))
	content.add_child(op)

	var qualities: Array = []
	for d in decisions:
		qualities.append(str(d["quality"]))
	Session.record("activity", {
		"mode": "emergency",
		"scenario": str(scenario.get("id", scenario.get("title", ""))),
		"outcome": str(node["end"]),
		"decision_qualities": qualities,
	})
	content.add_child(UI.label("Your decisions", 22, UI.ACCENT))
	for d in decisions:
		var p := UI.panel()
		var v := UI.vbox(4)
		p.add_child(v)
		v.add_child(UI.label(_quality_label(d["quality"]), 16, _quality_color(d["quality"])))
		v.add_child(UI.label(str(d["choice"]), 16))
		v.add_child(UI.label(str(d["feedback"]), 14, UI.MUTED))
		content.add_child(p)

	var row := UI.hbox()
	var again := UI.button("Replay", 20)
	again.pressed.connect(func(): _start(scenario))
	row.add_child(again)
	var others := UI.button("Other scenarios", 20)
	others.pressed.connect(_show_list)
	row.add_child(others)
	content.add_child(row)
