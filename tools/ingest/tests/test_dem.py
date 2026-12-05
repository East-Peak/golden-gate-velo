import numpy as np
from pyproj import Transformer

from ingest import dem, geo


def test_mosaic_places_tiles_by_bbox_north_up():
    # two 2x2 tiles side by side; pixel = 2 m, rows run north -> south
    left = np.array([[1, 2], [3, 4]], dtype=np.float32)
    right = np.array([[5, 6], [7, 8]], dtype=np.float32)
    tiles = [((0.0, 0.0, 4.0, 4.0), left), ((4.0, 0.0, 8.0, 4.0), right)]
    m = dem.Mosaic.from_tiles(tiles, pixel_m=2.0)
    assert m.west == 0.0 and m.north == 4.0
    assert m.data.tolist() == [[1, 2, 5, 6], [3, 4, 7, 8]]


def test_resample_to_local_grid_recovers_a_plane():
    proj = geo.LocalProjection(*geo.box_center())
    to_utm = Transformer.from_crs("EPSG:4326", "EPSG:26910", always_xy=True)
    e0, n0 = to_utm.transform(proj.lon0, proj.lat0)
    # plane h = 0.05*(E-e0) - 0.02*(N-n0) + 10 over a 600 m square at 2 m pixels
    cols = rows = 600
    west, north = e0 - 600, n0 + 600
    E = west + (np.arange(cols) + 0.5) * 2.0
    N = north - (np.arange(rows) + 0.5) * 2.0
    EE, NN = np.meshgrid(E, N)
    plane = (0.05 * (EE - e0) - 0.02 * (NN - n0) + 10).astype(np.float32)
    mosaic = dem.Mosaic(plane, west, north, 2.0)
    grid = geo.Grid(cols=61, rows=51, spacing_m=3.0, x0=-90.0, z0=-75.0)
    h = dem.resample_to_grid(mosaic, proj, grid)
    X, Z = grid.cell_xz()
    lon, lat = proj.to_lonlat(X, Z)
    e, n = to_utm.transform(lon, lat)
    expect = 0.05 * (e - e0) - 0.02 * (n - n0) + 10
    assert h.shape == (51, 61)
    assert np.max(np.abs(h - expect)) < 0.05
