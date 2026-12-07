class_name CaseDriver
extends Node
## Rides every hard case of a tiled place (cases.json, data/sfcases) both ways through the real input
## actions, one after another in one world, and judges each against the file: it finished inside its
## time limit, never stalled, respawned or met an edge stop, rode only ready ground, followed the
## expected road ids (CaseJudge: on Bush Street never in the tunnel, in the tunnel never on Bush),
## passed every lidar checkpoint at the right height, never stepped more than MAX_STEP_M in a tick
## and never left its surface. The way is CasePath (the case's own roads); Autopilot steers and holds
## under CAP_KMH downhill. market_diagonal is held at HOLD_KMH between bends like the seam ride (the
## speed is topped up, never past what EdgeStop allows) and must cross its seams at MIN_SEAM_KMH
## (every seam past the first RUN_UP_M: the case starts 9 m from one).
## Two more rides on market_diagonal: "late", with the first tile at least LATE_FROM_M along held back
## (TileStreamer.hold_back) until the bike has stood at its edge for LATE_STAND_S; and "uturn", with
## a small load radius, riding on until the start's tile has unloaded, then stopping, turning round
## and riding back into it. Writes <dir>/<case>_<way>.csv (per tick) and <dir>/results.md, prints a
## CASE line per ride and CASES OK or CASES FAILED, and quits nonzero on any failure. --case=a,b
## rides only those cases. When rendering, saddle views at the case's marks (CaseShots) go to <dir>.

const CAP_KMH := 32.0
const HOLD_KMH := 45.0
const HOLD_CASE := "market_diagonal"
const HOLD_ACCEL_MS2 := 2.5  # the speed hold tops the speed up no faster than this
const MIN_SEAM_KMH := 40.0
const RUN_UP_M := 100.0  # a seam nearer the start than this is crossed before the speed can be up
const LATE_FROM_M := 300.0
const LATE_STAND_S := 2.0
const UTURN_LOAD_M := 350.0
const UTURN_MARGIN_M := 150.0
const UTURN_STOP_MS := 1.0  # the U-turn starts once the bike has braked to this
const UTURN_ALIGN := 0.85  # cosine: turned round once heading this much along the way back
const STALL_S := 8.0
const SLACK_S := 30.0
const MIN_AVG_MS := 2.0  # the time limit allows this average speed plus SLACK_S
const END_M := 2.0
const EXTEND_M := 40.0  # a straight run past the end, only for the autopilot to look at
const MIN_PATH_STEP_M := 2.0
const MIN_RIDDEN_M := 2.0  # an expected road the way runs on for less than this is not required in the sequence
const MAX_STEP_M := 0.2
const MAX_OFF_SURFACE_M := 0.25
const MAX_OFF_PATH_M := 6.0
const EYE_AHEAD_M := 1.4
const OUTSIDE_BACK_M := 30.0  # the outside view stands this far back along the way from the place it shows
const OUTSIDE_UP_M := 6.0  # and this high over the way
## Faults in the data (not the game) a case is known to meet, each with the limit it is allowed and why.
## Every run prints them; remove an entry once the data is fixed.
const DATA_FAULTS := {
	"golden_gate_approach": {"max_step_m": 0.3, "why": "the bridge deck 1267474226 is anchored at node 3718987409 (-916.6, -962.0) at 54.24 m, where the terrain falls away under the abutment: the approach 48037441 drops 1.65 m in its last 4.4 m (37 percent) into the anchor and the deck climbs 18 percent out of it, so the rider steps about 0.2 m in one tick onto the deck at 32 km/h (lidar ground 13 m back is 56.0 m)"},
}
const SETTLE_FRAMES := 2

var _ride: Node
var _dir: String
var _render := false
var _grid: TileGrid
var _streamer: TileStreamer
var _roads := {}  # id -> road, every tile's, for planning and judging
var _structures := {}  # id -> true for every bridge or tunnel road
var _rides: Array[Dictionary] = []
var _results: Array[Dictionary] = []
var _index := -1
var _riding := false
var _failed := false
var _shot_index := 0

# the ride in progress
var _r: Dictionary
var _path: Route
var _length := 0.0
var _progress := -1.0
var _elapsed := 0.0
var _limit := 0.0
var _stalled := 0.0
var _respawns := 0
var _last_y := NAN
var _worst_step := 0.0
var _worst_off_surface := 0.0
var _off_path := 0.0
var _off_at := Vector2.ZERO
var _top := 0.0
var _seq: Array = []
var _best: Array = []  # per checkpoint {d, y, id}
var _tile := Vector2i(-999, -999)
var _crossings: Array = []  # [from, to, km/h]
var _unready := 0  # ticks on ground that was not ready
var _rows := PackedStringArray()
var _held := Vector2i(-999, -999)  # late: the tile held back
var _stood := 0.0
var _stop_gap := INF  # late: meters short of the held tile where the bike stood
var _phase := ""  # uturn: out, stop, turn, back
var _turn_off := 0.0  # uturn: farthest from the way while turning round
var _turn_room := 0.0  # uturn: the half width of the road there plus a meter
var _marks: Array = []  # shots: [progress, name] still to take
var _settled := 0


func configured(ride: Node, dir: String) -> CaseDriver:
	_ride = ride
	_ride.hud.visible = false
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	_render = DisplayServer.get_name() != "headless"
	var world: WorldBuilder = ride.world
	_streamer = world.streamer
	_grid = _streamer.grid
	ride.bike.steer_device = BikeInput.Device.STICK
	ride.bike.respawned.connect(func() -> void:
		if _riding:
			_respawns += 1)
	_read_roads(world.data_dir)
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string(world.data_dir.path_join("cases.json")))
	var only: Array = str(ride.args.get("case", "")).split(",", false)
	for c in cases.cases:
		if not only.is_empty() and not only.has(c.name):
			continue
		_rides.append({"case": c, "back": false, "kind": "ride"})
		_rides.append({"case": c, "back": true, "kind": "ride"})
		if c.name == HOLD_CASE:
			_rides.append({"case": c, "back": false, "kind": "late"})
			_rides.append({"case": c, "back": false, "kind": "uturn"})
	_next.call_deferred()
	return self


func _read_roads(dir: String) -> void:
	for t in _grid.present():
		var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(TileGrid.folder(t)).path_join("roads.json")))
		for r in list:
			_roads[str(r.id)] = r
			if Route.level_of(r) != "ground":
				_structures[str(r.id)] = true


## The ride's way and route: CasePath points, thinned, with EXTEND_M straight on past the end.
func _plan(ids: Array, from: Vector2, to: Vector2) -> Dictionary:
	var built := CasePath.build(_roads, ids, from, to)
	if built.problem != "":
		return built
	var pts: PackedVector3Array = built.points
	var flat := [[pts[0].x, pts[0].y, pts[0].z]]
	var cum := [0.0]
	for i in range(1, pts.size()):
		var gap := Vector2(pts[i].x, pts[i].z).distance_to(Vector2(flat[-1][0], flat[-1][2]))
		if gap < MIN_PATH_STEP_M and i < pts.size() - 1:
			continue
		flat.append([pts[i].x, pts[i].y, pts[i].z])
		cum.append(cum[-1] + gap)
	var length: float = cum[-1]
	var a := Vector2(flat[-2][0], flat[-2][2]) if flat.size() > 1 else Vector2(flat[-1][0], flat[-1][2]) - Vector2(0, 1)
	var b := Vector2(flat[-1][0], flat[-1][2])
	var on := b + (b - a).normalized() * EXTEND_M
	flat.append([on.x, flat[-1][1], on.y])
	cum.append(length + EXTEND_M)
	var required: Array = []
	for k in ids.size():
		if built.meters[k] >= MIN_RIDDEN_M:
			required.append(str(ids[k]))
	return {"problem": "", "route": Route.from_data([], {"points": flat, "cum_dist": cum}, [], _grid.bounds()), "length": length, "points": pts, "required": required}


func _next() -> void:
	_index += 1
	if _index >= _rides.size():
		_report()
		return
	_r = _rides[_index]
	var c: Dictionary = _r.case
	var ids: Array = c.road_ids.duplicate()
	var from := Vector2(c.start.x, c.start.z)
	var to := Vector2(c.end.x, c.end.z)
	if _r.back:
		ids.reverse()
		var swap := from
		from = to
		to = swap
	_r.ids = ids
	var plan := _plan(ids, from, to)
	if plan.problem != "":
		_fail_early(plan.problem)
		return
	_path = plan.route
	_length = plan.length
	_r.points = plan.points
	_r.required = plan.required
	_reset()
	var tuning: Tuning = _ride.tuning
	var defaults := Tuning.new()
	tuning.tile_load_m = UTURN_LOAD_M if _r.kind == "uturn" else defaults.tile_load_m
	tuning.tile_unload_margin_m = UTURN_MARGIN_M if _r.kind == "uturn" else defaults.tile_unload_margin_m
	if _r.kind == "late":
		_held = _late_tile(plan.points)
		_streamer.hold_back(_held)
	if _r.kind == "uturn":
		_phase = "out"
		_r.start_tile = _grid.tile_of(from.x, from.y)
	var start := _path.point_at(0.0)
	if not await _streamer.load_now(Vector2(start.x, start.z)):
		_fail_early("the start's tile did not load")
		return
	var first: String = plan.required[0] if not plan.required.is_empty() and _structures.has(plan.required[0]) else ""
	_ride.bike.place_at(start.x, start.z, _path.heading_at(0.0), first)
	_ride.bike.edge_stop_ticks = 0
	_marks = CaseShots.marks(c, _r.back, plan.points, _roads, _grid) if _render else []
	_riding = true


func _reset() -> void:
	_progress = -1.0
	_elapsed = 0.0
	_limit = SLACK_S + _length / MIN_AVG_MS + (LATE_STAND_S + 20.0 if _r.kind == "late" else 0.0) + (_length if _r.kind == "uturn" else 0.0) / MIN_AVG_MS
	_stalled = 0.0
	_respawns = 0
	_last_y = NAN
	_worst_step = 0.0
	_worst_off_surface = 0.0
	_off_path = 0.0
	_top = 0.0
	_seq = []
	_best = []
	for cp in _r.case.checkpoints:
		_best.append({"d": INF, "y": NAN, "id": ""})
	_tile = Vector2i(-999, -999)
	_crossings = []
	_unready = 0
	_rows = PackedStringArray(["t_s,progress_m,x,z,rider_y,surface_y,speed_kmh,surface,ridden"])
	_held = Vector2i(-999, -999)
	_stood = 0.0
	_stop_gap = INF
	_phase = ""
	_turn_off = 0.0
	_turn_room = 0.0


## The first tile the way enters at least LATE_FROM_M from its start.
func _late_tile(pts: PackedVector3Array) -> Vector2i:
	var along := 0.0
	var start_tile := _grid.tile_of(pts[0].x, pts[0].z)
	for i in range(1, pts.size()):
		along += Vector2(pts[i].x, pts[i].z).distance_to(Vector2(pts[i - 1].x, pts[i - 1].z))
		var t := _grid.tile_of(pts[i].x, pts[i].z)
		if along >= LATE_FROM_M and t != start_tile and t != _grid.tile_of(pts[i - 1].x, pts[i - 1].z):
			return t
	return _grid.tile_of(pts[-1].x, pts[-1].z)


func _physics_process(dt: float) -> void:
	if not _riding:
		return
	var bike: BikeController = _ride.bike
	var s := bike.state
	_elapsed += dt
	var hold: bool = _r.case.name == HOLD_CASE
	var d := Autopilot.decide(s, _path, _ride.tuning, _progress, dt, INF if hold else CAP_KMH / 3.6)
	_progress = d.progress
	var steer: float = d.steer
	if _phase == "stop":
		d.pedal = 0.0
		d.brake = 1.0
		steer = 0.0
		if s.speed < UTURN_STOP_MS:
			_turn_round()
			return
	_press("pedal", d.pedal)
	_press("brake", d.brake)
	var ask := BikeInput.stick_for(steer, _ride.tuning)
	_press("steer_right", maxf(ask, 0.0))
	_press("steer_left", maxf(-ask, 0.0))
	if hold and d.brake == 0.0 and _phase != "turn":
		_hold_speed(bike, dt)
	_record(bike)
	_late_release(s, dt)
	_uturn_phase(s)
	_stalled = _stalled + dt if s.speed < 0.3 else 0.0
	var stall_limit := STALL_S + (LATE_STAND_S if _r.kind == "late" else 0.0)
	var arrived: bool = _progress >= _length - END_M and (_r.kind != "uturn" or _phase == "back")
	if arrived or _elapsed > _limit or _stalled > stall_limit:
		_finish(arrived)


## Tops the speed up toward HOLD_KMH (at most HOLD_ACCEL_MS2) where Autopilot would not brake at it,
## never past EdgeStop's cap.
func _hold_speed(bike: BikeController, dt: float) -> void:
	var s := bike.state
	var target := HOLD_KMH / 3.6
	var probe := s.duplicate()
	probe.speed = target
	if Autopilot.decide(probe, _path, _ride.tuning, _progress, 0.0).brake > 0.0:
		return
	var decel: float = _ride.tuning.brake_decel_ms2
	var reach: float = target * target / (2.0 * decel) + EdgeStop.MARGIN_M + 2.0 * EdgeStop.PROBE_M
	var cap := EdgeStop.speed_cap(EdgeStop.distance_to_unready(_grid, _streamer.is_ready, s.x, s.z, s.heading, reach), decel)
	s.speed = maxf(s.speed, minf(minf(target, cap), s.speed + HOLD_ACCEL_MS2 * dt))


func _record(bike: BikeController) -> void:
	var s := bike.state
	var hit := bike.surface_hit
	var rider_y: float = bike.global_position.y / _ride.tuning.terrain_exaggeration
	var ridden := hit.road_id
	if ridden == "":
		var g := (_ride.world as WorldBuilder).route.road_edge_hit(s.x, s.z)
		ridden = g.road_id if g != null and g.dist <= g.half_width + 1.0 else "-"
	if _seq.is_empty() or _seq[-1] != ridden:
		_seq.append(ridden)
	if not is_nan(_last_y):
		_worst_step = maxf(_worst_step, absf(rider_y - _last_y))
	_last_y = rider_y
	_worst_off_surface = maxf(_worst_off_surface, absf(rider_y - hit.y))
	_top = maxf(_top, s.speed * 3.6)
	var off := _path.route_distance(s.x, s.z)
	if _phase == "turn" or _phase == "stop":
		_turn_off = maxf(_turn_off, off)
	elif off > _off_path:
		_off_path = off
		_off_at = Vector2(s.x, s.z)
	if not _streamer.ground_ready(s.x, s.z):
		_unready += 1
	var cps: Array = _r.case.checkpoints
	for i in cps.size():
		var dist := Vector2(s.x, s.z).distance_to(Vector2(cps[i].x, cps[i].z))
		if dist < _best[i].d:
			_best[i] = {"d": dist, "y": rider_y, "id": ridden}
	var t := _grid.tile_of(s.x, s.z)
	if t != _tile:
		if _tile != Vector2i(-999, -999):
			_crossings.append([_tile, t, s.speed * 3.6, _progress])
		_tile = t
	_rows.append("%.3f,%.1f,%.2f,%.2f,%.3f,%.3f,%.1f,%s,%s" % [_elapsed, _progress, s.x, s.z, rider_y, hit.y, s.speed * 3.6, hit.road_id if hit.road_id != "" else "ground", ridden])


## late: once the bike has stood LATE_STAND_S at the held tile's edge, the tile is let load.
func _late_release(s: BikeState, dt: float) -> void:
	if _r.kind != "late" or not _streamer.held_back.has(_held):
		return
	if s.speed < 0.3:
		_stood += dt
		_stop_gap = minf(_stop_gap, EdgeStop.distance_to_unready(_grid, _streamer.is_ready, s.x, s.z, s.heading, 50.0))
	if _stood >= LATE_STAND_S:
		_streamer.release(_held)


## uturn: out until the start's tile has unloaded, then stop (the next ticks), then back.
func _uturn_phase(s: BikeState) -> void:
	if _phase == "out" and _streamer.book.state(_r.start_tile) == TileBook.State.NONE:
		_r.turned_at = Vector2(s.x, s.z)
		var road := (_ride.world as WorldBuilder).route.nearest_road(s.x, s.z)
		_turn_room = (road.half_width if road != null else 0.0) + 1.0
		_phase = "stop"
	elif _phase == "turn" and s.forward().dot(Vector2(sin(_path.heading_at(_progress)), -cos(_path.heading_at(_progress)))) >= UTURN_ALIGN:
		_phase = "back"


## The way back: the same roads reversed, from where the bike stopped to where it started.
func _turn_round() -> void:
	var c: Dictionary = _r.case
	var ids: Array = c.road_ids.duplicate()
	ids.reverse()
	var back := _plan(ids, Vector2(c.end.x, c.end.z), Vector2(c.start.x, c.start.z))
	_path = back.route
	_length = back.length
	_progress = -1.0
	_phase = "turn"


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _process(_dt: float) -> void:
	if _render and _riding:
		_shoot()


## Saddle views as the ride passes each mark, and the chase camera between them.
func _shoot() -> void:
	var cam: ChaseCamera = _ride.camera
	if _marks.is_empty() or _progress < _marks[0][0] - 1.0:
		cam.fixed_view = null
		_settled = 0
		return
	var bike: BikeController = _ride.bike
	var fwd := bike.state.forward()
	var mark: Array = _marks[0]
	var eye := bike.global_position + Vector3(0.0, 1.55, 0.0) + Vector3(fwd.x, 0.0, fwd.y) * EYE_AHEAD_M
	if mark.size() > 2 and mark[2] == "outside":
		# OUTSIDE_UP_M above the ground OUTSIDE_BACK_M behind the place, looking at it along the street (clear of buildings)
		var world: WorldBuilder = _ride.world
		var at := _path.point_at(float(mark[0]))
		var from := _path.point_at(maxf(float(mark[0]) - OUTSIDE_BACK_M, 0.0))
		if Vector2(at.x - from.x, at.z - from.z).length() < 1.0:
			from -= Vector3(fwd.x, 0.0, fwd.y) * OUTSIDE_BACK_M
		var under := maxf(from.y, world.height_field.height_at(from.x, from.z))  # off the way, the ground may stand higher
		eye = Vector3(from.x, world.visual_y(under + OUTSIDE_UP_M), from.z)
		cam.fixed_view = Transform3D(Basis(), eye).looking_at(Vector3(at.x, world.visual_y(at.y + 1.0), at.z), Vector3.UP)
	else:
		var tilt: float = mark[3] if mark.size() > 3 else -0.06
		cam.fixed_view = Transform3D(Basis(), eye).looking_at(eye + Vector3(fwd.x, tilt, fwd.y) * 30.0, Vector3.UP)
	_settled += 1
	if _settled > SETTLE_FRAMES:
		_shot_index += 1
		var name := "%s_%s_%02d_%s" % [_r.case.name, _way(), _shot_index, mark[1]]
		get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
		_marks.pop_front()
		_settled = 0


func _way() -> String:
	return _r.kind if _r.kind != "ride" else ("back" if _r.back else "fwd")


func _fail_early(problem: String) -> void:
	_failed = true
	print("CASE FAILED %s %s: %s" % [_r.case.name, _way(), problem])
	_results.append({"case": _r.case.name, "way": _way(), "ok": false, "problems": [problem]})
	_next.call_deferred()


func _finish(arrived: bool) -> void:
	_riding = false
	for a in ["pedal", "brake", "steer_left", "steer_right"]:
		Input.action_release(a)
	_streamer.held_back.clear()
	var bike: BikeController = _ride.bike
	var c: Dictionary = _r.case
	var problems: Array[String] = []
	if not arrived:
		var why := "stalled" if _stalled > STALL_S else "out of time (%.0f s)" % _limit
		problems.append("%s at %.0f of %.0f m at (%.1f, %.1f) on %s" % [why, _progress, _length, bike.state.x, bike.state.z, _seq[-1] if not _seq.is_empty() else "-"])
	if _respawns > 0:
		problems.append("%d respawns" % _respawns)
	if bike.edge_stop_ticks > 0 and _r.kind != "late" and _r.kind != "uturn":
		problems.append("edge stop held the bike for %d ticks" % bike.edge_stop_ticks)
	if _unready > 0:
		problems.append("rode %d ticks on ground that was not ready" % _unready)
	var fault: Dictionary = DATA_FAULTS.get(c.name, {})
	var known: Array[String] = []
	if _worst_step > float(fault.get("max_step_m", MAX_STEP_M)):
		problems.append("stepped %.2f m in one tick" % _worst_step)
	elif _worst_step > MAX_STEP_M:
		known.append("stepped %.2f m in one tick (known data fault: %s)" % [_worst_step, fault.why])
	if _worst_off_surface > MAX_OFF_SURFACE_M:
		problems.append("%.2f m off its surface" % _worst_off_surface)
	if _off_path > MAX_OFF_PATH_M:
		problems.append("left its way by %.1f m at (%.0f, %.0f)" % [_off_path, _off_at.x, _off_at.y])
	var expected: Array = _r.required
	var foreign := {}  # bridges and tunnels that are not the case's own
	for id in _structures:
		if not c.road_ids.has(id):
			foreign[id] = true
	var seq := CaseJudge.sequence(_seq, expected, foreign)
	if _r.kind == "uturn":  # out part way and back: only the structures ridden are judged, not the order
		seq = CaseJudge.sequence(_seq, [], foreign)
	if not seq.ok:
		problems.append("surfaces: missing %s, stray structures %s" % [seq.missing, seq.stray])
	var passed := 0
	var cp_lines: Array[String] = []
	var cps: Array = c.checkpoints
	for i in cps.size():
		if _r.kind == "uturn" and _best[i].d > CaseJudge.MAX_APPROACH_M:
			continue  # beyond where the U-turn ride turned round
		var judged := CaseJudge.checkpoint(cps[i], _best[i].y, _best[i].d, _vertex_m(cps[i]))
		var road_ok: bool = not cps[i].has("road") or _best[i].id == str(cps[i].road)
		if judged.ok:
			passed += 1
		else:
			problems.append("checkpoint %d (%.0f, %.0f): %s" % [i, cps[i].x, cps[i].z, judged.text])
		cp_lines.append("%d %s%s err %+.2f m%s" % [i, "ok" if judged.ok else "FAIL", "" if road_ok else " (on %s, not %s)" % [_best[i].id, cps[i].road], judged.error_m, ""])
	if c.name == HOLD_CASE and _r.kind == "ride":
		for x in _crossings:
			if x[2] < MIN_SEAM_KMH and x[3] >= RUN_UP_M:
				problems.append("crossed %d_%d -> %d_%d at %.0f km/h" % [x[0].x, x[0].y, x[1].x, x[1].y, x[2]])
	if _r.kind == "late":
		if _stop_gap == INF:
			problems.append("never stood at the held tile's edge")
		if bike.edge_stop_ticks == 0:
			problems.append("the edge stop never acted")
	if _r.kind == "uturn":
		if not _r.has("turned_at"):
			problems.append("the start's tile never unloaded")
		elif not _streamer.is_ready(_r.start_tile) or _grid.tile_of(bike.state.x, bike.state.z) != _r.start_tile:
			problems.append("did not ride back into the reloaded start tile")
		if _turn_off > _turn_room:
			problems.append("the U-turn went %.1f m from the way (the road allows %.1f m)" % [_turn_off, _turn_room])
	var ok := problems.is_empty()
	_failed = _failed or not ok
	var result := {"case": c.name, "way": _way(), "ok": ok, "problems": problems, "distance_m": _progress if arrived else _progress,
		"time_s": _elapsed, "top_kmh": _top, "step_m": _worst_step, "off_surface_m": _worst_off_surface, "checkpoints": "%d/%d" % [passed, cps.size()],
		"sequence": "matched" if seq.ok else "NO", "crossings": _crossings.map(func(x: Array) -> String: return "%.0f" % x[2]),
		"structures": _seq.filter(func(id: String) -> bool: return _structures.has(id)), "edge_ticks": bike.edge_stop_ticks, "stop_gap_m": _stop_gap,
		"cp_lines": cp_lines, "known": known, "extra": _seq.filter(func(id: String) -> bool: return not expected.has(id) and id != "-").size()}
	_results.append(result)
	FileAccess.open(_dir.path_join("%s_%s.csv" % [c.name, _way()]), FileAccess.WRITE).store_string("\n".join(_rows) + "\n")
	print("CASE %s %s %s: %.0f m in %.1f s, top %.0f km/h, largest step %.3f m, off surface %.3f m, checkpoints %s, surfaces %s (structures %s), seams at %s km/h, edge-stop ticks %d%s%s" % [
		"ok" if ok else "FAILED", c.name, _way(), result.distance_m, _elapsed, _top, _worst_step, _worst_off_surface, result.checkpoints, result.sequence,
		" -> ".join(result.structures) if not result.structures.is_empty() else "none", ", ".join(result.crossings) if not _crossings.is_empty() else "-",
		bike.edge_stop_ticks, _note(), "" if ok else " -- " + "; ".join(problems)])
	for k in known:
		print("CASE KNOWN DATA FAULT %s %s: %s" % [c.name, _way(), k])
	_next.call_deferred()


func _note() -> String:
	if _r.kind == "late":
		return "; stood %.1f m short of held tile %d_%d" % [_stop_gap, _held.x, _held.y]
	if _r.kind == "uturn" and _r.has("turned_at"):
		return "; turned round at (%.0f, %.0f) once tile %d_%d had unloaded, widest %.1f m from the way (room %.1f m), rode back into it reloaded" % [
			_r.turned_at.x, _r.turned_at.y, _r.start_tile.x, _r.start_tile.y, _turn_off, _turn_room]
	return ""


## Meters from a checkpoint to the nearest vertex of its road (its tolerance widens with it).
func _vertex_m(cp: Dictionary) -> float:
	if not cp.has("road") or not _roads.has(str(cp.road)):
		return 0.0
	var best := INF
	for p in _roads[str(cp.road)].points:
		best = minf(best, Vector2(cp.x, cp.z).distance_to(Vector2(p[0], p[2])))
	return best


func _report() -> void:
	var lines := PackedStringArray(["| case | way | distance m | time s | top km/h | largest step m | off surface m | checkpoints | surface sequence | seams km/h | result |",
		"|---|---|---|---|---|---|---|---|---|---|---|"])
	var bad: Array[String] = []
	for r in _results:
		if not r.ok:
			bad.append("%s %s" % [r.case, r.way])
		if not r.has("time_s"):
			lines.append("| %s | %s | | | | | | | | | FAILED: %s |" % [r.case, r.way, "; ".join(r.problems)])
			continue
		lines.append("| %s | %s | %.0f | %.1f | %.0f | %.3f | %.3f | %s | %s | %s | %s |" % [r.case, r.way, r.distance_m, r.time_s, r.top_kmh, r.step_m, r.off_surface_m,
			r.checkpoints, r.sequence, ", ".join(r.crossings) if not r.crossings.is_empty() else "-", "ok" if r.ok else "FAILED: " + "; ".join(r.problems)])
	lines.append("")
	for r in _results:
		if r.has("cp_lines"):
			lines.append("- %s %s checkpoints: %s" % [r.case, r.way, ", ".join(r.cp_lines)])
		for k in r.get("known", []):
			lines.append("- %s %s KNOWN DATA FAULT: %s" % [r.case, r.way, k])
	FileAccess.open(_dir.path_join("results.md"), FileAccess.WRITE).store_string("\n".join(lines) + "\n")
	if bad.is_empty():
		print("CASES OK %d rides" % _results.size())
	else:
		print("CASES FAILED (%s)" % ", ".join(bad))
	get_tree().quit(0 if bad.is_empty() else 1)
