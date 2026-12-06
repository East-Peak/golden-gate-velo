extends GutTest

const TMP := "user://test_tuning.json"


func after_each() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(TMP)


func test_specs_cover_the_groups() -> void:
	var groups := {}
	for spec in Tuning.new().specs():
		groups[spec.group] = true
	assert_eq(groups.keys(), ["Bike", "Rider", "Camera", "Look around", "Views", "Look", "Rider body", "World"])


func test_every_default_sits_inside_its_range() -> void:
	for spec in Tuning.new().specs():
		assert_lt(spec.min, spec.max, spec.name)
		assert_between(spec.default, spec.min, spec.max, spec.name)


func test_dictionary_round_trip() -> void:
	var a := Tuning.new()
	a.steady_watts = 301.0
	a.max_lean_deg = 33.0
	var b := Tuning.new()
	b.apply_dict(a.to_dict())
	assert_eq(b.steady_watts, 301.0)
	assert_eq(b.max_lean_deg, 33.0)


func test_apply_dict_clamps_and_ignores_unknown_keys() -> void:
	var t := Tuning.new()
	t.apply_dict({"steady_watts": 99999.0, "not_a_setting": 1.0})
	var spec := _spec(t, "steady_watts")
	assert_eq(t.steady_watts, spec.max)


func test_reset_restores_defaults() -> void:
	var t := Tuning.new()
	var default_watts := t.steady_watts
	t.steady_watts = 400.0
	t.reset()
	assert_eq(t.steady_watts, default_watts)


func test_save_and_load_json() -> void:
	var a := Tuning.new()
	a.crr = 0.0123
	assert_eq(a.save_json(TMP), OK)
	var b := Tuning.new()
	assert_true(b.load_json(TMP))
	assert_almost_eq(b.crr, 0.0123, 0.0001)


func test_load_missing_or_garbage_file_is_a_soft_failure() -> void:
	assert_false(Tuning.new().load_json("user://nope_not_here.json"))
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("{{ not json")
	f.close()
	assert_false(Tuning.new().load_json(TMP))


func test_changed_signal_fires_on_apply() -> void:
	var t := Tuning.new()
	watch_signals(t)
	t.apply_dict({"crr": 0.01})
	assert_signal_emitted(t, "changed")


func _spec(t: Tuning, prop: String) -> Dictionary:
	for s in t.specs():
		if s.name == prop:
			return s
	return {}


func _blend_ordered(t: Tuning) -> bool:
	return t.low_speed_blend_end_ms >= t.low_speed_blend_start_ms + Tuning.MIN_BLEND_GAP_MS - 0.0001


func test_blend_start_cannot_pass_blend_end_through_a_slider() -> void:
	var t := Tuning.new()
	t.set("low_speed_blend_start_ms", 6.0)
	assert_true(_blend_ordered(t))
	t.set("low_speed_blend_end_ms", 2.0)
	assert_true(_blend_ordered(t))
	t.set("low_speed_blend_start_ms", 5.0)
	t.set("low_speed_blend_end_ms", 5.0)
	assert_true(_blend_ordered(t), "equal values leave a gap")


func test_blend_order_holds_through_apply_dict_and_json() -> void:
	var t := Tuning.new()
	t.apply_dict({"low_speed_blend_start_ms": 5.5, "low_speed_blend_end_ms": 3.0})
	assert_true(_blend_ordered(t))
	t.apply_dict({"low_speed_blend_start_ms": 4.0, "low_speed_blend_end_ms": 4.0})
	assert_true(_blend_ordered(t))
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string('{"low_speed_blend_start_ms": 6.0, "low_speed_blend_end_ms": 2.0}')
	f.close()
	var loaded := Tuning.new()
	assert_true(loaded.load_json(TMP))
	assert_true(_blend_ordered(loaded))
	assert_lte(loaded.low_speed_blend_end_ms, 12.0)


func test_blend_defaults_are_unchanged_and_ordered() -> void:
	var t := Tuning.new()
	assert_eq(t.low_speed_blend_start_ms, 1.5)
	assert_eq(t.low_speed_blend_end_ms, 6.0)
	t.reset()
	assert_true(_blend_ordered(t))
