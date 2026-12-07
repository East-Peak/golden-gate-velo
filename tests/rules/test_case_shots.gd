extends GutTest
## Where the review pictures of a hard-case ride are taken: along a long bridge or tunnel as well as at its ends.


func test_a_long_structure_is_shown_along_its_length_not_only_at_its_ends() -> void:
	var got := CaseShots.along_marks(100.0, 810.0)
	assert_eq(got.size(), 4)
	assert_almost_eq(float(got[0][0]), 250.0, 0.01)
	assert_almost_eq(float(got[3][0]), 700.0, 0.01)
	assert_eq(got[0][1], "along_150m")
	assert_eq(got[0][2], "saddle")


func test_a_short_structure_gets_no_along_marks() -> void:
	assert_eq(CaseShots.along_marks(0.0, 380.0), [])


func test_the_last_along_mark_keeps_clear_of_the_far_end() -> void:
	for m in CaseShots.along_marks(0.0, 500.0):
		assert_lt(float(m[0]), 500.0 - CaseShots.END_CLEAR_M)
