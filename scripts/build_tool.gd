class_name BuildTool
extends Node3D
## Turns mouse input over the world into actions for the current tool:
## inspect, terrain brushes, new grass, paths, tour track, fences, trees, buildings,
## releasing hatchlings, moving tranquilized dinosaurs, and bulldozing.
## Shows a translucent preview under the cursor.

signal tool_changed(tool: String)
signal menu_requested
## The wheel chose another style for the building being placed.
signal style_changed(key: String)

## The garden the wheel goes through while placing one, smallest first.
const GARDEN_SIZES: Array[String] = ["garden", "grand_garden"]

const BRUSH_RADIUS := 2.5
## Tools whose area the mouse wheel resizes: terrain brushes (a radius in grid
## corners) and the painting tools (a radius in cells; 0 = one cell).
const TERRAIN_TOOLS: Array[String] = ["raise", "lower", "flatten", "pond"]
const PAINT_TOOLS: Array[String] = ["tree", "bulldoze", "grass"]
## The Grass tool lays turf on a pasture patch with less than this left.
const GRASS_WORN := 0.97
const TERRAIN_SIZE_MAX := 10
const PAINT_SIZE_MAX := 6
## The widest path the path tool lays, in cells (mouse wheel).
const PATH_WIDTH_MAX := 4
const POND_DEPTH := -1.6
## How far, in tiles, a Dome Entrance may be from its dome (`Building.linked_dome`).
const DOME_REACH := 30
## Building kinds that guests (or cleaners) reach from a path.
const PATH_KINDS: Array[String] = ["shop", "viewing", "shelter", "tour", "rest", "play", "decor", "attraction", "resort", "cleaning", "tower", "dome_entrance", "guest_services", "clinic", "security"]
## Tool hotkeys: action id (`Keys.ACTIONS`) -> [tool, arg, what it is called
## in the help]. The key comes from Keys, so the player may change it. R is
## contextual: while placing a building or the entrance it rotates it
## (`Keys` "rotate"). The camera's and the game's keys are in Keys too.
const TOOL_KEYS := {
	"tool_select": ["select", "", "inspect"],
	"tool_path": ["path", "", "path"],
	"tool_road": ["road", "", "road"],
	"tool_fence": ["fence", "", "fence"],
	"tool_high": ["fence", "high", "high-security fence"],
	"tool_track": ["track", "", "tour track"],
	"tool_tree": ["tree", "", "trees"],
	"tool_rock": ["rock", "", "rocks"],
	"tool_raise": ["raise", "", "raise ground"],
	"tool_lower": ["lower", "", "lower ground"],
	"tool_flatten": ["flatten", "", "level ground"],
	"tool_pond": ["pond", "", "dig pond"],
	"tool_bulldoze": ["bulldoze", "", "bulldoze"],
	"tool_measure": ["measure", "", "measure"],
}

var camera: Camera3D
var tool := "select"
var _walking := false
var arg := ""              # building type or species, for those tools
var food_theme := VenueDesign.DEFAULT
var _food_preview: MeshInstance3D
var entrance_slot := 0     # the "entrance" tool: 0 places or moves the main entrance, 1 the second
var move_target: Object  # for the "move" tool: a Dinosaur or a Nest (read it through Game.live)
var moving: Building       # for the "relocate" tool: the building being moved
var rot := 0               # building rotation, in quarter turns
var terrain_size := 2      # terrain brush size step (mouse wheel); 2 = BRUSH_RADIUS
var paint_size := 0        # tree / bulldoze radius in cells (mouse wheel); 0 = one cell
## Cells across a two-lane road (the Road tool).
const ROAD_WIDTH := ParkMap.ROAD_WIDTH
var path_width := 1        # how many cells wide the path tool lays (mouse wheel), 1..PATH_WIDTH_MAX
var rock_size := 3         # the rock tool's size step (mouse wheel), 0..Rocks.SIZES - 1
## The Viewing Dome tool works in two stages: the entrance's place is chosen
## first (`door_spot`, its origin, with `door_rot`; nothing is built yet), then
## the dome's, and both are built and paid for together. Clicking a dome that
## already stands in the second stage gives that one the entrance instead.
var door_spot := ParkMap.NO_CELL
var door_rot := 0
var rock_shape := -1       # the rock tool's shape (R cycles); -1 = mixed, a shape per cell
var _bollard_removing := false   # this stroke of the bollard tool began on one: it takes them up
## The Measure tool: 0 = nothing set, 1 = the first point is set and the line
## follows the pointer, 2 = both points are set. Points are on the ground, or on
## the surface of water.
var measure_stage := 0
var measure_a := Vector3.ZERO
var measure_b := Vector3.ZERO
## Tests and pictures: a place on the screen that stands in for the pointer.
var fake_pointer := Vector2(-1, -1)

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
var _faced := ""   # the type, cell and turn _face_path last turned for
var _preview_mesh := ArrayMesh.new()


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true  # previews stay clear from far off (the Measure tool's line)
	var mi := MeshInstance3D.new()
	mi.mesh = _preview_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## The name park development knows a tool by (see Game.TECH).
static func lock_key(t: String, a: String) -> String:
	if t == "building":
		return a
	if t == "fence" and a == "high":
		return "high_fence"
	if t == "bridge":
		return "bridge_" + a
	return t


## Whether tool `t` (with `a`) may be picked in the mode being played. A mode
## with the reserve's build tools (`Game.has(&"wild_build")`) has what its build
## bar offers (`Hud.reserve_categories`, the one list of them), the measure tool
## and the Move button's relocate; the hotkeys for the rest do nothing there.
static func allowed(t: String, a := "") -> bool:
	if not Game.has(&"wild_build") or t in ["relocate", "measure", "walk"]:
		return true
	for cat: Array in Hud.reserve_categories():
		for item: Array in cat[1]:
			if String(item[1]) == t and (t != "building" or String(item[2]) == a):
				return true
	return false


func set_tool(t: String, a := "") -> void:
	if not allowed(t, a):
		t = "select"
		a = ""
	# Buildings and tools still waiting on park development can't be picked.
	var key := lock_key(t, a)
	if Game.research != null and not Game.research.is_unlocked(key):
		Game.post("Develop %s first (Engineering window)." % Game.TECH[Game.tech_for(key)]["name"], "warn")
		t = "select"
		a = ""
	tool = t
	measure_stage = 0
	_forget_dome()
	if t == "entrance":
		entrance_slot = 1 if a == "2" else 0
	arg = "entrance" if t == "entrance" else a
	_dragging = false
	_preview_key = ""
	tool_changed.emit(t)


func _forget_dome() -> void:
	door_spot = ParkMap.NO_CELL
	_preview_key = ""


## The building type the building tool would set down now: the tool's own,
## except that the Viewing Dome tool starts with the dome's entrance.
func placing() -> String:
	if tool == "building" and arg == "viewing_dome" and door_spot == ParkMap.NO_CELL:
		return "dome_entrance"
	return arg


## The Viewing Dome under the cursor while the dome tool is choosing the
## dome's place: clicking it gives that dome the entrance. Null otherwise.
func _dome_under_cursor() -> Building:
	if tool != "building" or arg != "viewing_dome" or door_spot == ParkMap.NO_CELL:
		return null
	var b := Game.map.building_at(_hover_cell)
	return b if b != null and b.type == "viewing_dome" else null


## Why the chosen entrance can't serve a dome at `origin` (of `size`), or "".
func _door_problem(origin: Vector2i, size: Vector2i) -> String:
	var door_size := Building.footprint("dome_entrance", door_rot)
	if site_problem("dome_entrance", door_spot, door_rot) != "":
		return "The entrance's place is no longer clear and facing a path. Press Esc and choose another."
	if Rect2i(door_spot, door_size).intersects(Rect2i(origin, size)):
		return "The dome goes inside an enclosure, away from its entrance."
	var gap := (Vector2(door_spot) + Vector2(door_size) * 0.5).distance_to(Vector2(origin) + Vector2(size) * 0.5)
	if gap >= DOME_REACH:
		return "Too far from the entrance: the tunnel reaches %d tiles." % DOME_REACH
	return ""


## What the Viewing Dome tool charges for a dome with its entrance.
static func dome_cost() -> int:
	return int(Game.BUILDINGS["viewing_dome"]["cost"]) + int(Game.BUILDINGS["dome_entrance"]["cost"])


## Moves a sleeping dinosaur (by helicopter: `Medical.has_helicopter`) or a
## nest of eggs to a spot the player right-clicks (the inspector's Move
## button), for Game.MOVE_COST.
const NO_HELICOPTER := "Moving a dinosaur takes a helicopter. Build a Helipad first."


func start_move(what: Object) -> void:
	move_target = what
	set_tool("move")


## Picks up building `b` to set it down elsewhere (the inspector's Move button).
func start_relocate(b: Building) -> void:
	var why := move_problem(b)
	if why != "" or _walking:
		Game.post(why if why != "" else "Leave walk mode (%s) to move a building." % Keys.short("walk_mode"), "warn")
		return
	moving = b
	rot = b.rot
	set_tool("relocate")


# --- Input -------------------------------------------------------------------

## Walk mode: no building, no hover preview; Esc still opens the menu.
func set_walking(on: bool) -> void:
	_walking = on
	if on:
		_dragging = false
		set_tool("select")
		_hover_valid = false
		_refresh_preview()
	set_process(not on)


func _unhandled_input(event: InputEvent) -> void:
	if _walking:
		if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
			menu_requested.emit()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Pick the marker on press, before a small movement can turn the
		# click into a pan. Keep modified left drags for orbiting.
		if tool == "walk" and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_left_pressed = false
			var orbit := mb.button_index == MOUSE_BUTTON_LEFT and (mb.ctrl_pressed or mb.alt_pressed)
			if mb.pressed and not orbit:
				get_viewport().set_input_as_handled()
				_update_hover(mb.position)
				_on_press(mb.double_click)
			return
		# Other tools inspect on left release unless the camera dragged.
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
			# With an area tool the wheel resizes its area, with a building that has
			# styles it goes round them (Ctrl + wheel still zooms).
			if resize_brush(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1):
				get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_ESCAPE:
			if _dragging:
				_dragging = false
			elif door_spot != ParkMap.NO_CELL:
				_forget_dome()  # back to choosing the entrance's place
			elif tool == "measure" and measure_stage > 0:
				measure_stage = 0  # the line goes, the tool stays
				_preview_key = ""
			elif tool != "select":
				set_tool("select")
			elif Game.selected != null:
				Game.select(null)
			else:
				menu_requested.emit()
		elif Keys.hit(k.keycode, "rotate") and (tool == "building" or tool == "entrance" or tool == "relocate"):
			rot = (rot + 1) % 4
			_preview_key = ""
		elif Keys.hit(k.keycode, "rotate") and tool == "rock":
			rock_shape = rock_shape + 1 if rock_shape < Rocks.SHAPES - 1 else -1
			_preview_key = ""
		elif not k.ctrl_pressed and not k.alt_pressed:
			for id: String in TOOL_KEYS:
				if Keys.hit(k.keycode, id):
					var h: Array = TOOL_KEYS[id]
					set_tool(h[0], h[1])
					break


## The hotkey letter for a tool ("" if none).
static func hotkey_for(t: String, a: String) -> String:
	for id: String in TOOL_KEYS:
		var h: Array = TOOL_KEYS[id]
		if h[0] == t and h[1] == a:
			return Keys.short(id)
	return ""


## A build-menu label with its hotkey: "Path (P)".
static func with_hotkey(label: String, t: String, a: String) -> String:
	var key := hotkey_for(t, a)
	return label if key == "" else "%s (%s)" % [label, key]


## "I inspect, P path, ...": the build tools' keys in one line (--hotkeytest prints it).
static func hotkey_help() -> String:
	var bits: Array[String] = []
	for id: String in TOOL_KEYS:
		bits.append("%s %s" % [Keys.label(id), TOOL_KEYS[id][2]])
	return ", ".join(bits)


## Grows or shrinks the current tool's area. False if the tool has no area.
func resize_brush(steps: int) -> bool:
	if tool in TERRAIN_TOOLS:
		terrain_size = clampi(terrain_size + steps, 0, TERRAIN_SIZE_MAX)
	elif tool in PAINT_TOOLS:
		paint_size = clampi(paint_size + steps, 0, PAINT_SIZE_MAX)
	elif tool == "path":
		path_width = clampi(path_width + steps, 1, PATH_WIDTH_MAX)
	elif tool == "rock":
		rock_size = clampi(rock_size + steps, 0, Rocks.SIZES - 1)
	elif tool == "building" and VenueDesign.themed(arg):
		# A building that comes in several styles: the wheel goes round them.
		var keys: Array = VenueDesign.THEMES.keys()
		food_theme = String(keys[posmod(keys.find(food_theme) - steps, keys.size())])
		style_changed.emit(food_theme)
	elif tool == "building" and arg in GARDEN_SIZES:
		# The Fountain Garden comes in two sizes (Matt, 2026-12-10): the wheel
		# switches to the 9 x 9 Grand Garden and back.
		var next: String = GARDEN_SIZES[clampi(GARDEN_SIZES.find(arg) + steps, 0, GARDEN_SIZES.size() - 1)]
		if next != arg:
			set_tool("building", next)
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


## A big tree brush plants thinly, for a natural stand (Matt, 2026-12-09: much
## sparser over large patches; going over the area again makes it denser;
## Matt, 2026-12-13: thinner still, about half as many as before): every cell
## up to a radius of one, then the share in `TREE_DENSITY` for the size. Which
## cells are planted depends on the cell and on the stroke (`_tree_stroke`, one
## per press of the button), so one drag never fills in behind itself and each
## new stroke plants a different scatter on top.
const TREE_DENSITY: Array[float] = [1.0, 1.0, 0.3, 0.2, 0.14, 0.1, 0.07]

## Giant trees planted with a brush bigger than one cell keep at least this
## many cells clear round each other (Matt, 2026-12-13: large patches of giants
## were too dense). `ParkMap.GIANT_GAP` (2) is the rule for any giant and what a
## one-cell brush keeps, so a giant can still be set closer by hand. With 4 the
## 8 m crowns stand at least 2 m apart: a patch comes out at about 2 to 4% of
## the ground, against 6 to 11% before.
const GIANT_PATCH_GAP := 4

var _tree_stroke := 0

## The tree tool plants ordinary trees, or giants with `arg` "giant".
func tree_kind() -> int:
	return ParkMap.TREE_GIANT if arg == "giant" else ParkMap.TREE


func tree_cost() -> int:
	return Game.COST_GIANT_TREE if arg == "giant" else Game.COST_TREE


func tree_density() -> float:
	return TREE_DENSITY[clampi(paint_size, 0, TREE_DENSITY.size() - 1)]


## Whether the tree brush, at its present size, leaves cell `c` bare in this stroke.
func tree_gap(c: Vector2i) -> bool:
	return Terrain._hash01(c.x * 29 + 7 + _tree_stroke * 131, c.y * 53 + 11 + _tree_stroke * 77) >= tree_density()


## The cells the tree brush plants where it is now, in the order it plants
## them: the cells its scatter does not leave bare that can take a tree, and
## for giants with a bigger brush only those `GIANT_PATCH_GAP` clear of every
## other giant, planted or in this plan. The preview shows the same cells.
func tree_plan() -> Array[Vector2i]:
	var map := Game.map
	var kind := tree_kind()
	var gap := GIANT_PATCH_GAP if kind == ParkMap.TREE_GIANT and paint_size > 0 else 0
	var out: Array[Vector2i] = []
	for c in _paint_cells():
		if tree_gap(c) or not map.can_place_tree(c, kind):
			continue
		if gap > 0 and (map.giant_near(c, gap) or _near_any(out, c, gap)):
			continue
		out.append(c)
	return out


## Whether any cell of `cells` lies within `r` cells of `c` (a square, as `ParkMap.giant_near`).
static func _near_any(cells: Array[Vector2i], c: Vector2i, r: int) -> bool:
	for o in cells:
		if absi(o.x - c.x) <= r and absi(o.y - c.y) <= r:
			return true
	return false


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


## The pasture patches (`Livestock.PATCH` cells square, blocks of cells /
## PATCH) the brush touches that grass can grow on.
func grass_patches() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if Game.livestock == null or not _hover_valid:
		return out
	for c in _paint_cells():
		var b := c / Livestock.PATCH
		if not out.has(b) and Game.livestock.patch_left(b) >= 0.0:
			out.append(b)
	return out


## The patches the Grass tool would lay turf on here: those grazed or trampled.
func grass_plan() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for b in grass_patches():
		if Game.livestock.patch_left(b) < GRASS_WORN:
			out.append(b)
	return out


func _process(delta: float) -> void:
	_update_hover(fake_pointer if fake_pointer.x >= 0.0 else get_viewport().get_mouse_position())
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
				"tree", "bulldoze", "rock", "bollard", "grass":
					_paint()
	_refresh_preview()


func _update_hover(mouse: Vector2) -> void:
	if camera == null:
		return
	var hit: Variant = Game.terrain.raycast(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if hit == null:
		_hover_valid = false
		return
	# The ray finds the lake bed: over water, use where it meets the surface.
	var from := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	if (hit as Vector3).y < Game.WATER_LEVEL and dir.y < -0.001:
		hit = from + dir * ((Game.WATER_LEVEL - from.y) / dir.y)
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
		"path", "track", "road", "bridge":
			_dragging = true
			_drag_cell = _hover_cell
		"fence":
			_dragging = true
			_drag_vertex = _hover_vertex
		"gate":
			_place_gate()
		"tree", "bulldoze", "rock", "bollard", "grass":
			_dragging = true
			_last_paint = Vector2i(-99, -99)
			_paint(true)
		"building":
			_place_building()
		"entrance":
			_place_entrance()
		"dino":
			_place_dino()
		"stock":
			_place_stock()
		"move":
			_place_move()
		"walk":
			_place_walk()
		"relocate":
			_place_relocate()
		"measure":
			if measure_stage == 1:
				measure_b = _hover_point
				measure_stage = 2
			else:
				measure_a = _hover_point
				measure_stage = 1
			_preview_key = ""


## The Measure tool's line as it stands: {} with no first point, else `a`, `b`
## (the pointer until the second point is set), `set` (both are), `run` (meters
## over the ground, level), `rise` (meters, b above a), `length` (meters point to
## point) and `bearing` (radians clockwise from north, from a to b).
func measure() -> Dictionary:
	if tool != "measure" or measure_stage == 0 or (measure_stage == 1 and not _hover_valid):
		return {}
	var b := measure_b if measure_stage == 2 else _hover_point
	var d := b - measure_a
	return {"a": measure_a, "b": b, "set": measure_stage == 2, "run": Vector2(d.x, d.z).length(), "rise": d.y,
		"length": d.length(), "bearing": bearing(d.x, d.z)}


## The compass bearing of the direction (dx, dz) on the ground: radians
## clockwise from north, 0 to TAU (north is +Z, east -X, as ParkMap.compass).
static func bearing(dx: float, dz: float) -> float:
	return fposmod(atan2(-dx, dz), TAU)


## Meters above the sea at the pointer (0 over water), or NAN off the island.
func pointer_height() -> float:
	return _hover_point.y - Game.WATER_LEVEL if _hover_valid else NAN


func pointer_point() -> Vector3:
	return _hover_point


## The ground (or water) surface under a point of the measured line.
static func surface_y(x: float, z: float) -> float:
	return maxf(Game.terrain.height_at(x, z), Game.WATER_LEVEL)


func _on_release() -> void:
	if not _dragging:
		return
	_dragging = false
	match tool:
		"tree":
			# The next stroke plants another scatter.
			_tree_stroke += 1
			_preview_key = ""
		"path", "track", "road":
			_commit_line()
		"bridge":
			_commit_bridge()
		"fence":
			_commit_fence()


# --- Actions -----------------------------------------------------------------

func _apply_brush() -> void:
	if not _hover_valid:
		return
	var cost := brush_cost()
	if Game.has(&"money") and cost > 0 and cost > Game.money:
		Game.spend(cost, "Construction", true)   # says there is not enough
		_dragging = false
		return
	var center := Vector2(_hover_point.x / Game.CELL, _hover_point.z / Game.CELL)
	var radius := brush_radius()
	var moved := false
	match tool:
		"raise":
			moved = Game.terrain.apply_brush(center, radius, "raise", 0.35)
		"lower":
			moved = Game.terrain.apply_brush(center, radius, "lower", 0.35)
		"flatten":
			moved = Game.terrain.apply_brush(center, radius, "flatten", 0.5, _flatten_target)
		"pond":
			moved = Game.terrain.apply_brush(center, radius, "flatten", 0.35, POND_DEPTH)
	# Only ground that really moved is paid for: holding Flatten on level ground,
	# or a brush wholly on a building's footing, costs nothing.
	if moved:
		Game.charge(cost, "Construction")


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


## The cells a drag of a line tool covers: the line, widened for a path to
## `path_width` cells and for a road to `ROAD_WIDTH` (a square of that size at
## every step, so corners fill in). A road is two lanes, 8 m: each lane is
## two cells, and a bus is 2.8 m across. A road only goes down in whole pieces
## (`_road_cells`), so it is never narrower than that.
func _drag_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var line := _line_cells(a, b)
	var wide := 1
	if tool == "path":
		wide = path_width
	elif tool == "road":
		wide = ROAD_WIDTH
	if wide <= 1:
		return line
	var out: Array[Vector2i] = []
	var seen := {}
	var lo := -((wide - 1) / 2)
	for c in line:
		for dz in range(lo, lo + wide):
			for dx in range(lo, lo + wide):
				var o := c + Vector2i(dx, dz)
				if not seen.has(o):
					seen[o] = true
					out.append(o)
	return out


## The shape the rock tool would set down on cell `c`.
func rock_shape_at(c: Vector2i) -> int:
	return rock_shape if rock_shape >= 0 else Rocks.mixed_shape(c)


func _can_place_line_cell(c: Vector2i) -> bool:
	match tool:
		"track":
			return Game.map.can_place_track(c)
		"road":
			return Game.map.can_place_road(c)
	return Game.map.can_place_path(c)


func _line_cost() -> int:
	match tool:
		"track":
			return Game.COST_TRACK
		"road":
			return Game.COST_ROAD
	return Game.COST_PATH


## What a drag of the road tool would lay on dry ground: a whole piece
## (ROAD_WIDTH cells square) round each cell of `line` where all of it fits.
## `planned` holds cells that will be road by then (a bridge about to be
## built). Returns the new road cells, and the cells of pieces that do not fit.
func _road_cells(line: Array[Vector2i], planned := {}) -> Array:
	var map := Game.map
	var fresh: Array[Vector2i] = []
	var bad: Array[Vector2i] = []
	var seen := {}
	var lo := -((ROAD_WIDTH - 1) / 2)
	for c in line:
		var fits := map.can_place_road_piece(c, planned)
		if not fits and map.is_road_core(c):
			continue
		for dz in range(lo, lo + ROAD_WIDTH):
			for dx in range(lo, lo + ROAD_WIDTH):
				var o := c + Vector2i(dx, dz)
				if map.is_road(o) or planned.has(o):
					continue
				if fits and not seen.has(o):
					seen[o] = true
					fresh.append(o)
				elif not fits:
					bad.append(o)
	var out_bad: Array[Vector2i] = []
	for o in bad:
		if not seen.has(o):
			seen[o] = true
			out_bad.append(o)
	return [fresh, out_bad]


## The kind of bridge the line tool in hand builds where its way leaves dry
## ground: there are no bridge tools, a road, path or track dragged across
## water bridges it, and a path dragged across a road goes over it.
func line_bridge_kind() -> int:
	match tool:
		"road":
			return ParkMap.BRIDGE_ROAD
		"track":
			return ParkMap.BRIDGE_TRACK
	return ParkMap.BRIDGE_FOOT


static func bridge_rate(kind: int) -> int:
	match kind:
		ParkMap.BRIDGE_ROAD:
			return Game.COST_ROAD_BRIDGE
		ParkMap.BRIDGE_TRACK:
			return Game.COST_TRACK_BRIDGE
	return Game.COST_FOOTBRIDGE


## 1 if the line tool must bridge cell `c` (open water), 2 if a path should
## go over it (road with no crossing on it yet), else 0.
func _gap(c: Vector2i, kind: int) -> int:
	var map := Game.map
	if not map.in_bounds(c):
		return 0
	var i := map.idx_v(c)
	if map.bridge[i] != 0:
		return 0
	if map.water[i] == 1:
		return 1
	if kind == ParkMap.BRIDGE_FOOT and map.road[i] == 1 and map.path[i] == 0:
		return 2
	return 0


## Everything a drag of the path, road or track tool from `a` to `b` would
## build: {"cells": new cells of the way on dry ground, "bad": cells it
## cannot take, "spans": the bridges (ParkMap.bridge_plan results; with
## "gap", the line cells crossed, and "crossing" true where a path meets a
## road with no room for a footbridge and crosses on the level instead),
## "line": the dry cells of the line, "cost": the whole price, "bridges":
## the bridges' share of it, "problem": why a bridge cannot be built}.
func line_plan(a: Vector2i, b: Vector2i) -> Dictionary:
	var map := Game.map
	var kind := line_bridge_kind()
	var line := _line_cells(a, b)
	var spans: Array[Dictionary] = []
	var skip := {}       # line cells a bridge carries, or that cannot be crossed
	var taken := {}      # every cell a planned bridge takes
	var planned := {}    # cells that will be road once the bridges stand
	var bad: Array[Vector2i] = []
	var problem := ""
	var bridges := 0
	var k := 0
	while k < line.size():
		var g := _gap(line[k], kind)
		if g == 0:
			k += 1
			continue
		var j := k
		while j < line.size() and _gap(line[j], kind) == g:
			j += 1
		var gap: Array[Vector2i] = line.slice(k, j)
		var plan := {"cells": gap, "line": gap, "pave": [] as Array[Vector2i], "over": false, "problem": ""}
		if k == 0 or j >= line.size():
			plan["problem"] = "Carry on to the far side of the road." if g == 2 else "Carry on to dry ground on the far side: a bridge goes from bank to bank."
		elif line[k - 1].x != line[j].x and line[k - 1].y != line[j].y:
			plan["problem"] = "A bridge runs straight: turn the corner on dry ground."
		else:
			plan = map.bridge_plan(line[k - 1], line[j], kind, false, path_width)
		var key := "bridge_foot" if kind == ParkMap.BRIDGE_FOOT else "bridge_road"
		if plan["problem"] == "" and Game.research != null and not Game.research.is_unlocked(key):
			plan["problem"] = "Bridges have not been developed yet: see the Engineering window."
		plan["gap"] = gap
		plan["crossing"] = g == 2 and plan["problem"] != ""
		if plan["crossing"]:
			pass   # the path is laid across the road as before
		elif plan["problem"] == "":
			var step := Vector2i(signi(line[j].x - line[k - 1].x), signi(line[j].y - line[k - 1].y))
			var cells: Array[Vector2i] = plan["cells"]
			bridges += cells.size() * bridge_rate(kind)
			for c in gap:
				skip[c] = true
			for c in cells:
				taken[c] = true
				planned[c] = true
				for o: Vector2i in [c + step, c - step]:
					if map.can_place_road(o):
						planned[o] = true
			for c: Vector2i in plan["pave"]:
				taken[c] = true
				planned[c] = true
		else:
			problem = plan["problem"]
			for c in gap:
				skip[c] = true
				bad.append(c)
		spans.append(plan)
		k = j
	var dry: Array[Vector2i] = []
	for c in line:
		if not skip.has(c):
			dry.append(c)
	var cells: Array[Vector2i] = []
	match tool:
		"road":
			var laid: Array = _road_cells(dry, planned)
			cells = laid[0]
			bad.append_array(laid[1])
		"track":
			for c in map.track_cells(dry):
				if not taken.has(c):
					cells.append(c)
			for c in dry:
				if not map.is_track(c) and not map.can_place_track(c) and not taken.has(c):
					bad.append(c)
		_:
			var seen := {}
			var lo := -((path_width - 1) / 2)
			for c in dry:
				for dz in range(lo, lo + path_width):
					for dx in range(lo, lo + path_width):
						var o := c + Vector2i(dx, dz)
						if seen.has(o) or taken.has(o):
							continue
						seen[o] = true
						# Onto a road only where the line itself crosses it on the level.
						if map.can_place_path(o) and (not map.is_road(o) or map.is_road(c)):
							cells.append(o)
						elif not (map.in_bounds(o) and map.path[map.idx_v(o)] == 1) and not map.is_road(o):
							bad.append(o)
	return {"cells": cells, "bad": bad, "spans": spans, "line": dry, "cost": cells.size() * _line_cost() + bridges, "bridges": bridges, "problem": problem}


func _commit_line() -> void:
	var map := Game.map
	var plan := line_plan(_drag_cell, _hover_cell)
	var cells: Array[Vector2i] = plan["cells"]
	var kind := line_bridge_kind()
	var built := 0
	for span: Dictionary in plan["spans"]:
		if span["problem"] == "":
			built += 1
	if cells.is_empty() and built == 0:
		if plan["problem"] != "":
			Game.post(plan["problem"], "warn")
		elif tool == "road" and not map.is_road_core(_hover_cell):
			Game.post("No room for a road here: it is four tiles wide and needs all of them clear.", "warn")
		return
	if not Game.spend(int(plan["cost"])):
		return
	for span: Dictionary in plan["spans"]:
		if span["problem"] == "":
			map.build_bridge(span, kind)
	match tool:
		"track":
			map.lay_track(plan["line"])
		"road":
			var fresh: Array[Vector2i] = []
			for c in cells:
				if map.can_place_road(c):
					fresh.append(c)
			map.add_roads(fresh)
		_:
			map.add_paths(cells)
	if plan["problem"] != "":
		Game.post(plan["problem"], "warn")
	Audio.ui("ui_build")


func bridge_kind() -> int:
	return ParkMap.BRIDGE_ROAD if arg == "road" else ParkMap.BRIDGE_FOOT


func bridge_cost(cells: int) -> int:
	return cells * (Game.COST_ROAD_BRIDGE if bridge_kind() == ParkMap.BRIDGE_ROAD else Game.COST_FOOTBRIDGE)


func _commit_bridge() -> void:
	var plan := Game.map.bridge_plan(_drag_cell, _hover_cell, bridge_kind())
	if plan["problem"] != "":
		Game.post(plan["problem"], "warn")
		return
	var cells: Array[Vector2i] = plan["cells"]
	if Game.spend(bridge_cost(cells.size())):
		Game.map.build_bridge(plan, bridge_kind())
		Audio.ui("ui_build")


## The kind of fence the fence tool lays.
func fence_kind() -> int:
	return ParkMap.FENCE_HIGH if arg == "high" else ParkMap.FENCE_BASIC


## The Gate tool (Matt, 2026-12-13): a gate built into a standing fence,
## Gates.WIDE sections wide, on the section pointed at and the one beside it
## on the pointer's side (or the other side, if only that one will do). The
## first of its sections, or NO_EDGE.
func gate_pick() -> Vector3i:
	var map := Game.map
	var e := map.fence_edge_near(_hover_point, 1.2)
	if e == ParkMap.NO_EDGE:
		return e
	var along := _hover_point.x / Game.CELL - e.x if e.z == 0 else _hover_point.z / Game.CELL - e.y
	var first := e if along >= 0.5 else map.edge_along(e, 1 - Gates.WIDE)
	if map.can_place_gate(first):
		return first
	var other := map.edge_along(e, 1 - Gates.WIDE) if along >= 0.5 else e
	return other if map.can_place_gate(other) else first


## What a gate costs on a fence of `kind` (ours, unconfirmed by Matt).
static func gate_cost(kind: int) -> int:
	return Gates.COST_HIGH if kind == ParkMap.FENCE_HIGH else Gates.COST


func _place_gate() -> void:
	var map := Game.map
	var near := map.fence_edge_near(_hover_point, 1.2)
	if near != ParkMap.NO_EDGE and map.hand_gates.has(near):
		# A click on a gate built here takes it out again; the fence stays.
		map.remove_gate(near)
		Audio.ui("ui_bulldoze")
		return
	var e := gate_pick()
	if e == ParkMap.NO_EDGE:
		Game.post("Point at a fence to put a gate in it.", "warn")
		return
	if not map.can_place_gate(e):
		Game.post(_gate_problem(e), "warn")
		return
	if not Game.spend(gate_cost(map.edge_kind(e)), "Construction", true):
		return
	map.place_gate(e)
	Audio.ui("ui_build")


func _gate_problem(e: Vector3i) -> String:
	var map := Game.map
	for k in Gates.WIDE:
		var g := map.edge_along(e, k)
		if not map.edge_valid(g) or map.edge_hp(g) <= 0.0:
			return "A gate needs %d fence sections in a straight line." % Gates.WIDE
		if map.is_gate(g):
			return "There is a gate there already."
		if map.edge_kind(g) != map.edge_kind(e):
			return "A gate goes in one kind of fence, not where two kinds meet."
		for c in map.edge_cells(g):
			if not map.in_bounds(c) or map.is_water(c) or map.building_at(c) != null:
				return "A gate needs open ground on both sides."
	return "Can't put a gate there."


## What upgrading a basic section to high-security costs.
static func upgrade_cost() -> int:
	return int(ParkMap.FENCE_TYPES[ParkMap.FENCE_HIGH]["cost"]) - int(ParkMap.FENCE_TYPES[ParkMap.FENCE_BASIC]["cost"])


func _commit_fence() -> void:
	var map := Game.map
	var kind := fence_kind()
	var edges: Array[Vector3i] = []
	var mend: Array[Vector3i] = []
	var upgrade: Array[Vector3i] = []
	for e in map.fence_line_edges(_drag_vertex, _hover_vertex):
		if map.can_place_fence(e):
			edges.append(e)
		elif kind == ParkMap.FENCE_HIGH and map.edge_hp(e) > 0.0 and map.edge_kind(e) == ParkMap.FENCE_BASIC:
			upgrade.append(e)
		elif map.damaged.has(e):
			mend.append(e)
	# Dragging the high-security tool along an ordinary fence rebuilds it, for the difference in price.
	if not upgrade.is_empty() and Game.spend(upgrade.size() * upgrade_cost()):
		map.upgrade_fences(upgrade)
		Game.post("Upgraded %d fence section%s to high-security." % [upgrade.size(), "" if upgrade.size() == 1 else "s"], "good")
	# Dragging along a damaged fence patches it up, as a ranger would.
	if not mend.is_empty() and Jobs.patch(mend):
		Game.post("Repaired %d damaged fence section%s." % [mend.size(), "" if mend.size() == 1 else "s"], "good")
	if edges.is_empty():
		return
	if Game.spend(edges.size() * int(ParkMap.FENCE_TYPES[kind]["cost"])):
		map.add_fences(edges, kind)
		Audio.ui("ui_build")


## `pressed`: this is the click itself, not the drag moving on to another cell.
func _paint(pressed := false) -> void:
	if not _hover_valid or _hover_cell == _last_paint:
		return
	_last_paint = _hover_cell
	var map := Game.map
	var c := _hover_cell
	if pressed:
		_bollard_removing = false
	if tool == "tree":
		var planted := false
		var kind := tree_kind()
		for pc in tree_plan():
			if Game.spend(tree_cost(), "Construction", true):
				planted = map.add_tree(pc, false, kind) or planted
		if planted:
			map.trees_changed.emit()
		return
	if tool == "grass":
		var laid := 0
		for b in grass_plan():
			if not Game.spend(Game.COST_GRASS, "Construction", true):
				break
			Game.livestock.set_patch(b, 1.0)
			laid += 1
		if laid > 0:
			GrazeMarks.hurried = true
			Audio.ui("ui_build")
			_preview_key = ""
		return
	if tool == "rock":
		if map.can_place_rock(c) and Game.spend(Rocks.cost(rock_size), "Construction", true):
			map.add_rock(c, rock_shape_at(c), rock_size)
			Audio.ui("ui_build")
		return
	if tool == "bollard":
		# A press on a bollard takes it up again; a drag only puts them down.
		if pressed and map.has_bollard(c):
			map.remove_bollard(c)
			Audio.ui("ui_bulldoze")
			_bollard_removing = true
		elif _bollard_removing:
			if map.has_bollard(c):
				map.remove_bollard(c)
		elif map.can_place_bollard(c) and Game.spend(Bollards.COST, "Construction", true):
			map.add_bollard(c)
			Audio.ui("ui_build")
		return
	if paint_size > 0:
		_bulldoze_area()
		return
	# Bulldoze: fence near the cursor first, then building, tree, track, path.
	var e := map.fence_edge_near(_hover_point, 0.7)
	if e != ParkMap.NO_EDGE:
		map.remove_fence(e)
		Audio.ui("ui_bulldoze")
		_last_paint = Vector2i(-99, -99)
		return
	var b := map.building_at(c)
	if b != null:
		# A building goes only for a click on it: a drag along a path that
		# strays onto the bus stop or stand beside it must not take that too.
		if not pressed:
			return
		if b.data.get("kind", "") == "entrance":
			Game.post("An entrance can't be demolished. Use Park Entrance (Operations) to move it.", "warn")
			return
		demolish(b)
		Audio.ui("ui_bulldoze")
		Game.earn(int(b.data["cost"]) / 2, "Refunds")
		Game.post("Demolished %s (refund $%d)." % [b.display_name(), int(b.data["cost"]) / 2])
	elif map.tree[map.idx_v(c)] != 0:
		map.remove_tree(c)
	elif map.rock[map.idx_v(c)] != 0:
		map.remove_rock(c)
	elif map.has_bollard(c):
		map.remove_bollard(c)   # the bollards first, then the path under them
	elif map.is_bridge(c):
		map.remove_bridge(c)
	elif map.is_track(c):
		map.remove_track(c)
	elif map.path[map.idx_v(c)] == 1:
		map.remove_path(c)   # on a crossing the path goes first
	elif map.is_road(c):
		map.remove_road(c)


## Tears `b` down, whoever does it (the bulldozer, the owner's axe, the giant,
## a new entrance replacing the old): the owner is put outside first if he is
## in it or on its deck, its walkways go with it, and it leaves the map, the
## park and the inspector. What it costs or gives back, and what is said, is
## the caller's (Matt's one-implementation rule, 2026-12-13).
static func demolish(b: Building) -> void:
	var map := Game.map
	var pl := Game.player
	if pl != null and is_instance_valid(pl):
		if pl.busy == "inside" and pl.inside != null and is_instance_valid(pl.inside) and pl.inside.building == b:
			pl.leave_building()
		elif pl.busy == "deck" and pl.walkway != null and pl.walkway.building == b:
			pl.leave_deck()
	map.remove_building(b)
	for w in b.walk_cells():
		map.remove_path(w)
	Game.buildings.erase(b)
	if Game.selected == b:
		Game.select(null)
	b.queue_free()


## Clears fences, trees, track, roads and paths in the brush's area. Buildings are only
## demolished one at a time, by the single-cell brush, so a slip can't flatten a street.
func _bulldoze_area() -> void:
	var map := Game.map
	for c in _paint_cells():
		for e in map.cell_edges(c):
			if map.edge_hp(e) > 0.0 or map.broken.has(e):
				map.remove_fence(e)
		var i := map.idx_v(c)
		if map.tree[i] != 0:
			map.remove_tree(c)
		map.remove_rock(c)
		if map.is_bridge(c):
			map.remove_bridge(c)
		elif map.is_track(c):
			map.remove_track(c)
		elif map.is_road(c):
			map.remove_road(c)
			map.remove_path(c)
		elif map.path[i] == 1:
			map.remove_path(c)


func _building_origin() -> Vector2i:
	return held_origin(placing(), _hover_cell, rot)


## The origin of a building of `type` turned `r` as the tools hold it: centered
## on cell `at` (the one under the pointer), a cell back where it is even.
static func held_origin(type: String, at: Vector2i, r: int) -> Vector2i:
	var size := Building.footprint(type, r)
	return at - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)


func _building_problem(origin: Vector2i) -> String:
	var type := placing()
	var info: Dictionary = Game.BUILDINGS[type]
	var size := Building.footprint(type, rot)
	if arg == "viewing_dome" and type == arg:
		var door := _door_problem(origin, size)
		if door != "":
			return door
	if info.get("unique", false) and Game.count_buildings_of_type(arg) > 0:
		return "A park has only one %s." % info["name"]
	return site_problem(type, origin, rot)


## Why a building of `type` can't stand at `origin` turned `r`, or "": a
## fence through it, the ground, and the path or road it must touch. `moving` is the building
## itself when it is being moved (its old place counts as clear).
static func site_problem(type: String, origin: Vector2i, r: int, moving: Building = null) -> String:
	var info: Dictionary = Game.BUILDINGS[type]
	var size := Building.footprint(type, r)
	if Game.map.footprint_fenced(origin, size):
		return "Can't build over a fence."
	if not Game.map.footprint_ok(origin, size, moving):
		return "Can't build there: needs clear, dry, fairly level ground."
	var kind: String = info["kind"]
	var name: String = info["name"]
	var face := faces(type)
	var map := Game.map
	if (kind in PATH_KINDS or kind == "bus_stop") and not info.has("walks"):
		if not map.footprint_touches_path(origin, size, moving):
			return "%s must be built next to a path%s." % [name, ", facing it" if face == "path" else ""]
		if face == "path" and not map.footprint_touches_path(origin, size, moving, r):
			return "%s must face the path, with its front (yellow) on it." % name
	if kind == "bus_stop" or kind == "bus_depot":
		if not map.footprint_touches_road(origin, size):
			return "%s must be built next to a road, facing it." % name
		if not map.footprint_touches_road(origin, size, r):
			return "%s must face the road, with its front (yellow) on it." % name
	return ""


## Which way the front (the door) of a building of `type` must face where it
## is built or moved: "path", "road", or "" for no rule. Matt, 2026-12-13:
## buildings that need a path or a road are placed in the right orientation,
## not with their backs to it. A Bus Stop or a Bus Depot faces its road (a
## stop's path may be on any side). Every other building that must touch a
## path faces it, except those with footpaths of their own (the Grand Garden)
## and those that look the same from every side (data "any_side": the gazebo,
## the round gardens, the egg nest, the picnic tables, the tower, whose
## stairs turn to the path, Deck._tower_way). Buildings that stood with their
## backs to the path before the rule (old saves) stay as they are and work as
## before. Moving one lets it be turned.
static func faces(type: String) -> String:
	var info: Dictionary = Game.BUILDINGS[type]
	var kind: String = info["kind"]
	if kind == "bus_stop" or kind == "bus_depot":
		return "road"
	if kind in PATH_KINDS and not info.has("walks") and not info.get("any_side", false):
		return "path"
	return ""


## Whether `b` stands with its back (or side) to the path or road it must face
## and its front on none: one built before the rule, from an old save. It
## works as before. The inspector says so, and moving it turns it.
static func faces_away(b: Building) -> bool:
	var map := Game.map
	match faces(b.type):
		"path":
			return map.footprint_touches_path(b.origin, b.size) and not map.footprint_touches_path(b.origin, b.size, null, b.rot)
		"road":
			return map.footprint_touches_road(b.origin, b.size) and not map.footprint_touches_road(b.origin, b.size, b.rot)
	return false


## The turn from `r` on round (r, r + 1, ...) at which a building of `type`
## held at cell `at` (`held_origin`) can stand, or `r` when none can. The
## build and move tools turn a building that must face a path or road this
## way as the pointer moves, so it faces one by itself, and the rotate key
## steps on to the next turn that fits.
static func fit_turn(type: String, at: Vector2i, r: int, moving: Building = null) -> int:
	for k in 4:
		var t := (r + k) % 4
		if site_problem(type, held_origin(type, at, t), t, moving) == "":
			return t
	return r


static func _rect_cells(origin: Vector2i, size: Vector2i) -> Array:
	var out := []
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			out.append(Vector2i(x, z))
	return out


# --- Moving a building ---------------------------------------------------------

## What it costs to move `b`: a share of its price (Game.BUILDING_MOVE_SHARE),
## to the nearest $50, and never less than Game.BUILDING_MOVE_LEAST.
static func move_cost(b: Building) -> int:
	return maxi(Game.BUILDING_MOVE_LEAST, roundi(int(b.data.get("cost", 0)) * Game.BUILDING_MOVE_SHARE / 50.0) * 50)


## Why `b` can't be moved at all just now, or "".
static func move_problem(b: Building) -> String:
	if not is_instance_valid(b) or not Game.buildings.has(b):
		return "That building is gone."
	if b.data.get("kind", "") == "entrance":
		return "An entrance moves with Park Entrance (Operations)."
	var balloon := b.get_node_or_null("Balloon") as Balloon
	if balloon != null and (balloon.aloft() or not balloon.riders.is_empty()):
		return "The balloon is up. Wait for it to land."
	var pl := Game.player
	if pl != null and ((pl.inside != null and pl.inside.building == b) or (pl.deck != null and (pl.deck.building == b or Deck.of(b) == pl.deck))):
		return "You are in it. Step outside first."
	return ""


## Why `b` can't be set down at `origin` turned `r`, or "".
static func move_site_problem(b: Building, origin: Vector2i, r: int) -> String:
	if origin == b.origin and posmod(r, 4) == b.rot:
		return "It already stands here."
	var why := site_problem(b.type, origin, r, b)
	if why != "":
		return why
	# A dome and its entrances stay within a tunnel's reach of each other.
	var size := Building.footprint(b.type, r)
	var mid := Vector2(origin) + Vector2(size) * 0.5
	var kind := String(b.data.get("kind", ""))
	for o in Game.buildings:
		var pair: Building = null
		if kind == "dome_entrance" and o == b.linked_dome():
			pair = o
		elif kind == "dome" and o.data.get("kind", "") == "dome_entrance" and o.linked_dome() == b:
			pair = o
		if pair == null:
			continue
		if Rect2i(origin, size).intersects(Rect2i(pair.origin, pair.size)):
			return "The dome and its entrance need separate ground."
		if mid.distance_to(Vector2(pair.origin) + Vector2(pair.size) * 0.5) >= DOME_REACH:
			return "Too far from its %s. The tunnel reaches %d tiles." % ["entrance" if kind == "dome" else "dome", DOME_REACH]
	return ""


## Moves `b` to `origin` turned `r` (-1 keeps its turn), with no checks and no
## charge (the tool, tests and story goals use it). The building is the same
## one afterward: its books, price, prices, breakdown, booked rooms, who
## works there and what they have told the owner are untouched. Guests
## inside come out served, guests queuing or on their way walk to the new
## place, its vehicles drive or fly there. Emits Game.building_moved.
static func move_building(b: Building, origin: Vector2i, r := -1) -> void:
	var map := Game.map
	var from := b.origin
	var from_rot := b.rot
	var linked: Array[Building] = []
	if b.data.get("kind", "") == "dome":
		for o in Game.buildings:
			if o.data.get("kind", "") == "dome_entrance" and o.linked_dome() == b:
				linked.append(o)
	map.remove_building(b)
	for w in b.walk_cells():
		map.remove_path(w)
	level_site(origin, Building.footprint(b.type, b.rot if r < 0 else r))
	b.move_to(origin, b.rot if r < 0 else r)
	map.place_building(b)
	if b.data.has("walks"):
		map.add_paths(b.walk_cells())
	for o in linked:
		o.dome_at = origin
		(o.get_node("Tunnel") as Tunnel).redig()
	if Game.staff != null:
		Game.staff.grounds.moved(b, from)
		Game.staff.building_moved(b)
	for v in Game.visitors.duplicate():
		if is_instance_valid(v):
			v.building_moved(b)
	b.queue.clear()
	Game.building_moved.emit(b, from, from_rot)


## Levels the ground a building is about to stand on to its mean height.
static func level_site(origin: Vector2i, size: Vector2i) -> void:
	var total := 0.0
	var cells := 0
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			total += Game.terrain.cell_height(Vector2i(x, z))
			cells += 1
	Game.terrain.set_rect_height(origin, size, total / cells)


func _relocate_origin() -> Vector2i:
	return held_origin(moving.type, _hover_cell, rot)


func _place_relocate() -> void:
	_face_path()
	var b := moving
	var why := move_problem(b)
	if why == "":
		why = move_site_problem(b, _relocate_origin(), rot)
	if why != "":
		Game.post(why, "warn")
		if not is_instance_valid(b) or not Game.buildings.has(b):
			set_tool("select")
		return
	if not Game.spend(move_cost(b), "Construction"):
		return
	move_building(b, _relocate_origin(), rot)
	Audio.ui("ui_build")
	Game.post("%s moved." % b.display_name(), "good", true)
	if b.data.get("kind", "") == "tour" and not Game.map.footprint_touches_track(b.origin, b.size):
		Game.post("The Tour Station has no track beside it now. Lay tour track to it.", "warn")
	set_tool("select")
	Game.select(b)


func _place_building() -> void:
	_face_path()
	var origin := _building_origin()
	var old := _dome_under_cursor()
	if old != null:
		# A dome that already stands: it gets the entrance, and only that is charged.
		var why := _door_problem(old.origin, old.size)
		if why != "":
			Game.post(why, "warn")
		elif Game.spend(int(Game.BUILDINGS["dome_entrance"]["cost"])):
			spawn_building("dome_entrance", door_spot, door_rot).dome_at = old.origin
			Audio.ui("ui_build")
			_forget_dome()
		return
	var problem := _building_problem(origin)
	if problem != "":
		Game.post(problem, "warn")
		return
	if arg == "viewing_dome":
		_place_dome(origin)
		return
	var info: Dictionary = Game.BUILDINGS[arg]
	if not Game.spend(int(info["cost"])):
		return
	spawn_building(arg, origin, rot, food_theme)
	Audio.ui("ui_build")
	if info["kind"] == "tour" and not Game.map.footprint_touches_track(origin, Building.footprint(arg, rot)):
		Game.post("Now lay tour track starting beside the station.", "info")
	elif not Garage.site_ok(arg, origin, rot):
		var vehicles := "trucks" if info["kind"] == "maintenance" else "jeeps"
		Game.post("Nothing can drive up to the garage doors here, so the %s will park outside. Turn it (%s) so the doors face open ground." % [vehicles, Keys.short("rotate")], "warn")


## The Viewing Dome tool's click, the place under the cursor being right for
## it: the first chooses where the entrance goes, the second builds the dome
## there and the entrance, and charges for both.
func _place_dome(origin: Vector2i) -> void:
	if door_spot == ParkMap.NO_CELL:
		door_spot = origin
		door_rot = rot
		_preview_key = ""
		Audio.ui("ui_build")
		return
	if not Game.spend(dome_cost()):
		return
	spawn_building("viewing_dome", origin, rot)
	spawn_building("dome_entrance", door_spot, door_rot).dome_at = origin
	Audio.ui("ui_build")
	_forget_dome()


# --- Park entrance -----------------------------------------------------------

## Why the park can't open yet (its first entrance can't be built), or "".
## The investors' condition: a Park Headquarters, and something to show the
## guests, which is at least one dinosaur living in an exhibit.
static func opening_problem() -> String:
	if Game.count_buildings("hq") == 0:
		return "The park can't open yet: build the Park Headquarters first (Operations, free)."
	if exhibit_dinosaurs() == 0:
		return "The park can't open yet: guests come for dinosaurs. Fence an enclosure and release a dinosaur in it first."
	return ""


## Living dinosaurs in an exhibit (a fenced region; `ParkMap.is_exhibit`).
static func exhibit_dinosaurs() -> int:
	var n := 0
	for d in Game.dinosaurs:
		if not d.dead and Game.map.is_exhibit(d.exhibit_region()):
			n += 1
	return n


func _entrance_problem(origin: Vector2i) -> String:
	var map := Game.map
	var slot := entrance_slot
	if slot == 1 and entrance_building(0) == null:
		return "Build the main entrance first."
	if slot == 0 and entrance_building(0) == null:
		var closed := opening_problem()
		if closed != "":
			return closed
	var size := Building.footprint("entrance", rot)
	if map.footprint_fenced(origin, size):
		return "Can't build over a fence."
	var old := entrance_building(slot)
	var lo := INF
	var hi := -INF
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if not map.in_bounds(c) or map.is_water(c):
				return "The entrance needs dry ground."
			var b := map.building_at(c)
			if (b != null and b != old) or map.is_track(c) or (map.path[map.idx_v(c)] == 1 and c != map.gate(slot)):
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
	var other := map.gate(1 - slot)
	if map.in_bounds(other) and Vector2(front - other).length() < Game.ENTRANCE_GAP:
		return "Too close to the other entrance: keep the gates at least %s apart." % Units.dist(Game.ENTRANCE_GAP * Game.CELL, false, 10)
	if old != null and old.type == "entrance" and old.origin == origin and old.rot == rot:
		return "The entrance is already here."
	return ""


func _entrance_cost() -> int:
	if entrance_building(entrance_slot) != null:
		return Game.ENTRANCE_MOVE_COST
	return Game.SECOND_ENTRANCE_COST if entrance_slot == 1 else 0


func _place_entrance() -> void:
	var origin := _building_origin()
	var problem := _entrance_problem(origin)
	if problem != "":
		Game.post(problem, "warn")
		return
	var first := entrance_building(entrance_slot) == null
	if not Game.spend(_entrance_cost()):
		return
	place_entrance(origin, rot, entrance_slot)
	Audio.ui("ui_build")
	if first and entrance_slot == 1:
		Game.post("Second entrance built. Guests now arrive through both Welcome Centers: lay paths from its gate into the park.", "good")
	elif first:
		Game.post("The park is open! Lay paths from the Welcome Center's gate to lead guests to your dinosaurs.", "good")
	else:
		Game.post("The %s has moved. Connect its gate to your paths." % ("second entrance" if entrance_slot == 1 else "park entrance"), "good")
	set_tool("path")


## The building of entrance `slot` (0 main, 1 second): the entrance whose
## gate is that slot's gate cell.
static func entrance_building(slot := 0) -> Building:
	var g := Game.map.gate(slot)
	if not Game.map.in_bounds(g):
		return null
	for b in Game.buildings:
		if b.data.get("kind", "") == "entrance" and b.gate_cell() == g:
			return b
	return null


## Which entrance a building is (0 main, 1 second, -1 not an entrance).
static func entrance_slot_of(b: Building) -> int:
	for slot in 2:
		if entrance_building(slot) == b:
			return slot
	return -1


## Puts entrance `slot` (0 main, 1 second) at `origin` as a Welcome Center
## (replacing the old one) and lays the path at its gate.
static func place_entrance(origin: Vector2i, r := 0, slot := 0) -> Building:
	var map := Game.map
	var old := entrance_building(slot)
	if old != null:
		demolish(old)
	map.set_entrance(ParkMap.NO_CELL, slot)
	var size := Building.footprint("entrance", r)
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			map.remove_path(Vector2i(x, z))
	var b := spawn_building("entrance", origin, r)
	map.set_entrance(Building.front_cell("entrance", origin, r), slot)
	for v in Game.visitors:
		v.reroute_exit()
	return b


## Old buildings that have since grown, and what each becomes: the 3 x 2
## gatehouse of saves from before the Welcome Center ("entrance_small"), and
## the Maintenance Workshop and Ranger Station of saves from before their
## garages (2026-12-13, Garage). Each is loaded as its old, hidden type and
## grown here, after the buildings are placed (main._restore).
const GROWS := {"entrance_small": "entrance", "maintenance_small": "maintenance", "ranger_station_small": "ranger_station"}

## Grows every old building of `GROWS` into its new type where it fits, the
## front kept on the same line and the rest grown backward, away from what it
## faces. A gatehouse keeps its gate on the same cell, so the paths, shops and
## fences beside and in front of it are untouched; the others are grown
## centered on their old front, or as near it as the ground allows, and keep
## what they had (books, who works there). Only where the ground behind and
## beside holds no building, path, track, water or fence (or road, but behind
## a gatehouse road squares are cleared) and is level enough (trees are
## cleared); otherwise the old one stays, as it was. Returns how many grew of
## each new type.
static func grow_buildings() -> Dictionary:
	var map := Game.map
	var grown := {}
	for b: Building in Game.buildings.duplicate():
		if not GROWS.has(b.type):
			continue
		var to: String = GROWS[b.type]
		var gate := to == "entrance"
		var slot := entrance_slot_of(b) if gate else -1
		var origin := ParkMap.NO_CELL
		var problem := "not an entrance gate" if gate and slot < 0 else ""
		if problem == "":
			for o in grown_origins(b, to):
				problem = grow_problem(b, o, to)
				if problem == "":
					origin = o
					break
		if origin == ParkMap.NO_CELL:
			print("%s: the old one at %s stays (%s)" % [Game.BUILDINGS[to]["name"], b.origin, problem])
			continue
		var kept := b.to_dict()
		var first := b.cast_cell()
		var rot := b.rot
		demolish(b)
		if gate:
			var roads := 0
			var size := Building.footprint(to, rot)
			for z in range(origin.y, origin.y + size.y):
				for x in range(origin.x, origin.x + size.x):
					if map.is_road(Vector2i(x, z)):
						map.remove_road(Vector2i(x, z))
						roads += 1
			if roads > 0:
				print("Welcome Center: %d road square%s cleared behind the entrance" % [roads, "" if roads == 1 else "s"])
		var nb := spawn_building(to, origin, rot)
		if gate:
			if nb.gate_cell() != map.gate(slot):
				push_warning("grow_buildings: gate moved %s -> %s" % [map.gate(slot), nb.gate_cell()])
		else:
			nb.load_dict(kept)
			if first != nb.origin:
				nb.founded = first   # the same people work there (StaffStory, Interior.cast)
		grown[to] = int(grown.get(to, 0)) + 1
	return grown


## Where `b` could grow into a `to` with its front on the same line, the best
## first: for a gatehouse the one place that keeps its gate; for the others
## centered on the old front, then shifted along it, always over all of the
## old footprint.
static func grown_origins(b: Building, to: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if to == "entrance":
		out.append(grown_origin(b))
		return out
	var old: Vector2i = b.data["size"]
	var big: Vector2i = Game.BUILDINGS[to]["size"]
	var spare := (big.x - old.x) * 0.5
	var back := (old.y - big.y) * 0.5   # the middle moves this far toward the front (negative: back)
	var center := Vector2(b.origin) + Vector2(b.size) * 0.5
	var a := b.rot * PI * 0.5
	var shifts: Array[float] = []
	var dx := fposmod(spare, 1.0)
	while dx <= spare + 0.01:
		shifts.append(dx)
		if dx > 0.01:
			shifts.append(-dx)
		dx += 1.0
	shifts.sort_custom(func(p: float, q: float) -> bool: return absf(p) < absf(q) or (absf(p) == absf(q) and p > q))
	var size := Vector2(Building.footprint(to, b.rot))
	for sx in shifts:
		var off := Vector2(sx * cos(a) + back * sin(a), -sx * sin(a) + back * cos(a))
		var o := center + off - size * 0.5
		out.append(Vector2i(roundi(o.x), roundi(o.y)))
	return out


## Where a Welcome Center goes to replace `b` with its gate and front kept.
static func grown_origin(b: Building) -> Vector2i:
	var big := Building.footprint("entrance", b.rot)
	var small := b.size
	var gate := b.gate_cell()
	match b.rot % 4:
		0:   # front +Z: the front row stays, it grows toward -Z
			return Vector2i(gate.x - big.x / 2, b.origin.y + small.y - big.y)
		1:   # front +X: grows toward -X
			return Vector2i(b.origin.x + small.x - big.x, gate.y - big.y / 2)
		2:   # front -Z: grows toward +Z
			return Vector2i(gate.x - big.x / 2, b.origin.y)
		_:   # front -X: grows toward +X
			return Vector2i(b.origin.x, gate.y - big.y / 2)


## Why the old `b` can't grow into a `to` at `origin` ("" if it can).
static func grow_problem(b: Building, origin: Vector2i, to := "entrance") -> String:
	var map := Game.map
	var size := Building.footprint(to, b.rot)
	var gate := to == "entrance"
	var lo := INF
	var hi := -INF
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if not map.in_bounds(c):
				return "off the map at %s" % c
			var other := map.building_at(c)
			if other != null and other != b:
				return "%s at %s" % [other.type, c]
			var i := map.idx_v(c)
			if other == null and (map.water[i] == 1 or map.path[i] == 1 or map.track[i] == 1 or (not gate and map.is_road(c))):
				return "%s at %s" % ["water" if map.water[i] == 1 else ("path" if map.path[i] == 1 else ("track" if map.track[i] == 1 else "road")), c]
			for n in [c + Vector2i(1, 0), c + Vector2i(0, 1)]:
				if n.x < origin.x + size.x and n.y < origin.y + size.y and map.fence_between(c, n) > 0.0:
					return "a fence at %s" % c
			var h := Game.terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	if hi - lo >= 2.5:
		return "ground too steep (%s)" % Units.height(hi - lo, true)
	if gate and Building.front_cell("entrance", origin, b.rot) != b.gate_cell():
		return "gate would move"
	return ""


## The origin of a Welcome Center turned `r` whose gate is `gate`.
static func entrance_origin(gate: Vector2i, r := 0) -> Vector2i:
	var s := Building.footprint("entrance", r)
	match r % 4:
		0:
			return Vector2i(gate.x - s.x / 2, gate.y - s.y)
		1:
			return Vector2i(gate.x - s.x, gate.y - s.y / 2)
		2:
			return Vector2i(gate.x - s.x / 2, gate.y + 1)
		_:
			return Vector2i(gate.x + 1, gate.y - s.y / 2)


## Places a building without charging for it (used by the tool, loading and scenarios).
## `level`: false when loading, where the saved ground is already as it was
## (leveling again moved the corners shared by neighbors at each load).
static func spawn_building(type: String, origin: Vector2i, r := 0, theme_key := VenueDesign.DEFAULT, level := true) -> Building:
	if level:
		level_site(origin, Building.footprint(type, r))
	var b := Building.new()
	b.setup(type, origin, r, theme_key)
	Game.entities.add_child(b)
	Game.map.place_building(b)
	Game.buildings.append(b)
	if b.data.has("walks"):
		Game.map.add_paths(b.walk_cells())
	if level:
		# Nothing growing across the garage doors (not on a load: the park as saved).
		for c in Garage.driveway(type, origin, r):
			Game.map.remove_tree(c)
	return b


## A reserve's goats and pigs are released by hand like its dinosaurs (Matt, 2026-12-10).
func _place_stock() -> void:
	var c := _hover_cell
	if not Game.has(&"wild_build") or not Stock.KINDS.has(arg):
		return
	if not Game.map.is_walkable(c):
		Game.post("Animals must be released on dry, open ground.", "warn")
		return
	var a: Stock = Game.livestock.release_grown(arg, c)
	if a == null:
		Game.post("The island is full: %d animals, dinosaurs, eggs and livestock together." % Wildlife.CEILING, "warn")
		return
	Game.post("%s released, a %s." % [a.display_name, "male" if a.male else "female"], "good", true)


func _place_dino() -> void:
	var c := _hover_cell
	if not Game.map.is_walkable(c):
		Game.post("Dinosaurs must be released on dry, open ground.", "warn")
		return
	if Game.reserve:
		if Game.wildlife.full():
			Game.post("The island is full: %d animals, dinosaurs, eggs and livestock together." % Wildlife.CEILING, "warn")
			return
		var wild: Dinosaur = Game.wildlife.release(arg, c)
		Game.post("%s released, a %s." % [wild.display_name, "male" if wild.male else "female"], "good", true)
		return
	if not Game.research.take_ready(arg):
		Game.post("No %s hatchling is waiting. Hatch one in the Dinosaurs window." % Game.SPECIES[arg]["name"], "warn")
		set_tool("select")
		return
	var d := spawn_dino(arg, c, float(Game.research.genome[arg]), 0.0)
	Game.post("%s released." % d.display_name, "good")
	if d.loose:
		Game.post("Careful: it is not inside a fenced enclosure.", "warn")
	elif d.needs_high_fence() and d.in_weak_pen():
		Game.post("%s need high-security fences: once grown, it will break through the ordinary fence here." % d.data["name"], "warn")
	elif not d.has_water():
		Game.post("There is no water in this enclosure. Dig a pond (Terrain) or it will go thirsty.", "warn")
	if Game.research.ready_count(arg) == 0:
		set_tool("select")


## Creates a dinosaur without charging for it. number < 0 picks the next free number.
static func spawn_dino(species: String, c: Vector2i, genome := 1.0, growth := 1.0, number := -1, d := Dinosaur.new()) -> Dinosaur:
	d.setup(species, Game.map.cell_center(c), number if number >= 0 else Game.next_dino_number(), genome, growth)
	Game.entities.add_child(d)
	Game.dinosaurs.append(d)
	if d.flight != null:
		d.flight.prepare(d)   # the glide mesh, during load rather than the first takeoff
	var r := Game.map.region_of(c)
	d.loose = r >= 0 and Game.map.is_region_public(r)
	if not d.loose and r >= 0:
		d.home_cell = c
	return d


func _place_move() -> void:
	var what: Object = Game.live(move_target)
	var nest := what as Nest
	var d := what as Dinosaur
	if nest != null and not nest.exists():
		Game.post("The nest is gone.", "warn")
		set_tool("select")
		return
	if nest == null and (d == null or d.dead or d.state != Dinosaur.State.SLEEP or d.carried):
		Game.post("Only a tranquilized dinosaur can be moved.", "warn")
		set_tool("select")
		return
	if d != null and not Game.medical.has_helicopter():
		Game.post(NO_HELICOPTER, "warn")
		set_tool("select")
		return
	if not Game.map.is_walkable(_hover_cell):
		Game.post("It must be set down on dry, open ground.", "warn")
		return
	if not Game.spend(Game.MOVE_COST, "Staff work"):
		return
	if nest != null:
		Game.wildlife.move_nest(nest.data, _hover_cell)
		Game.post("The %s was moved." % nest.title(), "good")
	else:
		d.place_at(_hover_cell)
		Game.post("%s was airlifted to its new home." % d.display_name, "good")
	set_tool("select")


## The fence section a ray meets first, within `max_t`: [edge, distance], or [].
## Walks the ray where it is low enough to touch a fence, and looks for a
## section within reach of each point, below its height.
static func pick_fence(from: Vector3, dir: Vector3, max_t: float) -> Array:
	var map := Game.map
	var t := 0.0
	if dir.y < -0.01:
		# Skip the part of the ray that is far above any fence.
		var top := Game.terrain.height_at(from.x + dir.x * max_t, from.z + dir.z * max_t) + 30.0
		t = maxf(0.0, (from.y - top) / -dir.y)
	while t < max_t:
		var p := from + dir * t
		var fx := p.x / Game.CELL
		var fz := p.z / Game.CELL
		var cands: Array[Vector3i] = []
		if absf(fz - roundf(fz)) * Game.CELL < 0.3:
			cands.append(Vector3i(floori(fx), roundi(fz), 0))
		if absf(fx - roundf(fx)) * Game.CELL < 0.3:
			cands.append(Vector3i(roundi(fx), floori(fz), 1))
		for e in cands:
			if not map.edge_valid(e) or not map.has_fence(e):
				continue
			var top_h := 0.7
			if map.edge_hp(e) > 0.0:
				top_h = 5.6 if map.edge_kind(e) == ParkMap.FENCE_HIGH else 3.0
			var h := p.y - maxf(Game.terrain.height_at(p.x, p.z), Game.WATER_LEVEL)
			if h > -0.3 and h < top_h:
				return [e, t]
		t += 0.12
	return []


## The "walk" tool (Tab in the strategy view, `CameraRig.walk_key`): the owner
## starts walking where the player clicks.
func _place_walk() -> void:
	var at := Player.start_spot(_hover_point)
	if at == Vector3.INF:
		Game.post(WALK_NO_SPOT, "warn")
		return
	var rig := camera.get_parent() as CameraRig
	if rig != null:
		rig.walk_from(at)


const WALK_NO_SPOT := "You can't start there. Pick open ground or a path."


func _select_at(follow: bool) -> void:
	var mouse := get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	var best: Object = pick_at(from, dir)
	if best == null:
		best = Game.map.building_at(_hover_cell)
		# A fence in front of the building (or the ground) the mouse is over.
		var max_t := from.distance_to(_hover_point) + 0.5 if _hover_valid else 400.0
		var fence: Array = pick_fence(from, dir, max_t)
		if not fence.is_empty():
			best = FencePart.new(fence[0])
	Game.select(best)
	if follow and best != null and not best is Building and not best is Nest:
		Game.follow_requested.emit(best)


## A person on foot is picked where the sight line passes through the body:
## within PERSON_BODY of the line from the feet to the top of the head, the
## nearest such person. Only where it passes through nobody (and nothing else)
## is the one it passes closest to picked, within PERSON_REACH. One generous
## margin for all let a neighbor in front take a click on the guest behind.
const PERSON_BODY := 0.22
const PERSON_REACH := 0.8
## An adult's height (m): a guest is drawn `scale_factor` of it.
const PERSON_HEIGHT := 1.75

## Where the sight line (`from`, `dir`: unit length) passes a person whose
## feet are at `at` and whose body runs `body` from there (up, or along the
## ground for one lying down): how far along the line (x) and how far from the
## line through the body (y), both INF beyond PERSON_REACH or behind the eye.
static func person_hit(from: Vector3, dir: Vector3, at: Vector3, body: Vector3) -> Vector2:
	var mid := at + body * 0.5
	var t := (mid - from).dot(dir)
	var half := body.length() * 0.5
	if t <= 0.0 or (from + dir * t).distance_squared_to(mid) > pow(half + PERSON_REACH, 2.0):
		return Vector2(INF, INF)   # (nowhere near: skips the exact test for nearly everyone)
	var pts := Geometry3D.get_closest_points_between_segments(from, from + dir * (t + half + PERSON_REACH), at + body * 0.06, at + body)
	var d := pts[0].distance_to(pts[1])
	if d > PERSON_REACH:
		return Vector2(INF, INF)
	return Vector2((pts[0] - from).dot(dir), d)


## What a sight line picks: the nearest thing it passes through, and the
## person it passes closest to (`near`), for when it passes through nothing.
class Pick:
	var from: Vector3
	var dir: Vector3
	var best: Object = null
	var t := INF
	var near: Object = null
	var near_d := INF

	func _init(f: Vector3, d: Vector3) -> void:
		from = f
		dir = d

	## Something hit `at` along the line.
	func hit(who: Object, at: float) -> void:
		if at < t:
			take(who, at)

	## Something a test of its own found nearer than `t`.
	func take(who: Object, at: float) -> void:
		t = at
		best = who

	func person(who: Object, at: Vector3, body: Vector3) -> void:
		var h := BuildTool.person_hit(from, dir, at, body)
		if h.y <= BuildTool.PERSON_BODY:
			hit(who, h.x)
		elif h.y < near_d:
			near_d = h.y
			near = who


## What a click along the sight line (`from`, `dir`) picks, nearest first: an
## animal, a vehicle, a person on staff, a nest, an aid unit, then a guest
## (only where nothing else is), and failing all of them the person the line
## passes closest to. Null: none (the building or fence there is the
## caller's). Everyone is picked where they are drawn.
func pick_at(from: Vector3, dir: Vector3) -> Object:
	var pick := Pick.new(from, dir)
	for d in Game.dinosaurs:
		if d.carried:
			continue
		var s := d.size() * maxf(1.0, float(d.data["bulk"]))
		var p := d.position + Vector3(0, 2.2 * s, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and (from + dir * t).distance_to(p) < maxf(1.2, 2.6 * s):
			pick.hit(d, t)
	for v in Game.staff.vehicles:
		var p := v.position + Vector3(0, 1.0, 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and (from + dir * t).distance_to(p) < 2.0:
			pick.hit(v, t)
	for c in Game.staff.cleaners:
		pick.person(c, c.position, Vector3(0, PERSON_HEIGHT, 0))
	for w in Game.staff.walkers():
		if not w.is_visible_in_tree():
			continue   # (indoors, or riding the bus)
		pick.person(w, w.position, Vector3(0, PERSON_HEIGHT, 0))
	if Game.wildlife != null:
		# A nest of eggs (Matt, 2026-12-13: to move or sell it).
		var nest := Game.wildlife.pick_nest(from, dir, pick.t)
		if nest != null:
			pick.take(nest, (nest.position() - from).dot(dir))
	if Game.livestock != null:
		var stock := Game.livestock.pick(from, dir, pick.t, 0.35)
		if stock != null:
			pick.take(stock, (stock.position - from).dot(dir))
	if Game.medical != null:
		for u in Game.medical.units():
			var p := u.position + Vector3(0, 1.5, 0)
			var t := (p - from).dot(dir)
			if t > 0.0 and (from + dir * t).distance_to(p) < (4.0 if u is Helicopter else 2.0):
				pick.hit(u, t)
	if pick.best == null:
		for v in Game.visitors:
			if not v.hidden:
				pick.person(v, v.shown_at(), v.shown_axis() * (PERSON_HEIGHT * v.scale_factor))
	return pick.best if pick.best != null else pick.near


# --- Preview -----------------------------------------------------------------

const OK_COL := Color(0.3, 1.0, 0.4, 0.45)
const BAD_COL := Color(1.0, 0.25, 0.2, 0.45)
const NEUTRAL_COL := Color(1.0, 1.0, 1.0, 0.25)
## A building's front, where it must face a path or road: where it meets one, and the rest.
const DOOR_COL := Color(1.0, 0.82, 0.15, 0.7)
const DOOR_DIM := Color(1.0, 0.82, 0.15, 0.3)


## While the building or move tool holds a building that must face a path or
## road (`faces`), it is turned to face one (`fit_turn`) whenever the pointer
## or the turn changes. Where no turn fits it stays as the player turned it.
func _face_path() -> void:
	if not _hover_valid:
		return
	var type := ""
	var who: Building = null
	if tool == "building" and _dome_under_cursor() == null:
		type = placing()
	elif tool == "relocate" and is_instance_valid(moving):
		type = moving.type
		who = moving
	if type == "" or faces(type) == "":
		return
	if "%s|%s|%d" % [type, _hover_cell, rot] == _faced:
		return
	rot = fit_turn(type, _hover_cell, rot, who)
	_faced = "%s|%s|%d" % [type, _hover_cell, rot]


## The cells along the front of a building that must face a path or road,
## brighter where the front meets one.
func _front_quads(mb: MeshBuilder, type: String, origin: Vector2i, r: int) -> void:
	var face := faces(type)
	if face == "":
		return
	var map := Game.map
	var size := Building.footprint(type, r)
	for c in Building.front_cells(type, origin, r):
		if map.in_bounds(c):
			var on := map.is_path_door(origin, size, c) if face == "path" else map.is_road(c)
			_cell_quad(mb, c, DOOR_COL if on else DOOR_DIM)


func _refresh_preview() -> void:
	_face_path()
	var key := "%s|%s|%s|%s|%s|%s|%s|%s|%s|%d|%d|%d|%s" % [tool, arg, _hover_valid, _hover_cell, _hover_vertex, _dragging, _drag_cell, _drag_vertex, rot, terrain_size, paint_size, path_width * 100 + rock_size * 10 + rock_shape, door_spot]
	key += "|" + food_theme
	if tool == "gate":
		key += "|%d|%d" % [roundi(_hover_point.x * 2.0), roundi(_hover_point.z * 2.0)]
	if tool == "walk" and camera != null:
		# The marker follows the pointer exactly, its arrow the view's turn and its size the camera.
		key += "|%d|%d|%d|%d" % [roundi(_hover_point.x * 4.0), roundi(_hover_point.z * 4.0), roundi(camera.global_rotation.y * 40.0), roundi(camera.global_position.distance_to(_hover_point))]
	if tool == "measure":
		# The line follows the pointer exactly, and its width the camera.
		key += "|%s|%d|%.2f|%.1f" % [measure_stage, int(measure_b.length_squared() * 10.0), _hover_point.length_squared(), camera.global_position.length_squared() if camera != null else 0.0]
	if key == _preview_key:
		return
	_preview_key = key
	if _food_preview != null:
		_food_preview.visible = false
	if _hover_valid and tool == "building" and VenueDesign.themed(arg):
		if _food_preview == null:
			_food_preview = MeshInstance3D.new()
			_food_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_food_preview)
		var model_key := arg + "/" + food_theme
		if _food_preview.get_meta("model_key", "") != model_key:
			var model := Building.new()
			model.type = arg
			model.data = Game.BUILDINGS[arg]
			model.food_theme = food_theme
			_food_preview.mesh = model.shared_model()
			model.free()
			_food_preview.set_meta("model_key", model_key)
		var cells := Building.footprint(arg, rot)
		var mid := (Vector2(_building_origin()) + Vector2(cells) * 0.5) * Game.CELL
		_food_preview.position = Vector3(mid.x, Game.terrain.height_at(mid.x, mid.y) + 0.04, mid.y)
		_food_preview.rotation.y = rot * PI * 0.5
		_food_preview.visible = true
	var mb := MeshBuilder.new()
	var hint := ""
	var map := Game.map
	if _hover_valid:
		match tool:
			"select":
				hint = "Click a dinosaur, guest, vehicle or building to inspect it. Double-click to follow. Drag to pan, Ctrl + drag to turn and tilt. Pick a build tool below, then right-click to use it."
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
				var what := "Second entrance (Welcome Center)" if entrance_slot == 1 else "Park entrance (Welcome Center)"
				var moving := entrance_building(entrance_slot) != null
				hint = "%s%s. Guests arrive at the yellow gate square. %s rotates. " % [what, "" if cost == 0 else (": $%d to move" if moving else ": $%d") % cost, Keys.short("rotate")]
				if entrance_slot == 1:
					hint += "Upkeep $%d/day. " % Game.SECOND_ENTRANCE_UPKEEP
				hint += problem if problem != "" else "Right-click to place."
			"raise", "lower", "flatten":
				_brush_preview(mb, NEUTRAL_COL)
				hint = "%s terrain: hold the right button. $%d per step. Mouse wheel: size (Ctrl + wheel zooms)." % [tool.capitalize(), brush_cost()]
			"bridge":
				var kind_name := "Road bridge" if bridge_kind() == ParkMap.BRIDGE_ROAD else "Footbridge"
				if _dragging:
					var plan := map.bridge_plan(_drag_cell, _hover_cell, bridge_kind())
					var cells: Array[Vector2i] = plan["cells"]
					var ok: bool = plan["problem"] == ""
					var over: bool = plan["over"]
					for c in cells:
						if over:
							_cell_quad(mb, c, OK_COL if ok else BAD_COL, maxf(Game.terrain.cell_height(c) + 0.3, Game.terrain.cell_height(c) + (ParkMap.OVER_CLEAR if map.is_road(c) else 0.3)))
						else:
							_cell_quad(mb, c, OK_COL if ok else BAD_COL, Game.WATER_LEVEL + ParkMap.DECK_CLEARANCE)
					for c: Vector2i in plan["pave"]:
						_cell_quad(mb, c, OK_COL if ok else BAD_COL)
					if not over:
						_cell_quad(mb, _drag_cell, OK_COL if ok else BAD_COL)
						_cell_quad(mb, _hover_cell, OK_COL if ok else BAD_COL)
					if over and ok:
						hint = "Footbridge over the road: %d cells with its stairs, $%d" % [cells.size(), bridge_cost(cells.size())]
					else:
						hint = "%s: %d cells, $%d" % [kind_name, cells.size(), bridge_cost(cells.size())] if ok else "%s: %s" % [kind_name, plan["problem"]]
				else:
					_cell_quad(mb, _hover_cell, OK_COL if not map.is_water(_hover_cell) else BAD_COL)
					if bridge_kind() == ParkMap.BRIDGE_FOOT:
						hint = "Footbridge: right-drag in a straight line from one bank, across the water, to the other, or from one side of a road to the other for an arched bridge over it (%d tiles of stairs on each side). $%d per cell. Guests walk over it. Dinosaurs can't use one over water, so it may cross an enclosure's lake." % [ParkMap.OVER_STAIRS, bridge_cost(1)]
					else:
						hint = "Road bridge: right-drag in a straight line from one bank, across the water, to the other. It is as wide as a road, four tiles and two lanes. $%d per cell of deck." % bridge_cost(1)
			"grass":
				# The patches the brush touches: green where new turf goes, faint where the grass is whole.
				var plan := grass_plan()
				var worn := {}
				for b in plan:
					worn[b] = true
				for b in grass_patches():
					var col := Color(OK_COL, 0.3) if worn.has(b) else Color(1.0, 1.0, 1.0, 0.1)
					for dz in Livestock.PATCH:
						for dx in Livestock.PATCH:
							var pc := b * Livestock.PATCH + Vector2i(dx, dz)
							if map.in_bounds(pc) and not map.is_water(pc):
								_cell_quad(mb, pc, col)
				hint = "Grass: right-click or right-drag over grazed or trampled ground to lay fresh turf, %s squares at a time. $%d a square. Mouse wheel: size." % [Units.dist(Livestock.PATCH * Game.CELL), Game.COST_GRASS]
				if not plan.is_empty():
					hint += " Here: %d square%s, $%d." % [plan.size(), "" if plan.size() == 1 else "s", plan.size() * Game.COST_GRASS]
			"path", "track", "road":
				var each := _line_cost()
				var plan := line_plan(_drag_cell if _dragging else _hover_cell, _hover_cell)
				var cells: Array[Vector2i] = plan["cells"]
				var count := cells.size()
				for c in cells:
					_cell_quad(mb, c, OK_COL)
				for c: Vector2i in plan["bad"]:
					_cell_quad(mb, c, BAD_COL)
				var span_cells := 0
				for span: Dictionary in plan["spans"]:
					if span["crossing"] or span["problem"] != "":
						continue
					for c: Vector2i in span["cells"]:
						span_cells += 1
						if span["over"]:
							_cell_quad(mb, c, OK_COL, Game.terrain.cell_height(c) + (ParkMap.OVER_CLEAR if map.is_road(c) else 0.3))
						else:
							_cell_quad(mb, c, OK_COL, Game.WATER_LEVEL + ParkMap.DECK_CLEARANCE)
					for c: Vector2i in span["pave"]:
						_cell_quad(mb, c, OK_COL)
				if tool == "road":
					hint = "Road: right-drag to lay a two-lane road in pieces four tiles wide. Dragged across water it builds a bridge ($%d per tile of deck). Roads may cross paths and fences (a gate is added), but buses never cross a fence. $%d per tile" % [Game.COST_ROAD_BRIDGE, each]
				elif tool == "track":
					hint = "Tour track, two tiles wide: right-drag to lay it, starting beside a Safari Tour Station. It may cross fences (a gate is added). Dragged across water it builds a timber bridge ($%d per tile of deck). $%d per tile" % [Game.COST_TRACK_BRIDGE, each]
				else:
					hint = "Path, %d wide: right-drag to lay it. Dragged across water it builds a footbridge as wide as the path, and across a road one over the traffic ($%d per tile of bridge). Mouse wheel: width, 1 to %d (Ctrl + wheel zooms). $%d per tile" % [path_width, Game.COST_FOOTBRIDGE, PATH_WIDTH_MAX, each]
				if _dragging:
					hint += " (%d new tiles: $%d)" % [count, count * each]
					if span_cells > 0:
						hint += " + bridge, %d tiles: $%d" % [span_cells, int(plan["bridges"])]
					if plan["problem"] != "":
						hint += " | " + String(plan["problem"])
			"fence":
				var kind := fence_kind()
				var each := int(ParkMap.FENCE_TYPES[kind]["cost"])
				var name := String(ParkMap.FENCE_TYPES[kind]["name"])
				if _dragging:
					var count := 0
					var mend := 0
					var up := 0
					for e in map.fence_line_edges(_drag_vertex, _hover_vertex):
						var ok := map.can_place_fence(e)
						var upgrading := not ok and kind == ParkMap.FENCE_HIGH and map.edge_hp(e) > 0.0 and map.edge_kind(e) == ParkMap.FENCE_BASIC
						if ok:
							count += 1
						elif upgrading:
							up += 1
						elif map.damaged.has(e):
							mend += 1
						_edge_bar(mb, e, OK_COL if ok else (Color(0.35, 0.6, 1.0, 0.5) if upgrading else (Color(1.0, 0.85, 0.3, 0.5) if map.damaged.has(e) else BAD_COL)))
					hint = "%s: %d sections, $%d" % [name, count, count * each]
					if up > 0:
						hint += ". Upgrade %d ordinary: $%d" % [up, up * upgrade_cost()]
					if mend > 0:
						hint += ". Repair %d damaged: $%d" % [mend, Jobs.patch_cost(mend)]
				else:
					var p := Vector3(_hover_vertex.x * Game.CELL, Game.terrain.vh(_hover_vertex.x, _hover_vertex.y), _hover_vertex.y * Game.CELL)
					var hgt := 5.6 if kind == ParkMap.FENCE_HIGH else 3.0
					mb.add_box(Transform3D(Basis(), p + Vector3(0, hgt * 0.5, 0)), Vector3(0.5, hgt, 0.5), OK_COL)
					hint = "%s: right-drag between grid corners. $%d per section. Drag over a damaged or broken fence to repair it." % [name, each]
					if kind == ParkMap.FENCE_HIGH:
						hint += " Drag along an ordinary fence to upgrade it ($%d a section)." % upgrade_cost()
			"gate":
				var near := map.fence_edge_near(_hover_point, 1.2)
				if near != ParkMap.NO_EDGE and map.hand_gates.has(near):
					for g in map.gate_run(near):
						_edge_bar(mb, g, BAD_COL)
					hint = "Right-click to take this gate out. The fence stays."
				else:
					var e := gate_pick()
					if e != ParkMap.NO_EDGE:
						var ok := map.can_place_gate(e)
						for k in Gates.WIDE:
							var g := map.edge_along(e, k)
							if map.edge_valid(g):
								_edge_bar(mb, g, OK_COL if ok else BAD_COL)
						hint = "Gate in %s: right-click to build it, $%d. %s" % ["a high-security fence" if map.edge_kind(e) == ParkMap.FENCE_HIGH else "an ordinary fence", gate_cost(map.edge_kind(e)), "" if ok else _gate_problem(e)]
					else:
						hint = "Gate: right-click a fence to put a %d m gate in it ($%d, $%d in a high-security fence). Rangers and mechanics drive only through gates. Animals never pass one." % [Gates.WIDE * int(Game.CELL), Gates.COST, Gates.COST_HIGH]
			"tree":
				# Green where a tree goes, red where none can, faint where the scatter leaves it bare.
				var plan := {}
				for c in tree_plan():
					plan[c] = true
				for c in _paint_cells():
					if plan.has(c):
						_cell_quad(mb, c, OK_COL)
					elif not tree_gap(c) and not map.can_place_tree(c, tree_kind()):
						_cell_quad(mb, c, BAD_COL)
					else:
						_cell_quad(mb, c, Color(1.0, 1.0, 1.0, 0.1))
				hint = "Trees: right-click or right-drag to plant. $%d each. Many dinosaurs want tree cover. Mouse wheel: size." % Game.COST_TREE
				if arg == "giant":
					hint = "Giant trees: right-click or right-drag to plant. $%d each. Only a grown Brachiosaurus reaches the leaves. They stand at least %d cells apart, %d with a bigger brush, and do not hide animals from guests on the ground. Mouse wheel: size." % [Game.COST_GIANT_TREE, ParkMap.GIANT_GAP + 1, GIANT_PATCH_GAP + 1]
				elif paint_size > 1:
					hint += " A big brush plants a thin scatter (about %d%% of the ground): go over it again for a denser wood." % roundi(tree_density() * 100.0)
			"bollard":
				var here := map.has_bollard(_hover_cell)
				_cell_quad(mb, _hover_cell, BAD_COL if here or not map.can_place_bollard(_hover_cell) else OK_COL)
				for c in map.bollard_cells():
					if Vector2(c - _hover_cell).length() < 40.0:
						_cell_quad(mb, c, Color(1.0, 0.8, 0.2, 0.35))
				hint = "Employees only: right-click or right-drag across a path to put up bollards. Staff walk through, guests turn back. $%d a tile. Right-click a bollard to take it down." % Bollards.COST
				if here:
					hint = "Right-click to take these bollards down."
			"rock":
				var ok := map.can_place_rock(_hover_cell)
				var shape := rock_shape_at(_hover_cell)
				Rocks.add(mb, Rocks.code(shape, rock_size), _hover_cell, ParkVisuals.rock_base(Game.terrain, _hover_cell), OK_COL if ok else BAD_COL)
				hint = "Rocks (%s, about %s): right-click or right-drag to set them down, on land or in water. $%d each. Mouse wheel: size. %s: shape." % [
					"mixed shapes" if rock_shape < 0 else Rocks.NAMES[rock_shape].to_lower(), Units.dist(Rocks.width(rock_size), true), Rocks.cost(rock_size), Keys.short("rotate")]
			"bulldoze":
				var e := map.fence_edge_near(_hover_point, 0.7)
				if paint_size > 0:
					for c in _paint_cells():
						_cell_quad(mb, c, BAD_COL)
					hint = "Bulldoze area: right-click or right-drag to clear fences, trees, rocks, track, roads and paths (buildings are left standing). Mouse wheel: size."
				else:
					if e != ParkMap.NO_EDGE:
						_edge_bar(mb, e, BAD_COL)
					else:
						_cell_quad(mb, _hover_cell, BAD_COL)
					hint = "Bulldoze: right-click or right-drag to remove fences, trees, rocks, track, roads and paths. A building takes a click of its own (50% refund). Mouse wheel: size."
					if e != ParkMap.NO_EDGE and Plot.is_line(e):
						hint += " WARNING: this fence is the line. Removing it breaks the peace with Moby."
					elif e == ParkMap.NO_EDGE:
						var hb: Building = map.building_at(_hover_cell)
						if hb != null and Plot.is_offering(hb):
							hint += " WARNING: this feeder is the offering to Moby. Removing it breaks the peace."
			"building":
				var type := placing()
				var info: Dictionary = Game.BUILDINGS[type]
				var origin := _building_origin()
				var size := Building.footprint(type, rot)
				var problem := _building_problem(origin)
				var staged := arg == "viewing_dome"
				var old := _dome_under_cursor()
				if staged and type == arg:
					# The entrance's chosen place, while the dome is being placed.
					var ds := Building.footprint("dome_entrance", door_rot)
					for z in range(door_spot.y, door_spot.y + ds.y):
						for x in range(door_spot.x, door_spot.x + ds.x):
							_cell_quad(mb, Vector2i(x, z), Color(0.35, 0.6, 1.0, 0.5))
					if old != null:
						origin = old.origin
						size = old.size
						problem = _door_problem(origin, size)
				for z in range(origin.y, origin.y + size.y):
					for x in range(origin.x, origin.x + size.x):
						_cell_quad(mb, Vector2i(x, z), OK_COL if problem == "" else BAD_COL)
				if old == null:
					_front_quads(mb, type, origin, rot)
				# A small arrow shows which way the front faces.
				var front := Vector2(0, 1).rotated(-rot * PI * 0.5)
				var mid := Vector3((origin.x + size.x * 0.5) * Game.CELL, 0, (origin.y + size.y * 0.5) * Game.CELL)
				mid += Vector3(front.x, 0, front.y) * (maxi(size.x, size.y) * Game.CELL * 0.5 + 0.6)
				mid.y = map.ground_y(mid.x, mid.z) + 0.3
				mb.add_box(Transform3D(Basis(), mid), Vector3(0.6, 0.3, 0.6), NEUTRAL_COL)
				hint = "%s: %s, upkeep $%d/day" % [info["name"], "free (paid for by the investors)" if int(info["cost"]) == 0 else "$%d" % int(info["cost"]), int(info["upkeep"])]
				var kind := String(info["kind"])
				if Staff.crew_size(kind) > 0:
					hint += ", $%d/day per employee" % Staff.wage(kind)
				elif info.has("salaries"):
					hint += ", wages $%d/day" % int(info["salaries"])
				hint += ". %s rotates. " % Keys.short("rotate")
				if faces(type) != "":
					hint += "Its front (yellow) must face a %s. " % faces(type)
				if VenueDesign.themed(arg):
					hint += "Mouse wheel: style, now %s (Ctrl + wheel zooms). " % VenueDesign.THEMES[food_theme].name
				if arg in GARDEN_SIZES:
					hint += "Mouse wheel: size, now %d x %d (Ctrl + wheel zooms). " % [size.x, size.y]
				hint += problem if problem != "" else "Right-click to build."
				if problem == "":
					hint += Plot.warn_beyond(_rect_cells(origin, size), info.get("kind", "") == "feeder" and info.get("diet", "") == "carnivore")
				if staged and problem != "":
					hint = "Viewing Dome, step %d of 2 (the %s): %s" % [1 if type != arg else 2, "entrance" if type != arg else "dome", problem]
				elif staged and type != arg:
					hint = "Viewing Dome, step 1 of 2: right-click beside a path, outside the fence, for the entrance. The dome comes next. $%d for both. %s rotates." % [dome_cost(), Keys.short("rotate")]
				elif staged and old != null:
					hint = "Viewing Dome, step 2 of 2: right-click to join the entrance (blue) to this dome. $%d for the entrance." % int(Game.BUILDINGS["dome_entrance"]["cost"])
				elif staged:
					hint = "Viewing Dome, step 2 of 2: right-click inside an enclosure, within %d tiles of the entrance (blue), for the dome. $%d for both. Esc goes back." % [DOME_REACH, dome_cost()]
			"relocate":
				if is_instance_valid(moving) and Game.buildings.has(moving):
					var origin := _relocate_origin()
					var size := Building.footprint(moving.type, rot)
					var problem := move_problem(moving)
					if problem == "":
						problem = move_site_problem(moving, origin, rot)
					for c in moving.cells():
						_cell_quad(mb, c, NEUTRAL_COL)
					for z in range(origin.y, origin.y + size.y):
						for x in range(origin.x, origin.x + size.x):
							_cell_quad(mb, Vector2i(x, z), OK_COL if problem == "" else BAD_COL)
					_front_quads(mb, moving.type, origin, rot)
					var front := Vector2(0, 1).rotated(-rot * PI * 0.5)
					var mid := Vector3((origin.x + size.x * 0.5) * Game.CELL, 0, (origin.y + size.y * 0.5) * Game.CELL)
					mid += Vector3(front.x, 0, front.y) * (maxi(size.x, size.y) * Game.CELL * 0.5 + 0.6)
					mid.y = map.ground_y(mid.x, mid.z) + 0.3
					mb.add_box(Transform3D(Basis(), mid), Vector3(0.6, 0.3, 0.6), NEUTRAL_COL)
					hint = "Move the %s: $%d. %s rotates. %s" % [moving.display_name(), move_cost(moving), Keys.short("rotate"), problem if problem != "" else "Right-click to set it down. Esc cancels."]
					if problem == "":
						hint += Plot.warn_beyond(_rect_cells(origin, size), Livestock.is_feeder(moving))
						if Plot.is_offering(moving) and Plot.warn_beyond(_rect_cells(origin, size)) == "":
							hint += " WARNING: this feeder is the offering to Moby. Moving it off his side breaks the peace."
				else:
					hint = "That building is gone. Press Esc."
			"dino", "move", "stock":
				var ok := map.is_walkable(_hover_cell)
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						var c := _hover_cell + Vector2i(dx, dz)
						if map.in_bounds(c):
							_cell_quad(mb, c, OK_COL if ok else BAD_COL)
				if tool == "stock":
					hint = "Release a %s: right-click on dry ground. %d on the island." % [String(Stock.KINDS[arg]["name"]).to_lower(), Game.livestock.count(arg)]
				elif tool == "dino" and Game.reserve:
					hint = "Release %s: right-click on dry ground. %d on the island." % [Game.SPECIES[arg]["name"], Game.wildlife.count(arg)]
				elif tool == "dino":
					hint = "Release %s hatchling (%d waiting): right-click inside an enclosure." % [Game.SPECIES[arg]["name"], Game.research.ready_count(arg)]
				else:
					hint = "Move: right-click where to set the %s down. $%d." % ["nest" if Game.live(move_target) is Nest else "dinosaur", Game.MOVE_COST]
				if ok and map.is_region_public(map.region_of(_hover_cell)):
					hint += " WARNING: this spot is not enclosed!"
	if tool == "walk":
		hint = _walk_preview(mb) if _hover_valid else ""
		if hint == "":
			hint = "Walk: click the ground where you want to start. %s starts you in the middle of the view. Esc cancels." % Keys.short("walk_mode")
	if tool == "measure":
		hint = "Measure: right-click a place on the ground, then right-click another. The small peaks mark height above the sea."
		var m := measure()
		if not m.is_empty():
			_measure_line(mb, m["a"], m["b"], bool(m["set"]))
			if bool(m["set"]):
				hint = "Measure: right-click to start a new line. Esc clears it."
			else:
				hint = "Measure: right-click to set the second point. Esc clears the line."
	Game.tool_hint = hint
	mb.commit(_preview_mesh)


## The measured line, laid over the ground from `a` to `b`, with a pin at each
## end. As wide on the screen at any zoom.
func _measure_line(mb: MeshBuilder, a: Vector3, b: Vector3, fixed: bool) -> void:
	var col := Color(1.0, 0.86, 0.35, 0.95) if fixed else Color(1.0, 0.95, 0.75, 0.85)
	var eye := camera.global_position
	var w := clampf(eye.distance_to((a + b) * 0.5) * 0.004, 0.08, 1.2)
	var flat := Vector2(b.x - a.x, b.z - a.z)
	var steps := clampi(ceili(flat.length()), 1, 600)
	var side := Vector3(-flat.y, 0.0, flat.x).normalized() * w if flat.length() > 0.01 else Vector3(w, 0.0, 0.0)
	var prev := Vector3.ZERO
	for i in steps + 1:
		var f := float(i) / steps
		var p := a.lerp(b, f)
		p.y = surface_y(p.x, p.z) + 0.15 + w * 0.5
		if i > 0:
			mb.quad(prev - side, prev + side, p + side, p - side, col, Vector3.UP)
		prev = p
	for end: Vector3 in [a, b]:
		var foot := Vector3(end.x, surface_y(end.x, end.z), end.z)
		var pin := Transform3D(Basis.IDENTITY, foot)
		mb.add_cylinder(pin, w * 0.6, w * 0.6, w * 14.0, 8, Color(0.98, 0.96, 0.9, 0.95))
		mb.add_cylinder(Transform3D(Basis.IDENTITY, foot + Vector3(0, w * 14.0, 0)), w * 2.2, w * 2.2, w * 2.2, 10, Color(0.85, 0.2, 0.15, 0.95))


## The "walk" tool's marker: a figure of the owner's height where he will
## stand, a ring and an arrow the way he will face (the view's way), sized to
## be seen from far off. Returns the hint for the spot ("" for the usual one).
func _walk_preview(mb: MeshBuilder) -> String:
	var at := Player.start_spot(_hover_point)
	var map := Game.map
	var eye := camera.global_position
	if at == Vector3.INF:
		var x := Vector3(_hover_point.x, maxf(surface_y(_hover_point.x, _hover_point.z), Game.WATER_LEVEL) + 0.15, _hover_point.z)
		var r := clampf(eye.distance_to(x) * 0.02, 1.0, 10.0)
		mb.add_ring(x, r * 0.8, r, 24, BAD_COL)
		return WALK_NO_SPOT
	var col := Color(0.35, 1.0, 0.45, 0.8)
	var foot := at + Vector3(0, 0.12, 0)
	var r := clampf(eye.distance_to(foot) * 0.02, 1.0, 10.0)
	mb.add_ring(foot, r * 0.78, r, 28, col)
	# The arrow: the way the view looks, flat on the ground.
	var fwd := -camera.global_basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.01 else Vector3(0, 0, -1)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var tip := foot + fwd * r * 1.9
	var base := foot + fwd * r * 1.15
	mb.tri(base - side * r * 0.45, tip, base + side * r * 0.45, col, Vector3.UP)
	# Him, life-size: legs and body as a slim post, a head on top.
	var body := Color(0.9, 1.0, 0.92, 0.7)
	mb.add_cylinder(Transform3D(Basis.IDENTITY, at), 0.16, 0.24, 1.45, 10, body)
	mb.add_sphere(Transform3D(Basis.IDENTITY, at + Vector3(0, 1.62, 0)), Vector3(0.14, 0.15, 0.14), 10, 6, body)
	var c := map.world_to_cell(at)
	var r_id := map.region_of(c)
	if not map.is_region_public(r_id):
		for d in map.region_dinosaurs(r_id):
			if d.is_carnivore():
				return "Walk: click to start here. WARNING: carnivores live in this exhibit."
	return ""


## Shades the cells the terrain brush reaches.
func _brush_preview(mb: MeshBuilder, col: Color) -> void:
	var radius := brush_radius()
	var r := ceili(radius)
	for dz in range(-r, r):
		for dx in range(-r, r):
			var c := _hover_cell + Vector2i(dx, dz)
			if Game.map.in_bounds(c) and Vector2(c).distance_to(Vector2(_hover_cell)) <= radius:
				_cell_quad(mb, c, col)


## A colored square on a cell; `at` puts it flat at that height instead of on the ground.
func _cell_quad(mb: MeshBuilder, c: Vector2i, col: Color, at := -INF) -> void:
	var t := Game.terrain
	var lift := 0.12
	var a := Vector3(c.x * Game.CELL, t.vh(c.x, c.y) + lift, c.y * Game.CELL)
	var b := Vector3((c.x + 1) * Game.CELL, t.vh(c.x + 1, c.y) + lift, c.y * Game.CELL)
	var d := Vector3((c.x + 1) * Game.CELL, t.vh(c.x + 1, c.y + 1) + lift, (c.y + 1) * Game.CELL)
	var e := Vector3(c.x * Game.CELL, t.vh(c.x, c.y + 1) + lift, (c.y + 1) * Game.CELL)
	if at > -INF:
		a.y = at + lift
		b.y = at + lift
		d.y = at + lift
		e.y = at + lift
	elif Game.map.is_bridge(c):
		var y := Game.map.cell_center(c).y + lift
		a.y = y
		b.y = y
		d.y = y
		e.y = y
	mb.tri(a, b, d, col, Vector3.UP)
	mb.tri(a, d, e, col, Vector3.UP)


func _edge_bar(mb: MeshBuilder, e: Vector3i, col: Color) -> void:
	var v := Game.map.edge_vertices(e)
	var t := Game.terrain
	var a := Vector3(v[0].x * Game.CELL, maxf(t.vh(v[0].x, v[0].y), Game.WATER_LEVEL), v[0].y * Game.CELL)
	var b := Vector3(v[1].x * Game.CELL, maxf(t.vh(v[1].x, v[1].y), Game.WATER_LEVEL), v[1].y * Game.CELL)
	mb.add_beam(a + Vector3(0, 1.5, 0), b + Vector3(0, 1.5, 0), 0.35, 3.0, col)
