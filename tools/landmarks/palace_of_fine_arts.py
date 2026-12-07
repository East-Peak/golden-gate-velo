"""Palace of Fine Arts (San Francisco), modeled by script: the rotunda and the curved colonnade, true size.

    blender --background --python tools/landmarks/palace_of_fine_arts.py [-- out.glb [--render DIR]]

Writes game/landmarks/palace_of_fine_arts/modeled.glb (north-up, meters, origin at the rotunda-floor anchor, z=0 is the
anchor's terrain height) through export_glb.export, and prints a PALACE_REPORT line the test reads. --render DIR also
draws the far and near photo viewpoints (Workbench, preview ground and sky only, never exported).

DERIVED NUMBERS (z above the anchor terrain, 2.95 m in the game datum; lidar ground beside the rotunda reads 2.76 m)
 what                          value      how
 dome apex                     48.7 m     USGS 3DEP lidar (CA_SanFrancisco_1_B23, EPT via tools/ingest/ingest/ept.py), highest
                                          return within 4 m of the center 48.9 m over local ground, less 0.2 m ground offset
 dome profile                  sphere     lidar radial maxima: 46.1 m at r=12, 42.3 at 16, 40.7 at 18, 38.2 at 20 (returns leave the dome
 R 24.5 m   into the attic roof beyond r=20): cap of radius 24.5 m, base r=18 m at z=40.8 m, on a stepped ring from the crown
                                          cornice at 37.6 m; its width is 0.72 of the attic's (near photo: 0.66)
 attic / crown cornice top     37.6 m     lidar maxima 36.6-38.2 m in the ring r 20-26 m, DataSF footprint height 37.5 m
 rotunda column total          17.25 m    HABS CA-1909 data pages: outer columns 56 ft 9 in (+1 in), base 2 ft, capital 7 ft
 column foot                  6.8 m      podium top 5.2 m (far photo, base wall against column) plus a 1.6 m pedestal
 rotunda vertex rings          see below  piers sit at 22.5 + 45k degrees: the far photo's heading 289 deg looks straight at
                                          the pier at 337.5 deg, and the footprint (DataSF 201006.0000986) has its arches
                                          facing the compass points; footprint reaches 28-36 m from the center
 arch opening                 10.5 m wide, crown 1.1 m under the entablature: the arch fills the bay between pier pairs
 attic panels                  4.2 m high HABS: frieze panels 14 ft x 31 ft (4.3 m x 9.4 m, here 13.2 m wide between pedestals)
 colonnade bay column          14.45 m    HABS: 47 ft 5 in; pier column 16.76 m: 55 ft
 colonnade plan                           centerlines read off the DataSF footprints 201006.0006360 (north) and 201006.0006456
                                          (south): a curved run, a corner, a straight tail to the landmarks.json tip points
 colonnade row spacing         3.8 m      footprint strip is about 5 m wide
 colonnade bay spacing         4.9 m      far/panorama photos: column spacing about 6 diameters on center
 pier box top                  21.3 m     DataSF footprints 201006.0156555 and 201006.0157252: 21.1 / 21.4 m above 3.07 / 2.95 m
Colors are read off the photos (the rebuilt 1960s concrete: rose-terracotta rotunda shafts, buff stone, pale-gold dome).

BUDGET (triangles, near 40,000 allowed): printed by the report; the rotunda columns (16) get 12 flutes and two-tier
Corinthian capitals, the colonnade (about 100 columns) 6 flutes and one-tier capitals, all sharing one mesh per kind.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import bpy  # noqa: E402
import export_glb as eg  # noqa: E402
from palace_geometry import Mesh, column, figure, polar, shade, small_figure, urn, xf  # noqa: E402

ROOT = HERE.parents[1]
OUT = ROOT / "game/landmarks/palace_of_fine_arts/modeled.glb"

# ---- colors (sRGB), sampled from the sunlit stone in the far photo (the game's light adds the shade)
STONE = (0.90, 0.77, 0.65)         # sunlit peach-buff sandstone: pier wall 230,200,173; attic wall 225,194,169
STONE_LIGHT = (0.95, 0.84, 0.72)
STONE_DARK = (0.76, 0.63, 0.53)
PANEL = (0.76, 0.63, 0.53)
RELIEF = (0.96, 0.87, 0.76)
INTERIOR = (0.44, 0.34, 0.30)
DOME = (0.95, 0.92, 0.84)          # sunlit dome 241,239,233 to shaded 220,212,200
DOME_BAND = (0.88, 0.78, 0.66)
FRIEZE = (0.80, 0.67, 0.56)

# ---- rotunda dimensions (meters above the anchor terrain)
FLOOR = 5.2                  # podium top; the arches open down to it
PEDESTAL = 1.6               # the pedestal under each column pair
CAP_TOP = FLOOR + PEDESTAL + 17.25   # top of the outer columns, where the entablature starts
ENT = 3.55                   # entablature height
APEX = 48.7
R_COL = 22.4                 # column-pair center radius at each pier
PAIR = 1.95                  # half the spacing of a pair
VERTEX_DEG = [22.5 + 45.0 * k for k in range(8)]


def octagon(r_vertex, z):
    return [(*polar(r_vertex, d), z) for d in VERTEX_DEG]


def stack(profile):
    """[(vertex radius, z)] -> octagon rings."""
    return [octagon(r, z) for r, z in profile]


def face_frame(k):
    """Local x along the face (clockwise), y out, for the face centered at 45*k degrees."""
    return xf(rot_deg=45.0 * k - 90.0)


def vertex_frame(k):
    """Local x radial outward, y tangent (counterclockwise) at pier k."""
    return xf(rot_deg=VERTEX_DEG[k])


# ---------------------------------------------------------------- rotunda
def rotunda_body() -> list:
    m = Mesh()
    ct = CAP_TOP
    # stepped base down to the water, then the podium wall with its key band and ledge, and the floor
    m.loft(stack([(27.6, 0.0), (27.6, 1.5), (26.5, 1.5), (26.5, 3.0), (25.4, 3.0), (25.4, 3.6), (25.4, 4.3),
                  (25.4, 4.6), (25.9, 4.6), (25.9, FLOOR), (14.0, FLOOR)]),
           [STONE_DARK, shade(STONE, 0.7), STONE_DARK, shade(STONE, 0.7), STONE_DARK, STONE_DARK,
            shade(FRIEZE, 0.9), STONE_DARK, shade(STONE, 0.8), STONE_LIGHT, STONE], cap_start=STONE_DARK, cap_end=STONE)
    # the continuous entablature steps back between the pier breaks; its cornice is a stack of thin moldings
    m.loft(stack([(22.0, ct), (22.0, ct + 1.2), (22.15, ct + 1.2), (22.15, ct + 2.3), (22.5, ct + 2.3), (22.5, ct + 2.6),
                  (22.9, ct + 2.6), (22.9, ct + 2.9), (23.4, ct + 2.9), (23.4, ct + ENT), (14.0, ct + ENT)]),
           [shade(STONE, 0.9), shade(STONE, 0.7), FRIEZE, shade(STONE, 0.7), STONE, shade(STONE, 0.7), STONE_LIGHT, shade(STONE, 0.7),
            STONE_LIGHT, STONE_LIGHT], cap_start=INTERIOR, cap_end=STONE_LIGHT)
    m.face(octagon(17.5, ct - 0.3), INTERIOR, toward=(0, 0, -1))   # ceiling seen through the arches
    top = ct + ENT
    m.loft(stack([(23.0, top), (23.0, top + 1.0), (20.7, top + 1.0)]), [STONE, STONE_LIGHT], cap_start=STONE)  # attic plinth
    m.loft(stack([(20.7, 36.0), (21.6, 36.0), (21.6, 36.4), (22.2, 36.4), (22.2, 36.7), (23.0, 36.7), (23.0, 37.6), (22.6, 37.6)]),
           [shade(STONE, 0.7), STONE, shade(STONE, 0.7), STONE_LIGHT, shade(STONE, 0.7), STONE, STONE_LIGHT], cap_start=STONE)  # crown moldings
    for k in range(8):
        m.merge(arch_wall(), face_frame(k))
        m.merge(attic_face(), face_frame(k))
        m.merge(pier_break(), vertex_frame(k))
    return [m]


def arch_wall() -> Mesh:
    """One face's arcade bay in the face frame (x along, y out): the arch fills the bay, thin piers either side, spandrels
    only in the corners, a two-step molded archivolt, the reveal and the inner face."""
    m = Mesh()
    yf, yb = 19.5, 17.3
    half = 5.25
    hwall = yf * math.tan(math.radians(22.5))
    zt = CAP_TOP
    zs = 22.9 - half
    n = 10
    arc = [(half * math.cos(math.pi * i / n), zs + half * math.sin(math.pi * i / n)) for i in range(n + 1)]
    out, inn = (0, 1, 0), (0, -1, 0)
    for (x0, z0), (x1, z1) in zip(arc, arc[1:]):
        m.face([(x0, yf, z0), (x1, yf, z1), (x1, yf, zt), (x0, yf, zt)], STONE, toward=out)
        m.face([(x0, yb, z0), (x1, yb, z1), (x1, yb, zt), (x0, yb, zt)], shade(STONE, 0.75), toward=inn)
    for sx in (-1, 1):  # the thin piers
        m.face([(sx * half, yf, FLOOR), (sx * hwall, yf, FLOOR), (sx * hwall, yf, zt), (sx * half, yf, zt)], STONE, toward=out)
        m.face([(sx * half, yb, FLOOR), (sx * hwall, yb, FLOOR), (sx * hwall, yb, zt), (sx * half, yb, zt)], shade(STONE, 0.75), toward=inn)
    reveal = [(half, yf, FLOOR), (half, yf, zs)] + [(x, yf, z) for x, z in arc[1:-1]] + [(-half, yf, zs), (-half, yf, FLOOR)]
    back = [(x, yb, z) for x, y, z in reveal]
    for i in range(len(reveal) - 1):
        m.face([reveal[i], reveal[i + 1], back[i + 1], back[i]], shade(STONE, 0.6), toward=_into_opening(reveal[i], reveal[i + 1], zs))
    for width, proud in ((0.6, 0.3), (1.15, 0.65)):  # archivolt, two molded steps, outer last so it reads deepest
        inner = half + (0.0 if width < 1 else 0.55)
        ro = half + width
        r_in = [(inner * math.cos(math.pi * i / n), zs + inner * math.sin(math.pi * i / n)) for i in range(n + 1)]
        r_out = [(ro * math.cos(math.pi * i / n), zs + ro * math.sin(math.pi * i / n)) for i in range(n + 1)]
        for i in range(n):
            (a0, a1), (b0, b1) = (r_in[i], r_in[i + 1]), (r_out[i], r_out[i + 1])
            m.face([(a0[0], yf + proud, a0[1]), (a1[0], yf + proud, a1[1]), (b1[0], yf + proud, b1[1]), (b0[0], yf + proud, b0[1])],
                   STONE_LIGHT, toward=out)
            m.face([(b0[0], yf, b0[1]), (b1[0], yf, b1[1]), (b1[0], yf + proud, b1[1]), (b0[0], yf + proud, b0[1])], shade(STONE, 0.78),
                   toward=(b0[0] + b1[0], 0, b0[1] + b1[1] - 2 * zs))
    m.box((-0.5, yf + 0.65, zs + half + 0.3), (0.5, yf + 1.0, zs + half + 1.15), shade(STONE, 0.95), STONE_LIGHT)  # keystone
    return m


def _into_opening(a, b, zs):
    """Direction pointing into the arch opening, for a reveal strip from a to b."""
    mx, mz = (a[0] + b[0]) / 2, (a[2] + b[2]) / 2
    return (-mx, 0.0, zs - mz) if mz > zs else (-math.copysign(1.0, mx), 0.0, 0.0)


def pier_break() -> Mesh:
    """Everything at one pier (vertex frame: x radial, y tangent): the pedestal under the column pair, the entablature that
    breaks forward over the pair as a stack of thin moldings, the attic pedestal with the standing figure and its urn, and the
    two flanking urn pedestals."""
    m = Mesh()
    m.box((19.6, -3.5, FLOOR), (24.7, 3.5, FLOOR + PEDESTAL), STONE, STONE_LIGHT)
    for sy in (-1, 1):
        m.box((21.7, sy * 5.2 - 0.95, FLOOR), (23.5, sy * 5.2 + 0.95, FLOOR + 1.2), STONE, STONE_LIGHT)
    ct = CAP_TOP
    layers = [((19.0, 24.0, 3.4), 0.0, 1.2, shade(STONE, 0.9)), ((19.0, 24.1, 3.45), 1.2, 2.3, FRIEZE),
              ((19.0, 24.4, 3.7), 2.3, 2.6, STONE), ((19.0, 24.7, 4.0), 2.6, 2.9, STONE_LIGHT), ((19.0, 25.1, 4.3), 2.9, ENT, STONE_LIGHT)]
    for (r0, r1, t), z0, z1, col in layers:
        m.box((r0, -t, ct + z0), (r1, t, ct + z1), col, STONE_LIGHT)
    top = ct + ENT
    m.box((17.0, -2.8, top), (24.2, 2.8, top + 1.6), STONE, STONE_LIGHT)          # base of the attic pedestal
    m.box((17.0, -2.3, top + 1.6), (22.4, 2.3, 36.0), STONE, STONE_LIGHT)         # pilaster behind the figure
    m.box((22.4, -1.7, top + 1.7), (22.6, 1.7, 35.6), shade(PANEL, 0.7))                       # niche back
    m.merge(figure(5.8, RELIEF), xf(23.0, 0.0, top + 1.6, rot_deg=-90.0))
    m.merge(urn(STONE_LIGHT), xf(21.4, 0.0, 37.6, scale=0.75))
    return m


def attic_face() -> Mesh:
    """One drum face in the face frame: a recessed panel with a low-relief frieze (a lighter irregular band with figure-like
    bumps) between the pilasters."""
    m = Mesh()
    y, yr = 19.1, 18.6
    hw, pw = 19.1 * math.tan(math.radians(22.5)), 4.9
    z0, z1, p0, p1 = 28.6, 36.0, 30.0, 34.6
    out = (0, 1, 0)
    m.face([(hw, y, z0), (-hw, y, z0), (-hw, y, p0), (hw, y, p0)], STONE, toward=out)
    m.face([(hw, y, p1), (-hw, y, p1), (-hw, y, z1), (hw, y, z1)], STONE, toward=out)
    for sx in (-1, 1):
        m.face([(sx * hw, y, p0), (sx * pw, y, p0), (sx * pw, y, p1), (sx * hw, y, p1)], STONE, toward=out)
    m.face([(pw, yr, p0), (-pw, yr, p0), (-pw, yr, p1), (pw, yr, p1)], PANEL, toward=out)
    m.face([(pw, y, p0), (-pw, y, p0), (-pw, yr, p0), (pw, yr, p0)], shade(STONE, 0.9), toward=(0, 0, 1))
    m.face([(pw, y, p1), (-pw, y, p1), (-pw, yr, p1), (pw, yr, p1)], shade(STONE, 0.65), toward=(0, 0, -1))
    for sx in (-1, 1):
        m.face([(sx * pw, y, p0), (sx * pw, y, p1), (sx * pw, yr, p1), (sx * pw, yr, p0)], shade(STONE, 0.75), toward=(-sx, 0, 0))
    # the frieze: a lighter band of uneven top edge, and a few figure-like bumps (body and head) rising out of it
    band = [(-4.6, 32.3), (-3.8, 33.2), (-2.9, 32.5), (-1.7, 33.4), (-0.6, 32.6), (0.5, 33.5), (1.6, 32.7), (2.7, 33.3), (3.6, 32.4), (4.6, 33.0)]
    for (xa, za), (xb, zb) in zip(band, band[1:]):
        m.face([(xa, yr + 0.12, 30.6), (xb, yr + 0.12, 30.6), (xb, yr + 0.12, zb), (xa, yr + 0.12, za)], RELIEF, toward=out)
    for x, top, w in ((-3.3, 34.0, 0.32), (-1.2, 34.3, 0.35), (0.5, 34.2, 0.3), (2.2, 34.1, 0.34), (3.9, 33.9, 0.3)):  # heads and raised arms
        m.box((x - w, yr, 33.0), (x + w, yr + 0.3, top), shade(RELIEF, 1.02), shade(RELIEF, 1.05))
    for x, top, w in ((-4.2, 33.4, 0.5), (-2.2, 33.6, 0.45), (-0.1, 33.7, 0.5), (1.4, 33.5, 0.45), (3.2, 33.6, 0.5)):  # shoulders
        m.box((x - w, yr, 32.6), (x + w, yr + 0.25, top), RELIEF, shade(RELIEF, 1.05))
    return m


def dome() -> Mesh:
    """The dome as the crown: a low stepped ring, then a shallow cap of radius 24.5 m whose base (r=18 m, z=40.8 m) and apex
    (48.7 m) fit the lidar ring and profile."""
    m = Mesh()
    m.lathe([(20.8, 37.6), (20.8, 38.2), (19.8, 38.4), (19.8, 39.2), (18.9, 39.4), (18.9, 40.1), (18.0, 40.8)], 32,
            [DOME_BAND, shade(DOME_BAND, 0.85), DOME_BAND, shade(DOME_BAND, 0.85), DOME_BAND, shade(DOME_BAND, 0.85)])
    radius, rings, segs = 24.5, 8, 32
    zc = APEX - radius
    theta_max = math.asin(18.0 / radius)
    pts = []
    for j in range(rings + 1):
        th = theta_max * j / rings
        pts.append([(*polar((radius + (0.14 if (i % 2 == 0 and j) else 0.0)) * math.sin(th), 360.0 * i / segs),
                     zc + (radius + (0.14 if (i % 2 == 0 and j) else 0.0)) * math.cos(th)) for i in range(segs)])
    pts[0] = [(0.0, 0.0, APEX)] * segs
    for j in range(rings):
        for i in range(segs):
            i2 = (i + 1) % segs
            rib = DOME if i % 2 == 0 else shade(DOME, 0.95)
            a, b, c, d = pts[j][i], pts[j][i2], pts[j + 1][i2], pts[j + 1][i]
            m.face([d, c, b, a] if j else [d, c, a], rib, toward=(a[0] + c[0], a[1] + c[1], a[2] + c[2] - 2 * zc))
    return m


# ---------------------------------------------------------------- colonnade
def catmull(ctrl, step):
    """Smooth path through control points, resampled every `step` meters of arc."""
    P = [ctrl[0]] + ctrl + [ctrl[-1]]
    dense = []
    for i in range(1, len(P) - 2):
        for t in [k / 24 for k in range(24)]:
            t2, t3 = t * t, t * t * t
            dense.append(tuple(0.5 * ((2 * P[i][c]) + (-P[i - 1][c] + P[i + 1][c]) * t + (2 * P[i - 1][c] - 5 * P[i][c] + 4 * P[i + 1][c] - P[i + 2][c]) * t2
                                      + (-P[i - 1][c] + 3 * P[i][c] - 3 * P[i + 1][c] + P[i + 2][c]) * t3) for c in (0, 1)))
    dense.append(ctrl[-1])
    out, acc = [dense[0]], 0.0
    for a, b in zip(dense, dense[1:]):
        acc += math.dist(a, b)
        if acc >= step:
            out.append(b)
            acc = 0.0
    if math.dist(out[-1], dense[-1]) > step * 0.3:
        out.append(dense[-1])
    else:
        out[-1] = dense[-1]
    return out


def arc_len(path):
    return [0.0] + [sum(math.dist(a, b) for a, b in zip(path[:i], path[1:i + 1])) for i in range(1, len(path))]


def at_s(path, s):
    """Point and heading (degrees) at arc length s along path."""
    acc = 0.0
    for a, b in zip(path, path[1:]):
        d = math.dist(a, b)
        if acc + d >= s or b is path[-1]:
            t = min(max((s - acc) / d, 0.0), 1.0)
            return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t), math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
        acc += d


# runs of the colonnade, centerlines in meters east/north of the anchor (read off the footprints, see the table)
RUNS = {
    "north_arc": [(-34.0, 24.0), (-33.0, 31.0), (-30.0, 41.0), (-25.0, 52.0), (-20.5, 61.0), (-14.5, 69.5), (-8.0, 76.0), (-2.0, 80.0),
                  (6.0, 81.8), (14.5, 83.2)],
    "north_tail": [(14.5, 83.2), (14.0, 95.0), (13.0, 113.0)],
    "south_arc": [(-23.0, -31.0), (-21.0, -38.0), (-18.0, -45.0), (-13.0, -52.0), (-7.0, -58.5), (0.0, -64.0), (7.0, -69.0), (15.0, -73.0),
                  (24.0, -75.0), (32.0, -75.2), (42.0, -75.5)],
    "south_tail": [(42.0, -75.5), (45.0, -90.0), (48.0, -104.5)],
}
BAY = 4.5
ROW = 1.9
LOW_TOP = 17.7           # top of the continuous entablature (lidar: 17.7 m over local ground)
PIER_TOP = 18.4          # top of the raised block over a pier cluster; the box above tops out at 22.3 m (lidar)


def entablature_profile():
    pts = [(2.5, 14.75), (2.5, 15.8), (2.8, 15.8), (2.8, 16.8), (3.3, 16.8), (3.3, LOW_TOP), (-3.3, LOW_TOP), (-3.3, 16.8), (-2.8, 16.8),
           (-2.8, 15.8), (-2.5, 15.8), (-2.5, 14.75)]
    cols = [shade(STONE, 0.8), shade(STONE, 0.7), FRIEZE, shade(STONE, 0.6), STONE, STONE_LIGHT, STONE, shade(STONE, 0.6), FRIEZE,
            shade(STONE, 0.7), shade(STONE, 0.8), shade(STONE, 0.5)]
    return pts, cols


def pier_block() -> Mesh:
    """Over a pier cluster (local x along the colonnade, y across): the raised entablature, the tall box with recessed faces,
    and a weeping woman at each corner."""
    m = Mesh()
    m.box((-4.5, -3.4, 16.8), (4.5, 3.4, 17.6), STONE, STONE_LIGHT)
    m.box((-4.9, -3.8, 17.6), (4.9, 3.8, PIER_TOP), STONE_LIGHT, STONE_LIGHT)
    m.box((-3.8, -3.1, PIER_TOP), (3.8, 3.1, 21.8), STONE, STONE_LIGHT)
    for sx in (-1, 1):
        m.face([(sx * 3.81, -2.2, 19.0), (sx * 3.81, 2.2, 19.0), (sx * 3.81, 2.2, 21.1), (sx * 3.81, -2.2, 21.1)], PANEL, toward=(sx, 0, 0))
    for sy in (-1, 1):
        m.face([(-2.8, sy * 3.11, 19.0), (2.8, sy * 3.11, 19.0), (2.8, sy * 3.11, 21.1), (-2.8, sy * 3.11, 21.1)], PANEL, toward=(0, sy, 0))
    m.box((-4.2, -3.5, 21.8), (4.2, 3.5, 22.3), STONE_LIGHT, STONE_LIGHT)
    for sx, sy in [(1, 1), (-1, 1), (-1, -1), (1, -1)]:
        ang = math.degrees(math.atan2(sy, sx)) - 90.0
        m.merge(small_figure(1.5, RELIEF, leaning=18.0), xf(sx * 3.4, sy * 2.8, 22.3, rot_deg=ang))
    return m


def build_colonnade(link, make_object, bay_cols, pier_cols):
    """Places entablature sweeps, column instances and pier blocks along the runs. Returns tips and counters."""
    profile, pcols = entablature_profile()
    counts = {"columns": 0, "boxes": 0}
    tips = []
    objs = []
    pier_mesh = pier_block()
    for name, ctrl in RUNS.items():
        path = catmull(ctrl, BAY)
        total = arc_len(path)[-1]
        tail = name.endswith("tail")
        arm_start = name.endswith("arc")
        # pier stations: both run ends (the corner pier belongs to the arc), and one every ~27 m between
        first, last = (3.6 if arm_start else 5.6), (total - 0.4 if arm_start else total - 3.6)
        if tail:
            piers = [last / 2, last]
        else:
            n_gaps = max(1, round((last - first) / 18.5))
            piers = [first + (last - first) * i / n_gaps for i in range(n_gaps + 1)]
        sw = Mesh()
        sw.sweep(path, profile, lambda layer, i: pcols[i], end_caps=STONE)
        objs.append(make_object(f"colonnade_entablature_{name}", sw, None))
        stations = []
        for p0, p1 in zip(piers, piers[1:]):
            count = max(1, round((p1 - p0) / BAY))
            stations += [p0 + (p1 - p0) * i / count for i in range(1, count)]
        for s_p in piers:
            (x, y), heading = at_s(path, s_p)
            tx, ty = math.cos(math.radians(heading)), math.sin(math.radians(heading))
            nx, ny = -ty, tx
            for along in (-1.5, 1.5):
                for row in (-ROW, ROW):
                    objs.append(make_object("colonnade_pier_column", None, pier_cols, (x + tx * along + nx * row, y + ty * along + ny * row, 0.0), heading))
                    counts["columns"] += 1
            objs.append(make_object("colonnade_pier_block", pier_mesh, None, (x, y, 0.0), heading))
            counts["boxes"] += 1
            if not (tail and s_p < total - 5) and (s_p > total - 5):
                tips.append(((x, y)))
        for s_b in stations:
            (x, y), heading = at_s(path, s_b)
            nx, ny = -math.sin(math.radians(heading)), math.cos(math.radians(heading))
            for row in (-ROW, ROW):
                objs.append(make_object("colonnade_bay_column", None, bay_cols, (x + nx * row, y + ny * row, 0.0), heading))
                counts["columns"] += 1
    return objs, tips, counts


# ---------------------------------------------------------------- assembly
def build():
    eg.clear_scene()
    stone = eg.make_material("stone", (1.0, 1.0, 1.0))
    groups = {"rotunda": [], "colonnade": []}
    counts = {}

    def solid(name, mesh, loc=(0, 0, 0), rot=0.0, group="rotunda"):
        obj = mesh.to_object(name, stone, eg.paint)
        obj.location = loc
        obj.rotation_euler = (0, 0, math.radians(rot))
        return obj

    for i, mesh in enumerate(rotunda_body()):
        groups["rotunda"].append(solid("rotunda_body", mesh))
    groups["rotunda"].append(solid("rotunda_dome", dome()))

    # the sixteen rotunda columns, a pair at each pier, outer face toward the pier's own direction
    col_mesh = column("rotunda").to_object("rotunda_column", stone, eg.paint)
    col_mesh.location = (1000, 1000, 0)  # template; removed below, instances keep the shared mesh data
    shared = col_mesh.data
    rot_cols = []
    for k, deg in enumerate(VERTEX_DEG):
        for side in (-1, 1):
            r, t = R_COL, side * PAIR
            c, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg))
            obj = bpy.data.objects.new("rotunda_column", shared)
            bpy.context.scene.collection.objects.link(obj)
            obj.location = (r * c - t * s_, r * s_ + t * c, FLOOR + PEDESTAL)
            obj.rotation_euler = (0, 0, math.radians(deg))
            rot_cols.append(obj)
    bpy.data.objects.remove(col_mesh)
    groups["rotunda"] += rot_cols
    # urns on the podium flanking each face's arch
    urn_mesh = urn(STONE_LIGHT)
    template = urn_mesh.to_object("urn", stone, eg.paint)
    template.location = (1000, 1000, 0)
    ushared = template.data
    for deg in VERTEX_DEG:
        c, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg))
        for side in (-1, 1):
            r, t = 22.6, side * 5.2
            obj = bpy.data.objects.new("podium_urn", ushared)
            bpy.context.scene.collection.objects.link(obj)
            obj.location = (r * c - t * s_, r * s_ + t * c, FLOOR + 1.2)
            obj.scale = (1.15, 1.15, 1.15)
            groups["rotunda"].append(obj)
    bpy.data.objects.remove(template)

    def make_object(name, mesh, data_obj, loc=(0, 0, 0), rot=0.0):
        if mesh is not None:
            key = ("mesh", id(mesh))
            if key not in shared_meshes:
                shared_meshes[key] = mesh.to_object(name, stone, eg.paint).data
        data = shared_meshes[("mesh", id(mesh))] if mesh is not None else data_obj
        obj = bpy.data.objects.new(name, data)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = loc
        obj.rotation_euler = (0, 0, math.radians(rot))
        return obj

    shared_meshes = {}
    bay_t = column("bay").to_object("tmpl_bay", stone, eg.paint)
    pier_t = column("pier").to_object("tmpl_pier", stone, eg.paint)
    bay_data, pier_data = bay_t.data, pier_t.data
    bpy.data.objects.remove(bay_t)
    bpy.data.objects.remove(pier_t)
    # sweeps are one-off meshes: make_object builds them once each (their id is unique)
    objs, tips, counts = build_colonnade(None, make_object, bay_data, pier_data)
    # a plain connecting wall from each arm's start to the rotunda podium
    for name in ("north_arc", "south_arc"):
        sx, sy = RUNS[name][0]
        ang = math.degrees(math.atan2(sy, sx))
        px, py = polar(26.0, ang)
        mid = ((sx + px) / 2, (sy + py) / 2)
        link = Mesh()
        L = math.dist((sx, sy), (px, py))
        link.box((-L / 2, -1.6, 0), (L / 2, 1.6, FLOOR), STONE, STONE_LIGHT)
        objs.append(solid(f"colonnade_link_{name}", link, (*mid, 0.0), math.degrees(math.atan2(py - sy, px - sx)), "colonnade"))
    groups["colonnade"] += objs
    return groups, tips, counts


def bounds_of(objs):
    lo, hi = eg.bounds(objs)
    return lo, hi


def report(groups, tips, counts, info):
    rot_lo, rot_hi = bounds_of(groups["rotunda"])
    cols = [o for o in groups["rotunda"] if o.name.startswith("rotunda_column")]
    height = lambda ob: (lambda b: b[1].y - b[0].y)(bounds_of([ob]))
    bay = next(o for o in groups["colonnade"] if o.name.startswith("colonnade_bay_column"))
    pier_o = next(o for o in groups["colonnade"] if o.name.startswith("colonnade_pier_column"))
    rep = {
        "triangles": info["triangles"],
        "lo": list(info["lo"]), "hi": list(info["hi"]),
        "rotunda": {"height": rot_hi.y, "width_ew": rot_hi.x - rot_lo.x, "width_ns": rot_hi.z - rot_lo.z,
                    "column_height": height(cols[0]), "columns": len(cols)},
        "colonnade": {"bay_column_height": height(bay), "pier_column_height": height(pier_o), "columns": counts["columns"],
                      "boxes": counts["boxes"], "tips": [list(t) for t in tips]},
        "colors": len({tuple(round(c, 2) for c in col) for col in _all_colors()}),
    }
    return rep


def _all_colors():
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.data.color_attributes:
            for d in obj.data.color_attributes.active_color.data[:200]:
                yield tuple(d.color)


def main(argv):
    out = Path(argv[0]) if argv and not argv[0].startswith("--") else OUT
    groups, tips, counts = build()
    info = eg.export(str(out))
    rep = report(groups, tips, counts, info)
    rep["glb_bytes"] = out.stat().st_size
    print("PALACE_REPORT " + json.dumps(rep))
    if "--render" in argv:
        import palace_render
        palace_render.render_views(Path(argv[argv.index("--render") + 1]))


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
