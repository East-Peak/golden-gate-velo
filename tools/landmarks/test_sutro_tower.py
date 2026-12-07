"""Sutro Tower's true dimensions, asserted on what the Blender script exports (run: pytest tools/landmarks/test_sutro_tower.py).

The expected numbers are the lidar-derived ones in the table at the top of sutro_tower.py; tolerances are a meter or two."""
import json
import subprocess
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


@pytest.fixture(scope="module")
def report(tmp_path_factory):
    out = tmp_path_factory.mktemp("sutro") / "modeled.glb"
    run = subprocess.run(["blender", "--background", "--python", str(HERE / "sutro_tower.py"), "--", str(out)],
                         capture_output=True, text=True, timeout=600)
    line = next((l for l in run.stdout.splitlines() if l.startswith("SUTRO_REPORT ")), None)
    assert line, run.stdout[-2000:] + run.stderr[-2000:]
    rep = json.loads(line[len("SUTRO_REPORT "):])
    rep["glb_bytes"] = out.stat().st_size
    return rep


def test_overall_height_is_977_feet(report):
    assert report["hi"][1] == pytest.approx(297.8, abs=0.5)


def test_three_masts_top_out_together(report):
    assert len(report["mast_tops"]) == 3
    assert all(t == pytest.approx(297.8, abs=0.5) for t in report["mast_tops"])


def test_leg_spread_at_the_base(report):
    # leg centers on a circle of about 25 m: neighboring legs about 43 m apart
    assert report["leg_spacing"]["0"] == pytest.approx(43.3, abs=2.0)


def test_waist_is_narrowest_at_the_third_platform(report):
    waist = report["leg_spacing"]["168"]
    assert waist == pytest.approx(17.7, abs=1.5)
    assert waist < report["leg_spacing"]["100"] < report["leg_spacing"]["0"]
    assert report["leg_spacing"]["230"] > waist + 5  # flares out again above it


def test_platform_heights(report):
    for got, want in zip(report["platform_tops"], [57.0, 116.0, 170.0, 233.0]):
        assert got == pytest.approx(want, abs=1.0)


def test_budget(report):
    assert report["triangles"] <= 40000
    assert report["glb_bytes"] < 3 * 1024 * 1024
