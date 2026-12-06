extends GutTest


func _d(over: Dictionary) -> Dictionary:
	var b := {"id": "201006.0001", "height_m": 9.5, "year_built": 1927, "stories": 3, "units": 4,
		"use": "Multi-Family Residential", "hood": "Marina"}
	b.merge(over, true)
	return FacadeStyle.describe(b, float(over.get("frontage", 8.0)))


func _kinds(plan: Dictionary) -> Array:
	return plan.openings.map(func(o: Dictionary) -> String: return o.kind)


func test_a_lot_wide_flat_has_one_garage_and_one_entry() -> void:
	var p := FacadeLayout.plan(7.6, _d({}))
	assert_eq(_kinds(p).count("garage"), 1)
	assert_eq(_kinds(p).count("entry"), 1)


func test_a_double_lot_gets_two_of_each() -> void:
	var p := FacadeLayout.plan(15.2, _d({"frontage": 15.2}))
	assert_eq(_kinds(p).count("garage"), 2)


func test_openings_stay_on_the_wall_and_do_not_overlap() -> void:
	for len in [4.0, 7.6, 12.0, 22.0, 40.0]:
		for d in [_d({}), _d({"hood": "Financial District South", "year_built": 1909, "height_m": 34.0, "stories": 9, "use": "Commercial Office", "units": 0})]:
			var p := FacadeLayout.plan(len, d)
			var last := 0.0
			for o: Dictionary in p.openings:
				assert_gte(o.u0, last - 0.001)
				assert_gt(o.u1, o.u0)
				assert_lte(o.u1, len + 0.001)
				assert_lte(o.top, d.ground_h + 0.001)
				last = o.u1


func test_storefronts_line_a_downtown_ground_floor() -> void:
	var d := _d({"hood": "Financial District South", "year_built": 1909, "height_m": 34.0, "stories": 9, "use": "Commercial Office", "units": 0})
	var p := FacadeLayout.plan(30.0, d)
	assert_gt(_kinds(p).count("storefront"), 2)
	var glass := 0.0
	for o: Dictionary in p.openings:
		glass += o.u1 - o.u0
	assert_gt(glass / 30.0, 0.6, "mostly glass at street level")


func test_bays_sit_over_each_module_and_inside_the_wall() -> void:
	var p := FacadeLayout.plan(15.2, _d({"frontage": 15.2}))
	assert_eq(p.bays.size(), 2)
	for bay: Dictionary in p.bays:
		assert_gt(bay.u0, 0.0)
		assert_lt(bay.u1, 15.2)


func test_window_columns_divide_the_wall_evenly() -> void:
	var p := FacadeLayout.plan(10.0, _d({}))
	assert_gt(p.columns, 0)
	assert_almost_eq(p.pitch * p.columns, 10.0, 0.001)


func test_a_curtain_wall_has_no_bays() -> void:
	var d := _d({"hood": "Financial District South", "year_built": 1985, "height_m": 120.0, "stories": 30, "use": "Commercial Office", "units": 0})
	assert_eq(FacadeLayout.plan(40.0, d).bays.size(), 0)


func _shop() -> Dictionary:
	return _d({"hood": "Marina", "year_built": null, "height_m": 10.1, "stories": null, "use": "Commercial Retail", "units": 0, "frontage": 86.0})


func test_a_long_wall_is_broken_into_modules_with_piers_between() -> void:
	var p := FacadeLayout.plan(86.0, _shop())
	assert_gt(p.modules.size(), 4)
	assert_eq(p.piers.size(), p.modules.size() - 1)
	var widths := {}
	for m: Dictionary in p.modules:
		assert_between(m.u1 - m.u0, 5.0, 16.0)
		widths[snappedf(m.u1 - m.u0, 0.1)] = true
	assert_gt(widths.size(), 1, "the rhythm changes along the wall")


func test_a_long_storefront_wall_varies_its_storefronts_and_has_entries() -> void:
	var p := FacadeLayout.plan(86.0, _shop())
	var fronts := {}
	for o: Dictionary in p.openings:
		if o.kind == "storefront":
			fronts[snappedf(o.u1 - o.u0, 0.1)] = true
	assert_gt(fronts.size(), 2)
	assert_gt(_kinds(p).count("entry"), 0)


func test_a_short_wall_is_one_module_without_piers() -> void:
	var p := FacadeLayout.plan(12.0, _shop())
	assert_eq(p.modules.size(), 1)
	assert_eq(p.piers.size(), 0)


func test_modules_vary_their_window_rhythm_a_little() -> void:
	var p := FacadeLayout.plan(86.0, _shop())
	var pitches := {}
	for m: Dictionary in p.modules:
		pitches[snappedf(m.pitch, 0.01)] = true
		assert_between(m.pitch, 0.8 * float(_shop().pitch), 1.25 * float(_shop().pitch))
	assert_gt(pitches.size(), 1)
