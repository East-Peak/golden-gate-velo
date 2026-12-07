"""Builds the Golden Gate Bridge with Blender and asserts the published dimensions on what export_glb.export returns.

    python3 -m pytest tools/landmarks/test_golden_gate_bridge.py      (needs `blender` on PATH; builds in about a minute)
"""
import json
import shutil
import struct
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
GLB = ROOT / "game/landmarks/golden_gate_bridge/modeled.glb"


@pytest.fixture(scope="module")
def measured():
    blender = shutil.which("blender")
    if blender is None:
        pytest.skip("blender is not on PATH")
    run = subprocess.run([blender, "--background", "--python", str(ROOT / "tools/landmarks/golden_gate_bridge.py")],
                         cwd=ROOT, capture_output=True, text=True, check=True)
    line = next(l for l in run.stdout.splitlines() if l.startswith("MEASURED "))
    return json.loads(line[len("MEASURED "):])


def glb_json(path: Path) -> dict:
    data = path.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + length])


def test_tower_top_is_746_feet_above_water(measured):
    assert measured["hi_y"] == pytest.approx(227.0, abs=0.3)          # 746 ft = 227 m, the highest thing in the model
    assert measured["tower_top"] == pytest.approx(227.0, abs=0.3)


def test_towers_are_a_main_span_apart(measured):
    assert measured["tower_spacing"] == pytest.approx(1280.0, abs=6.0)  # 4,200 ft = 1,280 m, to the anchor's named points


def test_overall_length_runs_anchorage_to_marin_end(measured):
    assert 2000.0 < measured["length"] < 2800.0                        # 2,737 m abutment to abutment; the named points span fewer


# The roadway is the published vertical curve (0c-deck, published_decks.py): feet above MLLW, meters NAVD88 (+0.018 m),
# one parabola through 246 ft at each tower and 266.70 ft at mid-span, 4,200 ft apart (Strauss 1937 p. 79; the District).
FT = 0.3048
MID, TOWER, SPAN = 266.70 * FT + 0.018, 246.0 * FT + 0.018, 4200.0 * FT


def published_roadway(station: float) -> float:
    return MID - (MID - TOWER) / (SPAN / 2) ** 2 * (station - SPAN / 2) ** 2


def test_roadway_rises_to_midspan_at_266_70_feet(measured):
    assert measured["deck_mid"] == pytest.approx(81.31, abs=0.15)
    assert measured["deck_mid"] > measured["deck_south_tower"] + 5.0


def test_roadway_is_246_feet_at_both_towers(measured):
    assert measured["deck_south_tower"] == pytest.approx(74.99, abs=0.15)
    assert measured["deck_north_tower"] == pytest.approx(74.99, abs=0.15)


def test_roadway_falls_away_toward_the_south_abutment_on_the_same_curve(measured):
    assert measured["deck_south_end"] == pytest.approx(published_roadway(measured["deck_south_end_s"]), abs=0.15)
    assert measured["deck_south_end"] < measured["deck_south_tower"] - 8.0


def test_cable_low_point_sits_just_above_the_deck(measured):
    assert measured["deck_mid"] + 1.0 < measured["cable_low"] < measured["deck_mid"] + 6.0


def test_cable_spans_tower_to_tower_and_hangs_in_a_curve(measured):
    assert measured["cable_top_at_tower"] == pytest.approx(224.0, abs=1.5)
    assert 135.0 < measured["cable_sag"] < 150.0                    # 475 ft (145 m) is the figure usually given


def test_roadway_is_named_and_the_glb_fits_the_budget(measured):
    assert measured["triangles"] <= 60000
    assert GLB.stat().st_size < 3 * 1024 * 1024
    names = [n.get("name") for n in glb_json(GLB)["nodes"]]
    assert "roadway" in names
