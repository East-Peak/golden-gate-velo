import numpy as np

from ingest import geo


def test_projection_round_trip_under_5cm_over_box():
    lat0, lon0 = geo.box_center()
    p = geo.LocalProjection(lat0, lon0)
    lons = np.linspace(geo.WEST, geo.EAST, 25)
    lats = np.linspace(geo.SOUTH, geo.NORTH, 25)
    LON, LAT = np.meshgrid(lons, lats)
    x, z = p.to_local(LON, LAT)
    lon2, lat2 = p.to_lonlat(x, z)
    x2, z2 = p.to_local(lon2, lat2)
    assert np.max(np.hypot(x - x2, z - z2)) < 0.05


def test_north_is_negative_z_and_east_is_positive_x():
    lat0, lon0 = geo.box_center()
    p = geo.LocalProjection(lat0, lon0)
    x, z = p.to_local(lon0, lat0)
    assert abs(x) < 1e-6 and abs(z) < 1e-6
    x, z = p.to_local(lon0, lat0 + 0.001)
    assert z < -100 and abs(x) < 1e-3
    x, z = p.to_local(lon0 + 0.001, lat0)
    assert x > 80 and abs(z) < 1e-3


def test_box_reaches_marina_green_and_is_about_4p9_by_2p8_km():
    assert geo.EAST <= -122.431
    p = geo.LocalProjection(*geo.box_center())
    g = geo.grid_for_box(p)
    assert 4800 < (g.cols - 1) * g.spacing_m < 5000
    assert 2700 < (g.rows - 1) * g.spacing_m < 2900


def test_origin_and_grid_corner_stay_where_the_first_build_put_them():
    # the box grew east; nothing already placed may move, so the grid only gains columns
    lat0, lon0 = geo.box_center()
    assert lat0 == 37.799499999999995 and lon0 == -122.466
    g = geo.grid_for_box(geo.LocalProjection(lat0, lon0))
    assert (g.x0, g.z0, g.rows) == (-1851.0, -1389.0, 927)


def test_grid_covers_box():
    p = geo.LocalProjection(*geo.box_center())
    g = geo.grid_for_box(p)
    x, z = p.to_local([geo.WEST, geo.EAST, geo.WEST, geo.EAST], [geo.SOUTH, geo.NORTH, geo.NORTH, geo.SOUTH])
    assert g.x0 <= x.min() and g.x1 >= x.max()
    assert g.z0 <= z.min() and g.z1 >= z.max()


def test_grid_orientation_row0_is_north_edge_col0_is_west_edge():
    g = geo.Grid(cols=5, rows=4, spacing_m=3.0, x0=-6.0, z0=-4.5)
    X, Z = g.cell_xz()
    assert X.shape == (4, 5)
    assert X[0, 0] == -6.0 and Z[0, 0] == -4.5          # row 0, col 0 = (west, north)
    assert X[0, 1] - X[0, 0] == 3.0                     # cols advance east (+x)
    assert Z[1, 0] - Z[0, 0] == 3.0                     # rows advance south (+z)
    assert Z[0, 0] < Z[-1, 0]                           # north is -z


def test_bilinear_sample_reproduces_a_plane():
    g = geo.Grid(cols=6, rows=5, spacing_m=3.0, x0=-7.5, z0=-6.0)
    X, Z = g.cell_xz()
    h = 0.1 * X - 0.05 * Z + 2.0
    xs, zs = np.array([-3.3, 0.0, 4.4]), np.array([-2.2, 1.7, 5.0])
    assert np.allclose(g.sample(h, xs, zs), 0.1 * xs - 0.05 * zs + 2.0, atol=1e-9)
    r, c = g.index_of(g.x0 + 2 * 3.0, g.z0 + 1 * 3.0)
    assert (r, c) == (1.0, 2.0)
