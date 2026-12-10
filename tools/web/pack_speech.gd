extends SceneTree
## Writes the spoken clips into a pack of their own, export/web/speech.pck
## (tools/web/build.sh runs it): itch.io allows no file over 200 MB, and with
## the clips inside it index.pck was 244 MB. Speech.mount() loads it.
## Usage: godot --headless --path . --script tools/web/pack_speech.gd [-- OUT]

const DIR := "res://assets/speech/"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "export/web/speech.pck"
	var pck := PCKPacker.new()
	if pck.pck_start(out) != OK:
		push_error("pack_speech: cannot write " + out)
		quit(1)
		return
	var clips := 0
	var missing := 0
	pck.add_file(DIR + "index.json", DIR + "index.json")
	for voice: String in DirAccess.get_directories_at(DIR):
		for f: String in DirAccess.get_files_at(DIR + voice):
			if not f.ends_with(".ogg"):
				continue
			var imp := DIR + voice + "/" + f + ".import"
			var cfg := ConfigFile.new()
			if cfg.load(imp) != OK:
				missing += 1
				continue
			var made := String(cfg.get_value("remap", "path", ""))
			if made == "" or not FileAccess.file_exists(made):
				missing += 1
				continue
			pck.add_file(imp, imp)
			pck.add_file(made, made)
			clips += 1
	pck.flush()
	print("SPEECHPACK %d clips, %d missing, %s" % [clips, missing, out])
	quit(1 if missing > 0 or clips == 0 else 0)
