class_name TileGrid
extends RefCounted
## The square tiles of a tiled place (meta.json "tiles"): tile (tx, tz) covers x from
## x0 + tx * size_m and z from z0 + tz * size_m, `cells` cells of `spacing` meters on a side, so
## cells + 1 nodes, the edge ones shared with the neighbor. Tiles that are all water are absent.

var size_m: float
var cells: int
var spacing: float
var x0: float
var z0: float
var cols: int
var rows: int
var _present := {}  # Vector2i -> true


static func from_meta(tiles: Dictionary) -> TileGrid:
	var g := TileGrid.new()
	g.cells = int(tiles.cells)
	g.spacing = float(tiles.spacing_m)
	g.size_m = float(tiles.get("size_m", g.cells * g.spacing))
	g.x0 = float(tiles.x0)
	g.z0 = float(tiles.z0)
	g.cols = int(tiles.cols)
	g.rows = int(tiles.rows)
	for p in tiles.present:
		g._present[Vector2i(int(p[0]), int(p[1]))] = true
	return g


static func folder(t: Vector2i) -> String:
	return "tiles/%d_%d" % [t.x, t.y]


func tile_of(x: float, z: float) -> Vector2i:
	return Vector2i(floori((x - x0) / size_m), floori((z - z0) / size_m))


func origin(t: Vector2i) -> Vector2:
	return Vector2(x0 + t.x * size_m, z0 + t.y * size_m)


func rect(t: Vector2i) -> Rect2:
	return Rect2(origin(t), Vector2(size_m, size_m))


func is_present(t: Vector2i) -> bool:
	return _present.has(t)


func present() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_present.keys())
	return out


## Meters from p to the nearest point of tile t (zero inside it).
func distance_to(p: Vector2, t: Vector2i) -> float:
	var r := rect(t)
	var dx := maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0)
	var dz := maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)
	return Vector2(dx, dz).length()


func bounds() -> Rect2:
	return Rect2(x0, z0, cols * size_m, rows * size_m)
