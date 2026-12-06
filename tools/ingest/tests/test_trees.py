import numpy as np
from shapely.geometry import Point, Polygon

from ingest import geo, trees


class _Flat:
    """A projection that is the identity, so fixtures can be written in meters."""
    def to_local(self, lons, lats):
        return np.asarray(lons, float), np.asarray(lats, float)


def _stand_with_a_clearing():
    outer = [[0, 0], [30, 0], [30, 30], [0, 30], [0, 0]]
    hole = [[10, 10], [20, 10], [20, 20], [10, 20], [10, 10]]
    return {"features": [{"properties": {"MAP_CLASS_": "Hesperocyparis macrocarpa Semi-Natural Stands"},
                          "geometry": {"type": "Polygon", "coordinates": [outer, hole]}}]}


def test_a_clearing_inside_a_stand_gets_neither_its_species_nor_its_ground_cover():
    polys, kinds = trees.stand_lookup(_stand_with_a_clearing(), _Flat())
    assert kinds == ["cypress"]
    assert polys[0].contains(Point(5, 5)) and not polys[0].contains(Point(15, 15))
    g = geo.Grid(cols=31, rows=31, spacing_m=1.0, x0=0.0, z0=0.0)
    cells = trees.rasterize_polygons(g, polys)
    assert cells[5, 5] and not cells[15, 15]


def test_inventory_records_name_the_nearest_top_first_one_to_one():
    tops = np.array([[3.0, 5.0], [5.0, 5.0], [20.0, 0.0]])
    recs = np.array([[5.0, 5.0], [3.4, 5.0]])
    assert trees.match_records(tops, recs, 3.5) == {1: 0, 0: 1}
    assert trees.match_records(tops, np.array([[5.0, 5.0]]), 3.5) == {1: 0}
    assert trees.match_records(np.array([[0.0, 0.0], [2.0, 0.0]]), np.array([[1.0, 0.0]]), 3.5) == {0: 0}   # tie: lower index


def test_an_inventory_tree_inside_a_building_footprint_is_left_out():
    roof = Polygon([(0, 0), (10, 0), (10, 10), (0, 10)])
    recs = [{"x": 5.0, "z": 5.0}, {"x": 12.0, "z": 5.0}, {"x": 9.5, "z": 5.0}]
    kept = trees.outside_buildings(recs, [roof])
    assert [r["x"] for r in kept] == [12.0, 9.5]   # a point within a meter of the wall is the sidewalk


def test_allometric_size_of_an_unseen_street_tree_is_small():
    assert trees.small_tree_size(0.0) == (3.0, 1.8)
    assert trees.small_tree_size(10.0) == (7.0, 4.2)
    assert trees.small_tree_size(40.0) == (9.0, 5.4)
