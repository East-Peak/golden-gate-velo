import numpy as np

from ingest import canopy


def _cone(shape, r, c, height, radius):
    yy, xx = np.mgrid[:shape[0], :shape[1]]
    d = np.hypot(yy - r, xx - c)
    return np.where(d <= radius, height * (1 - 0.5 * d / radius), 0.0)


def test_rasterize_max_keeps_the_highest_return_and_marks_empty_cells():
    ix = np.array([0, 0, 2, 9])
    iz = np.array([1, 1, 0, 9])
    v = np.array([3.0, 5.0, 1.0, 7.0], np.float32)
    out = canopy.rasterize_max(ix, iz, v, (2, 3))
    assert out[1, 0] == 5.0 and out[0, 2] == 1.0
    assert np.isnan(out[0, 0])


def test_fill_nearest_fills_holes_from_neighbors():
    a = np.array([[1.0, np.nan, np.nan, 4.0]])
    assert canopy.fill_nearest(a).tolist() == [[1.0, 1.0, 4.0, 4.0]]


def test_two_separate_trees_are_found_with_their_heights_and_crowns():
    chm = np.maximum(_cone((80, 80), 20, 20, 20.0, 6), _cone((80, 80), 55, 50, 12.0, 4))
    trees = sorted(canopy.detect_trees(chm), key=lambda t: -t["height_m"])
    assert len(trees) == 2
    assert (trees[0]["row"], trees[0]["col"]) == (20, 20)
    assert abs(trees[0]["height_m"] - 20.0) < 0.5 and abs(trees[1]["height_m"] - 12.0) < 0.5
    # crown diameter from the basin above the crown floor, close to the cone's true 12 m and 8 m
    assert 8.0 < trees[0]["crown_m"] < 14.0
    assert 5.0 < trees[1]["crown_m"] < 9.5


def test_low_vegetation_is_not_a_tree():
    chm = _cone((40, 40), 20, 20, 2.5, 3)
    assert canopy.detect_trees(chm) == []


def test_a_pole_or_mast_is_not_a_tree():
    # a light pole over a lawn: one tall cell (and maybe a neighbor) with nothing around it
    chm = _cone((40, 40), 20, 30, 12.0, 4)
    chm[20, 8] = 19.8
    chm[21, 8] = 17.0
    trees = canopy.detect_trees(chm)
    assert len(trees) == 1 and trees[0]["col"] == 30


def test_no_tree_grows_on_an_excluded_cell_inside_a_crown():
    # an excluded cell (a roof vent, a mast over water) with canopy all round: the pit fill must not
    # treat it as a lidar gap and grow a tree on it
    chm = _cone((40, 40), 20, 20, 15.0, 8)
    excluded = np.zeros(chm.shape, bool)
    excluded[20, 20] = True
    chm[excluded] = 0.0
    trees = canopy.detect_trees(chm, excluded=excluded)
    assert all(not excluded[t["row"], t["col"]] for t in trees)
    assert len(trees) == 1   # one crown with a hole in it is still one tree


def test_a_lidar_gap_inside_a_crown_is_still_filled():
    chm = _cone((30, 30), 15, 15, 12.0, 6)
    chm[15, 15] = np.nan                  # no return at the top: a gap, not an exclusion
    trees = canopy.detect_trees(chm, excluded=np.zeros(chm.shape, bool))
    assert len(trees) == 1 and abs(trees[0]["row"] - 15) <= 1


def test_a_bumpy_crown_counts_once():
    chm = _cone((60, 60), 30, 30, 25.0, 8)
    chm[28, 33] += 0.4    # a lumpy branch near the top of a big crown
    assert len(canopy.detect_trees(chm)) == 1


def test_lidar_pits_inside_a_crown_do_not_split_it():
    chm = _cone((60, 60), 30, 30, 18.0, 7)
    chm[29, 30] = np.nan  # a pulse that went through to the ground
    chm[31, 31] = 0.0
    assert len(canopy.detect_trees(chm)) == 1


def test_window_grows_with_height_within_limits():
    assert canopy.window_radius_m(3.0) < canopy.window_radius_m(20.0) <= 5.0
    assert canopy.window_radius_m(0.0) >= 1.5
