"""The hidden OSM ways as drawn surface: ribbons along each way's own polyline and riding heights, and a plain viaduct
under them. Reads the built roads in data/sfcases (tools/ingest/README.md, "Tiled places"); pure Python, bridge frame.
"""
from __future__ import annotations

import json
import math
from array import array
from pathlib import Path

from gg_geometry import Mesh


def load_ways(root: Path, hidden: list) -> dict:
    """{road id: (kind, [(x, y, z)])} for every road in the cases tiles whose id (before any .k) is hidden, each once."""
    ways = {}
    for roads in sorted((root / "data/sfcases/tiles").glob("*/roads.json")):
        for r in json.loads(roads.read_text()):
            if str(r["id"]).split(".")[0] in hidden and str(r["id"]) not in ways:
                ways[str(r["id"])] = (r["kind"], [tuple(p) for p in r["points"]])
    return ways


def simplify(pts: list, tol: float) -> list:
    """Douglas-Peucker in 3D: every dropped point is within tol of the kept polyline (heights included)."""
    if len(pts) < 3:
        return list(pts)
    (ax, ay, az), (bx, by, bz) = pts[0], pts[-1]
    d = (bx - ax, by - ay, bz - az)
    dd = sum(c * c for c in d) or 1.0
    far, far_i = 0.0, 0
    for i in range(1, len(pts) - 1):
        v = (pts[i][0] - ax, pts[i][1] - ay, pts[i][2] - az)
        u = max(0.0, min(1.0, sum(a * b for a, b in zip(v, d)) / dd))
        dist = math.dist(v, tuple(u * c for c in d))
        if dist > far:
            far, far_i = dist, i
    if far <= tol:
        return [pts[0], pts[-1]]
    return simplify(pts[: far_i + 1], tol)[:-1] + simplify(pts[far_i:], tol)


def extend(pts: list, dist: float, front: bool = True, back: bool = True) -> list:
    """The polyline carried on past its ends by dist along the end segments (height too), so a way's own end points sit
    inside the ribbon, not on its edge."""
    pts = list(pts)
    def beyond(a, b):
        n = math.dist(a, b) or 1.0
        return tuple(b[k] + (b[k] - a[k]) * dist / n for k in range(3))
    if back:
        pts.append(beyond(pts[-2], pts[-1]))
    if front:
        pts.insert(0, beyond(pts[1], pts[0]))
    return pts


def _left(pts: list, i: int) -> tuple:
    """Unit left normal in (s, t) at point i: the mean of its two segments' directions turned a quarter turn."""
    d = [0.0, 0.0]
    for a, b in ((max(i - 1, 0), i), (i, min(i + 1, len(pts) - 1))):
        dx, dy = pts[b][0] - pts[a][0], pts[b][1] - pts[a][1]
        n = math.hypot(dx, dy) or 1.0
        d[0] += dx / n
        d[1] += dy / n
    n = math.hypot(*d) or 1.0
    return (-d[1] / n, d[0] / n)


def offset(pts: list, dist: float) -> list:
    """The polyline moved sideways by dist (left positive), heights kept."""
    out = []
    for i, p in enumerate(pts):
        nx, ny = _left(pts, i)
        out.append((p[0] + nx * dist, p[1] + ny * dist, p[2]))
    return out


def ribbon(mesh: Mesh, pts: list, half: float, thick: float) -> None:
    """A closed slab along the polyline (s, t, z): top exactly at each point's z, `thick` deep, 2 * half wide."""
    left, right = offset(pts, half), offset(pts, -half)
    low = lambda p: (p[0], p[1], p[2] - thick)
    for i in range(len(pts) - 1):
        j = i + 1
        mesh.face(left[i], right[i], right[j], left[j])                                 # top, normal up
        mesh.face(low(left[i]), low(left[j]), low(right[j]), low(right[i]))             # underside
        mesh.face(left[i], left[j], low(left[j]), low(left[i]))                         # left side
        mesh.face(right[j], right[i], low(right[i]), low(right[j]))                     # right side
    for end, flip in ((0, True), (len(pts) - 1, False)):                                # end caps
        mesh.face(left[end], right[end], low(right[end]), low(left[end]), flip=flip)


def along(pts: list, spacing: float) -> list:
    """(point, unit direction) every `spacing` meters of arc length, starting spacing/2 in."""
    out, want, run = [], spacing / 2, 0.0
    for a, b in zip(pts, pts[1:]):
        seg = math.dist(a[:2], b[:2])
        while run + seg >= want and seg > 0:
            u = (want - run) / seg
            out.append((tuple(a[k] + (b[k] - a[k]) * u for k in range(3)), ((b[0] - a[0]) / seg, (b[1] - a[1]) / seg)))
            want += spacing
        run += seg
    return out


class Ground:
    """Terrain height from the cases tiles' height.bin, nearest node; None where no tile holds the point."""

    def __init__(self, root: Path):
        base = root / "data/sfcases"
        t = json.loads((base / "meta.json").read_text())["tiles"]
        self.t, self.base, self.cache = t, base, {}

    def at(self, x: float, z: float):
        t = self.t
        tx, tz = int((x - t["x0"]) // t["size_m"]), int((z - t["z0"]) // t["size_m"])
        if [tx, tz] not in t["present"]:
            return None
        if (tx, tz) not in self.cache:
            a = array("f")
            a.frombytes((self.base / "tiles" / f"{tx}_{tz}" / "height.bin").read_bytes())
            self.cache[tx, tz] = a
        col = round((x - t["x0"] - tx * t["size_m"]) / t["spacing_m"])
        row = round((z - t["z0"] - tz * t["size_m"]) / t["spacing_m"])
        return self.cache[tx, tz][row * (t["cells"] + 1) + col]


def viaduct(girders: Mesh, bents: Mesh, pts: list, half: float, ground) -> None:
    """Two plain steel girders under the slab along the ribbon, and a concrete bent every 30 m: a cap across, two columns
    down to the ground (`ground(s, t)` gives the terrain height there)."""
    for side in (-half / 2, half / 2):
        line = offset(pts, side)
        for a, b in zip(line, line[1:]):
            girders.beam((a[0], a[1], a[2] - 1.7), (b[0], b[1], b[2] - 1.7), 0.9, 1.6)
    for (s, t, z), (ds, dt) in along(pts, 30.0):
        nx, ny = -dt, ds
        cap_z = z - 2.9
        bents.beam((s + nx * half, t + ny * half, cap_z), (s - nx * half, t - ny * half, cap_z), 2.0, 1.4, caps=True)
        for k in (-half * 0.6, half * 0.6):
            cs, ct = s + nx * k, t + ny * k
            bottom = min(ground(cs, ct), cap_z - 2.0) - 1.5
            bents.box(cs - 0.9, cs + 0.9, ct - 0.9, ct + 0.9, bottom, cap_z - 0.7)
