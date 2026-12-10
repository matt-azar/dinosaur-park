class_name CompassButton
extends Button
## The small compass beside the map button (Matt, 2026-12-10): a ring and a
## needle whose red end points north on the screen, whatever way the view is
## turned. A click picks the Measure tool, and puts it away again.

var tool: BuildTool
var camera: Camera3D
var _last := -9.0


func _init() -> void:
	custom_minimum_size = Vector2(34, 30)
	focus_mode = Control.FOCUS_NONE
	tooltip_text = "Compass. The red end points north. Click to measure (B)."
	pressed.connect(open_measure)


## Bearing the view faces, clockwise from north, in radians.
func heading() -> float:
	if camera == null:
		return 0.0
	var f := -camera.global_basis.z
	if Vector2(f.x, f.z).length() < 0.05:
		f = camera.global_basis.y  # looking straight down: the top of the screen
	return BuildTool.bearing(f.x, f.z)


func open_measure() -> void:
	if tool == null:
		return
	tool.set_tool("select" if tool.tool == "measure" else "measure")


func _process(_delta: float) -> void:
	var h := heading()
	if absf(h - _last) > 0.002:
		_last = h
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 4.0
	draw_arc(c, r, 0.0, TAU, 32, Color(1, 1, 1, 0.55), 1.2, true)
	# North on the screen lies the heading anticlockwise of straight up.
	var n := Vector2(-sin(_last), -cos(_last))
	var side := Vector2(-n.y, n.x) * (r * 0.3)
	var tip := n * (r - 1.5)
	draw_colored_polygon(PackedVector2Array([c + tip, c + side, c - side]), Color(0.92, 0.26, 0.2))
	draw_colored_polygon(PackedVector2Array([c - tip, c - side, c + side]), Color(0.86, 0.88, 0.9))
