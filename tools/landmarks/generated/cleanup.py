"""Shared cleanup for a generated mesh: sanitized OBJ in, game GLB out. Blender only (blender --background --python <landmark script> -- <obj> [out.glb]).

What it does and does not do: it turns the generator's unit-less mesh into meters and lines it up with the anchor, drops floating
specks, decimates to budget, colors by a simple rule and exports through export_glb. It adds, mirrors and repairs nothing.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector  # noqa: F401  (Vector is used by the landmark scripts)

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import export_glb  # noqa: E402

LANDMARKS = json.loads((HERE.parents[2] / "data/landmarks/landmarks.json").read_text())["landmarks"]
UP_TO_Z = {"+z": Matrix.Identity(4), "+y": Matrix.Rotation(math.radians(90), 4, "X"), "-y": Matrix.Rotation(math.radians(-90), 4, "X"),
           "+x": Matrix.Rotation(math.radians(-90), 4, "Y"), "-z": Matrix.Rotation(math.radians(180), 4, "X")}


def landmark(lid: str) -> dict:
    return next(l for l in LANDMARKS if l["id"] == lid)


def offset(lm: dict, point: dict) -> Vector:
    """A named point relative to the landmark's anchor, in Blender's frame (the GLB's origin is the anchor): x east, y north."""
    return Vector((point["x"] - lm["anchor"]["x"], lm["anchor"]["z"] - point["z"], 0.0))


def load_obj(path: str) -> bpy.types.Object:
    export_glb.clear_scene()
    bpy.ops.wm.obj_import(filepath=path)
    obj = bpy.context.selected_objects[0]
    obj.rotation_euler = (0.0, 0.0, 0.0)  # the importer turns the object (file y up to Blender z up); the file's own axes are what UP names
    obj.scale = (1.0, 1.0, 1.0)
    bpy.context.view_layer.objects.active = obj
    return obj


def apply(obj, matrix: Matrix) -> None:
    obj.data.transform(matrix)
    obj.data.update()


def verts(obj) -> list[Vector]:
    return [v.co.copy() for v in obj.data.vertices]


def extent(obj) -> tuple[Vector, Vector]:
    pts = verts(obj)
    return Vector(min(p[i] for p in pts) for i in range(3)), Vector(max(p[i] for p in pts) for i in range(3))


def decimate(obj, target: int) -> None:
    tris = len(obj.data.loop_triangles) or sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris <= target:
        return
    mod = obj.modifiers.new("decimate", "DECIMATE")
    mod.ratio = target / tris
    bpy.ops.object.modifier_apply(modifier=mod.name)


def weld(obj, distance: float = 1e-6) -> None:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=distance)
    bm.to_mesh(obj.data)
    bm.free()


def remove_floaters(obj, min_fraction: float = 0.01) -> int:
    """Deletes connected pieces holding under min_fraction of the faces. Returns how many faces went."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    seen, pieces = set(), []
    for face in bm.faces:
        if face.index in seen:
            continue
        stack, piece = [face], []
        seen.add(face.index)
        while stack:
            f = stack.pop()
            piece.append(f)
            for edge in f.edges:
                for g in edge.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        stack.append(g)
        pieces.append(piece)
    biggest = max(len(p) for p in pieces)
    doomed = [f for p in pieces if len(p) < max(min_fraction * len(bm.faces), 1) and len(p) < biggest for f in p]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()
    return len(doomed)


def principal_axis_xy(obj) -> Vector:
    """Unit vector along the footprint's long axis (principal component of the vertex x, y)."""
    pts = verts(obj)
    cx, cy = sum(p.x for p in pts) / len(pts), sum(p.y for p in pts) / len(pts)
    sxx = sum((p.x - cx) ** 2 for p in pts)
    syy = sum((p.y - cy) ** 2 for p in pts)
    sxy = sum((p.x - cx) * (p.y - cy) for p in pts)
    theta = 0.5 * math.atan2(2 * sxy, sxx - syy)
    return Vector((math.cos(theta), math.sin(theta), 0.0))


def yaw(obj, radians: float) -> None:
    apply(obj, Matrix.Rotation(radians, 4, "Z"))


def bearing_of(v: Vector) -> float:
    """Angle of a Blender-frame direction, counterclockwise from east."""
    return math.atan2(v.y, v.x)


def paint_vertices(obj, color_of_face) -> None:
    """One color per vertex (the mean of its faces' colors) and smooth normals, so vertices stay shared and the GLB small."""
    mesh = obj.data
    sums = [[0.0, 0.0, 0.0, 0] for _ in mesh.vertices]
    for poly in mesh.polygons:
        r, g, b = export_glb.linear(tuple(color_of_face(poly.index)))[:3]
        for i in poly.vertices:
            s = sums[i]
            s[0] += r
            s[1] += g
            s[2] += b
            s[3] += 1
    attr = mesh.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    for i, (r, g, b, n) in enumerate(sums):
        attr.data[i].color = (r / max(n, 1), g / max(n, 1), b / max(n, 1), 1.0)
    mesh.color_attributes.active_color = attr
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))


def finish(obj, out: str, budget: int, color_of_face, material_name: str) -> dict:
    decimate(obj, budget)
    obj.data.update()
    obj.data.materials.clear()
    obj.data.materials.append(export_glb.make_material(material_name))
    paint_vertices(obj, color_of_face(obj))
    return export_glb.export(out, [obj])


def parse_args(*defaults):
    """(obj path, out glb or None, extra arguments or their defaults...) from the words after `--`."""
    argv = sys.argv[sys.argv.index("--") + 1:]
    out = argv[1] if len(argv) > 1 and argv[1] != "-" else None
    return (argv[0], out, *(argv[2 + i] if len(argv) > 2 + i else d for i, d in enumerate(defaults)))


def report(tag: str, info: dict, **extra) -> None:
    print(f"{tag} " + json.dumps({"triangles": info["triangles"], "lo": [round(c, 2) for c in info["lo"]],
                                  "hi": [round(c, 2) for c in info["hi"]], **extra}))


def normalize(obj, up: str, height: float, budget: int, floater_fraction: float = 0.01) -> dict:
    """z-up, welded, floaters gone, base on z = 0, footprint centered on x = y = 0, scaled uniformly so the height is `height` m."""
    apply(obj, UP_TO_Z[up])
    weld(obj)
    decimate(obj, budget * 4)
    removed = remove_floaters(obj, floater_fraction)
    lo, hi = extent(obj)
    scale = height / (hi.z - lo.z)
    apply(obj, Matrix.Scale(scale, 4) @ Matrix.Translation(Vector((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))))
    return {"scale_m_per_unit": scale, "floater_faces_removed": removed}


def place(obj, at: Vector) -> None:
    apply(obj, Matrix.Translation(Vector((at.x, at.y, 0.0))))


def band_color(z_edges, colors):
    """color_of_face factory: the face's center height picks a band color (z_edges ascending, len(colors) == len(z_edges) + 1)."""
    def factory(obj):
        mesh = obj.data
        zs = [sum(mesh.vertices[i].co.z for i in p.vertices) / len(p.vertices) for p in mesh.polygons]
        return lambda i: colors[sum(zs[i] >= e for e in z_edges)]
    return factory
