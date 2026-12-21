extends MarginContainer
## Learn mode: browse the steps with rationale, sources and safety flags.

signal back_requested

const UI = preload("res://scripts/ui.gd")

var steps: Array = []
var phases := {}
var index := 0
var detail_box: VBoxContainer
var step_buttons: Array = []

func setup(data: Dictionary) -> void:
	steps = data["steps"]
	for p in data["phases"]:
		phases[p["id"]] = p["name"]
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		add_theme_constant_override(side, 24)

	var root := UI.vbox(12)
	add_child(root)

	var top := UI.hbox()
	root.add_child(top)
	var back := UI.button("< Menu")
	back.pressed.connect(func(): back_requested.emit())
	top.add_child(back)
	top.add_child(UI.label("Learn the technique: " + str(data["meta"].get("technique_short", data["meta"]["technique"])), 24, UI.ACCENT, false))

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)

	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(380, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(left_scroll)
	var left := UI.vbox(4)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left)

	var last_phase := ""
	for i in steps.size():
		var s: Dictionary = steps[i]
		if s["phase"] != last_phase:
			last_phase = s["phase"]
			left.add_child(UI.label(phases[last_phase], 16, UI.MUTED, false))
		var b := UI.button("%d. %s" % [i + 1, s["title"]], 16)
		b.pressed.connect(_show_step.bind(i))
		left.add_child(b)
		step_buttons.append(b)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(right_scroll)
	detail_box = UI.vbox(14)
	detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(detail_box)

	var nav := UI.hbox()
	right.add_child(nav)
	var prev := UI.button("< Previous")
	prev.pressed.connect(func(): _show_step(maxi(index - 1, 0)))
	nav.add_child(prev)
	var next := UI.button("Next >")
	next.pressed.connect(func(): _show_step(mini(index + 1, steps.size() - 1)))
	nav.add_child(next)

	_show_step(0)

func _show_step(i: int) -> void:
	index = i
	for j in step_buttons.size():
		step_buttons[j].modulate = UI.ACCENT if j == i else Color.WHITE
	UI.clear_children(detail_box)
	var s: Dictionary = steps[i]
	detail_box.add_child(UI.label("%s   |   step %d of %d" % [phases[s["phase"]], i + 1, steps.size()], 16, UI.MUTED))
	detail_box.add_child(UI.label(str(s["title"]), 30, UI.ACCENT))
	if s.get("safety_critical", false):
		var badge := UI.panel(Color(0.35, 0.12, 0.12))
		badge.add_child(UI.label("SAFETY-CRITICAL STEP", 16, UI.BAD))
		detail_box.add_child(badge)
	detail_box.add_child(UI.label("What to do", 18, UI.MUTED))
	detail_box.add_child(UI.label(str(s["detail"]), 20))
	detail_box.add_child(UI.label("Why it matters", 18, UI.MUTED))
	detail_box.add_child(UI.label(str(s["why"]), 20))
	if s.has("note"):
		var n := UI.panel(Color(0.30, 0.20, 0.08))
		n.add_child(UI.label("Sources differ: " + str(s["note"]), 16, UI.WARN))
		detail_box.add_child(n)
	detail_box.add_child(UI.label("Source: " + str(s["source"]), 14, UI.MUTED))
