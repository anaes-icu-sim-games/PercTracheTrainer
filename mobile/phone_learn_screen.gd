extends "res://scripts/learn_screen.gd"
## Learn mode on a phone: one step at a time, with the step list behind a button.

const PhoneUI = preload("res://mobile/phone_ui.gd")

var list_sheet: PanelContainer
var detail_scroll: ScrollContainer

func setup(data: Dictionary) -> void:
	steps = data["steps"]
	for p in data["phases"]:
		phases[p["id"]] = p["name"]
	PhoneUI.margins(self, 10)
	var root := UI.vbox(8)
	add_child(root)
	var top := PhoneUI.top_bar("< Menu", func(): back_requested.emit(), str(data["meta"].get("technique_short", data["meta"]["technique"])))
	var all := UI.button("All steps", 15)
	all.pressed.connect(func(): list_sheet.visible = true)
	top.add_child(all)
	root.add_child(top)

	detail_scroll = ScrollContainer.new()
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(detail_scroll)
	detail_box = UI.vbox(10)
	detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(detail_box)

	var nav := UI.hbox(8)
	for pair in [["< Previous", -1], ["Next >", 1]]:
		var b := UI.action_button(str(pair[0]), 17)
		b.custom_minimum_size = Vector2(0, 48)
		var d: int = pair[1]
		b.pressed.connect(func(): _show_step(clampi(index + d, 0, steps.size() - 1)))
		nav.add_child(b)
	root.add_child(nav)

	var sh := PhoneUI.sheet()
	list_sheet = sh[0]
	add_child(list_sheet)
	var last_phase := ""
	for i in steps.size():
		var s: Dictionary = steps[i]
		if s["phase"] != last_phase:
			last_phase = s["phase"]
			sh[1].add_child(UI.label(phases[last_phase], 16, UI.MUTED))
		var b := UI.wrapped_button("%d. %s" % [i + 1, s["title"]], 16)
		b.custom_minimum_size = Vector2(0, 44)
		b.pressed.connect(_show_step.bind(i))
		sh[1].add_child(b)
		step_buttons.append(b)
	_show_step(0)

func _show_step(i: int) -> void:
	super(i)
	list_sheet.visible = false
	detail_scroll.set_deferred("scroll_vertical", 0)
