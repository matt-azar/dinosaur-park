class_name Stock
extends Node3D
## One head of livestock: a goat or a pig (`kind`, data in `KINDS`), let out by
## a Livestock Feeder or born in the park. It lives in a herd: grazes with the
## others of its kind, follows the oldest to new ground, keeps its young
## beside it, bolts with the rest when a hunter comes for any of them, breeds
## (see `Livestock`), and once killed lies as a carcass with `meat` kilograms
## on it until that is eaten or it spoils.
##
## A bare node: `Livestock` moves it (`step`) and draws it (one MultiMesh per
## kind), so three hundred of them cost the frame little.

const KINDS := {
	"goat": {
		"name": "Goat", "female": "Nanny", "male": "Billy", "young": "Kid", "plural": "goats",
		"meat": 45.0, "hp": 40.0, "walk": 1.0, "run": 5.0,
		"mature": 3.0,        # days in the park before it can breed (a kid: until grown)
		"breed": 3.0,         # days in a herd between a female's births
		"litter": [1, 2],
		"spread": 9.0,        # metres from the herd's middle it is content to be
		"alarm": 18.0,        # metres at which a hunt sets it running
		"hill": 1.0,          # new ground: goats climb, pigs keep to the hollows
		"graze": "Grazing", "length": 1.15,
	},
	"pig": {
		"name": "Pig", "female": "Sow", "male": "Boar", "young": "Piglet", "plural": "pigs",
		"meat": 90.0, "hp": 70.0, "walk": 0.8, "run": 4.3,
		"mature": 3.0,
		"breed": 3.0,
		"litter": [2, 4],
		"spread": 5.5,
		"alarm": 12.0,
		"hill": -1.0,
		"graze": "Rooting about", "length": 1.35,
	},
}
const SPOIL_DAYS := 0.5       # how long a carcass lies
const YOUNG_SIZE := 0.45      # a newborn's size beside an adult's
const OTHERS := 3             # others of its kind nearby before it breeds
const SENSE := 32.0            # metres within which it knows its own kind
const HERD_SEEN := 16         # others it takes account of at most
const WANDER := 12            # cells the oldest of a herd leads it at a time

var kind := "goat"
var data: Dictionary = KINDS["goat"]
var number := 0
var display_name := "a goat"
var male := false
var born := false             # in the park, not let out by a feeder
var age := 0.0                # days in the park
var growth := 1.0             # 0 newborn .. 1 adult
var feeder: Building          # the feeder that let it out, while that stands
var mother: Stock
var dead := false
var health := 1.0
var meat := 45.0
var cause := ""               # what killed it
var herd := 1                 # itself and its kind nearby
var mates := false            # an adult of the other sex among them
var breed_t := 0.0            # days in a herd since her last young
var state := "graze"          # graze, move, follow, rejoin, flee, rest
var head_down := false
var heading := 0.0
var speed := 0.0
var phase := 0.0
var near_camera := true       # set by Livestock: moved every frame, else in coarse steps

var _goal := Vector3.INF
var _trot := false
var _wait := 1.0
var _anchor := Vector3.INF    # the ground its herd is grazing
var _lead_t := 0.0
var _threat := Vector3.INF
var _centre := Vector3.INF    # the middle of the herd, as it last saw it
var _scare_t := 0.0
var _side := 1.0
var _dead_time := 0.0
var _think := 0.0
var _idle := 0.0              # game-seconds standing, not yet applied


func setup(k: String, c: Vector2i, from: Building, rng: RandomNumberGenerator) -> void:
	kind = k
	data = KINDS[k]
	feeder = from
	male = rng.randf() < 0.5
	position = Game.map.cell_center(c) + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
	position.y = Game.map.road_y(position.x, position.z)
	heading = rng.randf() * TAU
	rotation.y = heading
	_side = 1.0 if rng.randf() < 0.5 else -1.0
	_think = rng.randf() * 0.5
	_wait = rng.randf_range(1.0, 4.0)
	_lead_t = rng.randf_range(30.0, 90.0)
	meat = full_meat()


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func adult() -> bool:
	return growth >= 1.0 and age >= float(data["mature"])


func size() -> float:
	return lerpf(YOUNG_SIZE, 1.0, growth)


## Kilograms a meat-eater gets from it at its present size.
func full_meat() -> float:
	return float(data["meat"]) * lerpf(0.2, 1.0, growth)


func title() -> String:
	if growth < 1.0:
		return String(data["young"])
	return String(data["male"] if male else data["female"])


func state_name() -> String:
	if dead:
		return "Carcass: %d kg of meat left" % roundi(meat)
	match state:
		"flee": return "Running for its life"
		"rest": return "Resting with the herd" if herd > 1 else "Resting"
		"follow": return "Keeping close to its mother"
		"rejoin": return "Looking for others of its kind" if herd <= 1 else "Catching up with the herd"
		"move": return "Moving to new ground with the herd" if herd > 1 else "Wandering"
	return String(data["graze"])


## What stands between her and her next young ("" for a male or the dead).
func breeding_note() -> String:
	if dead or male:
		return ""
	var young: String = String(data["young"]).to_lower() + "s"
	if not adult():
		var left := float(data["mature"]) - age
		return "Too young to breed: about %s more." % _days(maxf(left, (1.0 - growth) * float(data["mature"])))
	if herd - 1 < OTHERS:
		return "Will not breed: she needs at least %d others of her kind nearby (%d now)." % [OTHERS, herd - 1]
	if not mates:
		return "Will not breed: no grown male in her herd."
	return "Will have %s in about %s." % [young, _days(float(data["breed"]) - breed_t)]


static func _days(d: float) -> String:
	if d < 0.75:
		return "half a day"
	var n := maxi(1, roundi(d))
	return "%d day%s" % [n, "" if n == 1 else "s"]


func take_damage(amount: float, attacker: Node) -> void:
	if dead:
		return
	health -= amount / (float(data["hp"]) * lerpf(0.4, 1.0, growth))
	if health <= 0.0:
		dead = true
		health = 0.0
		speed = 0.0
		head_down = false
		meat = full_meat()
		cause = "killed by %s" % attacker.display_name if attacker is Dinosaur else "shot"
		if Game.livestock != null:
			Game.livestock.died(self)


## Something frightening at `from` (a hunt, gunfire): run from it for a while.
func scare(from: Vector3, time := 6.0) -> void:
	_threat = from
	_scare_t = maxf(_scare_t, time)


func remove() -> void:
	if Game.livestock != null:
		Game.livestock.forget(self)
	if Game.selected == self:
		Game.select(null)
	queue_free()


## `dt` game-seconds of its life.
func step(dt: float) -> void:
	if dead:
		_dead_time += dt
		if meat <= 0.05 or _dead_time > Game.DAY_LENGTH * SPOIL_DAYS:
			remove()
		return
	_think -= dt
	if _think <= 0.0:
		_think += 0.5
		_decide(0.5)
	if speed < 0.01 and _goal == Vector3.INF and state != "flee":
		return
	# Far from the camera it moves in a few coarse steps; each must stay
	# within a cell so fences are not jumped.
	var left := dt
	while left > 0.0:
		var h := minf(left, 0.8 / maxf(speed, 1.0))
		left -= h
		_move(h)
	position.y = Game.map.road_y(position.x, position.z)
	rotation.y = heading


func _decide(dt: float) -> void:
	var stock := Game.livestock
	var map := Game.map
	var here := cell()
	if not map.in_bounds(here) or not map.is_walkable(here):
		remove()
		return
	var days := dt / Game.DAY_LENGTH
	age += days
	if growth < 1.0:
		growth = minf(1.0, growth + days / float(data["mature"]))
		meat = full_meat()
	var spread: float = data["spread"]
	var near := stock.near(self, SENSE, HERD_SEEN)
	herd = near.size() + 1
	mates = false
	var centre := position
	var lead: Stock = self
	for o: Stock in near:
		centre += o.position
		if o.adult() and o.male != male:
			mates = true
		if o.age > lead.age or (o.age == lead.age and o.number < lead.number):
			lead = o
	centre /= float(herd)
	_centre = centre
	if not male and adult() and herd - 1 >= OTHERS and mates:
		breed_t += days
		if breed_t >= float(data["breed"]):
			breed_t = 0.0
			stock.birth(self)
	# A hunt close by, or a fright, and the whole herd goes.
	_scare_t -= dt
	var hunter := stock.hunter_near(position, float(data["alarm"]))
	if hunter != Vector3.INF:
		_threat = hunter
		_scare_t = 2.0
	if _scare_t > 0.0:
		state = "flee"
		_goal = Vector3.INF
		head_down = false
		return
	if state == "flee":
		state = "graze"
		_wait = 2.0
	# The herd grazes the ground its oldest member chose.
	if lead != self and lead._anchor != Vector3.INF:
		_anchor = lead._anchor
	elif _anchor == Vector3.INF:
		_anchor = position
	if lead == self:
		_lead_t -= dt
		if _lead_t <= 0.0 and not stock.night():
			_lead_t = stock.rng.randf_range(50.0, 130.0)
			_new_ground()
	var from_herd := Vector2(centre.x - position.x, centre.z - position.z).length()
	var from_anchor := Vector2(_anchor.x - position.x, _anchor.z - position.z).length()
	# The young keep to their mother's side.
	if mother != null and (not is_instance_valid(mother) or mother.dead or growth >= 1.0):
		mother = null
	if mother != null:
		var gap := position.distance_to(mother.position)
		if gap > 2.2:
			state = "follow"
			_head_for(mother.position + Vector3(stock.rng.randf_range(-1.0, 1.0), 0, stock.rng.randf_range(-1.0, 1.0)), gap > 5.0)
			return
	if herd <= 1:
		# Alone: make for the nearest of its kind it can reach.
		var other := stock.nearest_kin(self, 80.0)
		if other != null:
			state = "rejoin"
			_head_for(other.position, true)
			return
	elif from_herd > spread * 1.3:
		state = "rejoin"
		_head_for(centre, from_herd > spread * 2.2)
		return
	if from_anchor > spread * 1.6:
		state = "move"
		if _goal == Vector3.INF or _goal.distance_to(_anchor) > spread:
			_head_for(_anchor + _scatter(spread * 0.7), false)
		return
	if _goal != Vector3.INF:
		return
	if stock.night():
		state = "rest"
		head_down = false
		return
	state = "graze"
	_wait -= dt
	if _wait <= 0.0:
		if head_down and stock.rng.randf() < 0.45:
			# Looks up and about.
			head_down = false
			_wait = stock.rng.randf_range(1.5, 4.0)
		elif stock.rng.randf() < 0.5:
			head_down = true
			_wait = stock.rng.randf_range(4.0, 11.0)
		else:
			head_down = false
			_wait = stock.rng.randf_range(2.0, 5.0)
			_head_for(position + _scatter(3.5), false)


func _scatter(r: float) -> Vector3:
	var rng := Game.livestock.rng
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * r
	return Vector3(sin(a) * d, 0, cos(a) * d)


func _head_for(p: Vector3, trot: bool) -> void:
	_goal = p
	_trot = trot
	head_down = false


## The oldest of a herd picks its next ground: somewhere it can stand in the
## same enclosure (or the same open country), goats uphill, pigs down.
func _new_ground() -> void:
	var map := Game.map
	var rng := Game.livestock.rng
	var here := map.world_to_cell(_anchor)
	var r := map.region_of(cell())
	var best := Vector3.INF
	var best_s := -INF
	for k in 6:
		var c := here + Vector2i(rng.randi_range(-WANDER, WANDER), rng.randi_range(-WANDER, WANDER))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r or map.building_at(c) != null:
			continue
		var p := map.cell_center(c)
		var s := Game.terrain.height_at(p.x, p.z) * float(data["hill"]) * 0.4 + rng.randf() * 2.0
		# Not onto the guests' paths if there is anywhere else.
		if map.path[map.idx_v(c)] != 0 or map.road[map.idx_v(c)] != 0:
			s -= 6.0
		if s > best_s:
			best_s = s
			best = p
	if best != Vector3.INF:
		_anchor = best


func _move(dt: float) -> void:
	var map := Game.map
	var want := 0.0
	var dir := Vector3.ZERO
	if state == "flee":
		var away := Vector3(position.x - _threat.x, 0, position.z - _threat.z)
		if away.length() < 0.1:
			away = Vector3(sin(heading), 0, cos(heading))
		dir = away.normalized()
		# They bolt together: each leans towards the middle of the herd.
		if herd > 1 and _centre != Vector3.INF:
			var to_herd := Vector3(_centre.x - position.x, 0, _centre.z - position.z)
			if to_herd.length() > 2.0 and to_herd.normalized().dot(dir) > -0.5:
				dir = (dir + to_herd.normalized() * 0.7).normalized()
		want = float(data["run"]) * lerpf(0.7, 1.0, growth)
	elif _goal != Vector3.INF:
		var to := Vector3(_goal.x - position.x, 0, _goal.z - position.z)
		if to.length() < 0.5:
			_goal = Vector3.INF
		else:
			dir = to.normalized()
			want = float(data["walk"]) * (2.6 if _trot else 1.0)
	speed = move_toward(speed, want, 8.0 * dt)
	if speed <= 0.01 or dir == Vector3.ZERO:
		return
	var here := cell()
	var moved := false
	# Blocked by a fence, water or a building: turn along it.
	for turn: float in [0.0, 1.0, -1.0, 2.1, -2.1]:
		var d := dir.rotated(Vector3.UP, turn * _side)
		var np := position + d * speed * dt
		var c1 := map.world_to_cell(np)
		if c1 == here or (map.can_step(here, c1) and map.region_of(c1) == map.region_of(here)):
			position = np
			var diff := wrapf(atan2(d.x, d.z) - heading, -PI, PI)
			heading += clampf(diff, -9.0 * dt, 9.0 * dt)
			moved = true
			break
	if not moved:
		speed = 0.0
		_goal = Vector3.INF
		_side = -_side
	else:
		phase += speed * dt / (0.9 if speed > 2.0 else 0.55) / size()


func to_row() -> Array:
	return [kind, snappedf(position.x, 0.01), snappedf(position.z, 0.01), snappedf(heading, 0.01), int(male), int(born),
		snappedf(age, 0.001), snappedf(growth, 0.001), snappedf(health, 0.001), snappedf(breed_t, 0.001), number,
		snappedf(_anchor.x, 0.1) if _anchor != Vector3.INF else -1.0, snappedf(_anchor.z, 0.1) if _anchor != Vector3.INF else -1.0]


func from_row(row: Array) -> void:
	kind = String(row[0])
	data = KINDS[kind]
	position = Vector3(float(row[1]), 0, float(row[2]))
	position.y = Game.map.road_y(position.x, position.z)
	heading = float(row[3])
	rotation.y = heading
	male = int(row[4]) == 1
	born = int(row[5]) == 1
	age = float(row[6])
	growth = float(row[7])
	health = float(row[8])
	breed_t = float(row[9])
	number = int(row[10])
	if float(row[11]) >= 0.0:
		_anchor = Vector3(float(row[11]), 0, float(row[12]))
	meat = full_meat()
	display_name = "%s %d" % [data["name"], number]
