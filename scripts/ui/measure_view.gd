class_name MeasureView
extends Control
## What the Measure tool (B) shows on the screen (Matt, 2026-12-10): a compass
## ring lying on the ground round the first point (or the pointer), the level
## distance and bearing in a label at the middle of the line, and the height of
## the ground above the sea at each end and under the pointer, each marked with
## a small peak. Drawn in code over the park, a child of the Hud. The line and
## its pins are the build tool's preview mesh (BuildTool._measure_line). It
## reads BuildTool.measure() and costs nothing while another tool is in hand.

const GOLD := Color(1.0, 0.86, 0.35)
const INK := Color(0.96, 0.96, 0.92)
const DIM := Color(0.72, 0.76, 0.74)
const RED := Color(0.95, 0.35, 0.28)
const DARK := Color(0.07, 0.09, 0.085, 0.88)
const POINTS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

var tool: BuildTool
var camera: Camera3D
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func _process(_delta: float) -> void:
	var on := tool != null and tool.tool == "measure" and tool.is_processing()
	if on != visible:
		visible = on
	if on:
		queue_redraw()


# --- Figures ------------------------------------------------------------------

## "86.4 m", or "1,240 m" from a hundred metres.
static func metres(v: float) -> String:
	if absf(v) < 100.0:
		return "%.1f m" % v
	var n := roundi(absf(v))
	var s := str(n)
	if n >= 1000:
		s = "%d,%03d" % [n / 1000, n % 1000]
	return ("-" if v < 0.0 else "") + s + " m"


## "045°"
static func degrees(bearing: float) -> String:
	return "%03d°" % (roundi(rad_to_deg(bearing)) % 360)


## "north-east", the compass point of a bearing.
static func point_name(bearing: float) -> String:
	return ParkMap.compass(-sin(bearing), cos(bearing))


## The way the camera looks over the ground: radians clockwise from north.
func heading() -> float:
	var f := -camera.global_basis.z
	if Vector2(f.x, f.z).length() < 0.05:
		f = camera.global_basis.y  # looking straight down: the top of the screen
	return BuildTool.bearing(f.x, f.z)


# --- Drawing helpers ----------------------------------------------------------

## Where a point of the world is on this control (the Hud is scaled).
func _screen(p: Vector3) -> Vector2:
	return get_global_transform().affine_inverse() * camera.unproject_position(p)


func _shows(p: Vector3) -> bool:
	return not camera.is_position_behind(p)


func _text(at: Vector2, s: String, size: int, col: Color, align := 0) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := at - Vector2(w * (0.5 if align == 1 else (1.0 if align == 2 else 0.0)), 0.0)
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _box(r: Rect2, col := DARK, radius := 7) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.border_color = Color(1, 1, 1, 0.09)
	sb.set_border_width_all(1)
	draw_style_box(sb, r)


func _pointer_at() -> Vector2:
	return _screen(tool.pointer_point())


## A height above the sea, centred on `at`, with the small peak that marks a
## spot height on a map in front of it.
func _height(at: Vector2, v: float, size: int, col: Color) -> void:
	var s := metres(v)
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var t := size * 0.62
	var left := at.x - (w + t + 4.0) * 0.5
	var peak := PackedVector2Array([Vector2(left, at.y), Vector2(left + t, at.y), Vector2(left + t * 0.5, at.y - t * 0.95)])
	var edge := peak.duplicate()
	edge.append(peak[0])
	draw_polyline(edge, Color(0, 0, 0, 0.8), 3.5, true)
	draw_colored_polygon(peak, col)
	_text(Vector2(left + t + 4.0, at.y), s, size, col)


func _draw() -> void:
	if tool == null or camera == null:
		return
	_font = get_theme_default_font()
	_draw_ground(tool.measure())


func _draw_ground(m: Dictionary) -> void:
	var h := tool.pointer_height()
	var centre := tool.pointer_point()
	if not m.is_empty():
		centre = m["a"]
	elif is_nan(h):
		return
	# A compass ring lying on the ground round the first point (or the pointer).
	var eye := camera.global_position
	var rad := clampf(eye.distance_to(centre) * 0.085, 1.5, 60.0)
	var y := centre.y + 0.3
	var ring := PackedVector2Array()
	var ok := true
	for i in 73:
		var ang := TAU * i / 72.0
		var p := centre + Vector3(-sin(ang), 0.0, cos(ang)) * rad
		p.y = y
		ok = ok and _shows(p)
		ring.append(_screen(p))
	if ok:
		draw_polyline(ring, Color(0, 0, 0, 0.45), 4.0, true)
		draw_polyline(ring, Color(INK, 0.9), 1.6, true)
		for i in 16:
			var ang2 := TAU * i / 16.0
			var dir := Vector3(-sin(ang2), 0.0, cos(ang2))
			var inner := centre + dir * rad * (0.86 if i % 2 == 0 else 0.93)
			var outer := centre + dir * rad
			inner.y = y
			outer.y = y
			var col := RED if i == 0 else Color(INK, 0.9)
			draw_line(_screen(inner), _screen(outer), col, 3.0 if i == 0 else 1.6, true)
			if i % 4 == 0:
				var at := centre + dir * rad * 1.17
				at.y = y
				_text(_screen(at) + Vector2(0, 6), POINTS[i / 2], 17 if i == 0 else 14, RED if i == 0 else INK, 1)
	if m.is_empty():
		_height(_pointer_at() + Vector2(0, -16), h, 17, GOLD)
		return
	var a: Vector3 = m["a"]
	var b: Vector3 = m["b"]
	if _shows(a):
		_height(_screen(a) + Vector2(0, -22), a.y - Game.WATER_LEVEL, 14, INK)
	if _shows(b):
		_height(_screen(b) + Vector2(0, -22), b.y - Game.WATER_LEVEL, 14, INK)
	if float(m["run"]) > 0.5:
		var mid := a.lerp(b, 0.5)
		mid.y = BuildTool.surface_y(mid.x, mid.z)
		if _shows(mid):
			var at2 := _screen(mid)
			var big := metres(m["run"])
			var small := "%s %s" % [degrees(m["bearing"]), point_name(m["bearing"])]
			var w := maxf(_font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x, _font.get_string_size(small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x) + 22.0
			var pill := Rect2(at2 - Vector2(w * 0.5, 62.0), Vector2(w, 50.0))
			_box(pill, DARK, 12)
			draw_line(at2 - Vector2(0, 12.0), at2, Color(0, 0, 0, 0.6), 2.0)
			var bw := _font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			draw_string(_font, Vector2(at2.x - bw * 0.5, pill.position.y + 25.0), big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, GOLD)
			var sw := _font.get_string_size(small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_string(_font, Vector2(at2.x - sw * 0.5, pill.position.y + 43.0), small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	if bool(m["set"]) and not is_nan(h) and tool.pointer_point().distance_to(b) > 2.0:
		_height(_pointer_at() + Vector2(0, -16), h, 14, DIM)
