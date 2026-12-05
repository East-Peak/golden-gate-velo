class_name HeightField
extends RefCounted
## The one truth for where the ground is. Heights are float32 on a regular grid; rows advance +z,
## columns +x. Each cell is split along a fixed diagonal, node (0,0) to node (1,1), into the two
## triangles listed in CELL_TRIANGLES. The terrain mesh uses the same two triangles, so a wheel on
## the surface agrees with the picture. Corner offsets are Vector2i(col, row) within the cell.

const CELL_TRIANGLES: Array = [
	[Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)],  # used where u >= v (east/upper triangle)
	[Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)],  # used where u < v (south/lower triangle)
]

var cols: int
var rows: int
var spacing: float
var x0: float
var z0: float
var heights: PackedFloat32Array


static func from_arrays(
	cols_: int, rows_: int, spacing_: float, x0_: float, z0_: float, heights_: PackedFloat32Array
) -> HeightField:
	var f := HeightField.new()
	f.cols = cols_
	f.rows = rows_
	f.spacing = spacing_
	f.x0 = x0_
	f.z0 = z0_
	f.heights = heights_
	return f


## Reads meta.json and height.bin from a data folder; null if either is missing or inconsistent.
static func load_dir(dir: String) -> HeightField:
	var meta_path := dir.path_join("meta.json")
	var bin_path := dir.path_join("height.bin")
	if not FileAccess.file_exists(meta_path) or not FileAccess.file_exists(bin_path):
		return null
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
	if not meta is Dictionary:
		return null
	var g: Dictionary = meta.grid
	var raw := FileAccess.get_file_as_bytes(bin_path)
	var count := int(g.cols) * int(g.rows)
	if raw.size() != count * 4:
		return null
	return from_arrays(int(g.cols), int(g.rows), g.spacing_m, g.x0, g.z0, raw.to_float32_array())


func node_height(col: int, row: int) -> float:
	return heights[clampi(row, 0, rows - 1) * cols + clampi(col, 0, cols - 1)]


func node_position(col: int, row: int) -> Vector2:
	return Vector2(x0 + col * spacing, z0 + row * spacing)


func contains(x: float, z: float) -> bool:
	return x >= x0 and z >= z0 and x <= x0 + (cols - 1) * spacing and z <= z0 + (rows - 1) * spacing


func height_at(x: float, z: float) -> float:
	var c := _cell(x, z)
	var h00 := node_height(c.col, c.row)
	if c.u >= c.v:
		return h00 + c.u * (node_height(c.col + 1, c.row) - h00) + c.v * (node_height(c.col + 1, c.row + 1) - node_height(c.col + 1, c.row))
	return h00 + c.v * (node_height(c.col, c.row + 1) - h00) + c.u * (node_height(c.col + 1, c.row + 1) - node_height(c.col, c.row + 1))


## Surface normal of the triangle under (x, z).
func normal_at(x: float, z: float) -> Vector3:
	var c := _cell(x, z)
	var h00 := node_height(c.col, c.row)
	var h10 := node_height(c.col + 1, c.row)
	var h01 := node_height(c.col, c.row + 1)
	var h11 := node_height(c.col + 1, c.row + 1)
	var dhdx: float
	var dhdz: float
	if c.u >= c.v:
		dhdx = (h10 - h00) / spacing
		dhdz = (h11 - h10) / spacing
	else:
		dhdx = (h11 - h01) / spacing
		dhdz = (h01 - h00) / spacing
	return Vector3(-dhdx, 1.0, -dhdz).normalized()


## Rise over run along a heading (radians, 0 = north = -z, clockwise). Central difference over
## one cell each way, so the grade stays smooth when crossing triangle edges.
func grade_along(x: float, z: float, heading: float) -> float:
	var dx := sin(heading) * spacing
	var dz := -cos(heading) * spacing
	return (height_at(x + dx, z + dz) - height_at(x - dx, z - dz)) / (2.0 * spacing)


func _cell(x: float, z: float) -> Dictionary:
	var fc := clampf((x - x0) / spacing, 0.0, cols - 1.0)
	var fr := clampf((z - z0) / spacing, 0.0, rows - 1.0)
	var col := mini(int(fc), cols - 2)
	var row := mini(int(fr), rows - 2)
	return {"col": col, "row": row, "u": fc - col, "v": fr - row}
