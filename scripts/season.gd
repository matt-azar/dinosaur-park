class_name Season
extends RefCounted
## The island's wet and dry seasons, in parks and nature reserves alike
## (reserves 2026-12-11, ours; parks 2026-12-13, Matt: "Same seasons as
## reserve mode").
##
## Nothing is stored: the season follows from the day (`Game.day`,
## `Game.day_time`), so it needs no save and an old park loads into the season
## its day falls in. A year is DAYS long, the wet half first: a new island
## starts on the first day of the rains.
##   Growth   grass (mowing length, `Grounds`; pasture, `Livestock.grass_clock`)
##            and leaves (`Wildlife.leaf_clock`) grow back at `rate()`, from
##            1 + SWING at the height of the rains to 1 - SWING at the height
##            of the dry. The mean is 1, so a whole year grows what it did
##            before seasons.
##   Look     the global shader parameter `dry_season` (`dryness()`, set by
##            `paint()` once a second from Events) browns the grass through
##            the dry season (`season_grass` in shaders/common.gdshaderinc).
##   Weather  cloudy spells and storms are likelier in the wet season and
##            rarer in the dry, and severe storms come only in the wet (Events).

const DAYS := 24.0
const SWING := 0.6

## --season=F: start that share of the way through the year (pictures, tests).
static var shift := 0.0


## 0..1 through the year: 0 the start of the rains, 0.5 the start of the dry.
static func phase() -> float:
	return fposmod((Game.day - 1 + Game.day_time) / DAYS + shift, 1.0)


## +1 at the height of the rains, -1 at the height of the dry.
static func swing() -> float:
	return sin(TAU * phase())


## How fast grass and leaves grow back, as a share of the usual.
static func rate() -> float:
	return 1.0 + SWING * swing()


static func wet() -> bool:
	return phase() < 0.5


## 0..1: how far into the dry season the grass has browned.
static func dryness() -> float:
	return maxf(0.0, -swing())


static func paint() -> void:
	RenderingServer.global_shader_parameter_set("dry_season", dryness())


## "Wet season, day 3 of 12".
static func text() -> String:
	var half := DAYS * 0.5
	var day := int(fmod(phase() * DAYS, half)) + 1
	return "%s season, day %d of %d" % ["Wet" if wet() else "Dry", day, int(half)]


## The growing clock at park day `d` (game days as `Grounds.now()` counts
## them, day + day_time): days of growth at `rate()`, the integral of it, so
## grass cut at day c is `grown(d) - grown(c)` days long at day d. It runs
## from 1.6 to 0.4 days a day and stays within about 4.6 days of `d`.
static func grown(d: float) -> float:
	return d + SWING * DAYS / TAU * (1.0 - cos(TAU * ((d - 1.0) / DAYS + shift)))


## The Notifications line when a season begins.
static func news() -> String:
	if wet():
		if Game.reserve:
			return "The wet season has begun. Grass and leaves grow back fast and storms come more often."
		return "The wet season has begun. Grass grows fast, so there is more mowing, and storms come more often."
	if Game.reserve:
		return "The dry season has begun. Grass and leaves grow back slowly and the grass turns brown. Storms are rare."
	return "The dry season has begun. Grass grows slowly and turns brown. Storms are rare."


## The clock's tooltip: the season and what it does.
static func summary() -> String:
	var pct := roundi(rate() * 100.0)
	if wet():
		return "%s. Grass grows at %d%% of the usual rate. Storms come more often." % [text(), pct]
	return "%s. Grass grows at %d%% of the usual rate and turns brown. Storms are rare and never severe." % [text(), pct]
