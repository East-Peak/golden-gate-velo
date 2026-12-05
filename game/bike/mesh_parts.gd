class_name MeshParts
extends RefCounted
## Primitive meshes placed by endpoints, for building the bike and rider in code.


## A unit-height cylinder stretched between a and b (tapered if the radii differ).
static func limb(parent: Node3D, a: Vector3, b: Vector3, r_top: float, r_bottom: float, color: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bottom
	m.height = 1.0
	m.radial_segments = 12
	m.rings = 1
	return _add(parent, m, color, a, b)


static func tube(parent: Node3D, a: Vector3, b: Vector3, radius: float, color: Color) -> MeshInstance3D:
	return limb(parent, a, b, radius, radius, color)


## Re-aims a limb or tube made by this class from a to b.
static func place(mi: Node3D, a: Vector3, b: Vector3) -> void:
	var dir := b - a
	var length := maxf(dir.length(), 0.0001)
	var y := dir / length
	var x := y.cross(Vector3.RIGHT)
	if x.length() < 0.1:
		x = y.cross(Vector3.FORWARD)
	x = x.normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x, y * length, z), (a + b) * 0.5)


static func ball(parent: Node3D, pos: Vector3, radius: float, color: Color, stretch: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = 16
	m.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Look.material(color)
	mi.scale = stretch * radius
	mi.position = pos
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Look.material(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _add(parent: Node3D, mesh: Mesh, color: Color, a: Vector3, b: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Look.material(color)
	parent.add_child(mi)
	place(mi, a, b)
	return mi


## A tube of oval cross-section (diameters fore_aft and side) between a and b, for the frame.
static func oval_tube(parent: Node3D, a: Vector3, b: Vector3, fore_aft: float, side: float, color: Color) -> MeshInstance3D:
	var mi := tube(parent, a, b, 0.5, color)
	place_oval(mi, a, b, fore_aft, side)
	return mi


## Re-aims a unit-diameter limb or tube and sets its cross-section diameters.
static func place_oval(mi: Node3D, a: Vector3, b: Vector3, fore_aft: float, side: float) -> void:
	place(mi, a, b)
	mi.transform.basis.x *= fore_aft
	mi.transform.basis.z *= side


## An ellipsoid with the given semi-axes, rotated by rot.
static func ellipsoid(parent: Node3D, color: Color) -> MeshInstance3D:
	return ball(parent, Vector3.ZERO, 1.0, color)
