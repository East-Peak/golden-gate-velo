class_name LandmarkPlacement
extends RefCounted
## Where a landmark node sits. The world draws heights times the exaggeration e. A terrain landmark keeps its true
## shape and stands at base_y * e on the stretched ground. A datum landmark (the bridge) has its Y scale set to e, so
## its deck stays on the stretched road at any slider value while its towers grow with the hills.


static func transform_for(spec: LandmarkSpec, e: float) -> Transform3D:
	if spec.base == "datum":
		return Transform3D(Basis.from_scale(Vector3(1.0, e, 1.0)), Vector3(spec.anchor.x, 0.0, spec.anchor.y))
	return Transform3D(Basis(), Vector3(spec.anchor.x, spec.base_y * e, spec.anchor.y))
