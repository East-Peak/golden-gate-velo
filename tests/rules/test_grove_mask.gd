extends GutTest


func test_groves_cover_some_but_not_most_of_the_ground() -> void:
	var m := GroveMask.new(Vector2.ZERO, 3.0, 300, 300)
	var covered := 0
	for j in range(0, 300, 5):
		for i in range(0, 300, 5):
			if m.value_at(i * 3.0, j * 3.0) > 128:
				covered += 1
	var share := float(covered) / (60.0 * 60.0)
	assert_between(share, 0.05, 0.45)


func test_same_inputs_give_the_same_field() -> void:
	var a := GroveMask.new(Vector2.ZERO, 3.0, 50, 50)
	var b := GroveMask.new(Vector2.ZERO, 3.0, 50, 50)
	assert_eq(a.to_image().get_data(), b.to_image().get_data())
