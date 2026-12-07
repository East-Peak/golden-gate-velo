"""The one way a landmark model leaves Blender, so every GLB lands in the game's frame.

Frame (the 0c contract): meters, true size, origin at the landmark's anchor. In Blender X is east, Y is north and Z is
up; glTF "+Y up" turns that into the game's axes (+X east, -Z true north, +Y up), so a model is built north-up and
needs no rotation or heading in the game.

    blender --background --python tools/landmarks/export_glb.py -- <fixture> <out.glb>   # fixtures: axis_marker, multicolor, same_color, textured, standin_bridge
or from a modeling script run by Blender:
    import export_glb; export_glb.export("out.glb")                       # the whole scene
    export_glb.export("out.glb", [obj1, obj2])                             # only these objects

Color: a material's base color times its mesh's vertex color (the active color attribute), no textures.
Build materials with make_material() and color with paint(); both take sRGB colors as the game and the photos do.
"""
from __future__ import annotations

import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

AXIS_NAMES = {"east": "x", "north": "y", "up": "z"}  # the game axis a Blender axis becomes, for measure()


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def linear(color: tuple) -> tuple:
    """(r, g, b[, a]) in sRGB, as the game's Color values are, to the linear values Blender and glTF store."""
    return (*(srgb_to_linear(v) for v in color[:3]), color[3] if len(color) > 3 else 1.0)


def make_material(name: str, color: tuple = (1.0, 1.0, 1.0)) -> bpy.types.Material:
    """A material whose base color is `color` (sRGB). Nothing else is exported: the game's cel material replaces it."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = linear(color)
    return mat


def textured_material(name: str, size: int = 4) -> bpy.types.Material:
    """A material whose base color comes from one generated checker image of size x size pixels (the shape a generated
    model has: one albedo texture, at most 1024 px)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    img = bpy.data.images.new(name + "_albedo", size, size)
    img.pixels = [v for i in range(size * size) for v in ((0.9, 0.2, 0.2, 1.0) if (i + i // size) % 2 else (0.2, 0.2, 0.9, 1.0))]
    img.pack()
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    mat.node_tree.links.new(tex.outputs["Color"], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return mat


def paint(obj: bpy.types.Object, color_of_face) -> None:
    """Gives obj one vertex color per face corner: color_of_face(face_index) -> (r, g, b) in sRGB."""
    mesh = obj.data
    attr = mesh.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    for poly in mesh.polygons:
        c = linear(tuple(color_of_face(poly.index)))
        for loop in poly.loop_indices:
            attr.data[loop].color = c
    mesh.color_attributes.active_color = attr


def box(name: str, lo: tuple, hi: tuple, material: bpy.types.Material | None = None) -> bpy.types.Object:
    """An axis-aligned box from lo to hi (Blender axes: x east, y north, z up) in the scene."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.scale = tuple(h - l for l, h in zip(lo, hi))
    obj.location = tuple((h + l) / 2 for l, h in zip(lo, hi))
    bpy.context.view_layer.update()
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if material is not None:
        obj.data.materials.append(material)
    return obj


def bounds(objects: list) -> tuple[Vector, Vector]:
    """Corners (lo, hi) of the objects in the game's frame: x east, y up, z south (north is -z)."""
    pts = [Vector((p.x, p.z, -p.y)) for o in objects for p in (o.matrix_world @ Vector(c) for c in o.bound_box)]
    return (Vector(min(p[i] for p in pts) for i in range(3)), Vector(max(p[i] for p in pts) for i in range(3)))


def triangles(objects: list) -> int:
    deps = bpy.context.evaluated_depsgraph_get()
    return sum(len(o.evaluated_get(deps).to_mesh().loop_triangles) for o in objects if o.type == "MESH")


def export(path: str, objects: list | None = None) -> dict:
    """Writes a GLB (apply modifiers, +Y up, the active color attribute as COLOR_0) and returns {triangles, lo, hi} in the game's frame."""
    objects = [o for o in (objects if objects is not None else bpy.context.scene.objects) if o.type == "MESH"]
    if bpy.context.scene.unit_settings.system != "METRIC" or bpy.context.scene.unit_settings.scale_length != 1.0:
        raise ValueError("the scene must be metric with unit scale 1.0 (meters)")
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_materials="EXPORT", export_vertex_color="ACTIVE", export_image_format="AUTO", export_cameras=False, export_lights=False)
    lo, hi = bounds(objects)
    return {"triangles": triangles(objects), "lo": tuple(lo), "hi": tuple(hi)}


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0


def axis_marker() -> None:
    """Asymmetric on purpose: a 1 m hub, then arms of different lengths and colors: east 6 m (red), north 4 m (green),
    up 8 m (blue). A flipped or swapped axis changes which side is long."""
    hub = make_material("hub", (0.8, 0.8, 0.8))
    for name, lo, hi, color in [
        ("hub", (-1, -1, -1), (1, 1, 1), (0.8, 0.8, 0.8)),
        ("east_arm", (1, -0.5, -0.5), (6, 0.5, 0.5), (0.9, 0.1, 0.1)),
        ("north_arm", (-0.5, 1, -0.5), (0.5, 4, 0.5), (0.1, 0.8, 0.1)),
        ("up_arm", (-0.5, -0.5, 1), (0.5, 0.5, 8), (0.1, 0.2, 0.9)),
    ]:
        paint(box(name, lo, hi, hub), lambda _i, c=color: c)


def multicolor() -> None:
    """Three boxes in a row: red base color alone; white base color with green vertex color; half-blue base color
    with a different vertex color per face. The game must show base color times vertex color on each."""
    red = make_material("red", (0.9, 0.1, 0.1))
    white = make_material("white", (1.0, 1.0, 1.0))
    mix = make_material("mix", (0.5, 0.5, 1.0))
    box("plain_red", (0, 0, 0), (2, 2, 2), red)
    paint(box("vertex_green", (3, 0, 0), (5, 2, 2), white), lambda _i: (0.1, 0.8, 0.1))
    paint(box("product", (6, 0, 0), (8, 2, 2), mix), lambda i: ((1.0, 0.5, 0.5), (0.5, 1.0, 0.5), (0.5, 0.5, 0.5))[i % 3])


SAME_COLOR = (0.753, 0.212, 0.173)  # International Orange, sRGB


def same_color() -> None:
    """Two boxes of one sRGB color, one by base color on its material and one by vertex color over white: the game must
    show both exactly as it shows a building of that color."""
    box("by_material", (0, 0, 0), (2, 2, 2), make_material("orange", SAME_COLOR))
    paint(box("by_vertex", (3, 0, 0), (5, 2, 2), make_material("white", (1.0, 1.0, 1.0))), lambda _i: SAME_COLOR)


def textured() -> None:
    """One box with one 4 x 4 albedo texture and a UV map, as a generated model would arrive."""
    obj = box("textured", (0, 0, 0), (2, 2, 2), textured_material("checker"))
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.cube_project()
    bpy.ops.object.mode_set(mode="OBJECT")


def standin_bridge() -> None:
    """A stand-in `roadway` for tests until the real bridge model exists: a straight deck 30 m wide, 1.2 m deep, its top
    at the true deck height above the water, from the south tower anchor north for 400 m, plus a tower box for the eye."""
    deck = make_material("deck", (0.3, 0.3, 0.32))
    box("roadway", (-15, -50, 66.8), (15, 350, 68.0), deck)
    box("tower_stand_in", (-12, -4, 0), (-4, 4, 227), make_material("tower", (0.75, 0.21, 0.17)))


FIXTURES = {"axis_marker": axis_marker, "multicolor": multicolor, "textured": textured, "same_color": same_color, "standin_bridge": standin_bridge}


def main(argv: list[str]) -> None:
    name, out = argv
    clear_scene()
    FIXTURES[name]()
    info = export(out)
    print("EXPORTED", out, info)


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:])
