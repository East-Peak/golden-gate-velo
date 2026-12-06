class_name RiderRig
extends Node3D
## The rider: a rigged character (game/rider/assets/rider.glb, see data/SOURCES.md) in kit, posed
## every tick by RiderBody from the bike's contact points. This node only moves bones: it sets the
## trunk, neck and head rotations and the pelvis position directly, places the ankle, wrist and
## pole targets for a TwoBoneIK3D (legs and arms), and hands foot and hand rotations to a
## LimbAligner that runs after the IK. Rig space is the bike visual's local space.

const MODEL := preload("res://game/rider/assets/rider.glb")
const KIT := {
	"jersey": Color(0.55, 0.012, 0.02), "bibs": Color(0.07, 0.07, 0.09), "skin": Color(0.74, 0.53, 0.39),
	"sock": Color(0.88, 0.88, 0.87), "shoe": Color(0.86, 0.86, 0.84), "glove": Color(0.08, 0.08, 0.09),
	"helmet": Color(0.88, 0.89, 0.90), "lens": Color(0.10, 0.16, 0.30), "sole": Color(0.04, 0.04, 0.05),
	"vent": Color(0.05, 0.05, 0.06),
}
const SIDE_BONES := ["thigh", "calf", "foot", "ball", "clavicle", "upperarm", "lowerarm", "hand", "index_01", "pinky_01"]
const TRUNK := ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01", "Head"]
## Fingers wrapped around the bars: curl per knuckle (degrees), base to tip.
const FINGER_CURL := {"index": [45.0, 60.0, 40.0], "middle": [50.0, 62.0, 40.0], "ring": [55.0, 62.0, 40.0], "pinky": [60.0, 60.0, 40.0], "thumb": [15.0, 25.0, 20.0]}
const LIMBS := [["thigh", "calf", "foot", "ankle", "knee_pole"], ["upperarm", "lowerarm", "hand", "wrist", "elbow_pole"]]

var body: RiderBody
var _skeleton: Skeleton3D
var _model: Node3D
var _aligner: LimbAligner
var _targets := {}  # target name -> Node3D in rig space
var _to_rig: Transform3D  # skeleton space to rig space
var _rest_rig := {}  # bone name -> rest global basis in rig space


func _init(fit: RiderFit, tuning: Tuning) -> void:
	name = "Rider"
	_model = MODEL.instantiate()
	_model.rotation.y = PI  # the model faces +z; the bike faces -z
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D")[0]
	# The IK runs once per pose() rather than every rendered frame: the pose only changes when the
	# bike poses the rider, and every IK pass re-skins the mesh.
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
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
	_lengthen_arms()
	_dress()
	_add_ik()
	_curl_fingers()


## Steps the body's springs and returns the roll the bike should add under the rider.
func advance(state: BikeState, pedaling: bool, sprinting: bool, grade: float, crank: float, dt: float) -> float:
	return body.advance(state, pedaling, sprinting, grade, crank, dt)


## Poses the skeleton on the bike's contact points (see RiderBody.solve).
func pose(contacts: Dictionary) -> void:
	var out := body.solve(contacts)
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
	for key in _targets:
		_targets[key].position = out[key]
	for bone in ["foot_l", "foot_r", "hand_l", "hand_r"]:
		_aligner.targets[_skeleton.find_bone(bone)] = from_rig * (out[bone] as Basis) * (_rest_rig[bone] as Basis)
	_skeleton.advance(0.0)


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


## Moves the forearm and hand bones out along their rest direction (see RiderBody.ARM_LENGTH_SCALE).
func _lengthen_arms() -> void:
	for side in ["_l", "_r"]:
		for bone in ["lowerarm", "hand"]:
			var i := _skeleton.find_bone(bone + side)
			_skeleton.set_bone_pose_position(i, _skeleton.get_bone_rest(i).origin * RiderBody.ARM_LENGTH_SCALE)


## Bends each finger joint toward the palm about the axis across it (rest pose: palms down).
func _curl_fingers() -> void:
	for side in ["_l", "_r"]:
		for finger in FINGER_CURL:
			for k in 3:
				var i := _skeleton.find_bone("%s_%02d%s" % [finger, k + 1, side])
				var rest := _skeleton.get_bone_global_rest(i)
				var child := _skeleton.get_bone_global_rest(_skeleton.find_bone("%s_%02d%s" % [finger, k + 2, side] if k < 2 else "%s_04_leaf%s" % [finger, side]))
				var along := (child.origin - rest.origin).normalized()
				var axis := along.cross(Vector3.DOWN).normalized()
				var local_axis := rest.basis.inverse() * axis
				var curl := deg_to_rad(FINGER_CURL[finger][k])
				_aligner.fixed[i] = _skeleton.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion(local_axis.normalized(), curl)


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
