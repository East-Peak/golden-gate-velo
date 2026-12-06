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
    bridge = way(3, [2, 3, 4], [(-60, 0), (-20, 0), (20, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [bridge], deck={2: 99.0, 3: -3.0, 4: -2.8})
    assert out.y["3"][0] == pytest.approx(-6.0, abs=0.2) and out.y["3"][1] == pytest.approx(-3.0)


def test_a_lidar_deck_height_that_makes_a_cliff_is_dropped():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [5, 6], [(60, 0), (90, 0)])]
    bridge = way(3, [2, 3, 4, 5], [(-60, 0), (-20, 0), (20, 0), (60, 0)], level="bridge")
    out = roadnet.solve_structures(g, h, ground, [bridge], deck={3: 40.0, 4: 40.0})      # the real deck is near -2
    assert out.y["3"][1] == pytest.approx(-2.0, abs=0.3) and out.unresolved == []


def test_tunnel_floor_goes_down_to_gain_cover_but_meets_the_portals_exactly():
    s = np.arange(0, 201, 5.0)
    f0 = np.full(len(s), 50.0)
    g = np.full(len(s), 54.0)                                  # 4 m of ground over a flat floor: needs 5.4
    anchors = np.zeros(len(s), bool)
    anchors[[0, -1]] = True
    f = roadnet.fit_tunnel_floor(s, f0, g, anchors)
    assert f[0] == 50.0 and f[-1] == 50.0
    assert np.all(np.abs(np.diff(f)) / 5.0 <= roadnet.TUNNEL_MAX_GRADE + 1e-9)
    assert np.all(g[4:-4] - f[4:-4] >= roadnet.CLEAR_M + roadnet.ROOF_M - 1e-6)    # cover where the ground is high enough


def test_tunnel_floor_leaves_a_deep_tunnel_alone():
    s = np.arange(0, 101, 5.0)
    f0 = np.linspace(40.0, 42.0, len(s))
    g = np.full(len(s), 80.0)
    anchors = np.zeros(len(s), bool)
    anchors[[0, -1]] = True
    assert roadnet.fit_tunnel_floor(s, f0, g, anchors) == pytest.approx(f0)


def test_clear_height_is_what_the_cover_allows_and_never_under_the_minimum():
    s = np.arange(0, 201, 5.0)
    anchors = np.zeros(len(s), bool)
    anchors[[0, -1]] = True
    g = np.full(len(s), 50.0 + 4.9)                            # cover 4.9 m at the floor: clear 4.9 - 0.4 - 0.1
    f = np.full(len(s), 50.0)
    clear, thin = roadnet.tunnel_clear(s, f, g, anchors)
    assert clear == pytest.approx(4.4) and not thin
    clear, thin = roadnet.tunnel_clear(s, f, np.full(len(s), 52.0), anchors)
    assert clear == roadnet.MIN_CLEAR_M and thin
    clear, thin = roadnet.tunnel_clear(s, f, np.full(len(s), 90.0), anchors)
    assert clear == roadnet.CLEAR_M and not thin


def tunnel_road(width=8.0, clear=None):
    r = {"id": "t", "level": "tunnel", "width_m": width, "points": [[x, 40.0, 0.0] for x in range(-100, 101, 5)]}
    if clear:
        r["clear_m"] = clear
    return r


def test_a_building_over_a_tunnel_sits_on_the_ground_above_the_bore():
    from ingest.geo import Grid
    g = Grid(cols=101, rows=101, spacing_m=3.0, x0=-150.0, z0=-150.0)
    raw = np.full((101, 101), 60.0, np.float32)                      # 20 m of ground over the floor
    b = {"id": "b", "footprint": [(-10, -5), (10, -5), (10, 5), (-10, 5)], "base_y": 41.0, "height_m": 6.0}
    far = {"id": "f", "footprint": [(-10, 60), (10, 60), (10, 70), (-10, 70)], "base_y": 41.0, "height_m": 6.0}
    kept, dropped = roadnet.settle_buildings_over_tunnels(g, raw, [tunnel_road()], [b, far])
    assert dropped == [] and len(kept) == 2
    assert kept[0]["base_y"] == pytest.approx(60.0) and kept[1]["base_y"] == 41.0


def test_a_building_where_there_is_no_cover_is_a_portal_structure_and_is_dropped():
    from ingest.geo import Grid
    g = Grid(cols=101, rows=101, spacing_m=3.0, x0=-150.0, z0=-150.0)
    raw = np.full((101, 101), 42.0, np.float32)                      # only 2 m over the floor
    b = {"id": "b", "footprint": [(-10, -5), (10, -5), (10, 5), (-10, 5)], "base_y": 40.0, "height_m": 6.0}
    kept, dropped = roadnet.settle_buildings_over_tunnels(g, raw, [tunnel_road()], [b])
    assert kept == [] and dropped == [{"building": "b", "reason": "no cover over the tunnel"}]


def test_a_ground_road_eases_into_a_tunnel_portal_without_a_spike():
    xz = np.array([[x, 0.0] for x in range(0, 41, 4)], float)
    y = np.full(len(xz), 50.0)
    y[-1] = 53.0                                              # the cut face: the last step climbs 3 m
    eased = roadnet.ease_into_portal(xz, y, at_end=True)
    assert eased[-1] == 53.0 and eased[0] == 50.0
    assert np.max(np.abs(np.diff(eased)) / 4.0) <= 0.2
    same = roadnet.ease_into_portal(xz, y, at_end=False)      # no portal at the start: untouched
    assert np.allclose(same, y)


def test_an_isolated_lidar_deck_reading_is_not_trusted():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)])]
    bridge = way(3, [2, 3, 4, 5, 6, 7], [(-60, 0), (-30, 0), (0, 0), (30, 0), (60, 0), (90, 0)], level="bridge")
    deck = {3: 10.0, 4: 10.4, 5: 10.9, 7: 99.0}           # nodes 3-5 agree with each other; node 7 stands alone
    out = roadnet.solve_structures(g, h, ground, [bridge], deck=deck)
    assert out.y["3"][-1] < 20.0                          # node 7 did not drag the end up to 99


def test_a_bridge_and_a_tunnel_that_meet_share_the_height_at_the_meeting_node():
    g, h = flat_grid()
    ground = [way(1, [1, 2], [(-90, 0), (-60, 0)]), way(2, [8, 9], [(120, 0), (150, 0)])]
    bridge = way(3, [2, 3, 4], [(-60, 0), (-20, 0), (20, 0)], level="bridge")
    tunnel = way(4, [4, 5, 6, 8], [(20, 0), (60, 0), (90, 0), (120, 0)], level="tunnel")
    out = roadnet.solve_structures(g, h, ground, [bridge, tunnel])
    assert out.y["3"][-1] == pytest.approx(out.y["4"][0])


def test_a_portal_takes_the_height_the_road_was_climbing_toward_not_the_cut_face():
    pts = np.array([[x, 0.0] for x in np.arange(0.0, 41.0, 1.5)])
    y = 0.1 * pts[:, 0]                                        # y = 0.1 x: 4 at the node
    y[-1] += 3.0                                               # the cut face rises at the very end
    assert roadnet.portal_trend_height(pts, y, at_end=True) == pytest.approx(4.0, abs=0.3)
    assert roadnet.portal_trend_height(pts[::-1], y[::-1], at_end=False) == pytest.approx(4.0, abs=0.3)


def test_ease_into_portal_can_end_at_a_given_height():
    xz = np.array([[x, 0.0] for x in range(0, 41, 4)], float)
    y = np.linspace(0.0, 4.0, len(xz))
    y[-1] = 7.0
    out = roadnet.ease_into_portal(xz, y, at_end=True, y_end=4.0)
    assert out[-1] == 4.0 and np.max(np.abs(np.diff(out)) / 4.0) <= 0.2


def hill_grid(hill_top=55.5):
    """Terrain at 50 m with a steep hillside 10 m before x = 0 rising to a plateau, and one falling back at x = 100."""
    from ingest.geo import Grid
    g = Grid(cols=101, rows=101, spacing_m=3.0, x0=-150.0, z0=-150.0)
    X, _ = g.cell_xz()
    up = np.clip((X + 10.0) * 0.3, 0.0, hill_top - 50.0)
    down = np.clip((X - 100.0) * 0.3, 0.0, hill_top - 50.0)
    return g, (50.0 + up - down).astype(np.float32)


def tunnel_scene():
    """A ground road, a tunnel under a hill, a ground road out the other side."""
    from shapely.geometry import box
    g, raw = hill_grid()
    ways = [way(1, [1, 2, 3], [(-140, 0), (-70, 0), (0, 0)]),
            way(2, [3, 4, 5], [(0, 0), (60, 0), (120, 0)], level="tunnel"),
            way(3, [5, 6], [(120, 0), (148, 0)])]
    return g, raw, ways, box(-149, -149, 149, 149)


def test_terrain_agrees_with_every_ground_road_including_the_portal_ramps():
    g, raw, ways, poly = tunnel_scene()
    flat, roads, _ = roadnet.build(g, raw, ways, poly)
    for r in roads:
        if r["level"] == "ground":
            p = np.array(r["points"])
            assert np.abs(p[:, 1] - g.sample(flat, p[:, 0], p[:, 2])).max() < 0.06, r["id"]
    t = next(r for r in roads if r["level"] == "tunnel")
    ground_end = next(r for r in roads if r["id"] == "1")["points"][-1]
    assert t["points"][0][1] == pytest.approx(ground_end[1], abs=0.01)


def test_a_tunnel_exports_the_fitted_floor_between_its_vertices_and_the_clear_height_matches_it():
    g, raw, ways, poly = tunnel_scene()
    flat, roads, _ = roadnet.build(g, raw, ways, poly)
    t = next(r for r in roads if r["level"] == "tunnel")
    p = np.array(t["points"])
    mid = p[np.argmin(np.abs(p[:, 0] - 60.0))]
    assert mid[1] < np.interp(60.0, [p[0, 0], p[-1, 0]], [p[0, 1], p[-1, 1]]) - 0.5       # the dive is in the export
    ground = g.sample(flat, p[:, 0], p[:, 2])
    s = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p[:, [0, 2]], axis=0).T))])
    judged = (s > roadnet.PORTAL_ZONE_M) & (s < s[-1] - roadnet.PORTAL_ZONE_M)
    cover = (ground - p[:, 1])[judged].min()
    assert t.get("clear_m", roadnet.CLEAR_M) <= cover - roadnet.ROOF_M + 1e-6
    for i, node in t["joins"]:
        assert node in (3, 5) and np.allclose(p[i, [0, 2]], {3: (0, 0), 5: (120, 0)}[node], atol=0.01)


def test_one_node_of_a_tunnel_junction_has_one_height_across_every_way():
    from shapely.geometry import box
    g, raw = hill_grid(58.0)
    ways = [way(1, [1, 2], [(-140, 0), (-10, 0)]),
            way(2, [2, 4, 7], [(-10, 0), (60, 0), (120, 0)], level="tunnel"),
            way(3, [4, 8], [(60, 0), (60, 80)], level="tunnel")]          # leaves way 2 at its interior node 4
    flat, roads, _ = roadnet.build(g, raw, ways, box(-149, -149, 149, 149))
    assert roadnet.join_height_conflicts(roads) == []
    y4 = [np.array(r["points"])[i, 1] for r in roads for i, n in r["joins"] if n == 4]
    assert len(y4) == 2 and abs(y4[0] - y4[1]) < 0.01
