class_name IconButton
extends Button
## A small button with a vector icon drawn in code (so it never depends on the
## font having the glyph): pause, play, fast, faster, menu, close, camera, map, help.

var icon_kind := ""
var badge := 0          # a red count in the corner when > 0


func _init(kind := "", tip := "") -> void:
	icon_kind = kind
	tooltip_text = tip
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(34, 30)


func set_badge(n: int) -> void:
	if n != badge:
		badge = n
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var col := get_theme_color("font_pressed_color" if button_pressed else "font_color")
	if disabled:
		col = Color(col, 0.4)
	var s := 7.0
	match icon_kind:
		"pause":
			draw_rect(Rect2(c + Vector2(-s * 0.8, -s), Vector2(s * 0.55, s * 2.0)), col)
			draw_rect(Rect2(c + Vector2(s * 0.25, -s), Vector2(s * 0.55, s * 2.0)), col)
		"play":
			_tri(c + Vector2(-s * 0.5, 0), s, col)
		"fast":
			_tri(c + Vector2(-s * 0.95, 0), s * 0.85, col)
			_tri(c + Vector2(s * 0.05, 0), s * 0.85, col)
		"faster":
			_tri(c + Vector2(-s * 1.35, 0), s * 0.7, col)
			_tri(c + Vector2(-s * 0.45, 0), s * 0.7, col)
			_tri(c + Vector2(s * 0.45, 0), s * 0.7, col)
		"menu":
			for k in 3:
				draw_rect(Rect2(c + Vector2(-s, -s * 0.8 + k * s * 0.7), Vector2(s * 2.0, 2.0)), col)
		"close":
			draw_line(c + Vector2(-s * 0.7, -s * 0.7), c + Vector2(s * 0.7, s * 0.7), col, 2.0, true)
			draw_line(c + Vector2(-s * 0.7, s * 0.7), c + Vector2(s * 0.7, -s * 0.7), col, 2.0, true)
		"camera":
			draw_rect(Rect2(c + Vector2(-s, -s * 0.55), Vector2(s * 2.0, s * 1.4)), col, false, 2.0)
			draw_circle(c + Vector2(0, 0.15 * s), s * 0.4, col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-s * 0.4, -s * 0.85), Vector2(s * 0.8, s * 0.3)), col)
		"map":
			# A folded map with a marker on it.
			var pts := PackedVector2Array([c + Vector2(-s, -s * 0.6), c + Vector2(-s * 0.33, -s * 0.9), c + Vector2(s * 0.33, -s * 0.6), c + Vector2(s, -s * 0.9),
				c + Vector2(s, s * 0.6), c + Vector2(s * 0.33, s * 0.9), c + Vector2(-s * 0.33, s * 0.6), c + Vector2(-s, s * 0.9), c + Vector2(-s, -s * 0.6)])
			draw_polyline(pts, col, 1.6, true)
			draw_line(pts[1], pts[6], col, 1.2, true)
			draw_line(pts[2], pts[5], col, 1.2, true)
		"ruler":
			# A ruler lying on a slant, with its marks along one edge.
			var along := Vector2(1, -0.55).normalized()
			var across := Vector2(-along.y, along.x)
			var a0 := c - along * s * 1.05
			var w := across * s * 0.32
			draw_polyline(PackedVector2Array([a0 - w, a0 + along * s * 2.1 - w, a0 + along * s * 2.1 + w, a0 + w, a0 - w]), col, 1.6, true)
			for i in range(1, 6):
				var at := a0 + along * (s * 2.1 * i / 6.0) - w
				draw_line(at, at + across * s * (0.36 if i % 2 == 1 else 0.24), col, 1.2, true)
		"walk":
			# A walking figure: head, body, a leg forward and one back.
			draw_circle(c + Vector2(s * 0.1, -s * 0.75), s * 0.22, col)
			draw_line(c + Vector2(s * 0.05, -s * 0.5), c + Vector2(-s * 0.05, s * 0.2), col, 2.2, true)
			draw_line(c + Vector2(-s * 0.05, s * 0.2), c + Vector2(s * 0.4, s * 0.9), col, 2.2, true)
			draw_line(c + Vector2(-s * 0.05, s * 0.2), c + Vector2(-s * 0.45, s * 0.9), col, 2.2, true)
			draw_line(c + Vector2(-s * 0.45, -s * 0.15), c + Vector2(s * 0.45, -s * 0.25), col, 2.2, true)
		"manager":
			# The park manager: head and shoulders, collar and tie.
			draw_circle(c + Vector2(0, -s * 0.5), s * 0.38, col)
			draw_arc(c + Vector2(0, s * 0.95), s * 0.85, PI, TAU, 12, col, 2.2, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.14, s * 0.12), c + Vector2(s * 0.14, s * 0.12),
				c + Vector2(s * 0.09, s * 0.7), c + Vector2(0, s * 0.85), c + Vector2(-s * 0.09, s * 0.7)]), col)
		"paleo":
			# The head paleontologist: a bone, knobbed at both ends.
			var a := c + Vector2(-s * 0.62, s * 0.62)
			var b := c + Vector2(s * 0.62, -s * 0.62)
			draw_line(a, b, col, 3.0, true)
			for e: Vector2 in [a, b]:
				var side := (b - a).normalized().orthogonal() * s * 0.2
				draw_circle(e + side, s * 0.24, col)
				draw_circle(e - side, s * 0.24, col)
		"help":
			draw_arc(c + Vector2(0, -s * 0.3), s * 0.5, PI, TAU + PI * 0.4, 10, col, 2.0, true)
			draw_line(c + Vector2(s * 0.18, s * 0.05), c + Vector2(0, s * 0.45), col, 2.0, true)
			draw_circle(c + Vector2(0, s * 0.85), 1.6, col)
	if badge > 0:
		var p := Vector2(size.x - 7, 7)
		draw_circle(p, 7.0, Color(0.85, 0.25, 0.2))
		var f := get_theme_default_font()
		var t := str(mini(badge, 9))
		draw_string(f, p + Vector2(-3.5, 4.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


func _tri(left: Vector2, s: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([left + Vector2(0, -s), left + Vector2(s * 1.3, 0), left + Vector2(0, s)]), col)
