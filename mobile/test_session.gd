extends "res://scripts/session.gd"
## Test copy only: answers and activity stay on this device. No server is ever contacted, so trying
## this copy cannot add to the live game's feedback data.
## At release, point the Session autoload in project.godot back at res://scripts/session.gd.

func _resolve_endpoint() -> String:
	return ""

func _load_web_override() -> void:
	pass
