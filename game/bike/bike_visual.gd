class_name BikeVisual
extends Node3D
## A road bike at true size (wheelbase about 1.0 m, 700c wheels 0.68 m across) built from
## primitives, with the rider on it. Local space: forward is -Z, up is +Y, the origin is on the
## ground between the wheels. Everything that moves is driven from the BikeState each tick.

const WHEEL_R := 0.34
const REAR_AXLE := Vector3(0, 0.34, 0.5)
const FRONT_AXLE := Vector3(0, 0.34, -0.5)
const BOTTOM_BRACKET := Vector3(0, 0.27, 0.0)
const CRANK_LENGTH := 0.172
const PEDAL_X := 0.085
const SEAT_CLUSTER := Vector3(0, 0.79, 0.16)
const HEAD_BOTTOM := Vector3(0, 0.62, -0.43)
const HEAD_TOP := Vector3(0, 0.77, -0.39)
const BAR_CENTER := Vector3(0, 0.865, -0.43)
const MAX_BAR_ANGLE := 0.40  # radians at a walking pace
const FRAME := Color(0.09, 0.30, 0.34)
const BLACK := Color(0.07, 0.07, 0.08)
const SILVER := Color(0.62, 0.64, 0.66)

var rider: RiderRig
var _crank: Node3D
var _pedals: Array[Node3D] = []
var _rear_wheel: Node3D
var _front_wheel: Node3D
var _steer: Node3D


func _init() -> void:
	_build_frame()
	_rear_wheel = _build_wheel(self, REAR_AXLE)
	_build_steering()
	_build_drivetrain()
	rider = RiderRig.new()
	add_child(rider)


## Poses everything for this tick. crouch is 0 upright to 1 tucked.
func pose(state: BikeState, crouch: float) -> void:
	_rear_wheel.rotation.x = -state.wheel
	_front_wheel.rotation.x = -state.wheel
	var bar_angle := -state.steer * MAX_BAR_ANGLE / (1.0 + state.speed * 0.5)
	_steer.transform = Transform3D(Basis((HEAD_TOP - HEAD_BOTTOM).normalized(), bar_angle), HEAD_BOTTOM)
	_crank.rotation.x = -state.crank
	for pedal in _pedals:
		pedal.rotation.x = state.crank  # pedals stay level as the crank turns
	rider.pose(state.crank, crouch, _steer.transform)


func _build_frame() -> void:
	var t := 0.016
	MeshParts.tube(self, BOTTOM_BRACKET, HEAD_BOTTOM, t * 1.2, FRAME)  # down tube
	MeshParts.tube(self, SEAT_CLUSTER, HEAD_TOP + Vector3(0, -0.015, 0), t, FRAME)  # top tube
	MeshParts.tube(self, BOTTOM_BRACKET, SEAT_CLUSTER, t, FRAME)  # seat tube
	MeshParts.tube(self, HEAD_BOTTOM, HEAD_TOP, t * 1.3, FRAME)  # head tube
	for side in [-1.0, 1.0]:
		var x: float = side
		MeshParts.tube(self, BOTTOM_BRACKET + Vector3(x * 0.03, 0, 0), REAR_AXLE + Vector3(x * 0.055, 0, 0), t * 0.7, FRAME)
		MeshParts.tube(self, SEAT_CLUSTER + Vector3(x * 0.02, -0.02, 0), REAR_AXLE + Vector3(x * 0.055, 0, 0), t * 0.6, FRAME)
	var post_top := SEAT_CLUSTER + Vector3(0, 0.17, 0.045)
	MeshParts.tube(self, SEAT_CLUSTER, post_top, 0.0135, SILVER)
	MeshParts.box(self, post_top + Vector3(0, 0.025, -0.04), Vector3(0.14, 0.04, 0.27), BLACK)  # saddle


func _build_steering() -> void:
	_steer = Node3D.new()
	add_child(_steer)
	var o := HEAD_BOTTOM
	var fork_crown := Vector3(0, 0.60, -0.435)
	for side in [-1.0, 1.0]:
		var x: float = side
		MeshParts.tube(_steer, fork_crown + Vector3(x * 0.045, 0, 0) - o, FRONT_AXLE + Vector3(x * 0.05, 0, 0) - o, 0.012, BLACK)
	MeshParts.tube(_steer, fork_crown - o, fork_crown + Vector3(0, 0.03, 0) - o, 0.014, BLACK)
	MeshParts.tube(_steer, HEAD_TOP - o, BAR_CENTER - o + Vector3(0, 0, 0.0), 0.014, SILVER)  # stem and steerer
	MeshParts.tube(_steer, BAR_CENTER + Vector3(-0.21, 0, 0) - o, BAR_CENTER + Vector3(0.21, 0, 0) - o, 0.0115, BLACK)
	for side in [-1.0, 1.0]:
		var x: float = side * 0.21
		var hood := BAR_CENTER + Vector3(x, -0.01, -0.08)
		MeshParts.tube(_steer, BAR_CENTER + Vector3(x, 0, 0) - o, hood - o, 0.0115, BLACK)
		var drop_end := BAR_CENTER + Vector3(x, -0.15, -0.10)
		MeshParts.tube(_steer, hood - o, drop_end - o, 0.0115, BLACK)
	_front_wheel = _build_wheel(_steer, FRONT_AXLE - o)


func _build_wheel(parent: Node3D, center: Vector3) -> Node3D:
	var hub := Node3D.new()
	hub.position = center
	parent.add_child(hub)
	var tire := TorusMesh.new()
	tire.outer_radius = WHEEL_R
	tire.inner_radius = WHEEL_R - 0.026
	tire.rings = 48
	tire.ring_segments = 10
	var tire_node := MeshInstance3D.new()
	tire_node.mesh = tire
	tire_node.material_override = Look.material(BLACK)
	tire_node.rotation.z = PI * 0.5
	hub.add_child(tire_node)
	var rim := TorusMesh.new()
	rim.outer_radius = WHEEL_R - 0.026
	rim.inner_radius = WHEEL_R - 0.045
	rim.rings = 48
	rim.ring_segments = 8
	var rim_node := MeshInstance3D.new()
	rim_node.mesh = rim
	rim_node.material_override = Look.material(SILVER)
	rim_node.rotation.z = PI * 0.5
	hub.add_child(rim_node)
	for k in 4:
		var a := k * PI * 0.25
		var d := Vector3(0, cos(a), sin(a)) * (WHEEL_R - 0.045)
		MeshParts.tube(hub, -d, d, 0.0025, SILVER)
	MeshParts.tube(hub, Vector3(-0.05, 0, 0), Vector3(0.05, 0, 0), 0.012, SILVER)
	MeshParts.box(hub, Vector3(0, WHEEL_R - 0.05, 0), Vector3(0.012, 0.03, 0.02), Color(0.9, 0.2, 0.15))  # valve marker so spin reads
	return hub


func _build_drivetrain() -> void:
	_crank = Node3D.new()
	_crank.position = BOTTOM_BRACKET
	add_child(_crank)
	MeshParts.tube(_crank, Vector3(-0.08, 0, 0), Vector3(0.08, 0, 0), 0.012, SILVER)
	MeshParts.tube(_crank, Vector3(0.035, 0, 0), Vector3(0.045, 0, 0), 0.085, SILVER)  # chainring
	for side in [1.0, -1.0]:
		var x: float = side * PEDAL_X
		var arm_end := Vector3(x, -CRANK_LENGTH if side > 0 else CRANK_LENGTH, 0)
		MeshParts.tube(_crank, Vector3(x, 0, 0), arm_end, 0.011, SILVER)
		var pedal := Node3D.new()
		pedal.position = arm_end
		_crank.add_child(pedal)
		MeshParts.box(pedal, Vector3(side * 0.02, 0, 0), Vector3(0.05, 0.02, 0.1), BLACK)
		_pedals.append(pedal)
