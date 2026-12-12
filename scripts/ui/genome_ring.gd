class_name GenomeRing
extends Control
## A ring that fills clockwise from the top with a share (a species' genome in
## the Paleontology window), the percentage in the middle and a tick at `mark`
## (the share needed to hatch). Drawn in code.

const TRACK := Color(1.0, 1.0, 1.0, 0.12)
const TEXT := Color(0.95, 0.97, 0.95)

var share := 0.0
var mark := -1.0
var color := Color(0.98, 0.78, 0.36)
var center := ""   # text in the middle; "" draws the percentage


func _init(px := 54.0) -> void:
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 4.0
	var w := maxf(4.0, r * 0.22)
	draw_arc(c, r, 0.0, TAU, 48, TRACK, w, true)
	var k := clampf(share, 0.0, 1.0)
	if k > 0.0:
		draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * k, maxi(4, roundi(48 * k)), color, w, true)
	if mark > 0.0 and mark < 1.0:
		var a := -PI * 0.5 + TAU * mark
		var dir := Vector2(cos(a), sin(a))
		draw_line(c + dir * (r - w * 0.9), c + dir * (r + w * 0.9), Color(1, 1, 1, 0.85), 2.0)
	var font := get_theme_default_font()
	var fs := 13 if r > 20.0 else 11
	var text := center if center != "" else "%d%%" % floori(k * 100.0)
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(c.x - tw * 0.5, c.y + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
