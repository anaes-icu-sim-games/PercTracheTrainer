extends "res://scripts/monitor.gd"
## The same simulated monitor with the numbers sized and placed for a phone.

func _ready() -> void:
	super()
	custom_minimum_size = Vector2(0, 128)

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.04))
	var alarm: bool = shown["spo2"] < 90.0 or shown["hr"] > 130.0 or shown["hr"] < 45.0 or (shown["etco2"] < 0.5)
	if alarm and fmod(t, 1.0) < 0.5:
		draw_rect(Rect2(0, 0, w, h), Color(0.9, 0.1, 0.1), false, 4.0)
	var pleth_col := Color(0.3, 0.9, 0.95)
	var co2_col := Color(0.95, 0.85, 0.3)
	var x0 := 10.0
	var wave_w := w * 0.40
	var half := h * 0.5
	draw_string(font, Vector2(x0, 17), "PLETH", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, pleth_col)
	_trace(pleth, x0, 21.0, wave_w, half - 25.0, 1.0, pleth_col)
	draw_string(font, Vector2(x0, half + 13.0), "CO2 kPa", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, co2_col)
	var top := half + 17.0
	var ch := half - 24.0
	draw_line(Vector2(x0, top + ch), Vector2(x0 + wave_w, top + ch), Color(co2_col, 0.25), 1.0)
	var y5 := top + ch - 5.0 / CO2_SCALE_KPA * ch
	draw_dashed_line(Vector2(x0, y5), Vector2(x0 + wave_w, y5), Color(co2_col, 0.25), 1.0, 4.0)
	draw_string(font, Vector2(x0 + wave_w + 3.0, y5 + 4.0), "5", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(co2_col, 0.6))
	_trace(capno, x0, top, wave_w, ch, CO2_SCALE_KPA, co2_col)

	var xv := x0 + wave_w + 18.0
	var cw := (w - xv - 4.0) / 5.0
	var flat: bool = shown["etco2"] < 0.1
	_value(font, xv, 0.0, "SpO2 %", str(int(round(shown["spo2"]))), Color(0.95, 0.35, 0.35) if shown["spo2"] < 90.0 else pleth_col)
	_value(font, xv + cw * 1.35, 0.0, "HR", str(int(round(shown["hr"]))), Color(0.4, 0.95, 0.5))
	_value(font, xv + cw * 2.85, 0.0, "BP", "%d/%d" % [int(round(shown["sbp"])), int(round(shown["dbp"]))], Color(0.95, 0.95, 0.95), 18)
	_value(font, xv, half, "EtCO2 kPa", "--" if flat else "%.1f" % shown["etco2"], co2_col)
	_value(font, xv + cw * 2.0, half, "RR", "--" if flat or shown["rr"] < 0.5 else str(int(round(shown["rr"]))), Color(0.85, 0.85, 0.95))

func _value(font: Font, x: float, y: float, name_text: String, value_text: String, col: Color, px: int = 27) -> void:
	draw_string(font, Vector2(x, y + 17.0), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	draw_string(font, Vector2(x, y + 45.0), value_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
