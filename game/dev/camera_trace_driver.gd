class_name CameraTraceDriver
extends Node
## Regression evidence for the camera: with --autopilot --camtrace=<file>, writes the camera's transform
## and field of view on every rendered frame of a fixed scripted ride, then quits. Run it on two
## builds and compare the files: an untouched camera must give the same numbers.

const FRAMES := 1500

var _ride: Node
var _file: FileAccess
var _frame := 0


func configured(ride: Node, path: String) -> CameraTraceDriver:
	_ride = ride
	_file = FileAccess.open(path, FileAccess.WRITE)
	return self


func _process(_dt: float) -> void:
	var t: Transform3D = _ride.camera.global_transform
	var row := PackedFloat64Array([t.origin.x, t.origin.y, t.origin.z, t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, _ride.camera.fov])
	var cells := PackedStringArray()
	for v in row:
		cells.append("%.9f" % v)
	_file.store_line(",".join(cells))
	_frame += 1
	if _frame >= FRAMES:
		_file.close()
		print("CAMTRACE saved ", FRAMES, " frames")
		get_tree().quit()
