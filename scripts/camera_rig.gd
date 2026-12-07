class_name CameraRig
extends Node3D
## Orbiting strategy camera.
##   Pan:    left-drag (the map follows the mouse), WASD / arrow keys
##   Rotate: Q / E, Ctrl + left-drag, middle-drag or Alt + left-drag (left-right)
##   Tilt:   Z / C or Page Up / Page Down, Ctrl / Alt + left-drag or middle-drag (up-down), Shift + wheel
## A left press only becomes a drag after the mouse moves a few pixels, so a
## plain click still reaches the build tool as "inspect" (see `was_dragged`).
##   Zoom:   mouse wheel, + / -        Top-down view: V        Reset view: Home
## (While an area tool is active BuildTool takes the plain wheel to resize its
## brush; Ctrl + wheel still zooms.)

const MIN_PITCH := deg_to_rad(8.0)
const MAX_PITCH := deg_to_rad(89.5)   # just short of straight down, so look_at stays stable
const DEFAULT_PITCH := deg_to_rad(48.0)
const DEFAULT_DISTANCE := 70.0

var camera := Camera3D.new()
var target := Vector3.ZERO
var yaw := 0.0
var pitch := DEFAULT_PITCH
var distance := DEFAULT_DISTANCE
var follow: Node3D = null   # keeps the view centred on this object until the player pans
var lift := 0.0   # how far above the ground the look-at point sits (screenshots)
var _want_distance := DEFAULT_DISTANCE
var _want_yaw := 0.0
var _want_pitch := DEFAULT_PITCH
var _home_yaw := 0.0
var _rotating := false
var _panning := false
var _left_down := false
var _left_orbit := false
var _press_pos := Vector2.ZERO
## True if the current (or last) left press moved far enough to be a camera drag.
var was_dragged := false

const DRAG_START := 6.0


func _ready() -> void:
	camera.fov = 50.0
	camera.near = 0.3
	camera.far = 1200.0
	add_child(camera)
	_want_yaw = yaw
	_want_pitch = pitch
	_home_yaw = yaw
	_apply()


## Sets the view immediately (no easing).
func set_view(new_yaw: float, new_pitch: float, new_distance := -1.0) -> void:
	yaw = new_yaw
	_want_yaw = new_yaw
	_home_yaw = new_yaw
	pitch = clampf(new_pitch, MIN_PITCH, MAX_PITCH)
	_want_pitch = pitch
	if new_distance > 0.0:
		set_distance(new_distance)


func rotate_by(angle: float) -> void:
	_want_yaw += angle


func tilt_by(angle: float) -> void:
	_want_pitch = clampf(_want_pitch + angle, MIN_PITCH, MAX_PITCH)


func zoom_by(factor: float) -> void:
	_want_distance = clampf(_want_distance * factor, 8.0, 260.0)


## Toggles between looking straight down and the normal angle.
func toggle_top_down() -> void:
	_want_pitch = DEFAULT_PITCH if _want_pitch > deg_to_rad(80.0) else MAX_PITCH


func reset_view() -> void:
	_want_yaw = _home_yaw + roundf((_want_yaw - _home_yaw) / TAU) * TAU
	_want_pitch = DEFAULT_PITCH
	_want_distance = DEFAULT_DISTANCE


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					if mb.shift_pressed:
						tilt_by(deg_to_rad(4.0))
					else:
						zoom_by(0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					if mb.shift_pressed:
						tilt_by(deg_to_rad(-4.0))
					else:
						zoom_by(1.12)
			MOUSE_BUTTON_MIDDLE:
				_rotating = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_left_down = true
					_left_orbit = mb.ctrl_pressed or mb.alt_pressed
					_press_pos = mb.position
					was_dragged = false
				else:
					_left_down = false
					_panning = false
					if _left_orbit:
						_rotating = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		# A left press turns into a drag once the mouse has moved: plain = pan,
		# Ctrl (or Alt) = orbit.
		if _left_down and not was_dragged and mm.position.distance_to(_press_pos) > DRAG_START:
			was_dragged = true
			if _left_orbit:
				_rotating = true
			else:
				_panning = true
				_drag_pan(_press_pos, mm.position - mm.relative)
		if _rotating:
			_want_yaw -= mm.relative.x * 0.006
			_want_pitch = clampf(_want_pitch + mm.relative.y * 0.005, MIN_PITCH, MAX_PITCH)
			yaw = _want_yaw
			pitch = _want_pitch
		if _panning:
			_drag_pan(mm.position - mm.relative, mm.position)
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		_pan(pg.delta.x * distance * 0.02, -pg.delta.y * distance * 0.02)
	elif event is InputEventMagnifyGesture:
		zoom_by(1.0 / (event as InputEventMagnifyGesture).factor)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_V:
				toggle_top_down()
			KEY_HOME:
				reset_view()
			KEY_EQUAL, KEY_KP_ADD:
				zoom_by(0.8)
			KEY_MINUS, KEY_KP_SUBTRACT:
				zoom_by(1.25)


func _process(delta: float) -> void:
	if _rotating and not (Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		_rotating = false
	if _panning and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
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
		_want_yaw += 1.6 * delta
	if Input.is_key_pressed(KEY_E):
		_want_yaw -= 1.6 * delta
	if Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_PAGEUP):
		tilt_by(1.2 * delta)
	if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_PAGEDOWN):
		tilt_by(-1.2 * delta)
	if follow != null:
		if is_instance_valid(follow) and follow.is_inside_tree():
			target.x = lerpf(target.x, follow.position.x, minf(1.0, delta * 6.0))
			target.z = lerpf(target.z, follow.position.z, minf(1.0, delta * 6.0))
		else:
			follow = null
	var ease_t := minf(1.0, delta * 10.0)
	distance = lerpf(distance, _want_distance, ease_t)
	yaw = lerpf(yaw, _want_yaw, ease_t)
	pitch = lerpf(pitch, _want_pitch, ease_t)
	if Game.terrain != null:
		var ground := maxf(Game.terrain.height_at(target.x, target.z), Game.WATER_LEVEL)
		target.y = lerpf(target.y, ground + lift, minf(1.0, delta * 5.0))
	_apply()


## Moves the look-at point: `right` along the screen's right, `forward` into the screen.
func _pan(right: float, forward: float) -> void:
	follow = null
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var side := fwd.cross(Vector3.UP)
	target += side * right + fwd * forward
	var size := Game.map_cells * Game.CELL
	target.x = clampf(target.x, 0.0, size)
	target.z = clampf(target.z, 0.0, size)


## Moves the view so the ground point under `from` ends up under `to`: the
## map sticks to the mouse while dragging.
func _drag_pan(from: Vector2, to: Vector2) -> void:
	var a: Variant = _ground_point(from)
	var b: Variant = _ground_point(to)
	if a == null or b == null:
		return
	var d: Vector3 = a - b
	follow = null
	target += Vector3(d.x, 0, d.z)
	var size := Game.map_cells * Game.CELL
	target.x = clampf(target.x, 0.0, size)
	target.z = clampf(target.z, 0.0, size)
	_apply()


## Where a screen point's ray meets the horizontal plane at the view target's height.
func _ground_point(screen: Vector2) -> Variant:
	var origin := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	if dir.y > -0.02:
		return null
	var t := (target.y - origin.y) / dir.y
	return origin + dir * minf(t, 2000.0)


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
