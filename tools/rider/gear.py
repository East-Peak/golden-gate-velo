# Road shoes, helmet and glasses, modeled around the rest-pose body and skinned to one bone each.
# Heights are measured from the ankle joint and the head's own box, so they fit whatever body they
# are built on.
import math

import bmesh
import bpy
from mathutils import Vector

from kit import SLOTS

FOOT_ABOVE_ANKLE = 0.034  # below this height over the ankle joint is the bare foot
FOOT_TUCK = 0.8  # the bare foot shrinks by this much about its middle, to hide inside the shoe
FOOT_TUCK_FULL = -0.026  # ... fully below this height over the ankle, easing to none at...
FOOT_TUCK_NONE = 0.014  # ... this one (the sock coming out of the shoe)
FOOT_MIDDLE_Z = 0.035  # the tuck's center height over the floor
SHOE_SOLE = 0.010  # the stiff sole under the foot
SHOE_WALL = 0.006  # the upper stands this far off the foot
SHOE_SECTIONS = 14
SHOE_RING = 20
# Along the shoe, heel (0) to toe (1): (place, half-width as a share of the foot's, top height in m).
SHOE_PROFILE = [
    (0.0, 0.58, 0.078), (0.08, 0.72, 0.082), (0.25, 0.78, 0.074), (0.45, 0.82, 0.064),
    (0.65, 0.90, 0.050), (0.8, 0.88, 0.040), (0.92, 0.72, 0.031), (1.0, 0.32, 0.020),
]
GLASSES_BEHIND_NOSE = 0.01
HELMET_BROW = 0.61  # rim height at the front, as a share of the head's height
HELMET_RIM_TILT = 0.12
HELMET_GAP = 0.018
HELMET_SHELL = 0.012
HELMET_RELAX_STEPS = 8
HELMET_LONG = 0.55  # the back stretched out by this share of its distance behind the head's middle
HELMET_DROP = 0.12  # ... and drawn down toward the nape by this share
HELMET_TAPER = 0.45  # ... and narrowed toward the tail
HELMET_VENTS = (-0.055, -0.02, 0.02, 0.055)  # x offsets of the long vents over the top
HELMET_VENT_HALF_W = 0.008
GLASSES_HALF_H = 0.025
GLASSES_TEMPLE = 0.085  # arms back toward the ears


def ankle_z(arm) -> float:
    return (arm.matrix_world @ arm.data.bones["foot_l"].head_local).z


def foot_points(body, arm, side: str):
    """The bare foot's vertices, on one side."""
    s = 1.0 if side == "l" else -1.0
    top = ankle_z(arm) + FOOT_ABOVE_ANKLE
    return [v.co.copy() for v in body.data.vertices if v.co.z < top and v.co.x * s > 0.0]


def make_shoe(body, arm, side: str, materials):
    """A road shoe lofted around the foot: a closed upper of rounded sections, heel cup to toe box,
    on a flat stiff sole slab of its own color."""
    pts = foot_points(body, arm, side)
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    cx = (lo.x + hi.x) * 0.5
    half_w = (hi.x - lo.x) * 0.5 + SHOE_WALL
    heel = hi.y + SHOE_WALL
    toe = lo.y - SHOE_WALL * 2.0
    floor = lo.z
    bm = bmesh.new()

    def profile(t: float):
        for (t0, w0, h0), (t1, w1, h1) in zip(SHOE_PROFILE, SHOE_PROFILE[1:]):
            if t <= t1:
                k = (t - t0) / max(t1 - t0, 1e-6)
                return w0 + (w1 - w0) * k, h0 + (h1 - h0) * k
        return SHOE_PROFILE[-1][1], SHOE_PROFILE[-1][2]

    def loft(bottom: float, top_of, width_scale: float, flat_top: bool):
        rings = []
        for i in range(SHOE_SECTIONS + 1):
            t = i / SHOE_SECTIONS
            w, h = profile(t)
            y = heel + (toe - heel) * t
            top = bottom + (SHOE_SOLE if flat_top else top_of(h))
            ring = []
            for j in range(SHOE_RING):
                a = 2.0 * math.pi * j / SHOE_RING
                c, sn = math.cos(a), math.sin(a)
                x = cx + half_w * w * width_scale * math.copysign(abs(c) ** 0.7, c)
                z = (bottom + top) * 0.5 + (top - bottom) * 0.5 * math.copysign(abs(sn) ** (0.25 if flat_top else 0.6), sn)
                ring.append(bm.verts.new((x, y, max(z, bottom))))
            rings.append(ring)
        for a, b in zip(rings, rings[1:]):
            for j in range(SHOE_RING):
                k = (j + 1) % SHOE_RING
                bm.faces.new((a[j], a[k], b[k], b[j]))
        for ring, flip in ((rings[0], True), (rings[-1], False)):
            cap = bm.verts.new(sum((v.co for v in ring), Vector()) / len(ring))
            for j in range(SHOE_RING):
                k = (j + 1) % SHOE_RING
                bm.faces.new((ring[k], ring[j], cap) if flip else (ring[j], ring[k], cap))
        return len(bm.faces)

    upper_faces = loft(floor, lambda h: h, 1.0, False)
    for f in bm.faces[:upper_faces]:
        f.material_index = 0
    loft(floor - SHOE_SOLE, None, 1.06, True)
    for f in bm.faces[upper_faces:]:
        f.material_index = 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("shoe_" + side)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("shoe")])
    me.materials.append(materials[SLOTS.index("sole")])
    o = bpy.data.objects.new("shoe_" + side, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def tuck_feet(body, arm) -> None:
    """Shrinks the bare feet about their middles so no toe pokes through the shoe."""
    ankle = ankle_z(arm)
    full, none = ankle + FOOT_TUCK_FULL, ankle + FOOT_TUCK_NONE
    for side in ("l", "r"):
        pts = foot_points(body, arm, side)
        mid = sum(pts, Vector()) / len(pts)
        mid.z = FOOT_MIDDLE_Z
        s = 1.0 if side == "l" else -1.0
        for v in body.data.vertices:
            if v.co.x * s > 0.0 and v.co.z < none:
                k = FOOT_TUCK + (1.0 - FOOT_TUCK) * max(0.0, v.co.z - full) / (none - full)
                v.co = mid + (v.co - mid) * k


def head_box(body):
    g = body.vertex_groups["Head"].index
    pts = [v.co.copy() for v in body.data.vertices if any(x.group == g and x.weight > 0.6 for x in v.groups)]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def make_helmet(body, head, materials):
    """A dome cut at a rim over the brow, shrink-wrapped onto the skull with a gap, drawn back to a
    short tail, then given a shell thickness."""
    lo, hi = head
    brow = lo.z + (hi.z - lo.z) * HELMET_BROW
    rim = Vector(((lo.x + hi.x) * 0.5, lo.y, brow))
    no = Vector((0, HELMET_RIM_TILT, 1)).normalized()
    center = (lo + hi) * 0.5
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=96, v_segments=40, radius=0.2)
    bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((center.x, center.y, brow)))
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=rim, plane_no=no, clear_inner=True)
    me = bpy.data.meshes.new("helmet")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("helmet", me)
    bpy.context.scene.collection.objects.link(o)
    wrap = o.modifiers.new("wrap", "SHRINKWRAP")
    wrap.target = body
    wrap.wrap_method = "NEAREST_SURFACEPOINT"
    wrap.offset = HELMET_GAP
    relax = o.modifiers.new("relax", "SMOOTH")
    relax.iterations = HELMET_RELAX_STEPS
    eval_obj = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
    baked = bpy.data.meshes.new_from_object(eval_obj)
    o.modifiers.clear()
    o.data = baked
    bm = bmesh.new()
    bm.from_mesh(baked)
    depth = hi.y - center.y
    for v in bm.verts:  # a road helmet: long, drawn down and narrowed to a tail at the back
        back = max(0.0, v.co.y - center.y) / depth
        v.co.y += max(0.0, v.co.y - center.y) * HELMET_LONG
        v.co.z -= back * back * depth * HELMET_DROP
        v.co.x = center.x + (v.co.x - center.x) * (1.0 - HELMET_TAPER * back * back)
    rim_verts = [v for v in bm.verts if v.is_boundary]
    for _ in range(HELMET_RELAX_STEPS):  # a clean rim line where the shrink-wrap left it wavy
        bmesh.ops.smooth_vert(bm, verts=rim_verts, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    for x in HELMET_VENTS:  # straight vent edges: cut the shell along them first
        for edge in (x - HELMET_VENT_HALF_W, x + HELMET_VENT_HALF_W):
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=Vector((center.x + edge, 0, 0)), plane_no=Vector((1, 0, 0)))
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=HELMET_SHELL)
    ceiling = hi.z + HELMET_GAP + HELMET_SHELL * 2.0  # solidify throws a few degenerate pole verts upward
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z > ceiling], context="VERTS")
    top = hi.z - (hi.z - lo.z) * 0.12
    for f in bm.faces:  # long vents front to back over the crown, on the outer shell
        c = f.calc_center_median()
        outward = f.normal.dot(c - center) > 0.0
        if outward and c.z > top - 0.06 and f.normal.z > 0.35 and any(abs(c.x - center.x - x) < HELMET_VENT_HALF_W for x in HELMET_VENTS):
            f.material_index = 1
    bm.to_mesh(baked)
    bm.free()
    baked.materials.append(materials[SLOTS.index("helmet")])
    baked.materials.append(materials[SLOTS.index("vent")])
    return o


def make_glasses(head, materials):
    lo, hi = head
    eye_z = lo.z + (hi.z - lo.z) * 0.545
    front = lo.y + GLASSES_BEHIND_NOSE
    half_w = (hi.x - lo.x) * 0.5 + 0.004
    cx = (lo.x + hi.x) * 0.5
    bm = bmesh.new()
    rows = []
    n = 14
    for dz in (-GLASSES_HALF_H, GLASSES_HALF_H):  # one shield lens wrapping round the face
        row = []
        for i in range(n + 1):
            a = -1.25 + 2.5 * i / n  # radians around the face
            x = cx + math.sin(a) * half_w
            y = front + (1.0 - math.cos(a)) * 0.11
            eyes = 0.55 + 0.45 * math.exp(-((abs(a) - 0.5) / 0.45) ** 2)  # tallest over each eye
            bridge = 0.010 * math.exp(-(a / 0.18) ** 2) if dz < 0 else 0.0  # notch over the nose
            row.append(bm.verts.new((x, y, eye_z + dz * eyes + bridge)))
        rows.append(row)
    for i in range(n):
        bm.faces.new((rows[0][i], rows[0][i + 1], rows[1][i + 1], rows[1][i]))
    for end in (0, n):  # temples back to the ears
        b0, t0 = rows[0][end].co, rows[1][end].co
        mid_z = (b0.z + t0.z) * 0.5
        quad = [bm.verts.new((b0.x, b0.y, mid_z - 0.004)), bm.verts.new((t0.x, t0.y, mid_z + 0.004)),
                bm.verts.new((b0.x, b0.y + GLASSES_TEMPLE, mid_z + 0.002)), bm.verts.new((b0.x, b0.y + GLASSES_TEMPLE, mid_z - 0.006))]
        bm.faces.new((quad[0], quad[3], quad[2], quad[1]) if end == 0 else quad)
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.006)
    me = bpy.data.meshes.new("glasses")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("lens")])
    o = bpy.data.objects.new("glasses", me)
    bpy.context.scene.collection.objects.link(o)
    return o


def skin_to_bone(o, arm, bone: str) -> None:
    g = o.vertex_groups.new(name=bone)
    g.add(range(len(o.data.vertices)), 1.0, "REPLACE")
    o.parent = arm
    mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
