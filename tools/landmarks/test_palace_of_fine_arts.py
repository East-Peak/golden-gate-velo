"""Checks the Palace of Fine Arts model by what it measures. Runs the Blender script once and reads its report.

    cd tools/landmarks && python3 -m pytest test_palace_of_fine_arts.py
"""
import json
import subprocess
import tempfile
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LANDMARKS = json.loads((ROOT / "data/landmarks/landmarks.json").read_text())["landmarks"]
PALACE = next(l for l in LANDMARKS if l["id"] == "palace_of_fine_arts")


@pytest.fixture(scope="module")
def report():
    out = Path(tempfile.mkdtemp()) / "modeled.glb"
    run = subprocess.run(["blender", "--background", "--python", str(HERE / "palace_of_fine_arts.py"), "--", str(out)],
                         capture_output=True, text=True, check=True)
    line = next(l for l in run.stdout.splitlines() if l.startswith("PALACE_REPORT "))
    rep = json.loads(line[len("PALACE_REPORT "):])
    rep["glb_bytes"] = out.stat().st_size
    return rep


def near(value, want, tol):
    assert abs(value - want) <= tol, f"{value} not within {tol} of {want}"


def test_budget(report):
    assert report["triangles"] <= 40000
    assert report["glb_bytes"] < 3 * 1024 * 1024


def test_rotunda_height_is_the_lidar_dome_top(report):
    near(report["rotunda"]["height"], 48.7, 0.6)


def test_rotunda_diameter_across_the_piers(report):
    # HABS: 163 1/2 ft outside diameter (49.8 m); the great arches face the compass points, the piers sit between them
    near(report["rotunda"]["width_ew"], 49.8, 4.5)  # plus the two low steps down to the water
    near(report["rotunda"]["width_ns"], 49.8, 4.5)


def test_rotunda_columns_are_the_published_height(report):
    near(report["rotunda"]["column_height"], 17.25, 0.15)  # 56 ft 9 in with base and capital
    assert report["rotunda"]["columns"] == 16  # a pair at each of eight piers


def test_colonnade_column_heights(report):
    near(report["colonnade"]["bay_column_height"], 14.45, 0.15)   # 47 ft 5 in
    near(report["colonnade"]["pier_column_height"], 16.76, 0.15)  # 55 ft


def test_colonnade_reaches_the_named_ends(report):
    for key in ("colonnade_north_end", "colonnade_south_end"):
        pt, anchor = PALACE["points"][key], PALACE["anchor"]
        east, north = pt["x"] - anchor["x"], anchor["z"] - pt["z"]
        got = report["colonnade"]["tips"]
        assert min(((east - e) ** 2 + (north - n) ** 2) ** 0.5 for e, n in got) < 8.0, key


def test_colonnade_has_a_real_count(report):
    assert 80 <= report["colonnade"]["columns"] <= 160
    assert report["colonnade"]["boxes"] >= 6


def test_colors_are_in_the_vertex_data(report):
    assert report["colors"] >= 8
