import numpy as np
import pytest

from ingest import lidarcheck


def test_densest_window_finds_the_deck_among_cars_and_lamps():
    rng = np.random.default_rng(0)
    deck = 67.0 + rng.normal(0, 0.05, 200)
    cars = 68.5 + rng.normal(0, 0.1, 15)
    lamp = np.array([71.0, 74.0, 79.0])
    assert lidarcheck.densest_window(np.concatenate([deck, cars, lamp]), 0.5) == pytest.approx(67.0, abs=0.1)


def test_densest_window_needs_enough_returns():
    assert lidarcheck.densest_window(np.array([1.0, 1.1]), 0.5, min_count=5) is None


def test_ground_checkpoint_uses_the_ground_class_only():
    pts = {"x": np.array([0.0, 1.0, 1.5, 2.0, 0.5, 1.2]), "y": np.zeros(6),
           "z": np.array([10.0, 10.2, 10.1, 30.0, 10.1, 10.15], np.float32),
           "cls": np.array([2, 2, 2, 1, 2, 2], np.uint8)}
    y = lidarcheck.surface_at(pts, 1.0, 0.0, "ground", radius=3.0)
    assert y == pytest.approx(10.1, abs=0.1)


def test_deck_checkpoint_ignores_the_ground_beneath():
    n = 60
    rng = np.random.default_rng(1)
    pts = {"x": rng.uniform(-2, 2, 2 * n), "y": rng.uniform(-2, 2, 2 * n),
           "z": np.r_[np.full(n, 67.0), np.full(n, 3.0)].astype(np.float32),
           "cls": np.r_[np.ones(n), np.full(n, 2)].astype(np.uint8)}
    assert lidarcheck.surface_at(pts, 0.0, 0.0, "deck", radius=2.5) == pytest.approx(67.0, abs=0.05)
