import numpy as np

from ingest import cover


def _px(ndvi, rgb, h=0.0, floor=False, shore=True):
    a = lambda v: np.array([[v]], float)
    return int(cover.measured(a(ndvi), np.array([[rgb]], float), a(h), np.array([[floor]]), np.array([[shore]]))[0, 0])


def test_measured_cover_reads_green_dry_hard_and_canopy():
    # values as the NAIP service renders them here (its NDVI runs low: lawns and canopy 0.25 to 0.37)
    assert _px(0.32, (90, 110, 85)) == cover.LAWN            # irrigated green
    assert _px(0.23, (120, 115, 100)) == cover.GRASS         # greenish meadow
    assert _px(0.09, (142, 132, 116)) == cover.GRASS         # summer-dry grass (Crissy airfield): warm tan
    assert _px(0.30, (70, 90, 70), h=1.5) == cover.SCRUB     # green and shrub-high
    assert _px(-0.03, (165, 157, 150)) == cover.SAND         # bright, warm, nothing growing, by the shore
    assert _px(-0.03, (170, 150, 140), shore=False) == cover.BARE   # warm and pale away from the beach: bare earth
    assert _px(-0.03, (165, 160, 158), shore=False) == cover.PAVED  # pale concrete away from the beach
    assert _px(-0.06, (135, 145, 150)) == cover.PAVED        # gray-blue hard surface
    assert _px(0.30, (60, 80, 70), h=20.0, floor=True) == cover.WOOD


def test_ambiguous_pixels_stay_plain():
    assert _px(0.12, (120, 120, 125)) == cover.PLAIN         # faint green, not warm
    assert _px(0.0, (60, 60, 58)) == cover.PLAIN             # deep shadow


def test_forest_floor_only_under_closed_canopy():
    canopy = np.zeros((60, 60))
    canopy[5:25, 5:25] = 15.0       # a 400 m2 grove
    canopy[40:44, 40:44] = 12.0     # one lawn tree, 16 m2
    f = cover.forest_floor(canopy)
    assert f[10, 10] and not f[42, 42] and not f[30, 30]


def test_layers_osm_over_measured_over_stand_and_wood_only_fills_gaps():
    stand = np.array([[cover.GRASS, cover.SCRUB, cover.PLAIN, cover.PLAIN]], np.uint8)
    meas = np.array([[cover.PLAIN, cover.LAWN, cover.PLAIN, cover.GRASS]], np.uint8)
    lawn = np.array([[False, False, False, True]])
    wood = np.array([[True, True, True, True]])
    water = np.array([[False, False, False, False]])
    out = cover.combine(stand, meas, [("wood", wood), ("lawn", lawn)], water, np.zeros((1, 4), bool))
    assert out.tolist() == [[cover.GRASS, cover.SCRUB, cover.WOOD, cover.LAWN]]


def test_the_stand_says_what_a_green_patch_is():
    # the image only says "green and low"; a mapped scrub or grassland stand says which
    stand = np.array([[cover.SCRUB, cover.GRASS, cover.PLAIN]], np.uint8)
    meas = np.array([[cover.LAWN, cover.LAWN, cover.LAWN]], np.uint8)
    none = np.zeros((1, 3), bool)
    out = cover.combine(stand, meas, [], none, none)
    assert out.tolist() == [[cover.SCRUB, cover.GRASS, cover.LAWN]]


def test_an_osm_lawn_the_image_shows_dry_is_summer_dry_grass():
    z = np.zeros((1, 2), np.uint8)
    lawn = np.ones((1, 2), bool)
    dry = np.array([[True, False]])
    out = cover.combine(z, z, [("lawn", lawn)], np.zeros((1, 2), bool), dry)
    assert out.tolist() == [[cover.GRASS, cover.LAWN]]


def test_water_wins():
    z = np.zeros((1, 1), np.uint8)
    assert cover.combine(z, z, [("sand", np.ones((1, 1), bool))], np.ones((1, 1), bool), np.zeros((1, 1), bool))[0, 0] == cover.WATER


def test_stand_classes_name_ground_cover():
    assert cover.stand_code("Californian Annual & Perennial Grassland Mapping Unit") == cover.GRASS
    assert cover.stand_code("Baccharis pilularis Alliance") == cover.SCRUB
    assert cover.stand_code("Sarcocornia pacifica (Salicornia depressa) Alliance") == cover.WETLAND
    assert cover.stand_code("Developed") == cover.PLAIN
    assert cover.stand_code("Hesperocyparis macrocarpa Ruderal Provisional Semi-Natural Association") == cover.PLAIN


def test_open_water_is_dark_in_the_near_infrared():
    nd = np.array([[-0.25, -0.12, -0.05, 0.3]])
    nir = np.array([[47.0, 60.0, 110.0, 160.0]])
    assert cover.open_water(nd, nir).tolist() == [[True, True, False, False]]


def test_specks_under_the_minimum_patch_join_their_surroundings_but_locked_cells_stay():
    codes = np.full((20, 20), cover.GRASS, np.uint8)
    codes[5:7, 5:7] = cover.PAVED        # 4 cells: a speck
    codes[12:14, 12:14] = cover.PAVED    # the same, but from an OSM polygon
    codes[0:10, 15:20] = cover.LAWN      # 50 cells: a real patch
    locked = np.zeros(codes.shape, bool)
    locked[12:14, 12:14] = True
    out = cover.clean(codes, locked, min_cells=20)
    assert out[5, 5] == cover.GRASS and out[12, 12] == cover.PAVED and out[3, 17] == cover.LAWN


def test_image_paving_survives_only_by_a_road_or_building_or_as_a_large_compact_patch():
    codes = np.full((40, 40), cover.GRASS, np.uint8)
    codes[2:5, 2:12] = cover.PAVED       # 30 cells beside a road
    codes[20:23, 2:12] = cover.PAVED     # 30 cells out in the field
    codes[25:38, 20:38] = cover.BARE     # a big compact bare patch
    codes[10, 15:39] = cover.PAVED       # a long thin smear, not near anything
    context = np.zeros(codes.shape, bool)
    context[0:2, :] = True               # the road runs along the top
    out = cover.hard_in_context(codes, np.zeros(codes.shape, bool), context, min_cells=100)
    assert out[3, 5] == cover.PAVED
    assert out[21, 5] == cover.GRASS
    assert out[30, 30] == cover.BARE
    assert out[10, 30] == cover.GRASS


def test_dense_city_blocks_are_one_calm_ground():
    codes = np.full((40, 40), cover.GRASS, np.uint8)
    codes[::3, ::2] = cover.PAVED        # speckle
    roofs = np.zeros(codes.shape, bool)
    roofs[:, :20] = np.tile([True, True, False, False], 5)   # rows of houses on the west half
    locked = np.zeros(codes.shape, bool)
    locked[30:35, 2:6] = True            # an OSM-mapped garden keeps its class
    codes[30:35, 2:6] = cover.LAWN
    codes[roofs] = cover.PAVED                # roofs read gray; the yards between are long thin strips
    codes[25:30, 6:18] = cover.LAWN           # a real lawn between buildings (5 x 12 cells): a park
    codes[12:25, 8:10] = cover.LAWN           # a thin strip of back yards running into it
    out = cover.calm_city(codes, locked, roofs, radius_cells=4, park_cells=2)
    assert (out[5:12, 2:16] == cover.PLAIN).all()
    assert out[32, 3] == cover.LAWN
    assert out[27, 10] == cover.LAWN
    assert out[18, 8] == cover.PLAIN
    assert out[20, 35] in (cover.GRASS, cover.PAVED)
