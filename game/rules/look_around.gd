class_name LookAround
extends RefCounted
## The look-around camera's state and math, apart from any node. Mouse and stick swing a view
## offset (yaw to the right, pitch up) around the rider; after a hold it eases back behind the bike
## through a spring. A glance over a shoulder or a look behind is just another target, and the three
## views (chase, close, bars) are numbers the same kind of spring eases between. Nothing here ever
## steps: every output comes through a Spring. The camera adds these to its automatic chase numbers,
## so with nothing touched they are exactly zero.

enum View { CHASE, CLOSE, BARS }
enum Mode { FREE, GLANCE, BEHIND }

const VIEW_COUNT := 3
const AIM_DISTANCE_M := 8.0  # how far up the road the camera aims, at the aim height

var view: View = View.CHASE
var _t: Tuning
var _mode := Mode.FREE
var _free := Vector2.ZERO  # where the mouse and stick have put the view: yaw right, pitch up
var _idle_s := INF  # seconds since the last mouse or stick input
var _returning_from := Mode.FREE  # the glance or look behind the view is coming back from; those return at their own pace
var _behind_side := 1.0
var _angles: Spring  # yaw, pitch
var _frame: Spring  # the view's distance, height and aim height, relative to the chase view
var _extra: Spring  # rigidity (0 trails the bike, 1 fixed to it), field of view added in degrees


func _init(tuning: Tuning) -> void:
	_t = tuning
	_angles = Spring.new(Vector2.ZERO, tuning.look_follow_settle_s)
	_frame = Spring.new(Vector3.ZERO, tuning.view_settle_s)
	_extra = Spring.new(Vector2.ZERO, tuning.view_settle_s)


func yaw() -> float:
	return (_angles.value as Vector2).x


func pitch() -> float:
	return (_angles.value as Vector2).y


func frame_offset() -> Vector3:
	return _frame.value


func rigidity() -> float:
	return (_extra.value as Vector2).x


func fov_add_deg() -> float:
	return (_extra.value as Vector2).y


## Mouse motion, already in radians (right and up are positive). Ignored during a glance or look behind.
func look_by(dyaw: float, dpitch: float) -> void:
	if _mode != Mode.FREE:
		return
	_aim(Vector2(dyaw, dpitch))


func next_view() -> void:
	view = ((view + 1) % VIEW_COUNT) as View


## Advances dt seconds. stick: the right stick (x right, y up, -1..1); glance: -1 left shoulder,
## 1 right shoulder, 0 none; behind: look behind is held.
func step(dt: float, stick := Vector2.ZERO, glance := 0.0, behind := false) -> void:
	var mode := Mode.BEHIND if behind else (Mode.GLANCE if glance != 0.0 else Mode.FREE)
	if mode != _mode:
		_enter(mode)
	var target := Vector2.ZERO
	var settle := _t.look_follow_settle_s
	match _mode:
		Mode.GLANCE:
			target.x = signf(glance) * deg_to_rad(_t.look_glance_deg)
			settle = _t.look_glance_settle_s
		Mode.BEHIND:
			target.x = _behind_side * PI
			settle = _t.look_behind_settle_s
		Mode.FREE:
			if stick != Vector2.ZERO:
				_aim(stick * deg_to_rad(_t.look_stick_dps) * dt)
			else:
				_idle_s += dt
			if _idle_s >= _t.look_hold_s:
				if _free != Vector2.ZERO:
					_free = Vector2.ZERO
					_unwind()
				settle = _return_settle()
			target = _free
	_angles.settle_s = settle
	_angles.step(target, dt)
	_frame.settle_s = _t.view_settle_s
	_extra.settle_s = _t.view_settle_s
	_frame.step(_frame_target(), dt)
	_extra.step(_extra_target(), dt)


## The head's own look, in radians (yaw right, pitch up): the view's, held to what a neck can do.
static func head_gaze(view_yaw: float, view_pitch: float, t: Tuning) -> Vector2:
	var yaw_max := deg_to_rad(t.head_look_yaw_max_deg)
	return Vector2(
		clampf(view_yaw, -yaw_max, yaw_max),
		clampf(view_pitch, -deg_to_rad(t.head_look_pitch_down_deg), deg_to_rad(t.head_look_pitch_up_deg))
	)


## How the head's yaw is shared: the head, the neck and the upper back (they add to one).
static func head_shares(t: Tuning) -> Dictionary:
	return {"head": 1.0 - t.head_look_neck_share - t.head_look_spine_share, "neck": t.head_look_neck_share, "spine": t.head_look_spine_share}


## How much of the way the camera has moved from its own place to the rider's eyes once the view
## has turned by yaw. A view fixed to the bike (rigidity 1) takes its eye into the head as it turns,
## so looking over a shoulder or behind is what the rider sees, not the rider seen from the bars.
static func eye_share(yaw_: float, rigidity_: float, t: Tuning) -> float:
	var turned := clampf(absf(yaw_) / deg_to_rad(t.look_collapse_deg), 0.0, 1.0)
	return rigidity_ * smoothstep(0.0, 1.0, turned)


func _enter(mode: Mode) -> void:
	_mode = mode
	_idle_s = INF
	if mode == Mode.FREE:
		return
	_free = Vector2.ZERO
	_returning_from = mode
	_behind_side = -1.0 if yaw() < 0.0 else 1.0
	_unwind()


## New mouse or stick aim: held for look_hold_s, and no longer the quick return of a glance.
func _aim(delta: Vector2) -> void:
	_free += delta
	_free.y = clampf(_free.y, -deg_to_rad(_t.look_pitch_down_deg), deg_to_rad(_t.look_pitch_up_deg))
	_idle_s = 0.0
	_returning_from = Mode.FREE


## Shifts the view and its target by whole turns so the way back is the short one (same picture).
func _unwind() -> void:
	var turns := roundf(yaw() / TAU) * TAU
	_angles.value = _angles.value - Vector2(turns, 0.0)


func _return_settle() -> float:
	match _returning_from:
		Mode.GLANCE:
			return _t.look_glance_settle_s
		Mode.BEHIND:
			return _t.look_behind_settle_s
	return _t.look_return_settle_s


func _frame_target() -> Vector3:
	match view:
		View.CLOSE:
			return Vector3(_t.view_close_distance_m - _t.cam_distance_m, _t.view_close_height_m - _t.cam_height_m, _t.view_close_look_height_m - _t.cam_look_height_m)
		View.BARS:
			return Vector3(-_t.view_bars_ahead_m - _t.cam_distance_m, _t.view_bars_height_m - _t.cam_height_m, _t.view_bars_height_m - AIM_DISTANCE_M * tan(deg_to_rad(_t.view_bars_pitch_down_deg)) - _t.cam_look_height_m)
	return Vector3.ZERO


func _extra_target() -> Vector2:
	match view:
		View.CLOSE:
			return Vector2(0.0, _t.view_close_fov_add_deg)
		View.BARS:
			return Vector2(1.0, _t.view_bars_fov_add_deg)
	return Vector2.ZERO
