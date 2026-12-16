extends SceneTree
## Run with the exporting Godot so the notices match its release templates.

func _init() -> void:
	var pages := preload("res://scripts/ui/licenses.gd").sections()
	if pages.is_empty():
		quit(1)
		return
	var path := OS.get_cmdline_user_args()[0]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot open " + path)
		quit(1)
		return
	for heading: String in pages:
		if not file.store_string("## %s\n%s\n\n" % [heading, pages[heading]]):
			push_error("Cannot write " + path)
			quit(1)
			return
	file.close()
	quit()
