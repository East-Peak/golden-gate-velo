class_name Lane
extends RefCounted
## Where a rider is put down on a road: the middle of the right-hand lane, as on a US road.
## Headings follow the data convention: 0 is north (-z), 90 degrees is east (+x).

## Roads narrower than this are one lane or a path; the rider keeps the center.
const MIN_TWO_LANE_HALF_WIDTH_M := 2.5


static func right_lane_point(x: float, z: float, heading: float, half_width: float) -> Vector2:
	if half_width < MIN_TWO_LANE_HALF_WIDTH_M:
		return Vector2(x, z)
	var right := Vector2(cos(heading), sin(heading))
	return Vector2(x, z) + right * half_width * 0.5
