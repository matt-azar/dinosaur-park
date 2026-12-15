class_name AnimalControl
extends RefCounted
## One mission animal. The player owns the controls, the herd owns the animal.
## The camera reads the drawn place. Only tick code steers the row.

var body: Node3D
var prey: Node3D   # optional mission target, e.g. the owner
var _last := Vector3.ZERO
var _height := 0.7
var _length := 1.35


# Only input writes requests. A tick spends at most one and resolves the
# strike against what is in reach then, even if the button is already up.
var attack_requested := false
var drink_requested := false
var meal_requested := false
var _attack_s := -1.0
var _can_attack := false
var _period := 0.8
var _drink_s := 0.0
var _eat_s := 0.0
var _meat: Node3D
var _message := ""
var _message_s := 0.0
const IMPACT := 0.34   # PoseKernel closes the jaw at this share of the bite.
const DRINK_S := 1.2
const MOUTHFUL_S := 2.0


## Use the hunting pose even for a miss. The ordinary model picks its
## stage from AI pursuit, which the player never enters on a missed click.
class PlayedModel extends DinoModel:
	func _hunt_stage(d: Dinosaur, swimming: bool) -> Hunt:
		if Game.player.animal != null and Game.player.animal._attack_s >= 0.0:
			return Hunt.BITE
		return super(d, swimming)


func _say(line: String) -> void:
	_message = line
	_message_s = 1.6


## True only on the tick that crosses contact. A miss still takes a full cycle.
func _step_action(dt: float, moving: bool) -> bool:
	var started := attack_requested and _can_attack
	var drink := drink_requested
	var eat := meal_requested
	if not moving and _eat_s <= 0.0 and _drink_s <= 0.0 and _message_s <= 0.0 and Keys.held("eat"):
		eat = not Game.player.keys_taken() and not Game.player.rig.cursor_free()
	attack_requested = false
	drink_requested = false
	meal_requested = false
	_message_s -= dt
	if _attack_s >= 0.0:
		var before := _attack_s
		_attack_s += dt
		if _attack_s >= _period:
			_attack_s = -1.0
		else:
			return before < IMPACT * _period and _attack_s >= IMPACT * _period
	if moving or started:
		_eat_s = 0.0
		_drink_s = 0.0
	if started:
		_attack_s = 0.0
		_message_s = 0.0
	elif drink or eat:
		if moving:
			_say("Stand still to eat or drink")
		elif drink:
			_start_drink()
		elif _eat_s <= 0.0:
			_start_meal()
	if _drink_s > 0.0:
		_drink_s -= dt
		if _drink_s <= 0.0 and Survival.water_near(body.position) == 1:
			Survival.drink(body)
	elif _eat_s > 0.0:
		_eat_s -= dt
	return false


func _start_drink() -> void:
	var water := Survival.water_cell(body.position)
	if water == ParkMap.NO_CELL:
		_say("Move closer to fresh water")
		return
	if Game.map.is_sea(water):
		_say("Seawater. Find a lake or pond.")
		return
	_drink_s = DRINK_S
	_eat_s = 0.0
	_message_s = 0.0
	var shore := Game.map.cell_center(water)
	if body is Dinosaur:
		body._face(shore)
	elif body.cell() != water:
		body.heading = atan2(shore.x - body.position.x, shore.z - body.position.z)


## Pick once per mouthful. A carcass can be exhausted by another animal
## or disappear during the motion, so check again before taking each bite.
func _start_meal() -> void:
	if body.hunger < 0.001:
		_say("Full")
		return
	if body is Stock and body.in_water():
		_say("Go ashore to eat")
		return
	_drink_s = 0.0
	_eat_s = MOUTHFUL_S
	_message_s = 0.0
	_meat = null
	var region := Game.map.region_of(body.cell())
	var kinds := Carcass.STOCK | Carcass.DINOS | Carcass.EDGE
	if body is Dinosaur:
		if body.is_carnivore():
			_meat = Carcass.nearest(body.position, region, Survival.REACH + body.girth(), kinds)
		if _meat == null or not body.clear_ground_to(_meat.position):
			_say("Move closer to a carcass" if body.is_carnivore() else "Only carnivores eat meat")
			_eat_s = 0.0
		return
	var a := body as Stock
	a.state = "graze"
	if a.kind != "pig":
		return
	var tree := Survival.forage_tree(Game.player)
	if tree != ParkMap.NO_CELL:
		Survival.forage(a, tree)
		a.state = "forage"
		return
	_meat = Carcass.nearest(a.position, region, 2.0, kinds | Carcass.NO_PIGS, Stock.CARRION_CLEAR)
	if _meat != null and a._clear(a.position, _meat.position):
		a.state = "scavenge"


func _has_meat() -> bool:
	return is_instance_valid(_meat) and not _meat.is_queued_for_deletion() and Carcass.meat_on(_meat) > Carcass.GONE


func _root(a: Stock, dt: float) -> void:
	if a.state == "scavenge":
		if _has_meat():
			a.scavenge(_meat, dt / Game.DAY_LENGTH)
		else:
			_eat_s = 0.0
	elif a.state == "graze" and a._k.stock_eat(a.row, dt / Game.DAY_LENGTH) >= 2.0:
		_eat_s = 0.0
		_say("Bare ground. Find fresh grass.")


func _gore(a: Stock, facing: Vector3) -> void:
	var best: Dinosaur
	var gap := INF
	for row in Animals.K.dinos_near(a.position.x, a.position.z, 8.0, 0, Animals.E_DEAD | Animals.E_CARRIED):
		var foe := Animals.dino_of(row)
		if foe == null or not a.can_gore(foe):
			continue
		var to := foe.position - a.position
		to.y = 0.0
		if to.length() < gap and to.dot(facing) >= to.length() * 0.5 and foe.clear_ground_to(a.position, true):
			best = foe
			gap = to.length()
	if best != null:
		a.gore(best, _period)
		Game.player.rifle._mark(best.dead)


## Give the usual spawn path a Dinosaur with player decisions. All the
## surrounding tick (needs, sleep, wounds, movement and death) is inherited.
class PlayedDinosaur extends Dinosaur:
	func _make_model() -> DinoModel:
		return PlayedModel.new()

	func _decide() -> void:
		pass

	func _act(dt: float) -> void:
		var pl := Game.player
		_route.clear()
		_target = null
		stalking = false
		state = State.IDLE
		_look = Vector3.INF
		if pl.keys_taken():
			return
		var control := pl.animal
		var facing := pl.move_direction(Vector2.DOWN)
		var dir := pl.move_direction(pl.move_keys())
		var impact := control._step_action(dt, dir != Vector3.ZERO)
		if control._attack_s >= 0.0:
			turn_toward(position + facing, dt)
			if impact:
				_target = control.quarry(self, facing)
				if _target != null:
					var victim := _target as Node3D
					bite(control._period * 0.6)
					pl.rifle._mark(victim.dead)
					return
		elif control._drink_s > 0.0:
			state = State.DRINK
			return
		elif control._eat_s > 0.0:
			if not control._has_meat():
				control._eat_s = 0.0
				return
			_target = control._meat
			_food_kind = "carcass" if _target is Dinosaur else "goat"
			_face(_target.position)
			state = State.EAT
			_eat_meat(dt)
			if hunger <= 0.0 or Carcass.meat_on(_target) <= Carcass.GONE:
				control._eat_s = 0.0
			return
		if dir != Vector3.ZERO:
			state = State.WANDER
			_route_version = Game.map.graph_version
			_route.append(position + dir * 5.0)

	func _move(dt: float) -> void:
		if _route.is_empty() or not Game.player.run_on:
			super(dt)
			return
		# Run to the single steering point without declaring a hunt or a flight.
		_w0 = _route[0]
		_k.dino_go(row, 1, _w0.x, _w0.z, _w0.x, _w0.z, Animals.GO_RUN)


static func start(kind: String, cell: Vector2i, third := true) -> AnimalControl:
	var pl := Game.player
	if pl.animal != null or not Game.map.is_walkable(cell):
		return null
	var control := AnimalControl.new()
	var facing := pl.rig.yaw + PI
	if Game.SPECIES.has(kind):
		var d := BuildTool.spawn_dino(kind, cell, 1.0, 1.0, -1, PlayedDinosaur.new())
		d._heading = facing
		control.body = d
		if d.is_carnivore():
			var style: Vector4 = DinoModel.HUNT_STYLE[d.data["model"]]
			control._period = style.x
			control._can_attack = true
		d._k.dput(d.row, Animals.D_DFLAGS, Animals.DF_CONTROLLED, 1)
		control._height = d.eye_point().y - d.position.y
		control._length = (float(DinoModel.BODY[d.data["model"]][3]) + float(DinoModel.BODY[d.data["model"]][5])) * d.size()
	elif Stock.KINDS.has(kind):
		var a := Game.livestock.release_grown(kind, cell)
		if a == null:
			return null
		a.heading = facing
		a._k.sput(a.row, Animals.SF_CONTROLLED, 1)
		control.body = a
		control._can_attack = a.data.get("tusks", false)
		control._length = float(a.data["length"])
	else:
		return null
	control._last = control.body.position
	pl.animal = control
	pl.busy = "animal"
	pl.visible = false
	pl.rig.follow = null
	pl.rig._set_mode("third" if third else "first")
	return control


func alive() -> bool:
	return is_instance_valid(body) and not body.is_queued_for_deletion() and not body.dead


func quarry(d: Dinosaur, facing: Vector3) -> Node3D:
	if is_instance_valid(prey) and _within_reach(d, prey, facing):
		return prey
	var a := Game.livestock.nearest(d.position, d.exhibit_region())
	if _within_reach(d, a, facing):
		return a
	var best: Dinosaur
	var gap := INF
	for row in Animals.K.dinos_near(d.position.x, d.position.z, d.rush_reach(), 0, Animals.E_DEAD | Animals.E_CARRIED):
		var other := Animals.dino_of(row)
		if other != d and _within_reach(d, other, facing):
			var dist := d._flat_dist(other.position)
			if dist < gap:
				best = other
				gap = dist
	return best


func _within_reach(d: Dinosaur, target: Node3D, facing: Vector3) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion() or not d._valid_prey(target):
		return false
	var toward := target.position - d.position
	toward.y = 0.0
	return toward.dot(facing) >= toward.length() * 0.5 and d.can_bite(target)


func prompt() -> String:
	if not alive():
		return "You died"
	if _message_s > 0.0:
		return _message
	if _drink_s > 0.0:
		return "Drinking"
	if _eat_s > 0.0:
		return "Rooting" if body is Stock and body.state == "graze" else "Eating"
	var text := ""
	if _can_attack:
		text = "Left click to gore" if body is Stock else "Left click to bite"
	return text + "    %s to eat    %s to drink    %s to %s    %s for view" % [
			Keys.short("eat"), Keys.short("use"), Keys.short("run"), "walk" if Game.player.run_on else "run", Keys.short("view")]


func shown_at() -> Vector3:
	if alive():
		_last = body.position
		if body is Stock:
			var a := body as Stock
			var k := Animals.K
			var prev := Vector3(k.sget(a.row, Animals.S_PX), k.sget(a.row, Animals.S_PY), k.sget(a.row, Animals.S_PZ))
			_last = prev.lerp(_last, Sim.alpha)
		if Game.player.rig.mode == "first":
			var offset := Vector3.ZERO
			if _attack_s >= 0.0:
				var t := (_attack_s + Sim.alpha * Sim.TICK) / _period
				var thrust := smoothstep(0.08, IMPACT, t) * (1.0 - smoothstep(IMPACT, 0.8, t))
				offset = Game.player.move_direction(Vector2.DOWN) * thrust * _height * 0.18
				offset.y = -_height * 0.14 * thrust if body is Dinosaur else -0.15 * body.head
			elif _eat_s > 0.0 or _drink_s > 0.0:
				var t := _eat_s / MOUTHFUL_S if _eat_s > 0.0 else _drink_s / DRINK_S
				offset.y = -_height * 0.22 * sin(PI * t)
			return _last + offset
	return _last


## Livestock never has an AI goal while controlled. Write its step before
## stock_move publishes the rows to nodes, then restore its stride speed.
func steer_stock(a: Stock, dt: float) -> float:
	var pl := Game.player
	var dir := pl.move_direction(pl.move_keys())
	var impact := _step_action(dt, dir != Vector3.ZERO)
	var facing := pl.move_direction(Vector2.DOWN)
	if _attack_s >= 0.0:
		var t := _attack_s / _period
		a.head = 0.78 * smoothstep(0.0, 0.22, t) - 1.36 * smoothstep(0.22, 0.44, t) + 0.58 * smoothstep(0.48, 0.92, t)
		a._k.sset(a.row, Animals.S_HEADING, atan2(facing.x, facing.z))
		if impact:
			_gore(a, facing)
	elif _drink_s > 0.0:
		a.state = "drink"
		a.head = move_toward(a.head, 0.88 + 0.05 * sin(_drink_s * 14.0), dt * 3.0)
	elif _eat_s > 0.0:
		_root(a, dt)
		a.head = move_toward(a.head, 0.82 + 0.13 * sin(_eat_s * 11.0), dt * 3.0)
	else:
		a.head = move_toward(a.head, 0.0, dt * 3.0)
	var pace := float(a.data["run" if pl.run_on else "walk"])
	if a.in_water():
		pace = minf(pace, Player.SWIM_FAST)
	var step := dir * pace * dt
	var p := pl.slide_step(a.position, step)
	var dist := p.distance_to(a.position)
	a.speed = 0.0
	if _eat_s <= 0.0 and _drink_s <= 0.0:
		a.state = "move" if dist > 0.0 else "watch"
	if dist > 0.0:
		if _attack_s < 0.0:
			a._k.sset(a.row, Animals.S_HEADING, atan2(dir.x, dir.z))
		a.phase += dist / (0.9 if pace > 2.0 else 0.55)
	var c := Game.map.world_to_cell(p)
	p.y = Game.map.road_y(p.x, p.z)
	if Game.map.is_water(c) and not Game.map.is_bridge(c):
		p.y = maxf(Game.terrain.height_at(p.x, p.z), Game.WATER_LEVEL - 0.4)
	a._k.sset(a.row, Animals.S_X, p.x)
	a._k.sset(a.row, Animals.S_Y, p.y)
	a._k.sset(a.row, Animals.S_Z, p.z)
	return dist / dt
