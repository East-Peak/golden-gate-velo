class_name Spring
extends RefCounted
## A critically damped spring: the value eases toward its target, starts gently, never overshoots,
## and is about 95 percent there after settle_s. Exact for any time step, so the frame rate does
## not change the motion. Works on float, Vector2 and Vector3. Every rider pose change goes
## through one of these, so nothing snaps.

const SETTLE_OMEGA := 4.744  # (1 + w t) e^(-w t) = 0.05 at w t = 4.744

var value: Variant
var velocity: Variant
var settle_s: float


func _init(initial: Variant, settle_s_: float) -> void:
	value = initial
	velocity = initial * 0.0
	settle_s = settle_s_


## Moves toward target over dt seconds and returns the new value. dt = 0 snaps (after a teleport).
func step(target: Variant, dt: float) -> Variant:
	if dt <= 0.0:
		value = target
		velocity = target * 0.0
		return value
	var omega := SETTLE_OMEGA / maxf(settle_s, 0.001)
	var offset: Variant = value - target
	var decay := exp(-omega * dt)
	var drive: Variant = (velocity + offset * omega) * dt
	value = target + (offset + drive) * decay
	velocity = (velocity - drive * omega) * decay
	return value
