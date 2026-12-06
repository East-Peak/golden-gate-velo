import numpy as np
import pytest

from ingest import route
from ingest.geo import Grid

GRID = Grid(cols=201, rows=201, spacing_m=3.0, x0=-300.0, z0=-300.0)


def street(rid, name, pts, first_node, kind="residential", width=7.0):
    ids = list(range(first_node, first_node + len(pts)))
    return {"id": str(rid), "name": name, "kind": kind, "width_m": width, "surface": "",
            "node_ids": ids, "xz": [tuple(map(float, p)) for p in pts], "points": []}


def square_town():
    """A 200 m square of four named streets plus a shorter diagonal shortcut."""
    return [
        street(1, "South St", [(0, 200), (100, 200), (200, 200)], 10),
        street(2, "East St", [(200, 200), (200, 100), (200, 0)], 20),
        street(3, "North St", [(200, 0), (100, 0), (0, 0)], 30),
        street(4, "West St", [(0, 0), (0, 100), (0, 200)], 40),
    ]


def with_ids(roads):
    # share corner nodes between streets
    roads[0]["node_ids"] = [40 + 2, 11, 20]
    roads[1]["node_ids"] = [20, 21, 30]
    roads[2]["node_ids"] = [30, 31, 40]
    roads[3]["node_ids"] = [40, 41, 42]
    return roads


PLAN = route.Plan(
    start=("junction", "West St", "South St"),
    legs=[
        route.Leg("east", ("junction", "South St", "East St"), ("South St",)),
        route.Leg("north", ("junction", "East St", "North St"), ("East St",)),
        route.Leg("west", ("junction", "North St", "West St"), ("North St",)),
        route.Leg("home", ("junction", "West St", "South St"), ("West St",)),
    ],
    flat_leg="east", climb_leg="north", descent_between=("north", "west"), corners_leg="west",
    name="Test loop",
)


def flat_heights(slope=0.0):
    X, Z = GRID.cell_xz()
    return (slope * (200 - Z)).astype(np.float32)           # rises toward the north (-z)


def test_graph_edges_carry_street_names_and_lengths():
    g = route.build_graph(with_ids(square_town()))
    assert g.number_of_nodes() == 8
    assert g[40][41]["name"] == "West St"
    assert g[40][41]["length"] == pytest.approx(100.0)


def test_junction_geocodes_by_street_names():
    g = route.build_graph(with_ids(square_town()))
    n = route.resolve(g, ("junction", "South St", "East St"), near=None)
    assert g.nodes[n]["xz"] == (200.0, 200.0)


def test_preferred_streets_win_over_a_shorter_cut_through():
    roads = with_ids(square_town())
    roads.append(street(5, "Cut St", [(0, 200), (200, 0)], 50))
    roads[-1]["node_ids"] = [42, 30]                                # diagonal from SW corner to NE corner
    g = route.build_graph(roads)
    a = route.resolve(g, ("junction", "West St", "South St"), None)
    b = route.resolve(g, ("junction", "East St", "North St"), None)
    path = route.leg_path(g, a, b, prefer=("South St", "East St"))
    names = {g[u][v]["name"] for u, v in zip(path[:-1], path[1:])}
    assert names == {"South St", "East St"}


def test_loop_is_closed_continuous_and_densely_sampled():
    roads = with_ids(square_town())
    r = route.build_route(GRID, flat_heights(0.05), roads, PLAN)
    p = np.array(r["points"])
    assert np.allclose(p[0], p[-1])
    steps = np.linalg.norm(np.diff(p, axis=0), axis=1)
    assert steps.max() <= 5.0 + 1e-6 and steps.min() > 0
    assert r["length_m"] == pytest.approx(800.0, rel=0.01)
    assert r["cum_dist"][0] == 0 and r["cum_dist"][-1] == pytest.approx(r["length_m"], abs=1e-6)
    assert len(r["cum_dist"]) == len(p)
    assert r["name"] == "Test loop"


def test_route_y_comes_from_the_height_grid():
    r = route.build_route(GRID, flat_heights(0.05), with_ids(square_town()), PLAN)
    p = np.array(r["points"])
    assert np.allclose(p[:, 1], GRID.sample(flat_heights(0.05), p[:, 0], p[:, 2]), atol=0.01)


def test_climb_is_total_ascent():
    r = route.build_route(GRID, flat_heights(0.05), with_ids(square_town()), PLAN)
    assert r["climb_m"] == pytest.approx(0.05 * 200, abs=1.0)       # 200 m north at 5%


def test_max_grade_over_a_20m_window():
    d = np.arange(0, 200, 5.0)
    y = np.where(d < 100, 0.0, (d - 100) * 0.1)                     # flat then a steady 10%
    assert route.max_grade(d, y, 20.0) == pytest.approx(0.10, abs=1e-6)
    assert route.max_grade(d, -y, 20.0) == pytest.approx(0.10, abs=1e-6)   # descents count too


def test_drops_have_heading_with_north_zero_and_east_ninety():
    r = route.build_route(GRID, flat_heights(0.05), with_ids(square_town()), PLAN)
    drops = {d["key"]: d for d in r["drops"]}
    assert set(drops) == {"flat", "climb", "descent", "corners"}
    assert drops["flat"]["heading_deg"] == pytest.approx(90.0, abs=1.0)      # East leg? goes east on South St
    assert drops["climb"]["heading_deg"] == pytest.approx(0.0, abs=1.0)      # North St leg heads north (-z)
    for d in drops.values():
        assert 0 <= d["dist_m"] <= r["length_m"] and d["name"]


def test_heading_of_direction():
    assert route.heading_deg(0, -1) == pytest.approx(0)        # north is -z
    assert route.heading_deg(1, 0) == pytest.approx(90)        # east is +x
    assert route.heading_deg(0, 1) == pytest.approx(180)
    assert route.heading_deg(-1, 0) == pytest.approx(270)


def test_extreme_picks_the_end_of_a_street_by_compass_direction():
    g = route.build_graph(with_ids(square_town()))
    east = route.resolve(g, ("extreme", "North St", "east"), None)
    north = route.resolve(g, ("extreme", "West St", "north"), None)
    assert g.nodes[east]["xz"] == (200.0, 0.0)
    assert g.nodes[north]["xz"] == (0.0, 0.0)


def test_street_drop_sits_on_the_named_street_nearest_the_spot_heading_the_asked_way():
    roads = with_ids(square_town())
    for r in roads:
        r["points"] = [[x, 1.5, z] for x, z in r["xz"]]
    d = route.street_drop(roads, "North St", (120.0, -10.0), "west", "marina", "Marina Green")
    assert d["key"] == "marina" and d["name"] == "Marina Green (North St)"
    assert abs(d["z"]) < 1e-6 and 100.0 <= d["x"] <= 140.0
    assert d["heading_deg"] == pytest.approx(270.0)
    assert d["y"] == pytest.approx(1.5)
    east = route.street_drop(roads, "North St", (120.0, -10.0), "east", "k", "n")
    assert east["heading_deg"] == pytest.approx(90.0)
