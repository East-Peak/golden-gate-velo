"""The Golden Gate Bridge deck from published elevations (Strauss 1937: roadway 266.70 ft above mean lower low water at
mid-span; GGBHTD: towers 746 ft above water and 500 ft above the roadway), not from the lidar."""
import json

import numpy as np
import pytest

from ingest import cityplan, published_decks, roadnet, tiles


@pytest.fixture(scope="module")
def deck():
    return published_decks.GoldenGateDeck(cityplan.proj())


def test_feet_above_mllw_become_meters_above_navd88():
    # NOAA CO-OPS 9414290 datums: NAVD88 1.804 m and MLLW 1.822 m above station datum, so MLLW is 0.018 m above NAVD88
    assert published_decks.mllw_ft_to_navd88_m(266.70) == pytest.approx(266.70 * 0.3048 + 0.018, abs=1e-6)
    assert published_decks.mllw_ft_to_navd88_m(0.0) == pytest.approx(0.018)


def test_the_roadway_is_a_vertical_curve_through_the_published_heights(deck):
    mid = deck.span_m / 2
    assert deck.height(mid) == pytest.approx(81.31, abs=0.01)                    # 266.70 ft
    assert deck.height(0.0) == pytest.approx(75.0, abs=0.01)                     # 746 - 500 = 246 ft at the south tower
    assert deck.height(deck.span_m) == pytest.approx(75.0, abs=0.01)
    assert deck.height(mid - 100) == pytest.approx(deck.height(mid + 100))      # symmetric about mid-span
    assert deck.height(-400) < deck.height(-200) < deck.height(0.0) < deck.height(mid)


def test_stations_run_from_the_south_tower_along_the_axis(deck):
    south, north = deck.tower_xz("south"), deck.tower_xz("north")
    assert deck.station(*south) == pytest.approx(0.0, abs=0.01)
    assert deck.station(*north) == pytest.approx(4200 * 0.3048, abs=3.0)       # the towers stand 4,200 ft apart
    assert deck.station(south[0], south[1] + 100.0) < -50.0                    # the toll plaza is south (positive z)


def test_only_a_golden_gate_bridge_deck_is_covered(deck):
    bridge = {"name": "Golden Gate Bridge East Sidewalk", "level": "bridge"}
    assert deck.covers(bridge) and deck.covers(dict(bridge, name="Golden Gate Bridge"))
    assert not deck.covers(dict(bridge, level="ground"))
    assert not deck.covers(dict(bridge, name="Golden Gate Promenade"))
    assert not deck.covers({"name": "", "level": "bridge"})


def test_there_is_no_published_height_past_the_north_tower(deck):
    north = deck.tower_xz("north")
    y = deck.y_at(np.array([[north[0], north[1] + 10.0], [north[0], north[1] - 300.0]]))
    assert np.isfinite(y[0]) and np.isnan(y[1])


def test_the_deck_laid_on_the_curve_holds_the_vertices_joined_to_the_ground(deck):
    south = deck.tower_xz("south")
    pts = np.array([[south[0], 12.0, south[1] + 200.0 - 5.0 * k] for k in range(5)])
    out = deck.lay_on_curve(pts, hold=[0])
    assert out[0, 1] == 12.0
    assert out[1:, 1] == pytest.approx(deck.y_at(pts[1:, [0, 2]]), abs=0.005)
    assert np.all(out[:, [0, 2]] == pts[:, [0, 2]])


def test_node_heights_name_the_nodes_of_covered_runs_only(deck):
    south = deck.tower_xz("south")
    a = {"name": "Golden Gate Bridge", "level": "bridge", "node_ids": [1, 2], "xz": [south, (south[0], south[1] - 50.0)]}
    b = {"name": "Other Bridge", "level": "bridge", "node_ids": [3, 4], "xz": [south, south]}
    out = deck.node_heights([a, b])
    assert set(out) == {1, 2} and out[1] == pytest.approx(75.0, abs=0.01)


# --- the solver and the build use it
def way(i, nodes, xz, level="bridge", name="Golden Gate Bridge"):
    return {"id": str(i), "name": name, "kind": "motorway", "level": level, "layer": 1, "rideable": True,
            "width_m": 3.5, "surface": "", "node_ids": nodes, "xz": xz}


def test_published_heights_win_over_the_lidar_and_need_no_neighbor_to_back_them_up():
    from ingest.geo import Grid
    g = Grid(cols=101, rows=101, spacing_m=3.0, x0=-150.0, z0=-150.0)
    h = np.zeros((101, 101), np.float32)
    bridge = way(3, [30, 31, 32], [(-40, 0), (0, 0), (40, 0)])
    out = roadnet.solve_structures(g, h, [], [bridge], deck={30: 13.0, 31: 13.1, 32: 13.2}, published={30: 70.0, 32: 71.0})
    assert out.y["3"][0] == 70.0 and out.y["3"][2] == 71.0 and out.unresolved == []


def test_a_ground_road_that_meets_a_covered_deck_rises_to_the_deck_and_the_terrain_with_it(deck):
    from shapely.geometry import box
    from ingest.geo import Grid
    s = deck.tower_xz("south")
    ground = way(1, [1, 2], [(s[0], s[1] + 260.0), (s[0], s[1] + 200.0)], level="ground", name="")
    bridge = way(2, [2, 3, 4], [(s[0], s[1] + 200.0), (s[0], s[1] + 100.0), (s[0], s[1])])
    poly = box(s[0] - 150, s[1] - 150, s[0] + 150, s[1] + 300)
    g = Grid(cols=2000, rows=2000, spacing_m=3.0, x0=s[0] - 3000, z0=s[1] - 3000)
    flat, roads, report = roadnet.build(g, np.full((2000, 2000), 68.0, np.float32), [ground, bridge], poly, published=deck)
    start = deck.y_at(np.array([[s[0], s[1] + 200.0]]))[0]
    g_end = next(r for r in roads if r["id"] == "1")["points"][-1]
    p = np.array(next(r for r in roads if r["id"] == "2")["points"])
    assert start > 69.0, "the published curve is above the 68 m the terrain gave"
    assert g_end[1] == pytest.approx(start, abs=0.1) and p[0, 1] == pytest.approx(g_end[1], abs=0.01)
    assert g.sample(flat, np.array([g_end[0]]), np.array([g_end[2]]))[0] == pytest.approx(g_end[1], abs=0.1)
    assert p[-1, 1] == pytest.approx(75.0, abs=0.01)                            # the tower end is the published height
    mid = p[len(p) // 2]
    assert mid[1] == pytest.approx(deck.y_at(np.array([[mid[0], mid[2]]]))[0], abs=0.006)
    assert report["join_conflicts"] == []


# --- the built place is patched in place
def _road(rid, name, level, pts, joins=()):
    return {"id": rid, "name": name, "kind": "cycleway", "level": level, "width_m": 3.5,
            "points": [list(p) for p in pts], "joins": [list(j) for j in joins]}


def _place(root, deck, tiles_roads):
    s = deck.tower_xz("south")
    for t, roads in tiles_roads.items():
        (root / "tiles" / t).mkdir(parents=True)
        (root / "tiles" / t / "roads.json").write_text(json.dumps(roads))
        np.full((257, 257), 72.0, "<f4").tofile(root / "tiles" / t / "height.bin")
    meta = {"tiles": {"present": [[int(t[0]), int(t[2])] for t in tiles_roads], "size_m": 768.0, "cells": 256,
                      "spacing_m": 3.0, "x0": s[0] - 300.0, "z0": s[1] - 200.0}}
    (root / "meta.json").write_text(json.dumps(meta))


def test_a_built_place_gets_the_published_deck_without_a_rebuild(tmp_path, deck):
    s = deck.tower_xz("south")
    pts = [(s[0], 72.0, s[1] + 90.0 - 5.0 * k) for k in range(5)]
    along = [(s[0], 72.0, s[1] + 90.0 + 5.0 * k) for k in range(8, -1, -1)]
    ground = _road("g", "Presidio", "ground", along, joins=[(8, 7), (6, 9)])
    cross = _road("x", "Cross", "ground", [(s[0] - 10.0, 72.0, along[6][2]), (s[0], 72.0, along[6][2]), (s[0] + 10.0, 72.0, along[6][2])],
                  joins=[(1, 9)])
    bridge = _road("b", "Golden Gate Bridge East Sidewalk", "bridge", pts, joins=[(0, 7)])
    other = _road("o", "Some Bridge", "bridge", pts)
    root = tmp_path / "place"
    _place(root, deck, {"0_0": [ground, cross, bridge, other], "0_1": [bridge]})
    assert sorted(tiles.redeck_from_place(root, deck)) == ["b", "g", "x"]
    want = list(np.round(deck.y_at(np.array(pts)[:, [0, 2]]), 2))
    got = {r["id"]: r for r in json.loads((root / "tiles" / "0_0" / "roads.json").read_text())}
    gy = [p[1] for p in got["g"]["points"]]
    by = [p[1] for p in got["b"]["points"]]
    assert gy[-1] == pytest.approx(want[0], abs=0.15), "the ground road ends at the deck, not 40 m below it"
    assert by[0] == gy[-1], "the deck's joined vertex has the ground's height, so the join has no step"
    assert by[1:] == pytest.approx(want[1:], abs=1e-9)
    assert json.loads((root / "tiles" / "0_1" / "roads.json").read_text())[0]["points"] == got["b"]["points"]
    assert gy[0] == 72.0, "the far end of the road is left as it was"
    assert got["g"]["points"][6][1] == got["x"]["points"][1][1], "a road crossing the ramp meets it at one height"
    assert got["o"]["points"][2][1] == 72.0, "a bridge that is not the Golden Gate is not touched"
    h = np.fromfile(root / "tiles" / "0_0" / "height.bin", "<f4").reshape(257, 257)
    col, row = int(round((s[0] - (s[0] - 300.0)) / 3.0)), int(round((s[1] + 90.0 - (s[1] - 200.0)) / 3.0))
    assert h[row, col] > want[0] - 4.0, "the terrain under the end of the ramp rises to it (it was 20 m)"
    assert h[0, 0] == 72.0
    assert tiles.redeck_from_place(root, deck) == [], "a second run changes nothing"


def test_patching_a_built_place_twice_changes_nothing_the_second_time(tmp_path, deck):
    s = deck.tower_xz("south")
    x, z0 = s[0] + 1.3, s[1] + 91.7                      # off the 3 m grid
    along = [(x + 0.4 * k, 72.0, z0 + 5.0 * k) for k in range(8, -1, -1)]
    bridge_pts = [(x, 72.0, z0 - 5.0 * k) for k in range(5)]
    ground = _road("g", "Presidio", "ground", along, joins=[(8, 7), (6, 9)])
    cross = _road("x", "Cross", "ground", [(along[6][0] - 10.0, 72.0, along[6][2]), (along[6][0], 72.0, along[6][2]),
                                           (along[6][0] + 10.0, 72.0, along[6][2])], joins=[(1, 9)])
    bridge = _road("b", "Golden Gate Bridge East Sidewalk", "bridge", bridge_pts, joins=[(0, 7)])
    root = tmp_path / "place"
    _place(root, deck, {"0_0": [ground, cross, bridge]})
    files = [root / "tiles" / "0_0" / "roads.json", root / "tiles" / "0_0" / "height.bin"]
    target = float(deck.y_at(np.array(bridge_pts)[:, [0, 2]])[0])
    tiles.redeck_from_place(root, deck)
    once = [f.read_bytes() for f in files]
    got = {r["id"]: r for r in json.loads(files[0].read_text())}
    assert got["g"]["points"][-1][1] == pytest.approx(target, abs=0.02), "the join meets the published height"
    assert got["b"]["points"][0][1] == got["g"]["points"][-1][1]
    assert got["g"]["points"][6][1] == got["x"]["points"][1][1]
    for _ in range(2):
        assert tiles.redeck_from_place(root, deck) == []
        assert [f.read_bytes() for f in files] == once, "roads and terrain are byte-identical after a repeat patch"
