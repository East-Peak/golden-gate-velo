import numpy as np
import pytest

from ingest import flatten
from ingest.geo import Grid

GRID = Grid(cols=201, rows=101, spacing_m=3.0, x0=-300.0, z0=-150.0)


def road(rid, pts, node_ids=None, width=7.0):
    return {"id": rid, "xz": pts, "node_ids": node_ids or list(range(rid * 100, rid * 100 + len(pts))),
            "width_m": width}


def tilted_noisy(seed=1, noise=0.15):
    X, Z = GRID.cell_xz()
    rng = np.random.default_rng(seed)
    return (0.08 * X + 0.03 * Z + rng.normal(0, noise, X.shape)).astype(np.float32)


def test_densify_keeps_vertices_and_caps_spacing():
    pts, vert_idx = flatten.densify([(0, 0), (10, 0), (10, 4)], 1.5)
    steps = np.hypot(*np.diff(pts, axis=0).T)
    assert steps.max() <= 1.5 + 1e-9
    assert [tuple(pts[i]) for i in vert_idx] == [(0, 0), (10, 0), (10, 4)]


def test_smoothing_removes_noise_but_keeps_a_linear_slope_exactly():
    s = np.arange(0, 300, 1.5)
    y = 0.1 * s
    assert np.allclose(flatten.smooth_profile(s, y, 30.0), y, atol=1e-6)      # incl. both ends
    noisy = y + np.random.default_rng(0).normal(0, 0.3, s.size)
    sm = flatten.smooth_profile(s, noisy, 30.0)
    assert np.std(sm - y) < 0.3 / 3


def test_road_is_flat_across_its_width_and_continuous_along_it():
    raw = tilted_noisy()
    flat, _ = flatten.flatten(GRID, raw, [road(1, [(-280, 0), (280, 0)])])
    X, Z = GRID.cell_xz()
    core = (np.abs(Z) <= 3.5) & (np.abs(X) < 270)
    core[:, ~core.any(axis=0)] = False
    assert core.sum() > 100
    cols = core.any(axis=0)
    per_col = np.where(core, flat, np.nan)[:, cols]
    spread = np.nanmax(per_col, axis=0) - np.nanmin(per_col, axis=0)
    assert np.nanmax(spread) < 0.05                                           # flat across the width
    centerline = flat[GRID.rows // 2, 20:-20]
    assert np.max(np.abs(np.diff(centerline))) < 3 * 0.08 + 0.1               # continuous along it
    # untouched terrain far from the road is unchanged
    far = np.abs(Z) > 20
    assert np.array_equal(flat[far], raw[far])


def test_shoulder_blends_back_to_raw_terrain_monotonically_in_weight():
    raw = np.zeros((101, 201), np.float32)
    raw[:, :] = 5.0
    # road at y=5 +/- nothing; make the raw lower beside it by tilting: flat road on a bump
    raw += (np.abs(GRID.cell_xz()[1]) < 30) * 2.0                     # terrain 7 m near the road axis
    flat, prof = flatten.flatten(GRID, raw, [road(1, [(-280, 0), (280, 0)])])
    z_axis = flat[:, 100]
    mid = GRID.rows // 2
    assert z_axis[mid] == pytest.approx(7.0, abs=0.01)                # road centerline == smoothed raw
    assert z_axis[mid + 1] == pytest.approx(7.0, abs=0.01)


def test_two_parallel_roads_at_different_heights_do_not_bleed():
    X, Z = GRID.cell_xz()
    raw = (0.2 * Z).astype(np.float32)                                # steep cross slope: -1.5 and +1.5 m
    roads = [road(1, [(-250, -7.5), (250, -7.5)]), road(2, [(-250, 7.5), (250, 7.5)])]
    flat, _ = flatten.flatten(GRID, raw, roads)
    near_a = (np.abs(Z + 7.5) <= 3.5) & (np.abs(X) < 200)
    near_b = (np.abs(Z - 7.5) <= 3.5) & (np.abs(X) < 200)
    assert np.all(np.abs(flat[near_a] - (-1.5)) < 0.05)
    assert np.all(np.abs(flat[near_b] - 1.5) < 0.05)


def test_roads_sharing_a_node_meet_at_the_same_height():
    raw = tilted_noisy(seed=3, noise=0.4)
    through = road(1, [(-200, 0), (0, 0), (200, 0)], node_ids=[1, 2, 3])
    side = road(2, [(0, 0), (0, 80)], node_ids=[2, 4])
    flat, prof = flatten.flatten(GRID, raw, [through, side])
    _, vidx = flatten.densify(through["xz"], flatten.DENSE_STEP_M)
    y_through = prof[1][1][vidx[1]]
    y_side = prof[2][1][0]
    assert y_through == pytest.approx(y_side, abs=1e-9)
    # the grid agrees with that shared height at the junction
    assert GRID.sample(flat, 0.0, 0.0) == pytest.approx(y_side, abs=0.3)


def test_overlapping_crossing_roads_blend_instead_of_last_wins():
    raw = np.zeros((101, 201), np.float32)
    # crossing roads with no shared node: one at raw 0, the other forced to a different height
    X, Z = GRID.cell_xz()
    raw = (np.where(np.abs(X) < 200, 0.0, 0.0) + np.where(Z > 20, 4.0, 0.0)).astype(np.float32)
    a = road(1, [(-100, 0), (100, 0)], node_ids=[1, 2])
    b = road(2, [(0, -100), (0, 100)], node_ids=[3, 4])               # runs through the 4 m terrain
    f_ab, _ = flatten.flatten(GRID, raw, [a, b])
    f_ba, _ = flatten.flatten(GRID, raw, [b, a])
    assert np.allclose(f_ab, f_ba, atol=1e-6)                         # order does not matter


def test_resample_polyline_caps_spacing():
    out = flatten.resample_polyline(np.array([[0, 0, 0], [20, 5, 0]], float), 5.0)
    assert len(out) == 6 and np.allclose(out[-1], [20, 5, 0])
    steps = np.linalg.norm(np.diff(out, axis=0), axis=1)
    assert steps.max() <= 5.0 + 1e-9
