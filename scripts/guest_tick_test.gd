extends RefCounted
## --guestticks: a park of guests, for the tick's two-frame-rate check
## (docs/perf/guests.md, "Tests").
##
## `build` lays out, before the first tick, a park with an open gate and no
## animals: a main walk with two cross walks and a loop, and along them the
## places guests go (food, drinks, restrooms, a restaurant, a souvenir shop, a
## museum, seats, two play areas, a viewing tower), a cleaning hut, a Guest
## Services Office and a First Aid Clinic. Then 48 parties come in at the gate.
##
## Guests step on the tick and think between ticks (`ParkSim.sim_settle`), so
## `run_all.sh` runs
##
##   SAME 30 144 --guestticks --speed=1 --ticks=N --unlocked --spread
##
## and the two runs must print the same `TICKS` line: at 30 fps a tick's
## thoughts are spread over two frames, at 144 over about ten. `sum` is the
## guests' checksum (every guest's place, state, needs, purse and mood, what
## they have done, the parties, the money and the litter), which
## `main._checksum` hands over with --guestticks. A difference means something
## per frame changed what a guest does, or a guest drew from random numbers
## that code running per frame shares.

const PARTIES := 48


## Draws from the global generator every frame, as effects, sound and the
## rest of the per-frame game may: at 30 and 144 fps it draws a different
## number of times, so a guest who drew from the global generator would
## decide differently at the two rates (it did before `Visitor.rng`).
class FrameDice extends Node:
	func _process(_delta: float) -> void:
		randf()


static func build(main: Node) -> void:
	var map: ParkMap = Game.map
	var terrain: Terrain = Game.terrain
	var cx := Game.map_cells / 2
	terrain.blend_rect(Rect2i(cx - 34, 6, 68, 52), 1.8, 5.0)
	Game.research.unlock_all()
	main._place_entrance()
	# A main walk south from the gate, two cross walks and a loop round them.
	map.add_paths(main._line(Vector2i(cx, 7), Vector2i(cx, 50)))
	for z in [20, 36]:
		map.add_paths(main._line(Vector2i(cx - 22, z), Vector2i(cx + 22, z)))
	for x in [cx - 22, cx + 22]:
		map.add_paths(main._line(Vector2i(x, 21), Vector2i(x, 35)))
	var spots := [
		["food_stand", Vector2i(cx + 3, 14)], ["drinks_stand", Vector2i(cx - 3, 14)],
		["restroom", Vector2i(cx + 3, 24)], ["souvenir_shop", Vector2i(cx - 3, 24)],
		["restaurant", Vector2i(cx + 10, 17)], ["fossil_museum", Vector2i(cx - 12, 16)],
		["picnic_area", Vector2i(cx - 10, 23)], ["gazebo", Vector2i(cx + 10, 23)],
		["playground", Vector2i(cx - 18, 30)], ["dig_pit", Vector2i(cx + 18, 30)],
		["viewing_tower", Vector2i(cx + 4, 42)], ["food_stand", Vector2i(cx - 18, 39)],
		["drinks_stand", Vector2i(cx + 18, 39)], ["restroom", Vector2i(cx - 4, 44)],
		["cleaning_hut", Vector2i(cx - 4, 31)], ["guest_office", Vector2i(cx + 4, 31)],
		["first_aid", Vector2i(cx - 10, 39)],
	]
	for row: Array in spots:
		if main._place_near(String(row[0]), row[1], 8) == null:
			print("GUESTTICKS could not place %s" % row[0])
	map.ensure_regions()
	for k in PARTIES:
		ParkSim.spawn_party(Party.roll())
	main.add_child(FrameDice.new())
	print("GUESTTICKS park: %d buildings, %d guests in %d parties" % [Game.buildings.size(), Game.visitors.size(), PARTIES])


## The guests' state, one number a group, so that a difference says where to
## look: places, states and needs, purses, moods, what they did, parties.
static func sum() -> String:
	var places := []
	var states := []
	var needs := []
	var purses := []
	var moods := []
	var done := []
	var parties := {}
	var gone := 0
	for v: Visitor in Game.visitors:
		if not is_instance_valid(v) or v.is_queued_for_deletion():
			gone += 1
			continue
		places.append([v._n, v.position, v.facing, v._route_n(), v.hidden])
		states.append([v._n, int(v.state), v.activity, v.plan, v.emergency, v.dead, v._wait])
		needs.append([v.hunger, v.thirst, v.bladder, v.energy, v.time_in_park])
		purses.append([v.cash, v.budget, v.spent])
		moods.append([v.happiness, v.excitement, v.thoughts.keys()])
		done.append([v.rode_tour, v._bought_souvenir, v._visited_museum, v._played.size(), v._viewed])
		if v.party != null:
			parties[v.party.leader._n if is_instance_valid(v.party.leader) else -1] = v.party.members.size()
	var litter := 0.0
	var map: ParkMap = Game.map
	for i in map.n * map.n:
		litter += map.litter[i]
	return "guests n=%d gone=%d total=%d money=%d places=%d states=%d needs=%d purses=%d moods=%d done=%d parties=%d litter=%.4f day=%d time=%.6f" % [
		Game.visitors.size(), gone, Game.visitors_total, Game.money, hash(places), hash(states), hash(needs), hash(purses),
		hash(moods), hash(done), hash(parties), litter, Game.day, Game.day_time]
