extends GutTest
## The model frame of the contract: after Godot imports an exported GLB and the loader's placement puts it at its
## anchor, east is +X, true north is -Z and up is +Y. The marker's arms differ in length and color so a swapped or
## flipped axis cannot pass.

const MARKER := "res://tests/fixtures/landmarks/axis_marker.glb"
const ANCHOR := Vector2(120.0, -340.0)


func _placed(base: String, e: float) -> Node3D:
	var spec := LandmarkSpec.from_dict({"id": "marker", "name": "Marker", "anchor": {"x": ANCHOR.x, "z": ANCHOR.y}, "base": base, "base_y": 10.0, "points": {}, "ways": {}, "hides": {}})
	var root: Node3D = (load(MARKER) as PackedScene).instantiate()
	root.transform = LandmarkPlacement.transform_for(spec, e)
	add_child_autofree(root)
	return root


func _arm(root: Node3D, arm: String) -> AABB:
	var mi: MeshInstance3D = root.find_child(arm, true, false)
	return mi.global_transform * mi.get_aabb()


func test_east_arm_points_plus_x() -> void:
	var a := _arm(_placed("terrain", 1.0), "east_arm")
	assert_almost_eq(a.end.x - ANCHOR.x, 6.0, 0.01)
	assert_almost_eq(a.position.x - ANCHOR.x, 1.0, 0.01)


func test_north_arm_points_minus_z() -> void:
	var a := _arm(_placed("terrain", 1.0), "north_arm")
	assert_almost_eq(ANCHOR.y - a.position.z, 4.0, 0.01)
	assert_almost_eq(a.end.z - ANCHOR.y, -1.0, 0.01)


func test_top_arm_points_plus_y() -> void:
	var a := _arm(_placed("terrain", 1.0), "up_arm")
	assert_almost_eq(a.end.y - 10.0, 8.0, 0.01)
	assert_almost_eq(a.position.y - 10.0, 1.0, 0.01)


func test_a_terrain_landmark_keeps_its_shape_and_rides_the_exaggerated_ground() -> void:
	var a := _arm(_placed("terrain", 1.5), "up_arm")
	assert_almost_eq(a.end.y, 10.0 * 1.5 + 8.0, 0.01)


func test_a_datum_landmark_is_stretched_in_y_only() -> void:
	var a := _arm(_placed("datum", 1.5), "up_arm")
	assert_almost_eq(a.end.y, 8.0 * 1.5, 0.01)
	assert_almost_eq(a.end.x - ANCHOR.x, 0.5, 0.01)
