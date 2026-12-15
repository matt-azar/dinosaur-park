class_name CompassButton
extends Button
## The small compass beside the map button (Matt, 2026-12-10): a ring and a
## needle whose red end points north on the screen, whatever way the view is
## turned. A click turns the strategy view to face north.

var rig: CameraRig
var camera: Camera3D
var _last := -9.0


func _init() -> void:
	custom_minimum_size = Vector2(34, 30)
	focus_mode = Control.FOCUS_NONE
	tooltip_text = "Compass. The red end points north. Click to face north."
	pressed.connect(face_north)


## Bearing the view faces, clockwise from north, in radians.
func heading() -> float:
	if camera == null:
		return 0.0
	var f := -camera.global_basis.z
	if Vector2(f.x, f.z).length() < 0.05:
		f = camera.global_basis.y  # looking straight down: the top of the screen
	return BuildTool.bearing(f.x, f.z)


func face_north() -> void:
	if rig == null or rig.mode != "orbit":
		return
	rig.rotate_by(wrapf(PI - rig._want_yaw, -PI, PI))


func _process(_delta: float) -> void:
	var h := heading()
	if absf(h - _last) > 0.002:
		_last = h
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 4.0
	# Keep the face light even while the button is pressed.
	draw_circle(c, r, Palette.PLATE_PAPER)
	draw_arc(c, r, 0.0, TAU, 32, Palette.DEEP_TEAL, 1.6, true)
	# North on the screen lies the heading counterclockwise of straight up.
	var n := Vector2(-sin(_last), -cos(_last))
	var side := Vector2(-n.y, n.x) * (r * 0.34)
	var tip := n * (r - 1.5)
	draw_colored_polygon(PackedVector2Array([c + tip, c + side, c - side]), Palette.MADDER_RED)
	draw_colored_polygon(PackedVector2Array([c - tip * 0.72, c - side, c + side]), Palette.INK)
	draw_circle(c, 1.3, Palette.PLATE_PAPER)
