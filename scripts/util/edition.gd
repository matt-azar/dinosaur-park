class_name Edition
extends RefCounted
## The browser version (Matt, 2026-12-13): the same game as the desktop one,
## with no time limit, but without the voices (the clips are left out of its
## export) and with only Small and Medium islands (Large and Huge say
## "Desktop version only"). It starts its own showcase, a small park about
## halfway developed (`SaveSystem.showcase_file`). A save is the same file in
## both, so an exported save loads in either; the browser refuses a Large or
## Huge park politely.
##
## The browser must never constrain the desktop game (Matt, 2026-12-12): off
## the web every check here allows everything. `--asweb` gives a desktop run
## the browser's limits, for tests (docs/web-build.md).

## The largest island the browser version makes or loads, in cells a side.
const WEB_MOST_CELLS := 192
const DESKTOP_ONLY := "Desktop version only"

static var _web := -1


## True in the browser version, or with --asweb.
static func web() -> bool:
	if _web < 0:
		_web = 1 if OS.has_feature("web") or OS.get_cmdline_user_args().has("--asweb") else 0
	return _web == 1


## Whether this version can make or load an island of `cells` a side.
static func cells_ok(cells: int) -> bool:
	return not web() or cells <= WEB_MOST_CELLS


## The size's first word ("Large"), or its cells when it is not one of ours.
static func size_word(cells: int) -> String:
	var i := Game.MAP_SIZES.find(cells)
	return Game.MAP_SIZE_NAMES[i].get_slice(" ", 0) if i >= 0 else "%d-cell" % cells


## Why a park of `cells` a side cannot be played here ("" if it can).
static func size_problem(cells: int) -> String:
	if cells_ok(cells):
		return ""
	return "%s islands are in the desktop version only." % size_word(cells)


## Whether spoken lines can be heard (the browser version has no clips).
static func voices() -> bool:
	return not web()
