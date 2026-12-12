class_name Native
## The game's native library (Zig, native/src; built into bin/ by
## native/build.sh, see docs/native.md). Every native kernel keeps its GDScript
## version as the reference and the fallback, so the game runs the same
## without the library: a thread that has not built it, a platform with no
## binary, or `--nonative` (to compare or to rule the library out).
##
##   var k: Object = Native.make("MapKernel")   # null: use the GDScript
##
## Results must match the GDScript to the bit (`--nativetest` checks).

## The library version these scripts expect (main.zig VERSION). An older
## library in bin/ is not used: rebuild it with native/build.sh.
const VERSION := 3

static var _checked := false
static var _on := false
static var _why := ""


## True when the library is loaded, current and not switched off.
static func available() -> bool:
	if not _checked:
		_checked = true
		if "--nonative" in OS.get_cmdline_user_args():
			_why = "switched off with --nonative"
		elif OS.get_environment("DINOPARK_NONATIVE") != "":
			# For a whole test run on the GDScript: DINOPARK_NONATIVE=1 tools/test/run_all.sh
			_why = "switched off with DINOPARK_NONATIVE"
		elif not ClassDB.class_exists("DinoparkNative"):
			_why = "no library (native/build.sh, then import the project)"
		else:
			var info: Object = ClassDB.instantiate("DinoparkNative")
			var v: int = info.call("version")
			if v < VERSION:
				_why = "library version %d, the scripts want %d: run native/build.sh" % [v, VERSION]
				push_warning("Native: " + _why)
			else:
				_on = true
				_why = "library version %d" % v
	return _on


## Why the library is or is not used, for logs and tests.
static func status() -> String:
	available()
	return _why


## A new native object of `cls`, or null if the library or the class is not there.
static func make(cls: String) -> Object:
	if not available() or not ClassDB.class_exists(cls):
		return null
	return ClassDB.instantiate(cls)
