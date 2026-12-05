#!/usr/bin/env python3
"""Generate data/testhill/ in the real data contract (x east, z south, y up, meters).

A made-up 1.2 km square with a closed ~2.5 km loop: flat straight, 7% climb, 8% descent
with sweeping bends, two tight corners. Roads are flattened into the height grid.
Run: python3 scripts/make_testhill.py
"""
import json
import math
import struct
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parent.parent / "data" / "testhill"
SPACING = 3.0
HALF = 600.0
N = int(2 * HALF / SPACING) + 1  # nodes per side
ROAD_W = 7.0
BLEND = 7.0

# Loop waypoints (x, z) with a corner radius at each (0 = sweeper handled by smoothing).
WAYPOINTS = [
    (-450, 420, 0), (180, 420, 12),   # flat straight east, tight corner 1
    (180, -140, 10),                   # climb north, tight corner 2 at the top
    (60, -190, 70), (-80, -130, 70), (-230, -210, 70), (-330, -100, 70),  # sweepers west
    (-440, -170, 40), (-520, 60, 40), (-520, 380, 40),                   # back south
]


def rounded_path(points, step=2.0):
    """Polyline through waypoints with circular fillets of the given radius at each corner."""
    pts = [np.array(p[:2], float) for p in points]
    radii = [p[2] for p in points]
    n = len(pts)
    out = []
    for i in range(n):
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        r = radii[i] if radii[i] > 0 else 0.0
        if r == 0:
            out.append(("pt", b))
            continue
        u, v = (a - b), (c - b)
        lu, lv = np.linalg.norm(u), np.linalg.norm(v)
        u, v = u / lu, v / lv
        ang = math.acos(max(-1, min(1, float(np.dot(u, v)))))
        t = min(r / math.tan(ang / 2), lu * 0.45, lv * 0.45)
        r = t * math.tan(ang / 2)
        p0, p1 = b + u * t, b + v * t
        bis = (u + v)
        bis /= np.linalg.norm(bis)
        center = b + bis * (r / math.sin(ang / 2))
        a0 = math.atan2(*(p0 - center)[::-1])
        a1 = math.atan2(*(p1 - center)[::-1])
        d = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        k = max(2, int(abs(d) * r / 1.0))
        arc = [center + r * np.array([math.cos(a0 + d * j / k), math.sin(a0 + d * j / k)]) for j in range(k + 1)]
        out.append(("arc", arc))
    poly = []
    for kind, val in out:
        if kind == "pt":
            poly.append(val)
        else:
            poly.extend(val)
    return np.array(poly)


def chaikin(poly, rounds):
    for _ in range(rounds):
        q = []
        n = len(poly)
        for i in range(n):
            a, b = poly[i], poly[(i + 1) % n]
            q.append(0.75 * a + 0.25 * b)
            q.append(0.25 * a + 0.75 * b)
        poly = np.array(q)
    return poly


def resample(poly, step):
    closed = np.vstack([poly, poly[:1]])
    seg = np.linalg.norm(np.diff(closed, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    total = cum[-1]
    n = int(round(total / step))
    s = np.linspace(0, total, n, endpoint=False)
    x = np.interp(s, cum, closed[:, 0])
    z = np.interp(s, cum, closed[:, 1])
    return np.stack([x, z], axis=1), total


def main():
    base = rounded_path(WAYPOINTS)
    # sweepers are smoothed by Chaikin on the whole loop (corner arcs survive, being dense)
    poly = chaikin(base, 2)
    pts, total = resample(poly, 3.0)
    n = len(pts)
    s = np.arange(n) * (total / n)

    # corner positions along s (nearest to the two tight-corner waypoints)
    def s_at(x, z):
        return float(s[int(np.argmin(np.hypot(pts[:, 0] - x, pts[:, 1] - z)))])

    c1, c2 = s_at(180, 420), s_at(180, -140)
    flat_y, top_y = 4.0, 4.0 + 0.07 * (c2 - c1)
    descent_len = (top_y - flat_y) / 0.08
    prof_s = [0, c1, c2, c2 + descent_len, total]
    prof_y = [flat_y, flat_y, top_y, flat_y, flat_y]
    y = np.interp(s, prof_s, prof_y)
    k = int(30 / (total / n))  # circular moving average, ~60 m window
    ker = np.ones(2 * k + 1) / (2 * k + 1)
    ypad = np.concatenate([y[-k:], y, y[:k]])
    y = np.convolve(ypad, ker, mode="valid")

    loop = np.column_stack([pts[:, 0], y, pts[:, 1]])
    loop_closed = np.vstack([loop, loop[:1]])
    seg = np.linalg.norm(np.diff(loop_closed[:, [0, 2]], axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    length = float(cum[-1])
    climb = float(np.sum(np.clip(np.diff(loop_closed[:, 1]), 0, None)))

    # side street: straight, flat, branching off the start straight to the north
    side_pts = []
    for i in range(0, 41):
        side_pts.append([-300.0, flat_y, 420 - i * 5.0])
    side_pts = np.array(side_pts)

    roads = [
        {"id": "loop", "name": "Test Hill Loop", "kind": "primary", "width_m": ROAD_W, "surface": "asphalt",
         "points": [[round(float(a), 3), round(float(b), 3), round(float(c), 3)] for a, b, c in loop_closed]},
        {"id": "side", "name": "Side Street", "kind": "residential", "width_m": 5.0, "surface": "asphalt",
         "points": [[a, b, c] for a, b, c in side_pts.tolist()]},
    ]

    # ---- height grid ----
    xs = -HALF + SPACING * np.arange(N)
    zs = -HALF + SPACING * np.arange(N)
    X, Z = np.meshgrid(xs, zs)  # rows advance +z, cols +x
    allp = np.vstack([loop[::2], side_pts])
    H = np.zeros((N, N))
    W = np.zeros((N, N))
    for px, py, pz in allp:
        d2 = (X - px) ** 2 + (Z - pz) ** 2
        w = 1.0 / (d2 + 40.0 ** 2) ** 1.5
        H += w * py
        W += w
    H = H / W
    H += 1.5 * np.sin(X / 90.0) * np.cos(Z / 70.0) + 0.8 * np.sin(X / 37.0 + Z / 29.0)
    H += 9.0 * np.clip((np.abs(X) - 450) / 150, 0, 1)  # raised rim east/west
    H -= 32.0 * np.clip((Z - 470) / 110.0, 0, 1) ** 1.2  # fall into the bay in the south

    # flatten roads into the grid
    def flatten(poly_pts, half_w):
        nonlocal H
        best_d = np.full((N, N), 1e9)
        best_y = np.zeros((N, N))
        for a, b in zip(poly_pts[:-1], poly_pts[1:]):
            ax, ay, az = a
            bx, by, bz = b
            dx, dz = bx - ax, bz - az
            L2 = dx * dx + dz * dz
            lo_x, hi_x = min(ax, bx) - half_w - BLEND, max(ax, bx) + half_w + BLEND
            lo_z, hi_z = min(az, bz) - half_w - BLEND, max(az, bz) + half_w + BLEND
            i0 = max(0, int((lo_x + HALF) / SPACING)); i1 = min(N - 1, int((hi_x + HALF) / SPACING) + 1)
            j0 = max(0, int((lo_z + HALF) / SPACING)); j1 = min(N - 1, int((hi_z + HALF) / SPACING) + 1)
            sx = X[j0:j1 + 1, i0:i1 + 1]
            sz = Z[j0:j1 + 1, i0:i1 + 1]
            t = np.clip(((sx - ax) * dx + (sz - az) * dz) / L2, 0, 1)
            d = np.hypot(sx - (ax + t * dx), sz - (az + t * dz))
            yy = ay + t * (by - ay)
            sub_d = best_d[j0:j1 + 1, i0:i1 + 1]
            mask = d < sub_d
            sub_d[mask] = d[mask]
            best_y[j0:j1 + 1, i0:i1 + 1][mask] = yy[mask]
        wgt = 1.0 - np.clip((best_d - half_w) / BLEND, 0, 1)
        wgt = wgt * wgt * (3 - 2 * wgt)
        H = H * (1 - wgt) + best_y * wgt

    flatten(side_pts, 2.5)
    flatten(loop_closed, ROAD_W / 2)

    def hgt(x, z):
        fi = (x + HALF) / SPACING
        fj = (z + HALF) / SPACING
        i, j = int(fi), int(fj)
        i = min(max(i, 0), N - 2); j = min(max(j, 0), N - 2)
        u, v = fi - i, fj - j
        h00, h10, h01, h11 = H[j, i], H[j, i + 1], H[j + 1, i], H[j + 1, i + 1]
        if u >= v:
            return h00 + u * (h10 - h00) + v * (h11 - h10)
        return h00 + v * (h01 - h00) + u * (h11 - h01)

    # ---- buildings (boxes beside the flat straight and the start) ----
    boxes = [(-380, 385, 26, 16), (-250, 388, 20, 20), (-120, 384, 34, 14), (-330, 330, 18, 14), (20, 460, 24, 18)]
    buildings = []
    for i, (cx, cz, w, d) in enumerate(boxes):
        fp = [[cx - w / 2, cz - d / 2], [cx + w / 2, cz - d / 2], [cx + w / 2, cz + d / 2], [cx - w / 2, cz + d / 2]]
        base = min(hgt(x, z) for x, z in fp)
        buildings.append({"id": f"b{i}", "name": f"House {i + 1}", "kind": "house", "base_y": round(float(base), 2),
                          "height_m": 7.0 + 2.0 * (i % 3), "footprint": fp})

    def rect(x0, z0, x1, z1):
        return [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]

    areas = [
        {"kind": "wood", "polygon": rect(250, -100, 480, 250)},
        {"kind": "wood", "polygon": rect(-200, 100, -50, 260)},
        {"kind": "sand", "polygon": rect(-600, 470, 600, 520)},
        {"kind": "water", "polygon": rect(-600, 520, 600, 600)},
        {"kind": "parking", "polygon": rect(-470, 440, -400, 470)},
    ]

    # ---- route + drops ----
    route_pts = loop_closed
    def at_s(target):
        idx = int(np.searchsorted(cum, target) % len(cum))
        idx = min(idx, len(cum) - 2)
        p, q = route_pts[idx], route_pts[idx + 1]
        hd = math.degrees(math.atan2(q[0] - p[0], -(q[2] - p[2]))) % 360
        return p, hd

    descent_start = c2 + 40
    drop_defs = [("flat", "Flat straight", 150.0), ("climb", "The climb", c1 + 200.0),
                 ("descent", "Fast descent", descent_start), ("corners", "Tight corners", c1 - 70.0)]
    drops = []
    for key, name, ds in drop_defs:
        p, hd = at_s(ds)
        drops.append({"key": key, "name": name, "dist_m": round(float(ds), 1), "x": round(float(p[0]), 2),
                      "y": round(float(p[1]), 2), "z": round(float(p[2]), 2), "heading_deg": round(hd, 1)})

    route = {"name": "Test Hill Loop", "length_m": round(length, 1), "climb_m": round(climb, 1),
             "points": roads[0]["points"], "cum_dist": [round(float(c), 2) for c in cum], "drops": drops}

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "height.bin").write_bytes(struct.pack(f"<{N * N}f", *H.astype("<f4").ravel().tolist()))
    meta = {"origin_lat": 37.8, "origin_lon": -122.47,
            "grid": {"cols": N, "rows": N, "spacing_m": SPACING, "x0": -HALF, "z0": -HALF},
            "height_min": round(float(H.min()), 3), "height_max": round(float(H.max()), 3)}
    for name, data in [("meta.json", meta), ("roads.json", roads), ("buildings.json", buildings),
                       ("areas.json", areas), ("route.json", route)]:
        (OUT / name).write_text(json.dumps(data, separators=(",", ":")))
    print(f"testhill: loop {length:.0f} m, climb {climb:.1f} m, grid {N}x{N}, "
          f"h {H.min():.1f}..{H.max():.1f}, corners at s={c1:.0f},{c2:.0f}")


if __name__ == "__main__":
    main()
