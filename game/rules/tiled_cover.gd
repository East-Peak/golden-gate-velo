class_name TiledCover
extends RefCounted
## What covers the ground of a tiled place, from each loaded tile's cover codes (cover.bin: nodes
## at half the height spacing, 2 * cells + 1 a side, row 0 north, edges shared with the neighbor).
## The bike's off-road surface and the respawn's water check read it; ground whose tile is not
## loaded is plain grass (the bike never rides there: EdgeStop).

var _grid: TileGrid
var _n: int
var _step: float
var _tiles := {}  # Vector2i -> PackedByteArray


func _init(grid: TileGrid) -> void:
	_grid = grid
	_n = 2 * grid.cells + 1
	_step = grid.spacing * 0.5


## Keeps a tile's codes (ignored unless there is one per node).
func add_tile(t: Vector2i, codes: PackedByteArray) -> void:
	if codes.size() == _n * _n:
		_tiles[t] = codes


func remove_tile(t: Vector2i) -> void:
	_tiles.erase(t)


func kind_at(x: float, z: float) -> Surface.Kind:
	var t := _grid.tile_of(x, z)
	if not _tiles.has(t):
		return Surface.Kind.GRASS
	var o := _grid.origin(t)
	var col := clampi(roundi((x - o.x) / _step), 0, _n - 1)
	var row := clampi(roundi((z - o.y) / _step), 0, _n - 1)
	return Surface.from_cover(_tiles[t][row * _n + col])
