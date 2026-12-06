class_name CameraRig
extends Node3D
## Orbiting strategy camera.
##   WASD / arrow keys: pan       Q / E: rotate        mouse wheel: zoom
##   middle-drag: rotate and tilt                       right-drag: pan

var camera := Camera3D.new()
var target := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(48.0)
var distance := 70.0
var _want_distance := 70.0
var follow: Node3D = null   # keeps the view centred on this object until the player pans
var _rotating := false
var _panning := false


func _ready() -> void:
	camera.fov = 50.0
	camera.near = 0.3
	camera.far = 1200.0
	add_child(camera)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_want_distance = maxf(8.0, _want_distance * 0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_want_distance = minf(260.0, _want_distance * 1.12)
			MOUSE_BUTTON_MIDDLE:
				_rotating = mb.pressed
			MOUSE_BUTTON_RIGHT:
				_panning = mb.pressed
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _rotating:
			yaw -= mm.relative.x * 0.006
			pitch = clampf(pitch + mm.relative.y * 0.005, deg_to_rad(12.0), deg_to_rad(85.0))
		if _panning:
			_pan(-mm.relative.x * distance * 0.0017, mm.relative.y * distance * 0.0017)


func _process(delta: float) -> void:
	if _rotating and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_rotating = false
	if _panning and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_panning = false
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if move != Vector2.ZERO:
		var s := (20.0 + distance * 0.9) * delta
		_pan(move.x * s, move.y * s)
	if Input.is_key_pressed(KEY_Q):
		yaw += 1.6 * delta
	if Input.is_key_pressed(KEY_E):
		yaw -= 1.6 * delta
	if follow != null:
		if is_instance_valid(follow) and follow.is_inside_tree():
			target.x = lerpf(target.x, follow.position.x, minf(1.0, delta * 6.0))
			target.z = lerpf(target.z, follow.position.z, minf(1.0, delta * 6.0))
		else:
			follow = null
	distance = lerpf(distance, _want_distance, minf(1.0, delta * 10.0))
	if Game.terrain != null:
		var ground := maxf(Game.terrain.height_at(target.x, target.z), Game.WATER_LEVEL)
		target.y = lerpf(target.y, ground, minf(1.0, delta * 5.0))
	_apply()


## Moves the look-at point: `right` along the screen's right, `forward` into the screen.
func _pan(right: float, forward: float) -> void:
	follow = null
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var side := fwd.cross(Vector3.UP)
	target += side * right + fwd * forward
	var size := Game.MAP_CELLS * Game.CELL
	target.x = clampf(target.x, 0.0, size)
	target.z = clampf(target.z, 0.0, size)


## Centres the view on a world position.
func focus(p: Vector3) -> void:
	follow = null
	target = Vector3(p.x, target.y, p.z)
	_want_distance = minf(_want_distance, 60.0)


func set_distance(d: float) -> void:
	distance = d
	_want_distance = d


func _apply() -> void:
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.position = target + offset
	if Game.terrain != null:
		var floor_y := maxf(Game.terrain.height_at(camera.position.x, camera.position.z), Game.WATER_LEVEL) + 2.0
		camera.position.y = maxf(camera.position.y, floor_y)
	camera.look_at(target, Vector3.UP)
