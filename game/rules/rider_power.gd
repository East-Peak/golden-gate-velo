class_name RiderPower
extends RefCounted
## The keyboard's pretend watts. Pedal holds a steady power that ramps up over a fraction of a
## second; sprint draws a reserve (W'-style, in joules) that refills whenever power is below the
## critical power. The bike only ever sees the watts this returns, so a smart trainer replaces
## this class and nothing else.

var power_w: float = 0.0
var reserve_j: float
var _tuning: Tuning
var _locked: bool = false
var _release_from_w: float = -1.0  # power when the current fall began; -1 when not falling


func _init(tuning: Tuning) -> void:
	_tuning = tuning
	reserve_j = capacity_j()


func capacity_j() -> float:
	return _tuning.sprint_reserve_kj * 1000.0


func reserve_fraction() -> float:
	return clampf(reserve_j / capacity_j(), 0.0, 1.0)


func sprint_available() -> bool:
	return not _locked


## pedal in 0..1, sprint held or not; returns watts for this tick.
func step(pedal: float, sprint: bool, dt: float) -> float:
	var sprinting := sprint and not _locked
	var target := _tuning.sprint_watts if sprinting else _tuning.steady_watts * maxf(pedal, 1.0 if sprint else 0.0)
	if target > power_w:
		power_w = minf(target, power_w + target / _tuning.power_ramp_s * dt)
	else:
		if _release_from_w < 0.0:
			_release_from_w = power_w
		power_w = maxf(target, power_w - _release_from_w / _tuning.power_release_s * dt)
	if target >= power_w:
		_release_from_w = -1.0
	if dt > 0.0:
		power_w = minf(power_w, _tuning.critical_power_w + reserve_j / dt)
	_update_reserve(dt)
	return power_w


func _update_reserve(dt: float) -> void:
	reserve_j = clampf(reserve_j + (_tuning.critical_power_w - power_w) * dt, 0.0, capacity_j())
	if reserve_j <= 0.0:
		_locked = true
	elif _locked and reserve_fraction() >= _tuning.sprint_rearm_fraction:
		_locked = false
