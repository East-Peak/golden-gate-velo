# Kit seams on the rest-pose body: clean hem lines cut into the mesh and every face given a kit
# material slot (one surface each, so kit colors never bleed across a seam). Every line is placed
# from the skeleton, so the kit follows the body it is cut on.
import math

import bmesh
from mathutils import Vector

SLOTS = ["jersey", "bibs", "skin", "sock", "shoe", "glove", "helmet", "lens", "sole", "vent"]
SOCK_SHARE = 0.4  # sock cuff: this share of the way from ankle to knee (UCI allows up to half)
SHORTS_ABOVE_KNEE = 0.12  # bib shorts hem, meters above the knee joint
JERSEY_ABOVE_HIP = 0.05  # jersey hem, meters above the hip joints: level round the front and sides...
JERSEY_TAIL = 0.03  # ... easing down to this much lower at the middle of the back
SLEEVE_ABOVE_ELBOW = 0.06  # sleeve end, meters short of the elbow along the arm
GLOVE_PAST_WRIST = 0.004  # the glove's cuff starts just past the wrist joint...
GLOVE_PAST_KNUCKLES = 0.012  # ...and ends this far up the fingers, fingerless
# The collar: the neck is skin above a plane through the neck joint that dips toward the front, so
# the hem runs round the base of the neck and lower under the throat; past COLLAR_RADIUS from the
# neck the plane curves up steeply, so it never reaches the shoulders.
COLLAR_ABOVE_NECK = 0.005  # the plane at the neck joint, meters above it
COLLAR_DIP = 0.3  # the plane drops toward the front by this much per meter
COLLAR_RADIUS = 0.065
COLLAR_CURL = 30.0  # how steeply it curves up past that, per meter squared
COLLAR_REACH = 0.05  # the cut reaches no higher than this over the neck joint, clear of the jaw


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
        "pelvis": b["pelvis"],
    }


def tail_drop(c: Vector, s: dict) -> float:
    """How far below the level hem the jersey reaches at c: nothing at the front, easing to
    JERSEY_TAIL at the middle of the back (a race jersey's longer tail), by the direction round the
    body, so the hem follows the body's surface rather than a plane through the glutes."""
    d = Vector((c.x - s["pelvis"].x, c.y - s["pelvis"].y))
    back = 0.5 * (1.0 + d.y / max(d.length, 1e-6))
    return JERSEY_TAIL * back * back


COLLAR_NORMAL = Vector((0, -COLLAR_DIP, 1)).normalized()


def collar_rise(c: Vector, s: dict) -> float:
    """How far the collar surface curves up from its plane at c, by the distance from the neck."""
    n = s["neck"]
    r = math.hypot(c.x - n.x, c.y - n.y)
    return COLLAR_CURL * max(0.0, r - COLLAR_RADIUS) ** 2


def in_collar(c: Vector, s: dict) -> bool:
    return (c - Vector((0, 0, collar_rise(c, s))) - s["neck"]).dot(COLLAR_NORMAL) > 0.0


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
    for v in bm.verts:  # cut the hem level in a space where the tail is raised to meet it
        v.co.z += tail_drop(v.co, s)
    cut(Vector((0, 0, s["jersey"])), Vector((0, 0, 1)), trunk)
    for v in bm.verts:
        v.co.z -= tail_drop(v.co, s)
    for side in (1, -1):
        arm_side = lambda c, k=side: c.x * k > s["arm_from"] and c.z > s["arm_above"]
        for x in (s["sleeve"], s["glove"], s["glove_end"]):
            cut(Vector((x * side, 0, 0)), Vector((1, 0, 0)), arm_side)
    for v in bm.verts:  # likewise the collar, cut as a plane in a space where it is flat
        v.co.z -= collar_rise(v.co, s)
    cut(s["neck"], COLLAR_NORMAL, lambda c: s["trunk_below"] < c.z < s["neck"].z + COLLAR_REACH and abs(c.x) < s["arm_from"])
    for v in bm.verts:
        v.co.z += collar_rise(v.co, s)
    bm.normal_update()
    for f in bm.faces:  # faces wound against all their neighbors (a few in the source, round the mouth)
        nb = [g for e in f.edges for g in e.link_faces if g is not f]
        if nb and all(f.normal.dot(g.normal) < 0.0 for g in nb):
            f.normal_flip()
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
    if c.z + tail_drop(c, s) < s["jersey"]:
        return "bibs"
    return "skin" if head_w > 0.5 or in_collar(c, s) else "jersey"
