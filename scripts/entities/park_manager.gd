class_name ParkManager
extends StaffWalker
## An adviser on foot: the park manager from the Park Headquarters, or the
## head paleontologist from a Fossil Lab. Spends a while at the desk, then
## walks out to look at whatever the latest advice is about (or the busiest
## paths nearby) and comes back. The advice itself is the `adviser`'s
## (Game.manager, scripts/manager.gd; Game.paleo, scripts/paleontologist.gd).

## Cells from the headquarters the manager will walk to.
const WORK_RADIUS := 60
const DESK_TIME := 25.0
const LOOK_TIME := 8.0

var _desk := 0.0
var _look := 0.0
var _out := false
var _what := ""
var _desk_status := "At the desk, going over the figures"
## Whose advice this person carries.
var adviser: Advisor = null


func setup(hq: Building, who: Advisor = null, body := Person.TYPE_POLO, desk := "At the desk, going over the figures") -> void:
	home = hq
	adviser = who if who != null else Game.manager
	display_name = "%s %s" % [adviser.role(), adviser.ensure_name()] if adviser != null else "Park Manager"
	_desk_status = desk
	# The two named advisers keep their authored appearance when rehired.
	var person := NpcProfile.new(body, NpcProfile.Background.new(NpcProfile.Race.WHITE))
	person.first_name = adviser.ensure_name() if adviser != null else Manager.NAME
	person.look = Vector4i(10, 2, 1, 2) if adviser is Paleontologist else Vector4i(9, 2, 1, 1)
	_make_body(person)
	_start_at_home()
	_desk = randf() * 6.0
	status = desk


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	if _look > 0.0:
		_look -= dt
		_stand()
		rotation.y += dt * 0.4
		if _look <= 0.0:
			_out = false
			status = "Heading back to the office"
			go_home()
		return
	if _walk(dt):
		_stand()
		if _out:
			_look = LOOK_TIME
			status = "Looking into %s" % _what
			return
		_desk -= dt
		status = _desk_status
		if _desk <= 0.0:
			_desk = DESK_TIME
			_go_out()


## Walks to the place the most urgent advice is about, if it is near enough,
## else to a path cell somewhere round the office.
func _go_out() -> void:
	if not is_instance_valid(home):
		return
	var map := Game.map
	if adviser != null:
		for it: Dictionary in adviser.items:
			var show: Dictionary = it.get("show", {})
			if show.has("cell"):
				var c: Vector2i = show["cell"]
				var walk := Manager.path_near(c, 10)
				if map.in_bounds(walk) and Vector2(walk - home.origin).length() < WORK_RADIUS and route_to(walk):
					_out = true
					_what = String(it["title"]).to_lower()
					status = "Going to look into %s" % _what
					return
	var ids := map.visitor_graph.get_point_ids()
	for k in 8:
		if ids.is_empty():
			break
		var c := map.cell_of(int(ids[randi() % ids.size()]))
		if Vector2(c - home.origin).length() < WORK_RADIUS * 0.5 and route_to(c):
			_out = true
			_what = "how the guests are getting on"
			status = "Walking round the park"
			return
