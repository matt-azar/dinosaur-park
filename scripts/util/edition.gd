class_name Edition
extends RefCounted
## The browser version (Matt, 2026-12-13): the same game as the desktop one,
## with no time limit, but without the voices (the clips are left out of its
## export) and with only Small and Medium islands (Large and Huge say
## "Desktop version only"). Its showcase is the desktop's, a Medium park
## (`SaveSystem.showcase_file`, one file since 2026-12-13). A save is the same file in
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


## The island size of the next new park or reserve, an index into
## Game.MAP_SIZES: the player's choice (`Settings.map_size`), or the largest
## this version makes when that is bigger. The browser keeps settings of its
## own and their default is Large, so the choice alone is not enough there.
## The title's size list, its island picture and the park built (main, and
## Loading's island begun early) all go by this.
static func new_park_size() -> int:
	var i := clampi(Settings.map_size, 0, Game.MAP_SIZES.size() - 1)
	while i > 0 and not cells_ok(Game.MAP_SIZES[i]):
		i -= 1
	return i


## The next new park's island, in cells a side.
static func new_park_cells() -> int:
	return Game.MAP_SIZES[new_park_size()]


## A size's name in the title's list ("Medium (384 m)"); one this version
## cannot make says so ("Large (512 m) - Desktop version only").
static func size_name(i: int) -> String:
	var text: String = Game.MAP_SIZE_NAMES[i]
	return text if cells_ok(Game.MAP_SIZES[i]) else "%s - %s" % [text, DESKTOP_ONLY]


## Whether spoken lines can be heard (the browser version has no clips).
static func voices() -> bool:
	return not web()
