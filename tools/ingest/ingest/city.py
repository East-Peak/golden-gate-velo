"""The whole-San Francisco build: data/sf/ in tiles (format 1). Stages, each resumable and cached under cache/:

    uv run python -m ingest.city world       # fetch DEM, OSM, footprints; roads, heights, buildings, areas
    uv run python -m ingest.city naip        # NAIP for the tiles with land (two requests at a time)
    uv run python -m ingest.city refresh --src data/sf --out X   # new roads/heights/buildings, same cover and trees
    uv run python -m ingest.city tiles       # trees and ground cover per tile (--procs N, --only 5_1,5_2)
    uv run python -m ingest.city assemble    # data/sf/ from the parts (--out DIR)
    uv run python -m ingest.city exclude --out data/sf   # drop footprints.NOT_BUILDINGS, garage ramps; lay the Golden Gate deck (no rebuild)
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import time
from pathlib import Path

import numpy as np
from shapely import STRtree, box
from shapely.geometry import LineString, Polygon, shape

from . import (assemble as asm, build, canopy, cityplan, citytile, dem, ept, fetch, fetchcity, footprints, geo, lidarcheck, naip, osm,
               published_decks, ramps, roadnet, tiles, trees as trees_mod)

WORK = fetch.CACHE / "work"
PARTS = WORK / "parts"
OUT = Path(__file__).resolve().parents[3] / "data" / "sf"
HEIGHT_FLOOR_M = build.HEIGHT_FLOOR_M


def _dump(path: Path, obj) -> None:
    tmp = path.with_suffix(path.suffix + ".part")
    tmp.write_text(json.dumps(obj, separators=(",", ":")))
    tmp.rename(path)


def _load(name: str):
    return json.loads((WORK / name).read_text())


def _timed(stage: str, t0: float) -> None:
    path = WORK / "timings.json"
    t = json.loads(path.read_text()) if path.exists() else {}
    t[stage] = round(time.time() - t0, 1)
    path.write_text(json.dumps(t, indent=1))
    print(f"{stage}: {t[stage]} s", flush=True)


def city_polygon(proj) -> Polygon:
    x, z = proj.to_local([cityplan.WEST, cityplan.EAST, cityplan.EAST, cityplan.WEST],
                         [cityplan.SOUTH, cityplan.SOUTH, cityplan.NORTH, cityplan.NORTH])
    return Polygon(list(zip(map(float, x), map(float, z))))


DECK_MIN_ABOVE_GROUND_M = 1.5       # a "deck" lower than this above the ground is the ground, not a deck
DECK_GROUP_M = 1500.0


def lidar_deck(proj, grid):
    """deck_fn for roadnet.build: the 2023 lidar's deck height at every bridge node where the lidar sees a clean one."""
    def fn(bridges, flat):
        pts = {}
        for r in bridges:
            for n, p in zip(r["node_ids"], r["xz"]):
                pts[n] = p
        groups: dict = {}
        for n, (x, z) in pts.items():
            groups.setdefault((int(x // DECK_GROUP_M), int(z // DECK_GROUP_M)), []).append(n)
        out = {}
        for nodes in groups.values():
            ys = lidarcheck.checkpoints(proj, [(pts[n][0], pts[n][1], "deck") for n in nodes])
            for n, y in zip(nodes, ys):
                ground = float(grid.sample(flat, pts[n][0], pts[n][1]))
                if y is not None and y - ground >= DECK_MIN_ABOVE_GROUND_M:
                    out[n] = y
        return out
    return fn


# ---------------------------------------------------------------- world
def stage_world() -> None:
    t0 = time.time()
    WORK.mkdir(parents=True, exist_ok=True)
    proj, grid = cityplan.proj(), cityplan.city_grid()
    poly = city_polygon(proj)
    stats = {}

    t = time.time()
    mosaic = dem.Mosaic.from_cache(fetch.fetch_dem(cityplan.utm_bounds(), "dem_city_tiles.json", workers=2))
    raw = np.maximum(dem.resample_to_grid(mosaic, proj, grid), HEIGHT_FLOOR_M).astype(np.float32)
    del mosaic
    _timed("world.dem", t)

    t = time.time()
    data = fetchcity.merge_osm([json.loads(p.read_text()) for p in fetchcity.fetch_osm_city()])
    parsed = osm.parse(data, proj)
    stats["osm_base"] = data["osm3s"]["timestamp_osm_base"]
    _timed("world.osm", t)

    t = time.time()
    flat, roads, report = roadnet.build(grid, raw, parsed.network, poly, lidar_deck(proj, grid),
                                         published_decks.GoldenGateDeck(proj))
    np.save(WORK / "raw.npy", raw)
    np.save(WORK / "flat.npy", flat.astype(np.float32))
    _dump(WORK / "roads.json", roads)
    (WORK / "structures.json").write_text(json.dumps(report, indent=1))
    _timed("world.roads", t)

    t = time.time()
    rows = json.loads(fetchcity.fetch_footprints().read_text())
    bstats: dict = {}
    blds = footprints.parse_footprints(rows, proj, bstats)
    footprints.join_assessor(blds, json.loads(fetchcity.fetch_assessor().read_text()), proj)
    osm_blds = [b for b in parsed.buildings if poly.contains(Polygon(b["footprint"]).representative_point())]
    blds = footprints.merge_osm(blds, osm_blds)
    blds, bstats["not_buildings_dropped"] = footprints.drop_not_buildings(blds)
    for b in blds:
        b["base_y"] = round(asm.base_height(grid, flat, b["footprint"]), 2)
    blds, dropped = roadnet.settle_buildings_over_tunnels(grid, raw, roads, blds)
    report["buildings_dropped"] = dropped
    roads, report["garage_ramps_dropped"] = ramps.drop_garage_ramps(roads, blds)
    _dump(WORK / "roads.json", roads)
    (WORK / "structures.json").write_text(json.dumps(report, indent=1))
    stats.update(bstats, footprint_rows=len(rows), buildings=len(blds),
                 osm_only=sum(1 for b in blds if b["source"] == "osm"))
    _dump(WORK / "buildings.json", blds)
    _timed("world.buildings", t)

    t = time.time()
    areas = [a for area in parsed.areas for a in asm.clip_area(area, poly)]
    areas += [a for area in build.water_polygons(grid, raw) for a in asm.clip_area(area, poly)]
    _dump(WORK / "areas.json", [{"kind": a["kind"], "polygon": [list(p) for p in a["polygon"]],
                                 **({"holes": [[list(p) for p in h] for h in a["holes"]]} if a.get("holes") else {})}
                                for a in areas])
    _dump(WORK / "osm_trees.json", parsed.trees)
    _timed("world.areas", t)
    stats["generated"] = dt.date.today().isoformat()
    (WORK / "world_stats.json").write_text(json.dumps(stats, indent=1))
    _timed("world", t0)


# ---------------------------------------------------------------- per-tile inputs
def land_tiles() -> list:
    raw = np.load(WORK / "raw.npy", mmap_mode="r")
    return citytile.work_list(cityplan.SCHEME, np.asarray(raw), _load("roads.json"))


def _box_3857(g, pad_m: float = 20.0):
    from pyproj import Transformer
    p = cityplan.proj()
    xs = np.array([g.x0 - pad_m, g.x1 + pad_m])
    zs = np.array([g.z0 - pad_m, g.z1 + pad_m])
    lon, lat = p.to_lonlat(np.array([xs[0], xs[1], xs[0], xs[1]]), np.array([zs[0], zs[0], zs[1], zs[1]]))
    mx, my = Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True).transform(lon, lat)
    return float(min(mx)), float(min(my)), float(max(mx)), float(max(my))


def _land_wanted(raw, g_city, proj):
    """A NAIP request box is worth making if the ground under it (in the DEM) has any land."""
    from pyproj import Transformer
    back = Transformer.from_crs("EPSG:3857", "EPSG:4326", always_xy=True)

    def want(b):
        lon, lat = back.transform([b[0], b[2], b[0], b[2]], [b[1], b[1], b[3], b[3]])
        x, z = proj.to_local(lon, lat)
        c0, c1 = int((min(x) - g_city.x0) // 3), int((max(x) - g_city.x0) // 3) + 1
        r0, r1 = int((min(z) - g_city.z0) // 3), int((max(z) - g_city.z0) // 3) + 1
        sub = raw[max(r0, 0): max(r1, 0), max(c0, 0): max(c1, 0)]
        return sub.size > 0 and bool((sub > 0.3).any())
    return want


def stage_naip(workers: int = 2) -> None:
    t0 = time.time()
    raw = np.load(WORK / "raw.npy", mmap_mode="r")
    g_city, proj = cityplan.city_grid(), cityplan.proj()
    want = _land_wanted(raw, g_city, proj)
    for tx, tz in land_tiles():
        fetch.fetch_naip(workers=workers, box=_box_3857(cityplan.region_grid(tx, tz)),
                         index_name=f"naip_{tx}_{tz}.json", want=want)
    _timed("naip", t0)


class World:
    """Everything a tile worker reads, loaded once per process."""

    def __init__(self):
        self.proj, self.g_city = cityplan.proj(), cityplan.city_grid()
        self.raw = np.load(WORK / "raw.npy", mmap_mode="r")
        self.flat = np.load(WORK / "flat.npy", mmap_mode="r")
        self.roads = _load("roads.json")
        self.buildings = _load("buildings.json")
        self.areas = _load("areas.json")
        self.osm_trees = _load("osm_trees.json")
        self.veg = json.loads(fetchcity.fetch_vegetation_city().read_text())["features"]
        street = json.loads(fetchcity.fetch_street_trees_city().read_text())
        self.street = [r for r in street if "latitude" in r and "longitude" in r]
        self.street_xz = np.column_stack(self.proj.to_local([float(r["longitude"]) for r in self.street],
                                                            [float(r["latitude"]) for r in self.street]))
        self.b_tree = STRtree([Polygon(b["footprint"]).buffer(0) for b in self.buildings])
        self.a_tree = STRtree([Polygon(a["polygon"], a.get("holes", [])).buffer(0) for a in self.areas])
        self.r_tree = STRtree([_road_line(r) for r in self.roads])
        self.v_tree = STRtree([shape(f["geometry"]) for f in self.veg])

    def region(self, g):
        """Everything inside the region grid g (plus what reaches into it)."""
        rect = box(g.x0, g.z0, g.x1, g.z1)
        blds = [self.buildings[i] for i in self.b_tree.query(rect, predicate="intersects")]
        areas = [self.areas[i] for i in self.a_tree.query(rect, predicate="intersects")]
        roads = [self.roads[i] for i in self.r_tree.query(rect, predicate="intersects")]
        x, z = self.street_xz[:, 0], self.street_xz[:, 1]
        m = (x >= g.x0) & (x <= g.x1) & (z >= g.z0) & (z <= g.z1)
        street = [self.street[i] for i in np.flatnonzero(m)]
        otrees = [t for t in self.osm_trees if g.x0 <= t["x"] <= g.x1 and g.z0 <= t["z"] <= g.z1]
        lon, lat = self.proj.to_lonlat(np.array([g.x0, g.x1]), np.array([g.z0, g.z1]))
        env = box(min(lon), min(lat), max(lon), max(lat))
        veg = [self.veg[i] for i in self.v_tree.query(env, predicate="intersects")]
        return blds, areas, roads, street, otrees, veg


def _road_line(r):
    p = np.array(r["points"])
    return LineString(p[:, [0, 2]])


def tile_part(w: World, tx: int, tz: int) -> dict:
    """Trees, ground cover and OSM-only roof heights of one tile."""
    g = cityplan.region_grid(tx, tz)
    k = int(round(cityplan.MARGIN_M / geo_spacing()))
    raw = citytile.region_slice(w.raw, w.g_city, g, HEIGHT_FLOOR_M)
    if raw[k: k + 257, k: k + 257].max() <= 0.3:
        return {"cover": np.full((513, 513), 9, np.uint8), "trees": [], "roofs": {}, "blank_land_share": 0.0}
    blds, areas, roads, street, otrees, veg = w.region(g)
    for r in roads:
        r["xz"] = [(p[0], p[2]) for p in r["points"]]
    box_3857 = _box_3857(g)
    mosaic = naip.Mosaic(fetch.fetch_naip(workers=2, box=box_3857, index_name=f"naip_{tx}_{tz}.json",
                                          want=_land_wanted(w.raw, w.g_city, w.proj)))
    g1 = trees_mod.grid_1m(g)
    X1, Z1 = g1.cell_xz()
    bands = mosaic.sample(w.proj, X1, Z1)
    land = g.sample(raw, X1, Z1) > build.WATER_LEVEL_M
    blank = float((land & (bands.max(axis=-1) == 0)).sum() / max(land.sum(), 1))
    ndvi_1m = naip.ndvi(bands)
    veg_geo = {"features": veg}
    tree_list, names, hag = trees_mod.build(g, w.proj, blds, otrees, veg_geo, street, ndvi_1m, lidar_box=box_3857)
    _, cov = build.build_cover(g, raw, w.proj, areas, veg_geo, hag, ndvi_1m, bands[..., :3], mosaic, roads, blds)
    ox, oz = cityplan.SCHEME.origin(tx, tz)
    r = ept.rasters(g1, w.proj, box=box_3857)
    inside_osm = [b for b in blds if b["source"] == "osm" and not b.get("height_known", True)
                  and cityplan.SCHEME.tile_of(*_rep(b)) == (tx, tz)]
    citytile.roof_heights(g1, r["top"], canopy.fill_nearest(r["ground"]), inside_osm)
    return {"cover": cov[2 * k: 2 * k + 513, 2 * k: 2 * k + 513].astype(np.uint8),
            "trees": citytile.tree_rows(tree_list, names, (ox, oz)),
            "roofs": {b["id"]: b["height_m"] for b in inside_osm}, "blank_land_share": blank}


def geo_spacing() -> float:
    return tiles.SPACING_M


def _rep(b):
    p = Polygon(b["footprint"]).representative_point()
    return p.x, p.y


_WORLD = None


def _work(tile):
    global _WORLD
    tx, tz = tile
    path = PARTS / f"{tx}_{tz}.npz"
    if path.exists():
        return tile, "cached", 0.0
    if _WORLD is None:
        _WORLD = World()
    t = time.time()
    try:
        part = tile_part(_WORLD, tx, tz)
    except Exception as ex:                       # noqa: BLE001 - one bad tile must not stop the others
        import traceback
        (PARTS / f"{tx}_{tz}.error").write_text(traceback.format_exc())
        return tile, f"FAILED {ex!r}", time.time() - t
    tmp = PARTS / f"{tx}_{tz}.tmp.npz"
    np.savez_compressed(tmp, cover=part["cover"], trees=json.dumps(part["trees"]), roofs=json.dumps(part["roofs"]),
                        blank=part["blank_land_share"])
    tmp.rename(path)
    (PARTS / f"{tx}_{tz}.error").unlink(missing_ok=True)
    return tile, "ok", time.time() - t


def stage_tiles(procs: int = 4, only: list | None = None, shard: tuple | None = None) -> None:
    from multiprocessing import Pool
    t0 = time.time()
    PARTS.mkdir(parents=True, exist_ok=True)
    work = land_tiles() if only is None else only
    if shard:
        work = work[shard[0]::shard[1]]
    print(f"{len(work)} tiles, {procs} processes", flush=True)
    with Pool(procs) as pool:
        for i, (tile, status, secs) in enumerate(pool.imap_unordered(_work, work)):
            print(f"[{i + 1}/{len(work)}] {tile} {status} {secs:.0f}s", flush=True)
    _timed("tiles", t0)


# ---------------------------------------------------------------- assemble
def stage_assemble(out: Path = OUT, partial: bool = False) -> dict:
    t0 = time.time()
    scheme = cityplan.SCHEME
    work = land_tiles()
    flat = np.load(WORK / "flat.npy")
    parts = {t: np.load(PARTS / f"{t[0]}_{t[1]}.npz") for t in work if (PARTS / f"{t[0]}_{t[1]}.npz").exists()}
    missing = [t for t in work if t not in parts]
    if missing and not partial:
        raise SystemExit(f"{len(missing)} tiles have no part yet, e.g. {missing[:5]}: run `tiles` first")
    cover = np.zeros((scheme.rows * tiles.COVER_PER + 1, scheme.cols * tiles.COVER_PER + 1), np.uint8)
    cover[...] = 9                                  # tiles that are left out are open water
    rows, roofs, blank = [], {}, {}
    for t in work:                                  # row order: a shared edge keeps the later tile's cells, both agree
        if t not in parts:
            continue
        z = parts[t]
        cover[t[1] * 512: t[1] * 512 + 513, t[0] * 512: t[0] * 512 + 513] = z["cover"]
        rows += json.loads(str(z["trees"]))
        roofs.update(json.loads(str(z["roofs"])))
        blank[t] = float(z["blank"])
    table, tree_rows = citytile.global_trees(rows)
    meta = _write_city(out, flat, cover, table, tree_rows, roofs)
    build = json.loads((out / "report" / "build.json").read_text())
    build.update(blank_land_share_max=max(blank.values(), default=0.0), missing_parts=len(missing), tiles=len(work))
    (out / "report" / "build.json").write_text(json.dumps(build, indent=1))
    _timed("assemble", t0)
    return meta


def stage_refresh(src: Path, out: Path) -> dict:
    """Rebuild a city whose roads, terrain cuts and buildings changed from the finished place `src`: its cover, trees
    and roof heights are kept (they do not depend on the change); heights, roads, buildings and far/ come from the
    work store (a fresh `world` run)."""
    t0 = time.time()
    scheme = cityplan.SCHEME
    cover, table, tree_rows, roofs = citytile.read_built(src, scheme)
    meta = _write_city(out, np.load(WORK / "flat.npy"), cover, table, tree_rows, roofs)
    _timed("refresh", t0)
    return meta


def _write_city(out: Path, flat, cover, table, tree_rows, roofs) -> dict:
    buildings, _ = footprints.drop_not_buildings(_load("buildings.json"))  # a work store built before the list
    for b in buildings:
        if b["id"] in roofs:
            b["height_m"] = roofs[b["id"]]
    settled = tiles.settle_on_bay(buildings)
    roads, _ = ramps.drop_garage_ramps(_load("roads.json"), buildings)  # a work store built before the rule
    stats = json.loads((WORK / "world_stats.json").read_text())
    stats["buildings_raised_from_bay_floor"] = settled
    today = dt.date.today().isoformat()
    proj = cityplan.proj()
    meta_extra = {
        "origin_lat": proj.lat0, "origin_lon": proj.lon0, "generated": today, "sources": SOURCES(today, stats),
        "notes": [
            "x east, z south (north is -z), y up; row 0 of height.bin is the north edge, col 0 the west edge.",
            f"heights below {HEIGHT_FLOOR_M} m (bay floor) are clamped to {HEIGHT_FLOOR_M} m; tiles of open water are left out.",
            "cover codes: 0 plain 1 lawn 2 grass 3 scrub 4 forest floor 5 sand 6 paved 7 wetland 8 bare 9 water.",
            "buildings: DataSF footprints with lidar-derived heights (2010 collection) joined to the Assessor's year built, "
            "stories and use; OSM buildings the footprints do not cover are added with their tagged height or the 2023 lidar's.",
        ],
    }
    meta = tiles.write_place(out, cityplan.SCHEME, flat, cover, roads, buildings, tree_rows, table, meta_extra)
    (out / "report").mkdir(exist_ok=True)
    (out / "report" / "structures.json").write_text((WORK / "structures.json").read_text())
    (out / "report" / "build.json").write_text(json.dumps({"world": stats}, indent=1))
    return meta


def SOURCES(today: str, stats: dict) -> list:
    return [
        {"name": "USGS 3DEP elevation (ImageServer)", "license": "public domain", "credit": "U.S. Geological Survey", "fetched": today},
        {"name": "OpenStreetMap via Overpass", "license": "ODbL 1.0", "credit": "(c) OpenStreetMap contributors",
         "fetched": today, "osm_base": stats.get("osm_base", "")},
        {"name": f"USGS 3DEP lidar point cloud {ept.COLLECTION} (Entwine, AWS usgs-lidar-public)", "license": "public domain",
         "credit": "U.S. Geological Survey", "fetched": today},
        {"name": "San Francisco Street Tree List (DataSF tkzw-k3nq)", "license": "PDDL 1.0", "credit": "San Francisco Public Works", "fetched": today},
        {"name": "San Francisco Building Footprints (DataSF ynuv-fyni)", "license": "PDDL 1.0", "credit": "City and County of San Francisco", "fetched": today},
        {"name": "Assessor Historical Secured Property Tax Rolls (DataSF wv5m-vpq2)", "license": "PDDL 1.0", "credit": "San Francisco Assessor-Recorder", "fetched": today},
        {"name": "San Mateo County and San Francisco Fine Scale Vegetation Map (2018)", "license": "CC BY 4.0",
         "credit": "Golden Gate National Parks Conservancy, National Park Service, Tukman Geospatial, Aerial Information Systems (CDFW BIOS ds3021)", "fetched": today},
        {"name": "USDA NAIP via USGS USGSNAIPPlus ImageServer (cover classification only)", "license": "public domain",
         "credit": "USDA Farm Service Agency, U.S. Geological Survey", "fetched": today},
    ]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", choices=["world", "naip", "tiles", "assemble", "refresh", "exclude"])
    ap.add_argument("--procs", type=int, default=4)
    ap.add_argument("--only", help="comma-separated tiles, e.g. 5_1,5_2")
    ap.add_argument("--shard", help="i/N")
    ap.add_argument("--out", type=Path, default=OUT)
    ap.add_argument("--src", type=Path, default=OUT, help="refresh: the finished place whose cover and trees are kept")
    ap.add_argument("--partial", action="store_true", help="assemble without every tile's trees and cover (for a look)")
    a = ap.parse_args()
    only = [tuple(map(int, t.split("_"))) for t in a.only.split(",")] if a.only else None
    shard = tuple(map(int, a.shard.split("/"))) if a.shard else None
    if a.stage == "world":
        stage_world()
    elif a.stage == "naip":
        stage_naip()
    elif a.stage == "tiles":
        stage_tiles(a.procs, only, shard)
    elif a.stage == "refresh":
        stage_refresh(a.src, a.out)
    elif a.stage == "exclude":
        print("dropped", tiles.drop_not_buildings_from_place(a.out), tiles.drop_garage_ramps_from_place(a.out))
        print("redecked", tiles.redeck_from_place(a.out, published_decks.GoldenGateDeck(cityplan.proj())))
    else:
        stage_assemble(a.out, a.partial)


if __name__ == "__main__":
    main()
