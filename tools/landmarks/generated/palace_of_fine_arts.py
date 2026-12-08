"""Palace of Fine Arts, generated way: cleanup of the image-to-3D mesh.

    blender --background --python tools/landmarks/generated/palace_of_fine_arts.py -- <sanitized.obj> [out.glb]

Scale: uniform, so the mesh's height (base to dome crown) is the rotunda's 48.7 m above its anchor (lidar, see modeled way). Position:
the footprint's bounding-box center sits on the anchor (rotunda floor center), base on z = 0. Heading: the generator gives none and the
rotunda is nearly round, so YAW_DEG (about the vertical, counterclockwise from east, applied after the up axis is fixed) is a hand
setting. Colors by height: cream dome above the crown cornice, rose between the column feet and the entablature, buff stone elsewhere.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cleanup as c  # noqa: E402

UP = "+y"
YAW_DEG = 0.0
HEIGHT_M = 48.7
BUDGET = 40_000
STONE, ROSE, DOME = (0.90, 0.77, 0.65), (0.72, 0.42, 0.36), (0.95, 0.92, 0.84)
COLUMN_FOOT_M, CORNICE_M = 6.8, 37.6  # from the modeled way's derived numbers


def main():
    src, out = c.parse_args()[:2]
    obj = c.load_obj(src)
    facts = c.normalize(obj, UP, HEIGHT_M, BUDGET)
    c.yaw(obj, math.radians(YAW_DEG))
    info = c.finish(obj, out or str(c.HERE.parents[2] / "game/landmarks/palace_of_fine_arts/generated.glb"), BUDGET,
                    c.band_color([COLUMN_FOOT_M, 24.0, CORNICE_M], [STONE, ROSE, STONE, DOME]), "palace")
    c.report("GENERATED_REPORT", info, **facts, yaw_deg=YAW_DEG)


main()
