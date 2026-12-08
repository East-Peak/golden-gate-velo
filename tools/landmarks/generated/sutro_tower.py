"""Sutro Tower, generated way: cleanup of the image-to-3D mesh.

    blender --background --python tools/landmarks/generated/sutro_tower.py -- <sanitized.obj> [out.glb]

Scale: uniform, so the mesh's height is the published 297.8 m above the anchor. Position: the center of the mesh's lowest slice (the leg
feet) on the anchor. Heading: the generator draws four legs where the real tower has three, so no turn fits all; the foot farthest from
that center is turned onto the bearing of leg_1_foot from the anchor. Colors: red and white bands by height, as the real tower is painted.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cleanup as c  # noqa: E402

UP = "+y"
HEIGHT_M = 297.8
BUDGET = 40_000
RED, WHITE = (0.70, 0.33, 0.24), (0.92, 0.91, 0.88)
BAND_M = 30.0
FOOT_SLICE_M = 15.0


def main():
    src, out = c.parse_args()[:2]
    lm = c.landmark("sutro_tower")
    obj = c.load_obj(src)
    facts = c.normalize(obj, UP, HEIGHT_M, BUDGET)
    feet = [p for p in c.verts(obj) if p.z < FOOT_SLICE_M]
    cx, cy = sum(p.x for p in feet) / len(feet), sum(p.y for p in feet) / len(feet)
    far = max(feet, key=lambda p: (p.x - cx) ** 2 + (p.y - cy) ** 2)
    leg = c.offset(lm, lm["points"]["leg_1_foot"])
    turn = c.bearing_of(leg) - math.atan2(far.y - cy, far.x - cx)
    c.apply(obj, c.Matrix.Translation((-cx, -cy, 0.0)))
    c.yaw(obj, turn)
    edges = [BAND_M * k for k in range(1, int(HEIGHT_M // BAND_M) + 1)]
    info = c.finish(obj, out or str(c.HERE.parents[2] / "game/landmarks/sutro_tower/generated.glb"), BUDGET,
                    c.band_color(edges, [RED if k % 2 == 0 else WHITE for k in range(len(edges) + 1)]), "sutro")
    c.report("GENERATED_REPORT", info, **facts, yaw_deg=round(math.degrees(turn), 1))


main()
