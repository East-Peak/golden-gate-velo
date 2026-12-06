class_name RideTrace
extends RefCounted
## The evidence of a scripted ride across tile seams: every frame's time with the tile events of
## that frame, the tile crossings, and per tick the rider's height against the road surface's.
## Summaries (frames marked not counted, such as a screenshot's readback, are listed only): median,
## 99th percentile and worst frame, the worst frame within a window of each
## crossing, and the largest height step per tick near seams against the rest of the ride.

var _t := PackedFloat64Array()
var _ms := PackedFloat64Array()
var _ev: Array[String] = []
var _counted := PackedByteArray()  # 0 for a frame left out of the summaries (a screenshot readback, the setup)
var _crossings: Array = []  # [t, from, to]
var _h: Array = []  # [t, rider_y, surface_y, near_seam]


func frame(t: float, ms: float, counted: bool = true) -> void:
	_t.append(t)
	_ms.append(ms)
	_ev.append("")
	_counted.append(1 if counted else 0)


## Notes an event (tile load, unload) on the latest frame.
func event(_t_s: float, text: String) -> void:
	if _ev.is_empty():
		frame(_t_s, 0.0)
	var i := _ev.size() - 1
	_ev[i] = text if _ev[i] == "" else _ev[i] + "; " + text


func crossing(t: float, from: Vector2i, to: Vector2i) -> void:
	_crossings.append([t, from, to])


func crossings() -> Array:
	return _crossings


func height(t: float, rider_y: float, surface_y: float, near_seam: bool) -> void:
	_h.append([t, rider_y, surface_y, near_seam])


func frame_summary() -> Dictionary:
	var s := PackedFloat64Array()
	for i in _ms.size():
		if _counted[i] == 1:
			s.append(_ms[i])
	s.sort()
	if s.is_empty():
		return {"median_ms": 0.0, "p99_ms": 0.0, "worst_ms": 0.0, "frames": 0}
	return {"median_ms": s[s.size() / 2], "p99_ms": s[mini(int(s.size() * 0.99), s.size() - 1)], "worst_ms": s[s.size() - 1], "frames": s.size()}


## The worst frame within window_s of each crossing, in crossing order.
func worst_near_crossings(window_s: float) -> Array[float]:
	var out: Array[float] = []
	for c in _crossings:
		var worst := 0.0
		for i in _t.size():
			if _counted[i] == 1 and absf(_t[i] - c[0]) <= window_s:
				worst = maxf(worst, _ms[i])
		out.append(worst)
	return out


## Largest change of rider y from one tick to the next, near seams and elsewhere.
func height_summary() -> Dictionary:
	var seam := 0.0
	var mid := 0.0
	var seam_ticks := 0
	for i in range(1, _h.size()):
		var step := absf(_h[i][1] - _h[i - 1][1])
		if _h[i][3]:
			seam = maxf(seam, step)
			seam_ticks += 1
		else:
			mid = maxf(mid, step)
	return {"seam_step_m": seam, "mid_step_m": mid, "seam_ticks": seam_ticks, "ticks": _h.size()}


func frames_csv() -> String:
	var lines := PackedStringArray(["t_s,frame_ms,event"])
	for i in _t.size():
		lines.append("%.4f,%.3f,%s" % [_t[i], _ms[i], _ev[i] if _counted[i] == 1 else ("not counted" + ("; " + _ev[i] if _ev[i] != "" else ""))])
	return "\n".join(lines)


func height_csv() -> String:
	var lines := PackedStringArray(["t_s,rider_y,surface_y,near_seam"])
	for h in _h:
		lines.append("%.4f,%.4f,%.4f,%d" % [h[0], h[1], h[2], 1 if h[3] else 0])
	return "\n".join(lines)
