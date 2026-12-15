class_name Portrait
extends Control
## One painted plate per Advisor.icon(), shared by the welcome, windows and cards.

const PICTURES: Dictionary[String, Texture2D] = {
	"manager": preload("res://assets/portraits/dave.png"),
	"paleo": preload("res://assets/portraits/paula.png"),
}

var kind := "manager"


func _init(k := "manager", px := 56.0) -> void:
	kind = k
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The same painting ranges from a 22 px notice to the 112 px welcome.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


static func has(k: String) -> bool:
	return PICTURES.has(k)


func _draw() -> void:
	var side := minf(size.x, size.y)
	draw_texture_rect(PICTURES[kind], Rect2(Vector2.ZERO, Vector2(side, side)), false)
