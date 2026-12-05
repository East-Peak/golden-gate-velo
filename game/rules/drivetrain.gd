class_name Drivetrain
extends RefCounted
## Automatic gearing, only so the legs read right: pick the lowest-effort gear that keeps cadence at
## or under the target, like a rider shifting up as speed builds.

const WHEEL_CIRCUMFERENCE_M := 2.1
const WHEEL_RADIUS_M := 0.34
const GEAR_RATIOS: Array[float] = [1.0, 1.2, 1.4, 1.6, 1.9, 2.2, 2.5, 2.9, 3.3, 3.7, 4.1, 4.5]
const SLACK := 1.1  # cadence may exceed the target by this factor before shifting up


static func cadence_rpm(speed: float, target_rpm: float) -> float:
	var wheel_rpm := speed / WHEEL_CIRCUMFERENCE_M * 60.0
	for ratio in GEAR_RATIOS:
		if wheel_rpm / ratio <= target_rpm * SLACK:
			return wheel_rpm / ratio
	return wheel_rpm / GEAR_RATIOS[-1]
