from shapely.geometry import Polygon

from ingest import trees


def test_an_inventory_tree_inside_a_building_footprint_is_left_out():
    roof = Polygon([(0, 0), (10, 0), (10, 10), (0, 10)])
    recs = [{"x": 5.0, "z": 5.0}, {"x": 12.0, "z": 5.0}, {"x": 9.5, "z": 5.0}]
    kept = trees.outside_buildings(recs, [roof])
    assert [r["x"] for r in kept] == [12.0, 9.5]   # a point within a meter of the wall is the sidewalk


def test_allometric_size_of_an_unseen_street_tree_is_small():
    assert trees.small_tree_size(0.0) == (3.0, 1.8)
    assert trees.small_tree_size(10.0) == (7.0, 4.2)
    assert trees.small_tree_size(40.0) == (9.0, 5.4)
