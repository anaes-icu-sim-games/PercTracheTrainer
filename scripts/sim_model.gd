extends RefCounted
## Geometry and rules for the spatial simulator. Pure logic, no drawing.
## v = distance along the trachea from the lower border of the cricoid (positive = towards the carina).
## u = depth from the skin surface (positive = towards the back).
## Angle: 0 = perpendicular to the skin, positive = tilted towards the feet (caudad).

var P: Dictionary = {}
var pat: Dictionary = {}
var Da := 15.0       # skin to outer surface of the anterior tracheal wall
var wall := 2.0
var lumen := 18.0
var post := 2.0

func setup(params: Dictionary, patient: Dictionary) -> void:
	P = params
	pat = patient
	Da = float(patient["Da"])
	wall = float(P["wall"])
	lumen = float(P["lumen_ap"])
	post = float(P["post_wall"])

func f(key: String) -> float:
	return float(P[key])

func n_rings() -> int:
	return int(P["n_rings"])

func ring_start(k: int) -> float:
	return f("ring0") + f("pitch") * float(k - 1)

func ring_end(k: int) -> float:
	return ring_start(k) + f("ring_thick")

func gap_center(k: int) -> float:
	## Centre of the interspace between ring k and ring k+1.
	return ring_end(k) + (f("pitch") - f("ring_thick")) * 0.5

func lumen_u0() -> float:
	return Da + wall

func lumen_u1() -> float:
	return Da + wall + lumen

func classify(v: float) -> Dictionary:
	## What lies at tracheal level v. Returns zone, label, k and a rating.
	if v < 0.0:
		return {"zone": "cricoid", "label": "through the cricoid cartilage", "k": 0, "rating": "dangerous"}
	if v < f("ring0"):
		return {"zone": "membrane", "label": "above ring 1 (cricotracheal membrane)", "k": 0, "rating": "too_high"}
	var best_k := 1
	var best_d := 1.0e9
	for k in range(1, n_rings()):
		var d := absf(v - gap_center(k))
		if d < best_d:
			best_d = d
			best_k = k
	if best_d <= f("gap_window"):
		return {"zone": "interspace", "label": "between rings %d and %d" % [best_k, best_k + 1], "k": best_k, "rating": rate_interspace(best_k)}
	var r := clampi(int(floor((v - f("ring0")) / f("pitch"))) + 1, 1, n_rings())
	return {"zone": "ring", "label": "through ring %d (cartilage)" % r, "k": r, "rating": "ring"}

func rate_interspace(k: int) -> String:
	# UK practice: between the 2nd and 3rd, or 3rd and 4th, rings. Ring 1-2 is higher than
	# recommended (close to the cricoid); 4-5 is lower than recommended.
	match k:
		1:
			return "high"
		2, 3:
			return "ideal"
		4:
			return "low"
	return "too_low"

func nearest_interspace(v: float) -> Dictionary:
	var best_k := 1
	var best_d := 1.0e9
	for k in range(1, n_rings()):
		var d := absf(v - gap_center(k))
		if d < best_d:
			best_d = d
			best_k = k
	return {"k": best_k, "dist": best_d}

func midline_rating(x: float) -> String:
	var ax := absf(x)
	if ax <= f("midline_ok"):
		return "ok"
	if ax <= f("midline_bad"):
		return "slightly_off"
	return "off"

func hazards() -> Array:
	return pat["hazards"]

func half_width() -> float:
	## Half the outer width of the trachea (mm).
	return float(P.get("trachea_halfwidth", 13.6))

func trace(v_e: float, x_off: float, angle_deg: float, depth: float, ett_tip: float, dissected: bool, lat_deg: float = 0.0) -> Dictionary:
	## Follow the needle from the skin to the given depth and record what it passes through.
	## angle_deg tilts it towards the feet; lat_deg tilts it sideways (+ = towards +x).
	var th := deg_to_rad(angle_deg)
	var la := deg_to_rad(lat_deg)
	var dir_u := cos(th) * cos(la)
	var dir_v := sin(th) * cos(la)
	var dir_x := sin(la)
	var x := x_off
	var half := half_width()
	var ett_r := (f("ett_u1") - f("ett_u0")) * 0.5
	var ev := {}
	var entry := {}
	var crossed := false
	var u := 0.0
	var v := v_e
	var d := 0.0
	var lateral_wall := false
	while d <= depth + 0.001:
		u = d * dir_u
		v = v_e + d * dir_v
		x = x_off + d * dir_x
		for h in hazards():
			if str(h["type"]) == "isthmus" and dissected:
				continue
			if u >= float(h["u0"]) and u <= float(h["u1"]) and v >= float(h["v0"]) and v <= float(h["v1"]) and x >= float(h["x0"]) and x <= float(h["x1"]):
				ev["hazard_" + str(h["type"])] = str(h["label"])
		if not crossed and u >= Da:
			if absf(x) <= half - 1.5:
				crossed = true
				entry = classify(v)
				entry["v"] = v
				entry["x"] = x
				if str(entry["zone"]) == "cricoid" or str(entry["zone"]) == "membrane" or str(entry["zone"]) == "ring":
					ev["entry_" + str(entry["zone"])] = str(entry["label"])
			elif u < lumen_u1():
				ev["paratracheal"] = "The needle has passed beside the trachea (paratracheal), not into it: it is too far to the side. Risk to the recurrent laryngeal nerve, thyroid lobe and great vessels."
		if crossed:
			if u > lumen_u0() and u < lumen_u1():
				if u > lumen_u0() + f("ett_u0") and u < lumen_u0() + f("ett_u1") and absf(x) < ett_r and v < ett_tip:
					ev["ett_impaled"] = "Needle has passed through the endotracheal tube"
				if absf(x) >= half - wall:
					lateral_wall = true
					ev["lateral_wall"] = "Needle tip has reached the side wall of the trachea: the needle is angled too far sideways"
			if u >= lumen_u1():
				ev["posterior_wall"] = "Needle tip has reached the posterior (membranous) wall"
			if u >= lumen_u1() + post:
				ev["oesophagus"] = "Needle has passed through the posterior wall towards the oesophagus"
		d += 0.5
	var state := "soft_tissue"
	if crossed:
		if u >= lumen_u1() + post:
			state = "beyond"
		elif u >= lumen_u1():
			state = "posterior_wall"
		elif u > lumen_u0():
			state = "lateral_wall" if absf(x) >= half - wall else "lumen"
		else:
			state = "in_wall"
	return {"events": ev, "entry": entry, "state": state, "tip_u": u, "tip_v": v, "tip_x": x, "crossed": crossed}

func aspirate(tr: Dictionary) -> Dictionary:
	var s := str(tr["state"])
	if s == "lumen" or s == "lateral_wall":
		var txt := "Free bubbles of air. The tip is in an airway."
		if tr["events"].has("ett_impaled"):
			txt += " But air also comes from inside the ETT if the needle has passed through it: check the tip position on the bronchoscope."
		else:
			txt += " Confirm the tip in the lumen on the bronchoscope."
		return {"air": true, "text": txt}
	if s == "in_wall":
		return {"air": false, "text": "No air yet. The tip is resisting in the wall."}
	if s == "soft_tissue":
		return {"air": false, "text": "No air. The tip is still in the soft tissues."}
	return {"air": false, "text": "No air. Resistance felt. Stop and pull back."}

func track_depth_to_mark(angle_deg: float, frac: float) -> float:
	## Needle-axis distance at which the dilator tip sits at a fraction of the way across the lumen.
	return (lumen_u0() + lumen * frac) / maxf(cos(deg_to_rad(angle_deg)), 0.2)

func dilator_state(d: float, angle_deg: float) -> String:
	var u := d * cos(deg_to_rad(angle_deg))
	if u < Da:
		return "outside"
	if u < lumen_u0():
		return "wall"
	if u < lumen_u1():
		return "lumen"
	return "posterior"

# ------------------------------------------------------------------ Blue Rhino dilator
## The dilator is a rigid, curved, tapered horn. In its own frame it has a straight shaft and a
## curved distal part (radius curve_radius, bending through curve_deg) that bends towards the feet.
## s = distance along the dilator from the tip. The learner controls:
##   handle angle (deg): direction of the straight shaft, 0 = perpendicular to the skin,
##                       positive = hub lowered towards the head so the tip heads caudad
##   advance d (mm):     how much of the dilator, from the tip, has passed through the stoma
## The point s = d sits at the stoma (outer surface of the anterior wall at the puncture level).

func dil(key: String) -> float:
	return float(P["dilator"][key])

func dilator_length() -> float:
	return dil("length")

func dilator_od_mm(s: float) -> float:
	## Outer diameter at distance s from the tip (Fr / 3 = mm).
	var t := clampf(s / dil("taper_len"), 0.0, 1.0)
	return lerpf(dil("tip_fr"), dil("max_fr"), t) / 3.0

func dilator_s_for_fr(fr: float) -> float:
	## Distance from the tip at which the dilator reaches the given size.
	return clampf((fr - dil("tip_fr")) / (dil("max_fr") - dil("tip_fr")), 0.0, 1.0) * dil("taper_len")

func _dil_local(s: float) -> Vector2:
	## Centre line in the dilator frame: junction of curve and shaft at the origin, shaft along -x.
	var lc := dil("curve_radius") * deg_to_rad(dil("curve_deg"))
	if s >= lc:
		return Vector2(-(s - lc), 0.0)
	var phi := (lc - s) / dil("curve_radius")
	return Vector2(dil("curve_radius") * sin(phi), dil("curve_radius") * (1.0 - cos(phi)))

func dilator_points(handle_deg: float, d: float, entry_v: float, step: float = 1.0) -> Array:
	## [{s, u, v, r}] from the tip to the hub, placed so that s = d is at the stoma.
	var a := deg_to_rad(handle_deg)
	var stoma := Vector2(Da, entry_v)
	var anchor := _dil_local(d).rotated(a)
	var out: Array = []
	var s := 0.0
	var L := dilator_length()
	while s <= L + 0.001:
		var w: Vector2 = _dil_local(s).rotated(a) - anchor + stoma
		out.append({"s": s, "u": w.x, "v": w.y, "r": dilator_od_mm(s) * 0.5})
		s += step
	return out

func dilator_eval(handle_deg: float, d: float, entry_v: float) -> Dictionary:
	## What the dilator is doing: stoma size and contact with the walls.
	var pts := dilator_points(handle_deg, d, entry_v, 0.5)
	var u0 := lumen_u0()
	var u1 := lumen_u1()
	var post_contact := false
	var post_push := false
	var ant_wall := false
	var max_depth := 0.0
	for p in pts:
		var s: float = p["s"]
		if s > d - 3.0:
			break  # only the part already inside, away from the stoma itself
		var deep: float = float(p["u"]) + float(p["r"])
		max_depth = maxf(max_depth, deep)
		if deep >= u1:
			post_contact = true
		if deep >= u1 + 1.0:
			post_push = true
		if s < d - 6.0 and float(p["u"]) < u0:
			ant_wall = true  # running in the anterior wall or pretracheal tissue, not the lumen
	var tip: Dictionary = pts[0]
	var heading := "caudad"
	if pts.size() > 2:
		var dv: float = float(pts[0]["v"]) - float(pts[2]["v"])
		var du: float = float(pts[0]["u"]) - float(pts[2]["u"])
		if dv < 0.0 and absf(dv) > absf(du) * 0.3:
			heading = "cranial"
		elif absf(du) > absf(dv):
			heading = "posterior"
	return {
		"stoma_fr": dilator_od_mm(d) * 3.0,
		"post_contact": post_contact,
		"post_push": post_push,
		"ant_wall": ant_wall,
		"tip_u": float(tip["u"]),
		"tip_v": float(tip["v"]),
		"heading": heading,
		"inside": d > 1.0,
	}

func wire_through(pts: Array, beyond: float = 35.0, outside: float = 30.0) -> Array:
	## (u, v) points of the wire inside a dilator: out of the hub, along its centre line, and on past
	## the tip, bending gently (radius 8 mm) to run down the trachea towards the carina.
	var out: Array = []
	var n := pts.size()
	var h0 := Vector2(float(pts[n - 1]["u"]), float(pts[n - 1]["v"]))
	var h1 := Vector2(float(pts[n - 2]["u"]), float(pts[n - 2]["v"]))
	out.append(h0 + (h0 - h1).normalized() * outside)
	for i in range(n - 1, -1, -1):
		out.append(Vector2(float(pts[i]["u"]), float(pts[i]["v"])))
	var p := Vector2(float(pts[0]["u"]), float(pts[0]["v"]))
	var dir := (p - Vector2(float(pts[1]["u"]), float(pts[1]["v"]))).normalized()
	var ang := atan2(dir.y, dir.x)
	var target := maxf(PI * 0.5, ang)
	var travelled := 0.0
	while travelled < beyond:
		if ang < target:
			ang = minf(ang + 1.0 / 8.0, target)
		p += Vector2(cos(ang), sin(ang))
		out.append(p)
		travelled += 1.0
	return out

# ------------------------------------------------------------------ tracheostomy tube insertion
## The tube, loaded on its loading dilator, is a rigid curved body like the Blue Rhino:
## from the tip: loading dilator protruding beyond the tube, the tube's straight distal limb,
## a curve (curve_radius, curve_deg) and the proximal limb up to the flange. The proximal limb is
## Da + 1 mm long so that, when seated, the curve starts at the anterior wall and the distal limb
## lies along the middle of the trachea (an extended-length tube in a deep neck).
## The learner controls the tube angle (deg, direction of the proximal limb; 0 = perpendicular to
## the skin, negative = hub tilted towards the feet so the tip points into the trachea) and the
## advance d (mm of the body, from the tip, that has passed through the stoma).

func tt(key: String) -> float:
	return float(P["trach_tube"][key])

func trach_parts() -> Dictionary:
	var ld := tt("loader_protrusion")
	var sc1 := ld + tt("distal_length")
	var sc2 := sc1 + tt("curve_radius") * deg_to_rad(tt("curve_deg"))
	var total := sc2 + Da + 1.0
	return {"ld": ld, "sc1": sc1, "sc2": sc2, "total": total, "seat": total - Da}

func _trach_local(s: float, parts: Dictionary) -> Vector2:
	var r := tt("curve_radius")
	var beta := deg_to_rad(tt("curve_deg"))
	var sc1: float = parts["sc1"]
	var sc2: float = parts["sc2"]
	if s >= sc2:
		return Vector2(-(s - sc2), 0.0)
	if s >= sc1:
		var phi := (sc2 - s) / r
		return Vector2(r * sin(phi), r * (1.0 - cos(phi)))
	var e := Vector2(r * sin(beta), r * (1.0 - cos(beta)))
	return e + Vector2(cos(beta), sin(beta)) * (sc1 - s)

func trach_radius(s: float) -> float:
	var ld := tt("loader_protrusion")
	if s < ld:
		return lerpf(2.0, tt("od_mm") * 0.5 - 1.3, s / ld)  # tapered loading dilator tip
	return tt("od_mm") * 0.5

func trach_ins_points(angle_deg: float, d: float, entry_v: float, step: float = 1.0) -> Array:
	## [{s, u, v, r}] from the loading-dilator tip to the flange, placed so s = d is at the stoma.
	var parts := trach_parts()
	var a := deg_to_rad(angle_deg)
	var anchor := _trach_local(d, parts).rotated(a)
	var stoma := Vector2(Da, entry_v)
	var out: Array = []
	var s := 0.0
	var total: float = parts["total"]
	while s <= total + 0.001:
		var w: Vector2 = _trach_local(s, parts).rotated(a) - anchor + stoma
		out.append({"s": s, "u": w.x, "v": w.y, "r": trach_radius(s)})
		s += step
	return out
