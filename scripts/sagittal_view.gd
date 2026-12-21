extends Control
## Cutaway side view of the neck and trachea, plus a schematic bronchoscope inset.
## Patient's front is on the left. u = depth from skin, v = distance down the trachea from the cricoid.

const V_MIN := -32.0
const V_MAX := 58.0
const X0 := 150.0

var model = null  # SimModel instance
var patient: Dictionary = {}
var v_e := 11.0
var x_off := 0.0
var lat := 0.0     # sideways needle angle (deg)
var inst_x := 0.0  # sideways position of the instruments after the puncture
var incision := ""  # skin incision made so far (drawn in the 3D view)
var site_v := 11.0  # skin mark level
var angle := 0.0
var depth := 0.0
var needle_visible := true
var ett_shown := true
var ett_tip := 40.0
var ett_cuff := true  # ETT cuff inflated
var dissected := false
var us_used := false
var cutaway := true
var tr: Dictionary = {}
var instruments: Array = []
var s := 5.0

func _ready() -> void:
	custom_minimum_size = Vector2(560, 520)

func _layout() -> void:
	s = (size.y - 20.0) / (V_MAX - V_MIN)

func P(u: float, v: float) -> Vector2:
	return Vector2(X0 + u * s, 10.0 + (v - V_MIN) * s)

func _rect(u0: float, u1: float, v0: float, v1: float, col: Color) -> void:
	draw_rect(Rect2(P(u0, v0), Vector2((u1 - u0) * s, (v1 - v0) * s)), col)

func _text(u: float, v: float, t: String, size_px: int, col: Color) -> void:
	draw_string(ThemeDB.fallback_font, P(u, v), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)

func _draw() -> void:
	if model == null:
		return
	_layout()
	var Da: float = model.Da
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.12, 0.15))

	if cutaway:
		_draw_anatomy(Da)
	else:
		_rect(0.0, 1.5, V_MIN, V_MAX, Color(0.86, 0.69, 0.58))
		_text(4.0, V_MIN + 4.0, "Cutaway hidden: use the bronchoscope view", 14, Color(0.7, 0.75, 0.8))

	for inst in instruments:
		_draw_instrument(inst)
	if needle_visible:
		_draw_needle()
	_draw_scope_inset()

func _draw_anatomy(Da: float) -> void:
	var u0: float = model.lumen_u0()
	var u1: float = model.lumen_u1()
	var wall: float = model.wall
	var post: float = model.post
	# Soft tissue in front of the trachea
	_rect(1.5, Da, V_MIN, V_MAX, Color(0.93, 0.80, 0.62, 0.55))
	_rect(0.0, 1.5, V_MIN, V_MAX, Color(0.86, 0.69, 0.58))
	_text(-4.0, V_MIN + 3.0, "skin", 12, Color(0.8, 0.7, 0.6))
	# Hazards are only drawn once the learner has used ultrasound
	if us_used:
		for h in model.hazards():
			if str(h["type"]) == "isthmus" and dissected:
				continue
			var c: Array = h["color"]
			_rect(float(h["u0"]), float(h["u1"]), float(h["v0"]), float(h["v1"]), Color(c[0], c[1], c[2], c[3]))
			_text(float(h["u0"]) + 0.5, float(h["v0"]) - 0.8, str(h["label"]), 11, Color(1, 1, 1))
	# Anterior tracheal wall: membrane with cartilage rings
	_rect(Da, u0, 0.0, V_MAX, Color(0.80, 0.55, 0.50))
	for k in range(1, model.n_rings() + 1):
		var rs: float = model.ring_start(k)
		if rs > V_MAX:
			break
		_rect(Da, u0, rs, model.ring_end(k), Color(0.97, 0.94, 0.80))
	_rect(Da, u0 + 1.5, model.f("cricoid_top"), 0.0, Color(0.92, 0.88, 0.72))
	_rect(u1 - 1.0, u1 + post + 3.0, -25.0, 0.0, Color(0.92, 0.88, 0.72))
	_text(Da - 7.0, model.f("cricoid_top") - 1.0, "cricoid", 11, Color(0.9, 0.88, 0.75))
	# Lumen, posterior wall, oesophagus
	_rect(u0, u1, V_MIN, V_MAX, Color(0.07, 0.09, 0.14))
	_rect(u1, u1 + post, V_MIN, V_MAX, Color(0.72, 0.42, 0.42))
	_rect(u1 + post, u1 + post + model.f("oesophagus_depth"), V_MIN, V_MAX, Color(0.55, 0.30, 0.32, 0.8))
	_text(u1 + post + 1.0, V_MAX - 2.0, "oesophagus", 12, Color(0.95, 0.8, 0.8))
	_text(u0 + 1.0, V_MAX - 2.0, "airway", 12, Color(0.6, 0.7, 0.8))
	# Vocal cords marker
	var cv: float = model.f("cords_v")
	draw_line(P(u0, cv), P(u0 + 5.0, cv), Color(0.9, 0.5, 0.5), 3.0)
	draw_line(P(u1, cv), P(u1 - 5.0, cv), Color(0.9, 0.5, 0.5), 3.0)
	_text(u0 - 11.0, cv + 1.0, "cords", 11, Color(0.9, 0.6, 0.6))
	# Ring numbers on the left of the wall
	for k in range(1, 7):
		_text(Da - 5.0, model.ring_start(k) + 3.2, str(k), 11, Color(0.9, 0.9, 0.8))
	# Endotracheal tube
	if ett_shown:
		var e0: float = u0 + model.f("ett_u0")
		var e1: float = u0 + model.f("ett_u1")
		_rect(e0, e1, V_MIN, ett_tip, Color(0.70, 0.88, 1.0, 0.85))
		_rect(e0 - 1.5, e1 + 1.0, ett_tip - 26.0, ett_tip - 2.0, Color(0.35, 0.65, 0.95, 0.55))
		_text(e0, minf(ett_tip + 3.0, V_MAX - 1.0), "ETT", 12, Color(0.8, 0.95, 1.0))

func _dir() -> Vector2:
	## Needle direction projected on the sagittal plane (shorter when angled sideways).
	var th := deg_to_rad(angle)
	var cl := cos(deg_to_rad(lat))
	return Vector2(cos(th) * cl, sin(th) * cl)

func _draw_instrument(inst: Dictionary) -> void:
	if str(inst.get("type", "")) == "dilator":
		_draw_dilator(inst)
		return
	if str(inst.get("type", "")) == "trach":
		_draw_trach(inst)
		return
	var th := deg_to_rad(float(inst["angle"]))
	var dirv := Vector2(cos(th), sin(th))
	var v_start: float = float(inst["v_e"])
	var d: float = float(inst["depth"])
	var pts := PackedVector2Array()
	pts.append(P(-25.0 * dirv.x, v_start - 25.0 * dirv.y))
	if inst.get("curve", false):
		# Leaves the cannula just inside the anterior wall, then bends smoothly towards the carina
		var u0: float = model.lumen_u0() + 3.0
		var p := Vector2(u0, v_start + u0 / maxf(dirv.x, 0.2) * dirv.y)
		pts.append(P(p.x, p.y))
		var ang := th
		var target := maxf(PI * 0.5, th) if th >= 0.0 else -PI * 0.5
		var travelled := 0.0
		while travelled < float(inst["curve_len"]):
			if ang < target:
				ang = minf(ang + 1.0 / 8.0, target)
			elif ang > target:
				ang = maxf(ang - 1.0 / 8.0, target)
			p += Vector2(cos(ang), sin(ang))
			pts.append(P(p.x, p.y))
			travelled += 1.0
	else:
		pts.append(P(d * dirv.x, v_start + d * dirv.y))
	var col: Color = inst["color"]
	draw_polyline(pts, col, maxf(float(inst["width"]) * s, 2.0))

func _draw_dilator(inst: Dictionary) -> void:
	## Curved, tapered dilator from sim_model.dilator_points, with the black skin-level mark.
	var pts: Array = inst["pts"]
	var col: Color = inst["color"]
	for i in range(pts.size() - 1):
		var a: Dictionary = pts[i]
		var b: Dictionary = pts[i + 1]
		draw_line(P(float(a["u"]), float(a["v"])), P(float(b["u"]), float(b["v"])), col, maxf(float(a["r"]) * 2.0 * s, 2.0))
	var wp: Array = model.wire_through(pts)
	var wpx := PackedVector2Array()
	for q in wp:
		wpx.append(P(q.x, q.y))
	draw_polyline(wpx, Color(0.95, 0.95, 0.6), 2.0)
	var ms: float = inst["mark_s"]
	for i in range(1, pts.size() - 1):
		if float(pts[i]["s"]) >= ms:
			var p0: Dictionary = pts[i - 1]
			var p1: Dictionary = pts[i + 1]
			var t := (P(float(p1["u"]), float(p1["v"])) - P(float(p0["u"]), float(p0["v"]))).normalized()
			var nrm := Vector2(-t.y, t.x) * float(pts[i]["r"]) * s
			var c := P(float(pts[i]["u"]), float(pts[i]["v"]))
			draw_line(c - nrm, c + nrm, Color(0.05, 0.05, 0.08), 3.0)
			break

func _draw_trach(inst: Dictionary) -> void:
	## Tracheostomy tube: curved shaft, cuff, flange; loading dilator and wire while inserting.
	var pts: Array = inst["pts"]
	if pts.size() < 3:
		return
	var w: float = float(inst["od"]) * s
	var line := PackedVector2Array()
	for q in pts:
		line.append(P(q.x, q.y))
	draw_polyline(line, Color(0.85, 0.92, 1.0, 0.75), w)
	draw_polyline(line, Color(0.10, 0.12, 0.15, 0.6), maxf(w - 2.8 * s, 1.0))
	var loader: Array = inst.get("loader", [])
	for i in range(loader.size() - 1):
		draw_line(P(float(loader[i]["u"]), float(loader[i]["v"])), P(float(loader[i + 1]["u"]), float(loader[i + 1]["v"])), Color(0.82, 0.88, 0.95), maxf(float(loader[i]["r"]) * 2.0 * s, 2.0))
	var wire: Array = inst.get("wire", [])
	if wire.size() > 1:
		var wl := PackedVector2Array()
		for q in wire:
			wl.append(P(q.x, q.y))
		draw_polyline(wl, Color(0.95, 0.95, 0.6), 2.0)
	if inst.get("cuff_inflated", true):
		var n := pts.size()
		var ci: int = maxi(n - 1 - int(float(inst["cuff_len"]) * 0.5 + 3.0), 1)
		draw_circle(P(pts[ci].x, pts[ci].y), float(inst["cuff_d"]) * 0.5 * s, Color(0.9, 0.95, 1.0, 0.25))
	var f0: Vector2 = P(pts[0].x, pts[0].y)
	var dir: Vector2 = (P(pts[0].x, pts[0].y) - P(pts[2].x, pts[2].y)).normalized()
	var perp := Vector2(-dir.y, dir.x)
	draw_line(f0 - perp * 10.0 * s, f0 + perp * 10.0 * s, Color(0.6, 0.75, 0.95), 3.0)
	draw_line(f0, f0 + dir * 18.0 * s, Color(0.12, 0.28, 0.72), 7.5 * s)

func _draw_needle() -> void:
	var dirv := _dir()
	var hub := P(-35.0 * dirv.x, v_e - 35.0 * dirv.y)
	var tip := P(depth * dirv.x, v_e + depth * dirv.y)
	# 0 degree reference
	draw_dashed_line(P(-30.0, v_e), P(Da_or(15.0) + 8.0, v_e), Color(1, 1, 1, 0.18), 1.0, 6.0)
	draw_line(hub, tip, Color(0.92, 0.93, 0.97), 3.0)
	draw_circle(hub, 6.0, Color(0.45, 0.65, 0.95))
	var col := Color(1, 1, 1)
	if not tr.is_empty():
		match str(tr["state"]):
			"lumen":
				col = Color(0.4, 0.95, 0.5)
			"in_wall":
				col = Color(0.95, 0.85, 0.3)
			"posterior_wall", "beyond":
				col = Color(0.95, 0.35, 0.35)
	draw_circle(tip, 4.0, col)
	var side := "caudad" if angle > 0.5 else ("cranial" if angle < -0.5 else "perpendicular")
	draw_string(ThemeDB.fallback_font, hub + Vector2(-70, -12), "%d deg %s" % [int(round(absf(angle))), side], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.9, 1.0))

func Da_or(default_value: float) -> float:
	if model == null:
		return default_value
	return float(model.Da)

func _draw_scope_inset() -> void:
	var r := 78.0
	var c := Vector2(size.x - r - 12.0, size.y - r - 12.0)
	draw_circle(c, r + 3.0, Color(0, 0, 0))
	draw_circle(c, r, Color(0.50, 0.20, 0.16))
	draw_string(ThemeDB.fallback_font, c + Vector2(-r, -r - 8.0), "Bronchoscope view", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.85, 0.9))
	# Anterior wall seen from inside: rings as horizontal bands. View covers v = 0 to 36 mm.
	var span := 36.0
	for k in range(1, model.n_rings() + 1):
		var y0: float = model.ring_start(k)
		if y0 > span:
			break
		var py: float = c.y - r + 6.0 + (y0 / span) * (2.0 * r - 12.0)
		var ph: float = model.f("ring_thick") / span * (2.0 * r - 12.0)
		var dy: float = absf(py + ph * 0.5 - c.y)
		if dy < r:
			var half := sqrt(r * r - dy * dy)
			draw_rect(Rect2(Vector2(c.x - half + 2.0, py), Vector2(2.0 * half - 4.0, ph)), Color(0.80, 0.50, 0.44))
	if tr.is_empty() or not tr.get("crossed", false):
		return
	var ev: float = float(tr["entry"]["v"])
	var py2: float = c.y - r + 6.0 + (ev / span) * (2.0 * r - 12.0)
	var px2: float = c.x + clampf(x_off, -12.0, 12.0) * 3.0
	var st := str(tr["state"])
	if st == "in_wall":
		draw_circle(Vector2(px2, py2), 10.0, Color(0.62, 0.30, 0.25, 0.9))
		draw_string(ThemeDB.fallback_font, Vector2(c.x - 30.0, c.y + r - 6.0), "wall tenting", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 0.8))
	elif st == "lumen" or st == "posterior_wall" or st == "beyond":
		draw_line(Vector2(px2, py2), Vector2(px2, c.y - r + 2.0), Color(0.9, 0.92, 0.97), 3.0)
		draw_circle(Vector2(px2, py2), 5.0, Color(1, 1, 1))
		draw_string(ThemeDB.fallback_font, Vector2(c.x - 40.0, c.y + r - 6.0), "needle in lumen", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 1.0, 0.8))
