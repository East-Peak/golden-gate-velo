"""Sutro Tower, modeled by script at true size (run: blender --background --python tools/landmarks/sutro_tower.py [-- out.glb]).

Writes game/landmarks/sutro_tower/modeled.glb in the landmark frame: meters, X east, Y north, Z up in Blender (the game's
-Z north, +Y up after export), origin at the anchor on the terrain, so height 0 is the ground under the leg triangle.

DERIVED NUMBERS (all heights above the anchor's ground; "lidar" = USGS 3DEP CA_SanFrancisco_1_B23, public domain, the
returns within 45 m of the anchor, local meters = EPSG:3857 meters times cos(lat); ground = median class-2 return 254.96 m)
+----------------------------------+----------------+---------------------------------------------------------------+
| quantity                         | value          | how derived                                                   |
+----------------------------------+----------------+---------------------------------------------------------------+
| overall height                   | 297.8 m (977ft)| published (sutrotower.com); lidar top 552.98 - 254.96 = 298.0 |
| leg azimuths (W, NE, SE)         | 180, 60, -60   | from the three named feet in landmarks.json (equilateral)     |
| leg center radius at the base    | 25.1 m (z=-2)  | lidar plan slices z 10..50: W 24.1->19.8, NE/SE 25..20; line  |
|                                  |                | fit r = 25 - 0.0895 z; base leg spacing 43.5 m                |
| (the DataSF "feet" triangle is   | 14.6 m radius  | NOT where the legs stand: lidar legs are 25 m out at the base;|
|  the footprint, not the legs)    |                | the feet only give the azimuths)                              |
| waist (legs closest)             | z 168, r 10.0  | lidar plan z 158..175: W 10.2, E legs (7.5, +-11) -> r ~10.5; |
|                                  | spacing 17.3 m | waist = top of the third platform                             |
| flare above the waist            | r 10 -> 16 at  | lidar z 180..230: W r 11.4, 12.9, 14.0, 14.5; masts r 16-17   |
|                                  | z 233          |                                                               |
| platform 1 (top, bottom)         | 57, 53 m       | lidar z histogram peak 56 m, deck band 53..57; photo 52.6     |
| platform 2                       | 116, 112 m     | histogram peak 114-115; ring seen in south elevation          |
| platform 3 (waist platform)      | 170, 166 m     | histogram peak 169; legs closest just below                   |
| white truss platform             | 199, 196 m     | histogram peak 198; small triangular ring, white in photos    |
| crown platform                   | 233, 229 m     | histogram peaks 227-228 and 232; triangular ring + arms       |
| crown arms                       | reach r 27 m   | lidar crown extent x -24..24, y -26..26 (NE arm to r 31)      |
| masts                            | 233 -> 297.8 m | all three tops 297.6-297.9 in lidar; lattice to ~270, thin    |
|                                  | at r 16 m      | tapering section to 284, whip above (photo: red tips)         |
| plan of platform rings           | corner r = leg | lidar plan slices z 54-58, 111-117: triangular ring ~4 m wide,|
|                                  | r + 2.6, 4 m   | hollow in the middle, corners at the legs                     |
|                                  | wide           |                                                               |
| leg section                      | 3.6 -> 2.6 m   | lidar leg blobs 2.6-3.1 m wide (w column), base wider         |
| paint bands                      | ~17 m periods  | photo (Sutro_Tower_HiRes): white / aviation orange alternating|
|                                  | phase per leg  | on legs and masts, orange platforms, white mid truss          |
| cross rods                       | 4 bays x 3     | photo + lidar south elevation: long X rods leg to leg in the  |
|                                  | faces          | bays base-P1, P1-P2, P2-P3, P3-white truss                    |
| equipment building               | not modeled    | not in the landmark's footprints (only the three leg bars)    |
+----------------------------------+----------------+---------------------------------------------------------------+

TRIANGLE BUDGET (40,000 allowed): see the SUTRO_REPORT line this script prints. Spent mostly on the leg lattices (the
near view's main subject), then the crown/white-truss lattices and the platform solids; the masts get a lattice only
where the photo shows one.

FAR READ (5 km, one pixel is about 2 m): lattice members are thin, so every leg and mast also carries a solid core
(0.9-1.2 m legs, 0.5-0.8 m masts) and the whip is thickened to 0.45 m (real: far thinner), the platforms are solid wedges
(as the photos show their skirts), and the rods are 0.5 m. Cost up close: the cores hide the leg lattice's inner
diagonals and make the legs read denser than the real open steel; the mast whips are fatter than life.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import export_glb  # noqa: E402

ROOT = HERE.parents[1]
HEIGHT = 297.8
WHITE = (0.92, 0.91, 0.88)
ORANGE = (0.70, 0.33, 0.24)  # weathered red-orange (photos)
PINKRED = (0.74, 0.45, 0.40)  # the pinker faces of the lower legs
COPPER = (0.68, 0.42, 0.33)  # platform undersides
BROWN = (0.72, 0.47, 0.42)
GREY = (0.78, 0.79, 0.80)
STEEL = (0.45, 0.47, 0.50)

Z_BASE = -2.5
PLATFORMS = [(53.0, 57.0), (112.0, 116.0), (166.0, 170.0)]  # solid ring platforms, bottom and top
WAIST_Z, WAIST_R, BASE_R = 168.0, 10.0, 25.1
CROWN = (229.0, 233.0)
WHITE_TRUSS = (196.0, 199.0)
CROWN_R = 16.0
ARMS = (27.0, 34.0, 31.0)  # crown arm reach by leg (W, NE, SE)
BAY = 6.0  # leg lattice bay height


def leg_angles() -> list[float]:
    """Azimuths (radians, counterclockwise from east) of the three leg feet around the anchor."""
    pts = json.loads((ROOT / "data/landmarks/landmarks.json").read_text())
    sutro = next(l for l in (pts["landmarks"] if "landmarks" in pts else pts) if l["id"] == "sutro_tower")
    a = sutro["anchor"]
    angles = [math.atan2(a["z"] - p["z"], p["x"] - a["x"]) for p in sutro["points"].values()]
    return sorted(angles, key=lambda t: -abs(t))  # west first, then the two eastern legs


def leg_radius(z: float) -> float:
    """Leg center radius: leaning in to the waist, flaring out above it, up to the masts' radius at the crown."""
    if z <= WAIST_Z:
        return BASE_R + (WAIST_R - BASE_R) * (z - Z_BASE) / (WAIST_Z - Z_BASE)
    return WAIST_R + (CROWN_R - WAIST_R) * min(1.0, (z - WAIST_Z) / (CROWN[1] - WAIST_Z))


def leg_section(z: float) -> float:
    """Side of the leg's triangular lattice section."""
    if z <= WAIST_Z:
        return 3.6 + (2.6 - 3.6) * (z - Z_BASE) / (WAIST_Z - Z_BASE)
    return 2.6 + (2.2 - 2.6) * min(1.0, (z - WAIST_Z) / (CROWN[1] - WAIST_Z))


def polar(angle: float, radius: float, z: float) -> Vector:
    return Vector((radius * math.cos(angle), radius * math.sin(angle), z))


class Part:
    """One mesh built from members; each face remembers its sRGB color for the vertex colors."""

    def __init__(self, name: str):
        self.name, self.bm, self.colors = name, bmesh.new(), []

    def face(self, pts: list[Vector], color: tuple) -> None:
        self.bm.faces.new([self.bm.verts.new(p) for p in pts])
        self.colors.append(color)

    def hexa(self, top: list[Vector], bottom: list[Vector], color: tuple) -> None:
        """A solid from two quads (same winding, bottom below top)."""
        self.face(top[::-1], color)
        self.face(bottom, color)
        for i in range(4):
            j = (i + 1) % 4
            self.face([bottom[i], bottom[j], top[j], top[i]], color)

    def member(self, a: Vector, b: Vector, width: float, color: tuple, height: float | None = None,
               sides: int = 4, caps: bool = False) -> None:
        """A straight prism a to b: square (or width x height), or three-sided when sides == 3."""
        d = (b - a).normalized()
        up = Vector((0, 0, 1)) if abs(d.z) < 0.95 else Vector((1, 0, 0))
        u = d.cross(up).normalized()
        v = u.cross(d).normalized()
        w2, h2 = width / 2, (height if height else width) / 2
        offs = ([(w2, h2), (-w2, h2), (-w2, -h2), (w2, -h2)] if sides == 4
                else [(0, h2 * 1.15), (-w2 * 1.1, -h2 * 0.6), (w2 * 1.1, -h2 * 0.6)])
        ra = [a + u * x + v * y for x, y in offs]
        rb = [b + u * x + v * y for x, y in offs]
        n = len(offs)
        for i in range(n):
            j = (i + 1) % n
            self.face([ra[i], ra[j], rb[j], rb[i]], color)
        if caps:
            self.face(ra[::-1], color)
            self.face(rb, color)

    def truss(self, a: Vector, b: Vector, depth: float, width: float, color: tuple, chord: float,
              bay: float, flip: bool = False) -> None:
        """A flat-sided lattice beam a to b: top and bottom chords on two parallel planes, verticals and diagonals."""
        d = (b - a)
        length = d.length
        d.normalize()
        up = Vector((0, 0, 1)) - d * d.z
        up = up.normalized() if up.length > 1e-6 else Vector((1, 0, 0))
        side = d.cross(up).normalized()
        n = max(2, round(length / bay))
        for s in (-width / 2, width / 2):
            lo = [a + side * s - up * depth / 2 + d * (length * i / n) for i in range(n + 1)]
            hi = [p + up * depth for p in lo]
            self.member(lo[0], lo[-1], chord, color)
            self.member(hi[0], hi[-1], chord, color)
            for i in range(n + 1):
                self.member(lo[i], hi[i], chord * 0.6, color)
            for i in range(n):
                p, q = ((lo[i], hi[i + 1]) if (i + flip) % 2 == 0 else (hi[i], lo[i + 1]))
                self.member(p, q, chord * 0.6, color)

    def build(self, material) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.data.materials.append(material)
        export_glb.paint(obj, lambda i: self.colors[i])
        return obj


BAND_BREAKS = [0, 26, 58, 84, 112, 128, 150, 168, 182, 204, 220, 240]  # long below, short above (photo)


def band_color(k: int, z: float) -> tuple:
    """White / aviation orange bands, each leg in its own phase (the photo's legs are staggered)."""
    index = sum(1 for b in BAND_BREAKS if b <= z + (0, 14, 38)[k])
    return WHITE if index % 2 == 0 else (PINKRED if z < 90 else ORANGE)


def build_legs(angles, lattice: Part, cores: Part) -> None:
    stations = [Z_BASE + i * BAY for i in range(int((CROWN[1] - Z_BASE) / BAY) + 1)] + [CROWN[1]]
    stations = sorted(set(round(z, 3) for z in stations + [WAIST_Z]))
    for k, ang in enumerate(angles):
        def center(z):
            return polar(ang, leg_radius(z), z)

        def corner(z, i):
            rho = leg_section(z) / math.sqrt(3)
            c = center(z)
            t = ang + i * 2 * math.pi / 3
            return c + Vector((rho * math.cos(t), rho * math.sin(t), 0))

        for i in range(3):  # chords: straight to the waist, straight above it
            lattice.member(corner(Z_BASE, i), corner(WAIST_Z, i), 0.45, band_color(k, 40))
            lattice.member(corner(WAIST_Z, i), corner(CROWN[1], i), 0.4, band_color(k, 200))
        for z0, z1 in zip(stations, stations[1:]):
            col = WHITE  # the lattice stays light; the cores carry the paint bands
            bay = round((z0 - Z_BASE) / BAY)
            for i in range(3):
                j = (i + 1) % 3
                lattice.member(corner(z1, i), corner(z1, j), 0.22, col)
                a, b = (corner(z0, i), corner(z1, j)) if (bay + i) % 2 == 0 else (corner(z0, j), corner(z1, i))
                lattice.member(a, b, 0.22, col)
        cuts = sorted({Z_BASE, 0.0, 100.0, 230.0, *[z for p in PLATFORMS for z in p], *[b - (0, 14, 38)[k] for b in BAND_BREAKS if 0 < b - (0, 14, 38)[k] < CROWN[1]], CROWN[1]})
        for z0, z1 in zip(cuts, cuts[1:]):
            if z1 - z0 > 0.5:
                w = 2.4 - 0.9 * min(1.0, z0 / WAIST_Z) if z0 < WAIST_Z else 1.5
                cores.member(center(z0), center(z1), w, band_color(k, (z0 + z1) / 2), caps=True)


def ring(angles, zmid: float, extra: float) -> list[Vector]:
    return [polar(a, leg_radius(zmid) + extra, 0) for a in angles]


def solid_ring(part: Part, angles, z0: float, z1: float, extra: float, color: tuple, pan_color: tuple) -> None:
    """A solid triangular ring platform: a deck with a clear lip and a rail line, a skirt wall, and a shallow wide pan
    under it (rim, then a flatter middle ring, then a gentle sag at the center) instead of a cone."""
    outer = [Vector((p.x, p.y, 0)) for p in ring(angles, (z0 + z1) / 2, extra)]
    inner = [p * ((outer[0].length - 8.0) / outer[0].length) for p in outer]  # ring 4 m wide
    lip = [p * 1.035 for p in outer]
    pan_mid = [p * 0.5 + Vector((0, 0, z0 - 0.7)) for p in outer]
    for i in range(3):
        j = (i + 1) % 3
        top = [Vector((p.x, p.y, z1 - 0.5)) for p in (outer[i], outer[j], inner[j], inner[i])]
        bottom = [Vector((outer[i].x, outer[i].y, z0 + 1.0)), Vector((outer[j].x, outer[j].y, z0 + 1.0)),
                  Vector((inner[j].x, inner[j].y, z0 + 1.0)), Vector((inner[i].x, inner[i].y, z0 + 1.0))]
        part.hexa(top, bottom, color)
        # the deck lip: a thin plate overhanging the wall
        part.hexa([Vector((p.x, p.y, z1)) for p in (lip[i], lip[j], inner[j], inner[i])],
                  [Vector((p.x, p.y, z1 - 0.5)) for p in (lip[i], lip[j], inner[j], inner[i])], color)
        o_i, o_j = Vector((outer[i].x, outer[i].y, z0 + 1.0)), Vector((outer[j].x, outer[j].y, z0 + 1.0))
        part.face([o_i, o_j, pan_mid[j], pan_mid[i]], pan_color)
        part.face([pan_mid[i], pan_mid[j], Vector((0, 0, z0 - 1.5))], pan_color)
        a, b = lip[i], lip[j]
        part.member(Vector((a.x, a.y, z1 + 0.8)), Vector((b.x, b.y, z1 + 0.8)), 0.12, STEEL, 0.12)  # rail line
        for t in range(0, 11):
            q = a.lerp(b, t / 10)
            part.member(Vector((q.x, q.y, z1)), Vector((q.x, q.y, z1 + 0.8)), 0.1, STEEL, 0.1)  # posts


def build_platforms(angles, solid: Part) -> None:
    """Three solid triangular ring platforms."""
    for z0, z1 in PLATFORMS:
        solid_ring(solid, angles, z0, z1, 2.6, BROWN, COPPER)


def build_dishes(angles, dishes: Part) -> None:
    """Dishes and panel antennas along the two lower platforms' outer edges (the photos show clusters there)."""
    for z0, z1 in PLATFORMS[:2]:
        outer = ring(angles, (z0 + z1) / 2, 2.6)
        for i in range(3):
            a, b = outer[i], outer[(i + 1) % 3]
            out = Vector((a.x + b.x, a.y + b.y, 0)).normalized()
            for t in (0.2, 0.35, 0.65, 0.8):
                p = a.lerp(b, t) + out * 1.4
                dishes.member(Vector((p.x, p.y, z1 + 1.6)), Vector((p.x, p.y, z1 + 1.6)) + out * 0.5, 2.2, GREY, 2.2, caps=True)


def build_white_truss(angles, white: Part) -> None:
    z0, z1 = WHITE_TRUSS
    corners = ring(angles, (z0 + z1) / 2, 2.0)
    for i in range(3):
        a, b = corners[i], corners[(i + 1) % 3]
        white.truss(Vector((a.x, a.y, (z0 + z1) / 2)), Vector((b.x, b.y, (z0 + z1) / 2)), z1 - z0, 1.4, WHITE, 0.25, 2.2)
    mid = Vector((0, 0, (z0 + z1) / 2))
    for c in corners:  # the Y: a spoke from the middle out to each leg, as the near photo shows
        white.truss(mid, Vector((c.x, c.y, mid.z)), z1 - z0 + 1.5, 1.4, WHITE, 0.25, 2.2)


def build_crown(angles, crown: Part, arms: Part) -> None:
    """The crown: a solid deck ring on the legs (pink-brown like the platforms) and a short solid arm out along each leg,
    tips lifted a little; only the thin rail line and posts are lattice-like trim."""
    zc = (CROWN[0] + CROWN[1]) / 2
    solid_ring(crown, angles, CROWN[0], CROWN[1], 3.0, BROWN, COPPER)
    for k, ang in enumerate(angles):
        root_r, tip_r = leg_radius(zc) + 0.5, ARMS[k]
        side = Vector((-math.sin(ang), math.cos(ang), 0))
        def pt(r, w, z):
            return polar(ang, r, z) + side * w
        top = [pt(root_r, -2.6, CROWN[1] - 0.5), pt(root_r, 2.6, CROWN[1] - 0.5), pt(tip_r, 1.5, CROWN[1] + 2.0), pt(tip_r, -1.5, CROWN[1] + 2.0)]
        bottom = [pt(root_r, -2.6, CROWN[0] + 1.0), pt(root_r, 2.6, CROWN[0] + 1.0), pt(tip_r, 1.5, CROWN[0] + 3.2), pt(tip_r, -1.5, CROWN[0] + 3.2)]
        arms.hexa(top, bottom, BROWN)
        for w in (-1.5, 1.5):  # rail line along each arm edge
            arms.member(pt(root_r, w * 1.7, CROWN[1] + 0.6), pt(tip_r, w, CROWN[1] + 3.0), 0.12, STEEL, 0.12)


def mast_color(k: int, z: float) -> tuple:
    """Masts: white with an orange band, orange from 262 up (photo: red tops), the band at its own height per mast."""
    return ORANGE if z >= 279 or (246 + 6 * k <= z < 254 + 6 * k and k != 1) else WHITE


def build_masts(angles, lattice: Part, cores: Part, whips: Part, wires: Part) -> list[Vector]:
    z0, z_lat, z_taper = CROWN[1], 270.0, 285.0
    tops = []
    for k, ang in enumerate(angles):
        p = polar(ang, CROWN_R, 0)

        def at(z, p=p):
            return Vector((p.x, p.y, z))

        def section(z):
            return 3.0 + (1.6 - 3.0) * (z - z0) / (z_taper - z0)

        def corner(z, i, p=p, ang=ang):
            rho = section(z) / math.sqrt(3)
            t = ang + i * 2 * math.pi / 3
            return Vector((p.x + rho * math.cos(t), p.y + rho * math.sin(t), z))

        stations = [z0 + i * 2.5 for i in range(int((z_taper - z0) / 2.5) + 1)] + [z_taper]
        for i in range(3):
            lattice.member(corner(z0, i), corner(z_taper, i), 0.3, WHITE)
        for n, (a0, a1) in enumerate(zip(stations, stations[1:])):
            col = mast_color(k, a0)
            for i in range(3):
                j = (i + 1) % 3
                lattice.member(corner(a1, i), corner(a1, j), 0.18, col)
                lattice.member(*(corner(a0, i), corner(a1, j)) if (n + i) % 2 == 0 else (corner(a0, j), corner(a1, i)), 0.18, col)
        cores.member(at(z0), at(z_lat), 1.5, mast_color(k, 250), caps=True)
        cores.member(at(z_lat), at(z_taper), 0.9, WHITE, caps=True)
        whips.member(at(z_taper), at(z_taper + 6.0), 0.45, ORANGE, caps=True)
        whips.member(at(z_taper + 6.0), at(HEIGHT), 0.45, ORANGE, caps=True)
        tops.append(at(HEIGHT))
    return tops


def build_wires(angles, tops, wires: Part) -> None:
    """The fan of stay wires from each mast's thin section down to the crown arm tips."""
    tips = [polar(a, ARMS[k], CROWN[0] + 6.5) for k, a in enumerate(angles)]
    for k, top in enumerate(tops):
        for tip in (tips[k], tips[(k + 1) % 3], tips[(k + 2) % 3]):
            wires.member(Vector((top.x, top.y, 286.0)), tip, 0.1, STEEL, sides=3)


def build_bracing(angles, rods: Part) -> None:
    """Long X rods leg to leg on each face, in the bays between platforms."""
    bays = [(Z_BASE + 4.5, PLATFORMS[0][0]), (PLATFORMS[0][1], PLATFORMS[1][0]),
            (PLATFORMS[1][1], PLATFORMS[2][0]), (PLATFORMS[2][1], WHITE_TRUSS[0]),
            (WHITE_TRUSS[1], CROWN[0])]
    for z0, z1 in bays:
        for i in range(3):
            j = (i + 1) % 3
            for a, b in ((i, j), (j, i)):
                rods.member(polar(angles[a], leg_radius(z0), z0), polar(angles[b], leg_radius(z1), z1), 0.34, WHITE)


def extent_report(objs: dict) -> dict:
    """What the finished meshes say, for the self-check: leg spacing by height, mast tops, platform tops."""
    def verts(name):
        return [v.co.copy() for v in objs[name].data.vertices]

    spacing = {}
    for z in (0, 100, 168, 230):
        sector = {0: [], 1: [], 2: []}
        for v in verts("sutro_leg_cores"):
            if abs(v.z - z) <= 3.0:
                a = math.degrees(math.atan2(v.y, v.x))
                sector[0 if abs(a) > 120 else (1 if a > 0 else 2)].append(v)
        cen = [sum(vs, Vector()) / len(vs) for vs in sector.values()]
        spacing[str(z)] = round(((cen[0] - cen[1]).xy.length + (cen[1] - cen[2]).xy.length + (cen[2] - cen[0]).xy.length) / 3, 2)
    whips = verts("sutro_mast_whips")
    mast_tops = []
    for a in (180, 60, -60):
        pts = [v for v in whips if abs((math.degrees(math.atan2(v.y, v.x)) - a + 180) % 360 - 180) < 20]
        mast_tops.append(round(max(v.z for v in pts), 2))
    plat = verts("sutro_platforms") + verts("sutro_trusses")
    tops = [round(max(v.z for v in plat if lo <= v.z <= hi), 2) for lo, hi in ((50, 60), (110, 120), (164, 174), (226, 235))]
    return {"leg_spacing": spacing, "mast_tops": mast_tops, "platform_tops": tops}


def main(argv: list[str]) -> None:
    out = argv[0] if argv else str(ROOT / "game/landmarks/sutro_tower/modeled.glb")
    export_glb.clear_scene()
    material = export_glb.make_material("sutro", (1.0, 1.0, 1.0))
    angles = leg_angles()
    names = ["sutro_legs", "sutro_leg_cores", "sutro_platforms", "sutro_trusses", "sutro_white_truss", "sutro_crown_arms", "sutro_dishes", "sutro_bracing",
             "sutro_masts", "sutro_mast_cores", "sutro_mast_whips", "sutro_wires"]
    p = {n: Part(n) for n in names}
    build_legs(angles, p["sutro_legs"], p["sutro_leg_cores"])
    build_platforms(angles, p["sutro_platforms"])
    build_white_truss(angles, p["sutro_white_truss"])
    build_crown(angles, p["sutro_trusses"], p["sutro_crown_arms"])
    build_bracing(angles, p["sutro_bracing"])
    build_dishes(angles, p["sutro_dishes"])
    tops = build_masts(angles, p["sutro_masts"], p["sutro_mast_cores"], p["sutro_mast_whips"], p["sutro_wires"])
    build_wires(angles, tops, p["sutro_wires"])
    objs = {n: part.build(material) for n, part in p.items()}
    info = export_glb.export(out, list(objs.values()))
    report = {"triangles": info["triangles"], "lo": list(info["lo"]), "hi": list(info["hi"]), **extent_report(objs)}
    report["per_part"] = {n: export_glb.triangles([o]) for n, o in objs.items()}
    print("SUTRO_REPORT " + json.dumps(report))


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
