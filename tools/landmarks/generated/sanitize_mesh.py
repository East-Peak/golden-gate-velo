"""Rewrite an untrusted mesh (text OBJ or fixed-layout binary PLY) as a fresh OBJ from parsed numbers only.

  python3 -I sanitize_mesh.py <fetched .obj|.ply> <clean .obj>

Accepts only vertices and triangles. Anything else is rejected, and nothing is written. Plain Python on purpose:
no mesh library ever opens a file that came off a rented machine.
"""
import math
import struct
import sys
from pathlib import Path

MAX_VERTICES = 5_000_000
MAX_COORD = 1e6
PLY_HEADER = ("ply", "format binary_little_endian 1.0", "element vertex {nv}", "property float x", "property float y",
              "property float z", "element face {nf}", "property list uchar int vertex_indices", "end_header")


class Rejected(Exception):
    pass


def _check_vertex(v):
    if not all(math.isfinite(c) and abs(c) <= MAX_COORD for c in v):
        raise Rejected(f"vertex {v} is not a finite number within {MAX_COORD:g}")
    return tuple(float(c) for c in v)


def _number(text):
    try:
        return float(text)
    except ValueError:
        raise Rejected(f"not a number: {text[:20]!r}") from None


def _parse_obj(raw, max_vertices):
    vertices, faces = [], []
    for n, line in enumerate(raw.decode("ascii", errors="replace").splitlines(), 1):
        parts = line.split()
        if not parts or parts[0].startswith("#"):
            continue
        if parts[0] == "v" and len(parts) == 4:
            if len(vertices) >= max_vertices:
                raise Rejected(f"more than {max_vertices} vertices")
            vertices.append(_check_vertex([_number(p) for p in parts[1:]]))
        elif parts[0] == "f" and len(parts) == 4 and all(p.isdigit() for p in parts[1:]):
            faces.append(tuple(int(p) - 1 for p in parts[1:]))
        else:
            raise Rejected(f"line {n} is not a plain vertex or triangle: {line[:40]!r}")
    return vertices, faces


def _parse_ply(raw, max_vertices):
    end = raw.find(b"end_header\n")
    if end < 0:
        raise Rejected("no PLY header")
    lines = raw[:end + 10].decode("ascii", errors="replace").split("\n")
    try:
        nv = int(lines[2].split()[2])
        nf = int(lines[6].split()[2])
    except (IndexError, ValueError):
        raise Rejected("PLY header is not the fixed layout") from None
    if lines != [t.format(nv=nv, nf=nf) for t in PLY_HEADER] or nv < 0 or nf < 0:
        raise Rejected("PLY header is not the fixed layout")
    if nv > max_vertices:
        raise Rejected(f"more than {max_vertices} vertices")
    body = memoryview(raw)[end + 11:]
    if len(body) != nv * 12 + nf * 13:
        raise Rejected("PLY body is not exactly the declared size")
    vertices = [_check_vertex(struct.unpack_from("<3f", body, i * 12)) for i in range(nv)]
    faces = []
    for i in range(nf):
        count, a, b, c = struct.unpack_from("<B3i", body, nv * 12 + i * 13)
        if count != 3:
            raise Rejected("PLY face is not a triangle")
        faces.append((a, b, c))
    return vertices, faces


def sanitize(src, out, max_vertices=MAX_VERTICES):
    src = Path(src)
    parse = {".obj": _parse_obj, ".ply": _parse_ply}.get(src.suffix.lower())
    if parse is None:
        raise Rejected(f"{src.suffix} is not .obj or .ply")
    vertices, faces = parse(src.read_bytes(), max_vertices)
    if not vertices or not faces:
        raise Rejected("no vertices or no triangles")
    for f in faces:
        if not all(0 <= i < len(vertices) for i in f) or len(set(f)) != 3:
            raise Rejected(f"bad triangle {f}")
    lines = [f"v {x!r} {y!r} {z!r}" for x, y, z in vertices] + [f"f {a + 1} {b + 1} {c + 1}" for a, b, c in faces]
    Path(out).write_text("\n".join(lines) + "\n")
    return len(vertices), len(faces)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    try:
        print("sanitized: %d vertices, %d triangles" % sanitize(*sys.argv[1:]))
    except Rejected as e:
        sys.exit(f"rejected: {e}")
