"""data/sf (the whole city) and data/sfcases (its hard-case cut) obey the tile contract. Both skip, loudly, when the
data is not on this machine: data/sf is not in git (build it with `uv run python -m ingest.city`)."""
import json
from pathlib import Path

import numpy as np
import pytest

from placecheck import (Place, check_far, check_format, check_joins, check_roads_are_whole_and_complete,
                        check_shared_edges_are_byte_identical, check_steps_and_ground)

DATA = Path(__file__).resolve().parents[3] / "data"


def _place(name):
    root = DATA / name
    if not (root / "meta.json").exists():
        pytest.skip(f"data/{name} is absent (data/sf is built by ingest.city and is not in git)")
    return Place(root)


@pytest.fixture(scope="module", params=["sf", "sfcases"])
def place(request):
    return _place(request.param)


def test_format_edges_and_far(place):
    check_format(place)
    assert check_shared_edges_are_byte_identical(place) >= 1
    check_far(place)


def test_roads_joins_and_ground(place):
    seen, levels = check_roads_are_whole_and_complete(place)
    check_joins(seen, cut=place.root.name == "sfcases")
    check_steps_and_ground(seen, place)
    assert levels["ground"] > 50


def test_no_zero_heights_or_buildings_in_the_bay(place):
    for tx, tz in place.present:
        h = place.height(tx, tz)
        assert np.isfinite(h).all() and h.min() >= -5.0 - 1e-6
        b = place.load(tx, tz, "buildings.json")
        for row in b["buildings"]:
            assert row[4] > 0, (tx, tz, row[0])                 # height_m
            assert row[3] >= -1.2, (tx, tz, row[0], row[3])      # the bay surface is -1.07: only pier sheds stand there


def test_only_pier_sheds_stand_on_the_bay():
    p = _place("sf")
    on_water = sum(1 for t in p.present for row in p.load(*t, "buildings.json")["buildings"] if row[3] < 0.0)
    assert on_water < 300


def test_the_city_is_big():
    p = _place("sf")
    seen, levels = check_roads_are_whole_and_complete(p)
    assert len(p.present) > 150 and levels["bridge"] > 100 and levels["tunnel"] > 10


def test_hard_cases_are_laid_out_and_their_roads_exist():
    root = DATA / "sfcases"
    if not (root / "cases.json").exists():
        pytest.skip("data/sfcases/cases.json is absent")
    cases = json.loads((root / "cases.json").read_text())
    p = Place(root)
    seen, _ = check_roads_are_whole_and_complete(p)
    assert len(cases["cases"]) >= 5
    for c in cases["cases"]:
        assert all(i in seen for i in c["road_ids"]), c["name"]
        assert len(c["checkpoints"]) >= 3 and c["length_m"] > 100


def test_every_checkpoint_agrees_with_the_riding_surface_of_its_road():
    root = DATA / "sfcases"
    if not (root / "cases.json").exists():
        pytest.skip("data/sfcases/cases.json is absent")
    p = Place(root)
    seen, _ = check_roads_are_whole_and_complete(p)
    for c in json.loads((root / "cases.json").read_text())["cases"]:
        for cp in c["checkpoints"]:
            pts = np.array([q for rid in c["road_ids"] for q in seen[rid]["points"]])
            d = np.hypot(pts[:, 0] - cp["x"], pts[:, 2] - cp["z"])
            i = int(np.argmin(d))
            assert d[i] < 6.0, (c["name"], cp)
            y = pts[i, 1] + (0.0 if d[i] < 1e-6 else 0.0)
            if "y_max" in cp:
                assert y <= cp["y_max"], (c["name"], cp, y)
            else:
                assert abs(y - cp["y"]) <= cp["tol_m"] + 0.04 * d[i], (c["name"], cp, y)
