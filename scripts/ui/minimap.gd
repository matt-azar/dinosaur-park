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
const ROWS_PER_FRAME := 6

var rig: CameraRig

var _n := 0
var _data := PackedByteArray()
var _tex: ImageTexture
var _row := 0
var _upload_in := 0
var _dragging := false


func _ready() -> void:
	custom_minimum_size = Vector2(SIDE, SIDE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "Map (M). Click to move the view."
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


## Paints the whole picture at once (start-up, and for --mapimg).
func paint_all() -> void:
	if not _prepare():
		return
	_paint_rows(0, _n)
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
	var to := mini(_n, _row + ROWS_PER_FRAME)
	_paint_rows(_row, to)
	_row = 0 if to >= _n else to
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


## Colours cells z0..z1 into the pixel buffer (mirrored in both axes).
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
			var r := 0.0
			var g := 0.0
			var b := 0.0
			if map.bld[i] != null:
				r = 0.93
				g = 0.9
				b = 0.82
			elif map.bridge[i] != 0:
				r = 0.62
				g = 0.5
				b = 0.36
			elif map.road[i] == 1:
				r = 0.3
				g = 0.3
				b = 0.32
			elif map.path[i] == 1:
				r = 0.8
				g = 0.72
				b = 0.55
			elif map.track[i] == 1:
				r = 0.5
				g = 0.36
				b = 0.24
			elif map.water[i] == 1:
				var d := clampf(-h / 4.0, 0.0, 1.0)
				r = 0.2 - 0.12 * d
				g = 0.5 - 0.2 * d
				b = 0.62 - 0.12 * d
			else:
				# Lit from the north-west: slopes facing it are lighter.
				var shade := clampf(1.0 + (hs[v + n1 + 1] - hs[v]) * 0.22, 0.6, 1.4)
				var t := clampf(h / 14.0, 0.0, 1.0)
				if h < 0.5:
					r = 0.8
					g = 0.75
					b = 0.55
				elif map.tree[i] == 1:
					r = 0.13
					g = 0.3
					b = 0.14
				else:
					r = 0.3 + 0.32 * t
					g = 0.5 + 0.06 * t
					b = 0.22 + 0.24 * t
				r *= shade
				g *= shade
				b *= shade
				if map.fence_h[i] > 0.0 or map.fence_v[v] > 0.0:
					r = 0.12
					g = 0.12
					b = 0.14
			_data[o] = int(minf(r, 1.0) * 255.0)
			_data[o + 1] = int(minf(g, 1.0) * 255.0)
			_data[o + 2] = int(minf(b, 1.0) * 255.0)
			o -= 3


func _to_local_point(world: Vector3) -> Vector2:
	var span := _n * Game.CELL
	return Vector2(1.0 - world.x / span, 1.0 - world.z / span) * size


func _draw() -> void:
	if _tex == null:
		return
	draw_texture_rect(_tex, Rect2(Vector2.ZERO, size), false)
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var p := _to_local_point(d.position)
		var col := Color(1.0, 0.35, 0.25) if d.data["diet"] == "carnivore" else Color(1.0, 0.9, 0.3)
		draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), col)
	if rig != null:
		# Where the camera looks, and the direction it looks in.
		var p := _to_local_point(rig.target)
		var fwd := Vector2(sin(rig.yaw), cos(rig.yaw))
		var side := Vector2(-fwd.y, fwd.x)
		var reach := clampf(rig.distance / (_n * Game.CELL) * size.x * 0.9, 8.0, size.x * 0.5)
		var pts := PackedVector2Array([p, p + fwd * reach + side * reach * 0.6, p + fwd * reach - side * reach * 0.6])
		draw_colored_polygon(pts, Color(1, 1, 1, 0.16))
		draw_polyline(PackedVector2Array([pts[1], pts[0], pts[2]]), Color(1, 1, 1, 0.85), 1.0, true)
		draw_circle(p, 2.5, Color.WHITE)
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.15), false, 1.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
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
	var f := Vector2(1.0 - at.x / size.x, 1.0 - at.y / size.y).clamp(Vector2.ZERO, Vector2.ONE)
	rig.follow = null
	rig.target = Vector3(f.x * span, rig.target.y, f.y * span)
