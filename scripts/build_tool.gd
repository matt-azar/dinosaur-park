class_name BuildTool
extends Node3D
## Turns mouse input over the world into actions for the current tool:
## inspect, terrain brushes, paths, tour track, fences, trees, buildings,
## releasing hatchlings, moving tranquilized dinosaurs, and bulldozing.
## Shows a translucent preview under the cursor.

signal tool_changed(tool: String)
signal menu_requested

const BRUSH_RADIUS := 2.5
## Tools whose area the mouse wheel resizes: terrain brushes (a radius in grid
## corners) and the painting tools (a radius in cells; 0 = one cell).
const TERRAIN_TOOLS: Array[String] = ["raise", "lower", "flatten", "pond"]
const PAINT_TOOLS: Array[String] = ["tree", "bulldoze"]
const TERRAIN_SIZE_MAX := 10
const PAINT_SIZE_MAX := 6
const POND_DEPTH := -1.6
## Building kinds that guests (or cleaners) reach from a path.
const PATH_KINDS: Array[String] = ["shop", "viewing", "shelter", "tour", "rest", "decor", "attraction", "resort", "cleaning"]
const HOTKEYS := {KEY_I: "select", KEY_P: "path", KEY_F: "fence", KEY_T: "tree", KEY_X: "bulldoze", KEY_K: "track"}

var camera: Camera3D
var tool := "select"
var arg := ""              # building type or species, for those tools
var move_target: Dinosaur  # for the "move" tool
var rot := 0               # building rotation, in quarter turns
var terrain_size := 2      # terrain brush size step (mouse wheel); 2 = BRUSH_RADIUS
var paint_size := 0        # tree / bulldoze radius in cells (mouse wheel); 0 = one cell

var _hover_valid := false
var _hover_point := Vector3.ZERO
var _hover_cell := Vector2i.ZERO
var _hover_vertex := Vector2i.ZERO
var _left_pressed := false
var _left_double := false
var _dragging := false
var _drag_cell := Vector2i.ZERO
var _drag_vertex := Vector2i.ZERO
var _flatten_target := 0.0
var _brush_timer := 0.0
var _last_paint := Vector2i(-99, -99)
var _preview_key := ""
var _preview_mesh := ArrayMesh.new()


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = _preview_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func set_tool(t: String, a := "") -> void:
	tool = t
	arg = "entrance" if t == "entrance" else a
	_dragging = false
	_preview_key = ""
	tool_changed.emit(t)


func start_move(d: Dinosaur) -> void:
	move_target = d
	set_tool("move")


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# A left click (press and release without dragging) always inspects;
		# left-drag moves the camera. Right-click uses the current build tool.
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_left_pressed = true
				_left_double = mb.double_click
			elif _left_pressed:
				_left_pressed = false
				var rig := camera.get_parent() as CameraRig
				if rig == null or not rig.was_dragged:
					_update_hover(mb.position)
					if _hover_valid:
						_select_at(_left_double)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and tool != "select":
			_update_hover(mb.position)
			_on_press(mb.double_click)
		elif mb.pressed and not mb.ctrl_pressed and not mb.shift_pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			# With an area tool the wheel resizes its area (Ctrl + wheel still zooms).
			if resize_brush(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1):
				get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_ESCAPE:
			if _dragging:
				_dragging = false
			elif tool != "select":
				set_tool("select")
			elif Game.selected != null:
				Game.select(null)
			else:
				menu_requested.emit()
		elif k.keycode == KEY_R:
			rot = (rot + 1) % 4
			_preview_key = ""
		elif HOTKEYS.has(k.keycode):
			set_tool(HOTKEYS[k.keycode])


## Grows or shrinks the current tool's area. False if the tool has no area.
func resize_brush(steps: int) -> bool:
	if tool in TERRAIN_TOOLS:
		terrain_size = clampi(terrain_size + steps, 0, TERRAIN_SIZE_MAX)
	elif tool in PAINT_TOOLS:
		paint_size = clampi(paint_size + steps, 0, PAINT_SIZE_MAX)
	else:
		return false
	_preview_key = ""
	return true


## Radius of the terrain brush, in grid corners.
func brush_radius() -> float:
	return 1.0 + terrain_size * 0.75 + (0.5 if tool == "pond" else 0.0)


## What one step of the terrain brush costs: in proportion to its area.
func brush_cost() -> int:
	var r := 1.0 + terrain_size * 0.75
	return maxi(2, roundi(Game.COST_TERRAIN * r * r / (BRUSH_RADIUS * BRUSH_RADIUS)))


## The cells the tree and bulldoze tools act on around the cursor.
func _paint_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := paint_size
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := _hover_cell + Vector2i(dx, dz)
			if dx * dx + dz * dz <= r * r + r and Game.map.in_bounds(c):
				out.append(c)
	return out


func _process(delta: float) -> void:
	_update_hover(get_viewport().get_mouse_position())
	if _dragging:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_on_release()
		else:
			match tool:
				"raise", "lower", "flatten", "pond":
					_brush_timer -= delta
					if _brush_timer <= 0.0:
						_brush_timer = 0.08
						_apply_brush()
				"tree", "bulldoze":
					_paint()
	_refresh_preview()


func _update_hover(mouse: Vector2) -> void:
	if camera == null:
		return
	var hit: Variant = Game.terrain.raycast(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if hit == null:
		_hover_valid = false
		return
	_hover_point = hit
	_hover_cell = Game.map.world_to_cell(_hover_point)
	_hover_vertex = Vector2i(roundi(_hover_point.x / Game.CELL), roundi(_hover_point.z / Game.CELL))
	_hover_valid = Game.map.in_bounds(_hover_cell)


func _on_press(double_click: bool) -> void:
	if not _hover_valid:
		return
	match tool:
		"select":
			_select_at(double_click)
		"raise", "lower", "flatten", "pond":
			_dragging = true
			_flatten_target = Game.terrain.vh(_hover_vertex.x, _hover_vertex.y)
			_brush_timer = 0.0
		"path", "track":
			_dragging = true
			_drag_cell = _hover_cell
		"fence":
			_dragging = true
			_drag_vertex = _hover_vertex
		"tree", "bulldoze":
			_dragging = true
			_last_paint = Vector2i(-99, -99)
			_paint()
		"building":
			_place_building()
		"entrance":
			_place_entrance()
		"dino":
			_place_dino()
		"move":
			_place_move()


func _on_release() -> void:
	if not _dragging:
		return
	_dragging = false
	match tool:
		"path", "track":
			_commit_line()
		"fence":
			_commit_fence()


# --- Actions -----------------------------------------------------------------

func _apply_brush() -> void:
	if not _hover_valid:
		return
	if not Game.spend(brush_cost(), "Construction", true):
		_dragging = false
		return
	var center := Vector2(_hover_point.x / Game.CELL, _hover_point.z / Game.CELL)
	var radius := brush_radius()
	match tool:
		"raise":
			Game.terrain.apply_brush(center, radius, "raise", 0.35)
		"lower":
			Game.terrain.apply_brush(center, radius, "lower", 0.35)
		"flatten":
			Game.terrain.apply_brush(center, radius, "flatten", 0.5, _flatten_target)
		"pond":
			Game.terrain.apply_brush(center, radius, "flatten", 0.35, POND_DEPTH)


func _line_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var sx := signi(b.x - a.x)
	var x := a.x
	while true:
		out.append(Vector2i(x, a.y))
		if x == b.x:
			break
		x += sx
	var sz := signi(b.y - a.y)
	var z := a.y
	while z != b.y:
		z += sz
		out.append(Vector2i(b.x, z))
	return out


func _can_place_line_cell(c: Vector2i) -> bool:
	return Game.map.can_place_track(c) if tool == "track" else Game.map.can_place_path(c)


func _commit_line() -> void:
	var cells: Array[Vector2i] = []
	for c in _line_cells(_drag_cell, _hover_cell):
		if _can_place_line_cell(c):
			cells.append(c)
	if cells.is_empty():
		return
	var each := Game.COST_TRACK if tool == "track" else Game.COST_PATH
	if not Game.spend(cells.size() * each):
		return
	if tool == "track":
		Game.map.add_tracks(cells)
	else:
		Game.map.add_paths(cells)


func _commit_fence() -> void:
	var map := Game.map
	var edges: Array[Vector3i] = []
	var mend: Array[Vector3i] = []
	for e in map.fence_line_edges(_drag_vertex, _hover_vertex):
		if map.can_place_fence(e):
			edges.append(e)
		elif map.damaged.has(e):
			mend.append(e)
	# Dragging along a damaged fence patches it up, as a ranger would.
	if not mend.is_empty() and Game.spend(mend.size() * Game.REPAIR_COST, "Staff work"):
		for e in mend:
			map.repair_fence(e)
		Game.post("Repaired %d damaged fence section%s." % [mend.size(), "" if mend.size() == 1 else "s"], "good")
	if edges.is_empty():
		return
	if Game.spend(edges.size() * Game.COST_FENCE):
		map.add_fences(edges)


func _paint() -> void:
	if not _hover_valid or _hover_cell == _last_paint:
		return
	_last_paint = _hover_cell
	var map := Game.map
	var c := _hover_cell
	if tool == "tree":
		var planted := false
		for pc in _paint_cells():
			if map.can_place_tree(pc) and Game.spend(Game.COST_TREE, "Construction", true):
				planted = map.add_tree(pc, false) or planted
		if planted:
			map.trees_changed.emit()
		return
	if paint_size > 0:
		_bulldoze_area()
		return
	# Bulldoze: fence near the cursor first, then building, tree, track, path.
	var e := map.fence_edge_near(_hover_point, 0.7)
	if e != ParkMap.NO_EDGE:
		map.remove_fence(e)
		_last_paint = Vector2i(-99, -99)
		return
	var b := map.building_at(c)
	if b != null:
		if b.type == "entrance":
			Game.post("The entrance can't be demolished. Use Park Entrance (Operations) to move it.", "warn")
			return
		map.remove_building(b)
		Game.buildings.erase(b)
		if Game.selected == b:
			Game.select(null)
		b.queue_free()
		Game.earn(int(b.data["cost"]) / 2, "Refunds")
		Game.post("Demolished %s (refund $%d)." % [b.display_name(), int(b.data["cost"]) / 2])
	elif map.tree[map.idx_v(c)] == 1:
		map.remove_tree(c)
	elif map.is_track(c):
		map.remove_track(c)
	elif map.path[map.idx_v(c)] == 1:
		map.remove_path(c)


## Clears fences, trees, track and paths in the brush's area. Buildings are only
## demolished one at a time, by the single-cell brush, so a slip can't flatten a street.
func _bulldoze_area() -> void:
	var map := Game.map
	for c in _paint_cells():
		for e in map.cell_edges(c):
			if map.edge_hp(e) > 0.0 or map.broken.has(e):
				map.remove_fence(e)
		var i := map.idx_v(c)
		if map.tree[i] == 1:
			map.remove_tree(c)
		if map.is_track(c):
			map.remove_track(c)
		elif map.path[i] == 1:
			map.remove_path(c)


func _building_origin() -> Vector2i:
	var size := Building.footprint(arg, rot)
	return _hover_cell - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)


func _building_problem(origin: Vector2i) -> String:
	var info: Dictionary = Game.BUILDINGS[arg]
	var size := Building.footprint(arg, rot)
	if not Game.map.footprint_ok(origin, size):
		return "Can't build there: needs clear, dry, fairly level ground."
	var kind: String = info["kind"]
	if kind in PATH_KINDS and not Game.map.footprint_touches_path(origin, size):
		return "%s must be built next to a path." % info["name"]
	return ""


func _place_building() -> void:
	var origin := _building_origin()
	var problem := _building_problem(origin)
	if problem != "":
		Game.post(problem, "warn")
		return
	var info: Dictionary = Game.BUILDINGS[arg]
	if not Game.spend(int(info["cost"])):
		return
	spawn_building(arg, origin, rot)
	if info["kind"] == "tour" and not Game.map.footprint_touches_track(origin, Building.footprint(arg, rot)):
		Game.post("Now lay tour track starting beside the station.", "info")


# --- Park entrance -----------------------------------------------------------

func _entrance_problem(origin: Vector2i) -> String:
	var map := Game.map
	var size := Building.footprint("entrance", rot)
	var old := entrance_building()
	var lo := INF
	var hi := -INF
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if not map.in_bounds(c) or map.is_water(c):
				return "The entrance needs dry ground."
			var b := map.building_at(c)
			if (b != null and b != old) or map.is_track(c) or (map.path[map.idx_v(c)] == 1 and c != map.entrance_cell):
				return "Something is in the way."
			var h := Game.terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	if hi - lo >= 2.5:
		return "The ground is too steep."
	var front := Building.front_cell("entrance", origin, rot)
	if not map.in_bounds(front) or map.is_water(front) or map.is_track(front):
		return "Guests need dry ground in front of the gate."
	var fb := map.building_at(front)
	if fb != null and fb != old:
		return "Guests need open ground in front of the gate."
	if old != null and old.origin == origin and old.rot == rot:
		return "The entrance is already here."
	return ""


func _entrance_cost() -> int:
	return 0 if entrance_building() == null else Game.ENTRANCE_MOVE_COST


func _place_entrance() -> void:
	var origin := _building_origin()
	var problem := _entrance_problem(origin)
	if problem != "":
		Game.post(problem, "warn")
		return
	var first := entrance_building() == null
	if not Game.spend(_entrance_cost()):
		return
	place_entrance(origin, rot)
	if first:
		Game.post("Park entrance built. Lay paths from its gate to lead guests into the park.", "good")
	else:
		Game.post("The park entrance has moved. Connect its gate to your paths.", "good")
	set_tool("path")


static func entrance_building() -> Building:
	for b in Game.buildings:
		if b.type == "entrance":
			return b
	return null


## Puts the entrance at `origin` (replacing the old one) and lays the path at its gate.
static func place_entrance(origin: Vector2i, r := 0) -> Building:
	var map := Game.map
	var old := entrance_building()
	if old != null:
		map.remove_building(old)
		Game.buildings.erase(old)
		if Game.selected == old:
			Game.select(null)
		old.queue_free()
	map.entrance_cell = ParkMap.NO_CELL
	var size := Building.footprint("entrance", r)
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			map.remove_path(Vector2i(x, z))
	var b := spawn_building("entrance", origin, r)
	map.set_entrance(Building.front_cell("entrance", origin, r))
	for v in Game.visitors:
		v.reroute_exit()
	return b


## Places a building without charging for it (used by the tool, loading and scenarios).
static func spawn_building(type: String, origin: Vector2i, r := 0) -> Building:
	var size := Building.footprint(type, r)
	var total := 0.0
	var cells := 0
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			total += Game.terrain.cell_height(Vector2i(x, z))
			cells += 1
	Game.terrain.set_rect_height(origin, size, total / cells)
	var b := Building.new()
	b.setup(type, origin, r)
	Game.entities.add_child(b)
	Game.map.place_building(b)
	Game.buildings.append(b)
	return b


func _place_dino() -> void:
	var c := _hover_cell
	if not Game.map.is_walkable(c):
		Game.post("Dinosaurs must be released on dry, open ground.", "warn")
		return
	if not Game.research.take_ready(arg):
		Game.post("No %s hatchling is waiting. Hatch one in the Research panel." % Game.SPECIES[arg]["name"], "warn")
		set_tool("select")
		return
	var d := spawn_dino(arg, c, float(Game.research.genome[arg]), 0.0)
	Game.post("%s released." % d.display_name, "good")
	if d.loose:
		Game.post("Careful: it is not inside a fenced enclosure.", "warn")
	elif not d.has_water():
		Game.post("There is no water in this enclosure. Dig a pond (Terrain) or it will go thirsty.", "warn")
	if Game.research.ready_count(arg) == 0:
		set_tool("select")


## Creates a dinosaur without charging for it. number < 0 picks the next free number.
static func spawn_dino(species: String, c: Vector2i, genome := 1.0, growth := 1.0, number := -1) -> Dinosaur:
	var d := Dinosaur.new()
	d.setup(species, Game.map.cell_center(c), number if number >= 0 else Game.next_dino_number(), genome, growth)
	Game.entities.add_child(d)
	Game.dinosaurs.append(d)
	var r := Game.map.region_of(c)
	d.loose = r >= 0 and Game.map.is_region_public(r)
	if not d.loose and r >= 0:
		d.home_cell = c
	return d


func _place_move() -> void:
	var d := move_target
	if not is_instance_valid(d) or d.dead or d.state != Dinosaur.State.SLEEP or d.carried:
		Game.post("Only a tranquilized dinosaur can be moved.", "warn")
		set_tool("select")
		return
	if not Game.map.is_walkable(_hover_cell):
		Game.post("It must be set down on dry, open ground.", "warn")
		return
	if not Game.spend(Game.MOVE_COST, "Staff work"):
		return
	d.place_at(_hover_cell)
	Game.post("%s was airlifted to its new home." % d.display_name, "good")
	set_tool("select")


func _select_at(follow: bool) -> void:
	var mouse := get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	var best: Object = null
	var best_t := INF
	for d in Game.dinosaurs:
		if d.carried:
			continue
		var s := d.size() * maxf(1.0, float(d.data["bulk"]))
		var p := d.position + Vector3(0, 2.2 * s, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and t < best_t and (from + dir * t).distance_to(p) < maxf(1.2, 2.6 * s):
			best_t = t
			best = d
	for v in Game.staff.vehicles:
		var p := v.position + Vector3(0, 1.0, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and t < best_t and (from + dir * t).distance_to(p) < 2.0:
			best_t = t
			best = v
	for c in Game.staff.cleaners:
		var p := c.position + Vector3(0, 1.0, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and t < best_t and (from + dir * t).distance_to(p) < 0.9:
			best_t = t
			best = c
	if best == null:
		for v in Game.visitors:
			if v.hidden:
				continue
			var p := v.position + Vector3(0, 1.0, 0)
			var t := (p - from).dot(dir)
			if t > 0.0 and t < best_t and (from + dir * t).distance_to(p) < 0.8:
				best_t = t
				best = v
	if best == null:
		best = Game.map.building_at(_hover_cell)
	Game.select(best)
	if follow and best != null and not best is Building:
		Game.follow_requested.emit(best)


# --- Preview -----------------------------------------------------------------

const OK_COL := Color(0.3, 1.0, 0.4, 0.45)
const BAD_COL := Color(1.0, 0.25, 0.2, 0.45)
const NEUTRAL_COL := Color(1.0, 1.0, 1.0, 0.25)


func _refresh_preview() -> void:
	var key := "%s|%s|%s|%s|%s|%s|%s|%s|%s|%d|%d" % [tool, arg, _hover_valid, _hover_cell, _hover_vertex, _dragging, _drag_cell, _drag_vertex, rot, terrain_size, paint_size]
	if key == _preview_key:
		return
	_preview_key = key
	var mb := MeshBuilder.new()
	var hint := ""
	var map := Game.map
	if _hover_valid:
		match tool:
			"select":
				hint = "Click a dinosaur, guest, jeep or building to inspect it; double-click to follow. Drag to pan, Ctrl + drag to turn and tilt. Pick a build tool below, then right-click to use it."
			"pond":
				_brush_preview(mb, Color(0.3, 0.6, 1.0, 0.45))
				hint = "Dig a pond: hold the right button. Dinosaurs drink from water inside their enclosure. $%d per step. Mouse wheel: size." % brush_cost()
			"entrance":
				var origin := _building_origin()
				var size := Building.footprint("entrance", rot)
				var problem := _entrance_problem(origin)
				for z in range(origin.y, origin.y + size.y):
					for x in range(origin.x, origin.x + size.x):
						_cell_quad(mb, Vector2i(x, z), OK_COL if problem == "" else BAD_COL)
				_cell_quad(mb, Building.front_cell("entrance", origin, rot), Color(1.0, 0.95, 0.4, 0.6))
				var cost := _entrance_cost()
				hint = "Park entrance%s. Guests arrive at the yellow gate square. R rotates. " % ("" if cost == 0 else ": $%d to move" % cost)
				hint += problem if problem != "" else "Right-click to place."
			"raise", "lower", "flatten":
				_brush_preview(mb, NEUTRAL_COL)
				hint = "%s terrain: hold the right button. $%d per step. Mouse wheel: size (Ctrl + wheel zooms)." % [tool.capitalize(), brush_cost()]
			"path", "track":
				var each := Game.COST_TRACK if tool == "track" else Game.COST_PATH
				var cells: Array[Vector2i] = [_hover_cell]
				if _dragging:
					cells = _line_cells(_drag_cell, _hover_cell)
				var count := 0
				for c in cells:
					var ok := _can_place_line_cell(c)
					if ok:
						count += 1
					var already := map.is_track(c) if tool == "track" else (map.in_bounds(c) and map.path[map.idx_v(c)] == 1)
					_cell_quad(mb, c, OK_COL if ok or already else BAD_COL)
				if tool == "track":
					hint = "Tour track: right-drag to lay it, starting beside a Safari Tour Station. It may cross fences (a gate is added). $%d per tile" % each
				else:
					hint = "Path: right-drag to lay a path. $%d per tile" % each
				if _dragging:
					hint += " (%d new tiles: $%d)" % [count, count * each]
			"fence":
				if _dragging:
					var count := 0
					var mend := 0
					for e in map.fence_line_edges(_drag_vertex, _hover_vertex):
						var ok := map.can_place_fence(e)
						if ok:
							count += 1
						elif map.damaged.has(e):
							mend += 1
						_edge_bar(mb, e, OK_COL if ok else (Color(1.0, 0.85, 0.3, 0.5) if map.damaged.has(e) else BAD_COL))
					hint = "Fence: %d sections, $%d" % [count, count * Game.COST_FENCE]
					if mend > 0:
						hint += ". Repair %d damaged: $%d" % [mend, mend * Game.REPAIR_COST]
				else:
					var p := Vector3(_hover_vertex.x * Game.CELL, Game.terrain.vh(_hover_vertex.x, _hover_vertex.y), _hover_vertex.y * Game.CELL)
					mb.add_box(Transform3D(Basis(), p + Vector3(0, 1.5, 0)), Vector3(0.5, 3.0, 0.5), OK_COL)
					hint = "Fence: right-drag between grid corners. $%d per section. Drag over a damaged or broken fence to repair it." % Game.COST_FENCE
			"tree":
				for c in _paint_cells():
					_cell_quad(mb, c, OK_COL if map.can_place_tree(c) else BAD_COL)
				hint = "Trees: right-click or right-drag to plant. $%d each. Many dinosaurs want tree cover. Mouse wheel: size." % Game.COST_TREE
			"bulldoze":
				var e := map.fence_edge_near(_hover_point, 0.7)
				if paint_size > 0:
					for c in _paint_cells():
						_cell_quad(mb, c, BAD_COL)
					hint = "Bulldoze area: right-click or right-drag to clear fences, trees, track and paths (buildings are left standing). Mouse wheel: size."
				else:
					if e != ParkMap.NO_EDGE:
						_edge_bar(mb, e, BAD_COL)
					else:
						_cell_quad(mb, _hover_cell, BAD_COL)
					hint = "Bulldoze: right-click or right-drag to remove fences, buildings (50% refund), trees, track and paths. Mouse wheel: size."
			"building":
				var info: Dictionary = Game.BUILDINGS[arg]
				var origin := _building_origin()
				var size := Building.footprint(arg, rot)
				var problem := _building_problem(origin)
				for z in range(origin.y, origin.y + size.y):
					for x in range(origin.x, origin.x + size.x):
						_cell_quad(mb, Vector2i(x, z), OK_COL if problem == "" else BAD_COL)
				# A small arrow shows which way the front faces.
				var front := Vector2(0, 1).rotated(-rot * PI * 0.5)
				var mid := Vector3((origin.x + size.x * 0.5) * Game.CELL, 0, (origin.y + size.y * 0.5) * Game.CELL)
				mid += Vector3(front.x, 0, front.y) * (maxi(size.x, size.y) * Game.CELL * 0.5 + 0.6)
				mid.y = Game.terrain.height_at(mid.x, mid.z) + 0.3
				mb.add_box(Transform3D(Basis(), mid), Vector3(0.6, 0.3, 0.6), NEUTRAL_COL)
				hint = "%s: $%d, upkeep $%d/day. R rotates. " % [info["name"], info["cost"], int(info["upkeep"]) + int(info.get("salaries", 0))]
				hint += problem if problem != "" else "Right-click to build."
			"dino", "move":
				var ok := map.is_walkable(_hover_cell)
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						var c := _hover_cell + Vector2i(dx, dz)
						if map.in_bounds(c):
							_cell_quad(mb, c, OK_COL if ok else BAD_COL)
				if tool == "dino":
					hint = "Release %s hatchling (%d waiting): right-click inside an enclosure." % [Game.SPECIES[arg]["name"], Game.research.ready_count(arg)]
				else:
					hint = "Move: right-click where to set the dinosaur down. $%d." % Game.MOVE_COST
				if ok and map.is_region_public(map.region_of(_hover_cell)):
					hint += " WARNING: this spot is not enclosed!"
	Game.tool_hint = hint
	mb.commit(_preview_mesh)


## Shades the cells the terrain brush reaches.
func _brush_preview(mb: MeshBuilder, col: Color) -> void:
	var radius := brush_radius()
	var r := ceili(radius)
	for dz in range(-r, r):
		for dx in range(-r, r):
			var c := _hover_cell + Vector2i(dx, dz)
			if Game.map.in_bounds(c) and Vector2(c).distance_to(Vector2(_hover_cell)) <= radius:
				_cell_quad(mb, c, col)


func _cell_quad(mb: MeshBuilder, c: Vector2i, col: Color) -> void:
	var t := Game.terrain
	var lift := 0.12
	var a := Vector3(c.x * Game.CELL, t.vh(c.x, c.y) + lift, c.y * Game.CELL)
	var b := Vector3((c.x + 1) * Game.CELL, t.vh(c.x + 1, c.y) + lift, c.y * Game.CELL)
	var d := Vector3((c.x + 1) * Game.CELL, t.vh(c.x + 1, c.y + 1) + lift, (c.y + 1) * Game.CELL)
	var e := Vector3(c.x * Game.CELL, t.vh(c.x, c.y + 1) + lift, (c.y + 1) * Game.CELL)
	mb.tri(a, b, d, col, Vector3.UP)
	mb.tri(a, d, e, col, Vector3.UP)


func _edge_bar(mb: MeshBuilder, e: Vector3i, col: Color) -> void:
	var v := Game.map.edge_vertices(e)
	var t := Game.terrain
	var a := Vector3(v[0].x * Game.CELL, t.vh(v[0].x, v[0].y), v[0].y * Game.CELL)
	var b := Vector3(v[1].x * Game.CELL, t.vh(v[1].x, v[1].y), v[1].y * Game.CELL)
	mb.add_beam(a + Vector3(0, 1.5, 0), b + Vector3(0, 1.5, 0), 0.35, 3.0, col)
