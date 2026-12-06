"""Run the whole ingest: cached downloads -> data/presidio/."""
from __future__ import annotations

import datetime as dt
import json
from pathlib import Path

import numpy as np
from shapely.geometry import Polygon

from . import assemble, cover, dem, ept, fetch, flatten, geo, naip, osm, route as routing, trees as trees_mod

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
    areas.sort(key=lambda a: osm.AREA_PAINT_ORDER.index(a["kind"]))   # the game paints later over earlier
    return [{"kind": a["kind"], "polygon": [list(p) for p in a["polygon"]]} for a in areas]


def block_mean(a, k=3):
    """Mean over the k x k block of 1 m cells centered on each 3 m node (the grids share their corner)."""
    from scipy.ndimage import uniform_filter
    return uniform_filter(a.astype(np.float32), size=(k, k) + (1,) * (a.ndim - 2), mode="nearest")[::k, ::k]


def build_cover(grid, raw, proj, areas, veg, hag, ndvi_1m, rgb_1m):
    from scipy.ndimage import distance_transform_edt, maximum_filter
    stand = np.zeros((grid.rows, grid.cols), np.uint8)
    for f in veg["features"]:
        code = cover.stand_code(f["properties"].get("MAP_CLASS_"))
        if code == cover.PLAIN:
            continue
        stand[trees_mod.rasterize_polygons(grid, trees_mod.stand_lookup({"features": [f]}, proj)[0])] = code
    veg_h = maximum_filter(hag, size=3)[::3, ::3]
    floor = block_mean(cover.forest_floor(hag)) >= 0.5
    water = raw <= WATER_LEVEL_M
    shore = distance_transform_edt(~water) * grid.spacing_m <= cover.SHORE_DIST_M
    ndvi, rgb = block_mean(ndvi_1m), block_mean(rgb_1m)
    meas = cover.measured(ndvi, rgb, veg_h, floor, shore)
    layers = []
    for kind in osm.AREA_PAINT_ORDER:
        polys = [Polygon(a["polygon"]) for a in areas if a["kind"] == kind and len(a["polygon"]) >= 3]
        if polys:
            layers.append((kind, trees_mod.rasterize_polygons(grid, [p if p.is_valid else p.buffer(0) for p in polys])))
    return cover.combine(stand, meas, layers, water, cover.majority(cover.dry_grass(ndvi, rgb, veg_h)) == 1)


MARINA_GREEN = (-122.4390, 37.8053)   # Marina Boulevard along the south edge of Marina Green


def write_all(out: Path = OUT):
    out.mkdir(parents=True, exist_ok=True)
    proj, grid, raw, parsed, box_poly, data = load_world()
    flat, roads = build_roads(grid, raw, parsed, box_poly)
    buildings = build_buildings(grid, flat, parsed, box_poly)
    areas = build_areas(grid, raw, parsed, box_poly)
    route = routing.build_route(grid, flat, roads, routing.PRESIDIO_PLAN)
    mx, mz = proj.to_local(*MARINA_GREEN)
    route["drops"].append(routing.street_drop(roads, "Marina Boulevard", (float(mx), float(mz)), "west",
                                              "marina", "Marina Green"))
    mosaic = naip.Mosaic(fetch.fetch_naip())
    g1 = trees_mod.grid_1m(grid)
    X1, Z1 = g1.cell_xz()
    bands = mosaic.sample(proj, X1, Z1)
    land = grid.sample(raw, X1, Z1) > WATER_LEVEL_M
    blank = land & (bands.max(axis=-1) == 0)
    if blank.mean() > 0.001:
        raise RuntimeError(f"NAIP left {blank.sum()} m2 of land blank: refetch the tiles")
    ndvi_1m = naip.ndvi(bands)
    veg = json.loads(fetch.fetch_vegetation().read_text())
    street_rows = json.loads(fetch.fetch_street_trees().read_text())
    tree_list, species_names, hag = trees_mod.build(grid, proj, buildings, parsed.trees, veg, street_rows, ndvi_1m)
    cov = build_cover(grid, raw, proj, areas, veg, hag, ndvi_1m, bands[..., :3])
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
            {"name": f"USGS 3DEP lidar point cloud {ept.COLLECTION} (Entwine, AWS usgs-lidar-public)",
             "license": "public domain", "credit": "U.S. Geological Survey", "fetched": today},
            {"name": "San Francisco Street Tree List (DataSF tkzw-k3nq)", "license": "PDDL 1.0",
             "credit": "San Francisco Public Works", "fetched": today},
            {"name": "San Mateo County and San Francisco Fine Scale Vegetation Map (2018)", "license": "CC BY 4.0",
             "credit": "Golden Gate National Parks Conservancy, National Park Service, Tukman Geospatial, "
                       "Aerial Information Systems (CDFW BIOS ds3021)", "fetched": today},
            {"name": "USDA NAIP via USGS USGSNAIPPlus ImageServer (reference and cover classification only)",
             "license": "public domain", "credit": "USDA Farm Service Agency, U.S. Geological Survey", "fetched": today},
        ],
        "notes": [
            "x east, z south (north is -z), y up; row 0 of height.bin is the north edge, col 0 the west edge.",
            f"heights below {HEIGHT_FLOOR_M} m (bay floor) are clamped to {HEIGHT_FLOOR_M} m.",
            f"'water' areas are derived from DEM cells at or below {WATER_LEVEL_M} m (not OSM coastline).",
            "bridge and tunnel ways, motorways and trunk roads are not included.",
            "the origin and grid corner are those of the first box (east edge -122.445); the box now reaches "
            f"{geo.EAST} and the grid only gained columns.",
            "trees.json: every tree from data (lidar tops, inventory street trees); kind 'by shape' is labeled in its source.",
            "cover.bin: one byte per grid node, 0 plain (no data) 1 lawn 2 grass 3 scrub 4 forest floor 5 sand "
            "6 paved 7 wetland 8 bare 9 water.",
        ],
        "generated": today,
    }
    flat.astype("<f4").tofile(out / "height.bin")
    dump = lambda name, obj: (out / name).write_text(json.dumps(obj, separators=(",", ":")))
    dump("roads.json", [{k: v for k, v in r.items() if k not in ("node_ids", "xz")} for r in roads])
    dump("buildings.json", buildings)
    dump("areas.json", areas)
    dump("route.json", route)
    dump("trees.json", trees_mod.to_json(tree_list, species_names))
    cov.astype(np.uint8).tofile(out / "cover.bin")
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    return meta


if __name__ == "__main__":
    print(write_all())
