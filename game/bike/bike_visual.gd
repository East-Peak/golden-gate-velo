class_name BikeVisual
extends Node3D
## A WorldTour road bike drawn from data/rider/fit.json, true size, with the rider on it. Local
## space: forward is -Z, up is +Y, the origin is on the ground midway between the wheels. All the
## geometry comes from the fit file (frame joints, tube sizes, wheels, cockpit); nothing is a
## literal here except colors. The rider holds on through named contact points (pedal spindles,
## grips, saddle), reported by contacts() in this node's space; the bike can rock under a standing
## rider about its ground line (the _rock pivot).

const FRAME := Color(0.17, 0.19, 0.23)
const FRAME_ACCENT := Color(0.78, 0.12, 0.14)
const BLACK := Color(0.08, 0.08, 0.09)
const SILVER := Color(0.66, 0.68, 0.70)
const RIM := Color(0.15, 0.15, 0.17)
const CONTACT_SHADOW_W := 0.75
const CONTACT_SHADOW_PAD := 0.9  # beyond the axles, so the ellipse covers the tire patches
const CONTACT_SHADOW_LIFT := 0.03
const MAX_BAR_ANGLE := 0.40  # radians at a walking pace, fading with speed
const COAST_CRANK_RATE := 6.0
const PEDAL_CRANK_RATE := 12.0

var fit: RiderFit
var rider: RiderRig
var _tuning: Tuning
var _rock: Node3D  # pivot on the ground line: the bike rolls here under the rider
var _frame: Node3D  # the fit's bottom bracket origin, placed so wheels touch the ground
var _steer: Node3D
var _crank: Node3D
var _rear_wheel: Node3D
var _front_wheel: Node3D
var _head_bottom: Vector3
var _head_axis: Vector3
var _visual_crank: float = 0.0
var _markers := {}  # contact name -> Node3D on the bike part it belongs to
var debug := {}  # review override of what the rider does: {speed, crank, lean}; empty in play


func _init(fit_: RiderFit, tuning: Tuning) -> void:
	fit = fit_
	_tuning = tuning
	var wheels: Dictionary = fit.raw.bike.wheels
	_rock = Node3D.new()
	add_child(_rock)
	_frame = Node3D.new()
	_frame.position = Vector3(0.0, wheels.bb_height_above_ground, _midpoint_z())
	_rock.add_child(_frame)
	_head_bottom = RiderFit.fp(Vector3(fit.joint("head_tube_bottom").x, fit.joint("head_tube_bottom").y, 0.0))
	var top := RiderFit.fp(Vector3(fit.joint("head_tube_top").x, fit.joint("head_tube_top").y, 0.0))
	_head_axis = (top - _head_bottom).normalized()
	_build_frame()
	_build_cockpit_and_fork()
	_build_drivetrain()
	_add_markers()
	rider = RiderRig.new(fit, tuning)
	add_child(rider)
	_add_contact_shadow()


## Poses everything for this tick. dt = 0 snaps (after a teleport).
func pose(state: BikeState, pedaling: bool, sprinting: bool, grade: float, dt: float) -> void:
	_rear_wheel.rotation.x = -state.wheel
	_front_wheel.rotation.x = -state.wheel
	var bar_angle := -state.steer * MAX_BAR_ANGLE / (1.0 + state.speed * 0.5)
	_steer.transform = Transform3D(Basis(_head_axis, bar_angle), _head_bottom)
	var target := state.crank
	if not debug.is_empty():
		state = state.duplicate()
		state.speed = debug.speed
		state.lean = debug.lean
		pedaling = false
		target = debug.crank
	elif rider.body.feet_down:
		target = _visual_crank if rider.body.walking else RiderBody.READY_CRANK
	elif not pedaling:
		var coast_pose := RiderFit.choose_pose(_tuning, state.speed, sprinting, pedaling, grade, state.lean)
		target = RiderFit.coast_crank(coast_pose, state.lean, _visual_crank)
	var rate := PEDAL_CRANK_RATE if pedaling else COAST_CRANK_RATE
	_visual_crank = target if dt == 0.0 else lerp_angle(_visual_crank, target, clampf(dt * rate, 0.0, 1.0))
	_crank.rotation.x = -_visual_crank
	_rock.rotation.z = -rider.advance(state, pedaling, sprinting, grade, _visual_crank, dt)
	rider.pose(contacts())


## Where the rider touches the bike, in this node's space: pedal_l/r (spindle centers, oriented
## with the frame), grip_<hood|drop|tops|tuck>_<l|r> (palm on the bars, turning with them),
## saddle (the sit point) and upright (the bottom bracket as if the bike did not rock).
func contacts() -> Dictionary:
	var out := {"upright": Transform3D(Basis(), _frame.position)}
	for key in _markers:
		out[key] = _in_visual(_markers[key])
	var frame_basis := _in_visual(_frame).basis
	for key in ["pedal_l", "pedal_r", "saddle"]:
		out[key] = Transform3D(frame_basis, (out[key] as Transform3D).origin)
	return out


func _in_visual(node: Node3D) -> Transform3D:
	var m := Transform3D()
	var n: Node3D = node
	while n != self:
		m = n.transform * m
		n = n.get_parent()
	return m


func _add_markers() -> void:
	var length: float = fit.crank_length
	for side in [-1.0, 1.0]:
		var key := "r" if side > 0.0 else "l"
		_add_marker(_crank, "pedal_" + key, Vector3(side * RiderFit.ANKLE_HALF_SPACING, -length * side, 0.0))
		for kind in RiderBody.GRIP_KINDS:
			var grip := fit.contact({"hood": "hood_grip", "drop": "drop_grip", "tops": "tops_grip", "tuck": "tops_grip"}[kind])
			var at := RiderFit.fp(Vector3(grip.x, grip.y, side * RiderFit.HAND_HALF_WIDTH[kind])) - _head_bottom
			_add_marker(_steer, "grip_%s_%s" % [kind, key], at)
	var sit := fit.contact("saddle_sit")
	_add_marker(_frame, "saddle", RiderFit.fp(Vector3(sit.x, sit.y, 0.0)))


func _add_marker(parent: Node3D, key: String, at: Vector3) -> void:
	var m := Node3D.new()
	m.name = key
	m.position = at
	parent.add_child(m)
	_markers[key] = m


func _midpoint_z() -> float:
	return (fit.joint("rear_axle").x + fit.joint("front_axle").x) * 0.5


# --- frame -----------------------------------------------------------------------------------

func _pt(name: String, z: float = 0.0) -> Vector3:
	var j := fit.joint(name)
	return RiderFit.fp(Vector3(j.x, j.y, z))


func _xy(v: Vector2, z: float = 0.0) -> Vector3:
	return RiderFit.fp(Vector3(v.x, v.y, z))


func _tube_size(name: String) -> Vector2:
	var s: Variant = fit.raw.bike.tubes[name]
	return Vector2(s[0], s[1]) if s is Array else Vector2(s, s)


func _frame_tube(parent: Node3D, a: Vector3, b: Vector3, tube: String, color: Color = FRAME) -> void:
	var s := _tube_size(tube)
	MeshParts.oval_tube(parent, a, b, s.x, s.y, color)


func _build_frame() -> void:
	var tubes: Dictionary = fit.raw.bike.tubes
	var geo: Dictionary = fit.raw.bike.geometry
	var bb := _pt("bb")
	var ht_top := _pt("head_tube_top")
	var ht_bottom := _pt("head_tube_bottom")
	var sta := deg_to_rad(geo.seat_tube_angle_deg)
	var along_seat := func(d: float) -> Vector3: return _xy(Vector2(-cos(sta), sin(sta)) * d)
	var hta_dir := (ht_top - ht_bottom).normalized()
	var rear_axle := _pt("rear_axle")
	_frame_tube(_frame, bb, ht_bottom + hta_dir * 0.045, "down_tube")
	_frame_tube(_frame, along_seat.call(0.44), ht_top - hta_dir * 0.03, "top_tube")
	_frame_tube(_frame, bb, _pt("seat_tube_top"), "seat_tube")
	MeshParts.tube(_frame, ht_bottom, ht_top, tubes.head_tube_outer * 0.5, FRAME)
	var hub_half: float = fit.raw.bike.wheels.hub_spacing_rear * 0.5
	for side in [-1.0, 1.0]:
		var z: float = side
		_frame_tube(_frame, bb + Vector3(z * 0.03, 0, 0), rear_axle + Vector3(z * hub_half, 0, 0), "chainstay")
		_frame_tube(_frame, along_seat.call(0.42) + Vector3(z * 0.015, 0, 0), rear_axle + Vector3(z * hub_half, 0, 0), "seatstay")
	var post_xy: Vector2 = Vector2(-cos(sta), sin(sta)) * fit.raw.fit.saddle_height_bb_to_top_along_seat_tube
	var clamp_xy: Vector2 = post_xy - Vector2(0, fit.raw.bike.saddle.top_to_rail)
	_frame_tube(_frame, _pt("seat_tube_top"), _xy(clamp_xy), "seatpost_aero", SILVER)
	var saddle: Dictionary = fit.raw.bike.saddle
	var nose: Array = saddle.nose_xy
	var center := Vector2(nose[0] - saddle.length * 0.5, nose[1] - saddle.top_to_rail * 0.5)
	MeshParts.box(_frame, _xy(center), Vector3(saddle.width, saddle.top_to_rail, saddle.length), BLACK)
	_rear_wheel = _build_wheel(_frame, rear_axle, fit.raw.bike.wheels.rim_depth_rear)


func _build_cockpit_and_fork() -> void:
	_steer = Node3D.new()
	_frame.add_child(_steer)
	var o := _head_bottom
	var tubes: Dictionary = fit.raw.bike.tubes
	var cockpit: Dictionary = fit.raw.bike.cockpit
	var ht_top := _pt("head_tube_top")
	var clamp := _pt("stem_clamp_center")
	var bar := _pt("bar_center")
	MeshParts.tube(_steer, ht_top - o, clamp - o, tubes.steerer * 0.5, SILVER)
	MeshParts.tube(_steer, clamp - o, bar - o, 0.017, BLACK)  # stem
	var half: float = cockpit.bar_width_cc * 0.5
	var r: float = cockpit.bar_tube_diameter * 0.5
	var drop: float = cockpit.bar_drop
	var reach: float = cockpit.bar_reach
	var bar_xy := fit.joint("bar_center")
	MeshParts.tube(_steer, bar - o + Vector3(-half, 0, 0), bar - o + Vector3(half, 0, 0), r, BLACK)
	var hood_xy: Array = cockpit.hood_grip_xy
	for side in [-1.0, 1.0]:
		var z: float = side * half
		var pts: Array[Vector3] = [
			_xy(bar_xy, z), _xy(bar_xy + Vector2(reach, 0.0), z), _xy(bar_xy + Vector2(reach + 0.025, -0.03), z),
			_xy(bar_xy + Vector2(reach + 0.025, -drop * 0.55), z), _xy(bar_xy + Vector2(reach, -drop), z),
			_xy(bar_xy + Vector2(reach - 0.07, -drop), z),
		]
		for i in pts.size() - 1:
			MeshParts.tube(_steer, pts[i] - o, pts[i + 1] - o, r, BLACK)
		var hood_back := _xy(bar_xy + Vector2(reach - 0.005, 0.0), z)
		var hood_front := _xy(Vector2(hood_xy[0] + 0.03, hood_xy[1] + 0.002), z)
		MeshParts.oval_tube(_steer, hood_back - o, hood_front - o, 0.045, 0.036, BLACK)
	var crown_pt := _pt("head_tube_bottom") - o
	var axle := _pt("front_axle") - o
	for side in [-1.0, 1.0]:
		var z: float = side
		var s := _tube_size("fork_blade")
		MeshParts.oval_tube(_steer, crown_pt + Vector3(z * 0.045, 0, 0), axle + Vector3(z * 0.05, 0, 0), s.x, s.y, FRAME)
	_front_wheel = _build_wheel(_steer, _pt("front_axle") - o, fit.raw.bike.wheels.rim_depth_front)


func _build_wheel(parent: Node3D, center: Vector3, rim_depth: float) -> Node3D:
	var w: Dictionary = fit.raw.bike.wheels
	var hub := Node3D.new()
	hub.position = center
	parent.add_child(hub)
	var outer: float = w.tire_outer_radius
	var tire_w: float = w.tire_width
	var tire := TorusMesh.new()
	tire.outer_radius = outer
	tire.inner_radius = outer - tire_w
	tire.rings = 56
	tire.ring_segments = 10
	var tire_node := MeshInstance3D.new()
	tire_node.mesh = tire
	tire_node.material_override = Look.material(BLACK)
	tire_node.rotation.z = PI * 0.5
	hub.add_child(tire_node)
	var bead: float = w.bead_seat_diameter * 0.5
	var rim := TorusMesh.new()
	rim.outer_radius = bead
	rim.inner_radius = bead - rim_depth
	rim.rings = 56
	rim.ring_segments = 8
	var rim_node := MeshInstance3D.new()
	rim_node.mesh = rim
	rim_node.material_override = Look.material(RIM)
	rim_node.scale = Vector3(1.0, w.rim_outer_width / (rim_depth), 1.0)
	rim_node.rotation.z = PI * 0.5
	hub.add_child(rim_node)
	var spoke_r := bead - rim_depth
	for k in 4:
		var a := k * PI * 0.25
		var d := Vector3(0, cos(a), sin(a)) * spoke_r
		MeshParts.tube(hub, -d, d, 0.0018, SILVER)
	MeshParts.tube(hub, Vector3(-0.05, 0, 0), Vector3(0.05, 0, 0), 0.012, SILVER)
	MeshParts.box(hub, Vector3(0, bead - rim_depth * 0.5, 0), Vector3(0.006, 0.05, 0.03), FRAME_ACCENT)  # marker so spin reads
	return hub


func _add_contact_shadow() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(CONTACT_SHADOW_W, absf(fit.joint("front_axle").x - fit.joint("rear_axle").x) + CONTACT_SHADOW_PAD)
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadow"
	mi.mesh = plane
	mi.position = Vector3(0.0, CONTACT_SHADOW_LIFT, 0.0)
	mi.material_override = Look.contact_shadow_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_drivetrain() -> void:
	var d: Dictionary = fit.raw.bike.drivetrain
	_crank = Node3D.new()
	_crank.position = _pt("bb")
	_frame.add_child(_crank)
	var q: float = d.q_factor * 0.5
	var length: float = fit.crank_length
	MeshParts.tube(_crank, Vector3(-q, 0, 0), Vector3(q, 0, 0), 0.012, SILVER)
	var ring := CylinderMesh.new()
	ring.top_radius = d.chainring_pitch_radius
	ring.bottom_radius = d.chainring_pitch_radius
	ring.height = 0.004
	var ring_node := MeshInstance3D.new()
	ring_node.mesh = ring
	ring_node.material_override = Look.material(BLACK)
	ring_node.rotation.z = PI * 0.5
	ring_node.position = Vector3(q - 0.02, 0, 0)
	_crank.add_child(ring_node)
	for side in [1.0, -1.0]:
		var x: float = side * q
		var arm_end := Vector3(x, -length if side > 0 else length, 0)
		MeshParts.oval_tube(_crank, Vector3(x, 0, 0), arm_end, d.crank_arm_width, d.crank_arm_thickness, SILVER)
	var ring_r: float = d.chainring_pitch_radius
	var cog_r: float = (d.cog11_radius + d.cog30_radius) * 0.5
	var rear := _pt("rear_axle")
	var chain_x := q - 0.02
	for sign in [1.0, -1.0]:
		var from := Vector3(chain_x, sign * ring_r, 0) + _crank.position
		var to := Vector3(chain_x, rear.y - _crank.position.y + sign * cog_r, rear.z) + _crank.position
		MeshParts.tube(_frame, from, to, 0.003, BLACK)
