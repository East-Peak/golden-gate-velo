extends SceneTree
## godot --headless --path spikes/look --script scripts/make_env.gd  -> writes look_environment.tres


func _init() -> void:
	var err := ResourceSaver.save(LookEnv.make(), "res://look_environment.tres")
	print("saved look_environment.tres err=", err)
	quit()
