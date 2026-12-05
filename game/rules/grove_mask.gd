class_name GroveMask
extends RefCounted
## Implied woodland. OSM maps only a tenth of the Presidio forest, so groves are added where the
## mapped data is silent: a low-frequency noise field, thresholded into clumps, one byte per
## height-grid node (255 = grove). The terrain shader reads it as a texture and the forest scatter
## reads the same bytes, so trees and dark understory always agree. Deterministic.

const SEED := 21
const FREQUENCY := 0.0042  # clumps a few hundred meters across
const THRESHOLD := 0.60

var width: int
var height: int
var _origin: Vector2
var _step: float
var _bytes := PackedByteArray()


func _init(origin: Vector2, step: float, cols: int, rows: int) -> void:
	_origin = origin
	_step = step
	width = cols
	height = rows
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = FREQUENCY * step  # get_image samples per pixel
	noise.fractal_octaves = 3
	var img := noise.get_image(cols, rows, false, false, true)
	var raw := img.get_data()
	_bytes.resize(cols * rows)
	var lo := int(THRESHOLD * 255.0)
	for k in _bytes.size():
		_bytes[k] = clampi((raw[k] - lo) * 12, 0, 255)


func value_at(x: float, z: float) -> int:
	var col := clampi(roundi((x - _origin.x) / _step), 0, width - 1)
	var row := clampi(roundi((z - _origin.y) / _step), 0, height - 1)
	return _bytes[row * width + col]


func to_image() -> Image:
	return Image.create_from_data(width, height, false, Image.FORMAT_L8, _bytes)
