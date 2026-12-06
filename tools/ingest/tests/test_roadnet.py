import numpy as np
import pytest

from ingest import roadnet


@pytest.mark.parametrize("tags,expect", [
    ({"highway": "residential"}, ("ground", 0, True)),
    ({"highway": "motorway"}, ("ground", 0, False)),
    ({"highway": "trunk_link"}, ("ground", 0, False)),
    ({"highway": "primary_link"}, ("ground", 0, True)),
    ({"highway": "residential", "bridge": "yes", "layer": "1"}, ("bridge", 1, True)),
    ({"highway": "primary", "bridge": "viaduct", "layer": "2"}, ("bridge", 2, True)),
    ({"highway": "motorway", "tunnel": "yes", "layer": "-1"}, ("tunnel", -1, False)),
    ({"highway": "residential", "tunnel": "yes", "layer": "-1"}, ("tunnel", -1, True)),
    ({"highway": "residential", "bridge": "no", "tunnel": "no"}, ("ground", 0, True)),
    ({"highway": "residential", "tunnel": "building_passage"}, ("ground", 0, True)),
    ({"highway": "residential", "layer": "x"}, ("ground", 0, True)),
    ({"highway": "footway", "bicycle": "designated"}, ("ground", 0, True)),
])
def test_classify(tags, expect):
    info = roadnet.classify(tags)
    assert (info["level"], info["layer"], info["rideable"]) == expect


@pytest.mark.parametrize("tags", [
    {"highway": "footway"}, {"highway": "steps"}, {"highway": "service", "service": "driveway"},
    {"highway": "service", "service": "parking_aisle"}, {"building": "yes"},
])
def test_classify_drops_what_is_not_a_road(tags):
    assert roadnet.classify(tags) is None


def way(i, nodes, xz, level="ground", kind="residential", width=7.0):
    return {"id": str(i), "name": "", "kind": kind, "level": level, "layer": 0, "rideable": True,
            "width_m": width, "surface": "", "node_ids": nodes, "xz": xz}


def test_joins_list_only_nodes_shared_with_another_road():
    a = way(1, [10, 11, 12], [(0, 0), (10, 0), (20, 0)])
    b = way(2, [12, 13], [(20, 0), (20, 10)])
    c = way(3, [20, 21], [(50, 50), (60, 50)])
    roadnet.attach_joins([a, b, c], {"1": [0, 1, 2], "2": [0, 1], "3": [0, 1]})
    assert a["joins"] == [[2, 12]] and b["joins"] == [[0, 12]] and c["joins"] == []


def flat_grid():
    from ingest.geo import Grid
    g = Grid(cols=101, rows=101, spacing_m=3.0, x0=-150.0, z0=-150.0)
    X, Z = g.cell_xz()
    return g, (X * 0.1).astype(np.float32)          # a 10 percent slope toward the east


def test_a_bridge_runs_linearly_between_its_ground_anchors():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [5, 6], [(60, 0), (90, 0)])]
    bridge = way(3, [2, 3, 4, 5], [(-60, 0), (-20, 0), (20, 0), (60, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [bridge])
    y = np.array(out.y["3"])
    assert y[0] == pytest.approx(-6.0, abs=0.2) and y[-1] == pytest.approx(6.0, abs=0.2)
    assert y[1] == pytest.approx(-2.0, abs=0.2) and y[2] == pytest.approx(2.0, abs=0.2)
    assert out.unresolved == []


def test_connected_bridge_ways_are_one_structure_and_meet_without_a_step():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [7, 8], [(60, 0), (90, 0)])]
    b1 = way(3, [2, 3, 4], [(-60, 0), (-30, 0), (0, 0)], level="bridge")
    b2 = way(4, [4, 5, 7], [(0, 0), (30, 0), (60, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [b1, b2])
    assert out.y["3"][-1] == pytest.approx(out.y["4"][0])
    assert out.y["3"][-1] == pytest.approx(0.0, abs=0.2)          # midway between the two anchors


def test_a_structure_with_no_anchor_is_reported_not_silently_grounded():
    g, h = flat_grid()
    bridge = way(3, [30, 31], [(-20, 0), (20, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, [], [bridge])
    assert [(u["road_ids"], u["reason"]) for u in out.unresolved] == [(["3"], "no anchor")]
    assert "3" in out.y                                            # still has a fallback height


def test_steep_structure_is_reported():
    g, h = flat_grid()
    h2 = h * 3                                                      # 30 percent
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [5, 6], [(60, 0), (90, 0)])]
    bridge = way(3, [2, 5], [(-60, 0), (60, 0)], level="bridge")
    out = roadnet.solve_structures(g, h2, ground, [bridge])
    assert any(u["reason"].startswith("grade") for u in out.unresolved)


def test_clearance_is_checked_where_a_bridge_crosses_a_road():
    g, h = flat_grid()
    under = way(1, [1, 2], [(0, -50), (0, 50)])
    bridge = way(3, [5, 6], [(-50, 0), (50, 0)], level="bridge")
    ys = {"1": [0.0, 0.0], "3": [2.0, 2.0]}
    bad = roadnet.clearance_problems([under, bridge], ys, min_m=4.0)
    assert len(bad) == 1 and bad[0]["upper"] == "3" and bad[0]["lower"] == "1"
    assert bad[0]["clearance_m"] == pytest.approx(2.0)
    ys["3"] = [6.0, 6.0]
    assert roadnet.clearance_problems([under, bridge], ys, min_m=4.0) == []


def test_resample_keeps_original_vertices_and_reports_their_indices():
    pts, idx = roadnet.resample(np.array([[0, 0], [10, 0], [10, 3]], float), np.array([0.0, 1.0, 2.0]), 4.5)
    assert max(np.hypot(*np.diff(pts[:, [0, 2]], axis=0).T)) <= 4.5 + 1e-9
    assert np.allclose(pts[idx][:, [0, 2]], [[0, 0], [10, 0], [10, 3]])
    assert pts[idx][:, 1] == pytest.approx([0.0, 1.0, 2.0])


def test_lidar_deck_heights_anchor_a_structure_that_has_no_ground_end():
    g, h = flat_grid()
    bridge = way(3, [30, 31, 32], [(-40, 0), (0, 0), (40, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, [], [bridge], deck={30: 20.0, 32: 20.0})
    assert out.y["3"] == pytest.approx([20.0, 20.0, 20.0]) and out.unresolved == []


def test_ground_anchors_win_over_the_lidar_where_a_node_is_both():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)])]
    bridge = way(3, [2, 3], [(-60, 0), (-20, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [bridge], deck={2: 99.0, 3: -3.0})
    assert out.y["3"][0] == pytest.approx(-6.0, abs=0.2) and out.y["3"][1] == pytest.approx(-3.0)


def test_a_lidar_deck_height_that_makes_a_cliff_is_dropped():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [5, 6], [(60, 0), (90, 0)])]
    bridge = way(3, [2, 3, 4, 5], [(-60, 0), (-20, 0), (20, 0), (60, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [bridge], deck={3: 40.0})      # the real deck is near -2
    assert out.y["3"][1] == pytest.approx(-2.0, abs=0.3) and out.unresolved == []
