extends Control
## Simple simulated patient monitor. Vitals drift smoothly towards target values.
## Two traces: SpO2 plethysmograph and a CO2 capnogram. EtCO2 is in kPa (1 kPa = 7.5 mmHg).
## Optional vital "rr" (breaths/min) sets the capnogram rate; it defaults to 14.
## Optional vital "obst" (0 to 1) sets the capnogram shape: 0 is the normal square wave, 1 is a
## severe obstructive "shark fin" (slow sloping upstroke and no plateau, as with clot or secretions
## narrowing the tube). A node without "obst" returns to the normal shape.

var target := {"spo2": 98.0, "hr": 80.0, "sbp": 120.0, "dbp": 70.0, "etco2": 5.0, "rr": 14.0, "obst": 0.0}
var shown := {"spo2": 98.0, "hr": 80.0, "sbp": 120.0, "dbp": 70.0, "etco2": 5.0, "rr": 14.0, "obst": 0.0}
const RATES := {"spo2": 2.5, "hr": 6.0, "sbp": 8.0, "dbp": 8.0, "etco2": 0.8, "rr": 4.0, "obst": 0.25}
const N := 240
const CO2_SCALE_KPA := 8.0   # top of the capnogram trace
const CO2_SAMPLE_S := 1.0 / 15.0  # capnogram sweeps slower than the pleth: N samples = 16 s

var t := 0.0
var breath_phase := 0.0
var co2_acc := 0.0
var pleth := PackedFloat32Array()
var capno := PackedFloat32Array()

func _ready() -> void:
	custom_minimum_size = Vector2(0, 250)
	pleth.resize(N)
	capno.resize(N)

func set_vitals(v: Dictionary, instant: bool = false) -> void:
	target["obst"] = 0.0
	for k in v:
		if target.has(k):
			target[k] = float(v[k])
	if instant:
		for k in target:
			shown[k] = target[k]

func _capno_shape(ph: float, obst: float) -> float:
	## One breath, 0..1 of the peak height: expiratory upstroke, alveolar plateau with a slight
	## upward slope, then a sharp fall at the start of inspiration and a zero baseline.
	## With obstruction the upstroke becomes a slow exponential rise with no flat plateau
	## (shark fin); the fall at inspiration stays steep.
	var top := 1.0
	if ph < 0.5:
		var normal := ph / 0.06 * 0.85 if ph < 0.06 else 0.85 + 0.15 * (ph - 0.06) / 0.44
		var tau := lerpf(0.05, 0.22, obst)
		var fin := (1.0 - exp(-ph / tau)) / (1.0 - exp(-0.5 / tau))
		return lerpf(normal, fin, clampf(obst * 1.5, 0.0, 1.0))
	if ph < 0.56:
		return top * (1.0 - (ph - 0.5) / 0.06)
	return 0.0

func _process(delta: float) -> void:
	t += delta
	for k in shown:
		shown[k] = move_toward(shown[k], target[k], delta * RATES[k])
	var hr: float = maxf(shown["hr"], 20.0)
	var phase := fmod(t * hr / 60.0, 1.0)
	var amp := clampf((shown["spo2"] - 60.0) / 40.0, 0.1, 1.0)
	var v := (exp(-pow((phase - 0.2) * 7.0, 2.0)) + 0.35 * exp(-pow((phase - 0.5) * 8.0, 2.0))) * amp
	for i in range(N - 1):
		pleth[i] = pleth[i + 1]
	pleth[N - 1] = v
	co2_acc += delta
	while co2_acc >= CO2_SAMPLE_S:
		co2_acc -= CO2_SAMPLE_S
		breath_phase = fmod(breath_phase + CO2_SAMPLE_S * maxf(shown["rr"], 0.0) / 60.0, 1.0)
		for i in range(N - 1):
			capno[i] = capno[i + 1]
		capno[N - 1] = shown["etco2"] * _capno_shape(breath_phase, shown["obst"])
	queue_redraw()

func _trace(arr: PackedFloat32Array, x0: float, y_top: float, w: float, h: float, scale: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(N):
		var x := x0 + w * float(i) / float(N - 1)
		var y := y_top + h - clampf(arr[i] / scale, 0.0, 1.0) * h
		pts.append(Vector2(x, y))
	draw_polyline(pts, col, 2.0)

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.04))
	var alarm: bool = shown["spo2"] < 90.0 or shown["hr"] > 130.0 or shown["hr"] < 45.0 or (shown["etco2"] < 0.5)
	if alarm and fmod(t, 1.0) < 0.5:
		draw_rect(Rect2(0, 0, w, h), Color(0.9, 0.1, 0.1), false, 4.0)

	# Waveforms on the left: pleth on top, capnogram below
	var wave_w := w * 0.45
	var x0 := 16.0
	var half := (h - 20.0) * 0.5
	var pleth_col := Color(0.3, 0.9, 0.95)
	var co2_col := Color(0.95, 0.85, 0.3)
	draw_string(font, Vector2(x0, 22), "PLETH", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, pleth_col)
	_trace(pleth, x0, 28.0, wave_w, half - 26.0, 1.0, pleth_col)
	var cy := 10.0 + half
	draw_string(font, Vector2(x0, cy + 14.0), "CO2  kPa", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, co2_col)
	var ch := half - 26.0
	var ctop := cy + 20.0
	# Faint scale lines at 0 and 5 kPa
	draw_line(Vector2(x0, ctop + ch), Vector2(x0 + wave_w, ctop + ch), Color(co2_col, 0.25), 1.0)
	var y5 := ctop + ch - 5.0 / CO2_SCALE_KPA * ch
	draw_dashed_line(Vector2(x0, y5), Vector2(x0 + wave_w, y5), Color(co2_col, 0.25), 1.0, 4.0)
	draw_string(font, Vector2(x0 + wave_w + 4.0, y5 + 4.0), "5", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(co2_col, 0.6))
	_trace(capno, x0, ctop, wave_w, ch, CO2_SCALE_KPA, co2_col)

	# Numeric values on the right
	var col_w := (w - wave_w - 50.0) / 4.0
	var xv := wave_w + 50.0
	var spo2_col := Color(0.95, 0.35, 0.35) if shown["spo2"] < 90.0 else pleth_col
	_value(font, xv, 28.0, "SpO2 %", str(int(round(shown["spo2"]))), spo2_col)
	_value(font, xv + col_w, 28.0, "HR", str(int(round(shown["hr"]))), Color(0.4, 0.95, 0.5))
	_value(font, xv + col_w * 2.0, 28.0, "BP", "%d/%d" % [int(round(shown["sbp"])), int(round(shown["dbp"]))], Color(0.95, 0.95, 0.95))
	var etco2_text := "--" if shown["etco2"] < 0.1 else "%.1f" % shown["etco2"]
	_value(font, xv, cy + 18.0, "EtCO2 kPa", etco2_text, co2_col)
	var rr_text := "--" if shown["etco2"] < 0.1 or shown["rr"] < 0.5 else str(int(round(shown["rr"])))
	_value(font, xv + col_w, cy + 18.0, "RR", rr_text, Color(0.85, 0.85, 0.95))

func _value(font: Font, x: float, y: float, name_text: String, value_text: String, col: Color) -> void:
	draw_string(font, Vector2(x, y), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
	draw_string(font, Vector2(x, y + 56.0), value_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 42, col)
