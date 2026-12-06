# Builds game/rider/assets/rider.glb from Quaternius "Universal Base Characters" (CC0), Standard pack,
# Superhero_Male_FullBody.gltf. Run with Blender 5.3:
#   blender --background --python tools/rider/build_rider_glb.py -- <Superhero_Male_FullBody.gltf> <out.glb>
# What it does, in the character's rest pose (Blender axes: z up, -y forward, +x the character's left):
#   1. keeps the body and its skeleton; drops eyes, eyebrows, textures, UVs and vertex colors
#   2. slims the superhero build toward a road racer (arms, chest, neck) by pulling vertices toward
#      the bones that carry them; legs stay strong
#   3. cuts clean hem lines and splits the body into kit material slots: jersey, bibs, skin, sock,
#      shoe, glove (one surface each, so kit colors never bleed across a seam)
#   4. models a simple road helmet and wraparound glasses, skinned to the Head bone
#   5. welds normals smooth (the toon outline hull extrudes along them) and exports a glb
import math
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

SLIM = {  # radial scale about the bone axis for vertices that bone carries
    "upperarm_l": 0.80, "upperarm_r": 0.80, "lowerarm_l": 0.88, "lowerarm_r": 0.88,
    "clavicle_l": 0.86, "clavicle_r": 0.86, "spine_03": 0.88, "spine_02": 0.93,
    "neck_01": 0.88, "calf_l": 0.96, "calf_r": 0.96,
}
SHOE_TOP_Z = 0.115
SOCK_TOP_Z = 0.26
SHORTS_HEM_Z = 0.64
JERSEY_HEM_Z = 0.98
COLLAR_NECK_WEIGHT = 0.5
SLEEVE_X = 0.37
GLOVE_X = 0.69
GLOVE_END_X = 0.805
SHOE_RELAX_STEPS = 6
TOES_FRONT_OF_Y = -0.10  # in front of the ball joint
SOLE_Z = 0.012
GLASSES_BEHIND_NOSE = 0.01
HELMET_BROW = 0.61  # rim height at the front, as a share of the head's height
HELMET_RIM_TILT = 0.35
HELMET_GAP = 0.026
HELMET_SHELL = 0.012
HELMET_TAIL = 0.35
HELMET_RELAX_STEPS = 8
SLOTS = ["jersey", "bibs", "skin", "sock", "shoe", "glove", "helmet", "lens"]


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=argv[0])
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    body = bpy.data.objects["SuperHero_Male"]
    for o in list(bpy.data.objects):
        if o not in (arm, body):
            bpy.data.objects.remove(o)
    materials = [bpy.data.materials.new(name) for name in SLOTS]
    me = body.data
    me.materials.clear()
    for m in materials:
        me.materials.append(m)
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    while me.color_attributes:
        me.color_attributes.remove(me.color_attributes[0])
    slim(body, arm)
    cut_and_paint(body)
    head = head_box(body, arm)
    helmet = make_helmet(body, head, materials)
    glasses = make_glasses(head, materials)
    for o in (helmet, glasses):
        skin_to_head(o, arm)
    for o in (body, helmet, glasses):
        smooth(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in (arm, body, helmet, glasses):
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=argv[1], export_format="GLB", use_selection=True, export_animations=False,
        export_texcoords=False, export_normals=True, export_skins=True, export_morph=False,
        export_yup=True, export_apply=False,
    )


def bone_segments(arm):
    out = {}
    for b in arm.data.bones:
        out[b.name] = (arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local)
    return out


def closest_on_segment(p: Vector, a: Vector, b: Vector) -> Vector:
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return a + ab * t


def slim(body, arm) -> None:
    segs = bone_segments(arm)
    names = {g.index: g.name for g in body.vertex_groups}
    for v in body.data.vertices:
        total = 0.0
        moved = Vector()
        for g in v.groups:
            name = names[g.group]
            if g.weight <= 0.0 or name not in segs:
                continue
            a, b = segs[name]
            c = closest_on_segment(v.co, a, b)
            moved += (c + (v.co - c) * SLIM.get(name, 1.0)) * g.weight
            total += g.weight
        if total > 0.0:
            v.co = moved / total


def cut_and_paint(body) -> None:
    bm = bmesh.new()
    bm.from_mesh(body.data)

    def cut(co, no, keep) -> None:
        geom = [f for f in bm.faces if keep(f.calc_center_median())]
        edges = {e for f in geom for e in f.edges}
        verts = {v for f in geom for v in f.verts}
        bmesh.ops.bisect_plane(bm, geom=list(verts) + list(edges) + geom, plane_co=co, plane_no=no)

    legs = lambda c: abs(c.x) < 0.3 and c.z < 1.1
    for z in (SHOE_TOP_Z, SOCK_TOP_Z, SHORTS_HEM_Z):
        cut(Vector((0, 0, z)), Vector((0, 0, 1)), legs)
    cut(Vector((0, 0, JERSEY_HEM_Z)), Vector((0, 0, 1)), lambda c: abs(c.x) < 0.3 and c.z < 1.3)
    for side in (1, -1):
        arm_side = lambda c, s=side: c.x * s > 0.25 and c.z > 1.2
        for x in (SLEEVE_X, GLOVE_X, GLOVE_END_X):
            cut(Vector((x * side, 0, 0)), Vector((1, 0, 0)), arm_side)
    deform = bm.verts.layers.deform.active
    neck = [body.vertex_groups[n].index for n in ("neck_01", "Head")]
    for f in bm.faces:
        neck_w = sum(v[deform].get(g, 0.0) for v in f.verts for g in neck) / len(f.verts)
        f.material_index = SLOTS.index(region(f.calc_center_median(), neck_w))
    shoe_shape(bm)
    bm.to_mesh(body.data)
    bm.free()


def shoe_shape(bm) -> None:
    """Smooths the bare toes into a shoe toe box."""
    shoe = SLOTS.index("shoe")
    toes = [v for v in bm.verts if v.co.y < TOES_FRONT_OF_Y and all(f.material_index == shoe for f in v.link_faces)]
    upper = [v for v in toes if v.co.z > SOLE_Z]
    for _ in range(SHOE_RELAX_STEPS):  # side to side merges the toes; the sole stays flat
        bmesh.ops.smooth_vert(bm, verts=toes, factor=0.5, use_axis_x=True)
        bmesh.ops.smooth_vert(bm, verts=upper, factor=0.5, use_axis_z=True)


def region(c: Vector, neck_w: float) -> str:
    ax = abs(c.x)
    if c.z > 1.2 and ax > 0.25:  # arms, held out in the T pose
        if ax < SLEEVE_X:
            return "jersey"
        if GLOVE_X <= ax < GLOVE_END_X:
            return "glove"
        return "skin"
    if c.z < SHOE_TOP_Z:
        return "shoe"
    if c.z < SOCK_TOP_Z:
        return "sock"
    if c.z < SHORTS_HEM_Z:
        return "skin"
    if c.z < JERSEY_HEM_Z:
        return "bibs"
    if neck_w < COLLAR_NECK_WEIGHT:  # the collar follows the neck's skin weights, a ring around it
        return "jersey"
    return "skin"


def head_box(body, arm):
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
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=20, radius=0.2)
    bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((center.x, center.y, brow)))
    res = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=rim, plane_no=no, clear_inner=True)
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
    for v in bm.verts:
        v.co.y += max(0.0, v.co.y - center.y) * HELMET_TAIL
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=HELMET_SHELL)
    bm.to_mesh(baked)
    bm.free()
    baked.materials.append(materials[SLOTS.index("helmet")])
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
    for j, dz in enumerate((-0.021, 0.021)):
        row = []
        for i in range(n + 1):
            a = -1.15 + 2.3 * i / n  # radians around the face
            x = cx + math.sin(a) * half_w
            y = front + (1.0 - math.cos(a)) * 0.11
            row.append(bm.verts.new((x, y, eye_z + dz - 0.008 * abs(math.sin(a)))))
        rows.append(row)
    for i in range(n):
        bm.faces.new((rows[0][i], rows[0][i + 1], rows[1][i + 1], rows[1][i]))
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.006)
    me = bpy.data.meshes.new("glasses")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("lens")])
    o = bpy.data.objects.new("glasses", me)
    bpy.context.scene.collection.objects.link(o)
    return o


def skin_to_head(o, arm) -> None:
    g = o.vertex_groups.new(name="Head")
    g.add(range(len(o.data.vertices)), 1.0, "REPLACE")
    o.parent = arm
    mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = arm


def smooth(o) -> None:
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0001)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = True
    bm.to_mesh(o.data)
    bm.free()
    if o.data.has_custom_normals:
        bpy.context.view_layer.objects.active = o
        o.data.normals_split_custom_set([(0, 0, 0)] * len(o.data.loops))


main()
