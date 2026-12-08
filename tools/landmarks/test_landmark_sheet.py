"""The sheet tool refuses stale or mixed captures (run: pytest tools/landmarks/test_landmark_sheet.py)."""
import hashlib
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import landmark_sheet  # noqa: E402

GLB = "game/landmarks/x/modeled.glb"
NOW = 1_000_000


def _write_run(tmp_path, commits=("abc", "abc", "abc"), glb_text="model", frame_time=NOW + 5):
    """A root with one GLB and an out dir with a capture per way, one frame each."""
    root = tmp_path / "root"
    (root / GLB).parent.mkdir(parents=True)
    (root / GLB).write_text("model")
    out = tmp_path / "out"
    out.mkdir()
    for way, commit in zip(landmark_sheet.WAYS, commits):
        frame = out / f"{way}.png"
        frame.write_bytes(b"png")
        os.utime(frame, (frame_time, frame_time))
        frames = [{"asked": way, "file": str(frame), "glb": "res://" + GLB if way == "modeled" else "",
                   "glb_sha256": hashlib.sha256(glb_text.encode()).hexdigest() if way == "modeled" else ""}]
        (out / f"capture_{way}.json").write_text(json.dumps({"commit": commit, "started": NOW, "frames": frames}))
    return root, out


def _errors(root, out):
    errors = []
    landmark_sheet.merge(str(out), errors, root=str(root))
    return errors


def test_a_consistent_run_merges_without_errors(tmp_path):
    assert _errors(*_write_run(tmp_path)) == []


def test_captures_from_different_commits_are_refused(tmp_path):
    errors = _errors(*_write_run(tmp_path, commits=("abc", "def", "abc")))
    assert any("commit" in e for e in errors)


def test_a_glb_changed_since_the_capture_is_refused(tmp_path):
    root, out = _write_run(tmp_path)
    (root / GLB).write_text("a revised model")
    assert any("sha256" in e for e in _errors(root, out))


def test_a_glb_gone_since_the_capture_is_refused(tmp_path):
    root, out = _write_run(tmp_path)
    (root / GLB).unlink()
    assert any("missing" in e for e in _errors(root, out))


def test_a_frame_older_than_its_run_is_refused(tmp_path):
    errors = _errors(*_write_run(tmp_path, frame_time=NOW - 3600))
    assert any("older" in e for e in errors)


def test_a_way_label_ends_with_the_made_by_line_the_file_gives_for_that_way():
    lm = {"id": "x", "made_by": {"generated": "Direct3D-S2 (MIT) on one H100 GPU"}}
    frame = {"triangles": 40000, "glb_bytes": 2_000_000}
    label = landmark_sheet.way_label(lm, "generated", frame)
    assert label.startswith("generated: 40,000 triangles, 2.00 MB")
    assert label.endswith("made by: Direct3D-S2 (MIT) on one H100 GPU")


def test_a_way_label_without_a_made_by_line_is_the_triangle_label():
    frame = {"triangles": 40000}
    assert landmark_sheet.way_label({"id": "x"}, "modeled", frame) == landmark_sheet.triangles_label("modeled", frame)
    assert landmark_sheet.way_label({"id": "x", "made_by": {"generated": "t"}}, "modeled", frame) == landmark_sheet.triangles_label("modeled", frame)
