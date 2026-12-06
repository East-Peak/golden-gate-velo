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
