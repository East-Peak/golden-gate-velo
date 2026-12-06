# Road shoes: a slim low upper lofted round the bare foot (tucked and narrowed inside it first), cut
# below the ankle bone with a dark padded collar the sock comes out of, a narrow pointed toe, a thin
# flat stiff sole with a visible edge, and a dial and a strap as the closure.
import math

import bmesh
import bpy
from mathutils import Vector

from kit import SLOTS

COLLAR_BELOW_ANKLE = 0.012  # the upper's top edge, meters under the ankle joint
TUCK = 0.75  # the bare foot shrinks this much toward the middle of its sole inside the shoe...
TUCK_EASE = 0.025  # ... easing to none at the collar over this height
TOE_POINT = 0.3  # the forefoot narrows to this share of its width at the tip...
TOE_FROM = 0.45  # ... from this share of the way heel to toe
TOE_PAST = 0.025  # the shoe's tip reaches this far past the toes
TOE_TIP = 0.2  # the upper's width at the tip, as a share
HEEL_ROUND, HEEL_SPAN = 0.7, 0.14  # the heel cup's width at the back, and how far it rounds out
# Rounded ends past the heel and the tip: (meters on, width share), closing the loft gently.
END_HEEL = ((0.009, 0.25), (0.006, 0.7))
END_TOE = ((0.004, 0.55), (0.007, 0.15))
SOLE = 0.008  # the stiff sole under the upper
SOLE_LIP = 0.003  # its edge stands out round the upper by this much
WALL = 0.005  # the upper stands this far off the foot
ROUND = 1.02  # the section's half width over the foot's (an oval round the foot's box)
SECTIONS, RING = 18, 24
SLAB = 0.02  # foot points this far either side of a section shape it
COLLAR_BAND = 0.006  # the padded collar: upper faces this close under the top edge
DIAL_AT, DIAL_RADIUS, DIAL_HEIGHT = 0.5, 0.011, 0.005  # place heel to toe, size
STRAP_AT, STRAP_WIDTH = 0.68, 0.025  # place heel to toe and width of the strap over the toes


def ankle_z(arm) -> float:
    return (arm.matrix_world @ arm.data.bones["foot_l"].head_local).z


def collar_z(arm) -> float:
    return ankle_z(arm) - COLLAR_BELOW_ANKLE


def _foot(body, arm, side: str):
    s = 1.0 if side == "l" else -1.0
    top = collar_z(arm)
    return [v for v in body.data.vertices if v.co.z < top and v.co.x * s > 0.0]


def tuck_feet(body, arm) -> None:
    """Shrinks each bare foot about its middle and narrows its forefoot to the shoe's pointed toe,
    fully below the collar and easing to nothing at it, so the leg above is untouched."""
    top = collar_z(arm)
    for side in ("l", "r"):
        verts = _foot(body, arm, side)
        mid = sum((v.co for v in verts), Vector()) / len(verts)
        mid.z = min(v.co.z for v in verts)  # the sole stays on the floor; the rest draws in toward it
        heel = max(v.co.y for v in verts)
        toe = min(v.co.y for v in verts)
        for v in verts:
            k = min(1.0, (top - v.co.z) / TUCK_EASE)
            t = (heel - v.co.y) / (heel - toe)
            narrow = 1.0 - (1.0 - TOE_POINT) * max(0.0, (t - TOE_FROM) / (1.0 - TOE_FROM)) ** 1.5
            p = mid + (v.co - mid) * TUCK
            p.x = mid.x + (p.x - mid.x) * narrow
            v.co = v.co.lerp(p, k)


def make_shoe(body, arm, side: str, materials):
    pts = [v.co.copy() for v in _foot(body, arm, side)]
    top = collar_z(arm)
    cx = sum(p.x for p in pts) / len(pts)
    floor = min(p.z for p in pts)
    heel = max(p.y for p in pts) + WALL
    toe = min(p.y for p in pts) - TOE_PAST
    sections = []
    for i in range(SECTIONS + 1):
        y = heel + (toe - heel) * i / SECTIONS
        near = [p for p in pts if abs(p.y - y) < SLAB] or [min(pts, key=lambda p: abs(p.y - y))]
        w = max(abs(p.x - cx) for p in near) * ROUND + WALL
        h = min(max(p.z for p in near) + WALL, top)
        heel_cup, toe_box = _ends(i / SECTIONS)
        sections.append((y, w * heel_cup * toe_box, floor + (h - floor) * (0.55 + 0.45 * toe_box)))
    (y0, w0, h0), (y1, w1, h1) = sections[0], sections[-1]
    sections = [(y0 + d, w0 * k, floor + (h0 - floor) * (0.6 + 0.4 * k)) for d, k in END_HEEL] + sections
    sections += [(y1 - d, w1 * k, floor + (h1 - floor) * (0.5 + 0.5 * k)) for d, k in END_TOE]
    bm = bmesh.new()
    upper = _loft(bm, sections, cx, floor, False)
    _loft(bm, [(y, w + SOLE_LIP, floor) for y, w, _ in sections], cx, floor - SOLE, True)
    for f in bm.faces:
        f.material_index = 0
    for f in bm.faces[upper:]:
        f.material_index = 1
    for f in bm.faces[:upper]:
        c = f.calc_center_median()
        t = (heel - c.y) / (heel - toe)
        if c.z > top - COLLAR_BAND or (abs(t - STRAP_AT) * (heel - toe) < STRAP_WIDTH * 0.5 and f.normal.z > 0.2):
            f.material_index = 1
    _dial(bm, sections, cx, heel, toe)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("shoe_" + side)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("shoe")])
    me.materials.append(materials[SLOTS.index("sole")])
    o = bpy.data.objects.new("shoe_" + side, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def _ends(t: float):
    """Plan-view rounding of the heel cup and the pointed toe, as width shares (heel 0, toe 1)."""
    heel_cup = HEEL_ROUND + (1.0 - HEEL_ROUND) * math.sin(min(t / HEEL_SPAN, 1.0) * math.pi / 2.0)
    k = max(0.0, (t - TOE_FROM) / (1.0 - TOE_FROM))
    toe_box = TOE_TIP + (1.0 - TOE_TIP) * math.cos(k * math.pi / 2.0) ** 0.8
    return heel_cup, toe_box


def _loft(bm, sections, cx: float, bottom: float, slab: bool) -> int:
    """Rounded sections (flat underneath) heel to toe, capped at both ends. Returns the face count."""
    rings = []
    for y, w, h in sections:
        ring = []
        for j in range(RING):
            a = 2.0 * math.pi * j / RING
            c, s = math.cos(a), math.sin(a)
            x = cx + w * math.copysign(abs(c) ** (0.5 if slab else 0.6), c)
            z = bottom + (h - bottom) * (0.5 + 0.5 * math.copysign(abs(s) ** (0.2 if slab or s < 0.0 else 0.9), s))  # square under, round over
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for j in range(RING):
            k = (j + 1) % RING
            bm.faces.new((a[j], a[k], b[k], b[j]))
    for ring in (rings[0], rings[-1]):
        cap = bm.verts.new(sum((v.co for v in ring), Vector()) / RING)
        for j in range(RING):
            bm.faces.new((ring[j], ring[(j + 1) % RING], cap))
    return len(bm.faces)


def _dial(bm, sections, cx: float, heel: float, toe: float) -> None:
    i = round(DIAL_AT * (len(sections) - 1))
    y, _, h = sections[i]
    before = len(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=DIAL_RADIUS, radius2=DIAL_RADIUS * 0.85, depth=DIAL_HEIGHT)
    new = list(bm.faces)[before:]
    verts = {v for f in new for v in f.verts}
    slope = math.atan2(sections[i + 1][2] - sections[i - 1][2], abs(sections[i + 1][0] - sections[i - 1][0]))
    for v in verts:
        p = v.co.copy()
        v.co = Vector((cx + p.x, y + p.y * math.cos(slope) + p.z * math.sin(slope), h + p.z * math.cos(slope) - p.y * math.sin(slope)))
    for f in new:
        f.material_index = 1
