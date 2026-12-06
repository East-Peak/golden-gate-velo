class_name BikeVisual
extends Node3D
## The road bike (game/bike/assets/road_bike.glb, see data/SOURCES.md) with the rider on it. Local
## space: forward is -Z, up is +Y, the origin is on the ground midway between the wheels, the same
## space the glb is modeled in. The glb's parts are moved, never rebuilt: wheels spin, the crank
## turns with the pedals held level, the steer assembly turns about the head tube. Where the rider
## touches the bike comes from road_bike.json, read at load, as named contact points (pedal
## spindles, grips, saddle) reported by contacts() in this node's space. The bike can rock under a
## standing rider about its ground line (the _rock pivot).

const MODEL := preload("res://game/bike/assets/road_bike.glb")
const CONTACTS_PATH := "res://game/bike/assets/road_bike.json"
## The glb's material slots, recolored into the game's toon look (which lifts darks a long way, so
## these are darker than they read): a dark frame with the fork and stem in the accent color, black
## tires, tape and saddle, silver metal, dark rims.
const COLORS := {
	"frame_paint": Color(0.035, 0.045, 0.07), "black_alloy": Color(0.03, 0.03, 0.035), "grip": Color(0.012, 0.012, 0.014),
	"saddle": Color(0.015, 0.015, 0.018), "metal": Color(0.62, 0.64, 0.67), "chain": Color(0.30, 0.30, 0.32),
	"rim": Color(0.06, 0.06, 0.07), "rubber": Color(0.012, 0.012, 0.014),
}
const ACCENT := {"steer": {"frame_paint": Color(0.55, 0.03, 0.04)}}  # part -> slot -> color
const CONTACT_SHADOW_W := 0.75
const CONTACT_SHADOW_PAD := 0.9  # beyond the axles, so the ellipse covers the tire patches
const CONTACT_SHADOW_LIFT := 0.03
const MAX_BAR_ANGLE := 0.40  # radians at a walking pace, fading with speed
const COAST_CRANK_RATE := 6.0
const PEDAL_CRANK_RATE := 12.0

var fit: RiderFit
var rider: RiderRig
var _tuning: Tuning
var _points: Dictionary  # road_bike.json
var _rock: Node3D  # pivot on the ground line: the bike rolls here under the rider
var _parts := {}  # glb node name -> Node3D
var _rest := {}  # glb node name -> its rest transform
var _pedal_lay := {}  # side -> the rotation that lays its body flat
var _visual_crank: float = 0.0
var _markers := {}  # contact name -> Node3D on the bike part it belongs to
var debug := {}  # review override of what the rider does: {speed, crank, lean}; empty in play


func _init(fit_: RiderFit, tuning: Tuning) -> void:
	fit = fit_
	_tuning = tuning
	_points = JSON.parse_string(FileAccess.get_file_as_string(CONTACTS_PATH))
	_rock = Node3D.new()
	add_child(_rock)
	var model: Node3D = MODEL.instantiate()
	_rock.add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		_parts[String(mi.name)] = mi
		_rest[String(mi.name)] = mi.transform
		var accent: Dictionary = ACCENT.get(String(mi.name), {})
		for s in mi.mesh.get_surface_count():
			var slot: String = mi.mesh.surface_get_name(s)
			mi.set_surface_override_material(s, Look.material(accent.get(slot, COLORS[slot])))
	for side in ["l", "r"]:  # the glb models its pedals standing on end: lay them flat on the spindle
		var pedal: MeshInstance3D = _parts["pedal_" + side]
		var size := pedal.get_aabb().size
		_pedal_lay[side] = Basis(Vector3.RIGHT, PI * 0.5) if size.y > size.z else Basis()
	_add_markers()
	rider = RiderRig.new(fit, tuning)
	add_child(rider)
	_add_contact_shadow()


## Poses everything for this tick. dt = 0 snaps (after a teleport).
func pose(state: BikeState, pedaling: bool, sprinting: bool, grade: float, dt: float) -> void:
	_spin("wheel_rear", Basis(Vector3.RIGHT, -state.wheel))
	_spin("wheel_front", Basis(Vector3.RIGHT, -state.wheel))
	var bar_angle := -state.steer * MAX_BAR_ANGLE / (1.0 + absf(state.speed) * 0.5)
	_spin("steer", Basis(Vector3.UP, bar_angle))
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
	_spin("crank", Basis(Vector3.RIGHT, -_visual_crank))
	_rock.rotation.z = -rider.advance(state, pedaling, sprinting, grade, _visual_crank, dt)
	for side in ["l", "r"]:  # level in the frame, then tilted with the clipped-in foot's ankling
		var toe := deg_to_rad(rider.body.toe_down_deg(side))
		_spin("pedal_" + side, Basis(Vector3.RIGHT, _visual_crank) * Basis(Vector3.RIGHT, -toe) * _pedal_lay[side])
	rider.pose(contacts(), dt == 0.0)


## Where the rider touches the bike, in this node's space: pedal_l/r (spindle centers, oriented
## with the frame), grip_<hood|drop|tops|tuck>_<l|r> (palm on the bars, turning with them),
## saddle (the sit point) and upright (the bottom bracket as if the bike did not rock).
func contacts() -> Dictionary:
	var out := {"upright": Transform3D(Basis(), _vec(_points.bottom_bracket))}
	for key in _markers:
		out[key] = _in_visual(_markers[key])
	var frame_basis := _in_visual(_parts.frame).basis
	for key in ["pedal_l", "pedal_r", "saddle"]:
		out[key] = Transform3D(frame_basis, (out[key] as Transform3D).origin)
	return out


## Turns a part from its rest pose by a rotation in its own axes (the steer's local Y is the head tube).
func _spin(part: String, by: Basis) -> void:
	var rest: Transform3D = _rest[part]
	(_parts[part] as Node3D).transform = Transform3D(rest.basis * by, rest.origin)


func _in_visual(node: Node3D) -> Transform3D:
	var m := Transform3D()
	var n: Node3D = node
	while n != self:
		m = n.transform * m
		n = n.get_parent()
	return m


## Contact points from road_bike.json: hoods, drops, tops and saddle top. The tuck holds the tops
## closer in by the stem; the sit point keeps the fit's offset behind the saddle top.
func _add_markers() -> void:
	for side in ["l", "r"]:
		var pedal: Node3D = _parts["pedal_" + side]
		_add_marker(pedal, "pedal_" + side, _in_visual(pedal).origin)
		var json_side := "right" if side == "r" else "left"
		var x := 1.0 if side == "r" else -1.0
		var tops := _vec(_points.tops_grip[json_side])
		var grips := {
			"hood": _vec(_points.hood_grip[json_side]), "drop": _vec(_points.drop_grip[json_side]), "tops": tops,
			"tuck": Vector3(x * RiderFit.HAND_HALF_WIDTH.tuck, tops.y, tops.z),
		}
		for kind in RiderBody.GRIP_KINDS:
			_add_marker(_parts.steer, "grip_%s_%s" % [kind, side], grips[kind])
	var saddle: Dictionary = fit.raw.bike.saddle
	var sit_from_top := Vector2(saddle.sit_point_xy[0], saddle.sit_point_xy[1]) - Vector2(saddle.saddle_top_xy[0], saddle.saddle_top_xy[1])
	_add_marker(_parts.frame, "saddle", _vec(_points.saddle_top_center) + _fit_offset(sit_from_top))


## A marker at a point given in this node's (and the glb root's) space, attached to a part so it
## moves with it, and oriented with this node's axes while the part is at rest.
func _add_marker(parent: Node3D, key: String, at: Vector3) -> void:
	var m := Node3D.new()
	m.name = key
	parent.add_child(m)
	m.transform = _in_visual(parent).affine_inverse() * Transform3D(Basis(), at)
	_markers[key] = m


func _fit_offset(v: Vector2) -> Vector3:
	return RiderFit.fp(Vector3(v.x, v.y, 0.0))


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _add_contact_shadow() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(CONTACT_SHADOW_W, float(_points.wheelbase) + CONTACT_SHADOW_PAD)
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadow"
	mi.mesh = plane
	mi.position = Vector3(0.0, CONTACT_SHADOW_LIFT, 0.0)
	mi.material_override = Look.contact_shadow_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
