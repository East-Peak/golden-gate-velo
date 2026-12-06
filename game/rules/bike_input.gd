class_name BikeInput
extends RefCounted
## One tick of what the rider asks of the bike. The bike takes watts, not keys. Steer is already
## shaped: keys give exactly -1, 0 or +1; a stick goes through shape_stick first.

enum Device { KEYS, STICK }

var watts: float = 0.0
var brake: float = 0.0  # 0..1
var steer: float = 0.0  # -1 left .. +1 right
var device: Device = Device.KEYS  # what the steer came from: keys are all-or-nothing, a stick is analog


static func make(watts_: float, brake_: float = 0.0, steer_: float = 0.0, device_: Device = Device.KEYS) -> BikeInput:
	var i := BikeInput.new()
	i.watts = watts_
	i.brake = brake_
	i.steer = steer_
	i.device = device_
	return i


## Raw stick (-1..1) to steer: a deadzone, then a power curve for fine control near center.
## Keys (exactly 0 or 1) come out unchanged.
static func shape_stick(raw: float, t: Tuning) -> float:
	var mag := absf(raw)
	if mag <= t.stick_deadzone:
		return 0.0
	var x := clampf((mag - t.stick_deadzone) / (1.0 - t.stick_deadzone), 0.0, 1.0)
	return signf(raw) * pow(x, t.stick_curve_exponent)


## The stick position that shape_stick turns into this steer (the autopilot asks like a stick).
static func stick_for(steer: float, t: Tuning) -> float:
	if steer == 0.0:
		return 0.0
	var x := pow(clampf(absf(steer), 0.0, 1.0), 1.0 / t.stick_curve_exponent)
	return signf(steer) * (t.stick_deadzone + x * (1.0 - t.stick_deadzone))
