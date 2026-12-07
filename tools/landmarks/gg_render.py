"""Renders the exported bridge GLB from a photo's viewpoint, for the side-by-side compare against the photo.

    blender --background --python tools/landmarks/gg_render.py -- <far|near> <out.png> [key=value ...]
Keys: e, n, z (eye position east, north, up from the bridge anchor), heading, pitch, hfov, shift_y, w, h.
The camera defaults come from ~/assets-src/landmarks/manifest.json (lat, lon, heading_deg, hfov_deg) through the
anchor's own plane: 88055 m per degree of longitude and 111000 m per degree of latitude at this latitude.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
LM = next(l for l in json.loads((ROOT / "data/landmarks/landmarks.json").read_text())["landmarks"] if l["id"] == "golden_gate_bridge")
MANIFEST = json.loads((Path.home() / "assets-src/landmarks/manifest.json").read_text())
KX, KY = 88055.0, 111000.0
DEFAULT_EYE = {"far": 4.5, "near": 12.0}


def main(argv):
    view, out = argv[0], argv[1]
    opts = {k: float(v) for k, v in (a.split("=") for a in argv[2:])}
    cam = next(e["camera"] for e in MANIFEST if e["landmark"] == "golden_gate_bridge" and e["role"] == view)
    a = LM["anchor"]
    e = opts.get("e", (cam["lon"] - a["lon"]) * KX)
    n = opts.get("n", (cam["lat"] - a["lat"]) * KY)
    z = opts.get("z", DEFAULT_EYE[view])
    heading, hfov, pitch = opts.get("heading", cam["heading_deg"]), opts.get("hfov", cam["hfov_deg"]), opts.get("pitch", 0.0)
    w, h = int(opts.get("w", 1568)), int(opts.get("h", 1045))

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "game/landmarks/golden_gate_bridge/modeled.glb"))
    scene = bpy.context.scene
    # water, a far shore of low hills so the bridge has something to stand in front of
    bpy.ops.mesh.primitive_plane_add(size=40000, location=(0, 0, 0))
    water = bpy.context.object
    water.data.materials.append(bpy.data.materials.new("water"))
    water.data.materials[0].diffuse_color = (0.13, 0.25, 0.34, 1)
    water.data.materials[0].use_nodes = True
    water.data.materials[0].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.02, 0.07, 0.11, 1)
    water.data.materials[0].node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 6.0
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-120))
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.35, 0.55, 0.85, 1)
    bg.inputs["Strength"].default_value = 1.1
    scene.world = world
    camdata = bpy.data.cameras.new("cam")
    camdata.sensor_width = 36
    camdata.lens = 18 / math.tan(math.radians(hfov) / 2)
    camdata.shift_y = opts.get("shift_y", 0.0)
    camdata.clip_end = 20000
    camobj = bpy.data.objects.new("cam", camdata)
    camobj.location = (e, n, z)
    camobj.rotation_euler = (math.radians(90 + pitch), 0, -math.radians(heading))
    scene.collection.objects.link(camobj)
    scene.camera = camobj
    scene.render.resolution_x, scene.render.resolution_y = w, h
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.filepath = out
    scene.view_settings.view_transform = "Standard"
    bpy.ops.render.render(write_still=True)
    print("CAMERA", e, n, z, heading, hfov)


main(sys.argv[sys.argv.index("--") + 1:])
