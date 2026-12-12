class_name InvSlot
extends Control
## One slot of the survival inventory (Hud._fill_pack, Matt, 2026-12-11:
## "inventory slots instead of the menu format"): a square with a picture of
## what lies in it drawn in code, the count in the corner, the key that picks
## it in the other. Left click uses it, right click moves it (to or from a hut).
## Pointing at it tells the Hud what it is (`hovered`).

signal used(right: bool)
signal hovered(on: bool)

const SIDE := 62.0
## What can lie in a slot: the pictures `_icon` draws.
const KINDS := ["", "rifle", "axe", "build", "wood", "raw", "cooked", "water", "fence", "gate", "fire", "hut", "tower", "snare", "spear", "fiber", "bandage"]

var kind := ""
var count := -1          # drawn when 0 or more ("x/y" in `sub` instead when set)
var sub := ""
var key := ""
var selected := false
var enabled := true
var title := ""          # what the Hud shows when the pointer is on it
var hint := ""


func _init(k := "", n := -1) -> void:
	kind = k
	count = n
	custom_minimum_size = Vector2(SIDE, SIDE) * Settings.ui_scale
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void:
		hovered.emit(true)
		queue_redraw())
	mouse_exited.connect(func() -> void:
		hovered.emit(false)
		queue_redraw())


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and kind != "":
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			used.emit(mb.button_index == MOUSE_BUTTON_RIGHT)
			accept_event()


func _draw() -> void:
	var s := size
	var hot := get_global_rect().has_point(get_global_mouse_position()) and kind != ""
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.08, 0.1, 0.09, 0.82) if not hot else Color(0.16, 0.19, 0.16, 0.9)
	box.set_corner_radius_all(int(6 * Settings.ui_scale))
	box.set_border_width_all(int(maxf(1.0, (3.0 if selected else 1.0) * Settings.ui_scale)))
	box.border_color = Color(0.98, 0.78, 0.36) if selected else Color(0.42, 0.46, 0.4, 0.7)
	draw_style_box(box, Rect2(Vector2.ZERO, s))
	if kind != "":
		var a := 1.0 if enabled else 0.35
		_icon(Rect2(s * 0.16, s * 0.68), a)
	var font := get_theme_default_font()
	var fs := int(13 * Settings.ui_scale)
	var text := sub if sub != "" else (str(count) if count >= 0 else "")
	if text != "":
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := Vector2(s.x - w - 5 * Settings.ui_scale, s.y - 5 * Settings.ui_scale)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(3 * Settings.ui_scale), Color(0, 0, 0, 0.85))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if key != "":
		var ks := int(11 * Settings.ui_scale)
		draw_string(font, Vector2(5, 4 + ks) * Settings.ui_scale, key, HORIZONTAL_ALIGNMENT_LEFT, -1, ks, Color(0.98, 0.78, 0.36, 0.9))


## The picture, inside `r`.
func _icon(r: Rect2, a: float) -> void:
	var c := r.get_center()
	var u := r.size.x / 10.0     # a tenth of the picture
	var dark := Color(0.06, 0.05, 0.04, a)
	var wood := Color(0.55, 0.36, 0.2, a)
	var wood_end := Color(0.82, 0.66, 0.42, a)
	var steel := Color(0.62, 0.65, 0.68, a)
	match kind:
		"rifle":
			_bar(c + Vector2(-4.6, 1.2) * u, c + Vector2(4.8, -1.4) * u, 0.55 * u, Color(0.25, 0.26, 0.28, a))   # barrel
			_bar(c + Vector2(-4.8, 2.2) * u, c + Vector2(1.4, 0.4) * u, 1.3 * u, wood)                          # stock
			_bar(c + Vector2(-1.6, -0.4) * u, c + Vector2(1.8, -1.4) * u, 0.9 * u, dark)                         # scope
			_bar(c + Vector2(-0.6, 1.2) * u, c + Vector2(-0.4, 2.6) * u, 0.5 * u, dark)                          # trigger guard
		"axe":
			_bar(c + Vector2(-3.4, 4.2) * u, c + Vector2(2.6, -3.6) * u, 0.8 * u, wood)
			var head := PackedVector2Array([c + Vector2(1.2, -4.6) * u, c + Vector2(4.6, -2.4) * u, c + Vector2(3.8, -0.2) * u, c + Vector2(1.6, -2.2) * u])
			draw_colored_polygon(head, steel)
			draw_line(head[1], head[2], Color(0.9, 0.92, 0.95, a), 0.5 * u)
		"build":
			_bar(c + Vector2(-4.0, 3.6) * u, c + Vector2(-1.0, -1.2) * u, 0.7 * u, wood)
			draw_rect(Rect2(c + Vector2(-3.4, -3.8) * u, Vector2(4.4, 2.6) * u), steel)                           # a hammer
			_house(c + Vector2(2.2, 1.6) * u, 2.6 * u, a)
		"wood":
			for k in 3:
				var y := (1.8 - k * 1.8) * u
				var x0 := c.x - (3.8 - k * 0.6) * u
				var x1 := c.x + (3.8 - k * 0.6) * u
				draw_rect(Rect2(Vector2(x0, c.y + y - 0.85 * u), Vector2(x1 - x0, 1.7 * u)), wood)
				draw_circle(Vector2(x1, c.y + y), 0.85 * u, wood_end)
				draw_circle(Vector2(x1, c.y + y), 0.35 * u, Color(0.6, 0.42, 0.24, a))
		"raw", "cooked":
			var meat := Color(0.78, 0.2, 0.18, a) if kind == "raw" else Color(0.5, 0.27, 0.12, a)
			_bar(c + Vector2(1.4, -1.6) * u, c + Vector2(4.2, -4.0) * u, 0.7 * u, Color(0.93, 0.9, 0.82, a))       # bone
			draw_circle(c + Vector2(4.4, -4.3) * u, 0.7 * u, Color(0.93, 0.9, 0.82, a))
			draw_circle(c + Vector2(-0.6, 0.8) * u, 3.4 * u, meat)
			draw_circle(c + Vector2(1.2, -0.6) * u, 2.0 * u, meat)
			if kind == "raw":
				draw_arc(c + Vector2(-0.8, 1.0) * u, 2.2 * u, -2.4, -0.6, 12, Color(0.98, 0.85, 0.85, a * 0.7), 0.5 * u)
			else:
				for k in 3:
					var p := c + Vector2(-2.4 + k * 1.6, -0.4 + k * 0.8) * u
					draw_line(p, p + Vector2(1.4, -1.4) * u, Color(0.2, 0.1, 0.04, a), 0.4 * u)
		"water":
			draw_circle(c + Vector2(0, 1.0) * u, 3.4 * u, Color(0.32, 0.38, 0.3, a))
			draw_rect(Rect2(c + Vector2(-0.9, -4.4) * u, Vector2(1.8, 2.4) * u), Color(0.32, 0.38, 0.3, a))
			draw_rect(Rect2(c + Vector2(-1.1, -4.8) * u, Vector2(2.2, 0.8) * u), dark)
			var full := clampf(float(count) / float(maxi(1, Survival.CANTEEN)), 0.0, 1.0) if sub == "" else _share()
			if full > 0.0:
				draw_circle(c + Vector2(0, 1.0) * u, 2.4 * u * sqrt(full), Color(0.35, 0.62, 0.85, a))
		"fence":
			for x in [-3.4, 0.0, 3.4]:
				draw_rect(Rect2(c + Vector2(x - 0.5, -3.6) * u, Vector2(1.0, 7.4) * u), wood)
			for y in [-1.8, 1.4]:
				draw_rect(Rect2(c + Vector2(-4.4, y - 0.4) * u, Vector2(8.8, 0.8) * u), wood_end)
		"gate":
			for x in [-3.8, 3.8]:
				draw_rect(Rect2(c + Vector2(x - 0.6, -4.4) * u, Vector2(1.2, 8.4) * u), wood)
			draw_rect(Rect2(c + Vector2(-4.4, -4.8) * u, Vector2(8.8, 0.9) * u), wood_end)
			for y in [-2.0, 2.4]:
				draw_rect(Rect2(c + Vector2(-3.0, y - 0.4) * u, Vector2(6.0, 0.8) * u), wood_end)
			_bar(c + Vector2(-3.0, 2.4) * u, c + Vector2(3.0, -2.0) * u, 0.7 * u, wood)
		"fire":
			_bar(c + Vector2(-3.6, 3.6) * u, c + Vector2(3.6, 2.4) * u, 0.9 * u, wood)
			_bar(c + Vector2(-3.6, 2.4) * u, c + Vector2(3.6, 3.6) * u, 0.9 * u, wood)
			var flame := PackedVector2Array([c + Vector2(-2.6, 2.6) * u, c + Vector2(-1.6, -1.2) * u, c + Vector2(-0.2, 0.2) * u,
				c + Vector2(0.4, -4.4) * u, c + Vector2(1.6, -0.6) * u, c + Vector2(2.6, -2.0) * u, c + Vector2(2.6, 2.6) * u])
			draw_colored_polygon(flame, Color(0.98, 0.55, 0.14, a))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-1.2, 2.6) * u, c + Vector2(0.2, -1.4) * u, c + Vector2(1.4, 2.6) * u]), Color(1.0, 0.86, 0.35, a))
		"hut":
			_house(c + Vector2(0, 0.8) * u, 4.2 * u, a)
		"spear":
			_bar(c + Vector2(-4.4, 4.2) * u, c + Vector2(2.6, -2.6) * u, 0.55 * u, wood)
			draw_colored_polygon(PackedVector2Array([c + Vector2(4.6, -4.6) * u, c + Vector2(3.4, -1.6) * u, c + Vector2(1.6, -3.4) * u]), Color(0.3, 0.31, 0.34, a))
			_bar(c + Vector2(1.8, -1.8) * u, c + Vector2(2.6, -2.6) * u, 0.9 * u, wood_end)
		"snare":
			draw_arc(c + Vector2(-0.6, 0.6) * u, 3.6 * u, PI, TAU * 0.92, 14, Color(0.4, 0.58, 0.3, a), 0.6 * u)
			draw_arc(c + Vector2(1.4, 2.6) * u, 1.5 * u, 0.0, TAU, 14, wood_end, 0.45 * u)
			for x in [-4.2, 3.4]:
				draw_rect(Rect2(c + Vector2(x - 0.4, 1.6) * u, Vector2(0.8, 2.8) * u), wood)
		"fiber":
			for k in 4:
				var x := (-2.4 + k * 1.6) * u
				draw_arc(c + Vector2(x / u - 0.6, 0) * u, 3.4 * u, -0.9, 0.9, 10, Color(0.62, 0.66, 0.36, a), 0.5 * u)
			draw_rect(Rect2(c + Vector2(-1.2, -0.6) * u, Vector2(4.6, 1.2) * u), wood_end)
		"bandage":
			draw_rect(Rect2(c + Vector2(-3.4, -2.2) * u, Vector2(6.8, 4.4) * u), Color(0.92, 0.9, 0.84, a))
			draw_circle(c + Vector2(-3.4, 0) * u, 2.2 * u, Color(0.86, 0.84, 0.78, a))
			draw_circle(c + Vector2(-3.4, 0) * u, 0.9 * u, Color(0.7, 0.68, 0.62, a))
			draw_rect(Rect2(c + Vector2(0.6, -0.5) * u, Vector2(2.2, 1.0) * u), Color(0.8, 0.2, 0.18, a))
			draw_rect(Rect2(c + Vector2(1.2, -1.1) * u, Vector2(1.0, 2.2) * u), Color(0.8, 0.2, 0.18, a))
		"tower":
			for x in [-2.6, 2.6]:
				_bar(c + Vector2(x * 1.2, 4.6) * u, c + Vector2(x * 0.8, -2.0) * u, 0.6 * u, wood)
			_bar(c + Vector2(-3.0, 3.0) * u, c + Vector2(2.6, -0.4) * u, 0.35 * u, wood)
			_bar(c + Vector2(3.0, 3.0) * u, c + Vector2(-2.6, -0.4) * u, 0.35 * u, wood)
			draw_rect(Rect2(c + Vector2(-3.4, -2.8) * u, Vector2(6.8, 1.0) * u), wood_end)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-3.8, -2.8) * u, c + Vector2(0, -5.0) * u, c + Vector2(3.8, -2.8) * u]), Color(0.45, 0.55, 0.42, a))


func _share() -> float:
	var parts := sub.split("/")
	return float(parts[0]) / maxf(1.0, float(parts[1])) if parts.size() == 2 else 1.0


func _bar(a: Vector2, b: Vector2, w: float, col: Color) -> void:
	draw_line(a, b, col, w * 2.0, true)


func _house(base: Vector2, w: float, a: float) -> void:
	var wall := Color(0.86, 0.8, 0.64, a)
	var roof := Color(0.45, 0.55, 0.42, a)
	draw_rect(Rect2(base + Vector2(-w * 0.8, -w * 0.4), Vector2(w * 1.6, w * 1.1)), wall)
	draw_colored_polygon(PackedVector2Array([base + Vector2(-w, -w * 0.35), base + Vector2(0, -w * 1.15), base + Vector2(w, -w * 0.35)]), roof)
	draw_rect(Rect2(base + Vector2(-w * 0.2, w * 0.15), Vector2(w * 0.4, w * 0.55)), Color(0.35, 0.24, 0.14, a))
