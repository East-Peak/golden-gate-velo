extends GutTest
## A tunnel's ceiling: its clear height over the floor (the road's own clear_m, else the default),
## lowered under thin ground so the bore never shows above it, never below the minimum clear height.
## Floor y 10 along x from 0 to 100, 8 m wide; default clear 5 m, minimum 3 m.

const DEFAULT := 5.0
const MIN := 3.0


func _road(extra := {}) -> Dictionary:
	var r := {"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [50, 10, 0], [100, 10, 0]]}
	r.merge(extra, true)
	return r


func _ground(y: float) -> HeightField:
	var h := PackedFloat32Array()
	h.resize(101 * 101)
	h.fill(y)
	return HeightField.from_arrays(101, 101, 4.0, -200.0, -200.0, h)


func test_under_deep_ground_the_ceiling_is_the_clear_height_over_the_floor() -> void:
	assert_eq(TunnelRoof.ceilings(_road(), _ground(40.0), DEFAULT, MIN), PackedFloat32Array([15.0, 15.0, 15.0]))


func test_a_tunnel_may_carry_its_own_clear_height() -> void:
	assert_eq(TunnelRoof.clear_of(_road({"clear_m": 4.5}), DEFAULT), 4.5)
	assert_eq(TunnelRoof.clear_of(_road(), DEFAULT), DEFAULT)
	assert_eq(TunnelRoof.ceilings(_road({"clear_m": 4.5}), _ground(40.0), DEFAULT, MIN)[1], 14.5)


func test_under_thin_ground_the_ceiling_sits_a_roof_under_it() -> void:
	var c := TunnelRoof.ceilings(_road(), _ground(13.5), DEFAULT, MIN)
	assert_almost_eq(c[1], 13.5 - TunnelCut.WALL_M, 0.0001)


func test_the_ceiling_never_drops_below_the_minimum_clear_height() -> void:
	assert_almost_eq(TunnelRoof.ceilings(_road(), _ground(10.0), DEFAULT, MIN)[0], 13.0, 0.0001, "at a mouth the ground is down at the floor")


func test_ground_lowest_across_the_bore_sets_the_ceiling() -> void:
	var h := PackedFloat32Array()
	for r in 101:
		for c in 101:
			var z := -200.0 + r * 4.0
			h.append(13.0 if z > 2.0 else 40.0)  # the hill falls away on the south side of the bore
	var hf := HeightField.from_arrays(101, 101, 4.0, -200.0, -200.0, h)
	assert_almost_eq(TunnelRoof.ceilings(_road(), hf, DEFAULT, MIN)[1], 13.0, 0.0001, "the south wall's ground, at the minimum")


func test_without_ground_the_ceiling_is_the_clear_height() -> void:
	assert_eq(TunnelRoof.ceilings(_road(), null, DEFAULT, MIN)[2], 15.0)


func test_where_the_ground_at_a_mouth_stands_above_the_floor_the_step_is_measured() -> void:
	var steps := TunnelRoof.mouth_steps(_road(), _ground(10.3))
	assert_almost_eq(steps.x, 0.3, 0.0001, "at the start")
	assert_almost_eq(steps.y, 0.3, 0.0001, "at the end")
	assert_eq(TunnelRoof.mouth_steps(_road(), _ground(9.0)), Vector2.ZERO, "ground below the floor is no step up")
	assert_eq(TunnelRoof.mouth_steps(_road(), null), Vector2.ZERO)


## Stockton Tunnel's south portal: the ramp is cut down to the floor along the road, but the hill
## stands 7 m up at the walls. A sill to the hill's height closed the open mouth with a wall.
func test_a_mouth_cut_down_to_the_floor_down_the_middle_has_no_sill() -> void:
	var h := PackedFloat32Array()
	for r in 101:
		for c in 101:
			var z := -200.0 + r * 4.0
			h.append(10.0 if absf(z) < 2.0 else 17.0)  # a cut 4 m wide along the road, the hill each side
	var hf := HeightField.from_arrays(101, 101, 4.0, -200.0, -200.0, h)
	assert_eq(TunnelRoof.mouth_steps(_road(), hf), Vector2.ZERO)
