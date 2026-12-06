"""data/tiletest (the Presidio re-cut into tiles) obeys the tile contract. Run `uv run python -m ingest.tiletest`."""
from pathlib import Path

import pytest

from placecheck import (Place, check_buildings_and_trees, check_far, check_format, check_joins,
                        check_roads_are_whole_and_complete, check_shared_edges_are_byte_identical, check_steps_and_ground)

ROOT = Path(__file__).resolve().parents[3] / "data" / "tiletest"
pytestmark = pytest.mark.skipif(not (ROOT / "meta.json").exists(), reason="data/tiletest not built")


@pytest.fixture(scope="module")
def place():
    return Place(ROOT)


def test_format_and_files(place):
    check_format(place)
    assert len(place.present) == 9


def test_shared_edges_are_byte_identical(place):
    assert check_shared_edges_are_byte_identical(place) >= 12


def test_roads_are_stored_whole_with_level_layer_rideable(place):
    seen, levels = check_roads_are_whole_and_complete(place)
    assert levels.get("bridge", 0) >= 1 and levels.get("tunnel", 0) >= 1 and levels["ground"] > 300
    assert any(not r["rideable"] for r in seen.values())          # the Presidio Parkway is in


def test_joins_meet_without_a_step_and_ground_roads_sit_on_the_terrain(place):
    seen, _ = check_roads_are_whole_and_complete(place)
    check_joins(seen)
    check_steps_and_ground(seen, place)


def test_buildings_trees_and_far(place):
    nb, nt = check_buildings_and_trees(place)
    assert nb > 300 and nt > 3000
    check_far(place)
