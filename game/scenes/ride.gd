extends Node3D
## The ride: wires the world, bike, camera, HUD and tuning panel together. Command line (after --):
##   --place=<name>   data folder under res://data (default: the velodrome/place project setting)
##   --shots=<dir>    drive the bike with scripted input and save screenshots there, then quit
##   --rider=<variant>  body variant from the fit file (default road_racer)
##   --autopilot      ride one lap headless-friendly through the real input actions, report, quit

const USER_TUNING := "user://tuning.json"
const START_BEHIND_GATE_M := 14.0

var tuning := Tuning.new()
var world: WorldBuilder
var bike: BikeController
var camera: ChaseCamera
var hud: Hud
var panel: TuningPanel
var lap: LapTimer
var sim_time: float = 0.0
var args := {}


func _ready() -> void:
	args = _parse_args()
	var scripted := args.has("shots") or args.has("autopilot")
	if not scripted:
		tuning.load_json(USER_TUNING)
	var place: String = args.get("place", ProjectSettings.get_setting("velodrome/place", "testhill"))
	world = WorldBuilder.new()
	add_child(world)
	if not world.build("res://data/%s" % place, tuning):
		push_error("No readable data in res://data/%s" % place)
		get_tree().quit(1)
		return
	bike = BikeController.new()
	add_child(bike)
	bike.setup(tuning, world, args.get("rider", "road_racer"))
	var length := world.route.length()
	var gates: Array[float] = [0.0, length * 0.25, length * 0.5, length * 0.75]
	lap = LapTimer.new(gates, length)
	_start_on_route(length)
	camera = ChaseCamera.new()
	add_child(camera)
	camera.setup(tuning, world, bike)
	hud = Hud.new()
	add_child(hud)
	hud.setup(bike, lap)
	panel = TuningPanel.new()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	layer.add_child(panel)
	panel.setup(tuning)
	if args.has("shots"):
		add_child(ShotsDriver.new().configured(self, args.shots))
	elif args.has("autopilot"):
		add_child(AutopilotDriver.new().configured(self))


func _physics_process(dt: float) -> void:
	sim_time += dt
	hud.sim_time = sim_time
	lap.update(world.route.route_progress(bike.state.x, bike.state.z), sim_time)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("tuning"):
		panel.toggle()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		TuningPanel.release_riding_inputs()


func _start_on_route(length: float) -> void:
	var s := fposmod(-START_BEHIND_GATE_M, length)
	var p := world.route.point_at(s)
	bike.place_at(p.x, p.z, world.route.heading_at(s))


func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else true
	return out
