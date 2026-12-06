class_name EdgeStop
extends RefCounted
## A rider must never reach ground that is not loaded: looking ahead along the heading, the bike's
## speed is capped so that braking at a steady rate stops it MARGIN_M short of the first tile that
## is not ready (or the edge of the grid). It is a backstop; the streamer loads well ahead.

const MARGIN_M := 6.0
const PROBE_M := 3.0  # step of the look ahead


## Meters ahead (probed every PROBE_M, up to max_m) to ground that is not ready; INF if none, 0 if
## the rider already stands on it.
static func distance_to_unready(grid: TileGrid, is_ready: Callable, x: float, z: float, heading: float, max_m: float) -> float:
	var dir := Vector2(sin(heading), -cos(heading))
	var p := Vector2(x, z)
	var d := 0.0
	while d <= max_m:
		var q := p + dir * d
		var t := grid.tile_of(q.x, q.y)
		if not grid.bounds().has_point(q) or not grid.is_present(t) or not is_ready.call(t):
			return d
		d += PROBE_M
	return INF


## Highest speed (m/s) that still stops MARGIN_M short of ground dist_m ahead at decel m/s^2.
static func speed_cap(dist_m: float, decel: float) -> float:
	if dist_m == INF:
		return INF
	return sqrt(2.0 * decel * maxf(dist_m - MARGIN_M, 0.0))
