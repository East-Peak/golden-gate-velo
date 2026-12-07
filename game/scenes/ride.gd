extends Node3D
## The ride: wires the world, bike, camera, HUD, tuning panel and credits together. Command line (after --):
##   --place=<name>   data folder under res://data (default: the velodrome/place project setting)
##   --at=<x>,<z>     a tiled place's start (default: its meta.json "start", else the middle of its tiles)
##   --landmarks=<way>  how the three landmarks are drawn: plain (default), modeled or generated (--place=sf)
##   --landmarkshots=<dir>  with --landmarks and --place=sf: each landmark's views saved there, then quit
##   --seam=<dir>     ride a tiled place across tile seams at speed, write the evidence there, quit
##   --city=<dir>     windowed, with --place=sf --at --to --label: whole-city frame rate, load times, pictures, quit
##   --cases=<dir>    ride every hard case of a tiled place (cases.json) both ways, judge, write evidence, quit
##   --shots=<dir>    drive the bike with scripted input and save screenshots there, then quit
##   --rider=<variant>  body variant from the fit file (default road_racer)
##   --camtrace=<file>  with --autopilot: write the camera's transform each frame (regression evidence), quit
##   --camreview=<dir>  windowed: look-around camera review pictures and measurements, quit
##   --autopilot      ride one lap headless-friendly through the real input actions, report, quit
##   --bench          windowed: hold each drop point and a high view with vsync off, print fps, quit
##   --sliders=<dir>  windowed: move every Look slider at runtime, report which change the picture, check the sun disc
##   --trees=<dir>    windowed: review sheet of every tree model at each level of detail, quit
##   --facades=<dir>  windowed, with --place=facades/<block>: the facade test's review pictures, quit

const USER_TUNING := "user://tuning.json"
const START_BEHIND_GATE_M := 14.0
const PREWARM_FRAMES := 3

var tuning := Tuning.new()
var world: WorldBuilder
var bike: BikeController
var camera: ChaseCamera
var hud: Hud
var panel: TuningPanel
var lap: LapTimer
var sim_time: float = 0.0
var ready_ms: int = 0  # milliseconds from process start to the world being rideable
var args := {}


func _ready() -> void:
	args = _parse_args()
	var scripted := args.has("shots") or args.has("autopilot") or args.has("tour") or args.has("bench") or args.has("sliders") or args.has("trees") or args.has("accuracy") or args.has("seam") or args.has("cases") or args.has("city") or args.has("camreview") or args.has("facades") or args.has("landmarkshots")
	if not scripted:
		tuning.load_json(USER_TUNING)
	for key in args:  # --t_<tuning name>=<value> overrides one tuning number (look experiments)
		if str(key).begins_with("t_"):
			tuning.set(str(key).substr(2), float(args[key]))
	var place: String = args.get("place", ProjectSettings.get_setting("velodrome/place", "testhill"))
	var loading := LoadingScreen.new()
	add_child(loading)
	world = WorldBuilder.new()
	world.landmark_way = LandmarkWay.parse(args.get("landmarks"))
	world.progress.connect(loading.update)
	add_child(world)
	var at: Variant = null
	if args.has("at"):
		var xz := str(args.at).split(",")
		at = Vector2(float(xz[0]), float(xz[1]))
	if not await world.build("res://data/%s" % place, tuning, at):
		push_error("No readable data in res://data/%s" % place)
		get_tree().quit(1)
		return
	if scripted and not world.world_done:  # review runs look at far places at once, so they wait for all of it
		await world.world_complete
	bike = BikeController.new()
	add_child(bike)
	bike.setup(tuning, world, args.get("rider", "road_racer"))
	if world.route.has_loop():
		var length := world.route.length()
		var gates: Array[float] = [0.0, length * 0.25, length * 0.5, length * 0.75]
		lap = LapTimer.new(gates, length)
		bike.respawned.connect(lap.invalidate)
		_start_on_route(length)
	else:
		bike.place_in_lane(world.route.start_point().x, world.route.start_point().z, world.route.start_heading())
	camera = ChaseCamera.new()
	add_child(camera)
	camera.setup(tuning, world, bike)
	camera.accept_mouse = not scripted
	world.look_rig.attach_post(camera)
	bike.set_physics_process(false)  # the ride starts when the card goes, not while it is up
	for i in PREWARM_FRAMES:  # draw the opening view under the card: its shaders and uploads are paid here
		await get_tree().process_frame
	bike.set_physics_process(true)
	loading.queue_free()
	ready_ms = Time.get_ticks_msec()
	print("LAUNCH world build %s ms; ready to ride %d ms after process start" % [world.stats, ready_ms])
	hud = Hud.new()
	add_child(hud)
	hud.setup(bike, lap)
	add_child(DebugOverlay.new().configured(bike))
	panel = TuningPanel.new()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	layer.add_child(panel)
	panel.setup(tuning)
	var credits := CreditsPanel.new()
	add_child(credits)
	credits.toggled.connect(_on_credits_toggled)
	camera.look_blocked = func() -> bool: return panel.visible or credits.visible
	if args.has("shots"):
		add_child(ShotsDriver.new().configured(self, args.shots))
	elif args.has("tour"):
		add_child(TourDriver.new().configured(self, str(args.tour)))
	elif args.has("bench"):
		add_child(BenchDriver.new().configured(self))
	elif args.has("trees"):
		add_child(TreeSheetDriver.new().configured(self, str(args.trees)))
	elif args.has("sliders"):
		add_child(SliderDriver.new().configured(self, str(args.sliders)))
	elif args.has("camreview"):
		add_child(CameraReviewDriver.new().configured(self, str(args.camreview)))
	elif args.has("accuracy"):
		add_child(AccuracyDriver.new().configured(self, str(args.accuracy)))
	elif args.has("facades"):
		add_child(FacadeDriver.new().configured(self, str(args.facades)))
	elif args.has("seam"):
		add_child(SeamDriver.new().configured(self, str(args.seam)))
	elif args.has("landmarkshots"):
		add_child(LandmarkDriver.new().configured(self, str(args.landmarkshots)))
	elif args.has("city"):
		add_child(CityDriver.new().configured(self, str(args.city)))
	elif args.has("cases"):
		add_child(CaseDriver.new().configured(self, str(args.cases)))
	elif args.has("autopilot"):
		add_child(AutopilotDriver.new().configured(self))
	if args.has("camtrace"):
		add_child(CameraTraceDriver.new().configured(self, str(args.camtrace)))


func _physics_process(dt: float) -> void:
	if hud == null:
		return  # the world is still building
	sim_time += dt
	hud.sim_time = sim_time
	if lap != null:
		lap.update(world.route.route_progress(bike.state.x, bike.state.z), sim_time)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("tuning"):
		panel.toggle()


## The bike waits while the credits are read, and keeps no key held from before.
func _on_credits_toggled(open: bool) -> void:
	TuningPanel.release_riding_inputs()
	bike.enabled = not open


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		TuningPanel.release_riding_inputs()
		if camera != null:
			camera.free_mouse()


func _start_on_route(length: float) -> void:
	var s := fposmod(-START_BEHIND_GATE_M, length)
	var p := world.route.point_at(s)
	bike.place_in_lane(p.x, p.z, world.route.heading_at(s))


func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else true
	return out
