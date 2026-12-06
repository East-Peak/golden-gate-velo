# Kit seams on the rest-pose body: clean hem lines cut into the mesh and every face given a kit
# material slot (one surface each, so kit colors never bleed across a seam). Every line is placed
# from the skeleton, so the kit follows the body it is cut on.
import math

import bmesh
from mathutils import Vector

SLOTS = ["jersey", "bibs", "skin", "sock", "shoe", "glove", "helmet", "lens", "sole", "vent"]
SOCK_SHARE = 0.4  # sock cuff: this share of the way from ankle to knee (UCI allows up to half)
SHORTS_ABOVE_KNEE = 0.12  # bib shorts hem, meters above the knee joint
JERSEY_ABOVE_HIP = 0.01  # jersey hem at the front, meters above the hip joints...
JERSEY_FRONT_Y = -0.08  # (the front of the belly, rest pose)
JERSEY_DROP = 0.18  # ... and lower toward the back by this much per meter
SLEEVE_ABOVE_ELBOW = 0.06  # sleeve end, meters short of the elbow along the arm
GLOVE_PAST_WRIST = 0.004  # the glove's cuff starts just past the wrist joint...
GLOVE_PAST_KNUCKLES = 0.012  # ...and ends this far up the fingers, fingerless
# The collar: the neck is skin inside a round prism about the neck joint, above a plane that dips
# toward the front, so the hem runs round the base of the neck and lower under the throat.
COLLAR_ABOVE_NECK = 0.005  # the plane at the neck joint, meters above it
COLLAR_DIP = 0.3  # the plane drops toward the front by this much per meter
COLLAR_RADIUS = 0.07
COLLAR_SIDES = 20


def seams(arm) -> dict:
    """Hem heights (z) and arm cut distances (|x|, the arms held out in the rest pose)."""
    b = {x.name: arm.matrix_world @ x.head_local for x in arm.data.bones}
    knee, ankle = b["calf_l"].z, b["foot_l"].z
    knuckles = sum((b["%s_01_l" % f].x for f in ("index", "middle", "ring", "pinky")), 0.0) / 4.0
    return {
        "sock": ankle + (knee - ankle) * SOCK_SHARE,
        "shorts": knee + SHORTS_ABOVE_KNEE,
        "jersey": b["thigh_l"].z + JERSEY_ABOVE_HIP,
        "sleeve": b["lowerarm_l"].x - SLEEVE_ABOVE_ELBOW,
        "glove": b["hand_l"].x + GLOVE_PAST_WRIST,
        "glove_end": knuckles + GLOVE_PAST_KNUCKLES,
        "arm_from": b["upperarm_l"].x + 0.06,  # out past the armpit, a face belongs to an arm
        "arm_above": b["upperarm_l"].z - 0.2,
        "trunk_below": b["upperarm_l"].z - 0.15,
        "neck": b["neck_01"] + Vector((0, 0, COLLAR_ABOVE_NECK)),
    }


def jersey_hem(s: dict):
    """The jersey's hem: level with the hip joints at the front, dropping toward the back (a race
    jersey's longer tail, which covers the top of the bibs when the rider bends over the bars)."""
    return Vector((0, JERSEY_FRONT_Y, s["jersey"])), Vector((0, JERSEY_DROP, 1)).normalized()


def collar_planes(s: dict):
    """The dipping plane, then the prism's walls (outward normals)."""
    n = s["neck"]
    walls = []
    for k in range(COLLAR_SIDES):
        d = Vector((math.cos(2 * math.pi * k / COLLAR_SIDES), math.sin(2 * math.pi * k / COLLAR_SIDES), 0))
        walls.append((n + d * COLLAR_RADIUS, d))
    return [(n, Vector((0, -COLLAR_DIP, 1)).normalized())] + walls


def in_collar(c: Vector, s: dict) -> bool:
    return all((c - co).dot(no) * (1 if i == 0 else -1) > 0.0 for i, (co, no) in enumerate(collar_planes(s)))


def near_neck(c: Vector, s: dict) -> bool:
    """Close to the collar line: round the neck, no lower than just under the dipping plane."""
    n = s["neck"]
    co, no = collar_planes(s)[0]
    return (c.x - n.x) ** 2 + (c.y - n.y) ** 2 < (COLLAR_RADIUS + 0.04) ** 2 and -0.015 < (c - co).dot(no) < 0.1


def cut_and_paint(body, arm) -> None:
    s = seams(arm)
    bm = bmesh.new()
    bm.from_mesh(body.data)

    def cut(co, no, keep) -> None:
        geom = [f for f in bm.faces if keep(f.calc_center_median())]
        edges = {e for f in geom for e in f.edges}
        verts = {v for f in geom for v in f.verts}
        bmesh.ops.bisect_plane(bm, geom=list(verts) + list(edges) + geom, plane_co=co, plane_no=no)

    trunk = lambda c: abs(c.x) < s["arm_from"] and c.z < s["trunk_below"]
    for z in (s["sock"], s["shorts"]):
        cut(Vector((0, 0, z)), Vector((0, 0, 1)), trunk)
    cut(*jersey_hem(s), trunk)
    for side in (1, -1):
        arm_side = lambda c, k=side: c.x * k > s["arm_from"] and c.z > s["arm_above"]
        for x in (s["sleeve"], s["glove"], s["glove_end"]):
            cut(Vector((x * side, 0, 0)), Vector((1, 0, 0)), arm_side)
    for co, no in collar_planes(s):
        cut(co, no, lambda c: near_neck(c, s))
    deform = bm.verts.layers.deform.active
    head = body.vertex_groups["Head"].index
    for f in bm.faces:
        head_w = sum(v[deform].get(head, 0.0) for v in f.verts) / len(f.verts)
        f.material_index = SLOTS.index(region(f.calc_center_median(), head_w, s))
    bm.to_mesh(body.data)
    bm.free()


def region(c: Vector, head_w: float, s: dict) -> str:
    ax = abs(c.x)
    if c.z > s["arm_above"] and ax > s["arm_from"]:  # arms, held out in the rest pose
        if ax < s["sleeve"]:
            return "jersey"
        if s["glove"] <= ax < s["glove_end"]:
            return "glove"
        return "skin"
    if c.z < s["sock"]:
        return "sock"
    if c.z < s["shorts"]:
        return "skin"
    co, no = jersey_hem(s)
    if (c - co).dot(no) < 0.0:
        return "bibs"
    return "skin" if head_w > 0.5 or in_collar(c, s) else "jersey"
