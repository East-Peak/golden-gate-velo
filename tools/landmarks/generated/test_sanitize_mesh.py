"""The sanitizer parses an untrusted mesh itself and writes a fresh OBJ (run: pytest tools/landmarks/generated)."""
import struct
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sanitize_mesh as sm  # noqa: E402

TRI = "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"


def _ply(vertices, faces, fmt="binary_little_endian", extra_header=""):
    head = (f"ply\nformat {fmt} 1.0\nelement vertex {len(vertices)}\nproperty float x\nproperty float y\n"
            f"property float z\n{extra_header}element face {len(faces)}\nproperty list uchar int vertex_indices\nend_header\n")
    body = b"".join(struct.pack("<3f", *v) for v in vertices)
    body += b"".join(struct.pack("<B3i", 3, *f) for f in faces)
    return head.encode() + body


def test_a_plain_obj_is_rewritten_from_parsed_numbers(tmp_path):
    src, out = tmp_path / "a.obj", tmp_path / "b.obj"
    src.write_text("# note\n\n" + TRI)
    sm.sanitize(src, out)
    assert out.read_text() == "v 0.0 0.0 0.0\nv 1.0 0.0 0.0\nv 0.0 1.0 0.0\nf 1 2 3\n"


@pytest.mark.parametrize("line", ["vn 0 0 1", "o thing", "mtllib x.mtl", "usemtl a", "vt 0 0", "g a", "s off", "l 1 2",
                                  "v 1 2", "v 1 2 3 4", "f 1 2", "f 1/1 2/2 3/3", "f 1 2 3 1", "v a b c", "v nan 0 0",
                                  "v inf 0 0", "f 1 2 9", "f 0 1 2", "f -1 2 3"])
def test_anything_but_plain_vertices_and_triangles_is_rejected(tmp_path, line):
    src = tmp_path / "a.obj"
    src.write_text(TRI + line + "\n")
    with pytest.raises(sm.Rejected):
        sm.sanitize(src, tmp_path / "b.obj")
    assert not (tmp_path / "b.obj").exists()


def test_too_many_vertices_and_empty_meshes_are_rejected(tmp_path):
    src = tmp_path / "a.obj"
    src.write_text(TRI)
    with pytest.raises(sm.Rejected):
        sm.sanitize(src, tmp_path / "b.obj", max_vertices=2)
    src.write_text("v 0 0 0\n")
    with pytest.raises(sm.Rejected):
        sm.sanitize(src, tmp_path / "b.obj")


def test_huge_coordinates_are_rejected(tmp_path):
    src = tmp_path / "a.obj"
    src.write_text("v 1e30 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n")
    with pytest.raises(sm.Rejected):
        sm.sanitize(src, tmp_path / "b.obj")


def test_binary_ply_in_the_fixed_layout_is_read(tmp_path):
    src, out = tmp_path / "a.ply", tmp_path / "b.obj"
    src.write_bytes(_ply([(0, 0, 0), (1, 0, 0), (0, 1, 0)], [(0, 1, 2)]))
    sm.sanitize(src, out)
    assert out.read_text() == "v 0.0 0.0 0.0\nv 1.0 0.0 0.0\nv 0.0 1.0 0.0\nf 1 2 3\n"


def test_ply_with_other_layouts_or_bad_numbers_is_rejected(tmp_path):
    good = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
    cases = {
        "ascii": _ply(good, [(0, 1, 2)], fmt="ascii"),
        "extra property": _ply(good, [(0, 1, 2)], extra_header="property float w\n"),
        "index range": _ply(good, [(0, 1, 7)]),
        "negative index": _ply(good, [(0, 1, -1)]),
        "nan": _ply([(float("nan"), 0, 0), (1, 0, 0), (0, 1, 0)], [(0, 1, 2)]),
        "truncated": _ply(good, [(0, 1, 2)])[:-3],
        "trailing bytes": _ply(good, [(0, 1, 2)]) + b"x",
    }
    for name, blob in cases.items():
        src = tmp_path / f"{name.replace(' ', '_')}.ply"
        src.write_bytes(blob)
        with pytest.raises(sm.Rejected):
            sm.sanitize(src, tmp_path / "b.obj")
    assert not (tmp_path / "b.obj").exists()


def test_other_extensions_are_rejected(tmp_path):
    src = tmp_path / "a.glb"
    src.write_bytes(b"glTF")
    with pytest.raises(sm.Rejected):
        sm.sanitize(src, tmp_path / "b.obj")
