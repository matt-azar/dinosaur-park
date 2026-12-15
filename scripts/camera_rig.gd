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
## Tab enters and leaves walk mode: in the strategy view it first asks where on
## the ground the owner starts (the build tool's "walk" tool, `walk_key`), and
## Tab again starts him in the middle of the view. V there switches between third person
## (camera behind the Player) and first person, and the choice is kept. Walking, the mouse is captured and looks around; the
## wheel sets the third-person distance. Flying the helicopter the camera sits
## further back and turns with it.

const MIN_PITCH := deg_to_rad(8.0)
const MAX_PITCH := deg_to_rad(89.5)   # just short of straight down, so look_at stays stable
const DEFAULT_PITCH := deg_to_rad(48.0)
const DEFAULT_DISTANCE := 70.0
const BUILDING_HEIGHT := 7.0

var camera := Camera3D.new()
var target := Vector3.ZERO
var yaw := 0.0
var pitch := DEFAULT_PITCH
var distance := DEFAULT_DISTANCE
var follow: Node = null   # keeps the view centered on this object (a Node3D or a guest) until the player pans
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
## "orbit" (the strategy view), "third" or "first" (walking as the Player).
var mode := "orbit"
var player: Player = null
## Set by main: while it is open, the mouse is not captured.
var menu: Menu = null
## Set by main: Tab picks the owner's starting spot with its "walk" tool.
var build_tool: BuildTool = null
var _start_at := Vector3.INF   # where `walk_from` puts him
var _walk_dist := 5.0
var _walk_pitch := 0.25
var _mount: Node3D
var _mount_yaw := 0.0
var _raise := 0.0   # extra tilt to see the helicopter over what stands behind it
var _orbit_target := Vector3.ZERO
## Third person indoors with no room for the camera behind the owner: his own view, and his figure hidden.
var close_view := false
var _slope := 0.0          # the tilt of the view on a closed stair
var _far_outside := -1.0   # the camera's reach before the owner went indoors
var _scoped := false

const DRAG_START := 6.0
## The camera's usual angle of view, degrees (the rifle's scope narrows it).
const FOV := 50.0

signal walk_changed(mode: String)


## Tests set this to free the pointer as holding Alt does.
var force_free := false

func _ready() -> void:
	process_priority = 1   # Follow the vehicle after its suspension and the basket after its sway.
	camera.fov = FOV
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


## Turns the walk view at once (the owner's way went round a bend).
func turn_by(angle: float) -> void:
	yaw += angle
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


func walking() -> bool:
	return mode != "orbit"


## Tab: into walk mode, in the view last used there (`Settings.walk_view`), and back out.
func toggle_walk() -> void:
	if walking():
		if player.animal != null:
			return
		if Game.in_mission() and Game.mission.locks_walk():
			Game.post("No park view in a mission. Reach the flag.")
			return
		_set_mode("orbit")
	else:
		_set_mode("first" if Settings.walk_view == "first" else "third")


## Tab and the walk button (Matt, 2026-12-13: the player picks where on the
## ground he starts). In the strategy view the first press picks the spot (the
## build tool's "walk" tool: click the ground) and a second starts him in the
## middle of the view, as Tab did before. After a death with a hut to wake
## in, and while walking, it is `toggle_walk`.
func walk_key() -> void:
	if not walking() and build_tool != null and build_tool.tool != "walk" and player != null \
			and not player.respawn_pending():
		build_tool.set_tool("walk")
		return
	toggle_walk()


## Into walk mode with the owner standing at `p` (`Player.start_spot`), facing
## the way the view looks.
func walk_from(p: Vector3) -> void:
	if walking() or p == Vector3.INF:
		return
	_start_at = p
	toggle_walk()
	_start_at = Vector3.INF


## V while walking: third person <-> first person, without leaving walk mode. The choice is remembered.
func toggle_view() -> void:
	if not walking():
		return
	_set_mode("third" if mode == "first" else "first")
	if Settings.walk_view != mode:
		Settings.set_value("walk_view", mode)


## Tests and demos: strategy view -> third person -> first person -> strategy view.
func cycle_mode() -> void:
	match mode:
		"orbit":
			_set_mode("third")
		"third":
			_set_mode("first")
		_:
			_set_mode("orbit")


func _set_mode(to: String) -> void:
	if player == null or to == mode:
		return
	if to == "orbit":
		mode = "orbit"
		follow = null
		player.pack_open = false
		player.at_desk = false
		camera.fov = FOV
		_scoped = false
		if player.busy == "inside":
			player.leave_building()
		if player.busy == "deck":
			player.leave_deck()
		if _far_outside > 0.0:
			camera.far = _far_outside
			_far_outside = -1.0
		if player.busy == "fly" or player.busy == "drive":
			player.leave_controls()
		target = Vector3(player.position.x, target.y, player.position.z)
		player.cancel_busy()
	else:
		if mode == "orbit" and player.animal == null:
			_orbit_target = target
			var home := player.respawn_spot()
			if home != Vector3.INF:
				follow = null
				target = Vector3(home.x, target.y, home.z)
			if home == Vector3.INF and _start_at != Vector3.INF:
				follow = null
				player.position = _start_at
			else:
				var beside: Vector3 = Game.shown_at(follow) if follow != null and is_instance_valid(follow) else target
				player.place_near(beside)
			player.heading = yaw + PI
			_walk_pitch = 0.25
		elif to == "third":
			_walk_pitch = 0.25
		if to == "first":
			_walk_pitch = 0.0
		mode = to
	camera.near = 0.1 if mode == "first" else 0.3
	_rotating = false
	_panning = false
	if mode == "orbit":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_walk_process()
	walk_changed.emit(mode)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key := (event as InputEventKey).keycode
	# In a conversation the number keys ask (they are the game's speeds otherwise).
	if walking() and player != null and not player.talk.is_empty() and key >= KEY_1 and key <= KEY_9 \
			and not (get_viewport().gui_get_focus_owner() is LineEdit) and not (menu != null and menu.is_open()):
		player.choose(key - KEY_1)
		get_viewport().set_input_as_handled()
		return
	var tab := Keys.hit(key, "walk_mode")
	if not tab and not (Keys.hit(key, "view") and walking()):
		return
	if get_viewport().gui_get_focus_owner() is LineEdit or (menu != null and menu.is_open()):
		return
	if tab:
		walk_key()
	else:
		toggle_view()
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if walking():
		_walk_input(event)
		return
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
		var code := (event as InputEventKey).keycode
		if Keys.hit(code, "top_down"):
			toggle_top_down()
		elif Keys.hit(code, "reset_view"):
			reset_view()
		elif Keys.hit(code, "zoom_in"):
			zoom_by(0.8)
		elif Keys.hit(code, "zoom_out"):
			zoom_by(1.25)


func face_direction(direction: Vector3, tilt: float) -> void:
	yaw = atan2(-direction.x, -direction.z)
	_want_yaw = yaw
	_walk_pitch = tilt
	_mount = null


func _at_eye() -> bool:
	return mode == "first" or player.busy in ["view", "sleep"] or _scoping()


## The rifle at his eye (a reserve, right mouse held): the view is through the scope.
func _scoping() -> bool:
	return player != null and player.rifle != null and player.rifle.aim_k > 0.5


func _walk_input(event: InputEvent) -> void:
	if event is InputEventKey and UiKit.modal_open():
		return   # no stance, tool or sleep keys under a briefing or result
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not cursor_free():
		var mm := event as InputEventMouseMotion
		var s := 0.0035 * camera.fov / FOV
		yaw -= mm.relative.x * s
		_want_yaw = yaw
		var lo := -1.35 if _at_eye() else -0.5
		_walk_pitch = clampf(_walk_pitch + mm.relative.y * s * (-1.0 if _at_eye() else 1.0), lo, 1.3)
	elif player.animal != null:
		if event is InputEventKey and event.pressed and not event.echo and Keys.hit(event.keycode, "run"):
			player.toggle_run()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if player.rifle != null and player.rifle.sighting:
					player.rifle.zoom(true)
				elif _hotbar_live():
					player.cycle_hot(-1)
				else:
					_walk_dist = maxf(2.0, _walk_dist * 0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				if player.rifle != null and player.rifle.sighting:
					player.rifle.zoom(false)
				elif _hotbar_live():
					player.cycle_hot(1)
				else:
					_walk_dist = minf(14.0, _walk_dist * 1.12)
			MOUSE_BUTTON_LEFT:
				# A reserve on foot: fire the rifle, swing the axe or build (Player.held).
				if player.rifle != null and not cursor_free() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					player.use_held()
			MOUSE_BUTTON_RIGHT:
				# Building is on the right button (with the rifle it is the scope, held).
				if _building_in_hand() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					player.use_held(true)
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		var wild := player.rifle != null and Game.has(&"kit")   # a reserve on foot: the survival keys
		var slot := -1
		for i in 4:
			if Keys.hit(k, "slot_%d" % (i + 1)):
				slot = i
		if wild and slot >= 0 and player.busy == "":
			# The hotbar: rifle, axe, spear, a mission's darts last.
			var bar := player.hotbar()
			if slot < bar.size():
				player.set_hot(bar[slot])
			get_viewport().set_input_as_handled()
		elif Keys.hit(k, "jump"):
			# On foot Space jumps (it pauses only in the park view; in the air it climbs).
			player.jump()
		elif Keys.hit(k, "run") and (k == KEY_CAPSLOCK or (player.busy == "" and not (player.rifle != null and player.rifle.sighting and Keys.hit(k, "breath")))):
			# Running is a toggle (while sighting in, Ctrl held steadies the aim instead).
			player.toggle_run()
		elif Keys.hit(k, "sleep") and wild:
			# Sleep where he is (or wake).
			player.sleep_rough()
		elif Keys.hit(k, "inventory") and wild:
			# The inventory, as in Minecraft (I too). F uses what is in front there.
			player.pack_open = not player.pack_open
		elif Keys.hit(k, "use"):
			player.interact()
		elif Keys.hit(k, "torch") and wild:
			player.toggle_torch()
		elif Keys.hit(k, "drive") and not wild:
			player.take_wheel()
		elif Keys.hit(k, "bandage") and wild:
			Ailments.bandage(player)
		elif Keys.hit(k, "hand_call") and not wild:
			player.hand_call()
		elif Keys.hit(k, "gun") and not wild:
			# Only in the air: in the strategy view G is the rock tool.
			if player.busy == "fly" and is_instance_valid(player.heli):
				player.heli.toggle_gun()
		elif Keys.hit(k, "reload") and wild:
			# Reload, as in any shooter (Shift or Caps Lock runs).
			if player.held != "rifle":
				player.set_held("rifle")
			player.rifle.reload()
		elif Keys.hit(k, "prone"):
			# Lie down or get up (asleep: wake).
			player.press_z()
		elif Keys.hit(k, "swap") and wild:
			player.swap_tool()
		elif Keys.hit(k, "sip") and wild and player.busy == "" and Survival.active(player):
			Survival.sip(player)
		elif Keys.hit(k, "eat") and wild and player.busy == "":
			Camp.eat(player)
		elif Keys.hit(k, "crouch"):
			# Crouch or stand (a reserve on foot; in the air C descends).
			if player.busy == "":
				player.toggle_crouch()
		elif Keys.hit(k, "forward") or Keys.hit(k, "back") or Keys.hit(k, "left") or Keys.hit(k, "right"):
			player.cancel_busy()


## On foot in a reserve with nothing else going on: the wheel goes round the hotbar.
func _hotbar_live() -> bool:
	return player.rifle != null and Game.has(&"kit") and player.busy == "" and not cursor_free()


func _building_in_hand() -> bool:
	return player.rifle != null and Game.has(&"kit") and player.held == "build" and player.busy == "" and not cursor_free()


## Walking, driving, flying or indoors, holding Alt lets go of the mouse: the
## view stops following it and the pointer can click what is on the screen
## (advice cards, windows). Letting go of Alt gives the mouse back to the view.
func cursor_free() -> bool:
	return walking() and (force_free or Keys.held("free_mouse") or (player != null and (player.pack_open or player.at_desk)) \
			or UiKit.modal_open())


## Places the camera behind the player (third person) or at their eyes (first).
func _walk_process() -> void:
	var want := (menu == null or not menu.is_open()) and DisplayServer.window_is_focused() and not cursor_free()
	var m := Input.MOUSE_MODE_CAPTURED if want else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != m:
		Input.mouse_mode = m
		if not want and cursor_free():
			# The pointer appears in the middle of the view, ready to move.
			get_viewport().warp_mouse(get_viewport().get_visible_rect().size * 0.5)
	if player.animal != null:
		var control := player.animal
		target = control.shown_at()
		player.position = target
		var eye := target + Vector3.UP * control._height
		if is_instance_valid(control.body) and control.body is Dinosaur:
			control.body.visible = mode != "first"
		if mode == "first":
			# Stock shares one mesh batch. Look just past the snout.
			if is_instance_valid(control.body) and control.body is Stock:
				eye -= _back(0.0) * (control._length * 0.65)
			camera.position = eye
			camera.rotation = Vector3(_walk_pitch, yaw, 0)
		else:
			var back := _back(_walk_pitch)
			var reach := maxf(3.5, control._length * 1.35)
			var hit := _view_blocked(eye, back, reach, false, false)
			camera.position = eye + back * (reach if hit < 0.0 else maxf(0.8, hit - 0.3))
			camera.look_at(eye, Vector3.UP)
		return
	target = player.position
	var mount: Node3D = player.riding if is_instance_valid(player.riding) else player.balloon
	var flying := player.busy == "fly" and is_instance_valid(player.heli)
	var at_wheel := player.busy == "drive" and is_instance_valid(player.driving)
	if flying:
		mount = player.heli
	elif at_wheel:
		mount = player.driving
	if is_instance_valid(mount):
		# The forward axis is unambiguous even through a half-turn.
		var angle := atan2(mount.global_transform.basis.z.x, mount.global_transform.basis.z.z)
		if mount == _mount:
			yaw += angle_difference(_mount_yaw, angle)
			_want_yaw = yaw
		_mount_yaw = angle
	_mount = mount
	# The rifle's scope: the view narrows, sways with his breathing, and in
	# third person the camera comes to his eye (the pitch is read the other
	# way round there, so it is turned over on the way in and out).
	var scope := _scoping()
	if scope != _scoped and mode == "third":
		_walk_pitch = clampf(-_walk_pitch, -1.35, 1.3) if scope else clampf(-_walk_pitch, -0.5, 1.3)
	_scoped = scope
	var want_fov := player.rifle.fov(FOV) if player.rifle != null else FOV
	if absf(camera.fov - want_fov) > 0.01:
		camera.fov = want_fov
	var inside := _at_eye()
	var room := player.inside
	# In a tunnel there is no room behind him: his own view.
	var shut := not inside and player.enclosed()
	camera.near = 0.1 if inside or shut or room != null else 0.3
	# In a building nothing of the park is drawn: the room is far below it.
	if room != null:
		if _far_outside < 0.0:
			_far_outside = camera.far
		camera.far = 60.0
	elif _far_outside > 0.0:
		camera.far = _far_outside
		_far_outside = -1.0
	if inside or shut:
		camera.position = player.eye()
		if at_wheel and room == null:
			var ahead := camera.position - _back(_walk_pitch) * 4.0 + Vector3.UP * 6.0
			camera.position = _clear_of_building(camera.position, ahead)
		# Down a stair he looks down it, up one up it.
		_slope = lerpf(_slope, player.way_pitch() * 0.75 if shut else 0.0, minf(1.0, get_process_delta_time() * 5.0))
		camera.rotation = Vector3(-_walk_pitch + 0.15 + _slope if shut else _walk_pitch, yaw, 0)
		if player.rifle != null and not shut:
			var sway := player.rifle.sway()
			camera.rotation += Vector3(sway.y, sway.x, 0)
			if scope:
				# Aiming: he faces where he looks.
				player.heading = yaw + PI
		return
	if room != null:
		# Behind the owner as far as the walls and ceiling allow.
		var at := player.position + Vector3(0, 1.5, 0)
		var away := _back(_walk_pitch)
		var dist := room.camera_reach(at, away, minf(_walk_dist, 4.0))
		# Back against a wall there is no room behind him: look through his eyes.
		close_view = dist < 1.3
		if close_view:
			camera.position = player.eye()
			camera.rotation = Vector3(-_walk_pitch, yaw, 0)
		else:
			camera.position = at + away * dist
			camera.look_at(at, Vector3.UP)
		return
	close_view = false
	# The helicopter or car itself, not the player's copy of where it was: that
	# may be a frame old, and at flying speed the view would shake.
	var head := player.position + Vector3(0, [1.5, 1.0, 0.55][player.stance], 0)
	if flying or at_wheel:
		head = mount.global_position + Vector3(0, 2.2 if flying else 1.9, 0)
		target = mount.global_position
	var reach := _walk_dist * (3.2 if flying else (1.9 if at_wheel else 1.0))
	if player.on_way():
		# Close behind him on stairs: from further back the flights and landings are in the way.
		reach = minf(reach, 2.2)
	var map := Game.map
	var aloft := flying and head.y > map.ground_y(head.x, head.z) + 6.0
	# The helicopter low down or on its pad: a tree or a building behind does
	# not pull the camera in (it would end up in the cabin, or in the leaves),
	# the camera looks over it from higher up instead.
	var raise := 0.0
	if flying and not aloft:
		while raise < 1.2 - _walk_pitch and _view_blocked(head, _back(_walk_pitch + raise), reach, true, false) >= 0.0:
			raise += 0.12
	_raise = raise if not flying else lerpf(_raise, raise, minf(1.0, get_process_delta_time() * 4.0))
	var back := _back(_walk_pitch + _raise)
	# Otherwise pull in when a hill (or the sea), a building or a tree is in the way.
	var dist := reach
	var hit := _view_blocked(head, back, reach, flying, aloft)
	if hit >= 0.0 and not (flying and not aloft):
		dist = maxf(6.0 if aloft else (3.0 if at_wheel else 0.8), hit - reach / 12.0)
	camera.position = head + back * dist
	if flying or at_wheel:
		# Kept out by the minimum distance, it must not end up under the ground.
		camera.position.y = maxf(camera.position.y, maxf(Game.terrain.height_at(camera.position.x, camera.position.z), Game.WATER_LEVEL) + 1.0)
	if at_wheel:
		# The minimum follow distance can leave the camera inside a wall.
		# Stop short of the target so look_at always has a direction.
		camera.position = _clear_of_building(camera.position, head + back * camera.near)
	camera.look_at(head, Vector3.UP)


## Move a blocked driver's view to the first clear point, or lift it over
## the roof at its original position so it still looks toward the vehicle.
func _clear_of_building(pos: Vector3, toward: Vector3) -> Vector3:
	var map := Game.map
	for i in 13:
		var q := pos.lerp(toward, i / 12.0)
		if map.building_at(map.world_to_cell(q)) == null or q.y >= map.ground_y(q.x, q.z) + BUILDING_HEIGHT:
			return q
	pos.y = map.ground_y(pos.x, pos.z) + BUILDING_HEIGHT + 0.4
	return pos


func _back(tilt: float) -> Vector3:
	return Vector3(sin(yaw) * cos(tilt), sin(tilt), cos(yaw) * cos(tilt))


## How far along `back` from `head` the third-person view is blocked (-1: clear
## out to `reach`). Aloft only the ground counts: over a forest every tree
## behind would yank the view in and out. The pad the helicopter stands on is a
## building that never blocks (it used to pull the camera inside the cabin);
## low down, trees count a cell wider, for their crowns.
func _view_blocked(head: Vector3, back: Vector3, reach: float, flying: bool, aloft: bool) -> float:
	var map := Game.map
	var here := map.world_to_cell(head)
	for k in range(1, 13):
		var t := reach * k / 12.0
		var q := head + back * t
		var c := map.world_to_cell(q)
		var solid := q.y < maxf(Game.terrain.height_at(q.x, q.z), Game.WATER_LEVEL) + 0.3
		if not solid and c != here and map.in_bounds(c) and not aloft:
			var ground := map.ground_y(q.x, q.z)
			var b := map.building_at(c)
			solid = b != null and q.y < ground + BUILDING_HEIGHT and not (flying and b.data.get("kind", "") == "helipad") and not (player.deck != null and b == player.deck.building) and not (player.walkway != null and b == player.walkway.building)
			if not solid and q.y < ground + 9.0:
				solid = map.tree[map.idx_v(c)] != 0
				if flying and not solid:
					for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if map.in_bounds(c + o) and map.tree[map.idx_v(c + o)] != 0:
							solid = true
		if solid:
			return t
	return -1.0


func _process(delta: float) -> void:
	if walking():
		_walk_process()
		return
	if _rotating and not (Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		_rotating = false
	if _panning and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_panning = false
	# Keys move the view, but not while a question is being typed.
	if not get_viewport().gui_get_focus_owner() is LineEdit:
		var move := Vector2.ZERO
		if Keys.held("forward"):
			move.y += 1.0
		if Keys.held("back"):
			move.y -= 1.0
		if Keys.held("right"):
			move.x += 1.0
		if Keys.held("left"):
			move.x -= 1.0
		if move != Vector2.ZERO:
			var s := (20.0 + distance * 0.9) * delta
			_pan(move.x * s, move.y * s)
		if Keys.held("turn_left"):
			_want_yaw += 1.6 * delta
		if Keys.held("turn_right"):
			_want_yaw -= 1.6 * delta
		if Keys.held("tilt_down"):
			tilt_by(1.2 * delta)
		if Keys.held("tilt_up"):
			tilt_by(-1.2 * delta)
	if follow != null:
		if is_instance_valid(follow) and follow.is_inside_tree():
			var at := Game.shown_at(follow)
			target.x = lerpf(target.x, at.x, minf(1.0, delta * 6.0))
			target.z = lerpf(target.z, at.z, minf(1.0, delta * 6.0))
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


## Centers the view on a world position.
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
