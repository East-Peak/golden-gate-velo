# Glasses, modeled round the rest-pose head's own box so they fit whatever body they are built on,
# and skinning each piece of gear to one bone.
import math

import bmesh
import bpy
from mathutils import Vector

from kit import SLOTS

GLASSES_BEHIND_NOSE = 0.01
GLASSES_HALF_H = 0.025
GLASSES_TEMPLE = 0.085  # arms back toward the ears


def head_box(body):
    g = body.vertex_groups["Head"].index
    pts = [v.co.copy() for v in body.data.vertices if any(x.group == g and x.weight > 0.6 for x in v.groups)]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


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
