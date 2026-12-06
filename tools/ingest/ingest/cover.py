"""Ground cover, one byte per 3 m height-grid node (data/<place>/cover.bin), from data only.

Layers, later over earlier:
  1. the fine-scale vegetation map (2018) stand class, where it names a ground cover;
  2. measured: lidar canopy and the NAIP image, where they are unambiguous (closed canopy is forest
     floor; green and low is grass or lawn, green and shrub-high is scrub; bright and warm with no
     green is sand by the shore, earth or concrete inland, dark and gray is paving; a scrub or
     grassland stand keeps its class where the image only says green);
  3. OSM areas in osm.AREA_PAINT_ORDER (an OSM wood only where nothing else said anything; an OSM
     lawn the image shows summer-dry is grass);
  4. water from the DEM.
Anything still unclassified stays PLAIN: the game draws it as plain neutral ground."""
from __future__ import annotations

import numpy as np
from scipy import ndimage

PLAIN, LAWN, GRASS, SCRUB, WOOD, SAND, PAVED, WETLAND, BARE, WATER = range(10)
AREA_CODE = {"lawn": LAWN, "grass": GRASS, "scrub": SCRUB, "wood": WOOD, "sand": SAND, "paved": PAVED,
             "parking": PAVED, "wetland": WETLAND, "bare": BARE, "water": WATER}
STAND_CODE = [  # vegetation-map class prefix -> cover
    ("Californian Annual & Perennial Grassland", GRASS), ("Baccharis pilularis", SCRUB),
    ("Mesic Coastal Scrub", SCRUB), ("Non-native Shrub", SCRUB), ("Shrub Fragment", SCRUB),
    ("Gaultheria shallon", SCRUB), ("Artemisia pycnocephala", SCRUB), ("Lupinus", SCRUB),
    ("Ceanothus", SCRUB), ("Mesembryanthemum", SCRUB),
    ("Arid West Freshwater Emergent Marsh", WETLAND), ("Sarcocornia pacifica", WETLAND),
    ("Mudflat", WETLAND), ("Barren and Sparsely Vegetated", BARE), ("Californian Cliff, Scree", BARE),
]

TREE_M = 3.0
SHRUB_M = 0.7
CLOSED_CANOPY_M2 = 200.0   # canopy patches at least this big have a forest floor under them
# Calibrated on the NAIP 2023 service image against OSM-mapped areas inside the box (its NDVI runs
# lower than raw NAIP: canopy and lawns sit at 0.25 to 0.37, roads and roofs below 0.02).
NDVI_GREEN = 0.20
NDVI_LAWN = 0.27
NDVI_BARE = 0.04
NDVI_MARSH = 0.1      # in tidal wetland, greener than this is marsh, less is mud flat


def stand_code(map_class: str | None) -> int:
    for prefix, code in STAND_CODE:
        if map_class and map_class.startswith(prefix):
            return code
    return PLAIN


def forest_floor(canopy_1m: np.ndarray, cell_m: float = 1.0) -> np.ndarray:
    """Cells under closed canopy: connected patches of trees of at least CLOSED_CANOPY_M2."""
    trees = canopy_1m >= TREE_M
    lab, n = ndimage.label(trees)
    if n == 0:
        return trees
    area = ndimage.sum(trees, lab, index=np.arange(n + 1)) * cell_m * cell_m
    return (area >= CLOSED_CANOPY_M2)[lab]


SHORE_DIST_M = 120.0   # pale bare ground this close to the water is beach sand
WARM_EARTH = 12.0      # red minus blue: pale ground warmer than this is earth, cooler is concrete


def dry_grass(ndvi, rgb, veg_h) -> np.ndarray:
    """Summer-dry grass: a little near-infrared, warm tan, low."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    bright = (r + g + b) / 3.0
    return ((ndvi >= NDVI_BARE) & (ndvi < NDVI_GREEN) & (veg_h < SHRUB_M) & (r - b >= WARM_EARTH)
            & (bright > 95) & (bright < 170))


def measured(ndvi, rgb, veg_h, floor, shore) -> np.ndarray:
    """Cover where the image and the canopy agree on something unambiguous; PLAIN elsewhere.
    ndvi (rows, cols), rgb (rows, cols, 3) 0..255, veg_h vegetation height (m), floor bool,
    shore bool (within SHORE_DIST_M of water)."""
    out = np.full(ndvi.shape, PLAIN, np.uint8)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    bright = (r + g + b) / 3.0
    warm = r - b
    green = ndvi >= NDVI_GREEN
    out[green & (veg_h < SHRUB_M) & (ndvi < NDVI_LAWN)] = GRASS
    out[green & (veg_h < SHRUB_M) & (ndvi >= NDVI_LAWN)] = LAWN
    out[green & (veg_h >= SHRUB_M)] = SCRUB
    out[dry_grass(ndvi, rgb, veg_h)] = GRASS
    hard = ndvi < NDVI_BARE
    light = hard & (bright >= 140) & (warm >= 3)
    out[light & shore] = SAND
    out[light & ~shore & (warm >= WARM_EARTH)] = BARE
    out[light & ~shore & (warm < WARM_EARTH)] = PAVED
    out[hard & (bright >= 70) & (bright < 180) & (warm < 0)] = PAVED
    out[floor] = WOOD
    return majority(out)


WATER_NIR = 70.0       # open water is dark in the near-infrared (the bay reads about 47, mud flats 80 to 110)
WATER_NDVI = -0.1


def open_water(ndvi, nir) -> np.ndarray:
    """Open water in the image: dark in the near-infrared and redder than green growth by far."""
    return (ndvi < WATER_NDVI) & (nir < WATER_NIR)


def _absorb(codes: np.ndarray, removed: np.ndarray) -> np.ndarray:
    """Removed cells take the code of the nearest cell that was not removed."""
    if not removed.any() or removed.all():
        return codes
    idx = ndimage.distance_transform_edt(removed, return_distances=False, return_indices=True)
    return codes[tuple(idx)]


def clean(codes: np.ndarray, locked: np.ndarray, min_cells: int) -> np.ndarray:
    """Patches of one code smaller than min_cells join their surroundings; locked cells (OSM
    polygons, water) never change and are never removed."""
    removed = np.zeros(codes.shape, bool)
    for k in range(WATER):
        lab, n = ndimage.label((codes == k) & ~locked, structure=np.ones((3, 3)))
        if n == 0:
            continue
        size = np.bincount(lab.ravel())
        small = size < min_cells
        small[0] = False
        removed |= small[lab]
    return _absorb(codes, removed)


def hard_in_context(codes, locked, context, min_cells, compact=0.5) -> np.ndarray:
    """Image-read paving and bare ground (not locked) survive where they touch `context` (a car road,
    parking or a building apron) or form a patch of at least min_cells filling `compact` of its
    bounding box; anything else is a misread and joins its surroundings."""
    removed = np.zeros(codes.shape, bool)
    near = ndimage.binary_dilation(context)
    for k in (PAVED, BARE):
        lab, n = ndimage.label((codes == k) & ~locked, structure=np.ones((3, 3)))
        if n == 0:
            continue
        keep = np.zeros(n + 1, bool)
        keep[np.unique(lab[near])] = True
        size = np.bincount(lab.ravel(), minlength=n + 1)
        for i, sl in enumerate(ndimage.find_objects(lab), start=1):
            box = (sl[0].stop - sl[0].start) * (sl[1].stop - sl[1].start)
            if size[i] >= min_cells and size[i] >= compact * box:
                keep[i] = True
        keep[0] = True
        removed |= ~keep[lab]
    return _absorb(codes, removed)


CITY_ROOF_SHARE = 0.25   # where roofs cover this share of the ground around, the yards are city ground


def calm_city(codes, locked, roofs, radius_cells, park_cells) -> np.ndarray:
    """In dense city blocks the gaps between houses (yards, sidewalks, light wells) read as one calm
    plain ground rather than speckle. A green patch with an interior at least 2 * park_cells + 1
    cells across (a park lawn, a wooded garden, not a strip of back yards), OSM-mapped areas and
    water keep their class."""
    share = ndimage.uniform_filter(roofs.astype(np.float32), size=2 * radius_cells + 1, mode="nearest")
    keep = locked | (codes == WATER)
    core = np.ones((2 * park_cells + 1,) * 2, bool)
    green = np.isin(codes, (LAWN, GRASS, SCRUB, WOOD))
    keep |= green & ndimage.binary_opening(green, core)   # the wide green parts, at their own shape
    out = codes.copy()
    out[(share >= CITY_ROOF_SHARE) & ~keep] = PLAIN
    return out


def majority(codes: np.ndarray, size: int = 3) -> np.ndarray:
    """Each cell takes the most common code in its size x size neighborhood (removes speckle)."""
    counts = np.stack([ndimage.uniform_filter((codes == k).astype(np.float32), size, mode="nearest")
                       for k in range(WATER + 1)])
    return counts.argmax(0).astype(np.uint8)


def combine(stand, meas, osm_layers, water, dry) -> np.ndarray:
    """stand, meas: code rasters (PLAIN = says nothing); osm_layers: [(kind, bool mask)] in paint
    order; water: bool; dry: bool, summer-dry grass in the image. Returns the final cover."""
    out = stand.copy()
    said = meas != PLAIN
    # the image says "green and low"; a scrub or grassland stand says which of those it is
    low_green = (meas == LAWN) | (meas == GRASS)
    said &= ~(low_green & (stand == SCRUB)) & ~((meas == LAWN) & (stand == GRASS))
    out[said] = meas[said]
    for kind, mask in osm_layers:
        code = AREA_CODE[kind]
        if kind == "wood":
            mask = mask & (out == PLAIN)
        out[mask] = code
        if kind == "lawn":
            out[mask & dry] = GRASS   # a mapped lawn that is brown in the image is not watered
    out[water] = WATER
    return out
