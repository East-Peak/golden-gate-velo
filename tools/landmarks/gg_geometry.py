"""Mesh-building primitives for the bridge, in the bridge's own frame (no Blender needed until `to_object`).

Frame: s along the bridge axis (south tower to north tower), t across it (positive toward the west), z up.
(s, t, z) is right-handed, so a polygon counter-clockwise in (s, t) seen from above has its outward side on the right
of each edge. `Frame` places that frame in the landmark's Blender axes (X east, Y north, Z up).
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

Vec = tuple


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def norm(a):
    n = math.sqrt(dot(a, a))
    return (a[0] / n, a[1] / n, a[2] / n) if n else (0.0, 0.0, 1.0)


@dataclass
class Frame:
    """Origin and unit axis direction (east, north) of the bridge; t points to the axis' left (west side)."""
    origin: tuple
    axis: tuple

    def world(self, p) -> tuple:
        s, t, z = p
        ae, an = self.axis
        return (self.origin[0] + s * ae - t * an, self.origin[1] + s * an + t * ae, z)


@dataclass
class Mesh:
    verts: list = field(default_factory=list)
    faces: list = field(default_factory=list)  # 3 or 4 vertex indices, wound outward
    smooth: bool = False

    def tris(self) -> int:
        return sum(len(f) - 2 for f in self.faces)

    def vert(self, p) -> int:
        self.verts.append(tuple(p))
        return len(self.verts) - 1

    def face(self, *pts, flip: bool = False) -> None:
        idx = [self.vert(p) for p in pts]
        self.faces.append(tuple(reversed(idx)) if flip else tuple(idx))

    def merge(self, other: "Mesh") -> None:
        base = len(self.verts)
        self.verts += other.verts
        self.faces += [tuple(i + base for i in f) for f in other.faces]

    # ---- solids -------------------------------------------------------------------------------------------------
    def box(self, s0, s1, t0, t1, z0, z1, caps: bool = True) -> None:
        """Axis-aligned box. caps=False leaves the s ends open (for members whose ends sit inside a joint)."""
        p = lambda a, b, c: (a, b, c)
        v = {(i, j, k): p((s0, s1)[i], (t0, t1)[j], (z0, z1)[k]) for i in (0, 1) for j in (0, 1) for k in (0, 1)}
        self.face(v[0, 0, 1], v[0, 0, 0], v[1, 0, 0], v[1, 0, 1])      # t0 side, normal -t
        self.face(v[0, 1, 0], v[0, 1, 1], v[1, 1, 1], v[1, 1, 0])      # t1 side
        self.face(v[0, 0, 1], v[1, 0, 1], v[1, 1, 1], v[0, 1, 1])      # top
        self.face(v[0, 0, 0], v[0, 1, 0], v[1, 1, 0], v[1, 0, 0])      # bottom
        if caps:
            self.face(v[0, 0, 0], v[0, 0, 1], v[0, 1, 1], v[0, 1, 0])  # s0 end
            self.face(v[1, 0, 0], v[1, 1, 0], v[1, 1, 1], v[1, 0, 1])  # s1 end

    def prism(self, poly, z0, z1, caps: bool = True) -> None:
        """Extrudes a plan polygon (counter-clockwise in (s, t)) from z0 to z1."""
        n = len(poly)
        for i in range(n):
            (a, b), (c, d) = poly[i], poly[(i + 1) % n]
            self.face((a, b, z0), (c, d, z0), (c, d, z1), (a, b, z1))
        if caps:
            self.faces.append(tuple(self.vert((a, b, z1)) for a, b in poly))
            self.faces.append(tuple(self.vert((a, b, z0)) for a, b in reversed(poly)))

    def chamfered(self, cs, ct, ds, dt, z0, z1, ch: float, caps: bool = True) -> None:
        """A rectangular column of plan ds x dt about (cs, ct) with its four corners cut by ch."""
        hs, ht = ds / 2, dt / 2
        poly = [(cs + hs, ct - ht + ch), (cs + hs, ct + ht - ch), (cs + hs - ch, ct + ht), (cs - hs + ch, ct + ht),
                (cs - hs, ct + ht - ch), (cs - hs, ct - ht + ch), (cs - hs + ch, ct - ht), (cs + hs - ch, ct - ht)]
        self.prism(poly, z0, z1, caps)

    def beam(self, p0, p1, w: float, h: float, up=(0.0, 0.0, 1.0), caps: bool = False) -> None:
        """A square-section member from p0 to p1, w wide (across `up` and its length) and h deep."""
        d = norm(sub(p1, p0))
        side = norm(cross(d, up)) if abs(dot(d, up)) < 0.999 else norm(cross(d, (1.0, 0.0, 0.0)))
        deep = norm(cross(side, d))
        c = [add(mul(side, sw * w / 2), mul(deep, sh * h / 2)) for sw, sh in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        a = [add(p0, o) for o in c]
        b = [add(p1, o) for o in c]
        for i in range(4):
            j = (i + 1) % 4
            self.face(a[i], b[i], b[j], a[j])
        if caps:
            self.face(*reversed(a))
            self.face(*b)

    def tube(self, pts, radii, sides: int = 8, up=(0.0, 0.0, 1.0), caps: bool = True) -> None:
        """A tube through the points; radii is one value or one per point. Faces are smooth-shaded."""
        radii = [radii] * len(pts) if isinstance(radii, (int, float)) else radii
        rings = []
        for i, p in enumerate(pts):
            d = norm(sub(pts[min(i + 1, len(pts) - 1)], pts[max(i - 1, 0)]))
            side = norm(cross(d, up)) if abs(dot(d, up)) < 0.999 else norm(cross(d, (1.0, 0.0, 0.0)))
            deep = norm(cross(side, d))
            rings.append([self.vert(add(p, add(mul(side, math.cos(a) * radii[i]), mul(deep, math.sin(a) * radii[i]))))
                          for a in (2 * math.pi * k / sides for k in range(sides))])
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(sides):
                m = (k + 1) % sides
                self.faces.append((r0[k], r1[k], r1[m], r0[m]))
        if caps:
            self.faces.append(tuple(reversed(rings[0])))
            self.faces.append(tuple(rings[-1]))
        self.smooth = True

    def orient_outward(self, center) -> None:
        """For convex closed pieces: flips any face whose normal points toward `center`."""
        out = []
        for f in self.faces:
            vs = [self.verts[i] for i in f]
            n = cross(sub(vs[1], vs[0]), sub(vs[2], vs[0]))
            c = mul(add(add(vs[0], vs[1]), vs[2]), 1 / 3)
            out.append(tuple(reversed(f)) if dot(n, sub(c, center)) < 0 else f)
        self.faces = out


def ellipse(cs, ct, rs, rt, n: int = 24):
    """Counter-clockwise plan ellipse in (s, t)."""
    return [(cs + rs * math.cos(2 * math.pi * k / n), ct + rt * math.sin(2 * math.pi * k / n)) for k in range(n)]
