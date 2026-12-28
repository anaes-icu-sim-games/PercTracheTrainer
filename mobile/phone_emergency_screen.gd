extends "res://scripts/emergency_screen.gd"
## Emergency drills on a phone: same scenarios and grading. The monitor stays at the top, the
## bedhead sign and choices scroll under it, and the scenario background is behind a button.

const PhoneUI = preload("res://mobile/phone_ui.gd")
const PhoneMonitor = preload("res://mobile/phone_monitor.gd")

var intro: Label
var scroll: ScrollContainer
var about: PanelContainer

func setup(data: Dictionary) -> void:
	super(data)
	PhoneUI.margins(self, 10)

func _reset_root() -> void:
	if about != null:
		remove_child(about)
		about.queue_free()
		about = null
	super()

func _top_bar(title: String, back_to_list: bool) -> void:
	if back_to_list:
		root.add_child(PhoneUI.top_bar("< Drills", _show_list, title))
	else:
		root.add_child(PhoneUI.top_bar("< Menu", func(): back_requested.emit(), title))

func _start(sc: Dictionary) -> void:
	scenario = sc
	decisions = []
	node_id = str(sc["start"])
	_reset_root()
	root.add_theme_constant_override("separation", 8)
	_top_bar(str(sc["title"]), true)
	var sh := PhoneUI.sheet()
	about = sh[0]
	add_child(about)
	sh[1].add_child(UI.label(str(sc["intro"]), 17))
	if sc.has("source"):
		sh[1].add_child(UI.label("Source: " + str(sc["source"]), 14, UI.MUTED))
	var ab := PhoneUI.about_button(func(): about.visible = true)
	ab.text = "About\nthis drill"
	root.get_child(0).add_child(ab)

	monitor = PhoneMonitor.new()
	root.add_child(monitor)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var outer := UI.vbox(10)
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(outer)
	intro = UI.label(str(sc["intro"]), 16, UI.MUTED)
	outer.add_child(intro)
	if sc.has("sign"):
		# Bedhead sign: green = potentially patent upper airway, red = laryngectomy (neck breather only)
		var red := str(sc["sign"]) == "red"
		var sp := UI.panel(Color(0.55, 0.08, 0.08) if red else Color(0.08, 0.38, 0.16))
		sp.add_child(UI.label(str(sc.get("sign_text", "")), 15, Color(1, 1, 1)))
		outer.add_child(sp)
	content = UI.vbox(10)
	outer.add_child(content)
	_show_node(true)

func _show_node(first: bool) -> void:
	super(first)
	intro.visible = first
	scroll.set_deferred("scroll_vertical", 0)

func _on_choice(c: Dictionary, btn: Button, node: Dictionary) -> void:
	if answered:
		return
	super(c, btn, node)
	PhoneUI.scroll_to(scroll, feedback_box)
