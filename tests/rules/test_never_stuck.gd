extends GutTest
## Never stuck, on the real Presidio ground: from random off-road spots and headings, and from the
## steepest cells of the height field, a confused player who only knows brake, steer and pedal gets
## moving again, and no input combination leaves the bike frozen (speed 0 and no turn) unless nothing
## is pressed on ground the rider can hold with a foot down. Off-road is grass here (the worst case:
## the most rolling drag, the least grip). Building walls are the scene's business, not the model's.

const DT := 1.0 / 60.0
const SPOTS := 24
const STEEPEST := 12
const GET_MOVING_S := 8.0
const MOVED_M := 3.0

var t := Tuning.new()
var hf: HeightField
var rng := RandomNumberGenerator.new()
var starts: Array[BikeState] = []


func before_all() -> void:
	hf = HeightField.load_dir("res://data/presidio")
	starts = _starts()


func _grade(s: BikeState) -> float:
	return hf.grade_along(s.x, s.z, s.heading)


func _step(s: BikeState, inp: BikeInput) -> BikeState:
	return BikeModel.step(s, inp, BikeGround.make(_grade(s), Surface.Kind.GRASS), t, DT)


## Random land spots plus the steepest cells, each with a heading straight up its slope and a random one.
func _starts() -> Array[BikeState]:
	rng.seed = 42
	var out: Array[BikeState] = []
	var w := (hf.cols - 1) * hf.spacing
	var h := (hf.rows - 1) * hf.spacing
	while out.size() < SPOTS:
		var x := hf.x0 + rng.randf_range(30.0, w - 30.0)
		var z := hf.z0 + rng.randf_range(30.0, h - 30.0)
		if hf.height_at(x, z) > 1.0:
			out.append(BikeState.at(x, z, _uphill(x, z)))
			out.append(BikeState.at(x, z, rng.randf_range(-PI, PI)))
	for cell in _steepest_cells():
		out.append(BikeState.at(cell.x, cell.y, _uphill(cell.x, cell.y)))
	return out


func _uphill(x: float, z: float) -> float:
	var gx := hf.height_at(x + 1.5, z) - hf.height_at(x - 1.5, z)
	var gz := hf.height_at(x, z + 1.5) - hf.height_at(x, z - 1.5)
	return atan2(gx, -gz)


func _steepest_cells() -> Array[Vector2]:
	var best: Array = []
	for row in range(2, hf.rows - 2, 2):
		for col in range(2, hf.cols - 2, 2):
			var p := hf.node_position(col, row)
			var g := absf(hf.grade_along(p.x, p.y, _uphill(p.x, p.y)))
			best.append([g, p])
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var out: Array[Vector2] = []
	for i in STEEPEST:
		out.append(best[i * 3][1])
	gut.p("steepest grade sampled: %.0f%%" % (best[0][0] * 100.0))
	return out


## Pedal first; if that goes nowhere, brake to walk back while steering; then pedal with the bars over.
func _confused(elapsed: float) -> BikeInput:
	var phase := int(elapsed / 2.0) % 3
	if phase == 0:
		return BikeInput.make(t.sprint_watts)
	if phase == 1:
		return BikeInput.make(0.0, 1.0, 1.0)
	return BikeInput.make(t.steady_watts, 0.0, 1.0)


func test_a_confused_player_always_gets_moving_again() -> void:
	for start in starts:
		var s := start
		var elapsed := 0.0
		var moving := false
		while elapsed < GET_MOVING_S and not moving:
			s = _step(s, _confused(elapsed))
			elapsed += DT
			moving = Vector2(s.x - start.x, s.z - start.z).length() > MOVED_M
		assert_true(moving, "stuck at (%.0f, %.0f) heading %.0f, grade %.0f%%" % [start.x, start.z, rad_to_deg(start.heading), _grade(start) * 100.0])


func test_no_input_combination_freezes_the_bike() -> void:
	var combos: Array[BikeInput] = []
	for watts in [0.0, t.steady_watts, t.sprint_watts]:
		for brake in [0.0, 1.0]:
			for steer in [-1.0, 0.0, 1.0]:
				combos.append(BikeInput.make(watts, brake, steer))
	for i in range(0, starts.size(), 3):
		for inp in combos:
			var s := starts[i]
			var frozen := 0.0
			for k in 120:
				s = _step(s, inp)
				frozen = frozen + DT if absf(s.speed) < 0.01 and absf(s.yaw_rate) < 0.01 else 0.0
			var idle := inp.watts == 0.0 and inp.brake == 0.0 and inp.steer == 0.0
			if idle and absf(_grade(s)) <= t.hold_grade:
				continue
			assert_lt(frozen, 0.5, "frozen at (%.0f, %.0f), grade %.0f%%, watts %.0f brake %.0f steer %.0f" % [
				s.x, s.z, _grade(s) * 100.0, inp.watts, inp.brake, inp.steer])
