"""The Golden Gate Bridge, modeled by script at true size: blender --background --python tools/landmarks/golden_gate_bridge.py

Writes game/landmarks/golden_gate_bridge/modeled.glb through export_glb.export, prints one `MEASURED {json}` line that
test_golden_gate_bridge.py asserts. Frame inside this file: s along the axis from the south tower to the north tower,
t across it (positive west), z up from the water. Positions come from the named points in data/landmarks/landmarks.json.

DERIVED DIMENSIONS (what the published sources lack; each says how it was got). Published numbers are in dimensions.md.
| number                       | value          | how                                                                                          |
| tower leg centers (t)        | +-16.0 m       | the deck (27.4 m with truss) must pass between the legs; their inner faces sit at 13.5 m.    |
|                              |                | Far photo: tower reads 32 m wide at 49 deg off the axis = 35 m outer across, 12 m deep.      |
|                              |                | (The OSM leg points are 21.7 m apart and cannot clear the deck, so they set the tower center.)|
| leg section ds x dt, steps   | 16x10 at base  | published 10 x 16 m at the pier; HAER 016334 and the near photo show setbacks about every    |
|                              | to 10x4.6 top  | 25 to 30 m, the across width falling to ~5 m at the deck passage                             |
| portal strut z ranges        | 209-220, 181-191, 148-158, 99-116 | far photo: strut centers at 505, 555, 610, 670-700 px, scaled by the 227 m tower |
|                              |                | (0.515 m/px between the pier top and the cap); the near photo gives the same four to 2 m     |
| X-bracing below the deck     | z 12 to 60     | far photo lattice from 790 to 870 px; two panels and three cross beams                       |
| tower pier / fender          | oval 36 x 60 m | far photo, pier width 39 m at 49 deg; top 5.5 m above water                                  |
| deck top at tower / midspan  | 74.6 / 67.1 m  | 746 ft - 500 ft = 246 ft at the tower; 220 ft at midspan (dimensions.md); parabola between   |
| stiffening truss depth       | 7.6 m (25 ft)  | near photo: depth = 0.4 x the 19 m roadway width's apparent size; matches the common 25 ft   |
| truss panel                  | 7.62 m (25 ft) | suspender spacing 50 ft = two panels; near photo shows one vertical per half spacing         |
| main cable low point         | z 70.6 m       | far photo: cable meets the railing line at midspan (a hair above the truss top)              |
| cable top at the saddles     | z 223.8 m      | near photo: cable axis ~3 m under the tower top                                              |
| main cable sag               | 153 m          | 223.8 - 70.6; the sag ratio 1:8.4 reads like the 1:9 in the books                            |
| side span sag                | 10.9 m         | same horizontal pull: sag = L^2 / (8 H/w) with H/w = 1280^2 / (8 x 153); L = 343 m           |
| pylon S1 / S2 top above deck | +14 / +19 m    | HAER 016335 scaled by the 100 m arch span (S1 point to S2 point less the column depths)      |
| arch rise                    | 40 m           | HAER 016335: crown intrados ~ 0.4 of the span above the springing, springing near the ground |
| cable drawn diameter         | 1.24 m         | published 0.92 m; widened so it still reads at 3 km (about 1.3 px at 1080p, 35 deg)          |
| suspender drawn width        | 0.40 m         | published 0.07 m; the far photo shows them as lines, a 0.4 m member keeps that               |
| cable plane half width       | 13.5 m, flaring to 16 at the towers, 15 at pylons, 19.5 at the anchorage housings            |
"""
from __future__ import annotations

import bisect
import json
import math
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))

import export_glb  # noqa: E402
import gg_ways  # noqa: E402
from gg_geometry import Frame, Mesh, ellipse  # noqa: E402

OUT = ROOT / "game/landmarks/golden_gate_bridge/modeled.glb"

# ---- the numbers ------------------------------------------------------------------------------------------------
TOWER_TOP = 227.0            # 746 ft above the water
CABLE_TOP = 223.8
CABLE_R = 0.46               # published 0.92 m with wrapping
SUSPENDER_W = 0.15           # one rope group's width: a hairline that survives the far view
FT_M = 0.3048
MLLW_ABOVE_NAVD88_M = 0.018  # NOAA 9414290; the game's heights are NAVD88
DECK_MID = 266.70 * FT_M + MLLW_ABOVE_NAVD88_M   # roadway at mid-span, Strauss 1937 p. 79: 81.31 m
DECK_TOWER = 246.0 * FT_M + MLLW_ABOVE_NAVD88_M  # 746 ft - 500 ft above the roadway: 74.99 m
MAIN_SPAN = 4200.0 * FT_M
CABLE_LOW = DECK_MID + 3.2   # the cable centre clears the railing top (deck + 2 m) by its own radius and a hand
TRUSS_DEPTH = 7.6
PANEL_FINE = None            # set from the main span: 168 panels of 25 ft
LEG_HALF = 16.0
CABLE_BANDS = True
LEG_DECK_INNER = 13.5
CABLE_HALF = 13.5
ROAD_HALF = 9.45
SIDEWALK_OUT = 13.2
WAY_TOL = 0.04               # drawing the hidden ways' polylines: simplified to within this of the published heights
TRUSS_T = 13.0
PYLON_TOP_ABOVE_DECK = {"s1": 11.0, "s2": 12.5, "n1": 5.0}
ANCHOR_ABOVE_DECK = 9.0      # south housings, HAER 016335 / Fort Point photo
N1_ABOVE_DECK = 5.0          # Marin end kept low and plain
PYLON_HALF = 17.2            # pylon column centers: the inner faces clear the truss (13.5) by a meter
N1_HALF = 16.8
ARCH_RISE = 40.0
ARCH_SPRING_Z = 6.0

# Leg sections from the pier up: (z0, z1, ds along the bridge, dt across). Setbacks every 25 to 30 m.
LEG_SECTIONS = [(8.0, 30.0, 16.0, 9.0), (30.0, 50.0, 12.8, 6.8), (50.0, 64.0, 10.6, 5.0), (64.0, 94.0, 9.4, 4.2),
                (94.0, 124.0, 8.6, 4.0), (124.0, 154.0, 7.8, 3.8), (154.0, 182.0, 7.2, 3.6),
                (182.0, 206.0, 6.6, 3.5), (206.0, 222.0, 6.2, 3.4)]
# Portal struts above the deck: (z0, z1, name). The lowest is the deep one.
STRUTS = [(102.0, 118.0), (148.5, 158.5), (181.0, 191.0), (209.0, 220.0)]

STEEL = (0.753, 0.212, 0.172)       # International Orange
CONCRETE = (0.69, 0.67, 0.62)
ASPHALT = (0.18, 0.18, 0.20)
WALK = (0.62, 0.60, 0.57)
LAMP = (0.55, 0.57, 0.60)


# ---- the landmark's points, in the bridge frame -----------------------------------------------------------------
LM = next(l for l in json.loads((ROOT / "data/landmarks/landmarks.json").read_text())["landmarks"] if l["id"] == "golden_gate_bridge")
ANCHOR = LM["anchor"]


def east_north(name: str) -> tuple:
    p = LM["points"][name]
    return (p["x"] - ANCHOR["x"], ANCHOR["z"] - p["z"])  # x east, z south in the data; north = anchor.z - point.z


_n = east_north("north_tower")
L = math.hypot(*_n)                                     # tower to tower: 1,280.6 m from the points
AXIS = (_n[0] / L, _n[1] / L)
FRAME = Frame((0.0, 0.0), AXIS)


def st(name: str) -> tuple:
    e, n = east_north(name)
    return (e * AXIS[0] + n * AXIS[1], -e * AXIS[1] + n * AXIS[0])  # s, t (t positive west)


def local(x: float, y: float, z: float) -> tuple:
    """A built-data point (x east, y up, z south) as (s, t, height) in the bridge frame."""
    e, n = x - ANCHOR["x"], ANCHOR["z"] - z
    return (e * AXIS[0] + n * AXIS[1], -e * AXIS[1] + n * AXIS[0], y)


def ground_height(ground, s: float, t: float) -> float:
    e, n, _ = FRAME.world((s, t, 0.0))
    h = ground.at(e + ANCHOR["x"], ANCHOR["z"] - n)
    return 0.0 if h is None else h


def pair(a: str, b: str) -> tuple:
    (sa, ta), (sb, tb) = st(a), st(b)
    return ((sa + sb) / 2, ta, tb)


def _ordered(points: list) -> list:
    pts = [local(*p) for p in points]
    return pts if pts[0][0] <= pts[-1][0] else pts[::-1]


WAYS = {i: (kind, _ordered(pts)) for i, (kind, pts) in gg_ways.load_ways(ROOT, LM["hides"]["ways"]).items()}
WAYS_END_S = max(p[0] for kind, pts in WAYS.values() if kind == "cycleway" for p in pts)   # where the sidewalk ways stop


S1, S1_W, S1_E = pair("pylon_s1_west", "pylon_s1_east")
S2, S2_W, S2_E = pair("pylon_s2_west", "pylon_s2_east")
N1, N1_W, N1_E = pair("pylon_n1_west", "pylon_n1_east")
S_ANCH = st("south_anchorage")[0]
PYLON_DS, PYLON_DT = 16.0, 6.0
HOUSING_DS, HOUSING_DT, HOUSING_T = 18.0, 11.0, 20.0
PANEL = L / 168.0                                       # 25 ft
S_DECK_START = S_ANCH + HOUSING_DS / 2
S_DECK_END = N1 + 26.0                                  # the Marin end: the deck stops on a low abutment

# ---- the deck profile: ONE table, (s along the bridge from the south tower in m, top of the roadway above NAVD88 in m)
# The 0c-deck builder's published curve (tools/ingest/ingest/published_decks.py): one parabola through the roadway at
# 246 ft at each tower and 266.70 ft at mid-span, 4,200 ft apart, feet above MLLW to meters NAVD88. It rises to
# mid-span. Past the north tower no height is published; the model continues the same parabola there.
def published_roadway(s: float) -> float:
    k = (DECK_MID - DECK_TOWER) / (MAIN_SPAN / 2) ** 2
    return DECK_MID - k * (s - MAIN_SPAN / 2) ** 2


DECK_PROFILE = [(s, published_roadway(s)) for s in sorted(
    {round(S_DECK_START + i * 20.0, 3) for i in range(int((S_DECK_END - S_DECK_START) / 20.0) + 1)}
    | {S_DECK_START, S_DECK_END, 0.0, L, S1, N1})]
_PS = [p[0] for p in DECK_PROFILE]


def deck_top(s: float) -> float:
    i = min(max(bisect.bisect_right(_PS, s) - 1, 0), len(DECK_PROFILE) - 2)
    (s0, z0), (s1, z1) = DECK_PROFILE[i], DECK_PROFILE[i + 1]
    return z0 + (z1 - z0) * (s - s0) / (s1 - s0)


ANCHOR_TOP = deck_top(S_ANCH) + ANCHOR_ABOVE_DECK


# ---- scene plumbing ---------------------------------------------------------------------------------------------
MATERIALS: dict = {}
OBJECTS: dict = {}


def material(name: str, color: tuple):
    if name not in MATERIALS:
        mat = export_glb.make_material(name, color)
        mat.diffuse_color = (*export_glb.linear(color)[:3], 1.0)
        MATERIALS[name] = mat
    return MATERIALS[name]


def to_object(name: str, mesh: Mesh, mat: str, color: tuple) -> bpy.types.Object:
    data = bpy.data.meshes.new(name)
    data.from_pydata([FRAME.world(v) for v in mesh.verts], [], [list(f) for f in mesh.faces])
    data.update()
    if mesh.smooth:
        data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(material(mat, color))
    OBJECTS[name] = obj
    return obj


# ---- the hidden ways ---------------------------------------------------------------------------------------------
def approach_ways(road: Mesh, walks: dict, girders: Mesh, bents: Mesh) -> None:
    """South of the housing the parametric deck stops but the hidden ways run on to the abutment, so each is drawn on its
    own polyline and riding height: the carriageways as slabs on a plain viaduct, the sidewalk ways as ribbons (also
    under the tower, where they run around it). The ribbon top is exactly the way's height."""
    ground = gg_ways.Ground(ROOT)
    for kind, pts in WAYS.values():
        if kind == "motorway":
            line = gg_ways.extend(gg_ways.simplify([p for p in pts if p[0] <= S_DECK_START + 10.0], WAY_TOL), 1.0, back=False)
            if len(line) >= 2:
                gg_ways.ribbon(road, line, 4.7, 0.9)
                gg_ways.viaduct(girders, bents, line, 4.7, lambda s, t: ground_height(ground, s, t))
        else:
            east = max(pts, key=lambda p: p[0])[1] < 0                          # t is positive to the west
            gg_ways.ribbon(walks["sidewalk_east" if east else "sidewalk_west"], gg_ways.extend(gg_ways.simplify(pts, WAY_TOL), 1.0), 1.2, 0.4)


# ---- towers -----------------------------------------------------------------------------------------------------
def leg_half_dt(z: float) -> float:
    for z0, z1, _, dt in LEG_SECTIONS:
        if z0 <= z <= z1:
            return dt / 2
    return LEG_SECTIONS[-1][3] / 2


def leg_ds(z: float) -> float:
    for z0, z1, ds, _ in LEG_SECTIONS:
        if z0 <= z <= z1:
            return ds
    return LEG_SECTIONS[-1][2]


def tower(cs: float, name: str) -> tuple:
    """Steel above the pier: the legs in setbacks, the fluted portal struts, the X-braced lower frame, saddle housings."""
    steel, concrete = Mesh(), Mesh()
    for sign in (1, -1):
        ct = sign * LEG_HALF
        for z0, z1, ds, dt in LEG_SECTIONS:
            steel.chamfered(cs, ct, ds, dt, z0, z1, 1.5)
            steel.chamfered(cs, ct, ds + 0.6, dt + 0.6, z1 - 0.7, z1, 1.5)       # the ledge that makes each setback
        steel.chamfered(cs, ct, 8.0, 4.6, 222.0, 223.0, 0.9)
        steel.box(cs - 2.6, cs + 2.6, ct - 2.5, ct + 2.5, 222.5, TOWER_TOP)      # saddle housing, the tower's highest point
    for z0, z1 in STRUTS:
        fluted_strut(steel, cs, z0, z1)
    # below the deck: one big X-braced panel in two planes, a cross beam at its foot and one under the deck
    for ds_off in (-5.0, 5.0):
        a, b = LEG_HALF - leg_half_dt(20.0) + 0.4, LEG_HALF - leg_half_dt(60.0) + 0.4
        steel.beam((cs + ds_off, -a, 20.0), (cs + ds_off, b, 60.0), 1.6, 1.8, up=(1, 0, 0), caps=True)
        steel.beam((cs + ds_off, a, 20.0), (cs + ds_off, -b, 60.0), 1.6, 1.8, up=(1, 0, 0), caps=True)
        for z in (20.0, 60.0):
            inner = LEG_HALF - leg_half_dt(z) + 0.4
            steel.box(cs + ds_off - 1.0, cs + ds_off + 1.0, -inner, inner, z - 1.2, z + 1.2)
    # pier: a block under the legs, and the thin oval fender at the waterline
    concrete.prism(ellipse(cs, 0.0, 26.0, 45.0, 32), -3.0, 2.0)
    concrete.prism(ellipse(cs, 0.0, 24.0, 41.0, 32), 2.0, 3.0)
    concrete.chamfered(cs, 0.0, 22.0, 44.0, 0.0, 9.0, 2.5)
    to_object(f"{name}_steel", steel, "steel", STEEL)
    to_object(f"{name}_pier", concrete, "concrete", CONCRETE)
    return steel, concrete


def fluted_strut(mesh: Mesh, cs: float, z0: float, z1: float) -> None:
    """A portal strut as in HAER 016334: a projecting cornice over a band of vertical V flutes, a recessed web below it,
    and stepped Art Deco haunches under both ends."""
    h = z1 - z0
    zm = (z0 + z1) / 2
    inner = LEG_HALF - leg_half_dt(zm) + 0.5
    ds = leg_ds(zm) - 1.2
    n = max(4, round(2 * inner / 2.2))
    pitch, amp = 2 * inner / n, 0.9
    zf = z1 - 0.38 * h                                                        # the fluted band's foot
    right = [(cs + ds / 2 + (amp if i % 2 else 0.0), -inner + i * pitch) for i in range(n + 1)]
    left = [(cs - ds / 2 - (amp if i % 2 else 0.0), -inner + i * pitch) for i in range(n, -1, -1)]
    mesh.prism(right + left, zf, z1 - 1.0)                                    # fluted band
    mesh.box(cs - ds / 2 - 1.0, cs + ds / 2 + 1.0, -inner, inner, z1 - 1.0, z1)       # cornice
    mesh.box(cs - ds / 2 - 0.4, cs + ds / 2 + 0.4, -inner, inner, zf - 0.6, zf)       # the band's lower lip
    mesh.box(cs - ds / 2 + 0.3, cs + ds / 2 - 0.3, -inner, inner, z0, zf - 0.6)       # recessed web
    for sgn in (1, -1):                                                       # haunches stepping out under each end
        for k in range(3):
            edge = inner - 0.8 - 0.9 * (2 - k)
            mesh.box(cs - ds / 2 - 0.2, cs + ds / 2 + 0.2, min(sgn * edge, sgn * inner), max(sgn * edge, sgn * inner),
                     z0 - 0.9 * (k + 1), z0 - 0.9 * k)


# ---- deck -------------------------------------------------------------------------------------------------------
def deck_nodes() -> list:
    """Panel boundaries: 25 ft panels within 500 m of the south tower (the near view), 50 ft panels elsewhere."""
    south = [S_DECK_START] + [k * PANEL for k in range(math.ceil(S_DECK_START / PANEL), 0) if k * PANEL - S_DECK_START > 1.0]
    fine = [k * PANEL for k in range(0, 65)]
    coarse = [k * PANEL for k in range(66, 169, 2)]
    north = [L + k * 2 * PANEL for k in range(1, int((S_DECK_END - L) / (2 * PANEL)) + 1)] + [S_DECK_END]
    return south + fine + coarse + north


def deck() -> None:
    nodes = deck_nodes()
    zd = [deck_top(s) for s in nodes]
    road, walk_west, walk_east, truss, rail, lamps, floor = (Mesh() for _ in range(7))
    # roadway: a closed slab, the top following the profile
    rings = [[(s, -ROAD_HALF, z), (s, ROAD_HALF, z), (s, ROAD_HALF, z - 1.3), (s, -ROAD_HALF, z - 1.3)] for s, z in zip(nodes, zd)]
    for r0, r1 in zip(rings, rings[1:]):
        road.face(r0[1], r1[1], r1[0], r0[0], flip=True)       # top, normal up
        road.face(r0[0], r1[0], r1[3], r0[3])                  # t- side
        road.face(r0[2], r1[2], r1[1], r0[1])                  # t+ side
        road.face(r0[3], r1[3], r1[2], r0[2])                  # underside
    # sidewalks north of where the hidden sidewalk ways end (s = 9): the top on the roadway curve, as the ingest rides it
    walk_nodes = [WAYS_END_S] + [n for n in nodes if n > WAYS_END_S]
    for sign, mesh in ((1, walk_west), (-1, walk_east)):
        gg_ways.ribbon(mesh, [(n, sign * 0.5 * (ROAD_HALF + 0.45 + SIDEWALK_OUT), deck_top(n)) for n in walk_nodes],
                       0.5 * (SIDEWALK_OUT - ROAD_HALF - 0.45), 0.4)
    # truss on both sides, rails, barriers
    for i, s in enumerate(nodes):
        z = zd[i]
        for sign in (1, -1):
            tc = sign * TRUSS_T
            truss.beam((s, tc, z - TRUSS_DEPTH + 0.1), (s, tc, z + 0.3), 1.0, 0.75, up=(1, 0, 0), caps=False)
        truss.beam((s, -TRUSS_T, z - 1.0), (s, TRUSS_T, z - 1.0), 0.7, 1.4, caps=False)       # floor beam
    for i in range(len(nodes) - 1):
        s0, s1, z0, z1 = nodes[i], nodes[i + 1], zd[i], zd[i + 1]
        fine = s0 < 500
        near = -480 < s0 < 150                                  # where the near view looks
        for sign in (1, -1):
            tc = sign * TRUSS_T
            truss.beam((s0, tc, z0 - 0.1), (s1, tc, z1 - 0.1), 1.2, 1.5)                        # top chord
            truss.beam((s0, tc, z0 - TRUSS_DEPTH + 0.3), (s1, tc, z1 - TRUSS_DEPTH + 0.3), 1.2, 1.5)  # bottom chord
            if near:
                truss.beam((s0, tc, z1 - 0.1), (s1, tc, z0 - TRUSS_DEPTH + 0.3), 0.7, 0.6)      # the other diagonal of the X
            a, b = ((z0 - TRUSS_DEPTH + 0.1, z1 + 0.0) if i % 2 == 0 else (z0 + 0.0, z1 - TRUSS_DEPTH + 0.1))
            truss.beam((s0, tc, a), (s1, tc, b), 0.8, 0.7)                                      # diagonal
            rc = sign * (TRUSS_T + 0.4)
            rail.beam((s0, rc, z0 + 2.0), (s1, rc, z1 + 2.0), 0.18, 0.18)                       # top rail
            if near:
                rail.beam((s0, rc, z0 + 1.2), (s1, rc, z1 + 1.2), 0.12, 0.12)                   # mid rail
            rail.beam((s0, sign * (ROAD_HALF + 0.2), z0 + 0.9), (s1, sign * (ROAD_HALF + 0.2), z1 + 0.9), 0.35, 0.8)  # traffic barrier
            for sx, zx in ((s0, z0),) + ((((s0 + s1) / 2, (z0 + z1) / 2),) if near else ()):
                rail.beam((sx, rc, zx + 0.4), (sx, rc, zx + 2.0), 0.16, 0.16, up=(1, 0, 0), caps=False)
        for sign in (1, -1):                                                                    # dark web backing, both ways
            xs = sign * (TRUSS_T - 0.1)
            quad = ((s0, xs, z0 - TRUSS_DEPTH + 0.2), (s1, xs, z1 - TRUSS_DEPTH + 0.2), (s1, xs, z1 + 0.1), (s0, xs, z0 + 0.1))
            floor.face(*quad, flip=sign < 0)
            floor.face(*quad, flip=sign > 0)
        floor.face((s0, -TRUSS_T, z0 - TRUSS_DEPTH + 0.4), (s1, -TRUSS_T, z1 - TRUSS_DEPTH + 0.4),
                   (s1, TRUSS_T, z1 - TRUSS_DEPTH + 0.4), (s0, TRUSS_T, z0 - TRUSS_DEPTH + 0.4), flip=True)
        # lower lateral bracing, two diagonals per panel
        zb0, zb1 = z0 - TRUSS_DEPTH + 0.1, z1 - TRUSS_DEPTH + 0.1
        truss.beam((s0, -TRUSS_T, zb0), (s1, TRUSS_T, zb1), 0.6, 0.6)
        if fine or i % 2 == 0:
            truss.beam((s0, TRUSS_T, zb0), (s1, -TRUSS_T, zb1), 0.6, 0.6)
    # lamp posts with an arm over the roadway
    step = 6 * PANEL
    s = S_DECK_START + 10
    while s < S_DECK_END - 6:
        z = deck_top(s)
        spacing = step if s < 500 else 4 * step
        for sign in (1, -1):
            tp = sign * (ROAD_HALF + 0.55)
            lamps.beam((s, tp, z), (s, tp, z + 5.2), 0.28, 0.28, up=(1, 0, 0), caps=False)
            lamps.beam((s, tp, z + 5.2), (s, tp - sign * 2.4, z + 5.6), 0.22, 0.22, up=(1, 0, 0), caps=False)
            lamps.box(s - 0.5, s + 0.5, tp - sign * 3.0, tp - sign * 2.2, z + 5.4, z + 5.7)
        s += spacing
    girders, bents = Mesh(), Mesh()
    approach_ways(road, {"sidewalk_west": walk_west, "sidewalk_east": walk_east}, girders, bents)
    to_object("roadway", road, "asphalt", ASPHALT)
    to_object("sidewalk_west", walk_west, "sidewalk", WALK)
    to_object("sidewalk_east", walk_east, "sidewalk", WALK)
    to_object("approach_girders", girders, "steel", STEEL)
    to_object("approach_bents", bents, "concrete", CONCRETE)
    to_object("truss", truss, "steel", STEEL)
    to_object("deck_floor", floor, "floor", (0.12, 0.04, 0.04))
    to_object("railing", rail, "steel", STEEL)
    to_object("lamps", lamps, "lamp", LAMP)


# ---- cables and suspenders --------------------------------------------------------------------------------------
def cable_half(s: float) -> float:
    """Half the distance between the two cables at s: 13.5 m mid-span, flaring toward the towers, pylons and housings."""
    h_s1, h_n1 = PYLON_HALF, N1_HALF
    if 0.0 <= s <= L:
        return CABLE_HALF + (LEG_HALF - CABLE_HALF) * abs(2 * s / L - 1) ** 4
    if S1 <= s < 0.0:
        return LEG_HALF + (h_s1 - LEG_HALF) * s / S1
    if L < s <= N1:
        return LEG_HALF + (h_n1 - LEG_HALF) * (s - L) / (N1 - L)
    if s < S1:
        return h_s1 + (HOUSING_T - h_s1) * (S1 - s) / (S1 - S_ANCH)
    return h_n1


def cable_z(s: float) -> float:
    pz = {"s1": deck_top(S1) + PYLON_TOP_ABOVE_DECK["s1"] - 0.6, "n1": deck_top(N1) + PYLON_TOP_ABOVE_DECK["n1"] - 0.6}
    if 0.0 <= s <= L:
        return CABLE_LOW + (CABLE_TOP - CABLE_LOW) * (2 * s / L - 1) ** 2
    side_sag = 343.0 ** 2 / (8 * (L ** 2 / (8 * (CABLE_TOP - CABLE_LOW))))   # same horizontal pull as the main span
    if S1 <= s < 0.0:
        u = s / S1                                      # 0 at the tower, 1 at S1
        return CABLE_TOP + (pz["s1"] - CABLE_TOP) * u - 4 * side_sag * u * (1 - u)
    if L < s <= N1:
        u = (s - L) / (N1 - L)
        return CABLE_TOP + (pz["n1"] - CABLE_TOP) * u - 4 * side_sag * u * (1 - u)
    if s < S1:                                          # back stay: pylon tops up to the housing
        top2 = deck_top(S2) + PYLON_TOP_ABOVE_DECK["s2"] - 0.6
        stops = [(S1, pz["s1"]), (S2, top2), (S_ANCH, ANCHOR_TOP - 1.0)]
    else:
        stops = [(N1, pz["n1"])]
    for (sa, za), (sb, zb) in zip(stops, stops[1:]):
        if min(sa, sb) <= s <= max(sa, sb):
            return za + (zb - za) * (s - sa) / (sb - sa)
    return stops[-1][1]


def cable_stations() -> list:
    pts = [S_ANCH, S2, S1] + [-k * 15.24 for k in range(int(-S1 / 15.24), 0, -1)]
    pts += [k * 15.24 for k in range(0, int((L - 3.0) / 15.24) + 1)] + [L]
    pts += [L + k * 15.24 for k in range(1, int((N1 - L - 3.0) / 15.24) + 1)] + [N1]
    return sorted(set(round(p, 3) for p in pts))


def cables() -> dict:
    stations = cable_stations()
    cab, susp, bands = Mesh(), Mesh(), Mesh()
    path = {sign: [(s, sign * cable_half(s), cable_z(s)) for s in stations] for sign in (1, -1)}
    for sign, pts in path.items():
        cab.tube(pts, CABLE_R, 6)
    hung = [k * 15.24 for k in range(int(S1 / 15.24) + 1, int(N1 / 15.24) + 1) if k * 15.24 > S1 + 5 and k * 15.24 < N1 - 5 and k != 0 and abs(k * 15.24 - L) > 5]
    for s in hung:
        zc, th, zdk = cable_z(s), cable_half(s), deck_top(s)
        ds = (cable_z(s + 1.0) - cable_z(s - 1.0)) / 2.0
        n = math.hypot(1.0, ds)
        near = -480.0 < s < 250.0                       # HAER 016331: four thin ropes to a suspender
        offsets = [(a_, b_) for a_ in (-0.18, 0.18) for b_ in (-0.14, 0.14)] if near else [(-0.45, 0.0), (0.45, 0.0)]
        for sign in (1, -1):
            for off, toff in offsets:
                susp.beam((s + off, sign * th + toff, zc), (s + off, sign * TRUSS_T + toff, zdk + 0.5), SUSPENDER_W, SUSPENDER_W,
                          up=(1, 0, 0), caps=False)
            bands.beam((s - 0.9 / n, sign * th, zc - 0.9 * ds / n), (s + 0.9 / n, sign * th, zc + 0.9 * ds / n),
                       2 * CABLE_R + 0.45, 2 * CABLE_R + 0.45, caps=False)
    to_object("cables", cab, "steel", STEEL)
    to_object("suspenders", susp, "steel", STEEL)
    to_object("cable_bands", bands, "steel", STEEL)
    low = min(z for pts in path.values() for s, _, z in pts if 0 <= s <= L)
    return {"cable_low": low, "cable_top_at_tower": max(z for pts in path.values() for s, _, z in pts if abs(s) < 1 or abs(s - L) < 1)}


# ---- south approach, pylons, arch, housings, Marin side ---------------------------------------------------------
def pylon(mesh: Mesh, s: float, t: float, top: float, ds: float = PYLON_DS, dt: float = PYLON_DT) -> None:
    mesh.chamfered(s, t, ds + 3.0, dt + 3.0, 0.0, 8.0, 0.8)
    mesh.chamfered(s, t, ds, dt, 8.0, top - 8.0, 0.8)
    mesh.chamfered(s, t, ds - 1.4, dt - 1.0, top - 8.0, top - 2.0, 0.7)
    mesh.chamfered(s, t, ds - 2.6, dt - 1.8, top - 2.0, top, 0.6)
    for k, h in enumerate((2.4, 3.6, 2.4)):                                  # the crown's three stepped teeth
        c = t + (k - 1) * (dt - 2.2) / 3
        mesh.box(s - (ds - 3.4) / 2, s + (ds - 3.4) / 2, c - (dt - 2.2) / 6, c + (dt - 2.2) / 6, top, top + h)


def housing(mesh: Mesh, s: float, top: float) -> None:
    """Two concrete anchorage housings flanking the roadway: a heavy block, then three Art Deco setbacks."""
    for sign in (1, -1):
        t = sign * HOUSING_T
        mesh.chamfered(s, t, HOUSING_DS + 3.0, HOUSING_DT + 3.0, 0.0, 8.0, 1.0)
        mesh.chamfered(s, t, HOUSING_DS, HOUSING_DT, 8.0, top - 7.0, 1.0)
        mesh.chamfered(s, t, HOUSING_DS - 2.0, HOUSING_DT - 1.6, top - 7.0, top - 3.0, 0.9)
        mesh.chamfered(s, t, HOUSING_DS - 4.0, HOUSING_DT - 3.2, top - 3.0, top, 0.8)


def approach() -> None:
    conc, arch = Mesh(), Mesh()
    for s, top in ((S1, deck_top(S1) + PYLON_TOP_ABOVE_DECK["s1"]), (S2, deck_top(S2) + PYLON_TOP_ABOVE_DECK["s2"])):
        for sign in (1, -1):
            pylon(conc, s, sign * PYLON_HALF, top)
    for sign in (1, -1):                                                  # the Marin end: plain low blocks and an abutment
        conc.chamfered(N1, sign * N1_HALF, 9.0, 4.4, 0.0, deck_top(N1) + PYLON_TOP_ABOVE_DECK["n1"], 0.8)
    conc.chamfered(N1 + 18.0, 0.0, 10.0, 34.0, 0.0, deck_top(N1 + 18.0) - TRUSS_DEPTH - 0.6, 0.8)
    housing(conc, S_ANCH, ANCHOR_TOP)
    # the Fort Point arch between the S1 and S2 pylons: two ribs, spandrel posts and bracing under the truss
    sa, sb = S1 - PYLON_DS / 2, S2 + PYLON_DS / 2
    ribs = {}
    for sign in (1, -1):
        pts = []
        for k in range(17):
            u = k / 16
            pts.append((sa + (sb - sa) * u, sign * 10.5, ARCH_SPRING_Z + ARCH_RISE * 4 * u * (1 - u)))
        ribs[sign] = pts
        for p0, p1 in zip(pts, pts[1:]):
            arch.beam(p0, p1, 2.6, 3.6, caps=True)
    posts = [sa + (sb - sa) * k / 12 for k in range(1, 12)]
    for i, s in enumerate(posts):
        u = (s - sa) / (sb - sa)
        zr = ARCH_SPRING_Z + ARCH_RISE * 4 * u * (1 - u) + 1.5
        zt = deck_top(s) - TRUSS_DEPTH
        for sign in (1, -1):
            arch.beam((s, sign * 10.5, zr), (s, sign * 10.5, zt), 1.4, 1.2, up=(1, 0, 0), caps=False)
        arch.beam((s, -10.5, zr - 0.6), (s, 10.5, zr - 0.6), 1.0, 1.4, caps=True)
    for s0, s1 in zip([sa] + posts, posts + [sb]):
        zr0 = ARCH_SPRING_Z + ARCH_RISE * 4 * ((s0 - sa) / (sb - sa)) * (1 - (s0 - sa) / (sb - sa)) + 1.5
        zr1 = ARCH_SPRING_Z + ARCH_RISE * 4 * ((s1 - sa) / (sb - sa)) * (1 - (s1 - sa) / (sb - sa)) + 1.5
        for sign in (1, -1):
            arch.beam((s0, sign * 10.5, max(zr0, 8.0)), (s1, sign * 10.5, deck_top(s1) - TRUSS_DEPTH), 0.9, 0.8)
            arch.beam((s0, sign * 10.5, deck_top(s0) - TRUSS_DEPTH), (s1, sign * 10.5, max(zr1, 8.0)), 0.9, 0.8)
    # S2 to the housings: a short plate-girder viaduct pier under the deck
    conc.chamfered((S2 + S_ANCH) / 2, 0.0, 5.0, 24.0, 0.0, deck_top(S_ANCH) - TRUSS_DEPTH - 0.4, 0.6)
    to_object("approach_concrete", conc, "concrete", CONCRETE)
    to_object("fort_point_arch", arch, "steel", STEEL)


# ---- build, export, measure -------------------------------------------------------------------------------------
def build() -> dict:
    export_glb.clear_scene()
    tower(0.0, "tower_south")
    tower(L, "tower_north")
    deck()
    measured = cables()
    approach()
    return measured


def deck_height_at(s: float) -> float:
    return deck_top(s)


def center_xz(obj) -> tuple:
    lo, hi = export_glb.bounds([obj])
    return ((lo.x + hi.x) / 2, (lo.z + hi.z) / 2)


def main() -> None:
    measured = build()
    info = export_glb.export(str(OUT))
    south, north = center_xz(OBJECTS["tower_south_steel"]), center_xz(OBJECTS["tower_north_steel"])
    tower_top = max(export_glb.bounds([OBJECTS[n]])[1].y for n in ("tower_south_steel", "tower_north_steel"))
    road = OBJECTS["roadway"]
    def roadway_top(at: float) -> float:
        """The roadway mesh's own top at station `at` (nodes sit on the stations asked for)."""
        return max(v.co.z for v in road.data.vertices if abs(v.co.x * AXIS[0] + v.co.y * AXIS[1] - at) < 1.0)

    top_at_mid = roadway_top(L / 2)
    measured.update({
        "triangles": info["triangles"], "lo_y": info["lo"][1], "hi_y": info["hi"][1], "tower_top": tower_top,
        "tower_spacing": math.hypot(north[0] - south[0], north[1] - south[1]),
        "length": info["hi"][2] - info["lo"][2], "deck_mid": top_at_mid,
        "deck_south_tower": roadway_top(0.0), "deck_north_tower": roadway_top(L),
        "deck_south_end_s": S_DECK_START, "deck_south_end": roadway_top(S_DECK_START),
        "cable_sag": measured["cable_top_at_tower"] - measured["cable_low"], "glb_bytes": OUT.stat().st_size,
    })
    print("MEASURED " + json.dumps(measured))


if __name__ == "__main__":
    main()
