class_name SeamDriver
extends Node
## Rides a tiled place across tile seams at speed and writes the evidence. The way is the shortest
## rideable street path from the start (--at) to --to=x,z (default two tiles east), planned over every
## tile's roads.json; Autopilot steers and brakes through the real input actions as in the lap ride,
## and a speed hold keeps the bike at Tuning-independent TARGET_KMH between bends (it never holds
## past what EdgeStop allows, so a tile that is not ready still stops the bike). Writes, in the
## output folder: frames.csv (real time of every frame, with tile events), height.csv (per tick
## rider and road-surface y and whether it is near a seam) and, when rendering, saddle views every
## SHOT_EVERY_M across each seam plus a high view along it, and saddle views every
## STRUCTURE_SHOT_EVERY_M while on a bridge or in a tunnel. Prints SEAM lines (with the sequence of
## surfaces ridden) and quits nonzero if the ride failed: did not reach the end, fell through,
## stepped too far in one tick, respawned, left its path, crossed fewer than --min-seams (2) seams,
## unloaded fewer than --min-unloads (1) tiles, or never rode the road --expect-road names. When
## rendering, a change of surface (onto or off a bridge or tunnel) also saves chase-camera views
## CHASE_AFTER_S after it, and --tunnel=<road id> saves that tunnel's TunnelViews at the end.

const TARGET_KMH := 65.0
const TIMEOUT_S := 400.0
const STALL_S := 8.0
const END_SHORT_M := 30.0
const NEAR_SEAM_M := 20.0
const SHOT_SPAN_M := 15.0  # saddle views from this far before a seam to this far after
const SHOT_EVERY_M := 3.0
const HIGH_VIEW_M := 45.0  # the view along a seam, above the trees
const EYE_AHEAD_M := 1.4  # the saddle view sits past the front wheel, so the bike stays out of it
const MAX_OFF_PATH_M := 6.0
const MIN_PATH_STEP_M := 2.0
const STRUCTURE_SHOT_EVERY_M := 15.0
const CHASE_AFTER_S: Array[float] = [0.3, 0.8, 1.5]
const SETTLE_FRAMES := 2  # frames a review camera must have been in place before its picture is taken
const MAX_STEP_M := 0.2  # largest rise or fall of the rider from one tick to the next
const MAX_BELOW_M := 0.25  # the rider never sits lower than its surface by more than this (the
# wheels' average height sits a little under the center point on a crest)

var _ride: Node
var _dir: String
var _trace := RideTrace.new()
var _path: Route
var _grid: TileGrid
var _progress := -1.0
var _elapsed := 0.0
var _stalled := 0.0
var _respawns := 0
var _below := 0.0
var _off_path := 0.0  # farthest the rider got from the planned path
var _off_at := Vector2.ZERO
var _last_y := NAN
var _worst_step := 0.0
var _tile := Vector2i(-999, -999)
var _held_back := 0  # ticks the edge stop held the speed below the target
var _speeds: Array[float] = []  # speed at each crossing, km/h
var _render := false
var _frame_us := 0
var _shot_seams: Array = []  # crossings still being photographed: [point, along-seam direction, next shot meters]
var _shot_index := 0
var _capture_frame := false
var _high_pending := false
var _done := false
var _surfaces: Array[String] = ["ground"]  # the surfaces ridden, in order
var _structure_shot_at := -INF  # progress of the last saddle view on a structure
var _chase_due: Array = []  # [elapsed time, name] of chase-camera views still to save
var _settled := 0  # frames the saddle view has been in place


func configured(ride: Node, dir: String) -> SeamDriver:
	_ride = ride
	_ride.hud.visible = false  # review pictures show the place, not the speed, grade and key help
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	_render = DisplayServer.get_name() != "headless"
	var world: WorldBuilder = ride.world
	_grid = world.streamer.grid
	world.streamer.tile_event.connect(func(text: String) -> void: _trace.event(_elapsed, text))
	ride.bike.respawned.connect(func() -> void:
		if not _done:
			_respawns += 1
			print("SEAM respawned at t=%.1f s near (%.0f, %.0f)" % [_elapsed, _ride.bike.state.x, _ride.bike.state.z]))
	ride.bike.steer_device = BikeInput.Device.STICK
	var start := Vector2(world.route.start_point().x, world.route.start_point().z)
	var to := start + Vector2(2.0 * _grid.size_m, 0.0)
	if ride.args.has("to"):
		var xz := str(ride.args.to).split(",")
		to = Vector2(float(xz[0]), float(xz[1]))
	var pts := RoadPath.find(_all_roads(world.data_dir), start, to)
	if pts.size() < 2:
		push_error("SEAM no road path from %s to %s" % [start, to])
		get_tree().quit(1)
		return self
	var cum := [0.0]
	var flat := [[pts[0].x, pts[0].y, pts[0].z]]
	for i in range(1, pts.size()):
		var gap := Vector2(pts[i].x, pts[i].z).distance_to(Vector2(flat[-1][0], flat[-1][2]))
		if gap < MIN_PATH_STEP_M and i < pts.size() - 1:
			continue  # a node a few decimeters on: its direction is noise that Autopilot would brake for
		flat.append([pts[i].x, pts[i].y, pts[i].z])
		cum.append(cum[-1] + gap)
	_path = Route.from_data([], {"points": flat, "cum_dist": cum}, [], _grid.bounds())
	_done = true  # until the path's start is loaded and the bike is on it
	_start(Vector2(pts[0].x, pts[0].z), _path.heading_at(0.0))
	print("SEAM path %.0f m from (%.0f, %.0f) to (%.0f, %.0f), %d points" % [_path.length(), pts[0].x, pts[0].z, pts[-1].x, pts[-1].z, flat.size()])
	_frame_us = Time.get_ticks_usec()
	return self


func _start(p: Vector2, heading: float) -> void:
	if not await (_ride.world as WorldBuilder).streamer.load_now(p):
		push_error("SEAM the start's tile did not load")
		get_tree().quit(1)
		return
	_ride.bike.place_at(p.x, p.y, heading)
	_done = false


## Every street of every present tile (no footways, paths, service roads or links: the ride wants
## roads wide enough to read at speed), one copy per id: the whole network, for planning only.
func _all_roads(dir: String) -> Array:
	var seen := {}
	for t in _grid.present():
		var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(TileGrid.folder(t)).path_join("roads.json")))
		if list is Array:
			for r in list:
				if not (RoadMask.PATH_KINDS.has(r.kind) or r.kind == "service" or str(r.kind).ends_with("_link")):
					seen[str(r.id)] = r
	return seen.values()


func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	_trace.frame(_elapsed, (now - _frame_us) / 1000.0, not (_capture_frame or _elapsed == 0.0))
	if _capture_frame:
		_trace.event(_elapsed, "screenshot")
	elif _elapsed == 0.0:
		_trace.event(_elapsed, "before the start")
	var streaming_ms := (_ride.world as WorldBuilder).streamer.last_pump_us / 1000.0
	if streaming_ms >= 1.0:
		_trace.event(_elapsed, "streaming %.1f ms" % streaming_ms)
	_capture_frame = false
	_frame_us = now
	if _render and not _done and not _high_pending:
		_shoot()


func _physics_process(dt: float) -> void:
	if _done:
		return
	var bike: BikeController = _ride.bike
	var s := bike.state
	_elapsed += dt
	var d := Autopilot.decide(s, _path, _ride.tuning, _progress, dt)
	_progress = d.progress
	_press("pedal", d.pedal)
	_press("brake", d.brake)
	var ask := BikeInput.stick_for(d.steer, _ride.tuning)
	_press("steer_right", maxf(ask, 0.0))
	_press("steer_left", maxf(-ask, 0.0))
	if d.brake == 0.0:
		_hold_speed(bike)
	var off := _path.route_distance(s.x, s.z)
	if off > _off_path:
		_off_path = off
		_off_at = Vector2(s.x, s.z)
	_record(bike)
	_stalled = _stalled + dt if s.speed < 0.3 else 0.0
	if _progress >= _path.length() - END_SHORT_M or _elapsed > TIMEOUT_S or _stalled > STALL_S:
		_finish()


## Tops the speed up to the target only where Autopilot would not brake at the target for any bend
## ahead, and never past what EdgeStop allows.
func _hold_speed(bike: BikeController) -> void:
	var s := bike.state
	var target := TARGET_KMH / 3.6
	var probe := s.duplicate()
	probe.speed = target
	if Autopilot.decide(probe, _path, _ride.tuning, _progress, 0.0).brake > 0.0:
		return
	var world: WorldBuilder = _ride.world
	var reach: float = target * target / (2.0 * _ride.tuning.brake_decel_ms2) + EdgeStop.MARGIN_M + 2.0 * EdgeStop.PROBE_M
	var cap: float = EdgeStop.speed_cap(EdgeStop.distance_to_unready(_grid, world.streamer.is_ready, s.x, s.z, s.heading, reach), _ride.tuning.brake_decel_ms2)
	if cap < target:
		_held_back += 1
	s.speed = maxf(s.speed, minf(target, cap))


func _record(bike: BikeController) -> void:
	var s := bike.state
	var hit := bike.surface_hit
	var rider_y: float = bike.global_position.y / _ride.tuning.terrain_exaggeration
	var road := (_ride.world as WorldBuilder).route.nearest_road(s.x, s.z, 6.0)
	var surface_y := hit.y if hit.road_id != "" or road == null else road.y
	_trace.height(_elapsed, rider_y, surface_y, _near_seam(s.x, s.z))
	_below = maxf(_below, hit.y - rider_y)
	if not is_nan(_last_y):
		_worst_step = maxf(_worst_step, absf(rider_y - _last_y))
	_last_y = rider_y
	var surface_name := "ground" if hit.road_id == "" else hit.road_id
	if surface_name != _surfaces[-1]:
		_surfaces.append(surface_name)
		_trace.event(_elapsed, "surface %s at (%.1f; %.1f) heading %.0f" % [surface_name, s.x, s.z, rad_to_deg(s.heading)])
		for after in CHASE_AFTER_S:
			_chase_due.append([_elapsed + after, "chase_onto_%s_%.1fs" % [surface_name, after]])
	var t := _grid.tile_of(s.x, s.z)
	if t != _tile:
		if _tile != Vector2i(-999, -999):
			_trace.crossing(_elapsed, _tile, t)
			var on := (_ride.world as WorldBuilder).route.nearest_road(s.x, s.z)
			var road_name: String = "-" if on == null else "%s %s" % [on.road_id, (_ride.world as WorldBuilder).route.road(on.road_id).get("name", "")]
			_trace.event(_elapsed, "cross %d_%d -> %d_%d at (%.0f; %.0f) on %s" % [_tile.x, _tile.y, t.x, t.y, s.x, s.z, road_name])
			_speeds.append(s.speed * 3.6)
		_tile = t


## Meters to the nearest tile edge line, under NEAR_SEAM_M.
func _near_seam(x: float, z: float) -> bool:
	var fx := fposmod(x - _grid.x0, _grid.size_m)
	var fz := fposmod(z - _grid.z0, _grid.size_m)
	return minf(minf(fx, _grid.size_m - fx), minf(fz, _grid.size_m - fz)) < NEAR_SEAM_M


## Saddle views across each seam, every SHOT_EVERY_M from SHOT_SPAN_M before it to SHOT_SPAN_M after,
## and one high view along it; the chase camera comes back between shots.
func _shoot() -> void:
	var bike: BikeController = _ride.bike
	var s := bike.state
	var cam: ChaseCamera = _ride.camera
	var p := Vector2(s.x, s.z)
	var fwd := s.forward()
	if not _chase_due.is_empty() and _elapsed >= _chase_due[0][0] - SETTLE_FRAMES / 60.0:
		cam.fixed_view = null
		_settled = 0
		if _elapsed >= _chase_due[0][0]:
			_save("%02d_%s" % [_shot_index, _chase_due.pop_front()[1]])
		return
	var seam := _seam_ahead(p, fwd)
	var on_structure := bike.surface_hit != null and bike.surface_hit.road_id != ""
	if seam.is_empty() and not on_structure:
		cam.fixed_view = null
		_settled = 0
		return
	var eye := bike.global_position + Vector3(0.0, 1.55, 0.0) + Vector3(fwd.x, 0.0, fwd.y) * EYE_AHEAD_M
	var look := eye + Vector3(fwd.x, -0.06, fwd.y) * 30.0
	_settled += 1
	var drawn := _settled > SETTLE_FRAMES  # the saddle view has been drawn, not the chase view before it
	cam.fixed_view = Transform3D(Basis(), eye).looking_at(look, Vector3.UP)
	if seam.is_empty():
		if drawn and _progress - _structure_shot_at >= STRUCTURE_SHOT_EVERY_M:
			_structure_shot_at = _progress
			_save("%02d_on_%s_%04dm" % [_shot_index, bike.surface_hit.road_id, int(_progress)])
		return
	var along: float = seam.along
	var key: String = "%d_%s" % [_seam_number(along), seam.key]
	var due := snappedf(along, SHOT_EVERY_M)
	if drawn and absf(along - due) < s.speed / 60.0 * 0.6 and not _shot_seams.has(key + str(due)):
		_shot_seams.append(key + str(due))
		_save("%02d_seam%s_%+03dm" % [_shot_index, key, int(due)])
		if absf(due) < 0.01:
			seam.key = key
			_save_high(seam)


## Which crossing this is (1 for the first): the coming one before the line, the last one after it.
func _seam_number(along: float) -> int:
	return _trace.crossings().size() + (1 if along < 0.0 else 0)


## The seam the rider is crossing within SHOT_SPAN_M: {key, along (signed meters past it), point, dir}.
func _seam_ahead(p: Vector2, fwd: Vector2) -> Dictionary:
	for axis in [0, 1]:
		var o := _grid.x0 if axis == 0 else _grid.z0
		var v := p.x if axis == 0 else p.y
		var f := fwd.x if axis == 0 else fwd.y
		if absf(f) < 0.3:
			continue
		var line := o + roundf((v - o) / _grid.size_m) * _grid.size_m
		var along := (v - line) / f  # signed meters past the line along the way of travel
		if absf(v - line) <= SHOT_SPAN_M * absf(f):
			var at := Vector2(line, p.y) if axis == 0 else Vector2(p.x, line)
			return {"key": ("x%d" if axis == 0 else "z%d") % int(line), "along": along, "point": at, "axis": axis}
	return {}


func _save(name: String) -> void:
	_shot_index += 1
	_capture_frame = true
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join(name + ".png"))


## From above and behind, looking along the seam line so it runs away from the camera.
func _save_high(seam: Dictionary) -> void:
	var cam: ChaseCamera = _ride.camera
	var world: WorldBuilder = _ride.world
	var at: Vector2 = seam.point
	var dir := Vector2(0.0, 1.0) if seam.axis == 0 else Vector2(1.0, 0.0)
	var back := at - dir * 70.0
	var y := world.visual_y(world.height_field.height_at(back.x, back.y))
	var eye := Vector3(back.x, y + HIGH_VIEW_M, back.y)
	var target := Vector3(at.x + dir.x * 60.0, world.visual_y(world.height_field.height_at(at.x + dir.x * 60.0, at.y + dir.y * 60.0)), at.y + dir.y * 60.0)
	cam.fixed_view = Transform3D(Basis(), eye).looking_at(target, Vector3.UP)
	_high_pending = true
	await get_tree().process_frame
	await get_tree().process_frame
	_save("%02d_seam%s_high" % [_shot_index, seam.key])
	_high_pending = false


## The tunnel's fixed review views (TunnelViews), each drawn for SETTLE_FRAMES before it is saved.
func _save_tunnel_views(id: String) -> void:
	var world: WorldBuilder = _ride.world
	if not world.route.has_road(id):
		push_error("SEAM no loaded road %s for --tunnel" % id)
		return
	var cam: ChaseCamera = _ride.camera
	_ride.bike.visible = false  # the fixed views show the place, not a rider frozen at the end of the ride
	for v in TunnelViews.plan(world.route.road(id), world.height_field):
		var eye: Vector3 = v.eye
		var look: Vector3 = v.look
		eye.y = world.visual_y(eye.y)
		look.y = world.visual_y(look.y)
		cam.fixed_view = Transform3D(Basis(), eye).looking_at(look, Vector3.UP)
		for i in SETTLE_FRAMES + 1:
			await get_tree().process_frame
		_save("%02d_tunnel_%s_%s" % [_shot_index, id, v.name])
	_ride.bike.visible = true


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _finish() -> void:
	_done = true
	var world: WorldBuilder = _ride.world
	var f := _trace.frame_summary()
	var h := _trace.height_summary()
	var near := _trace.worst_near_crossings(2.0)
	var problems: Array[String] = []
	if _progress < _path.length() - END_SHORT_M:
		var s: BikeState = _ride.bike.state
		problems.append("stopped at %.0f of %.0f m at (%.1f, %.1f) heading %.0f deg on %s" % [_progress, _path.length(), s.x, s.z, rad_to_deg(s.heading), _surfaces[-1]])
	if _below > MAX_BELOW_M:
		problems.append("fell %.2f m below the surface" % _below)
	if _worst_step > MAX_STEP_M:
		problems.append("stepped %.2f m in one tick" % _worst_step)
	if _off_path > MAX_OFF_PATH_M:
		problems.append("left the road path by %.1f m at (%.0f, %.0f)" % [_off_path, _off_at.x, _off_at.y])
	if _respawns > 0:
		problems.append("%d respawns" % _respawns)
	var min_seams := int(_ride.args.get("min-seams", 2))
	var min_unloads := int(_ride.args.get("min-unloads", 1))
	if _trace.crossings().size() < min_seams:
		problems.append("crossed %d seams" % _trace.crossings().size())
	if world.streamer.stats.unloaded < min_unloads:
		problems.append("tiles loaded %d unloaded %d" % [world.streamer.stats.loaded, world.streamer.stats.unloaded])
	if _ride.args.has("expect-road") and not _surfaces.has(str(_ride.args["expect-road"])):
		problems.append("never on road %s" % _ride.args["expect-road"])
	var load_line := "machine load (uptime) is in the run log; frames marked not counted were slowed by a screenshot"
	FileAccess.open(_dir.path_join("frames.csv"), FileAccess.WRITE).store_string(_trace.frames_csv() + "\n# summary: median %.2f ms, p99 %.2f ms, worst %.2f ms over %d frames; worst within 2 s of each crossing: %s ms; %s\n" % [
		f.median_ms, f.p99_ms, f.worst_ms, f.frames, ", ".join(near.map(func(v: float) -> String: return "%.2f" % v)), load_line])
	FileAccess.open(_dir.path_join("height.csv"), FileAccess.WRITE).store_string(_trace.height_csv() + "\n")
	if _render and _ride.args.has("tunnel"):
		await _save_tunnel_views(str(_ride.args.tunnel))
	var verdict := "OK" if problems.is_empty() else "FAILED (%s)" % ", ".join(problems)
	print("SEAM %s ride %.0f m in %.1f s, crossings %d at %s km/h; tiles loaded %d unloaded %d failed %d; edge-stop ticks %d; farthest off the path %.1f m" % [
		verdict, _progress, _elapsed, _trace.crossings().size(), ", ".join(_speeds.map(func(v: float) -> String: return "%.0f" % v)),
		world.streamer.stats.loaded, world.streamer.stats.unloaded, world.streamer.stats.failed, _held_back, _off_path])
	print("SEAM frames median %.2f ms p99 %.2f ms worst %.2f ms over %d frames; worst within 2 s of each crossing %s ms; worst build piece %.2f ms" % [
		f.median_ms, f.p99_ms, f.worst_ms, f.frames, ", ".join(near.map(func(v: float) -> String: return "%.2f" % v)), world.streamer.stats.worst_piece_us / 1000.0])
	print("SEAM surfaces %s" % " -> ".join(_surfaces))
	print("SEAM height largest step per tick %.3f m near seams (%d ticks), %.3f m elsewhere; deepest below surface %.3f m" % [h.seam_step_m, h.seam_ticks, h.mid_step_m, _below])
	get_tree().quit(0 if problems.is_empty() else 1)
