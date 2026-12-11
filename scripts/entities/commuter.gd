class_name Commuter
extends StaffWalker
## An employee off duty (see Shifts): on his way in to relieve the one at work,
## on his way back to where he sleeps, or out in the park on his own time
## (a meal, a drink, the shops, a decoration, a stroll). Drawing and a few
## dollars at the venues only: the work is done by the one on duty.

const WALK := 1.8

enum Go { TO_WORK, TO_BED, OUTING, AT_OUTING }

var go := Go.TO_BED
## What he does, for his name and the inspector ("Cleaner", "Ranger"...).
var job := ""
## TO_WORK: the employee he relieves (a walker, a Cleaner, a Vehicle or a cart).
var worker: Node3D = null
## Where he sleeps: an Employee Lodge or a Resort Hotel, null for the mainland.
var bed: Building = null
var bed_cell := ParkMap.NO_CELL
## OUTING / AT_OUTING: where he is going on his own time (null: a stroll).
var venue: Building = null
var stroll_cell := ParkMap.NO_CELL
var stay := 0.0
var _retarget := 0.0
var _routed := false


func setup(person: NpcProfile, what: String, at: Vector3, sleeps: Building, sleep_cell: Vector2i) -> void:
	off_path = true
	job = what
	_make_body(person)
	display_name = "%s %s" % [what, person.first_name]
	position = at
	position.y = Game.map.ground_y(at.x, at.z)
	bed = sleeps
	bed_cell = sleep_cell
	home = sleeps


## Where he lives, for the inspector.
func lives() -> String:
	return "Lives at the %s" % bed.display_name() if is_instance_valid(bed) else "Comes over from the mainland"


## Off to work: walks to `w` (or to its building's door, for a vehicle).
func relieve(w: Node3D) -> void:
	worker = w
	go = Go.TO_WORK
	visible = true
	_routed = false
	_retarget = 0.0


func head_home() -> void:
	go = Go.TO_BED
	worker = null
	venue = null
	visible = true
	_routed = false


func go_out(b: Building, c: Vector2i) -> void:
	go = Go.OUTING
	venue = b
	stroll_cell = c
	visible = true
	_routed = false


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	match go:
		Go.TO_WORK:
			if not is_instance_valid(worker):
				head_home()
				return
			status = "On his way in to take over from %s" % Shifts.name_of(worker)
			_retarget -= dt
			if _retarget <= 0.0:
				_retarget = 2.0
				var c := Shifts.meet_cell(worker)
				if c != ParkMap.NO_CELL and (c != _goal or _route.is_empty()) and cell() != c:
					if not route_to(c):
						_route.clear()
			if _walk(dt, WALK):
				_stand()
		Go.TO_BED:
			status = "Off duty, on his way back to %s" % ("the boat for the mainland" if not is_instance_valid(bed) else "the %s" % bed.display_name())
			if not _routed:
				_routed = true
				if bed_cell == ParkMap.NO_CELL or not route_to(bed_cell):
					_route.clear()
			if _walk(dt, WALK):
				_gone()
		Go.OUTING:
			if venue != null and not is_instance_valid(venue):
				head_home()
				return
			var c := stroll_cell
			if venue != null:
				c = Shifts.door(venue)
				status = "Off duty, on his way to the %s" % venue.display_name()
			else:
				status = "Off duty, taking a walk round the park"
			if not _routed:
				_routed = true
				if c == ParkMap.NO_CELL or not route_to(c):
					head_home()
					return
			if _walk(dt, WALK):
				_arrive()
		Go.AT_OUTING:
			stay -= dt
			_stand()
			if stay <= 0.0:
				head_home()


## At the venue: inside for a meal (out of sight), at the counter or looking
## about otherwise; pays the posted price like anyone.
func _arrive() -> void:
	go = Go.AT_OUTING
	if venue == null or not is_instance_valid(venue):
		stay = randf_range(10.0, 20.0)
		status = "Off duty, watching the park go by"
		return
	var serves := String(venue.data.get("serves", ""))
	stay = float(Shifts.STAYS.get(serves, 16.0)) * randf_range(0.8, 1.3)
	if venue.broken:
		stay = 2.0
		return
	if Visitor.SPEND_CATEGORIES.has(serves) and serves != "room" and venue.price > 0:
		venue.revenue += venue.price
		venue.income_today += venue.price
		venue.customers += 1
		Game.earn(venue.price, String(Visitor.SPEND_CATEGORIES[serves]))
	if Interior.has_room(venue) and serves in ["meal", "souvenir", "museum"]:
		visible = false
	status = "Off duty, at the %s" % venue.display_name()
	var to := venue.position - position
	rotation.y = atan2(to.x, to.z)


func _gone() -> void:
	if Game.staff != null and Game.staff.shifts != null:
		Game.staff.shifts.dropped(self)
	if Game.selected == self:
		Game.select(null)
	queue_free()
