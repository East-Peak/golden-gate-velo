class_name LimbAligner
extends SkeletonModifier3D
## Runs after the two-bone IK has put the ankles and wrists on their targets: turns each foot and
## hand to the orientation RiderRig asks for (flat on the pedal with the stroke's ankling, wrapped
## around the grip), about the joint the IK placed, and sets the fixed finger curl. The fingers are
## set here, after the IK, because the IK leaves the bones below its chain at their rest pose.

var targets := {}  # bone index -> Basis in skeleton space
var fixed := {}  # bone index -> local rotation (Quaternion), set every tick


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	for bone: int in targets:
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.orthonormalized()
		skeleton.set_bone_pose_rotation(bone, (parent.inverse() * (targets[bone] as Basis)).get_rotation_quaternion())
	for bone: int in fixed:
		skeleton.set_bone_pose_rotation(bone, fixed[bone])
