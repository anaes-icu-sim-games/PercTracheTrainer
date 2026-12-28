extends Node
## Automatic check of the whole game, for use after any change. No window needed:
##   Godot --headless --path . res://tools/check_game.tscn
## It opens every menu button in the desktop and the mobile layout, plays both techniques from the
## first landmark to the debrief, and looks for text off the side of a mobile screen and for mouse
## or keyboard wording there. It ends with "CHECK PASSED" or a list of problems.

const App = preload("res://mobile/app_main.tscn")
const UPRIGHT := Vector2i(390, 664)
const SIDEWAYS := Vector2i(740, 340)
const DESKTOP := Vector2i(1280, 720)

# Menu buttons and the text that proves the right screen opened.
const MENU := {
	"Procedure simulator": "Procedure simulator: choose a patient",
	"Learn the technique": "Check indication and contraindications",
	"Sequence practice: what do you do next?": "What do you do next?",
	"Emergency drills": "During insertion",
	"Give feedback on what you tried today (anonymous)": "Which version of the trainer have you tried?",
	"Read the full disclaimer and references": "References",
}
const MOUSE_WORDS := ["Click", "click", "Keys:", "W / S", "A / D", "(C)", "press C", "blue box"]
# This device's own settings and saved answers, put back when the check ends.
const USER_FILES := ["session.json", "outbox.json", "feedback_local.jsonl", "technique.txt", "layout.txt"]

var app: Control
var layout := ""
var place := ""
var problems: Array[String] = []

func _ready() -> void:
	var saved := {}
	for f in USER_FILES:
		if FileAccess.file_exists("user://" + f):
			saved[f] = FileAccess.get_file_as_bytes("user://" + f)
	Session.pre_done = true
	app = App.instantiate()
	add_child(app)
	await _frames()
	for t in app.tech_data["techniques"]:
		app._select_technique(str(t["id"]))
		await _open_layout("desktop", DESKTOP)
		await _check_menu()
		await _play()
		await _open_layout("phone", UPRIGHT)
		await _check_menu()
		await _play()
		await _open_layout("phone", SIDEWAYS)
		await _play()
	for f in USER_FILES:
		if saved.has(f):
			FileAccess.open("user://" + f, FileAccess.WRITE).store_buffer(saved[f])
		elif FileAccess.file_exists("user://" + f):
			DirAccess.remove_absolute("user://" + f)
	for p in problems:
		print("PROBLEM: ", p)
	print("CHECK PASSED" if problems.is_empty() else "CHECK FAILED: %d problems" % problems.size())
	get_tree().quit(0 if problems.is_empty() else 1)

func _frames(n: int = 4) -> void:
	for i in range(n):
		await get_tree().process_frame

func _problem(text: String) -> void:
	var line := "%s, %s: %s" % [layout, place, text]
	if not problems.has(line):
		problems.append(line)

func _open_layout(which: String, window: Vector2i) -> void:
	layout = "%s %dx%d %s" % [which, window.x, window.y, app.technique["name"]]
	place = "menu"
	get_window().size = window
	app.choice = which
	app.show_menu()
	await _frames()

func _visible_text(part: String) -> bool:
	for c in app.current.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and part in str(c.get("text")):
			return true
	return false

func _press(part: String) -> void:
	for b in app.current.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and part in b.text:
			b.pressed.emit()
			await _frames()
			return
	_problem("no button \"%s\"" % part)

func _check_screen() -> void:
	if not app.phone:
		return
	var width := get_viewport().get_visible_rect().size.x
	for c in app.current.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree():
			continue
		var r: Rect2 = c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > width + 1.0:
			_problem("%s is off the side of the screen" % c.get_class())
		for w in MOUSE_WORDS:
			if w in str(c.get("text")):
				_problem("mouse or keyboard wording: %s" % c.get("text"))

func _check_menu() -> void:
	await _check_screen()
	if not _visible_text("Switch to the %s version" % ("desktop" if app.phone else "mobile")):
		_problem("the layout switch is missing or misnamed")
	for button_text in MENU:
		place = "menu"
		await _press(button_text)
		place = button_text
		if not _visible_text(MENU[button_text]):
			_problem("did not open")
		_check_screen()
		app.show_menu()
		await _frames()

## Plays every patient correctly, so any refusal or lost stage shows up as a problem.
func _play() -> void:
	for p in app.sim_data["patients"]:
		app._show_sim()
		await _frames()
		await _press(str(p["name"]))
		await _play_patient(app.current)

func _play_patient(s) -> void:
	for lm in s.data["landmarks"]:
		_at(s)
		s._on_neck_click(s._landmark_pos(lm))
		await _frames(1)
		if app.phone:
			await _press("Confirm")
	_at(s)
	await _press("Feel for pulsation")
	_at(s)
	if s.patient.has("pulsatile"):
		# A vessel over the track: the right decision is to stop here.
		await _press("Abandon the percutaneous")
		_check_result(s)
		return
	await _press("Go on and choose")
	s._on_neck_click(_ring_gap(s))
	_at(s)
	await _press("Confirm site")
	await _press("Infiltrate")
	await _press("Continue to the airway")
	_at(s)
	await _press("Suction the oropharynx")
	await _press("Suction the subglottic")
	await _press("Suction done")
	_at(s)
	await _press("DEFLATE")
	s.ett_slider.value = float(s.params["ett_tip_withdrawn"])
	_at(s)
	await _press("REINFLATE")
	await _press("ETT position agreed")
	_at(s)
	await _press("Transverse")
	await _press("Continue to the needle")
	while str(s.tr["state"]) != "lumen" and s.depth < float(s.params["needle_max"]):
		s.depth_slider.value += 0.5
	_at(s)
	s._on_aspirate()
	s._on_accept_needle()
	_at(s)
	s.wire_slider.value = float(s.params["guidewire"]["target_mm"])
	await _press("Wire in place")
	if s.stage == "guide":
		_at(s)
		await _press("Advance it until")
		_at(s)
		await _press("Gently")
	_dilate(s)
	_at(s)
	s.dil_slider.value = 0.0
	s._finish_dilate()
	_at(s)
	s._tube(1)
	if s.stage == "sleeve":
		_at(s)
		s._sleeve(1)
		if s.stage == "sleeve_lost":
			_at(s)
			s._sleeve_lost(1)
	_at(s)
	s._confirm(1)
	_at(s)
	for pair in s.check_boxes:
		pair[0].button_pressed = bool(pair[1]["do"])
	await _press("Sign out complete")
	_check_result(s)

func _check_result(s) -> void:
	_at(s)
	if s.stage != "debrief":
		_problem("stopped at stage \"%s\"" % s.stage)
	for e in s.events:
		if str(e["sev"]) == "bad" or str(e["sev"]) == "warn" and s.sleeve_lost == false:
			_problem("a correct run was marked down: " + str(e["text"]))
		if "because the needle is angled" in str(e["text"]):
			_problem("the needle went in straight, but the results say it was angled")

func _at(s) -> void:
	place = "%s, step %s" % [s.patient["name"], s.stage]
	_check_screen()

func _ring_gap(s) -> Vector2:
	## The middle of the gap between the 2nd and 3rd rings.
	return Vector2(0, s.model.gap_center(2))

func _dilate(s) -> void:
	## Advances a little at a time, keeping the handle where the tip follows the trachea.
	while not s.dil_reached and s.dil_slider.value < s.dil_slider.max_value:
		var next: float = s.dil_depth + 0.5
		for a in range(int(s.model.dil("handle_min")), int(s.model.dil("handle_max"))):
			var e: Dictionary = s.model.dilator_eval(float(a), next, s.entry_v)
			if not e["post_contact"] and not e["ant_wall"] and str(e["heading"]) != "cranial":
				s.dil_angle_slider.value = float(a)
				break
		s.dil_slider.value = next
