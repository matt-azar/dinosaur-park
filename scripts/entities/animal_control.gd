class_name AnimalControl
extends RefCounted
## One mission animal. The player owns the controls, the herd owns the animal.
## The camera reads the drawn place. Only tick code steers the row.

var body: Node3D
var prey: Node3D   # optional mission target, e.g. the owner
var _last := Vector3.ZERO
var _height := 0.7
var _length := 1.35


## Give the usual spawn path a Dinosaur with player decisions. All the
## surrounding tick (needs, sleep, wounds, movement and death) is inherited.
class PlayedDinosaur extends Dinosaur:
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
		var facing := -Vector3(sin(pl.rig.yaw), 0, cos(pl.rig.yaw))
		if is_carnivore() and Keys.held("bite") and not pl.rig.cursor_free():
			_target = pl.animal.quarry(self, facing)
			if _target != null:
				state = State.HUNT
				_menace_t = 0.0
				_hunt_t = 0.0
				super(dt)   # the same bite, retaliation and kill as a hunt
				return
		var dir := pl.move_direction(pl.move_keys())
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
	var reach := 3.4 * d.size() + 1.2
	if target is Dinosaur:
		reach += (target as Dinosaur).bulk() * 1.5
	return toward.length() < reach and toward.dot(facing) >= toward.length() * 0.5 and d.clear_ground_to(target.position)


func prompt() -> String:
	if not alive():
		return "You died"
	var text := "%s to %s" % [Keys.short("run"), "walk" if Game.player.run_on else "run"]
	if body is Dinosaur and (body as Dinosaur).is_carnivore():
		text += "    Hold %s to bite" % Keys.short("bite")
	return text + "    %s to change view" % Keys.short("view")


func shown_at() -> Vector3:
	if alive():
		_last = body.position
		if body is Stock:
			var a := body as Stock
			var k := Animals.K
			var prev := Vector3(k.sget(a.row, Animals.S_PX), k.sget(a.row, Animals.S_PY), k.sget(a.row, Animals.S_PZ))
			_last = prev.lerp(_last, Sim.alpha)
	return _last


## Livestock never has an AI goal while controlled. Write its step before
## stock_move publishes the rows to nodes, then restore its stride speed.
func steer_stock(a: Stock, dt: float) -> float:
	var pl := Game.player
	var dir := pl.move_direction(pl.move_keys())
	var pace := float(a.data["run" if pl.run_on else "walk"])
	if a.in_water():
		pace = minf(pace, Player.SWIM_FAST)
	var step := dir * pace * dt
	var p := pl.slide_step(a.position, step)
	var dist := p.distance_to(a.position)
	a.speed = 0.0
	a.state = "move" if dist > 0.0 else "watch"
	if dist > 0.0:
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
