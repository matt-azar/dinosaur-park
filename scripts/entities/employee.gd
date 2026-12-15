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
var _pose := Person.POSE_NONE
var _attention := 0.0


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
	# Dress the plain-clothes cast locally. Their profile, voice and the
	# people at outdoor stands still come from the same saved identity.
	var outfit := person.look
	if person.variant < Person.TYPE_STAFF:
		outfit.x = Person.SHIRT_RANGER
		outfit.y = 2
		match key:
			"clinic", "lab", "hatchery":
				outfit.x = 4  # cream
				outfit.y = 0
			"food", "restaurant", "lobby", "shop":
				outfit.x = 7  # jade
			"guard", "depot":
				outfit.x = 1  # slate blue
	if seated:
		# A posed copy: the crowd mesh has no sitting pose in its shader.
		var mb := MeshBuilder.new()
		Person.bake(mb, Transform3D(Basis(), Vector3(0, -0.89 + 0.46, 0)), person.variant, outfit, true)
		var mi := MeshInstance3D.new()
		mi.mesh = mb.commit()
		_body = mi
	else:
		var body := Person.single(person.variant, outfit)
		match key:
			"store":
				_pose = Person.POSE_HIPS
			"museum", "lobby", "hall", "restaurant", "guard", "ranger":
				_pose = Person.POSE_BEHIND
		Person.set_pose(body, 0, 0, 0, _pose)
		_body = body
	_body.scale = Vector3(person.frame, person.height, person.frame)
	add_child(_body)


## Drawing only, in real time (nothing here is simulated: they exist only
## while the owner is in the room).
func _process(delta: float) -> void:
	# Faces the owner when he is near, and goes back to the work otherwise.
	if seated:
		return
	var want := _home_yaw
	var near := false
	var pl := Game.player
	if pl != null:
		var to := pl.global_position - global_position
		if Vector2(to.x, to.z).length() < 3.5:
			near = true
			want = atan2(to.x, to.z)
	if absf(angle_difference(rotation.y, want)) > 0.001:
		rotation.y = lerp_angle(rotation.y, want, minf(1.0, delta * 4.0))

	# The eyes lead the turn. Keep a steady gaze during conversation,
	# then ease back into the crowd shader's idle glances.
	if near or _attention > 0.0:
		_attention = move_toward(_attention, 1.0 if near else 0.0, delta * 5.0)
		var look := clampf(angle_difference(rotation.y, want), -0.72, 0.72)
		var body := _body as PersonBody
		var pose := Person.custom(0, 0, body.look, 0, _pose, look, _attention)
		if body.custom != pose:
			body.pose(pose)
