class_name ParkSim
extends Node
## Brings visitors in through the entrance. How many come depends on the
## dinosaurs on show (and their variety), the park rating and the ticket price.
## `report()` explains the numbers for the Guests tooltip.

## Per open entrance: each gate brings its own stream of guests, so a park
## with a second entrance draws twice as many (cap and rate both). Guest
## numbers were cut to 0.45 of the first values (15, 14, 0.04, 0.05) when a
## guest's worth doubled (ticket, prices and spending money), then to 0.3 of
## them per entrance (two entrances: 0.6) when parks could have two, and
## halved again (0.15) when the fair ticket went from $200 to $300 (Matt,
## 2026-12-09; no other price changed).
# Matt, 2026-12-11: two thirds of what they were, so a well-run launch
# (Marketing.LAUNCH_DRAW, 1.5) brings in what an ordinary day used to.
const BASE_CAP := 1.5
const CAP_PER_WOW := 1.4
const BASE_RATE := 0.004
const RATE_PER_WOW := 0.005
const VARIETY_BONUS := 0.15
## A soft top end (Matt, 2026-12-10: about 600 day guests per entrance, "not a
## hard cap, just downward pressure", the bend starting at 200 "to make it
## smoother"). Up to EASE_FROM guests an entrance the draw is the plain sum, so
## small parks are as tuned. Past it each further point of attraction adds
## less (`eased`): a plain draw of 300 an entrance comes to 284, 400 to 347,
## 600 to 439, 1,200 to 602 and 2,400 to 770. The arrival rate is eased by the
## same share, so the pressure is real and not only a lid on a queue at the
## gate. EASE_SPAN is ours, chosen so twice the old 600 gives 600.
const EASE_FROM := 200.0
const EASE_SPAN := 250.0
## Guests are counted in square blocks of this many cells (32 m), so a guest
## choosing where to go next can steer clear of the busiest parts of the park.
const CROWD_BLOCK := 16
## Guests in a block before it starts to put others off, and how much each
## further guest counts against going there (in the units of Visitor scores).
const CROWD_FREE := 8
const CROWD_COST := 0.03
const CROWD_COST_MAX := 1.2

## Guests (in the open, not on buses or tours) per CROWD_BLOCK block.
static var crowd := PackedInt32Array()
static var crowd_side := 0

## Guests on foot by map cell (cell index -> Array of Visitor), rebuilt every
## few frames: vehicles look here for people in their way, and guests who
## stand or walk on top of each other are nudged apart (`_separate`).
static var people := {}
const _NOBODY: Array = []
## Guests closer than this (meters) are eased apart, in the drawing only.
const PERSONAL_SPACE := 0.6
const PUSH_MAX := 0.36
static var _cells: Array = []
static var _frame := 0

## Animals putting on a show right now (`Dinosaur.spectacle`), in an exhibit
## and not loose: listed once a game-second so guests nearby can walk over to
## watch (`Visitor._go_to_show`) without each of them going through every animal.
static var shows: Array[Dinosaur] = []
var _shows_t := 0.0

var _spawn_acc := 0.0
## What the dinosaurs draw, worked out once a game-second: it changes only
## when an animal, an exhibit's mark, the rating, the ticket or the weather does.
var _drawn := {}
var _drawn_t := 0.0
var _next_party := {}   # the party waiting to come in (Party.roll())
var _crowd_t := 0.0


func _ready() -> void:
	# The cells are static: drop what a park before this one left in them.
	people.clear()
	_cells.clear()
	shows.clear()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	var map := Game.map
	# Guests far from the camera are stepped less often (Visitor._process).
	var cam := get_viewport().get_camera_3d()
	Visitor.eye = cam.global_position if cam != null else Vector3.INF
	_separate()
	Crowd.tick(dt)
	_shows_t -= dt
	if _shows_t <= 0.0:
		_shows_t = 1.0
		list_shows()
	_crowd_t -= dt
	if _crowd_t <= 0.0:
		_crowd_t = 2.0
		Game.crowding = float(Game.visitors.size()) / maxf(8.0, map.visitor_graph.get_point_count())
		count_crowds()
	if not entrance_open() or Game.closed:
		return
	_drawn_t -= dt
	if _drawn_t <= 0.0 or _drawn.is_empty():
		_drawn_t = 1.0
		_drawn = report()
	var r := _drawn
	# The rate is in guests per second; a party comes in once it has built up
	# enough for all of them, so guest numbers stay as tuned.
	_spawn_acc += float(r["rate"]) * dt
	if _next_party.is_empty():
		_next_party = Party.roll()
	var rerolls := 0
	while _spawn_acc >= (_next_party["ages"] as Array).size():
		var n := (_next_party["ages"] as Array).size()
		# Let the next group wait together. Rerolling at a nearly full gate
		# preferentially admits lone adults and turns families away.
		if n > int(r["cap"]):
			# A party larger than the whole draw would wait for ever and keep
			# everyone else out: it does not come today.
			_next_party = Party.roll()
			rerolls += 1
			if rerolls > 4:
				break
			continue
		if Game.day_visitors() + n > int(r["cap"]):
			_spawn_acc = n
			break
		_spawn_acc -= n
		spawn_party(_next_party)
		_next_party = Party.roll()


static func list_shows() -> void:
	shows.clear()
	for d in Game.dinosaurs:
		if not d.loose and d.spectacle() != "":
			shows.append(d)


## The guests standing in cell `i` (map.idx_v), as last counted.
static func people_at(i: int) -> Array:
	return people.get(i, _NOBODY)


## Spread over six frames: one sorts the guests into cells, the next five each
## take a fifth of the cells and push apart those who overlap. The push is a
## target (`Visitor.push_to`) that the guest's drawn position eases toward;
## where they are for the simulation does not change.
static func _separate() -> void:
	_frame += 1
	var turn := _frame % 6
	if turn == 0:
		people.clear()
		var n := Game.map.n
		var inv := 1.0 / Game.CELL
		for v in Game.visitors:
			if v.hidden or v.dead:
				continue
			v.push_to = Vector2.ZERO
			var key := clampi(int(v.position.z * inv), 0, n - 1) * n + clampi(int(v.position.x * inv), 0, n - 1)
			var here = people.get(key)
			if here == null:
				people[key] = [v]
			else:
				here.append(v)
		_cells = people.values()
		return
	var count := _cells.size()
	var from := count * (turn - 1) / 5
	var to := count * turn / 5
	for k in range(from, to):
		var here: Array = _cells[k]
		var m := mini(here.size(), 8)
		if m < 2:
			continue
		for i in m:
			# Untyped until checked: a guest may have left since the cells were sorted.
			var ai = here[i]
			if not is_instance_valid(ai):
				continue
			var a: Visitor = ai
			for j in range(i + 1, m):
				var bj = here[j]
				if not is_instance_valid(bj):
					continue
				var b: Visitor = bj
				var dx := a.position.x - b.position.x
				var dz := a.position.z - b.position.z
				var d2 := dx * dx + dz * dz
				if d2 >= PERSONAL_SPACE * PERSONAL_SPACE:
					continue
				var d := sqrt(d2)
				var push := (PERSONAL_SPACE - d) * 0.5
				if d < 0.02:
					# On the same spot: part them the same way every time.
					var ang := float((a.get_instance_id() ^ b.get_instance_id()) % 628) * 0.01
					dx = cos(ang)
					dz = sin(ang)
					d = 1.0
				var px := dx / d * push
				var pz := dz / d * push
				a.push_to = (a.push_to + Vector2(px, pz)).limit_length(PUSH_MAX)
				b.push_to = (b.push_to - Vector2(px, pz)).limit_length(PUSH_MAX)


## Recounts the guests in each block.
## Where guests' needs went unmet lately: [x, z, kind, game-second], kind
## "food", "drink", "restroom" or "seat". The newest NEED_MARKS, each kept a
## day (the map's Unmet needs overlay). Not saved.
const NEED_MARKS := 400
static var need_marks: Array = []


static func mark_need(at: Vector3, kind: String) -> void:
	need_marks.append([at.x, at.z, kind, (Game.day + Game.day_time) * Game.DAY_LENGTH])
	if need_marks.size() > NEED_MARKS:
		need_marks = need_marks.slice(need_marks.size() - NEED_MARKS)


static func count_crowds() -> void:
	var side := ceili(float(Game.map.n) / CROWD_BLOCK)
	if crowd_side != side:
		crowd_side = side
		crowd.resize(side * side)
	crowd.fill(0)
	var scale := 1.0 / (Game.CELL * CROWD_BLOCK)
	for v in Game.visitors:
		if v.hidden or v.dead:
			continue
		var bx := clampi(int(v.position.x * scale), 0, side - 1)
		var bz := clampi(int(v.position.z * scale), 0, side - 1)
		crowd[bz * side + bx] += 1


## Guests in the block around `p`.
static func crowd_at(p: Vector3) -> int:
	if crowd_side == 0:
		return 0
	var scale := 1.0 / (Game.CELL * CROWD_BLOCK)
	var bx := clampi(int(p.x * scale), 0, crowd_side - 1)
	var bz := clampi(int(p.z * scale), 0, crowd_side - 1)
	return crowd[bz * crowd_side + bx]


## How much the crowd at `p` puts a guest off going there.
static func crowd_cost(p: Vector3) -> float:
	return clampf((crowd_at(p) - CROWD_FREE) * CROWD_COST, 0.0, CROWD_COST_MAX)


static func entrance_open() -> bool:
	return not Game.map.open_gates().is_empty()


## What a plain draw of `plain` guests an entrance comes to after the soft top
## end: unchanged up to EASE_FROM, then growing ever more slowly, never level.
static func eased(plain: float) -> float:
	if plain <= EASE_FROM:
		return plain
	return EASE_FROM + EASE_SPAN * log(1.0 + (plain - EASE_FROM) / EASE_SPAN)


## Attraction, the day guests it draws at once ("cap": the only limit on guest
## numbers) and the arrival rate, with what goes into them.
static func report() -> Dictionary:
	var dinos: Array = []   # [name, wow, note]
	var base := 0.0
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var note := ""
		var w := 0.0
		if d.loose:
			note = "loose: counts for nothing"
		else:
			# How good its exhibit is to visit scales what it draws (Exhibit).
			var card := Exhibit.of_dino(d)
			w = d.wow() * (1.0 if card == null else card.draw())
			var bits: Array[String] = []
			if card != null and absf(card.draw() - 1.0) >= 0.05:
				bits.append("exhibit %.1f / 10" % card.mark)
			if d.newborn():
				bits.append("newly hatched: a crowd-puller")
			elif d.growth < 1.0:
				bits.append("juvenile")
			if d.sick:
				bits.append("sick")
			if d.state == Dinosaur.State.SLEEP:
				bits.append("asleep")
			note = ", ".join(bits)
		base += w
		dinos.append([d.display_name, w, note])
	var species := Game.species_on_show(true).size()
	var variety := 1.0 + VARIETY_BONUS * maxi(0, species - 1)
	var attraction := base * variety
	var rating_f := lerpf(0.4, 1.4, Game.rating / 5.0) if Game.has_rating() else 0.8
	# Families count the children's cheaper tickets: the crowd weighs the mean ticket.
	var price_f := clampf(1.6 - Game.mean_ticket() / (Game.FEE_ANCHOR * 1.3), 0.1, 1.3)
	# A storm keeps people at home (a severe one most of them); a shower doesn't.
	var storm_f := 1.0
	if Game.events != null and Game.events.is_stormy():
		storm_f = 0.3 if Game.events.severity >= Events.SEVERE_MIN else 0.55
	var gates := maxi(1, Game.map.open_gates().size())
	# Marketing (reputation, campaigns, billboards, a launch) scales the plain
	# draw before the soft top end bends it, like more to see would.
	var market := Game.marketing.draw_factor() if Game.marketing != null else 1.0
	# Per entrance: the plain draw, and what is left of it past the soft top end.
	var plain := (BASE_CAP + attraction * CAP_PER_WOW) * market
	var share := eased(plain) / plain
	return {
		"dinos": dinos, "base": base, "species": species, "variety": variety,
		"attraction": attraction, "gates": gates,
		"plain": int(plain * gates), "ease": share,
		"cap": int(plain * share * gates),
		"rating_f": rating_f, "price_f": price_f, "storm_f": storm_f,
		"market": market,
		"rate": (BASE_RATE + attraction * RATE_PER_WOW) * market * share * gates * rating_f * price_f * storm_f,
	}


## Brings a party in at the gate (who they are: Party.cast): one home, one
## purse (on the leader). Everyone pays the ticket, children their share of it.
static func spawn_party(info: Dictionary) -> Party:
	var party := Party.new()
	party.kind = info["kind"]
	var people := Party.cast(info)
	party.surname = people[0]["surname"]
	var from := "Tourist" if randf() < 0.45 else "Local"
	# Each open gate brings its own stream: a party picks one at random.
	var gates := Game.map.open_gates()
	var gate: Vector2i = gates[randi() % gates.size()] if not gates.is_empty() else Game.map.entrance_cell
	for who in people:
		var v := Visitor.new()
		v.setup(gate, Game.next_visitor_number(), who["age"], who["surname"], from, who["sex"], who["background"])
		v.party = party
		party.members.append(v)
		if party.leader == null:
			party.leader = v
		else:
			# The leader holds the purse: what the others brought is his to spend.
			party.leader.cash += v.cash
			party.leader.budget += v.budget
			v.cash = 0
			v.budget = 0
			v.max_time = party.leader.max_time
			v.position = party.leader.position + Party.SLOTS[mini(party.members.size() - 2, Party.SLOTS.size() - 1)]
		if Game.marketing != null:
			Game.marketing.on_arrival(v)
			if Game.marketing.flopped():
				v.thoughts["launch_flop"] = true
		Game.entities.add_child(v)
		Game.visitors.append(v)
		Game.visitors_total += 1
		Game.earn(Game.ticket_for(v.age_group), "Tickets")
	return party
