from pathlib import Path

import pytest

from ingest import numbers

ROOT = Path(__file__).resolve().parents[3] / "data" / "tiletest"


@pytest.mark.skipif(not (ROOT / "meta.json").exists(), reason="data/tiletest not built")
def test_numbers_of_the_fixture():
    n = numbers.measure(ROOT)
    assert n["tiles"] == 9 and n["buildings"] > 300 and n["trees"] > 3000
    assert n["road_km"]["ground"] > 20 and n["road_km"].get("bridge", 0) > 0
    assert sum(n["bytes"].values()) == n["bytes_total"] > 1e6
    assert set(n["bytes"]) >= {"height", "cover", "roads", "buildings", "trees", "far"}


def test_markdown_lists_each_figure():
    n = {"tiles": 2, "buildings": 10, "with_year_built": 4, "with_stories": 5, "with_use": 6, "trees": 7,
         "trees_by_source": {"lidar+shape": 7}, "road_km": {"ground": 1.5}, "roads": 3, "bytes": {"height": 5},
         "bytes_total": 5, "height_zero_buildings": 0}
    md = numbers.markdown(n, {"world": 12.0}, "where it ran")
    assert "| Buildings | 10 |" in md and "lidar+shape" in md and "where it ran" in md and "world" in md
