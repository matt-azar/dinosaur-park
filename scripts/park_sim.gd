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
## Past a species' preferred group in one exhibit (the top of its `"social"`
## range), each further animal draws this times what the one before it did
## (Matt, 2026-12-13: he chose "each extra animal draws less", and "go back to
## your idea of starting the 0.7x factor at preferred group size"). With
## breeding in parks a bred-full exhibit kept multiplying the guests (28 to 53
## animals and twice the profit in three days on the showcase). The animals
## that draw most count first. The same factor shrinks a hatchling's crowd
## bonus (`Dinosaur.buzz`): only a species' first in the park gets all of it.
const EXTRA_DRAW := 0.7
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

## Guests on foot are sorted by map cell once a tick (the kernel's `index`):
## vehicles look there for people in their way (`people_at`), and guests who
## stand or walk on top of each other are eased apart, in the drawing only.
const _NOBODY: Array = []
## Guests closer than this (meters) are eased apart.
const PERSONAL_SPACE := 0.6
const PUSH_MAX := 0.36
## Beyond the renderer's reach by this much (meters) a guest is not eased to
## where they are drawn, only kept where the simulation has them.
const DRAW_MARGIN := 20.0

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


## Guests due a thought (`Visitor._thought`) that the tick left for the frames
## before the next one, and how many of them have had it.
var _thinkers: Array = []
var _thought := 0


## Reuse the same five numbers per vehicle. Signed speed covers reversing,
## and Drive.all includes the clinic buggies as well as the staff fleet.
var _vehicles := PackedFloat64Array()


func _traffic() -> PackedFloat64Array:
	var at := 0
	_vehicles.resize(Drive.all.size() * 5)
	for d in Drive.all:
		if not is_instance_valid(d.owner) or not d.owner.visible:
			continue
		var p := d.owner.position
		_vehicles[at] = p.x
		_vehicles[at + 1] = p.z
		_vehicles[at + 2] = sin(d.heading) * d.speed
		_vehicles[at + 3] = cos(d.heading) * d.speed
		_vehicles[at + 4] = d.width * 0.5
		at += 5
	_vehicles.resize(at)
	return _vehicles


func _ready() -> void:
	# What is static is dropped: a park before this one left it.
	shows.clear()
	crowd_side = 0
	Party.dirty.clear()
	Crowd.reset()
	GuestDraw.reset()
	Visitor._looked = -1
	Visitor.in_sim = false
	Visitor.rng.seed = Sim.seed_of("guests")
	Sim.register("guests", self)


## Only the overflow pays for another trip to the row.
func _queue_thoughts(due: PackedInt32Array, every: float, budget: int) -> void:
	for i in range(0, due.size(), 2):
		var v := GuestDraw.guest(due[i])
		if v == null:
			continue
		if due[i + 1] & GuestDraw.LITTERED != 0:
			v._drop_litter()
		if due[i + 1] & GuestDraw.THINKS != 0:
			if _thinkers.size() < budget:
				_thinkers.append(v)
			else:
				# The kernel reset the timer. Restore the overdue time
				# so the next tick retries and TDT includes the delay.
				v._tick = every - GuestDraw.kernel.get_f(due[i], GuestDraw.TDT)


static func _finish_steps(done: PackedInt32Array, guests: int) -> void:
	# A crowd entering together can finish its opening pauses together.
	# Leave excess parties paused. The kernel reports expired waits again
	# next tick, in row order, without holding references to departed guests.
	var starts := maxi(3, ceili(guests / 100.0))
	for i in range(0, done.size(), 2):
		var v := GuestDraw.guest(done[i])
		if v != null and not v.dead:
			if done[i + 1] == GuestDraw.WAITED and v.state == Visitor.S.PAUSE and v._first_pick and v._service_party.is_empty():
				if starts == 0:
					continue
				starts -= 1
			v._stepped(done[i + 1])


## The guests' tick (docs/perf/guests.md): the loops over every guest are the
## library's (`GuestDraw.kernel`), which answers who something happened to;
## what that calls for is each guest's own decision (`Visitor._thought`,
## `_stepped`). Then the arrivals at the gates.
func sim_tick(dt: float) -> void:
	var map := Game.map
	var k := GuestDraw.kernel
	Visitor.in_sim = true
	Visitor.look_about()
	Party.sync_all()
	# Time in the park, needs and timers. A thought comes twice a game-second
	# at normal speed. At the faster speeds that would be up to eight times a
	# real second each, so the step grows with the speed (at most four a real
	# second); everything in `Visitor._think` goes by the time it stands for.
	var t0 := Sim.clock()
	var every := clampf(0.25 * Game.speed, 0.5, 1.0)
	var due := k.needs(dt, every)
	Sim.charge("jobs.guest needs", t0)
	var guests := Game.visitors.size()
	# Allow a little above one even share so a burst drains before the
	# same guests think again. Small groups can all think at once.
	var budget := maxi(8, ceili(guests * dt / every) + 2)
	# The gate report can renew several exhibit cards at once. Leave
	# room for it, even once the thoughts have spread out.
	var admitting := not Game.closed and entrance_open()
	if admitting and _drawn_t <= dt:
		budget = ceili(budget * 0.25)
	_queue_thoughts(due, every, budget)
	# Waits, routes, followers.
	t0 = Sim.clock()
	k.set_traffic(_traffic())
	var done := k.step(dt, map.graph_version)
	Sim.charge("jobs.guest step", t0)
	_finish_steps(done, guests)
	Party.sync_all()
	GuestDraw.update_eyes()
	t0 = Sim.clock()
	k.index(map.n, Game.CELL, PERSONAL_SPACE, PUSH_MAX)
	# Drawn out of the vehicles' bodies too (drawing only, as the push apart).
	Drive.part_guests()
	Sim.charge("jobs.guest index", t0)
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
	if admitting:
		_arrivals(dt)
	Visitor.in_sim = false


## The next `most` of the thoughts that are due.
func _think(most: int) -> void:
	var to := mini(_thinkers.size(), _thought + most)
	while _thought < to:
		# (Untyped until checked: a guest may have left since the tick.)
		var v = _thinkers[_thought]
		_thought += 1
		if is_instance_valid(v) and not v.dead:
			v._thought()
	if _thought >= _thinkers.size():
		_thinkers.clear()
		_thought = 0


## The thoughts the tick left (`Sim`'s settling, contract 1 of the plan):
## `share` of those still due, in the order the tick queued them. In play
## they are spread over the frames until the next tick, which would
## otherwise be one long frame in four. A thought decides the same whichever
## frame it runs in: nothing else simulated moves between ticks, and its
## random numbers are the guests' own (`Visitor.rng`).
func sim_settle(share: float) -> void:
	if _thinkers.is_empty():
		return
	Visitor.in_sim = true
	Visitor.look_about()
	_think(ceili(float(_thinkers.size() - _thought) * share))
	Visitor.in_sim = false


## The guests' frame: everyone is drawn where they are, `alpha` of the way
## from the tick before last to the last.
func draw_frame(delta: float, alpha: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	Visitor.in_sim = true
	Party.sync_all()
	var cam := get_viewport().get_camera_3d()
	Visitor.eye = cam.global_position if cam != null else Vector3.INF
	var k := GuestDraw.kernel
	GuestDraw.alpha = alpha
	var reach := Settings.view_distance() * 0.6 + DRAW_MARGIN
	var t0 := Sim.clock()
	var asks := k.draw(dt, alpha, Visitor.eye, Visitor.FAR_REACH * Visitor.FAR_REACH, reach * reach)
	Sim.charge("jobs.guest draw", t0)
	for i in range(0, asks.size(), 2):
		var v := GuestDraw.guest(asks[i])
		if v == null:
			continue
		var code := asks[i + 1]
		if code & GuestDraw.BY_SCRIPT != 0:
			# Up on a deck, on a seat, at play, on the way back to the party:
			# drawn by the script for as long as that lasts.
			# (Far from the camera only now and then, for the frames between.)
			v._present(dt * GuestDraw.FAR_EVERY if code & GuestDraw.FAR != 0 else dt)
			if not v._special():
				k.set_flag(asks[i], GuestDraw.SPECIAL, 0)
			continue
		if code & GuestDraw.CHOOSE_POSE != 0:
			v._pose_chosen()
		if code & GuestDraw.ASK_PLACE != 0:
			Crowd.place(v)
	GuestDraw.alpha = 1.0
	Visitor.in_sim = false


## A day's guest by the row's flags: in the park, and not staying at a resort.
const DAY_GUEST_MASK := GuestDraw.USED | GuestDraw.IN_PARK | GuestDraw.STAYING
const DAY_GUEST := GuestDraw.USED | GuestDraw.IN_PARK


## Parties come in at the open gates.
func _arrivals(dt: float) -> void:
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
		# (The day's guests in the park, counted by the library: `Game.day_visitors()`
		# goes through every guest, at every tick once the park is full.)
		if GuestDraw.kernel.count_flags(DAY_GUEST_MASK, DAY_GUEST) + n > int(r["cap"]):
			_spawn_acc = n
			break
		_spawn_acc -= n
		spawn_party(_next_party)
		_next_party = Party.roll()


static func list_shows() -> void:
	shows.clear()
	for d in Game.dinosaurs:
		if not d.loose and not d.in_hidden_pen() and d.spectacle() != "":
			shows.append(d)


## The guests on foot in cell `i` (map.idx_v), as the last tick found them.
static func people_at(i: int) -> Array:
	var k := GuestDraw.kernel
	if k.cell_count(i) == 0:
		return _NOBODY
	var out: Array = []
	for id in k.cell_ids(i):
		var v := GuestDraw.guest(id)
		if v != null:
			out.append(v)
	return out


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
	crowd_side = ceili(float(Game.map.n) / CROWD_BLOCK)
	crowd = GuestDraw.kernel.blocks(crowd_side, Game.CELL * CROWD_BLOCK)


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
## A species' preferred group: how many of it one exhibit shows in full.
static func group_most(d: Dinosaur) -> int:
	var social: Vector2i = d.data["social"]
	return maxi(1, social.y)


## The Guests tooltip and Dave need the same figures without refreshing
## the exhibit scores or changing which dinosaurs the next tick can see.
static func forecast() -> Dictionary:
	return report(Exhibit.Preview.new())


static func report(preview: Exhibit.Preview = null) -> Dictionary:
	var dinos: Array = []   # [name, wow, note]
	var base := 0.0
	# What each animal would draw alone, and its share past its species'
	# preferred group in its exhibit (the ones that draw most count first).
	var alone := {}
	var groups := {}
	for d in Game.dinosaurs:
		if d.dead or d.loose:
			continue
		var card := Exhibit.of_dino(d, preview)
		var w0 := d.wow() * (1.0 if card == null else card.draw())
		alone[d] = w0
		if w0 > 0.0:
			var key := "%s/%d" % [d.species, d.exhibit_region()]
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(d)
	var rank_k := {}
	for key: String in groups:
		var list: Array = groups[key]
		var most := group_most(list[0])
		if list.size() <= most:
			continue
		list.sort_custom(func(x: Dinosaur, y: Dinosaur) -> bool:
			var ax: float = alone[x]
			var ay: float = alone[y]
			return ax > ay if ax != ay else x.number < y.number)
		for i in range(most, list.size()):
			rank_k[list[i]] = pow(EXTRA_DRAW, i - most + 1)
	var on_show := {}
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var note := ""
		var w := 0.0
		if d.loose:
			note = "loose: counts for nothing"
		else:
			# How good its exhibit is to visit scales what it draws (Exhibit).
			var card := Exhibit.of_dino(d, preview)
			# As in Game.species_on_show(true), after every card has been read.
			var hidden := d.pen_hidden if preview == null else bool(preview.hidden.get(d, d.pen_hidden))
			if not hidden:
				on_show[d.species] = true
			var k := float(rank_k.get(d, 1.0))
			w = float(alone.get(d, 0.0)) * k
			var bits: Array[String] = []
			if k < 0.995:
				bits.append("past a group of %d: draws %d%%" % [group_most(d), roundi(k * 100.0)])
			if card != null and not card.on_display:
				bits.append("in a holding pen: draws nothing")
			elif card != null and absf(card.draw() - 1.0) >= 0.05:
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
	var species := on_show.size()
	var variety := 1.0 + VARIETY_BONUS * maxi(0, species - 1)
	var attraction := base * variety
	var rating_f := lerpf(0.4, 1.4, Game.rating / 5.0) if Game.has_rating() else 0.8
	# The ticket throttles the crowd (Matt, 2026-12-16: raise it to bring fewer
	# guests). Families count the cheaper tickets, so the crowd weighs the mean.
	# About 0.96 at the default mix, about 0.32 at twice the ticket and 0.10 at
	# three times. It does not touch the rating (Game.ticket_value).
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
	var from := "Tourist" if Visitor.rng.randf() < 0.45 else "Local"
	var kids := false
	for who in people:
		if String(who["age"]) == "Child":
			kids = true
	# Each open gate brings its own stream: a party picks one at random.
	var gates := Game.map.open_gates()
	var gate: Vector2i = gates[Visitor.rng.randi() % gates.size()] if not gates.is_empty() else Game.map.entrance_cell
	for who in people:
		var v := Visitor.new()
		v.setup(gate, Game.next_visitor_number(), who["age"], who["surname"], from, who["sex"], who["background"])
		# What he comes for (Taste): by age, children along, the campaigns.
		v.taste = Taste.roll(v.age_group, kids, Visitor.rng)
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
