extends Control
## 3D view for the procedure simulator (mouse and keyboard).
## It mirrors the state sim_screen already pushes to the 2D views (neck_ref and sag_ref),
## so sim_model.gd stays the single source of truth for scoring.
##
## Units: 1 = 1 mm. Frame:
##   X = left/right as seen from the front
##   Y = -v (up = towards the head; 0 = lower border of the cricoid)
##   Z = -u (0 = skin surface, negative = deeper)
## The trachea comes from the 3D-print model (assets/trachea.obj, made by tools/convert_trachea.py).
## The straight tracheal tube (cricoid to just above the carina) is generated from sim.json so the
## rings you see are the rings that are scored; the larynx, carina and bronchi come from the print.

signal clicked(mm: Vector2)

const TRACHEA_MESH_PATH := "res://assets/trachea.obj"
const ANATOMY_SHADER := preload("res://shaders/anatomy.gdshader")
const SCOPE_MASK_SHADER := preload("res://shaders/scope_mask.gdshader")
const MUCOSA_ALBEDO := preload("res://assets/mucosa_albedo.png")
const MUCOSA_NORMAL := preload("res://assets/mucosa_normal.png")

# Render layers: seen by both cameras, main camera only, bronchoscope only
const L_BOTH := 1
const L_MAIN := 2
const L_SCOPE := 4
const L_VL := 8      # seen by the video laryngoscope view (the ETT, which the bronchoscope cannot see)

# Tracheal cross-section of the converted print (trachea-local frame, mm)
const TR_RX := 13.6
const TR_RZ := 11.97
const TR_ZC := -11.97
const TUBE_V0 := 0.0   # keep in step with tools/convert_trachea.py
const TUBE_V1 := 96.0
const CRICOID_V0 := -7.0   # upper edge of the cricoid arch seen in the lumen (sim.json landmark)

const SKIN := Color(0.80, 0.62, 0.52)
const SKIN_DARK := Color(0.76, 0.58, 0.48)
const CARTILAGE := Color(0.93, 0.90, 0.80)
const MEMBRANE := Color(0.80, 0.55, 0.50)
const MUCOSA := Color(0.78, 0.42, 0.40)

var model = null
var patient: Dictionary = {}
var landmarks: Array = []
var neck_ref = null
var sag_ref = null
var mode := "neck"

var vp: SubViewport
var cam: Camera3D
var scope_vp: SubViewport
var scope_cam: Camera3D
var vl_env: Environment
var vl_lamp: OmniLight3D
var scope_panel: Control
var over_vp: SubViewport
var over_cam: Camera3D
var over_panel: Control
var pulse_nodes: Array = []
var scope_caption: Label
var hint: Label

var world_root: Node3D
var dyn: Node3D
var dyn_static: Node3D
var skin_mat: StandardMaterial3D
var face_mat: StandardMaterial3D
var trachea_main_mats: Array = []
var see_through: Array = []   # nodes shown only when the skin is see-through
var right_side: Array = []    # nodes on the +X side, hidden in the sagittal cutaway

var yaw := 0.0
var pitch := 0.0
var dist := 330.0
var target := Vector3(0, -10, -20)
var drag_button := 0
var press_pos := Vector2.ZERO
var moved := false
var last_sig := ""

func setup(m, p: Dictionary, lms: Array, neck_view, sag_view) -> void:
	model = m
	patient = p
	landmarks = lms
	neck_ref = neck_view
	sag_ref = sag_view

func _ready() -> void:
	custom_minimum_size = Vector2(560, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	_build_viewports()
	_build_static_scene()
	_build_glottis()
	_build_overlay()
	set_mode(mode)

# ------------------------------------------------------------------ public

func set_mode(which: String) -> void:
	mode = which
	if cam == null:
		return
	if which == "neck":
		_preset("front")
	elif which == "vl":
		_preset("vl")
	else:
		_preset("side")
	_apply_camera_mode()
	last_sig = ""

func _apply_camera_mode() -> void:
	## The video laryngoscope view sees what the bronchoscope sees plus the ETT, lit by the blade's light.
	var vl := mode == "vl"
	cam.cull_mask = (L_BOTH | L_VL) if vl else (L_BOTH | L_MAIN)
	cam.environment = vl_env if vl else null
	cam.fov = 70.0 if vl else 35.0
	cam.near = 0.5 if vl else 1.0
	vl_lamp.visible = vl

# ------------------------------------------------------------------ build

func _build_viewports() -> void:
	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.12, 0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env

	var cont := SubViewportContainer.new()
	cont.stretch = true
	cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cont)
	cont.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp = SubViewport.new()
	vp.world_3d = world
	vp.msaa_3d = Viewport.MSAA_4X
	cont.add_child(vp)
	world_root = Node3D.new()
	vp.add_child(world_root)
	cam = Camera3D.new()
	cam.fov = 35.0
	cam.near = 1.0
	cam.far = 3000.0
	cam.cull_mask = L_BOTH | L_MAIN
	world_root.add_child(cam)

	scope_vp = SubViewport.new()
	scope_vp.world_3d = world
	scope_vp.size = Vector2i(420, 420)
	scope_vp.msaa_3d = Viewport.MSAA_4X
	scope_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(scope_vp)
	scope_cam = Camera3D.new()
	scope_cam.fov = 100.0
	scope_cam.near = 0.3
	scope_cam.far = 400.0
	scope_cam.cull_mask = L_BOTH | L_SCOPE
	# Inside the airway the only light is the scope's own lamp; far walls fade into darkness
	var senv := Environment.new()
	senv.background_mode = Environment.BG_COLOR
	senv.background_color = Color(0.02, 0.0, 0.0)
	senv.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	senv.ambient_light_color = Color(0.7, 0.35, 0.35)
	senv.ambient_light_energy = 0.12
	senv.fog_enabled = true
	senv.fog_light_color = Color(0.04, 0.01, 0.01)
	senv.fog_density = 0.007
	senv.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	senv.tonemap_exposure = 1.5
	scope_cam.environment = senv
	scope_vp.add_child(scope_cam)
	var lamp := OmniLight3D.new()
	lamp.omni_range = 260.0
	lamp.omni_attenuation = 1.2
	lamp.light_energy = 3.0
	lamp.light_specular = 1.0
	lamp.light_color = Color(1.0, 0.96, 0.9)
	lamp.light_cull_mask = L_BOTH | L_SCOPE
	lamp.position = Vector3(0, 0.8, 0)
	scope_cam.add_child(lamp)
	# Overhead cutaway inset used during ETT repositioning
	over_vp = SubViewport.new()
	over_vp.world_3d = world
	over_vp.size = Vector2i(440, 320)
	over_vp.msaa_3d = Viewport.MSAA_4X
	over_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(over_vp)
	over_cam = Camera3D.new()
	over_cam.fov = 35.0
	over_cam.near = 1.0
	over_cam.far = 3000.0
	over_cam.cull_mask = L_BOTH | L_MAIN
	over_vp.add_child(over_cam)
	vl_env = senv.duplicate()
	vl_env.fog_density = 0.004
	vl_env.ambient_light_energy = 0.15
	vl_lamp = OmniLight3D.new()
	vl_lamp.omni_range = 300.0
	vl_lamp.omni_attenuation = 1.0
	vl_lamp.light_energy = 2.2
	vl_lamp.light_specular = 1.0
	vl_lamp.light_color = Color(1.0, 0.97, 0.92)
	vl_lamp.light_cull_mask = L_BOTH | L_SCOPE | L_VL
	vl_lamp.visible = false
	cam.add_child(vl_lamp)

func _build_static_scene() -> void:
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.1
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_cull_mask = L_BOTH | L_MAIN
	world_root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.55
	fill.rotation_degrees = Vector3(-30, 35, 0)
	fill.light_cull_mask = L_BOTH | L_MAIN
	world_root.add_child(fill)
	var bounce := DirectionalLight3D.new()  # soft light from below, so the underside of the jaw is not black
	bounce.light_energy = 0.35
	bounce.rotation_degrees = Vector3(35, 0, 0)
	bounce.light_cull_mask = L_BOTH | L_MAIN
	world_root.add_child(bounce)

	dyn = Node3D.new()
	world_root.add_child(dyn)
	dyn_static = Node3D.new()
	world_root.add_child(dyn_static)

	var Da: float = model.Da

	# Trachea: two copies, one clipped for the main camera's cutaway, one whole for the bronchoscope
	var tr_root := Node3D.new()
	tr_root.position = Vector3(0, 0, -Da)
	world_root.add_child(tr_root)
	var mesh: Mesh = load(TRACHEA_MESH_PATH)
	var patch := _tube_mesh()
	for layer in [L_MAIN, L_SCOPE]:
		var m := ShaderMaterial.new()
		m.shader = ANATOMY_SHADER
		m.set_shader_parameter("outer_color", CARTILAGE)
		m.set_shader_parameter("inner_color", MUCOSA)
		m.set_shader_parameter("axis_z", TR_ZC)
		var pm := ShaderMaterial.new()
		pm.shader = ANATOMY_SHADER
		pm.set_shader_parameter("use_vertex_color", true)
		pm.set_shader_parameter("inner_color", MUCOSA)
		pm.set_shader_parameter("axis_z", TR_ZC)
		for mm in [m, pm]:
			mm.set_shader_parameter("use_mucosa", true)
			mm.set_shader_parameter("mucosa_albedo", MUCOSA_ALBEDO)
			mm.set_shader_parameter("mucosa_normal", MUCOSA_NORMAL)
		if layer == L_MAIN:
			trachea_main_mats = [m, pm]
		if mesh != null:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = m
			mi.layers = layer
			tr_root.add_child(mi)
		var pi := MeshInstance3D.new()
		pi.mesh = patch
		pi.material_override = pm
		pi.layers = layer | (L_VL if layer == L_SCOPE else 0)
		tr_root.add_child(pi)
	if mesh == null:
		push_error("Could not load " + TRACHEA_MESH_PATH)

	# Neck skin: sculpted surface with the landmarks you palpate (see _neck_disp)
	skin_mat = StandardMaterial3D.new()
	skin_mat.albedo_color = SKIN
	skin_mat.roughness = 0.55
	skin_mat.rim_enabled = true
	skin_mat.rim = 0.25
	skin_mat.rim_tint = 0.6
	var neck := MeshInstance3D.new()
	neck.mesh = _neck_mesh()
	neck.material_override = skin_mat
	neck.layers = L_MAIN
	world_root.add_child(neck)
	# Lower face above the jawline, fading out
	face_mat = skin_mat.duplicate()
	face_mat.vertex_color_use_as_albedo = true
	face_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var face := MeshInstance3D.new()
	face.mesh = _face_mesh()
	face.material_override = face_mat
	face.layers = L_MAIN
	world_root.add_child(face)
	for side in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		ear.mesh = _ear_mesh(side)
		ear.material_override = face_mat
		ear.layers = L_MAIN
		world_root.add_child(ear)
	# Thyroid lobes and great vessels (seen with ultrasound or in the cutaway)
	var lobe_mat := _mat(Color(0.75, 0.40, 0.48))
	var vein_mat := _mat(Color(0.25, 0.32, 0.85))
	for sgn in [-1.0, 1.0]:
		var lobe := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		lobe.mesh = sph
		lobe.material_override = lobe_mat
		lobe.layers = L_MAIN
		lobe.scale = Vector3(9.0, 18.0, 7.0)
		lobe.position = _p(sgn * 22.0, Da + 6.0, 14.0)
		world_root.add_child(lobe)
		var vein := _seg(world_root, _p(sgn * 34.0, Da + 8.0, -40.0), _p(sgn * 34.0, Da + 8.0, 90.0), 5.0, vein_mat, L_MAIN)
		see_through.append(lobe)
		see_through.append(vein)
		if sgn > 0.0:
			right_side.append(lobe)
			right_side.append(vein)

func _wet(tint: Color) -> StandardMaterial3D:
	## Wet mucosa for the larynx: the clinical mucosa texture, projected on all sides, glossy.
	var m := StandardMaterial3D.new()
	m.albedo_texture = MUCOSA_ALBEDO
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.06, 0.06, 0.06)
	m.roughness = 0.25
	m.clearcoat_enabled = true
	m.clearcoat = 0.7
	m.clearcoat_roughness = 0.1
	return m

func _ellipsoid3(parent: Node3D, centre: Vector3, axis: Vector3, half_len: float, rx: float, rz: float, mat: Material, layer: int) -> MeshInstance3D:
	## Ellipsoid with its long axis along `axis`, width rx across the neck (X) and thickness rz.
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	mi.material_override = mat
	mi.layers = layer
	var y := axis.normalized()
	var x := Vector3.RIGHT - y * y.dot(Vector3.RIGHT)
	if x.length() < 0.1:
		x = Vector3.FORWARD
	x = x.normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x * rx, y * half_len, z * rz), centre)
	parent.add_child(mi)
	return mi

func _build_glottis() -> void:
	## Larynx as seen on video laryngoscopy: true and false cords, arytenoids, aryepiglottic folds,
	## epiglottis and the posterior pharyngeal wall. Cord level from sim.json (cords_v).
	var lay := L_VL
	var cv: float = model.f("cords_v")
	var a0: float = model.lumen_u0()
	var a1: float = model.lumen_u1()
	var uc: float = a0 + model.lumen * 0.5
	var pink := _wet(Color(1.0, 1.0, 1.0))
	var pale := _wet(Color(1.25, 1.15, 1.1))
	var cord := StandardMaterial3D.new()
	cord.albedo_color = Color(1.0, 1.0, 0.98)
	cord.emission_enabled = true
	cord.emission = Color(0.85, 0.83, 0.8)
	cord.emission_energy_multiplier = 0.25
	cord.roughness = 0.18
	cord.clearcoat_enabled = true
	cord.clearcoat = 0.8
	for sgn in [-1.0, 1.0]:
		# True vocal fold: anterior commissure to the vocal process, held apart by the ETT
		var A := _p(sgn * 0.8, a0 + 1.5, cv)
		var P := _p(sgn * 7.0, a1 - 3.0, cv)
		_ellipsoid3(dyn_static, (A + P) * 0.5, P - A, A.distance_to(P) * 0.5, 1.1, 0.8, cord, lay)
		# False (ventricular) fold above and lateral
		var A2 := _p(sgn * 5.5, a0 + 2.0, cv - 4.0)
		var P2 := _p(sgn * 10.5, a1 - 3.5, cv - 4.0)
		_ellipsoid3(dyn_static, (A2 + P2) * 0.5, P2 - A2, A2.distance_to(P2) * 0.5, 2.0, 1.5, pink, lay)
		# Arytenoid and corniculate bump
		_ellipsoid3(dyn_static, _p(sgn * 6.0, a1 - 1.0, cv - 6.0), Vector3(0, 1, -0.2), 6.0, 3.6, 3.6, pale, lay)
		# Aryepiglottic fold from the epiglottis edge to the arytenoid
		var e := _p(sgn * 9.5, a0 - 1.0, cv - 25.0)
		var ar := _p(sgn * 7.0, a1 - 1.5, cv - 9.0)
		_ellipsoid3(dyn_static, (e + ar) * 0.5, ar - e, e.distance_to(ar) * 0.5, 1.2, 1.8, pink, lay)
	# Interarytenoid region and posterior pharyngeal wall
	_ellipsoid3(dyn_static, _p(0, a1 + 1.5, cv - 6.0), Vector3(1, 0, 0), 9.0, 4.0, 4.0, pink, lay)
	_build_vestibule(cv, a0, a1, lay)
	# Epiglottis: a thin curled leaf in front of the inlet, tip tilted back
	# (lifted forwards by the laryngoscope blade)
	_ellipsoid3(dyn_static, _p(0, a0 - 10.0, cv - 30.0), Vector3(0, 1, -0.25), 9.0, 8.5, 1.5, pale, lay)
	# Curled free edge of the epiglottis
	_ellipsoid3(dyn_static, _p(0, a0 - 7.5, cv - 38.0), Vector3(1, 0, 0), 8.0, 1.8, 1.8, pale, lay)

func _build_vestibule(cv: float, a0: float, a1: float, lay: int) -> void:
	## Mucosal funnel from the pharynx down to the glottis, and the floor (ventricles and cord bed)
	## round the glottic opening, so the laryngoscope sees continuous tissue, as in real life.
	var m := _wet(Color(1.0, 0.86, 0.86))
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n := 48
	# [v, half-width, anterior u, posterior u]
	var rings := [
		[cv - 0.3, 11.0, a0 - 0.5, a1 + 1.0],
		[cv - 5.0, 12.5, a0 - 1.5, a1 + 1.5],
		[cv - 12.0, 11.5, a0 - 3.0, a1 + 2.0],
		[cv - 24.0, 15.0, a0 - 7.0, a1 + 4.0],
		[cv - 40.0, 21.0, a0 - 13.0, a1 + 9.0],
		[cv - 60.0, 24.0, a0 - 16.0, a1 + 12.0],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings:
		var uc: float = (float(r[2]) + float(r[3])) * 0.5
		var ru: float = (float(r[3]) - float(r[2])) * 0.5
		for i in range(n + 1):
			var a := TAU * float(i) / n
			st.add_vertex(_p(float(r[1]) * cos(a), uc + ru * sin(a), float(r[0])))
	for k in range(rings.size() - 1):
		for i in range(n):
			var a := k * (n + 1) + i
			var b := a + 1
			var c := a + n + 1
			var d := c + 1
			for idx in [a, c, b, b, c, d]:
				st.add_index(idx)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.layers = lay
	dyn_static.add_child(mi)
	# Floor: annulus between the bottom of the funnel and the glottic opening (a V between the cords)
	var r0: Array = rings[0]
	var uc0: float = (float(r0[2]) + float(r0[3])) * 0.5
	var ru0: float = (float(r0[3]) - float(r0[2])) * 0.5
	var tri := [Vector2(0.0, a0 + 1.5), Vector2(-6.8, a1 - 2.0), Vector2(6.8, a1 - 2.0)]
	var centre: Vector2 = (tri[0] + tri[1] + tri[2]) / 3.0
	var fl := SurfaceTool.new()
	fl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n + 1):
		var a := TAU * float(i) / n
		var dir := Vector2(cos(a), sin(a))
		var hit: Vector2 = _ray_triangle(centre, dir, tri)
		fl.add_vertex(_p(hit.x, hit.y, cv))
		fl.add_vertex(_p(float(r0[1]) * cos(a), uc0 + ru0 * sin(a), cv - 0.3))
	for i in range(n):
		var a := i * 2
		for idx in [a, a + 1, a + 2, a + 2, a + 1, a + 3]:
			fl.add_index(idx)
	fl.generate_normals()
	var fm := MeshInstance3D.new()
	fm.mesh = fl.commit()
	fm.material_override = m
	fm.layers = lay
	dyn_static.add_child(fm)

func _ray_triangle(o: Vector2, d: Vector2, tri: Array) -> Vector2:
	## Where a ray from inside a triangle leaves it.
	var best := 1.0e9
	for k in range(3):
		var p: Vector2 = tri[k]
		var q: Vector2 = tri[(k + 1) % 3]
		var e := q - p
		var den := d.x * e.y - d.y * e.x
		if absf(den) < 1e-6:
			continue
		var t := ((p.x - o.x) * e.y - (p.y - o.y) * e.x) / den
		var u := ((p.x - o.x) * d.y - (p.y - o.y) * d.x) / den
		if t > 0.0 and u >= 0.0 and u <= 1.0:
			best = minf(best, t)
	return o + d * (best if best < 1.0e8 else 0.0)

func _build_overlay() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)
	bar.position = Vector2(8, 8)
	for pair in [["Front", "front"], ["Side", "side"], ["Oblique", "oblique"], ["Below", "below"]]:
		var b := Button.new()
		b.text = pair[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_preset.bind(pair[1]))
		bar.add_child(b)
	hint = Label.new()
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.65, 0.70, 0.75))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(10, -28)
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN

	over_panel = VBoxContainer.new()
	over_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(over_panel)
	over_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	over_panel.offset_left = 10
	over_panel.offset_top = -264
	over_panel.offset_right = 290
	over_panel.offset_bottom = -34
	var ot := Label.new()
	ot.text = "Cutaway from above: ETT in the trachea"
	ot.add_theme_font_size_override("font_size", 13)
	ot.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	over_panel.add_child(ot)
	var otex := TextureRect.new()
	otex.texture = over_vp.get_texture()
	otex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	otex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	otex.custom_minimum_size = Vector2(280, 204)
	otex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over_panel.add_child(otex)
	scope_panel = VBoxContainer.new()
	scope_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scope_panel)
	scope_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	scope_panel.offset_left = -232
	scope_panel.offset_top = -284
	scope_panel.offset_right = -10
	scope_panel.offset_bottom = -10
	var title := Label.new()
	title.text = "Bronchoscope view"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	scope_panel.add_child(title)
	var tex := TextureRect.new()
	tex.texture = scope_vp.get_texture()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.custom_minimum_size = Vector2(220, 220)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = SCOPE_MASK_SHADER
	tex.material = sm
	scope_panel.add_child(tex)
	scope_caption = Label.new()
	scope_caption.add_theme_font_size_override("font_size", 13)
	scope_caption.add_theme_color_override("font_color", Color(1, 1, 0.8))
	scope_panel.add_child(scope_caption)

# ------------------------------------------------------------------ geometry helpers

func _p(x: float, u: float, v: float) -> Vector3:
	return Vector3(x, -v, -u)

func _mat(c: Color, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	if c.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func _seg(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material, layer: int) -> MeshInstance3D:
	## Cylinder from a to b.
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	var length := a.distance_to(b)
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = maxf(length, 0.01)
	cm.radial_segments = 16
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.layers = layer
	var y := (b - a) / maxf(length, 0.0001)
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	parent.add_child(mi)
	return mi

func _ball(parent: Node3D, pos: Vector3, r: float, mat: Material, layer: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = mat
	mi.layers = layer
	mi.position = pos
	parent.add_child(mi)
	return mi

func _label(parent: Node3D, text: String, pos: Vector3, col: Color, font: int = 28) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.modulate = col
	l.font_size = font
	l.outline_size = 10
	# Dark text gets a light outline and light text a dark one, so labels stay readable on skin.
	l.outline_modulate = Color(1, 1, 1, 0.85) if col.get_luminance() < 0.5 else Color(0, 0, 0, 0.85)
	l.pixel_size = 0.25
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.layers = L_MAIN
	parent.add_child(l)
	return l

func _tube_profile() -> Array:
	## Outer cross-section of the trachea (X, Z), counter-clockwise: anterior dome, lateral walls,
	## flat membranous posterior wall with rounded corners. Matches the converted print.
	## Returns [points, outward normals, cartilage flags].
	var pz: float = -(model.wall + model.lumen + model.post)
	var rc := 3.0
	var raw: Array = []
	for i in range(25):
		var t := PI * float(i) / 24.0
		raw.append(Vector2(TR_RX * cos(t), TR_ZC + TR_RZ * sin(t)))
	for i in range(1, 4):
		raw.append(Vector2(-TR_RX, lerpf(TR_ZC, pz + rc, float(i) / 3.0)))
	for i in range(1, 5):
		var a := PI + 0.5 * PI * float(i) / 4.0
		raw.append(Vector2(-TR_RX + rc + rc * cos(a), pz + rc + rc * sin(a)))
	for i in range(1, 6):
		raw.append(Vector2(lerpf(-TR_RX + rc, TR_RX - rc, float(i) / 6.0), pz))
	for i in range(0, 5):
		var a := 1.5 * PI + 0.5 * PI * float(i) / 4.0
		raw.append(Vector2(TR_RX - rc + rc * cos(a), pz + rc + rc * sin(a)))
	for i in range(1, 3):
		raw.append(Vector2(TR_RX, lerpf(pz + rc, TR_ZC, float(i) / 3.0)))
	var n := raw.size()
	var nrm: Array = []
	var cart: Array = []
	for i in range(n):
		var tng: Vector2 = (raw[(i + 1) % n] - raw[(i - 1 + n) % n]).normalized()
		nrm.append(Vector2(tng.y, -tng.x))
		cart.append(raw[i].y > pz + rc * 0.5)  # C-shaped rings: no cartilage in the posterior wall
	return [raw, nrm, cart]

func _in_ring(v: float) -> bool:
	## Same ring positions as sim_model.ring_start/ring_end, continued at the same pitch to the carina.
	if v < model.f("ring0"):
		return false
	return fposmod(v - model.f("ring0"), model.f("pitch")) < model.f("ring_thick")

func _tube_mesh() -> ArrayMesh:
	## The whole straight trachea, generated from sim.json so every ring is where scoring puts it.
	## Rings stand 0.6 mm proud outside and 0.4 mm into the lumen, so they show on the bronchoscope too.
	var prof := _tube_profile()
	var pts2: Array = prof[0]
	var nrm2: Array = prof[1]
	var cart: Array = prof[2]
	var n := pts2.size()
	var wall: float = model.wall
	# Bands along the trachea: [v0, v1, is_ring]
	var edges: Array = [TUBE_V0 - 0.3]
	var k := 1
	while true:
		var rs: float = model.f("ring0") + model.f("pitch") * float(k - 1)
		if rs >= TUBE_V1:
			break
		edges.append(rs)
		edges.append(minf(rs + model.f("ring_thick"), TUBE_V1))
		k += 1
	edges.append(TUBE_V1 + 0.3)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bi in range(edges.size() - 1):
		var v0: float = edges[bi]
		var v1: float = edges[bi + 1]
		if v1 - v0 < 0.01:
			continue
		var ring := _in_ring((v0 + v1) * 0.5)
		for inner in [false]:  # outer surface only; the lumen side is built smooth below
			for i in range(n):
				var j := (i + 1) % n
				var pa := _tube_pt(pts2[i], nrm2[i], cart[i], ring, inner, wall)
				var pb := _tube_pt(pts2[j], nrm2[j], cart[j], ring, inner, wall)
				var na: Vector3 = Vector3(nrm2[i].x, 0, nrm2[i].y) * (-1.0 if inner else 1.0)
				var nb: Vector3 = Vector3(nrm2[j].x, 0, nrm2[j].y) * (-1.0 if inner else 1.0)
				var ca: Color = CARTILAGE if (ring and cart[i]) else MEMBRANE
				var cb: Color = CARTILAGE if (ring and cart[j]) else MEMBRANE
				var q := [Vector3(pa.x, -v0, pa.y), Vector3(pb.x, -v0, pb.y), Vector3(pb.x, -v1, pb.y), Vector3(pa.x, -v1, pa.y)]
				var qn := [na, nb, nb, na]
				var qc := [ca, cb, cb, ca]
				_tri_c(st, q, qn, qc, [0, 1, 2])
				_tri_c(st, q, qn, qc, [0, 2, 3])
				# Step face where a ring starts or ends
				if ring and (cart[i] or cart[j]):
					for vb in [v0, v1]:
						if vb <= TUBE_V0 or vb >= TUBE_V1:
							continue
						var fa := _tube_pt(pts2[i], nrm2[i], cart[i], false, inner, wall)
						var fb := _tube_pt(pts2[j], nrm2[j], cart[j], false, inner, wall)
						var sq := [Vector3(pa.x, -vb, pa.y), Vector3(pb.x, -vb, pb.y), Vector3(fb.x, -vb, fb.y), Vector3(fa.x, -vb, fa.y)]
						var sn := Vector3(0, 1, 0) if vb == v0 else Vector3(0, -1, 0)
						# Inner step faces point along the trachea, so the shader cannot tell they face the lumen
						var lc := Color(0.86, 0.58, 0.54)
						var sc := [lc, lc, lc, lc] if inner else [ca, cb, cb, ca]
						_tri_c(st, sq, [sn, sn, sn, sn], sc, [0, 1, 2])
						_tri_c(st, sq, [sn, sn, sn, sn], sc, [0, 2, 3])
	# Lumen side: a smooth undulation over each ring (no hard steps), as rings look on bronchoscopy
	var dv := 0.5
	# The lumen surface starts just below the cords, so the subglottis and cricoid level are continuous
	# with the trachea when seen from above (the outer wall there comes from the print)
	var lumen_v0: float = model.f("cords_v") + 0.5
	var nv := int(ceil((TUBE_V1 - lumen_v0 + 0.3) / dv))
	for r in range(nv):
		var va := lumen_v0 + dv * float(r)
		var vz := [va, va + dv]
		for i in range(n):
			var j := (i + 1) % n
			var q: Array = []
			var qn: Array = []
			var qc: Array = []
			for corner in [[i, 0], [j, 0], [j, 1], [i, 1]]:
				var pi: int = corner[0]
				var vv: float = vz[corner[1]]
				var cf := 1.0 if cart[pi] else 0.0
				var h := _ring_profile(vv) * cf
				var slope := (_ring_profile(vv + 0.25) - _ring_profile(vv - 0.25)) * 0.5 * 2.0 * cf
				var p2: Vector2 = pts2[pi] - nrm2[pi] * (wall + 0.5 * h)
				q.append(Vector3(p2.x, -vv, p2.y))
				qn.append((Vector3(-nrm2[pi].x, 0.0, -nrm2[pi].y) + Vector3(0, slope, 0)).normalized())
				qc.append(MEMBRANE.lerp(CARTILAGE, h))
			_tri_c(st, q, qn, qc, [0, 1, 2])
			_tri_c(st, q, qn, qc, [0, 2, 3])
	return st.commit()

func _ring_profile(v: float) -> float:
	## 0 between rings, 1 over the middle of a ring, with soft shoulders. The cricoid shows as one
	## broad ring just above ring 1, so the ringed pattern starts soon after the subglottis.
	if v < model.f("ring0") - 1.0:
		var cr := CRICOID_V0
		if v > cr - 1.5 and v < -0.5:
			return 1.0 - _smooth(0.0, 1.5, maxf(cr - v, v + 1.5))
		return 0.0
	var th: float = model.f("ring_thick")
	var rel := fposmod(v - model.f("ring0"), model.f("pitch"))
	var d := absf(rel - th * 0.5)
	return 1.0 - _smooth(th * 0.25, th * 0.5 + 0.9, d)

func _tube_pt(p: Vector2, nrm: Vector2, is_cart: bool, ring: bool, inner: bool, wall: float) -> Vector2:
	var raised: bool = ring and is_cart
	if inner:
		return p - nrm * (wall + (0.4 if raised else 0.0))
	return p + nrm * (0.6 if raised else 0.0)

func _tri_c(st: SurfaceTool, pts: Array, nrm: Array, cols: Array, idx: Array) -> void:
	## Adds a triangle wound so that its front face points along the given normal (Godot: clockwise).
	var a: Vector3 = pts[idx[0]]
	var b: Vector3 = pts[idx[1]]
	var c: Vector3 = pts[idx[2]]
	var order := idx
	if (c - a).cross(b - a).dot(nrm[idx[0]]) < 0.0:
		order = [idx[0], idx[2], idx[1]]
	for i in order:
		st.set_color(cols[i])
		st.set_normal(nrm[i])
		st.add_vertex(pts[i])

func _draw_dilator(inst: Dictionary) -> void:
	## Curved, tapered Blue Rhino dilator along the centre line from sim_model.dilator_points,
	## with the black skin-level mark at the target size.
	var pts: Array = inst["pts"]
	if pts.size() < 2:
		return
	var x: float = sag_ref.inst_x
	var col: Color = inst["color"]
	var seg := 18
	var rings: Array = []
	for i in range(pts.size()):
		var p: Dictionary = pts[i]
		var nx: Dictionary = pts[mini(i + 1, pts.size() - 1)]
		var pv: Dictionary = pts[maxi(i - 1, 0)]
		var c := _p(x, float(p["u"]), float(p["v"]))
		var t := (_p(x, float(nx["u"]), float(nx["v"])) - _p(x, float(pv["u"]), float(pv["v"]))).normalized()
		var n1 := Vector3(1, 0, 0)
		var n2 := t.cross(n1).normalized()
		var r: float = p["r"]
		var ring: Array = []
		for k in range(seg):
			var a := TAU * float(k) / seg
			var dir := n1 * cos(a) + n2 * sin(a)
			ring.append([c + dir * r, dir])
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := [col, col, col, col]
	for i in range(rings.size() - 1):
		for k in range(seg):
			var k2 := (k + 1) % seg
			var q := [rings[i][k][0], rings[i][k2][0], rings[i + 1][k2][0], rings[i + 1][k][0]]
			var qn := [rings[i][k][1], rings[i][k2][1], rings[i + 1][k2][1], rings[i + 1][k][1]]
			_tri_c(st, q, qn, cols, [0, 1, 2])
			_tri_c(st, q, qn, cols, [0, 2, 3])
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.layers = L_BOTH
	dyn.add_child(mi)
	var tip: Dictionary = pts[0]
	_ball(dyn, _p(x, float(tip["u"]), float(tip["v"])), float(tip["r"]), m, L_BOTH)
	var wmat := _mat(Color(0.95, 0.95, 0.6))
	var wp: Array = model.wire_through(pts)
	for i in range(wp.size() - 1):
		_seg(dyn, _p(x, wp[i].x, wp[i].y), _p(x, wp[i + 1].x, wp[i + 1].y), 0.45, wmat, L_BOTH)
	# Black skin-level mark
	var ms: float = inst["mark_s"]
	for i in range(1, pts.size() - 1):
		if float(pts[i]["s"]) >= ms:
			var a3 := _p(x, float(pts[i - 1]["u"]), float(pts[i - 1]["v"]))
			var b3 := _p(x, float(pts[i + 1]["u"]), float(pts[i + 1]["v"]))
			_seg(dyn, a3, b3, float(pts[i]["r"]) + 0.25, _mat(Color(0.05, 0.05, 0.08)), L_BOTH)
			break

func _clear_plastic(tint: Color, alpha: float) -> StandardMaterial3D:
	## Clear medical PVC: see-through, glossy, edges catch the light.
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.06
	m.metallic_specular = 0.8
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.2
	return m

func _ellipsoid(parent: Node3D, centre: Vector3, axis: Vector3, half_len: float, radius: float, mat: Material, layer: int) -> MeshInstance3D:
	## Balloon shape (cuff) centred on `centre`, long axis along `axis`.
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	mi.material_override = mat
	mi.layers = layer
	var y := axis.normalized()
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x * radius, y * half_len, z * radius), centre)
	parent.add_child(mi)
	return mi

func _ett_path(ec: float, ett_tip: float) -> Array:
	## Centre line of the ETT from the tip upwards: straight in the trachea and through the cords,
	## then curving forwards and to the patient's right towards the mouth.
	var out: Array = []
	var v := ett_tip
	var cv: float = model.f("cords_v")
	while v > cv - 6.0:
		out.append(_p(0, ec, v))
		v -= 3.0
	# Above the cords it runs behind the laryngoscope blade, back and to the patient's right
	for i in range(0, 13):
		var t := float(i) / 12.0
		out.append(_p(-15.0 * t * t, ec + 4.0 * t * t, cv - 6.0 - 38.0 * t))
	return out

func _draw_ett(ec: float, er: float, ett_tip: float) -> void:
	## Cuffed endotracheal tube: clear PVC with a blue radio-opaque line, bevelled tip, Murphy eye, inflated clear cuff and the pilot (inflation) line.
	var lay := L_MAIN | L_VL
	var body := _clear_plastic(Color(0.86, 0.93, 0.95), 0.16)
	body.refraction_enabled = true
	body.refraction_scale = 0.03
	var inner := _clear_plastic(Color(0.75, 0.85, 0.9), 0.07)
	var blue := _mat(Color(0.15, 0.40, 0.85))
	var path := _ett_path(ec, ett_tip - 4.0)
	for i in range(path.size() - 1):
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		_seg(dyn, a, b, er, body, lay)
		_seg(dyn, a, b, er - 1.3, inner, lay)
		_seg(dyn, a + Vector3(er * 0.97, 0, 0), b + Vector3(er * 0.97, 0, 0), 0.35, blue, lay)
		if i > 0:
			_ball(dyn, a, er, body, lay)
	# Bevel: the last 4 mm is cut obliquely
	_seg(dyn, _p(0, ec - er * 0.45, ett_tip - 4.0), _p(0, ec - er * 0.45, ett_tip), er * 0.55, body, lay)
	_seg(dyn, _p(0, ec + er * 0.5, ett_tip - 4.0), _p(0, ec + er * 0.5, ett_tip - 2.0), er * 0.5, body, lay)
	# No black guide band or depth marks are drawn: those mark normal ETT placement, and during PDT
	# the tube is deliberately withdrawn from that position, so they would mislead.
	# Murphy eye
	_ellipsoid3(dyn, _p(er * 0.92, ec, ett_tip - 6.0), Vector3(0, 1, 0), 2.6, 0.8, 1.6, _mat(Color(0.05, 0.08, 0.12, 0.8)), lay)
	# Cuff: thin clear balloon filling the trachea above the tip
	var uc: float = model.lumen_u0() + model.lumen * 0.5
	var cuff_top: float = ett_tip - model.f("ett_cuff_top_from_tip")
	var cuff_bot: float = ett_tip - 6.0
	var cuff_mid := (cuff_top + cuff_bot) * 0.5
	var cuff_r: float = model.lumen * 0.5 - 0.3
	if not sag_ref.ett_cuff:
		cuff_r = er + 0.5  # deflated: a loose sleeve on the tube
	elif cuff_top < model.f("cords_v"):
		cuff_r = er + 2.5  # above the cords the cuff has nothing to seal against and bulges in the larynx
	_ellipsoid(dyn, _p(0, uc, cuff_mid), Vector3(0, 1, 0), (cuff_bot - cuff_top) * 0.5, cuff_r, _clear_plastic(Color(0.95, 0.97, 1.0), 0.22), lay)
	# Pilot line inside the tube wall
	_seg(dyn, _p(-er * 0.9, ec, cuff_top), _p(-er * 0.9, ec, -40.0), 0.45, _clear_plastic(Color(0.95, 0.95, 0.95), 0.6), lay)

func _draw_trach(inst: Dictionary) -> void:
	## Cuffed tracheostomy tube: curved clear shaft, cuff (deflated while inserting), neck flange and
	## 15 mm connector with a blue swivel collar (tilting with the tube), pilot line and balloon.
	## While inserting, the tapered loading dilator protrudes from the tip and the wire runs through.
	var pts: Array = inst["pts"]
	if pts.size() < 3:
		return
	var x: float = sag_ref.inst_x
	var r: float = float(inst["od"]) * 0.5
	var p3: Array = []
	for q in pts:
		p3.append(_p(x, q.x, q.y))
	var body := _clear_plastic(Color(0.93, 0.96, 1.0), 0.38)
	var inner := _clear_plastic(Color(0.8, 0.86, 0.92), 0.12)
	for i in range(p3.size() - 1):
		_seg(dyn, p3[i], p3[i + 1], r, body, L_BOTH)
		_seg(dyn, p3[i], p3[i + 1], r - 1.4, inner, L_BOTH)
		if i > 0:
			_ball(dyn, p3[i], r, body, L_BOTH)
	# Cuff on the distal limb, just above the tip
	var n := p3.size()
	var ci: int = maxi(n - 1 - int(float(inst["cuff_len"]) * 0.5 + 3.0), 1)
	var axis: Vector3 = (p3[mini(ci + 2, n - 1)] - p3[maxi(ci - 2, 0)])
	var cuff_r: float = minf(float(inst["cuff_d"]) * 0.5, model.lumen * 0.5 - 0.3) if inst.get("cuff_inflated", true) else r + 0.6
	_ellipsoid(dyn, p3[ci], axis, float(inst["cuff_len"]) * 0.5, cuff_r, _clear_plastic(Color(0.96, 0.98, 1.0), 0.22), L_BOTH)
	# Loading dilator protruding from the tip
	var loader: Array = inst.get("loader", [])
	if loader.size() > 1:
		var lm := _mat(Color(0.82, 0.88, 0.95))
		for i in range(loader.size() - 1):
			var a3 := _p(x, float(loader[i]["u"]), float(loader[i]["v"]))
			var b3 := _p(x, float(loader[i + 1]["u"]), float(loader[i + 1]["v"]))
			_seg(dyn, a3, b3, float(loader[i]["r"]), lm, L_BOTH)
		_ball(dyn, _p(x, float(loader[0]["u"]), float(loader[0]["v"])), float(loader[0]["r"]), lm, L_BOTH)
	# Wire through the whole assembly
	var wire: Array = inst.get("wire", [])
	if wire.size() > 1:
		var wm := _mat(Color(0.95, 0.95, 0.6))
		for i in range(wire.size() - 1):
			_seg(dyn, _p(x, wire[i].x, wire[i].y), _p(x, wire[i + 1].x, wire[i + 1].y), 0.45, wm, L_BOTH)
	# Flange and connector, oriented along the proximal limb
	var f0: Vector3 = p3[0]
	var outd: Vector3 = (p3[0] - p3[2]).normalized()
	var X := Vector3(1, 0, 0)
	var up := outd.cross(X).normalized()
	var flange := MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 1.0
	fc.bottom_radius = 1.0
	fc.height = 2.2
	fc.radial_segments = 48
	flange.mesh = fc
	flange.material_override = _clear_plastic(Color(0.78, 0.88, 1.0), 0.38)
	flange.layers = L_MAIN
	flange.transform = Transform3D(Basis(X * 34.0, outd, -up * 12.0), f0 + outd * 1.0)
	dyn.add_child(flange)
	for sgn in [-1.0, 1.0]:  # tie slots
		var slot := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(4.0, 11.0, 2.6)
		slot.mesh = sb
		slot.material_override = _mat(Color(0.2, 0.25, 0.3, 0.6))
		slot.layers = L_MAIN
		slot.transform = Transform3D(Basis(X, up, outd), f0 + X * sgn * 27.0 + outd * 1.0)
		dyn.add_child(slot)
	var white := _clear_plastic(Color(0.97, 0.97, 0.98), 0.75)
	_seg(dyn, f0 + outd * 2.0, f0 + outd * 20.0, 7.5, white, L_MAIN)
	_seg(dyn, f0 + outd * 2.2, f0 + outd * 9.0, 10.0, _mat(Color(0.12, 0.28, 0.72)), L_MAIN)
	# Pilot line from the flange to the pilot balloon and valve
	var line := _clear_plastic(Color(0.96, 0.96, 0.96), 0.7)
	var l0 := f0 + X * 9.0 + up * 8.0 + outd * 2.0
	var l1 := f0 + X * 18.0 + up * 40.0 + outd * 18.0
	var l2 := f0 + X * 26.0 + up * 62.0 + outd * 30.0
	_seg(dyn, l0, l1, 0.7, line, L_MAIN)
	_seg(dyn, l1, l2, 0.7, line, L_MAIN)
	_ellipsoid(dyn, l2 + X * 2.0 + up * 7.0 + outd * 3.0, X * 0.25 + up + outd * 0.4, 7.0, 4.0, _clear_plastic(Color(0.95, 0.97, 1.0), 0.45), L_MAIN)
	_seg(dyn, l2 + X * 4.0 + up * 13.0 + outd * 5.0, l2 + X * 5.0 + up * 18.0 + outd * 6.0, 2.4, _mat(Color(0.15, 0.40, 0.85)), L_MAIN)

func _wire_path(th: float, v_e: float, length: float) -> Array:
	## (u, v) points of a wire that leaves the cannula along angle th just inside the anterior wall,
	## then bends smoothly (radius 8 mm) to run down the trachea towards the carina.
	var u0: float = model.lumen_u0() + 3.0
	var d0: float = u0 / maxf(cos(th), 0.2)
	var p := Vector2(u0, v_e + d0 * sin(th))
	var out: Array = [p]
	var ang := th
	# Caudad puncture: bends down towards the carina. Cranial puncture: bends up towards the larynx.
	var target := maxf(PI * 0.5, ang) if th >= 0.0 else -PI * 0.5
	var travelled := 0.0
	var step := 1.0
	while travelled < length:
		if ang < target:
			ang = minf(ang + step / 8.0, target)
		elif ang > target:
			ang = maxf(ang - step / 8.0, target)
		p += Vector2(cos(ang), sin(ang)) * step
		out.append(p)
		travelled += step
	return out

# ------------------------------------------------------------------ neck surface

func _smooth(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func _neck_section(y: float) -> Vector3:
	## (half-width, half-depth, front Z) of the neck at height y. Widens into the shoulders below the
	## sternal notch and rises forward to the chin above the hyoid (head extended, as for PDT).
	var Da: float = model.Da
	var sy := float(patient["sternal_y"])
	var rxn := 46.0 + 0.9 * Da
	var rzn := 48.0 + 0.9 * Da
	var back := -2.0 * rzn
	# Shoulders: the trapezius line leaves the neck in a short concave curve and then runs out
	# nearly flat, so the shoulders are broad rather than falling away from the neck
	var t_sh := _smooth(-sy + 22.0, -sy - 32.0, y)
	var rx := lerpf(rxn, 205.0, pow(t_sh, 0.65))
	var front := lerpf(0.0, 6.0, t_sh)
	back = lerpf(back, back - 20.0, t_sh)
	# Widens slightly just below the angles of the mandible
	rx += 3.0 * _smooth(70.0, 100.0, y)
	return Vector3(rx, (front - back) * 0.5, front)

func _blob(x: float, y: float, cx: float, cy: float, sx: float, sy: float) -> float:
	var dx := (x - cx) / sx
	var dy := (y - cy) / sy
	return exp(-0.5 * (dx * dx + dy * dy))

func _ridge(x: float, y: float, a: Vector2, b: Vector2, sigma: float) -> float:
	var p := Vector2(x, y)
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var d := p.distance_to(a + ab * t)
	return exp(-0.5 * d * d / (sigma * sigma))

func _neck_disp(x: float, y: float) -> float:
	## Surface relief in mm (front view coordinates; y = -v). Landmark heights follow sim.json:
	## thyroid notch v = -55, cricothyroid membrane v = -19, cricoid v = -7.
	## Thicker soft tissue (larger Da) flattens the palpable landmarks.
	var sy := float(patient["sternal_y"])
	var k: float = clampf(15.0 / float(model.Da), 0.35, 1.0)
	var rxn := 46.0 + 0.9 * float(model.Da)
	var d := 0.0
	for s in [-1.0, 1.0]:
		d += 8.0 * k * _ridge(x, y, Vector2(s * 13.0, -sy + 2.0), Vector2(s * (rxn - 2.0), 104.0), 8.0)  # sternocleidomastoid, up to behind the jaw angle
		d += 5.0 * k * _ridge(x, y, Vector2(s * 16.0, -sy - 3.0), Vector2(s * 150.0, -sy + 6.0), 7.0)     # clavicle
		d -= 5.0 * _blob(x, y, s * 48.0, -sy + 14.0, 14.0, 10.0)                                           # supraclavicular fossa
	d -= 7.0 * _blob(x, y, 0.0, -sy + 4.0, 10.0, 8.0)          # suprasternal notch
	d += 7.0 * k * _blob(x, y, 0.0, 50.0, 8.0, 9.0)            # laryngeal prominence, just below the notch
	d -= 2.5 * k * _blob(x, y, 0.0, 57.0, 4.0, 3.0)            # thyroid notch
	d += 3.0 * k * _blob(x, y, 0.0, 35.0, 20.0, 18.0)          # thyroid laminae
	d -= 1.5 * k * _blob(x, y, 0.0, 19.0, 8.0, 3.5)            # cricothyroid membrane
	d += 2.5 * k * _blob(x, y, 0.0, 7.0, 11.0, 3.5)            # cricoid arch
	d += 2.0 * k * _blob(x, y, 0.0, 74.0, 18.0, 3.0)           # hyoid
	return d

func _neck_point(phi: float, y: float) -> Vector3:
	## phi = PI/2 is the front of the neck.
	var s := _neck_section(y)
	var c := cos(phi)
	var sn := sin(phi)
	var p := Vector3(s.x * c, y, s.z - s.y + s.y * sn)
	var nrm := Vector3(c / s.x, 0.0, sn / s.y).normalized()
	return p + nrm * _neck_disp(p.x, y) * _smooth(-0.3, 0.4, sn)

func _jaw_y(phi: float) -> float:
	## Height of the lower border of the mandible round the neck: chin at the front (y = 122),
	## angle of the mandible at the sides (y = 96), rising behind towards the occiput.
	var s := sin(phi)
	if s >= 0.0:
		return 96.0 + 26.0 * pow(s, 1.6)
	return 96.0 - 10.0 * s

const JAW_NECK_TOP_FRONT := 80.0   # where the neck turns forward into the submental skin (just above the hyoid)
const JAW_CHIN_FORWARD := 46.0     # menton in front of the neck skin, head extended
const JAW_FLARE := 1.0             # angle of the mandible lateral to the neck
const JAW_FACE_H := 64.0           # lower face shown above the jawline (chin, lips; ear lobes at the sides), fading out
const FACE_FADE_FROM := 36.0       # fully opaque below this height above the jawline

func _jaw_outline(phi: float) -> Vector3:
	## Lower border of the mandible at angle phi (PI/2 = chin): a U from the angle of the mandible on
	## each side to the chin, wider than the neck at the angles. Behind the angles it follows the
	## neck outline up towards the occiput.
	var yj := _jaw_y(phi)
	var sec := _neck_section(yj)
	var cz := sec.z - sec.y
	var gx := sec.x + JAW_FLARE
	var sn := sin(phi)
	if sn >= 0.0:
		var zc := sec.z + JAW_CHIN_FORWARD
		# Chin about 22 mm wide each side, so the U narrows towards the front
		var x := gx * cos(phi) * (1.0 - 0.25 * pow(sn, 6.0))
		return Vector3(x, yj, cz + (zc - cz) * pow(sn, 0.7))
	return Vector3(gx * cos(phi), yj, cz + sec.y * sn)

func _neck_top_y(phi: float) -> float:
	## Height at which the neck column meets the skin under the jaw: just above the hyoid at the
	## front, close below the jaw at the sides and back.
	var w := pow(maxf(sin(phi), 0.0), 1.5)
	return lerpf(_jaw_y(phi) - 10.0, JAW_NECK_TOP_FRONT, w)

func _jaw_centre() -> Vector3:
	var sum := Vector3.ZERO
	for c in range(64):
		sum += _jaw_outline(TAU * float(c) / 64.0)
	return sum / 64.0

func _neck_mesh() -> ArrayMesh:
	## Neck from below the clavicles up to the jaw. Each column of vertices runs up the neck, then
	## curves smoothly (no crease) out along the submandibular / submental skin to the lower border of
	## the mandible. A low cap closes it inside the face (see _face_mesh).
	var sy := float(patient["sternal_y"])
	var y0 := -sy - 90.0
	var rows_neck := int((JAW_NECK_TOP_FRONT - y0) / 2.0)
	var rows_floor := 18
	var rows := rows_neck + rows_floor
	var cols := 128
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rows + 1):
		for c in range(cols + 1):
			var phi := TAU * float(c) / cols
			var yn := _neck_top_y(phi)
			var pt: Vector3
			if r <= rows_neck:
				pt = _neck_point(phi, lerpf(y0, yn, float(r) / rows_neck))
			else:
				# Leaves the neck going straight up (same direction as the neck below, so there is no
				# notch), then bends forward and out to the jawline
				var n := _neck_point(phi, yn)
				var j := _jaw_outline(phi)
				var t := float(r - rows_neck) / rows_floor
				var ctrl := Vector3(n.x, lerpf(n.y, j.y, 0.75), n.z)
				pt = n.lerp(ctrl, t).lerp(ctrl.lerp(j, t), t)
			st.add_vertex(pt)
	for r in range(rows):
		for c in range(cols):
			var a := r * (cols + 1) + c
			var b := a + 1
			var d := a + cols + 1
			var e := d + 1
			for i in [a, b, d, b, e, d]:
				st.add_index(i)
	# Cap just above the jawline, hidden inside the lower face
	var centre := _jaw_centre() + Vector3(0, 4.0, 0)
	st.add_vertex(centre)
	var ci := (rows + 1) * (cols + 1)
	var base := rows * (cols + 1)
	for c in range(cols):
		st.add_index(ci)
		st.add_index(base + c)
		st.add_index(base + c + 1)
	st.generate_normals()
	return st.commit()

func _face_point(phi: float, h: float, jc: Vector3) -> Vector3:
	## Lower face at height h above the jawline. A rounded bony edge at the lower border of the
	## mandible, then (at the front) the chin, the groove below the lip and the lower lip. The face
	## leans back because the head is extended.
	var j := _jaw_outline(phi)
	var front := maxf(sin(phi), 0.0)
	var out := Vector3(j.x - jc.x, 0.0, j.z - jc.z).normalized()
	var o := 2.5 * sin(clampf(h / 9.0, 0.0, 1.0) * PI)        # lower border of the mandible (0 at the seam)
	var mid := exp(-pow(j.x / 18.0, 2.0)) * front              # midline features
	var wide := exp(-pow(j.x / 26.0, 2.0)) * front
	o += 5.0 * mid * exp(-pow((h - 10.0) / 6.0, 2.0))         # chin (mental protuberance)
	o -= 4.0 * wide * exp(-pow((h - 22.0) / 4.0, 2.0))        # labiomental groove
	o += 5.0 * wide * exp(-pow((h - 31.0) / 5.0, 2.0))        # lower lip
	o -= 3.0 * wide * exp(-pow((h - 37.5) / 2.0, 2.0))        # line of the mouth
	o += 4.0 * wide * exp(-pow((h - 43.0) / 4.0, 2.0))        # upper lip
	o += 3.0 * exp(-pow((absf(j.x) - 40.0) / 14.0, 2.0)) * front * _smooth(15.0, 40.0, h)   # cheeks
	var back := maxf(-sin(phi), 0.0)
	var p := j + Vector3(0, h, -0.55 * h * front - 14.0 * back * _smooth(0.0, 50.0, h)) + out * o   # occiput behind
	# Gently rounds in towards the top so the fading edge is not a hard tube
	var inward := 0.12 * _smooth(20.0, JAW_FACE_H, h)
	p.x = lerpf(p.x, jc.x, inward)
	p.z = lerpf(p.z, jc.z, inward)
	return p

func _face_mesh() -> ArrayMesh:
	## The lower face above the jawline, fading out (vertex alpha) so the model ends in skin rather
	## than a hard lid.
	var rows := 22
	var cols := 128
	var jc := _jaw_centre()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(rows + 1):
		var h := JAW_FACE_H * float(r) / rows
		var a := 1.0 - _smooth(FACE_FADE_FROM, JAW_FACE_H, h)
		for c in range(cols + 1):
			var phi := TAU * float(c) / cols
			st.set_color(Color(1, 1, 1, a))
			st.add_vertex(_face_point(phi, h, jc))
	for r in range(rows):
		for c in range(cols):
			var a := r * (cols + 1) + c
			var b := a + 1
			var d := a + cols + 1
			var e := d + 1
			for i in [a, b, d, b, e, d]:
				st.add_index(i)
	st.generate_normals()
	return st.commit()

func _ear_mesh(side: float) -> ArrayMesh:
	## Lower part of the ear (lobe, lower helix and concha) behind the ramus of the mandible,
	## fading out above the concha like the face. side = +1 for +X.
	var jc := _jaw_centre()
	var phi_b := -0.22 if side > 0.0 else PI + 0.22
	var bottom := _jaw_y(0.0) + 6.0                     # lowest point of the lobe, just above the angle
	var half_h := 31.0
	var base := _face_point(phi_b, bottom + half_h - _jaw_y(phi_b), jc)
	var centre := Vector3(base.x + side * 4.0, bottom + half_h, base.z - 4.0)
	var tilt := deg_to_rad(15.0)       # long axis leans back
	var flare := deg_to_rad(18.0)      # back edge stands away from the head
	var up := Vector3(0, cos(tilt), -sin(tilt))
	var fwd := Vector3(side * sin(flare), sin(tilt) * 0.0, cos(flare))
	var lat := up.cross(fwd).normalized() * side
	fwd = lat.cross(up).normalized() * side
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 28
	var cols := 32
	for r in range(rows + 1):
		var th := PI * float(r) / rows            # 0 = bottom of the lobe
		var ly := -cos(th) * half_h
		var w := sin(th)
		# Narrow, rounded lobe below; wider ear above
		var half_w := 17.0 * lerpf(0.8, 1.0, _smooth(-half_h, -half_h * 0.2, ly))
		for c in range(cols + 1):
			var ps := TAU * float(c) / cols
			var lx := cos(ps) * half_w * w
			var lz := sin(ps) * 5.0 * sqrt(w)     # thickness, rounded rim
			if lz > 0.0:
				# Bowl of the concha on the outer face, above the lobe
				lz -= 4.0 * exp(-pow(ly / 9.0, 2.0) - pow((lx + 2.0) / 7.0, 2.0))
			var pt := centre + fwd * lx + up * ly + lat * (lz + 4.5)
			var a := 1.0 - _smooth(bottom + 22.0, bottom + 44.0, pt.y)
			st.set_color(Color(1, 1, 1, a))
			st.add_vertex(pt)
	for r in range(rows):
		for c in range(cols):
			var a := r * (cols + 1) + c
			var b := a + 1
			var d := a + cols + 1
			var e := d + 1
			if side > 0.0:
				for i in [a, d, b, b, d, e]:
					st.add_index(i)
			else:
				for i in [a, b, d, b, e, d]:
					st.add_index(i)
	st.generate_normals()
	return st.commit()

func _skin_z(x: float, y: float) -> float:
	## Z of the front skin surface at (x, y).
	var s := _neck_section(y)
	return _neck_point(acos(clampf(x / s.x, -1.0, 1.0)), y).z

func _on_skin(x: float, v: float, lift: float) -> Vector3:
	return Vector3(x, -v, _skin_z(x, -v) + lift)

# ------------------------------------------------------------------ camera

func _preset(which: String) -> void:
	var Da: float = model.Da if model != null else 15.0
	var ve: float = sag_ref.v_e if sag_ref != null else 11.0
	if which == "vl" or mode == "vl":
		# Video laryngoscope: camera on the blade above the larynx, looking down at the cords,
		# anterior (epiglottis) at the top of the image, patient's right on the right
		cam.position = _p(2.0, model.lumen_u0() - 2.0, model.f("cords_v") - 42.0)
		cam.look_at(_p(0, model.lumen_u0() + model.lumen * 0.5, model.f("cords_v")), Vector3(0, 0, 1))
		return
	match which:
		"front":
			yaw = 0.0
			pitch = deg_to_rad(-4.0)
			dist = 420.0
			target = Vector3(0, -2, -20)
		"side":
			yaw = deg_to_rad(90.0)
			pitch = deg_to_rad(8.0)
			dist = 280.0
			target = _p(0, Da + 8.0, ve + 10.0)
		"oblique":
			yaw = deg_to_rad(45.0)
			pitch = deg_to_rad(20.0)
			dist = 300.0
			target = _p(0, Da + 8.0, ve + 5.0)
		"below":
			yaw = deg_to_rad(20.0)
			pitch = deg_to_rad(-55.0)
			dist = 260.0
			target = _p(0, Da + 8.0, ve + 5.0)
	_update_camera()

func _update_camera() -> void:
	if mode == "vl":
		return
	pitch = clampf(pitch, deg_to_rad(-85.0), deg_to_rad(85.0))
	dist = clampf(dist, 30.0, 900.0)
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.position = target + off
	cam.look_at(target, Vector3.UP)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			dist *= 0.9
			_update_camera()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			dist /= 0.9
			_update_camera()
			accept_event()
		elif mb.pressed:
			drag_button = mb.button_index
			press_pos = mb.position
			moved = false
			accept_event()
		else:
			if mb.button_index == MOUSE_BUTTON_LEFT and drag_button == MOUSE_BUTTON_LEFT and not moved and mode == "neck":
				var hit = _skin_hit(mb.position)
				if hit != null:
					clicked.emit(hit)
			drag_button = 0
			accept_event()
	elif event is InputEventMouseMotion and drag_button != 0:
		var mm := event as InputEventMouseMotion
		if mm.position.distance_to(press_pos) > 4.0:
			moved = true
		if not moved:
			return
		var rotate_btn := drag_button == MOUSE_BUTTON_RIGHT or (drag_button == MOUSE_BUTTON_LEFT and mode != "neck")
		if rotate_btn:
			yaw -= mm.relative.x * 0.008
			pitch += mm.relative.y * 0.008
		elif drag_button == MOUSE_BUTTON_MIDDLE or drag_button == MOUSE_BUTTON_LEFT:
			var k := dist * 0.0025
			target += -cam.global_transform.basis.x * mm.relative.x * k + cam.global_transform.basis.y * mm.relative.y * k
		_update_camera()
		accept_event()

func _skin_hit(pos: Vector2):
	## Where the mouse ray meets the skin plane (Z = 0), in neck-view millimetres (x, v).
	var o := cam.project_ray_origin(pos)
	var d := cam.project_ray_normal(pos)
	if absf(d.z) < 0.0001:
		return null
	var t := -o.z / d.z
	if t <= 0.0:
		return null
	# Refine from the plane Z = 0 onto the sculpted skin
	for i in range(8):
		var q := o + d * t
		t += (_skin_z(q.x, q.y) - q.z) / d.z
	var h := o + d * t
	return Vector2(h.x, -h.y)

# ------------------------------------------------------------------ per-frame sync

func _process(_delta: float) -> void:
	var beat := 1.0 + 0.07 * maxf(sin(Time.get_ticks_msec() * 0.0075), 0.0)
	for n in pulse_nodes:
		if is_instance_valid(n):
			n.scale = Vector3(beat, beat, beat)
	if model == null or sag_ref == null or neck_ref == null or not is_visible_in_tree():
		return
	var sig := _sig()
	if sig != last_sig:
		last_sig = sig
		_rebuild()

func _sig() -> String:
	return str([mode, sag_ref.ett_cuff, sag_ref.incision, sag_ref.site_v, sag_ref.v_e, sag_ref.x_off, sag_ref.lat, sag_ref.inst_x, sag_ref.angle, sag_ref.depth, sag_ref.needle_visible,
		sag_ref.ett_shown, sag_ref.ett_tip, sag_ref.dissected, sag_ref.us_used, sag_ref.cutaway,
		sag_ref.tr, sag_ref.instruments, neck_ref.marks, neck_ref.revealed, neck_ref.show_us])

func _rebuild() -> void:
	for c in dyn.get_children():
		dyn.remove_child(c)
		c.queue_free()
	var Da: float = model.Da
	var sag_mode := mode == "sag" or mode == "vl"
	var vl := mode == "vl"
	var cutaway: bool = (mode == "sag" and sag_ref.cutaway) or vl  # in "vl" only the inset sees it
	var us_on: bool = (not sag_mode) and neck_ref.show_us

	# Skin opacity: opaque for palpation, see-through for ultrasound and the cutaway
	var alpha := 1.0
	if cutaway:
		alpha = 0.14
	elif us_on:
		alpha = 0.25
	elif not sag_mode and neck_ref.revealed.has("cricoid"):
		alpha = 0.8
	skin_mat.albedo_color = Color(SKIN.r, SKIN.g, SKIN.b, alpha)
	skin_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.999 else BaseMaterial3D.TRANSPARENCY_DISABLED
	if face_mat != null:
		face_mat.albedo_color = Color(SKIN.r, SKIN.g, SKIN.b, alpha)
	var see := cutaway or us_on
	for n in see_through:
		n.visible = see and not (cutaway and right_side.has(n))
	for m in trachea_main_mats:
		m.set_shader_parameter("clip_x", 0.0 if cutaway else 10000.0)

	scope_panel.visible = sag_mode
	over_panel.visible = vl
	pulse_nodes = []
	if mode == "vl":
		hint.text = "Video laryngoscope view. Move the ETT with the blue box on the right (or W / S)"
	elif mode == "neck":
		hint.text = "Left-click: palpate / mark   Right-drag: rotate   Wheel: zoom   Middle-drag: pan"
	else:
		hint.text = "Left or right-drag: rotate   Wheel: zoom   Middle-drag: pan"

	# Oesophagus behind the trachea (half of it in the cutaway)
	var u_oes: float = model.lumen_u1() + model.post
	var od: float = model.f("oesophagus_depth")
	var oes := MeshInstance3D.new()
	var ob := BoxMesh.new()
	var ox1 := 0.0 if cutaway else 10.0
	ob.size = Vector3(ox1 + 10.0, 140.0, od)
	oes.mesh = ob
	oes.material_override = _mat(Color(0.55, 0.30, 0.32))
	oes.layers = L_MAIN
	oes.position = Vector3((ox1 - 10.0) * 0.5, -40.0, -(u_oes + od * 0.5))
	oes.visible = see or sag_mode
	dyn.add_child(oes)

	# Hazards: only after ultrasound, as in the 2D views
	var show_haz: bool = us_on or (sag_mode and cutaway and sag_ref.us_used)
	if show_haz:
		for h in model.hazards():
			if str(h["type"]) == "isthmus" and sag_ref.dissected:
				continue
			var c: Array = h["color"]
			var hb := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var x0 := float(h["x0"])
			var x1 := float(h["x1"])
			if cutaway:
				x1 = minf(x1, 0.0)
			bm.size = Vector3(x1 - x0, float(h["v1"]) - float(h["v0"]), float(h["u1"]) - float(h["u0"]))
			hb.mesh = bm
			hb.material_override = _mat(Color(c[0], c[1], c[2], c[3]))
			hb.layers = L_MAIN
			hb.position = _p((x0 + x1) * 0.5, (float(h["u0"]) + float(h["u1"])) * 0.5, (float(h["v0"]) + float(h["v1"])) * 0.5)
			if str(h["type"]) == "artery":
				pulse_nodes.append(hb)
			dyn.add_child(hb)
			_label(dyn, str(h["label"]), _p(x0, float(h["u0"]) - 10.0, float(h["v0"]) - 3.0), Color(1, 1, 1), 22)

	# Ring numbers
	if us_on:
		for k in range(1, 7):
			_label(dyn, "ring %d" % k, _on_skin(14.0, model.ring_start(k) + 1.5, 1.0), Color(0.95, 0.95, 0.8), 22)
	if cutaway:
		for k in range(1, 7):
			_label(dyn, str(k), _p(2.0, Da - 4.0, model.ring_start(k) + 1.5), Color(0.95, 0.95, 0.8), 22)
		_label(dyn, "cricoid", _p(2.0, Da - 6.0, -7.0), Color(0.9, 0.88, 0.75), 22)
		_label(dyn, "oesophagus", _p(2.0, u_oes + 2.0, 60.0), Color(0.95, 0.8, 0.8), 22)

	# Skin incision
	var inc := str(sag_ref.incision)
	if inc == "transverse" or inc == "vertical" or inc == "stab":
		var half := 1.5 if inc == "stab" else 9.0
		var ix: float = sag_ref.x_off
		var iv: float = sag_ref.site_v
		var cut := _mat(Color(0.45, 0.04, 0.05))
		var prev_pt := Vector3.ZERO
		for i in range(0, 11):
			var t := -half + 2.0 * half * float(i) / 10.0
			var q := _on_skin(ix + t, iv, 0.3) if inc != "vertical" else _on_skin(ix, iv + t, 0.3)
			if i > 0:
				_seg(dyn, prev_pt, q, 0.6, cut, L_MAIN)
			prev_pt = q

	# ETT repositioning inset: cords and skin-mark level drawn on the cutaway
	if vl:
		var cvv: float = model.f("cords_v")
		var a0v: float = model.lumen_u0()
		var a1v: float = model.lumen_u1()
		var white := _mat(Color(1, 1, 1), true)
		for sgn in [-1.0, 1.0]:
			_seg(dyn, _p(sgn * 0.8, a0v + 1.5, cvv), _p(sgn * 7.0, a1v - 3.0, cvv), 0.7, white, L_MAIN)
		_label(dyn, "cords", _p(3.0, Da - 5.0, cvv), Color(1, 1, 1), 24)
		var red := _mat(Color(0.9, 0.2, 0.2), true)
		var sv: float = sag_ref.site_v
		_seg(dyn, _p(-7.0, Da - 0.5, sv), _p(7.0, Da - 0.5, sv), 0.6, red, L_MAIN)
		_label(dyn, "skin mark level", _p(3.0, Da - 6.0, sv), Color(1.0, 0.6, 0.6), 22)
		var tgt := _p(0, Da + 11.0, (cvv + sv) * 0.5)
		over_cam.position = tgt + Vector3(85.0, 75.0, 35.0)
		over_cam.look_at(tgt, Vector3.UP)

	# Palpated landmarks and marks on the skin
	if mode == "neck":
		var landmark_names := {}
		for lm in landmarks:
			if neck_ref.revealed.has(str(lm["id"])):
				landmark_names[str(lm["name"])] = true
		for lm in landmarks:
			var id := str(lm["id"])
			if not neck_ref.revealed.has(id):
				continue
			var y := float(patient["sternal_y"]) if id == "sternal_notch" else float(lm["y"])
			var pos := _on_skin(float(lm["x"]), y, 1.5)
			_ball(dyn, pos, 1.8, _mat(Color(0.35, 0.28, 0.2), true), L_MAIN)
			_label(dyn, str(lm["name"]), pos + Vector3(4, 0, 0), Color(0.25, 0.18, 0.12), 24)
		for mk in neck_ref.marks:
			var mpos: Vector2 = mk["pos"]
			var col: Color = mk["color"]
			var mmat := _mat(col, true)
			var c3 := _on_skin(mpos.x, mpos.y, 1.5)
			for sgn in [-1.0, 1.0]:
				_seg(dyn, c3 + Vector3(-4, -4 * sgn, 0), c3 + Vector3(4, 4 * sgn, 0), 0.7, mmat, L_MAIN)
			# The landmark itself is already labelled above; labelling its mark too drew the
			# same words twice, offset by a few millimetres.
			if mk.has("label") and not landmark_names.has(str(mk["label"])):
				_label(dyn, str(mk["label"]), c3 + Vector3(6, 0, 0), col, 24)

	if not sag_mode:
		return

	# Endotracheal tube and cuff (hidden from the bronchoscope camera, which sits inside it)
	var ett_tip: float = sag_ref.ett_tip
	var e0: float = model.lumen_u0() + model.f("ett_u0")
	var e1: float = model.lumen_u0() + model.f("ett_u1")
	var ec := (e0 + e1) * 0.5
	var er := (e1 - e0) * 0.5
	if sag_ref.ett_shown:
		_draw_ett(ec, er, ett_tip)
		if cutaway:
			_label(dyn, "ETT", _p(2.0, ec, ett_tip + 3.0), Color(0.8, 0.95, 1.0), 22)

	# Instruments (sheath, wire, dilator, tube)
	for inst in sag_ref.instruments:
		if str(inst.get("type", "")) == "dilator":
			_draw_dilator(inst)
			continue
		if str(inst.get("type", "")) == "trach":
			_draw_trach(inst)
			continue
		var th := deg_to_rad(float(inst["angle"]))
		var du := cos(th)
		var dv := sin(th)
		var vs := float(inst["v_e"])
		var dd := float(inst["depth"])
		var pts: Array = [_p(sag_ref.inst_x, -25.0 * du, vs - 25.0 * dv)]
		if inst.get("curve", false):
			for q in _wire_path(th, vs, float(inst["curve_len"])):
				pts.append(_p(sag_ref.inst_x, q.x, q.y))
		else:
			pts.append(_p(sag_ref.inst_x, dd * du, vs + dd * dv))
		var imat := _mat(inst["color"])
		var r := maxf(float(inst["width"]) * 0.5, 0.5)
		for i in range(pts.size() - 1):
			_seg(dyn, pts[i], pts[i + 1], r, imat, L_BOTH)
			if i > 0:
				_ball(dyn, pts[i], r, imat, L_BOTH)

	# Needle and syringe
	var tr: Dictionary = sag_ref.tr
	scope_caption.text = ""
	if sag_ref.needle_visible:
		var th := deg_to_rad(float(sag_ref.angle))
		var la := deg_to_rad(float(sag_ref.lat))
		var du := cos(th) * cos(la)
		var dv := sin(th) * cos(la)
		var dx := sin(la)
		var ve: float = sag_ref.v_e
		var xo: float = sag_ref.x_off
		var depth: float = sag_ref.depth
		var hub := _p(xo - 35.0 * dx, -35.0 * du, ve - 35.0 * dv)
		var tip := _p(xo + depth * dx, depth * du, ve + depth * dv)
		var steel := _mat(Color(0.75, 0.76, 0.80))
		steel.metallic = 0.85
		steel.roughness = 0.3
		_seg(dyn, hub, tip, 0.9, steel, L_BOTH)
		_seg(dyn, _p(xo - 85.0 * dx, -85.0 * du, ve - 85.0 * dv), hub, 5.0, _mat(Color(0.85, 0.92, 1.0, 0.45)), L_MAIN)
		var tip_col := Color(1, 1, 1)
		if not tr.is_empty():
			match str(tr["state"]):
				"lumen":
					tip_col = Color(0.4, 0.95, 0.5)
				"in_wall":
					tip_col = Color(0.95, 0.85, 0.3)
				"posterior_wall", "beyond":
					tip_col = Color(0.95, 0.35, 0.35)
		_ball(dyn, tip, 1.6, _mat(tip_col, true), L_MAIN)
		var side := "caudad" if sag_ref.angle > 0.5 else ("cranial" if sag_ref.angle < -0.5 else "perpendicular")
		var lat_txt := ""
		if absf(sag_ref.lat) > 0.5:
			lat_txt = ", %d deg to the %s" % [int(round(absf(sag_ref.lat))), "patient's left" if sag_ref.lat > 0.0 else "patient's right"]
		_label(dyn, "%d deg %s%s" % [int(round(absf(sag_ref.angle))), side, lat_txt], hub + Vector3(4, 6, 0), Color(0.9, 0.9, 1.0), 24)

	# Bronchoscope: sits at the ETT tip looking towards the carina, anterior wall at the top of the image
	var cam_pos := _p(0, ec, ett_tip - 3.0)
	scope_cam.position = cam_pos
	scope_cam.look_at(_p(0, Da + 7.0, ett_tip + 30.0), Vector3(0, 0, 1))
	if sag_ref.needle_visible and not tr.is_empty() and tr.get("crossed", false):
		var st := str(tr["state"])
		var ev := float(tr["entry"]["v"])
		if st == "in_wall":
			_ball(dyn, _p(float(tr["entry"].get("x", sag_ref.x_off)), model.lumen_u0() + 0.3, ev), 3.0, _mat(MUCOSA.darkened(0.15)), L_SCOPE)
			scope_caption.text = "Wall tenting"
		elif st == "lumen" or st == "posterior_wall" or st == "beyond":
			scope_caption.text = "Needle in the lumen"
