import json
from pathlib import Path

import numpy as np
import pytest

from ingest import sfcases, tiles


def test_checkpoint_spots_are_spread_along_the_ride_and_include_both_ends():
    pts = [[float(x), 0.0, 0.0] for x in range(0, 1001, 5)]
    spots = sfcases.spots_along(pts, every_m=250.0)
    assert spots[0] == (0.0, 0.0) and spots[-1] == (1000.0, 0.0) and 4 <= len(spots) <= 6


def test_tiles_of_a_ride_are_the_tiles_its_points_fall_in():
    s = tiles.TileScheme(0.0, 0.0, 4, 4)
    pts = [[10.0, 0, 10.0], [800.0, 0, 20.0], [800.0, 0, 800.0]]
    assert sfcases.ride_tiles(s, pts) == {(0, 0), (1, 0), (1, 1)}


def test_a_case_needs_each_field_the_game_test_reads():
    case = {"name": "x", "description": "d", "start": {"x": 0, "z": 0}, "end": {"x": 1, "z": 1}, "road_ids": ["1"],
            "length_m": 1.0, "tiles": [[0, 0]], "checkpoints": [{"x": 0, "z": 0, "y": 1.0, "tol_m": 0.5, "source": "lidar"}]}
    sfcases.validate_case(case)
    bad = dict(case)
    del bad["checkpoints"]
    with pytest.raises(ValueError):
        sfcases.validate_case(bad)
    empty = dict(case, checkpoints=[])
    with pytest.raises(ValueError):
        sfcases.validate_case(empty)


class _Deck:
    """Stands in for published_decks.GoldenGateDeck: covers the road named 'Deck', 70 m up."""

    def covers(self, road):
        return road["name"] == "Deck"

    def y_at(self, xz):
        return np.full(len(xz), 70.0)


def test_a_published_deck_gets_published_checkpoints_and_the_lidar_is_not_asked(monkeypatch):
    asked = []

    def lidar(proj, points):
        asked.extend(points)
        return [5.0] * len(points)

    monkeypatch.setattr(sfcases.lidarcheck, "checkpoints", lidar)
    ground = {"id": "g", "level": "ground", "name": "", "points": [[0, 5.0, 0], [0, 5.0, 50]]}
    deck = {"id": "d", "level": "bridge", "name": "Deck", "points": [[0, 70.0, 50], [0, 70.0, 250]]}
    ride = {"road_ids": ["g", "d"], "points": ground["points"] + deck["points"]}
    cps = sfcases.checkpoints_for(ride, {"g": ground, "d": deck}, None, _Deck())
    on_deck = [c for c in cps if c["road"] == "d"]
    assert on_deck and all(c["y"] == 70.0 and c["tol_m"] == 0.5 and "Strauss" in c["source"] for c in on_deck)
    assert all(a[2] == "ground" for a in asked), "no lidar deck reading is asked for"
    assert any(c["road"] == "g" and "lidar" in c["source"] for c in cps)
