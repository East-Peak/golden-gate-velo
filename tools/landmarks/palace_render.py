"""Preview renders of the Palace model from the far and near photo viewpoints (Workbench; sky and ground are preview only)."""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = Path.home() / "assets-src/landmarks/manifest.json"
ANCHOR = (37.8029232, -122.4484168)
# the near photo's listed 38 deg is for an uncropped frame; measured against the 48.7 m rotunda at 138 m it is 33.4 deg
HFOV_DEG = {"far": 65.5, "near": 33.4}
PITCH_DEG = {"far": 2.5, "near": 9.0}


def local(lat, lon):
    """East, north meters of a lat/lon from the anchor (tangent plane, the ingest's aeqd to well under a meter here)."""
    return ((lon - ANCHOR[1]) * 111320.0 * math.cos(math.radians(ANCHOR[0])), (lat - ANCHOR[0]) * 110574.0)


def views():
    entries = [e for e in json.loads(MANIFEST.read_text()) if e["landmark"] == "palace_of_fine_arts" and e["role"] in ("far", "near")]
    return {e["role"]: (e["camera"], e["original_size"]) for e in entries}


def add_preview_world():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "VERTEX"
    sh.show_backface_culling = True
    sh.show_cavity = False
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = 0.7   # Workbench studio light is dim; this stands in for sun
    scene.world = bpy.data.worlds.new("sky")
    scene.world.color = (0.45, 0.62, 0.9)
    for name, size, z, color in (("ground", 900.0, -0.05, (0.30, 0.42, 0.47, 1)), ):
        bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, z))
        ob = bpy.context.object
        ob.name = "preview_" + name
        mat = bpy.data.materials.new("pg")
        mat.diffuse_color = color
        ob.data.materials.append(mat)
        ob.color = color


def render_views(out_dir: Path):
    out_dir.mkdir(parents=True, exist_ok=True)
    add_preview_world()
    scene = bpy.context.scene
    scene.display.shading.color_type = "VERTEX"
    for role, (cam, size) in views().items():
        e, n = local(cam["lat"], cam["lon"])
        data = bpy.data.cameras.new(role)
        data.sensor_fit = "HORIZONTAL"
        data.angle = math.radians(HFOV_DEG[role])
        data.clip_end = 3000
        ob = bpy.data.objects.new(role, data)
        scene.collection.objects.link(ob)
        ob.location = (e, n, 1.7)
        # camera looks down -Z, up +Y: heading is compass clockwise from north; Blender yaw about Z from -Y... build by aim vector
        h = math.radians(cam["heading_deg"])
        pitch = math.radians(PITCH_DEG[role])
        aim = Vector((math.sin(h) * math.cos(pitch), math.cos(h) * math.cos(pitch), math.sin(pitch)))
        ob.rotation_euler = aim.to_track_quat("-Z", "Y").to_euler()
        scene.camera = ob
        scene.render.resolution_x = 1600
        scene.render.resolution_y = int(1600 * size[1] / size[0])
        scene.render.filepath = str(out_dir / f"{role}.png")
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(ob)
