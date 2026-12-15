class_name Minimap
extends Control
## A small map of the whole island: land shaded by height, water, forest,
## paths, tour track, fences and buildings, with dinosaurs as dots and the
## camera's position. Click or drag on it to move the view there.
##
## The picture is repainted a few rows a frame, so it costs next to nothing
## and is never more than a second or two out of date. It is drawn mirrored
## so that it matches the default view (entrance at the bottom).

const SIDE := 208.0
const SIDE_LARGE := 520.0
const ROWS_PER_FRAME := 6

## Overlays: what the simulation knows, drawn over the map (never on the 3D
## ground: the terrain's vertex channels are full). `MODES` is the order of
## the switch; `LEGEND` says how to read each.
const MODES: Array[String] = ["", "guests", "needs", "viewing", "takings", "staff"]
const MODE_NAMES := {"": "Terrain", "guests": "Guests", "needs": "Unmet needs", "viewing": "Viewing", "takings": "Takings", "staff": "Staff reach"}
const LEGEND := {
	"": "",
	"guests": "Guests now, per 32 m square: yellow a few, red a crowd.",
	"needs": "Where a guest's need went unmet in the last day: orange food, blue drink, purple restroom, white a seat. Squares: what serves them.",
	"viewing": "Path near an animal: green a clear view, red hidden by trees or ground.",
	"takings": "Income yesterday and today: the bigger the disk, the more. A red ring took nothing.",
	"staff": "Reach of First Aid Clinics (white: their paramedic) Landscaping Sheds (green) and Security Posts (blue).",
}
# Brighter tints for small marks over the dimmed terrain. Keep the legend hues.
const RED := Color("#ef604b")
const YELLOW := Color("#f9d95a")
const GREEN := Color("#54ef82")
const BLUE := Color("#68baff")
const NEED_COLORS := {"food": Color("#ffa34c"), "drink": BLUE, "restroom": Color("#d08aff"), "seat": Palette.CLOUD_LIT}
const NEED_SERVES := {"hunger": "food", "meal": "food", "thirst": "drink", "bladder": "restroom", "rest": "seat"}
const VIEW_CELLS_PER_FRAME := 150

var rig: CameraRig
var mode := "":
	set(value):
		mode = value if MODES.has(value) else ""
		_view_cells = PackedInt32Array()
		_views.clear()
		# An overlay is about the park, which may be a small part of the island.
		if mode != "":
			fit_park()
		else:
			view = Rect2(0, 0, 1, 1)
		queue_redraw()
var large := false:
	set(value):
		large = value
		custom_minimum_size = Vector2.ONE * (SIDE_LARGE if large else SIDE)

## The part of the map shown, as fractions of the (mirrored) picture: all of
## it, or closer in (the wheel over the map, `fit_park`).
var view := Rect2(0, 0, 1, 1)
const VIEW_MIN := 0.08


## Shows the built part of the island: everything with a building or an
## animal on it, with a margin (the whole island if nothing is built).
func fit_park() -> void:
	if _n == 0 and not _prepare():
		return
	var span := _n * Game.CELL
	var box := Rect2()
	var any := false
	var spots: Array[Vector3] = []
	for b in Game.buildings:
		spots.append(b.center())
	for d in Game.dinosaurs:
		if not d.dead:
			spots.append(d.position)
	for p in spots:
		var f := Vector2(1.0 - p.x / span, 1.0 - p.z / span)
		box = Rect2(f, Vector2.ZERO) if not any else box.expand(f)
		any = true
	if not any:
		view = Rect2(0, 0, 1, 1)
		return
	var side := clampf(maxf(box.size.x, box.size.y) * 1.3 + 0.04, VIEW_MIN, 1.0)
	_set_view(box.get_center(), side)


func _set_view(center: Vector2, side: float) -> void:
	side = clampf(side, VIEW_MIN, 1.0)
	var corner := (center - Vector2(side, side) * 0.5).clamp(Vector2.ZERO, Vector2.ONE * (1.0 - side))
	view = Rect2(corner, Vector2(side, side))
	queue_redraw()


# Viewing overlay: the path cells and what each sees, worked out a few a frame.
var _view_cells := PackedInt32Array()
var _view_at := 0
var _views := {}             # cell index -> 0..1, the best view it has of an animal

var _n := 0
var _data := PackedByteArray()
var _tex: ImageTexture
var _row := 0
var _upload_in := 0
## The map is painted again quickly (ROWS_PER_FRAME) for this many passes after
## something on it changed, and otherwise a row a frame, which costs a sixth
## and still puts right anything that changed without saying so.
var _fast := 2
var _changes := -1
var _heights_from: Terrain
var _dragging := false


func _ready() -> void:
	custom_minimum_size = Vector2(SIDE, SIDE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	tooltip_text = "Map (%s). Click to move the view. The wheel zooms." % Keys.short("map")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


## Paints the whole picture at once (start-up, and for --mapimg).
func paint_all() -> void:
	if not _prepare():
		return
	_paint_rows(0, _n)
	_upload()


## Paints rows z0..z1 ahead of the park's first frame (the loading screen
## calls it a slice a frame) and shows the picture once the last row is in.
## Painted whole in the first frame instead it was about 60 ms on the
## showcase (2026-12-13).
func paint_ahead(z0: int, z1: int) -> void:
	if not _prepare():
		return
	_paint_rows(z0, mini(z1, _n))
	if z1 >= _n:
		_upload()


func save_png(path: String) -> void:
	paint_all()
	Image.create_from_data(_n, _n, false, Image.FORMAT_RGB8, _data).save_png(path)


func _prepare() -> bool:
	var map := Game.map
	if map == null or map.n == 0:
		return false
	if _n != map.n:
		_n = map.n
		_data.resize(_n * _n * 3)
		_tex = null
		_row = 0
	return true


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not _prepare():
		return
	if _tex == null:
		paint_all()
	var map := Game.map
	if map.changes != _changes:
		_changes = map.changes
		_fast = 2
	if _heights_from != Game.terrain:
		_heights_from = Game.terrain
		Game.terrain.heights_changed.connect(func(_r: Rect2i) -> void: _fast = 2)
	var to := mini(_n, _row + (ROWS_PER_FRAME if _fast > 0 else 1))
	_paint_rows(_row, to)
	_row = 0 if to >= _n else to
	if _row == 0:
		if _fast > 0:
			_fast -= 1
		else:
			_upload_in = 0   # a slow pass is shown when it is whole
	if mode == "viewing":
		_survey_views()
	if _fast > 0 or _row == 0:
		_upload_in -= 1
	if _upload_in <= 0:
		_upload_in = 12
		_upload()
	queue_redraw()


func _upload() -> void:
	var img := Image.create_from_data(_n, _n, false, Image.FORMAT_RGB8, _data)
	if _tex == null:
		_tex = ImageTexture.create_from_image(img)
	else:
		_tex.update(img)


## Colors cells z0..z1 into the pixel buffer (mirrored in both axes).
func _paint_rows(z0: int, z1: int) -> void:
	var map := Game.map
	var hs := Game.terrain.heights
	var n := _n
	var n1 := n + 1
	for z in range(z0, z1):
		var o := ((n - 1 - z) * n + n - 1) * 3
		for x in n:
			var i := z * n + x
			var v := z * n1 + x
			var h := (hs[v] + hs[v + 1] + hs[v + n1] + hs[v + n1 + 1]) * 0.25
			var color: Color
			if map.bld[i] != null:
				color = Palette.PLATE_PAPER
			elif map.bridge[i] != 0:
				color = Palette.PACKED_EARTH
			elif map.road[i] == 1:
				color = Palette.SLATE
			elif map.path[i] == 1:
				color = Palette.LIMESTONE
			elif map.track[i] == 1:
				color = Palette.STAINED_TIMBER
			elif map.water[i] == 1:
				color = Palette.SHALLOWS.lerp(Palette.DEEP, clampf(-h / 4.0, 0.0, 1.0))
			elif map.fence_h[i] > 0.0 or map.fence_v[v] > 0.0:
				color = Palette.INK
			else:
				# Lit from the northwest. Leave room for highlights on the sand.
				var shade := clampf(1.0 + (hs[v + n1 + 1] - hs[v]) * 0.22, 0.6, 1.4)
				if h < 0.5:
					color = Palette.SAND * minf(shade, 1.15)
				elif map.tree[i] != 0:
					color = Palette.MOSS * shade
				else:
					color = Palette.LEAF.lerp(Palette.ROCK_LIT, clampf(h / 14.0, 0.0, 1.0)) * shade
			_data[o] = color.r8
			_data[o + 1] = color.g8
			_data[o + 2] = color.b8
			o -= 3


## Reach on the map of a staff building: [meters, color], or [].
static func staff_reach(b: Building) -> Array:
	match String(b.data.get("kind", "")):
		"clinic":
			return [Medical.CLINIC_REACH, Palette.CLOUD_LIT]
		"landscaping":
			return [Gardener.WORK_RADIUS * Game.CELL, GREEN]
		"security":
			return [Guard.WORK_RADIUS * Game.CELL, BLUE]
	return []


## The viewing overlay's figures: for each path cell within watching range of
## an animal in an exhibit, the best view it has of one (ParkMap.sight).
func _survey_views() -> void:
	var map := Game.map
	if _view_cells.is_empty() or _view_at >= _view_cells.size():
		_view_cells = PackedInt32Array()
		var n := _n
		for i in n * n:
			if map.path[i] == 1:
				_view_cells.append(i)
		_view_at = 0
		if _view_cells.is_empty():
			return
	var reach := Visitor.VIEW_RANGE * 0.7
	var cell := Game.CELL
	var to := mini(_view_cells.size(), _view_at + VIEW_CELLS_PER_FRAME)
	for k in range(_view_at, to):
		var i := _view_cells[k]
		var p := Vector3((i % _n + 0.5) * cell, 0.0, (i / _n + 0.5) * cell)
		var best := -1.0
		for d in Game.dinosaurs:
			if d.dead or d.loose or d.carried:
				continue
			if absf(d.position.x - p.x) > reach or absf(d.position.z - p.z) > reach:
				continue
			if best < 0.0:
				p.y = map.ground_y(p.x, p.z)
			best = maxf(best, map.sight(p + Visitor.EYE, d.sight_point()))
		if best < 0.0:
			_views.erase(i)
		else:
			# Ease it: the animals move about.
			var was: float = _views.get(i, best)
			_views[i] = lerpf(was, best, 0.5)
	_view_at = to


## How many things the overlay drew (tests).
var drawn := 0


func _draw_overlay() -> void:
	drawn = 0
	var px := size.x / (_n * view.size.x)
	var cell := Game.CELL
	match mode:
		"guests":
			var side := ParkSim.crowd_side
			if side == 0:
				return
			var block := px * ParkSim.CROWD_BLOCK
			for bz in side:
				for bx in side:
					var c := ParkSim.crowd[bz * side + bx]
					if c <= 0:
						continue
					var t := clampf(c / 30.0, 0.0, 1.0)
					var corner := _to_local_point(Vector3((bx + 1) * ParkSim.CROWD_BLOCK * cell, 0.0, (bz + 1) * ParkSim.CROWD_BLOCK * cell))
					draw_rect(Rect2(corner, Vector2(block, block)), Color(YELLOW.lerp(RED, t), 0.3 + 0.45 * t))
					drawn += 1
		"needs":
			for b in Game.buildings:
				var kinds: Array = [String(b.data.get("serves", ""))]
				kinds.append_array(b.data.get("also", []))
				for s: String in kinds:
					if NEED_SERVES.has(s):
						var at := _to_local_point(b.center())
						var r := maxf(2.0, px * 1.5)
						draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color(Palette.INK, 0.8))
						draw_rect(Rect2(at - Vector2(r - 1.0, r - 1.0), Vector2(r - 1.0, r - 1.0) * 2.0), NEED_COLORS[NEED_SERVES[s]])
						break
			var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
			for m: Array in ParkSim.need_marks:
				var age := (now - float(m[3])) / Game.DAY_LENGTH
				if age > 1.0 or age < 0.0:
					continue
				var col: Color = NEED_COLORS[m[2]]
				col.a = 0.9 - 0.6 * age
				draw_circle(_to_local_point(Vector3(float(m[0]), 0.0, float(m[1]))), maxf(2.0, px * 1.6), col)
				drawn += 1
		"viewing":
			var r := maxf(1.0, px)
			for i: int in _views:
				var t := clampf(float(_views[i]), 0.0, 1.0)
				var at := _to_local_point(Vector3((i % _n + 1) * cell, 0.0, (i / _n + 1) * cell))
				draw_rect(Rect2(at, Vector2(r, r)), Color(RED.lerp(GREEN, t), 0.95))
				drawn += 1
		"takings":
			var most := 1.0
			for b in Game.buildings:
				most = maxf(most, b.income_today + b.income_yesterday)
			for b in Game.buildings:
				if not b.is_priced():
					continue
				var at := _to_local_point(b.center())
				var got := float(b.income_today + b.income_yesterday)
				if got <= 0.0:
					draw_arc(at, maxf(3.0, px * 2.0), 0.0, TAU, 12, RED, 1.5, true)
				else:
					var r := lerpf(3.0, size.x * 0.045, sqrt(got / most))
					draw_circle(at, r + 1.0, Color(Palette.INK, 0.6))
					draw_circle(at, r, Color(GREEN, 0.85))
				drawn += 1
		"staff":
			for b in Game.buildings:
				var reach := staff_reach(b)
				if reach.is_empty():
					continue
				var at := _to_local_point(b.center())
				var r := float(reach[0]) / cell * px
				var col: Color = reach[1]
				draw_circle(at, r, Color(col.r, col.g, col.b, 0.14))
				draw_arc(at, r, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.9), 1.5, true)
				draw_circle(at, 2.5, col)
				drawn += 1


func _to_local_point(world: Vector3) -> Vector2:
	var span := _n * Game.CELL
	return (Vector2(1.0 - world.x / span, 1.0 - world.z / span) - view.position) / view.size * size


func _draw() -> void:
	if _tex == null:
		return
	draw_texture_rect_region(_tex, Rect2(Vector2.ZERO, size), Rect2(view.position * _n, view.size * _n))
	if mode != "":
		# Dim the ground a little so the overlay reads.
		draw_rect(Rect2(Vector2.ZERO, size), Color(Palette.INK, 0.37))
		_draw_overlay()
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var p := _to_local_point(d.position)
		var col := RED if d.data["diet"] == "carnivore" else YELLOW
		draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(Palette.INK, 0.7))
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), col)
	_draw_goals()
	if rig != null:
		# Where the camera looks, and the direction it looks in.
		var p := _to_local_point(rig.target)
		var fwd := Vector2(sin(rig.yaw), cos(rig.yaw))
		var side := Vector2(-fwd.y, fwd.x)
		var reach := clampf(rig.distance / (_n * Game.CELL * view.size.x) * size.x * 0.9, 8.0, size.x * 0.5)
		var pts := PackedVector2Array([p, p + fwd * reach + side * reach * 0.6, p + fwd * reach - side * reach * 0.6])
		# Matt, 2026-12-15: the wedge should pop out a little more. A
		# brighter fill, a wider ink edge under a wider light line, a faint far
		# edge so it reads as a shape, and an inked dot at the camera.
		draw_colored_polygon(pts, Color(Palette.CLOUD_LIT, 0.28))
		draw_line(pts[1], pts[2], Color(Palette.CLOUD_LIT, 0.45), 1.0, true)
		var edges := PackedVector2Array([pts[1], pts[0], pts[2]])
		draw_polyline(edges, Color(Palette.INK, 0.9), 4.5, true)
		draw_polyline(edges, Palette.CLOUD_LIT, 2.0, true)
		draw_circle(p, 4.0, Color(Palette.INK, 0.9))
		draw_circle(p, 2.75, Palette.CLOUD_LIT)
	draw_rect(Rect2(Vector2.ZERO, size), Palette.OCHRE_LIGHT, false, 1.0)


## What the run sends him to that asks to be on the map (`GoalMark.goals`,
## `GoalMark.map`): a mission's flag, a pole and a red pennant on the map's
## edge pointing in when the map is zoomed away from it; a stray's "area",
## the circle its collar's last fix puts it in, drawn only while some of it
## is on the map; a "ring" on it once near or down, kept on the map's edge.
func _draw_goals() -> void:
	for m: GoalMark in GoalMark.goals():
		match m.map:
			"flag":
				_draw_flag(_to_local_point(m.map_pos))
			"area", "ring":
				_draw_collar(m)
			"spot":
				_draw_spot(m)


func _draw_flag(p: Vector2) -> void:
	var inside := Rect2(Vector2.ZERO, size).grow(-4.0).has_point(p)
	p = p.clamp(Vector2(4, 19), size - Vector2(15, 3))
	var a := 1.0 if inside else 0.6
	var red := Color(RED, a)
	var ink := Color(Palette.INK, 0.8 * a)
	draw_line(p + Vector2(0, 2), p + Vector2(0, -17), ink, 4.0)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -18), p + Vector2(14, -12.5), p + Vector2(0, -7)]), ink)
	draw_line(p, p + Vector2(0, -16), Color(Palette.CLOUD_LIT, a), 2.0)
	draw_colored_polygon(PackedVector2Array([p + Vector2(1, -16.5), p + Vector2(12, -12.5), p + Vector2(1, -8.5)]), red)
	draw_circle(p, 2.5, Color(Palette.CLOUD_LIT, a))


## A place in the mark's own color (the radio relay, the landed rescue
## helicopter), kept on the map's edge when the map is zoomed away from it.
func _draw_spot(m: GoalMark) -> void:
	var q := _to_local_point(m.map_pos).clamp(Vector2(5, 5), size - Vector2(5, 5))
	draw_circle(q, 5.5, Color(Palette.INK, 0.8))
	draw_circle(q, 4.0, Color(m.color, 1.0))


func _draw_collar(m: GoalMark) -> void:
	var ink := Color(Palette.INK, 0.75)
	if m.map == "area":
		var p := _to_local_point(m.map_pos)
		var r := m.radius / (_n * Game.CELL * view.size.x) * size.x
		if not Rect2(Vector2.ZERO, size).grow(r).has_point(p):
			return
		draw_circle(p, r, Color(GREEN, 0.14))
		draw_arc(p, r, 0.0, TAU, 40, ink, 3.0, true)
		draw_arc(p, r, 0.0, TAU, 40, GREEN, 1.5, true)
		return
	var q := _to_local_point(m.map_pos).clamp(Vector2(6, 6), size - Vector2(6, 6))
	draw_arc(q, 6.0, 0.0, TAU, 20, ink, 3.5, true)
	draw_arc(q, 6.0, 0.0, TAU, 20, GREEN, 2.0, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		# Zoom the map about the pointer.
		var wheel := event as InputEventMouseButton
		if wheel.pressed:
			var under := view.position + wheel.position / size * view.size
			var side := view.size.x * (0.8 if wheel.button_index == MOUSE_BUTTON_WHEEL_UP else 1.25)
			side = clampf(side, VIEW_MIN, 1.0)
			_set_view(under + (Vector2(0.5, 0.5) - wheel.position / size) * side, side)
		accept_event()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_dragging = (event as InputEventMouseButton).pressed
		if _dragging:
			_go((event as InputEventMouseButton).position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_go((event as InputEventMouseMotion).position)
		accept_event()


func _go(at: Vector2) -> void:
	if rig == null or _n == 0:
		return
	var span := _n * Game.CELL
	var f := (Vector2.ONE - (view.position + at / size * view.size)).clamp(Vector2.ZERO, Vector2.ONE)
	rig.follow = null
	rig.target = Vector3(f.x * span, rig.target.y, f.y * span)
