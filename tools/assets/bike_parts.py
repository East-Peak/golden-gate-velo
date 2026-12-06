"""Clean generated parts for the road bike: the cockpit (bar, hoods with lever bodies, brake and shift
blades, stem, spacer, top cap, housings), the double chainrings and the front derailleur.

Everything is built in fit coordinates (f forward, u up, s to the rider's right, meters, origin at the
bottom bracket) and handed to `put`, which turns a fit point into a Blender world point. Shapes are
designed from real parts (Shimano 5800/6800 rim-brake STI levers, a compact alloy bar, a 4-bolt stem,
a 53/39 crankset) and compared against photos; the numbers below are those parts' dimensions.
The parts are added after decimation and are never simplified; `res` 0 builds the low LOD's coarse versions.
"""
import math
import bmesh
from mathutils import Vector

# --- the compact bar (bar frame: x forward, y up, z right; origin at the bar's clamp center) ----------
BAR_WIDTH = 0.400         # center to center at the hoods and drops
BAR_RIGHT = [             # right half of the centerline (a Catmull-Rom curve passes through): reach 78, drop 127
    (0.000, 0.000, 0.000), (0.000, 0.000, 0.080), (0.003, -0.0005, 0.125), (0.022, -0.002, 0.168),
    (0.050, -0.006, 0.192), (0.071, -0.016, 0.200), (0.078, -0.046, 0.200), (0.070, -0.085, 0.200),
    (0.044, -0.114, 0.200), (0.004, -0.127, 0.200), (-0.035, -0.1295, 0.200), (-0.062, -0.131, 0.200),
]
R_CLAMP, R_BARE, R_TAPE = 0.0159, 0.0125, 0.0148    # 31.8 clamp, 25 bare alloy, taped bar
TAPE_START = 0.075        # tape runs from here (lateral) out to the end plugs; housings leave the tape here

# --- the hood (lever body under its rubber), bar frame, on the right side ------------------------------
# Sections along x: (x, top y, bottom y, half width). Platform continues the ramp, the horn rises about
# 19 mm above it, the body hangs below the bar where the blade leaves it under the horn.
HOOD = [
    (0.0480, 0.0128, -0.0030, 0.0158), (0.0560, 0.0165, -0.0090, 0.0170), (0.0680, 0.0190, -0.0180, 0.0180),
    (0.0800, 0.0200, -0.0270, 0.0186), (0.0920, 0.0208, -0.0320, 0.0190), (0.1040, 0.0220, -0.0320, 0.0190),
    (0.1140, 0.0240, -0.0290, 0.0187), (0.1220, 0.0275, -0.0250, 0.0182), (0.1290, 0.0320, -0.0210, 0.0176),
    (0.1350, 0.0360, -0.0180, 0.0170), (0.1400, 0.0385, -0.0150, 0.0164), (0.1445, 0.0395, -0.0120, 0.0156),
    (0.1480, 0.0390, -0.0080, 0.0144), (0.1505, 0.0360, -0.0020, 0.0120), (0.1520, 0.0300, 0.0100, 0.0075),
]
HOOD_TILT_DEG = 4.0       # hoods rolled up on the bar a little, as racers set them: the front rises
HOOD_PIVOT = (0.050, 0.0) # ...about the hood's rear on the ramp
HOOD_GRIP_X = 0.112       # the web of the hand: on the platform just behind the horn
# Brake blade path (x, y) from inside the body out to the tip, its width across and depth along x.
BLADE = [(0.141, 0.026), (0.1505, 0.012), (0.153, -0.012), (0.153, -0.040), (0.149, -0.066), (0.140, -0.086)]
BLADE_W, BLADE_D = (0.023, 0.014), (0.0150, 0.0085)
PADDLE = [(0.143, -0.002), (0.145, -0.026), (0.144, -0.050), (0.138, -0.068)]   # shift paddle behind the blade
PADDLE_W, PADDLE_D = (0.013, 0.010), (0.0045, 0.0035)
BLADE_MATERIAL = "rim"    # the game's dark anodized gray: a shade lighter than the black hood, so the blade reads

# --- stem, spacer, top cap -----------------------------------------------------------------------------
STEM_LENGTH = 0.110
STEM_ANGLE_DEG = -10.0    # relative to square with the steerer; on this 73.4 degree head tube it rises 7 degrees
SPACER = 0.005            # one 5 mm spacer: with the -10 stem the hoods sit where the rider already reaches
STEERER_CLAMP_H, STEERER_CLAMP_R = 0.040, 0.0200
BAR_CLAMP_R, BAR_CLAMP_W = 0.0212, 0.044

# --- chainrings and front derailleur -------------------------------------------------------------------
CHAIN_PITCH = 0.0127
RINGS = ((53, 0.0430, 0.0030), (39, 0.0355, 0.0025))   # teeth, lateral position, thickness
SPIDER_BCD_R = 0.055      # 110 mm bolt circle; the source spider arms sit at 0, 90, 180 and 270 degrees


def pitch_radius(teeth):
    return CHAIN_PITCH / (2.0 * math.sin(math.pi / teeth))


class Builder:
    """Adds faces to one bmesh in material slots of one object. `put` maps fit points to world points."""

    def __init__(self, bm, obj, put, slot):
        self.bm, self.obj, self.put, self.slot = bm, obj, put, slot
        self.faces = []

    def face(self, verts, mat):
        f = self.bm.faces.new(verts)
        f.material_index = self.slot(self.obj, mat)
        self.faces.append(f)
        return f

    def rings(self, rings, mats, closed=False):
        """Bridges equal-length vertex rings (lists of fit points) into a tube, capped or closed."""
        vs = [[self.bm.verts.new(self.put(p)) for p in ring] for ring in rings]
        n = len(vs[0])
        pairs = list(zip(vs, vs[1:])) + ([(vs[-1], vs[0])] if closed else [])
        for k, (a, b) in enumerate(pairs):
            mat = mats[k] if isinstance(mats, list) else mats
            for j in range(n):
                self.face((a[j], a[(j + 1) % n], b[(j + 1) % n], b[j]), mat)
        if not closed:
            m0 = mats[0] if isinstance(mats, list) else mats
            m1 = mats[-1] if isinstance(mats, list) else mats
            self.face(list(reversed(vs[0])), m0)
            self.face(vs[-1], m1)
        return vs

    def finish(self):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.faces)


# --- curve and section helpers -------------------------------------------------------------------------

def catmull_rom(points, per=24):
    """Centripetal Catmull-Rom through points (Vectors), densely sampled."""
    pts = [points[0] * 2 - points[1]] + list(points) + [points[-1] * 2 - points[-2]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        t0 = 0.0
        t1 = t0 + max((p1 - p0).length, 1e-6) ** 0.5
        t2 = t1 + max((p2 - p1).length, 1e-6) ** 0.5
        t3 = t2 + max((p3 - p2).length, 1e-6) ** 0.5
        for k in range(per):
            t = t1 + (t2 - t1) * k / per
            a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
            a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
            a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
            b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
            b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
            out.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
    out.append(points[-1].copy())
    return out


def thin(dense, max_turn_deg=8.0, max_step=0.03):
    """Keeps the points of a dense polyline needed to hold its shape: a point wherever the direction has
    turned by max_turn_deg or the run is longer than max_step."""
    out = [dense[0]]
    turn, run = 0.0, 0.0
    for i in range(1, len(dense) - 1):
        a, b = (dense[i] - dense[i - 1]), (dense[i + 1] - dense[i])
        if a.length > 1e-9 and b.length > 1e-9:
            turn += a.angle(b)
        run += a.length
        if turn > math.radians(max_turn_deg) or run > max_step:
            out.append(dense[i])
            turn, run = 0.0, 0.0
    out.append(dense[-1])
    return out


def frames(path, up_hint=None):
    """(tangent, normal, binormal) along a path: parallel transport, or normal kept toward up_hint."""
    out = []
    n_prev = None
    for i, p in enumerate(path):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        if up_hint is not None:
            n = (up_hint - t * up_hint.dot(t)).normalized()
        elif n_prev is None:
            seed = Vector((0, 1, 0)) if abs(t.y) < 0.9 else Vector((1, 0, 0))
            n = (seed - t * seed.dot(t)).normalized()
        else:
            n = (n_prev - t * n_prev.dot(t)).normalized()
        n_prev = n
        out.append((t, n, t.cross(n)))
    return out


def circle(n, r):
    return [(r * math.cos(2 * math.pi * k / n), r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def superellipse(n, w, h, p=4.0, top_p=None):
    """A rounded rectangle: half width w (first coordinate), half height h (second); flatter as p grows."""
    out = []
    for k in range(n):
        a = 2 * math.pi * (k + 0.5) / n
        c, s = math.cos(a), math.sin(a)
        e = 2.0 / (top_p if (top_p and s > 0) else p)
        out.append((w * math.copysign(abs(c) ** e, c), h * math.copysign(abs(s) ** e, s)))
    return out


def sweep_rings(path, sections, up_hint=None):
    """Rings of fit points: sections[i] (list of (a, b)) placed at path[i], a along the binormal, b along the
    normal. With up_hint the normal stays toward it (a flat part keeps its faces upright)."""
    out = []
    for p, (t, n, b), sec in zip(path, frames(path, up_hint), sections):
        out.append([p + b * a_ + n * b_ for a_, b_ in sec])
    return out


def cylinder(builder, mat, center, axis, r, h, n=16, r_top=None):
    axis = axis.normalized()
    path = [center - axis * (h / 2), center + axis * (h / 2)]
    seed = Vector((0, 1, 0)) if abs(axis.y) < 0.9 else Vector((1, 0, 0))
    nrm = (seed - axis * seed.dot(axis)).normalized()
    bnr = axis.cross(nrm)
    rings = []
    for p, rr in zip(path, (r, r if r_top is None else r_top)):
        rings.append([p + bnr * a + nrm * b for a, b in circle(n, rr)])
    builder.rings(rings, mat)


# --- the bar -------------------------------------------------------------------------------------------

def bar_centerline_right(res):
    """The tops are straight to where the tape starts (rings where the clamp bulge tapers), then the bend."""
    pts = catmull_rom([Vector(p) for p in BAR_RIGHT], 30)
    bend = [p for p in pts if p.z > TAPE_START + 0.006 or p.x > 0.01]
    tops = [Vector((0.0, 0.0, z)) for z in ((0.0, 0.022, 0.040, 0.052, 0.065, TAPE_START) if res > 0.5 else (0.0, 0.040, TAPE_START))]
    return tops + thin(bend, 9.0 if res > 0.5 else 22.0, 0.025 if res > 0.5 else 0.08)


def bar_radius(p, taped):
    if not taped:
        z = abs(p.z)
        if z <= 0.040:
            return R_CLAMP
        if z <= 0.065:
            return R_CLAMP + (R_BARE - R_CLAMP) * (z - 0.040) / 0.025
        return R_BARE
    return R_TAPE


def build_bar(builder, bar_c, res):
    """The bar as one tube end to end: bare alloy across the clamp, taped from TAPE_START out (the ring there
    is doubled so the tape's cut edge is a crisp step), with end plugs."""
    right = bar_centerline_right(res)
    k = min(range(len(right)), key=lambda i: abs(right[i].z - TAPE_START) if right[i].x < 0.01 else 9)
    path = [Vector((p.x, p.y, -p.z)) for p in reversed(right[1:])] + right
    mid = len(right) - 1                     # index of the bar center in path
    sides = 12 if res > 0.5 else 6
    rings = []
    for i, (p, (t, n, b)) in enumerate(zip(path, frames(path))):
        off = abs(i - mid)
        radii = [bar_radius(p, False), R_TAPE] if off == k else [bar_radius(p, off > k)]
        if off == k and i < mid:
            radii.reverse()                  # walking inward on the left: tape first, then alloy
        for rr in radii:
            rings.append([bar_c + p + b * x + n * y for x, y in circle(sides, rr)])
    # segments between rings: taped wherever either end lies outside the tape start
    mats = []
    owner = [abs(i - mid) for i in range(len(path)) for _ in range(2 if abs(i - mid) == k else 1)]
    for j in range(len(rings) - 1):
        mats.append("grip" if max(owner[j], owner[j + 1]) > k or owner[j] == owner[j + 1] else "black_alloy")
    builder.rings(rings, mats)
    for sgn in (1, -1):                      # end plugs
        end = Vector((BAR_RIGHT[-1][0], BAR_RIGHT[-1][1], sgn * BAR_RIGHT[-1][2]))
        d = (end - Vector((BAR_RIGHT[-2][0], BAR_RIGHT[-2][1], sgn * BAR_RIGHT[-2][2]))).normalized()
        cylinder(builder, "black_alloy", bar_c + end + d * 0.0015, d, R_TAPE + 0.0006, 0.004, sides, R_TAPE - 0.001)


# --- hoods and blades ----------------------------------------------------------------------------------

def hood_tilt(x, y, z):
    """A point of the hood or its blades, rolled up by HOOD_TILT_DEG about HOOD_PIVOT (bar frame)."""
    a = math.radians(HOOD_TILT_DEG)
    dx, dy = x - HOOD_PIVOT[0], y - HOOD_PIVOT[1]
    return Vector((HOOD_PIVOT[0] + dx * math.cos(a) - dy * math.sin(a), HOOD_PIVOT[1] + dx * math.sin(a) + dy * math.cos(a), z))


def hood_rings(sgn, res):
    n = 16 if res > 0.5 else 8
    rings = []
    secs = HOOD if res > 0.5 else HOOD[::3] + [HOOD[-1]]
    for x, top, bot, w in secs:
        yc, h = (top + bot) * 0.5, (top - bot) * 0.5
        ring = []
        for a, b in superellipse(n, w, h, 3.2, 2.4):
            ring.append(hood_tilt(x, yc + b, sgn * (BAR_WIDTH / 2 + a)))
        rings.append(ring)
    return rings


def build_hoods(builder, bar_c, res):
    for sgn in (1, -1):
        rings = hood_rings(sgn, res)
        builder.rings([[bar_c + q for q in ring] for ring in rings], "grip")
        blade(builder, bar_c, sgn, BLADE, BLADE_W, BLADE_D, 0.0, res)
        if res > 0.5:
            blade(builder, bar_c, sgn, PADDLE, PADDLE_W, PADDLE_D, -0.005, res)


def blade(builder, bar_c, sgn, path2d, widths, depths, inward, res):
    """A lever blade: a rounded section swept down its side-view path, broad at the root, narrower at the
    tip, its broad face toward the front."""
    dense = catmull_rom([Vector((x, y, 0.0)) for x, y in path2d], 10)
    path = thin(dense, 10.0 if res > 0.5 else 30.0, 0.02 if res > 0.5 else 0.06)
    total = sum((b - a).length for a, b in zip(path, path[1:]))
    z = sgn * (BAR_WIDTH / 2 + inward)
    secs, run = [], 0.0
    for i, p in enumerate(path):
        if i:
            run += (p - path[i - 1]).length
        t = run / total
        w = widths[0] + (widths[1] - widths[0]) * t
        d = depths[0] + (depths[1] - depths[0]) * t
        secs.append(superellipse(10 if res > 0.5 else 4, d / 2, w / 2, 3.0))
    pts = [bar_c + hood_tilt(p.x, p.y, z) for p in path]
    # binormal along x-ish (depth), normal across the bike (width): normal kept toward +z
    rings = sweep_rings(pts, secs, up_hint=Vector((0, 0, 1)))
    builder.rings(rings, BLADE_MATERIAL)


# --- stem, spacer, top cap -----------------------------------------------------------------------------

def stem_geometry(axis_point, axis_up):
    """Spacer base, steerer clamp center, stem direction and bar center (fit coordinates)."""
    up = axis_up.normalized()
    square = Vector((up.y, -up.x, 0.0))            # square to the steerer, pointing forward
    a = math.radians(STEM_ANGLE_DEG)
    fwd = square * math.cos(a) + up * math.sin(a)
    clamp_c = axis_point + up * (SPACER + STEERER_CLAMP_H / 2)
    return dict(up=up, fwd=fwd, clamp_c=clamp_c, bar_c=clamp_c + fwd * STEM_LENGTH, base=axis_point)


def build_stem(builder, g, res):
    up, fwd, cc, bc = g["up"], g["fwd"], g["clamp_c"], g["bar_c"]
    side = Vector((0, 0, 1))
    n = 20 if res > 0.5 else 8
    cylinder(builder, "black_alloy", g["base"] + up * (SPACER / 2), up, 0.0185, SPACER, n)        # spacer
    cylinder(builder, "black_alloy", cc, up, STEERER_CLAMP_R, STEERER_CLAMP_H, n)                  # steerer clamp
    cylinder(builder, "black_alloy", cc + up * (STEERER_CLAMP_H / 2 + 0.0025), up, 0.0172, 0.005, n, 0.0150)  # top cap
    # the extension: an ovalized section, taller than wide, from the steerer clamp to the bar clamp
    k = 6 if res > 0.5 else 2
    path = [cc + fwd * (STEERER_CLAMP_R * 0.6 + (STEM_LENGTH - STEERER_CLAMP_R * 0.6 - BAR_CLAMP_R * 0.6) * i / k) for i in range(k + 1)]
    secs = []
    for i in range(k + 1):
        t = i / k
        secs.append(superellipse(16 if res > 0.5 else 6, 0.0135 - 0.0015 * t, 0.0165 - 0.0030 * t, 2.6))
    rings = sweep_rings(path, secs, up_hint=Vector((-fwd.y, fwd.x, 0.0)))
    builder.rings(rings, "black_alloy")
    # the bar clamp body and its 4-bolt faceplate
    cylinder(builder, "black_alloy", bc, side, BAR_CLAMP_R, BAR_CLAMP_W - 0.006, n)
    if res > 0.5:
        nrm = Vector((-fwd.y, fwd.x, 0.0))
        plate = []
        arc = [math.radians(a) for a in range(-62, 63, 8)]
        outer = [(math.cos(a) * (BAR_CLAMP_R + 0.0032), math.sin(a) * (BAR_CLAMP_R + 0.0032)) for a in arc]
        inner = [(math.cos(a) * (BAR_CLAMP_R - 0.0004), math.sin(a) * (BAR_CLAMP_R - 0.0004)) for a in reversed(arc)]
        prof = outer + inner
        for zz in (-BAR_CLAMP_W / 2, BAR_CLAMP_W / 2):
            plate.append([bc + side * zz + fwd * x + nrm * y for x, y in prof])
        builder.rings(plate, "black_alloy")
        for ys in (-1, 1):
            for zs in (-1, 1):
                a = math.radians(38) * ys
                p = bc + fwd * (math.cos(a) * (BAR_CLAMP_R + 0.0032)) + nrm * (math.sin(a) * (BAR_CLAMP_R + 0.0032)) + side * (zs * 0.0145)
                cylinder(builder, "metal", p + fwd * 0.0012, fwd, 0.0028, 0.003, 8)
        # steerer pinch bolts at the back of the clamp
        for hz in (-0.010, 0.010):
            p = cc - fwd * (STEERER_CLAMP_R + 0.003) + up * hz
            cylinder(builder, "black_alloy", p, side, 0.0055, 0.020, 10)
            cylinder(builder, "metal", p + side * 0.0115, side, 0.0040, 0.003, 8)


# --- housings ------------------------------------------------------------------------------------------

def housing(builder, points, r=0.0025):
    """A cable housing through fit points (Catmull-Rom), round, capped."""
    dense = catmull_rom([Vector(p) for p in points], 16)
    path = thin(dense, 12.0, 0.03)
    secs = [circle(6, r)] * len(path)
    builder.rings(sweep_rings(path, secs), "black_alloy")


# --- chainrings ----------------------------------------------------------------------------------------

def chainring(builder, center, teeth, s, thick, r_inner, tab_r, tab_angles, lateral):
    """A toothed ring in the plane at lateral s: three points per tooth (root, two tip corners), a band in to
    r_inner, and four tabs that reach the spider's bolt circle."""
    rp = pitch_radius(teeth)
    r_tip, r_root = rp + 0.0030, rp - 0.0032
    d = 2 * math.pi / teeth
    outer, inner = [], []
    for k in range(teeth):
        a = k * d
        for frac, r in ((0.0, r_root), (0.36, r_tip), (0.64, r_tip)):
            outer.append((a + frac * d, r))
    for a, _ in outer:
        inner.append((a, r_inner))

    def pt(a, r, ds):
        return center + Vector((r * math.cos(a), r * math.sin(a), 0.0)) + lateral * (s + ds)

    faces = []
    for ds in (-thick / 2, thick / 2):
        faces.append(([pt(a, r, ds) for a, r in outer], [pt(a, r, ds) for a, r in inner]))
    (o0, i0), (o1, i1) = faces
    # top and bottom bands, outer and inner walls: bridge four loops as a closed square tube
    builder.rings([o0, o1, i1, i0], "black_alloy", closed=True)
    for a in tab_angles:   # tabs from the band in to the bolt circle
        w = 0.0075
        for_ring = []
        c_in, c_out = tab_r, r_inner + 0.004
        for ds in (-thick / 2, thick / 2):
            corners = []
            for r in (c_in, c_out):
                for sgn in (-1, 1):
                    ang = a + sgn * w / r
                    corners.append(pt(ang, r, ds))
            for_ring.append([corners[0], corners[1], corners[3], corners[2]])
        builder.rings(for_ring, "black_alloy")
        cylinder(builder, "metal", pt(a, SPIDER_BCD_R, thick / 2 + 0.0008), lateral, 0.0042, 0.0016, 8)


# --- the whole cockpit ---------------------------------------------------------------------------------

def build_cockpit(builder, stem, anchors, res):
    """Stem, bar, hoods and blades, and (full model) the four housings. anchors (fit coordinates): the front
    caliper's housing stop, the rear brake cable's stop on the top tube with the cable's direction there, and
    the shift housings' ports on the down tube (by side, +1 right)."""
    bc = stem["bar_c"]
    build_stem(builder, stem, res)
    build_bar(builder, bc, res)
    build_hoods(builder, bc, res)
    if res > 0.5:
        build_housings(builder, bc, anchors)
    builder.finish()


def build_housings(builder, bc, anchors):
    """Housings leave the bar where the tape starts (they run under it from the levers) and loop forward and
    down in front of the head tube: the left brake to the front caliper; the right brake across to the top
    tube's cable stop; the two shift housings cross each other into ports on the far side of the down tube."""
    def leave(sgn, dy):
        return [bc + Vector((0.0, dy, sgn * (TAPE_START + 0.025))), bc + Vector((0.004, dy - 0.004, sgn * (TAPE_START - 0.002))),
                bc + Vector((0.058, dy - 0.014, sgn * 0.070))]

    cs = anchors["caliper_stop"]
    housing(builder, leave(-1, -0.004) + [bc + Vector((0.098, -0.080, -0.046)), cs + Vector((0.022, 0.080, -0.010)),
                                         cs + Vector((0.0, 0.012, 0.0)), cs])
    ts, td = anchors["cable_stop"], anchors["cable_dir"]
    housing(builder, leave(1, -0.004) + [bc + Vector((0.092, -0.078, 0.032)), bc + Vector((0.050, -0.098, -0.022)),
                                        Vector((0.425, 0.522, -0.036)), Vector((0.385, 0.525, -0.034)), ts - td * 0.02, ts + td * 0.004])
    for sgn in (1, -1):
        port = anchors["ports"][-sgn]
        out = Vector((0.0, 0.0, -sgn))
        housing(builder, leave(sgn, -0.010) + [bc + Vector((0.084, -0.090, sgn * 0.040)), bc + Vector((0.060, -0.118, -sgn * 0.012)),
                                              Vector((0.440, 0.470, -sgn * 0.040)), port + Vector((0.004, 0.030, 0.0)) + out * 0.014,
                                              port + Vector((0.0, 0.009, 0.0)) + out * 0.004, port - out * 0.004])


def grip_points(bc):
    """Hood: the top of the platform just behind the horn. Drop: the bar's centerline in the hook, where the
    palm sits with the fingers on the blade. Tops: the bar's centerline, hands either side of the stem."""
    xs = [h[0] for h in HOOD]
    k = max(i for i, x in enumerate(xs) if x <= HOOD_GRIP_X)
    t = (HOOD_GRIP_X - xs[k]) / (xs[k + 1] - xs[k])
    top = HOOD[k][1] + (HOOD[k + 1][1] - HOOD[k][1]) * t
    curve = catmull_rom([Vector(p) for p in BAR_RIGHT], 60)
    hook = min((p for p in curve if p.x > 0.02 and p.y < -0.06), key=lambda p: abs(p.y + 0.110))
    out = {}
    for sgn, side in ((1, "right"), (-1, "left")):
        out[side] = {
            "hood": bc + hood_tilt(HOOD_GRIP_X, top, sgn * BAR_WIDTH / 2),
            "drop": bc + Vector((hook.x, hook.y, sgn * hook.z)),
            "tops": bc + Vector((0.0, 0.0, sgn * 0.105)),
        }
    return out


def bar_numbers():
    """Reach, drop and end angle of the bar as built, for the log."""
    curve = catmull_rom([Vector(p) for p in BAR_RIGHT], 60)
    end = (curve[-1] - curve[-8]).normalized()
    below_tops = min((p for p in curve if p.y < -0.1), key=lambda p: abs(p.x))
    return {"width_cc": BAR_WIDTH, "reach": round(max(p.x for p in curve), 4), "drop": round(-below_tops.y, 4),
            "end_down_deg": round(math.degrees(math.asin(-end.y)), 1)}


# --- drivetrain ----------------------------------------------------------------------------------------

def build_chainrings(builder, center):
    """53/39 on the source spider: tabs at the four arms, bolts on the 110 mm circle."""
    lateral = Vector((0, 0, 1))
    arms = [k * math.pi / 2 for k in range(4)]
    for teeth, s, thick in RINGS:
        band = 0.016 if teeth > 45 else 0.010
        chainring(builder, center, teeth, s, thick, pitch_radius(teeth) - band, SPIDER_BCD_R - 0.007, arms, lateral)
    builder.finish()


def build_front_derailleur(builder, bb):
    """A braze-on style cage over the big ring: a tall outer plate and a lower inner plate following the ring,
    joined at both ends, hung from the source clamp on the seat tube by a parallelogram body."""
    r_tip = pitch_radius(RINGS[0][0]) + 0.0030
    a0, a1 = math.radians(84), math.radians(122)

    def plate(s, r_lo, r_hi, thick, n=10):
        rings = []
        for ds in (-thick / 2, thick / 2):
            outline = []
            for k in range(n + 1):
                a = a0 + (a1 - a0) * k / n
                outline.append(bb + Vector((r_lo * math.cos(a), r_lo * math.sin(a), s + ds)))
            for k in range(n, -1, -1):
                a = a0 + (a1 - a0) * k / n
                rr = r_hi - 0.006 * abs(k / n - 0.55)         # the outer plate's top edge is gently arched
                outline.append(bb + Vector((rr * math.cos(a), rr * math.sin(a), s + ds)))
            rings.append(outline)
        builder.rings(rings, "rim")

    s_out, s_in = RINGS[0][1] + 0.0075, RINGS[1][1] - 0.0055
    plate(s_out, r_tip + 0.0025, r_tip + 0.0185, 0.0016)
    plate(s_in, r_tip - 0.0040, r_tip + 0.0120, 0.0014)
    for a in (a0 + 0.02, a1 - 0.02):              # the bridges at the front and the tail
        p = bb + Vector(((r_tip + 0.012) * math.cos(a), (r_tip + 0.012) * math.sin(a), (s_out + s_in) / 2))
        cylinder(builder, "rim", p, Vector((0, 0, 1)), 0.0024, s_out - s_in, 8)
    # body: the parallelogram block between the cage's top and the source clamp on the seat tube, and its
    # actuating arm reaching back for the cable
    mid = math.radians(103)
    out_dir, tan = Vector((math.cos(mid), math.sin(mid), 0.0)), Vector((-math.sin(mid), math.cos(mid), 0.0))
    base = bb + out_dir * (r_tip + 0.017)
    secs = [superellipse(10, 0.013, 0.008, 3.5)] * 2
    builder.rings(sweep_rings([base + Vector((0, 0, 0.014)), base + Vector((0, 0, s_out + 0.001))], secs,
                              up_hint=out_dir), "black_alloy")
    arm = [base + out_dir * 0.004 + Vector((0, 0, s_out - 0.004)), base + out_dir * 0.010 + tan * 0.022 + Vector((0, 0, s_out - 0.002))]
    builder.rings(sweep_rings(arm, [superellipse(8, 0.003, 0.0045, 3.0)] * 2, up_hint=Vector((0, 0, 1))), "black_alloy")
    builder.finish()
