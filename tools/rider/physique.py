# A road racer's build, shaped onto the base body in its rest pose (Blender axes: z up, -y forward,
# +x the character's left). Two tools, both muscle by muscle rather than one scale per bone:
#   - along a bone: each vertex moves out from or in toward the bone's axis by a profile over the
#     bone's length (base slimming) times lobes (a muscle belly: a bump along the bone, facing one way
#     round it), blended by the vertex's skin weights so joints stay smooth;
#   - a mass: a soft ellipsoid near a joint that pushes the surface out along its normal (glutes).
# One proportion is changed with the skeleton: the base body's upper arms are short and its hands
# big for its height, so the arms are lengthened and the hands made smaller, bones and skin together.
import math

import bpy
from mathutils import Vector

# meters: shoulder joint to elbow and elbow to wrist come to within 1.5 cm of the bike fit's (0.331
# and 0.260 m once the character is scaled to the fit's legs), as long as the arm span (fingertip to
# fingertip, arms out) stays at 1.04 of height
UPPER_ARM_LONGER = 0.072
FOREARM_LONGER = 0.0205
HAND_SCALE = 0.80  # wrist to fingertip about 0.095 of height
HAND_BONES = ("hand", "index", "middle", "ring", "pinky", "thumb")

FRONT, BACK, UP, DOWN = Vector((0, -1, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), Vector((0, 0, -1))
OUT, IN = "out", "in"  # away from / toward the body's midline, per side

# Radial scale along each bone (t: 0 at the bone's head, 1 at its tail), before muscle lobes.
BASE = {
    "thigh": [(0.0, 0.96), (0.25, 1.0), (0.75, 1.02), (1.0, 0.93)],
    "calf": [(0.0, 0.94), (0.45, 0.95), (0.75, 0.86), (1.0, 0.9)],
    "upperarm": [(0.0, 0.84), (0.3, 0.8), (0.7, 0.8), (1.0, 0.84)],
    "lowerarm": [(0.0, 0.86), (0.35, 0.86), (0.8, 0.86), (1.0, 0.92)],
    "clavicle": [(0.0, 0.9), (1.0, 0.84)],
    "neck_01": [(0.0, 0.8), (1.0, 0.88)],
    "spine_03": [(0.0, 1.0), (1.0, 0.97)],
    "spine_02": [(0.0, 0.98), (1.0, 1.0)],
    "spine_01": [(0.0, 0.98), (1.0, 0.98)],
}
# Muscle bellies: (bone, t center, t half-width, gain, facing, sharpness). facing is a direction in
# body axes, OUT or IN (mirrored per side), or None for all round.
LOBES = [
    ("thigh", 0.45, 0.3, 0.22, FRONT, 1.2),  # rectus femoris and the quad's bulk
    ("thigh", 0.5, 0.3, 0.26, OUT, 1.3),  # vastus lateralis sweeping out
    ("thigh", 0.8, 0.1, 0.12, FRONT, 1.0),  # quads full right down to the knee
    ("thigh", 0.8, 0.09, 0.13, IN, 1.4),  # vastus medialis: the teardrop above the knee, inside
    ("thigh", 0.35, 0.25, 0.05, BACK, 1.5),  # hamstrings
    ("calf", 0.28, 0.13, 0.20, BACK, 1.4),  # gastrocnemius belly, high on the lower leg
    ("calf", 0.33, 0.1, 0.07, IN, 1.5),  # its inner head sits a little lower and fuller
    ("upperarm", 0.15, 0.12, 0.05, UP, 1.5),  # a lean deltoid cap
    ("lowerarm", 0.2, 0.15, 0.07, DOWN, 1.3),  # forearm flexors near the elbow, then sinew to the wrist
    ("spine_03", 0.35, 0.2, -0.12, FRONT, 2.0),  # flat chest: no gym pecs
    ("spine_01", 0.5, 0.4, -0.06, FRONT, 1.5),  # flat stomach
    ("spine_01", 0.6, 0.4, -0.03, OUT, 2.0),  # narrow waist
    ("spine_02", 0.3, 0.3, -0.02, OUT, 2.0),
]
SHAPED = tuple(BASE)
EASE_OUT = 0.3  # past a bone's ends its radial scale eases back to none over this share of its length
# Glutes, high and round: (offset from the hip joint as (in, back, down), radii (x, y, z), push in m).
GLUTE = (Vector((0.03, 0.075, 0.02)), Vector((0.085, 0.085, 0.085)), 0.02)


def lengthen_arms(body, arm) -> None:
    """Stretches each upper arm and forearm along itself and shrinks the hand about the wrist; the
    skin follows its bones by its weights, so the stretch is spread along each segment."""
    rest = {b.name: (arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local) for b in arm.data.bones}
    moves = {}  # side -> (upper arm direction * stretch, forearm direction * stretch, wrist)
    for side in ("l", "r"):
        sh, el = rest["upperarm_" + side]
        wr = rest["lowerarm_" + side][1]
        moves[side] = ((el - sh).normalized() * UPPER_ARM_LONGER, (wr - el).normalized() * FOREARM_LONGER, wr)

    def move(name: str, p: Vector, t: float) -> Vector:
        side = name[-1]
        if name[-2:] not in ("_l", "_r") or not name.startswith(("upperarm", "lowerarm") + HAND_BONES):
            return Vector()
        du, df, wrist = moves[side]
        if name.startswith("upperarm"):
            return du * t
        if name.startswith("lowerarm"):
            return du + df * t
        return du + df + (p - wrist) * (HAND_SCALE - 1.0)

    names = {g.index: g.name for g in body.vertex_groups}
    for v in body.data.vertices:
        total = 0.0
        d = Vector()
        for g in v.groups:
            name = names[g.group]
            if name in rest and g.weight > 0.0:
                a, b = rest[name]
                ab = b - a
                t = max(0.0, min(1.0, (v.co - a).dot(ab) / max(ab.length_squared, 1e-9)))
                d += move(name, v.co, t) * g.weight
                total += g.weight
        if total > 0.0:
            v.co += d / total
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    inv = arm.matrix_world.inverted()
    for b in arm.data.edit_bones:
        head, tail = rest[b.name]
        b.head = inv @ (head + move(b.name, head, 0.0))
        b.tail = inv @ (tail + move(b.name, tail, 1.0))
    bpy.ops.object.mode_set(mode="OBJECT")


def shape(body, arm) -> None:
    bones = {b.name: (arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local) for b in arm.data.bones}
    names = {g.index: g.name for g in body.vertex_groups}
    me = body.data
    normals = [v.normal.copy() for v in me.vertices]
    moved = []
    for v in me.vertices:
        total = 0.0
        acc = Vector()
        for g in v.groups:
            name = names[g.group]
            if g.weight <= 0.0:
                continue
            base = _base_name(name)
            if base in SHAPED and name in bones:
                acc += _along_bone(v.co, base, bones[name], _side(name)) * g.weight
            else:
                acc += v.co * g.weight
            total += g.weight
        moved.append(acc / total if total > 0.0 else v.co.copy())
    for v, co in zip(me.vertices, moved):
        v.co = co
    for side, s in (("l", 1.0), ("r", -1.0)):
        hip = bones["thigh_" + side][0]
        offset, radii, push = GLUTE
        center = hip + Vector((-s * offset.x, offset.y, -offset.z))
        for v, n in zip(me.vertices, normals):
            d = v.co - center
            r2 = (d.x / radii.x) ** 2 + (d.y / radii.y) ** 2 + (d.z / radii.z) ** 2
            if r2 < 1.0 and v.co.x * s > 0.0:
                v.co += n * push * (1.0 - r2) ** 2 * max(0.0, n.y)


def _base_name(name: str) -> str:
    return name[:-2] if name.endswith(("_l", "_r")) else name


def _side(name: str) -> float:
    return 1.0 if name.endswith("_l") else -1.0 if name.endswith("_r") else 0.0


def _along_bone(co: Vector, base: str, seg, side: float) -> Vector:
    a, b = seg
    ab = b - a
    t = (co - a).dot(ab) / max(ab.length_squared, 1e-9)
    c = a + ab * max(0.0, min(1.0, t))
    r = co - c
    if r.length < 1e-6:
        return co.copy()
    d = r.normalized()
    # Past either end of the bone the shaping eases out: the lips carry a little neck weight, and
    # moving the upper and lower lip by different amounts crossed them.
    past = max(-t, t - 1.0, 0.0)
    k = 1.0 + (_profile(BASE[base], t) - 1.0) * max(0.0, 1.0 - past / EASE_OUT)
    for bone, tc, width, gain, facing, sharp in LOBES:
        if bone != base:
            continue
        along = math.exp(-((t - tc) / width) ** 2)
        if facing is None:
            lobe = 1.0
        elif facing in (OUT, IN):
            out = d.x * (side if side != 0.0 else math.copysign(1.0, d.x))
            lobe = max(0.0, out if facing == OUT else -out) ** sharp
        else:
            lobe = max(0.0, d.dot(facing)) ** sharp
        k *= 1.0 + gain * along * lobe
    return c + r * k


def _profile(points, t: float) -> float:
    if t <= points[0][0]:
        return points[0][1]
    for (t0, k0), (t1, k1) in zip(points, points[1:]):
        if t <= t1:
            return k0 + (k1 - k0) * (t - t0) / (t1 - t0)
    return points[-1][1]
