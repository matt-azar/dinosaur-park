extends SceneTree
## Save a settled park and independent checks for the standalone executable.
## The game and its normal saves never read this format. See engine/README.md.

const FRAME := 240
const SECTIONS := {
	"MAP1": "park_map.gd",
	"RTE1": "park_routes.gd",
	"SCN1": "park_scenery.gd",
	"ENT1": "park_entities.gd",
	"GST1": "park_guests.gd",
	# AnimalKernel shares the live world. Its private replay must come last.
	"DIN1": "park_dinos.gd",
}

var _out := ""
var _frame := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--park-out="):
			_out = arg.trim_prefix("--park-out=")
	if not _out.is_absolute_path() or args.has("--demo") == args.has("--showcase") or not args.has("--deterministic"):
		printerr("Use --demo or --showcase with --deterministic --park-out=/absolute/output.park")
		quit(2)
		return
	if FileAccess.file_exists(_out):
		printerr("Output file already exists: ", _out)
		quit(2)
		return
	change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene"))


func _process(_delta: float) -> bool:
	if current_scene != null:
		_frame += 1
		if _frame == FRAME:
			var temp := _out + ".part.%d" % OS.get_process_id()
			if _capture(temp) and not FileAccess.file_exists(_out) and DirAccess.rename_absolute(temp, _out) == OK:
				quit(0)
			else:
				if FileAccess.file_exists(temp):
					DirAccess.remove_absolute(temp)
				printerr("Could not finish park capture: ", _out)
				quit(1)
		elif _frame > FRAME:
			# An error inside a section must not leave the headless run playing.
			quit(1)
	return false


func _capture(path: String) -> bool:
	var sim := root.get_node("Sim")
	var game := root.get_node("Game")
	if sim.tick < 1 or sim.held() or game.map == null:
		printerr("Park has not started")
		return false
	sim.settle()
	load("res://scripts/entities/eased.gd").restore()

	var file := FileAccess.open(path, FileAccess.WRITE_READ)
	if file == null:
		printerr(error_string(FileAccess.get_open_error()))
		return false
	file.store_buffer("DPARK002".to_ascii_buffer())
	file.store_64(sim.core.call("seed"))
	file.store_64(sim.tick)
	file.store_64(game.map.graph_version)
	for tag: String in SECTIONS:
		var section: Script = load("res://tools/engine-experiment/" + SECTIONS[tag])
		file.store_buffer(tag.to_ascii_buffer())
		file.store_32(0)
		var start := file.get_position()
		if not section.write(file, self):
			printerr("Failed to capture ", tag)
			return false
		var end := file.get_position()
		if file.get_error() != OK or end <= start or end > 128 * 1024 * 1024 - 32:
			return false
		file.seek(start - 4)
		file.store_32(end - start)
		file.seek(end)
	var size := file.get_position()
	file.flush()
	if file.get_error() != OK or file.get_length() != size:
		return false
	file.seek(0)
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK or hash.update(file.get_buffer(size)) != OK:
		return false
	file.seek(size)
	if not file.store_buffer(hash.finish()):
		return false
	file.flush()
	if file.get_error() != OK or file.get_length() != size + 32:
		return false
	file.close()
	print("PARK CAPTURE tick=%d bytes=%d" % [sim.tick, size + 32])
	return true
