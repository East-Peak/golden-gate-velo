"""Run the whole ingest: cached downloads -> data/presidio/."""
from __future__ import annotations

import datetime as dt
import json
from pathlib import Path

import numpy as np
from shapely.geometry import Polygon

from . import assemble, dem, fetch, flatten, geo, osm, route as routing

OUT = Path(__file__).resolve().parents[3] / "data" / "presidio"
HEIGHT_FLOOR_M = -5.0          # bay floor is clamped: the game draws a flat sea plane at y=0
WATER_LEVEL_M = 0.3
ROAD_STEP_M = 4.5   # horizontal; keeps 3D spacing <= 5 m
ROUND = 2


def load_world():
    proj = geo.LocalProjection(*geo.box_center())
    grid = geo.grid_for_box(proj)
    mosaic = dem.Mosaic.from_cache(fetch.fetch_dem())
    raw = np.maximum(dem.resample_to_grid(mosaic, proj, grid), HEIGHT_FLOOR_M)
    data = json.loads(fetch.fetch_osm().read_text())
    parsed = osm.parse(data, proj)
    lons = [geo.WEST, geo.EAST, geo.EAST, geo.WEST]
    lats = [geo.SOUTH, geo.SOUTH, geo.NORTH, geo.NORTH]
    x, z = proj.to_local(lons, lats)
    box_poly = Polygon(list(zip(x, z)))
    return proj, grid, raw, parsed, box_poly, data


def water_polygons(grid, raw, level=WATER_LEVEL_M, simplify_m=1.5):
    """Polygons of DEM cells at or below `level` (the bay and ocean)."""
    from contourpy import FillType, contour_generator
    X, Z = grid.cell_xz()
    gen = contour_generator(X, Z, raw, fill_type=FillType.OuterOffset)
    pts, offs = gen.filled(-1e9, level)
    out = []
    for ring_pts, ring_off in zip(pts, offs):
        rings = [ring_pts[a:b] for a, b in zip(ring_off[:-1], ring_off[1:])]
        poly = Polygon(rings[0], holes=rings[1:]).simplify(simplify_m)
        if not poly.is_empty and poly.area > 400:
            out.append({"kind": "water", "polygon": osm.ensure_ccw(osm.open_ring(list(poly.exterior.coords)))})
    return out


def build_roads(grid, raw, parsed, box_poly):
    runs = [r for road in parsed.roads for r in assemble.clip_road(road, box_poly)]
    flat, _ = flatten.flatten(grid, raw, runs)
    roads = []
    for r in runs:
        xz = np.array(r["xz"])
        for step in (ROAD_STEP_M, 3.5, 2.5, 1.5):       # steeper ground needs finer horizontal steps
            pts = flatten.resample_polyline(np.c_[xz[:, 0], np.zeros(len(xz)), xz[:, 1]], step)
            pts[:, 1] = grid.sample(flat, pts[:, 0], pts[:, 2])
            if np.linalg.norm(np.diff(pts, axis=0), axis=1).max() <= 5.0:
                break
        roads.append({"id": r["id"], "name": r["name"], "kind": r["kind"], "width_m": round(r["width_m"], 1),
                      "surface": r["surface"], "points": np.round(pts, ROUND).tolist(),
                      "node_ids": r["node_ids"], "xz": r["xz"]})
    return flat, roads


def build_buildings(grid, flat, parsed, box_poly):
    out = []
    for b in parsed.buildings:
        poly = Polygon(b["footprint"])
        if not poly.is_valid:
            poly = poly.buffer(0)
        if poly.is_empty or not box_poly.intersects(poly.representative_point()) or not box_poly.contains(poly.representative_point()):
            continue
        out.append({"id": str(b["id"]), "name": b["name"], "kind": b["kind"],
                    "base_y": round(assemble.base_height(grid, flat, b["footprint"]), ROUND),
                    "height_m": round(b["height_m"], 1),
                    "footprint": [[round(x, ROUND), round(z, ROUND)] for x, z in b["footprint"]]})
    return out


def build_areas(grid, raw, parsed, box_poly):
    areas = [a for area in parsed.areas for a in assemble.clip_area(area, box_poly)]
    areas += [a for area in water_polygons(grid, raw) for a in assemble.clip_area(area, box_poly)]
    return [{"kind": a["kind"], "polygon": [list(p) for p in a["polygon"]]} for a in areas]


def write_all(out: Path = OUT):
    out.mkdir(parents=True, exist_ok=True)
    proj, grid, raw, parsed, box_poly, data = load_world()
    flat, roads = build_roads(grid, raw, parsed, box_poly)
    buildings = build_buildings(grid, flat, parsed, box_poly)
    areas = build_areas(grid, raw, parsed, box_poly)
    route = routing.build_route(grid, flat, roads, routing.PRESIDIO_PLAN)
    today = dt.date.today().isoformat()
    meta = {
        "origin_lat": proj.lat0, "origin_lon": proj.lon0,
        "grid": {"cols": grid.cols, "rows": grid.rows, "spacing_m": grid.spacing_m, "x0": grid.x0, "z0": grid.z0},
        "height_min": float(flat.min()), "height_max": float(flat.max()),
        "sources": [
            {"name": "USGS 3DEP elevation (ImageServer)", "license": "public domain", "credit": "U.S. Geological Survey",
             "fetched": today},
            {"name": "OpenStreetMap via Overpass", "license": "ODbL 1.0", "credit": "(c) OpenStreetMap contributors",
             "fetched": today, "osm_base": data.get("osm3s", {}).get("timestamp_osm_base", "")},
        ],
        "notes": [
            "x east, z south (north is -z), y up; row 0 of height.bin is the north edge, col 0 the west edge.",
            f"heights below {HEIGHT_FLOOR_M} m (bay floor) are clamped to {HEIGHT_FLOOR_M} m.",
            f"'water' areas are derived from DEM cells at or below {WATER_LEVEL_M} m (not OSM coastline).",
            "bridge and tunnel ways, motorways and trunk roads are not included.",
        ],
        "generated": today,
    }
    flat.astype("<f4").tofile(out / "height.bin")
    dump = lambda name, obj: (out / name).write_text(json.dumps(obj, separators=(",", ":")))
    dump("roads.json", [{k: v for k, v in r.items() if k not in ("node_ids", "xz")} for r in roads])
    dump("buildings.json", buildings)
    dump("areas.json", areas)
    dump("route.json", route)
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    return meta


if __name__ == "__main__":
    print(write_all())
