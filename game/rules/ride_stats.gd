class_name RideStats
extends RefCounted
## What a scripted ride measured: speeds, the slowest climbing speed, and the worst distance past a
## road's edge. Fed one sample per tick; judges whether the ride passed.

const CLIMB_GRADE := 0.04
const OFF_ROAD_TOLERANCE_M := 0.3  # the body radius: the bike counts as on the road while its wheels touch it

var top_speed: float = 0.0
var slowest_climb: float = INF
var worst_off: float = 0.0  # distance from the centerline at the worst point
var worst_half_width: float = 0.0  # that road's half-width there
var _worst_excess: float = -INF
var _speed_sum: float = 0.0
var _count: int = 0


func sample(speed: float, grade: float, off: float, half_width: float, count_climb: bool) -> void:
	top_speed = maxf(top_speed, speed)
	_speed_sum += speed
	_count += 1
	if count_climb and grade >= CLIMB_GRADE:
		slowest_climb = minf(slowest_climb, speed)
	if off - half_width > _worst_excess:
		_worst_excess = off - half_width
		worst_off = off
		worst_half_width = half_width


func average_speed() -> float:
	return _speed_sum / maxf(_count, 1)


## Human-readable reasons the ride failed; empty when it passed.
func problems(respawns: int, finished: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if respawns > 0:
		out.append("respawned %d times" % respawns)
	if _worst_excess > OFF_ROAD_TOLERANCE_M:
		out.append("off the road by %.1f m" % _worst_excess)
	if not finished:
		out.append("no lap")
	return out
