extends GutTest
## The stick's response curve: a deadzone, then a power curve so small stick moves give fine lean
## and full stick gives full lean. Keys (exactly 0 or 1) pass through unchanged.

var t := Tuning.new()


func test_keys_pass_through_unchanged() -> void:
	for v in [-1.0, 0.0, 1.0]:
		assert_eq(BikeInput.shape_stick(v, t), v)


func test_inside_the_deadzone_is_straight_ahead() -> void:
	assert_eq(BikeInput.shape_stick(t.stick_deadzone * 0.9, t), 0.0)
	assert_eq(BikeInput.shape_stick(-t.stick_deadzone * 0.9, t), 0.0)


func test_the_curve_is_gentle_near_center_continuous_and_symmetric() -> void:
	var last := 0.0
	for i in range(1, 101):
		var raw := i / 100.0
		var shaped := BikeInput.shape_stick(raw, t)
		assert_gte(shaped, last, "monotonic")
		assert_lt(shaped - last, 0.05, "no jump at %.2f" % raw)
		assert_eq(BikeInput.shape_stick(-raw, t), -shaped)
		last = shaped
	assert_lt(BikeInput.shape_stick(0.5, t), 0.5, "half stick is less than half lean")


func test_stick_for_inverts_the_curve() -> void:
	for steer in [-0.9, -0.3, 0.05, 0.4, 0.75, 1.0]:
		assert_almost_eq(BikeInput.shape_stick(BikeInput.stick_for(steer, t), t), steer, 0.0001)
	assert_eq(BikeInput.stick_for(0.0, t), 0.0)


func test_input_says_which_device_steers_and_keys_are_the_default() -> void:
	assert_eq(BikeInput.make(0.0, 0.0, 1.0).device, BikeInput.Device.KEYS)
	assert_eq(BikeInput.make(0.0, 0.0, 0.4, BikeInput.Device.STICK).device, BikeInput.Device.STICK)
