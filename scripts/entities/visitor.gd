class_name Visitor
extends Node
## A park guest. Walks the path network, watches dinosaurs (which builds
## excitement), eats, drinks, rests, shops, rides the safari tour, visits the
## museum, may book a room at the resort, drops litter, and eventually leaves.
##
## Each guest has a name, an age group (child, adult, senior) and is either a
## local or a tourist; these change how fast they walk and tire, how much money
## they carry, how much they'll pay, and how likely they are to stay the night.
## Happiness is the sum of named parts (dinosaurs, amenities, value, safety,
## weather, crowding, cleanliness), and each guest collects "thoughts"
## explaining them; both feed the park's rating and the Guest Feedback panel.
## Drawn by VisitorRenderer, not by a mesh of its own.
##
## Not a Node3D (2026-12-12, docs/perf/guests.md): a guest's numbers are a row
## in the native library (`GuestDraw`), where the loops over every guest run:
## the tick's (`ParkSim.sim_tick`: needs and timers, waits, the route,
## following) and the frame's (`ParkSim.draw_frame`: where each is drawn).
## This object is the row's thin owner. `position`, `hunger`, `_wait` and the
## like read and write the row and mean what they did, and the decisions here
## (`_think`, `_arrive`, `_finish_wait`...) are called for the guests a loop
## names. `_simulate`, `_move`, `_follow` and `_present` step this one guest
## by hand, for tests. The guest is still a child of `Game.entities` (a bare
## Node): freed with the park, in the tree while in it.

enum S { WALK, PAUSE, USE, LEAVE, FLEE, QUEUE, RIDE, WAIT_BUS, DOWN }
const STATE_NAMES: Array[String] = ["Walking", "Watching", "Using a building", "Leaving", "Fleeing!", "Queueing for the tour", "On the safari tour", "Waiting for the bus", "Collapsed: needs first aid"]
## A walk longer than this many path cells makes a guest look for a bus.
const BUS_WALK := 60
## Furthest a guest walks to or from a bus stop, in path cells (the planner
## weighs the walk, so a far stop is taken only when it pays; 30 until 2026-12-13).
const STOP_WALK := 40
const BUS_PATIENCE := 120.0
## Game-seconds aboard after which a passenger gets off wherever the doors open.
const BUS_RIDE_PATIENCE := 300.0
## Planned and actual bus trips (wait + ride, in game-seconds), for --disperse.
static var bus_log: Array[Vector2] = []
## A share of arriving parties rides out to an exhibit far from the gate
## first and works its way back (Matt, 2026-12-13: buses spread no guests).
## Only with buses running and the exhibit at least RIDE_OUT_M away.
const RIDE_OUT := 0.35
const RIDE_OUT_M := 150.0
## Not a bus trip that would still be going when his time is up, give or take this.
const BUS_TIME_SPARE := 45.0

## The guests' own dice: every random number a guest, a party or the arrivals
## draw comes from here, never from the global generator, which code that
## runs every frame shares. So a park's guests decide the same at any frame
## rate, whichever frame their thoughts settle in (docs/perf/guests.md).
## Seeded from the run by `ParkSim._ready`. Not saved, like the other
## systems' generators.
static var rng := RandomNumberGenerator.new()
## How quickly the drawn guest catches up with the simulated one (1 / seconds).
const LAG := 7.0
const RUN_SPEED := 3.8
## Caught in a storm, people on foot walk this much faster (Matt, 2026-12-10).
const RAIN_HURRY := 1.25
const VIEW_RANGE := 40.0
const MAX_NIGHTS := 5

## Per age group: walking speed, energy drain per second, excitement multiplier,
## length-of-visit multiplier, model scale.
const AGE_TRAITS := {
	"Child": {"speed": 1.5, "tire": 1.0 / 420.0, "thrill": 1.25, "visit": 0.9, "scale": 0.72},
	"Adult": {"speed": 1.4, "tire": 1.0 / 320.0, "thrill": 1.0, "visit": 1.0, "scale": 1.0},
	"Senior": {"speed": 1.0, "tire": 1.0 / 230.0, "thrill": 0.9, "visit": 0.85, "scale": 0.97},
}
## Which gripe a too-high price causes, by what the building serves.
const PRICE_GRIPES := {
	"hunger": "pricey_food", "meal": "pricey_food", "thirst": "pricey_drink",
	"souvenir": "pricey_souvenir", "tour": "pricey_tour", "museum": "pricey_museum", "room": "pricey_room",
}
## Finance category for each kind of purchase.
const SPEND_CATEGORIES := {
	"hunger": "Food & drink", "meal": "Food & drink", "thirst": "Food & drink",
	"souvenir": "Souvenirs", "tour": "Tours", "museum": "Museum", "room": "Resort",
}

## This guest's row in GuestDraw, from first to last.
var _gid := GuestDraw.add(self)
## Which of the park's guests this is (`setup`: Game.next_visitor_number; the
## row until then): what the hashes of "who they are" start from, so that a
## run does not depend on the engine's object ids.
var _n := _gid
## Where the simulation has them (meters, the ground's height in y). Written
## here it is a jump: nothing is drawn of a walk from where they were.
var position: Vector3:
	get: return GuestDraw.kernel.get3(_gid, GuestDraw.SX)
	set(value): GuestDraw.kernel.place(_gid, value)
var global_position: Vector3:
	get: return GuestDraw.kernel.get3(_gid, GuestDraw.SX)
	set(value): GuestDraw.kernel.place(_gid, value)
## As a Node3D's: y is the way they face, x lays them down (collapsed). The
## two as numbers are `facing` and `lie`, which is what this file uses.
var rotation: Vector3:
	get: return Vector3(GuestDraw.kernel.get_f(_gid, GuestDraw.ROTX), GuestDraw.kernel.get_f(_gid, GuestDraw.SYAW), 0.0)
	set(value):
		GuestDraw.kernel.set_f(_gid, GuestDraw.ROTX, value.x)
		GuestDraw.kernel.set_f(_gid, GuestDraw.SYAW, value.y)
var facing: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.SYAW)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.SYAW, value)
var lie: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.ROTX)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.ROTX, value)
var health := 1.0            # only the helicopter's gun takes it
## A test stops a guest with this (what `set_process(false)` did while a
## guest's step was its own `_process`): the tick and the frame leave them
## alone (the row's FROZEN). They stay where they are for everyone else
## (vehicles stop for them, animals see them), and `_simulate`, `_move` and
## `_present` by hand still step and draw them.
var frozen := false:
	set(value):
		frozen = value
		GuestDraw.kernel.set_flag(_gid, GuestDraw.FROZEN, 1 if value else 0)
## What they are doing. Like `hidden`, `dead`, `emergency` and `_hurry` below
## it is kept here (the script decides it and reads it all the time) and
## copied to the row when it changes, for the kernel's loops. A change the
## party goes by (`Party.sync`) also marks the party.
var state := S.PAUSE:
	set(value):
		if value != state:
			state = value
			GuestDraw.kernel.set_f(_gid, GuestDraw.STATE, value)
			# One who has stopped may be drawn somewhere of their own (a deck,
			# a seat): the script looks at the next frame (`_present`, `_special`).
			if value == S.USE or value == S.PAUSE:
				GuestDraw.kernel.set_flag(_gid, GuestDraw.SPECIAL, 1)
			if party != null:
				party.touch()
var display_name := ""
var profile: NpcProfile
var first_name: String:
	get: return profile.first_name
## Follows the body type (Person.TYPES "build"); picks the first name and pronouns.
var male: bool:
	get: return profile.male
## The group they came with (null for a guest made on their own, e.g. by a test).
var party: Party = null:
	set(value):
		if value != party:
			if party != null:
				party.touch()
			party = value
			if party != null:
				party.touch()
			else:
				GuestDraw.kernel.set_f(_gid, GuestDraw.LEADER, -1.0)
				GuestDraw.kernel.set_flag(_gid, GuestDraw.GROUP, 0)
var age_group := "Adult"
var origin := "Local"
## Who a marketing campaign brought (Marketing.on_arrival): "" or "wealthy"
## (a tourist with more money). Thrill-seekers are a taste (2026-12-13).
var audience := ""
## What he comes to the park for (Taste.KINDS: "thrill", "nature", "family",
## "learner"), rolled at the gate (ParkSim.spawn_party). "": none (a guest
## made by hand), who reacts as every guest did before tastes.
var taste := ""
## Watched a dinosaur killed and minded (a nature lover or family visitor,
## Taste.KILL_CAP): the animals hold less for him for the rest of the visit.
var _upset := false
var variant: int:
	get: return profile.variant
var scale_factor := 1.0
var body_scale: Vector3:
	get: return Vector3(profile.frame, 1.0, profile.frame) * scale_factor
var hidden := false:     # riding a vehicle or indoors at the resort
	set(value):
		if value != hidden:
			hidden = value
			GuestDraw.kernel.set_flag(_gid, GuestDraw.HIDDEN, 1 if value else 0)
			if party != null:
				party.touch()
var bob := 0.0           # unused (the shader bobs the body); kept for old callers
## How far the legs swing (radians). This and the other drawn values below
## that read `GuestDraw` are kept in its row for this guest, where the step
## that draws a walking guest and the renderer work on them (natively when
## the library is there).
var stride: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.STRIDE)
	set(value): GuestDraw.set_f(_gid, GuestDraw.STRIDE, value)
## Drawing only (see _present): this guest's own way of walking and length
## of stride, how the arms are held while standing (Person.POSE_*), how far
## the head is turned to the animal being watched and how much of that is on.
var gait := 0
var pose: int:
	get: return int(GuestDraw.kernel.get_f(_gid, GuestDraw.POSE))
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.POSE, value)
var head_yaw: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.HEADYAW)
	set(value): GuestDraw.set_f(_gid, GuestDraw.HEADYAW, value)
var head_k: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.HEADK)
	set(value): GuestDraw.set_f(_gid, GuestDraw.HEADK, value)
## draw_yaw, but held while they stand turned to an animal.
var walk_yaw: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.WYAW)
	set(value): GuestDraw.set_f(_gid, GuestDraw.WYAW, value)
var _stride_k := 1.0
var _stops := 0
var _pose_set: bool:
	get: return GuestDraw.kernel.flag(_gid, GuestDraw.POSED) != 0
	set(value): GuestDraw.kernel.set_flag(_gid, GuestDraw.POSED, 1 if value else 0)
## The animal this guest has the best view of just now (null: none). The row
## has its slot in the kernel's list of animals, for the turn of the head.
var _eyed: Dinosaur:
	set(value):
		if value != _eyed:
			_eyed = value
			GuestDraw.kernel.set_f(_gid, GuestDraw.EYED, GuestDraw.eye_slot(value))
var walk_phase: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.WPHASE)
	set(value): GuestDraw.set_f(_gid, GuestDraw.WPHASE, value)
## Where and which way the guest is drawn: `position` and `rotation.y` are
## where the simulation has them (on the route line, turning on the spot at
## each cell); these follow a moment behind, rounding the corners, turning
## over a few steps and standing clear of other guests (`push_to`, set by
## the kernel's `index`). The legs are driven by how far `draw_pos` really
## moved (the kernel's `draw`), so a guest who moves always walks.
## Getting on or off a bus: drawn by the bus (`Vehicle._tick_doors`) though
## `hidden`; then `rejoin`: walks from the bus door to where the party now is.
var bus_walk := false:
	set(value):
		if value != bus_walk:
			bus_walk = value
			GuestDraw.kernel.set_flag(_gid, GuestDraw.BUS_WALK, 1 if value else 0)
## (Drawn by the script while it lasts: the row's SPECIAL, see `_present`.)
var rejoin := false:
	set(value):
		rejoin = value
		if value:
			GuestDraw.kernel.set_flag(_gid, GuestDraw.SPECIAL, 1)
var draw_pos: Vector3:
	get: return GuestDraw.get3(_gid, GuestDraw.DX)
	set(value): GuestDraw.set3(_gid, GuestDraw.DX, value)
var draw_yaw: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.DYAW)
	set(value): GuestDraw.set_f(_gid, GuestDraw.DYAW, value)
var push_to: Vector2:
	get: return GuestDraw.get2(_gid, GuestDraw.PTX)
	set(value): GuestDraw.set2(_gid, GuestDraw.PTX, value)
var _push: Vector2:
	get: return GuestDraw.get2(_gid, GuestDraw.PUSHX)
	set(value): GuestDraw.set2(_gid, GuestDraw.PUSHX, value)
var _hurry := false:     # walking in a storm (set in `_think`)
	set(value):
		if value != _hurry:
			_hurry = value
			GuestDraw.kernel.set_flag(_gid, GuestDraw.HURRY, 1 if value else 0)
## Where the crowd has them within their cell (`Crowd.place`): the offset
## wanted and the one drawn, whether it is an exact place (a line), and the
## way they face there (NAN: as simulated).
## The seat they are drawn on (`_present_sit`), -1 none.
var _seat := -1
var _seat_at: Building
var _sat := false
const SEAT_REACH := 9.0      # meters from the path to a seat they will walk to
var _place: Vector2:
	get: return GuestDraw.get2(_gid, GuestDraw.PLACEX)
	set(value): GuestDraw.set2(_gid, GuestDraw.PLACEX, value)
var _placed: Vector2:
	get: return GuestDraw.get2(_gid, GuestDraw.PLX)
	set(value): GuestDraw.set2(_gid, GuestDraw.PLX, value)
var _place_t: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.PLACE_T)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.PLACE_T, value)
var _firm: bool:
	get: return GuestDraw.kernel.flag(_gid, GuestDraw.FIRM) != 0
	set(value): GuestDraw.kernel.set_flag(_gid, GuestDraw.FIRM, 1 if value else 0)
var _face: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.FACE)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.FACE, value)
## Drawn where `draw_pos` says: everyone in the park who is not hidden, once
## a frame has been drawn.
var _drawn: bool:
	get: return GuestDraw.kernel.flag(_gid, GuestDraw.DRAWN) != 0
	set(value): GuestDraw.kernel.set_flag(_gid, GuestDraw.DRAWN, 1 if value else 0)


## Where the player sees him: `draw_pos` once a frame has drawn him, else
## where the simulation has him. The drawn guest keeps the crowd's place in
## the path and stands clear of others, up to 3 m from `position`, and one on
## a deck is drawn up on it while `position` stays on the path below. So what
## the player points at goes by this, never by `position`: a click
## (`BuildTool.pick_at`), the selection ring, the camera that follows him and
## the owner talking to him (Matt, 2026-12-15: clicks on guests missed).
func shown_at() -> Vector3:
	return draw_pos if _drawn else position


## Which way his body runs from the feet as drawn: up, or along the ground
## while he lies collapsed (`lie`, as `GuestDraw`'s instance lays him down).
func shown_axis() -> Vector3:
	var l := lie
	if l == 0.0:
		return Vector3.UP
	var yaw := draw_yaw if _drawn else facing
	return Vector3(sin(yaw) * sin(l), cos(l), cos(yaw) * sin(l))
## Smoothed speed of draw_pos, meters a second.
var _pace: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.PACE)
	set(value): GuestDraw.set_f(_gid, GuestDraw.PACE, value)
## The viewing deck (platform, tower, dome floor) they are drawn on just now,
## and their place on it. Drawing only: the simulation keeps them at the path
## cell beside the building (see `_deck_now`, `_present_deck`).
var on_deck: Deck = null
var _deck_spot := -1
var _deck_t := 0.0       # until they stroll to another place at the rail
var _deck_n := 0
var _deck_yaw := 0.0     # which way they look from their place
var _platform: Building = null:  # the Viewing Platform the party has climbed to watch from
	set(value):
		if value != _platform:
			_platform = value
			if value != null:
				GuestDraw.kernel.set_flag(_gid, GuestDraw.SPECIAL, 1)
			if party != null:
				party.touch()
## Game-seconds the party's walk up the stairs or through the tunnel takes,
## each way (simulated: the stay is that much longer at both ends, and the
## view counts only between them); what is drawn follows it (`_present_deck`).
var _deck_walk := 0.0
var _deck_el := 0.0      # drawing: seconds since they set off up
const WAY_SPEED := 1.25  # meters a second on stairs and in tunnels
const WAY_LONGEST := 30.0    # they hurry through a longer tunnel than this takes
const WAY_LAG := 0.6     # seconds between one of a party and the next
## Colors: Person palette indices (shirt, trousers, skin, hair).
var look: Vector4i:
	get: return profile.look
var happiness := 0.6
var parts := {}          # part name -> contribution to happiness
var thoughts := {}       # thought key -> true
var excitement := 0.0
## The needs, 0 to 1 (energy: 1 is fresh): in the row, where the tick grows them.
var hunger: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.HUNGER)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.HUNGER, value)
var thirst: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.THIRST)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.THIRST, value)
var bladder: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.BLADDER)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.BLADDER, value)
var energy: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.ENERGY)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.ENERGY, value)
var dirt := 0.0          # how dirty the paths they've walked have been, 0..1
var budget := 0          # money brought to the park (the ticket is paid separately)
var cash := 0
var spent := {}          # category -> amount, including the ticket
var amenity := 0.0
var fear := 0.0
var time_in_park: float:
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.TIME)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.TIME, value)
var max_time := 0.0      # time_in_park at which they head home
var arrived_day := 1
var dead := false:
	set(value):
		if value != dead:
			dead = value
			GuestDraw.kernel.set_flag(_gid, GuestDraw.DEAD, 1 if value else 0)
			if party != null:
				party.touch()
var rode_tour := false
var activity := "":      # what they are doing inside a building
	set(value):
		if value != activity:
			activity = value
			if party != null:
				party.touch()
## Resort stay.
var staying := false:
	set(value):
		staying = value
		GuestDraw.kernel.set_flag(_gid, GuestDraw.STAYING, 1 if value else 0)
var room: Building = null
var nights := 0
var stay_reasons: Array[String] = []

var _speed: float:       # meters a second (1.4 until `setup`)
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.SPEED)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.SPEED, value)
var _tire: float:        # energy a second (1 / 320 until `setup`)
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.TIRE)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.TIRE, value)
var _thrill := 1.0
## Going to see a show (ParkSim.shows): the animal, when they last looked
## round for one, the moments already had (animal instance id -> game time)
## and the kinds of show seen this visit.
var _show_for: Dinosaur
var _show_look := 0.0
var _show_left := 0.0
var _moments := {}
var _went := {}
var _shows_seen := {}
## The route they are walking is the kernel's (`_walk_route`): the points
## still ahead of them. Read here it is a copy and written here it is handed
## over whole (tests do both): the script itself goes by `_route_n()` and
## `_clear_route()`.
var _route: Array[Vector3]:
	get:
		var out: Array[Vector3] = []
		out.assign(Array(GuestDraw.kernel.route(_gid)))
		return out
	set(value): GuestDraw.kernel.set_route(_gid, PackedVector3Array(value))
var _route_version: int:
	get: return int(GuestDraw.kernel.get_f(_gid, GuestDraw.ROUTE_VER))
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.ROUTE_VER, value)
var _goal_cell := ParkMap.NO_CELL
var _goal_building: Building = null
## A bus trip under way: {"from": stop, "to": stop, "goal": cell, "leaving": bool}.
var _bus := {}
## Which of a building's extra services ("also" in its data) they are heading
## there for, e.g. "meal" at the resort; "" for its main one.
var _use := ""
var _service_party: Array[Visitor] = []
var _service_price := 0
var service_duration := 0.0
var _wait: float:        # seconds left of a stay, or of their patience in a line
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.WAIT)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.WAIT, value)
var _tick: float:        # seconds until the next thought
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.THINK)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.THINK, value)
var _offset := Vector3.ZERO
var _phase: float:
	get: return GuestDraw.get_f(_gid, GuestDraw.PHASE)
	set(value): GuestDraw.set_f(_gid, GuestDraw.PHASE, value)
var _seen := {}          # species -> seconds spent watching
var _soaked := 0.0
var _dirty_t := 0.0
var _litter_t: float:    # seconds until they drop the wrapper they're carrying (below 0: none)
	get: return GuestDraw.kernel.get_f(_gid, GuestDraw.LITTER)
	set(value): GuestDraw.kernel.set_f(_gid, GuestDraw.LITTER, value)
var _no_food := false
var _no_drink := false
var _no_restroom := false
var _no_seat := false
## Eye level above where a guest stands, and the sight below which an animal
## near enough to enjoy counts as hidden.
const EYE := Vector3(0.0, 1.6, 0.0)
const HIDDEN_SIGHT := 0.35
var _hid_t := 0.0            # seconds near an animal they could hardly see
var _clear_t := 0.0          # seconds with a clear view of one
var _saw_dead := false
var _saw_sick := false
var _saw_garden := false
var _scenery := {}       # kinds of decoration walked past (building type -> true)
var _scenery_t := 0.0
var _played := {}        # kinds of play area this guest's party has used (building type -> true)
var play := 0.0          # what those added to the visit (Game.PLAY_CHILD / PLAY_FAMILY each)
var _at_play := false    # a child drawn inside a play area (drawing only)
var _bought_souvenir := false
var _visited_museum := false
var _viewed := false     # been up a viewing tower or into a dome
var _considered_resort := false
var _gripes := {}        # gripe thought key -> true
## Scenery (landscapers): how overgrown the verges they walk past have been,
## 0..1, and how well kept the first garden they saw was (-1: none yet).
var scruff := 0.0
var _garden_care := -1.0
## Wild goats and pigs near them: how much of a nuisance they have been, 0..1.
var pests := 0.0
var _wild_t := 0.0
var _last_day := 0
var _need_t := 0.0       # seconds until a pressing need may interrupt a stroll again
## What they set off to do last ("exhibit", "stroll", or the service), for tests and the inspector.
## (Once it is "leave" the needs of the whole party stop growing: the rows' NO_NEEDS.)
var plan := "":
	set(value):
		if value != plan:
			plan = value
			if party != null:
				party.touch()
			else:
				GuestDraw.kernel.set_flag(_gid, GuestDraw.NO_NEEDS, 1 if value == "leave" else 0)
## A medical emergency (a Medical.KINDS key) while it lasts, else "".
var emergency := "":
	set(value):
		if value != emergency:
			emergency = value
			GuestDraw.kernel.set_flag(_gid, GuestDraw.DOWN, 1 if value != "" else 0)
			if party != null:
				party.touch()
## Talked to the park owner (walk mode): a lasting lift, once.
var met_owner := false
var _no_help := false       # fell ill and nobody came in time
var _saw_no_help := false   # saw someone collapse and nobody came in time
var _fright_t := -1.0       # seconds until a fright makes them collapse
var _fright_rolled := false
var _standing_by := false   # staying with a party member who is down
var _follow_moving: bool:
	get: return GuestDraw.kernel.flag(_gid, GuestDraw.PACING) != 0
	set(value): GuestDraw.kernel.set_flag(_gid, GuestDraw.PACING, 1 if value else 0)
## The gate they came in by (for `reach`).
var came_in := ParkMap.NO_CELL
## Has yet to choose where to go first (`_ride_out`).
var _first_pick := true
## Farthest they have been from the entrance on foot (meters, straight line).
var reach := 0.0
## For --disperse: with `log_exits`, one record per guest who went home.
static var log_exits := false
static var exit_log: Array[Dictionary] = []
static var bus_trips := 0



## `age`, `surname`, `from` and `sex` ("m" or "f") are given for party
## members; "" rolls them.
func setup(start: Vector2i, number: int, age := "", surname := "", from := "", sex := "", group: NpcProfile.Background = null) -> void:
	_n = number
	came_in = start
	var was := NpcProfile.source
	NpcProfile.source = rng
	age_group = age if age != "" else NpcProfile.roll_age()
	# The walking lane is hashed from this number (Crowd, in the guest kernel).
	GuestDraw.kernel.set_crowd(_gid, _n, 1 if age_group == "Child" else 0)
	profile = NpcProfile.guest(age_group, sex, group)
	display_name = "%s %s" % [first_name, surname if surname != "" else NpcProfile.surname(profile.background)]
	NpcProfile.source = was
	origin = from if from != "" else ("Tourist" if rng.randf() < 0.45 else "Local")
	var t: Dictionary = AGE_TRAITS[age_group]
	_speed = t["speed"]
	_tire = t["tire"]
	_thrill = t["thrill"]
	scale_factor = t["scale"] * profile.height
	# Their own way of walking: a hash of who they are, never the global RNG.
	var gh := hash(number * 2654435 + 97)
	gait = 1 + gh % 7
	if age_group == "Child" and (gh >> 5) % 2 == 0:
		gait |= Person.SEED_SKIP
	_stride_k = (0.9 + 0.2 * float((gh >> 8) % 100) / 99.0) * (0.86 if age_group == "Senior" else 1.0)
	hunger = rng.randf() * 0.35
	thirst = rng.randf() * 0.3
	bladder = rng.randf() * 0.3
	energy = rng.randf_range(0.85, 1.0)
	if age_group == "Child":
		cash = rng.randi_range(30, 120)
	elif origin == "Tourist":
		cash = rng.randi_range(500, 2800)
	else:
		cash = rng.randi_range(120, 500)
	if age_group == "Senior":
		cash = int(cash * 1.2)
	budget = cash
	spent = {"Ticket": Game.ticket_for(age_group)}
	max_time = rng.randf_range(0.5, 1.1) * Game.DAY_LENGTH * float(t["visit"])
	arrived_day = Game.day
	_last_day = Game.day
	_offset = Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
	_tick = rng.randf() * 0.5
	position = Game.map.cell_center(start) + _offset
	_wait = rng.randf_range(0.2, 1.0)
	sync_draw()


## Follows a party leader rather than deciding for themselves.
func is_follower() -> bool:
	return party != null and party.leader != self and is_instance_valid(party.leader) and not party.leader.dead


func party_size() -> int:
	return party.size() if party != null else 1


## A need as the group feels it: the worst of its members (just their own if alone).
func _need(field: String) -> float:
	return party.worst(field) if party != null else float(get(field))


## Pronouns for text about this guest.
func he() -> String:
	return "he" if male else "she"


func him() -> String:
	return "him" if male else "her"


func his() -> String:
	return "his" if male else "her"


func state_name() -> String:
	if emergency != "" and activity != "":
		return activity
	if state == S.USE and activity != "":
		return activity
	if state == S.RIDE and not _bus.is_empty():
		return "On the park bus"
	return STATE_NAMES[state]


## The species this guest has spent longest watching, or "".
func favorite_species() -> String:
	var best := ""
	var best_t := 5.0
	for sp: String in _seen:
		if float(_seen[sp]) > best_t:
			best_t = float(_seen[sp])
			best = sp
	return best


## Species watched for at least a few seconds.
func species_seen() -> Array[String]:
	var out: Array[String] = []
	for sp: String in _seen:
		if float(_seen[sp]) > 5.0:
			out.append(sp)
	return out


func total_spent() -> int:
	var n := 0
	for k: String in spent:
		n += int(spent[k])
	return n


## Game-seconds until they plan to go home.
func time_left() -> float:
	return maxf(0.0, max_time - time_in_park)


## Nights still booked at the resort (counting tonight).
func nights_left() -> int:
	return ceili(time_left() / Game.DAY_LENGTH) if staying else 0


## Guests further than this from the camera (meters) do not ask the crowd
## for their place (`Crowd.place`): at that distance they are a few pixels.
const FAR_REACH := 150.0
## Where the camera is (set each frame by ParkSim); INF: nowhere known, and
## everyone is drawn in full.
static var eye := Vector3.INF

## What guests' thoughts look up, listed once a tick (`look_about`) so that a
## thought asks the library which few are near instead of going through
## every animal and building in the park: the animals, the loose carnivores
## awake among them, the scenery and the places that shelter from a storm.
## Each list is in the order of `Game.dinosaurs` / `Game.buildings`, and what
## is near is then judged as before, by where it is now.
## The animal's size, show and visibility in the pen are shared by the
## current share of the queue. Set up when somebody actually looks (after
## the animals' tick). The node's position is still read at each look.
static var views_ready := false
static var _views := PackedFloat64Array()
const SHOWS := ["", "hunt", "swim", "giant", "newborn"]
# GuestKernel.observe memory codes, in park order.
const DEAD_SEEN := 1
const SICK_SEEN := 2
const SEEN := 4
const UNHAPPY_SEEN := 8
const KILLED := 128

static var _animals: Array = []
static var _loose: Array = []
static var _gardens: Array = []
static var _shelters: Array = []
static var _shops: Array = []
static var _looked := -1
static var _looked_n := -1
## True while ParkSim runs the guests' tick or frame: the lists are then as
## this tick found them. At any other time (a test that calls `_think` or
## `_notice_scenery` itself, another system) they are made afresh each time.
static var in_sim := false
## How much further than asked the library looks (meters): the lists hold
## where things were at the last tick.
const NEAR_SLACK := 3.0


## Lists what thoughts look up (see `_animals`). Within the guests' tick and
## frame once a tick, and when an animal or a building has come or gone.
static func look_about() -> void:
	# A player can change an animal, its enclosure or a browse tree between
	# frames of a single tick. Keep the tick's list, refresh the display.
	views_ready = false
	var n := Game.dinosaurs.size() + Game.buildings.size() * 4096
	if in_sim and _looked == Sim.tick and _looked_n == n:
		return
	_looked = Sim.tick
	_looked_n = n
	var k := GuestDraw.kernel
	_animals.clear()
	_loose.clear()
	var at := PackedVector3Array()
	for d in Game.dinosaurs:
		_animals.append(d)
		at.append(d.position)
		if d.loose and not d.dead and d.carnivore and d.state != Dinosaur.State.SLEEP and not d.carried:
			_loose.append(d)
	k.set_points(GuestDraw.ANIMALS, at)
	_gardens.clear()
	_shelters.clear()
	var gardens := PackedVector3Array()
	var shelters := PackedVector3Array()
	for b in Game.buildings:
		var data := b.data
		if data.has("scenery"):
			_gardens.append(b)
			gardens.append(b.center())
		var kind: String = data.get("kind", "")
		if kind == "shelter" or kind == "resort" or data.get("serves", "") == "meal":
			_shelters.append(b)
			shelters.append(b.center())
	k.set_points(GuestDraw.GARDENS, gardens)
	k.set_points(GuestDraw.SHELTERS, shelters)
	_shops.clear()
	var shops := PackedVector3Array()
	for b in Game.buildings:
		if PASS_SERVES.has(String(b.data.get("serves", ""))) and b.data.get("kind", "") != "resort":
			_shops.append(b)
			shops.append(b.center())
	k.set_points(GuestDraw.SHOPS, shops)


## One guest's tick, by hand (tests): what `ParkSim.sim_tick` does for all of
## them. The sums are the kernel's, on this guest's row; what they call for
## (a thought, the end of a wait, the end of the route) is done here.
func _simulate(dt: float) -> void:
	var k := GuestDraw.kernel
	# Twice a game-second at normal speed. At the faster speeds that would be
	# up to eight times a real second each, so the step grows with the speed
	# (at most four a real second); everything in _think goes by `tdt`.
	var code: int = k.needs_one(_gid, dt, clampf(0.25 * Game.speed, 0.5, 1.0))
	if code & GuestDraw.LITTERED != 0:
		_drop_litter()
	if code & GuestDraw.THINKS != 0:
		_think(k.get_f(_gid, GuestDraw.TDT))
		if dead:
			return
	_check_goal()
	if dead:
		return
	if party != null:
		party.sync()
	_stepped(k.step_one(_gid, dt, Game.map.graph_version))


## A thought that is due (the tick's list), then a look at whether what they
## are waiting for is still there.
func _thought() -> void:
	_think(GuestDraw.kernel.get_f(_gid, GuestDraw.TDT))
	if not dead:
		_check_goal()


## The wrapper goes in a bin unless the bins are overflowing (too few cleaners).
func _drop_litter() -> void:
	if Game.staff != null and rng.randf() < Game.staff.litter_pressure:
		Game.map.add_litter(Game.map.world_to_cell(position), 0.3)


## What they wait for has gone: the building the party is using or queueing
## at (or it has broken down), the bus stop (or it is off the route). Looked
## at with every thought, not every tick.
func _check_goal() -> void:
	if emergency != "" or _standing_by or is_follower():
		return
	match state:
		S.PAUSE, S.USE:
			if not _service_party.is_empty() and (not is_instance_valid(_goal_building) or _goal_building.broken):
				_finish_wait()
		S.QUEUE:
			if not is_instance_valid(_goal_building):
				_queue_over()
		S.WAIT_BUS:
			var stop := _bus_from()
			if not is_instance_valid(stop) or not Game.staff.bus_route.has(stop):
				thoughts["bus_slow"] = true
				_give_up_bus()


## What the kernel's step answered for this guest (`GuestDraw.ARRIVED` and the rest).
func _stepped(code: int) -> void:
	if code & GuestDraw.REROUTE != 0:
		_reroute()
	elif code & GuestDraw.ARRIVED != 0:
		_arrive()
	elif code & GuestDraw.WAITED != 0:
		_wait_over()
	elif code & GuestDraw.TREATED != 0:
		_treated()
	elif code & GuestDraw.LOST != 0:
		_lost_way()


## The wait is over: the stay at a building or by the path, or their patience
## in a queue or at a bus stop.
func _wait_over() -> void:
	match state:
		S.PAUSE, S.USE:
			_finish_wait()
		S.QUEUE:
			_queue_over()
		S.WAIT_BUS:
			thoughts["bus_slow"] = true
			_waited()
			_give_up_bus()


## Out of a queue that took too long (or whose ride has gone).
func _queue_over() -> void:
	var balloon := is_instance_valid(_goal_building) and _goal_building.data.has("balloon")
	_leave_queue()
	thoughts["balloon_queue" if balloon else "queue"] = true
	state = S.WALK
	_choose_destination()


## Draws this one guest for a frame, by hand: what `ParkSim.draw_frame` does
## for all of them. The script's own part is the guest drawn somewhere of
## their own: up on a deck, on a seat, at play, walking back to the party
## (the row's SPECIAL: `draw_frame` calls this for those, see `_special`).
## The rest is the kernel's (`draw_one`): what is drawn moves after what was
## simulated, and the legs go by the distance covered. Nothing here feeds
## back into the simulation.
func _present(dt: float) -> void:
	if bus_walk:
		return
	# Only one who has stopped can be up on a deck, at play or on a seat: each
	# of those needs the party's leader (or a patient: himself) to be using a
	# building or watching, and a follower's state is the leader's (`_follow`).
	# So the three questions are not asked of the many who are walking.
	var stopped := state != S.WALK and state != S.LEAVE and state != S.FLEE
	var deck: Deck = _deck_now() if stopped and not hidden else null
	if deck != null:
		_present_deck(deck, dt)
		return
	if on_deck != null:
		# Down the stairs again: drawn back where the simulation has them.
		on_deck.release(self)
		on_deck = null
		_drawn = false
	if hidden:
		_drawn = false
		stride = 0.0
		return
	if age_group == "Child":
		var pit := _playing_at() if stopped else null
		if pit != null:
			_present_play(pit, dt)
			return
		if _at_play:
			# Back to the party at a walk.
			_at_play = false
			rejoin = true
	var bench := _sitting_at() if stopped else null
	if bench != null and _present_sit(bench, dt):
		return
	if _seat >= 0:
		# Up again and back to the party at a walk.
		_seat = -1
		_seat_at = null
		_sat = false
		_pose_set = false
		pose = Person.POSE_NONE
		rejoin = true
	if rejoin:
		var p := position
		var from := draw_pos
		var gap := Vector2(p.x - from.x, p.z - from.z)
		var g := gap.length()
		if not _drawn or g < 0.45 or g > 30.0:
			rejoin = false
		else:
			var step := minf(g, maxf(_speed * 1.45, 1.9 * scale_factor) * dt)
			var to := from + Vector3(gap.x, 0.0, gap.y) / g * step
			to.y = Game.map.ground_y(to.x, to.z)
			present_step(to, dt)
			return
	# A party that has stopped with nothing to look at turns to itself: where
	# its drawn members are, on average.
	var mx := 0.0
	var mz := 0.0
	var n := 0
	if state == S.PAUSE and party != null and party.members.size() > 1:
		for m in party.members:
			if is_instance_valid(m) and m._drawn:
				var at := m.draw_pos
				mx += at.x
				mz += at.z
				n += 1
		if n > 1:
			mx /= n
			mz /= n
	# The rest is sums on this guest's row: where they are drawn follows the
	# simulated place a moment behind, the legs go by the ground covered, and
	# one who stands, stands.
	var code: int = GuestDraw.kernel.draw_one(_gid, dt, GuestDraw.alpha, eye, FAR_REACH * FAR_REACH, mx, mz, n)
	if code & GuestDraw.CHOOSE_POSE != 0:
		_pose_chosen()
	if code & GuestDraw.ASK_PLACE != 0:
		Crowd.place(self)


## Whether the script still has this guest's drawing to do (`_present`): up
## on a deck, on a seat, at play or on the way back, or their party is where
## any of those may begin.
func _special() -> bool:
	if on_deck != null or _at_play or _seat >= 0 or rejoin:
		return true
	if emergency != "":
		return false
	var lead := service_leader()
	return is_instance_valid(lead) and lead._party_special()


## Whether this guest's party (he leads it) is somewhere its members may be
## drawn in places of their own: at a building with a deck, seats or a play
## area, or stopped at a Viewing Platform. `Party.sync` marks their rows
## SPECIAL when it becomes so.
func _party_special() -> bool:
	if emergency != "":
		return false
	if state == S.USE:
		var b := _goal_building
		if not is_instance_valid(b) or b.broken:
			return false
		if b.data.has("play"):
			return true
		if _use == "" and b.data.has("view") and not b.data.has("balloon"):
			return Deck.of(b) != null
		return not hidden and (_use if _use != "" else String(b.data.get("serves", ""))) == "rest" and not Building.seat_plan(b.type).is_empty()
	return state == S.PAUSE and is_instance_valid(_platform)


## Who they are, as the drawing needs it: after `setup`, and again if the
## profile, the size or the gait is changed afterward.
func sync_draw() -> void:
	if profile == null:
		return
	var l := look
	GuestDraw.set_f(_gid, GuestDraw.FRAME, profile.frame)
	GuestDraw.set_f(_gid, GuestDraw.SCALE, scale_factor)
	GuestDraw.set_f(_gid, GuestDraw.ZA, l.x | (l.y << 4) | (gait << 7))
	GuestDraw.set_f(_gid, GuestDraw.WA, l.z | (l.w << 3))
	GuestDraw.set_f(_gid, GuestDraw.VARIANT, variant)
	GuestDraw.set_f(_gid, GuestDraw.STRIDEK, _stride_k)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			sync_draw()
			GuestDraw.set_flag(_gid, GuestDraw.IN_PARK, true)
		NOTIFICATION_EXIT_TREE:
			GuestDraw.set_flag(_gid, GuestDraw.IN_PARK, false)
		NOTIFICATION_PREDELETE:
			GuestDraw.remove(_gid)


## How far the head turns on the neck to follow an animal (radians): the body
## turns for the rest.
const HEAD_TURN := 0.75
## Further off than this (meters) nobody turns to look.
const WATCH_REACH := 70.0


## They have just stopped (the kernel's CHOOSE_POSE): how the arms are held
## for this stop. (The turn to an animal in view and the head that follows it
## are the kernel's `stand`.)
func _pose_chosen() -> void:
	_stops += 1
	pose = Person.POSE_NONE if lie != 0.0 else _choose_pose()


## The pose for this stop, from who they are, what they are doing and a hash
## (never the global RNG): people with an animal in view point, shade their
## eyes or lift a camera, the rest stand easy in a few ways.
func _choose_pose() -> int:
	var h := hash(_n * 31 + _stops * 977)
	var pick: Array[int]
	if state == S.DOWN or emergency != "" or state == S.FLEE:
		return Person.POSE_NONE
	if _hurry:
		# Out in a storm: arms in, or a hand over the eyes.
		return [Person.POSE_FOLDED, Person.POSE_SHADE, Person.POSE_FOLDED][h % 3]
	if is_instance_valid(_eyed) and not _eyed.dead and state == S.PAUSE:
		match age_group:
			"Child":
				pick = [Person.POSE_POINT, Person.POSE_CHEER, Person.POSE_POINT, Person.POSE_NONE, Person.POSE_SHADE]
			"Senior":
				pick = [Person.POSE_BEHIND, Person.POSE_SHADE, Person.POSE_FOLDED, Person.POSE_POINT, Person.POSE_NONE, Person.POSE_HIPS]
			_:
				pick = [Person.POSE_CAMERA, Person.POSE_POINT, Person.POSE_SHADE, Person.POSE_HIPS, Person.POSE_FOLDED, Person.POSE_NONE, Person.POSE_CAMERA]
				if String(Person.TYPES[variant].get("extra", "")) == "camera":
					pick = [Person.POSE_CAMERA, Person.POSE_CAMERA, Person.POSE_POINT, Person.POSE_SHADE]
	else:
		match age_group:
			"Child":
				pick = [Person.POSE_NONE, Person.POSE_NONE, Person.POSE_HIPS]
			"Senior":
				pick = [Person.POSE_BEHIND, Person.POSE_NONE, Person.POSE_FOLDED, Person.POSE_HIPS]
			_:
				pick = [Person.POSE_NONE, Person.POSE_HIPS, Person.POSE_FOLDED, Person.POSE_NONE, Person.POSE_NONE]
	return pick[h % pick.size()]


## The building with seats this guest's party is resting at (null if none).
func _sitting_at() -> Building:
	var lead := service_leader()
	if not is_instance_valid(lead) or lead.state != S.USE or lead.hidden or emergency != "" or not is_instance_valid(lead._goal_building):
		return null
	var b := lead._goal_building
	if b.broken or (lead._use if lead._use != "" else String(b.data.get("serves", ""))) != "rest":
		return null
	return b if not Building.seat_plan(b.type).is_empty() else null


## Resting guests walk to a free seat and sit down (drawing only: the
## simulation keeps them on the path). False: no seat, they stand as before.
func _present_sit(b: Building, dt: float) -> bool:
	if _seat < 0 or _seat_at != b:
		_seat_at = b
		_seat = b.take_seat(self, SEAT_REACH)
		_sat = false
		if _seat < 0:
			_seat_at = null
			return false
	if not _drawn:
		draw_pos = position
		draw_yaw = facing
	var s := b.seat(_seat)
	var at: Vector3 = s[0]
	var gap := Vector2(at.x - draw_pos.x, at.z - draw_pos.z)
	var g := gap.length()
	if not _sat and g > 0.12:
		var step := minf(g, 1.9 * scale_factor * dt)
		var to := draw_pos + Vector3(gap.x, 0.0, gap.y) / g * step
		to.y = Game.map.ground_y(to.x, to.z)
		present_step(to, dt)
		return true
	_sat = true
	draw_pos = Vector3(at.x, at.y - Person.SIT_DROP * scale_factor, at.z)
	draw_yaw = lerp_angle(draw_yaw, float(s[1]), 1.0 - exp(-dt * 8.0))
	stride = move_toward(stride, 0.0, dt * 2.5)
	pose = Person.POSE_SIT
	head_k = 0.0
	head_yaw = 0.0
	return true


## The play area this guest's party is using right now (null if none).
func _playing_at() -> Building:
	var lead := service_leader()
	if not is_instance_valid(lead) or lead.state != S.USE or not is_instance_valid(lead._goal_building) or not lead._service_party.has(self):
		return null
	return lead._goal_building if lead._goal_building.data.has("play") else null


## A child at play is drawn inside the play area, off to another spot every
## few seconds. Drawing only: the simulation keeps the child with the party.
func _present_play(b: Building, dt: float) -> void:
	if not _drawn:
		draw_pos = position
		draw_yaw = facing
	_at_play = true
	var h := hash(Vector2i(_n % 100003, int(time_in_park / 3.5)))
	var reach := minf(b.size.x, b.size.y) * Game.CELL * 0.5 - 1.0
	var ang := float(h % 628) * 0.01
	var r := reach * sqrt(float((h / 628) % 100) / 100.0)
	var goal := b.center() + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
	var gap := Vector2(goal.x - draw_pos.x, goal.z - draw_pos.z)
	var g := gap.length()
	if g < 0.15:
		present_step(draw_pos, dt)
		return
	var step := minf(g, 2.3 * scale_factor * dt)
	var to := draw_pos + Vector3(gap.x, 0.0, gap.y) / g * step
	to.y = Game.map.ground_y(to.x, to.z)
	present_step(to, dt)


## Drawn at `to` (a short step from where they were drawn), walking the legs
## by the ground covered; standing, they turn to `face` if it is given.
func present_step(to: Vector3, dt: float, face := NAN) -> void:
	var dx := to.x - draw_pos.x
	var dz := to.z - draw_pos.z
	var dist := sqrt(dx * dx + dz * dz)
	draw_pos = to
	_drawn = true
	_push = Vector2.ZERO
	_pace = lerpf(_pace, dist / dt, 1.0 - exp(-dt * 8.0))
	var pace := _pace / scale_factor
	if pace < 0.1:
		stride = move_toward(stride, 0.0, dt * 2.5)
		if not is_nan(face):
			draw_yaw = lerp_angle(draw_yaw, face, 1.0 - exp(-dt * 5.0))
	else:
		stride = move_toward(stride, Gait.swing(pace) * _stride_k, dt * 2.5)
		head_k = 0.0
		if dist > 0.0005:
			draw_yaw = lerp_angle(draw_yaw, atan2(dx, dz), 1.0 - exp(-dt * 9.0))
	walk_yaw = draw_yaw
	_phase += dist * Gait.cadence(maxf(stride, 0.12), scale_factor)
	walk_phase = _phase


## The viewing deck this guest is up on: the tower or dome the party is using,
## or the Viewing Platform beside the path cell where it stopped to watch.
func _deck_now() -> Deck:
	if emergency != "" or dead:
		return null
	var lead := party.leader if is_follower() else self
	if lead.emergency != "":
		return null
	if lead.state == S.USE:
		var b := lead._goal_building
		if lead._use == "" and is_instance_valid(b) and not b.broken and b.data.has("view") and not b.data.has("balloon"):
			return Deck.of(b)
	elif lead.state == S.PAUSE and is_instance_valid(lead._platform):
		return Deck.of(lead._platform)
	return null


## Drawn on the way to a viewing deck and on it: up the stairs (or down into
## the tunnel and along it) one behind the other, across to a place at the
## rail, now and then on to another, and back the same way in time to be at
## the foot when the party leaves. Like `_present`, nothing here feeds back:
## the times are the simulation's (`_deck_walk`, the leader's `_wait`).
func _present_deck(deck: Deck, dt: float) -> void:
	var lead := party.leader if is_follower() else self
	if on_deck != deck:
		if on_deck != null:
			on_deck.release(self)
		on_deck = deck
		_deck_spot = deck.claim(self)
		_deck_n = _n % 9973
		_deck_t = 5.0 + float(_deck_n % 70) * 0.1
		_deck_el = 0.0
		_deck_yaw = deck.look(_deck_spot)
		if deck.kind == "platform":
			_deck_t = 0.0
		if not _drawn:
			draw_pos = position
			draw_yaw = facing
		_drawn = true
	_deck_el += dt
	var way: Way = deck.way if deck.kind == "platform" else Deck.way_of(lead._goal_building)
	var size := 1
	var place := 0
	if party != null:
		size = party.members.size()
		place = maxi(0, party.members.find(self))
	var lags := WAY_LAG * (size - 1)
	var walk := maxf(0.1, lead._deck_walk - lags)        # one person's time on the way
	var up := _deck_el - WAY_LAG * place                 # seconds since this one set off
	var left := lead._wait - WAY_LAG * (size - 1 - place)    # seconds until this one is down
	var goal := Vector3.ZERO
	var on_way := false
	var leaving := false
	if way != null and lead._deck_walk > 0.0 and left < walk:
		on_way = true
		leaving = true
		goal = way.at(way.length * clampf(left / walk, 0.0, 1.0))
	elif way != null and lead._deck_walk > 0.0 and up < walk:
		on_way = true
		goal = way.at(way.length * clampf(up / walk, 0.0, 1.0))
	else:
		leaving = left < walk + (1.2 if deck.kind == "platform" else 3.0)
		goal = deck.entry() if leaving else deck.spot(_deck_spot, _deck_n)
		goal.y = deck.floor_y()
	if on_way:
		pass
	elif deck.kind == "platform":
		# Too small to stroll on: they turn to the nearest animal instead.
		_deck_t -= dt
		if _deck_t <= 0.0:
			_deck_t = 1.5
			var nearest := VIEW_RANGE * 2.0
			for d in Game.dinosaurs:
				var off := d.position - draw_pos
				if not d.dead and off.length() < nearest:
					nearest = off.length()
					_deck_yaw = atan2(off.x, off.z)
	elif not leaving:
		_deck_t -= dt
		if _deck_t <= 0.0:
			# A look from somewhere else along the rail.
			_deck_n += 131
			_deck_t = 7.0 + float(_deck_n % 80) * 0.1
			if _deck_n % 3 != 0:
				_deck_spot = deck.move(self, _deck_n)
				_deck_yaw = deck.look(_deck_spot)
	# The step toward it, the legs and the turn are sums on the row
	# (`guests.deck`). One who stands at the rail turns to look out.
	GuestDraw.kernel.deck_step(_gid, dt, goal, 1 if on_way else 0, NAN if leaving or on_way else _deck_yaw, 0.86 if age_group == "Senior" else 1.0)


# --- Following ---------------------------------------------------------------

## One follower's tick, by hand (tests): keeps a step behind the leader and
## copies what they are doing. In the game the copying is done when either
## changes (`Party.sync`, `_mirror`) and the walking by the kernel's `step`
## for all followers: beside the leader, in a place that turns with the way
## the leader is heading (which comes round gradually), not with the route's
## square corners.
func _follow(dt: float) -> void:
	party.sync()
	GuestDraw.kernel.follow_one(_gid, dt)


## A follower does what the leader does.
func _mirror(lead: Visitor) -> void:
	var s := lead.state
	var act := lead.activity
	var hide := lead.hidden
	if s == S.USE and is_instance_valid(lead._goal_building) and Interior.has_room(lead._goal_building) and not lead._service_party.has(self):
		hide = false
		s = S.PAUSE
		act = ""
	if lead.emergency != "" and not hide:
		# The leader is down (or being helped along): the party stays by them.
		s = S.PAUSE
		act = ""
	state = s
	activity = act
	hidden = hide


## Takes over the party after `old` (the leader) has gone.
func take_lead(old: Visitor) -> void:
	hidden = false
	_clear_route()
	_goal_building = null
	if old.state == S.LEAVE or old.state == S.FLEE:
		state = old.state
		if not _route_out():
			_exit_park()
	else:
		state = S.WALK
		_first_pick = false
		_choose_destination()


# --- Thinking ----------------------------------------------------------------

## Five numbers per animal in the order of the ANIMALS point list. The
## native row supplies illness, diet and death, and receives the weighted
## looks. Game rules such as a newborn's buzz have just one implementation.
static func _prepare_views() -> void:
	if views_ready:
		return
	_views.resize(_animals.size() * 5)
	for j in _animals.size():
		var i := j * 5
		var d: Dinosaur = Game.live(_animals[j])
		if d == null or d.row < 0 or d.in_hidden_pen():
			_views[i] = -1
			continue
		_views[i] = d.row
		_views[i + 1] = 0.0 if d.dead else d.wow()
		_views[i + 2] = d.showing()
		_views[i + 3] = d.sight_height()
		var show := SHOWS.find(d.spectacle())
		assert(show >= 0 and show < 8, "Spectacle missing from Visitor.SHOWS")
		var flags := maxi(0, show) << 4
		if d.comfort < Dinosaur.UNHAPPY:
			flags |= UNHAPPY_SEEN
		if d.dead and d.cause_of_death.begins_with("killed by"):
			flags |= KILLED
		_views[i + 4] = flags
	views_ready = true


## Leave the words, species histories and one-off memories with the guest.
## A learner's cap changes as each new species is seen, so keep event order.
func _view_animals(eye: Vector3, view_range: float, tdt: float) -> float:
	_prepare_views()
	var ignore := (DEAD_SEEN if _saw_dead else 0) | (SICK_SEEN if _saw_sick else 0) | (KILLED if taste == "thrill" else 0)
	var view := GuestDraw.kernel.observe(_views, eye, eye + EYE, view_range, NEAR_SLACK, tdt,
			Taste.diet(taste, true), Taste.diet(taste, false), ignore, _hid_t, _clear_t, HIDDEN_SIGHT, Taste.KILL_SIGHT)
	_hid_t = view[2]
	_clear_t = view[3]
	Game.map.sight_asked += int(view[4])
	for i in range(5, view.size(), 2):
		var code := int(view[i + 1])
		if code & DEAD_SEEN:
			_saw_dead = true
			thoughts["dead_dino"] = true
		if code & SICK_SEEN:
			_saw_sick = true
			thoughts["sick_dino"] = true
		if code & SEEN:
			var d: Dinosaur = _animals[int(view[i])]
			var seen := float(_seen.get(d.species, 0.0)) + tdt
			_seen[d.species] = seen
			if seen > 5.0 and not thoughts.has("saw:" + d.species):
				thoughts["saw:" + d.species] = true
				if taste == "learner":
					excitement = minf(excitement_cap(), excitement + Taste.NEW_SPECIES * _thrill)
			if code >> 4:
				var what: String = SHOWS[code >> 4]
				thoughts["saw_" + what] = true
				_moment(d, what)
			if code & UNHAPPY_SEEN:
				thoughts["unhappy_dino"] = true
	_eyed = _animals[int(view[1])] if view[1] >= 0.0 else null
	return view[0]


func _think(tdt: float) -> void:
	if not in_sim:
		look_about()
	var map := Game.map
	# (Where they are is a read of the row: once.)
	var pos := position
	var storming := Game.events != null and Game.events.is_stormy()
	_hurry = storming and state != S.FLEE and emergency == ""
	# Overnight guests come down to breakfast keen to see more.
	if Game.day != _last_day:
		_last_day = Game.day
		if staying:
			excitement *= 0.7
	Medical.guest_seconds += tdt
	if emergency != "":
		_update_happiness()
		return
	if not hidden and state != S.RIDE:
		# How far from the gate they came in by (the middle of its cell).
		var gc := came_in if map.in_bounds(came_in) else map.entrance_cell
		var gx := pos.x - (gc.x + 0.5) * Game.CELL
		var gz := pos.z - (gc.y + 0.5) * Game.CELL
		if gx * gx + gz * gz > reach * reach:
			reach = sqrt(gx * gx + gz * gz)
		_roll_emergency(tdt)
		if emergency != "":
			return
	var follower := is_follower()
	if follower:
		# The leader decides where to go; they only know what the leader knows.
		var lead := party.leader
		_no_food = lead._no_food
		_no_drink = lead._no_drink
		_no_restroom = lead._no_restroom
		_no_seat = lead._no_seat
	if state != S.FLEE and state != S.RIDE and not hidden and not follower:
		var threat: Dinosaur = null if _loose.is_empty() else _nearest_loose_carnivore(28.0)
		var seen := threat != null or (Game.titan != null and Game.titan.scares(pos))
		# Panic spreads (Crowd): people running set off those who saw nothing,
		# except beside a guard.
		var caught := -1 if seen else Crowd.spooked(pos)
		var guarded := (seen or caught >= 0) and Game.staff != null and Game.staff.guard_near(pos, Guard.CALM)
		if seen or (caught >= 0 and not guarded):
			# Beside a security guard they keep their heads (Guard).
			fear = maxf(fear, (Guard.FEAR if guarded else 1.0) * (1.0 if seen else Crowd.PANIC_FEAR))
			thoughts["escape"] = true
			Crowd.alarm(pos, caught + 1)
			if guarded:
				thoughts["guard_help"] = true
				Game.staff.note_calmed(pos)
			# A bad fright can bring on a collapse a few seconds later.
			if seen and not _fright_rolled:
				_fright_rolled = true
				if not guarded and rng.randf() < Medical.FRIGHT_CHANCE:
					_fright_t = rng.randf_range(3.0, 10.0)
			_leave_queue()
			state = S.FLEE
			_goal_building = null
			if not _route_out():
				_exit_park()
				return
	# Up a tower or in a dome they see from there, further and better.
	var eye := pos
	var view_range := VIEW_RANGE
	var view_bonus := 0.0
	var at: Building = party.leader._goal_building if follower else _goal_building
	if state == S.USE and is_instance_valid(at) and at.data.has("view"):
		var lead := party.leader if follower else self
		var e := at.view_eye()
		# Not from the stairs or the tunnel on the way there and back.
		# (A balloon has no walk, and its riders no service_duration.)
		if e != Vector3.INF and (lead._deck_walk <= 0.0 or (lead._wait >= lead._deck_walk and lead.service_duration - lead._wait >= lead._deck_walk)):
			eye = e
			view_range = float(at.data["view"]["range"])
			view_bonus = float(at.data["view"]["bonus"])
	if (state != S.FLEE and not hidden) or state == S.RIDE or view_bonus > 0.0:
		var gain := _view_animals(eye, view_range, tdt)
		# Mostly peering through trees at animals that were near enough to enjoy.
		if _hid_t > 8.0 and _hid_t > _clear_t:
			thoughts["hidden_dino"] = true
		else:
			thoughts.erase("hidden_dino")
		if gain > 0.0:
			var bonus := 2.0 if state == S.RIDE else map.viewing_bonus(map.world_to_cell(pos))
			if view_bonus > 0.0:
				bonus = view_bonus
			elif bonus > 1.0 and state != S.RIDE:
				thoughts["platform"] = true
			var cap := excitement_cap()
			excitement = minf(cap, excitement + gain * 0.012 * bonus * _thrill * tdt * maxf(0.0, 1.0 - excitement / cap))
	if not follower:
		_look_for_show(tdt)
	if not hidden and state != S.RIDE:
		var c := map.world_to_cell(pos)
		# Litter: what's underfoot shapes their view of the park's upkeep.
		var here := map.litter_near(c)
		# (Rates given per half second, the usual step.)
		var steps := tdt / 0.5
		var ease_k := 1.0 - pow(0.96, steps)
		dirt = lerpf(dirt, minf(1.0, here), ease_k)
		if here > 0.6:
			_dirty_t += tdt
			if _dirty_t > 8.0:
				thoughts["dirty"] = true
		elif dirt < 0.1:
			thoughts.erase("dirty")
		if Game.staff != null and rng.randf() < 0.006 * steps * Game.staff.litter_pressure:
			map.add_litter(c, 0.15)
		_scenery_t -= tdt
		if _scenery_t <= 0.0:
			_scenery_t = 2.0
			_notice_scenery()
		# Wild goats and pigs, only those near this guest: a few are a
		# pleasant sight, a herd round his feet is not.
		_wild_t -= tdt
		if _wild_t <= 0.0 and Game.livestock != null:
			_wild_t = 2.0
			notice_wild(Game.livestock.wild_near(pos, Game.WILD_NEAR))
			# A security guard on his round nearby (Guard.SEEN).
			if not thoughts.has("saw_guard") and Game.staff != null and Game.staff.guard_near(pos, Guard.SEEN):
				thoughts["saw_guard"] = true
		# Scenery: long grass by the path; a garden nobody tends.
		if Game.staff != null:
			scruff = lerpf(scruff, Game.staff.grounds.untidy_at(c), ease_k)
			if scruff > 0.45:
				thoughts["overgrown"] = true
			elif scruff < 0.1:
				thoughts.erase("overgrown")
	if storming and state != S.RIDE and not hidden and on_deck == null and not _sheltered():
		# A severe storm soaks them through in half the time an ordinary one takes.
		_soaked += tdt * Game.events.storm / 0.7
		if _soaked > 15.0:
			thoughts["storm"] = true
	# Every need that costs happiness leaves a comment saying why: nothing to
	# be had at all, or (when they were on their way to one) too far to walk.
	# ("Too far" waits until the need is really biting: a guest who got a bit
	# hungry on the safari and then ate has nothing to complain about.)
	# (Someone already on the way to it, or being served, only minds if it
	# truly got too much.)
	var seeing := _party_plan()
	if hunger > (0.78 if _no_food else (0.9 if not (PLAN_SERVES["hunger"] as Array).has(seeing) else 0.99)):
		_gripe_need("no_food" if _no_food else "far_food", "food")
	if thirst > (0.78 if _no_drink else (0.9 if not (PLAN_SERVES["thirst"] as Array).has(seeing) else 0.99)):
		_gripe_need("no_drink" if _no_drink else "far_drink", "drink")
	if bladder > (0.78 if _no_restroom else (0.9 if not (PLAN_SERVES["bladder"] as Array).has(seeing) else 0.99)):
		_gripe_need("no_restroom" if _no_restroom else "far_restroom", "restroom")
	if energy < (0.2 if _no_seat else 0.08):
		_gripe_need("no_seat" if _no_seat else "far_seat", "seat")
	# A pressing need interrupts any walk (a stroll, or a trip to an exhibit or
	# an attraction), unless they are already on their way to see to it: people
	# stop at the restaurant they are passing rather than cross the park first.
	if taste != "" and time_in_park > max_time * 0.5:
		_taste_verdict()
	_update_happiness()
	if follower:
		return
	_need_t -= tdt
	# Waiting at a bus stop counts too: they step out of the queue to the
	# restroom or the drinks stand rather than stand there in need. Then they
	# carry on to where they were going (`_resume`), by bus again if it pays.
	if (state == S.WALK or state == S.WAIT_BUS) and _need_t <= 0.0:
		var pressing := _pressing_need()
		if pressing != "" and not (PLAN_SERVES[pressing] as Array).has(plan):
			_need_t = 8.0
			var was_use := _use
			var was_plan := plan
			var was_state := state
			var back := {}
			if RESUME_PLANS.has(plan):
				back = {"cell": _bus.get("goal", _goal_cell), "plan": plan, "b": _goal_building, "use": _use}
			if _seek_needs():
				_resume = back
				if was_state == S.WAIT_BUS:
					state = S.WALK
			else:
				_use = was_use
				plan = was_plan
				if was_state == S.WAIT_BUS and _bus.is_empty():
					state = S.WALK
					_choose_destination()
				elif state == S.WALK and _route_n() == 0:
					_choose_destination()
	# Passing a stand, a shop or somewhere to sit: a need sees to itself on
	# the way (to a bus stop too), and now and then something takes his fancy.
	if state == S.WALK and not _hurry and on_deck == null:
		_passing(tdt)
	if state == S.WALK or state == S.PAUSE:
		if Game.closed and not staying:
			_sent_home()
			return
		if not staying and not _considered_resort and time_in_park > max_time * 0.7:
			_consider_resort()
			if staying:
				return
		var worn_out := _need("energy") <= 0.02 and time_in_park > 60.0
		if time_in_park > max_time or worn_out or (happiness < 0.15 and time_in_park > 60.0):
			_leave()


## `wild` goats and pigs are near him just now (looked at every two seconds).
func notice_wild(wild: int) -> void:
	pests = lerpf(pests, 1.0 if wild >= Game.WILD_MANY else 0.0, 0.2)
	if pests > 0.45:
		thoughts["wild_pests"] = true
		thoughts.erase("saw_wild")
	elif pests < 0.1:
		thoughts.erase("wild_pests")
		if wild >= 1 and wild <= Game.WILD_FEW:
			thoughts["saw_wild"] = true


func _update_happiness() -> void:
	var e := minf(excitement, 1.0)
	var k := GuestDraw.kernel
	var th := thoughts
	var dinos := Game.DINO_HAPPINESS * e
	var needs := maxf(0.0, k.get_f(_gid, GuestDraw.HUNGER) - 0.7) + maxf(0.0, k.get_f(_gid, GuestDraw.THIRST) - 0.7) + maxf(0.0, k.get_f(_gid, GuestDraw.BLADDER) - 0.7) + maxf(0.0, 0.25 - k.get_f(_gid, GuestDraw.ENERGY))
	# (His taste: what amenities and scenery are worth to him, Taste.)
	var room := Game.AMENITY_HAPPINESS + (Taste.FAMILY_AMENITY_ROOM if taste == "family" else 0.0)
	var amenities := minf(room, amenity * Taste.amenity(taste) + Game.scenery_gain(_scenery.size()) * Taste.scenery(taste)) + play - needs * Game.NEEDS_PENALTY + (Game.OWNER_HAPPINESS if met_owner else 0.0)
	# Shops, rides and the hotel: a price he would not pay, or one well over
	# fair, nicks the score a little. It does not sink it.
	var value := Game.purchase_value(_gripes.size())
	if time_in_park > 45.0:
		# The ticket he already paid. A good visit keeps its value against a
		# fair ticket when the price rises. Only a price well above what the
		# visit gave him takes a little more off.
		var ticket: float = float(spent["Ticket"]) if spent.has("Ticket") else float(Game.ticket_for(age_group))
		var worth := Game.felt_worth(e, rode_tour)
		value += Game.ticket_value(e, rode_tour, ticket)
		# "Great value" means he paid less than the visit felt worth. The
		# score above does not rise just because his ticket was discounted.
		var gap := (worth - ticket) / (Game.FEE_ANCHOR * Game.VALUE_SCALE)
		if ticket > worth * Game.VALUE_OVER:
			th["expensive"] = true
			th.erase("value")
		elif gap >= 0.08 and e > 0.5:
			th["value"] = true
			th.erase("expensive")
		else:
			th.erase("expensive")
			th.erase("value")
	if th.has("sent_home"):
		value -= Game.CLOSED_PENALTY
	if th.has("launch_flop"):
		value -= Game.LAUNCH_FLOP_PENALTY
	var safety := (Game.GUARD_HAPPINESS if th.has("saw_guard") else 0.0) - (Game.ROWDY_PENALTY if th.has("rowdy_guest") else 0.0) - fear * 0.8 - (Game.DEAD_DINO_PENALTY if _saw_dead else 0.0) - (Game.SICK_DINO_PENALTY if _saw_sick else 0.0) \
		- (Game.NO_HELP_PENALTY if _no_help else 0.0) - (Game.NO_MEDIC_PENALTY if _saw_no_help else 0.0)
	var weather := -Game.STORM_PENALTY * minf(1.0, _soaked / 15.0)
	var crowd := -clampf((Game.crowding - Game.CROWD_START) * 0.06, 0.0, Game.CROWD_PENALTY)
	if crowd < -0.03:
		th["crowded"] = true
	var clean := -Game.LITTER_PENALTY * clampf(dirt * 1.5, 0.0, 1.0)
	# Scenery (landscapers): overgrown verges, a neglected garden.
	var scene := (-Game.GRASS_PENALTY * clampf(scruff * 1.25, 0.0, 1.0) - (Game.GARDEN_PENALTY if th.has("neglected_garden") else 0.0) \
		- Game.WILD_PENALTY * clampf(pests * 1.25, 0.0, 1.0)) * Taste.untidy(taste) + (Game.WILD_HAPPINESS * Taste.scenery(taste) if th.has("saw_wild") else 0.0)
	var into := parts
	into[&"Dinosaurs"] = dinos
	into[&"Amenities"] = amenities
	into[&"Value"] = value
	into[&"Safety"] = safety
	into[&"Weather"] = weather
	into[&"Crowding"] = crowd
	into[&"Cleanliness"] = clean
	into[&"Scenery"] = scene
	# (Summed in the order the parts are kept in, and any part another script
	# has put there with them.)
	var total := Game.BASE_HAPPINESS
	if into.size() == 8:
		total += dinos
		total += amenities
		total += value
		total += safety
		total += weather
		total += crowd
		total += clean
		total += scene
	else:
		for key: Variant in into:
			total += float(into[key])
	happiness = clampf(total, 0.0, 1.0)


## How excited dinosaurs can make this guest (museums and tours add on top).
## One species, however many animals, only goes so far: the ceiling rises
## with each further species they have watched, and is reached at four.
func excitement_cap() -> float:
	return 1.2 * clampf(0.55 + 0.15 * (species_seen().size() - 1), 0.55, 1.0) * (Taste.KILL_CAP if _upset else 1.0)


func _sheltered() -> bool:
	if not in_sim:
		look_about()
	var at := position
	for j in GuestDraw.kernel.near(GuestDraw.SHELTERS, at, 22.0 + NEAR_SLACK):
		var b: Variant = _shelters[j]
		if is_instance_valid(b) and at.distance_to((b as Building).center()) < 22.0:
			return true
	return false


func _nearest_loose_carnivore(radius: float) -> Dinosaur:
	if not in_sim:
		look_about()
	if _loose.is_empty():
		return null
	var at := position
	for dv: Variant in _loose:
		if not is_instance_valid(dv):
			continue
		var d: Dinosaur = dv
		if not d.dead and d.loose and d.is_carnivore() and d.state != Dinosaur.State.SLEEP and not d.carried and at.distance_to(d.position) < radius:
			return d
	return null


## A need that went unmet: the thought, and (the first time) a mark on the
## map where it came to that (the Unmet needs overlay, ParkSim.need_marks).
func _gripe_need(key: String, kind: String) -> void:
	if not thoughts.has(key):
		ParkSim.mark_need(position, kind)
	thoughts[key] = true


# --- On the way --------------------------------------------------------------

## What a guest walking by may step into (Matt, 2026-12-13): a guest with a
## need stops at a place he passes that sees to it, whatever he was on his
## way to, and now and then one stops on a whim (an impulse) at a food or
## drinks stand, a restaurant or the souvenir shop. Then he carries on to
## where he was going (`_resume`, `_carry_on`). All figures are ours.
const PASS_SERVES: Array[String] = ["hunger", "thirst", "meal", "bladder", "souvenir", "rest"]
const PASS_REACH := 12.0      # meters from a building's middle that count as passing it
## A need this strong takes him into a place he passes, well below what sends
## him looking for one (`URGENT`, and 0.3 for a seat); weaker ones may too (below).
const PASS_NEED := {"hunger": 0.45, "thirst": 0.4, "bladder": 0.3}
const PASS_TIRED := 0.4
## An impulse: [the chance as he passes one, what the need (food, drink) or
## his excitement (the souvenir shop) adds at 1, the least need or excitement
## for any chance at all].
const IMPULSE := {"hunger": [0.05, 0.3, 0.15], "thirst": [0.05, 0.3, 0.15], "meal": [0.03, 0.2, 0.25], "souvenir": [0.06, 0.15, 0.3]}
const IMPULSE_FAMILY := 1.5   # a party of family visitors stops this much more often
const IMPULSE_GAP := 60.0     # game-seconds between one impulse stop and the next
## Money a head the party keeps back from a whim, for its needs later.
const IMPULSE_KEEP := 50
const PASS_AGAIN := 90.0      # game-seconds before passing one place is a roll again
const PASS_NEED_AGAIN := 20.0 # ...or a look at whether a need takes him in
## Only a door this many path cells' walk away is on his way (a building
## between two paths may have its door on the other one).
const PASS_CELLS := 12
## Already on his way to see to a need: only a strong one takes him in
## somewhere else on the way.
const PASS_NEED_ON_TRIP := {"hunger": 0.55, "thirst": 0.5, "bladder": 0.5}
## Seeing to needs on the way (Matt, 2026-12-13: "Food and restrooms should
## rarely be a destination unless the need is urgent and the need shouldn't be
## urgent if they've passed up many opportunities for food/restroom/drinks
## along their routes", and not "stop at every restroom/food/drink stop"):
## a need is a destination only once it is `URGENT` (`_seek_needs`, and it
## interrupts what he is doing, `_pressing_need`). Before that he steps into a
## place he passes that sees to it when the need is over `PASS_NEED`, lowered
## by `PASS_UP_EASE` for each such place he has passed up since (at most
## `PASS_UP_MOST`), or, over `NEED_FLOOR`, when it would turn urgent before the
## next such place on the rest of his way (`_next_chance`; past the end of his
## way he cannot tell, so the end and `NEED_LINGER` there count as the next,
## and on his way to a bus stop the wait and the ride as well). Figures ours.
const URGENT := {"hunger": 0.65, "thirst": 0.62, "bladder": 0.62}
const NEED_RATE := {"hunger": 1.0 / 220.0, "thirst": 1.0 / 200.0, "bladder": 1.0 / 200.0}   # a second, on foot (GuestDraw)
const NEED_FLOOR := {"hunger": 0.3, "thirst": 0.25, "bladder": 0.2}
const NEED_LINGER := 45.0
const PASS_UP_EASE := 0.04
const PASS_UP_MOST := 4
const ABOARD_NEEDS := 0.35   # needs grow at this share of the rate aboard (GuestDraw)
const PASS_TIRED_ON_TRIP := 0.3
const NEED_PLANS: Array[String] = ["hunger", "thirst", "meal", "bladder", "rest", "room", "first_aid"]
## Plans worth going back to after a stop on the way.
const RESUME_PLANS: Array[String] = ["exhibit", "stroll", "souvenir", "museum", "view", "tour", "play"]

var _passed := {}             # building instance id -> game time he last rolled for it
var _passed_need := {}        # ...or last looked at it for a need: [game time, the need it took him in for or ""]
var _passed_up := {}          # need -> {building id: true}, the places that see to it he has passed up since it was last low
var _impulse_t := 0.0
## Where he was going when he stepped in somewhere: {"cell", "plan", "b", "use"}.
var _resume := {}
var impulse_stops := 0        # (tests and figures)
var need_stops := 0


func _passing(tdt: float) -> void:
	_impulse_t -= tdt
	if not in_sim:
		look_about()
	var near := GuestDraw.kernel.near(GuestDraw.SHOPS, position, PASS_REACH)
	if near.is_empty():
		return
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	var trip := NEED_PLANS.has(plan)
	var to_bus := not _bus.is_empty()   # on his way to a stop: needs only, no whims
	for j in near:
		var bv: Variant = _shops[j]
		if not is_instance_valid(bv):
			continue
		var b: Building = bv
		if b == _goal_building or b.broken:
			continue
		var serves := String(b.data.get("serves", ""))
		var id := b.get_instance_id()
		var looked: Array = _passed_need.get(id, [])
		if looked.is_empty() or now - float(looked[0]) >= PASS_NEED_AGAIN or now < float(looked[0]):
			var need := _pass_need(b, serves, trip)
			_passed_need[id] = [now, need]
			if need != "":
				if not (PLAN_SERVES[need] as Array).has(plan) and _accepts_price(b) and _stop_at(b):
					need_stops += 1
					return
				continue
		elif String(looked[1]) != "" and _need(String(looked[1])) > float(NEED_FLOOR.get(String(looked[1]), 0.0)):
			continue   # it took him in a moment ago (and he could not go): not a whim now either
		if trip or to_bus or _impulse_t > 0.0 or not IMPULSE.has(serves):
			continue
		if _passed.has(id) and now - float(_passed[id]) < PASS_AGAIN:
			continue
		_passed[id] = now
		var odds := _impulse_odds(b, serves)
		if odds > 0.0 and rng.randf() < odds:
			_impulse_t = IMPULSE_GAP
			if _stop_at(b):
				impulse_stops += 1
				return


## The need `b`, a place he passes, would see to that is strong enough for
## him (his party) to step in, or "". `trip`: already on his way to see to one.
func _pass_need(b: Building, serves: String, trip := false) -> String:
	match serves:
		"hunger":
			return "hunger" if _takes(b, "hunger", trip) else ""
		"thirst":
			return "thirst" if _takes(b, "thirst", trip) else ""
		"meal":
			if _takes(b, "hunger", trip):
				return "hunger"
			if _takes(b, "thirst", trip):
				return "thirst"
			# A meal is a sit-down too: a tired guest with some appetite stops
			# for one (since meals stopped being a destination before hunger is
			# urgent, guests were wearing out: 107 to 181 left worn out on the
			# showcase in three days).
			var tired := _need("energy") < (PASS_TIRED_ON_TRIP if trip else PASS_TIRED)
			return "energy" if tired and _need("hunger") > float(NEED_FLOOR["hunger"]) else ""
		"bladder":
			return "bladder" if _takes(b, "bladder", trip) else ""
		"rest":
			return "energy" if _need("energy") < (PASS_TIRED_ON_TRIP if trip else PASS_TIRED) else ""
	return ""


## Whether `need` takes him into `b` as he passes it (see `URGENT`); if not,
## and the need is there at all, he has passed one up.
func _takes(b: Building, need: String, trip: bool) -> bool:
	var x := _need(need)
	if trip:
		return x > float(PASS_NEED_ON_TRIP[need])
	if x <= float(NEED_FLOOR[need]):
		_passed_up.erase(need)
		return false
	# Each place counts once, however long he lingers in sight of it.
	var up: Dictionary = _passed_up.get(need, {})
	if x > float(PASS_NEED[need]) - PASS_UP_EASE * mini(up.size(), PASS_UP_MOST):
		return true
	var soon := (float(URGENT[need]) - x) / float(NEED_RATE[need])
	if _next_chance(need, b) > soon:
		return true
	up[b.get_instance_id()] = true
	_passed_up[need] = up
	return false


## Seconds until his next chance to see to `need` after `skip`: the next place
## on his way that sees to it at a price he would pay; with none, the whole way
## and `NEED_LINGER` at its end, and on his way to a bus stop the wait and the
## ride (where the need grows at `ABOARD_NEEDS`) before that.
func _next_chance(need: String, skip: Building) -> float:
	var on_way := _chance_on_way(need, skip)
	if on_way.x >= 0.0:
		return on_way.x
	var t := on_way.y + NEED_LINGER
	if not _bus.is_empty():
		var wait := float(_bus.get("wait", 0.0))
		t += wait + maxf(0.0, float(_bus.get("est", 0.0)) - wait) * ABOARD_NEEDS
	return t


## Seconds on foot to the first place along the rest of his way (not `skip`)
## that sees to `need` at a price he would pay, -1 with none (x), and the
## seconds the whole way takes (y).
func _chance_on_way(need: String, skip: Building) -> Vector2:
	var serves: Array = PLAN_SERVES[need]
	var pts := _route
	var m := 0.0
	var at := position
	for k in pts.size():
		var p := pts[k]
		m += Vector2(p.x - at.x, p.z - at.z).length()
		at = p
		# Every third point is close enough: PASS_REACH covers several cells.
		if k % 3 != 2 and k != pts.size() - 1:
			continue
		for j in GuestDraw.kernel.near(GuestDraw.SHOPS, p, PASS_REACH):
			var ov: Variant = _shops[j]
			if not is_instance_valid(ov):
				continue
			var o: Building = ov
			if o != skip and not o.broken and serves.has(String(o.data.get("serves", ""))) and _accepts_price(o):
				return Vector2(m / _speed, -1.0)
	return Vector2(-1.0, m / _speed)


## How likely he is to step in on a whim: more the hungrier or thirstier
## (or more excited, at the souvenir shop), more for families, never what he
## would not pay or cannot afford, less with little time left.
func _impulse_odds(b: Building, serves: String) -> float:
	var k: Array = IMPULSE[serves]
	var x := 0.0
	match serves:
		"hunger", "meal":
			x = _need("hunger")
		"thirst":
			x = _need("thirst")
		"souvenir":
			if _bought_souvenir:
				return 0.0
			x = minf(excitement, 1.0)
	if x < float(k[2]):
		return 0.0
	var odds := (float(k[0]) + float(k[1]) * x) * (1.0 + (IMPULSE_FAMILY - 1.0) * float(_leans()["family"]))
	if b.price > 0:
		var heads := party_size() if serves == "meal" else 1
		if b.price > price_limit(b) or b.price * heads + IMPULSE_KEEP * party_size() > cash:
			return 0.0
	if time_left() < Game.DAY_LENGTH * 0.1:
		odds *= 0.5
	return odds


## Steps in at `b` on the way, keeping where he was going.
func _stop_at(b: Building) -> bool:
	var back := {}
	if RESUME_PLANS.has(plan):
		# On his way to a stop, the route ends there: the trip's goal is further.
		var goal: Vector2i = _bus.get("goal", _goal_cell)
		back = {"cell": goal, "plan": plan, "b": _goal_building, "use": _use}
	var map := Game.map
	var cells := map.access_cells(b, "visitor")
	if cells.is_empty():
		return false
	var c := cells[0]
	var d := position.distance_squared_to(map.cell_center(c))
	for o in cells:
		var od := position.distance_squared_to(map.cell_center(o))
		if od < d:
			d = od
			c = o
	# Its door must be on his way, not round on another path.
	var steps := _walk_len(map.world_to_cell(position), c)
	if steps < 0 or steps > PASS_CELLS or not _route_to_cell(c):
		return false
	_goal_building = b
	_use = ""
	plan = String(b.data.get("serves", ""))
	_resume = back
	return true


## Back on the way to where he was going before a stop, if it is still there.
func _carry_on() -> bool:
	if _resume.is_empty():
		return false
	var back := _resume
	_resume = {}
	var gb: Object = Game.live(back["b"])
	if gb != null:
		var b := gb as Building
		if b.broken or _played.has(b.type) or not _go_to(b):
			return false
		_use = String(back["use"])
		plan = String(back["plan"])
		return true
	var c: Vector2i = back["cell"]
	if c == ParkMap.NO_CELL or not _route_to_cell(c):
		return false
	plan = String(back["plan"])
	return true


# --- Taste -------------------------------------------------------------------

## The share of his party (himself, alone) with each taste: what the leader
## goes by when choosing where the party goes. All 0 for guests with none.
func _leans() -> Dictionary:
	var out := {"thrill": 0.0, "nature": 0.0, "family": 0.0, "learner": 0.0}
	if party == null or party.members.size() <= 1:
		if out.has(taste):
			out[taste] = 1.0
		return out
	var n := 0
	for m in party.members:
		if is_instance_valid(m) and not m.dead:
			n += 1
			if out.has(m.taste):
				out[m.taste] = float(out[m.taste]) + 1.0
	for t: String in out:
		out[t] = float(out[t]) / maxf(1.0, n)
	return out


## What an exhibit's animal adds to its score (`_exhibit_spot`), at a whole
## party of the taste: a carnivore for thrill-seekers, a herbivore for nature
## lovers, a hatchling for families, a species not yet seen for learners (on
## top of what it is to anyone).
const EXHIBIT_PULL := {"thrill": 0.2, "nature": 0.2, "family": 0.25, "learner": 0.5}
## What is about a place pulls the party there a little (Matt, 2026-12-13:
## different attractions draw different guests to different parts of the
## park, a slight effect): for each animal within AREA_REACH, AREA_ANIMAL at a
## whole party of thrill-seekers if it is a carnivore, of nature lovers if a
## herbivore, and AREA_GARDEN for nature lovers for each garden or sculpture
## near (up to three), AREA_MOST in all. In the score of a stroll's goal and
## of an attraction (`_go_to_service` with spread). Not for needs.
const AREA_REACH := 40.0
const AREA_ANIMAL := 0.1
const AREA_GARDEN := 0.1
const AREA_MOST := 0.35


func _area_pull(at: Vector3, lean: Dictionary = {}) -> float:
	if lean.is_empty():
		lean = _leans()
	var th := float(lean["thrill"])
	var na := float(lean["nature"])
	if th + na <= 0.0:
		return 0.0
	if not in_sim:
		look_about()
	var k := GuestDraw.kernel
	var pull := 0.0
	for j in k.near(GuestDraw.ANIMALS, at, AREA_REACH):
		var dv: Variant = _animals[j]
		if not is_instance_valid(dv):
			continue
		var d: Dinosaur = dv
		if d.dead or d.loose:
			continue
		pull += AREA_ANIMAL * (th if d.carnivore else na)
	if na > 0.0:
		pull += AREA_GARDEN * na * mini(3, k.near(GuestDraw.GARDENS, at, Game.SCENERY_NEAR * 1.5).size())
	return minf(pull, AREA_MOST)


## A dinosaur killed by another (`Dinosaur.struck`, `take_damage`) in a park:
## each guest who sees it from where he is (within his view range, from a
## tower too, with a clear view of the kill, Taste.KILL_SIGHT) reacts by his
## taste (`saw_kill`). Out of sight of the guests it is nothing to them (Matt,
## 2026-12-13: exhibits away from the paths for spare animals).
static func witness_kill(prey: Dinosaur, hunter: Node) -> void:
	if not Game.has(&"guests") or Game.visitors.is_empty() or not is_instance_valid(prey):
		return
	var map := Game.map
	var at := prey.position
	var target := prey.sight_point()
	for v in Game.visitors:
		if not is_instance_valid(v) or v.dead or v.emergency != "" or v.state == S.FLEE:
			continue
		var eye := v.position
		var reach := VIEW_RANGE
		var post := v._lookout()
		if post != null and post.view_eye() != Vector3.INF:
			eye = post.view_eye()
			reach = float(post.data["view"]["range"])
		elif v.hidden and v.state != S.RIDE:
			continue
		if eye.distance_to(at) > reach or map.sight(eye + EYE, target) < Taste.KILL_SIGHT:
			continue
		v.saw_kill(prey, hunter)


## The tower, dome or balloon he (his party) is up in or down in, or null.
func _lookout() -> Building:
	var at: Building = party.leader._goal_building if is_follower() else _goal_building
	if state == S.USE and is_instance_valid(at) and at.data.has("view"):
		return at
	return null


## He saw `prey` killed: a thrill for a thrill-seeker, an upset for a nature
## lover or family visitor (it takes from his excitement now and holds it
## down for the rest of the visit), an ordinary hunt to anyone else.
func saw_kill(_prey: Dinosaur, hunter: Node) -> void:
	match taste:
		"thrill":
			excitement = maxf(excitement, minf(excitement_cap(), excitement + Taste.KILL_THRILL * _thrill))
			thoughts["saw_kill"] = true
		"nature", "family":
			excitement = maxf(0.0, excitement - Taste.KILL_UPSET)
			_upset = true
			thoughts["kill_upset"] = true
		_:
			if hunter is Dinosaur:
				_moment(hunter as Dinosaur, "hunt")
	_update_happiness()


## What he says of the visit by his taste: whether the park had what he came
## for. Looked at from halfway through his visit and as he leaves. A comment,
## not a score: what his taste made of the dinosaurs, amenities and scenery
## is in those parts already.
const VERDICTS := {
	"thrill": ["taste_thrill", "taste_no_thrill"], "nature": ["taste_nature", "taste_no_nature"],
	"family": ["taste_family", "taste_no_family"], "learner": ["taste_learner", "taste_no_learner"],
}


func _taste_verdict() -> void:
	if not VERDICTS.has(taste):
		return
	var met := false
	match taste:
		"thrill":
			met = thoughts.has("saw_kill") or thoughts.has("saw_hunt") or _saw_diet(true) >= 1
		"nature":
			var herb := _saw_diet(false)
			met = herb >= 2 or (herb >= 1 and not _scenery.is_empty())
		"family":
			met = play > 0.0 or amenity >= 0.1 or thoughts.has("saw_newborn")
		"learner":
			met = _visited_museum or species_seen().size() >= 3
	var pair: Array = VERDICTS[taste]
	thoughts.erase(pair[1 if met else 0])
	thoughts[pair[0 if met else 1]] = true


## Species of carnivore (or herbivore) he has watched.
func _saw_diet(carnivores: bool) -> int:
	var n := 0
	for sp in species_seen():
		if (String(Game.SPECIES[sp].get("diet", "")) == "carnivore") == carnivores:
			n += 1
	return n


# --- Prices ------------------------------------------------------------------

## The most this guest will pay at `b` right now: the fair price, scaled by how
## well off (tourists +30%) and how happy they are (an unhappy guest won't pay
## even the fair price; a delighted one pays about 25% over), and by how badly
## they need it (+40% when starving or parched). `fair`: for one item of a
## shop that sells several (ShopItems), its fair price.
func price_limit(b: Building, fair := -1) -> float:
	var wealth := 1.3 if origin == "Tourist" and age_group != "Child" else 1.0
	var urgency := 1.0
	match String(b.data.get("serves", "")):
		"hunger", "meal":
			urgency = 1.4 if hunger > 0.85 else 1.0
		"thirst":
			urgency = 1.4 if thirst > 0.85 else 1.0
	if String(b.data.get("serves", "")) == "souvenir" and Game.marketing != null:
		# A mascot of an animal they love: they pay a little more for it.
		urgency *= 1.0 + Marketing.MASCOT_PRICE * Game.marketing.mascot_pull()
	return (b.fair_price() if fair < 0 else fair) * wealth * (1.0 + 0.4 * (happiness - 0.3)) * urgency


## How likely an excited guest is to go and buy a souvenir: more with a
## mascot of a popular animal (Marketing).
func _souvenir_odds() -> float:
	var pull := Game.marketing.mascot_pull() if Game.marketing != null else 0.0
	return 0.5 * (1.0 + Marketing.MASCOT_PULL * pull)


## Whether they'll buy at `b`. Turning it down for its price (or paying well
## over the odds) leaves a gripe. The mark on the rating is mild
## (Game.purchase_value). The price still decides the sale.
func _accepts_price(b: Building) -> bool:
	# A shop with a range of items: they go in and look (ShopItems).
	if not b.is_priced() or b.data.get("serves", "") == "room" or b.data.has("items"):
		return true
	var gripe: String = PRICE_GRIPES.get(String(b.data.get("serves", "")), "")
	if b.price > price_limit(b):
		b.refusals += 1
		if gripe != "":
			_gripes[gripe] = true
			thoughts[gripe] = true
		return false
	# A ride sells a ticket to each of the party.
	var heads := party_size() if b.data.get("kind", "") == "tour" or b.data.has("balloon") else 1
	if b.price * heads > cash:
		return false
	if b.price > b.fair_price() * 1.3 and gripe != "":
		_gripes[gripe] = true
		thoughts[gripe] = true
	return true


## Out of this guest's purse; `diner`: whose visit it counts in (a party's
## leader pays for everyone, but each one's meal is theirs, counted once).
func _pay(b: Building, amount: int, service := "", diner: Visitor = null) -> void:
	var cat: String = SPEND_CATEGORIES.get(service if service != "" else String(b.data.get("serves", "")), "Food & drink")
	cash -= amount
	var who := diner if diner != null else self
	who.spent[cat] = int(who.spent.get(cat, 0)) + amount
	b.revenue += amount
	b.income_today += amount
	Game.earn(amount, cat)


# --- Choosing what to do -----------------------------------------------------

## Choose the people using this amenity at its door. The shared purse covers
## those people at the posted price, even if the owner changes it mid-visit.
func _begin_service(b: Building, serves: String) -> bool:
	_service_party.clear()
	_service_price = b.price
	if _use != "":
		_service_price = int(b.data.get("meal_price", 0)) if serves == "meal" else 0
	if serves == "room" or b.data.has("items"):
		_service_price = 0   # all nights were paid when this party booked; each item has its own price
	if b.broken or _service_price > cash:
		state = S.PAUSE
		_wait = 0.5
		_goal_building = null
		return false
	_service_party.append(self)
	if party != null:
		for f in party.followers():
			if not f.dead and f.emergency == "" and f._wants(serves) and (_service_party.size() + 1) * _service_price <= cash:
				_service_party.append(f)
	hidden = Interior.has_room(b)
	return true


## A patient can visit the clinic separately from the party leader.
func service_leader() -> Visitor:
	return party.leader if is_follower() and emergency == "" else self


## The simulation remains at the building's access cell. Only the active room
## needs indoor bodies; a reservation or a trip toward the door is insufficient.
func indoor_service_at(b: Building) -> String:
	var lead := service_leader()
	if dead or b.broken or not is_instance_valid(lead) or lead.dead or lead.state != S.USE or lead._goal_building != b or not lead._service_party.has(self):
		return ""
	return lead._use if lead._use != "" else String(b.data.get("serves", ""))


func _finish_wait() -> void:
	if state == S.USE and is_instance_valid(_goal_building) and not _goal_building.broken:
		var b := _goal_building
		var serves := _use if _use != "" else String(b.data.get("serves", ""))
		for v in _service_party:
			if not is_instance_valid(v) or v.dead or v.emergency != "" or _service_price > cash:
				continue
			if b.data.has("items") and _use == "":
				_browse(b, v, serves)
				continue
			if _service_price > 0:
				_pay(b, _service_price, serves, v)
			v._apply_service(serves)
			if serves == "play":
				v.played(b)
			b.customers += 1
	_service_party.clear()
	hidden = false
	activity = ""
	_goal_building = null
	_platform = null
	_deck_walk = 0.0
	state = S.WALK
	_choose_destination()


## Party member `v` looks around a shop that sells items (ShopItems) and buys
## something (sometimes more than one thing), paid from this guest's purse
## (the party's), or nothing. Each buyer is one customer, each item one sold.
func _browse(b: Building, v: Visitor, serves: String) -> void:
	if serves == "souvenir":
		v._bought_souvenir = true   # been souvenir shopping, bought or not
	var bought := ShopItems.basket(v, b, cash)
	var gripe: String = PRICE_GRIPES.get(serves, "")
	if bought.is_empty():
		b.looked += 1
		return
	if bought[0].has("refused"):
		b.refusals += 1
		if gripe != "":
			v._gripes[gripe] = true
			v.thoughts[gripe] = true
		return
	v._apply_service(serves)
	b.customers += 1
	for pick in bought:
		var id := String(pick["id"])
		var price := int(pick["price"])
		if price > 0:
			_pay(b, price, serves, v)
		b.sell(id, price)
		if gripe != "" and price > ShopItems.fair(ShopItems.key(b.type, id)) * 1.3:
			v._gripes[gripe] = true
			v.thoughts[gripe] = true


## Building `b` has just been moved (BuildTool.move_building). A party using it
## is served and comes out at once, where it went in. One in its queue or on
## its way there walks to its new place, or thinks again if no path leads there.
func building_moved(b: Building) -> void:
	if dead or emergency != "" or is_follower():
		return
	if _platform == b:
		_wait = 0.0
	var by_bus: bool = _bus.get("from") == b or _bus.get("to") == b
	if state == S.WAIT_BUS:
		if by_bus:
			_give_up_bus()
		return
	if state == S.RIDE or state == S.LEAVE or state == S.FLEE:
		return
	if _goal_building != b:
		if by_bus:
			_give_up_bus()
		return
	if state == S.USE:
		_wait = 0.0
		return
	var use := _use
	var what := plan
	b.queue.erase(self)
	state = S.WALK
	_drop_bus()
	if _go_to(b):
		_use = use
		plan = what
	else:
		_goal_building = null
		state = S.WALK
		_choose_destination()


## Whether a follower wants what the party stopped for.
func _wants(serves: String) -> bool:
	match serves:
		"hunger":
			return hunger > 0.3
		"meal":
			return hunger > 0.3 or thirst > 0.3
		"thirst":
			return thirst > 0.3
		"bladder":
			return bladder > 0.3
		"souvenir":
			return not _bought_souvenir and excitement > 0.3
		"first_aid":
			return false
	return true


## What a service does for this guest.
func _apply_service(serves: String) -> void:
	Needs.serve(self, serves)   # hunger, thirst, a meal, the restroom, a seat, shelter, a room
	match serves:
		"hunger":
			amenity = minf(0.2, amenity + 0.05)
			thoughts["food"] = true
			thoughts.erase("no_food")
			_no_food = false
			_litter_t = rng.randf_range(8.0, 40.0)
		"meal":
			amenity = minf(0.2, amenity + 0.07)
			thoughts["meal"] = true
			thoughts.erase("no_food")
			thoughts.erase("no_drink")
			_no_food = false
			_no_drink = false
		"thirst":
			amenity = minf(0.2, amenity + 0.03)
			thoughts["drink"] = true
			thoughts.erase("no_drink")
			_no_drink = false
			_litter_t = rng.randf_range(8.0, 40.0)
		"bladder":
			amenity = minf(0.2, amenity + 0.04)
			thoughts.erase("no_restroom")
			_no_restroom = false
		"souvenir":
			_bought_souvenir = true
			amenity = minf(0.2, amenity + 0.04)
			thoughts["souvenir"] = true
			if Game.marketing != null:
				Game.marketing.sold_souvenir()
		"rest":
			thoughts["rested"] = true
			thoughts.erase("no_seat")
			_no_seat = false
		"view":
			_viewed = true
			amenity = minf(0.2, amenity + 0.03)
			thoughts["dome" if activity.begins_with("Down") else "tower"] = true
		"museum":
			_visited_museum = true
			excitement = minf(1.2, excitement + (Taste.LEARNER_MUSEUM if taste == "learner" else 0.25))
			thoughts["museum"] = true
		"room":
			thoughts["resort"] = true
			thoughts.erase("no_seat")


## Children in this guest's party, himself included.
func children() -> int:
	if party == null:
		return 1 if age_group == "Child" else 0
	var n := 0
	for m in party.members:
		if is_instance_valid(m) and not m.dead and m.age_group == "Child":
			n += 1
	return n


## What a play area gave this guest: each kind once. A child played, the
## others watched from the bench and are glad the children had their fun.
func played(b: Building) -> void:
	if _played.has(b.type):
		return
	_played[b.type] = true
	var k := Taste.FAMILY_PLAY if taste == "family" else 1.0
	if age_group == "Child":
		play += Game.PLAY_CHILD * k
		thoughts[String(b.data["play"])] = true
	else:
		play += Game.PLAY_FAMILY * k
		energy = minf(1.0, energy + 0.2)
		thoughts["kids_played"] = true


func _choose_destination() -> void:
	var map := Game.map
	if _seek_needs():
		_resume = {}
		return
	if Game.events != null and Game.events.is_stormy() and not _sheltered():
		_resume = {}
		if staying and is_instance_valid(room) and _go_to(room):
			return
		if _go_to_building("kind", "shelter") or _go_to_building("kind", "resort"):
			return
	# Back on the way to where he was going before he stepped in somewhere.
	if _carry_on():
		return
	if _first_pick:
		_first_pick = false
		if _ride_out():
			return
	# What the party comes for (Taste): each taste makes a little more of its
	# own kind of attraction. A party with no tastes chooses as before.
	var lean := _leans()
	if not _bought_souvenir and excitement > 0.45 and rng.randf() < _souvenir_odds() * (1.0 + 0.4 * lean["family"]) and _go_to_service(["souvenir"], true):
		return
	if _played.size() < 2 and children() > 0 and rng.randf() < 0.5 + 0.2 * lean["family"] and _go_to_service(["play"], true):
		return
	if not _visited_museum and rng.randf() < (0.45 if excitement < 0.6 else 0.2) * (1.0 + 0.8 * lean["learner"] - 0.3 * lean["thrill"]) and _go_to_service(["museum"], true):
		return
	if not rode_tour and rng.randf() < 0.35 + 0.1 * lean["thrill"] + 0.1 * lean["learner"] and _go_to_service(["tour"], true):
		return
	if not _viewed and excitement < excitement_cap() * 0.8 and rng.randf() < 0.35 + 0.15 * lean["thrill"] + 0.05 * lean["nature"] and _go_to_service(["view"], true):
		return
	var ids := map.visitor_graph.get_point_ids()
	if ids.is_empty():
		_exit_park()
		return
	# Mostly they make for an exhibit (they have a park map); otherwise they
	# stroll (nature lovers a little more often).
	if rng.randf() < 0.8 - 0.15 * lean["nature"] + 0.05 * lean["thrill"]:
		var spot := _exhibit_spot()
		if spot != ParkMap.NO_CELL and _route_to_cell(spot):
			plan = "exhibit"
			return
	# Look at a few random spots and favor the one with the most dinosaurs in
	# view, nearer ones over a trek across the park, and quieter ones.
	var best := -1
	var best_score := -INF
	var per_m := _distance_cost()
	for k in 4:
		var id := int(ids[rng.randi() % ids.size()])
		var p := map.cell_center(map.cell_of(id))
		var score := rng.randf() * 0.5 - _reach_m(p) * per_m - ParkSim.crowd_cost(p)
		for d in Game.dinosaurs:
			if not d.dead and p.distance_to(d.position) < 30.0:
				score += 0.5
		score += _area_pull(p, lean)
		if score > best_score:
			best_score = score
			best = id
	plan = "stroll"
	if not _route_to_cell(map.cell_of(best)):
		state = S.PAUSE
		_wait = 2.0


## Which plans see to each need (`plan` is set by _go_to_service).
const PLAN_SERVES := {
	"hunger": ["hunger", "meal"], "thirst": ["thirst", "meal"],
	"bladder": ["bladder"], "energy": ["rest", "meal", "room"],
}


## What their party is doing (the leader decides for followers).
func _party_plan() -> String:
	if party != null and is_instance_valid(party.leader) and party.leader != self:
		return party.leader.plan
	return plan


## The need that should interrupt whatever they are doing, or "".
func _pressing_need() -> String:
	if party != null:
		return party.pressing()
	if _need("bladder") > float(URGENT["bladder"]):
		return "bladder"
	if _need("thirst") > float(URGENT["thirst"]):
		return "thirst"
	if _need("hunger") > float(URGENT["hunger"]):
		return "hunger"
	if _need("energy") < 0.25:
		return "energy"
	return ""


## Heads for whatever they need most (a seat, food, a drink, a restroom).
## False if nothing presses, or nothing that would help can be reached. Food,
## drink and restrooms only once the need is `URGENT` (Matt, 2026-12-13; it was
## 0.55, 0.5 and 0.5): before that they are seen to on the way (`_passing`).
func _seek_needs() -> bool:
	_use = ""
	if _need("energy") < 0.3:
		if staying and is_instance_valid(room) and _go_to(room):
			return true
		if _go_to_service(["rest", "meal"]):
			return true
		_no_seat = true
	if _need("hunger") > float(URGENT["hunger"]):
		if _go_to_service(["hunger", "meal"]):
			return true
		_no_food = true
	if _need("thirst") > float(URGENT["thirst"]):
		if _go_to_service(["thirst", "meal"]):
			return true
		_no_drink = true
	if _need("bladder") > float(URGENT["bladder"]):
		if _go_to_service(["bladder"]):
			return true
		_no_restroom = true
	return false


## How much each meter of the way counts against a destination (meters as
## `_reach_m` reckons them); with little time left, nearer is better.
func _distance_cost() -> float:
	var per_m := 0.004
	if time_left() < Game.DAY_LENGTH * 0.2:
		per_m *= 2.0
	return per_m


## How far `p` is, in meters of walking: as the crow flies, or less where a
## bus gets there sooner (the walk to the stop nearest him, the ride and the
## walk from the stop nearest `p`, `BusLines.reach_m`). Before 2026-12-13 a
## bus made every meter count less, near or far, and drew nobody further
## out; now the places a bus serves well are the ones that come nearer.
func _reach_m(p: Vector3) -> float:
	var direct := Vector2(p.x - position.x, p.z - position.z).length()
	if Game.staff == null or direct < BUS_WALK * Game.CELL:
		return direct
	return minf(direct, Game.staff.bus.reach_m(position, p, _speed))


# --- Going to see a show -----------------------------------------------------

## A hunt, a swim, a Brachiosaurus up in a giant tree or a hatchling about
## (`Dinosaur.spectacle`, listed in `ParkSim.shows`) draws the guests near
## it: a party strolling or looking at an exhibit within SHOW_REACH, with
## nothing pressing, walks over to a path with a view (`_view_spot`) and
## watches while it lasts, up to SHOW_LONGEST. The first sight of each kind
## of show is a thrill of its own (`_moment`). All figures are ours.
const SHOW_REACH := 60.0          # meters
const SHOW_LOOK := 2.0            # game-seconds between looks round
const SHOW_WATCH := Vector2(10.0, 16.0)
const SHOW_LONGEST := 30.0
const SHOW_BUSY := 0.6            # ParkSim.crowd_cost above which they don't push in
const SHOW_BREAKS: Array[String] = ["exhibit", "stroll", "souvenir", "museum", "view", "tour", "play"]
const SHOW_PULL := 0.6            # what a show adds to an exhibit's score (_exhibit_spot)
const THRILL := {"hunt": 0.14, "swim": 0.09, "giant": 0.08, "newborn": 0.08}
const THRILL_AGAIN := 0.35        # a later show of a kind already seen
const MOMENT_GAP := 90.0          # game-seconds before one animal's show counts again


## A moment worth remembering: excitement jumps, once per animal and show.
func _moment(d: Dinosaur, what: String) -> void:
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	var id := d.get_instance_id()
	if _moments.has(id) and now - float(_moments[id]) < MOMENT_GAP:
		return
	_moments[id] = now
	var k: float = THRILL.get(what, 0.05) * (THRILL_AGAIN if _shows_seen.has(what) else 1.0) * Taste.show(taste, what)
	_shows_seen[what] = true
	var cap := excitement_cap()
	excitement = maxf(excitement, minf(cap, excitement + k * _thrill))


func _look_for_show(tdt: float) -> void:
	if state == S.PAUSE and plan == "show":
		# Watching: stay while the show goes on.
		if is_instance_valid(_show_for) and _show_for.spectacle() != "" and _wait < 2.0 and _show_left > 0.0:
			_wait += 3.0
			_show_left -= 3.0
		return
	_show_look -= tdt
	if _show_look > 0.0:
		return
	_show_look = SHOW_LOOK
	if ParkSim.shows.is_empty() or hidden or emergency != "" or _pressing_need() != "":
		return
	# Strolling, watching, or on the way to something they can do later (a
	# shop, the museum, a ride): not seeing to a need and not leaving.
	var free := (state == S.WALK and plan in SHOW_BREAKS) or (state == S.PAUSE and _goal_building == null and plan in ["exhibit", "stroll", "show"])
	if not free or _hurry:
		return
	var best: Dinosaur = null
	var best_d := SHOW_REACH
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	for d in ParkSim.shows:
		if not is_instance_valid(d) or d == _eyed:
			continue
		var id := d.get_instance_id()
		if (_moments.has(id) and now - float(_moments[id]) < MOMENT_GAP) or (_went.has(id) and now - float(_went[id]) < MOMENT_GAP):
			continue
		var dist := position.distance_to(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	if best == null:
		return
	var spot := _view_spot(best)
	if spot == ParkMap.NO_CELL or ParkSim.crowd_cost(Game.map.cell_center(spot)) > SHOW_BUSY:
		return
	_went[best.get_instance_id()] = now
	if _route_to_cell(spot):
		plan = "show"
		_show_for = best
		_goal_building = null
		state = S.WALK


## A path tile with a good view of a dinosaur, or NO_CELL if none can be seen
## from the paths. Of five animals picked at random they choose by: a species
## they haven't watched yet (a strong pull), how impressive it is (the star
## attractions draw a little more), how far it is, and how crowded it is there.
## Beside a viewing platform if the animal has one near.
func _exhibit_spot() -> Vector2i:
	var n := Game.dinosaurs.size()
	if n == 0:
		return ParkMap.NO_CELL
	var lean := _leans()
	var map := Game.map
	var per_m := _distance_cost()
	var best := ParkMap.NO_CELL
	var best_score := -INF
	# Five animals at random, and a couple of those putting on a show.
	var picks: Array[Dinosaur] = []
	for k in mini(5, n):
		picks.append(Game.dinosaurs[rng.randi() % n])
	var on := ParkSim.shows.size()
	for k in mini(2, on):
		picks.append(ParkSim.shows[rng.randi() % on])
	for d in picks:
		if not is_instance_valid(d) or d.dead or d.loose or d.carried or d.pen_hidden:
			continue
		var spot := _view_spot(d)
		if spot == ParkMap.NO_CELL:
			continue
		var p := map.cell_center(spot)
		var score := 0.3 * d.wow() + rng.randf() * 0.4 - _reach_m(p) * per_m - ParkSim.crowd_cost(p)
		if float(_seen.get(d.species, 0.0)) <= 5.0:
			score += 1.5 + EXHIBIT_PULL["learner"] * lean["learner"]
		# Their tastes: thrill-seekers to the carnivores, nature lovers to the
		# herbivores, families to the hatchlings.
		if d.carnivore:
			score += EXHIBIT_PULL["thrill"] * lean["thrill"]
		else:
			score += EXHIBIT_PULL["nature"] * lean["nature"]
		if d.newborn():
			score += EXHIBIT_PULL["family"] * lean["family"]
		# What it is doing now: word of a hunt or a swim gets round the paths.
		score += SHOW_PULL * (d.showing() - 1.0)
		if d.spectacle() != "":
			score += SHOW_PULL
		if score > best_score:
			best_score = score
			best = spot
			_exhibit_for = d
	return best


## The animal the last `_exhibit_spot` chose (for tests; may be freed).
var _exhibit_for: Variant = null


## A party new at the gate, with buses running, may start at the far end
## (RIDE_OUT of them): it rides out to the best of a few exhibits far from
## the gate and works its way back from there, as its next choices favor
## what is near (Matt, 2026-12-13: two thirds of the guests stayed within
## 100 m of the gates, buses or not). False, and nothing drawn from the dice,
## without buses; false too when no ride beats the walk there.
func _ride_out() -> bool:
	var n := Game.dinosaurs.size()
	if n == 0 or Game.staff == null or not Game.staff.bus.running() or is_follower():
		return false
	if rng.randf() >= RIDE_OUT:
		return false
	var map := Game.map
	var best := ParkMap.NO_CELL
	var best_score := -INF
	for k in mini(6, n):
		var d := Game.dinosaurs[rng.randi() % n]
		if not is_instance_valid(d) or d.dead or d.loose or d.carried or d.pen_hidden:
			continue
		var spot := _view_spot(d)
		if spot == ParkMap.NO_CELL:
			continue
		var far := position.distance_to(map.cell_center(spot))
		if far < RIDE_OUT_M:
			continue
		var score := far / 100.0 + 0.3 * d.wow() + rng.randf() * 0.3
		if score > best_score:
			best_score = score
			best = spot
	if best == ParkMap.NO_CELL or not _route_to_cell(best) or _bus.is_empty():
		return false
	plan = "exhibit"
	return true


## Where to watch `d` from: a viewing platform's path tile near it (usually),
## else a path tile near the animal (not always the very closest). Remembered
## for a few seconds per animal, as finding the nearest path tile is not cheap.
static var _spots := {}   # dinosaur instance id -> [path cells, platform cells, game time]


func _view_spot(d: Dinosaur) -> Vector2i:
	var map := Game.map
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	var id := d.get_instance_id()
	var cached: Array = _spots.get(id, [])
	if cached.is_empty() or now - float(cached[2]) > 8.0 or now < float(cached[2]):
		var platforms: Array[Vector2i] = []
		for b in Game.buildings:
			if b.data.get("kind", "") == "viewing" and b.center().distance_to(d.position) < VIEW_RANGE:
				platforms.append_array(map.access_cells(b, "visitor"))
		var spots: Array[Vector2i] = []
		for k in 3:
			var near := Vector2(d.cell()) + Vector2(rng.randf_range(-5.0, 5.0), rng.randf_range(-5.0, 5.0))
			var pid := map.visitor_graph.get_closest_point(near)
			if pid >= 0:
				var c := map.cell_of(pid)
				if map.cell_center(c).distance_to(d.position) <= VIEW_RANGE * 0.8:
					spots.append(c)
		# Of those, the ones with a view of it, if any has one: people find
		# the gap in the trees. With none they still go, and say so.
		var open_spots: Array[Vector2i] = []
		for c in spots:
			var from := map.cell_center(c)
			if map.sight(Vector3(from.x, map.ground_y(from.x, from.z), from.z) + EYE, d.sight_point()) >= 0.5:
				open_spots.append(c)
		if not open_spots.is_empty():
			spots = open_spots
		cached = [spots, platforms, now]
		_spots[id] = cached
	var plats: Array[Vector2i] = cached[1]
	if not plats.is_empty() and rng.randf() < 0.7:
		return plats[rng.randi() % plats.size()]
	var path_spots: Array[Vector2i] = cached[0]
	return ParkMap.NO_CELL if path_spots.is_empty() else path_spots[rng.randi() % path_spots.size()]


## Heads for the nearest working building serving one of `serves` whose price
## they accept. Broken-down buildings are skipped (and remembered). With
## `spread` (attractions, not needs) they weigh distance against how crowded
## it is there and how long the queue is, so they don't all make for the one
## nearest the gate.
func _go_to_service(serves: Array, spread := false) -> bool:
	var map := Game.map
	var lean := _leans() if spread else {}
	var picks: Array[Array] = []   # [score, building, door, use]
	var saw_broken := false
	for b in Game.buildings:
		# Its main service, or one of its extras (the resort's restaurant, restrooms and lounge).
		var use := ""
		if not serves.has(String(b.data.get("serves", ""))) or b.data.get("kind", "") == "resort":
			# The first thing asked for that it offers and they can pay for (a
			# tired guest takes the free lounge, not a meal he did not want).
			var also: Array = b.data.get("also", [])
			for want: String in serves:
				if also.has(want) and not (want == "meal" and int(b.data.get("meal_price", 0)) > cash):
					use = want
					break
			if use == "":
				continue
		if b.data.get("kind", "") == "tour" and not b.tour_open:
			continue
		if _played.has(b.type):
			continue
		if b.data.get("kind", "") == "dome_entrance" and b.linked_dome() == null:
			continue
		if b.broken:
			saw_broken = true
			continue
		var cells := map.access_cells(b, "visitor")
		if cells.is_empty():
			continue
		var c := cells[0]
		var d := position.distance_squared_to(map.cell_center(c))
		for o in cells:
			var od := position.distance_squared_to(map.cell_center(o))
			if od < d:
				d = od
				c = o
		if spread:
			# A score in meters: nearer is better, but a crowd or a queue counts against it.
			# (And what is about it, by the party's tastes: `_area_pull`.)
			d = _reach_m(map.cell_center(c)) + (ParkSim.crowd_cost(b.center()) + b.queue.size() * 0.08 + rng.randf() * 0.3 - _area_pull(b.center(), lean)) / _distance_cost()
		picks.append([d, b, c, use])
	if picks.is_empty():
		if saw_broken:
			thoughts["broken"] = true
		return false
	# The best first; one they will not pay for or cannot get to does not
	# hide the next (a dear restaurant, a restroom cut off by a new fence).
	picks.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for k in mini(picks.size(), 4):
		var b: Building = picks[k][1]
		var use: String = picks[k][3]
		if use == "" and not _accepts_price(b):
			continue
		if not _route_to_cell(picks[k][2]):
			continue
		_goal_building = b
		_use = use
		plan = use if use != "" else String(b.data.get("serves", b.data.get("kind", "")))
		return true
	return false


## Heads for one particular building.
func _go_to(b: Building) -> bool:
	var cells := Game.map.access_cells(b, "visitor")
	if cells.is_empty() or not _route_to_cell(cells[0]):
		return false
	_goal_building = b
	_use = ""
	# A direct trip to a room must replace the previous need. Callers
	# resuming a specific service restore their saved plan afterward.
	plan = String(b.data.get("serves", b.data.get("kind", "")))
	return true


## Heads for the nearest building whose data[field] == value. False if none is reachable.
func _go_to_building(field: String, value: String) -> bool:
	var map := Game.map
	var best: Building = null
	var best_cell := Vector2i.ZERO
	var best_d := INF
	for b in Game.buildings:
		if b.data.get(field, "") != value:
			continue
		for c in map.access_cells(b, "visitor"):
			var d := position.distance_squared_to(map.cell_center(c))
			if d < best_d:
				best_d = d
				best = b
				best_cell = c
	if best == null or not _route_to_cell(best_cell):
		return false
	_goal_building = best
	_use = ""
	return true


## Plans a trip to `c`: on foot, or by bus when that saves a long walk (or
## there is no walking route at all). The route then leads to the first stop.
func _route_to_cell(c: Vector2i) -> bool:
	_drop_bus()
	var walked := _walk_route(c)
	if state == S.FLEE or Game.staff == null or Game.staff.bus_route.size() < 2:
		return walked
	if walked and _route_n() <= BUS_WALK:
		return true
	var plan := _plan_bus(c, _route_n() if walked else -1)
	if plan.is_empty():
		return walked
	if not _walk_route(Game.staff.stop_walk_cell(plan["from"])) or _presses_before_bus(plan):
		return walked and _walk_route(c)
	plan["goal"] = c
	plan["leaving"] = state == S.LEAVE
	plan["t0"] = time_in_park + float(_route_n()) * Game.CELL / _speed
	plan["leg"] = 0
	_bus = plan
	# The way ahead now ends in a wait and a ride: places just passed by are
	# looked at again with that in mind (`_next_chance`).
	_passed_need.clear()
	return true


## Length in cells of the walking route between two path cells, or -1.
func _walk_len(a: Vector2i, b: Vector2i) -> int:
	var g := Game.map.visitor_graph
	var ia := Game.map.idx_v(a)
	var ib := Game.map.idx_v(b)
	if not g.has_point(ia) or not g.has_point(ib):
		return -1
	if ia == ib:
		return 0
	var ids := g.get_id_path(ia, ib)
	return ids.size() if not ids.is_empty() else -1


## The best trip by bus to `goal`, if it beats walking `walk_len` cells (-1:
## no walking route); {} if none will do. `BusLines.plan` reckons it in
## seconds by what the buses really take (Matt, 2026-12-13); a seat is worth a
## little extra time, more so to tired feet. Not when it would not be over
## before he goes home or before a need of the party's presses (they left the
## stop for a meal or the gate in most trips cut short): then he walks. A
## party on its way out may still ride to the gate.
func _plan_bus(goal: Vector2i, walk_len: int) -> Dictionary:
	var map := Game.map
	var me := map.world_to_cell(position)
	var start := me if map.is_visitor_cell(me) else map.cell_of(map.visitor_graph.get_closest_point(Vector2(me)))
	var plan := Game.staff.bus.plan(start, goal, walk_len, map.visitor_graph, _speed, party_size(),
		1.05 + 0.3 * (1.0 - _need("energy")), STOP_WALK)
	if plan.is_empty() or state == S.LEAVE:
		return plan
	if float(plan["walk"]) + float(plan["est"]) + BUS_TIME_SPARE > time_left():
		return {}
	return plan


## A need of the party's would turn urgent on the walk to the stop (the route
## he now has) or while waiting there, where it would take him out of the
## queue, and no place on that walk sees to it first (one he would step into:
## by then the need is over `NEED_FLOOR`). The wait counts half
## again (buses run late). Aboard a need grows at `ABOARD_NEEDS` and does not
## take him off, so the ride is not counted: he sees to it where he gets off
## (Matt, 2026-12-13: the check turned down far more rides than needs ever
## cut short). Leaving the park, no need keeps him off the bus.
const WAIT_SPARE := 1.5
func _presses_before_bus(plan: Dictionary) -> bool:
	if state == S.LEAVE:
		return false
	var t := float(plan["walk_to"]) + float(plan["wait"]) * WAIT_SPARE
	for need: String in URGENT:
		var soon := (float(URGENT[need]) - _need(need)) / float(NEED_RATE[need])
		if soon >= t:
			continue
		# The place must come before the need turns urgent, and once it is
		# over the floor (`_takes`: below it he walks past).
		var on_way := _chance_on_way(need, null).x
		if on_way < 0.0 or on_way > soon or _need(need) + on_way * float(NEED_RATE[need]) <= float(NEED_FLOOR[need]):
			return true
	return false


## The stop this guest is riding to (for the bus), or null.
func bus_to() -> Building:
	var to: Variant = _bus.get("to")
	return to if is_instance_valid(to) else null


## The stop this guest set out for or waits at, or null: also when the stop
## has been taken away since (a freed building cannot be put in a typed
## variable: that was an error every frame, and the guest stood there for good).
func _bus_from() -> Building:
	var from: Variant = _bus.get("from")
	return from if is_instance_valid(from) else null


## Waiting at `stop` for the bus (of line `line`, any if -1: BusLines).
func waiting_for_bus(stop: Building, line := -1) -> bool:
	return state == S.WAIT_BUS and _bus.get("from") == stop and (line < 0 or int(_bus.get("line", -1)) == line)


func board_bus() -> void:
	_waited()
	state = S.RIDE
	hidden = true
	_bus["on"] = time_in_park


## Tells the line how long the party waited at the stop (`BusLines.learn_wait`):
## when it boards, or gives up out of patience.
func _waited() -> void:
	if not _bus.has("at") or is_follower() or Game.staff == null:
		return
	var line: Variant = Game.staff.bus.line_by_id(int(_bus.get("line", -1)))
	var stop := _bus_from()
	if line != null and stop != null:
		Game.staff.bus.learn_wait(line, stop, time_in_park - float(_bus["at"]))
	_bus.erase("at")


## Aboard a bus that will not bring them where they meant to go: their stop is
## gone or off the route, or the ride has gone on far too long (the owner at
## the wheel going elsewhere). They get off wherever the doors next open.
func bus_stranded() -> bool:
	if not _bus.has("to"):
		return _bus.has("on")   # boarded, and the plan has been lost since
	var to: Variant = _bus["to"]
	if not is_instance_valid(to) or Game.staff == null or not Game.staff.bus_route.has(to):
		return true
	return time_in_park - float(_bus.get("on", time_in_park)) > BUS_RIDE_PATIENCE


## Gets off at `c` and carries on to where they were going, or waits there
## for the next line of the trip (BusLines: lines meet at shared stops).
func leave_bus(c: Vector2i) -> void:
	position = Game.map.cell_center(c) + _offset
	hidden = false
	var legs: Array = _bus.get("legs", [])
	var leg := int(_bus.get("leg", 0)) + 1
	if leg < legs.size():
		var at: Variant = legs[leg][1]
		var to: Variant = legs[leg][2]
		if is_instance_valid(at) and is_instance_valid(to) and Game.staff.bus_route.has(at) and Game.staff.bus_route.has(to) \
				and c == Game.staff.stop_walk_cell(at):
			_bus["leg"] = leg
			_bus["line"] = legs[leg][0]
			_bus["from"] = at
			_bus["to"] = to
			_bus.erase("on")
			_bus["at"] = time_in_park
			state = S.WAIT_BUS
			_wait = BUS_PATIENCE
			(at as Building).queue.append(self)
			return
	# For --disperse: how long the wait and ride took against the plan (game-seconds).
	bus_trips += 1
	bus_log.append(Vector2(float(_bus.get("est", 0.0)), time_in_park - float(_bus.get("t0", time_in_park))))
	if bus_log.size() > 400:
		bus_log.pop_front()
	var goal: Vector2i = _bus.get("goal", ParkMap.NO_CELL)
	var leaving: bool = _bus.get("leaving", false)
	_bus = {}
	hidden = false
	thoughts["bus"] = true
	if party != null:
		for f in party.followers():
			if is_instance_valid(f) and not f.dead:
				f.thoughts["bus"] = true   # everyone aboard rode, not only the one who planned it
	position = Game.map.cell_center(c) + _offset
	state = S.LEAVE if leaving else S.WALK
	if goal != ParkMap.NO_CELL and _walk_route(goal):
		return
	if leaving:
		_exit_park()
	else:
		_goal_building = null
		_choose_destination()


## Stops waiting and walks instead (if they can).
func _give_up_bus() -> void:
	var goal: Vector2i = _bus.get("goal", ParkMap.NO_CELL)
	var leaving: bool = _bus.get("leaving", false)
	_drop_bus()
	state = S.LEAVE if leaving else S.WALK
	if goal != ParkMap.NO_CELL and _walk_route(goal):
		return
	if leaving:
		_exit_park()
	else:
		_goal_building = null
		_choose_destination()


## Forgets a bus trip (and their place in the stop's queue).
func _drop_bus() -> void:
	var stop := _bus_from()
	if is_instance_valid(stop):
		stop.queue.erase(self)
	_bus = {}


## From a cell off the paths: the cells to walk, the last of them on a path,
## over open ground only. Empty if no path is within `WAY_BACK_CELLS` that way.
const WAY_BACK_CELLS := 600
func _way_to_paths(from: Vector2i) -> Array[Vector2i]:
	var map := Game.map
	var g := map.visitor_graph
	var prev := {from: from}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size() and queue.size() < WAY_BACK_CELLS:
		var c := queue[head]
		head += 1
		for dir in ParkMap.DIRS4:
			var o: Vector2i = c + dir
			if prev.has(o) or not map.in_bounds(o) or map.fence_between(c, o) > 0.0:
				continue
			var on_path := g.has_point(map.idx_v(o))
			if not on_path and not map.is_walkable(o):
				continue
			prev[o] = c
			if on_path:
				var out: Array[Vector2i] = []
				while o != from:
					out.push_front(o)
					o = prev[o]
				return out
			queue.append(o)
	return []


## A walking route to `c` along the paths: the cells to walk through, handed
## to the kernel, which walks it (through each cell's middle moved by
## `_offset`, this guest's own place on the path's width).
func _walk_route(c: Vector2i) -> bool:
	var map := Game.map
	var g := map.visitor_graph
	var my := map.world_to_cell(position)
	var from_id := map.idx_v(my) if map.in_bounds(my) else -1
	var lead_in := PackedInt64Array()
	if from_id < 0 or not g.has_point(from_id):
		if g.get_point_count() == 0:
			return false
		# Off the paths (the one underfoot was taken up): back to the nearest
		# he can walk to without crossing a fence, water or a building. Only
		# with none in reach does he make straight for the closest.
		var back := _way_to_paths(my) if from_id >= 0 else ([] as Array[Vector2i])
		if back.is_empty():
			from_id = g.get_closest_point(Vector2(my))
			lead_in.append(from_id)
		else:
			from_id = map.idx_v(back[-1])
			for k in back.size() - 1:
				lead_in.append(map.idx_v(back[k]))
	if not map.in_bounds(c):
		return false
	var to_id := map.idx_v(c)
	if not g.has_point(to_id):
		return false
	var ids := g.get_id_path(from_id, to_id)
	if ids.is_empty():
		return false
	if not lead_in.is_empty():
		lead_in.append_array(ids)
		ids = lead_in
	GuestDraw.kernel.set_route_cells(_gid, ids, map.n, Game.CELL, _offset.x, _offset.z)
	_route_version = map.graph_version
	_goal_cell = c
	return true


## Points of the route still ahead.
func _route_n() -> int:
	return int(GuestDraw.kernel.get_f(_gid, GuestDraw.ROUTE_N))


func _clear_route() -> void:
	GuestDraw.kernel.clear_route(_gid)


## One guest's walk along the route, by hand (tests): `dt` seconds of it, and
## what the end of the route or a change to the paths calls for. In the game
## the kernel's `step` walks everyone. What is left of a step past a waypoint
## goes on toward the next one, so a long step (a fast game speed) loses no ground.
func _move(dt: float) -> void:
	_stepped(GuestDraw.kernel.walk_one(_gid, dt, Game.map.graph_version))


## The paths have changed since the route was planned: a new one to the same
## place, or none (then they are where they can get to).
func _reroute() -> void:
	if _walk_route(_goal_cell):
		return
	_clear_route()
	if state == S.LEAVE or state == S.FLEE:
		_exit_park()
		return
	_goal_building = null
	_arrive()


func _arrive() -> void:
	# At the stop: wait for the bus (even on the way out).
	if not _bus.is_empty() and state != S.RIDE and state != S.WAIT_BUS:
		var stop := _bus_from()
		if is_instance_valid(stop) and Game.map.world_to_cell(position) == Game.staff.stop_walk_cell(stop):
			_bus["at"] = time_in_park
			state = S.WAIT_BUS
			_wait = BUS_PATIENCE
			stop.queue.append(self)
			return
		_drop_bus()
	match state:
		S.LEAVE, S.FLEE:
			_exit_park()
		_:
			if _goal_building != null and is_instance_valid(_goal_building):
				var b := _goal_building
				var kind: String = b.data.get("kind", "")
				var serves: String = _use if _use != "" else String(b.data.get("serves", ""))
				# A day guest ducking into the resort out of the rain just waits in the lobby.
				if kind == "resort" and _use == "" and room != b:
					_use = "shelter"
					serves = _use
				if b.data.has("balloon"):
					_queue_balloon(b)
					return
				match kind:
					"tour":
						state = S.QUEUE
						_wait = 80.0
						b.queue.append(self)
					"shelter":
						state = S.PAUSE
						_wait = 10.0
						energy = minf(1.0, energy + 0.15)
						_goal_building = null
					_:
						if not _begin_service(b, serves):
							return
						state = S.USE
						_wait = 4.0
						activity = "At the %s" % b.display_name()
						match serves:
							"meal":
								_wait = 10.0
								activity = "Eating at the %s" % b.display_name()
							"shelter":
								_wait = 10.0
								activity = "Sheltering in the hotel lobby"
							"rest":
								_wait = 10.0
								activity = "Resting at the %s" % b.display_name()
							"museum":
								_wait = 15.0
								activity = "Touring the Fossil Museum"
							"play":
								_wait = Game.PLAY_TIME
								activity = ("Playing at the %s" if age_group == "Child" else "Watching the children at the %s") % b.display_name()
							"view":
								_deck_walk = _way_time(Deck.way_of(b))
								_wait = float(b.data["view"]["time"]) + _deck_walk * 2.0
								# Up on the deck or down in the dome they are seen there (Deck).
								hidden = Deck.of(b) == null
								activity = "Down in the viewing dome" if kind == "dome_entrance" else "Up the viewing tower"
							"room":
								_wait = 25.0
								hidden = true
								activity = "Resting in %s room" % his()
							"first_aid":
								_wait = 15.0
								hidden = true
								activity = "Being treated at the %s" % b.display_name()
								if Game.medical != null:
									Game.medical.reached(Game.medical.case_of(self), b)
						service_duration = _wait
			else:
				_goal_building = null
				state = S.PAUSE
				_wait = rng.randf_range(3.0, 9.0)
				if plan == "show":
					_wait = rng.randf_range(SHOW_WATCH.x, SHOW_WATCH.y)
					_show_left = SHOW_LONGEST - _wait
				_platform = _platform_here()


## How long the party takes over a way, one way (0 with none).
func _way_time(way: Way) -> float:
	if way == null:
		return 0.0
	return minf(way.length / WAY_SPEED, WAY_LONGEST) + WAY_LAG * (party_size() - 1)


## The Viewing Platform beside the path cell they have stopped on, if the
## whole party fits on its landing.
func _platform_here() -> Building:
	var map := Game.map
	var c := map.world_to_cell(position)
	for d in ParkMap.DIRS4:
		var b := map.building_at(c + d)
		if b != null and b.data.get("kind", "") == "viewing":
			var deck := Deck.of(b)
			if deck != null and deck.free_spots() >= party_size():
				# A while longer than a glance from the path: they climbed up for it.
				_deck_walk = _way_time(deck.way)
				_wait += 4.0 + _deck_walk * 2.0
				return b
	return null


func _leave_queue() -> void:
	if state == S.WAIT_BUS or not _bus.is_empty():
		_drop_bus()
	if state == S.QUEUE and is_instance_valid(_goal_building):
		_goal_building.queue.erase(self)
	if state == S.QUEUE:
		_goal_building = null


# --- Resort ------------------------------------------------------------------

## Near the end of their visit, a guest may decide to stay at the resort.
func _consider_resort() -> void:
	_considered_resort = true
	if age_group == "Child":
		return
	var best: Building = null
	var best_d := INF
	for b in Game.buildings:
		if b.data.get("kind", "") != "resort" or b.vacancies() <= 0 or b.broken:
			continue
		if Game.map.access_cells(b, "visitor").is_empty():
			continue
		var d := position.distance_squared_to(b.center())
		if d < best_d:
			best_d = d
			best = b
	if best == null:
		return
	var plan := resort_plan(best)
	if rng.randf() >= float(plan["chance"]):
		# The room price already cut the chance of booking. Refusing one well
		# over fair is a mild mark, the same as a shop. Paying the rate he
		# chose does not mark the park down.
		if float(plan["price_ratio"]) > 1.3 and happiness > 0.6:
			best.refusals += 1
			_gripes["pricey_room"] = true
			thoughts["pricey_room"] = true
		return
	if int(plan["nights"]) <= 0 or not _go_to(best):
		return
	nights = int(plan["nights"])
	stay_reasons.assign(plan["reasons"])
	staying = true
	room = best
	best.occupants.append(self)
	_pay(best, nights * best.price)
	# Rupert's hotel by the sea runs better (Plot): the gain is the park's, not the guest's cost.
	var extra := Plot.room_bonus(best, nights * best.price)
	if extra > 0:
		best.revenue += extra
		best.income_today += extra
		Game.earn(extra, "Resort")
	# They go home after the last night: the rest of today plus `nights` more days.
	max_time = time_in_park + nights * Game.DAY_LENGTH
	# One room for the whole party.
	if party != null:
		for f in party.followers():
			f.staying = true
			f.room = best
			f.nights = nights
			f.stay_reasons.assign(stay_reasons)
			f.max_time = f.time_in_park + nights * Game.DAY_LENGTH


## How a guest decides whether to book and for how long. Returns
## {"chance": 0..1, "nights": n, "reasons": [lines], "price_ratio": r}.
##
## Chance of booking: rises with happiness (none below 45%), is higher for
## tourists than locals, and falls as the room price rises above fair.
## Nights: 1, plus up to 2 for how much they enjoyed the park, plus up to 2 for
## what they still want to see (species not yet seen, the safari tour), plus 1
## for tourists; minus 1 for every third over the fair price, plus 1 for a
## bargain. Locals stay 1 night at most, nobody more than 5, and never more
## than they can afford.
func resort_plan(b: Building) -> Dictionary:
	var r := float(b.price) / maxf(1.0, b.fair_price())
	var chance := clampf((happiness - 0.45) * 2.0, 0.0, 1.0)
	chance *= 1.3 if origin == "Tourist" else 0.35
	chance *= clampf(1.6 - 0.6 * r, 0.0, 1.2)
	var reasons: Array[String] = ["1 night to start"]
	var n := 1
	var enjoy := roundi(clampf((happiness - 0.55) / 0.45, 0.0, 1.0) * 2.0)
	if enjoy > 0:
		n += enjoy
		reasons.append("+%d enjoyed the park (happiness %d%%)" % [enjoy, int(happiness * 100.0)])
	var unseen: Array[String] = []
	var seen := species_seen()
	for sp: String in Game.species_on_show():
		if not seen.has(sp):
			unseen.append(String(Game.SPECIES[sp]["name"]))
	var novelty := 0
	if not unseen.is_empty():
		novelty = 1 if unseen.size() < 3 else 2
		reasons.append("+%d still wants to see: %s" % [novelty, ", ".join(unseen)])
	if novelty < 2 and not rode_tour:
		for t in Game.buildings:
			if t.data.get("kind", "") == "tour" and t.tour_open:
				novelty += 1
				reasons.append("+1 hasn't ridden the safari tour yet")
				break
	n += novelty
	if origin == "Tourist":
		n += 1
		reasons.append("+1 tourist: traveled a long way")
	var penalty := maxi(0, roundi((r - 1.0) * 3.0))
	if penalty > 0:
		n -= penalty
		reasons.append("-%d room price $%d is above the fair $%d" % [penalty, b.price, b.fair_price()])
	elif r <= 0.7:
		n += 1
		reasons.append("+1 bargain room price")
	if origin == "Local" and n > 1:
		n = 1
		reasons.append("lives nearby: 1 night at most")
	if n > MAX_NIGHTS:
		n = MAX_NIGHTS
		reasons.append("%d nights at most" % MAX_NIGHTS)
	n = maxi(n, 1)
	var afford := int(cash * 0.9) / maxi(1, b.price)
	if afford < n:
		n = afford
		reasons.append("budget ($%d) only covers %d night%s" % [cash, afford, "" if afford == 1 else "s"])
	return {"chance": chance, "nights": n, "reasons": reasons, "price_ratio": r}


func _release_room() -> void:
	if is_instance_valid(room):
		room.occupants.erase(self)
	room = null


# --- Safari tour -------------------------------------------------------------

func board_tour(station: Building) -> void:
	state = S.RIDE
	hidden = true
	_goal_building = null
	if is_instance_valid(station):
		if station.price > 0:
			_pay(station, mini(station.price * party_size(), cash))
		station.customers += party_size()


func finish_tour(drop: Vector2i) -> void:
	hidden = false
	rode_tour = true
	thoughts["tour"] = true
	amenity = minf(0.2, amenity + 0.05)
	position = Game.map.cell_center(drop) + _offset
	state = S.WALK
	if party != null:
		for f in party.followers():
			f.rode_tour = true
			f.thoughts["tour"] = true
			f.amenity = minf(0.2, f.amenity + 0.05)
	_choose_destination()


# --- Leaving -----------------------------------------------------------------

## The park has closed (Game.closed): the party makes for the gate. Those with
## much of their day still ahead mind it (thought "sent_home", Value).
func _sent_home() -> void:
	if time_in_park < max_time * 0.7:
		thoughts["sent_home"] = true
		if party != null:
			for f in party.followers():
				f.thoughts["sent_home"] = true
	_leave()


func _leave() -> void:
	state = S.LEAVE
	plan = "leave"
	_goal_building = null
	hidden = false
	if not _route_out():
		_exit_park()


## Heads for the way out: the nearest entrance's gate (in a straight line),
## else another one they can reach. False if no gate can be reached.
func _route_out() -> bool:
	var map := Game.map
	var gates := map.gates()
	var here := position
	gates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return map.cell_center(a).distance_squared_to(here) < map.cell_center(b).distance_squared_to(here))
	for g in gates:
		if _route_to_cell(g):
			return true
	return false


## Called when an entrance moves or opens: anyone on their way out heads for
## the nearest way out.
func reroute_exit() -> void:
	if state == S.LEAVE or state == S.FLEE:
		if not _route_out():
			_exit_park()


func _exit_park() -> void:
	if dead:
		return
	dead = true
	_release_room()
	_drop_bus()
	# The party leaves together.
	if party != null:
		if party.leader == self:
			for f in party.followers():
				f._exit_park()
		party.members.erase(self)
	if fear <= 0.0 and excitement < 0.25:
		thoughts["few_dinos"] = true
	_taste_verdict()
	_update_happiness()
	if log_exits:
		exit_log.append({"reach": reach, "time": time_in_park, "nights": nights, "seen": species_seen(), "happy": happiness,
			"spent": total_spent(), "bus": thoughts.has("bus"), "tour": rode_tour, "museum": _visited_museum, "view": _viewed,
			"age": age_group, "lead": party == null or party.leader == self, "exc": excitement, "parts": parts.duplicate(), "taste": taste,
			"impulse": impulse_stops, "need_stops": need_stops})
	Game.visitor_left(self)
	GuestDraw.set_flag(_gid, GuestDraw.IN_PARK, false)
	queue_free()


## A dinosaur's blow. Most guests survive the first, badly hurt (an emergency:
## see Medical); the rest are killed outright.
func take_damage(_amount: float, attacker: Node) -> void:
	if dead:
		return
	if emergency == "" and not hidden and Game.medical != null and rng.randf() < Medical.MAUL_SURVIVE:
		collapse("mauled")
		lie = -1.45
		if attacker is Dinosaur:
			var d := attacker as Dinosaur
			d.hunger = maxf(0.0, d.hunger - 0.25)
		return
	_killed()


## The helicopter's gun on him (Matt, 2026-12-09): `Game.SHOT_HP` of it kills,
## with all that a guest's death costs the park.
func shot(amount: float) -> void:
	if dead or hidden:
		return
	health -= amount / Game.SHOT_HP
	if health <= 0.0:
		_killed()


func _killed() -> void:
	if dead:
		return
	dead = true
	_leave_queue()
	_release_room()
	if party != null:
		party.remove(self)
	Game.visitor_killed(self)
	GuestDraw.set_flag(_gid, GuestDraw.IN_PARK, false)
	queue_free()


# --- Emergencies ---------------------------------------------------------------

## The everyday chance of being taken ill (Medical.GUEST_DAYS_PER_EMERGENCY: one
## in a thousand for a day in the park): higher for seniors, the worn out and
## the parched, and in the heat of a clear afternoon, lower for children. A
## collapse that a fright set off (`_fright_t`) is separate and comes on top.
func _roll_emergency(tdt: float) -> void:
	if Game.medical == null:
		return
	if _fright_t >= 0.0:
		_fright_t -= tdt
		if _fright_t < 0.0:
			collapse("fright_fall" if state == S.FLEE and rng.randf() < 0.5 else "panic")
		return
	var hot := Game.events != null and Game.events.weather == "clear" and Game.day_time > 0.35 and Game.day_time < 0.7
	var risk := 1.5 if hot else 1.0
	if age_group == "Senior":
		risk *= 2.5
	elif age_group == "Child":
		risk *= 0.6
	if energy < 0.15:
		risk *= 2.0
	if thirst > 0.85:
		risk *= 2.0
	Medical.risk_seconds += risk * tdt
	if rng.randf() >= Medical.base_rate() * risk * tdt:
		return
	var kinds: Array[String] = ["fall", "allergy", "asthma"]
	if hot or thirst > 0.85:
		kinds.append_array(["faint", "faint"])
	if age_group == "Senior":
		kinds.append_array(["heart", "fall"])
	elif age_group == "Adult" and rng.randf() < 0.15:
		kinds.append("heart")
	collapse(kinds[rng.randi() % kinds.size()])


## Something has happened to them (a Medical.KINDS key): they go down where
## they are and wait for help.
func collapse(kind: String) -> void:
	if emergency != "" or dead or hidden or Game.medical == null:
		return
	emergency = kind
	_leave_queue()
	_drop_bus()
	_clear_route()
	_goal_building = null
	_use = ""
	activity = ""
	state = S.DOWN
	lie = -1.45
	bob = 0.0
	stride = 0.0
	Game.medical.report(self, kind)


## A patient's time in the clinic is up (the kernel's TREATED). (One helped
## along to the clinic walks the route like anyone, at half the pace; one who
## is down or carried waits: the kernel's `stepSolo`.)
func _treated() -> void:
	hidden = false
	activity = ""
	_goal_building = null
	_use = ""
	_service_party.clear()
	Game.medical.treated_at_clinic(self)


## Lost the way to the clinic (the kernel's LOST): down again, and help is sent.
func _lost_way() -> void:
	state = S.DOWN
	lie = -1.45
	Game.medical.redispatch(self)


## Treated and well enough to carry on with their day.
func stand_up() -> void:
	emergency = ""
	hidden = false
	activity = ""
	lie = 0.0
	_goal_building = null
	_use = ""
	thoughts["treated"] = true
	energy = maxf(energy, 0.5)
	state = S.WALK
	if not is_follower():
		_choose_destination()


## Walks (slowly, helped by their party) to the clinic `b`. False if they can't.
func help_to(b: Building) -> bool:
	var cells := Game.map.access_cells(b, "visitor")
	if hidden or cells.is_empty() or not _walk_route(cells[0]):
		return false
	_goal_building = b
	_use = "first_aid"
	state = S.WALK
	return true


## Lifted into a paramedic's buggy or the air ambulance.
func carry_off(what: String) -> void:
	hidden = true
	state = S.RIDE
	activity = what
	lie = 0.0
	_clear_route()


## Brought to the clinic (or flown to hospital) and looked after; they go home.
func to_hospital(by_air: bool) -> void:
	emergency = ""
	thoughts["airlifted" if by_air else "treated"] = true
	_go_home_with_party()


## Nobody reached them in time: an ambulance from the mainland takes them away.
func evacuate() -> void:
	emergency = ""
	_no_help = true
	thoughts["no_help"] = true
	_go_home_with_party()


func die_of_wounds() -> void:
	emergency = ""
	_killed()


## The rest of the party goes too.
func _go_home_with_party() -> void:
	if party != null and is_follower():
		var lead := party.leader
		if lead.state != S.LEAVE and lead.state != S.FLEE:
			lead._leave()
	_exit_park()


## They saw a guest collapse; `helped` if help reached them in time.
func saw_emergency(helped: bool) -> void:
	if helped:
		thoughts["medic_quick"] = true
	else:
		_saw_no_help = true
		thoughts["no_medic"] = true
		thoughts.erase("medic_quick")


## A member of their party is down: the leader (and so the party) stays by
## them until help has come. True while they do. By hand (tests): in the game
## `Party.sync` sees to the start and the end of it (`_sync_stand_by`) and the
## kernel's `step` to keeping within a step of them.
func _stand_by(dt: float) -> bool:
	_sync_stand_by()
	if not _standing_by:
		return false
	GuestDraw.kernel.stand_by_one(_gid, dt)
	return true


## Whether one of the party is down and this guest, who leads it, stays by
## them: what starts and ends with that, and who it is, for the kernel (the
## row's STANDBY).
func _sync_stand_by() -> void:
	if emergency != "":
		return
	var down: Visitor = null
	if party != null and state != S.FLEE and state != S.LEAVE and not hidden:
		for m in party.members:
			if m != self and is_instance_valid(m) and not m.dead and m.emergency != "" and not m.hidden:
				down = m
				break
	if down == null:
		if _standing_by:
			_standing_by = false
			GuestDraw.kernel.set_f(_gid, GuestDraw.STANDBY, -1.0)
			activity = ""
			if state == S.USE:
				state = S.WALK
				_choose_destination()
		return
	if not _standing_by:
		_standing_by = true
		_leave_queue()
		_drop_bus()
		_clear_route()
		_goal_building = null
	state = S.USE
	activity = "Staying with %s, who needs first aid" % down.first_name
	GuestDraw.kernel.set_f(_gid, GuestDraw.STANDBY, down._gid)


## Walk mode: the park's owner stops for a chat. A lasting lift, once per guest.
## True if it was the first time.
func meet_owner() -> bool:
	if met_owner:
		return false
	met_owner = true
	thoughts["met_owner"] = true
	_update_happiness()
	return true


# --- Meshes ------------------------------------------------------------------

static func meshes() -> Array[ArrayMesh]:
	return Person.meshes()


## What they say when the player talks to them (walk mode): a pressing need,
## else what is on their mind (`Speech.guest_id`, another thing each time).
func speech() -> String:
	return Speech.guest_text(self)


# --- Balloon ride ------------------------------------------------------------
# A party queues at a Balloon Ride field; its Balloon (entities/balloon.gd)
# boards it, flies it (they see from Building.view_eye: the basket) and lands it.

func _queue_balloon(b: Building) -> void:
	state = S.QUEUE
	_wait = 90.0
	b.queue.append(self)


func board_balloon(b: Building) -> void:
	b.queue.erase(self)
	state = S.USE
	hidden = true
	_wait = 240.0   # the balloon lands them well before; this only frees them if it vanishes
	activity = "Floating over the park by balloon"
	var fare := mini(b.price * party_size(), cash)
	if fare > 0:
		cash -= fare
		spent["Tours"] = int(spent.get("Tours", 0)) + fare
		b.revenue += fare
		b.income_today += fare
		Game.earn(fare, "Tours")
	b.customers += party_size()


func finish_balloon(drop: Vector2i) -> void:
	hidden = false
	activity = ""
	_goal_building = null
	position = Game.map.cell_center(drop) + _offset
	var group: Array[Visitor] = [self]
	if party != null:
		group.append_array(party.followers())
	for g in group:
		g._viewed = true
		g.thoughts["balloon"] = true
		g.amenity = minf(0.2, g.amenity + 0.04)
	state = S.WALK
	_choose_destination()


# --- Decorations --------------------------------------------------------------

## Decorations within Game.SCENERY_NEAR (looked for every two seconds): each
## kind seen for the first time adds to the visit (`Game.scenery_gain`) and
## leaves its thought. The first planted one he passes is judged for its care.
func _notice_scenery() -> void:
	if not in_sim:
		look_about()
	var at := position
	var near := Game.SCENERY_NEAR * Game.SCENERY_NEAR
	for j in GuestDraw.kernel.near(GuestDraw.GARDENS, at, Game.SCENERY_NEAR + NEAR_SLACK):
		var bv: Variant = _gardens[j]
		if not is_instance_valid(bv):
			continue
		var b: Building = bv
		if at.distance_squared_to(b.center()) > near:
			continue
		var planted: bool = b.data.get("tend", false)
		if not _scenery.has(b.type):
			_scenery[b.type] = true
			_saw_garden = true
			if not (planted and thoughts.has("neglected_garden")):
				thoughts[String(b.data["scenery"])] = true
		if planted and _garden_care < 0.0 and Game.staff != null:
			_garden_care = Game.staff.grounds.care(b)
			if _garden_care < 0.35:
				thoughts.erase("garden")
				thoughts["neglected_garden"] = true
