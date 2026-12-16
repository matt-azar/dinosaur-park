extends SceneTree
## godot --headless --path . --script res://tools/engine-experiment/export_models.gd -- OUTDIR
## Convert the installed art once. No game scene or park save is needed.

var _started := false


func _process(_delta: float) -> bool:
	# If a script error aborts the export, don't leave a headless process running.
	if _started:
		quit(1)
		return false
	_started = true
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0].is_empty() or args[0].begins_with("--"):
		printerr("Use -- OUTDIR to choose a directory for the converted models.")
		quit(2)
		return false
	# Wait for the autoloads before compiling code that uses Game.
	var catalog := load("res://tools/engine-experiment/model_catalog.gd") as Script
	if catalog == null or not catalog.can_instantiate() or not catalog.new().write(args[0]):
		printerr("Could not finish exporting models to ", args[0])
		quit(1)
	else:
		quit(0)
	return false
