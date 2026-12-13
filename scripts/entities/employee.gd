class_name Employee
extends Node3D
## Someone who works inside a building: behind the counter, at the desk, on
## the lab bench. They exist only while the owner is in the room (Interior
## makes them), but who they are is fixed by the building (`Interior.cast`):
## the same name, face and voice every visit, and after loading a save.
## They turn to whoever comes close and answer when spoken to (Player.interact).

## The room's key in Interior.ROLES ("shop", "lab"...): picks the spoken line.
var key := ""
var role := ""            # "Shopkeeper"
var display_name := ""    # "Linda, the shopkeeper"
var status := ""          # for Speech (staff lines look at it)
var profile: NpcProfile
var building: Building
var seated := false
var _body: Node3D
var _home_yaw := 0.0


func setup(b: Building, room_key: String, title: String, person: NpcProfile, at: Vector3, yaw: float, sitting := false) -> void:
	building = b
	key = room_key
	role = title
	profile = person
	seated = sitting
	display_name = "%s, the %s" % [person.first_name, title.to_lower()]
	status = title
	position = at
	rotation.y = yaw
	_home_yaw = yaw
	if seated:
		# A posed copy: the crowd mesh has no sitting pose in its shader.
		var mb := MeshBuilder.new()
		Person.bake(mb, Transform3D(Basis(), Vector3(0, -0.89 + 0.46, 0)), person.variant, person.look, true)
		var mi := MeshInstance3D.new()
		mi.mesh = mb.commit()
		_body = mi
	else:
		_body = Person.single(person.variant, person.look)
	_body.scale = Vector3(person.frame, person.height, person.frame)
	add_child(_body)


## Drawing only, in real time (nothing here is simulated: they exist only
## while the owner is in the room).
func _process(delta: float) -> void:
	# Faces the owner when he is near, and goes back to the work otherwise.
	var want := _home_yaw
	var pl := Game.player
	if pl != null and not seated:
		var to := pl.global_position - global_position
		if Vector2(to.x, to.z).length() < 3.5:
			want = atan2(to.x, to.z)
	if absf(angle_difference(rotation.y, want)) > 0.001:
		rotation.y = lerp_angle(rotation.y, want, minf(1.0, delta * 4.0))
