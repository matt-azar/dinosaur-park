class_name Runs
## The end of a run and the player's own records, for every mode (shared
## mechanics item 13, 2026-12-13). A run is a mission (`Missions`), an
## exercise (`Exercises`) or a life on foot in a reserve (`Survival.die`,
## `Outpost.rescue`, which share `Survival.end_life` / `new_life`).
##
## Records are of two kinds. A park's or a reserve's (his longest life on
## foot, his fastest rescue) are saved with it. The player's own (a mission's
## best time, the achievements) are kept whatever park is played, one
## ConfigFile each in user:// (`Missions.PATH`, `Achievements.PATH`), read
## with `read` and written with `write`, only in a run that keeps them
## (`keeps`). A test keeps its own file (the owner's `TEST_PATH`).


## A run's end on screen: the message, good or an alert, and the objective
## sound for a win (a mission's or an exercise's).
static func announce(won: bool, text: String) -> void:
	if won:
		Audio.ui("msg_objective")
	Game.post(text, "good" if won else "alert")


## Whether `value` sets a record against `best` (0 or less: none yet, so any
## value is the first where fewer is better). `fewer`: a time to beat (a
## mission, a rescue); otherwise a figure to pass (the longest life).
static func beats(value: float, best: float, fewer: bool) -> bool:
	if fewer:
		return best <= 0.0 or value < best
	return value > best


# --- The player's own records ------------------------------------------------

## Whether this run keeps the player's records: not headless, nor a test
## (`--...test`), the showcase (`--demo`), a picture (`--screenshot`,
## `--frames`), a measurement (`--bench`, `--benchmark`, `--loadtime`) or a
## bot playing (`--missionbot`, `--inputbot`: its times are not the player's). A
## test that checks the records keeps them in its own file and says so itself.
static func keeps() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	for arg in OS.get_cmdline_user_args():
		var flag := arg.split("=")[0]
		if flag.ends_with("test") or flag in ["--demo", "--screenshot", "--frames", "--bench", "--benchmark", "--loadtime", "--missionbot", "--inputbot"]:
			return false
	return true


## One section of a record file: key -> value, empty if there is none.
static func read(path: String, section: String) -> Dictionary:
	var out := {}
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK or not cfg.has_section(section):
		return out
	for key: String in cfg.get_section_keys(section):
		out[key] = cfg.get_value(section, key)
	return out


## Writes `values` into a section of a record file, keeping the file's other
## sections. `whole`: the section becomes exactly `values` (keys not in it go).
static func write(path: String, section: String, values: Dictionary, whole := false) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	if whole and cfg.has_section(section):
		cfg.erase_section(section)
	for key: String in values:
		cfg.set_value(section, key, values[key])
	cfg.save(path)
