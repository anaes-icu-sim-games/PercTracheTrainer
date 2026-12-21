extends SceneTree
## Renders the emergency drill list and one scenario, for checking changes.
##   Godot --path . --script res://tools/snapshot_drills.gd -- <out_dir> [scenario_id]

const Screen = preload("res://scripts/emergency_screen.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String, out: String, frames: int = 8) -> void:
	for i in range(frames):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var sid: String = args[1] if args.size() > 1 else "f3"
	root.size = Vector2i(1280, 720)
	var data = DataLoader.load_json("res://data/emergencies.json")
	var s = Screen.new()
	s.setup(data)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _shot("drills_list", out)
	for sc in data["scenarios"]:
		if sc["id"] == sid:
			s._start(sc)
	await _shot("drill_" + sid, out, 1000)
	quit()
