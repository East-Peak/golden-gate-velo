# Builds game/rider/assets/rider.glb from Quaternius "Universal Base Characters" (CC0), Source pack,
# Regular_Male_FullBody.gltf (Base Characters/Exports/Godot - UE/). Run with Blender 5.3:
#   blender --background --python tools/rider/build_rider_glb.py -- <Regular_Male_FullBody.gltf> <out.glb>
# What it does, in the character's rest pose (Blender axes: z up, -y forward, +x the character's left):
#   1. keeps the body and its skeleton; drops eyes, eyebrows, textures, UVs and vertex colors
#   2. gives the neutral body a road racer's build (physique.py): real arm proportions (upper arms
#      and forearms lengthened, hands made smaller, bones and skin together), then muscle by muscle
#      lean arms and shoulders, flat chest and stomach, narrow waist, full quads with the teardrop
#      above the knee, calves with a high belly, glutes
#   3. cuts hem lines placed from the skeleton and splits the body into kit material slots (kit.py):
#      jersey, bibs, skin, sock, shoe, glove
#   4. models road shoes (stiff flat sole, closed toe box, heel cup) skinned to the foot bones, with
#      the bare foot tucked inside them, and a road helmet and wraparound glasses skinned to the Head
#      bone (gear.py)
#   5. welds normals smooth (the toon outline hull extrudes along them) and exports a glb
import os
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gear  # noqa: E402
import kit  # noqa: E402
import physique  # noqa: E402

BODY = "RegularMale"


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
    physique.lengthen_arms(body, arm)
    physique.shape(body, arm)
    kit.cut_and_paint(body, arm)
    shoes = [gear.make_shoe(body, arm, side, materials) for side in ("l", "r")]
    gear.tuck_feet(body, arm)
    head = gear.head_box(body)
    helmet = gear.make_helmet(body, head, materials)
    glasses = gear.make_glasses(head, materials)
    for o in (helmet, glasses):
        gear.skin_to_bone(o, arm, "Head")
    for o, side in zip(shoes, ("l", "r")):
        gear.skin_to_bone(o, arm, "foot_" + side)
    parts = [body, helmet, glasses] + shoes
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
