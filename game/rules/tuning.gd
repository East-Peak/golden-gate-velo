class_name Tuning
extends Resource
## Every feel number in the game. The tuning panel is generated from this property list, so a new
## @export_range here appears as a slider with no other change. Units are in the property names.

const MIN_BLEND_GAP_MS := 0.5  # the low-speed steering blend always spans at least this much speed
## Landmarks (0c): the way drawn when --landmarks is not given, how far a bridge model's deck may stand off the road,
## and the plain Sutro legs' skirt below their base so a slope never shows a gap.
const LANDMARK_WAY_DEFAULT := "plain"
const LANDMARK_PLACE := "sf"  # the one data place the landmarks stand in
const LANDMARKS_FILE := "res://data/landmarks/landmarks.json"
const LANDMARK_DECK_TOLERANCE_M := 0.15
const LANDMARK_PLAIN_SKIRT_M := 6.0
const LANDMARK_SUN_ELEVATION_DEG := 45.0  # high enough that the shore under the camera does not shade the view
const LANDMARK_SUN_OFFSET_DEG := 40.0  # a likeness frame is lit from behind the camera, this far to one side

@export_group("Bike")
@export_range(40.0, 150.0, 0.5) var mass_kg: float = 80.0
@export_range(0.15, 0.7, 0.005) var cda_m2: float = 0.32
@export_range(0.002, 0.02, 0.0005) var crr: float = 0.005
@export_range(0.01, 0.12, 0.0025) var offroad_crr: float = 0.09
## Gravity scale on climbs below 1.0 makes a keyboard climb effort instead of a wait.
@export_range(0.2, 1.0, 0.01) var climb_gravity_scale: float = 0.6
@export_range(0.5, 1.5, 0.01) var descent_gravity_scale: float = 1.0
@export_range(80.0, 500.0, 5.0) var launch_force_n: float = 300.0
## Extra drive at a standstill (paved only), as a multiple of rider power, fading out by launch_boost_speed_ms.
@export_range(0.0, 6.0, 0.05) var launch_boost: float = 4.5
@export_range(2.0, 20.0, 0.5) var launch_boost_speed_ms: float = 10.5
@export_range(2.0, 12.0, 0.1) var brake_decel_ms2: float = 6.0
@export_range(15.0, 55.0, 0.5) var max_lean_deg: float = 38.0
## Lean is a damped spring toward the steer target: rolling in at one frequency, standing up a little
## quicker, blended smoothly. Damping near 1 settles without a wobble.
@export_range(0.4, 3.0, 0.05) var lean_roll_in_hz: float = 1.4
@export_range(0.4, 3.0, 0.05) var lean_stand_up_hz: float = 1.7
@export_range(0.6, 1.2, 0.01) var lean_damping: float = 0.95
## The spring's push is softly capped here, so a quick flick from one side to the other has weight.
@export_range(200.0, 3000.0, 10.0) var lean_max_accel_dps2: float = 700.0
## The bars follow the ask through two smoothing stages of this time constant each: keys are
## all-or-nothing and get the longer one, a stick the lighter one.
@export_range(0.01, 0.3, 0.005) var steer_key_smooth_s: float = 0.07
@export_range(0.01, 0.3, 0.005) var steer_stick_smooth_s: float = 0.065
## Game controller stick: deadzone, then a power curve (1 = linear; higher = finer near center).
@export_range(0.0, 0.4, 0.01) var stick_deadzone: float = 0.12
@export_range(1.0, 3.0, 0.05) var stick_curve_exponent: float = 1.6
## Feet down: at a standstill the bars pivot the bike in place, blending out by pivot_fade_ms.
@export_range(10.0, 180.0, 1.0) var pivot_rate_dps: float = 60.0
@export_range(0.3, 3.0, 0.05) var pivot_fade_ms: float = 1.5
## Brake held once stopped walks the bike backward; feet changes ease in over about this long.
@export_range(0.3, 1.9, 0.05) var walk_back_speed_ms: float = 1.0
@export_range(0.1, 1.5, 0.05) var foot_ease_s: float = 0.45
## Steepest grade a stopped rider holds with a foot down; steeper, a bike that cannot climb rolls back,
## reaching rollback_speed_ms (feet dragging) over rollback_grade_span more grade.
@export_range(0.05, 0.4, 0.005) var hold_grade: float = 0.15
@export_range(0.02, 0.4, 0.01) var rollback_grade_span: float = 0.15
@export_range(0.3, 1.9, 0.05) var rollback_speed_ms: float = 1.2
## Below this speed and not pedaling, the rider puts a foot down (the picture reads feet_down).
@export_range(0.1, 2.0, 0.05) var feet_down_speed_ms: float = 0.6
## Share of lean authority left at authority_speed_ms and above: calms the bars at speed.
@export_range(0.2, 1.0, 0.01) var high_speed_authority: float = 0.7
@export_range(6.0, 30.0, 0.5) var authority_speed_ms: float = 16.0
@export_range(0.8, 1.3, 0.01) var wheelbase_m: float = 1.0
@export_range(5.0, 45.0, 0.5) var max_steer_angle_deg: float = 25.0
## The start always stays below the end: moving one past the other pushes the other along.
@export_range(0.5, 6.0, 0.1) var low_speed_blend_start_ms: float = 1.5:
	set(v):
		low_speed_blend_start_ms = v
		low_speed_blend_end_ms = maxf(low_speed_blend_end_ms, v + MIN_BLEND_GAP_MS)
@export_range(2.0, 12.0, 0.1) var low_speed_blend_end_ms: float = 6.0:
	set(v):
		low_speed_blend_end_ms = maxf(v, low_speed_blend_start_ms + MIN_BLEND_GAP_MS)
@export_range(0.4, 1.4, 0.01) var grip_mu: float = 0.85
@export_range(0.2, 1.0, 0.01) var offroad_grip_scale: float = 0.55
## Speed lost per second at twice the grip limit; scales with how far over the limit you are.
@export_range(0.0, 20.0, 0.1) var scrub_decel_ms2: float = 5.0

@export_group("Rider")
@export_range(80.0, 500.0, 5.0) var steady_watts: float = 260.0
@export_range(300.0, 1500.0, 10.0) var sprint_watts: float = 750.0
@export_range(0.05, 2.0, 0.05) var power_ramp_s: float = 0.5
@export_range(0.05, 2.0, 0.05) var power_release_s: float = 0.25
@export_range(2.0, 60.0, 0.5) var sprint_reserve_kj: float = 18.0
## Above this power the reserve drains, below it the reserve refills.
@export_range(100.0, 400.0, 5.0) var critical_power_w: float = 280.0
@export_range(0.0, 0.8, 0.01) var sprint_rearm_fraction: float = 0.2
@export_range(60.0, 110.0, 1.0) var cadence_rpm: float = 85.0

@export_group("Camera")
@export_range(1.5, 8.0, 0.1) var cam_distance_m: float = 3.0
@export_range(0.5, 6.0, 0.05) var cam_height_m: float = 1.35
@export_range(0.2, 2.0, 0.05) var cam_look_height_m: float = 1.0
@export_range(0.0, 0.6, 0.01) var cam_follow_lag_s: float = 0.10
@export_range(0.0, 1.0, 0.01) var cam_heading_lag_s: float = 0.30
## Seconds of current turn rate the camera looks ahead into a corner.
@export_range(0.0, 1.5, 0.01) var cam_look_ahead_s: float = 0.45
@export_range(0.0, 40.0, 0.5) var cam_look_ahead_max_deg: float = 14.0
@export_range(0.0, 1.0, 0.01) var cam_look_ahead_lag_s: float = 0.25
@export_range(40.0, 100.0, 0.5) var cam_fov_deg: float = 68.0
@export_range(0.0, 30.0, 0.5) var cam_fov_speed_gain_deg: float = 12.0
## The camera rolls with a share of the lean (softly capped), through its own lag, and slides a
## little to the outside of the turn so the bike leans into the corner ahead of it.
@export_range(0.0, 0.5, 0.01) var cam_roll_fraction: float = 0.25
@export_range(0.0, 10.0, 0.1) var cam_roll_max_deg: float = 8.0
@export_range(0.0, 1.0, 0.01) var cam_roll_lag_s: float = 0.18
@export_range(0.0, 1.0, 0.01) var cam_lateral_shift_m: float = 0.3
@export_range(0.1, 2.0, 0.05) var cam_clearance_m: float = 0.6

@export_group("Look around")
## Mouse and right stick swing the view around the rider; it holds a moment after the last input,
## then eases back behind the bike. Yaw goes fully around; pitch has these limits.
@export_range(0.02, 0.5, 0.01) var look_mouse_deg_per_px: float = 0.12
@export_range(30.0, 400.0, 5.0) var look_stick_dps: float = 150.0
@export_range(0.0, 80.0, 1.0) var look_pitch_up_deg: float = 35.0
@export_range(0.0, 80.0, 1.0) var look_pitch_down_deg: float = 40.0
@export_range(0.0, 5.0, 0.05) var look_hold_s: float = 1.0
@export_range(0.02, 0.5, 0.01) var look_follow_settle_s: float = 0.10
@export_range(0.2, 3.0, 0.05) var look_return_settle_s: float = 0.9
## Q and E glance over a shoulder while held; B looks behind. A glance is brief, so it settles quicker.
@export_range(60.0, 180.0, 1.0) var look_glance_deg: float = 110.0
@export_range(0.1, 1.5, 0.05) var look_glance_settle_s: float = 0.4
@export_range(0.1, 2.0, 0.05) var look_behind_settle_s: float = 0.65
## The view orbits the base of the rider's head, wherever the pose and the lean put it.
## The rider's eyes, ahead of and above that point (in the bike's frame). A view fixed to the bike (the bars) moves its eye
## there over look_collapse_deg of turn.
@export_range(0.0, 0.3, 0.01) var look_eye_forward_m: float = 0.16
@export_range(0.0, 0.3, 0.01) var look_eye_up_m: float = 0.16
@export_range(0.02, 0.25, 0.01) var look_eye_near_m: float = 0.15
@export_range(5.0, 120.0, 1.0) var look_collapse_deg: float = 40.0

@export_group("Views")
## V steps chase, close, bars. The chase view is the Camera numbers above; each other view's own
## numbers are here, and a change between views eases over view_settle_s.
@export_range(0.1, 2.0, 0.05) var view_settle_s: float = 0.7
@export_range(1.0, 8.0, 0.1) var view_close_distance_m: float = 1.5
@export_range(0.3, 3.0, 0.05) var view_close_height_m: float = 0.8
@export_range(0.2, 2.0, 0.05) var view_close_look_height_m: float = 0.85
@export_range(0.0, 20.0, 0.5) var view_close_fov_add_deg: float = 6.0
## How far ahead of the bike's middle the bars camera sits, how high, and how far it looks down.
@export_range(0.0, 1.0, 0.01) var view_bars_ahead_m: float = 0.3
@export_range(0.8, 2.0, 0.01) var view_bars_height_m: float = 1.08
@export_range(0.0, 45.0, 0.5) var view_bars_pitch_down_deg: float = 27.0
@export_range(0.0, 30.0, 0.5) var view_bars_fov_add_deg: float = 14.0
## The bars camera is fixed to the bike: it rolls with this share of the lean (up to the cap) and sits
## over the leaned stem. Its near plane is close, so the bar tops and stem just below it are not cut.
@export_range(0.0, 1.0, 0.01) var view_bars_roll_fraction: float = 0.5
@export_range(0.0, 40.0, 0.5) var view_bars_roll_max_deg: float = 18.0
@export_range(0.02, 0.25, 0.01) var view_bars_near_m: float = 0.06

@export_group("Look")
## Picture only: scales displayed heights of terrain, roads, bases and the bike. Effort keeps the true grade.
@export_range(1.0, 1.5, 0.01) var terrain_exaggeration: float = 1.2
@export_range(5.0, 85.0, 1.0) var sun_elevation_deg: float = 24.0
## Compass bearing the sun shines from, as a light yaw: 285 is a warm west-south-west afternoon.
@export_range(0.0, 360.0, 1.0) var sun_azimuth_deg: float = 285.0
## The three light terms: the warm sun, the even sky fill, and how blue the shade turns.
@export_range(0.0, 3.0, 0.05) var sun_energy: float = 2.7
@export_range(0.0, 1.5, 0.01) var sky_fill_energy: float = 0.42
@export_range(0.0, 1.0, 0.01) var shadow_coolness: float = 0.6
## Camera exposure before the filmic tonemap.
@export_range(0.3, 2.0, 0.01) var exposure: float = 0.8
@export_range(0.0, 0.004, 0.00001) var fog_density: float = 0.00011
## Height fog pools below this altitude: marine haze lying in the low ground.
@export_range(0.0, 120.0, 1.0) var fog_height_m: float = 12.0
@export_range(0.0, 0.02, 0.0001) var fog_height_density: float = 0.003
## The height haze thins as the camera rises and is gone at this height above the ground (0 = never).
@export_range(0.0, 600.0, 5.0) var fog_height_fade_m: float = 150.0
## Share of the distance haze that remains once the camera is above the fade height.
@export_range(0.0, 1.0, 0.01) var fog_aerial_share: float = 0.3
@export_range(0.0, 1.0, 0.01) var outline_strength: float = 0.75
@export_range(0.5, 6.0, 0.1) var outline_width: float = 1.25
## 0 or 1 is smooth light; 2 to 8 are soft bands.
@export_range(0.0, 8.0, 1.0) var band_count: float = 5.0
@export_range(0.0, 0.5, 0.01) var band_softness: float = 0.3
@export_range(0.0, 2.0, 0.01) var saturation: float = 1.12
@export_range(0.5, 1.5, 0.01) var contrast: float = 1.05
## Rider posture switches (the picture only): when the rider coasts fast, leans, or climbs.
@export_range(30.0, 80.0, 1.0) var tuck_speed_kmh: float = 45.0
@export_range(3.0, 30.0, 0.5) var corner_pose_lean_deg: float = 8.0
@export_range(0.02, 0.12, 0.005) var climb_pose_grade: float = 0.05
@export_range(0.02, 0.5, 0.01) var pose_blend_s: float = 0.25
## Rule-dressed facades keep their relief (bays, cornices, recessed doors) out to this distance;
## past it the boxes keep only their painted windows.
@export_range(100.0, 600.0, 10.0) var facade_detail_m: float = 260.0

@export_group("Rider body")
## Settle times of the springs every body motion eases through (about 95 percent there).
@export_range(0.1, 2.0, 0.01) var body_pose_settle_s: float = 0.6
@export_range(0.05, 1.5, 0.01) var body_lean_settle_s: float = 0.35
@export_range(0.1, 2.0, 0.01) var foot_down_settle_s: float = 0.7
## Inside knee opening at full turn; the turn is full at this lean or this yaw rate, whichever is first.
@export_range(0.0, 45.0, 0.5) var knee_out_max_deg: float = 30.0
@export_range(5.0, 50.0, 0.5) var knee_out_full_lean_deg: float = 30.0
@export_range(10.0, 180.0, 1.0) var knee_out_full_yaw_dps: float = 60.0
## Share of the knee opening kept while pedaling through a turn.
@export_range(0.0, 1.0, 0.01) var knee_out_pedaling_share: float = 0.3
## Upper body shift to the inside at full turn, beyond the bike's lean.
@export_range(0.0, 15.0, 0.5) var inside_shift_deg: float = 6.0
## Share of the bike's lean the head takes back, to stay nearer level.
@export_range(0.0, 1.0, 0.01) var head_level_share: float = 0.55
## The head looks this many seconds of turn rate into a corner, up to the max.
@export_range(0.0, 1.5, 0.01) var head_turn_s: float = 0.5
@export_range(0.0, 45.0, 0.5) var head_turn_max_deg: float = 25.0
## Looking around turns the rider's head (and a little neck and upper back) with the view, up to
## these limits; hands and feet stay where they are.
@export_range(30.0, 130.0, 1.0) var head_look_yaw_max_deg: float = 100.0
@export_range(0.0, 0.6, 0.01) var head_look_neck_share: float = 0.25
@export_range(0.0, 0.4, 0.01) var head_look_spine_share: float = 0.12
@export_range(0.0, 60.0, 1.0) var head_look_pitch_up_deg: float = 30.0
@export_range(0.0, 60.0, 1.0) var head_look_pitch_down_deg: float = 25.0
@export_range(0.0, 1.0, 0.01) var head_look_pitch_neck_share: float = 0.35
@export_range(0.05, 1.0, 0.01) var head_look_settle_s: float = 0.25
## Stand on climbs steeper than this grade.
@export_range(0.04, 0.2, 0.005) var stand_grade: float = 0.08
## Bike roll each way under a standing rider, in time with the stroke.
@export_range(0.0, 25.0, 0.5) var sprint_rock_deg: float = 7.0
@export_range(0.0, 15.0, 0.5) var climb_rock_deg: float = 5.0
## How far the standing rider's hips sway toward the driving foot.
@export_range(0.0, 0.08, 0.005) var stand_sway_m: float = 0.02
## Deceleration that braces the arms and puts the weight fully back.
@export_range(1.0, 10.0, 0.1) var brake_full_decel_ms2: float = 4.5
@export_range(0.0, 0.1, 0.005) var brake_hip_back_m: float = 0.04
## Share of the race-effort elbow bend let out once stopped with a foot down.
@export_range(0.0, 1.0, 0.05) var stop_arm_ease: float = 0.5
## Breathing: rate and chest swing when easy and when working hardest.
@export_range(0.1, 1.0, 0.01) var breath_easy_hz: float = 0.3
@export_range(0.3, 1.5, 0.01) var breath_hard_hz: float = 0.85
@export_range(0.0, 3.0, 0.05) var breath_easy_deg: float = 0.6
@export_range(0.0, 6.0, 0.05) var breath_hard_deg: float = 2.4
## When BikeState.feet_down says stopped, the rider unclips and puts a foot down; moving backward, both feet walk.
@export_range(0.0, 12.0, 0.5) var stop_tilt_deg: float = 6.0
@export_range(0.15, 0.4, 0.005) var stop_foot_out_m: float = 0.26
@export_range(0.2, 0.8, 0.01) var walk_stride_m: float = 0.45
@export_range(0.0, 0.15, 0.005) var walk_step_height_m: float = 0.06
## Shoulders rolled forward on the bars (the scapulae protract when reaching).
@export_range(0.0, 25.0, 0.5) var shoulder_protract_deg: float = 12.0
## Shoulders dropped away from the ears.
@export_range(0.0, 25.0, 0.5) var shoulder_drop_deg: float = 10.0
## Ankling leads the stroke: toe down most just past the bottom, heel a little down at 3 o'clock.
@export_range(0.0, 15.0, 0.5) var ankle_skew_deg: float = 9.0
## Added to the fit's elbow bend in every position: relaxed arms rather than propped ones.
@export_range(0.0, 20.0, 0.5) var elbow_relax_deg: float = 5.0
## Standing: knee angle at the bottom of the stroke (sets how high the hips ride) and how far
## ahead of the bottom bracket the hips go.
@export_range(140.0, 175.0, 0.5) var stand_knee_bdc_deg: float = 170.0
@export_range(-0.05, 0.12, 0.005) var stand_hip_ahead_m: float = 0.02
## The knee never opens past this, whatever the pose, lean or sway: the hips come down instead, so
## both feet stay on the pedals with a little reach to spare.
@export_range(165.0, 178.0, 0.5) var knee_max_deg: float = 173.0
## How the trunk's forward pitch is shared down the spine, pelvis first: relative weights (the
## solver scales them to its fixed total curl). Less in the pelvis and more in the upper back
## rounds the back the more the rider reaches down, as a racer's does.
@export_range(0.25, 0.6, 0.01) var spine_pelvis_share: float = 0.4
@export_range(0.0, 0.4, 0.01) var spine_lower_share: float = 0.1
@export_range(0.1, 0.5, 0.01) var spine_mid_share: float = 0.35
@export_range(0.1, 0.5, 0.01) var spine_upper_share: float = 0.4
## How far the thumb's pad turns from facing across the palm toward facing into it (its curl wraps
## under the hand rather than sweeping flat across it).
@export_range(0.0, 1.0, 0.05) var thumb_pad_palm_share: float = 0.5
## How far out the elbows point (0 straight down, 1 straight out). Racers at effort keep them in, so
## the bend shows side-on as in the reference photos.
@export_range(0.0, 1.0, 0.01) var elbow_out: float = 0.3

@export_group("World")
## Tiled places: tiles load within this distance of the rider (or of where the rider will be
## tile_lookahead_s ahead) and drop only past it plus the margin. Near terrain replaces the far
## layer, so the swap happens this far out.
@export_range(150.0, 3000.0, 10.0) var tile_load_m: float = 1100.0
@export_range(0.0, 20.0, 0.5) var tile_lookahead_s: float = 8.0
@export_range(50.0, 1500.0, 10.0) var tile_unload_margin_m: float = 400.0
## Main-thread time a frame may spend making a tile's nodes and colliders (each piece is bounded).
@export_range(0.5, 12.0, 0.25) var tile_build_budget_ms: float = 3.0
## A tunnel's clear height over its floor (unless the road carries its own clear_m): its bore, and
## where the ground over its mouth is opened.
@export_range(3.0, 8.0, 0.1) var tunnel_clear_height_m: float = 5.0
## The lowest a tunnel's ceiling goes where thin ground over it, or a mouth, brings it down.
@export_range(2.0, 5.0, 0.1) var tunnel_min_clear_m: float = 3.0
## The farthest a tunnel mouth's apron (TunnelApron) reaches out, and how near the road the ground
## across its width must come for it to end.
@export_range(0.0, 30.0, 1.0) var tunnel_apron_max_m: float = 12.0
@export_range(0.0, 1.0, 0.05) var tunnel_apron_clear_m: float = 0.1

var _specs: Array[Dictionary] = []


## One entry per tunable: {name, group, min, max, step, default}, in declaration order.
func specs() -> Array[Dictionary]:
	if _specs.is_empty():
		_specs = _build_specs()
	return _specs


func to_dict() -> Dictionary:
	var d := {}
	for spec in specs():
		d[spec.name] = get(spec.name)
	return d


## Applies known keys (clamped to their ranges) and ignores the rest, so old saves survive new builds.
func apply_dict(d: Dictionary) -> void:
	for spec in specs():
		if d.has(spec.name):
			set(spec.name, clampf(float(d[spec.name]), spec.min, spec.max))
	emit_changed()


func reset() -> void:
	for spec in specs():
		set(spec.name, spec.default)
	emit_changed()


func to_json() -> String:
	return JSON.stringify(to_dict(), "\t")


func save_json(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json())
	return OK


func load_json(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return false
	apply_dict(json.data)
	return true


func _build_specs() -> Array[Dictionary]:
	var defaults: Resource = (get_script() as GDScript).new()
	var out: Array[Dictionary] = []
	var group := ""
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_GROUP:
			group = p.name
		elif p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.hint == PROPERTY_HINT_RANGE:
			var parts: PackedStringArray = p.hint_string.split(",")
			out.append({
				"name": p.name, "group": group,
				"min": float(parts[0]), "max": float(parts[1]), "step": float(parts[2]),
				"default": defaults.get(p.name),
			})
	return out
