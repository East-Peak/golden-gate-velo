import pytest

from ingest import cases


def road(i, pts, joins=(), rideable=True, level="ground"):
    return {"id": i, "level": level, "layer": 0, "rideable": rideable, "width_m": 7.0, "name": i,
            "points": [[x, y, z] for x, y, z in pts], "joins": [list(j) for j in joins]}


ROADS = {
    "a": road("a", [(0, 0, 0), (10, 0, 0), (20, 0, 0)], joins=[(2, 7)]),
    "b": road("b", [(20, 0, 0), (30, 0, 0), (40, 0, 0)], joins=[(0, 7), (2, 8)]),
    "c": road("c", [(40, 0, 0), (40, 0, 10)], joins=[(0, 8)]),
    "free": road("free", [(0, 0, 5), (40, 0, 5)]),                  # crosses but shares no node
    "fwy": road("fwy", [(0, 0, -5), (40, 0, -5)], rideable=False),
}


def test_route_follows_joins_and_lists_each_road_once_in_order():
    r = cases.route(ROADS, [(1.0, 0.0), (40.0, 9.0)])
    assert r["road_ids"] == ["a", "b", "c"]
    assert r["points"][0][0] == 0 and r["points"][-1][2] == 10
    assert r["length_m"] == pytest.approx(50.0)


def test_route_never_uses_unrideable_roads_or_unjoined_crossings():
    r = cases.route(ROADS, [(0.0, 0.0), (40.0, 0.0)])
    assert "fwy" not in r["road_ids"] and "free" not in r["road_ids"]


def test_route_fails_loudly_when_two_points_are_not_connected():
    with pytest.raises(ValueError):
        cases.route(ROADS, [(0.0, 0.0), (0.0, 5.0)])      # "free" is only reachable from itself


def test_corner_distance_finds_the_nearest_tile_corner():
    from ingest import tiles
    s = tiles.TileScheme(0.0, 0.0, 3, 3)
    pts = [[700.0, 0, 700.0], [900.0, 0, 900.0]]
    d, corner = cases.nearest_corner(s, pts)
    assert corner == (768.0, 768.0) and d < 0.01
