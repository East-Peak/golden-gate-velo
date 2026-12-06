import numpy as np
import pytest
from shapely.geometry import box

from ingest import assemble
from ingest.geo import Grid


def test_clip_road_to_box_splits_into_runs_and_keeps_node_ids():
    road = {"id": 7, "node_ids": [1, 2, 3, 4, 5, 6],
            "xz": [(-20, 0), (0, 0), (10, 0), (30, 0), (5, 5), (-5, 5)]}
    runs = assemble.clip_road(road, box(-10, -10, 15, 10))
    assert [r["id"] for r in runs] == ["7", "7.1"]
    assert runs[0]["node_ids"] == [2, 3] and runs[0]["xz"] == [(0, 0), (10, 0)]
    assert runs[1]["node_ids"] == [5, 6]


def test_clip_road_drops_runs_with_a_single_point():
    road = {"id": 7, "node_ids": [1, 2, 3], "xz": [(0, 0), (30, 0), (60, 0)]}
    assert assemble.clip_road(road, box(-5, -5, 5, 5)) == []


def test_building_base_is_the_minimum_ground_under_the_footprint():
    g = Grid(cols=21, rows=21, spacing_m=3.0, x0=-30.0, z0=-30.0)
    X, Z = g.cell_xz()
    h = (0.1 * X).astype(np.float32)                      # rises toward the east
    foot = [(-6, -6), (6, -6), (6, 6), (-6, 6)]
    assert assemble.base_height(g, h, foot) == pytest.approx(-0.6, abs=0.05)


def test_clipping_keeps_a_hole_inside_the_box():
    outer = [(-50, -50), (50, -50), (50, 50), (-50, 50)]
    hole = [(10, 10), (20, 10), (20, 20), (10, 20)]
    out = assemble.clip_area({"kind": "wood", "polygon": outer, "holes": [hole]}, box(0, 0, 40, 40))
    assert len(out) == 1 and len(out[0]["holes"]) == 1
    from shapely.geometry import Point, Polygon
    poly = Polygon(out[0]["polygon"], out[0]["holes"])
    assert not poly.contains(Point(15, 15)) and poly.contains(Point(5, 5))


def test_areas_are_clipped_to_the_box_and_keep_counter_clockwise_winding():
    from ingest import osm
    poly = [(-50, -50), (50, -50), (50, 50), (-50, 50)]
    out = assemble.clip_area({"kind": "grass", "polygon": poly}, box(0, 0, 40, 40))
    assert len(out) == 1
    ring = out[0]["polygon"]
    assert osm.is_ccw_from_above(ring) and ring[0] != ring[-1]
    xs = [p[0] for p in ring]
    assert min(xs) >= 0 and max(xs) <= 40
