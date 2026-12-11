class_name SurvivalProbe
extends Node
## --reserve --stock --speed=8 --survivalprobe=TRIALS[,STANCE]: how dangerous
## the island is to the owner on foot (2026-12-11, for tuning). After a day for
## the herds and packs to settle, he is set down on a random spot of open land
## TRIALS times and stays there, never shooting, for up to a game-day each,
## fed and watered (so only the hunters can end it). Each trial prints a
## SURVPROBE line: when a hunter first came for him, when he died and to whom,
## and whether it was night. STANCE: stand (default), crouch or prone.
## Then SURVPROBE summary: deaths, the median time to the first hunter.

var trials := 10
var stance := Player.Stance.STAND
var _n := 0
var _t := 0.0
var _hunted := -1.0
var _by := ""
var _deaths := 0
var _night := false
var _times: Array[float] = []
var _hunt_times: Array[float] = []
var _waiting := true
var rng := RandomNumberGenerator.new()
var main: Node


func _init(m: Node, arg: String) -> void:
	main = m
	var parts := arg.split(",")
	trials = maxi(1, int(parts[0])) if parts[0] != "" else 10
	if parts.size() > 1:
		stance = {"stand": Player.Stance.STAND, "crouch": Player.Stance.CROUCH, "prone": Player.Stance.PRONE}.get(parts[1], Player.Stance.STAND)
	rng.seed = 4242


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	var pl := Game.player
	if _waiting:
		if Game.day < 2:
			return
		_waiting = false
		_start(pl)
		return
	_t += dt
	pl.hunger = 0.1
	pl.thirst = 0.1
	pl.energy = 1.0
	pl.stance = stance
	if _hunted < 0.0:
		for d in Game.dinosaurs:
			if not d.dead and d.state == Dinosaur.State.HUNT and d._target == pl:
				_hunted = _t
				_by = d.species
				break
	if pl.deaths > _deaths or _t > Game.DAY_LENGTH:
		var died := pl.deaths > _deaths
		_deaths = pl.deaths
		print("SURVPROBE trial=%d hunted_at=%.0f died=%s at=%.0f by=%s night=%s" % [_n, _hunted, died, _t, _by, _night])
		if died:
			_times.append(_t)
		if _hunted >= 0.0:
			_hunt_times.append(_hunted)
		_n += 1
		if _n >= trials:
			_hunt_times.sort()
			print("SURVPROBE summary trials=%d deaths=%d hunted=%d median_first_hunter=%.0f s" % [trials, _times.size(), _hunt_times.size(),
				_hunt_times[_hunt_times.size() / 2] if not _hunt_times.is_empty() else -1.0])
			get_tree().quit()
			return
		_start(pl)


func _start(pl: Player) -> void:
	var map := Game.map
	var rig: CameraRig = main.rig
	var c := ParkMap.NO_CELL
	for k in 400:
		var o := Vector2i(rng.randi_range(10, map.n - 11), rng.randi_range(10, map.n - 11))
		if map.is_walkable(o) and not map.is_water(o) and map.region_of(o) == map.region_largest:
			c = o
			break
	if not rig.walking():
		rig.focus(map.cell_center(c))
		rig.toggle_walk()
	pl.position = map.cell_center(c)
	pl.revive()
	pl.stance = stance
	_t = 0.0
	_hunted = -1.0
	_by = ""
	_night = Game.dark()
