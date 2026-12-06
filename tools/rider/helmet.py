# A modern road helmet: a smooth rounded shell over the skull, low at the brow, down over the
# temples and the back of the head, drawn out to a short blunt tail, with long vent slots running
# front to back. Built on its own grid (crown pole, meridians down to the rim) so the rim and the
# vents are clean lines of the grid, and given its thickness as a second, inner grid.
import math

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from kit import SLOTS

# Rim heights as a share of the head's height (chin 0, crown 1): front, sides, back.
BROW, TEMPLE, NAPE = 0.62, 0.6, 0.5
WIDTH = 0.9  # the shell's half width as a share of the head's (its box takes in the ears)
FULLNESS = 0.8  # under 1 rounds the shell's shoulders out and flattens its crown
CROWN_RISE = 0.019  # the shell's top over the crown
CLEARANCE = 0.006  # least room between the skin and the shell's inside
SHELL = 0.014
TAIL = 0.18  # the back drawn out by this share of its own depth behind the head's middle...
TAIL_DROP = 0.018  # ... and lowered by this much (m) at its end
AROUND, DOWN = 120, 28
SMOOTH_STEPS = 24
# Vent slots, each side of the center line: (angle off it in radians, from, to as shares of the
# way from the crown down to the rim), mirrored front and back. The slots narrow toward the crown.
VENTS = ((0.0, 0.3, 0.82), (0.4, 0.26, 0.8), (0.9, 0.36, 0.74))
VENT_HALF = 0.085  # radians


def make_helmet(body, head, materials):
    lo, hi = head
    height = hi.z - lo.z
    zc = lo.z + height * NAPE
    c = Vector(((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, zc))
    radii = Vector(((hi.x - lo.x) * 0.5 * WIDTH, (hi.y - lo.y) * 0.5, hi.z + CROWN_RISE - zc))
    skin = BVHTree.FromPolygons([v.co for v in body.data.vertices], [p.vertices for p in body.data.polygons])

    def rim(theta: float) -> float:  # theta 0 at the front, pi at the back
        k = math.cos(theta)
        return lo.z + height * (TEMPLE + (BROW - TEMPLE) * max(k, 0.0) + (TEMPLE - NAPE) * min(k, 0.0))

    dirs, radius = [], []
    for j in range(AROUND):
        theta = 2.0 * math.pi * j / AROUND
        phi_max = math.acos(min(1.0, (rim(theta) - zc) / radii.z))
        col_d, col_r = [], []
        for k in range(1, DOWN + 1):
            phi = phi_max * k / DOWN
            out, up = _round(math.sin(phi)), _round(math.cos(phi))
            e = Vector((radii.x * out * math.sin(theta), -radii.y * out * math.cos(theta), radii.z * up))
            d = e.normalized()
            col_d.append(d)
            col_r.append(max(e.length, _skin_radius(skin, c, d) + CLEARANCE + SHELL))
        dirs.append(col_d)
        radius.append(col_r)
    need = [[r for r in col] for col in radius]
    for _ in range(SMOOTH_STEPS):  # the push off the skin, eased so the shell stays smooth
        radius = [[max(need[j][k], _neighbor_mean(radius, j, k)) for k in range(DOWN)] for j in range(AROUND)]

    bm = bmesh.new()
    top = Vector((0, 0, sum(radius[j][0] * dirs[j][0].z for j in range(AROUND)) / AROUND))  # level with its ring
    shells = []
    for inset in (0.0, SHELL):
        pole = bm.verts.new(_tail(c + top - Vector((0, 0, inset)), c, radii))
        grid = [[bm.verts.new(_tail(c + dirs[j][k] * (radius[j][k] - inset), c, radii)) for k in range(DOWN)] for j in range(AROUND)]
        shells.append((pole, grid))
    (pole, outer), (inner_pole, inner) = shells
    for j in range(AROUND):
        n = (j + 1) % AROUND
        theta = 2.0 * math.pi * (j + 0.5) / AROUND
        _face(bm, (pole, outer[j][0], outer[n][0]), 0)
        _face(bm, (inner_pole, inner[n][0], inner[j][0]), 0)
        for k in range(DOWN - 1):
            _face(bm, (outer[j][k], outer[j][k + 1], outer[n][k + 1], outer[n][k]), 1 if _in_vent(theta, (k + 0.5) / DOWN) else 0)
            _face(bm, (inner[j][k], inner[n][k], inner[n][k + 1], inner[j][k + 1]), 0)
        _face(bm, (outer[j][-1], inner[j][-1], inner[n][-1], outer[n][-1]), 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new("helmet")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(materials[SLOTS.index("helmet")])
    me.materials.append(materials[SLOTS.index("vent")])
    o = bpy.data.objects.new("helmet", me)
    bpy.context.scene.collection.objects.link(o)
    return o


def _round(x: float) -> float:
    return math.copysign(abs(x) ** FULLNESS, x)


def _skin_radius(skin, c: Vector, d: Vector) -> float:
    """How far out from c the outermost skin lies along d (0 where there is none)."""
    far = 0.5
    hit = skin.ray_cast(c + d * far, -d, far)
    return far - hit[3] if hit[0] is not None else 0.0


def _neighbor_mean(r, j: int, k: int) -> float:
    ring = [r[(j - 1) % AROUND][k], r[(j + 1) % AROUND][k]]
    ring += [r[j][k - 1]] if k > 0 else []
    ring += [r[j][k + 1]] if k < DOWN - 1 else []
    return sum(ring) / len(ring)


def _tail(p: Vector, c: Vector, radii: Vector) -> Vector:
    back = max(0.0, p.y - c.y) / radii.y
    return Vector((p.x, p.y + (p.y - c.y) * TAIL * back if p.y > c.y else p.y, p.z - TAIL_DROP * back ** 3))


def _in_vent(theta: float, down: float) -> bool:
    off_front = abs(math.remainder(theta, 2.0 * math.pi))
    off_back = abs(math.remainder(theta - math.pi, 2.0 * math.pi))
    return any(start <= down <= end and min(abs(off_front - angle), abs(off_back - angle)) < VENT_HALF for angle, start, end in VENTS)


def _face(bm, verts, material: int) -> None:
    bm.faces.new(verts).material_index = material
