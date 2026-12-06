class_name TiledHeightField
extends HeightField
## The ground of a tiled place: one HeightField over the whole tile grid whose nodes live in the
## loaded tiles. Node (col, row) is global, so heights, normals and grades use the same cells, the
## same triangles and the same neighbor samples on both sides of a tile edge as one unsplit grid
## would. A shared edge node reads from whichever of its tiles is loaded. Ground under a tile that
## is not loaded is not known: has_ground() says so, and height_at() there reads the coarse far
## layer if there is one (for the camera and haze only; the bike never rides it), else sea level.

var grid: TileGrid
var coarse: HeightField
var _tiles := {}  # Vector2i -> PackedFloat32Array, (cells + 1) squared, row 0 north
var _n: int  # nodes on a tile side


static func create(grid_: TileGrid) -> TiledHeightField:
	var f := TiledHeightField.new()
	f.grid = grid_
	f._n = grid_.cells + 1
	f.cols = grid_.cols * grid_.cells + 1
	f.rows = grid_.rows * grid_.cells + 1
	f.spacing = grid_.spacing
	f.x0 = grid_.x0
	f.z0 = grid_.z0
	return f


## False (and nothing kept) unless heights has one value per node of a tile.
func add_tile(t: Vector2i, tile_heights: PackedFloat32Array) -> bool:
	if tile_heights.size() != _n * _n:
		return false
	_tiles[t] = tile_heights
	return true


func remove_tile(t: Vector2i) -> void:
	_tiles.erase(t)


func has_tile(t: Vector2i) -> bool:
	return _tiles.has(t)


func tile_count() -> int:
	return _tiles.size()


## Whether the true ground at (x, z) is loaded.
func has_ground(x: float, z: float) -> bool:
	return contains(x, z) and _tiles.has(grid.tile_of(x, z)) or _on_loaded_edge(x, z)


func node_height(col: int, row: int) -> float:
	var c := clampi(col, 0, cols - 1)
	var r := clampi(row, 0, rows - 1)
	var tx := mini(c / grid.cells, grid.cols - 1)
	var tz := mini(r / grid.cells, grid.rows - 1)
	var lc := c - tx * grid.cells
	var lr := r - tz * grid.cells
	for dz in [0, -1]:
		if dz == -1 and lr != 0:
			continue
		for dx in [0, -1]:
			if dx == -1 and lc != 0:
				continue
			var h: Variant = _tiles.get(Vector2i(tx + dx, tz + dz))
			if h != null:
				return (h as PackedFloat32Array)[(lr - dz * grid.cells) * _n + lc - dx * grid.cells]
	var p := node_position(c, r)
	return coarse.height_at(p.x, p.y) if coarse != null else 0.0


## A point exactly on the west or north edge of an unloaded tile still has ground if the tile on
## the other side of that edge is loaded.
func _on_loaded_edge(x: float, z: float) -> bool:
	if not contains(x, z):
		return false
	var t := grid.tile_of(x, z)
	var o := grid.origin(t)
	return (x == o.x and _tiles.has(t - Vector2i(1, 0))) or (z == o.y and _tiles.has(t - Vector2i(0, 1)))
