class_name RiderRig
extends Node3D
## A mannequin road cyclist, about 1.78 m tall, riding in the bike's local space. Legs and arms
## are two-segment limbs solved analytically each tick so feet stay on the pedals and hands on the
## bars. Posture: torso angle blends from upright-ish to tucked with crouch.

const HIP := Vector3(0, 0.915, 0.20)
const HIP_HALF_WIDTH := 0.09
const SHOULDER_HALF_WIDTH := 0.18
const TORSO_LENGTH := 0.48
const THIGH := 0.43
const SHIN := 0.43
const UPPER_ARM := 0.31
const FOREARM := 0.29
const TORSO_UP_RAD := 0.90  # about 52 degrees from horizontal
const TORSO_TUCK_RAD := 0.52  # about 30 degrees
const ANKLE_OVER_PEDAL := Vector3(0, 0.10, 0.10)
const HOOD_LOCAL := Vector3(0.21, -0.01, -0.08)  # in the bike frame relative to BAR_CENTER

const JERSEY := Color(0.86, 0.22, 0.16)
const SHORTS := Color(0.08, 0.08, 0.10)
const SKIN := Color(0.80, 0.60, 0.46)
const SHOE := Color(0.92, 0.92, 0.90)
const HELMET := Color(0.95, 0.95, 0.96)

var _torso: MeshInstance3D
var _head: MeshInstance3D
var _helmet: MeshInstance3D
var _pelvis: MeshInstance3D
var _thigh: Array[MeshInstance3D] = []
var _shin: Array[MeshInstance3D] = []
var _knee: Array[MeshInstance3D] = []
var _foot: Array[MeshInstance3D] = []
var _upper: Array[MeshInstance3D] = []
var _fore: Array[MeshInstance3D] = []
var _elbow: Array[MeshInstance3D] = []
var _hand: Array[MeshInstance3D] = []
var _shoulders: MeshInstance3D


func _init() -> void:
	var o := Vector3.ZERO
	_pelvis = MeshParts.ball(self, HIP, 0.1, SHORTS, Vector3(1.4, 0.9, 1.1))
	_torso = MeshParts.limb(self, o, Vector3.UP, 0.15, 0.125, JERSEY)
	_shoulders = MeshParts.ball(self, o, 0.075, JERSEY, Vector3(2.3, 1.0, 1.1))
	_head = MeshParts.ball(self, o, 0.1, SKIN, Vector3(0.78, 1.1, 1.0))
	_helmet = MeshParts.ball(self, o, 0.115, HELMET, Vector3(0.9, 0.78, 1.25))
	for i in 2:
		_thigh.append(MeshParts.limb(self, o, Vector3.UP, 0.08, 0.058, SHORTS))
		_shin.append(MeshParts.limb(self, o, Vector3.UP, 0.055, 0.04, SKIN))
		_knee.append(MeshParts.ball(self, o, 0.058, SKIN))
		_foot.append(MeshParts.limb(self, o, Vector3.UP, 0.04, 0.04, SHOE))
		_upper.append(MeshParts.limb(self, o, Vector3.UP, 0.05, 0.042, JERSEY))
		_fore.append(MeshParts.limb(self, o, Vector3.UP, 0.04, 0.032, SKIN))
		_elbow.append(MeshParts.ball(self, o, 0.043, SKIN))
		_hand.append(MeshParts.ball(self, o, 0.04, Color(0.1, 0.1, 0.1)))


static func pedal_position(side: float, crank: float) -> Vector3:
	var a := crank if side > 0.0 else crank + PI
	return Vector3(side * BikeVisual.PEDAL_X, BikeVisual.BOTTOM_BRACKET.y - BikeVisual.CRANK_LENGTH * cos(a), BikeVisual.CRANK_LENGTH * sin(a))


## Two-segment limb: the middle joint between a and b, bending toward bend_dir.
static func solve_joint(a: Vector3, b: Vector3, l1: float, l2: float, bend_dir: Vector3) -> Vector3:
	var to_b := b - a
	var d := clampf(to_b.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var axis := to_b.normalized()
	var along := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var height := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var perp := (bend_dir - axis * bend_dir.dot(axis)).normalized()
	return a + axis * along + perp * height


func pose(crank: float, crouch: float, steer_xf: Transform3D) -> void:
	var tilt := lerpf(TORSO_UP_RAD, TORSO_TUCK_RAD, clampf(crouch, 0.0, 1.0))
	var dir := Vector3(0, sin(tilt), -cos(tilt))
	var shoulder_c := HIP + dir * TORSO_LENGTH
	_flat(_torso, HIP, shoulder_c, 1.35)
	_shoulders.position = shoulder_c
	var head_c := shoulder_c + dir * 0.07 + Vector3(0, 0.10, -0.06)
	_head.position = head_c
	_helmet.position = head_c + Vector3(0, 0.035, 0.025)
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		_pose_leg(i, side, crank)
		_pose_arm(i, side, shoulder_c, steer_xf)


func _pose_leg(i: int, side: float, crank: float) -> void:
	var hip := HIP + Vector3(side * HIP_HALF_WIDTH, -0.02, 0)
	var pedal := pedal_position(side, crank)
	var ankle := pedal + ANKLE_OVER_PEDAL
	var knee := solve_joint(hip, ankle, THIGH, SHIN, Vector3(side * 0.12, 0.15, -1.0))
	MeshParts.place(_thigh[i], hip, knee)
	MeshParts.place(_shin[i], knee, ankle)
	_knee[i].position = knee
	MeshParts.place(_foot[i], ankle + Vector3(0, -0.035, 0.05), pedal + Vector3(0, 0.03, -0.12))


func _pose_arm(i: int, side: float, shoulder_c: Vector3, steer_xf: Transform3D) -> void:
	var shoulder := shoulder_c + Vector3(side * SHOULDER_HALF_WIDTH, -0.02, 0)
	var local_hood := BikeVisual.BAR_CENTER - BikeVisual.HEAD_BOTTOM + Vector3(side * HOOD_LOCAL.x, HOOD_LOCAL.y + 0.02, HOOD_LOCAL.z)
	var hand := steer_xf * local_hood
	var elbow := solve_joint(shoulder, hand, UPPER_ARM, FOREARM, Vector3(side * 0.7, -0.6, 0.3))
	MeshParts.place(_upper[i], shoulder, elbow)
	MeshParts.place(_fore[i], elbow, hand)
	_elbow[i].position = elbow
	_hand[i].position = hand


func _flat(mi: MeshInstance3D, a: Vector3, b: Vector3, x_scale: float) -> void:
	MeshParts.place(mi, a, b)
	mi.transform.basis.x *= x_scale
