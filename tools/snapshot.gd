extends SceneTree
## Renders the 3D simulator view at a few stages and saves PNGs, for checking changes.
## Run (needs a window, not --headless):
##   Godot --path . --script res://tools/snapshot.gd -- <out_dir> [patient_id]

const SimScreen = preload("res://scripts/sim_screen.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _shot(s, name: String, out: String) -> void:
	for i in range(8):
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	if s.view3d.scope_panel.visible:
		s.view3d.scope_vp.get_texture().get_image().save_png(out.path_join(name + "_scope.png"))
	print("saved ", name)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	var pid: String = args[1] if args.size() > 1 else "isthmus"
	root.size = Vector2i(1280, 720)
	var data = DataLoader.load_json("res://data/sim.json")
	var host := Control.new()
	root.add_child(host)
	host.size = Vector2(1280, 720)
	var s = SimScreen.new()
	s.setup(data)
	host.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pat: Dictionary = data["patients"][0]
	for p in data["patients"]:
		if p["id"] == pid:
			pat = p
	s._begin(pat)
	await _shot(s, "1_neck", out)
	s.neck.revealed = {"thyroid_notch": true, "cricothyroid": true, "cricoid": true}
	s.neck.marks = [{"pos": Vector2(0, 11), "color": Color(0.2, 0.4, 1.0), "label": "site"}]
	s._go_site()
	await _shot(s, "2_site", out)
	s.site = Vector2(0, 9.5)
	s._go_skin()
	await _shot(s, "2s_skin", out)
	s._do_local()
	s._do_incision("transverse")
	await _shot(s, "2s_incision", out)
	s._go_prep()
	await _shot(s, "2a_vl_start", out)
	s._toggle_ett_cuff()
	s.ett_slider.value = 6.0
	await _shot(s, "2a2_vl_cuff_down", out)
	s._toggle_ett_cuff()
	await _shot(s, "2b_vl_ok", out)
	s.ett_slider.value = -18.0
	await _shot(s, "2c_vl_cuff_high", out)
	s.ett_slider.value = 6.0
	s.stage = "needle"
	s.site = Vector2(0, 9.5)
	s.ett_tip = 6.0
	s.angle = 15.0
	s.depth = 30.0
	s.tr = s.model.trace(s.site.y, s.site.x, s.angle, s.depth, s.ett_tip, false)
	s._show_view("sag")
	s._push()
	await _shot(s, "3_needle_side", out)
	s.view3d._preset("oblique")
	await _shot(s, "4_needle_oblique", out)
	s.lat = 20.0
	s.tr = s.model.trace(s.site.y, s.site.x, s.angle, s.depth, s.ett_tip, false, s.lat)
	print("lateral 20: ", s.tr["state"], " entry x ", s.tr["entry"].get("x", "-"), " ", s.tr["events"].keys())
	s._push()
	s.view3d._preset("below")
	await _shot(s, "4b_needle_lateral", out)
	s.lat = 0.0
	s.tr = s.model.trace(s.site.y, s.site.x, s.angle, s.depth, s.ett_tip, false, s.lat)
	s._push()
	s.cut_cb.button_pressed = false
	s._push()
	await _shot(s, "5_no_cutaway", out)
	s.cut_cb.button_pressed = true
	s.aspirated = true
	s._on_accept_needle()
	s.view3d._preset("side")
	await _shot(s, "6_wire_stage", out)
	s.wire_slider.value = 100.0
	await _shot(s, "7_wire_10cm", out)
	s._wire_done()
	var s_mark: float = s.model.dilator_s_for_fr(s._dil_target())
	s.dil_angle_slider.value = 10.0
	s.dil_slider.value = 40.0
	await _shot(s, "8_dilator_upright", out)
	s.dil_angle_slider.value = 60.0
	s.dil_slider.value = s_mark
	await _shot(s, "9_dilator_steered", out)
	s.view3d._preset("oblique")
	await _shot(s, "10_dilator_oblique", out)
	s.dil_slider.value = 0.0
	s.dil_cycles = 2
	s._finish_dilate()
	s._tube(1)
	s.view3d._preset("side")
	await _shot(s, "11_trach_side", out)
	s.view3d._preset("oblique")
	await _shot(s, "12_trach_oblique", out)
	s.cut_cb.button_pressed = false
	s._push()
	s.view3d._preset("front")
	await _shot(s, "13_trach_front", out)
	s._confirm(1)
	await _shot(s, "14_signout", out)
	for pair in s.check_boxes:
		pair[0].button_pressed = bool(pair[1]["do"])
	s._score_checklist(s._go_debrief)
	await _shot(s, "15_debrief", out)
	print("dilator eval steered: ", s.model.dilator_eval(60.0, s_mark, s.entry_v))
	for a in [30.0, 40.0, 50.0, 55.0, 60.0, 65.0, 70.0]:
		var e: Dictionary = s.model.dilator_eval(a, s_mark, s.entry_v)
		print("handle ", a, " post ", e["post_contact"], " ant ", e["ant_wall"], " heading ", e["heading"])
	quit()
