class_name HazeAltitude
extends RefCounted
## The height haze lies in the low ground, so a viewpoint above it sees through it: the layer
## thins with the altitude of the eye and is gone at fade_m. A fade_m of 0 keeps it constant.


static func height_scale(eye_above_ground_m: float, fade_m: float) -> float:
	if fade_m <= 0.0:
		return 1.0
	return 1.0 - clampf(eye_above_ground_m / fade_m, 0.0, 1.0)
