class_name SecurityCart
extends Medic
## The Security Post's patrol cart and its officer (Matt, 2026-12-10: "add a
## security cart"). It is the paramedics' buggy over again (Medic: the same
## driving, the same calls for the owner at the wheel) with other work:
##   - Security sends it to a guest making a scene (Security.scenes) at posts
##     within Security.CART_REACH: it drives to the door and the officer
##     settles it.
##   - With a dangerous dinosaur loose in its post's reach it drives to the
##     guests nearest it, and counts as a guard there (Staff.guard_near).
## Otherwise it stands at its post. It is the post's third employee.

const ARRIVE := 7.0

var settled := 0
var _look := 0.0
var _ward := ParkMap.NO_CELL

static var _cart_mesh: ArrayMesh


func _new_profile() -> NpcProfile:
	return NpcProfile.new(Person.TYPE_GUARD)


func _title() -> String:
	return "Security cart: %s" % profile.first_name


func crew_word() -> String:
	return "security officer"


func _art_key() -> String:
	return "security_cart" if ResourceLoader.exists("res://assets/environment/security_cart.res") else "medic_buggy"


func _shared_mesh() -> ArrayMesh:
	if _cart_mesh == null:
		var mb := MeshBuilder.new()
		mb.add_art(_art_key(), Transform3D.IDENTITY)
		_cart_mesh = mb.commit()
	return _cart_mesh


func setup(post: Building) -> void:
	super.setup(post)
	status = "At the post"


func assign(c: Dictionary) -> void:
	if pilot != null:
		pilot.say("Security", "Boss, there's trouble in the %s. Hand her back, quick (stop, then %s)." % [(c["building"] as Building).display_name(), Keys.short("use")])
	case = c
	phase = "go"
	_route.clear()
	_repath = 0.0
	_parked = false


func dismiss() -> void:
	if pilot != null:
		pilot.leave_controls()
	drive.retire()
	Audio.detach_loop(self)


func take_over(pl: Player) -> String:
	var doing := busy_with()
	pilot = pl
	_took_over()
	if doing != "":
		return "Boss, I'm %s. ... If you insist. She's yours, but be quick." % (doing.left(1).to_lower() + doing.substr(1))
	return "The cart's all yours, boss."


func lines() -> Array[String]:
	return [status, "From the %s" % home.display_name() if is_instance_valid(home) else "", "Scenes settled: %d" % settled]


func _work(dt: float) -> void:
	var sec := Game.security
	if not case.is_empty() and (sec == null or not sec.scenes.has(case) or (case["by"] != self)):
		_finish()
	if not case.is_empty():
		var b: Building = Game.live(case["building"])
		if bool(case["reached"]):
			status = "Calming a guest in the %s" % b.display_name()
			_route.clear()
			return
		status = "Driving to a scene in the %s" % b.display_name()
		var goal := _door(b)
		if Vector2(position.x, position.z).distance_to(Vector2(b.center().x, b.center().z)) < ARRIVE + b.data["size"].length() or (_route.is_empty() and _repath > 0.0):
			sec.reached(case, self)
			return
		_repath -= dt
		if _route.is_empty():
			_repath = 2.0
			if not _go_to(goal):
				sec.reached(case, self)
				return
		_drive(dt, SPEED)
		return
	# A dangerous animal loose: to the guests nearest it.
	_look -= dt
	var threat: Vector3 = Game.staff.threat_for(home) if Game.staff != null and is_instance_valid(home) else Vector3.INF
	if threat != Vector3.INF:
		status = "Seeing guests away from the loose dinosaur"
		if _look <= 0.0:
			_look = 3.0
			var best: Visitor = null
			var best_d := Guard.THREAT_NEAR * Guard.THREAT_NEAR
			for v in Game.visitors:
				if v.hidden or v.dead:
					continue
				var d := v.position.distance_squared_to(threat)
				if d < best_d:
					best_d = d
					best = v
			if best != null and best.position.distance_to(position) > 6.0:
				_go_to(Game.map.world_to_cell(best.position))
		if not _route.is_empty():
			_drive(dt, SPEED)
		_parked = false
		return
	status = "At the post"
	if not _parked:
		if _route.is_empty() and not _go_to(_park_cell()):
			_parked = true
		if _drive(dt, SPEED * 0.7):
			_parked = true


## Where it pulls up for a building: road beside it, else any ground.
func _door(b: Building) -> Vector2i:
	var cells := Game.map.access_cells(b, "road")
	if cells.is_empty():
		cells = Game.map.access_cells(b, "dino")
	if cells.is_empty():
		return Game.map.nearest_walkable(b.origin + Vector2i(-1, 0), 6)
	return cells[0]
