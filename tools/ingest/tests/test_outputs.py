"""Validates the real data/presidio/ files (run `uv run python -m ingest.build` first)."""
import collections
import json
from pathlib import Path

import numpy as np
import pytest

from ingest import osm, route as routing
from ingest.geo import Grid

DATA = Path(__file__).resolve().parents[3] / "data" / "presidio"
pytestmark = pytest.mark.skipif(not (DATA / "meta.json").exists(), reason="data/presidio not built")


@pytest.fixture(scope="module")
def world():
    meta = json.loads((DATA / "meta.json").read_text())
    g = Grid(**meta["grid"])
    h = np.fromfile(DATA / "height.bin", dtype="<f4").reshape(g.rows, g.cols)
    load = lambda n: json.loads((DATA / n).read_text())
    return meta, g, h, load("roads.json"), load("buildings.json"), load("areas.json"), load("route.json")


def test_sizes_match_meta_and_heights_are_sane(world):
    meta, g, h, *_ = world
    assert (DATA / "height.bin").stat().st_size == g.rows * g.cols * 4
    assert g.spacing_m == 3.0
    assert not np.isnan(h).any()
    assert -5.0 <= h.min() and 100 < h.max() < 135
    assert meta["height_min"] == pytest.approx(float(h.min())) and meta["height_max"] == pytest.approx(float(h.max()))
    assert abs(g.x0 + g.x1) < 1e-6 and abs(g.z0 + g.z1) < 1e-6      # centered on the origin


def test_north_is_up_in_the_grid(world):
    _, g, h, *_ = world
    assert h[:30].mean() < h[-30:].mean()           # Crissy Field and the bay (north, row 0) are low
    assert h[:, :30].mean() < h[:, -30:].mean() + 40  # ocean side (west) is low-ish; sanity only
    assert h[:, :10].min() < 0.3 and h[:10].min() < 0.3


def test_every_road_point_sits_on_the_height_grid(world):
    _, g, h, roads, *_ = world
    worst = 0.0
    for r in roads:
        p = np.array(r["points"])
        worst = max(worst, float(np.max(np.abs(p[:, 1] - g.sample(h, p[:, 0], p[:, 2])))))
        steps = np.linalg.norm(np.diff(p, axis=0), axis=1)
        assert steps.max() <= 5.0 + 1e-6
    assert worst < 0.3
    assert len(roads) > 300


def test_roads_are_only_rideable_kinds(world):
    roads = world[3]
    kinds = {r["kind"] for r in roads}
    assert kinds <= {"primary", "secondary", "tertiary", "unclassified", "residential", "service",
                     "living_street", "cycleway", "path", "track", "footway"}
    assert len({r["id"] for r in roads}) == len(roads)


def test_buildings_wind_ccw_and_have_heights(world):
    b = world[4]
    assert len(b) > 1000
    assert all(osm.is_ccw_from_above(x["footprint"]) and x["footprint"][0] != x["footprint"][-1] for x in b)
    assert all(x["height_m"] > 0 and -5 <= x["base_y"] < 140 for x in b)


def test_areas_have_known_kinds(world):
    kinds = collections.Counter(a["kind"] for a in world[5])
    assert set(kinds) <= {"wood", "grass", "sand", "water", "parking"}
    assert kinds["water"] >= 1 and kinds["wood"] >= 1


def test_route_is_a_closed_continuous_loop_on_named_roads(world):
    meta, g, h, roads, _, _, r = world
    p = np.array(r["points"])
    d = np.linalg.norm(np.diff(p, axis=0), axis=1)
    assert np.allclose(p[0], p[-1], atol=0.01)
    assert d.max() <= 6.0
    assert 7500 < r["length_m"] < 11000
    assert r["cum_dist"][-1] == pytest.approx(r["length_m"], abs=0.1)
    assert np.max(np.abs(p[:, 1] - g.sample(h, p[:, 0], p[:, 2]))) < 0.3
    length = collections.Counter()
    for i in range(1, len(p)):
        length[r["streets"][i]] += r["cum_dist"][i] - r["cum_dist"][i - 1]
    for street, minimum in {"Mason Street": 1000, "Lincoln Boulevard": 2000,
                            "Washington Boulevard": 1000, "Arguello Boulevard": 500}.items():
        assert length[street] >= minimum, (street, length[street])
    assert {x["key"] for x in r["drops"]} == {"flat", "climb", "descent", "corners"}


def test_route_uses_no_bridge_or_tunnel_ways(world):
    # every route point lies within a few meters of a kept road, and no skipped way is ever drawn
    roads, r = world[3], world[6]
    raw = json.loads((Path(__file__).resolve().parents[1] / "cache" / "overpass.json").read_text()) \
        if (Path(__file__).resolve().parents[1] / "cache" / "overpass.json").exists() else None
    kept_ids = {x["id"].split(".")[0] for x in roads}
    if raw:
        banned = {str(e["id"]) for e in raw["elements"]
                  if e["type"] == "way" and "highway" in e.get("tags", {})
                  and (e["tags"].get("bridge", "no") != "no" or e["tags"].get("tunnel", "no") != "no")}
        assert not (banned & kept_ids)
    from scipy.spatial import cKDTree
    pts = np.array([q[:3:2] for x in roads for q in x["points"]])
    dist, _ = cKDTree(pts).query(np.array(r["points"])[:, [0, 2]])
    assert dist.max() < 5.0


def test_max_grade_under_20_percent(world):
    r = world[6]
    p = np.array(r["points"])
    grade = routing.max_grade(np.array(r["cum_dist"]), p[:, 1], 20.0)
    print(f"\nmax 20 m route grade: {grade:.1%}; total climb {r['climb_m']:.0f} m; length {r['length_m']:.0f} m")
    assert grade < 0.20
