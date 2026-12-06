extends SceneTree
## Writes CREDITS.md from game/rules/credits.gd (run: godot --headless -s scripts/make_credits.gd).


func _init() -> void:
	var f := FileAccess.open("res://CREDITS.md", FileAccess.WRITE)
	f.store_string(Credits.markdown())
	f.close()
	quit()
