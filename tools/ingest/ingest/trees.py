"""Every tree in the game, from data: lidar-detected tops (height and crown measured), given species
by nearby street-tree or OSM records or by the vegetation-map stand, plus street trees from the
city inventory that the 2023 lidar did not see (planted since, or too small)."""
from __future__ import annotations

import numpy as np
import shapely
from scipy import ndimage
from scipy.spatial import cKDTree
from shapely.geometry import Polygon, shape

from . import canopy, ept, geo, species

CELL_M = 1.0
BUILDING_BUFFER_M = 2.0
NDVI_VEG = 0.12            # a canopy cell must be this green in NAIP (within MISREG_CELLS); see cover.py
MISREG_CELLS = 2           # tolerance for NAIP-to-lidar offset and crown lean
WATER_M = 0.3
MATCH_M = 3.5              # a record within this of a lidar top names that tree's species


def grid_1m(grid) -> geo.Grid:
    return geo.Grid(cols=int(round((grid.x1 - grid.x0) / CELL_M)) + 1, rows=int(round((grid.z1 - grid.z0) / CELL_M)) + 1,
                    spacing_m=CELL_M, x0=grid.x0, z0=grid.z0)


def rasterize_polygons(g, polys) -> np.ndarray:
    """Cells of grid g whose centers fall in any of the shapely polygons."""
    out = np.zeros((g.rows, g.cols), bool)
    for p in polys:
        x0, z0, x1, z1 = p.bounds
        c0, c1 = max(int(np.floor((x0 - g.x0) / g.spacing_m)), 0), min(int(np.ceil((x1 - g.x0) / g.spacing_m)), g.cols - 1)
        r0, r1 = max(int(np.floor((z0 - g.z0) / g.spacing_m)), 0), min(int(np.ceil((z1 - g.z0) / g.spacing_m)), g.rows - 1)
        if c1 < c0 or r1 < r0:
            continue
        cs, rs = np.meshgrid(np.arange(c0, c1 + 1), np.arange(r0, r1 + 1))
        out[rs, cs] |= shapely.contains_xy(p, g.x0 + cs * g.spacing_m, g.z0 + rs * g.spacing_m)
    return out


def canopy_height(g1, proj, buildings, ndvi_1m, lidar_box=None):
    """Vegetation height above the lidar ground (0 where there is none) and the cells excluded from
    it whatever the lidar says (roofs, water, nothing green), kept apart from mere lidar gaps."""
    r = ept.rasters(g1, proj, box=lidar_box)
    ground = ndimage.gaussian_filter(canopy.fill_nearest(r["ground"]), 1.0)
    hag = np.nan_to_num(r["top"] - ground, nan=0.0)
    hag[(hag < 0) | (hag > canopy.MAX_TREE_M)] = 0.0
    roofs = rasterize_polygons(g1, [Polygon(b["footprint"]).buffer(BUILDING_BUFFER_M) for b in buildings])
    green = ndimage.maximum_filter(ndvi_1m, size=2 * MISREG_CELLS + 1) >= NDVI_VEG
    excluded = roofs | ~green | (ground <= WATER_M)
    hag[excluded] = 0.0
    return hag.astype(np.float32), excluded


def stand_lookup(veg_geojson: dict, proj):
    polys, kinds = [], []
    for f in veg_geojson["features"]:
        k = species.kind_of_stand(f["properties"].get("MAP_CLASS_"))
        geom = shape(f["geometry"])
        for part in getattr(geom, "geoms", [geom]):
            ring = lambda r: np.c_[proj.to_local(*np.array(r.coords).T)]
            polys.append(Polygon(ring(part.exterior), [ring(h) for h in part.interiors]).buffer(0))
            kinds.append(k)
    return polys, kinds


def street_records(rows, proj) -> list[dict]:
    out = []
    for r in rows:
        if r.get("planttype", "").lower() != "tree" or "latitude" not in r:
            continue
        kind = species.kind_of_species(r.get("species"))
        if kind is None:
            continue
        (x,), (z,) = proj.to_local([float(r["longitude"])], [float(r["latitude"])])
        dbh = float(r["mapdbh"]) if str(r.get("mapdbh", "")).replace(".", "", 1).isdigit() else 0.0
        out.append({"x": float(x), "z": float(z), "species": r["species"].split("::")[0].strip(), "kind": kind,
                    "dbh_in": dbh, "private": r.get("legalstatus", "") == "Private"})
    return out


def osm_records(osm_trees) -> list[dict]:
    out = []
    for t in osm_trees:
        name = t.get("species") or t.get("genus")
        kind = species.kind_of_species(name) if name else None
        if kind is None and t.get("leaf_type") == "needleleaved":
            kind = "pine"
        if kind is not None:
            out.append({"x": t["x"], "z": t["z"], "species": name or "needleleaved", "kind": kind})
    return out


def match_records(tops_xz, recs_xz, radius) -> dict[int, int]:
    """Top index -> record index: every pair within `radius`, assigned nearest first, one to one
    (ties go to the lower top, then the lower record)."""
    pairs = cKDTree(recs_xz).query_ball_point(tops_xz, radius)
    cand = sorted((float(np.hypot(*(tops_xz[t] - recs_xz[r]))), t, r) for t, rs in enumerate(pairs) for r in rs)
    out, used = {}, set()
    for _, t, r in cand:
        if t not in out and r not in used:
            out[t] = r
            used.add(r)
    return out


def outside_buildings(records, roofs) -> list[dict]:
    """Records not more than a meter inside any footprint (an inventory point in a roof is misplaced)."""
    if not records or not roofs:
        return list(records)
    inner = shapely.STRtree([r.buffer(-1.0) for r in roofs])
    hit = set(inner.query(shapely.points([(r["x"], r["z"]) for r in records]), predicate="within")[0].tolist())
    return [r for i, r in enumerate(records) if i not in hit]


def small_tree_size(dbh_in: float) -> tuple[float, float]:
    """Height and crown of a street tree the lidar did not see, from its trunk diameter (inches):
    a simple allometric estimate, capped low because a tree the lidar missed is a small or new one."""
    h = float(np.clip(3.0 + 0.4 * dbh_in, 3.0, 9.0))
    return h, round(0.6 * h, 1)


def build(grid, proj, buildings, osm_trees, veg_geojson, street_rows, ndvi_1m, lidar_box=None):
    g1 = grid_1m(grid)
    hag, excluded = canopy_height(g1, proj, buildings, ndvi_1m, lidar_box)
    tops = canopy.detect_trees(hag, CELL_M, excluded)
    xs = np.array([g1.x0 + t["col"] * CELL_M for t in tops])
    zs = np.array([g1.z0 + t["row"] * CELL_M for t in tops])
    polys, stand_kinds = stand_lookup(veg_geojson, proj)
    stand = [None] * len(tops)
    tree_idx = shapely.STRtree(polys)
    if len(tops):
        hit_t, hit_p = tree_idx.query(shapely.points(xs, zs), predicate="within")
        for ti, pi in zip(hit_t, hit_p):
            stand[ti] = (stand_kinds[pi], True)
    footprints = [Polygon(b["footprint"]).buffer(0) for b in buildings]
    street = outside_buildings(street_records(street_rows, proj), footprints)
    mapped = osm_records(osm_trees)
    records = [dict(r, source="sf_street_tree") for r in street] + [dict(r, source="osm_tree") for r in mapped]
    species_names: list[str] = []
    out = []
    named = match_records(np.c_[xs, zs], np.array([[r["x"], r["z"]] for r in records]), MATCH_M) \
        if records and len(tops) else {}
    claimed = set(named.values())
    for i, t in enumerate(tops):
        h, crown = round(t["height_m"], 1), round(t["crown_m"], 1)
        if i in named:
            rec = records[named[i]]
            kind, src, name = rec["kind"], f"lidar+{rec['source']}", rec["species"]
        elif stand[i] is not None and stand[i][0] is not None:
            kind, src, name = stand[i][0], "lidar+vegmap", None
        else:
            kind, src, name = species.shape_kind(h, crown), "lidar+shape", None
            if stand[i] is None and h < 18.0:   # city yards outside the mapped parkland: a broadleaf
                kind = "street"
        out.append(_tree(xs[i], zs[i], h, crown, kind, src, name, species_names))
    if records:
        top_xz = cKDTree(np.c_[xs, zs]) if len(tops) else None
        for k, rec in enumerate(records):
            if k in claimed or rec["source"] != "sf_street_tree" or rec["private"]:
                continue
            if top_xz is not None and top_xz.query([rec["x"], rec["z"]], distance_upper_bound=MATCH_M)[0] < np.inf:
                continue   # under or beside a lidar crown already placed
            h, crown = small_tree_size(rec["dbh_in"])
            out.append(_tree(rec["x"], rec["z"], h, crown, rec["kind"], "sf_street_tree", rec["species"], species_names))
    return out, species_names, hag


def _tree(x, z, h, crown, kind, source, name, names):
    if name is not None and name not in names:
        names.append(name)
    return {"x": round(float(x), 2), "z": round(float(z), 2), "height_m": float(h), "crown_m": float(crown),
            "kind": kind, "source": source, "species": names.index(name) if name is not None else -1}


def to_json(trees, names) -> dict:
    """Compact columns: kinds and sources as small tables, one row per tree."""
    kinds = species.KINDS
    sources = sorted({t["source"] for t in trees})
    return {"kinds": kinds, "sources": sources, "species": names,
            "columns": ["x", "z", "height_m", "crown_m", "kind", "source", "species"],
            "trees": [[t["x"], t["z"], t["height_m"], t["crown_m"], kinds.index(t["kind"]), sources.index(t["source"]),
                       t["species"]] for t in trees]}
