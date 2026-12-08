"""Golden Gate Bridge, generated way: cleanup of the image-to-3d mesh.

    blender --background --python tools/landmarks/generated/golden_gate_bridge.py -- <sanitized.obj> [out.glb]

Scale: uniform, so the mesh's height (foot of the pier to tower top) is the towers' published 227 m above water. Heading: the footprint's
long axis (principal axis of the vertices) is turned onto the line from the south tower to the north tower in landmarks.json. The
south end is the one with the arch and the anchorage block (the Fort Point end); which file axis that is differs per mesh, so it is
the third argument, read off a side projection of the mesh (SOUTH_END below is the default for gg_b_s0).
Position: the mesh's highest point (its one tower) is put on the south tower point. The generator draws one tower, a short
span, the arch and anchorage, so the result is a bridge about 500 m long, not the real 2,737 m; it is not stretched. Nothing is named
`roadway`: the generated mesh has no riding surface.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cleanup as c  # noqa: E402

UP = "+y"           # which axis the generator's mesh calls up
SOUTH_END = "+z"    # the file axis end that holds the arch and anchorage (gg_a_s0: -x, gg_b_s0: +z)
HEIGHT_M = 227.0
BUDGET = 60_000
STEEL, CONCRETE = (0.753, 0.212, 0.172), (0.69, 0.67, 0.62)  # International Orange; gray concrete (the modeled way's values)
CONCRETE_BELOW_M = 6.0  # the pier and fender


def main():
    src, out, south_end = c.parse_args(SOUTH_END)
    lm = c.landmark("golden_gate_bridge")
    south, north = c.offset(lm, lm["points"]["south_tower"]), c.offset(lm, lm["points"]["north_tower"])
    obj = c.load_obj(src)
    facts = c.normalize(obj, UP, HEIGHT_M, BUDGET)
    axis = c.principal_axis_xy(obj)
    end = c.UP_TO_Z[UP] @ c.Vector({"x": (1, 0, 0), "y": (0, 1, 0), "z": (0, 0, 1)}[south_end[1]]) * (1 if south_end[0] == "+" else -1)
    if axis.dot(end) < 0:
        axis = -axis
    turn = c.bearing_of(south - north) - c.bearing_of(axis)
    c.yaw(obj, turn)
    tower = max(c.verts(obj), key=lambda p: p.z)
    c.place(obj, south - tower)
    info = c.finish(obj, out or str(c.HERE.parents[2] / "game/landmarks/golden_gate_bridge/generated.glb"), BUDGET,
                    c.band_color([CONCRETE_BELOW_M], [CONCRETE, STEEL]), "bridge")
    c.report("GENERATED_REPORT", info, **facts, yaw_deg=round(math.degrees(turn), 1))


main()
