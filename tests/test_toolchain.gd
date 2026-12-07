extends GutTest
## Proves the test runner itself runs: if this file is not collected, the gate is hollow.


func test_engine_is_the_pinned_version() -> void:
	var v := Engine.get_version_info()
	assert_eq(v.major, 4)
	assert_eq(v.minor, 7)


## Downtown with the default load radius holds about 9000 building colliders, plus tiles still being
## taken apart: Jolt's default 10240 bodies ran out (bodies missing, an error per building).
func test_physics_has_room_for_a_downtown_of_building_colliders() -> void:
	assert_gte(int(ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_bodies")), 65536)
