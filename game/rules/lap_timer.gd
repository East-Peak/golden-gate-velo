class_name LapTimer
extends RefCounted
## Ordered gates at distances along a closed route. The clock starts when gate 0 is crossed and a
## lap counts only when every gate was crossed in order and gate 0 is crossed again. Progress that
## runs backward never counts as a crossing, and progress that jumps (a respawn, a drop, a teleport)
## voids the lap in progress: the next one starts at the next crossing of the start gate.

enum Event { NONE, START, GATE, LAP, VOID }

const MAX_STEP_M := 60.0  # a bigger change in progress between updates is a jump, not riding

var running: bool = false
var invalidated: bool = false  # the last lap in progress was voided; clears at the next start
var laps: int = 0
var last_lap: float = 0.0
var best_lap: float = 0.0
var next_gate: int = 0
var _gates: Array[float]
var _length: float
var _prev: float = -1.0
var _start_time: float = 0.0


func _init(gate_dists: Array[float], length: float) -> void:
	_gates = gate_dists
	_length = length


func current_time(now: float) -> float:
	return now - _start_time if running else 0.0


## Feed the rider's distance along the route each tick; returns what happened.
func update(progress: float, now: float) -> Event:
	var prev := _prev
	_prev = progress
	if prev < 0.0:
		return Event.NONE
	var delta := fposmod(progress - prev + _length * 0.5, _length) - _length * 0.5
	if absf(delta) > MAX_STEP_M:
		return Event.VOID if invalidate() else Event.NONE
	if delta <= 0.0:
		return Event.NONE
	var crossed := _crossed_gate(prev, delta)
	if crossed < 0:
		return Event.NONE
	if not running:
		if crossed != 0:
			return Event.NONE
		running = true
		invalidated = false
		_start_time = now
		next_gate = 1
		return Event.START
	if crossed != next_gate:
		return Event.NONE
	if crossed == 0:
		return _finish_lap(now)
	next_gate = (next_gate + 1) % _gates.size()
	return Event.GATE


## Void the lap in progress (a respawn or teleport): the clock stops until the start gate is crossed.
## Returns whether there was a lap to void.
func invalidate() -> bool:
	if not running:
		return false
	running = false
	invalidated = true
	next_gate = 0
	return true


func _finish_lap(now: float) -> Event:
	laps += 1
	last_lap = now - _start_time
	best_lap = last_lap if laps == 1 else minf(best_lap, last_lap)
	_start_time = now
	next_gate = 1
	return Event.LAP


func _crossed_gate(prev: float, delta: float) -> int:
	for i in _gates.size():
		var ahead := fposmod(_gates[i] - prev, _length)
		if ahead > 0.0 and ahead <= delta:
			return i
	return -1
