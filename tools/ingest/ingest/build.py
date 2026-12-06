"""Run the whole ingest: cached downloads -> data/presidio/."""
from __future__ import annotations

import datetime as dt
import json
from pathlib import Path

import numpy as np
from shapely.geometry import LineString, Polygon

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
            out.append({"kind": "water", "polygon": osm.ensure_ccw(osm.open_ring(list(poly.exterior.coords))),
                        "holes": [osm.open_ring(list(h.coords)) for h in poly.interiors]})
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
    return [{"kind": a["kind"], "polygon": [list(p) for p in a["polygon"]],
             **({"holes": [[list(p) for p in h] for h in a["holes"]]} if a.get("holes") else {})} for a in areas]


def block_mean(a, k=3):
    """Mean over the k x k block of 1 m cells centered on each 3 m node (the grids share their corner)."""
    from scipy.ndimage import uniform_filter
    return uniform_filter(a.astype(np.float32), size=(k, k) + (1,) * (a.ndim - 2), mode="nearest")[::k, ::k]


COVER_STEP = 2                 # cover.bin is this many times finer than the height grid (1.5 m)
MIN_PATCH_M2 = 200.0           # smaller patches of image-read cover join their surroundings
HARD_PATCH_M2 = 1500.0         # image-read paving or bare ground this big and compact stands on its own
CITY_RADIUS_M = 24.0
CITY_PARK_M = 12.0            # green ground at least this wide among city blocks is a park or garden, not yards
CAR_ROADS_SKIP = ("footway", "path", "cycleway", "pedestrian", "steps", "track", "bridleway")
LOW_SHORE_M = 2.0              # open water in the image this low and this close to the bay is water


def cover_grid(grid) -> geo.Grid:
    return geo.Grid(cols=(grid.cols - 1) * COVER_STEP + 1, rows=(grid.rows - 1) * COVER_STEP + 1,
                    spacing_m=grid.spacing_m / COVER_STEP, x0=grid.x0, z0=grid.z0)


def _finer(a, rows, cols):
    """A height-grid raster on the finer cover grid (each fine node takes its nearest coarse node)."""
    r = np.minimum((np.arange(rows) + 1) // COVER_STEP, a.shape[0] - 1)
    c = np.minimum((np.arange(cols) + 1) // COVER_STEP, a.shape[1] - 1)
    return a[np.ix_(r, c)]


def _polys(items):
    """Shapely polygons from footprints (lists of points) or areas (dicts with polygon and holes)."""
    out = []
    for i in items:
        ring, holes = (i["polygon"], i.get("holes", [])) if isinstance(i, dict) else (i, [])
        if len(ring) >= 3:
            p = Polygon(ring, [h for h in holes if len(h) >= 3])
            out.append(p if p.is_valid else p.buffer(0))
    return out


def build_cover(grid, raw, proj, areas, veg, hag, ndvi_1m, rgb_1m, mosaic, roads, buildings):
    """cover.bin on the 1.5 m cover grid: measured cover from the 3 m image means, stand and OSM
    polygons rasterized at their true edges, open water read from the near-infrared in tidal
    wetland and along the low shore, then the image's misreads and specks cleaned away."""
    from scipy.ndimage import distance_transform_edt, maximum_filter
    g = cover_grid(grid)
    X, Z = g.cell_xz()
    stand = np.zeros((g.rows, g.cols), np.uint8)
    for f in veg["features"]:
        code = cover.stand_code(f["properties"].get("MAP_CLASS_"))
        if code != cover.PLAIN:
            stand[trees_mod.rasterize_polygons(g, trees_mod.stand_lookup({"features": [f]}, proj)[0])] = code
    veg_h = maximum_filter(hag, size=3)[::3, ::3]
    floor = block_mean(cover.forest_floor(hag)) >= 0.5
    sea = raw <= WATER_LEVEL_M
    shore = distance_transform_edt(~sea) * grid.spacing_m <= cover.SHORE_DIST_M
    ndvi, rgb = block_mean(ndvi_1m), block_mean(rgb_1m)
    meas = cover.majority(_finer(cover.measured(ndvi, rgb, veg_h, floor, shore), g.rows, g.cols), 5)
    dry = _finer(cover.majority(cover.dry_grass(ndvi, rgb, veg_h)) == 1, g.rows, g.cols)
    layers = []
    for kind in osm.AREA_PAINT_ORDER:
        polys = _polys(a for a in areas if a["kind"] == kind)
        if polys:
            layers.append((kind, trees_mod.rasterize_polygons(g, polys)))
    by_kind = dict(layers)
    elev = grid.sample(raw, X, Z)
    roofs = trees_mod.rasterize_polygons(g, _polys(b["footprint"] for b in buildings))
    bands = mosaic.sample(proj, X, Z).astype(np.float32)
    nd, nir = naip.ndvi(bands), bands[..., 3]
    tidal = by_kind.get("wetland", np.zeros(elev.shape, bool))
    zone = tidal | by_kind.get("water", False) | (_finer(shore, g.rows, g.cols) & (elev < LOW_SHORE_M) & ~roofs)
    water = (elev <= WATER_LEVEL_M) | (cover.majority(zone & cover.open_water(nd, nir), 5) == 1)
    out = cover.combine(stand, meas, layers, water, dry)
    mud = tidal & ~water & (nd < cover.NDVI_MARSH)
    out[mud] = cover.SAND                       # tidal mud flat: the shader darkens low sand as wet
    locked = water | np.any([m for _, m in layers], axis=0)
    cell = g.spacing_m ** 2
    car = [LineString(r["xz"]).buffer(r["width_m"] / 2 + 2.0) for r in roads
           if r["kind"] not in CAR_ROADS_SKIP and len(r["xz"]) >= 2]
    context = trees_mod.rasterize_polygons(g, car) | by_kind.get("parking", False) | by_kind.get("paved", False)
    context |= trees_mod.rasterize_polygons(g, [p.buffer(4.0) for p in _polys(b["footprint"] for b in buildings)])
    out = cover.hard_in_context(out, locked, context, int(HARD_PATCH_M2 / cell))
    out = cover.calm_city(out, locked, roofs, int(CITY_RADIUS_M / g.spacing_m), int(CITY_PARK_M / g.spacing_m / 2))
    return g, cover.clean(out, locked, int(MIN_PATCH_M2 / cell))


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
    cg, cov = build_cover(grid, raw, proj, areas, veg, hag, ndvi_1m, bands[..., :3], mosaic, roads, buildings)
    today = dt.date.today().isoformat()
    meta = {
        "origin_lat": proj.lat0, "origin_lon": proj.lon0,
        "grid": {"cols": grid.cols, "rows": grid.rows, "spacing_m": grid.spacing_m, "x0": grid.x0, "z0": grid.z0},
        "cover": {"cols": cg.cols, "rows": cg.rows, "spacing_m": cg.spacing_m, "x0": cg.x0, "z0": cg.z0},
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
            "cover.bin: one byte per node of the 'cover' grid (1.5 m, same corner as the height grid), 0 plain "
            "(no data, or calm city ground between houses) 1 lawn 2 grass 3 scrub 4 forest floor 5 sand (beach, "
            "tidal mud) 6 paved 7 wetland 8 bare 9 water.",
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
