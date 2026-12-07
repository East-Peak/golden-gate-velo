"""Renders modeled.glb from a lat/lon camera for a side-by-side with a photo.

    blender --background --python tools/landmarks/sutro_render.py -- <glb> <out.png> <east_m> <north_m> <up_m> <heading_deg> <pitch_deg> <hfov_deg> <width> <height>
east/north/up are meters from the anchor (up above the anchor's ground); heading is compass, clockwise from north."""
import math
import sys

import bpy
from mathutils import Euler, Vector

glb, out, e, n, u, heading, pitch, hfov, w, h = sys.argv[sys.argv.index("--") + 1:]
e, n, u, heading, pitch, hfov, w, h = map(float, (e, n, u, heading, pitch, hfov, w, h))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
scene = bpy.context.scene
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
cam.data.sensor_fit = "HORIZONTAL"
cam.data.angle = math.radians(hfov)
cam.data.clip_end = 20000
cam.location = (e, n, u)
# glTF import: game frame is X east, Y up, Z south; Blender's importer converts back to X east, Y north, Z up
cam.rotation_euler = Euler((math.radians(90 + pitch), 0, math.radians(-heading)), "XYZ")
scene.camera = cam
scene.render.resolution_x, scene.render.resolution_y = int(w), int(h)
scene.render.engine = "BLENDER_WORKBENCH"
sh = scene.display.shading
sh.light, sh.color_type, sh.show_shadows = "STUDIO", "VERTEX", False
sh.background_type = "VIEWPORT"
scene.world = bpy.data.worlds.new("w")
scene.view_settings.view_transform = "Standard"
scene.display.shading.background_color = (0.55, 0.72, 0.92)
# ground: a big dark green plane at the anchor's ground
bpy.ops.mesh.primitive_plane_add(size=40000, location=(0, 0, min(0.0, u - 1.7)))
plane = bpy.context.active_object
mat = bpy.data.materials.new("g"); mat.diffuse_color = (0.18, 0.28, 0.14, 1)
plane.data.materials.append(mat)
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
