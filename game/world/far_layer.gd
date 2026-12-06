class_name FarLayer
extends RefCounted
## The coarse whole-place view (far/ in a tiled place, loaded once): ground from the 48 m height
## grid and building massing from the per-cell tallest building and footprint share, one mesh of
## each per tile so the horizon is never empty. Wherever a near tile is ready its far meshes are
## hidden: near terrain replaces far, never drawn over or under it. The far ground also answers
## height questions where no near tile is loaded (camera, haze), never the bike's.

const MASSING_MIN_SHARE := 0.08
const MASSING_HEIGHT_SHARE := 0.7  # massing blocks stand at this share of the tallest building
const MASSING_COLOR := Color(0.80, 0.80, 0.78)

var height: HeightField
var _ground := {}  # Vector2i -> MeshInstance3D
var _massing := {}


## Reads far/ from meta.far; null if the files are missing or the wrong size.
static func load_dir(dir: String, meta: Dictionary) -> FarLayer:
	var fh: Dictionary = meta.get("far", {}).get("height", {})
	if fh.is_empty():
		return null
	var raw := FileAccess.get_file_as_bytes(dir.path_join(fh.file)) if FileAccess.file_exists(dir.path_join(fh.file)) else PackedByteArray()
	if raw.size() != int(fh.cols) * int(fh.rows) * 4:
		return null
	var f := FarLayer.new()
	f.height = HeightField.from_arrays(int(fh.cols), int(fh.rows), float(fh.spacing_m), float(fh.x0), float(fh.z0), raw.to_float32_array())
	return f


## Builds the meshes of every present tile: ground under `ground_parent`, massing under `massing_parent`.
func build(dir: String, meta: Dictionary, grid: TileGrid, ground_parent: Node3D, massing_parent: Node3D, ground_mat: Material) -> void:
	var per := roundi(grid.size_m / height.spacing)
	var fm: Dictionary = meta.far.get("massing", {})
	var mass := FileAccess.get_file_as_bytes(dir.path_join(fm.get("file", ""))) if fm.has("file") and FileAccess.file_exists(dir.path_join(fm.file)) else PackedByteArray()
	var mcols := int(fm.get("cols", 0))
	var mrows := int(fm.get("rows", 0))
	if mass.size() != mcols * mrows * 2:
		mass = PackedByteArray()
	for t in grid.present():
		var mi := MeshInstance3D.new()
		mi.name = "Far_%d_%d" % [t.x, t.y]
		mi.mesh = TerrainChunk.to_mesh(TerrainChunk.build_arrays(height, t.x * per, t.y * per, per, per, 1))
		mi.material_override = ground_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ground_parent.add_child(mi)
		_ground[t] = mi
		if mass.is_empty():
			continue
		var boxes := _massing_arrays(mass, mcols, mrows, float(fm.cell_m), float(fm.x0), float(fm.z0), t, per)
		if boxes.is_empty():
			continue
		var mm := MeshInstance3D.new()
		mm.name = "FarMassing_%d_%d" % [t.x, t.y]
		mm.mesh = TerrainChunk.to_mesh(boxes)
		mm.material_override = Look.vertex_color_material(Look.EXAG_NONE, false, false)
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		massing_parent.add_child(mm)
		_massing[t] = mm


## Hides tile t's far meshes while its near tile is ready, shows them again when it goes.
func set_near_ready(t: Vector2i, ready: bool) -> void:
	for d in [_ground, _massing]:
		if d.has(t):
			d[t].visible = not ready


func is_shown(t: Vector2i) -> bool:
	return _ground.has(t) and _ground[t].visible


## One box per 48 m cell with enough building on it: footprint from the cell's built share, height
## a share of its tallest building, standing on the far ground.
func _massing_arrays(mass: PackedByteArray, cols: int, rows: int, cell: float, x0: float, z0: float, t: Vector2i, per: int) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var plane := cols * rows
	for r in range(t.y * per, mini((t.y + 1) * per, rows)):
		for c in range(t.x * per, mini((t.x + 1) * per, cols)):
			var tall := float(mass[r * cols + c])
			var share := float(mass[plane + r * cols + c]) / 255.0
			if tall <= 0.0 or share < MASSING_MIN_SHARE:
				continue
			var cx := x0 + (c + 0.5) * cell
			var cz := z0 + (r + 0.5) * cell
			var half := 0.5 * cell * sqrt(share)
			var base := height.height_at(cx, cz) - 2.0
			_box(verts, normals, colors, indices, Vector3(cx - half, base, cz - half), Vector3(cx + half, base + 2.0 + tall * MASSING_HEIGHT_SHARE, cz + half))
	if verts.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## The four walls and the roof of an axis-aligned box (corners listed counterclockwise from outside,
## so the triangles are wound the other way: clockwise, Godot's front face).
static func _box(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array, lo: Vector3, hi: Vector3) -> void:
	var faces := [
		[Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3.UP],
		[Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3.BACK],
		[Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, lo.y, lo.z), Vector3.FORWARD],
		[Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3.RIGHT],
		[Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, lo.y, hi.z), Vector3.LEFT],
	]
	for f in faces:
		var base := verts.size()
		for k in 4:
			verts.append(f[k])
			normals.append(f[4])
			colors.append(MASSING_COLOR)
		indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
