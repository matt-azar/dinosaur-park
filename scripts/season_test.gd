extends RefCounted
## The wet and dry seasons (`Season`, scripts/season.gd), checked at the start
## of `--grasstest` (or alone with `--demo --seasontest`): the growing rate over
## the year, the growing clock as its integral, mowing length in each season,
## grass from a save made before the seasons loading as long as it was, the
## dry season's color, severe storms only in the wet and the notice at the
## turn of a season.
## Prints SEASONTEST PASS or FAIL. Leaves the park's day, season and notices
## as it found them.

static var _fails: Array[String] = []


static func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


## Puts the park at `phase` (0..1) of the year by the season's shift alone.
static func _at(phase: float) -> void:
	Season.shift = 0.0
	Season.shift = fposmod(phase - Season.phase(), 1.0)


static func run() -> bool:
	_fails.clear()
	var shift := Season.shift
	var notices := Game.notices.duplicate()

	# The rate over the year: rains first, 1.6 at their height, 0.4 at the dry's, a mean of 1.
	_at(0.25)
	var wet_top := Season.rate()
	_check(Season.wet() and Season.text().begins_with("Wet season, day 7 of 12"), "wet at a quarter of the year (%s)" % Season.text())
	_at(0.75)
	var dry_top := Season.rate()
	_check(not Season.wet() and Season.text().begins_with("Dry season, day 7 of 12"), "dry at three quarters (%s)" % Season.text())
	_check(absf(wet_top - 1.6) < 0.01 and absf(dry_top - 0.4) < 0.01, "rate %.2f in the rains, %.2f in the dry" % [wet_top, dry_top])
	var sum := 0.0
	for i in 96:
		_at(i / 96.0)
		sum += Season.rate()
	_check(absf(sum / 96.0 - 1.0) < 0.01, "mean rate over the year %.3f" % (sum / 96.0))

	# The growing clock is the rate's integral, and never runs backward.
	Season.shift = 0.0
	var worst := 0.0
	var d := 1.0
	while d < 60.0:
		var h := 0.01
		var slope := (Season.grown(d + h) - Season.grown(d)) / h
		var day := Game.day
		var t := Game.day_time
		Game.day = int(d)
		Game.day_time = d - floorf(d)
		worst = maxf(worst, absf(slope - Season.rate()))
		Game.day = day
		Game.day_time = t
		_check(slope > 0.3, "growing clock runs forward at day %.1f (%.2f)" % [d, slope])
		d += 0.37
	_check(worst < 0.01, "growing clock = integral of the rate (worst %.4f)" % worst)
	_check(absf(Season.grown(1.0 + Season.DAYS) - Season.grown(1.0) - Season.DAYS) < 0.001, "a whole year grows a year's grass")

	# Mowing length: grass cut at the start of a half day grows about 1.6 x the usual in the rains, 0.4 x in the dry.
	var gr := Grounds.new()
	gr.setup(16)
	var day0 := Game.day
	var time0 := Game.day_time
	var grew := {}
	for phase: float in [0.25, 0.75]:
		Game.day_time = 0.0
		_at(phase - 0.25 / Season.DAYS)
		gr.cut(0)
		Game.day_time = 0.5
		grew[phase] = gr.length(0) * Grounds.GROW_DAYS
	Game.day = day0
	Game.day_time = time0
	_check(absf(float(grew[0.25]) - 0.8) < 0.02 and absf(float(grew[0.75]) - 0.2) < 0.02, "half a day's growth %.2f days in the rains, %.2f in the dry" % [float(grew[0.25]), float(grew[0.75])])

	# A save from before the seasons: cut at day c (plain days), as long as it was when saved.
	Season.shift = 0.0
	var cut := Game.day + Game.day_time - 1.3
	var plain := PackedFloat32Array()
	plain.resize(gr.n * gr.n)
	plain.fill(cut)
	gr.from_dict({"n": gr.n, "cut": Marshalls.raw_to_base64(plain.to_byte_array()), "gardens": []})
	var want := clampf((Grounds.now() - cut) / Grounds.GROW_DAYS, 0.0, 1.0)
	_check(absf(gr.length(0) - want) < 0.01, "old save's grass %.3f long, %.3f when saved" % [gr.length(0), want])
	var again := Grounds.new()
	again.setup(16)
	again.from_dict(gr.to_dict())
	_check(absf(again.length(0) - gr.length(0)) < 0.001, "new save's grass loads as it was (%.3f, %.3f)" % [again.length(0), gr.length(0)])

	# The dry season browns the grass, the rains do not.
	_at(0.75)
	Season.paint()
	var brown: Variant = RenderingServer.global_shader_parameter_get("dry_season")
	_at(0.25)
	Season.paint()
	var green: Variant = RenderingServer.global_shader_parameter_get("dry_season")
	if brown != null and green != null:   # the headless renderer keeps no globals
		_check(absf(float(brown) - 1.0) < 0.01 and float(green) == 0.0, "dry_season %.2f at the dry's height, %.2f in the rains" % [float(brown), float(green)])
	_check(absf(Season.dryness() - 0.0) < 0.001, "no browning in the rains (%.2f)" % Season.dryness())
	_at(0.75)
	_check(absf(Season.dryness() - 1.0) < 0.001, "full browning at the dry's height (%.2f)" % Season.dryness())

	# Severe storms only in the wet season.
	var ev := Events.new()
	ev.rng.seed = 7
	var severe := {0.25: 0, 0.75: 0}
	for phase: float in [0.25, 0.75]:
		_at(phase)
		for i in 400:
			if ev._roll_severity() >= Events.SEVERE_MIN:
				severe[phase] = int(severe[phase]) + 1
	ev.free()
	_check(int(severe[0.25]) > 20 and int(severe[0.75]) == 0, "severe storms in 400: %d in the rains, %d in the dry" % [int(severe[0.25]), int(severe[0.75])])

	# A notice when the dry season begins, none on the first look (a load).
	var e := Game.events
	var was := e._wet
	_at(0.75)
	e._wet = -1
	var before := Game.notices.size()
	e._season()
	var quiet := Game.notices.size() == before
	e._wet = 1
	e._season()
	var told := Game.notices.size() > 0 and String(Game.notices[-1]["text"]).begins_with("The dry season has begun")
	_check(quiet and told, "notice at the turn (none on a load %s, posted %s)" % [quiet, told])
	e._wet = was

	Season.shift = shift
	Season.paint()
	Game.notices = notices
	var ok := _fails.is_empty()
	print("SEASONTEST %s (rate %.2f in the rains, %.2f in the dry; half a day's mowing growth %.2f / %.2f days; severe storms %d / %d of 400)%s" % [
		"PASS" if ok else "FAIL", wet_top, dry_top, float(grew[0.25]), float(grew[0.75]), int(severe[0.25]), int(severe[0.75]),
		"" if ok else ": " + "; ".join(_fails)])
	return ok
