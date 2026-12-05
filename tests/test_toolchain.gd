extends GutTest
## Proves the test runner itself runs: if this file is not collected, the gate is hollow.


func test_engine_is_the_pinned_version() -> void:
	var v := Engine.get_version_info()
	assert_eq(v.major, 4)
	assert_eq(v.minor, 7)
