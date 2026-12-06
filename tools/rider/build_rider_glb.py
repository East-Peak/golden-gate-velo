# Builds game/rider/assets/rider.glb from Quaternius "Universal Base Characters" (CC0), Source pack,
# Regular_Male_FullBody.gltf (Base Characters/Exports/Godot - UE/). Run with Blender 5.3:
#   blender --background --python tools/rider/build_rider_glb.py -- <Regular_Male_FullBody.gltf> <out.glb>
# What it does, in the character's rest pose (Blender axes: z up, -y forward, +x the character's left):
#   1. keeps the body and its skeleton; drops eyes, eyebrows, the inside of the mouth, textures, UVs
#      and vertex colors
#   2. gives the neutral body a road racer's build (physique.py): real arm proportions (upper arms
#      and forearms lengthened, hands made smaller, bones and skin together), then muscle by muscle
#      lean arms and shoulders, flat chest and stomach, narrow waist, full quads with the teardrop
#      above the knee, calves with a high belly, glutes
#   3. cuts hem lines placed from the skeleton and splits the body into kit material slots (kit.py):
#      jersey, bibs, skin, sock, shoe, glove
#   4. models low-cut road shoes skinned to the foot bones, with the bare foot tucked inside them
#      (shoe.py), a road helmet (helmet.py) and wraparound glasses (gear.py) skinned to the Head bone
#   5. welds normals smooth (the toon outline hull extrudes along them) and exports a glb
import os
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gear  # noqa: E402
import helmet  # noqa: E402
import kit  # noqa: E402
import physique  # noqa: E402
import shoe  # noqa: E402

BODY = "RegularMale"
MOUTH = (Vector((-0.035, -0.12, 1.605)), Vector((0.035, -0.06, 1.645)))  # box round the mouth, rest pose


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=argv[0])
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    body = bpy.data.objects[BODY]
    for o in list(bpy.data.objects):
        if o not in (arm, body):
            bpy.data.objects.remove(o)
    materials = [bpy.data.materials.new(name) for name in kit.SLOTS]
    me = body.data
    me.materials.clear()
    for m in materials:
        me.materials.append(m)
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    while me.color_attributes:
        me.color_attributes.remove(me.color_attributes[0])
    close_mouth(body)
    physique.lengthen_arms(body, arm)
    physique.shape(body, arm)
    kit.cut_and_paint(body, arm)
    shoe.tuck_feet(body, arm)
    shoes = [shoe.make_shoe(body, arm, side, materials) for side in ("l", "r")]
    head = gear.head_box(body)
    shell = helmet.make_helmet(body, head, materials)
    glasses = gear.make_glasses(head, materials)
    for o in (shell, glasses):
        gear.skin_to_bone(o, arm, "Head")
    for o, side in zip(shoes, ("l", "r")):
        gear.skin_to_bone(o, arm, "foot_" + side)
    parts = [body, shell, glasses] + shoes
    for o in parts:
        smooth(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in [arm] + parts:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=argv[1], export_format="GLB", use_selection=True, export_animations=False,
        export_texcoords=False, export_normals=True, export_skins=True, export_morph=False,
        export_yup=True, export_apply=False,
    )


def close_mouth(body) -> None:
    """Drops the mouth's inside (faces hidden behind the lips from the front). Left in, the closed
    lips get welded onto it and fold into dark spikes."""
    me = body.data
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons])
    lo, hi = MOUTH
    bm = bmesh.new()
    bm.from_mesh(me)
    inside = []
    for f in bm.faces:
        c = f.calc_center_median()
        if all(lo[i] < c[i] < hi[i] for i in range(3)):
            hit = tree.ray_cast(c + Vector((0, -0.0005, 0)), Vector((0, -1, 0)), 0.2)
            if hit[0] is not None:
                inside.append(f)
    bmesh.ops.delete(bm, geom=inside, context="FACES")
    bm.to_mesh(me)
    bm.free()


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
