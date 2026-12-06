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
    assert (g.x0, g.z0, g.rows) == (-1851.0, -1389.0, 927)          # the first box's corner: nothing moved
    assert meta["origin_lat"] == 37.799499999999995 and meta["origin_lon"] == -122.466
    assert g.x1 > 3000                                               # reaches Marina Green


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
    assert set(kinds) <= set(osm.AREA_PAINT_ORDER)
    assert kinds["water"] >= 1 and kinds["lawn"] >= 1 and kinds["wetland"] >= 1
    order = [osm.AREA_PAINT_ORDER.index(a["kind"]) for a in world[5]]
    assert order == sorted(order)                                    # listed in paint order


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
    assert [x["key"] for x in r["drops"]] == ["flat", "climb", "descent", "corners", "marina"]
    marina = r["drops"][4]
    assert "Marina Boulevard" in marina["name"] and 225 < marina["heading_deg"] < 315   # westbound
    assert marina["x"] > 2300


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


def _trees():
    t = json.loads((DATA / "trees.json").read_text())
    return t, np.array(t["trees"], float)


def test_every_tree_comes_from_a_source_with_a_real_size(world):
    t, rows = _trees()
    assert set(t["sources"]) <= {"lidar+sf_street_tree", "lidar+osm_tree", "lidar+vegmap", "lidar+shape", "sf_street_tree"}
    assert len(rows) > 5000
    h, crown = rows[:, 2], rows[:, 3]
    assert h.min() >= 3.0 and h.max() < 66.0
    assert crown.min() >= 1.0 and np.median(crown) < 15.0


def test_no_tree_stands_in_a_building_or_the_bay(world):
    _, g, h, roads, buildings, *_ = world
    from shapely import STRtree, points
    from shapely.geometry import Polygon
    _, rows = _trees()
    polys = [Polygon(b["footprint"]).buffer(-1.0) for b in buildings]
    hits = STRtree(polys).query(points(rows[:, 0], rows[:, 1]), predicate="within")
    assert len(hits[0]) < 0.002 * len(rows)
    assert (g.sample(h, rows[:, 0], rows[:, 1]) > 0.0).mean() > 0.995


def test_marina_green_is_open_lawn_with_few_trees(world):
    meta, g, *_ = world
    from ingest.geo import LocalProjection
    p = LocalProjection(meta["origin_lat"], meta["origin_lon"])
    x0, z0 = p.to_local(-122.4415, 37.8070)   # inside the OSM park (way 16761472): the lawn, not the harbor
    x1, z1 = p.to_local(-122.4368, 37.8064)   # north of the Marina Boulevard sidewalk trees
    cov, cg = _cover(meta)
    c0, c1 = int((x0 - cg["x0"]) / cg["spacing_m"]), int((x1 - cg["x0"]) / cg["spacing_m"])
    r0, r1 = int((z0 - cg["z0"]) / cg["spacing_m"]), int((z1 - cg["z0"]) / cg["spacing_m"])
    patch = cov[r0:r1, c0:c1]
    assert (patch == 1).mean() > 0.6, np.bincount(patch.ravel(), minlength=10)
    _, rows = _trees()
    inside = (rows[:, 0] > x0) & (rows[:, 0] < x1) & (rows[:, 1] > z0) & (rows[:, 1] < z1)
    area_ha = (x1 - x0) * (z1 - z0) / 1e4
    assert inside.sum() < 3 * area_ha


def _cover(meta):
    cg = meta["cover"]
    return np.fromfile(DATA / "cover.bin", dtype=np.uint8).reshape(cg["rows"], cg["cols"]), cg


def test_cover_grid_is_twice_as_fine_as_the_height_grid_with_the_same_corner(world):
    meta, g, *_ = world
    cov, cg = _cover(meta)
    assert (cg["x0"], cg["z0"], cg["spacing_m"]) == (g.x0, g.z0, g.spacing_m / 2)
    assert (cg["cols"], cg["rows"]) == (2 * g.cols - 1, 2 * g.rows - 1)
    assert cov.max() <= 9


def test_the_crissy_tidal_lagoon_is_open_water(world):
    meta, *_ = world
    from ingest.geo import LocalProjection
    p = LocalProjection(meta["origin_lat"], meta["origin_lon"])
    cov, cg = _cover(meta)
    (x,), (z,) = p.to_local([-122.4567], [37.8048])   # the open water of the lagoon in the 2023 image
    c, r = int((x - cg["x0"]) / cg["spacing_m"]), int((z - cg["z0"]) / cg["spacing_m"])
    patch = cov[r - 6:r + 7, c - 6:c + 7]
    assert (patch == 9).mean() > 0.8, np.bincount(patch.ravel(), minlength=10)


def test_cover_leaves_unknown_ground_plain(world):
    meta, *_ = world
    cov, _ = _cover(meta)
    cov = cov.ravel()
    counts = np.bincount(cov, minlength=10) / cov.size
    print("\ncover shares (plain lawn grass scrub wood sand paved wetland bare water):", np.round(counts, 3))
    assert counts[4] > 0.05 and counts[1] > 0.02 and counts[5] > 0.003
