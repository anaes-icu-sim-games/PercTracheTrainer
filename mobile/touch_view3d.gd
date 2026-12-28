extends "res://scripts/view3d.gd"
## The game's 3D view with touch gestures and overlays sized for a phone.
## Marking the skin: the marker appears exactly where the finger touches and follows it.
## Any other view: one finger rotates. Two fingers always pinch to zoom and drag to move.

const UI = preload("res://scripts/ui.gd")

signal touch_began    # the first finger landed, before it marks anything
signal pinch_began    # a second finger landed: the first one was not meant as a mark

const MAX_PIXEL_SCALE := 2.0  # 3D is drawn at up to twice the layout size: sharp without overheating a phone
const VIEWS := [["Side", "side"], ["Front", "front"], ["Oblique", "oblique"], ["Below", "below"]]

var screen: TextureRect
var view_btn: Button
var view_index := 0
var scope_frame: PanelContainer
var scope_tex: TextureRect
var scope_big := false
var touches := {}
var pinch_used := false   # from a second finger landing until every finger has lifted
var redraw_frames := 20   # 3D is only drawn when something changed, to save battery

func _ready() -> void:
	super()
	custom_minimum_size = Vector2(0, 120)
	clip_contents = true
	resized.connect(_on_resized)
	_on_resized()

func _build_viewports() -> void:
	super()
	# The desktop view draws at layout size, which is blurry on a phone's dense screen.
	var cont := vp.get_parent()
	cont.remove_child(vp)
	remove_child(cont)
	cont.queue_free()
	add_child(vp)
	screen = TextureRect.new()
	screen.texture = vp.get_texture()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over_vp.size = Vector2i(660, 480)
	over_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _pixel_scale() -> float:
	return clampf(get_window().content_scale_factor, 1.0, MAX_PIXEL_SCALE)

func _on_resized() -> void:
	if vp == null or size.x < 2.0 or size.y < 2.0:
		return
	vp.size = Vector2i(size * _pixel_scale())
	# Keep the same width of neck in view when the view is taller than it is wide.
	cam.keep_aspect = Camera3D.KEEP_WIDTH if size.x < size.y else Camera3D.KEEP_HEIGHT
	_size_scope()
	redraw_frames = maxi(redraw_frames, 3)

func _build_overlay() -> void:
	# In the airway steps the view button swaps the laryngoscope picture for the cutaway from above.
	over_panel = PanelContainer.new()
	var osb := StyleBoxFlat.new()
	osb.bg_color = Color(0.05, 0.06, 0.08)
	over_panel.add_theme_stylebox_override("panel", osb)
	over_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over_panel.visible = false
	add_child(over_panel)
	over_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var otex := TextureRect.new()
	otex.texture = over_vp.get_texture()
	otex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	otex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	otex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over_panel.add_child(otex)

	view_btn = Button.new()
	view_btn.add_theme_font_size_override("font_size", 15)
	view_btn.custom_minimum_size = Vector2(0, 44)
	view_btn.focus_mode = Control.FOCUS_NONE
	UI.style_button(view_btn)
	view_btn.add_theme_stylebox_override("hover", view_btn.get_theme_stylebox("normal"))
	view_btn.position = Vector2(8, 8)
	view_btn.pressed.connect(_next_view)
	add_child(view_btn)

	scope_frame = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(4)
	scope_frame.add_theme_stylebox_override("panel", sb)
	scope_frame.gui_input.connect(_on_scope_input)
	add_child(scope_frame)
	scope_frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	scope_frame.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	scope_frame.offset_left = -8
	scope_frame.offset_right = -8
	scope_frame.offset_top = 8
	scope_frame.offset_bottom = 8
	scope_panel = VBoxContainer.new()
	scope_panel.add_theme_constant_override("separation", 0)
	scope_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_frame.add_child(scope_panel)
	scope_tex = TextureRect.new()
	scope_tex.texture = scope_vp.get_texture()
	scope_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scope_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	scope_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = SCOPE_MASK_SHADER
	scope_tex.material = sm
	scope_panel.add_child(scope_tex)
	scope_caption = Label.new()
	scope_caption.add_theme_font_size_override("font_size", 14)
	scope_caption.add_theme_color_override("font_color", Color(1, 1, 0.8))
	scope_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scope_panel.add_child(scope_caption)

	hint = Label.new()
	hint.visible = false
	add_child(hint)

func _size_scope() -> void:
	if scope_tex == null:
		return
	var d := minf(size.x * (0.27 if mode == "vl" else 0.36), size.y * 0.48)
	if scope_big:
		d = minf(size.x, size.y) - 24.0
	scope_caption.visible = not scope_big
	scope_tex.custom_minimum_size = Vector2(d, d)
	scope_frame.offset_left = -8
	scope_frame.offset_bottom = 8

func _on_scope_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		scope_big = not scope_big
		view_btn.visible = not scope_big
		_size_scope()
		scope_frame.accept_event()

func set_mode(which: String) -> void:
	super(which)
	view_index = 0
	scope_big = false
	if view_btn != null:
		view_btn.visible = which != "neck"
		view_btn.text = "View: Laryngoscope" if which == "vl" else "View: Side"
		_size_scope()

func _next_view() -> void:
	if mode == "vl":
		view_index = 1 - view_index
		view_btn.text = "View: Cutaway" if view_index == 1 else "View: Laryngoscope"
		over_panel.visible = view_index == 1
		redraw_frames = maxi(redraw_frames, 3)
		return
	view_index = (view_index + 1) % VIEWS.size()
	view_btn.text = "View: " + str(VIEWS[view_index][0])
	_preset(str(VIEWS[view_index][1]))

func _preset(which: String) -> void:
	super(which)
	if which == "front":
		if mode == "neck":
			dist = 270.0
			target = Vector3(0, -14, -20)
		else:
			dist = 300.0
		_update_camera()
	elif which == "side":
		# Leave the syringe room on the left, clear of the bronchoscope picture.
		dist = 220.0
		target.z -= 2.0
		target.y += 6.0
		_update_camera()

func _update_camera() -> void:
	super()
	redraw_frames = maxi(redraw_frames, 2)

func _rebuild() -> void:
	super()
	scope_frame.visible = scope_panel.visible
	over_panel.visible = mode == "vl" and view_index == 1
	# The needle angle is already written above the slider; on a small screen its label covers the rings.
	for c in dyn.get_children():
		if c is Label3D and " deg " in c.text:
			c.visible = false
	if scope_caption.text == "":
		scope_caption.text = "Scope (tap)"
	redraw_frames = maxi(redraw_frames, 2)

func _process(delta: float) -> void:
	super(delta)
	if not pulse_nodes.is_empty():
		redraw_frames = maxi(redraw_frames, 1)
	var update := SubViewport.UPDATE_ONCE if redraw_frames > 0 else SubViewport.UPDATE_DISABLED
	vp.render_target_update_mode = update
	scope_vp.render_target_update_mode = update if scope_frame.visible else SubViewport.UPDATE_DISABLED
	over_vp.render_target_update_mode = update if over_panel.visible else SubViewport.UPDATE_DISABLED
	redraw_frames = maxi(redraw_frames - 1, 0)

func _skin_hit(pos: Vector2):
	return super(pos * Vector2(vp.size) / size)

# ------------------------------------------------------------------ touch

func _mark_at(finger: Vector2) -> void:
	var hit = _skin_hit(finger.clamp(Vector2(4, 4), size - Vector2(4, 4)))
	if hit != null:
		clicked.emit(hit)

func _gui_input(event: InputEvent) -> void:
	# Godot also sends every first-finger touch as a mouse event; the touch itself is handled below.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		accept_event()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index] = event.position
			if touches.size() == 1:
				touch_began.emit()
			if touches.size() > 1:
				if not pinch_used:
					pinch_began.emit()
				pinch_used = true
			elif mode == "neck":
				_mark_at(event.position)
		else:
			touches.erase(event.index)
			if touches.is_empty():
				pinch_used = false
		accept_event()
	elif event is InputEventScreenDrag:
		if not touches.has(event.index):
			return
		var before := touches.duplicate()
		touches[event.index] = event.position
		if touches.size() >= 2:
			_two_finger(before)
		elif not pinch_used:
			if mode == "neck":
				_mark_at(event.position)
			else:
				var d: Vector2 = event.position - before[event.index]
				yaw -= d.x * 0.008
				pitch += d.y * 0.008
				_update_camera()
		accept_event()
	else:
		super(event)

func _two_finger(before: Dictionary) -> void:
	var k := touches.keys()
	var a0: Vector2 = before[k[0]]
	var b0: Vector2 = before[k[1]]
	var a1: Vector2 = touches[k[0]]
	var b1: Vector2 = touches[k[1]]
	dist *= clampf(a0.distance_to(b0) / maxf(a1.distance_to(b1), 1.0), 0.5, 2.0)
	dist = clampf(dist, 90.0, 600.0)
	var move := (a1 + b1 - a0 - b0) * 0.5
	var mm := 2.0 * dist * tan(deg_to_rad(cam.fov * 0.5)) / maxf(minf(size.x, size.y), 1.0)
	target += (-cam.global_transform.basis.x * move.x + cam.global_transform.basis.y * move.y) * mm
	_update_camera()

func _notification(what: int) -> void:
	# A finger lifted while the view was hidden or the app was in the background is never reported.
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		touches.clear()
		pinch_used = false
