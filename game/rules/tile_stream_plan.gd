class_name TileStreamPlan
extends RefCounted
## Which tiles should be loaded around a rider: every present tile within load_m of where the rider
## is, or of where the rider will be lookahead_s from now at the current velocity, nearest first
## (the tile underfoot, then the way ahead). A loaded tile is dropped only once it is farther than
## load_m + unload_margin_m from both points, so riding back and forth over a seam never thrashes.

var load_m: float
var lookahead_s: float
var unload_margin_m: float


func _init(load_m_: float, lookahead_s_: float, unload_margin_m_: float) -> void:
	load_m = load_m_
	lookahead_s = lookahead_s_
	unload_margin_m = unload_margin_m_


## Present tiles to have loaded, in the order to load them.
func wanted(grid: TileGrid, pos: Vector2, velocity: Vector2) -> Array[Vector2i]:
	var ahead := pos + velocity * lookahead_s
	var reach := ceili((load_m + pos.distance_to(ahead)) / grid.size_m) + 1
	var center := grid.tile_of(pos.x, pos.y)
	var keyed: Array = []
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var t := center + Vector2i(dx, dz)
			if not grid.is_present(t):
				continue
			var d_here := grid.distance_to(pos, t)
			var d_ahead := grid.distance_to(ahead, t)
			if minf(d_here, d_ahead) <= load_m:
				keyed.append([minf(d_here, d_ahead + 1.0), t])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array[Vector2i] = []
	for k in keyed:
		out.append(k[1])
	return out


## Loaded tiles to drop now.
func to_unload(grid: TileGrid, pos: Vector2, velocity: Vector2, loaded: Array[Vector2i]) -> Array[Vector2i]:
	var ahead := pos + velocity * lookahead_s
	var keep := load_m + unload_margin_m
	var out: Array[Vector2i] = []
	for t in loaded:
		if grid.distance_to(pos, t) > keep and grid.distance_to(ahead, t) > keep:
			out.append(t)
	return out
