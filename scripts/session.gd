extends Node
## Autoload "Session": anonymous session code, activity log and feedback submission.
##
## Privacy design:
## - The only identifier is a random code made on this device. No names, logins or IP addresses are stored by the game.
## - Every record is kept in a local file (user://feedback_local.jsonl) and, when a server is available,
##   queued in user://outbox.json and posted to the feedback API. Unsent records are retried on next start.
## - In a browser, user:// is the browser's own storage for this site, so the code survives a page reload.

const SESSION_FILE := "user://session.json"
const OUTBOX_FILE := "user://outbox.json"
const LOCAL_FILE := "user://feedback_local.jsonl"
const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

var config: Dictionary = {}
var code := ""
var pre_done := false
var post_count := 0
var technique_id := ""  # set by main.gd; added to activity and feedback records
var outbox: Array = []
var _http: HTTPRequest
var _sending := false
var _endpoint := ""

func _ready() -> void:
	var f := FileAccess.open("res://data/feedback.json", FileAccess.READ)
	if f != null:
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			config = parsed
	if config.is_empty():
		push_error("Could not load res://data/feedback.json; feedback is disabled.")
	_load_session()
	_load_outbox()
	_endpoint = _resolve_endpoint()
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)
	if OS.has_feature("web"):
		_load_web_override()
	else:
		_flush()

## Web only: an optional feedback_config.json next to index.html, e.g. {"server_url": "https://..."}.
## Lets you point the game at a feedback server by editing one text file, without re-exporting.
func _load_web_override() -> void:
	var page = JavaScriptBridge.eval("new URL('feedback_config.json', window.location.href).href", true)
	if page == null or str(page) == "":
		_flush()
		return
	var cfg_http := HTTPRequest.new()
	cfg_http.timeout = 8.0
	add_child(cfg_http)
	cfg_http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray):
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var d = JSON.parse_string(body.get_string_from_utf8())
			if d is Dictionary and str(d.get("server_url", "")).strip_edges() != "":
				config["meta"]["server_url"] = str(d["server_url"]).strip_edges()
				_endpoint = _resolve_endpoint()
		cfg_http.queue_free()
		_flush())
	if cfg_http.request(str(page)) != OK:
		_flush()

# ------------------------------------------------------------------ identity

func _new_code() -> String:
	var bytes := Crypto.new().generate_random_bytes(8)
	var s := ""
	for i in range(8):
		s += CODE_CHARS[bytes[i] % CODE_CHARS.length()]
	return s.substr(0, 4) + "-" + s.substr(4, 4)

func _load_session() -> void:
	var f := FileAccess.open(SESSION_FILE, FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary and str(d.get("code", "")) != "":
			code = str(d["code"])
			pre_done = bool(d.get("pre_done", false))
			post_count = int(d.get("post_count", 0))
			return
	start_new_person()

func _save_session() -> void:
	var f := FileAccess.open(SESSION_FILE, FileAccess.WRITE)
	if f == null:
		push_error("Cannot write " + SESSION_FILE)
		return
	f.store_string(JSON.stringify({"code": code, "pre_done": pre_done, "post_count": post_count}))

## Use on a shared computer when a different person sits down.
func start_new_person() -> void:
	code = _new_code()
	pre_done = false
	post_count = 0
	_save_session()

func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "dev"))

func enabled() -> bool:
	return not config.is_empty()

# ------------------------------------------------------------------ recording

## kind is "pre", "post" or "activity". payload must hold no identifying data.
func record(kind: String, payload: Dictionary) -> void:
	if not enabled():
		return
	if kind != "pre" and technique_id != "" and not payload.has("technique"):
		payload["technique"] = technique_id
	var rec := {
		"record_id": Crypto.new().generate_random_bytes(12).hex_encode(),
		"kind": kind,
		"session_code": code,
		"game_version": game_version(),
		"platform": OS.get_name(),
		"client_time": Time.get_datetime_string_from_system(true),
		"payload": payload,
	}
	_append_local(rec)
	if kind == "pre":
		pre_done = true
		_save_session()
	elif kind == "post":
		post_count += 1
		_save_session()
	if _endpoint != "":
		outbox.append(rec)
		_save_outbox()
		_flush()

func _append_local(rec: Dictionary) -> void:
	var f: FileAccess
	if FileAccess.file_exists(LOCAL_FILE):
		f = FileAccess.open(LOCAL_FILE, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(LOCAL_FILE, FileAccess.WRITE)
	if f == null:
		push_error("Cannot write " + LOCAL_FILE)
		return
	f.store_line(JSON.stringify(rec))

func local_file_path() -> String:
	return ProjectSettings.globalize_path(LOCAL_FILE)

# ------------------------------------------------------------------ sending

func _resolve_endpoint() -> String:
	if not enabled():
		return ""
	var meta: Dictionary = config.get("meta", {})
	var path := str(meta.get("submit_path", "/pdt/api/submit"))
	var override := str(meta.get("server_url", "")).strip_edges()
	if override != "":
		return override.trim_suffix("/") + path
	if OS.has_feature("web"):
		var origin = JavaScriptBridge.eval("window.location.origin", true)
		if origin == null or str(origin) == "" or str(origin) == "null":
			return ""
		return str(origin) + path
	# Desktop build with no server_url: keep records in the local file only.
	return ""

func server_configured() -> bool:
	return _endpoint != ""

func pending_count() -> int:
	return outbox.size()

func _load_outbox() -> void:
	var f := FileAccess.open(OUTBOX_FILE, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Array:
		outbox = d

func _save_outbox() -> void:
	var f := FileAccess.open(OUTBOX_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(outbox))

func _flush() -> void:
	if _sending or outbox.is_empty() or _endpoint == "" or _http == null:
		return
	_sending = true
	var body := JSON.stringify(outbox[0])
	var err := _http.request(_endpoint, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, body)
	if err != OK:
		_sending = false

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_sending = false
	if result == HTTPRequest.RESULT_SUCCESS and (response_code == 200 or response_code == 201):
		outbox.pop_front()
		_save_outbox()
		_flush()
	elif result == HTTPRequest.RESULT_SUCCESS and response_code == 400:
		# The server rejected this record as invalid. Drop it so it cannot block the queue; it is still in the local file.
		push_warning("Feedback server rejected a record (400); kept locally only.")
		outbox.pop_front()
		_save_outbox()
		_flush()
	# Any other failure: keep the queue and retry on the next record or next start.
