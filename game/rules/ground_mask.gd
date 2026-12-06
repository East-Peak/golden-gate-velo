class_name GroundMask
extends RefCounted
## What covers the ground, one byte per height-grid node (data/<place>/cover.bin, made by the
## ingest from OSM, the vegetation map, lidar canopy and NAIP). PLAIN means no source says anything,
## and the terrain shader draws it as plain neutral ground, never decorated. For the shader the
## covers become two one-hot RGBA images, [lawn, grass, scrub, wood] and [sand, paved, wetland, bare],
## and an R8 image of water (inland water above the sea plane, such as the Palace of Fine Arts lagoon).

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


## [lawn, grass, scrub, wood], [sand, paved, wetland, bare] and [water], 255 in the cover's channel.
func images() -> Array[Image]:
	var a := PackedByteArray()
	var b := PackedByteArray()
	var w := PackedByteArray()
	a.resize(width * height * 4)
	b.resize(width * height * 4)
	w.resize(width * height)
	for k in _cover.size():
		var c := int(_cover[k])
		if c >= Cover.LAWN and c <= Cover.WOOD:
			a[k * 4 + c - Cover.LAWN] = 255
		elif c >= Cover.SAND and c <= Cover.BARE:
			b[k * 4 + c - Cover.SAND] = 255
		elif c == Cover.WATER:
			w[k] = 255
	return [Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, a),
		Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, b),
		Image.create_from_data(width, height, false, Image.FORMAT_R8, w)]
