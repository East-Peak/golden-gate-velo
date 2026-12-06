class_name GroundMask
extends RefCounted
## What covers the ground, one byte per node of the cover grid (data/<place>/cover.bin and the
## "cover" grid in meta.json: 1.5 m, twice as fine as the heights; made by the ingest from OSM, the
## vegetation map, lidar canopy and NAIP). PLAIN means no source says anything (or calm city ground
## between houses), and the terrain shader draws it as plain neutral ground, never decorated. WATER
## here is inland water above the sea plane (the Crissy lagoon, the Palace of Fine Arts lagoon).

enum Cover { PLAIN, LAWN, GRASS, SCRUB, WOOD, SAND, PAVED, WETLAND, BARE, WATER }

var width: int
var height: int
var _origin: Vector2
var _step: float
var _cover := PackedByteArray()


static func load_dir(dir: String, origin: Vector2, step: float, cols: int, rows: int) -> GroundMask:
	var path := dir.path_join("cover.bin")
	var bytes := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	return GroundMask.new(origin, step, cols, rows, bytes)


func _init(origin: Vector2, step: float, cols: int, rows: int, cover: PackedByteArray) -> void:
	_origin = origin
	_step = step
	width = cols
	height = rows
	if cover.size() == cols * rows:
		_cover = cover
	else:
		_cover.resize(cols * rows)  # zero: plain


func cover_at(x: float, z: float) -> Cover:
	var col := clampi(roundi((x - _origin.x) / _step), 0, width - 1)
	var row := clampi(roundi((z - _origin.y) / _step), 0, height - 1)
	return _cover[row * width + col] as Cover


## The codes as an R8 image, one texel per node: the terrain shader blends the classes itself.
func code_image() -> Image:
	return Image.create_from_data(width, height, false, Image.FORMAT_R8, _cover)
