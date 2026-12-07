"""The Golden Gate Bridge deck from published elevations, not from the lidar.

The lidar cannot be trusted on this bridge: OSM puts a node every 100 to 200 m on the suspended spans, too far apart
for a lidar reading to be backed up by a neighbor, and at the south tower the densest slab of returns is the pier
(13 m), so the east sidewalk fell from the deck's 63 m to 13 m at the tower. The deck is one long vertical curve:

- Strauss, "The Golden Gate Bridge: Report of the Chief Engineer" (1937), p. 79: datum is mean lower low water; the
  roadway at mid-span is at elevation 266.70 ft.
- Golden Gate Bridge, Highway and Transportation District, "Design & Construction Stats": the towers rise 746 ft
  above water and 500 ft above the roadway, so the roadway at a tower is at 246 ft; the main span is 4,200 ft.

Heights are in feet above MLLW; NOAA CO-OPS station 9414290 (San Francisco) puts NAVD88 (the lidar's datum, and so
the game's) 0.018 m below MLLW (NAVD88 1.804 m, MLLW 1.822 m above station datum). Stations are meters along the
line between the tower centers, 0 at the south tower. The curve is a parabola through the three published heights;
past the north tower there is no published height. The 2023 lidar, read at the deck, agrees to within 0.5 m from the
south tower back to the 320 m mark and within 2 m at the abutment (checked once, by hand, never read by the build).
"""
from __future__ import annotations

import numpy as np

FT_M = 0.3048
MLLW_ABOVE_NAVD88_M = 0.018
MIDSPAN_ROADWAY_FT = 266.70
TOWER_ROADWAY_FT = 746.0 - 500.0
MAIN_SPAN_FT = 4200.0
NAME = "Golden Gate Bridge"
# Tower centers (lon, lat): the mean of the two sidewalk loops around each tower in OpenStreetMap.
TOWERS = {"south": (-122.47789, 37.814015), "north": (-122.479225, 37.8255)}


def mllw_ft_to_navd88_m(feet: float) -> float:
    return feet * FT_M + MLLW_ABOVE_NAVD88_M


class GoldenGateDeck:
    def __init__(self, proj):
        self.span_m = MAIN_SPAN_FT * FT_M
        self._south = np.array([float(v[0]) for v in proj.to_local([TOWERS["south"][0]], [TOWERS["south"][1]])])
        north = np.array([float(v[0]) for v in proj.to_local([TOWERS["north"][0]], [TOWERS["north"][1]])])
        self._axis = (north - self._south) / np.hypot(*(north - self._south))
        self._mid = mllw_ft_to_navd88_m(MIDSPAN_ROADWAY_FT)
        tower = mllw_ft_to_navd88_m(TOWER_ROADWAY_FT)
        self._k = (self._mid - tower) / (self.span_m / 2) ** 2

    def tower_xz(self, which: str) -> tuple:
        return tuple(self._south) if which == "south" else tuple(self._south + self._axis * self.span_m)

    def station(self, x, z):
        return (np.asarray(x, float) - self._south[0]) * self._axis[0] + (np.asarray(z, float) - self._south[1]) * self._axis[1]

    def height(self, station):
        return self._mid - self._k * (np.asarray(station, float) - self.span_m / 2) ** 2

    def covers(self, road: dict) -> bool:
        return road.get("level") == "bridge" and str(road.get("name", "")).startswith(NAME)

    def y_at(self, xz: np.ndarray) -> np.ndarray:
        """Published deck height at (x, z) rows; NaN past the north tower."""
        xz = np.asarray(xz, float)
        s = self.station(xz[:, 0], xz[:, 1])
        return np.where(s <= self.span_m + 1.0, self.height(s), np.nan)

    def lay_on_curve(self, pts: np.ndarray, hold=()) -> np.ndarray:
        """`pts` (N, 3) with y on the published curve wherever there is one; vertices in `hold` (shared with a ground
        road) and points past the north tower keep the y they had."""
        pts = np.array(pts, float)
        y = self.y_at(pts[:, [0, 2]])
        use = np.isfinite(y)
        use[list(hold)] = False
        pts[use, 1] = y[use]
        return pts

    def node_heights(self, runs: list) -> dict:
        """{OSM node id: published height} at the nodes of the covered runs."""
        out = {}
        for r in runs:
            if self.covers(r):
                for n, y in zip(r["node_ids"], self.y_at(np.array(r["xz"], float))):
                    if np.isfinite(y):
                        out[n] = float(y)
        return out
