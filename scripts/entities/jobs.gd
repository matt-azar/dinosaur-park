class_name Jobs
## What a crew's job does once it is done, whoever does it: a ranger jeep, a
## maintenance truck or the helicopter's crew (Vehicle, Helicopter), or the
## owner at the wheel or the controls (OwnerJobs). One place for each job's
## effect, price and finance line (shared mechanics item 12, 2026-12-13);
## getting there, how long it takes and when it is done stay with whoever
## does it. `you` is true when the owner did it himself: his lines in the
## news say "You" and are minor notifications; the crews' are their own.

## Game-seconds a crew's dart puts an animal down for (`Dinosaur.dart`), and
## the free top-up a ranger gives an animal he is guarding until its
## enclosure is mended.
const SLEEP := 90.0
const TOP_UP := 60.0


## Darts an animal (a crew's full dose: down at once, no fright) and pays for
## the dart. `by` is the jeep or the helicopter, which counts the animals it
## has darted from the air.
static func dart(d: Dinosaur, by: Node3D, you: bool) -> void:
	d.dart(SLEEP)
	if by is Helicopter:
		(by as Helicopter).darted += 1
	Game.charge(Game.TRANQ_COST, "Staff work")
	if you:
		Game.post("You darted %s from the %s." % [d.display_name, "helicopter" if by is Helicopter else "jeep"], "good", true)
	elif by is Helicopter:
		Game.post("%s has been darted from the helicopter." % d.display_name, "good", true)
	else:
		Game.post("%s has been tranquilized." % d.display_name, "good", true)


## Cures a sick animal and pays for the treatment.
static func treat(d: Dinosaur, you: bool) -> void:
	d.cure()
	Game.charge(Game.TREAT_COST, "Staff work")
	Game.post("You treated %s." % d.display_name if you else "%s has been treated." % d.display_name, "good", true)


## Spays or neuters an animal (`Staff.request_spay`) and pays for it.
static func spay(d: Dinosaur, you: bool) -> void:
	d.spay()
	Game.charge(Game.spay_cost(d.species), "Staff work")
	Game.post(("You had %s %s." if you else "%s has been %s.") % [d.display_name, d.spay_word()], "good", true)


## Fixes a broken-down building and pays the mechanics.
static func fix(b: Building, you: bool) -> void:
	Game.charge(Game.FIX_COST, "Staff work")
	b.set_broken(false)
	Game.post(("You fixed the %s." if you else "Mechanics fixed the %s.") % b.display_name(), "good", true)


## Pays an outside firm (a park with no mechanics: the inspector's button,
## Dave's one-click advice) to fix broken-down buildings now. False, and
## nothing fixed, if the park cannot pay for them all.
static func contract(bs: Array[Building]) -> bool:
	if bs.is_empty() or not Game.spend(bs.size() * Game.CONTRACTOR_COST, "Staff work"):
		return false
	for b in bs:
		b.set_broken(false)
	if bs.size() == 1:
		Game.post("A contractor fixed the %s." % bs[0].display_name(), "good")
	else:
		Game.post("Contractors fixed %d broken-down buildings." % bs.size(), "good")
	return true


## Mends a damaged or broken fence edge and pays for it.
static func mend(e: Vector3i) -> void:
	Game.charge(Game.REPAIR_COST, "Staff work")
	Game.map.repair_fence(e)


## Patching `n` damaged fence sections up in one go.
static func patch_cost(n: int) -> int:
	return n * Game.REPAIR_COST


## Patches damaged fence `edges` up in one go, for `patch_cost` if the park
## can pay it (false: it cannot, and is told). The Fence tool dragged along
## them and Dave's one-click repair.
static func patch(edges: Array) -> bool:
	if not Game.spend(patch_cost(edges.size()), "Staff work"):
		return false
	for e: Vector3i in edges:
		Game.map.repair_fence(e)
	return true


## Takes a sleeping animal aboard: into the jeep, out of sight, or into the
## helicopter's sling.
static func pick_up(d: Dinosaur, by: Node3D) -> void:
	d.carried = true
	if by is Helicopter:
		(by as Helicopter).sling = d
	else:
		d.visible = false
		(by as Vehicle).carrying = d


## Sets a carried animal down at `c`, out of the jeep or the sling. It counts
## as brought home (`Staff.returned`) when it was loose and `c` is in its own
## enclosure, whoever brought it.
static func set_down(d: Dinosaur, c: Vector2i, by: Node3D, you: bool) -> void:
	var map := Game.map
	if by is Helicopter:
		(by as Helicopter).sling = null
	elif by is Vehicle:
		(by as Vehicle).carrying = null
	var was_loose := d.loose
	d.place_at(c)
	var home := d.home_cell != ParkMap.NO_CELL and map.region_of(c) == map.region_of(d.home_cell) and not map.is_region_public(map.region_of(c))
	if home and was_loose and Game.staff != null:
		Game.staff.returned += 1
	if you:
		Game.post("You %s." % ("brought %s back to its enclosure" % d.display_name if home else "set %s down" % d.display_name), "good", true)
	elif by is Helicopter:
		Game.post("The helicopter lifted %s back into its enclosure." % d.display_name, "good")
	else:
		Game.post("Rangers returned %s to its enclosure." % d.display_name, "good")
