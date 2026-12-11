class_name Units
## The units the game shows lengths in (Matt, 2026-12-10): distances in meters,
## yards or feet (`Settings.dist_unit`), heights in meters or feet
## (`Settings.height_unit`), each set on its own in the menu's Interface tab.
## The game itself counts in meters: every length the player reads goes
## through here on its way to the screen.

const DIST_NAMES := ["Meters", "Yards", "Feet"]
const HEIGHT_NAMES := ["Meters", "Feet"]
const PER_METER := [1.0, 1.0936133, 3.2808399]
const SHORT := ["m", "yd", "ft"]


static func _unit(height: bool) -> int:
	return (2 if Settings.height_unit == 1 else 0) if height else clampi(Settings.dist_unit, 0, 2)


## "86.4 m", "94.5 yd", "284 ft". `fine` gives a decimal under a hundred,
## `step` rounds to that many of the unit ("240 m to the north").
static func dist(meters: float, fine := false, step := 1, height := false) -> String:
	var u := _unit(height)
	var v: float = meters * PER_METER[u]
	if fine and absf(v) < 100.0:
		return "%.1f %s" % [v, SHORT[u]]
	var n := roundi(absf(v) / step) * step
	var s := str(n) if n < 1000 else "%d,%03d" % [n / 1000, n % 1000]
	return ("-" if v < 0.0 and n > 0 else "") + s + " " + SHORT[u]


## A height or depth, in the unit chosen for elevation.
static func height(meters: float, fine := false) -> String:
	return dist(meters, fine, 1, true)
