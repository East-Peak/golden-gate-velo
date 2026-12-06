import pytest

from ingest import cityplan, geo, tiles


def test_scheme_matches_the_fixture_grid_corner():
    s = cityplan.SCHEME
    assert (s.x0, s.z0) == (-4923.0, -2157.0)
    assert s.origin(4, 1) == (-1851.0, -1389.0)          # the Presidio grid's corner (data/tiletest)
    assert cityplan.ORIGIN == (37.799499999999995, -122.466)


def test_scheme_covers_the_city_bounds_with_a_tile_to_spare_nowhere_short():
    proj = geo.LocalProjection(*cityplan.ORIGIN)
    s = cityplan.SCHEME
    for lon, lat in [(cityplan.WEST, cityplan.SOUTH), (cityplan.EAST, cityplan.NORTH),
                     (cityplan.WEST, cityplan.NORTH), (cityplan.EAST, cityplan.SOUTH)]:
        x, z = proj.to_local(lon, lat)
        tx, tz = s.tile_of(float(x), float(z))
        assert 0 <= tx < s.cols and 0 <= tz < s.rows, (lon, lat, tx, tz)


def test_osm_chunks_tile_the_bounds_without_gaps():
    chunks = cityplan.osm_chunks(n_lon=4, n_lat=3)
    assert len(chunks) == 12
    west = min(c[1] for c in chunks)
    east = max(c[3] for c in chunks)
    assert (west, east) == (cityplan.WEST, cityplan.EAST)
    lons = sorted({round(c[1], 6) for c in chunks})
    assert all(abs(chunks[i][3] - chunks[i + 1][1]) < 1e-9 for i in range(len(chunks) - 1) if chunks[i][0] == chunks[i + 1][0])
    assert len(lons) == 4


def test_tile_region_adds_a_margin_on_the_node_grid():
    g = cityplan.region_grid(4, 1, margin_m=60.0)
    assert (g.x0, g.z0) == (-1851.0 - 60.0, -1389.0 - 60.0)
    assert g.cols == g.rows == 256 + 1 + 2 * 20
    assert (g.x0 - cityplan.SCHEME.x0) % 3.0 == 0


def test_dem_bounds_are_snapped_to_the_pixel():
    w, s, e, n = cityplan.utm_bounds()
    assert all(v % 2.0 == 0 for v in (w, s, e, n)) and e > w and n > s


def test_city_polygon_holds_the_presidio_origin_and_not_the_ocean():
    from ingest import city
    from shapely.geometry import Point
    poly = city.city_polygon(cityplan.proj())
    assert poly.contains(Point(0.0, 0.0)) and not poly.contains(Point(-9000.0, 0.0))
