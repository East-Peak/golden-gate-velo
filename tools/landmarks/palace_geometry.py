"""Small mesh-building kit for the Palace of Fine Arts model: faces with one sRGB color each, lofts, lathes, prisms, and
the parts built from them (Corinthian capitals, fluted columns, urns, figures). Pure Python until Mesh.to_object().

Winding convention: every primitive here emits faces counterclockwise seen from outside, so normals point out.
"""
from __future__ import annotations

import math

import bpy

Vec = tuple


def xf(tx=0.0, ty=0.0, tz=0.0, rot_deg=0.0, scale=1.0):
    """A point transform: scale, rotate about Z (counterclockwise, degrees), then translate."""
    c, s = math.cos(math.radians(rot_deg)), math.sin(math.radians(rot_deg))
    return lambda p: ((c * p[0] - s * p[1]) * scale + tx, (s * p[0] + c * p[1]) * scale + ty, p[2] * scale + tz)


def shade(color: Vec, k: float) -> Vec:
    return tuple(min(1.0, max(0.0, v * k)) for v in color)


def polar(r: float, deg: float) -> tuple:
    return (r * math.cos(math.radians(deg)), r * math.sin(math.radians(deg)))


def newell(pts) -> Vec:
    nx = ny = nz = 0.0
    for i, a in enumerate(pts):
        b = pts[(i + 1) % len(pts)]
        nx += (a[1] - b[1]) * (a[2] + b[2])
        ny += (a[2] - b[2]) * (a[0] + b[0])
        nz += (a[0] - b[0]) * (a[1] + b[1])
    return (nx, ny, nz)


class Mesh:
    def __init__(self):
        self.v: list = []
        self.f: list = []
        self.c: list = []

    # ---- raw faces
    def face(self, pts, color, toward=None):
        """One face; if `toward` (a direction) is given the winding is flipped to face it."""
        pts = list(pts)
        if toward is not None:
            n = newell(pts)
            if n[0] * toward[0] + n[1] * toward[1] + n[2] * toward[2] < 0:
                pts.reverse()
        base = len(self.v)
        self.v.extend(pts)
        self.f.append(tuple(range(base, base + len(pts))))
        self.c.append(color)

    def merge(self, other: "Mesh", fn=None):
        base = len(self.v)
        self.v.extend(fn(p) if fn else p for p in other.v)
        self.f.extend(tuple(i + base for i in f) for f in other.f)
        self.c.extend(other.c)

    # ---- solids
    def loft(self, rings, colors, close=True, cap_start=None, cap_end=None):
        """Quads between consecutive rings (equal length). colors: one per layer, or callable(layer, i) -> color."""
        n = len(rings[0])
        for layer in range(len(rings) - 1):
            a, b = rings[layer], rings[layer + 1]
            for i in range(n if close else n - 1):
                j = (i + 1) % n
                col = colors(layer, i) if callable(colors) else colors[layer]
                self.face([a[i], a[j], b[j], b[i]], col)
        if cap_start:
            self.face(rings[0], cap_start, toward=_axis(rings[0], rings[1], -1))
        if cap_end:
            self.face(rings[-1], cap_end, toward=_axis(rings[-2], rings[-1], 1))

    def lathe(self, profile, segs, color, start_deg=0.0, top=None, bottom=None, tint=None):
        """Surface of revolution about Z. profile: [(r, z)] bottom to top; color: one per profile segment or a single
        color; tint(i) -> multiplier alternating around the ring (flutes, ribs)."""
        rings = []
        for r, z in profile:
            rings.append([(*polar(r, start_deg + 360.0 * i / segs), z) for i in range(segs)])
        seg_col = color if isinstance(color, list) else [color] * (len(profile) - 1)
        cf = (lambda layer, i: shade(seg_col[layer], tint(i))) if tint else seg_col
        self.loft(rings, cf, True, bottom, top)

    def prism(self, poly, z0, z1, side, top=None, bottom=None):
        """Extrusion of a convex counterclockwise polygon [(x, y)]."""
        lo = [(x, y, z0) for x, y in poly]
        hi = [(x, y, z1) for x, y in poly]
        self.loft([lo, hi], [side] if not callable(side) else (lambda l, i: side(i)), True, bottom, top)

    def box(self, lo, hi, side, top=None, bottom=None, fn=None):
        (x0, y0, z0), (x1, y1, z1) = lo, hi
        m = Mesh()
        m.prism([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], z0, z1, side, top, bottom)
        self.merge(m, fn)

    def sweep(self, path, profile, colors, up=0.0, end_caps=None):
        """A profile [(d, z)] (d to the left of travel, z up; ordered bottom-left, up the left side, over the top left to
        right, down the right side) swept along path [(x, y)]; `up` raises the whole profile."""
        rings = []
        for i, (x, y) in enumerate(path):
            a = path[max(i - 1, 0)]
            b = path[min(i + 1, len(path) - 1)]
            tx, ty = b[0] - a[0], b[1] - a[1]
            L = math.hypot(tx, ty)
            nx, ny = -ty / L, tx / L
            rings.append([(x + nx * d, y + ny * d, z + up) for d, z in profile])
        self.loft(rings, colors, True, end_caps, end_caps)

    # ---- output
    def to_object(self, name, material, paint):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.v, [], self.f)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.data.materials.append(material)
        colors = self.c
        paint(obj, lambda i: colors[i])
        return obj

    def triangles(self) -> int:
        return sum(len(f) - 2 for f in self.f)


def _axis(ring_a, ring_b, sign):
    ca = [sum(p[k] for p in ring_a) / len(ring_a) for k in range(3)]
    cb = [sum(p[k] for p in ring_b) / len(ring_b) for k in range(3)]
    d = tuple(sign * (cb[k] - ca[k]) for k in range(3))
    return d if max(abs(v) for v in d) > 1e-6 else (0.0, 0.0, float(sign))


# ---------------------------------------------------------------- parts

def acanthus_leaf(m: Mesh, r0, z0, r1, z1, half_w, ang_deg, color):
    """A leaf: a pointed shield leaning out from the bell at angle ang_deg, drawn as 3 triangles."""
    c, s = math.cos(math.radians(ang_deg)), math.sin(math.radians(ang_deg))

    def at(r, t, z):
        return (r * c - t * s, r * s + t * c, z)

    bl, br, tip = at(r0, -half_w, z0), at(r0, half_w, z0), at(r1, 0.0, z1)
    mid = at(r0 * 0.92, 0.0, z1 - 0.15)
    out = (c, s, 0.3)
    m.face([bl, br, tip], color, toward=out)
    m.face([bl, tip, mid], shade(color, 0.7), toward=(-s, c, 0.2))
    m.face([br, mid, tip], shade(color, 0.6), toward=(s, -c, 0.2))


def corinthian_capital(r_neck: float, height: float, abacus: float, color, detail: int, pier_blocks: bool = False) -> Mesh:
    """Local frame: Z up from the neck, abacus sides on the X and Y axes. detail 2: two leaf tiers of 8, corner scrolls,
    flowers; detail 1: one tier of 6, four corner blocks."""
    m = Mesh()
    dark = shade(color, 0.72)
    h = height
    if detail >= 2:
        m.lathe([(r_neck, 0.0), (r_neck * 1.12, 0.08 * h), (r_neck * 1.0, 0.14 * h), (r_neck * 1.3, 0.55 * h), (r_neck * 1.78, 0.9 * h)], 16,
                [dark, dark, color, shade(color, 0.85)], tint=lambda i: 1.0 if i % 2 else 0.93)
        for tier, (zb, zt, rb, rt, lw) in enumerate([(0.12 * h, 0.5 * h, r_neck * 1.12, r_neck * 1.62, r_neck * 0.34),
                                                     (0.4 * h, 0.82 * h, r_neck * 1.3, r_neck * 1.9, r_neck * 0.3)]):
            for k in range(8):
                acanthus_leaf(m, rb, zb, rt, zt, lw, 45.0 * k + (22.5 if tier else 0.0), shade(color, 1.08))
        # scrolls: a tilted block at each abacus corner and a small flower mid-side
        a = abacus / 2
        for sx, sy in [(1, 1), (-1, 1), (-1, -1), (1, -1)]:
            cx, cy = sx * a * 0.78, sy * a * 0.78
            s = Mesh()
            s.box((-0.19 * a, -0.19 * a, 0), (0.19 * a, 0.19 * a, 0.27 * h), shade(color, 1.0), shade(color, 1.1))
            m.merge(s, xf(cx, cy, 0.66 * h, rot_deg=math.degrees(math.atan2(sy, sx)) - 45))
            m.box((cx * 0.55 - 0.16 * a, cy * 0.55 - 0.16 * a, 0.7 * h), (cx * 0.55 + 0.16 * a, cy * 0.55 + 0.16 * a, 0.88 * h),
                  dark, shade(color, 1.1))
        for ang in (0, 90, 180, 270):
            fl = Mesh()
            fl.box((a * 0.74, -0.13 * a, 0.7 * h), (a * 0.96, 0.13 * a, 0.9 * h), shade(color, 0.8), shade(color, 1.1))
            m.merge(fl, xf(rot_deg=ang))
    else:
        m.lathe([(r_neck, 0.0), (r_neck * 1.55, 0.78 * h)], 12, [color], tint=lambda i: 1.0 if i % 2 else 0.93)
        for k in range(6):
            acanthus_leaf(m, r_neck * 1.08, 0.08 * h, r_neck * 1.6, 0.58 * h, r_neck * 0.36, 60.0 * k + 15.0, shade(color, 1.08))
    a = abacus / 2
    cut = 0.3 * a
    poly = [(a, -a + cut), (a, a - cut), (a - cut, a), (-a + cut, a), (-a, a - cut), (-a, -a + cut), (-a + cut, -a), (a - cut, -a)]
    m.prism(poly, 0.88 * h, h, shade(color, 0.9), shade(color, 1.1))
    return m


def _corner_block(a, h, color):
    b = Mesh()
    b.box((a * 0.82, -0.17 * a, 0.5 * h), (a * 1.08, 0.17 * a, 0.9 * h), shade(color, 0.85), shade(color, 1.1))
    return b


def fluted_shaft(m: Mesh, r_base, r_top, z0, length, flutes: int, color, rings=3, bulge=0.012):
    """A shaft whose section alternates ridge and flute (2*flutes sides), a touch of entasis, flutes darker."""
    profile = []
    for k in range(rings):
        t = k / (rings - 1)
        r = r_base + (r_top - r_base) * t + bulge * math.sin(math.pi * t) * r_base
        profile.append((r, z0 + length * t))
    n = flutes * 2
    rings_pts = []
    for r, z in profile:
        rings_pts.append([(*polar(r if i % 2 == 0 else r * 0.93, 360.0 * i / n), z) for i in range(n)])
    lit, dark = color, shade(color, 0.78)
    m.loft(rings_pts, lambda layer, i: lit if i % 2 == 0 else dark)


def column(kind: str) -> Mesh:
    """One column, base of the plinth at z=0, axis on Z, abacus sides along X and Y. kind: 'rotunda' (outer pair columns,
    detail 2), 'pier' (colonnade end piers, detail 2) or 'bay' (ordinary colonnade columns, detail 1)."""
    spec = {
        "rotunda": dict(rb=0.94, rt=0.84, base=0.61, shaft=14.51, cap=2.13, abacus=2.5, flutes=12, detail=2, rings=3, plinth=2.5),
        "pier": dict(rb=0.77, rt=0.79, base=0.6, shaft=13.97, cap=2.19, abacus=2.3, flutes=6, detail=1, rings=2, plinth=2.2),
        "bay": dict(rb=0.81, rt=0.64, base=0.64, shaft=11.91, cap=1.9, abacus=1.95, flutes=6, detail=1, rings=2, plinth=1.9),
    }[kind]
    color = COLUMN_COLORS["rotunda" if kind == "rotunda" else "colonnade"]
    m = Mesh()
    base, hp = spec["base"], 0.18 * spec["base"]
    pl = spec["plinth"] / 2
    m.box((-pl, -pl, 0), (pl, pl, hp), shade(color, 0.85), shade(color, 1.05))
    rb = spec["rb"]
    if kind == "rotunda":
        m.lathe([(rb * 1.32, hp), (rb * 1.32, hp + base * 0.3), (rb * 1.12, hp + base * 0.55), (rb * 1.2, hp + base * 0.8),
                 (rb * 1.0, base)], 16, [shade(color, 0.9), color, shade(color, 0.95), shade(color, 0.85)])
    else:
        m.lathe([(rb * 1.3, hp), (rb * 1.3, hp + base * 0.45), (rb * 1.0, base)], 12, [color, shade(color, 0.9)])
    fluted_shaft(m, rb, spec["rt"], base, spec["shaft"], spec["flutes"], color, spec["rings"])
    cap = corinthian_capital(spec["rt"], spec["cap"], spec["abacus"], shade(color, 1.04), spec["detail"], kind == "pier")
    m.merge(cap, xf(tz=base + spec["shaft"]))
    return m


COLUMN_COLORS = {"rotunda": (0.72, 0.41, 0.37), "colonnade": (0.86, 0.74, 0.57)}


def urn(color) -> Mesh:
    """A stone urn: foot, swelling body, neck, lip, about 2.6 m tall."""
    m = Mesh()
    prof = [(0.5, 0.0), (0.5, 0.2), (0.35, 0.35), (0.75, 1.3), (0.5, 2.0), (0.34, 2.2), (0.55, 2.55)]
    m.lathe(prof, 6, [shade(color, 0.85), color, color, color, shade(color, 0.9), shade(color, 1.05)], top=shade(color, 0.7),
            tint=lambda i: 1.0 if i % 2 else 0.92)
    return m


def small_figure(height: float, color, leaning: float = 0.0) -> Mesh:
    """A far-view weeping woman, 30 triangles: robe, shoulders, bowed head, tipped forward (toward +Y) by `leaning` degrees."""
    m = Mesh()
    s = height / 3.0
    m.lathe([(0.5 * s, 0.0), (0.36 * s, 2.4 * s)], 4, [color], top=shade(color, 1.1), start_deg=45.0)
    m.box((-0.5 * s, -0.2 * s, 2.3 * s), (0.5 * s, 0.2 * s, 2.65 * s), shade(color, 0.95), shade(color, 1.1))
    m.lathe([(0.22 * s, 2.65 * s), (0.18 * s, 3.0 * s)], 4, shade(color, 1.05), top=shade(color, 1.1), start_deg=45.0)
    k = math.tan(math.radians(leaning))
    out = Mesh()
    out.merge(m, lambda p: (p[0], p[1] + k * p[2] * p[2] / height, p[2]))
    return out


def figure(height: float, color, leaning: float = 0.0) -> Mesh:
    """A robed standing figure facing +Y: tapered robe, shoulders, head, two arms. leaning tips it forward (weeping woman)."""
    m = Mesh()
    s = height / 3.0
    robe = shade(color, 0.95)
    m.lathe([(0.5 * s, 0.0), (0.34 * s, 2.0 * s), (0.4 * s, 2.45 * s)], 6, [robe, color], top=shade(color, 1.1),
            tint=lambda i: 1.0 if i % 2 else 0.9)
    m.box((-0.5 * s, -0.2 * s, 2.35 * s), (0.5 * s, 0.2 * s, 2.7 * s), shade(color, 1.0), shade(color, 1.1))
    m.lathe([(0.2 * s, 2.7 * s), (0.17 * s, 3.0 * s)], 6, shade(color, 1.05), top=shade(color, 1.1))
    for sx in (-1, 1):
        m.box((sx * 0.5 * s - 0.09 * s, -0.12 * s, 1.1 * s), (sx * 0.5 * s + 0.09 * s, 0.12 * s, 2.5 * s), shade(color, 0.85))
    if leaning:
        k = math.radians(leaning)
        m2 = Mesh()
        m2.merge(m, lambda p: (p[0], p[1] + math.sin(k) * p[2] * 0.7 * (p[2] / height), p[2]))
        return m2
    return m
