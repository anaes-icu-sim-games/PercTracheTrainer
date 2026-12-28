extends MarginContainer
## Spatial simulator: palpate landmarks, choose the skin site, set up the airway,
## angle and advance the needle, then wire, dilator and tube.
## No timer and no speed score. Errors are logged and reviewed in the debrief.

signal back_requested

const UI = preload("res://scripts/ui.gd")
const SimModel = preload("res://scripts/sim_model.gd")
const NeckView = preload("res://scripts/neck_view.gd")
const SagittalView = preload("res://scripts/sagittal_view.gd")
const View3D = preload("res://scripts/view3d.gd")

var data: Dictionary = {}
var params: Dictionary = {}
var model = null
var patient: Dictionary = {}

var stage := ""
var events: Array = []
var logged := {}

# Landmark stage
var lm_index := 0
var lm_misses := 0
# Site stage
var site := Vector2(0.0, 11.0)
var site_set := false
var us_used := false
# Prep stage
var ett_tip := 40.0
var ett_choice := ""
var ett_cuff_up := true          # ETT cuff inflated
var ett_moved_cuff_up := false   # the ETT was moved with the cuff still inflated
var ett_cuff_btn: Button
var ett_cuff_panel: PanelContainer
var ett_cuff_state: Label
var dissected := false
# Needle stage
var angle := 0.0
var depth := 0.0
var max_depth_attempt := 0.0
var attempts := 1
var aspirated := false
var tr: Dictionary = {}
var final_angle := 0.0
var entry_v := 0.0   # tracheal entry level of the accepted puncture
var pulse_checked := false
var clue_used := false
var suction := {}  # "oro" and "subglottic" once done
var task_panel: PanelContainer
var task_label: Label
var task_step: Label
var abandoned := false
var local_done := false
var incision := ""        # "", "transverse", "vertical", "stab", "deferred"
var entry_x := 0.0   # and its sideways position
var lat := 0.0       # sideways needle angle (deg, + = towards the patient's left, the right of the screen)
var lat_slider: HSlider
var lat_label: Label
var entry_label := ""
# Wire, dilator, tube
var wire_in := false
var dil_depth := 0.0
var dil_phase := 0
var dil_cycles := 0
var dil_reached := false
var instruments: Array = []

# UI nodes
var root: VBoxContainer
var holder: MarginContainer
var neck  # NeckView
var sag   # SagittalView
var view3d  # View3D
var use_3d := true
var current_view := "neck"
var side_title: Label
var instruction: Label
var controls: VBoxContainer
var status: Label
var log_box: VBoxContainer
var log_title: Label
var cut_cb: CheckButton
var angle_slider: HSlider
var depth_slider: HSlider
var angle_label: Label
var depth_label: Label
var dil_slider: HSlider
var dil_label: Label
var dil_info: Label

var tech: Dictionary = {}
var tsim: Dictionary = {}
var sleeve_lost := false

func setup(d: Dictionary, technique: Dictionary = {}) -> void:
	data = d
	tech = technique
	tsim = technique.get("sim", {})
	params = d["params"].duplicate(true)
	# Technique-specific dilator settings (techniques.json) override sim.json's dilator block.
	var dov: Dictionary = technique.get("dilator", {})
	for k in dov.keys():
		params["dilator"][k] = dov[k]
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		add_theme_constant_override(side, 20)
	_show_patient_select()

# ------------------------------------------------------------------ patient choice

func _reset_root() -> void:
	if root != null:
		remove_child(root)
		root.queue_free()
	root = UI.vbox(12)
	add_child(root)

func _show_patient_select() -> void:
	if data["patients"].size() == 1:
		_begin(data["patients"][0])
		return
	_reset_root()
	var top := UI.hbox()
	var back := UI.button("< Menu")
	back.pressed.connect(func(): back_requested.emit())
	top.add_child(back)
	top.add_child(UI.label("Procedure simulator: choose a patient", 24, UI.ACCENT, false))
	root.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var v := UI.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	var rnd := UI.wrapped_button("Random patient (you will not be told which)", 20)
	rnd.pressed.connect(func(): _begin(data["patients"][randi() % data["patients"].size()]))
	v.add_child(rnd)
	for p in data["patients"]:
		var b := UI.wrapped_button("%s\n%s" % [p["name"], p["description"]], 18)
		b.pressed.connect(_begin.bind(p))
		v.add_child(b)

func _begin(p: Dictionary) -> void:
	patient = p
	model = SimModel.new()
	model.setup(params, patient)
	sleeve_lost = false
	events = []
	logged = {}
	lm_index = 0
	lm_misses = 0
	site = Vector2(0.0, 11.0)
	site_set = false
	us_used = false
	ett_tip = float(params["ett_tip_start"])
	ett_choice = ""
	ett_cuff_up = true
	ett_moved_cuff_up = false
	dissected = false
	angle = 0.0
	lat = 0.0
	pulse_checked = false
	clue_used = false
	suction = {}
	abandoned = false
	local_done = false
	incision = ""
	entry_x = 0.0
	depth = 0.0
	max_depth_attempt = 0.0
	attempts = 1
	aspirated = false
	tr = {}
	wire_in = false
	dil_depth = 0.0
	dil_phase = 0
	dil_cycles = 0
	dil_reached = false
	instruments = []
	entry_label = ""
	_build_layout()
	_go_landmarks()

# ------------------------------------------------------------------ layout

func _build_layout() -> void:
	_reset_root()
	var top := UI.hbox()
	var single: bool = data["patients"].size() == 1
	var back := UI.button("< Menu" if single else "< Patients")
	if single:
		back.pressed.connect(func(): back_requested.emit())
	else:
		back.pressed.connect(_show_patient_select)
	top.add_child(back)
	side_title = UI.label("", 22, UI.ACCENT, false)
	top.add_child(side_title)
	var d3_cb := CheckButton.new()
	d3_cb.text = "3D view"
	d3_cb.button_pressed = use_3d
	d3_cb.toggled.connect(_on_3d)
	top.add_child(d3_cb)
	cut_cb = CheckButton.new()
	cut_cb.text = "Show cutaway"
	cut_cb.button_pressed = true
	cut_cb.toggled.connect(_on_cutaway)
	top.add_child(cut_cb)
	root.add_child(top)

	var body := UI.hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	holder = MarginContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	neck = NeckView.new()
	neck.set_state(model, patient)
	neck.clicked.connect(_on_neck_click)
	holder.add_child(neck)
	sag = SagittalView.new()
	sag.model = model
	sag.patient = patient
	holder.add_child(sag)
	view3d = View3D.new()
	view3d.setup(model, patient, data["landmarks"], neck, sag)
	view3d.clicked.connect(_on_neck_click)
	holder.add_child(view3d)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(400, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var side := UI.vbox(10)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(side)
	# TASK panel: the one thing the learner must do now, highlighted at the edge of the screen.
	task_panel = PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.22, 0.18, 0.06)
	tsb.border_color = UI.WARN
	tsb.set_border_width_all(3)
	tsb.set_corner_radius_all(8)
	tsb.content_margin_left = 16
	tsb.content_margin_right = 16
	tsb.content_margin_top = 10
	tsb.content_margin_bottom = 12
	task_panel.add_theme_stylebox_override("panel", tsb)
	var tv := UI.vbox(4)
	var th := UI.hbox(8)
	th.add_child(UI.label("YOUR TASK", 15, UI.WARN, false))
	task_step = UI.label("", 15, UI.MUTED, false)
	task_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	task_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	th.add_child(task_step)
	tv.add_child(th)
	task_label = UI.label("", 22, Color(1.0, 0.97, 0.85))
	tv.add_child(task_label)
	task_panel.add_child(tv)
	task_panel.visible = false
	side.add_child(task_panel)
	# The controls for the task sit straight under it, so the learner sees what to press
	# without scrolling; the longer explanation comes after them.
	controls = UI.vbox(8)
	side.add_child(controls)
	status = UI.label("", 16, UI.MUTED)
	side.add_child(status)
	var ip := UI.panel()
	var iv := UI.vbox(4)
	ip.add_child(iv)
	iv.add_child(UI.label("ABOUT THIS STEP", 14, UI.MUTED, false))
	instruction = UI.label("", 17, UI.MUTED)
	iv.add_child(instruction)
	side.add_child(ip)
	# The log is recorded throughout but only shown in the debrief, so the side panel during the
	# procedure shows just what to do next and anything that stops you going on (in the status line).
	log_title = UI.label("Log", 18, UI.ACCENT, false)
	log_title.visible = false
	side.add_child(log_title)
	log_box = UI.vbox(4)
	log_box.visible = false
	side.add_child(log_box)
	for e in events:
		_add_log_label(e["sev"], e["text"])

func _on_cutaway(on: bool) -> void:
	sag.cutaway = on
	_push()

func _on_3d(on: bool) -> void:
	use_3d = on
	_show_view(current_view)

func _show_view(which: String) -> void:
	current_view = which
	neck.visible = (which == "neck") and not use_3d
	sag.visible = (which == "sag" or which == "vl") and not use_3d
	view3d.visible = use_3d
	if view3d.mode != which:
		view3d.set_mode(which)

# One short, specific task per stage, shown in the highlighted TASK box. The longer text under it
# is background and how-to. Stages that set their own task pass it to _set_stage.
const STAGE_TASKS := {
	"3. Local anaesthetic": "Infiltrate local anaesthetic with adrenaline at the marked site.",
	"4c. Skin incision": "Make the skin incision now, or choose to incise after the needle and wire are in.",
	"4b. Airway: withdraw the ETT": "Deflate the cuff, withdraw the ETT until the cuff sits just below the cords, then reinflate it.",
	"5. Needle puncture": "Set the needle angle, then advance the needle into the trachea in the midline.",
	"5. Needle puncture: move the site": "Click the neck to move the needle site, then confirm.",
	"6. Guidewire": "Advance the guidewire about 10 cm into the airway, then remove the sheath.",
	"7a. Short dilator and guiding catheter": "Choose where the guiding catheter should stop.",
	"7b. Dilator handling": "Choose how you will advance the dilator.",
	"7. Skin incision before dilatation": "Make the skin incision along the wire.",
	"7c. Dilatation": "Dilate once to the target size, steering down the trachea, then withdraw.",
	"7. Dilatation": "Dilate once to the black mark, steering down the trachea, then withdraw.",
	"8. Insert the tube": "Choose how to insert the tracheostomy tube.",
	"8b. Remove the inserter": "Choose what to do with the inserter once it is out.",
	"8c. Sleeve missing": "Choose what to do about the missing sleeve.",
	"9. Confirm the tube": "Choose what to do now the tube is in.",
	"10. Sign out": "Tick every sign-out item you would do, then submit.",
}

func _set_stage(name_text: String, instr: String, task: String = "", step: String = "") -> void:
	if task == "":
		task = str(STAGE_TASKS.get(name_text, ""))
	side_title.text = name_text
	instruction.text = instr
	instruction.get_parent().visible = instr != ""
	_set_task(task, step)
	status.text = ""
	UI.clear_children(controls)

func _set_task(task: String, step: String = "") -> void:
	task_label.text = task
	task_step.text = step
	task_panel.visible = task != ""

func _set_status(t: String, col: Color = Color(0.65, 0.70, 0.75)) -> void:
	status.text = t
	status.add_theme_color_override("font_color", col)

func _add_button(text: String, cb: Callable) -> Button:
	## Every simulator action uses the same filled blue button.
	var b := UI.action_button(text, 17)
	b.pressed.connect(cb)
	controls.add_child(b)
	return b

func _control_box(title: String, value_label: Label, sl: HSlider, minus_text: String, plus_text: String, step: float, keys: String) -> void:
	## A movement control that looks like one: a heading, the current value,
	## a large slider, two step buttons and the matching keys.
	var p := UI.panel(Color(0.11, 0.19, 0.29))
	var sb := p.get_theme_stylebox("panel") as StyleBoxFlat
	sb.border_color = UI.ACTION_EDGE
	sb.set_border_width_all(2)
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	var v := UI.vbox(4)
	p.add_child(v)
	v.add_child(UI.label(title.to_upper(), 14, UI.ACTION_EDGE))
	value_label.add_theme_font_size_override("font_size", 16)
	v.add_child(value_label)
	UI.style_slider(sl)
	v.add_child(sl)
	var row := UI.hbox(8)
	var minus := UI.action_button(minus_text, 15)
	minus.custom_minimum_size = Vector2(0, 42)
	minus.pressed.connect(func(): _step_slider(sl, -step))
	row.add_child(minus)
	var plus := UI.action_button(plus_text, 15)
	plus.custom_minimum_size = Vector2(0, 42)
	plus.pressed.connect(func(): _step_slider(sl, step))
	row.add_child(plus)
	v.add_child(row)
	v.add_child(UI.label("Drag the slider or press a button. " + keys, 13, UI.MUTED))
	controls.add_child(p)

func _step_slider(sl: HSlider, step: float) -> void:
	if not sl.editable:
		_set_status("Withdraw the needle to the skin before changing its angle.", UI.WARN)
		return
	sl.value += step

func _sev_color(sev: String) -> Color:
	match sev:
		"good":
			return UI.GOOD
		"warn":
			return UI.WARN
		"bad":
			return UI.BAD
	return UI.MUTED

func _add_log_label(sev: String, text: String) -> void:
	log_box.add_child(UI.label(text, 14, _sev_color(sev)))

func _log(sev: String, text: String) -> void:
	events.append({"sev": sev, "text": text, "stage": stage})
	_add_log_label(sev, text)

func _log_once(key: String, sev: String, text: String) -> void:
	if logged.has(key):
		return
	logged[key] = true
	_log(sev, text)

# Push state to the cutaway view
func _push() -> void:
	sag.v_e = site.y
	sag.x_off = site.x
	sag.lat = lat
	sag.incision = incision
	sag.site_v = site.y
	sag.inst_x = entry_x if stage != "needle" else site.x
	sag.angle = angle
	sag.depth = depth
	sag.needle_visible = (stage == "needle")
	sag.ett_tip = ett_tip
	sag.ett_cuff = ett_cuff_up
	sag.dissected = dissected
	sag.us_used = us_used
	sag.cutaway = cut_cb.button_pressed
	sag.tr = tr
	sag.instruments = instruments
	sag.queue_redraw()

# ------------------------------------------------------------------ checklists (FICM/ICS 2020)

var check_boxes: Array = []

func _checklist(items: Array, done_text: String, on_done: Callable) -> void:
	## Tick-box list. Each item: {text, do (bool), miss (sev if a "do" item is not ticked),
	## pick (sev if a "do not" item is ticked), why}. Items are shown in the given order.
	check_boxes = []
	for it in items:
		var cb := CheckBox.new()
		cb.text = str(it["text"])
		cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.add_theme_font_size_override("font_size", 15)
		UI.style_tick_box(cb)
		controls.add_child(cb)
		check_boxes.append([cb, it])
	_add_button(done_text, func(): _score_checklist(on_done))

func _score_checklist(on_done: Callable) -> void:
	var missed := 0
	var wrong := 0
	for pair in check_boxes:
		var cb: CheckBox = pair[0]
		var it: Dictionary = pair[1]
		if bool(it["do"]) and not cb.button_pressed:
			missed += 1
			_log(str(it.get("miss", "warn")), "Missed: " + str(it["text"]) + ". " + str(it.get("why", "")))
		elif not bool(it["do"]) and cb.button_pressed:
			wrong += 1
			_log(str(it.get("pick", "warn")), "Should not: " + str(it["text"]) + ". " + str(it.get("why", "")))
	if missed == 0 and wrong == 0:
		_log("good", "Checklist complete with no errors.")
	on_done.call()

# ------------------------------------------------------------------ stage 1: landmarks

func _landmark_pos(lm: Dictionary) -> Vector2:
	if str(lm["id"]) == "sternal_notch":
		return Vector2(0.0, float(patient["sternal_y"]))
	return Vector2(float(lm["x"]), float(lm["y"]))

func _pulse_finding() -> String:
	if patient.has("pulsatile"):
		return str(patient["pulsatile"])
	return "No pulsatile vessel felt over the planned track or below it."

const LANDMARK_INTRO := "You are going to palpate the neck and identify where the key anatomical structures are. For each one, click on the neck where you would feel it. After each click the true position is shown."

func _landmark_task(lm: Dictionary) -> String:
	return "Mark the %s on the neck." % lm["name"]

func _landmark_step() -> String:
	return "Structure %d of %d" % [lm_index + 1, data["landmarks"].size()]

func _go_landmarks() -> void:
	stage = "landmarks"
	_show_view("neck")
	var lm: Dictionary = data["landmarks"][lm_index]
	_set_stage("1. Assess the anatomy", LANDMARK_INTRO, _landmark_task(lm), _landmark_step())
	_set_status("You need to be within %d mm." % int(patient["landmark_tol"]))

func _on_neck_click(mm: Vector2) -> void:
	if stage == "landmarks":
		_click_landmark(mm)
	elif stage == "site" or stage == "resite":
		site = mm
		site_set = true
		neck.marks = [{"pos": mm, "color": Color(0.2, 0.4, 1.0), "label": "site"}]
		neck.queue_redraw()
		_set_status("Site marked. Click again to move it, or confirm.")
		_refresh_site_buttons()

func _click_landmark(mm: Vector2) -> void:
	var lm: Dictionary = data["landmarks"][lm_index]
	var truth := _landmark_pos(lm)
	var dist := mm.distance_to(truth)
	var tol := float(patient["landmark_tol"])
	neck.revealed[str(lm["id"])] = true
	# The neck views already write the structure's name once it is revealed, so the mark on its
	# true position only needs a label where the view has none (the sternal notch).
	var name_lbl := {"label": str(lm["name"])} if str(lm["id"]) == "sternal_notch" else {}
	if dist <= tol:
		_log("good", "Found the %s (%d mm from the true position)." % [lm["name"], int(round(dist))])
		neck.marks = [_mark(truth, Color(0.1, 0.6, 0.2), name_lbl)]
		_set_status("Correct: %s found (%d mm away)." % [lm["name"], int(round(dist))], UI.GOOD)
	else:
		lm_misses += 1
		_log("warn", "Missed the %s by %d mm. It is marked in amber." % [lm["name"], int(round(dist))])
		neck.marks = [{"pos": mm, "color": Color(0.8, 0.2, 0.2), "label": "your click"}, _mark(truth, Color(0.9, 0.6, 0.1), name_lbl)]
		_set_status("Missed by %d mm. The true %s is marked in amber." % [int(round(dist)), lm["name"]], UI.WARN)
	neck.queue_redraw()
	lm_index += 1
	if lm_index >= data["landmarks"].size():
		_go_pulse()
	else:
		var nxt: Dictionary = data["landmarks"][lm_index]
		_set_task(_landmark_task(nxt), _landmark_step())

func _mark(pos: Vector2, col: Color, extra: Dictionary) -> Dictionary:
	var m := {"pos": pos, "color": col}
	m.merge(extra)
	return m

# ------------------------------------------------------------------ stage 1b: pulsation

func _go_pulse() -> void:
	stage = "pulse"
	_show_view("neck")
	var last_result := status.text
	var last_col := status.get_theme_color("font_color")
	_set_stage("1b. Feel for pulsation", "Before you choose a needle site, feel over the planned track and just above the sternal notch for a pulsatile vessel. A pulsatile vessel over the track (for example a high-riding innominate artery) is a reason not to do a percutaneous tracheostomy.", "Feel for pulsation over the planned track.", "")
	_add_button("Feel for pulsation", _feel_pulse)
	_set_status(last_result, last_col)

func _feel_pulse() -> void:
	pulse_checked = true
	# What is felt is reported plainly: saying what it means is the learner's next decision, and
	# finding a vessel is not an error.
	_log("good", "Palpated for pulsation: " + _pulse_finding())
	UI.clear_children(controls)
	instruction.text = "What you feel: " + _pulse_finding()
	instruction.add_theme_color_override("font_color", UI.TEXT)
	_set_status("")
	_set_task("Decide: is it safe to go on with a percutaneous tracheostomy?", "")
	_add_button("Go on and choose the needle site", _pulse_continue)
	_add_button("Abandon the percutaneous tracheostomy and refer for a surgical tracheostomy", _pulse_abandon)

func _pulse_continue() -> void:
	instruction.add_theme_color_override("font_color", UI.MUTED)
	_go_site()

func _pulse_abandon() -> void:
	if patient.has("pulsatile"):
		_abandon()
		return
	_log("warn", "You chose to abandon although no pulsatile vessel was felt. Nothing found so far is a contraindication.")
	_set_status("No pulsatile vessel was felt, so there is no reason here to abandon. Go on to choose the site.", UI.WARN)

# ------------------------------------------------------------------ stage 2: site

var confirm_site_btn: Button

func _go_site() -> void:
	stage = "site"
	_show_view("neck")
	_set_stage("2. Choose the needle site", "Use the structures you have just found. Click the neck to mark the site. Click again to move it, then confirm.", "Choose where to put the needle.", "")
	neck.marks = []
	neck.queue_redraw()
	_add_clue_box()
	confirm_site_btn = _add_button("Confirm site", _confirm_site)
	confirm_site_btn.disabled = true

func _add_clue_box() -> void:
	var box := UI.panel(Color(0.12, 0.20, 0.28))
	var v := UI.vbox(6)
	var b := UI.button("Show clue")
	var ans := UI.label("Between the 2nd and 3rd, or 3rd and 4th, tracheal rings, in the midline.", 18, Color(0.75, 0.9, 1.0))
	ans.visible = clue_used
	b.visible = not clue_used
	b.pressed.connect(func():
		clue_used = true
		_log("info", "Used the clue for the needle site.")
		b.visible = false
		ans.visible = true)
	v.add_child(UI.label("Clue", 15, UI.ACCENT, false))
	v.add_child(b)
	v.add_child(ans)
	box.add_child(v)
	controls.add_child(box)

func _abandon() -> void:
	abandoned = true
	_log("good", "Correct decision: a pulsatile vessel over the track (for example a high-riding innominate artery) is a contraindication to percutaneous tracheostomy. FICM: a surgical approach is usually more appropriate when bleeding is anticipated from an identified vessel. Refer for a surgical (open) tracheostomy.")
	_go_debrief()

func _refresh_site_buttons() -> void:
	if confirm_site_btn != null:
		confirm_site_btn.disabled = not site_set

func _confirm_site() -> void:
	if not site_set:
		return
	_rate_site()
	if patient.has("pulsatile"):
		_log("bad", "You went ahead despite a pulsatile vessel over the track. This is a contraindication to percutaneous tracheostomy.")
	_go_skin()

func _rate_site() -> void:
	var ml: String = str(model.midline_rating(site.x))
	match ml:
		"ok":
			_log("good", "Site is in the midline.")
		"slightly_off":
			_log("warn", "Site is %d mm off the midline." % int(round(absf(site.x))))
		"off":
			_log("bad", "Site is %d mm off the midline: lateral vessels and the thyroid lobe are at risk." % int(round(absf(site.x))))
	if site.y < 0.0:
		_log("bad", "Site is at or above the cricoid: far too high.")
	else:
		var near: Dictionary = model.nearest_interspace(site.y)
		var k := int(near["k"])
		var rating := str(model.rate_interspace(k))
		var off_by := float(near["dist"])
		var lvl := "Planned level (if the needle went straight in) is nearest the interspace between rings %d and %d" % [k, k + 1]
		if off_by > float(params["site_tol_mm"]):
			_log("warn", lvl + ", but your mark is %.1f mm from it, so a straight needle could hit cartilage." % off_by)
		elif rating == "ideal":
			_log("good", lvl + ". This is a recommended level (between the 2nd and 3rd, or 3rd and 4th, rings).")
		elif rating == "high":
			_log("warn", lvl + ". Higher than recommended: close to the cricoid, with a higher risk of subglottic stenosis. Aim between the 2nd and 3rd, or 3rd and 4th, rings.")
		elif rating == "low":
			_log("warn", lvl + ". Lower than recommended: a more distal site raises the risk of erosion into mediastinal vessels.")
		else:
			_log("bad", lvl + ". Too low.")

# ------------------------------------------------------------------ stage 3: local and incision

var local_btn: Button

func _go_skin() -> void:
	stage = "skin"
	_show_view("neck")
	neck.marks = [{"pos": site, "color": Color(0.2, 0.4, 1.0), "label": "site"}]
	neck.queue_redraw()
	_set_stage("3. Local anaesthetic", "Infiltrate the marked site with local anaesthetic containing adrenaline, from the skin down towards the anterior tracheal wall. Doing it now gives the adrenaline time to work. The skin incision comes after the ETT has been withdrawn.")
	if not local_done:
		local_btn = _add_button("Infiltrate local anaesthetic with adrenaline (for example 1% lidocaine with 1:200,000 adrenaline)", _do_local)
	_add_button("Continue to the airway", _leave_skin)
	_push()

# ------------------------------------------------------------------ stage 4c: skin incision (after the ETT is withdrawn)

func _go_incise() -> void:
	stage = "skin_incision"
	_show_view("neck")
	neck.marks = [{"pos": site, "color": Color(0.2, 0.4, 1.0), "label": "site"}]
	neck.queue_redraw()
	_set_stage("4c. Skin incision", "The ETT has been withdrawn, so you can now incise. You can make the skin incision now, before the needle, or after the needle and guidewire are in. Either is acceptable, but the skin must be incised before you dilate. Blunt dissection down to the anterior tracheal wall is optional.")
	_add_button("Transverse skin incision, 1.5 to 2 cm, centred on the mark", _do_incision.bind("transverse"))
	_add_button("Vertical skin incision, 1.5 to 2 cm, centred on the mark", _do_incision.bind("vertical"))
	_add_button("Stab incision, just big enough for the needle", _do_incision.bind("stab"))
	_add_button("Incise after the needle and wire are in", _do_incision.bind("deferred"))
	_add_button("Continue to the needle puncture", _leave_incise)
	_push()

func _leave_incise() -> void:
	if incision == "":
		incision = "deferred"
	_go_needle()

func _do_local() -> void:
	if local_done:
		return
	local_done = true
	if local_btn != null:
		local_btn.queue_free()
		local_btn = null
	if incision != "" and incision != "deferred":
		_log("warn", "Local anaesthetic was given after the incision. Infiltrate first so the adrenaline has time to work.")
	else:
		_log("good", "Local anaesthetic with adrenaline infiltrated: less skin-edge bleeding and less stress response.")
	_set_status("Local anaesthetic with adrenaline infiltrated.", UI.GOOD)
	_push()

func _do_incision(kind: String) -> void:
	if incision != "" and incision != "deferred" and kind != "deferred":
		_set_status("The incision is already made.", UI.MUTED)
		return
	incision = kind
	match kind:
		"transverse", "vertical":
			if not local_done:
				_log("warn", "You incised before infiltrating local anaesthetic with adrenaline.")
			_log("good", "%s skin incision, 1.5 to 2 cm, centred on the mark (sources differ on direction and length; follow local practice)." % kind.capitalize())
			_set_status("Incision made.", UI.GOOD)
		"stab":
			_log("warn", "A stab incision is too small for the dilator and tube: the skin will tear or grip the dilator. Extend it before dilatation.")
			_set_status("Stab incision made. It will need extending before dilatation.", UI.WARN)
		"deferred":
			_set_status("You will incise after the needle and wire are in, before dilatation.", UI.MUTED)
	_push()

func _leave_skin() -> void:
	if not local_done:
		_log("warn", "No local anaesthetic with adrenaline was infiltrated: more bleeding from the skin edges and a greater stress response.")
	_go_suction()

# ------------------------------------------------------------------ stage 4a: suction before the cuff is deflated

func _go_suction() -> void:
	stage = "suction"
	_show_view("vl")
	_set_stage("4a. Airway: suction", "You are the airway operator. Secretions pool in the mouth and above the ETT cuff. When the cuff is deflated to move the tube, they can run down into the lungs. Oropharyngeal suction and suction of the subglottic port are two separate actions.", "Suction before you deflate the ETT cuff.", "")
	_suction_buttons()

func _suction_buttons() -> void:
	UI.clear_children(controls)
	var items := [["oro", "Suction the oropharynx", "Oropharynx suctioned"], ["subglottic", "Suction the subglottic port of the ETT", "Subglottic port suctioned"]]
	for it in items:
		var key: String = it[0]
		if suction.has(key):
			controls.add_child(UI.label("✓ " + str(it[2]), 18, UI.GOOD))
		else:
			_add_button(str(it[1]), _do_suction.bind(key))
	_add_button("Suction done: deflate the cuff and withdraw the ETT", _leave_suction)

func _do_suction(key: String) -> void:
	suction[key] = true
	_log("good", "Suctioned the oropharynx." if key == "oro" else "Suctioned the subglottic port before deflating the cuff.")
	_set_status("Oropharynx suctioned." if key == "oro" else "Subglottic port suctioned.", UI.GOOD)
	_suction_buttons()

func _leave_suction() -> void:
	if not suction.has("oro"):
		_log("warn", "The oropharynx was not suctioned before the ETT cuff was deflated: secretions can be aspirated.")
	if not suction.has("subglottic"):
		_log("warn", "The subglottic port was not suctioned before the ETT cuff was deflated: secretions pooled above the cuff can be aspirated.")
	_go_prep()

# ------------------------------------------------------------------ stage 3: airway prep

var cont_btn: Button

var ett_slider: HSlider
var ett_label: Label
var ett_info: Label

func _ett_cm_at_teeth() -> float:
	return float(params["ett_teeth_cm_start"]) - (float(params["ett_tip_start"]) - ett_tip) / 10.0

func _ett_assess() -> Dictionary:
	## Where the ETT is relative to the cords and the planned puncture.
	##   extubated:  tip above the cords
	##   cuff_high:  cuff at or above the cords (leak, risk of losing the airway)
	##   too_deep:   tip still at or below the planned skin site level (needle may impale it)
	##   ok:         cuff just below the cords and tip above the puncture
	var cords := float(params["cords_v"])
	var cuff_top := ett_tip - float(params["ett_cuff_top_from_tip"])
	if ett_tip < cords + 2.0:
		return {"kind": "extubated", "text": "The ETT tip is above the cords: the tube is out of the trachea. Re-advance it now.", "col": UI.BAD}
	if cuff_top < cords - 2.0:
		return {"kind": "cuff_high", "text": "The cuff is above the cords: it will leak and the tube can slip out. Advance a little.", "col": UI.BAD}
	if ett_tip > site.y - 1.0:
		return {"kind": "too_deep", "text": "The tip is still at or below the level of your skin mark: the needle may hit the tube or cuff. Withdraw a little more.", "col": UI.WARN}
	return {"kind": "ok", "text": "The cuff is at or just below the cords and the tip is above the puncture level.", "col": UI.GOOD}

func _go_prep() -> void:
	stage = "prep"
	_show_view("vl")
	_set_stage("4b. Airway: withdraw the ETT", "You are the airway operator, looking through the video laryngoscope. Deflate the ETT cuff (the coloured box below, or press C). Then withdraw the endotracheal tube (ETT) so the needle will not hit it, keeping the cuff in the trachea with its upper edge just at or below the cords; watch the clear cuff relative to the white cords. When you are happy with the position, reinflate the cuff.\n\nUse the blue MOVE THE ETT box to advance or withdraw the tube. Keys: W / S move the ETT, C deflates or reinflates the cuff.")
	# Cuff control: large and colour-coded so it is not missed
	ett_cuff_panel = UI.panel(UI.GOOD)
	var cv := UI.vbox(8)
	ett_cuff_panel.add_child(cv)
	ett_cuff_state = UI.label("", 18, Color(1, 1, 1))
	cv.add_child(ett_cuff_state)
	ett_cuff_btn = Button.new()
	# Sized so that "ETT position agreed" is in view under it without scrolling.
	ett_cuff_btn.add_theme_font_size_override("font_size", 20)
	ett_cuff_btn.custom_minimum_size = Vector2(0, 44)
	ett_cuff_btn.pressed.connect(_toggle_ett_cuff)
	cv.add_child(ett_cuff_btn)
	controls.add_child(ett_cuff_panel)
	ett_label = UI.label("", 16)
	ett_slider = HSlider.new()
	ett_slider.min_value = float(params["ett_tip_min"])
	ett_slider.max_value = float(params["ett_tip_max"])
	ett_slider.step = 0.5
	ett_slider.value = ett_tip
	ett_slider.custom_minimum_size = Vector2(0, 28)
	ett_slider.value_changed.connect(_on_ett)
	_control_box("Move the ETT", ett_label, ett_slider, "Withdraw 0.5 cm", "Advance 0.5 cm", 5.0, "Keys: W advance, S withdraw.")
	ett_info = UI.label("", 16, UI.MUTED)
	controls.add_child(ett_info)
	cont_btn = _add_button("ETT position agreed: continue to the skin incision", _leave_prep)
	_refresh_ett()

func _toggle_ett_cuff() -> void:
	ett_cuff_up = not ett_cuff_up
	_set_status("Cuff deflated: expect a leak round the tube while you reposition it." if not ett_cuff_up else "Cuff reinflated: the airway is sealed.", UI.WARN if not ett_cuff_up else UI.GOOD)
	_refresh_ett()

func _on_ett(v: float) -> void:
	if absf(v - ett_tip) > 0.01 and ett_cuff_up and not ett_moved_cuff_up:
		ett_moved_cuff_up = true
		_log("warn", "You moved the ETT with the cuff inflated. Dragging an inflated cuff through the subglottis and cords can injure the mucosa and the cords. Deflate the cuff first.")
	ett_tip = v
	ett_choice = "moved"
	_refresh_ett()

func _refresh_cuff_panel() -> void:
	if ett_cuff_panel == null:
		return
	var sb := ett_cuff_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if ett_cuff_up:
		sb.bg_color = Color(0.10, 0.42, 0.20)
		ett_cuff_state.text = "ETT CUFF: INFLATED (airway sealed)"
		ett_cuff_btn.text = "DEFLATE THE CUFF  (C)"
	else:
		sb.bg_color = Color(0.62, 0.40, 0.05)
		ett_cuff_state.text = "ETT CUFF: DEFLATED (leaking round the tube)"
		ett_cuff_btn.text = "REINFLATE THE CUFF  (C)"

func _refresh_ett() -> void:
	_refresh_cuff_panel()
	var a := _ett_assess()
	if str(a["kind"]) == "extubated":
		_log_once("ett_out", "bad", "The ETT was pulled out above the cords during repositioning: the airway was lost.")
	ett_label.text = "ETT at %.1f cm at the teeth" % _ett_cm_at_teeth()
	var txt := str(a["text"])
	if not ett_cuff_up:
		txt += "\nCuff deflated: reinflate it when the position is right."
	ett_info.text = txt
	ett_info.add_theme_color_override("font_color", a["col"])
	_push()

func _leave_prep() -> void:
	if not ett_cuff_up:
		_set_status("Reinflate the ETT cuff to seal the airway before the puncture.", UI.BAD)
		_log_once("ett_cuff_down", "warn", "You tried to start the puncture with the ETT cuff deflated: the airway is not sealed.")
		return
	var a := _ett_assess()
	match str(a["kind"]):
		"extubated", "cuff_high":
			_set_status(str(a["text"]), UI.BAD)
			_log_once("ett_high", "bad", "You tried to start the puncture with the ETT cuff at or above the cords: the airway was not protected.")
			return
		"too_deep":
			_log("warn", "ETT left with its tip at or below the puncture level (%.1f cm at the teeth). The needle may impale it." % _ett_cm_at_teeth())
		_:
			_log("good", "ETT withdrawn under video laryngoscopy: cuff just below the cords, tip above the puncture (%.1f cm at the teeth), cuff reinflated." % _ett_cm_at_teeth())
	_go_incise()

# ------------------------------------------------------------------ stage 4: needle

func _go_needle() -> void:
	stage = "needle"
	_show_view("sag")
	_set_stage("5. Needle puncture", "Set the needle angles with the needle at the skin, then advance it. Head-to-feet angle: 0 deg is perpendicular to the skin; a positive angle means the needle tip points towards the feet (caudally). Side angle: keep it at 0 to stay in the midline. Aspirate for air and watch the needle enter the lumen on the bronchoscope.\n\nUse the three blue boxes below in order: 1 set the head-to-feet tilt, 2 keep the side angle at 0, 3 advance the needle. Angles can only be changed with the needle at the skin. Keys: A / D tilt, Q / E side angle, W / S advance and withdraw.")
	depth = 0.0
	max_depth_attempt = 0.0
	aspirated = false
	tr = model.trace(site.y, site.x, angle, 0.0, ett_tip, dissected, lat)

	angle_label = UI.label("", 16)
	angle_slider = HSlider.new()
	angle_slider.min_value = float(params["angle_min"])
	angle_slider.max_value = float(params["angle_max"])
	angle_slider.step = 1.0
	angle_slider.value = angle
	angle_slider.custom_minimum_size = Vector2(0, 28)
	angle_slider.value_changed.connect(_on_angle)
	_control_box("1. Tilt the needle (with the needle at the skin)", angle_label, angle_slider, "Tip towards the head", "Tip towards the feet", 5.0, "Keys: A / D.")

	lat_label = UI.label("", 16)
	lat_slider = HSlider.new()
	lat_slider.min_value = -float(params.get("lateral_max", 30))
	lat_slider.max_value = float(params.get("lateral_max", 30))
	lat_slider.step = 1.0
	lat_slider.value = lat
	lat_slider.custom_minimum_size = Vector2(0, 28)
	lat_slider.value_changed.connect(_on_lat)
	_control_box("2. Side angle: keep it at 0 (midline)", lat_label, lat_slider, "Tilt to patient's right", "Tilt to patient's left", 2.0, "Keys: Q / E.")

	depth_label = UI.label("", 16)
	depth_slider = HSlider.new()
	depth_slider.min_value = 0.0
	depth_slider.max_value = float(params["needle_max"])
	depth_slider.step = 0.5
	depth_slider.value = 0.0
	depth_slider.custom_minimum_size = Vector2(0, 28)
	depth_slider.value_changed.connect(_on_depth)
	_control_box("3. Advance the needle", depth_label, depth_slider, "Withdraw 2 mm", "Advance 2 mm", 2.0, "Keys: W advance, S withdraw.")

	_add_button("Aspirate", _on_aspirate)
	_add_button("Withdraw the needle to the skin", _on_withdraw)
	_add_button("Remove the needle and advance the sheath", _on_accept_needle)
	_add_button("Move the insertion site (withdraw the needle and re-mark the skin)", _go_resite)
	_update_needle(false)

func _on_angle(v: float) -> void:
	angle = v
	_update_needle(false)

func _on_lat(v: float) -> void:
	lat = v
	_update_needle(false)

func _on_depth(v: float) -> void:
	depth = v
	_update_needle(true)

func _update_needle(log_events: bool) -> void:
	tr = model.trace(site.y, site.x, angle, depth, ett_tip, dissected, lat)
	max_depth_attempt = maxf(max_depth_attempt, depth)
	angle_slider.editable = depth <= 1.0
	lat_slider.editable = depth <= 1.0
	var side := "caudad" if angle > 0.5 else ("cranial" if angle < -0.5 else "perpendicular")
	angle_label.text = "Head-to-feet angle: %d deg %s" % [int(round(absf(angle))), side]
	var lside := "towards the patient's left" if lat > 0.5 else ("towards the patient's right" if lat < -0.5 else "midline")
	lat_label.text = "Side angle: %d deg %s" % [int(round(absf(lat))), lside]
	depth_label.text = "Depth along the needle: %.1f mm" % depth
	if log_events:
		_log_needle_events()
	var st := str(tr["state"])
	if cut_cb.button_pressed:
		match st:
			"soft_tissue":
				_set_status("Tip: in the soft tissues.", UI.MUTED)
			"in_wall":
				_set_status("Tip: in the tracheal wall (the wall is tenting).", UI.WARN)
			"lumen":
				_set_status("Tip: inside the airway.", UI.GOOD)
			"lateral_wall":
				_set_status("Tip: against the side wall of the trachea. Reduce the side angle.", UI.WARN)
			"posterior_wall":
				_set_status("Tip: touching the posterior wall. Pull back.", UI.BAD)
			"beyond":
				_set_status("Tip: through the posterior wall. Pull back.", UI.BAD)
	else:
		_set_status("Cutaway hidden. Use the bronchoscope view and aspiration.", UI.MUTED)
	_push()

func _log_needle_events() -> void:
	var ev: Dictionary = tr["events"]
	if tr["crossed"]:
		var entry: Dictionary = tr["entry"]
		var key := "entry:" + str(entry["label"]) + ":" + str(attempts)
		if not logged.has(key):
			var sev := "info"
			var rating := str(entry["rating"])
			if rating == "ideal":
				sev = "good"
			elif rating == "acceptable":
				sev = "good"
			elif rating == "high" or rating == "low" or rating == "too_low" or rating == "ring" or rating == "too_high":
				sev = "warn"
			elif rating == "dangerous":
				sev = "bad"
			entry_label = str(entry["label"])
			var entry_text := "Needle entered the airway wall %s (attempt %d)." % [entry["label"], attempts]
			# A straight needle enters level with the skin mark, so there is no difference to explain.
			if absf(angle) > 0.5 or absf(lat) > 0.5:
				entry_text += " Skin site and tracheal entry differ because the needle is angled."
			_log_once(key, sev, entry_text)
			var ex := float(entry.get("x", 0.0))
			var ml := str(model.midline_rating(ex))
			if ml != "ok":
				_log_once("entry_x:" + str(attempts), "warn" if ml == "slightly_off" else "bad", "The needle entered the trachea %d mm to the %s of the midline. Off-midline entry risks the lateral wall, a malpositioned tube and the recurrent laryngeal nerve." % [int(round(absf(ex))), "patient's left" if ex > 0.0 else "patient's right"])
	for k in ev.keys():
		var text := str(ev[k])
		var sev2 := "bad"
		if str(k).begins_with("entry_"):
			continue
		if str(k) == "hazard_isthmus":
			text = "Needle passed through the thyroid isthmus: risk of significant bleeding."
		elif str(k) == "hazard_vein":
			text = "Needle passed through a superficial vein: bleeding risk."
		elif str(k) == "hazard_artery":
			text = "Needle passed into the innominate artery: catastrophic bleeding. This is why you palpate for pulsation and abandon PDT if a vessel lies over the track."
		_log_once(str(k) + ":" + str(attempts), sev2, text)

func _on_aspirate() -> void:
	var r: Dictionary = model.aspirate(tr)
	aspirated = bool(r["air"])
	_log_once("asp:%d:%d" % [attempts, int(depth * 2)], "info", "Aspirated at %.1f mm: %s" % [depth, r["text"]])
	_set_status(str(r["text"]), UI.GOOD if aspirated else UI.WARN)

func _on_withdraw() -> void:
	if depth > 5.0:
		attempts += 1
		_log("info", "Needle withdrawn. Starting attempt %d." % attempts)
	aspirated = false
	depth_slider.value = 0.0
	depth = 0.0
	_update_needle(false)

func _on_accept_needle() -> void:
	var st := str(tr["state"])
	if st == "lateral_wall":
		_set_status("The needle tip is against the side wall. Reduce the side angle and re-puncture before advancing the sheath.", UI.BAD)
		return
	if st != "lumen":
		_set_status("The needle tip is not in the airway. Reposition before advancing the sheath.", UI.BAD)
		return
	if tr["events"].has("ett_impaled"):
		_set_status("The bronchoscope shows the needle has gone through the ETT. Withdraw and re-puncture.", UI.BAD)
		return
	if not aspirated:
		_log("warn", "You advanced the sheath without aspirating air first.")
	final_angle = angle
	entry_v = float(tr["entry"]["v"])
	entry_x = float(tr["entry"].get("x", site.x))
	if angle < float(params["angle_ok_min"]):
		_log("bad", "Needle was angled towards the head (cranial). This directs the wire towards the larynx.")
	elif angle <= float(params["angle_ok_max"]):
		_log("good", "Needle angle (%d deg) is within the teaching window of perpendicular to %d deg caudad." % [int(round(angle)), int(params["angle_ok_max"])])
	else:
		_log("warn", "Needle angle (%d deg caudad) is more oblique than the teaching window. The entry point shifts further down the trachea and the wire may meet the posterior wall." % int(round(angle)))
	_log("good", "Needle in the airway. Needle removed and sheath advanced.")
	_go_wire()

# ------------------------------------------------------------------ moving the insertion site

var resite_from := Vector2.ZERO

func _go_resite() -> void:
	if depth > 5.0:
		attempts += 1
		_log("info", "Needle withdrawn to move the insertion site. Starting attempt %d." % attempts)
	depth = 0.0
	aspirated = false
	resite_from = site
	stage = "resite"
	_show_view("neck")
	_set_stage("5. Needle puncture: move the site", "The needle is out. Click the neck to move the mark, for example back to the midline. Then confirm to return to the needle.")
	neck.marks = [{"pos": site, "color": Color(0.2, 0.4, 1.0), "label": "site"}]
	neck.queue_redraw()
	confirm_site_btn = _add_button("Confirm the new site and return to the needle", _confirm_resite)
	_add_button("Keep the current site", _go_needle)
	_push()

func _confirm_resite() -> void:
	var moved := site.distance_to(resite_from)
	if moved < 0.5:
		_go_needle()
		return
	_log("info", "Insertion site moved by %d mm." % int(round(moved)))
	_rate_site()
	if moved > 5.0 and (incision == "transverse" or incision == "vertical"):
		_log("warn", "The skin incision was centred on the old mark. Extend it so it lies over the new site before dilatation.")
	_go_needle()

# ------------------------------------------------------------------ stage 5: guidewire

const WIRE_TILT := 40.0  # deg caudad the cannula is tilted to when the wire is passed

func _wire_angle() -> float:
	## For the wire the cannula hub is lowered towards the head so its tip points to the carina.
	## A cranial puncture stays cranial (that error is scored in _wire).
	if final_angle < -0.5:
		return final_angle
	return maxf(final_angle, WIRE_TILT)

func _wire_v_e(a: float) -> float:
	## Skin level for a line at angle a that pivots on the tracheal entry point.
	return entry_v - model.Da * tan(deg_to_rad(a))

func _sheath_inst() -> Dictionary:
	var a := _wire_angle()
	return {"angle": a, "v_e": _wire_v_e(a), "depth": (model.lumen_u0() + 3.0) / maxf(cos(deg_to_rad(a)), 0.2), "width": 2.0, "color": Color(0.75, 0.75, 0.8)}

var wire_len := 0.0          # mm of guidewire in the airway beyond the sheath tip
var wire_slider: HSlider
var wire_label: Label
var wire_info: Label

func _gw(key: String) -> float:
	return float(params["guidewire"][key])

func _wire_kind() -> String:
	if final_angle < -0.5:
		return "cranial"
	if final_angle > float(params["angle_steep"]):
		return "steep"
	return "ok"

func _wire_inst() -> Dictionary:
	var a := _wire_angle()
	var shown := wire_len
	if _wire_kind() == "steep":
		shown = minf(wire_len, _gw("steep_resist_mm"))  # it stops at the posterior wall
	return {"angle": a, "v_e": _wire_v_e(a), "depth": 0.0, "width": 0.9, "color": Color(0.95, 0.95, 0.6), "curve": true, "curve_len": shown}

func _go_wire() -> void:
	stage = "wire"
	_show_view("sag")
	wire_len = 0.0
	_set_stage("6. Guidewire", "The sheath is in the airway. Its hub has been lowered towards the head so the tip points down the trachea towards the carina.\n\nAdvance the J-tipped guidewire gently through the sheath (the blue boxes below, or W / S), watching it on the bronchoscope. Aim for about 10 cm of wire in the airway. Never force it. Then remove the sheath while holding the wire.")
	wire_label = UI.label("", 16)
	wire_slider = HSlider.new()
	wire_slider.min_value = 0.0
	wire_slider.max_value = _gw("slider_max")
	wire_slider.step = 1.0
	wire_slider.value = 0.0
	wire_slider.custom_minimum_size = Vector2(0, 28)
	wire_slider.value_changed.connect(_on_wire)
	_control_box("Advance the guidewire", wire_label, wire_slider, "Withdraw 5 mm", "Advance 5 mm", 5.0, "Keys: W advance, S withdraw.")
	wire_info = UI.label("", 16, UI.MUTED)
	controls.add_child(wire_info)
	_add_button("Wire in place: remove the sheath, keeping hold of the wire", _wire_done)
	_add_button("Remove the sheath and re-puncture", _wire_repuncture)
	_update_wire()

func _on_wire(v: float) -> void:
	wire_len = v
	_update_wire()

func _update_wire() -> void:
	var kind := _wire_kind()
	var txt := ""
	var col := UI.MUTED
	if kind == "cranial" and wire_len > 20.0:
		_log_once("wire_cranial", "bad", "The needle was angled towards the head, so the wire heads towards the larynx rather than the carina. Re-puncture with a caudad angle.")
		txt = "On the bronchoscope the wire is heading up towards the cords. This is not a safe track. Re-puncture."
		col = UI.BAD
	elif kind == "steep" and wire_len > _gw("steep_resist_mm"):
		if wire_len > _gw("force_mm"):
			_log_once("wire_forced", "bad", "The wire was forced against resistance at the posterior wall: risk of posterior wall injury and a false passage. Never force a guidewire.")
			txt = "You are forcing the wire into the posterior wall. Stop. Re-puncture at a less oblique angle."
			col = UI.BAD
		else:
			txt = "The wire meets resistance at the posterior wall: the puncture was too oblique. Do not force it."
			col = UI.WARN
	elif wire_len < 5.0:
		txt = "Advance the wire gently."
	elif wire_len < _gw("min_mm"):
		txt = "The J-tip is passing down the trachea. Keep advancing gently."
	elif wire_len < _gw("good_min"):
		txt = "Nearly there."
		col = UI.WARN
	elif wire_len <= _gw("good_max"):
		txt = "About 10 cm in the airway: the J-tip is heading towards the carina."
		col = UI.GOOD
	elif wire_len <= _gw("max_mm"):
		txt = "A little further than needed."
		col = UI.WARN
	else:
		txt = "Too far: the wire is deep in a main bronchus. Pull back to about 10 cm."
		col = UI.BAD
	wire_label.text = "Wire in the airway: %d mm (aim for about %d mm)" % [int(round(wire_len)), int(_gw("target_mm"))]
	wire_info.text = txt
	wire_info.add_theme_color_override("font_color", col)
	instruments = [_sheath_inst(), _wire_inst()]
	_push()

func _wire_done() -> void:
	var kind := _wire_kind()
	if kind == "cranial":
		_log_once("wire_cranial", "bad", "The needle was angled towards the head, so the wire heads towards the larynx rather than the carina. Re-puncture with a caudad angle.")
		_set_status("The wire is not in a safe track (heading to the larynx). Re-puncture.", UI.BAD)
		return
	if kind == "steep":
		_log_once("wire_steep", "warn", "At this very oblique angle the wire meets resistance and will not pass. Never force it. Re-puncture at a less oblique angle.")
		_set_status("The wire will not pass. Re-puncture at a less oblique angle.", UI.WARN)
		return
	if wire_len < _gw("min_mm"):
		_set_status("Not enough wire in the airway: it may pull out during dilatation. Aim for about 10 cm.", UI.WARN)
		return
	var mm := int(round(wire_len))
	if wire_len >= _gw("good_min") and wire_len <= _gw("good_max"):
		_log("good", "Guidewire passed gently with about %d mm in the airway (aim 10 cm), watched on the bronchoscope." % mm)
	elif wire_len <= _gw("max_mm"):
		_log("info", "Guidewire passed with %d mm in the airway; aim for about 10 cm." % mm)
	else:
		_log("warn", "Guidewire advanced %d mm into the airway: too far, deep into a main bronchus, with a risk of bronchial trauma. Aim for about 10 cm." % mm)
	wire_in = true
	instruments = [_wire_inst()]
	_log("info", "Sheath removed, wire held in place.")
	if _is_twist():
		_go_guide()
	else:
		_go_dilate()

func _wire_repuncture() -> void:
	_log("info", "Sheath removed. Re-puncturing.")
	attempts += 1
	instruments = []
	angle = final_angle
	_go_needle()

# ------------------------------------------------------------------ TRACOE twist: guiding catheter

func _is_twist() -> bool:
	return str(tech.get("id", "")) == "tracoe_twist"

func _go_guide() -> void:
	stage = "guide"
	_show_view("sag")
	instruments = [_wire_inst()]
	_set_stage("7a. Short dilator and guiding catheter", "The short 14 Fr dilator has been passed with slight rotations and removed, keeping the wire. Now place the guiding catheter. Where do you stop?")
	_add_button("Advance it until the safety stop is at skin level, and check the wire's proximal marking is at the end of the catheter", _guide.bind(1))
	_add_button("Push it in as far as it will go, past the safety stop", _guide.bind(2))
	_add_button("Skip the guiding catheter and put the experc dilator straight over the wire", _guide.bind(3))
	_push()

func _guide(choice: int) -> void:
	if choice == 1:
		_log("good", "Guiding catheter placed with the safety stop at skin level and the wire marking visible.")
		_go_dil_method()
	elif choice == 2:
		_log_once("guide_deep", "bad", "Pushing the guiding catheter past its safety stop takes its tip towards the posterior wall, and it must never project beyond the wire tip (TRACOE instructions).")
		_set_status("The catheter tip is now beyond the wire, near the posterior wall. Pull back so the safety stop sits at the skin.", UI.BAD)
	else:
		_log_once("guide_skip", "bad", "The experc dilator must run over the guiding catheter: its safety stop controls how deep the dilator goes (TRACOE instructions).")
		_set_status("Without the guiding catheter nothing limits the dilator's depth. Place the catheter first.", UI.BAD)

func _go_dil_method() -> void:
	stage = "dil_method"
	_set_stage("7b. Dilator handling", "The experc dilator is wetted up to its MAXIMUM INSERTION mark. How will you advance it?")
	_add_button("Gently and in a controlled way, working it forward and back, with no more than slight rotation", _dil_method.bind(1))
	_add_button("Screw it in with repeated full rotations so it goes in more easily", _dil_method.bind(2))
	_add_button("Push it firmly in one movement as far as it goes", _dil_method.bind(3))
	_push()

func _dil_method(choice: int) -> void:
	if choice == 1:
		_log("good", "Controlled forward and back movement, avoiding excessive rotation.")
		_go_dilate()
	elif choice == 2:
		_log_once("dil_rotate", "bad", "The TRACOE instructions warn against excessive rotation of the experc dilator: it can damage the trachea.")
		_set_status("Excessive rotation can damage the trachea. Choose again.", UI.BAD)
	else:
		_log_once("dil_push", "bad", "One forceful push risks going beyond the MAXIMUM INSERTION mark and injuring the posterior wall.")
		_set_status("A single forceful push risks the posterior wall. Choose again.", UI.BAD)

# ------------------------------------------------------------------ stage 6: dilator

var dil_angle := 30.0
var dil_angle_slider: HSlider
var dil_angle_label: Label
var max_stoma_fr := 0.0
const DILATOR_COLOR := Color(0.16, 0.50, 0.85)

func _dil_target() -> float:
	return float(model.dil("target_fr"))

func _go_incision_before_dilate() -> void:
	stage = "incise"
	_show_view("sag")
	var why := "The skin has not been incised yet." if incision == "deferred" else "The stab incision is too small for the dilator."
	_set_stage("7. Skin incision before dilatation", why + " The dilator cannot pass through intact skin, so incise along the wire now.")
	_add_button("Transverse skin incision, 1.5 to 2 cm, centred on the wire", _incise_then_dilate.bind("transverse"))
	_add_button("Vertical skin incision, 1.5 to 2 cm, centred on the wire", _incise_then_dilate.bind("vertical"))
	_add_button("Dilate without incising", _incise_then_dilate.bind("none"))
	_push()

func _incise_then_dilate(kind: String) -> void:
	if kind == "none":
		_log("bad", "Dilating through intact or stab-incised skin tears the skin edges and makes the dilator and tube hard to pass.")
	else:
		incision = kind
		_log("good", "%s skin incision made along the wire before dilatation." % kind.capitalize())
	_go_dilate(true)

func _go_dilate(incision_checked: bool = false) -> void:
	if not incision_checked and (incision == "deferred" or incision == "stab" or incision == ""):
		_go_incision_before_dilate()
		return
	stage = "dilate"
	_show_view("sag")
	dil_depth = 0.0
	dil_angle = clampf(final_angle + 15.0, model.dil("handle_min"), model.dil("handle_max"))
	dil_phase = 0
	dil_cycles = 0
	dil_reached = false
	max_stoma_fr = 0.0
	var tube_txt := str(params["dilator"]["tube"])
	if _is_twist():
		_set_stage(str(tsim.get("dilate_title", "7. Dilatation")), str(tsim.get("dilate_intro", "")))
	else:
		_set_stage("7. Dilatation", "The 14 Fr dilator has opened the track. The Blue Rhino dilator is loaded on its guiding catheter and the wire. Its black mark is the stoma size for a %s (%d Fr).\n\nAdvance it (the blue boxes below, or W / S) and steer the handle (A / D). The dilator is curved: as it goes in, lower the handle towards the head so the tip follows the trachea down towards the carina instead of pushing into the posterior wall. Dilate once to the mark, then withdraw. Do not over-dilate." % [tube_txt, int(_dil_target())])
	dil_label = UI.label("", 16)
	dil_slider = HSlider.new()
	dil_slider.min_value = 0.0
	dil_slider.max_value = model.dilator_length() - 25.0
	dil_slider.step = 0.5
	dil_slider.value = 0.0
	dil_slider.custom_minimum_size = Vector2(0, 28)
	dil_slider.value_changed.connect(_on_dil)
	_control_box("1. Advance the dilator", dil_label, dil_slider, "Withdraw 2 mm", "Advance 2 mm", 2.0, "Keys: W advance, S withdraw.")
	dil_angle_label = UI.label("", 16)
	dil_angle_slider = HSlider.new()
	dil_angle_slider.min_value = model.dil("handle_min")
	dil_angle_slider.max_value = model.dil("handle_max")
	dil_angle_slider.step = 1.0
	dil_angle_slider.value = dil_angle
	dil_angle_slider.custom_minimum_size = Vector2(0, 28)
	dil_angle_slider.value_changed.connect(_on_dil_angle)
	_control_box("2. Steer the handle", dil_angle_label, dil_angle_slider, "Handle towards the feet", "Handle towards the head", 4.0, "Keys: A feet, D head.")
	dil_info = UI.label("", 16, UI.MUTED)
	controls.add_child(dil_info)
	_add_button(str(tsim.get("remove_label", "Remove the dilator, leaving the wire and guiding catheter")), _finish_dilate)
	_update_dil()

func _unhandled_key_input(event: InputEvent) -> void:
	## Keyboard control of the dilator: W / S advance and withdraw, A / D raise and lower the handle.
	if not (event is InputEventKey) or not event.pressed:
		return
	if stage == "prep" and ett_slider != null:
		match event.keycode:
			KEY_W:
				ett_slider.value += 1.0
			KEY_S:
				ett_slider.value -= 1.0
			KEY_C:
				_toggle_ett_cuff()
			_:
				return
		get_viewport().set_input_as_handled()
		return
	if stage == "wire" and wire_slider != null:
		match event.keycode:
			KEY_W:
				wire_slider.value += 2.0
			KEY_S:
				wire_slider.value -= 2.0
			_:
				return
		get_viewport().set_input_as_handled()
		return
	if stage == "needle" and depth_slider != null:
		var k: int = event.keycode
		if k == KEY_W or k == KEY_S:
			depth_slider.value += 1.0 if k == KEY_W else -1.0
		elif k == KEY_A or k == KEY_D or k == KEY_Q or k == KEY_E:
			if depth > 1.0:
				_set_status("Withdraw the needle to the skin before changing its angle.", UI.WARN)
			elif k == KEY_A:
				angle_slider.value -= 1.0
			elif k == KEY_D:
				angle_slider.value += 1.0
			elif k == KEY_Q:
				lat_slider.value -= 1.0
			else:
				lat_slider.value += 1.0
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if stage != "dilate":
		return
	match event.keycode:
		KEY_W:
			dil_slider.value += 1.0
		KEY_S:
			dil_slider.value -= 1.0
		KEY_A:
			dil_angle_slider.value -= 2.0
		KEY_D:
			dil_angle_slider.value += 2.0
		_:
			return
	get_viewport().set_input_as_handled()

func _on_dil(v: float) -> void:
	dil_depth = v
	_update_dil()

func _on_dil_angle(v: float) -> void:
	dil_angle = v
	_update_dil()

func _update_dil() -> void:
	var target: float = _dil_target()
	var over: float = model.dil("over_fr")
	var s_mark: float = model.dilator_s_for_fr(target)
	var e: Dictionary = model.dilator_eval(dil_angle, dil_depth, entry_v)
	var fr: float = float(e["stoma_fr"]) if dil_depth > 1.0 else 0.0
	max_stoma_fr = maxf(max_stoma_fr, fr)
	if fr >= target - model.dil("under_fr"):
		dil_reached = true
		if dil_phase == 0:
			dil_phase = 1
	if dil_phase == 1 and dil_depth <= s_mark * 0.5:
		dil_cycles += 1
		dil_phase = 0
	var warn := ""
	var col := UI.MUTED
	if e["post_push"]:
		_log_once("dil_post", "bad", "The dilator tip was pushed into the posterior wall: risk of posterior wall injury and tracheo-oesophageal fistula. Lower the handle towards the head so the curve follows the trachea.")
		warn = "The tip is pushing into the posterior wall. Pull back and lower the handle."
		col = UI.BAD
	elif e["post_contact"]:
		_log_once("dil_post_touch", "warn", "The dilator touched the posterior wall. Angle the handle towards the head as you advance.")
		warn = "The tip is touching the posterior wall. Lower the handle towards the head."
		col = UI.WARN
	elif e["ant_wall"]:
		_log_once("dil_ant", "warn", "The dilator ran in the anterior wall or pretracheal tissue instead of the lumen: the handle was too low for that depth.")
		warn = "The tip is running in the anterior wall, not the lumen. Raise the handle a little."
		col = UI.WARN
	elif dil_depth > 10.0 and str(e["heading"]) == "cranial":
		_log_once("dil_cranial", "bad", "The dilator tip headed up towards the larynx.")
		warn = "The tip is heading towards the larynx."
		col = UI.BAD
	elif dil_depth > 5.0:
		warn = "The tip is in the lumen, heading down the trachea."
		col = UI.GOOD
	if max_stoma_fr > target + over:
		if _is_twist():
			_log_once("dil_over", "bad", str(tsim.get("over_text", "Over-dilated: %d Fr.")) % int(round(max_stoma_fr)))
		else:
			_log_once("dil_over", "bad", "Over-dilated: the stoma reached %d Fr for a %d Fr target. An oversized stoma bleeds more, leaks air round the tube and can fracture rings." % [int(round(max_stoma_fr)), int(target)])
	dil_label.text = "Advance: %.0f mm" % dil_depth
	var hd := "towards the head" if dil_angle > 0.5 else ("towards the feet" if dil_angle < -0.5 else "upright")
	dil_angle_label.text = "Handle: %d deg %s" % [int(round(absf(dil_angle))), hd]
	var info := "Stoma now: %d Fr (target %d Fr, the black mark). Largest so far: %d Fr" % [int(round(fr)), int(target), int(round(max_stoma_fr))]
	if _is_twist():
		info = "Stoma now: %d Fr (target: %s). Largest so far: %d Fr. Do not pass 41 Fr." % [int(round(fr)), str(tsim.get("target_text", "38 Fr")), int(round(max_stoma_fr))]
		if dil_reached:
			info += "\nBronchoscope: the 38 Fr mark has been seen in the lumen."
	if warn != "":
		info += "\n" + warn
	dil_info.text = info
	dil_info.add_theme_color_override("font_color", col)
	# The dilator rides on the guiding catheter and wire, so the wire is drawn through it
	instruments = [
		{"type": "dilator", "pts": model.dilator_points(dil_angle, dil_depth, entry_v), "mark_s": s_mark, "color": DILATOR_COLOR}
	]
	_push()

func _finish_dilate() -> void:
	var target: float = _dil_target()
	if not dil_reached:
		_set_status("The stoma is not yet dilated to the mark (%d Fr). It is %d Fr so far." % [int(target), int(round(max_stoma_fr))], UI.WARN)
		return
	if dil_depth > 5.0:
		_set_status("Withdraw the dilator out of the airway first, keeping hold of the wire.", UI.WARN)
		return
	if max_stoma_fr <= target + model.dil("over_fr"):
		_log("good", "Stoma dilated once to %d Fr for a %d Fr target." % [int(round(max_stoma_fr)), int(target)])
	else:
		_log("warn", "Dilatation finished, but the stoma was over-dilated (%d Fr)." % int(round(max_stoma_fr)))
	_go_tube()

# ------------------------------------------------------------------ stage 7: tube


func _trach_inst_from(angle_deg: float, d: float, inserting: bool) -> Dictionary:
	## Drawing data for the tube: centre line from the flange to the tube tip, plus the loading
	## dilator and wire while inserting. The cuff is deflated until the tube is seated.
	var tt: Dictionary = params["trach_tube"]
	var body: Array = model.trach_ins_points(angle_deg, d, entry_v)
	var ld: float = model.tt("loader_protrusion")
	var pts: Array = []
	for i in range(body.size() - 1, -1, -1):
		if float(body[i]["s"]) >= ld:
			pts.append(Vector2(float(body[i]["u"]), float(body[i]["v"])))
	var loader: Array = []
	var wire: Array = []
	if inserting:
		for b in body:
			if float(b["s"]) <= ld + 0.5:
				loader.append(b)
		wire = model.wire_through(body)
	return {"type": "trach", "pts": pts, "od": float(tt["od_mm"]), "cuff_d": float(tt["cuff_diameter"]),
		"cuff_len": float(tt["cuff_length"]), "cuff_inflated": not inserting, "loader": loader, "wire": wire}

func _trach_inst() -> Dictionary:
	return _trach_inst_from(0.0, float(model.trach_parts()["seat"]), false)

func _go_tube() -> void:
	stage = "tube"
	_show_view("sag")
	instruments = [{"angle": final_angle, "v_e": site.y, "depth": 0.0, "width": 0.9, "color": Color(0.95, 0.95, 0.6), "curve": true, "curve_len": wire_len}]
	if _is_twist():
		_set_stage("8. Insert the tube", str(tsim.get("tube_intro", "How do you insert the tube?")))
		_add_button("Push the tube on its inserter over the guiding catheter to the safety stop, then advance with a slight rotation until the flange reaches the skin, keeping the catheter and wire fixed", _tube.bind(1))
		_add_button("Twist the tube in with several full turns", _tube.bind(4))
		_add_button("Remove the wire and guiding catheter first, then insert the tube alone", _tube.bind(3))
	else:
		_set_stage("8. Insert the tube", "The loaded tracheostomy tube is on the guiding catheter and wire. How do you insert it?")
		_add_button("Advance the tube to the guiding catheter's ridge, insert it perpendicular to the trachea, then direct it caudad once it is in the lumen", _tube.bind(1))
		_add_button("Push it straight in perpendicular to the skin all the way to the flange", _tube.bind(2))
		_add_button("Remove the wire and guiding catheter first, then insert the tube alone", _tube.bind(3))
	_push()

func _tube(choice: int) -> void:
	if choice == 1:
		if _is_twist():
			_log("good", "Tube advanced on its inserter over the guiding catheter to the flange, with only slight rotation.")
			instruments = [_trach_inst()]
			_go_sleeve()
			_push()
			return
		_log("good", "Tube inserted over the guiding catheter and wire, perpendicular then caudad.")
		instruments = [_trach_inst()]
		_go_confirm()
	elif choice == 4:
		_log("bad", "Several full turns is excessive rotation. The TRACOE instructions says advance with only a slight rotational movement.")
		_set_status("Too much rotation. Try again.", UI.BAD)
	elif choice == 2:
		_log("bad", "Pushing the tube straight in perpendicular risks driving it into the posterior wall.")
		_set_status("The tube meets the posterior wall. Try again.", UI.BAD)
	else:
		_log("bad", "Removing the wire first means the tube has no guide and may form a false passage.")
		_set_status("Without the wire the tube has no guide. Try again.", UI.BAD)
	_push()

# ------------------------------------------------------------------ TRACOE twist: inserter and sleeve

func _go_sleeve() -> void:
	stage = "sleeve"
	sleeve_lost = randf() < float(params.get("sleeve_loss_chance", 0.2))
	_set_stage("8b. Remove the inserter", "Holding the flange, you withdraw the inserter together with the guiding catheter and wire. What do you do with the inserter?")
	_add_button("Check that the silicone sleeve is still on the inserter", _sleeve.bind(1))
	_add_button("Put it straight in the tray and move on", _sleeve.bind(2))

func _sleeve(choice: int) -> void:
	if choice == 2:
		_log("bad", "The TRACOE instructions says check that the silicone sleeve is still on the inserter. A sleeve left behind is an airway foreign body.")
		if sleeve_lost:
			_log("bad", "The sleeve had come off and was left in the trachea.")
		_go_confirm()
		return
	if not sleeve_lost:
		_log("good", "Silicone sleeve checked: it is still on the inserter.")
		_go_confirm()
		return
	_log("warn", "The silicone sleeve is NOT on the inserter. It is in the airway.")
	stage = "sleeve_lost"
	_set_stage("8c. Sleeve missing", "The silicone sleeve is not on the inserter. What do you do?")
	_add_button("Remove it from the airway straight away with the bronchoscope", _sleeve_lost.bind(1))
	_add_button("Carry on and ventilate. It will come out with suction later", _sleeve_lost.bind(2))
	_push()

func _sleeve_lost(choice: int) -> void:
	if choice == 1:
		_log("good", "Sleeve retrieved with the bronchoscope straight away, as the TRACOE instructions instructs.")
	else:
		_log("bad", "A retained sleeve can block the tube or a bronchus. The TRACOE instructions says remove it immediately with a bronchoscope.")
	_go_confirm()

func _go_confirm() -> void:
	stage = "confirm"
	_set_stage("9. Confirm the tube", "The tube is seated. What do you do now?")
	_add_button("Confirm the position with the endoscope through the new tube, then suction, then inflate the cuff, ventilate through it and confirm sustained capnography on the circuit attached to the new tube. Then remove the ETT", _confirm.bind(1))
	_add_button("Ventilate through the new tube and watch the capnograph on the ventilator circuit that is still attached to the ETT, then remove the ETT", _confirm.bind(3))
	if _is_twist():
		_add_button("Block the tracheostomy cuff and keep ventilating through the ETT while you check", _confirm.bind(4))
	_add_button("Remove the ETT straight away, then check the tube", _confirm.bind(2))
	_push()

func _confirm(choice: int) -> void:
	match choice:
		1:
			_log("good", "Agreed order followed: endoscopic confirmation, suction, then ventilation, with capnography on the new tube's circuit, before the ETT was removed (FICM).")
		4:
			_log("bad", "Never ventilate through the ETT once the tracheostomy cuff is blocked: the TRACOE instructions warns this risks emphysema.")
		3:
			_log("bad", "The capnograph was on the ETT circuit, not the circuit connected to the new tube: it can falsely reassure you while the new tube is misplaced (FICM).")
		_:
			_log("bad", "Removing the ETT before the tube was proven removes your rescue route.")
	_go_signout()

# ------------------------------------------------------------------ stage 10: sign out

func _go_signout() -> void:
	stage = "signout"
	_set_stage("10. Sign out", "Tick everything you would do before leaving, and nothing you would not (FICM/ICS 2020).")
	_checklist([
		{"text": "Return the patient to the nursing position, then check tube position and orientation with the endoscope, including the distance from the carina", "do": true, "miss": "bad", "why": "The insertion position differs from the nursing position (FICM)."},
		{"text": "If the tube is poorly positioned, change it now while the team and equipment are here (usually a larger or longer tube)", "do": true, "why": "FICM sign out."},
		{"text": "Secure the tube well, and record the purpose of any sutures and when to remove them", "do": true, "miss": "bad", "why": "Displacement is the commonest and most significant problem with a new percutaneous tube (FICM)."},
		{"text": "Complete the bedhead sign, including any difficulty managing the upper airway", "do": true, "miss": "bad", "why": "Responders to an emergency need it (FICM, NTSP)."},
		{"text": "Review the sedation, ventilation and thromboprophylaxis or anticoagulation plans, and simple analgesia", "do": true, "why": "FICM sign out."},
		{"text": "Document the procedure and give bedside staff clear care instructions, as after a theatre case", "do": true, "why": "FICM sign out."},
		{"text": "Order a routine chest X-ray for every new tracheostomy", "do": false, "why": "Not routinely required unless a complication is suspected (FICM)."},
		{"text": "Leave a poorly positioned tube and change it on the ward tomorrow", "do": false, "pick": "bad", "why": "Change it while the team is present; a percutaneous stoma takes about 7 days to mature (FICM)."},
	], "Sign out complete", _go_debrief)
	_push()

# ------------------------------------------------------------------ debrief

func _go_debrief() -> void:
	stage = "debrief"
	if abandoned:
		_show_view("neck")
		instruments = []
	else:
		_show_view("sag")
		instruments = [_trach_inst()]
	var good := 0
	var warn := 0
	var bad := 0
	for e in events:
		match str(e["sev"]):
			"good":
				good += 1
			"warn":
				warn += 1
			"bad":
				bad += 1
	_set_stage("Debrief", "Procedure complete. Review the log below.")
	log_title.visible = true
	log_box.visible = true
	var summary := "%d good, %d to review, %d serious" % [good, warn, bad]
	_set_status(summary, UI.GOOD if bad == 0 else UI.BAD)

	var hz := ""
	for h in model.hazards():
		hz += str(h["label"]) + ". "
	if hz == "":
		hz = "None in this patient."
	var near: Dictionary = model.nearest_interspace(site.y)
	var txt := "Hidden hazards: " + hz
	if abandoned:
		txt = "Percutaneous tracheostomy abandoned: pulsatile vessel over the track. Refer for surgical tracheostomy.\nHidden hazards: " + hz
	# Abandoning comes before the site is chosen, so there is no site or needle to report.
	if abandoned:
		txt += "\nLandmark misses: %d." % lm_misses
	else:
		txt += "\nSkin site was nearest the interspace between rings %d and %d." % [int(near["k"]), int(near["k"]) + 1]
		if entry_label != "":
			txt += "\nFinal tracheal entry: " + entry_label + "."
		txt += "\nNeedle attempts: %d. Landmark misses: %d." % [attempts, lm_misses]
	if _is_twist() and sleeve_lost:
		txt += "\nThe silicone sleeve came off the inserter in this run."
	var p := UI.panel()
	p.add_child(UI.label(txt, 16))
	controls.add_child(p)
	var errs: Array = []
	for e in events:
		if str(e["sev"]) == "bad" or str(e["sev"]) == "warn":
			errs.append({"sev": str(e["sev"]), "text": str(e["text"])})
	Session.record("activity", {
		"mode": "simulator",
		"technique": str(tech.get("id", "")),
		"patient": str(patient.get("id", patient.get("name", ""))),
		"abandoned": abandoned,
		"good": good, "review": warn, "serious": bad,
		"landmark_misses": lm_misses,
		"site_clue_used": clue_used,
		"suction": suction.keys(),
		"skin_interspace": null if abandoned else int(near["k"]),
		"entry": entry_label,
		"final_angle_deg": snappedf(final_angle, 0.1),
		"needle_attempts": 0 if abandoned else attempts,
		"incision": incision,
		"max_stoma_fr": snappedf(max_stoma_fr, 0.1),
		"sleeve_lost": sleeve_lost,
		"flags": errs,
	})
	if data["patients"].size() == 1:
		_add_button("Start again", _begin.bind(patient))
	else:
		_add_button("Another patient", _show_patient_select)
	_add_button("Menu", func(): back_requested.emit())
	_push()
