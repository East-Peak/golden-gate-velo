class_name BikeInput
extends RefCounted
## One tick of what the rider asks of the bike. The bike takes watts, not keys.

var watts: float = 0.0
var brake: float = 0.0  # 0..1
var steer: float = 0.0  # -1 left .. +1 right


static func make(watts_: float, brake_: float = 0.0, steer_: float = 0.0) -> BikeInput:
	var i := BikeInput.new()
	i.watts = watts_
	i.brake = brake_
	i.steer = steer_
	return i
