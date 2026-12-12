class_name MeterBar
extends Control
## A compact bar with its name and value drawn inside it, so two fit side by
## side in the inspector (UiKit.bar_grid). The fill goes from red to green with
## the value unless `color` is set. Drawn in code: one control, no children.

const H := 20.0
const BACK := Color(0.0, 0.0, 0.0, 0.35)
const TEXT := Color(0.95, 0.97, 0.95)
const LOW := Color(0.82, 0.28, 0.24)
const HIGH := Color(0.27, 0.66, 0.33)

var label := ""
var value := 0.0
var shown := ""              # the figure on the right; "" draws the percentage
var color := Color(0, 0, 0, 0)  # a fixed fill color; transparent = red to green


func _init(name_text := "", v := 0.0, tip := "", figure := "") -> void:
	label = name_text
	value = v
	shown = figure
	tooltip_text = tip
	custom_minimum_size = Vector2(60, H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS if tip != "" else Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, BACK)
	var k := clampf(value, 0.0, 1.0)
	var fill := color if color.a > 0.0 else LOW.lerp(HIGH, k)
	if k > 0.0:
		draw_rect(Rect2(0, 0, size.x * k, size.y), fill)
	var font := get_theme_default_font()
	var fs := 13
	var y := (size.y + font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	var figure := shown if shown != "" else "%d%%" % roundi(k * 100.0)
	var fw := font.get_string_size(figure, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(font, Vector2(6, y), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - fw - 14.0, fs, 3, Color(0, 0, 0, 0.6))
	draw_string(font, Vector2(6, y), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - fw - 14.0, fs, TEXT)
	draw_string_outline(font, Vector2(size.x - fw - 6.0, y), figure, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.6))
	draw_string(font, Vector2(size.x - fw - 6.0, y), figure, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
