extends RefCounted
## The browser's side of --slottest, run by main._slot_test when the run is
## the browser version (`--asweb`, with a Small or Medium park: `--demo --asweb
## --cells=128 --slottest`, "slotweb" in run_all.sh). Matt, 2026-12-13: "I
## also want exported save files to still interop with the desktop version."
## A save made here is the desktop's file with the island's size in its head;
## a Large park (the showcase file, 256 cells, only read) is listed with the
## reason, refused by Load, Continue, load_slot and Import, and taken by the
## desktop (Edition switched off for a moment, as on the desktop); an older
## head without the size still gives it. Returns what failed.


static func run(main: Node) -> Array[String]:
	var fails: Array[String] = []
	var check := func(what: String, ok: bool) -> void:
		if not ok:
			fails.append("web: " + what)
	var menu: Menu = main.menu
	var was := SaveSystem.current
	var before := SaveSystem.list().size()
	check.call("a Small or Medium park to test with (--cells=128)", Edition.web() and Edition.cells_ok(Game.map_cells))

	# A park saved in the browser: the island's size in its head, and the
	# desktop takes its file as it is.
	var small := SaveSystem.save_new("Slot Web: Small")
	var h := SaveSystem.head(small)
	check.call("the size is in the head", small != "" and int(h.get("cells", 0)) == Game.map_cells
		and _first_line(SaveSystem.path(small)).contains("\"cells\":%d" % Game.map_cells) and h.get("ok", false) and h.get("why", "?") == "")
	var text := SaveSystem.export_text(small)
	check.call("the browser takes its own file", SaveSystem.import_problem(text) == "")
	_as_desktop(true)
	var taken := SaveSystem.import_text(text)
	check.call("the desktop takes the browser's file", SaveSystem.import_problem(text) == "" and taken != ""
		and int(SaveSystem.read(taken).get("cells", 0)) == Game.map_cells
		and int(SaveSystem.read(taken)["game"]["money"]) == int(SaveSystem.read(small)["game"]["money"]))
	_as_desktop(false)
	check.call("an imported save keeps the size in its head", taken != "" and _first_line(SaveSystem.path(taken)).contains("\"cells\":%d" % Game.map_cells))
	SaveSystem.delete(taken)
	var auto_was := SaveSystem.auto_slot
	SaveSystem.auto_slot = "autotest"
	check.call("an autosave has the size in its head", SaveSystem.autosave() and int(SaveSystem.head("autotest").get("cells", 0)) == Game.map_cells
		and _first_line(SaveSystem.path("autotest")).contains("\"cells\""))
	SaveSystem.delete("autotest")
	SaveSystem.auto_slot = auto_was

	# A head from before the size was in it: read from the park, not parsed.
	var old_head := SaveSystem.new_slot("Slot Web: Old head")
	_write(old_head, _without_cells(text, "Slot Web: Old head", 0))
	check.call("an older head still gives the size", int(SaveSystem.head(old_head).get("cells", 0)) == Game.map_cells and SaveSystem.head(old_head).get("ok", false))
	var old_in := SaveSystem.import_text(_without_cells(text, "Slot Web: Old head in", 0))
	check.call("importing an older head adds the size", old_in != "" and _first_line(SaveSystem.path(old_in)).contains("\"cells\":%d" % Game.map_cells))
	SaveSystem.delete(old_in)

	# A Large park (Matt's showcase, 256 cells, its head written before the
	# size was in it), saved as the newest of all.
	# The browser's own pack leaves that file out, so there a Large park is
	# made from the small one: the same park on 256 cells of flat ground.
	var big_text := FileAccess.get_file_as_string(SaveSystem.SHOWCASE) if FileAccess.file_exists(SaveSystem.SHOWCASE) else _as_large(text)
	var big := SaveSystem.new_slot("Slot Web: Large")
	_write(big, _without_cells(big_text, "Slot Web: Large", int(Time.get_unix_time_from_system()) + 3600))
	var ms := Time.get_ticks_usec()
	var bh := SaveSystem.head(big)
	ms = Time.get_ticks_usec() - ms
	var listed := SaveSystem.list().filter(func(x: Dictionary) -> bool: return x["slot"] == big)
	check.call("the Large park is listed and not ok", big_text.length() > 1000 and int(bh.get("cells", 0)) == 256 and not bh.get("ok", true)
		and listed.size() == 1 and not listed[0]["ok"])
	check.call("the list says why", String(bh.get("why", "")) == "Large island. Play it in the desktop version.")
	var newest := SaveSystem.latest()
	SaveSystem.forget_latest()
	check.call("Continue passes it by", newest.get("slot", "") != big)
	check.call("it is not read", SaveSystem.read(big).is_empty())
	var refusal := "That park is on a Large island. Large and Huge islands are in the desktop version only."
	Game.pending_load = {}
	check.call("load_slot refuses it and says so", not SaveSystem.load_slot(big, main.get_tree()) and Game.pending_load.is_empty()
		and String(Game.notices[-1]["text"]) == refusal)
	check.call("Import refuses it and says so", SaveSystem.import_problem(big_text) == refusal)
	var count := SaveSystem.list().size()
	menu.take_file("showcase.dinopark.json", big_text)
	check.call("nothing is written", SaveSystem.list().size() == count and menu._file_note == refusal)
	# Its row: the reason, Load off, Export on.
	menu.open(0)
	menu.open_browser("open")
	var row := {}
	for panel: Node in menu._browser_list.get_children():
		if not panel is PanelContainer:
			continue
		var line: HBoxContainer = panel.get_child(0)
		var words: VBoxContainer = line.get_child(0)
		if (words.get_child(0) as Label).text.begins_with("Slot Web: Large"):
			row["sub"] = (words.get_child(1) as Label).text
			for b: Node in line.get_children():
				if b is Button:
					row[(b as Button).text] = (b as Button).disabled
	menu.close_browser()
	menu.close()
	check.call("its row says why, with Load off and Export on", row.get("sub", "") == bh.get("why", "?") and row.get("Load", false) and row.has("Export") and not row["Export"])

	# The same file on the desktop: listed, read and taken in.
	_as_desktop(true)
	var dh := SaveSystem.head(big)
	check.call("the desktop lists the Large park as ok", dh.get("ok", false) and dh.get("why", "?") == "" and int(dh.get("cells", 0)) == 256)
	check.call("the desktop takes its file", SaveSystem.import_problem(big_text) == "")
	check.call("the desktop reads it", int(SaveSystem.read(big).get("cells", 0)) == 256)
	_as_desktop(false)

	for slot: String in [small, old_head, big]:
		SaveSystem.delete(slot)
	SaveSystem.current = was
	check.call("left as found", SaveSystem.list().size() == before)
	print("SLOTWEB the Large park's size read from its older head in %.1f ms (%d KB of %d KB)" % [ms / 1000.0, (big_text.find("\"cells\":") + 1023) / 1024, big_text.length() / 1024])
	return fails


## Edition as on the desktop (true) or back to the browser (false). The heads
## read so far say what one version can load, so they are read again.
static func _as_desktop(on: bool) -> void:
	Edition._web = 0 if on else 1
	SaveSystem._heads.clear()


static func _first_line(file: String) -> String:
	var f := FileAccess.open(file, FileAccess.READ)
	return f.get_line() if f != null else ""


static func _write(slot: String, text: String) -> void:
	var f := FileAccess.open(SaveSystem.path(slot), FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A save's text made into a Large park (256 cells of flat ground under the
## same buildings), enough for the checks that refuse or read it.
static func _as_large(text: String) -> String:
	var cut := text.find("\n")
	var top: Dictionary = (JSON.parse_string(text.substr(0, cut).trim_suffix(",") + "}") as Dictionary)["head"]
	var data: Dictionary = JSON.parse_string("{" + text.substr(cut + 1))
	data["cells"] = 256
	var ground := PackedFloat32Array()
	ground.resize(257 * 257)
	data["terrain"] = Marshalls.raw_to_base64(ground.to_byte_array())
	top["cells"] = 256
	return "{\"head\":%s,\n%s" % [JSON.stringify(top), JSON.stringify(data).substr(1)]


## A save's text with its head as heads were before 2026-12-13 (no "cells"),
## named `name` and, if `saved_at` is given, made then.
static func _without_cells(text: String, name: String, saved_at: int) -> String:
	var cut := text.find("\n")
	var top: Dictionary = (JSON.parse_string(text.substr(0, cut).trim_suffix(",") + "}") as Dictionary)["head"]
	top.erase("cells")
	top["name"] = name
	if saved_at > 0:
		top["saved_at"] = saved_at
	return "{\"head\":%s,\n%s" % [JSON.stringify(top), text.substr(cut + 1)]
