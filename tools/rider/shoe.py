# Road shoes: a slim low upper cut below the ankle bone, its top a padded collar round the ankle
# that the sock leaves as a smooth tube, a toe box tapering in plan to a narrow rounded tip, a thin
# flat stiff sole with a visible edge, and a dial and a strap as the closure. The bare foot inside
# is removed, so the shoe is shaped freely rather than stretched over it.
import math

import bmesh
import bpy
from mathutils import Vector

from kit import SLOTS

COLLAR_BELOW_ANKLE = 0.012  # the upper's top edge, meters under the ankle joint
WALL = 0.005
WIDTH = 1.0  # the shoe's half width at the ball, as a share of the ankle's radius
SLEEVE = 0.03  # the sock is drawn round from the collar up this far...
LEG_BAND = 0.04  # ... and the ankle's size read from the leg over that, this tall a band
TOE_PAST = 0.022  # the tip reaches this far past the toes
# Heel (0) to toe (1): (place, half width as a share of WIDTH, top as a share of the
# collar's height over the floor).
PROFILE = [
    (0.0, 0.85, 1.0), (0.15, 0.9, 1.0), (0.38, 0.86, 1.0), (0.55, 0.95, 0.74), (0.66, 1.0, 0.62),
    (0.8, 0.8, 0.5), (0.92, 0.5, 0.4), (1.0, 0.22, 0.32),
]
# Rounded ends past the heel and the tip: (meters on, size share); the last ring is a point.
END_HEEL = ((0.003, 0.9), (0.006, 0.7), (0.0085, 0.4), (0.0095, 0.0))
END_TOE = ((0.004, 0.88), (0.008, 0.65), (0.011, 0.35), (0.0125, 0.0))
END_LOW = 0.3  # an end closes to a point this share of the way up
SOLE, SOLE_LIP = 0.008, 0.003  # the stiff sole's thickness, and how far its edge stands out
SECTIONS, RING = 22, 28
COLLAR_PAD = 0.012  # the dark padding: the top round the ankle, this far out from the sock
DIAL_AT, DIAL_RADIUS, DIAL_HEIGHT = 0.5, 0.011, 0.005  # place heel to toe, size
STRAP_AT, STRAP_WIDTH = 0.72, 0.022  # the strap over the toes: place heel to toe, width


def collar_z(arm) -> float:
    return (arm.matrix_world @ arm.data.bones["foot_l"].head_local).z - COLLAR_BELOW_ANKLE


def _on_side(co: Vector, side: str) -> bool:
    return co.x * (1.0 if side == "l" else -1.0) > 0.0


def make_shoe(body, arm, side: str, materials):
    """The bare foot sets the shoe's length, the ankle its width. The foot is removed and the sock
    drawn into a round tube at the collar, which the upper's top closes round."""
    top = collar_z(arm)
    foot = [v.co.copy() for v in body.data.vertices if v.co.z < top and _on_side(v.co, side)]
    leg = [v.co.copy() for v in body.data.vertices if top + SLEEVE <= v.co.z < top + SLEEVE + LEG_BAND and _on_side(v.co, side)]
    ankle = sum(leg, Vector()) / len(leg)
    ankle_r = max(math.hypot(p.x - ankle.x, p.y - ankle.y) for p in leg)
    cx = ankle.x  # the shoe runs straight ahead under the ankle
    floor = min(p.z for p in foot)
    heel = max(max(p.y for p in foot), ankle.y + ankle_r) + WALL
    toe = min(p.y for p in foot) - TOE_PAST
    _sleeve(body, side, top, ankle, ankle_r)
    sections = []
    for i in range(SECTIONS + 1):
        t = i / SECTIONS
        y = heel + (toe - heel) * t
        w, h = _profile(t)
        w *= ankle_r * WIDTH
        dy = abs(y - ankle.y)
        if dy < ankle_r + WALL:  # round the ankle the top closes round the sock
            w = max(w, abs(ankle.x - cx) + math.sqrt((ankle_r + WALL) ** 2 - dy * dy))
        sections.append((y, w, floor + (top - floor) * h, 0.0))
    y0, w0, h0, _ = sections[0]
    y1, w1, h1, _ = sections[-1]
    sections = [(y0 + d, w0 * k, h0, (h0 - floor) * (1.0 - k)) for d, k in reversed(END_HEEL)] + sections
    sections += [(y1 - d, w1 * k, h1, (h1 - floor) * (1.0 - k)) for d, k in END_TOE]
    bm = bmesh.new()
    upper = _loft(bm, sections, cx, floor, False)
    _loft(bm, [(y, w + SOLE_LIP * (w > 0.0), floor, lift * SOLE * 0.5 / max(h - floor, 1e-6)) for y, w, h, lift in sections], cx, floor - SOLE, True)
    length = heel - toe
    bm.normal_update()  # new faces carry no normals until asked (the strap test reads them)
    for k, f in enumerate(bm.faces):
        f.material_index = 1 if k >= upper else 0
        if k < upper:
            c = f.calc_center_median()
            pad = c.z > top - 0.004 and math.hypot(c.x - ankle.x, c.y - ankle.y) < ankle_r + COLLAR_PAD
            strap = abs((heel - c.y) / length - STRAP_AT) * length < STRAP_WIDTH * 0.5 and f.normal.z > 0.2
            if pad or strap:
                f.material_index = 1
    _dial(bm, sections[len(END_HEEL):len(sections) - len(END_TOE)], cx)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("shoe_" + side)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("shoe")])
    me.materials.append(materials[SLOTS.index("sole")])
    o = bpy.data.objects.new("shoe_" + side, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def _sleeve(body, side: str, top: float, ankle: Vector, ankle_r: float) -> None:
    """Removes the bare foot (everything under the collar, and off the ankle up to SLEEVE over it)
    and draws what is left of the sock round the ankle into a tube, easing from round at the collar
    to the leg's own shape SLEEVE over it."""
    def gone(co: Vector) -> bool:
        off_ankle = math.hypot(co.x - ankle.x, co.y - ankle.y) > ankle_r + WALL
        return _on_side(co, side) and (co.z < top - WALL or (co.z < top + SLEEVE and off_ankle))

    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if all(gone(v.co) for v in f.verts)], context="FACES")
    for v in bm.verts:
        if _on_side(v.co, side) and v.co.z < top + SLEEVE:
            d = Vector((v.co.x - ankle.x, v.co.y - ankle.y))
            k = min(1.0, (top + SLEEVE - v.co.z) / SLEEVE)
            if d.length > ankle_r:
                d = d.lerp(d.normalized() * ankle_r, k)
                v.co.x, v.co.y = ankle.x + d.x, ankle.y + d.y
    bm.to_mesh(body.data)
    bm.free()


def _profile(t: float):
    for (t0, w0, h0), (t1, w1, h1) in zip(PROFILE, PROFILE[1:]):
        if t <= t1:
            k = (t - t0) / (t1 - t0)
            k = k * k * (3.0 - 2.0 * k)  # smooth between the stations
            return w0 + (w1 - w0) * k, h0 + (h1 - h0) * k
    return PROFILE[-1][1], PROFILE[-1][2]


def _loft(bm, sections, cx: float, bottom: float, slab: bool) -> int:
    """Rings heel to toe, flat underneath and rounded over (a slab: rounded only at its edge); each
    ring shrinks by lift toward END_LOW of its height (a slab toward its middle), so the ends close
    to a rounded point.
    Returns the face count."""
    rings = []
    for y, w, h, lift in sections:
        lo, hi = (bottom + lift, h - lift) if slab else (bottom + lift * END_LOW, h - lift * (1.0 - END_LOW))
        ring = []
        for j in range(RING):
            a = 2.0 * math.pi * j / RING
            c, s = math.cos(a), math.sin(a)
            x = cx + w * math.copysign(abs(c) ** (0.5 if slab else 0.65), c)
            z = lo + (hi - lo) * (0.5 + 0.5 * math.copysign(abs(s) ** (0.2 if slab or s < 0.0 else 0.85), s))
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for j in range(RING):
            k = (j + 1) % RING
            bm.faces.new((a[j], a[k], b[k], b[j]))
    return len(bm.faces)


def _dial(bm, sections, cx: float) -> None:
    i = round(DIAL_AT * (len(sections) - 1))
    y, _, h, _ = sections[i]
    before = len(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=DIAL_RADIUS, radius2=DIAL_RADIUS * 0.85, depth=DIAL_HEIGHT)
    new = list(bm.faces)[before:]
    slope = math.atan2(sections[i - 1][2] - sections[i + 1][2], abs(sections[i + 1][0] - sections[i - 1][0]))
    for v in {v for f in new for v in f.verts}:
        p = v.co.copy()
        v.co = Vector((cx + p.x, y + p.y * math.cos(slope) - p.z * math.sin(slope), h + p.z * math.cos(slope) + p.y * math.sin(slope)))
    for f in new:
        f.material_index = 1
