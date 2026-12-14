class_name Native
## The game's native library (Zig, native/src; built into bin/ by
## native/build.sh, see docs/native.md). The game needs it: without the
## library, or with one built from other sources than these scripts, the game
## stops at startup and says so (Matt, 2026-12-12: no GDScript fallback).
##
##   var k: Object = Native.make("MapKernel", Terrain.KERNEL)
##
## Every native class has a version of its own (`pub const VERSION` in its Zig
## file). The script names the one it was written for, so a change to one class
## is a change to two numbers, both its owner's. Pure kernels (numbers in,
## numbers out) keep a GDScript reference for their tests, not for the game.

## The version of the library's core these scripts expect (`DinoparkNative`:
## the binding, the world, jobs and rows; main.zig Core.VERSION).
const CORE := 5

static var _core: Object = null
static var _seen := {}   # class -> its version, once checked


## The library's core (`DinoparkNative`), one object for the whole game. Stops
## the game if the library is not loaded or its core is not `CORE`.
static func core() -> Object:
	if _core == null:
		if not ClassDB.class_exists("DinoparkNative"):
			stop("the native library is not loaded")
			return null
		var c: Object = ClassDB.instantiate("DinoparkNative")
		var v := int(c.call("version")) if c.has_method("version") else 0
		if "--nativestale" in OS.get_cmdline_user_args():
			v = -1   # for the suite: a library from other sources must stop the game (run_all.sh, `refuse`)
		if v != CORE:
			stop("the native library is version %d and the game wants %d" % [v, CORE])
			return null
		_core = c
	return _core


## A new native object of class `cls`, whose version must be `want`. Stops the
## game otherwise: the library in bin/ was built from other sources.
static func make(cls: String, want: int) -> Object:
	if core() == null:
		return null
	if not ClassDB.class_exists(cls):
		stop("the native library has no %s" % cls)
		return null
	var o: Object = ClassDB.instantiate(cls)
	if not _seen.has(cls):
		var v := int(o.call("version"))
		if v != want:
			stop("the native library's %s is version %d and the game wants %d" % [cls, v, want])
			return null
		_seen[cls] = v
	return o


## What is loaded, for logs and tests.
static func status() -> String:
	if not ClassDB.class_exists("DinoparkNative"):
		return "no library"
	var classes: Array[String] = []
	for cls: String in _seen:
		classes.append("%s %d" % [cls, _seen[cls]])
	classes.sort()
	return "core %d%s" % [CORE, "" if classes.is_empty() else ", " + ", ".join(classes)]


## The game cannot run: says why on the terminal and (on screen) in a box,
## then ends the process at once with a failing exit code, before anything
## trips over what is missing.
static func stop(why: String) -> void:
	var text := "Dinosaur Park cannot start: %s.\nBuild the library with native/build.sh (tools/setup.sh does it, and ./play before it starts the game), then import the project once: godot --headless --path . --import" % why
	printerr("NATIVE FATAL " + text)
	if DisplayServer.get_name() != "headless":
		OS.alert(text, "Dinosaur Park")
	if OS.kill(OS.get_process_id()) != OK:
		(Engine.get_main_loop() as SceneTree).quit(1)   # the browser: no processes to end


## The names of a row kind's fields, in row order, as its kernel lists them
## (`fields()`: comma-joined ASCII, native/src/rows.zig `names`).
static func fields(kernel: Object) -> PackedStringArray:
	return (kernel.call("fields") as PackedByteArray).get_string_from_ascii().split(",", false)


## "" if every field of `kernel` is a constant of the same name and index in
## `script` (the kind's GDScript file), otherwise what differs. Every kind's
## test checks this, so the two lists cannot drift apart.
static func fields_differ(kernel: Object, script: Script) -> String:
	var consts := script.get_script_constant_map()
	var names := fields(kernel)
	var bad: Array[String] = []
	for i in names.size():
		if not consts.has(names[i]):
			bad.append("%s is not in the script" % names[i])
		elif int(consts[names[i]]) != i:
			bad.append("%s is %d in the library and %d in the script" % [names[i], i, int(consts[names[i]])])
	return ", ".join(bad)
