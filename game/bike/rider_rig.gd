class_name RiderRig
extends Node3D
## The rider: a rigged character (game/rider/assets/rider.glb, see data/SOURCES.md) in kit. The
## body is simulated and solved by RiderBody on physics ticks, from the bike's contact points, and
## the skeleton is drawn every rendered frame at the same moment between ticks as the physics-
## interpolated bike parts, so feet and hands stay on the pedals and bars at any frame rate:
## - the ankle, wrist and pole targets of a TwoBoneIK3D (legs and arms) are nodes placed on ticks,
##   which physics interpolation carries between them (the IK reads them interpolated, and runs
##   every frame);
## - the trunk, neck and head rotations, the pelvis position, and the foot and hand rotations and
##   finger curls a LimbAligner applies after the IK are set each frame from the last two solves
##   blended at the interpolation fraction (PoseBlend).
## Rig space is the bike visual's local space.

const MODEL := preload("res://game/rider/assets/rider.glb")
const KIT := {
	"jersey": Color(0.55, 0.012, 0.02), "bibs": Color(0.07, 0.07, 0.09), "skin": Color(0.74, 0.53, 0.39),
	"sock": Color(0.88, 0.88, 0.87), "shoe": Color(0.86, 0.86, 0.84), "glove": Color(0.08, 0.08, 0.09),
	"helmet": Color(0.88, 0.89, 0.90), "lens": Color(0.10, 0.16, 0.30), "sole": Color(0.04, 0.04, 0.05),
	"vent": Color(0.05, 0.05, 0.06),
}
const SIDE_BONES := ["thigh", "calf", "foot", "ball", "clavicle", "upperarm", "lowerarm", "hand", "index_01", "pinky_01"]
const TRUNK := ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01", "Head"]
const LIMBS := [["thigh", "calf", "foot", "ankle", "knee_pole"], ["upperarm", "lowerarm", "hand", "wrist", "elbow_pole"]]

var body: RiderBody
var _skeleton: Skeleton3D
var _model: Node3D
var _aligner: LimbAligner
var _targets := {}  # target name -> Node3D in rig space
var _to_rig: Transform3D  # skeleton space to rig space
var _rest_rig := {}  # bone name -> rest global basis in rig space
var _curl_axes := {}  # finger bone index -> [rest local rotation, curl axis in the bone's axes, finger, joint]
var _solved := {}  # this tick's solve
var _solved_before := {}  # the previous tick's


func _init(fit: RiderFit, tuning: Tuning) -> void:
	name = "Rider"
	_model = MODEL.instantiate()
	_model.rotation.y = PI  # the model faces +z; the bike faces -z
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D")[0]
	var rest := {}
	_to_rig = _skeleton_to_rig()
	for bone in _rest_bone_names():
		rest[bone] = _to_rig * _skeleton.get_bone_global_rest(_skeleton.find_bone(bone)).origin
	rest.shoe_sole = Vector3(0.0, _shoe_sole_y(), 0.0)
	body = RiderBody.new(fit, tuning, rest)
	_model.scale = Vector3.ONE * body.scale
	_to_rig = _skeleton_to_rig()
	var turn := _to_rig.basis.orthonormalized()
	for bone in TRUNK + ["foot_l", "foot_r", "hand_l", "hand_r"]:
		_rest_rig[bone] = turn * _skeleton.get_bone_global_rest(_skeleton.find_bone(bone)).basis
	_dress()
	_add_ik()
	_find_curl_axes(tuning.thumb_pad_palm_share)


## Steps the body's springs and returns the roll the bike should add under the rider.
func advance(state: BikeState, pedaling: bool, sprinting: bool, grade: float, crank: float, dt: float) -> float:
	return body.advance(state, pedaling, sprinting, grade, crank, dt)


## Solves the body on this tick's contact points (see RiderBody.solve) and moves the IK targets;
## the rest of the skeleton follows in _process. snap (after a teleport) drops the previous tick so
## nothing is blended across the jump.
func pose(contacts: Dictionary, snap: bool = false) -> void:
	_solved_before = _solved if not snap else {}
	_solved = body.solve(contacts)
	for key in _targets:
		_targets[key].position = _solved[key]
		if snap:
			_targets[key].reset_physics_interpolation()


## Where the base of the head is in the world, as drawn this frame (a look-around camera orbits it).
func head_position() -> Vector3:
	var bone := _skeleton.find_bone("Head")
	return _skeleton.get_global_transform_interpolated() * _skeleton.get_bone_global_pose(bone).origin


func _process(_delta: float) -> void:
	if _solved.is_empty():
		return
	var f := Engine.get_physics_interpolation_fraction() if is_physics_interpolated_and_enabled() else 1.0
	_apply(PoseBlend.blend(_solved_before, _solved, f))


func _apply(out: Dictionary) -> void:
	var turn := _to_rig.basis.orthonormalized()
	var from_rig := turn.inverse()
	var globals := {}
	for bone in TRUNK:
		var i := _skeleton.find_bone(bone)
		var parent := _skeleton.get_bone_parent(i)
		var want: Basis = from_rig * (out.bones[bone] as Basis) * (_rest_rig[bone] as Basis)
		globals[i] = want
		var parent_basis: Basis = globals[parent] if globals.has(parent) else _skeleton.get_bone_global_rest(parent).basis
		_skeleton.set_bone_pose_rotation(i, (parent_basis.inverse() * want).get_rotation_quaternion())
	var pelvis := _skeleton.find_bone("pelvis")
	var root_rest := _skeleton.get_bone_global_rest(_skeleton.get_bone_parent(pelvis))
	_skeleton.set_bone_pose_position(pelvis, root_rest.affine_inverse() * (_to_rig.affine_inverse() * (out.pelvis as Vector3)))
	for bone in ["foot_l", "foot_r", "hand_l", "hand_r"]:
		_aligner.targets[_skeleton.find_bone(bone)] = from_rig * (out[bone] as Basis) * (_rest_rig[bone] as Basis)
	for i: int in _curl_axes:
		var c: Array = _curl_axes[i]
		var curl: float = deg_to_rad((out.fingers[c[2]] as Vector3)[c[3]])
		_aligner.fixed[i] = (c[0] as Quaternion) * Quaternion(c[1], curl)


func _rest_bone_names() -> Array:
	var names := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head"]
	for bone in SIDE_BONES:
		names.append(bone + "_l")
		names.append(bone + "_r")
	return names


## The lowest point of the shoes in rig space (unscaled; the model only turns about y).
func _shoe_sole_y() -> float:
	var y := INF
	for mi: MeshInstance3D in _model.find_children("shoe_*", "MeshInstance3D"):
		y = minf(y, (_to_rig * mi.transform * mi.get_aabb()).position.y)
	return y


func _skeleton_to_rig() -> Transform3D:
	var m := Transform3D()
	var n: Node = _skeleton
	while n != self:
		m = (n as Node3D).transform * m
		n = n.get_parent()
	return m


## The axis each finger joint bends about (see RiderBody.curl_axis; rest pose: palms down).
func _find_curl_axes(thumb_pad_palm_share: float) -> void:
	for side in ["_l", "_r"]:
		var across := _bone_rest_origin("pinky_01" + side) - _bone_rest_origin("index_01" + side)
		for finger in RiderBody.FINGERS:
			for k in 3:
				var i := _skeleton.find_bone("%s_%02d%s" % [finger, k + 1, side])
				var rest := _skeleton.get_bone_global_rest(i)
				var child := _bone_rest_origin("%s_%02d%s" % [finger, k + 2, side] if k < 2 else "%s_04_leaf%s" % [finger, side])
				var along := (child - rest.origin).normalized()
				var axis := RiderBody.curl_axis(along, Vector3.DOWN, across, thumb_pad_palm_share) if finger == "thumb" else RiderBody.curl_axis(along, Vector3.DOWN, across)
				var local_axis := (rest.basis.inverse() * axis).normalized()
				_curl_axes[i] = [_skeleton.get_bone_rest(i).basis.get_rotation_quaternion(), local_axis, finger, k]


func _bone_rest_origin(bone: String) -> Vector3:
	return _skeleton.get_bone_global_rest(_skeleton.find_bone(bone)).origin


func _dress() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D"):
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, Look.material(KIT[mi.mesh.surface_get_name(s)]))


func _add_ik() -> void:
	var ik := TwoBoneIK3D.new()
	_skeleton.add_child(ik)
	ik.setting_count = 4
	var n := 0
	for limb in LIMBS:
		for side in ["_l", "_r"]:
			for key in [limb[3], limb[4]]:
				var target := Node3D.new()
				target.name = key + side
				add_child(target)
				_targets[key + side] = target
			ik.set_root_bone_name(n, limb[0] + side)
			ik.set_middle_bone_name(n, limb[1] + side)
			ik.set_end_bone_name(n, limb[2] + side)
			ik.set_target_node(n, ik.get_path_to(_targets[limb[3] + side]))
			ik.set_pole_node(n, ik.get_path_to(_targets[limb[4] + side]))
			n += 1
	_aligner = LimbAligner.new()
	_skeleton.add_child(_aligner)
