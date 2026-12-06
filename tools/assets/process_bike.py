"""Turns the downloaded "Road Bike" (vinish.dev, CC BY 4.0) into game/bike/assets/road_bike.glb.

Source: https://vinish-models.pages.dev/bicycles/road-bike.glb (page: https://vinish.dev/free-3d-models/bicycles)
Run:    blender --background --python tools/assets/process_bike.py -- SOURCE.glb
Needs:  Blender 5.x, stdlib and bpy only. Run from the repo root.

What it does, in order:
  1. Bakes every source mesh into one frame (meters), turns it to face the game's forward and
     measures the source geometry (bottom bracket, axles, head tube, saddle, bars).
  2. Lowers the saddle to the fit, levels the source stem by turning it about the steerer clamp and
     carrying the bar, hoods and tape along rigidly, and replaces the bent-wire brake levers with flat
     blades. No part is scaled or bent: the true hood and drop grips are measured and written to
     road_bike.json, and the fit is adjusted to the model.
  3. Replaces what decimation would ruin (chain, cassette) with clean geometry, decimates the rest.
  4. Splits the result into the nodes the game animates, with origins on their rotation axes.
  5. Writes the glb, a low LOD glb, and the measured joints as road_bike.json.
Node names avoid the suffix "_wheel": Godot's importer turns any node whose name contains "_wheel" into a
VehicleWheel3D, so the wheels are wheel_front and wheel_rear.
Blender axes while working: X right, Y forward, Z up (the glTF exporter turns this into Godot's
forward -Z, up +Y).
"""
import bmesh
import bpy
import json
import math
import sys
from mathutils import Matrix, Vector

OUT_DIR = "game/bike/assets"
FIT_PATH = "data/rider/fit.json"
LOD1_TRIS = 1500

# Source material name -> game material name and base color.
MATERIALS = {
    "frame_paint": (0.17, 0.19, 0.23),
    "metal": (0.66, 0.68, 0.70),
    "black_alloy": (0.08, 0.08, 0.09),
    "rubber": (0.03, 0.03, 0.035),
    "grip": (0.05, 0.05, 0.055),
    "saddle": (0.07, 0.07, 0.08),
    "rim": (0.12, 0.12, 0.14),
    "chain": (0.30, 0.30, 0.32),
}
SOURCE_MATERIAL = {
    "Paint_Red": "frame_paint", "Alu": "metal", "Steel": "metal", "Alu_Black": "black_alloy",
    "Steel_Dark": "black_alloy", "Plastic_Black": "black_alloy", "Pad": "black_alloy",
    "Cable": "black_alloy", "Carbon": "black_alloy", "Spoke_Black": "metal", "Cog": "chain",
    "Chain": "chain", "Chain_Dark": "chain", "Tape": "grip", "Saddle": "saddle", "Tyre": "rubber",
    "Tread_Slick": "rubber", "Alu_Rim": "rim", "Pedal": "black_alloy", "Bottle": "rubber",
    "Decals": "frame_paint",
}


def clamp01(x):
    return max(0.0, min(1.0, x))


# --- scene helpers ----------------------------------------------------------------------------

def load(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=source)
    turn = Matrix.Rotation(math.pi, 4, "Z")  # source faces +Z in glTF (-Y here); the game faces -Z
    meshes, origins = {}, {}
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            continue
        origins[o.name] = (turn @ o.matrix_world).translation.copy()
        o.data.transform(turn @ o.matrix_world)
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
        meshes[o.name] = o
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    return meshes, origins


def to_bmesh(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    return bm


def from_bmesh(bm, obj):
    bm.to_mesh(obj.data)
    obj.data.update()
    bm.free()


def islands(bm, obj):
    """Connected face groups: [{faces, verts, mats, lo, hi}] with bounds in world coordinates."""
    bm.faces.ensure_lookup_table()
    bm.verts.ensure_lookup_table()
    seen, claimed = set(), set()
    out = []
    for face in bm.faces:
        if face.index in seen:
            continue
        stack, faces = [face], []
        seen.add(face.index)
        while stack:
            cur = stack.pop()
            faces.append(cur)
            for edge in cur.edges:
                for nxt in edge.link_faces:
                    if nxt.index not in seen:
                        seen.add(nxt.index)
                        stack.append(nxt)
        verts = {v for f in faces for v in f.verts}
        pts = [v.co for v in verts]
        verts = {v for v in verts if v.index not in claimed}  # a vertex touching two islands moves once
        claimed.update(v.index for v in verts)
        out.append({
            "faces": faces, "verts": verts,
            "mats": {obj.data.materials[f.material_index].name for f in faces},
            "lo": Vector(min(p[i] for p in pts) for i in range(3)),
            "hi": Vector(max(p[i] for p in pts) for i in range(3)),
        })
    return out


def delete_islands(bm, isls):
    bmesh.ops.delete(bm, geom=[f for i in isls for f in i["faces"]], context="FACES")
    stray = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=stray, context="VERTS")


def tri_count(obj):
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


# --- measuring --------------------------------------------------------------------------------

class Frame:
    """Fit-style coordinates around the bottom bracket: f forward, u up, s to the rider's right."""

    def __init__(self, bb):
        self.bb = bb

    def to_fit(self, p):
        return Vector((p.y - self.bb.y, p.z - self.bb.z, p.x))

    def from_fit(self, f, u, s=0.0):
        return Vector((s, f + self.bb.y, u + self.bb.z))


def fit_line(points):
    """Centroid and unit direction (roughly +Z) of a long thin point cloud, by power iteration."""
    c = sum(points, Vector()) / len(points)
    d = Vector((0, 0, 1))
    for _ in range(40):
        acc = Vector()
        for p in points:
            q = p - c
            acc += q * q.dot(d)
        d = acc.normalized()
    return c, (d if d.z > 0 else -d)




# --- materials, generated parts, decimation -----------------------------------------------------

def game_material(name):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        r, g, b = MATERIALS[name]
        bsdf.inputs["Base Color"].default_value = (r, g, b, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.8
        mat.diffuse_color = (r, g, b, 1.0)
    return mat


def slot(obj, name):
    names = [m.name for m in obj.data.materials]
    if name not in names:
        obj.data.materials.append(game_material(name))
        names.append(name)
    return names.index(name)


def apply_game_materials(bm, obj):
    """Renames every face's material to the game's few materials and rebuilds the slot list."""
    wanted = {}
    for f in bm.faces:
        src = obj.data.materials[f.material_index].name
        wanted[f] = SOURCE_MATERIAL.get(src, src)
    order = sorted(set(wanted.values()))
    obj.data.materials.clear()
    for name in order:
        obj.data.materials.append(game_material(name))
    for f, name in wanted.items():
        f.material_index = order.index(name)


def add_cylinder(bm, obj, mat, center, axis, radius, depth, segments=24):
    q = axis.normalized().to_track_quat("Z", "Y")
    m = Matrix.Translation(center) @ q.to_matrix().to_4x4()
    res = bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius,
                                depth=depth, matrix=m)
    idx = slot(obj, mat)
    for f in {f for v in res["verts"] for f in v.link_faces}:
        f.material_index = idx


def add_blade(bm, obj, mat, fr, path, s_center, width, thick):
    """A flat lever blade swept along `path` (fit coordinates f, u), `width` across the bike and
    `thick` along the path normal, tapering to 80 percent at the tip. Returns nothing; fills bm."""
    rings = []
    n = len(path)
    for k, (f, u) in enumerate(path):
        a, b = path[max(k - 1, 0)], path[min(k + 1, n - 1)]
        tf, tu = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tf, tu)
        nf, nu = tu / ln, -tf / ln  # normal toward the front of the bike
        t = 1.0 - 0.2 * k / (n - 1)
        ring = []
        for sw, sn_ in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            ring.append(bm.verts.new(fr.from_fit(f + nf * sn_ * thick * 0.5 * t, u + nu * sn_ * thick * 0.5 * t,
                                          s_center + sw * width * 0.5 * t)))
        rings.append(ring)
    idx = slot(obj, mat)
    quads = []
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(4):
            quads.append((r0[k], r0[(k + 1) % 4], r1[(k + 1) % 4], r1[k]))
    quads.append(tuple(reversed(rings[0])))
    quads.append(tuple(rings[-1]))
    for q in quads:
        bm.faces.new(q).material_index = idx


def add_chain(bm, obj, ring_c, ring_r, cog_c, cog_r, x, width=0.005, thick=0.003, arc_n=14):
    """A closed flat band around the chainring and a mid cog, in the plane at lateral offset x."""
    d2 = Vector((cog_c.y - ring_c.y, cog_c.z - ring_c.z))
    theta = math.atan2(d2.y, d2.x)
    beta = math.acos((ring_r - cog_r) / d2.length)
    a_up, a_low = theta + beta, theta - beta

    def pt(center, r, a):
        n = Vector((math.cos(a), math.sin(a)))
        return Vector((center.y, center.z)) + n * r, n

    path = [pt(ring_c, ring_r, a_up)]
    for k in range(arc_n + 1):
        path.append(pt(cog_c, cog_r, a_up + (a_low - a_up) * k / arc_n))
    path.append(pt(ring_c, ring_r, a_low))
    for k in range(1, arc_n):
        path.append(pt(ring_c, ring_r, a_low + ((a_up - 2 * math.pi) - a_low) * k / arc_n))
    rings = []
    for p, n in path:
        ring = []
        for sx, sr in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            q = p + n * (sr * thick * 0.5)
            ring.append(bm.verts.new(Vector((x + sx * width * 0.5, q.x, q.y))))
        rings.append(ring)
    idx = slot(obj, "chain")
    for i, ring in enumerate(rings):
        nxt = rings[(i + 1) % len(rings)]
        for j in range(4):
            f = bm.faces.new((ring[j], ring[(j + 1) % 4], nxt[(j + 1) % 4], nxt[j]))
            f.material_index = idx


def add_tire(bm, obj, axle, major, minor, major_n=48, minor_n=8):
    """A clean torus around the lateral axis through axle (the source tires decimate into polygons)."""
    ring = []
    for i in range(major_n):
        t = 2 * math.pi * i / major_n
        row = []
        for j in range(minor_n):
            ph = 2 * math.pi * j / minor_n
            r = major + minor * math.cos(ph)
            row.append(bm.verts.new(Vector((minor * math.sin(ph), axle.y + r * math.cos(t), axle.z + r * math.sin(t)))))
        ring.append(row)
    idx = slot(obj, "rubber")
    faces = []
    for i in range(major_n):
        a, b = ring[i], ring[(i + 1) % major_n]
        for j in range(minor_n):
            f = bm.faces.new((a[j], b[j], b[(j + 1) % minor_n], a[(j + 1) % minor_n]))
            f.material_index = idx
            faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def add_rim(bm, obj, axle, r_out, r_in, w_out, w_in, n=48):
    """A deep-section rim as a revolved trapezoid around the lateral axis through axle."""
    profile = ((r_out, -w_out), (r_out, w_out), (r_in, w_in), (r_in, -w_in))
    rings = []
    for i in range(n):
        t = 2 * math.pi * i / n
        rings.append([bm.verts.new(Vector((x, axle.y + r * math.cos(t), axle.z + r * math.sin(t)))) for r, x in profile])
    idx = slot(obj, "rim")
    faces = []
    for i in range(n):
        a, b = rings[i], rings[(i + 1) % n]
        for j in range(4):
            f = bm.faces.new((a[j], b[j], b[(j + 1) % 4], a[(j + 1) % 4]))
            f.material_index = idx
            faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def add_cassette(bm, obj, axle, x_first, pitch, cogs):
    for i, r in enumerate(cogs):
        add_cylinder(bm, obj, "chain", Vector((x_first + i * pitch, axle.y, axle.z)),
                     Vector((1, 0, 0)), r, 0.003, 24)


def mark_sharp(bm, degrees=35.0):
    limit = math.radians(degrees)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > limit:
            e.smooth = False


PROTECTED = ("Cable", "Spoke_Black", "Pad", "Steel", "chain", "rubber", "metal")
NODE_PROTECTED = {"frame": PROTECTED + ("Plastic_Black",), "steer": PROTECTED + ("Plastic_Black",),
                  "crank": PROTECTED + ("Steel_Dark",)}  # chainring teeth turn to shards when decimated


SMALL_LIMIT = {"pedal_l": 0.0, "pedal_r": 0.0, "frame": 0.03, "steer": 0.04}
LOD_SMALL = {"frame": 0.07, "steer": 0.07}  # the low LOD drops parts smaller than this
SMALL_ISLAND = 0.05  # meters: islands smaller than this (levers, nipples, bolts) are never decimated


BLADE_PATH = [(0.600, 0.654), (0.608, 0.632), (0.614, 0.604), (0.617, 0.576), (0.615, 0.554), (0.608, 0.536)]  # fit f, u
BLADE_WIDTH, BLADE_THICK = 0.018, 0.008
LEVER_ISLAND = lambda isl: "Alu_Black" in isl["mats"] and min(abs(isl["lo"].x), abs(isl["hi"].x)) > 0.15  # brake levers


def decimate(obj, keep, protected=PROTECTED, keep_island=None, small_limit=SMALL_ISLAND, floor=0.15, drop_small=False):
    """Collapse-decimates each (material, big island) group on its own so groups never melt into
    each other and small parts stay intact. keep is the target triangle count for the whole object,
    spent on the unprotected big groups."""
    me = obj.data
    names = [m.name for m in me.materials]
    probe = to_bmesh(obj)
    small = set()
    for isl in islands(probe, obj):
        if max((isl["hi"] - isl["lo"])[k] for k in range(3)) < small_limit or (keep_island and keep_island(isl)):
            small.update(f.index for f in isl["faces"])
    key = {f.index: (f.material_index, f.index in small or names[f.material_index] in protected) for f in probe.faces}
    probe.free()
    count = {}
    for (mat, fixed), n in ((k, sum(1 for v in key.values() if v == k)) for k in set(key.values())):
        count[(mat, fixed)] = n * 2  # roughly triangles; only the ratio matters
    fixed_n = sum(n for (m, fx), n in count.items() if fx)
    free_n = sum(n for (m, fx), n in count.items() if not fx)
    ratio = min(1.0, max(keep * 2 - fixed_n, free_n * floor) / max(free_n, 1))
    out = bmesh.new()
    for group in count:
        if drop_small and group[1]:
            continue
        bm = to_bmesh(obj)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if key[f.index] != group], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        tmp = bpy.data.objects.new("tmp", me.copy())
        bpy.context.scene.collection.objects.link(tmp)
        tmp.data.clear_geometry()
        bm.to_mesh(tmp.data)
        bm.free()
        if not group[1] and ratio < 1.0:
            mod = tmp.modifiers.new("d", "DECIMATE")
            mod.ratio = ratio
        bpy.context.view_layer.update()
        done = bpy.data.meshes.new_from_object(tmp.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        out.from_mesh(done)
        bpy.data.objects.remove(tmp)
        bpy.data.meshes.remove(done)
    from_bmesh(out, obj)


# --- measuring the source ------------------------------------------------------------------------

def fit_verts(fr, isl):
    return [fr.to_fit(v.co) for v in isl["verts"]]


def of_side(isls, side, mat, min_x=0.08):
    out = []
    for i in isls:
        if mat in i["mats"] and (i["lo"].x > min_x if side > 0 else i["hi"].x < -min_x):
            out.append(i)
    return out


def measure_grips(fr, isls, side):
    """The true grip points on the source parts, in fit coordinates (f forward, u up, s right):
    hood = top of the hood body 45 mm behind its front, where the palm rests; drop = center of the
    lower bar, 30 mm behind the front of the bend, where the hand wraps the bar below the lever."""
    hood = [p for i in of_side(isls, side, "Plastic_Black", 0.15) for p in fit_verts(fr, i)]
    gf = max(p.x for p in hood) - 0.045
    near = [p for p in hood if abs(p.x - gf) < 0.008]
    hood_grip = Vector((gf, max(p.y for p in near), sum(p.z for p in near) / len(near)))
    tape = [p for i in of_side(isls, side, "Tape", 0.08) for p in fit_verts(fr, i)]
    df = max(p.x for p in tape) - 0.03
    low = [p for p in tape if p.y < 0.545 and abs(p.x - df) < 0.006]
    drop_grip = Vector((df, (min(p.y for p in low) + max(p.y for p in low)) * 0.5, sum(p.z for p in low) / len(low)))
    return hood_grip, drop_grip


def measure_cockpit(fr, isls):
    """Steerer clamp center and bar center (the middle of the bar tops), fit coordinates (f, u)."""
    bars = [i for i in isls if i["mats"] == {"Alu_Black"} and 0.62 < fr.to_fit(i["lo"]).y and fr.to_fit(i["hi"]).y < 0.665
            and i["hi"].x - i["lo"].x > 0.08 and max(abs(i["lo"].x), abs(i["hi"].x)) < 0.1]
    pts = [p for i in bars for p in fit_verts(fr, i)]
    bar_c = Vector((sum(p.x for p in pts) / len(pts), (min(p.y for p in pts) + max(p.y for p in pts)) * 0.5, 0.0))
    clamp = [i for i in isls if i["mats"] == {"Alu_Black"} and max(abs(i["lo"].x), abs(i["hi"].x)) < 0.02
             and 0.34 < fr.to_fit(i["lo"]).x < 0.36 and fr.to_fit(i["hi"]).y - fr.to_fit(i["lo"]).y > 0.04]
    lo, hi = fr.to_fit(clamp[0]["lo"]), fr.to_fit(clamp[0]["hi"])
    return Vector(((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, 0.0)), bar_c


# --- the build -----------------------------------------------------------------------------------

def build(meshes, origins, fit, lod=False):
    bb = origins["Crank"]
    fr = Frame(bb)
    log = {}

    # ---- frame ------------------------------------------------------------------------------
    road = meshes["Road_Bike"]
    bm = to_bmesh(road)
    isls = islands(bm, road)
    gone = [i for i in isls if i["mats"] & {"Bottle", "Decals", "Chain", "Chain_Dark"}
            or (i["mats"] == {"Alu_Black"} and 0.06 < fr.to_fit(i["lo"]).x and fr.to_fit(i["hi"]).x < 0.30
                and 0.15 < fr.to_fit(i["lo"]).y and fr.to_fit(i["hi"]).y < 0.40 and max(abs(i["lo"].x), abs(i["hi"].x)) < 0.045)]  # bottle cage
    delete_islands(bm, gone)
    bm.verts.ensure_lookup_table()
    isls = islands(bm, road)

    saddle_isl = [i for i in isls if i["mats"] & {"Saddle", "Carbon"}
                  or (fr.to_fit(i["lo"]).y > 0.60 and "Cable" not in i["mats"])]
    post = [p for i in isls if "Carbon" in i["mats"] for p in [v.co.copy() for v in i["verts"]]]
    _, post_dir_w = fit_line(post)
    post_dir = Vector((0, post_dir_w.y, post_dir_w.z)).normalized()
    saddle_pts = [fr.to_fit(v.co) for i in saddle_isl if "Saddle" in i["mats"] for v in i["verts"]]
    top_u = max(p.y for p in saddle_pts if abs(p.x - fit["saddle"]["saddle_top_xy"][0]) < 0.012 and abs(p.z) < 0.03)
    drop_u = top_u - fit["saddle"]["saddle_top_xy"][1]
    slide = -post_dir * (drop_u / post_dir.z)
    for i in saddle_isl:
        for v in i["verts"]:
            v.co += slide
    log["saddle_lowered_m"] = drop_u

    # ---- head tube axis ---------------------------------------------------------------------
    head = [i for i in isls if i["mats"] == {"Paint_Red"} and 0.40 < fr.to_fit(i["lo"]).y < 0.43
            and fr.to_fit(i["hi"]).y > 0.55 and 0.33 < fr.to_fit(i["lo"]).x and fr.to_fit(i["hi"]).x < 0.47]
    assert len(head) == 1, "head tube island not found"
    head_c, head_d = fit_line([v.co.copy() for v in head[0]["verts"]])
    head_d = Vector((0, head_d.y, head_d.z)).normalized()
    if head_d.y > 0:
        head_d = -head_d  # up the tube leans back
    head_lo_u, head_hi_u = fr.to_fit(head[0]["lo"]).y, fr.to_fit(head[0]["hi"]).y

    def axis_at_u(u):
        t = (u + bb.z - head_c.z) / head_d.z
        return Vector((0, head_c.y + head_d.y * t, u + bb.z))

    # ---- steer: fork + cockpit --------------------------------------------------------------
    # The source stem rises about 22 degrees. Make it level (a racer's stem) by turning only the stem
    # about the steerer clamp and carrying the bar, hoods and levers along without turning them, so
    # no part changes shape or size and the bar keeps its roll.
    fork = meshes["Fork"]
    fbm = to_bmesh(fork)
    fisl = islands(fbm, fork)
    pivot, bar_c = measure_cockpit(fr, fisl)
    rise = math.atan2(bar_c.y - pivot.y, bar_c.x - pivot.x)
    cs, sn = math.cos(-rise), math.sin(-rise)

    def level_stem(p):
        d = p - pivot
        return Vector((pivot.x + d.x * cs - d.y * sn, pivot.y + d.x * sn + d.y * cs, p.z))

    carry = level_stem(bar_c) - bar_c
    log.update(stem_rise_deg=round(math.degrees(rise), 1), bar_moved_fu=[round(carry.x, 4), round(carry.y, 4)])

    def cockpit_group(i):
        lo, hi = fr.to_fit(i["lo"]), fr.to_fit(i["hi"])
        side = max(abs(i["lo"].x), abs(i["hi"].x))
        if hi.y < 0.455 or (side < 0.05 and hi.y < 0.50):
            return "fixed"  # fork blades, crown, headset, calipers
        if "Cable" in i["mats"]:
            return "cable"
        if side > 0.05:
            return "bar"  # bar, tape, hoods, levers, plugs, clamp
        if i["mats"] == {"Alu_Black"} and side < 0.021 and lo.x >= 0.37 and hi.x <= 0.465:
            return "stem"
        return "fixed" if (lo.x + hi.x) * 0.5 < 0.40 else "bar"

    def move_cockpit(group, p):
        if group == "stem":
            return level_stem(p)
        if group == "bar":
            return p + Vector((carry.x, carry.y, 0.0))
        if group == "cable":  # follows the bar at the top, stays on the fork at the caliper
            return p + Vector((carry.x, carry.y, 0.0)) * clamp01((p.y - 0.45) / 0.13)
        return p

    # The source levers are bent wires. Drop them and hang a real flat blade from each hood.
    levers = [i for i in fisl if fr.to_fit(i["lo"]).x > 0.583 and abs(fr.to_fit(i["lo"]).z) > 0.15 and (
        (i["mats"] == {"Plastic_Black"} and fr.to_fit(i["hi"]).y < 0.613)
        or (i["mats"] == {"Alu_Black"} and fr.to_fit(i["hi"]).y < 0.652))]
    blade_s = {sd: sum(fr.to_fit(i["lo"]).z + fr.to_fit(i["hi"]).z for i in levers if (fr.to_fit(i["lo"]).z > 0) == (sd > 0))
               / (2 * len([i for i in levers if (fr.to_fit(i["lo"]).z > 0) == (sd > 0)])) for sd in (1, -1)}
    delete_islands(fbm, levers)
    fbm.verts.ensure_lookup_table()
    fisl = islands(fbm, fork)

    for i in fisl:
        group = cockpit_group(i)
        if group != "fixed":
            for v in i["verts"]:
                v.co = fr.from_fit(*move_cockpit(group, fr.to_fit(v.co)))
    for sd, sc in blade_s.items():
        path = [(f + carry.x, u + carry.y) for f, u in BLADE_PATH]
        add_blade(fbm, fork, "metal", fr, path, sc, BLADE_WIDTH, BLADE_THICK)

    # ---- frame cables that run to the bars --------------------------------------------------
    for i in isls:
        if "Cable" in i["mats"]:
            for v in i["verts"]:
                p = fr.to_fit(v.co)
                if p.x > 0.38 and p.y > 0.45:
                    v.co = fr.from_fit(*move_cockpit("cable", p))

    saddle_pts = [fr.to_fit(v.co) for i in saddle_isl if "Saddle" in i["mats"] for v in i["verts"]]

    # ---- tires ------------------------------------------------------------------------------
    front = meshes["Front_Wheel"]
    fwbm = to_bmesh(front)
    for obj_, bm_, axle in ((front, fwbm, origins["Front_Wheel"]), (meshes["Rear_Wheel"], None, origins["Rear_Wheel"])):
        if bm_ is None:
            bm_ = to_bmesh(obj_)
            st_rear_bm = bm_
        isl_ = islands(bm_, obj_)
        tyre = [i for i in isl_ if i["mats"] & {"Tyre", "Tread_Slick"}]
        rim = [i for i in isl_ if i["mats"] & {"Alu_Rim", "Alu_Black"} and (i["hi"].y - i["lo"].y) > 0.5]
        lo = Vector(min(i["lo"][k] for i in tyre) for k in range(3))
        hi = Vector(max(i["hi"][k] for i in tyre) for k in range(3))
        minor, outer = (hi.x - lo.x) * 0.5, (hi.z - lo.z) * 0.5
        rim_out = max(i["hi"].y for i in rim) - axle.y
        # the low LOD is a hollow wheel: tire and rim only, no hub, spokes or cassette
        delete_islands(bm_, isl_ if lod else tyre + rim)
        segs = 24 if lod else 48
        add_tire(bm_, obj_, axle, outer - minor, minor, segs, 6 if lod else 8)
        add_rim(bm_, obj_, axle, rim_out, rim_out - 0.040, 0.0125, 0.007, segs)
        log.setdefault("tire_outer_radius", round(outer, 4))
        log.setdefault("tire_width", round(minor * 2, 4))
    rbm = st_rear_bm

    # ---- chain, cassette --------------------------------------------------------------------
    rear = meshes["Rear_Wheel"]
    risl = islands(rbm, rear)
    cog = [i for i in risl if "Cog" in i["mats"]]
    cog_lo = min((i["lo"].x for i in cog), default=0.019)
    cog_hi = max((i["hi"].x for i in cog), default=0.059)
    delete_islands(rbm, cog)
    dr = fit["drivetrain"]
    axle_r = origins["Rear_Wheel"]
    cogs = [dr["cog30_radius"] - (dr["cog30_radius"] - dr["cog11_radius"]) * k / 7 for k in range(8)]
    pitch = (cog_hi - cog_lo - 0.003) / 7
    if not lod:
        add_cassette(rbm, rear, axle_r, cog_lo + 0.0015, pitch, cogs)
    chain_x = (cog_lo + cog_hi) * 0.5
    ring_c = Vector((0, bb.y, bb.z))
    if not lod:
        add_chain(bm, road, ring_c, dr["chainring_pitch_radius"] + 0.002, axle_r, 0.036, chain_x)
    log["cog_x"] = (cog_lo, cog_hi)

    return dict(fr=fr, bb=bb, road=(road, bm, isls), fork=(fork, fbm), rear=(rear, rbm), front=(front, fwbm),
                head_d=head_d, axis_at_u=axis_at_u, head_hi_u=head_hi_u, head_lo_u=head_lo_u,
                saddle_pts=saddle_pts, log=log)




# --- assembling the nodes ------------------------------------------------------------------------

TRIS = {  # per-node triangle targets: (full model, low LOD)
    "frame": (5800, 380), "steer": (7500, 330), "wheel_front": (2600, 260), "wheel_rear": (3200, 260),
    "crank": (2200, 120), "pedal_l": (300, 14), "pedal_r": (300, 14),
}


def to_godot(v):
    """Blender (x right, y forward, z up) -> glTF/Godot (x right, y up, z back)."""
    return [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]


def place(obj, world):
    obj.data.transform(world.inverted())
    obj.matrix_world = world


def adopt(child, parent):
    world = child.matrix_world.copy()
    child.parent = parent
    child.matrix_parent_inverse = Matrix.Identity(4)
    child.matrix_basis = parent.matrix_world.inverted() @ world


def run(source, fit_all, lod):
    fit = fit_all["bike"]
    meshes, origins = load(source)
    st = build(meshes, origins, fit, lod)
    fr, bb = st["fr"], st["bb"]
    objs = {
        "frame": st["road"][0], "steer": st["fork"][0], "wheel_rear": st["rear"][0],
        "wheel_front": st["front"][0], "crank": meshes["Crank"],
        "pedal_l": meshes["Pedal_L"], "pedal_r": meshes["Pedal_R"],
    }
    for key in ("road", "fork", "rear", "front"):
        from_bmesh(st[key][1], st[key][0])

    # crank at angle 0: the right pedal straight down, the left straight up
    turn = Matrix.Translation(bb) @ Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Translation(-bb)
    for name in ("crank", "pedal_l", "pedal_r"):
        objs[name].data.transform(turn)
    spindle = {}
    for name, src in (("pedal_l", "Pedal_L"), ("pedal_r", "Pedal_R")):
        xs = [v.co.x for v in objs[name].data.vertices]
        c = turn @ origins[src]
        spindle[name] = Vector(((min(xs) + max(xs)) * 0.5, c.y, c.z))

    # measurements, in the final world, before anything is simplified
    steer_bm = to_bmesh(objs["steer"])
    fisl = islands(steer_bm, objs["steer"])
    grips = {s: measure_grips(fr, fisl, s) for s in (1, -1)}
    steer_bm.free()
    saddle = st["saddle_pts"]
    saddle_f = (min(p.x for p in saddle) + max(p.x for p in saddle)) * 0.5
    saddle_top = Vector((saddle_f, max(p.y for p in saddle if abs(p.x - saddle_f) < 0.012 and abs(p.z) < 0.03), 0.0))

    if lod:  # chainrings become two plain discs, the arms two boxes
        crank_bm = to_bmesh(objs["crank"])
        delete_islands(crank_bm, islands(crank_bm, objs["crank"]))
        arm = spindle["pedal_r"].z - bb.z
        for side, z in ((1, 0.5 * arm), (-1, -0.5 * arm)):
            m = Matrix.Translation(Vector((side * abs(origins["Pedal_R"].x - bb.x), bb.y, bb.z + z))) @ Matrix.Diagonal((0.012, 0.022, abs(arm) + 0.02, 1.0))
            res = bmesh.ops.create_cube(crank_bm, size=1.0, matrix=m)
            for f in {f for v in res["verts"] for f in v.link_faces}:
                f.material_index = slot(objs["crank"], "black_alloy")
        for radius in (0.109, 0.075):
            add_cylinder(crank_bm, objs["crank"], "black_alloy", Vector((0.039, bb.y, bb.z)), Vector((1, 0, 0)), radius, 0.004, 24)
        from_bmesh(crank_bm, objs["crank"])

    for name, obj in objs.items():
        decimate(obj, TRIS[name][1 if lod else 0], () if lod else NODE_PROTECTED.get(name, PROTECTED),
                 LEVER_ISLAND if name == "steer" else None, LOD_SMALL[name] if lod and name in LOD_SMALL else (0.0 if lod else SMALL_LIMIT.get(name, SMALL_ISLAND)),
                 0.22 if lod and name in LOD_SMALL else (0.01 if lod else 0.15), lod and name in LOD_SMALL)
        bm = to_bmesh(obj)
        apply_game_materials(bm, obj)
        mark_sharp(bm, 50.0)
        from_bmesh(bm, obj)
        obj.name = name
        obj.data.name = name

    head_bottom = st["axis_at_u"](st["head_lo_u"])
    head_top = st["axis_at_u"](st["head_hi_u"])
    tilt = math.atan2(-st["head_d"].y, st["head_d"].z)
    world = {
        "frame": Matrix.Identity(4),
        "steer": Matrix.Translation(head_bottom) @ Matrix.Rotation(tilt, 4, "X"),
        "wheel_front": Matrix.Translation(origins["Front_Wheel"]),
        "wheel_rear": Matrix.Translation(origins["Rear_Wheel"]),
        "crank": Matrix.Translation(bb),
        "pedal_l": Matrix.Translation(spindle["pedal_l"]),
        "pedal_r": Matrix.Translation(spindle["pedal_r"]),
    }
    for name, obj in objs.items():
        if obj.name not in bpy.context.scene.collection.objects:
            bpy.context.scene.collection.objects.link(obj)
        place(obj, world[name])
    bpy.context.view_layer.update()
    for name, parent in (("wheel_front", "steer"), ("pedal_l", "crank"), ("pedal_r", "crank")):
        adopt(objs[name], objs[parent])
        bpy.context.view_layer.update()

    tris = {name: tri_count(o) for name, o in objs.items()}
    suffix = "_lod1" if lod else ""
    path = f"{OUT_DIR}/road_bike{suffix}.glb"
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs.values():
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_normals=True, export_materials="EXPORT",
                              export_image_format="NONE", export_cameras=False, export_lights=False)
    print("LOG", st["log"])
    print("WROTE", path, tris, sum(tris.values()))
    if lod:
        return

    # the joints, in the glb's own coordinates (Godot axes, meters, origin on the ground between the wheels)
    def rel(v):
        return [round(x, 4) for x in fr.to_fit(v)]

    joints = {
        "units": "meters; glb coordinates as Godot imports them: forward -Z, up +Y, rider's right +X",
        "source": "https://vinish-models.pages.dev/bicycles/road-bike.glb",
        "bottom_bracket": to_godot(bb),
        "rear_axle": to_godot(origins["Rear_Wheel"]),
        "front_axle": to_godot(origins["Front_Wheel"]),
        "steering_axis": [to_godot(head_bottom), to_godot(head_top)],
        "crank_length": round(abs(spindle["pedal_r"].z - bb.z), 4),
        "pedal_spindle_crank_angle_0": {"right": to_godot(spindle["pedal_r"]), "left": to_godot(spindle["pedal_l"])},
        "saddle_top_center": to_godot(fr.from_fit(*saddle_top)),
        "hood_grip": {"right": to_godot(fr.from_fit(*grips[1][0])), "left": to_godot(fr.from_fit(*grips[-1][0]))},
        "drop_grip": {"right": to_godot(fr.from_fit(*grips[1][1])), "left": to_godot(fr.from_fit(*grips[-1][1]))},
        "wheel_outer_radius": round(origins["Rear_Wheel"].z, 4),
        "bb_height": round(bb.z, 4),
        "wheelbase": round(origins["Front_Wheel"].y - origins["Rear_Wheel"].y, 4),
        "node_triangles": tris,
        "fit_frame_bb_relative": {
            "note": "same points in data/rider/fit.json axes: [forward, up, right], origin at the bottom bracket",
            "saddle_top_center": rel(fr.from_fit(*saddle_top)),
            "hood_grip_right": [round(x, 4) for x in grips[1][0]],
            "drop_grip_right": [round(x, 4) for x in grips[1][1]],
            "rear_axle": rel(origins["Rear_Wheel"]), "front_axle": rel(origins["Front_Wheel"]),
        },
        "adjustments": st["log"],
    }
    with open(f"{OUT_DIR}/road_bike.json", "w") as fh:
        json.dump(joints, fh, indent=1)
        fh.write("\n")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    fit_all = json.load(open(FIT_PATH))
    run(argv[0], fit_all, False)
    run(argv[0], fit_all, True)


if __name__ == "__main__":
    main()
