class_name FrameStats
extends RefCounted
## Frame times to the two numbers that matter for smoothness: average fps and the 1% low (the
## average rate of the slowest 1 percent of frames).

var _times: PackedFloat64Array = PackedFloat64Array()


func add(seconds: float) -> void:
	_times.append(seconds)


func count() -> int:
	return _times.size()


func average_fps() -> float:
	var total := 0.0
	for t in _times:
		total += t
	return _times.size() / total if total > 0.0 else 0.0


func one_percent_low_fps() -> float:
	if _times.is_empty():
		return 0.0
	var sorted := _times.duplicate()
	sorted.sort()
	var n := maxi(ceili(sorted.size() * 0.01), 1)
	var sum := 0.0
	for i in n:
		sum += sorted[sorted.size() - 1 - i]
	return n / sum


## The rate of the middle frame (half the frames are quicker).
func median_fps() -> float:
	if _times.is_empty():
		return 0.0
	var sorted := _times.duplicate()
	sorted.sort()
	return 1.0 / sorted[sorted.size() / 2]
