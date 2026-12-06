import numpy as np

from ingest import cover


def _px(ndvi, rgb, h=0.0, floor=False, elev=2.0):
    a = lambda v: np.array([[v]], float)
    return int(cover.measured(a(ndvi), np.array([[rgb]], float), a(h), np.array([[floor]]), a(elev))[0, 0])


def test_measured_cover_reads_green_dry_hard_and_canopy():
    # values as the NAIP service renders them here (its NDVI runs low: lawns and canopy 0.25 to 0.37)
    assert _px(0.32, (90, 110, 85)) == cover.LAWN            # irrigated green
    assert _px(0.23, (120, 115, 100)) == cover.GRASS         # greenish meadow
    assert _px(0.09, (142, 132, 116)) == cover.GRASS         # summer-dry grass (Crissy airfield): warm tan
    assert _px(0.30, (70, 90, 70), h=1.5) == cover.SCRUB     # green and shrub-high
    assert _px(-0.03, (165, 157, 150)) == cover.SAND         # bright, warm, nothing growing, by the shore
    assert _px(-0.03, (165, 157, 150), elev=40.0) == cover.BARE   # the same up on the hill is bare earth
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
    out = cover.combine(stand, meas, [("wood", wood), ("lawn", lawn)], water)
    assert out.tolist() == [[cover.GRASS, cover.LAWN, cover.WOOD, cover.LAWN]]


def test_water_wins():
    z = np.zeros((1, 1), np.uint8)
    assert cover.combine(z, z, [("sand", np.ones((1, 1), bool))], np.ones((1, 1), bool))[0, 0] == cover.WATER


def test_stand_classes_name_ground_cover():
    assert cover.stand_code("Californian Annual & Perennial Grassland Mapping Unit") == cover.GRASS
    assert cover.stand_code("Baccharis pilularis Alliance") == cover.SCRUB
    assert cover.stand_code("Sarcocornia pacifica (Salicornia depressa) Alliance") == cover.WETLAND
    assert cover.stand_code("Developed") == cover.PLAIN
    assert cover.stand_code("Hesperocyparis macrocarpa Ruderal Provisional Semi-Natural Association") == cover.PLAIN
